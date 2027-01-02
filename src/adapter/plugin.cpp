// SPDX-License-Identifier: GPL-3.0-or-later
#include "config.hpp"
#include "ini_watch.hpp"
#include "vise_ini.hpp"
#include <vise.h>
#include <filesystem>
#include <string>
#include <windows.h>

namespace {
const vise_host_api_v1* host = nullptr;
vise_handle_t tick_handle{}, event_handle{};
std::filesystem::path ini;
better_partner::IniWatch watch;
better_partner::Config current;
better_partner::IniReadState read_state;
std::string last_error;
bool has_error = false;
bool watch_failed = false;
bool limit_applied = false;
std::string limit_error, limit_change_id;

vise_str_view_t view(std::string_view text) { return {text.data(), text.size()}; }
void log(const std::string& text) {
    if (host && host->log) host->log(host->ctx, VISE_LOG_WARN, view(text));
}
void emit(std::string_view text) {
    if (host && host->emit_event)
        host->emit_event(host->ctx, view("better_partner:config"), view(text), VISE_EVENT_EMIT_DEFERRED);
}
std::filesystem::path module_path() {
    HMODULE module = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&module_path), &module)) return {};
    wchar_t path[32768]{};
    const auto n = GetModuleFileNameW(module, path, static_cast<DWORD>(sizeof(path) / sizeof(path[0])));
    if (!n || n >= sizeof(path) / sizeof(path[0])) return {};
    return better_partner::config_path(std::filesystem::path(path));
}
void ensure_limit() {
    if (ini.empty() || limit_applied || !current.ok || !current.values[better_partner::raise_vise_source_limit]) return;
    wchar_t path[32768]{};
    const auto core = GetModuleHandleW(L"vise_core.dll");
    const auto n = core ? GetModuleFileNameW(core, path, static_cast<DWORD>(sizeof(path) / sizeof(path[0]))) : 0;
    const std::filesystem::path core_path = n && n < sizeof(path) / sizeof(path[0]) ? std::filesystem::path(path) : std::filesystem::path{};
    const auto runner = better_partner::runner_ini(ini, core_path);
    const auto result = better_partner::write_vise_ini(runner);
    if (!result.error.empty()) {
        if (limit_error != result.error) log("BetterPartner: could not raise VISE source limit: " + result.error);
        limit_error = result.error;
        return;
    }
    limit_applied = true;
    limit_error.clear();
    if (result.changed) {
        limit_change_id = std::to_string(GetCurrentProcessId()) + ":" + std::to_string(GetTickCount64());
        log("BetterPartner: raised VISE max_source_bytes to 1048576; restart VISE for it to take effect");
    }
}
void read(bool force) {
    if (ini.empty()) return;
    bool failed = false;
    const auto text = better_partner::read_ini(ini, failed);
    std::string error;
    if (failed) error = "INI missing, unreadable or over 16 KiB";
    if (!read_state.changed(text, failed, force)) return;
    if (error.empty()) {
        const auto parsed = better_partner::parse(text);
        if (!parsed.ok) error = parsed.error;
        else current = parsed;
    }
    if (!error.empty()) {
        const bool changed = !has_error || last_error != error;
        if (changed || force) {
            log("BetterPartner: " + error);
            last_error = error;
        }
        has_error = true;
        if (force || changed) {
            std::string payload = "{\"error\":\"";
            for (char c : error) if (c != '"' && c != '\\') payload += c;
            payload += "\"";
            if (current.ok) payload += ",\"settings\":" + better_partner::settings_json(current);
            payload += better_partner::change_json(limit_change_id);
            payload += "}";
            emit(payload);
        }
        return;
    }
    has_error = false;
    last_error.clear();
    ensure_limit();
    emit(better_partner::json(current, limit_change_id));
}
void watch_status() {
    const auto error = watch.error();
    if (error && !watch_failed) {
        log("BetterPartner: INI file notifications unavailable (" + std::to_string(error) + "); using periodic reads");
    }
    watch_failed = error != 0;
}
void VISE_CALL tick(void*, double dt) {
    const auto next = watch.poll(dt);
    watch_status();
    if (next.ready) read(false);
}
void VISE_CALL request(void*, vise_str_view_t, vise_str_view_t) { read(true); }
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1* api, vise_plugin_info_v1* info) {
    if (!info) return VISE_ERR_INVALID_ARG;
    if (!api || api->abi_major != 1 || api->abi_minor < 3 || !api->subscribe_event ||
        !api->unsubscribe_event || !api->emit_event || !api->register_tick || !api->unregister_tick)
        return VISE_ERR_ABI_MISMATCH;
    if (host) return VISE_ERR_ALREADY_REGISTERED;
    info->size = sizeof(*info); info->abi_major = 1; info->abi_minor = 3;
    info->name = view("BetterPartner"); info->version = view(BETTER_PARTNER_VERSION);
    info->author = view("SuperEpicFuntime");
    host = api;
    ini = module_path();
    if (!ini.empty()) {
        watch.open(ini.parent_path());
        watch_status();
    }
    auto status = api->subscribe_event(api->ctx, view("better_partner:config_request"), request, nullptr, &event_handle);
    if (status == VISE_OK) status = api->register_tick(api->ctx, tick, nullptr, &tick_handle);
    if (status != VISE_OK) {
        if (event_handle.id) api->unsubscribe_event(api->ctx, event_handle);
        event_handle = {}; host = nullptr;
    }
    if (status == VISE_OK) read(true);
    return status;
}
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* api) {
    if (host != api) return;
    if (tick_handle.id) api->unregister_tick(api->ctx, tick_handle);
    if (event_handle.id) api->unsubscribe_event(api->ctx, event_handle);
    watch.close();
    watch_failed = false;
    tick_handle = {}; event_handle = {}; host = nullptr;
}

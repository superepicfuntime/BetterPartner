// SPDX-License-Identifier: GPL-3.0-or-later
#include "config.hpp"
#include <algorithm>
#include <cctype>
#include <fstream>
#include <set>

namespace better_partner {
std::string read_ini(const std::filesystem::path& path, bool& failed) {
    constexpr std::size_t max_bytes = 16 * 1024;
    std::string text;
    std::ifstream file(path, std::ios::binary);
    if (file) {
        char buffer[4096];
        while (text.size() <= max_bytes) {
            const auto amount = std::min(sizeof(buffer), max_bytes + 1 - text.size());
            file.read(buffer, static_cast<std::streamsize>(amount));
            text.append(buffer, static_cast<std::size_t>(file.gcount()));
            if (file.gcount() == 0 || text.size() > max_bytes) break;
        }
    }
    failed = !file.is_open() || file.bad() || text.size() > max_bytes;
    return text;
}
bool IniReadState::changed(std::string_view text, bool failed, bool force) {
    const bool changed = force || !has_text_ || failed != failed_ || (!failed && text != last_text_);
    if (changed) {
        has_text_ = true;
        failed_ = failed;
        last_text_ = text;
    }
    return changed;
}
namespace {
std::string trim(std::string_view input) {
    auto start = input.begin();
    auto end = input.end();
    while (start != end && std::isspace(static_cast<unsigned char>(*start))) ++start;
    while (end != start && std::isspace(static_cast<unsigned char>(*(end - 1)))) --end;
    return std::string(start, end);
}
std::string lower(std::string value) {
    std::transform(value.begin(), value.end(), value.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return value;
}
std::string debug_level(std::string_view value) {
    if (value == "0" || value == "off") return "off";
    if (value == "1" || value == "errors") return "errors";
    if (value == "2" || value == "verbose") return "verbose";
    return {};
}
std::string wheel_icon_style(std::string_view value) {
    if (value == "default") return "default";
    if (value == "native-muted") return "native-muted";
    if (value == "native-neutral") return "native-neutral";
    if (value == "upstream-original") return "upstream-original";
    return {};
}
}

Config parse(std::string_view text) {
    Config result;
    result.values[raise_vise_source_limit] = true;
    result.values[vise_ini_notice] = true;
    std::set<std::string> seen;
    bool section = false;
    std::size_t pos = text.starts_with("\xEF\xBB\xBF") ? 3u : 0u;
    while (pos < text.size()) {
        auto end = text.find('\n', pos);
        if (end == std::string_view::npos) end = text.size();
        auto line = trim(text.substr(pos, end - pos));
        pos = end + 1;
        if (line.empty() || line[0] == ';' || line[0] == '#') continue;
        if (line[0] == '[') {
            if (line != "[better_partner]" || section) { result.error = "invalid INI section"; return result; }
            section = true;
            continue;
        }
        if (!section) { result.error = "missing [better_partner] section"; return result; }
        const auto equals = line.find('=');
        if (equals == std::string::npos) { result.error = "invalid INI line"; return result; }
        const auto name = trim(std::string_view(line).substr(0, equals));
        auto value = std::string_view(line).substr(equals + 1);
        const auto comment = value.find_first_of(";#");
        if (comment != std::string_view::npos) value = value.substr(0, comment);
        value = std::string_view(value);
        const auto parsed = lower(trim(value));
        if (name == debug_setting) {
            if (!seen.insert(name).second) { result.error = "duplicate setting: " + name; return result; }
            result.debug_level = debug_level(parsed);
            if (result.debug_level.empty()) { result.error = "invalid debug level: " + name; return result; }
            continue;
        }
        if (name == wheel_style_setting) {
            if (!seen.insert(name).second) { result.error = "duplicate setting: " + name; return result; }
            result.wheel_icon_style = wheel_icon_style(parsed);
            if (result.wheel_icon_style.empty()) { result.error = "invalid wheel icon style: " + name; return result; }
            continue;
        }
        auto key = std::find(names.begin(), names.end(), name);
        if (key == names.end()) { result.error = "unknown setting: " + name; return result; }
        if (!seen.insert(name).second) { result.error = "duplicate setting: " + name; return result; }
        if (parsed != "true" && parsed != "false" && parsed != "yes" && parsed != "no" &&
            parsed != "1" && parsed != "0" && parsed != "on" && parsed != "off") {
            result.error = "invalid boolean: " + name; return result;
        }
        result.values[static_cast<std::size_t>(key - names.begin())] =
            parsed == "true" || parsed == "yes" || parsed == "1" || parsed == "on";
    }
    if (!section) { result.error = "missing [better_partner] section"; return result; }
    for (std::size_t i = 0; i < names.size(); ++i)
        if (i != raise_vise_source_limit && i != vise_ini_notice && !seen.contains(std::string(names[i]))) {
            result.error = "missing required settings"; return result;
        }
    result.ok = true;
    return result;
}

std::string settings_json(const Config& config) {
    std::string out = "{";
    for (std::size_t i = 0; i < names.size(); ++i) {
        if (i) out += ',';
        out += '"'; out += names[i]; out += "\":"; out += config.values[i] ? "true" : "false";
    }
    out += ",\"debug_level\":\""; out += config.debug_level; out += '"';
    out += ",\"wheel_icon_style\":\""; out += config.wheel_icon_style; out += '"';
    out += "}";
    return out;
}
std::string change_json(std::string_view id) {
    if (id.empty()) return {};
    std::string out = ",\"vise_ini_changed\":\"";
    for (char c : id) {
        if (c == '"' || c == '\\') out += '\\';
        if (static_cast<unsigned char>(c) < 32) continue;
        out += c;
    }
    return out + '"';
}
std::string json(const Config& config, std::string_view change_id) {
    return "{\"settings\":" + settings_json(config) + change_json(change_id) + "}";
}
std::filesystem::path config_path(const std::filesystem::path& plugin) {
    return plugin.parent_path() / "BetterPartner.ini";
}
}

// SPDX-License-Identifier: GPL-3.0-or-later
#include "vise_ini.hpp"
#include <algorithm>
#include <cctype>
#include <fstream>
#include <iterator>
#include <limits>
#include <vector>
#include <windows.h>
#include <aclapi.h>

namespace better_partner {
namespace {
std::string trim(std::string_view text) {
    auto a = text.begin(), b = text.end();
    while (a != b && std::isspace(static_cast<unsigned char>(*a))) ++a;
    while (b != a && std::isspace(static_cast<unsigned char>(*(b - 1)))) --b;
    return std::string(a, b);
}
std::string lower(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return text;
}
std::string newline(std::string_view text) { return text.find("\r\n") == std::string_view::npos ? "\n" : "\r\n"; }
bool number(std::string_view text, unsigned long long& value) {
    if (text.empty()) return false;
    value = 0;
    for (char c : text) {
        if (c < '0' || c > '9' || value > ((std::numeric_limits<unsigned long long>::max)() - (c - '0')) / 10) return false;
        value = value * 10 + static_cast<unsigned>(c - '0');
    }
    return true;
}
bool read_file(const std::filesystem::path& path, std::string& text) {
    std::error_code ec;
    const auto size = std::filesystem::file_size(path, ec);
    if (ec || size > 1024 * 1024) return false;
    std::ifstream in(path, std::ios::binary);
    if (!in) return false;
    text.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
    return !in.bad();
}
}

IniUpdate update_vise_ini(std::string_view text, unsigned long long desired) {
    IniUpdate result{std::string(text), "", false};
    if (desired == 0) { result.error = "invalid VISE source limit"; return result; }
    const std::string nl = newline(text);
    std::string section;
    bool active = true, in_luau = false, found = false;
    std::size_t pos = text.starts_with("\xEF\xBB\xBF") ? 3u : 0u, luau_end = std::string::npos;
    struct Change { std::size_t start, end; };
    std::vector<Change> changes;
    while (pos < text.size()) {
        auto end = text.find('\n', pos);
        if (end == std::string_view::npos) end = text.size();
        auto line = text.substr(pos, end - pos);
        if (!line.empty() && line.back() == '\r') line.remove_suffix(1);
        const auto stripped = trim(line);
        if (!stripped.empty() && stripped[0] == '[') {
            const auto close = stripped.find(']');
            if (close == std::string::npos) { result.error = "malformed VISE INI section"; return result; }
            const auto tail = trim(std::string_view(stripped).substr(close + 1));
            if (!tail.empty() && tail[0] != ';' && tail[0] != '#') {
                result.error = "malformed VISE INI section"; return result;
            }
            section = lower(trim(std::string_view(stripped).substr(1, close - 1)));
            active = section == "vise" || section == "luau";
            if (section == "luau") {
                if (in_luau) { result.error = "duplicate [luau] section"; return result; }
                in_luau = true; luau_end = end == text.size() ? end : end + 1;
            }
        } else {
            if (section == "luau") luau_end = end == text.size() ? end : end + 1;
            const auto equals = line.find('=');
            if (active && equals != std::string_view::npos &&
                lower(trim(line.substr(0, equals))) == "max_source_bytes") {
                found = true;
                auto value_start = equals + 1;
                while (value_start < line.size() && std::isspace(static_cast<unsigned char>(line[value_start]))) ++value_start;
                auto value_end = value_start;
                while (value_end < line.size() && !std::isspace(static_cast<unsigned char>(line[value_end])) &&
                       line[value_end] != ';' && line[value_end] != '#') ++value_end;
                const auto tail = trim(line.substr(value_end));
                if (!tail.empty() && tail[0] != ';' && tail[0] != '#') {
                    result.error = "invalid existing max_source_bytes"; return result;
                }
                unsigned long long current = 0;
                if (!number(line.substr(value_start, value_end - value_start), current)) {
                    result.error = "invalid existing max_source_bytes"; return result;
                }
                if (current < desired) changes.push_back({pos + value_start, pos + value_end});
            }
        }
        pos = end + 1;
    }
    if (!changes.empty()) {
        result.text.clear();
        std::size_t from = 0;
        for (const auto& change : changes) {
            result.text.append(text.substr(from, change.start - from));
            result.text += std::to_string(desired);
            from = change.end;
        }
        result.text.append(text.substr(from));
        result.changed = true;
    }
    if (!found) {
        if (!in_luau) {
            if (!result.text.empty() && result.text.back() != '\n') result.text += nl;
            result.text += "[luau]" + nl + "max_source_bytes = " + std::to_string(desired) + nl;
        } else {
            const auto where = luau_end == std::string::npos ? result.text.size() : luau_end;
            if (where == result.text.size()) {
                if (!result.text.empty() && result.text.back() != '\n') result.text += nl;
                result.text += "max_source_bytes = " + std::to_string(desired) + nl;
            } else {
                result.text.insert(where, "max_source_bytes = " + std::to_string(desired) + nl);
            }
        }
        result.changed = true;
    }
    return result;
}

std::filesystem::path runner_ini(const std::filesystem::path& plugin, const std::filesystem::path& core) {
    return (core.empty() ? plugin.parent_path().parent_path() : core.parent_path()) / "vise.ini";
}

IniWrite write_vise_ini(const std::filesystem::path& path, unsigned long long desired) {
    const auto attrs = GetFileAttributesW(path.c_str());
    if (attrs != INVALID_FILE_ATTRIBUTES && (attrs & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)))
        return {"vise.ini is a directory or link", false};
    if (attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_READONLY))
        return {"vise.ini is read-only", false};
    std::string text;
    if (attrs != INVALID_FILE_ATTRIBUTES) {
        std::error_code ec;
        const auto size = std::filesystem::file_size(path, ec);
        if (ec || size > 1024 * 1024) return {"vise.ini is unreadable or exceeds 1 MiB", false};
        if (!read_file(path, text)) return {"could not read vise.ini", false};
    } else if (GetLastError() != ERROR_FILE_NOT_FOUND) return {"could not inspect vise.ini", false};
    const auto update = update_vise_ini(text, desired);
    if (!update.error.empty()) return {update.error, false};
    if (!update.changed) return {{}, false};
    const auto backup = path.wstring() + L".betterpartner.bak";
    const auto backup_attrs = GetFileAttributesW(backup.c_str());
    if (backup_attrs != INVALID_FILE_ATTRIBUTES && (backup_attrs & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)))
        return {"backup path is a directory or link", false};
    if (attrs != INVALID_FILE_ATTRIBUTES && backup_attrs == INVALID_FILE_ATTRIBUTES &&
        !CopyFileW(path.c_str(), backup.c_str(), TRUE)) return {"could not create vise.ini backup", false};
    const auto prefix = path.wstring() + L".betterpartner.tmp." + std::to_wstring(GetCurrentProcessId()) + L"." +
        std::to_wstring(GetTickCount64());
    std::wstring temp;
    HANDLE file = INVALID_HANDLE_VALUE;
    for (unsigned int i = 0; i < 100; ++i) {
        temp = prefix + L"." + std::to_wstring(i);
        file = CreateFileW(temp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (file != INVALID_HANDLE_VALUE || GetLastError() != ERROR_FILE_EXISTS) break;
    }
    if (file == INVALID_HANDLE_VALUE) return {"could not create temporary vise.ini", false};
    bool ok = true;
    DWORD written = 0;
    if (!WriteFile(file, update.text.data(), static_cast<DWORD>(update.text.size()), &written, nullptr) ||
        written != update.text.size() || !FlushFileBuffers(file)) ok = false;
    CloseHandle(file);
    if (ok && attrs != INVALID_FILE_ATTRIBUTES) {
        PSECURITY_DESCRIPTOR security = nullptr;
        PACL dacl = nullptr;
        auto name = path.wstring();
        const auto status = GetNamedSecurityInfoW(name.data(), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION,
                                                   nullptr, nullptr, &dacl, nullptr, &security);
        if (status != ERROR_SUCCESS) ok = false;
        else {
            ok = SetNamedSecurityInfoW(temp.data(), SE_FILE_OBJECT, DACL_SECURITY_INFORMATION,
                                       nullptr, nullptr, dacl, nullptr) == ERROR_SUCCESS;
            LocalFree(security);
        }
        if (!ok) { DeleteFileW(temp.c_str()); return {"could not preserve vise.ini permissions", false}; }
        std::string current;
        const auto current_attrs = GetFileAttributesW(path.c_str());
        if (current_attrs == INVALID_FILE_ATTRIBUTES || (current_attrs & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
            !read_file(path, current) || current != text) {
            DeleteFileW(temp.c_str());
            return {"vise.ini changed while being updated; retry", false};
        }
    }
    if (ok && attrs != INVALID_FILE_ATTRIBUTES) ok = ReplaceFileW(path.c_str(), temp.c_str(), nullptr, 0, nullptr, nullptr) != 0;
    else if (ok) ok = MoveFileExW(temp.c_str(), path.c_str(), MOVEFILE_WRITE_THROUGH) != 0;
    if (!ok) { DeleteFileW(temp.c_str()); return {"could not atomically replace vise.ini", false}; }
    return {{}, true};
}
}

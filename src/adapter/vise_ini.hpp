// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <filesystem>
#include <string>
#include <string_view>

namespace better_partner {
inline constexpr unsigned long long vise_source_limit = 1048576;
struct IniUpdate {
    std::string text;
    std::string error;
    bool changed = false;
};
struct IniWrite {
    std::string error;
    bool changed = false;
};
IniUpdate update_vise_ini(std::string_view text, unsigned long long desired = vise_source_limit);
IniWrite write_vise_ini(const std::filesystem::path& path, unsigned long long desired = vise_source_limit);
std::filesystem::path runner_ini(const std::filesystem::path& plugin, const std::filesystem::path& core = {});
}

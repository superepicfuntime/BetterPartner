// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <filesystem>
#include <string>
#include <string_view>

namespace better_partner {
inline constexpr std::array<std::string_view, 8> names{
    "prompts", "loot_notice", "loot_diagnostic", "sale_notice", "wheel_hint", "sale_contact", "picker_prompts",
    "raise_vise_source_limit"
};
inline constexpr std::size_t raise_vise_source_limit = 7;
struct Config {
    std::array<bool, names.size()> values{};
    std::string error;
    bool ok = false;
};
Config parse(std::string_view text);
std::string settings_json(const Config& config);
std::string json(const Config& config);
std::filesystem::path config_path(const std::filesystem::path& plugin);
}

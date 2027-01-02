// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <filesystem>
#include <string>
#include <string_view>

namespace better_partner {
inline constexpr std::array<std::string_view, 9> names{
    "prompts", "loot_notice", "loot_diagnostic", "sale_notice", "wheel_hint", "sale_contact", "picker_prompts",
    "raise_vise_source_limit", "vise_ini_notice"
};
inline constexpr std::size_t raise_vise_source_limit = 7;
inline constexpr std::size_t vise_ini_notice = 8;
inline constexpr std::string_view debug_setting = "debug_level";
inline constexpr std::string_view wheel_style_setting = "wheel_icon_style";
struct Config {
    std::array<bool, names.size()> values{};
    std::string debug_level = "off";
    std::string wheel_icon_style = "upstream-original";
    std::string error;
    bool ok = false;
};
class IniReadState {
public:
    bool changed(std::string_view text, bool failed, bool force);
private:
    bool has_text_ = false;
    bool failed_ = false;
    std::string last_text_;
};
std::string read_ini(const std::filesystem::path& path, bool& failed);
Config parse(std::string_view text);
std::string settings_json(const Config& config);
std::string change_json(std::string_view id);
std::string json(const Config& config, std::string_view change_id = {});
std::filesystem::path config_path(const std::filesystem::path& plugin);
}

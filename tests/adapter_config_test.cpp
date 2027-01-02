// SPDX-License-Identifier: GPL-3.0-or-later
#include "config.hpp"
#include "vise_ini.hpp"
#include <filesystem>
#include <fstream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <windows.h>

void check(bool value) { if (!value) throw std::runtime_error("config assertion failed"); }
int main() {
    better_partner::IniReadState reads;
    check(reads.changed("valid", false, false));
    check(!reads.changed("valid", false, false));
    check(reads.changed("valid", false, true));
    check(reads.changed("", true, false));
    check(!reads.changed("", true, false));
    check(reads.changed("", false, false));
    check(!reads.changed("", false, false));
    check(reads.changed("", true, false));
    check(reads.changed("valid", false, false));
    const auto text = "[better_partner]\nprompts=true\nloot_notice=false\nloot_diagnostic=1\n"
                      "sale_notice=yes\nwheel_hint=off\nsale_contact=on\npicker_prompts=0\n";
    const auto parsed = better_partner::parse(text);
    check(parsed.ok && parsed.values[0] && !parsed.values[1] && parsed.values[2] && parsed.values[3] &&
          !parsed.values[4] && parsed.values[5] && !parsed.values[6]);
    check(parsed.values[7]);
    check(parsed.values[8]);
    check(parsed.debug_level == "off");
    check(parsed.wheel_icon_style == "upstream-original");
    check(!better_partner::parse(std::string(text) + "raise_vise_source_limit=false\n").values[7]);
    check(better_partner::parse(std::string("\xEF\xBB\xBF") + text).ok);
    check(better_partner::json(parsed).find("\"sale_contact\":true") != std::string::npos);
    check(better_partner::json(parsed).find("\"debug_level\":\"off\"") != std::string::npos);
    check(better_partner::json(parsed).find("\"wheel_icon_style\":\"upstream-original\"") != std::string::npos);
    check(better_partner::json(parsed).find("\"vise_ini_notice\":true") != std::string::npos);
    check(better_partner::json(parsed, "123:456").find("\"vise_ini_changed\":\"123:456\"") != std::string::npos);
    check(better_partner::change_json("").empty());
    check(!better_partner::parse(std::string(text) + "vise_ini_notice=false\n").values[8]);
    check(better_partner::parse(std::string(text) + "debug_level=errors\n").debug_level == "errors");
    check(better_partner::parse(std::string(text) + "debug_level=2\n").debug_level == "verbose");
    check(better_partner::parse(std::string(text) + "wheel_icon_style=native-muted\n").wheel_icon_style == "native-muted");
    check(better_partner::parse(std::string(text) + "wheel_icon_style=native-neutral\n").wheel_icon_style == "native-neutral");
    check(better_partner::parse(std::string(text) + "wheel_icon_style=upstream-original\n").wheel_icon_style == "upstream-original");
    check(better_partner::parse(std::string(text) + "wheel_icon_style=default\n").wheel_icon_style == "default");
    check(!better_partner::parse(std::string(text) + "wheel_icon_style=arcade\n").ok);
    check(!better_partner::parse(std::string(text) + "debug_level=chatty\n").ok);
    check(!better_partner::parse(std::string(text) + "debug_level=off\ndebug_level=errors\n").ok);
    check(!better_partner::parse("[other]\nprompts=true").ok);
    check(!better_partner::parse("[better_partner]\nprompts=true\nprompts=false").ok);
    check(!better_partner::parse("[better_partner]\nprompts=maybe").ok);
    check(!better_partner::parse("[better_partner]\nunknown=true").ok);
    check(better_partner::config_path(std::filesystem::path("runner") / "plugins" / "BetterPartner.asi") ==
          std::filesystem::path("runner") / "plugins" / "BetterPartner.ini");
    check(better_partner::runner_ini(std::filesystem::path("runner") / "plugins" / "BetterPartner.asi",
          std::filesystem::path("runner") / "vise_core.dll") == std::filesystem::path("runner") / "vise.ini");
    const std::string ini = "[vise]\r\nmax_source_bytes = 256000 ; keep\r\nother = yes\r\n[luau]\r\nmax_source_bytes=1\r\n";
    const auto update = better_partner::update_vise_ini(ini);
    check(update.error.empty() && update.changed);
    check(update.text.find("max_source_bytes = 1048576 ; keep\r\n") != std::string::npos);
    check(update.text.find("max_source_bytes=1048576\r\n") != std::string::npos);
    check(update.text.find("other = yes") != std::string::npos);
    check(!better_partner::update_vise_ini(update.text).changed);
    check(!better_partner::update_vise_ini("[luau]\nmax_source_bytes=2097152\n").changed);
    check(!better_partner::update_vise_ini("[luau]\nmax_source_bytes=bad\n").error.empty());
    check(!better_partner::update_vise_ini("[luau]\nmax_source_bytes=123 garbage\n").error.empty());
    check(better_partner::update_vise_ini("max_source_bytes=1\n[vise]\nother=yes\n").text.find("max_source_bytes=1048576\n") != std::string::npos);
    const auto bom = better_partner::update_vise_ini("\xEF\xBB\xBF[luau]\r\n; keep\r\n");
    check(bom.text.starts_with("\xEF\xBB\xBF[luau]\r\n; keep\r\nmax_source_bytes = 1048576\r\n"));
    check(!better_partner::update_vise_ini("[luau]\nmax_source_bytes=1\n[luau]\n").error.empty());
    check(better_partner::update_vise_ini("[other]\nmax_source_bytes=1\n").text.find("[luau]\nmax_source_bytes = 1048576") != std::string::npos);
    const auto temp = std::filesystem::temp_directory_path() / ("better-partner-ini-" + std::to_string(GetCurrentProcessId()));
    std::filesystem::create_directories(temp);
    const auto config = temp / "BetterPartner.ini";
    bool failed = false;
    check(better_partner::read_ini(config, failed).empty() && failed);
    { std::ofstream file(config, std::ios::binary); file << std::string(16 * 1024, 'x'); }
    check(better_partner::read_ini(config, failed).size() == 16 * 1024 && !failed);
    { std::ofstream file(config, std::ios::binary); file << std::string(16 * 1024 + 20, 'x'); }
    check(better_partner::read_ini(config, failed).size() == 16 * 1024 + 1 && failed);
    { std::ofstream file(config, std::ios::binary | std::ios::trunc); }
    check(better_partner::read_ini(config, failed).empty() && !failed);
    const auto target = temp / "vise.ini";
    { std::ofstream file(target, std::ios::binary); file << ini; }
    const auto written = better_partner::write_vise_ini(target);
    check(written.error.empty() && written.changed);
    check(std::filesystem::exists(temp / "vise.ini.betterpartner.bak"));
    { std::ifstream file(temp / "vise.ini.betterpartner.bak", std::ios::binary);
      check(std::string(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()) == ini); }
    const auto again = better_partner::write_vise_ini(target);
    check(again.error.empty() && !again.changed);
    std::filesystem::remove(target);
    const auto missing = better_partner::write_vise_ini(target);
    check(missing.error.empty() && missing.changed);
    std::filesystem::remove_all(temp);
    return 0;
}

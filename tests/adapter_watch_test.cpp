// SPDX-License-Identifier: GPL-3.0-or-later
#include "ini_watch.hpp"
#include <fstream>
#include <stdexcept>
#include <string>

namespace {
void check(bool value) { if (!value) throw std::runtime_error("INI watcher assertion failed"); }
bool wait_for(better_partner::IniWatch& watch) {
    for (int i = 0; i < 100; ++i) {
        if (watch.poll(0).notified) return true;
        Sleep(10);
    }
    return false;
}
void drain(better_partner::IniWatch& watch) {
    for (int i = 0; i < 10; ++i) {
        watch.poll(0);
        Sleep(10);
    }
}
void write(const std::filesystem::path& path, std::string_view value) {
    std::ofstream file(path, std::ios::binary | std::ios::trunc);
    file << value;
}
}

int main() {
    const auto root = std::filesystem::temp_directory_path() /
        ("better-partner-watch-" + std::to_string(GetCurrentProcessId()));
    std::filesystem::create_directories(root);
    const auto dir = root / "plugins";
    const auto ini = dir / "BetterPartner.ini";
    std::filesystem::create_directories(dir);
    write(ini, "initial");
    {
        better_partner::IniWatch watch;
        check(watch.open(dir));
        check(watch.error() == 0);
        check(!watch.poll(0).notified);
        check(!watch.poll(1.5).periodic);
        write(ini, "changed");
        check(wait_for(watch));
        check(!watch.poll(0).ready);
        drain(watch);
        check(!watch.poll(0).notified);
        const auto temp = dir / "BetterPartner.ini.tmp";
        write(temp, "replacement");
        check(wait_for(watch));
        drain(watch);
        std::filesystem::rename(temp, ini);
        check(wait_for(watch));
        drain(watch);
        std::filesystem::remove(ini);
        check(wait_for(watch));
        drain(watch);
        write(ini, "restored");
        check(wait_for(watch));
        check(watch.poll(0.5).periodic);
        check(!watch.poll(1.0).periodic);
        check(watch.poll(1.0).periodic);
        watch.close();
        check(watch.poll(2.0).periodic);
        check(watch.error() == 0);
    }
    {
        better_partner::IniWatch watch;
        check(watch.open(dir));
        write(ini, "settle");
        check(wait_for(watch));
        drain(watch);
        check(!watch.poll(0.05).ready);
        write(ini, "settle again");
        check(wait_for(watch));
        drain(watch);
        check(!watch.poll(0.05).ready);
        check(watch.poll(0.05).ready);
        check(!watch.poll(0).ready);
        check(watch.poll(2.0).ready);
        write(ini, "pending");
        check(wait_for(watch));
        watch.close();
        check(!watch.poll(0).ready);
    }
    {
        better_partner::IniWatch watch;
        const auto missing = root / "missing";
        check(!watch.open(missing));
        check(watch.error() != 0);
        check(watch.poll(2.0).periodic);
        check(watch.error() != 0);
        std::filesystem::create_directories(missing);
        check(watch.poll(2.0).periodic);
        check(watch.error() == 0);
        write(missing / "BetterPartner.ini", "created");
        check(wait_for(watch));
    }
    {
        better_partner::IniWatch watch;
        check(watch.open(dir));
        check(!watch.poll(1.95).periodic);
        write(ini, "boundary");
        check(wait_for(watch));
        const auto boundary = watch.poll(0.05);
        check(boundary.periodic && !boundary.ready);
        check(watch.poll(0.05).ready);
    }
    std::filesystem::remove_all(root);
}

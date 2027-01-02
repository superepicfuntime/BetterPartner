// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <filesystem>
#include <windows.h>

namespace better_partner {
class IniWatch {
public:
    struct Tick { bool notified = false; bool periodic = false; bool ready = false; };
    IniWatch() = default;
    ~IniWatch();
    IniWatch(const IniWatch&) = delete;
    IniWatch& operator=(const IniWatch&) = delete;
    bool open(const std::filesystem::path& directory);
    Tick poll(double dt);
    DWORD error() const { return error_; }
    void close();
private:
    void failed();
    std::filesystem::path directory_;
    HANDLE handle_ = INVALID_HANDLE_VALUE;
    double elapsed_ = 0;
    double pending_ = 0;
    bool notified_ = false;
    DWORD error_ = 0;
};
}

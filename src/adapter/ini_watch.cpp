// SPDX-License-Identifier: GPL-3.0-or-later
#include "ini_watch.hpp"

namespace better_partner {
namespace {
constexpr double interval = 2.0;
constexpr double settle = 0.1;
}
IniWatch::~IniWatch() { close(); }

void IniWatch::close() {
    if (handle_ != INVALID_HANDLE_VALUE) FindCloseChangeNotification(handle_);
    handle_ = INVALID_HANDLE_VALUE;
    elapsed_ = 0;
    pending_ = 0;
    notified_ = false;
}

void IniWatch::failed() {
    error_ = GetLastError();
    if (!error_) error_ = ERROR_GEN_FAILURE;
    close();
}

bool IniWatch::open(const std::filesystem::path& directory) {
    close();
    directory_ = directory;
    error_ = 0;
    if (directory_.empty()) return false;
    handle_ = FindFirstChangeNotificationW(directory_.c_str(), FALSE,
        FILE_NOTIFY_CHANGE_FILE_NAME | FILE_NOTIFY_CHANGE_SIZE | FILE_NOTIFY_CHANGE_LAST_WRITE);
    if (handle_ == INVALID_HANDLE_VALUE) { failed(); return false; }
    return true;
}

IniWatch::Tick IniWatch::poll(double dt) {
    Tick result;
    elapsed_ += dt;
    if (elapsed_ >= interval) {
        elapsed_ = 0;
        result.periodic = true;
        if (!directory_.empty() && handle_ != INVALID_HANDLE_VALUE) {
            std::error_code error;
            const auto exists = std::filesystem::exists(directory_, error);
            if (!exists) close();
        }
        if (handle_ == INVALID_HANDLE_VALUE && !directory_.empty()) open(directory_);
    }
    if (handle_ == INVALID_HANDLE_VALUE) return result;
    const auto status = WaitForSingleObject(handle_, 0);
    if (status == WAIT_OBJECT_0) {
        result.notified = true;
        pending_ = 0;
        notified_ = true;
        if (!FindNextChangeNotification(handle_)) {
            result.ready = true;
            failed();
        }
    } else if (status == WAIT_FAILED) {
        result.ready = notified_;
        failed();
    }
    if (notified_ && !result.ready) {
        pending_ += dt;
        if (pending_ >= settle) {
            result.ready = true;
            pending_ = 0;
            notified_ = false;
        }
    }
    if (result.periodic && !notified_) result.ready = true;
    return result;
}
}

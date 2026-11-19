#pragma once

#include <chrono>
#include <mutex>

namespace zhongnan {

using Clock = std::chrono::steady_clock;

// The database takes this gate immediately before starting a mutation.
class RequestControl {
public:
    explicit RequestControl(Clock::time_point deadline) : deadline_(deadline) {}
    Clock::time_point deadline() const { return deadline_; }

    bool expired() const {
        std::lock_guard<std::mutex> lock(mutex_);
        return cancelled_ || Clock::now() >= deadline_;
    }

    bool begin_commit() {
        std::lock_guard<std::mutex> lock(mutex_);
        if (cancelled_ || Clock::now() >= deadline_) return false;
        committing_ = true;
        return true;
    }

    void cancel() {
        std::lock_guard<std::mutex> lock(mutex_);
        if (!committing_) cancelled_ = true;
    }

private:
    const Clock::time_point deadline_;
    mutable std::mutex mutex_;
    bool cancelled_ = false;
    bool committing_ = false;
};

}  // namespace zhongnan

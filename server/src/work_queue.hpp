#pragma once

#include <condition_variable>
#include <cstddef>
#include <deque>
#include <functional>
#include <mutex>
#include <thread>
#include <vector>

namespace zhongnan {

using Task = std::function<void()>;

class WorkQueue {
public:
    WorkQueue(std::size_t capacity, unsigned thread_count) : capacity_(capacity) {
        try {
            for (unsigned i = 0; i < thread_count; ++i) {
                threads_.emplace_back([this] { work(); });
            }
        } catch (...) {
            stop();
            throw;
        }
    }

    ~WorkQueue() { stop(); }
    WorkQueue(const WorkQueue&) = delete;
    WorkQueue& operator=(const WorkQueue&) = delete;

    bool push(Task task) {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            if (stopped_ || tasks_.size() >= capacity_) return false;
            tasks_.push_back(std::move(task));
        }
        available_.notify_one();
        return true;
    }

    void stop() {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            stopped_ = true;
        }
        available_.notify_all();
        for (auto& thread : threads_) thread.join();
        threads_.clear();
    }

private:
    void work() {
        for (;;) {
            Task task;
            {
                std::unique_lock<std::mutex> lock(mutex_);
                available_.wait(lock, [this] { return stopped_ || !tasks_.empty(); });
                if (tasks_.empty()) return;
                task = std::move(tasks_.front());
                tasks_.pop_front();
            }
            task();
        }
    }

    const std::size_t capacity_;
    std::mutex mutex_;
    std::condition_variable available_;
    std::deque<Task> tasks_;
    std::vector<std::thread> threads_;
    bool stopped_ = false;
};

}  // namespace zhongnan

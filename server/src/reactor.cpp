#include "reactor.hpp"

#include <arpa/inet.h>
#include <pthread.h>
#include <signal.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/signalfd.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <cstring>
#include <iostream>
#include <set>
#include <system_error>
#include <utility>

namespace zhongnan {
namespace {
using namespace std::chrono_literals;
constexpr std::size_t max_frame = 64 * 1024;
constexpr std::size_t max_output = 128 * 1024;
constexpr std::size_t max_connections = 512;
constexpr std::size_t max_in_flight = 16;
constexpr std::size_t max_jobs = 128;
constexpr auto idle_timeout = 30s;
constexpr auto request_timeout = 3s;
constexpr std::uint64_t listener_key = 1;
constexpr std::uint64_t wakeup_key = 2;
constexpr std::uint64_t shutdown_key = 3;

[[noreturn]] void system_failure(const char* operation) {
    throw std::system_error(errno, std::generic_category(), operation);
}

class Fd {
public:
    explicit Fd(int fd) : fd_(fd) {
        if (fd < 0) system_failure("open descriptor");
    }
    ~Fd() { if (fd_ >= 0) close(fd_); }
    Fd(Fd&& other) noexcept : fd_(std::exchange(other.fd_, -1)) {}
    Fd(const Fd&) = delete;
    Fd& operator=(const Fd&) = delete;
    int get() const { return fd_; }

private:
    int fd_;
};

sigset_t shutdown_signals() {
    sigset_t mask;
    sigemptyset(&mask);
    sigaddset(&mask, SIGINT);
    sigaddset(&mask, SIGTERM);
    return mask;
}

Fd make_signal_fd() {
    auto mask = shutdown_signals();
    return Fd(signalfd(-1, &mask, SFD_NONBLOCK | SFD_CLOEXEC));
}

Fd make_listener(std::uint16_t port) {
    Fd listener(socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0));
    int enabled = 1;
    if (setsockopt(listener.get(), SOL_SOCKET, SO_REUSEADDR, &enabled, sizeof(enabled)) < 0) {
        system_failure("set SO_REUSEADDR");
    }
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    address.sin_port = htons(port);
    if (bind(listener.get(), reinterpret_cast<const sockaddr*>(&address), sizeof(address)) < 0 ||
        listen(listener.get(), 128) < 0) {
        system_failure("start game listener");
    }
    return listener;
}

std::string encode_frame(const Json& message) {
    const auto payload = message.dump(-1, ' ', false, Json::error_handler_t::replace);
    const auto size = htonl(static_cast<std::uint32_t>(payload.size()));
    std::string frame(reinterpret_cast<const char*>(&size), sizeof(size));
    frame.append(payload);
    return frame;
}

Json decode_frame(const char* input, std::size_t size) {
    // Cap nesting before constructing deeply recursive objects.
    struct TooDeep {};
    try {
        return Json::parse(input, input + size, [](int depth, auto, auto&) {
            if (depth > 12) throw TooDeep{};
            return true;
        }, false);
    } catch (const TooDeep&) {
        return Json(nullptr);
    }
}
}  // namespace

Json error(std::string code) { return {{"ok", false}, {"error", std::move(code)}}; }
Json success() { return {{"ok", true}}; }

void block_shutdown_signals() {
    auto mask = shutdown_signals();
    const int status = pthread_sigmask(SIG_BLOCK, &mask, nullptr);
    if (status != 0) throw std::system_error(status, std::generic_category(), "block signals");
}

struct Reactor::Impl {
    struct Connection {
        explicit Connection(Fd fd) : socket(std::move(fd)) {}
        Fd socket;
        std::string input;
        std::string output;
        std::size_t sent = 0;
        std::optional<std::int64_t> player;
        bool opening_session = false;
        std::unordered_map<std::string, std::shared_ptr<const Request>> pending;
        Clock::time_point idle = Clock::now() + idle_timeout;
        Clock::time_point alarm{};
    };

    Impl(std::uint16_t port, std::chrono::milliseconds chat_timeout, RequestHandler handler)
        : listener(make_listener(port)), handler(std::move(handler)), chat_timeout(chat_timeout) {
        watch(listener->get(), listener_key, EPOLLIN, EPOLL_CTL_ADD);
        watch(wakeup.get(), wakeup_key, EPOLLIN, EPOLL_CTL_ADD);
        watch(signals.get(), shutdown_key, EPOLLIN, EPOLL_CTL_ADD);
    }

    void watch(int fd, std::uint64_t key, std::uint32_t events, int operation) {
        epoll_event event{};
        event.events = events;
        event.data.u64 = key;
        if (epoll_ctl(poller.get(), operation, fd, &event) < 0) system_failure("epoll_ctl");
    }

    void arm(std::uint64_t key, Connection& connection) {
        timers.erase({connection.alarm, key});
        connection.alarm = connection.idle;
        for (const auto& entry : connection.pending) {
            connection.alarm = std::min(connection.alarm, entry.second->control->deadline());
        }
        timers.emplace(connection.alarm, key);
    }

    void disconnect(std::uint64_t key) {
        auto found = connections.find(key);
        if (found == connections.end()) return;
        auto& connection = found->second;
        for (const auto& entry : connection.pending) entry.second->control->cancel();
        timers.erase({connection.alarm, key});
        // Closing the sole descriptor also removes its epoll registration.
        connections.erase(found);
    }

    void send_response(std::uint64_t key, Json reply) {
        auto found = connections.find(key);
        if (found == connections.end()) return;
        auto& connection = found->second;
        auto frame = encode_frame(reply);
        if (frame.size() > max_frame + 4 || frame.size() + connection.output.size() - connection.sent > max_output) {
            disconnect(key);
            return;
        }
        if (connection.sent != 0) {
            connection.output.erase(0, connection.sent);
            connection.sent = 0;
        }
        const bool was_empty = connection.output.empty();
        connection.output.append(frame);
        if (was_empty) {
            watch(connection.socket.get(), key, EPOLLIN | EPOLLOUT | EPOLLRDHUP, EPOLL_CTL_MOD);
        }
    }

    void accept_ready() {
        for (unsigned i = 0; i < 32; ++i) {
            const int fd = accept4(listener->get(), nullptr, nullptr, SOCK_NONBLOCK | SOCK_CLOEXEC);
            if (fd < 0) {
                if (errno == EINTR || errno == ECONNABORTED) continue;
                if (errno == EAGAIN || errno == EWOULDBLOCK) return;
                system_failure("accept");
            }
            Fd client(fd);
            if (connections.size() >= max_connections) continue;
            const auto key = next_connection++;
            auto entry = connections.try_emplace(key, std::move(client)).first;
            watch(fd, key, EPOLLIN | EPOLLRDHUP, EPOLL_CTL_ADD);
            arm(key, entry->second);
        }
    }

    void dispatch(std::uint64_t key, Json message) {
        if (!message.is_object() || !message.contains("id") || !message["id"].is_string() ||
            !message.contains("op") || !message["op"].is_string()) {
            send_response(key, error("invalid_request"));
            return;
        }
        auto id = message["id"].get<std::string>();
        auto op = message["op"].get<std::string>();
        if (id.empty() || id.size() > 64 || id.find('\0') != std::string::npos) {
            send_response(key, error("invalid_request"));
            return;
        }
        auto& connection = connections.at(key);
        if (connection.pending.count(id) != 0) {
            // The original request owns this correlation ID until completion.
            return;
        }
        if (connection.pending.size() >= max_in_flight || connection.opening_session || !listener) {
            auto response = error("busy");
            response["id"] = id;
            send_response(key, std::move(response));
            return;
        }
        const auto budget = op == "chat" ? chat_timeout : request_timeout;
        message.erase("id");
        message.erase("op");
        auto request = std::make_shared<const Request>(Request{
            key, std::move(id), std::move(op), connection.player,
            std::move(message), std::make_shared<RequestControl>(Clock::now() + budget)});
        connection.pending.emplace(request->id, request);
        connection.opening_session = request->op == "guest";
        arm(key, connection);
        handler(std::move(request));
    }

    void read_ready(std::uint64_t key) {
        std::array<char, 8192> buffer{};
        auto& connection = connections.at(key);
        const auto count = recv(connection.socket.get(), buffer.data(), buffer.size(), 0);
        if (count <= 0) {
            if (count == 0 || (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR)) disconnect(key);
            return;
        }
        connection.idle = Clock::now() + idle_timeout;
        connection.input.append(buffer.data(), static_cast<std::size_t>(count));
        std::size_t consumed = 0;
        while (connection.input.size() - consumed >= 4) {
            std::uint32_t size;
            std::memcpy(&size, connection.input.data() + consumed, sizeof(size));
            size = ntohl(size);
            if (size == 0 || size > max_frame) {
                disconnect(key);
                return;
            }
            if (connection.input.size() - consumed < 4 + size) break;
            auto message = decode_frame(connection.input.data() + consumed + 4, size);
            consumed += 4 + size;
            dispatch(key, std::move(message));
            if (!connections.count(key)) return;
        }
        connection.input.erase(0, consumed);
        arm(key, connection);
    }

    void write_ready(std::uint64_t key) {
        auto& connection = connections.at(key);
        const auto size = connection.output.size() - connection.sent;
        const auto count = send(connection.socket.get(), connection.output.data() + connection.sent, size, MSG_NOSIGNAL);
        if (count > 0) {
            connection.sent += static_cast<std::size_t>(count);
            if (connection.sent == connection.output.size()) {
                connection.output.clear();
                connection.sent = 0;
                watch(connection.socket.get(), key, EPOLLIN | EPOLLRDHUP, EPOLL_CTL_MOD);
            }
        } else if (count < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) {
            disconnect(key);
        }
    }

    bool pending(const Request& request) const {
        const auto connection = connections.find(request.connection);
        if (connection == connections.end()) return false;
        const auto entry = connection->second.pending.find(request.id);
        return entry != connection->second.pending.end() && entry->second->control == request.control;
    }

    void finish(const Request& request, Json response, std::optional<std::int64_t> bind) {
        if (!pending(request)) return;
        auto& connection = connections.at(request.connection);
        connection.pending.erase(request.id);
        if (request.op == "guest") {
            connection.opening_session = false;
            if (bind && !request.control->expired()) connection.player = bind;
        }
        if (request.control->expired()) response = error("request_timeout");
        arm(request.connection, connection);
        response["id"] = request.id;
        send_response(request.connection, std::move(response));
    }

    void expire() {
        const auto now = Clock::now();
        while (!timers.empty() && timers.begin()->first <= now) {
            const auto key = timers.begin()->second;
            auto& connection = connections.at(key);
            if (connection.idle <= now) {
                disconnect(key);
                continue;
            }
            std::vector<std::shared_ptr<const Request>> expired;
            for (const auto& entry : connection.pending) {
                if (entry.second->control->deadline() <= now) expired.push_back(entry.second);
            }
            for (const auto& request : expired) {
                request->control->cancel();
                finish(*request, error("request_timeout"), {});
            }
        }
    }

    void post(Task task) {
        {
            std::lock_guard<std::mutex> lock(completions_lock);
            completions.push_back(std::move(task));
        }
        const std::uint64_t increment = 1;
        while (write(wakeup.get(), &increment, sizeof(increment)) < 0 && errno == EINTR) {}
    }

    void drain() {
        std::uint64_t count;
        while (read(wakeup.get(), &count, sizeof(count)) < 0 && errno == EINTR) {}
        std::deque<Task> ready;
        {
            std::lock_guard<std::mutex> lock(completions_lock);
            ready.swap(completions);
        }
        for (auto& completion : ready) completion();
    }

    void run() {
        std::array<epoll_event, 64> events{};
        while (true) {
            expire();
            if (!listener && (jobs == 0 || Clock::now() >= shutdown_deadline)) {
                const bool buffered = std::any_of(connections.begin(), connections.end(),
                    [](const auto& entry) { return !entry.second.output.empty(); });
                if (!buffered || Clock::now() >= shutdown_deadline) break;
            }
            auto deadline = listener ? Clock::now() + 1s : shutdown_deadline;
            if (!timers.empty()) deadline = std::min(deadline, timers.begin()->first);
            const auto remaining = std::chrono::ceil<std::chrono::milliseconds>(deadline - Clock::now()).count();
            const int count = epoll_wait(poller.get(), events.data(), events.size(), std::max(0L, remaining));
            if (count < 0) {
                if (errno == EINTR) continue;
                system_failure("epoll_wait");
            }
            for (int i = 0; i < count; ++i) {
                const auto key = events[static_cast<std::size_t>(i)].data.u64;
                const auto flags = events[static_cast<std::size_t>(i)].events;
                if (key == listener_key) {
                    if (listener) accept_ready();
                } else if (key == wakeup_key) {
                    drain();
                } else if (key == shutdown_key) {
                    signalfd_siginfo signal{};
                    const auto bytes = read(signals.get(), &signal, sizeof(signal));
                    if (bytes == sizeof(signal) && listener) {
                        listener.reset();
                        shutdown_deadline = Clock::now() + std::max(chat_timeout, std::chrono::milliseconds(3000)) + 1s;
                    }
                } else if (connections.count(key)) {
                    if (flags & (EPOLLERR | EPOLLHUP | EPOLLRDHUP)) {
                        disconnect(key);
                        continue;
                    }
                    if (flags & EPOLLIN) read_ready(key);
                    if ((flags & EPOLLOUT) && connections.count(key)) write_ready(key);
                }
            }
        }
    }

    Fd poller{epoll_create1(EPOLL_CLOEXEC)};
    Fd wakeup{eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC)};
    Fd signals{make_signal_fd()};
    std::optional<Fd> listener;
    RequestHandler handler;
    const std::chrono::milliseconds chat_timeout;
    std::uint64_t next_connection = 4;
    std::unordered_map<std::uint64_t, Connection> connections;
    std::set<std::pair<Clock::time_point, std::uint64_t>> timers;
    std::size_t jobs = 0;
    Clock::time_point shutdown_deadline{};
    std::mutex completions_lock;
    std::deque<Task> completions;
};

Reactor::Reactor(std::uint16_t port, std::chrono::milliseconds chat_timeout, RequestHandler handler)
    : impl_(std::make_unique<Impl>(port, chat_timeout, std::move(handler))) {}
Reactor::~Reactor() {
    while (!impl_->connections.empty()) impl_->disconnect(impl_->connections.begin()->first);
}

void Reactor::run() {
    auto close_all = [this] {
        while (!impl_->connections.empty()) impl_->disconnect(impl_->connections.begin()->first);
    };
    try {
        impl_->run();
    } catch (...) {
        close_all();
        throw;
    }
    close_all();
}

bool Reactor::reserve_job() {
    if (impl_->jobs >= max_jobs) return false;
    ++impl_->jobs;
    return true;
}

void Reactor::release_job() { --impl_->jobs; }
void Reactor::post(Task completion) { impl_->post(std::move(completion)); }
bool Reactor::is_pending(const Request& request) const { return impl_->pending(request); }

void Reactor::finish(const Request& request, Json reply, std::optional<std::int64_t> bind) {
    impl_->finish(request, std::move(reply), bind);
}

}  // namespace zhongnan

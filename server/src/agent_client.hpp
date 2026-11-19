#pragma once

#include <chrono>
#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace zhongnan {

struct AgentToolResult {
    std::string name;
    bool success;
    std::string detail;
};

struct AgentTurn {
    std::string request_id;
    std::string npc;
    std::string quest_state;
    std::string message;
    std::vector<std::string> history;
    std::optional<AgentToolResult> tool_result;
};

struct AgentDecision {
    enum class Kind {
        reply,
        get_training_status,
        request_trial_token,
        unavailable,
        timeout,
        invalid,
    };

    Kind kind;
    std::string reply;
};

class AgentClient {
public:
    explicit AgentClient(std::uint16_t port);
    ~AgentClient();

    AgentDecision decide(const AgentTurn& turn, std::chrono::milliseconds timeout) const;

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

}  // namespace zhongnan

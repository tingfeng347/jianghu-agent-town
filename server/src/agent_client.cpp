#include "agent_client.hpp"

#include <grpcpp/grpcpp.h>
#include "agent.grpc.pb.h"

namespace zhongnan {
namespace {

using Kind = AgentDecision::Kind;
namespace wire = agent::v1;

std::shared_ptr<grpc::Channel> loopback_channel(std::uint16_t port) {
    grpc::ChannelArguments arguments;
    arguments.SetInt(GRPC_ARG_ENABLE_HTTP_PROXY, 0);
    arguments.SetMaxReceiveMessageSize(4096);
    arguments.SetMaxSendMessageSize(10 * 1024);
    return grpc::CreateCustomChannel("127.0.0.1:" + std::to_string(port),
                                     grpc::InsecureChannelCredentials(), arguments);
}

wire::Tool tool_for(const std::string& name) {
    if (name == "get_training_status") return wire::GET_TRAINING_STATUS;
    if (name == "request_trial_token") return wire::REQUEST_TRIAL_TOKEN;
    return wire::TOOL_UNSPECIFIED;
}

AgentDecision read_decision(const wire::AgentDecision& response, const AgentTurn& turn) {
    if (response.request_id() != turn.request_id) return {Kind::invalid, {}};
    switch (response.action_case()) {
    case wire::AgentDecision::kReply:
        if (!response.reply().empty() && response.reply().size() <= 1024 &&
            response.reply().find(char{0}) == std::string::npos) {
            return {Kind::reply, response.reply()};
        }
        break;
    case wire::AgentDecision::kTool:
        if (turn.tool_result) break;
        if (response.tool() == wire::GET_TRAINING_STATUS) return {Kind::get_training_status, {}};
        if (response.tool() == wire::REQUEST_TRIAL_TOKEN) return {Kind::request_trial_token, {}};
        break;
    default:
        break;
    }
    return {Kind::invalid, {}};
}

}  // namespace

struct AgentClient::Impl {
    explicit Impl(std::uint16_t port) : stub(wire::AgentService::NewStub(loopback_channel(port))) {}

    std::unique_ptr<wire::AgentService::Stub> stub;
};

AgentClient::AgentClient(std::uint16_t port) : impl_(std::make_unique<Impl>(port)) {}
AgentClient::~AgentClient() = default;

AgentDecision AgentClient::decide(const AgentTurn& turn, std::chrono::milliseconds timeout) const {
    if (timeout <= std::chrono::milliseconds::zero()) return {Kind::timeout, {}};

    wire::AgentTurn request;
    request.set_request_id(turn.request_id);
    request.set_npc(turn.npc);
    request.set_quest_state(turn.quest_state);
    request.set_message(turn.message);
    for (const auto& entry : turn.history) request.add_history(entry);
    if (turn.tool_result) {
        const auto tool = tool_for(turn.tool_result->name);
        if (tool == wire::TOOL_UNSPECIFIED) return {Kind::invalid, {}};
        auto* result = request.mutable_tool_result();
        result->set_tool(tool);
        result->set_success(turn.tool_result->success);
        result->set_detail(turn.tool_result->detail);
    }

    grpc::ClientContext context;
    context.set_deadline(std::chrono::system_clock::now() + timeout);
    wire::AgentDecision response;
    const auto status = impl_->stub->DecideNextAction(&context, request, &response);
    if (status.ok()) return read_decision(response, turn);
    switch (status.error_code()) {
    case grpc::StatusCode::DEADLINE_EXCEEDED:
        return {Kind::timeout, {}};
    case grpc::StatusCode::INVALID_ARGUMENT:
        return {Kind::invalid, {}};
    default:
        return {Kind::unavailable, {}};
    }
}

}  // namespace zhongnan

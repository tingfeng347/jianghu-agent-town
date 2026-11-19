#pragma once

#include <cstdint>
#include <memory>
#include <optional>
#include <string>

#include <nlohmann/json.hpp>

struct sqlite3;

namespace zhongnan {

using Json = nlohmann::json;
class RequestControl;

// Owned by the database worker. All methods run on that worker.
class Quest {
public:
    explicit Quest(const char* path);
    ~Quest();

    Json guest(RequestControl* control = nullptr);
    std::optional<std::int64_t> resume(const std::string& token);
    Json state(std::int64_t player);
    Json memory(std::int64_t player, const std::string& npc);
    bool record_probe(const std::string& id, const std::string& reply, RequestControl* control = nullptr);

    std::optional<Json> replay(std::int64_t player, const std::string& id, const std::string& op,
                               const Json& input);
    Json perform(std::int64_t player, const std::string& id, const std::string& op,
                 const Json& input, RequestControl* control = nullptr);
    Json chat_tool(std::int64_t player, const std::string& id, const Json& input,
                   const std::string& tool, RequestControl* control = nullptr);
    Json finish_chat(std::int64_t player, const std::string& id, const Json& input,
                     const Json& response, RequestControl* control = nullptr);

private:
    struct DatabaseCloser {
        void operator()(sqlite3* database) const noexcept;
    };
    std::unique_ptr<sqlite3, DatabaseCloser> database_;
};

}  // namespace zhongnan

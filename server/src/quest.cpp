#include "quest.hpp"
#include "request_control.hpp"

#include <sqlite3.h>
#if defined(_WIN32)
#include <windows.h>
#include <bcrypt.h>
#elif defined(__APPLE__)
#include <stdlib.h>
#else
#include <sys/random.h>
#endif

#include <array>
#include <cerrno>
#include <stdexcept>
#include <system_error>

namespace zhongnan {
namespace {

constexpr int untrained = 0;
constexpr int taught = 1;
constexpr int qualified = 2;
constexpr int permit_issued = 3;
constexpr int tomb_verified = 4;
constexpr int memory_limit = 4;
constexpr std::array<const char*, 5> stages{
    "untrained", "taught", "qualified", "permit_issued", "tomb_verified"
};

Json error(const char* code) {
    return {{"ok", false}, {"error", code}};
}

bool admit(RequestControl* control) {
    return control == nullptr || control->begin_commit();
}

[[noreturn]] void sqlite_failure(sqlite3* database) {
    throw std::runtime_error(sqlite3_errmsg(database));
}

void execute(sqlite3* database, const char* sql) {
    if (sqlite3_exec(database, sql, nullptr, nullptr, nullptr) != SQLITE_OK) sqlite_failure(database);
}

class Transaction {
public:
    explicit Transaction(sqlite3* database) : database_(database) {
        execute(database_, "BEGIN IMMEDIATE");
    }

    ~Transaction() {
        if (!committed_) sqlite3_exec(database_, "ROLLBACK", nullptr, nullptr, nullptr);
    }

    void commit() {
        execute(database_, "COMMIT");
        committed_ = true;
    }

    Transaction(const Transaction&) = delete;
    Transaction& operator=(const Transaction&) = delete;

private:
    sqlite3* database_;
    bool committed_ = false;
};

class Statement {
public:
    Statement(sqlite3* database, const char* sql) : database_(database) {
        if (sqlite3_prepare_v2(database_, sql, -1, &statement_, nullptr) != SQLITE_OK) {
            sqlite_failure(database_);
        }
    }

    ~Statement() { sqlite3_finalize(statement_); }
    Statement(const Statement&) = delete;
    Statement& operator=(const Statement&) = delete;

    void bind(int index, std::int64_t value) {
        if (sqlite3_bind_int64(statement_, index, value) != SQLITE_OK) sqlite_failure(database_);
    }

    void bind(int index, const std::string& value) {
        if (sqlite3_bind_text64(statement_, index, value.data(), value.size(),
                                SQLITE_TRANSIENT, SQLITE_UTF8) != SQLITE_OK) {
            sqlite_failure(database_);
        }
    }

    bool row() {
        const auto result = sqlite3_step(statement_);
        if (result == SQLITE_ROW) return true;
        if (result != SQLITE_DONE) sqlite_failure(database_);
        return false;
    }

    void write() {
        if (sqlite3_step(statement_) != SQLITE_DONE) sqlite_failure(database_);
    }

    std::int64_t integer(int index) const { return sqlite3_column_int64(statement_, index); }

    std::string text(int index) const {
        const auto* value = sqlite3_column_text(statement_, index);
        if (value == nullptr) return {};
        return {reinterpret_cast<const char*>(value),
                static_cast<std::size_t>(sqlite3_column_bytes(statement_, index))};
    }

private:
    sqlite3* database_;
    sqlite3_stmt* statement_ = nullptr;
};

std::string make_token() {
    std::array<unsigned char, 16> bytes{};
#if defined(_WIN32)
    if (BCryptGenRandom(nullptr, bytes.data(), static_cast<ULONG>(bytes.size()),
                        BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
        throw std::runtime_error("BCryptGenRandom failed");
    }
#elif defined(__APPLE__)
    arc4random_buf(bytes.data(), bytes.size());
#else
    std::size_t offset = 0;
    while (offset < bytes.size()) {
        const auto count = getrandom(bytes.data() + offset, bytes.size() - offset, 0);
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) throw std::system_error(errno, std::generic_category(), "getrandom");
        if (count == 0) throw std::runtime_error("getrandom returned no bytes");
        offset += static_cast<std::size_t>(count);
    }

#endif
    constexpr char digits[] = "0123456789abcdef";
    std::string token;
    token.reserve(bytes.size() * 2);
    for (const auto byte : bytes) {
        token += digits[byte >> 4];
        token += digits[byte & 15];
    }
    return token;
}

struct Player {
    int stage;
    std::string permit;
};

std::optional<Player> load_player(sqlite3* database, std::int64_t player) {
    Statement query(database, "SELECT stage, permit FROM quest_players WHERE id = ?");
    query.bind(1, player);
    if (!query.row()) return std::nullopt;
    return Player{static_cast<int>(query.integer(0)), query.text(1)};
}

Json state_reply(const Player& player, bool include_permit) {
    Json response = {{"ok", true}, {"stage", stages.at(player.stage)}};
    if (include_permit && !player.permit.empty()) response["permit"] = player.permit;
    return response;
}

void change_stage(sqlite3* database, std::int64_t id, Player& player, int next) {
    Statement update(database, "UPDATE quest_players SET stage = ? WHERE id = ? AND stage = ?");
    update.bind(1, next);
    update.bind(2, id);
    update.bind(3, player.stage);
    update.write();
    if (sqlite3_changes(database) != 1) throw std::runtime_error("unexpected stage transition");
    player.stage = next;
}

void issue_permit(sqlite3* database, std::int64_t id, Player& player) {
    const auto permit = make_token();
    Statement update(database,
        "UPDATE quest_players SET stage = ?, permit = ? "
        "WHERE id = ? AND stage = ? AND permit IS NULL");
    update.bind(1, permit_issued);
    update.bind(2, permit);
    update.bind(3, id);
    update.bind(4, qualified);
    update.write();
    if (sqlite3_changes(database) != 1) throw std::runtime_error("unexpected permit transition");
    player.stage = permit_issued;
    player.permit = permit;
}

std::string string_field(const Json& object, const char* key) {
    const auto field = object.find(key);
    if (field == object.end() || !field->is_string()) return {};
    return field->get<std::string>();
}

bool valid_npc(const std::string& npc) {
    return npc == "instructor" || npc == "keeper";
}

bool valid_chat(const Json& input) {
    const auto message = string_field(input, "message");
    return valid_npc(string_field(input, "npc")) && !message.empty() && message.size() <= 512 &&
           message.find('\0') == std::string::npos;
}

void save_request(sqlite3* database, std::int64_t player, const std::string& id,
                  const std::string& op, const Json& input, const Json& response) {
    Statement insert(database,
        "INSERT INTO quest_requests(player, request_id, operation, input, response) "
        "VALUES (?, ?, ?, ?, ?)");
    insert.bind(1, player);
    insert.bind(2, id);
    insert.bind(3, op);
    insert.bind(4, input.dump());
    insert.bind(5, response.dump());
    insert.write();
}

void save_chat(sqlite3* database, std::int64_t player, const std::string& id,
               const Json& input, const Json& response) {
    save_request(database, player, id, "chat", input, response);

    const auto npc = string_field(input, "npc");
    Statement insert(database,
        "INSERT INTO quest_memory(player, npc, request_id, user, assistant) VALUES (?, ?, ?, ?, ?)");
    insert.bind(1, player);
    insert.bind(2, npc);
    insert.bind(3, id);
    insert.bind(4, string_field(input, "message"));
    insert.bind(5, string_field(response, "reply"));
    insert.write();

    Statement prune(database,
        "DELETE FROM quest_memory WHERE seq IN ("
        "SELECT seq FROM quest_memory WHERE player = ? AND npc = ? ORDER BY seq DESC LIMIT -1 OFFSET ?"
        ")");
    prune.bind(1, player);
    prune.bind(2, npc);
    prune.bind(3, memory_limit);
    prune.write();
}

Json apply_action(sqlite3* database, std::int64_t id, Player& player,
                  const std::string& op, const Json& input) {
    if (op == "learn") {
        if (player.stage == untrained) change_stage(database, id, player, taught);
        return state_reply(player, true);
    }
    if (op == "practice") {
        if (player.stage < taught) return error("training_required");
        const auto moves = input.find("moves");
        if (moves == input.end() || *moves != Json::array({"left", "right", "confirm"})) {
            return error("invalid_moves");
        }
        if (player.stage == taught) change_stage(database, id, player, qualified);
        return state_reply(player, true);
    }
    if (op == "verify") {
        const auto permit = string_field(input, "permit");
        if (player.stage < permit_issued || permit.empty() || permit != player.permit) {
            return error("invalid_permit");
        }
        if (player.stage == permit_issued) change_stage(database, id, player, tomb_verified);
        return state_reply(player, true);
    }
    return error("invalid_operation");
}

const char* training_reply(const Player& player) {
    constexpr std::array<const char*, 5> replies{
        "请先到练武坪受教。", "已受教，请依次按左、右、确认。",
        "试练已合格，可向教习请取试帖。", "试帖已发，可到墓口查验。", "墓口已经查验通过。"
    };
    return replies.at(player.stage);
}

}  // namespace

Quest::Quest(const char* path) {
    sqlite3* handle = nullptr;
    const int result = sqlite3_open(path, &handle);
    database_.reset(handle);
    if (result != SQLITE_OK) throw std::runtime_error("open game database failed");
    if (sqlite3_busy_timeout(handle, 300) != SQLITE_OK) sqlite_failure(handle);

    execute(handle, "PRAGMA foreign_keys = ON");
    Transaction schema(handle);
    execute(handle,
        "CREATE TABLE IF NOT EXISTS smoke_requests ("
        "id TEXT PRIMARY KEY, agent_reply TEXT NOT NULL) WITHOUT ROWID;"
        "CREATE TABLE IF NOT EXISTS quest_players ("
        "id INTEGER PRIMARY KEY, session_token TEXT NOT NULL UNIQUE,"
        "stage INTEGER NOT NULL DEFAULT 0 CHECK(stage BETWEEN 0 AND 4),"
        "permit TEXT UNIQUE, CHECK((stage < 3 AND permit IS NULL) OR (stage >= 3 AND permit IS NOT NULL)));"
        "CREATE TABLE IF NOT EXISTS quest_requests ("
        "player INTEGER NOT NULL REFERENCES quest_players(id), request_id TEXT NOT NULL,"
        "operation TEXT NOT NULL, input TEXT NOT NULL, response TEXT NOT NULL,"
        "PRIMARY KEY(player, request_id)) WITHOUT ROWID;"
        "CREATE TABLE IF NOT EXISTS quest_memory ("
        "seq INTEGER PRIMARY KEY, player INTEGER NOT NULL, npc TEXT NOT NULL,"
        "request_id TEXT NOT NULL, user TEXT NOT NULL, assistant TEXT NOT NULL,"
        "UNIQUE(player, request_id),"
        "FOREIGN KEY(player, request_id) REFERENCES quest_requests(player, request_id));"
        "CREATE INDEX IF NOT EXISTS quest_memory_scope ON quest_memory(player, npc, seq);");
    schema.commit();
}

Quest::~Quest() = default;

void Quest::DatabaseCloser::operator()(sqlite3* database) const noexcept {
    sqlite3_close(database);
}

Json Quest::guest(RequestControl* control) {
    const auto token = make_token();
    Transaction transaction(database_.get());
    if (!admit(control)) return error("request_timeout");

    Statement insert(database_.get(), "INSERT INTO quest_players(session_token) VALUES (?)");
    insert.bind(1, token);
    insert.write();
    const auto player = sqlite3_last_insert_rowid(database_.get());
    transaction.commit();
    return {{"ok", true}, {"player_id", player}, {"token", token}, {"stage", stages.at(untrained)}};
}

std::optional<std::int64_t> Quest::resume(const std::string& token) {
    if (token.size() != 32 || token.find_first_not_of("0123456789abcdef") != std::string::npos) {
        return std::nullopt;
    }
    Statement query(database_.get(), "SELECT id FROM quest_players WHERE session_token = ?");
    query.bind(1, token);
    if (!query.row()) return std::nullopt;
    return query.integer(0);
}

Json Quest::state(std::int64_t id) {
    const auto player = load_player(database_.get(), id);
    if (!player) return error("invalid_session");
    return state_reply(*player, true);
}

Json Quest::memory(std::int64_t player, const std::string& npc) {
    if (!valid_npc(npc)) return Json::array();

    Statement query(database_.get(),
        "SELECT user, assistant FROM ("
        "SELECT seq, user, assistant FROM quest_memory WHERE player = ? AND npc = ? ORDER BY seq DESC LIMIT ?"
        ") ORDER BY seq");
    query.bind(1, player);
    query.bind(2, npc);
    query.bind(3, memory_limit);

    Json turns = Json::array();
    while (query.row()) turns.push_back({{"user", query.text(0)}, {"assistant", query.text(1)}});
    return turns;
}

bool Quest::record_probe(const std::string& id, const std::string& reply, RequestControl* control) {
    Transaction transaction(database_.get());
    if (!admit(control)) return false;

    Statement insert(database_.get(),
        "INSERT INTO smoke_requests(id, agent_reply) VALUES (?, ?) ON CONFLICT(id) DO NOTHING");
    insert.bind(1, id);
    insert.bind(2, reply);
    insert.write();
    transaction.commit();
    return true;
}

std::optional<Json> Quest::replay(std::int64_t player, const std::string& id, const std::string& op,
                                  const Json& input) {
    Statement query(database_.get(),
        "SELECT operation, input, response FROM quest_requests WHERE player = ? AND request_id = ?");
    query.bind(1, player);
    query.bind(2, id);
    if (!query.row()) return std::nullopt;
    if (query.text(0) != op || query.text(1) != input.dump()) return error("id_conflict");
    return Json::parse(query.text(2));
}

Json Quest::perform(std::int64_t id, const std::string& request, const std::string& op,
                    const Json& input, RequestControl* control) {
    if (!input.is_object() || (op == "learn" && !input.empty()) ||
        (op == "practice" && (input.size() != 1 || !input.contains("moves"))) ||
        (op == "verify" && (input.size() != 1 || !input.contains("permit")))) {
        return error("invalid_request");
    }
    if (op == "practice") {
        const auto& moves = input["moves"];
        if (!moves.is_array() || moves.size() != 3) return error("invalid_moves");
        for (const auto& move : moves) {
            if (!move.is_string() || move.get_ref<const std::string&>().size() > 7) {
                return error("invalid_moves");
            }
        }
    }
    if (op == "verify") {
        const auto permit = string_field(input, "permit");
        if (permit.size() != 32 || permit.find_first_not_of("0123456789abcdef") != std::string::npos) {
            return error("invalid_permit");
        }
    }

    Transaction transaction(database_.get());
    if (const auto prior = replay(id, request, op, input)) return *prior;

    auto player = load_player(database_.get(), id);
    if (!player) return error("invalid_session");
    if (!admit(control)) return error("request_timeout");

    auto response = apply_action(database_.get(), id, *player, op, input);
    save_request(database_.get(), id, request, op, input, response);
    transaction.commit();
    return response;
}

Json Quest::chat_tool(std::int64_t id, const std::string& request, const Json& input,
                      const std::string& tool, RequestControl* control) {
    if (!valid_chat(input)) return error("invalid_request");

    Transaction transaction(database_.get());
    if (const auto prior = replay(id, request, "chat", input)) return *prior;

    auto player = load_player(database_.get(), id);
    if (!player) return error("invalid_session");
    if (!admit(control)) return error("request_timeout");

    Json tool_result;
    const char* reply = nullptr;
    bool provide_permit = false;
    if (tool == "get_training_status") {
        tool_result = state_reply(*player, false);
        reply = training_reply(*player);
    } else if (tool != "request_trial_token") {
        tool_result = error("invalid_tool");
        reply = "这件事我办不了。";
    } else if (string_field(input, "npc") != "instructor") {
        tool_result = error("tool_forbidden");
        reply = "试帖由练武坪的教习发放。";
    } else if (player->stage < qualified) {
        tool_result = error("trial_not_qualified");
        reply = "练武坪试练合格后才可请取试帖。";
    } else {
        if (player->stage == qualified) issue_permit(database_.get(), id, *player);
        tool_result = state_reply(*player, false);
        reply = training_reply(*player);
        provide_permit = true;
    }

    tool_result["stage"] = stages.at(player->stage);
    auto response = state_reply(*player, provide_permit);
    response["reply"] = reply;
    response["degraded"] = true;
    response["tool_result"] = std::move(tool_result);
    save_chat(database_.get(), id, request, input, response);
    transaction.commit();
    return response;
}

Json Quest::finish_chat(std::int64_t id, const std::string& request, const Json& input,
                        const Json& response, RequestControl* control) {
    if (!valid_chat(input)) return error("invalid_request");
    const auto reply = string_field(response, "reply");
    if (reply.empty() || reply.size() > 1024 || reply.find('\0') != std::string::npos) {
        return error("invalid_agent_reply");
    }
    const auto degraded = response.find("degraded");
    if (degraded == response.end() || !degraded->is_boolean()) return error("invalid_agent_reply");

    Transaction transaction(database_.get());
    if (auto prior = replay(id, request, "chat", input)) {
        const auto stored_tool = prior->find("tool_result");
        const auto tool = response.find("tool_result");
        const bool matching_tool = tool != response.end() && stored_tool != prior->end() &&
                                   *stored_tool == *tool;
        if (!matching_tool || *degraded == true || prior->value("degraded", false) == false ||
            !admit(control)) {
            return *prior;
        }

        (*prior)["reply"] = reply;
        (*prior)["degraded"] = false;
        Statement update(database_.get(),
            "UPDATE quest_requests SET response = ? WHERE player = ? AND request_id = ?");
        update.bind(1, prior->dump());
        update.bind(2, id);
        update.bind(3, request);
        update.write();
        Statement memory(database_.get(),
            "UPDATE quest_memory SET assistant = ? WHERE player = ? AND request_id = ?");
        memory.bind(1, reply);
        memory.bind(2, id);
        memory.bind(3, request);
        memory.write();
        transaction.commit();
        return *prior;
    }

    const auto player = load_player(database_.get(), id);
    if (!player) return error("invalid_session");
    if (!admit(control)) return error("request_timeout");

    auto result = state_reply(*player, false);
    result["reply"] = reply;
    result["degraded"] = *degraded;
    save_chat(database_.get(), id, request, input, result);
    transaction.commit();
    return result;
}

}  // namespace zhongnan

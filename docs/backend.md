# 后端接口与验收

## 当前实现

Godot 到 C++ 使用 TCP 长度帧。C++ Reactor 的共享事件循环负责连接、输入输出缓冲、截止时间和调度。Linux 通过 LT epoll 与 eventfd 监听套接字并接收后台完成事件。Windows 和 macOS 用 Boost.Asio 监听套接字，并把 Agent 与 SQLite 工作者的完成事件投递回事件循环。连接用独立编号关联回包，旧连接的任务完成后不会写入后来的连接。定时器用按截止时间排序的集合，连接空闲上限 30 秒。终端的 Ctrl+C 触发停止接单、限时排空和退出。Linux 和 macOS 也处理 SIGTERM，Windows 控制台支持 Ctrl+Break。

C++ 用复用的 gRPC channel 调用 Python 的 `DecideNextAction`。自由对话由 Python 返回台词或提议工具。明确的修习查询和请帖可直接到达 C++ 的同一套工具规则。C++ 校验 NPC 权限和试练进度，在 SQLite 中提交业务状态与可重放结果，并用执行事实生成工具台词。记忆按玩家与 NPC 隔离，只向 Agent 提供最近四轮，重放表记录请求参数与结果。

## 游戏连接

游戏服务绑定 `127.0.0.1:17860`，客户端约定见下表。每帧先发 4 字节无符号大端长度，再发 UTF-8 JSON，负载上限 64 KiB。完整 JSON 请求需有字符串 `id` 和 `op`。有效 ID 最长 64 字节。响应带原 `id` 和 `ok`，错误带 `error`。同一连接可处理多条请求，等 `guest` 返回后再发业务请求，并按 ID 匹配回包。等待回复期间保持连接双向打开。

| 操作 | 额外字段 | 响应 |
|---|---|---|
| `ping` | 无 | 联调探活，返回 `agent`、`stored`，兼容当前 Godot 探活 |
| `guest` | 可选 `token` | 新建或恢复本地档案，返回 `token`，完成后绑定该连接 |
| `status` | 无 | `stage`、已发放时的 `permit` |
| `learn` | 无 | 练武坪受教后的 `stage` |
| `practice` | `moves: ["left","right","confirm"]` | 顺序正确并已受教则进入 `qualified` |
| `chat` | `npc: "instructor"` 或 `"keeper"`、`message`（最多 512 UTF-8 字节），可选 `intent` 为 `get_training_status` 或 `request_trial_token` | `reply`、`stage`、`degraded`，可附 `tool_result`，教习成功发帖时带 `permit` |
| `verify` | `permit` | 墓口校验会话所属试帖，通过时进入 `tomb_verified` |

阶段顺序为 `untrained → taught → qualified → permit_issued → tomb_verified`。Godot 的请帖与查看修习发送明确意图。自由对话也可由 Agent 提议工具。对话里的 `ok` 表示聊天完成，实际工具结果以 `tool_result.ok` 为准。查修习可附 `tool_result.guidance`，基于现有阶段、功力和地点返回下一步。客户端可按 `stage` 更新界面。

相同玩家用相同 ID 和参数重试已记录的业务操作时会重放结果。修改已记录请求的参数会返回 `id_conflict`。同一连接的同 ID 在途副本共享首次回复。服务器过载时返回 `busy`，客户端可以按原 ID 稍后重试。收到 `request_timeout` 或在响应前断开时，先重连并查询或重放原请求。事务可能已进入提交阶段。档案令牌和本地数据库包含演示身份及对话记录，应保留在本机。

## 验证与启动

从 [README](../README.md#本地运行) 选择对应平台的构建和直接启动命令。CMake 在构建时生成 C++ 与 Python 的 Protobuf 绑定。日常运行使用离线 Mock。

CTest 覆盖半帧与合帧、超限帧、任务全流程、并发试帖唯一、重复请求、重启恢复、记忆隔离、慢 RPC 与状态查询并行、超时、过载、断线取消、Agent 退出及恢复、停机排空。探活与模型适配器分别运行。Godot 可通过命令行探活、验证任务和恢复存档。

## 可选真实模型

真实模型需要用户提供一个支持 OpenAI 兼容 `chat/completions` JSON 模式的服务。默认运行不读取模型配置。启用后，当前 NPC、任务阶段、消息和同一 NPC 最近四轮会发送给所配置的服务，并可能计费。模型不接收服务器持有的会话令牌或试帖字段。

在项目根目录运行 `python -m jianghu --model`。终端会提示输入 OpenAI 兼容 API 基地址、模型名称和 API 密钥。密钥输入隐藏，只传给当次 Agent 进程。启用后，玩家发送的 NPC 对话与该角色的有限上下文会发送到配置的服务。

自动化或已有本地配置可以预先设置以下环境变量。启动器只询问缺少的字段。

| 变量 | 值 |
|---|---|
| `ZHONGNAN_MODEL_BASE_URL` | 服务的 HTTPS API 基地址，包含供应商要求的版本路径 |
| `ZHONGNAN_MODEL_NAME` | 该服务支持的模型名称 |
| `ZHONGNAN_MODEL_API_KEY` | 本地终端环境中的密钥 |
| `ZHONGNAN_AGENT_TIMEOUT_MS` | 可给 C++ 设置每次聊天 RPC 的时间，范围 100–8000 毫秒，Mock 默认 500，外部模型可先用 5000 |

开发时也可以配置相同变量，使用 `agent/rpc_server.py --mode model` 单独启动 Agent。C++ 服务在模型模式默认使用 5000 毫秒的 RPC 预算，可按上表调整。

模型适配器用本机 HTTP 测试替身验证请求与响应解析、工具白名单及超时行为。实际测过的模型、负载条件与原始结果见 [本机负载与模型评测](../benchmarks/README.md)。

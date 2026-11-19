# 后端接口与验收

## 当前实现

Godot 到 C++ 使用 TCP 长度帧。Linux C++17 服务用单线程 LT epoll 维护连接、输入输出缓冲和截止时间，通过 eventfd 接收两个 Agent 工作者及独立 SQLite 工作者的结果。事件循环只处理网络和调度。连接用独立编号关联回包，旧连接的任务完成后不会写入后来的连接。定时器用按截止时间排序的集合，连接空闲上限 30 秒。SIGINT 和 SIGTERM 触发停止接单、限时排空和退出。

C++ 用复用的 gRPC channel 调用 Python 的 `DecideNextAction`。Python 可返回台词或提议工具。C++ 校验 NPC 权限和试练进度，提交业务与重放结果，再把工具结果交回 Python 生成台词。一次聊天最多进行两次 RPC 和一次工具执行。如果第二次 RPC 失败，SQLite 中的确定性回复与已提交的试帖可以恢复。记忆按玩家与 NPC 隔离，只向 Agent 提供最近四轮，重放表单独记录请求参数与结果。

## 游戏连接

游戏服务绑定 `127.0.0.1:17860`，客户端约定见下表。每帧先发 4 字节无符号大端长度，再发 UTF-8 JSON，负载上限 64 KiB。完整 JSON 请求需有字符串 `id` 和 `op`。有效 ID 最长 64 字节。响应带原 `id` 和 `ok`，错误带 `error`。同一连接可处理多条请求，等 `guest` 返回后再发业务请求，并按 ID 匹配回包。等待回复期间保持连接双向打开。

| 操作 | 额外字段 | 响应 |
|---|---|---|
| `ping` | 无 | 联调探活，返回 `agent`、`stored`，兼容当前 Godot 探活 |
| `guest` | 可选 `token` | 新建或恢复本地档案，返回 `token`，完成后绑定该连接 |
| `status` | 无 | `stage`、已发放时的 `permit` |
| `learn` | 无 | 练武坪受教后的 `stage` |
| `practice` | `moves: ["left","right","confirm"]` | 顺序正确并已受教则进入 `qualified` |
| `chat` | `npc: "instructor"` 或 `"keeper"`、`message`（最多 512 UTF-8 字节） | `reply`、`stage`、`degraded`，可附 `tool_result`，教习成功发帖时带 `permit` |
| `verify` | `permit` | 墓口校验会话所属试帖，通过时进入 `tomb_verified` |

阶段顺序为 `untrained → taught → qualified → permit_issued → tomb_verified`。Mock 对教习说「请给我试帖」可触发工具提议。对话里的 `ok` 表示聊天完成，实际工具结果以 `tool_result.ok` 为准。客户端可按 `stage` 更新界面。台词是展示内容，实际状态看结构化字段。

相同玩家用相同 ID 和参数重试已记录的业务操作时会重放结果。修改已记录请求的参数会返回 `id_conflict`。同一连接的同 ID 在途副本共享首次回复。服务器过载时返回 `busy`，客户端可以按原 ID 稍后重试。收到 `request_timeout` 或在响应前断开时，先重连并查询或重放原请求。事务可能已进入提交阶段。档案令牌和本地数据库包含演示身份及对话记录，应保留在本机。

## 验证与启动

构建脚本会编译 C++、生成 C++ 与 Python Protobuf 绑定，并执行 CTest。在 PowerShell 的项目根目录运行：

```powershell
wsl.exe -d Ubuntu-22.04 --exec bash scripts/build-local.sh
pwsh -NoProfile -File .\scripts\run-local.ps1 -Headless
```

CTest 覆盖半帧与合帧、超限帧、任务全流程、并发试帖唯一、重复请求、重启恢复、记忆隔离、慢 RPC 与状态查询并行、超时、过载、断线取消、Agent 退出及恢复。旧版探活断言和模型适配器使用独立测试。Godot 已接入院内任务与切磋，保留命令行探活。另用 `run-local.ps1 -QuestSmoke` 测试客户端任务流程。

依赖已放在 D 盘的项目目录下。需要重装 gRPC 时，可在现有 Ubuntu 22.04 的项目根目录运行 `bash scripts/rpc-setup.sh`。脚本只下载并提取到 `.local/`，无需 apt 系统安装。Python 使用 `grpcio==1.76.0`，因为 Ubuntu 的 Python gRPC 1.30.2 在这台 WSL 启动服务时卡住。C++ 使用可与其互通的 Ubuntu 包。日常启动使用本地 Mock。

## 可选真实模型

真实模型需要用户提供一个支持 OpenAI 兼容 `chat/completions` JSON 模式的服务。默认运行不读取模型配置。启用后，当前 NPC、任务阶段、消息和同一 NPC 最近四轮会发送给所配置的服务，并可能计费。模型不接收服务器持有的会话令牌或试帖字段。

在 WSL 项目根目录准备下列变量，然后使用 `agent/rpc_server.py --mode model` 启动 Python 服务。密钥仅保留在进程环境中。

| 变量 | 值 |
|---|---|
| `ZHONGNAN_MODEL_BASE_URL` | 服务的 HTTPS API 基地址，包含供应商要求的版本路径 |
| `ZHONGNAN_MODEL_NAME` | 该服务支持的模型名称 |
| `ZHONGNAN_MODEL_API_KEY` | 本地终端环境中的密钥 |
| `ZHONGNAN_AGENT_TIMEOUT_MS` | 可给 C++ 设置每次聊天 RPC 的时间，范围 100–8000 毫秒，Mock 默认 500，外部模型可先用 5000 |

在 WSL 项目根目录的两个终端分别运行以下命令。它们使用回环地址与项目内数据库。第一条会按你配置的服务发送模型请求，仅在选择供应商并确认要启用后执行。

```bash
source scripts/rpc-env.sh
python3 -B agent/rpc_server.py --mode model --port 17861
```

```bash
source scripts/rpc-env.sh
ZHONGNAN_AGENT_TIMEOUT_MS=5000 build/server/zhongnan_server 17860 17861 build/model-demo.sqlite3
```

当前模型适配器用本机 HTTP 测试替身验证了请求与响应解析、工具白名单及超时行为。外部模型和供应商兼容性尚待实际选择后验收。[本机负载与模型评测](../benchmarks/README.md) 保存独立的性能测量和原始记录。

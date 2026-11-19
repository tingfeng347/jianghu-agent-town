# 本地开发环境与代码导读

## 运行环境

| 用途 | 当前配置 |
|---|---|
| Linux 开发 | 现有 WSL2 Ubuntu 22.04，GCC 11.4，Python 3.10.12 |
| C++ 构建 | D 盘项目目录 `.local/cmake/` 的 CMake/CTest 3.31.10，GNU Make |
| 协议与存储 | nlohmann/json v3.11.3 单头文件位于 `.local/include/`。SQLite 3.37.2 开发文件提取到 `.local/sqlite3/`，链接现有 Ubuntu 的运行库 |
| Godot | Windows 便携版 4.5.1。归档 SHA-256 已和官方发布记录比对。既有本地验证使用 `.local/godot-appdata/` 保存测试用户数据 |
| Windows 原生后端 | UCRT64 构建输出在 `build/windows-native/`，运行库前缀在 `.local/windows-deps/prefix/ucrt64/`，Python 环境在 `.local/portable-venv/` |
| 原版 Python 后端 | 本机已有的 Python 3.12.14。Windows 虚拟环境和 uv 缓存在 `.local/`。安装原版依赖并单独补齐 `huggingface-hub==0.36.2`，它是 `hello-agents==0.2.9` 当前导入路径需要的模块，原版 requirements 未直接列出 |

新增依赖下载、解压、测试数据和构建产物均在项目目录下。WSL 继续使用原有发行版。Godot 日志里的 Windows 根证书库提示出现在本地验证中，未影响回环 TCP 和 HTTP。原版场景还报告了资源 UID 回退、个别 NPC 缺交互提示节点和退出资源警告。

## 原版《赛博小镇》

`upstream/hello-agents/code/chapter15/Helloagents-AI-Town/` 保存原版 69 个文件，逐个与 GitHub Git 对象清单比对。工作副本位于 `.local/upstream-runtime/` 和 `.local/upstream-client/`，原版 Godot 的主场景 UID 在干净导入时无法识别，运行脚本在副本中将其指向 `res://scenes/main.tscn`。

- `helloagents-ai-town/scenes/main.tscn` 装配玩家、NPC 和对话界面。
- `helloagents-ai-town/scripts/api_client.gd` 用 `HTTPRequest` 发送聊天和状态查询。场景读取 `/npcs/status` 后更新 NPC 显示。
- `backend/main.py` 用 FastAPI 路由分发请求，启动时初始化 NPC 和后台状态更新任务。
- `backend/agents.py` 从角色配置构造 NPC Agent，管理记忆和好感度。当前验收走模拟台词，嵌入模型在离线环境中不可用。真实模型与记忆写读尚未验收。

## 二创《终南山·古墓试帖》

| 目录 | 从这里读 |
|---|---|
| `client/` | `main.gd` 负责地图、对话和任务手札。 `game_connection.gd` 实现 TCP 长度帧和档案重连 |
| `server/` | `src/reactor_core.cpp` 按帧收发并控制连接，`src/reactor.cpp` 和 `src/reactor_portable.cpp` 分别接入 epoll 和 Boost.Asio，`src/main.cpp` 调度请求，`src/quest.cpp` 负责 SQLite 任务与记忆 |
| `agent/` | `rpc_server.py` 提供 gRPC Mock 和模型模式。`framing.py` 提供游戏 TCP 测试工具的帧读写 |
| `scripts/` | 保留已有的自动化验证工具。日常启动使用 [README](../README.md#本地运行) 中的命令。`smoke-upstream.py` 独立验证原版 |
| `.tours/` | CodeTour 以源文件锚点串起两条请求链路。可以按文件顺序阅读 |

C++ 后端使用有界队列、SQLite 事务和跨语言 gRPC。Linux 默认使用 LT epoll，Windows 和 macOS 使用 Boost.Asio。Godot 支持全真教内院探索、对话、试练、请帖与切磋。协议、全部验收范围和可选真实模型模式见 [后端接口与验收](backend.md)。

## 已跑验收

- 原版 FastAPI `/health` 正常，`/npcs` 返回 3 个 NPC，`/chat` 返回模拟台词。
- 原版 Godot 主场景启动，实际收到 3 个 NPC 的状态。
- 二创 CMake 构建通过，CTest 通过，覆盖旧版探活、正式后端集成和模型适配。
- Windows Godot 探活收到「山门通信正常。」并查证 SQLite 中存在对应记录。

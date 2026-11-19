# 《终南山·古墓试帖》项目说明

在仓库根目录运行项目脚本。后端已通过离线集成测试，Godot 客户端已接入全真教内院、教学与切磋，命令行仍可探活。

- 实际启动方式见 `README.md`。环境、架构入口和验证结果见 `docs/local-onboarding.md`；原版参考源码在 `upstream/`，CodeTour 在 `.tours/`。
- 建设步骤、依赖、验收和技术清单见 `plans/jianghu-agent-town-blueprint.md`。
- Datawhale 原案例的源码入口及 2026 年岗位调研见 `plans/research-and-onboarding.md`。本地 WebServer 的网络、线程、数据库设计及 RPC 检查见 `plans/webserver-onboarding.md`。
- 开发目录为 `server/`（Linux C++17）、`client/`（Godot 4）、`agent/`（Python）、`benchmarks/`（实验程序与结果）、`docs/`（协议与交付资料）。项目相关资料、构建产物与临时文件均留在项目根下。
- C++ 事件循环拥有 socket 和缓冲区。模型请求及 SQLite I/O 在各自的队列和线程处理。业务提交由 C++ 状态机验证，SQLite 保存结果与幂等记录。
- Godot 到 C++ 使用四字节长度帧，C++ 到 Python 使用 gRPC / Protobuf。默认 Python Mock，真实模型需显式启用。接口、训练流程、超时与模型配置见 `docs/backend.md`。简历数据由本项目实际测量产生。
- 代码、模型配置、素材和日志分开保存。提交前排除密钥、私有对话和运行数据库。全真教练武坪与活死人墓用于本地策划。公开版按授权范围配置原作元素，统一使用原创或获准的素材。

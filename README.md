# 终南山 · 全真教内院

一个可本地试玩的 2D 武侠原型。玩家从全真教内院出发，向教习受教、完成三式、领取试帖，再走到练武坪和陪练弟子切磋。项目把 Godot 游戏客户端、Linux C++17 服务端与 Python Agent 连成一条可验证的链路。

![全真教内院，蓝衣玩家、教习和陪练弟子](docs/frontend-review/courtyard-1440.png)

## 功能

| 层 | 已实现 |
|---|---|
| 院内探索 | 俯视场景、三名原创角色、自由走动、建筑碰撞、靠近提示、键盘交谈。手札显示当前进度。 |
| 院内任务 | 教习对话、三式顺序校验、错误反馈、请取试帖、断线重试和重启恢复。 |
| 切磋 | 1 对 1 虚构游戏对练，含走位、出招、格挡、闪避、气力、双方体力、对手蓄势、胜负、重试和退出。胜负标记保留在当次运行。 |
| C++ 服务端 | 非阻塞 TCP、LT epoll Reactor、长度帧解析、连接代次、截止时间、有界队列、eventfd 唤醒、关停与并发隔离。 |
| SQLite | 独立数据库工作线程、合规任务状态迁移、幂等请求、并发发帖防重、档案凭证和重启恢复。历史协议仍支持墓口验帖，当前客户端展示全真教内院。 |
| Agent | C++ 经 gRPC/Protobuf 调用 Python。按玩家与 NPC 隔离最近四轮历史，支持查进度、发帖工具提议、回传结果和备用答复。C++ 校验并执行实际操作。 |
| 评测 | 固定到达率压测、慢 Mock 对照、真实模型结构化输出及回忆对照。默认采用离线 Mock，常规试玩无需密钥。 |

## 本地运行

准备 Windows PowerShell 7、WSL2 的 Ubuntu 22.04 x86-64、Godot 4.5.1 标准版 Windows 便携 ZIP。Linux 需要 GCC、Make、CMake 3.16+、SQLite 开发文件、Python 3.10 与 pip、curl 和 dpkg-deb。Ubuntu 对应软件包为 `build-essential`、`cmake`、`libsqlite3-dev`、`python3-pip` 和 `curl`。如果缺少这些 Ubuntu 工具，系统安装将占用 WSL 虚拟磁盘，位置取决于你的 WSL 配置。

在仓库根目录运行下列命令。首次构建会下载并校验 JSON 头文件、Ubuntu gRPC 依赖和 Python wheel，写入本仓库的 `.local/`，随后构建和运行后端测试。

```powershell
wsl.exe -d Ubuntu-22.04 --exec bash scripts/setup-local.sh
```

从 [Godot 官方发布页](https://godotengine.org/download/archive/4.5.1-stable/)下载 Windows x86-64 标准版。解压到仓库下的 `.local/godot-4.5.1/`，该目录应直接包含 `*_console.exe`。启动脚本读取这个便携版路径，绑定本机端口 17860 和 17861。关闭窗口会停止本次服务。试玩进度写入 `build/local.sqlite3`。

```powershell
pwsh -NoProfile -File .\scripts\run-local.ps1
```

**操作**：WASD 或方向键走动，靠近 NPC 按 E。切磋用 J 出招、K 格挡、空格闪避、Esc 退出。输入对话时按 Esc 回到走动。 [试玩步骤](docs/quanzhen-play.md)

## 架构和验收

```text
Windows Godot ── TCP 长度帧 ── WSL C++ Reactor
                               ├─ 有界 Agent 队列 ── gRPC ── Python Agent
                               └─ 独立数据库队列 ── SQLite
```

从仓库根目录运行。任务测试使用隔离的凭证和数据库，两次启动分别验证从受教到切磋、以及客户端与后台服务全部退出后的档案恢复。

```powershell
wsl.exe -d Ubuntu-22.04 --exec bash scripts/build-local.sh
$id = [guid]::NewGuid().ToString('N')
pwsh -NoProfile -File .\scripts\run-local.ps1 -QuestSmoke -TestRunId $id
pwsh -NoProfile -File .\scripts\run-local.ps1 -QuestResume -TestRunId $id
pwsh -NoProfile -File .\scripts\run-local.ps1 -Headless
```

[后端协议与可选模型配置](docs/backend.md) · [交付记录](docs/delivery-verification.md) · [源码导览](.tours/new-joiner-zhongnan-local.tour)

## 性能与模型评测

- 本机 WSL2、48 条长连接、Release 构建、三轮共 **9,600/9,600** 条状态查询成功。**400 QPS，P95 2.98–3.26 ms，P99 3.41–4.22 ms**。同负载叠加每秒一次 350 ms 的 Mock 对话，状态查询仍为 400 QPS，P99 为 15.43–17.08 ms。统计含客户端排队，这是一档已验证负载。
- Qwen2.5 1.5B 在 Windows 本机 CPU 上实测 **58/60** 次输出格式有效，合法输出 P95 **1.78 秒**。查进度与发帖的工具选择分别为 0/12、0/3。离线 Mock 因此仍是默认试玩模式。模型往返测试独立于 C++ QPS。

[方法、原始记录和复现命令](benchmarks/README.md)

## 致谢与素材

- 感谢 [Datawhale 社区、Hello-Agents 作者及贡献者](https://github.com/datawhalechina/hello-agents)。项目的虚拟小镇与 NPC Agent 思路来自[第 15 章《构建赛博小镇》](https://github.com/datawhalechina/hello-agents/blob/main/docs/chapter15/Chapter15-Building-Cyber-Town.md)。原案例的代码和素材可在其[案例目录](https://github.com/datawhalechina/hello-agents/tree/main/code/chapter15/Helloagents-AI-Town)查看。
- 感谢 [markparticle 与 WebServer 贡献者](https://github.com/markparticle/WebServer)。本项目参考了其 epoll、缓冲区、线程和定时器的设计思路。参考仓库遵循其自身的 Apache-2.0 许可。
- 当前院落背景为本项目生成插画，角色由本项目绘制。致谢来源以链接保留，参考仓库的本地副本和素材保存在 Git 忽略目录。

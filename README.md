# 终南山 · 全真学艺

从全真教内院起步的 2D 武侠原型。玩家跟师父和师兄学全真剑法，达标后走出山门，沿驿道前往活死人墓入口或山下市街。Godot 负责行走与切磋，C++ 服务端维护成长、出山和档案，Python Agent 负责师父和守门人的对话及工具调用提议。默认使用离线 Mock，下载源码后可以在本机试玩，无需模型密钥。

[本地运行](#本地运行) · [试玩流程](#试玩流程) · [服务端实现](#服务端实现) · [性能与模型评测](#性能与模型评测) · [验收与复现](#验收与复现)

![全真教内院，师父、两位师兄和南侧山门](docs/frontend-review/play-training.png)

## 试玩流程

| 玩法 | 操作 |
|---|---|
| 拜师与练剑 | 用 **WASD** 或 **方向键**行走，走近师父按 **E** 拜师。靠近师父或清和师兄，在手札中按「左、右、确认式」并提交，每次成功增加 10 外功。初试合格后向师父按 **E** 请帖。师父身边的「查看修习」会在手札给出下一步。 |
| 内力与灵药 | 在线每秒约增加 1 内力，手札中点「打坐」后加速至三倍，移动可以起身，退出后暂停增长。初始有一枚培元丹，可补 12 点内力。 |
| 切磋 | 持帖后到内院右侧找明远师兄按 **E** 入场。用 **J** 出招、**K** 格挡、**空格**闪避、**Esc** 退出。 |
| 出山与返回 | 持试帖且达到内力 30、外功 20，到内院南侧山门按 **E**。下石阶后左往古墓、右往市街，走近路标按 **E**。古墓可验帖，市街可与茶铺掌柜交谈，两处可经驿道返回内院。 |

| 院内切磋 | 山门外驿道 |
|---|---|
| ![明远师兄切磋，体力、气力和按键提示](docs/frontend-review/play-sparring.png) | ![走下全真山门石阶后选择前往古墓或市街](docs/frontend-review/play-trail.png) |

| 活死人墓入口 | 山下市街 |
|---|---|
| ![崖下石门和可以验帖的守门人](docs/frontend-review/play-tomb.png) | ![有临街铺面和行人的北宋风格市街](docs/frontend-review/play-market.png) |

[完整试玩步骤与场景资料](docs/quanzhen-play.md)

## 服务端实现

```text
Godot ── TCP 长度帧 ── C++ Reactor
                       ├─ 有界 Agent 队列 ── gRPC/Protobuf ── Python Agent
                       └─ 独立数据库队列 ── SQLite
```

- **非阻塞网络与任务隔离**。Linux 使用 LT epoll 和 eventfd，Windows 和 macOS 使用 Boost.Asio 接入同一 Reactor。事件循环处理分帧、读写缓冲和截止时间，RPC 与数据库操作由各自的工作线程执行。[Reactor 核心](server/src/reactor_core.cpp)
- **任务状态和请求重试**。受教、试练和发帖由 C++ 校验。SQLite 在同一事务中保存状态与请求结果，断线后用相同请求 ID 和参数可重放结果，并发请帖只发一张。[任务与持久化](server/src/quest.cpp)
- **Agent 工具调用与导师**。自由对话向 Python 提供任务状态及同一 NPC 最近四轮对话。Agent 可提议查进度或发试帖，师父界面的明确选项也可触发同一工具。C++ 决定权限和业务结果，并根据档案生成下一步修习指引。[后端协议与模型配置](docs/backend.md) · [模型诊断和设计参考](docs/npc-agent-improvement-plan.md)

## 性能与模型评测

| 场景 | 已记录结果 |
|---|---|
| WSL2 状态查询 | 2026-11-26 全真学艺养成阶段的 Release 构建，48 条长连接，三轮 **9,600/9,600** 成功，**400 QPS**，P95 **3.22–3.30 ms**，P99 **3.74–3.78 ms**。统计含客户端排队。 |
| 状态查询与慢 Agent 并行 | 同负载叠加每秒一次 350 ms Mock 对话，状态查询 **400 QPS**，P95 **3.61–4.07 ms**，P99 **15.33–16.86 ms**。分段计时将混合负载尾延迟定位到共享数据库工作线程的排队段。 |
| 本机模型评测 | Qwen2.5 1.5B 在 Windows CPU 上 **58/60** 次输出格式有效，合法输出 P95 **1.78 秒**。查进度工具选择 **0/12**，发帖工具选择 **0/3**，试玩默认使用 Mock。 |

[方法、测试范围、原始记录和复现命令](benchmarks/README.md)

## 本地运行

Agent、C++ 服务端、Godot 各占一个终端。三个终端都从仓库根目录启动，按顺序执行。Agent 使用 17861，游戏服务使用 17860，均绑定本机回环地址。默认使用离线 Mock，进度保存在 `build/local.sqlite3`，退出时先关客户端，再在两个服务终端按 Ctrl+C。

准备 Godot 4.5.1 标准版和 Python 3.10 以上版本，推荐 Python 3.12。Linux 桌面需要可用的中文字体，例如 Noto CJK。以下命令中的 `godot` 指已加入 PATH 的 Godot 可执行文件，也可以写完整路径。macOS 应用包内的可执行文件通常是 `/Applications/Godot.app/Contents/MacOS/Godot`。初次运行时，按对应平台的命令导入素材。 [Godot 4.5.1 下载](https://godotengine.org/download/archive/4.5.1-stable/)

如果此前用 Windows 默认用户数据目录保存了档案，请在首次运行下文的 Windows 客户端命令前迁移凭证。先关闭游戏，在资源管理器中打开 `%APPDATA%\Godot\app_userdata\终南山·古墓试帖`。如果项目下的 `.local/godot-appdata/Godot/app_userdata/终南山·古墓试帖/` 缺少 `guest.token`，创建该目录并从旧位置复制该文件，保留原件。启动服务时继续使用原 SQLite 数据库。`guest.token` 是本地档案凭证，请留在本机。

### Windows 原生

使用 MSYS2 UCRT64 的 GCC、Ninja、Boost、gRPC、Protobuf、SQLite 和 nlohmann/json。依赖安装在所选 MSYS2 目录内。本机已有项目内依赖，可以直接复用。如果在新机器搭建，在 UCRT64 终端按需安装。 [MSYS2 UCRT64 gRPC 包](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-grpc)

```bash
pacman -S --needed mingw-w64-ucrt-x86_64-{gcc,cmake,ninja,boost,grpc,protobuf,sqlite,nlohmann-json}
```

在 PowerShell 构建。把 `D:\msys64\ucrt64` 替换成实际 UCRT64 前缀。

```powershell
$ucrt = 'D:\msys64\ucrt64'
$env:Path = "$ucrt\bin;$env:Path"
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install --no-cache-dir -r agent/requirements-portable.txt
cmake -S server -B build/windows-native -G Ninja "-DCMAKE_CXX_COMPILER=$ucrt/bin/g++.exe" "-DCMAKE_PREFIX_PATH=$ucrt" "-DPython3_EXECUTABLE=$PWD/.venv/Scripts/python.exe" -DCMAKE_BUILD_TYPE=Release
cmake --build build/windows-native --parallel
ctest --test-dir build/windows-native --output-on-failure
```

构建后执行以下三组命令，分别启动离线 Agent、游戏服务和客户端。

```powershell
$env:PYTHONPATH = "$PWD/build/windows-native/rpc-python"
.\.venv\Scripts\python.exe -B agent/rpc_server.py --mode mock --port 17861
```

```powershell
$ucrt = 'D:\msys64\ucrt64'
$env:Path = "$ucrt\bin;$env:Path"
.\build\windows-native\zhongnan_server.exe 17860 17861 build/local.sqlite3
```

```powershell
$env:APPDATA = "$PWD/.local/godot-appdata"
$env:LOCALAPPDATA = $env:APPDATA
$env:TEMP = "$PWD/.local/temp"
$env:TMP = $env:TEMP
New-Item -ItemType Directory -Force -Path $env:APPDATA,$env:TEMP | Out-Null
# 首次检出时取消下一行的注释，先导入素材。
# godot --headless --path client --editor --import
godot --path client
```

Windows 客户端的用户数据与临时文件放在项目的 `.local/` 下。环境变量只影响当前终端及其启动的进程。

### Linux 和 macOS

Linux 默认使用 epoll，macOS 使用 Boost.Asio。以下两组依赖安装命令供新环境选用，会修改本机包管理器的安装目录。已有编译环境可以从构建开始。

Ubuntu 安装依赖。 [Ubuntu gRPC 软件包](https://packages.ubuntu.com/en/source/jammy/grpc)

```bash
sudo apt install build-essential cmake pkg-config python3-venv libsqlite3-dev \
  nlohmann-json3-dev libgrpc++-dev libprotobuf-dev protobuf-compiler protobuf-compiler-grpc
```

macOS 使用已有的 Xcode Command Line Tools 和 Homebrew。 [Homebrew gRPC 软件包](https://formulae.brew.sh/formula/grpc)

```bash
brew install cmake python boost grpc protobuf nlohmann-json
```

构建和验收的命令通用。使用非默认 Homebrew 前缀时，将其传给 CMake 的 `-DCMAKE_PREFIX_PATH`。

```bash
python3 -m venv .venv
.venv/bin/python -m pip install --no-cache-dir -r agent/requirements-portable.txt
cmake -S server -B build/native -DCMAKE_BUILD_TYPE=Release \
  -DZHONGNAN_USE_BUNDLED_RPC=OFF "-DPython3_EXECUTABLE=$PWD/.venv/bin/python"
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

构建后分别运行。

```bash
PYTHONPATH="$PWD/build/native/rpc-python" .venv/bin/python -B agent/rpc_server.py --mode mock --port 17861
```

```bash
./build/native/zhongnan_server 17860 17861 build/local.sqlite3
```

```bash
# 首次检出时取消下一行的注释，先导入素材。
# godot --headless --path client --editor --import
godot --path client
```

### 复用本机已有的 WSL 构建

已有 `.local/grpc/` 和 `build/server/` 时，分别在两个 WSL 终端启动服务，再在 Windows PowerShell 打开 Godot。

```bash
LD_LIBRARY_PATH="$PWD/.local/grpc/usr/lib/x86_64-linux-gnu" \
PYTHONPATH="$PWD/build/rpc-python:$PWD/.local/grpc-wheel:$PWD/.local/grpc/usr/lib/python3/dist-packages" \
python3 -B agent/rpc_server.py --mode mock --port 17861
```

```bash
LD_LIBRARY_PATH="$PWD/.local/grpc/usr/lib/x86_64-linux-gnu" \
./build/server/zhongnan_server 17860 17861 build/local.sqlite3
```

```powershell
$env:APPDATA = "$PWD/.local/godot-appdata"
$env:LOCALAPPDATA = $env:APPDATA
$env:TEMP = "$PWD/.local/temp"
$env:TMP = $env:TEMP
New-Item -ItemType Directory -Force -Path $env:APPDATA,$env:TEMP | Out-Null
# 首次检出时取消下一行的注释，先导入素材。
# .\.local\godot-4.5.1\Godot_v4.5.1-stable_win64_console.exe --headless --path client --editor --import
.\.local\godot-4.5.1\Godot_v4.5.1-stable_win64_console.exe --path client
```

## 验收与复现

CTest 覆盖任务、养成、双窗口连接、场景往返、并发、断线、超时、Agent 恢复和停机排空。Windows 用 UCRT64 原生构建，WSL 默认用 epoll。Linux 可在独立的构建目录加 `-DZHONGNAN_USE_PORTABLE_REACTOR=ON` 来验证同一套 Asio 接入层。Windows 原生、WSL epoll 和 WSL Asio 均通过 CTest。Godot 在 Windows 原生后端上通过任务与存档恢复测试。macOS 待实机验收。

要验证 Godot 任务与存档恢复，将 C++ 服务的数据库参数换为一份空的 `build/quest-smoke.sqlite3`。Windows 请在已设置用户数据和临时目录的客户端终端运行以下命令，便携版可以用可执行文件的路径代替 `godot`。在同一份测试库和测试档案上，先跑任务测试，再重启 Agent 和 C++ 服务后跑恢复测试。每轮验收从空测试库开始。

```text
godot --headless --path client -- --quest-smoke=17860 "--test-profile=$PWD/build/quest-smoke.token"
godot --headless --path client -- --resume-smoke=17860 "--test-profile=$PWD/build/quest-smoke.token"
godot --headless --path client -- --training-smoke=17860
```

[全真学艺实现计划与接口](docs/quanzhen-training-plan.md) · [历史交付验收记录](docs/delivery-verification.md) · [源码导览](.tours/new-joiner-zhongnan-local.tour)

## 致谢与素材

- 感谢 [Datawhale 社区、Hello-Agents 作者及贡献者](https://github.com/datawhalechina/hello-agents)。项目的虚拟小镇与 NPC Agent 思路来自[第 15 章《构建赛博小镇》](https://github.com/datawhalechina/hello-agents/blob/main/docs/chapter15/Chapter15-Building-Cyber-Town.md)。原案例的代码和素材可在其[案例目录](https://github.com/datawhalechina/hello-agents/tree/main/code/chapter15/Helloagents-AI-Town)查看。
- 感谢 [markparticle 与 WebServer 贡献者](https://github.com/markparticle/WebServer)。本项目参考了其 epoll、缓冲区、线程和定时器的设计思路。参考仓库遵循其自身的 Apache-2.0 许可。
- 院落、门外驿道、古墓入口和市街背景为本项目生成插画，角色由本项目绘制。参考仓库的本地副本和素材保存在 Git 忽略目录。

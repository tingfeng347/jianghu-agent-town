# 终南山 · 全真教内院

一个可本地试玩的 2D 武侠原型。玩家从全真教内院出发，向教习受教、完成三式、领取试帖，再走到练武坪和陪练弟子切磋。项目把 Godot 游戏客户端、跨平台 C++ 服务端与 Python Agent 连成一条可验证的链路。

![全真教内院，蓝衣玩家、教习和陪练弟子](docs/frontend-review/courtyard-1440.png)

## 功能

| 层 | 已实现 |
|---|---|
| 院内探索 | 俯视场景、三名原创角色、自由走动、建筑碰撞、靠近提示、键盘交谈。手札显示当前进度。 |
| 院内任务 | 教习对话、三式顺序校验、错误反馈、请取试帖、断线重试和重启恢复。 |
| 切磋 | 1 对 1 虚构游戏对练，含走位、出招、格挡、闪避、气力、双方体力、对手蓄势、胜负、重试和退出。胜负标记保留在当次运行。 |
| C++ 服务端 | 非阻塞 TCP、长度帧、连接代次、截止时间、有界队列和停机排空。Linux 使用 LT epoll 与 eventfd，Windows 和 macOS 使用 Boost.Asio。 |
| SQLite | 独立数据库工作线程、合规任务状态迁移、幂等请求、并发发帖防重、档案凭证和重启恢复。历史协议仍支持墓口验帖，当前客户端展示全真教内院。 |
| Agent | C++ 经 gRPC/Protobuf 调用 Python。按玩家与 NPC 隔离最近四轮历史，支持查进度、发帖工具提议、回传结果和备用答复。C++ 校验并执行实际操作。 |
| 评测 | 固定到达率压测、慢 Mock 对照、真实模型结构化输出及回忆对照。默认采用离线 Mock，常规试玩无需密钥。 |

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

**操作**　WASD 或方向键走动，靠近 NPC 按 E。切磋用 J 出招、K 格挡、空格闪避、Esc 退出。输入对话时按 Esc 回到走动。 [试玩步骤](docs/quanzhen-play.md)

## 架构和验收

```text
Godot ── TCP 长度帧 ── C++ Reactor
                       ├─ 有界 Agent 队列 ── gRPC ── Python Agent
                       └─ 独立数据库队列 ── SQLite
```

CTest 覆盖任务、并发、断线、超时、Agent 恢复和停机排空。Windows 用 UCRT64 原生构建，WSL 默认用 epoll。Linux 可在独立的构建目录加 `-DZHONGNAN_USE_PORTABLE_REACTOR=ON` 来验证同一套 Asio 接入层。Windows 原生、WSL epoll 和 WSL Asio 均通过 CTest。Godot 在 Windows 原生后端上通过任务与存档恢复测试。macOS 待实机验收。

要验证 Godot 任务与存档恢复，将 C++ 服务的数据库参数换为一份空的 `build/quest-smoke.sqlite3`。Windows 请在已设置用户数据和临时目录的客户端终端运行以下命令，便携版可以用可执行文件的路径代替 `godot`。在同一份测试库和测试档案上，先跑任务测试，再重启 Agent 和 C++ 服务后跑恢复测试。每轮验收从空测试库开始。

```text
godot --headless --path client -- --quest-smoke=17860 "--test-profile=$PWD/build/quest-smoke.token"
godot --headless --path client -- --resume-smoke=17860 "--test-profile=$PWD/build/quest-smoke.token"
```

[后端协议与可选模型配置](docs/backend.md) · [交付记录](docs/delivery-verification.md) · [源码导览](.tours/new-joiner-zhongnan-local.tour)

## 性能与模型评测

- 跨平台改动前的 WSL2 测量使用 48 条长连接与 Release 构建，三轮共 **9,600/9,600** 条状态查询成功。**400 QPS，P95 2.98–3.26 ms，P99 3.41–4.22 ms**。同负载叠加每秒一次 350 ms 的 Mock 对话，状态查询仍为 400 QPS，P99 为 15.43–17.08 ms。统计含客户端排队，这是一档已验证负载。
- Qwen2.5 1.5B 在 Windows 本机 CPU 上实测 **58/60** 次输出格式有效，合法输出 P95 **1.78 秒**。查进度与发帖的工具选择分别为 0/12、0/3。离线 Mock 因此仍是默认试玩模式。模型往返测试独立于 C++ QPS。

[方法、原始记录和复现命令](benchmarks/README.md)

## 致谢与素材

- 感谢 [Datawhale 社区、Hello-Agents 作者及贡献者](https://github.com/datawhalechina/hello-agents)。项目的虚拟小镇与 NPC Agent 思路来自[第 15 章《构建赛博小镇》](https://github.com/datawhalechina/hello-agents/blob/main/docs/chapter15/Chapter15-Building-Cyber-Town.md)。原案例的代码和素材可在其[案例目录](https://github.com/datawhalechina/hello-agents/tree/main/code/chapter15/Helloagents-AI-Town)查看。
- 感谢 [markparticle 与 WebServer 贡献者](https://github.com/markparticle/WebServer)。本项目参考了其 epoll、缓冲区、线程和定时器的设计思路。参考仓库遵循其自身的 Apache-2.0 许可。
- 当前院落背景为本项目生成插画，角色由本项目绘制。致谢来源以链接保留，参考仓库的本地副本和素材保存在 Git 忽略目录。

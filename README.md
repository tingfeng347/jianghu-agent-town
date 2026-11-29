# 终南山 · 全真学艺

从全真教内院起步的 2D 武侠原型。玩家穿越成断臂前的杨过，可以在行旅手札填写或修改江湖化名，可随师父和师兄学重阳剑法，也可直接走出山门，沿驿道前往活死人墓或山下市街，也可从市集探访华山、绝情谷、襄阳和桃花岛。Godot 负责行走与切磋，C++ 服务端维护成长、出山和档案，Python Agent 负责当地人物对话、个别见闻和工具调用提议。默认使用离线 Mock，下载源码后可以在本机试玩，无需模型密钥。

[本地运行](#本地运行) · [试玩流程](#试玩流程) · [服务端实现](#服务端实现) · [性能与模型评测](#性能与模型评测) · [验收与复现](#验收与复现)

## 试玩流程

**WASD / 方向键**移动，**E** 与附近的人物、物件或路标交互。行旅手札会显示当前可参与的行动，也可以在这里填写江湖化名。

### 全真教内院

找师父或清和师兄习练重阳剑法，依次选择左、右、确认式。初试合格可向师父请帖，靠近师父也可查修习进度。兵器架可拾取木剑，随身保留后可以佩戴与卸下。手札可打坐或服培元丹，在线打坐时内力以三倍速增加。

![全真教内院、师兄和兵器架](docs/gameplay/courtyard.png)

与明远师兄切磋时用 **J** 出招、**K** 格挡、**空格**闪避、**Esc** 退出。学会玉女剑式后佩剑普攻可触发剑式，学会华山掌式后可卸剑试招。

![明远师兄切磋和战斗操作](docs/gameplay/sparring.png)

### 山门外驿道

从内院南门出山，走下石阶后左往古墓、右往市集，北侧可回全真教。新档也可以直接远行，试帖用于修习与墓内验帖。

![山门外通往古墓和市集的岔路](docs/gameplay/trail.png)

### 活死人墓

墓外靠近石门按 **E** 进入内室，可从门口沿原路退回驿道。走近内室的小龙女可以交谈、验帖、在寒玉床打坐或研习《玉女心经》。寒玉床打坐以五倍速增长内力，退出后暂停累计。

| 古墓外 | 石室内 |
| --- | --- |
| ![古墓入口及推开石门标记](docs/gameplay/tomb-entrance.png) | ![古墓石室中的小龙女与寒玉床](docs/gameplay/tomb-chamber.png) |

### 山下市集

在茶铺歇脚，或接下脚夫的委托，到货架找货单再交给行商。遇到金轮法王可在蓄势期间离开，开战后也可按 **Esc** 脱身。五处出口在街缘，从其他区域返回时会回到对应出口一侧。

| 西侧 | 西北 | 北侧 | 南侧 | 东南 |
| --- | --- | --- | --- | --- |
| 回终南山 | 华山驿道 | 绝情谷山路 | 襄阳官道 | 桃花岛渡口 |

![山下市集、街缘出口和赶集的人](docs/gameplay/market.png)

### 华山之巅

可观摩洪七公、欧阳锋出招，再向欧阳锋代演一式，习得华山掌式。初访可遇到两位前辈，重访时也可能只遇见其中一位。

![华山雪脊与洪七公、欧阳锋](docs/gameplay/huashan.png)

### 绝情谷

可扶受伤的旅人离开情花径，再向公孙绿萼询问药径。试图进内院时，公孙止会拦路并记住这次相遇。问得药径后可绕行。

![绝情谷中的旅人、公孙绿萼和内院路标](docs/gameplay/jueqing-valley.png)

### 襄阳城

到郭靖处领药箱，在医棚点验，再交给黄蓉。NPC 的后续对话会依据自己接手的环节回应。

![襄阳城的郭靖、黄蓉和医棚](docs/gameplay/xiangyang.png)

### 桃花岛

从渡口登岛，找艄公问路，查看桃林刻石，再向黄药师说明走法。原路可返回市集。

![桃花岛的桃林、艄公和黄药师](docs/gameplay/peach-island.png)

截图使用项目的 Godot 预览入口渲染。剧情与取景参考见[开放江湖设计稿](docs/open-jianghu-design.md)。

## 服务端实现

```text
Godot ── TCP 长度帧 ── C++17 Reactor
                        ├─ 有界 RPC 工作队列 ── gRPC / Protobuf ── Python Agent
                        └─ 独立数据库队列 ── SQLite
```

### C++17

- **Reactor 与跨平台 I/O**。Linux 使用 LT epoll 和 eventfd，Windows 和 macOS 使用 Boost.Asio 接入共享 Reactor 核心。核心处理 TCP 长度帧解析、收发缓冲、请求截止时间和非阻塞回写。RPC 与数据库操作交给有界队列，避免慢调用阻塞网络事件循环。[Reactor 核心](server/src/reactor_core.cpp) · [epoll](server/src/reactor.cpp) · [Boost.Asio](server/src/reactor_portable.cpp)
- **权威状态、事务和重放**。服务端校验场景邻接、修习、传功条件和委托步骤。SQLite 以玩家 ID 区分同名档案，并在事务内保存状态、交付记录和请求结果。断线重发可按请求 ID 重放，换请求 ID 重复交付也只奖励一次。旧库通过版本迁移保留原凭证、试帖和古墓落点。[存档与请求处理](server/src/quest.cpp)

### AI Agent

- **角色提示、局部记忆和结构化决策**。C++ 经 gRPC 把 NPC 标识、最近四轮同角色对话及可知的事件见闻交给 Python，由 Python 加载对应角色设定。Agent 可以生成台词或返回结构化工具提议，模型适配器校验 JSON。不同 NPC 使用各自的见闻，例如公孙绿萼可以听旅人说起获救，公孙止只记得自己拦过内院访客。[角色和离线逻辑](agent/rpc_server.py) · [模型适配](agent/model_adapter.py)
- **工具权限、事实回复和降级**。Python 可提议查修习进度或发试帖，C++ 再校验发帖权限与资格并生成档案相关指引。手札的明确操作可直接走同一确定性工具流程。模型服务异常时有降级回复，离线 Mock 可完整体验主玩法。[协议与模型配置](docs/backend.md) · [模型诊断](docs/npc-agent-improvement-plan.md)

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

Windows MinGW 构建会把服务所需 DLL 复制到可执行文件旁。移动服务时请保留同目录的 DLL。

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
godot --headless --path client -- --journey-smoke=17860 "--test-profile=$PWD/build/journey-smoke.token"
```

[全真学艺实现计划与接口](docs/quanzhen-training-plan.md) · [历史交付验收记录](docs/delivery-verification.md) · [源码导览](.tours/new-joiner-zhongnan-local.tour)

## 致谢与素材

- 感谢 [Datawhale 社区、Hello-Agents 作者及贡献者](https://github.com/datawhalechina/hello-agents)。项目的虚拟小镇与 NPC Agent 思路来自[第 15 章《构建赛博小镇》](https://github.com/datawhalechina/hello-agents/blob/main/docs/chapter15/Chapter15-Building-Cyber-Town.md)。原案例的代码和素材可在其[案例目录](https://github.com/datawhalechina/hello-agents/tree/main/code/chapter15/Helloagents-AI-Town)查看。
- 感谢 [markparticle 与 WebServer 贡献者](https://github.com/markparticle/WebServer)。本项目参考了其 epoll、缓冲区、线程和定时器的设计思路。参考仓库遵循其自身的 Apache-2.0 许可。
- 院落、门外驿道、古墓内外、市街和四处远行场景背景为本项目生成插画，角色由本项目绘制。参考仓库的本地副本和素材保存在 Git 忽略目录。

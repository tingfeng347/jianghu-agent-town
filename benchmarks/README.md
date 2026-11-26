# Windows + WSL 本地性能基线

## 2026-11-26 全真学艺成对复测

在 AMD Ryzen 7 H 255 的 Ubuntu 22.04 WSL2 上，对比发布提交 `2ae53b3` 与本地 `feat/quanzhen-training` 的两个 epoll Release 二进制。同一个负载程序按三组交替顺序测试，每轮 48 条状态连接、2 秒预热和 8 秒测量。混合轮增加 4 条对话连接，每秒一次对话，Python Mock 固定延时 350 ms。每轮使用独立 SQLite 数据库。

| 版本 | 负载 | 状态成功率 | 成功 QPS | P95 / P99（ms） | C++ CPU（单核占比） | C++ 采样峰值 RSS（MiB） |
|---|---|---:|---:|---:|---:|---:|
| 发布版 | 纯状态 | 9,600/9,600 | 400 | 3.18–3.29 / 3.67–3.77 | 12.75–13.12% | 10.50–11.12 |
| 本地版 | 纯状态 | 9,600/9,600 | 400 | 3.22–3.30 / 3.74–3.78 | 13.00–13.13% | 11.12 |
| 发布版 | 状态与对话 | 9,600/9,600 | 400 | 3.68–4.40 / 16.44–17.38 | 13.00–13.50% | 11.75–11.88 |
| 本地版 | 状态与对话 | 9,600/9,600 | 400 | 3.61–4.07 / 15.33–16.86 | 12.88–13.13% | 11.62–12.12 |

两个版本各完成 24/24 次混合轮对话。延时从计划到达到回包，含客户端调度。CPU 取测量窗口首尾的进程 CPU 时间差，内存每 250 ms 采样一次。表内区间为各轮最小与最大值。该负载覆盖状态查询与 NPC 对话，吞吐上限、养成写入负载和真实模型时延需要各自测量。

[成对复测摘要](runs/quanzhen-training/paired.json)记录二进制 SHA-256、各轮成功数、百分位和 CPU/RSS 统计。表格对应养成阶段的二进制，后续扩展了山门外驿道。准备好两个可执行文件并按下文的 WSL 环境设置配置运行库后即可复测。

```bash
python3 -B benchmarks/load.py --server build/bench-release/zhongnan_server \
  --against build/training-evidence/feature-build/zhongnan_server \
  --rates 400 --mixed-rate 400 --chat-rate 1 --warmup 2 --duration 8 --repeats 3 \
  --revision 2ae53b3 --against-revision feat/quanzhen-training-local \
  --output build/training-evidence/paired-rerun
```

### 尾延迟定位

用同一个本地版二进制另跑 30 秒的分段计时。混合轮 12,000/12,000 次状态请求和 30/30 次对话成功，状态 P99 为 16.84 ms。端到端最慢的 120 个状态请求中，数据库队列的等待中位数为 16.81 ms，实际查询中位数为 1.31 ms，客户端派发延迟中位数为 0.72 ms。120 次派发均落在某次对话回包前后 50 ms 内。纯状态轮的全量数据库排队 P99 为 0.26 ms，混合轮为 14.49 ms。数据把混合负载尾延迟定位在状态读取与对话写回共享的 DB worker 队列，具体写回耗时可以继续分段测量。

把下方命令的输出目录换成新目录即可复测。使用 `ZHONGNAN_TRACE_STATUS=1` 时，服务会为状态响应加上 DB worker 排队和执行时间，仅用于独立的诊断轮。

```bash
ZHONGNAN_TRACE_STATUS=1 python3 -B benchmarks/load.py \
  --server build/training-evidence/feature-build/zhongnan_server \
  --rates 400 --mixed-rate 400 --chat-rate 1 --warmup 2 --duration 30 --repeats 1 \
  --output build/training-evidence/trace-rerun
```

[分段计时摘要](runs/quanzhen-training/trace.json)包含最慢 1% 的统计和样本数。

perf 6.8.12 另做了同负载的用户态 CPU 采样。使用 `cpu-clock:u`、199 Hz 和 DWARF 调用栈，共得到 237 个样本，采样记录丢失数为 0。SQLite 的 `sqlite3VdbeExec` 占 4.64% 自身样本，调用栈可追到 C++ 状态查询。排队耗时来自上面的请求分段计时。在具备用户态采样权限的 Linux 环境，可在混合负载期间运行 `perf record -e cpu-clock:u -F 199 --call-graph dwarf,4096 -p PID -o perf.data`，其中 PID 是当前压测启动的 C++ 进程。

## 历史基线

2026-11-19，AMD Ryzen 7 H 255、Ubuntu 22.04 WSL2，C++17 Release，客户端 Python 3.10 和服务均在同一 WSL 内，经 127.0.0.1 连接。状态请求通过 C++ 到 SQLite。数据库建在 D 盘项目目录内，每轮独立。测试保留原有试玩窗口，后台系统负载未隔离。

| 每秒计划到达 | 完成成功数/计划数 | 成功 QPS 范围 | 成功请求 P95 | 成功请求 P99 |
|---|---:|---:|---:|---:|
| 250 状态 | 4,500/4,500 | 250 | 2.93–3.63 ms | 3.36–4.82 ms |
| 400 状态 | 9,600/9,600 | 400 | 2.98–3.26 ms | 3.41–4.22 ms |
| 400 状态 + 1 慢 Agent | 9,600/9,600 状态，24/24 对话 | 400 状态 | 3.91–3.97 ms | 15.43–17.08 ms |
| 1,000 状态 | 13,975/18,000 | 719.8–834.0 | 134–162 ms | 138–172 ms |
| 2,500 状态 | 13,523/45,000 | 744.7–755.5 | 139–146 ms | 145–150 ms |

各行三轮，前两秒预热，400 QPS 组每轮八秒，扫描组每轮六秒。状态组分别使用 48 个保持连接的档案，混合组额外使用 4 条对话连接和固定 350 ms Python Mock 延时。表内 QPS 是测量窗口中计划到达并最终成功的请求数除以窗口秒数，含排空期间完成的响应。P95/P99 取每轮成功请求从计划到达时刻到收到回包的最近秩百分位，含客户端排队，表中给三轮的最小值和最大值。原始 CSV 保留客户端来不及发送的项和实际开始延迟。超过 400 的两个档位均观测到客户端排队丢弃，系统最高吞吐量和纯服务端延迟仍未独立测量。

可引用表述：在同机 WSL2 中以 48 条连接做准固定到达率 SQLite 状态查询，三轮共 9,600/9,600 成功，400 QPS，P95 2.98–3.26 ms、P99 3.41–4.22 ms。叠加每秒一次 350 ms Mock 对话，状态查询依然 400 QPS，P99 升至 15.43–17.08 ms。

- [原始扫描摘要](runs/local-release-baseline/summary.json)
- [400 QPS 成对对照摘要](runs/local-release-paired/summary.json)

## 复现

从 WSL 的项目根目录运行。构建 Release 版本，压测会启动本机临时服务，占用 CPU 和端口，并使用独立数据库。请选择尚不存在的输出目录。

```bash
export TMPDIR="$PWD/.local/temp"
cm=.local/cmake/cmake/data/bin/cmake
"$cm" -S server -B build/bench-release -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF \
  "-DSQLite3_INCLUDE_DIR=$PWD/.local/sqlite3/usr/include" \
  "-DSQLite3_LIBRARY=/usr/lib/x86_64-linux-gnu/libsqlite3.so.0"
"$cm" --build build/bench-release --parallel 2
source scripts/rpc-env.sh
ZHONGNAN_AGENT_TIMEOUT_MS=500 python3 -B benchmarks/load.py \
  --rates 400 --mixed-rate 400 --chat-rate 1 --warmup 2 --duration 8 \
  --repeats 3 --output benchmarks/runs/paired-rerun
```

真实模型评测脚本复用项目适配器，测试语料与 Ollama 工作文件均单独管理。模型数据与以上负载数据独立。


## 本地真实模型结果

Windows Ollama 0.24.0，CPU 推理，Qwen2.5 1.5B Q4_K_M，摘要以 `65ec06548149` 开头。使用当前项目的 OpenAI 兼容适配器和提示词，固定 16 个合成对话用例，每种情况重复三次。4 个记忆用例各加一组关闭历史的对照，共 60 次，排除首次预热。此组测量 Windows Python 经回环 HTTP 到模型的往返时间，未计入 WSL、gRPC、C++ 事务或客户端绘制。

| 评估项 | 结果 |
|---|---:|
| 符合适配器输出格式 | 58/60 |
| 预期动作类型正确 | 43/60 |
| 应答用例分类正确 | 43/45 |
| 查进度工具选择正确 | 0/12 |
| 发试帖工具选择正确 | 0/3 |
| 历史中有线索时召回正确 | 5/12 |
| 历史为空时命中预设线索 | 0/12 |
| 超时 / 格式不合法 | 1 / 1 |
| 合法输出 P50 / P95 / P99 | 1.18 / 1.78 / 2.67 秒 |

动作类型正确只检查选择台词还是指定工具。对台词措辞的人工抽查发现，即使带着发帖成功回传，模型也有重新索要身份或声称即将发帖的输出。当前模型与提示词组合尚不能胜任关键工具选择。默认试玩仍用 Mock。模型抽查与服务端权限验证分开，实际发帖仍由 C++ 检查。60 次运行未记录 token 用量与外部计费。

[模型摘要](runs/qwen25-local/summary.json) · [逐条结果](runs/qwen25-local/raw.csv)

复测命令会临时启动已有 Windows Ollama，默认使用项目目录中已下载的权重。推理占用 CPU。首次运行可加 `--pull` 下载，路径仍在 D 盘项目下。输出目录每次指定新位置。

```powershell
& .\.local\upstream-venv\Scripts\python.exe -B .\benchmarks\run-local-model.py --output benchmarks/runs/qwen25-rerun
```

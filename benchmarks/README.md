# Windows + WSL 本地性能基线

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

# 《终南山 · 全真教内院》本地交付验收

测试在 Windows Godot 4.5.1 和 WSL2 Ubuntu 22.04 上执行。测试使用本机回环地址、隔离 SQLite 库与测试凭证。模型供应商模式连接本机测试服务。原版案例作为独立基线。

| 验收项 | 结果与证据 |
|---|---|
| 客户端任务 | 真实输入驱动走路、墙面碰撞、靠近交谈、受教、错误顺序提示、正确三式、NPC 查询进度、请帖、切磋胜负、重试和退出 |
| 档案与恢复 | 请取试帖后关闭 Godot、C++ 与 Python 服务。重启三者，用隔离测试凭证恢复同一档案和试帖 |
| 事务与隔离 | 并发申请只产生一张试帖。相同请求重放、参数冲突、他人试帖拒绝、玩家与 NPC 记忆隔离、超时或断开后的业务恢复由集成测试验证 |
| C++ 网络与并发 | 构建与 CTest 验证半帧、合帧、超限帧、队列饱和、慢 RPC 期间查询仍可响应、断线取消以及 SIGTERM 退出 |
| Agent 路径 | 默认 Mock；另用支持相同 HTTP 数据格式的本机测试服务走完整的「模型提议 → C++ 授权与持久化 → 模型收到工具结果 → 生成台词」，并断言凭证未发送给模型 |
| 桌面界面 | Windows 实渲染检查 1440×900 和 1000×720。验证新版院落、三名人物、对练控制和双方体力条。早期地图版的状态截图作为历史记录保留 |
| 原版回归 | FastAPI 健康检查和模拟聊天通过，原版 Godot 收到 3 个 NPC 的状态 |

常规 CTest 与 ASan/UBSan 构建均通过 3 组测试。Godot 切磋单测、完整任务、双进程重启恢复和探活通过。测试覆盖项目代码，gRPC、SQLite 等预编译依赖未重新插桩。

## 本轮修正

- 双进程重启后重新读取档案，避免只用上一客户端留在内存里的进度判定恢复成功；试玩探活和任务测试使用独立数据库。
- 模型响应中的 `message` 若不是对象，统一归为无效输出，走受控错误路径。
- ASan 初测发现预编译 Ubuntu gRPC 与 ASan 构建的头文件使用不同的互斥量布局。对预编译库保持其布局，同时保留项目源码的 ASan/UBSan 检查。

## 当前交付边界

- 本机可走动并完成一场院内切磋。教学和试帖进度持久化，切磋胜负标记保留在当次运行。
- 默认可离线运行。Qwen2.5 已完成本地 60 次模型评测；工具选择尚未达标。付费或外部模型尚未连接。
- [本地 Release 压测及模型评测](../benchmarks/README.md) 已附原始记录。未录制演示视频。
- 定时器已实现，使用按截止时间排序的集合。原蓝图中的最小堆未实现。当前只有指定的 Windows + WSL 环境通过验证，独立安装包和第三方机器复现未验收。
- 本机 Godot 仍出现系统根证书库提示，原版另有素材 UID 回退与退出资源提示。回环联调通过。

## 复现

在项目根目录使用现有 WSL 工具链构建。PowerShell 的两次独立调用将分别启动和关闭 Godot 与后台服务，同时复用本次隔离测试凭证和数据库。

```powershell
wsl.exe -d Ubuntu-22.04 --exec bash scripts/build-local.sh
$id = [guid]::NewGuid().ToString('N')
pwsh -NoProfile -File .\scripts\run-local.ps1 -QuestSmoke -TestRunId $id
pwsh -NoProfile -File .\scripts\run-local.ps1 -QuestResume -TestRunId $id
pwsh -NoProfile -File .\scripts\run-local.ps1 -Headless
```

新版界面记录见 [院内试玩](quanzhen-play.md)。启动日志在 `.local/logs/`。常规构建和检查器构建的 CTest 日志分别在 `build/server/Testing/Temporary/` 和 `build/asan/Testing/Temporary/`。

# 原案例导读与 2026 年岗位依据

资料检索日期：2026 年 11 月 18 日。岗位样本用于明确能力要求。上架、更新和招聘届别可与投递日期不同，实际投递前核对目标岗位的开放状态、届别和实习时长。

## 原案例代码入口

《Hello-Agents》第十五章的赛博小镇是 Godot 客户端与 FastAPI 服务分离的案例。客户端按 E 交互，发送 NPC 名称和玩家消息，服务端调 Agent 后返回文本，同时提供 NPC 状态、记忆和好感度相关能力。教材介绍工作记忆、情景记忆和 NPC 周期行为。

- `helloagents-ai-town/scripts/api_client.gd` 创建 Godot `HTTPRequest` 节点，通过 `send_chat` 调 `/chat`，解析 JSON 后发出 UI 信号。[源文件](https://raw.githubusercontent.com/datawhalechina/hello-agents/main/code/chapter15/Helloagents-AI-Town/helloagents-ai-town/scripts/api_client.gd)
- `backend/main.py` 用 FastAPI lifespan 启动和关闭状态管理器。`POST /chat` 检查 NPC，再调 `npc_mgr.chat`。[源文件](https://raw.githubusercontent.com/datawhalechina/hello-agents/main/code/chapter15/Helloagents-AI-Town/backend/main.py)
- `backend/agents.py` 从角色配置和提示词创建 `SimpleAgent`，管理记忆与好感度。源码中此 HTTP 入口未显式传玩家 ID，`chat` 有默认值 `player`，记忆管理器以 NPC 名初始化。二创会明确从会话得出玩家身份，并给隔离写验收。[源文件](https://raw.githubusercontent.com/datawhalechina/hello-agents/main/code/chapter15/Helloagents-AI-Town/backend/agents.py)
- 原案例代码风格以 Python/GDScript 的 snake_case 方法、Python 配置和 FastAPI HTTP 接口为主。仅核对公开入口，原版测试命令和分支约定尚未确认。公开仓库重新创作地图、对白和主要代码，并在 README 记录来源。案例 README 标注 CC BY-NC-SA 4.0，如引入原文件要核实该文件的条款和素材授权。[教材](https://github.com/datawhalechina/hello-agents/blob/main/docs/chapter15/Chapter15-Building-Cyber-Town.md) · [案例 README](https://raw.githubusercontent.com/datawhalechina/hello-agents/main/code/chapter15/Helloagents-AI-Town/README.md) · [Creative Commons](https://creativecommons.org/licenses/by-nc-sa/4.0/)

## 岗位样本和项目对齐

| 岗位样本 | 招聘公开要求 | 本项目的证明方式 |
|---|---|---|
| 万兴科技 C++ 开发实习生，2027 届招聘栏目，2026 年 11 月可查 | C++ 基础、数据结构与算法、面向对象、编码和调试习惯 | C++ 生命周期、缓冲区/哈希表/队列、CMake/CTest 复现、GDB 排查记录。其音视频或文档引擎等岗位分支另有专门领域。 [官网](https://wondersharecampus.zhiye.com/intern/jobs) |
| 百度 C++/PHP/Go 研发日常实习 J71212，2026-07-21 | 至少覆盖所列开发语言之一、数据结构与算法、操作系统、软件工程实践 | C++17、Linux 服务和协议实现，能解释 fd、线程、数据结构选择。 [官网](https://talent.baidu.com/jobs/detail/INTERN/c907055c-1311-494e-9d21-db58d14992ef) |
| 百度 AI 网络研发实习 J79245，2026-07-21 | C/C++、脚本语言、TCP/IP、Linux 与性能排查。RDMA 等为专项 | Reactor、Linux 调试和慢请求压测有基础关联。该项目属于应用层网络服务。 [官网](https://talent.baidu.com/jobs/detail/INTERN/7e2f6324-b04b-4f64-8f5a-3527465c675f) |
| 诗悦游戏服务端开发实习，2027 届，2026-08-26 | C/C++ 为可选入门语言之一，要求并发、数据结构与数据库；入职使用 Erlang | 任务状态机、并发读写和数据库验收对应游戏服务端基础。该岗位样本用来校准业务要求。 [高校就业网](https://gdjy.hfut.edu.cn/detail/job?id=2582842) |
| 9377 C++ 游戏服务端社招样本，2026-11-18 页面样本 | C++、Socket，服务端框架和业务开发，另要求工作经验 | 用来了解岗位技术方向，项目对应自研网络与业务模块。 [企业官网](https://special.9377.com/hr/search/h5filtrate.php?job_group=%E7%A0%94%E5%8F%91%E4%B8%AD%E5%BF%83&job_type=%E6%B8%B8%E6%88%8F%E7%A0%94%E5%8F%91%E7%B1%BB&place=%E5%B9%BF%E5%B7%9E&work_type=%E5%85%A8%E8%81%8C) |
| 百度 Dumate Agent 研发实习 J105734，2026-09-24 | Agent 开发、性能和稳定性、Linux/网络/数据库，要求每周至少四天且连续三月以上 | Agent 工具协议、记忆、故障降级、可复现评测。 [官网](https://talent.baidu.com/jobs/detail/INTERN/9463a5ea-b9e5-46ec-b112-be5807a9463e) |

公开材料用于抽样，职位资格和开放状态以实际投递页面为准。腾讯 IEG 2026 年招聘将游戏客户端、游戏引擎和后台列为独立方向。GDExtension 展示 Godot 与 C++ 结合，原生渲染岗位还需图形学和相应专项作品。[腾讯 IEG 招聘材料](https://career.cuhk.edu.cn/attachment/careercuhk/ueditor/file/20260424/7328_20260424%20%E8%85%BE%E8%AE%AFIEG%E4%BA%92%E5%8A%A8%E5%A8%B1%E4%B9%90%E4%BA%8B%E4%B8%9A%E7%BE%A43.pdf) · [Godot C++ 官方文档](https://docs.godotengine.org/en/stable/tutorials/scripting/cpp/about_godot_cpp.html)

## 实施参考

- [Linux epoll](https://www.man7.org/linux/man-pages/man7/epoll.7.html)
- [Linux eventfd](https://www.man7.org/linux/man-pages/man2/eventfd.2.html)
- [Windows 和 WSL2 网络互通](https://learn.microsoft.com/en-us/windows/wsl/networking)
- [Godot StreamPeerTCP](https://docs.godotengine.org/en/stable/classes/class_streampeertcp.html)
- [中国著作权法，含第十条改编权](https://www.ncac.gov.cn/xxfb/flfg/flfg_532/202103/t20210309_50530.html)

# WebServer 源码导读与二创取舍

## 检查范围

参考仓库为 [markparticle/WebServer](https://github.com/markparticle/WebServer)，Git 基线为 `3b37520`，本地 `master` 跟踪 `origin/master`。分析基于当前工作树，`code/main.cpp` 和 `webbench-1.5/webbench.c` 有既有改动。未启动服务、连接数据库或运行基准测试。仓库根目录声明 Apache-2.0；若复制受该许可覆盖的源码，应保留许可和归属声明并说明改动，独立核对第三方素材及组件。二创优先参考设计后自行实现。

## 源码地图

| 入口 | 实际职责与设计 | 二创采用方式 |
|---|---|---|
| `code/main.cpp`、`build/Makefile` | `main` 创建服务器并进入 `Start`。Linux GCC、C++14、pthread、MySQL 客户端库 | Linux C++17、CMake、CTest，启动配置独立于源码 |
| `code/server/webserver.cpp:52,77,152,169`、`epoller.cpp:9` | `Epoller` 包装内核 fd 和事件列表。一个事件循环等监听和客户端事件，连接侧 `EPOLLONESHOT`，监听及连接可选 LT/ET。工作线程处理 socket 和 HTTP，再重设读写兴趣 | 保留 `Epoller` 和事件分派边界。首版单线程拥有 socket、连接表、缓冲和定时器，工作线程只处理模型调用和业务任务，`eventfd` 回传结果 |
| `code/buffer/buffer.cpp:86,129`、`code/http/httpconn.cpp:60,71` | `vector` 存储和读写游标，空间不足时压缩或扩容。`readv` 一次读入尾部可写区与临时区，`writev` 组合响应头和文件内容并推进写游标 | 首版以有上限的字节缓冲支持增量解码、部分写和慢读。`readv/writev` 作为实验，在固定消息大小和并发下验证效果后再纳入 |
| `code/http/httprequest.cpp:30,177`、`httpresponse.cpp:123` | HTTP 请求行、头、体分阶段解析。登录注册路径访问 MySQL。静态响应映射文件并组装响应 | 借鉴编解码与业务职责分开。游戏侧采用长度前缀，阶段明确为等待头部和等待帧体。静态文件服务及 `mmap` 不进入本项目首版 |
| `code/timer/heaptimer.cpp:42,92,124`、`heaptimer.h:20` | `vector` 最小堆和索引哈希表支持按 ID 找定时器、插入、调整及删除。最近到期时间用于 `epoll_wait` | 使用 `steady_clock`；首版归并空闲连接和在途请求截止时间，键以连接代次或请求 ID 标识。空闲连接续期测试新增、调整、移除和相同过期点 |
| `code/pool/threadpool.h:15,33,41,52` | 固定数量 worker、条件变量、模板 `AddTask` 和 `std::forward`，队列保存 `std::function<void()>`，线程 `detach`，共享状态负责生存期 | 使用有界任务队列、过载反馈、可 join 的线程、明确停止接单和结束顺序。模型等待与查询/提交隔离 |
| `code/pool/sqlconnpool.cpp:43,58`、`sqlconnRAII.h:12` | 队列、互斥锁、信号量管理 MySQL 连接，借用者用 RAII 自动归还 | 借鉴 RAII，首版 SQLite 单线程持有连接，给 fd、SQL 语句和事务明确所有权，语句参数绑定。MySQL 连接池留作专项扩展 |
| `code/log/log.cpp:178`、`test/test.cpp:15,44`、`webbench-1.5/` | 日志可经队列交由写线程处理，支持滚动。测试入口包括日志和线程池演示。Webbench 面向 HTTP | 结构化日志记录请求 ID、排队时间、RPC 时间、业务状态。自建长度帧压测客户端和断言型回归测试，独立测量并提交原始数据 |

## 一次原版请求

`main` → `WebServer::Start` 等 epoll → `DealListen_` 接入连接或 `DealRead_` 投递读任务 → `HttpConn::read/process` 调用 HTTP 解析和响应生成 → `ModFd` 订阅写事件 → `DealWrite_` 投递写任务 → 写完后保持连接或关闭。原项目使用模块目录和 C++ 类划分职责。标准构建入口在根 Makefile，`test/Makefile` 构建日志和线程池演示；这些入口在本次只做了静态读取。

## RPC 核验

检查 `code/`、`build/`、`test/` 的 C/C++ 源码、Makefile 与协议文件，未发现 gRPC、Protobuf 服务定义、Thrift、JSON-RPC、客户端 stub 或 RPC 服务注册。HTTP 请求处理、工作线程的 `std::bind` 和 MySQL 客户端通信各自有相应职责。二创在 C++ 游戏服务与 Python Agent 之间新增一个实际的跨进程 gRPC 调用。游戏客户端沿用自定义 TCP 请求协议。

原仓库源码展现的是设计参考。队列有界性、可控关停、超时与连接复用、部分写、负载下查询延迟都须通过新项目自己的回归和测试验证。原 README 的性能数字只作为背景资料。

# 终南山早期地图客户端设计与联调

本文记录过往的地图切换版本。当前客户端见 [全真教内院试玩](quanzhen-play.md)。

## 界面约定

面向第一次试玩的桌面玩家。打开游戏后，先看见整幅终南山地图和当前任务。地图上的全真教练武坪、活死人墓可点击，右侧任务簿说明下一步，下方与所在地点的 NPC 对话。初始主要操作是「向教习请教」。发帖成功后主操作变为「前往活死人墓」。朱砂用于当前行动，山色、松墨和纸色用于区分地图、对话、任务簿。

- 参考大都会艺术博物馆的[王翚山水长卷](https://www.metmuseum.org/art/collection/search/49157)，用连贯的山道、层叠远山和局部留白把两个地点画在一幅图上。游戏插画为项目所用的原创生成图，界面元素独立于插画。
- 参考 Godot [容器布局](https://docs.godotengine.org/en/4.5/tutorials/ui/gui_containers.html)、[键盘焦点](https://docs.godotengine.org/en/4.5/tutorials/ui/gui_navigation.html)和[多分辨率](https://docs.godotengine.org/en/4.5/tutorials/rendering/multiple_resolutions.html)。目标为 Windows 桌面 1440×900 与窄窗口 1000×720。可操作区域由真实控件组成，任务和输入区宽度可变，长对话换行。
- 参考 Apple [Foundation Models](https://developer.apple.com/documentation/foundationmodels/generating-content-and-performing-tasks-with-foundation-models?changes=_1) 的可用性和工具结果反馈模式。当前 Windows + WSL 接既有 Agent，地图与任务结果按服务端结构化状态显示。

## 状态与恢复

| 状态 | 触发与反馈 |
|---|---|
| 加载 | 启动档案或发出操作后保留地图与卷册，顶部或对话栏显示处理中 |
| 空状态 | 新访客可看到尚未受教和可用的请教操作 |
| 错误 | 服务不可达时地图保持可读，提供重连。请求结果不明时允许用原编号重试 |
| 部分可用 | Agent 暂不可用时保留服务器阶段与试帖，标记当轮回复由后端备用逻辑提供 |
| 成功 | 卷册高亮已完成步骤，并提供下一步地点或查验操作 |
| 权限/条件 | 墓口可游览，未持试帖时提示返回练武坪。练习仅在已受教时提交 |

各平台启动命令见项目根目录 [README](../README.md#本地运行)。Godot 的 `--quest-smoke=端口` 与独立测试库配合，在真实 Godot 客户端上验证任务、错误顺序提示、进度查询和重新连接。两种桌面窗口的实机截图与检查记录见 [界面验收](frontend-review/evidence.json)。协议和服务端错误语义见 [后端接口与验收](backend.md)。

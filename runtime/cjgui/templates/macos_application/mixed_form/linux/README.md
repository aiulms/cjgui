# 打印预设 · Linux 混合工作区

`./run.sh build` 使用 SDK 冻结的框架源码和本机 X11/Vulkan sidecar。
`./run.sh run` 打开窗口。使用 `--` 把参数传给应用，例如
`./run.sh run -- --collaboration --ui-document "$PWD/我的界面.cjgui"`。

卡片 A/B 的手写详情与生成卡片都进入各自的打印预设 owner。
「界面工作区」可切换主详情和辅助摘要，每区有自己的生成结构和文档文件。
新路径用作保存目标。现有文件由工作区检查并加载。
在路径框填入绝对路径后使用「保存界面」或「另存」。
已修改界面关闭时由同一工作区提供保存、放弃或取消。
可另用 `--work-session` 指定卡片 A/B 工作会话路径，由「保存工作会话」写入。

正常窗口默认关闭本地协作。命令行 `--collaboration`、显式文档或工作会话路径，
以及窗口「开发信息」里的「开启本地协作」，都可生成本机专用 descriptor。
从 stdout 的 `DESCRIPTOR_PATH` 取路径传给 `python3 client.py "$descriptor" inspect`。
`client.py` 提供默认生成区和卡片的操作示例。对两个区分别操作时，在同版 SDK 的
`shared_operation_core/cjgui_generated_client.py` 中使用 `GeneratedUiSession.ui_targets()`
发现目标，再以 `GeneratedUiTargetSession` 按目标读写和等待候选结算。
提交前在窗口打开要修改的工作区。主详情也可以从业务视图提交结构。
同目录的 `GENERATED_EDITING.md` 和 `DOCUMENT_CLIENT.md` 说明公开客户端契约。

Linux 文件输入采用显式路径。AppKit Inspector 和 Mac 专属字体资源演示入口只在 macOS 提供。

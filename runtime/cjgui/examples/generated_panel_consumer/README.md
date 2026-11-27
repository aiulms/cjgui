# 协作任务板

在 macOS 上选择 Cangjie 1.1.3 工具链后，从本目录运行 `./run.sh`。普通任务板启动后在终端打印
`CJGUI_COLLABORATION_READY DESCRIPTOR_PATH …`。将这个 descriptor 路径交给获准操作的本机客户端，
并在程序退出前使用它。

## 生成多行备注

用同版 [Python 生成编辑客户端](../../shared_operation_core/GENERATED_EDITING.md) 读取实时能力目录和
已接受的结构。查找备注的 TEXT 字段，在生成区的容器里新增绑定该字段的 `textInput`，设置
`multiline=true` 和足以显示数行的 `fixedHeight`。收到 accepted 后，用实例读回确认实际控件种类
为 `multilineTextInput`。界面描述中的 `textInput` 省略该属性时仍是单行。
生成区域使用深色背景。在其中声明可读的输入面时，可沿用预置备注的 `background=#eaf2ffff`、
`textColor=#142438ff` 和 `border=#759bd0ff`。

- 在多行备注中按 Return 换行，按 Tab 导航。
- 手写任务表单、生成备注和公开 `SET_NOTES` 读写同一任务的 `notes`。公开写入使用当前任务版本，备注上限为 200 个 Unicode 标量。
- 移动备注时沿用节点的键、字段和多行设置。等布局接受后，可以从仍获焦的编辑器继续输入。

关闭应用窗口即可结束本次连接。示例将任务记录保存在当前进程的业务 owner 中。

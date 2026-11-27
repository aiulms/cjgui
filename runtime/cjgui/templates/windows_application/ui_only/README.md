# ui-only（Windows 手写界面起始应用）

普通应用接入的最小形态：`src/main.cj` 一个文件，两个文本字段、两个按钮和一行状态，
全部由 `WindowsStarterController` 持有。

- 不依赖 `cjgui_shared_operation_core`，不启动公开操作监听，不挂载运行时生成区域。
- 每次受理编辑或动作都向 stdout 打印
  `CJGUI_APP_OWNER a_hex=… b_hex=… count=… revision=…`，与窗口显示同一份状态。
- 启动打印 `CJGUI_APP_READY`，首个 accepted 场景后聚焦字段 A 一次；关闭打印
  `CJGUI_APP_CLOSED`。

改版直接编辑 `src/main.cj`：加字段就加一个 `cjguiComposableTextInput` 与对应事件分支，
加动作就加一个 `cjguiComposableButton` 并处理 `actionName`。构建与运行命令见
SDK 的 `DEVELOPER_GUIDE.md`。

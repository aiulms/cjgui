# Windows 应用起始模板

本目录是 CJGUI 开发预览 SDK 的 Windows 起始模板源，由
`platforms/windows/scripts/export_windows_sdk.py` 随包导出到 `templates/`，再由
`tools/create_app.ps1` 复制到包外工程并解析占位符。

| 模板 | 内容 |
| --- | --- |
| `ui_only/` | 纯手写界面：两个文本字段、两个动作、一行可见状态；不启动公开操作监听，也没有生成区域 |
| `mixed_form/` | 手写区 + 运行时生成区 + 同版 TCP/ACL 公开客户端；业务 owner 与字段声明在 `src/domain.cj` |
| `document_workbench/` | 单窗文档工作台：同版 `CjguiTextDocumentWorkspace` 的正文/版本/历史/文件绑定，A/B 授权文件、阅读模式、保存与关闭决策、公开 typed document client |

占位符：`__CJGUI_APP_NAME__`、`__CJGUI_SDK_RELATIVE__`、`__CJGUI_SDK_VERSION__`、
`__CJGUI_SDK_MANIFEST_SHA256__`、`__CJGUI_PACKAGE_VERSION__`。`*.template` 文件在复制时
去掉扩展名（`cjpm.toml.template` → `cjpm.toml`）。

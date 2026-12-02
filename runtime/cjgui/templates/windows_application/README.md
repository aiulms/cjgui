# Windows 应用起始模板

本目录是 CJGUI 开发预览 SDK 的 Windows 起始模板源，由
`platforms/windows/scripts/export_windows_sdk.py` 随包导出到 `templates/`，再由
`tools/create_app.ps1` 复制到包外工程并解析占位符。

| 模板 | 内容 |
| --- | --- |
| `ui_only/` | 纯手写界面：两个文本字段、两个动作、一行可见状态；不启动公开操作监听，也没有生成区域 |
| `mixed_form/` | 手写区 + 运行时生成区 + 同版 TCP/ACL 公开客户端；业务 owner 与字段声明在 `src/domain.cj` |
| `document_workbench/` | 单窗文档工作台：同版 `CjguiTextDocumentWorkspace` 的正文/版本/历史/文件绑定、A/B 授权文件、阅读模式、保存与关闭决策、公开 typed document client |
| `workspace_workbench/` | 两个真实窗口共享一个文档 owner；自带 `resources/`（图片）、`workspace.cfg` 与两份示例文档，建项后可直接构建运行 |
| `asset_library/` | 规则集消费者：图片、分组树、表格/列表/卡片视图、视图预设、生成区域与公开集合 |
| `prototype_host/` | 原型宿主：单窗与 v2 声明式多窗工作区；自带 `assets-project`（v1）与 `workspace-project`（v2 两窗四区域）两个示例项目 |

占位符：`__CJGUI_APP_NAME__`、`__CJGUI_SDK_RELATIVE__`、`__CJGUI_SDK_VERSION__`、
`__CJGUI_SDK_MANIFEST_SHA256__`、`__CJGUI_PACKAGE_VERSION__`。`*.template` 文件在复制时
去掉扩展名（`cjpm.toml.template` → `cjpm.toml`）。

模板必须自带正常启动所需的全部文件：`cjgui-app.json.template` 声明的 `workingDirectory`
目录要在模板内，源码里引用的相对图片要在该目录下；导出器对不完整的模板直接报错，
`create_app.ps1` 也不会补空目录或占位文件。`session.json` 这类运行中保存的工作会话
不属于模板输入，导出时排除。

应用根与资源根：`workingDirectory`（如 `resources`）只是资源根，进程在其中解析相对
资源路径；`tools/run_app.ps1` 另把应用根作为 `CJGUI_APP_ROOT` 传给应用，供其定位
配置、会话与文档。`workingDirectory: "app"` 时二者相同。

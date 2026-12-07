# CJGUI 开发预览 SDK（Windows x64）

这是一份**受控源码**开发预览包：包含同一 Git revision 的共同核心源码、Windows 原生桥、
同版清单、Windows 建项/构建/运行入口、六个起始模板和完整的 `cjgui-app-dev` 技能快照。
包内不含预编译 cjo/a、构建 target、旧交付或凭据；框架与 native 都在目标机器上按固定输入编译。

## 30 秒开始

```powershell
# 1) 建项（包外任意目录；SDK 用相对路径记录，移动时保持相对位置）
pwsh -NoProfile -File <SDK>\tools\create_app.ps1 -Template ui-only -Destination D:\work\my-app

# 2) 原生构建（首次约 7 分钟：框架 staged codegen 约 6 分钟 + 应用链接约 1 分钟）
pwsh -NoProfile -File <SDK>\tools\build_app.ps1 -AppRoot D:\work\my-app

# 3) 在当前交互桌面运行，并留下受限证据
pwsh -NoProfile -File <SDK>\tools\run_app.ps1 -AppRoot D:\work\my-app -RunName first-run
```

模板：`ui-only`（纯手写界面，不启动公开操作监听、无生成区域）、
`mixed-form`（手写区 + 运行时生成区 + 同版 TCP/ACL 公开客户端，共用一个业务 owner）、
`document-workbench`（单窗文档工作台：同版 `CjguiTextDocumentWorkspace` 的正文/版本/
撤销历史/文件绑定，A/B 授权文件、阅读模式、保存与关闭决策；模板内含同版 `client.py`
typed 客户端示例，只依赖本 SDK 与应用 descriptor）、
`workspace-workbench`（同一进程两个真实 Windows 顶层窗口 + 两个独立文档 + 两个可寻址
运行时生成区域：共享文档 owner、每视图绑定/聚焦、按窗口/区域 target 定向读写、结构
版本 CAS、关闭/重开窗口产生新目标身份、UTF-8 work-session 恢复逻辑工作区；模板内含
targeted `client.py`、主窗图片资源、`workspace.cfg` 与两份示例文档，建项后可直接构建运行，
只需本 SDK 与应用 descriptor）、
`asset-library`（规则集资产库：图片、分组树、表格/列表/卡片视图、视图预设、生成区域与
公开集合）、
`prototype-host`（原型宿主：单窗与 v2 声明式多窗工作区；模板内含 `assets-project`（v1）
与 `workspace-project`（v2，两窗四区域）两个示例项目）。

## 包内容

| 路径 | 内容 |
| --- | --- |
| `framework/` | 同一 revision 的递归生产源码（`runtime/cjgui/src` 全部生产 `.cj`，排除 `*_test.cj`，保留 `demo_support/` 等子目录）、同版 `cjpm.toml`、由实际导出集合生成的 `framework-sources.txt` |
| `framework/shared_operation_core/` | 同版共享操作核心（生产 `.cj`）与公开 Python 客户端（`client.py`、targeted 生成客户端 `cjgui_generated_client.py` / `cjgui_generated_edit.py`、文档 typed client `cjgui_document_client.py`、`cjgui_ui_document.py`、`example_generated_edit.py`）及其指南 |
| `framework/rule_set_application/` | `asset-library` 模板依赖的规则集生产包（同源导出，依赖路径改写为 `../shared_operation_core`，SDK 版本对齐） |
| `native/` | 同一 revision 的 21 文件 `split_v1` Windows x64 桥源码与公共 renderer 头；导出时校验 live 白名单，且在提交模式下要求 live 字节与提交一致 |
| `templates/` | 六个起始工程模板（`create_app.ps1` 用 `-Template ui-only` / `mixed-form` / `document-workbench` / `workspace-workbench` / `asset-library` / `prototype-host` 选择并解析占位符）；每个模板自带正常启动所需的资源与配置 |
| `tools/` | `create_app.ps1`、`build_app.ps1`、`run_app.ps1` |
| `skill/cjgui-app-dev/` | 随包应用开发技能快照（脚本 + references + assets，含版本与身份） |
| `VERSION.json` | 包版本、共同源 commit、仓颉 SDK、构建方式、技能版本 |
| `source-manifest.json` | 每个文件的大小/SHA-256/来源，构建前校验 |

## 源文件名长度

Windows 版仓颉 **1.1.5** 的 `cjc` / `cjc-frontend` 要求单个 `.cj` 文件名不超过
**206 字符**（207 即报 `No such file or directory`，与总路径长度无关）。导出器会把
超过 **140 字符**的 `.cj` 文件名确定性规范化为
`<前123字符>__<12位sha256>.cj`，并保留 `demo_support/` 等子目录；
`source-manifest.json` 的 `origin` 仍完整记录仓库原始路径，`VERSION.json` 记录
`framework_filename_max_chars` 与 `framework_shortened_source_count`。

## 依赖

- Windows 10/11 x64；PowerShell 7。
- 仓颉官方工具链 **1.1.5**，独立安装在 `D:\cangjie\1.1.5\cangjie`（可用 `-SdkRoot` 或
  `CJGUI_CANGJIE_HOME` 指定）。macOS 侧源码基线仍是 1.1.3，两个版本不要混用。
- MinGW-w64 GCC/AR（x86_64-w64-mingw32），本轮验证使用
  `D:\cjgui\tools\mingw64-15.2.0\mingw64\bin`；`build_app.ps1` 会校验目标三元组。
- 运行期依赖系统 D3D11/DXGI/WIC 与已安装的仓颉运行库；**没有**打包独立运行库，因此
  不能把单个 EXE 拷到任意电脑直接运行。

### Python（可选）

- 公开 Python 客户端（`framework/shared_operation_core/`、混合应用模板与文档工作台模板的
  `client.py`；后者随 create_app 生成并校验 SDK 清单 pin）
  和随包技能脚本需要 Python；纯 GUI 建项/构建/运行不需要。
- 随包技能要求 Python ≥ 3.11，公开客户端按 `python -X utf8` 运行（本轮验证环境 3.14）。

`VERSION.json` 记录共同源身份（`source_commit` / `source_mode`）、框架生产源数量与
`windows_renderer_source`：框架、`shared_operation_core`（含 Python 客户端与指南）、
`rule_set_application` 与 21 文件 native 闭包全部来自同一个 Git revision，不再有跨树
overlay 或 backport；`source-manifest.json` 的每个文件都有来源与 SHA-256。
工具、模板、技能与文档按导出时工作树逐文件记录。

支持范围与未验证边界见 [SUPPORT.md](SUPPORT.md)，接入与改版说明见
[DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md)。

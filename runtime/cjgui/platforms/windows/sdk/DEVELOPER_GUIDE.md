# 接入与改版

## 1. 建项

```powershell
pwsh -NoProfile -File <SDK>\tools\create_app.ps1 -Template ui-only -Destination D:\work\my-app -Name my_app
```

- 目标目录必须为空或不存在；不会覆盖已有文件。
- 工程写入 `cjgui-app.json`：模板类型、相对 SDK 路径、**创建时的 SDK 清单 SHA-256**、
  ready/closed 标记。
- 同时写入/追加 `AGENTS.md` 规则入口，指向随包技能的相对路径；已有 `AGENTS.md` 内容保留。
- `-Template mixed-form` 额外带 `src/domain.cj`（业务 owner）和 `client.py`（公开客户端）。

## 2. 业务与布局改版

`ui-only`：只改 `src/main.cj`——字段、按钮、状态文本都是普通 `cjguiComposable*` 声明，
事件在 `applyUiEvent` 中处理。

`mixed-form`：业务字段/校验规则在 `src/domain.cj`，界面在 `src/main.cj`。
新增一个字段的典型改动：

1. `formBinding()` 里加 `CjguiSharedFormFieldDescriptor`；
2. `contextSnapshot()` / `draftSnapshot()` 投影里加对应字段；
3. `editDraftText`（或 `editDraftBoolean`）接受新 fieldId，并在 `applyDraft` 落入已应用状态；
4. 需要在手写区显示时，在 `buildUi()` 里加一个输入；生成区与公开客户端**自动**从
   catalog 看到这个字段，无需再写第二份 schema。

以上全部在应用工程内，不需要改动 SDK、平台桥或生成器。

## 3. 构建

```powershell
pwsh -NoProfile -File <SDK>\tools\build_app.ps1 -AppRoot D:\work\my-app
```

- 首次构建编译框架（staged codegen：frontend → opt O0 → llc O1）并缓存到
  `my-app\.cjgui\windows\prebuilt`；之后只重建消费者（本机实测约 1–2 分钟）。
- 应用源码变化会重编消费者；SDK 清单或工具链变化会重建缓存与 target。
- 产物：`my-app\.cjgui\windows\build-receipt.json` 与 `delivery\main-<id>.exe`；
  失败时保留上一次已验交付，新失败写入 `last-failure.json`。
- 诊断：`logs\<runId>\` 保存每步 stdout/stderr、退出码、工具哈希与输入 pin。
- 常用参数：`-SdkRoot`（仓颉 SDK）、`-Gcc`/`-Ar`（C 工具链）、`-Jobs`、
  `-UpdateSdkPin`（有意升级 SDK 时接受新清单）、`-ForceInputs`（重建输入快照）。

## 4. 运行与读回

```powershell
pwsh -NoProfile -File <SDK>\tools\run_app.ps1 -AppRoot D:\work\my-app -RunName demo-1
```

证据目录：`my-app\.cjgui\evidence\demo-1\`（`stdout.log`、`stderr.log`、`resources.jsonl`、
`launch.json`、`run-result.json`）。应用在 stdout 打印：
`CJGUI_APP_READY`、业务回执（`ui-only` 为 `CJGUI_APP_OWNER ...`，混合应用为
`CJGUI_APP_DESCRIPTOR <path>` 等）、`CJGUI_APP_CLOSED`。

## 5. 混合应用的公开客户端

结构操作（`client.py`，同版随应用模板提供）：

```powershell
python -X utf8 -B my-app\client.py <descriptor path> inspect
python -X utf8 -B my-app\client.py <descriptor path> read
python -X utf8 -B my-app\client.py <descriptor path> create
python -X utf8 -B my-app\client.py <descriptor path> reorder
python -X utf8 -B my-app\client.py <descriptor path> reject
```

字段编辑/应用（同版生成客户端 `framework/shared_operation_core/cjgui_generated_client.py`，
按目录声明校验参数；示例只用于说明入口）：

```python
from cjgui_generated_client import GeneratedUiSession, SharedOperationArgument
s = GeneratedUiSession.connect(descriptor)
v = {f.field_id: f for f in s.fields()}["deliveryChannel"].draft_version
s.invoke_action("EDIT_DRAFT_TEXT", [9100], [
    SharedOperationArgument.string("fieldId", "deliveryChannel"),
    SharedOperationArgument.string("text", "api-value"),
    SharedOperationArgument.integer("expectedDraftVersion", v)])
v = {f.field_id: f for f in s.fields()}["deliveryChannel"].draft_version
s.invoke_action("APPLY_DRAFT", [9100], [
    SharedOperationArgument.integer("expectedDraftVersion", v)])
```

descriptor 含凭据，保留在私有目录，不要把内容写进报告。过期草稿会返回
`CONFLICT true` / `stale_draft` 且不改变已应用值。

## 6. 技能（需要 Python ≥ 3.11）

```powershell
python -X utf8 <SDK>\skill\cjgui-app-dev\scripts\identify.py --app D:\work\my-app
python -X utf8 <SDK>\skill\cjgui-app-dev\scripts\lookup.py --app D:\work\my-app --query 文本输入
```

`identify.py` 会把 `framework/` 识别为 `export_sdk` 并列出构建来源；`--verify-files` 可逐文件
核对 SDK 清单。

## 7. 多窗口工作区（workspace-workbench）

```powershell
pwsh -NoProfile -File <SDK>\tools\create_app.ps1 -Template workspace-workbench -Destination D:\work\my-workspace -Name my_workspace
$env:CJGUI_WORKSPACE_CONFIG = "D:\work\my-workspace\workspace.cfg"   # A|path / B|path
$env:CJGUI_WORKSPACE_SESSION = "D:\work\my-workspace\workspace.session"
$env:CJGUI_DESCRIPTOR_FILE = "D:\work\my-workspace\descriptor.txt"
pwsh -NoProfile -File <SDK>\tools\build_app.ps1 -AppRoot D:\work\my-workspace -WorkRoot D:\work\ascii-build
pwsh -NoProfile -File <SDK>\tools\run_app.ps1 -AppRoot D:\work\my-workspace -WorkRoot D:\work\ascii-build -RunName ws-1
```

同一进程内有两个真实顶层窗口、两个独立文档和两个可寻址运行时生成区域。正文/版本/
撤销历史/文件绑定仍只有一份 `CjguiTextDocumentWorkspace`；窗口/视图只持有绑定文档、
选区与生成结构。窗口目标由平台宿主发布（`win-<id>-<generation>`），区域目标由应用在
`CjguiSharedOperationTargetedGeneratedUiProvider` 中发布（`rgn:<window>:<region>:<windowGeneration>:<bindingGeneration>`）。
重开窗口或重新绑定视图会退役旧 token；结构提交按 `STRUCTURE_VERSION` CAS；正文读写按
文档版本 CAS。`client.py` 的 `windows` / `window-context` / `targets` /
`target-*` / `doc-*` 命令只依赖本 SDK 与应用 descriptor。会话文件保存文档关系、窗口
开关与各视图绑定，重启产生新的窗口/区域目标身份。

## 8. 文档工作台（document-workbench）

```powershell
pwsh -NoProfile -File <SDK>\tools\create_app.ps1 -Template document-workbench -Destination D:\work\my-docs -Name my_docs
$env:CJGUI_MINGW_BIN = "D:\cjgui\tools\mingw64-15.2.0\mingw64\bin"
pwsh -NoProfile -File <SDK>\tools\build_app.ps1 -AppRoot D:\work\my-docs -WorkRoot D:\work\ascii-build
pwsh -NoProfile -File <SDK>\tools\run_app.ps1 -AppRoot D:\work\my-docs -WorkRoot D:\work\ascii-build -RunName docs-1
```

工作台只打开应用授权文件：在应用/运行目录放 `workbench.cfg`（UTF-8，一行 `KEY|PATH`，
Windows 路径不含 `|`），或启动前设置 `CJGUI_DOCUMENT_WORKBENCH=<cfg 绝对路径>`。
窗口内也可输入授权文件绝对路径后“打开路径”。A/B 按钮只消费该配置顺序；
`OPEN_DOCUMENT` 公开动作同样只消费应用队列，不接受调用方任意路径。

正文 owner 是 `framework/shared_operation_core` 里的 `CjguiTextDocumentWorkspace`：
文档版本、聚合上下文版本、选区（UTF-8 字节）与撤销历史都由它持有。空间分配：标题、
说明、路径行、文档行、动作行与状态行按固定高度占位，正文获得窗口剩余高度并在正文内部
滚动（窗口增高时增量给正文）；窗口低于固定 chrome + 正文最小高度时整页滚动接管，窄宽度
下动作按钮换行。

模板生成的 `client.py` 只依赖本 SDK 与运行应用的 descriptor（创建时记录了 SDK 相对路径
与清单 pin，并在运行时校验）。启动前可设 `CJGUI_DESCRIPTOR_FILE=<文件>` 让应用把
descriptor 路径写入固定文件：

```powershell
python -X utf8 -B <应用>\client.py --descriptor <descriptor> target  --resource 7201
python -X utf8 -B <应用>\client.py --descriptor <descriptor> read    --resource 7201 --all --output read.json
python -X utf8 -B <应用>\client.py --descriptor <descriptor> replace --resource 7201 --start 10 --end 19 --text "新的文本"
python -X utf8 -B <应用>\client.py --descriptor <descriptor> cas-demo --resource 7201
python -X utf8 -B <应用>\client.py --descriptor <descriptor> open
python -X utf8 -B <应用>\client.py --descriptor <descriptor> close --resource 7201 --decision save
```

`read` 的范围是 UTF-8 字节（不是 UTF-16 偏移）；`replace` 按目标文档版本做 CAS，
`cas-demo` 用旧目标重放一次以显示过期拒绝。Undo/Redo、保存与关闭决策仍走窗口，公开
协议不为它们扩权。直接使用库时把 `framework/shared_operation_core` 加入 `sys.path`，
用 `SharedOperationClient.from_descriptor(path)` 与
`DocumentClient(..., binding_contract="fixed_text_document_workspace")`。

## 路径与工作根（重要）

- SDK 与应用项目可以放在含空格、中文的路径下，相对 SDK 路径也支持空格。
- 构建输出目录必须是 ASCII：`build_app.ps1 -AppRoot <应用> -WorkRoot D:\cjgui\work\<ascii>`，
  运行时的 `run_app.ps1` 传同一个 `-WorkRoot`（以及可选 `-EvidenceRoot`）。
- 不传 `-WorkRoot` 时输出默认落在应用目录下；若该路径含中文，构建会在 cjpm 依赖扫描阶段失败。

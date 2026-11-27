# Windows 文档工作台模板

单窗文档工作台：正文、文档身份/版本、撤销历史与文件绑定都由随包共同核心
`CjguiTextDocumentWorkspace` 持有；窗口是可读、可编辑、可保存的投影，公开客户端
通过同样随包的 descriptor 读取 UTF-8 正文范围并按版本作局部替换。

## 建项与运行

```powershell
pwsh -NoProfile -File <SDK>\tools\create_app.ps1 -Template document-workbench -Destination D:\work\my-doc-app
$env:CJGUI_MINGW_BIN = "D:\cjgui\tools\mingw64-15.2.0\mingw64\bin"
pwsh -NoProfile -File <SDK>\tools\build_app.ps1 -AppRoot D:\work\my-doc-app -WorkRoot D:\work\ascii-build-root
pwsh -NoProfile -File <SDK>\tools\run_app.ps1 -AppRoot D:\work\my-doc-app -WorkRoot D:\work\ascii-build-root -RunName doc-1
```

`-WorkRoot` 必须是 ASCII 路径（cjpm/cjc 对非 ASCII 输出路径的限制；应用与 SDK 本身
可以在含空格或中文的目录）。应用根目录会同时生成同版公开客户端示例 `client.py`。

## 授权文件

工作台只打开应用显式授权的文件。两种等价入口：

1. 在应用目录或运行目录放 `workbench.cfg`（UTF-8，一行一份）：

   ```
   A|D:\work\docs\a.txt
   B|D:\work\docs\b.txt
   ```

2. 启动前设置 `CJGUI_DOCUMENT_WORKBENCH=<workbench.cfg 的绝对路径>`。

窗口内也可以直接在“文件路径”里输入一份授权文件的绝对路径后按“打开路径”。
A/B 按钮只消费上述配置顺序；`OPEN_DOCUMENT` 公开生命周期动作同样只消费该列表，
不接受调用方任意路径。

## 窗口操作与空间分配

- **打开**：打开路径 / A / B；同一路径已打开时切换而不是重复登记。
- **保存**：把当前文档正文按文件绑定写回原路径（新目标不覆盖已有文件；外部变更会
  返回 `external_file_conflict` 而不是静默覆盖）。
- **阅读模式**：正文保持可滚动、可选择、可复制；写入被业务层拒绝并重新投影 owner
  正文，owner/文件不变。切回编辑后继续写同一正文档。
- **撤销/重做**：进入 workspace 历史，与窗口编辑、公开客户端替换共用同一条历史。
- **关闭文档/关闭窗口**：未保存时进入“保存并关闭 / 放弃更改 / 取消”；取消保留窗口
  和可继续编辑的正文；保存失败保留窗口并显示真实原因。

空间分配：标题、说明、路径行、文档行、动作行与状态行按固定高度占位，正文获得窗口
剩余高度并在正文内部滚动；窗口增高时多出的高度全部给正文。当窗口高度小于“固定
chrome + 正文最小高度”时，整页滚动视口接管，滚轮可把状态行和动作行滚入视口，动作
按钮在窄宽度下自动换行。滚轮在正文上滚动正文内容，在其它区域滚动整页。

## 公开客户端（只依赖本 SDK 与应用）

应用在 stdout 打印 `CJGUI_APP_DESCRIPTOR <path>`。若启动前设置
`CJGUI_DESCRIPTOR_FILE=<任意可写文件>`，应用还会把 descriptor 路径写入该文件，方便
后续命令复用。模板生成的 `client.py` 使用本应用创建时记录的 SDK 里的同版 typed
client，并校验 SDK 清单 pin：

```powershell
# 打开 A 后（窗口状态显示 a.txt#7201 v0），descriptor 取自启动输出或 CJGUI_DESCRIPTOR_FILE
python -X utf8 -B .\client.py --descriptor <descriptor> target  --resource 7201
python -X utf8 -B .\client.py --descriptor <descriptor> read    --resource 7201 --all --output read.json
python -X utf8 -B .\client.py --descriptor <descriptor> replace --resource 7201 --start 10 --end 19 --text "新的文本"
python -X utf8 -B .\client.py --descriptor <descriptor> cas-demo --resource 7201
python -X utf8 -B .\client.py --descriptor <descriptor> open
python -X utf8 -B .\client.py --descriptor <descriptor> close --resource 7201 --decision save
```

- `read`/`replace` 的 start/end 是 UTF-8 **字节**范围，不是 UTF-16 偏移。
- `replace` 使用目标当前的文档版本；`cas-demo` 先做一次合法替换，再用同一个旧目标
  重放，得到可见的过期 CAS 拒绝，不改变正文与文件。
- 请求的范围/权限/版本由应用与共享协议校验；客户端不打开任意路径，也不新增
  Undo/Redo/保存权限。UNDO/REDO、文件保存与关闭决策仍由窗口的人机入口执行。
- 直接使用库时：把 `<SDK>\framework\shared_operation_core` 加入 `sys.path`，再用
  `client.SharedOperationClient.from_descriptor(path)` 与
  `cjgui_document_client.DocumentClient(transport, binding_contract="fixed_text_document_workspace")`。

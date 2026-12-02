# Windows 多窗口工作区模板

同一进程中的两个真实 Windows 顶层窗口、两个独立文档、两个可独立寻址的运行时
生成区域。两个窗口的正文视图共享**同一个** `CjguiTextDocumentWorkspace`：同一
documentId 的正文、版本、撤销历史与文件绑定只有一份；窗口/区域各自持有绑定的
文档、选区与生成结构。手写按钮与运行时生成区域共用同一个生成业务 owner。

## 建项、配置与运行

```powershell
pwsh -NoProfile -File <SDK>\tools\create_app.ps1 -Template workspace-workbench -Destination D:\work\my-workspace
$env:CJGUI_MINGW_BIN = "D:\cjgui\tools\mingw64-15.2.0\mingw64\bin"
pwsh -NoProfile -File <SDK>\tools\build_app.ps1 -AppRoot D:\work\my-workspace -WorkRoot D:\work\ascii-build-root
pwsh -NoProfile -File <SDK>\tools\run_app.ps1 -AppRoot D:\work\my-workspace -WorkRoot D:\work\ascii-build-root -RunName ws-1
```

`-WorkRoot` 必须是 ASCII 路径。应用与 SDK 目录可以包含空格或中文。启动后主窗与
次窗各显示一份文档；`打开A/打开B/切到A/切到B/保存/关闭文档/关闭窗口/重开次窗`
为手写入口；`运行时生成区域` 是公开可定向的结构。

新建的项目开箱即可构建运行，自带：

- `resources/workspace-beacon.png`：主窗任务区显示的图片（与框架
  `resources/composable-beacon.png` 同一字节，SHA-256
  `9844e79644ffd9e8c77f4fdae1ed3a142f2223bef757fb46970ecf3e809f3b21`）。
- `workspace.cfg`：一行一份文档（UTF-8，`LABEL|路径`）。相对路径以该文件所在目录
  为准（默认即应用根），绝对路径按原样使用；默认指向下面的两份示例文档。
- `docs/a.txt`、`docs/b.txt`：示例文档。

### 应用根与资源根

`cjgui-app.json` 的 `workingDirectory: "resources"` 指定**资源根**：进程工作目录，
相对图片路径在这里解析。`workspace.cfg`、`workspace.session` 与界面文档
`workspace.session.ui.json` 属于**应用根**：包内 `tools/run_app.ps1` 把应用根作为
`CJGUI_APP_ROOT` 传给应用。显式的 `CJGUI_WORKSPACE_CONFIG` / `CJGUI_WORKSPACE_SESSION`
/ `CJGUI_WORKSPACE_UI_DOCUMENT` / `CJGUI_DESCRIPTOR_FILE` 仍然优先（给绝对路径）；
不经包内入口、也没有 `CJGUI_APP_ROOT` 时，沿用按工作目录解析的旧行为。

## 窗口、区域与所有权

- 两个窗口都是真实的 Win32 顶层窗口，同一进程、各自独立 native session 与输入焦点。
- 文档 owner 只有一份：同一 documentId 在两个窗口里编辑会互相同步版本；不同文档互不串写。
- 两个生成区域各自绑定同一业务 owner 的不同投影（各自结构版本），手写按钮与生成区域
  使用同一 owner 的字段与动作。
- 保存 写入原文件绑定；关闭窗口只关闭该视���，仍被其他窗口引用的文档不失活；
  显式 关闭文档 在脏文档上先要求保存。
- 逻辑工作区（有哪些文档、哪些窗口、各视图绑定哪个文档、生成区域绑定）写入
  `CJGUI_WORKSPACE_SESSION` 指定的 work-session 文件，重启恢复的是逻辑关系；新的运行
  产生新的窗口/区域目标身份。

## 公开客户端

应用在 stdout 打印 `CJGUI_APP_DESCRIPTOR <path>`；设置 `CJGUI_DESCRIPTOR_FILE` 后会
写入该文件。模板生成的 `client.py` 只依赖本 SDK 与应用 descriptor，并校验
`cjgui-app.json` 记录的 SDK 清单 pin。常用命令：

```powershell
python -X utf8 -B .\client.py --descriptor <descriptor> windows
python -X utf8 -B .\client.py --descriptor <descriptor> window-context <window-token>
python -X utf8 -B .\client.py --descriptor <descriptor> targets
python -X utf8 -B .\client.py --descriptor <descriptor> target-structure <region-token>
python -X utf8 -B .\client.py --descriptor <descriptor> target-fields <region-token>
python -X utf8 -B .\client.py --descriptor <descriptor> target-submit <region-token> <expected-version> <payload-file>
python -X utf8 -B .\client.py --descriptor <descriptor> doc-read <resource-id> --all
python -X utf8 -B .\client.py --descriptor <descriptor> doc-replace <resource-id> --start <b> --end <b> --text <text>
```

`target-submit` 使用结构版本 CAS：过期版本、未知/已退役目标、不同 owner 的字段写入
按公共协议各自的 reason 拒绝，不会替换成当前焦点窗口或第一个活窗口。正文范围读写使用
UTF-8 字节范围与文档版本 CAS；窗口/区域 token 由应用按窗口代次与绑定代次生成，关闭或
重开窗口产生新 token。

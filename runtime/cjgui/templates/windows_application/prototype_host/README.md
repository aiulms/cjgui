# prototype-host（Windows 成熟原型宿主）

复用共同 `runtime/cjgui/examples/prototype_host_app` 的业务、界面定义和公开入口；
Windows 仅补宿主适配：单窗走 Windows 平台宿主，v2 声明式工作区（`prototype.json`
声明多个 `windows`）走 `PrototypeWorkspaceSession` / `PrototypeWorkspaceMultiHost`，
窗口生命周期复用 `CjguiWindowsWorkspaceHost`。

随包两个示例项目，都通过公开参数 `--project <目录>` 打开（相对路径以应用根为准）：

- `assets-project`：v1 资产项目夹具（默认启动参数）。公开集合目录/预算/分页由同一
  `PrototypeWorkspaceSession` 发布。
- `workspace-project`：v2 声明式工作区。两个窗口 `library`（`navigation` + `detail`）、
  `review`（`shared` + `separate`），四个区域共用同一个 `notes` 实体：`detail` 跟随当前
  记录，`shared`/`separate` 分别固定绑定 `first`/`second`。会话写入项目目录的
  `session.json`，各区域界面文档在 `ui/`。

打开 v2 工作区：把本应用 `cjgui-app.json` 的 `arguments` 改为
`["--project", "workspace-project"]`，再用包内 `tools/run_app.ps1` 启动；或直接运行
`main.exe --project <项目目录>`。仅校验声明可运行 `main.exe --workspace-check
workspace-project`（无窗口）。

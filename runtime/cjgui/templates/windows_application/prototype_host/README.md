# prototype-host（Windows 成熟原型宿主）

复用共同 `runtime/cjgui/examples/prototype_host_app` 的业务、界面定义和公开入口；
Windows 仅补单窗宿主适配。`assets-project` 为测试资产项目夹具，正常启动时通过
`--project` 打开。公开集合目录/预算/分页由同一 `PrototypeWorkspaceSession` 发布。

# 通用原型宿主 · 鸿蒙接入

本示例是共同 `PrototypeWorkspaceController/Session/RegionRuntime` 的正常消费方。
OHOS 接缝位于 `ohos/ohos_consumer_seam.cj`，宿主模板由 SDK 的
`create-ohos-application.sh --business ... --business-package cjgui_prototype_host` 复制。

## 公开项目入口

```sh
hdc fport tcp:17856 tcp:7856
python3 tools/proto_project.py export workspace.bundle.json
python3 tools/proto_project.py import workspace.bundle.json ExternalNotes
# App 返回 restart_required；同一 HAP 重新打开后加载新项目
```

项目包仍是既有目录格式（`prototype.json`、`data/*.json`、`ui/*.json`、资源、`session.json`）。
导入只写 `projects/<name>` 与 `projects/active.txt`；失败不覆盖当前项目。示例包见
`examples/external-project.bundle.json`。

## 键盘

OHOS 宿主把平台键盘遮挡上沿作为窗口几何传入共享控制器。紧凑布局在键盘打开时收起
列表区、保留详情表单与取消/应用行；不硬编码设备键盘高度，也不重建文本草稿/焦点。

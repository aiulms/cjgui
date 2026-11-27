# 笔记多窗口工作区示例（v2）

这是 `cjgui.prototype-workspace.v2` 的可复制项目源，固定包含笔记库、A 编辑器、A 只读预览和 B 编辑器四个窗口。A 与预览固定绑定 `note-a`，B 固定绑定 `note-b`；在笔记库中选择记录不会改变这些固定绑定。

A 的正文使用公开 `input` 样式，未聚焦时仍呈现为输入区域。B 的标题和正文沿用相同样式。A 预览使用随亮暗主题变化的 `body` 正文样式，区域的 `readonly: true` 声明保持只读。

## 独立打开

将整个 `notes-windows-v2` 目录复制到一个新的、可写的位置，再把**副本目录**交给宿主的 `--project` 参数。宿主仓库内的示例源只作为模板，不要直接对它启动可写会话。

例如从 `runtime/cjgui/examples/prototype_host_app` 启动：

```sh
cp -R examples/notes-windows-v2 "$HOME/notes-windows-v2-copy"
./run.sh --project "$HOME/notes-windows-v2-copy"
```

`--project` 指向包含 `prototype.json` 的目录。运行时的工作区/区域 session 文件会按声明写入所选项目目录；因此把新副本作为项目打开，可将这些运行状态留在副本中，不会覆盖仓库里的示例源或其他项目数据。

示例源不包含 `session.json`、区域 session 文件或其他用户状态。分享或重置时从干净示例源重新复制即可。

# mixed-form（Windows 混合界面起始应用）

手写区、运行时生成区与公开客户端共用**同一个业务 owner**：

- `src/domain.cj`：业务字段声明（`formBinding`）、草稿状态与校验、动作描述符、公开操作执行；
  它随工程一起存在，改字段/规则只改这里，不需要改 SDK。
- `src/main.cj`：手写区节点、生成区挂载（`CjguiGeneratedUiWindowRegion`）、公开连接授权。
- `client.py`：同版公开 Python 客户端，按 descriptor 使用 TCP/ACL 提交生成结构与业务动作。

生成区的 catalog 由 `domain.formBinding()` 派生，所以新字段会同时出现在生成区与公开客户端，
不需要维护第二份 schema。

启动打印 `CJGUI_APP_READY`、`CJGUI_APP_DESCRIPTOR <path>`、`CJGUI_APP_PROTOCOL …`；
手写"应用草稿"按钮打印 `CJGUI_APP_APPLY …`；关闭打印 `CJGUI_APP_CLOSED`。

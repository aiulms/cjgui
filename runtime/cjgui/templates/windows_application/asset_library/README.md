# asset-library（Windows 规则集/资产库消费者）

该模板直接携带已批准的 `rule_set_window_app` 业务、界面和公开操作源码，
只把窗口宿主替换为 Windows 薄适配（`src/windows_host_compat.cj`）。
业务 domain、字段、集合、图片声明和生成区域均来自共同资产包，不另建
Windows 字段表或集合状态机。

启动打印 `CJGUI_RULE_SET_READY DESCRIPTOR_PATH …`；公开客户端按 descriptor
使用同版 `client.py`/`cjgui_generated_client.py`。集合、图片和窗口输入的正常
链按最终 SDK 的实际反馈验收。

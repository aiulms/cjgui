# Linux 原型宿主

从 Linux 开发 SDK 创建应用后，在应用目录运行 `./run.sh build`。项目使用现有
`cjgui.prototype-workspace.v2` 声明。编辑项目的 `prototype.json`、数据和界面文档后，
用同一可执行文件打开。将样例复制到可写的外部目录开始。

```bash
cp -R prototype-templates/workspace "/可写目录/External Project"
./run.sh run -- --project "/可写目录/External Project" --no-connection
./run.sh run -- --project "/可写目录/External Project" --collaboration
```

应用的 `CJGUI_PROTOTYPE_WORKSPACE_DESCRIPTOR` 输出是本次连接的 descriptor 路径。获取者
同时获得其声明的本机编辑权限。用 `python3 model-tools/client.py DESCRIPTOR get` 查询动作，
用 `python3 model-tools/client.py DESCRIPTOR --help` 查看客户端命令。
窗口目标供 `get_window_progress`、`get_window_interaction` 使用，区域目标供
`GeneratedUiTargetSession` 使用，业务动作取同次区域字段读回的数字资源 id。

使用同目录的 `cjgui_generated_client.py` 获取结构、字段和票据。从应用目录启动
`PYTHONPATH=model-tools python3`，先把 `descriptor` 设为启动输出的路径。
第一条打印的目录列出每个窗口名、区域名和区域目标。把选中行的目标写入 `region_token`，
即可读取对应状态。

```python
from cjgui_generated_client import GeneratedUiSession, GeneratedUiTargetSession

session = GeneratedUiSession.connect(descriptor)
print(session.ui_targets())
target = GeneratedUiTargetSession(session, region_token)
print(target.capabilities())
print(target.snapshot())
print(session.target_form_state(region_token))
```

编辑用动作目录中的 `EDIT_DRAFT_TEXT` 或 `EDIT_DRAFT_BOOLEAN`。传入 `region` 参数、
数字 owner 目标和同次 `target_form_state(...).state_version`。文本参数通过客户端的 `STRING` 类型
原样传输。若该字段属于复合实例，同传目录发现的 `instance` 键及该实例的状态和 owner。
`APPLY_DRAFT` 和 `CANCEL_DRAFT` 使用同一目标及新的版本。窗口中的应用与还原按键
操作这些字段的同一草稿。窗口重开或区域换绑后重新查询目录。

```python
from client import SharedOperationArgument

form = session.target_form_state(region_token)
field = target.capabilities().field("body")
response = session.invoke_action(
    field.writer, [form.owner_resource_id],
    [SharedOperationArgument.string("region", region_token),
     SharedOperationArgument.string("field", field.field_id),
     SharedOperationArgument.string(field.argument, "新的正文")],
    expected_version=form.state_version)
print(response.raw)
```

「保存界面」写各活动区域的关联界面文件，「保存会话」写声明中的工作区会话文件。
下一次从同一项目路径打开时恢复已保存的内容，并重新建立窗口和区域连接身份。
关闭有草稿或未保存界面的窗口时，可点「继续编辑」撤回关闭意图。

创建、构建和运行命令见 SDK 根目录的 README，公开客户端帮助也随生成应用的
`model-tools` 交付。

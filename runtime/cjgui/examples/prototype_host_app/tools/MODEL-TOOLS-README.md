# 模型工具（随 CJGUI 原型宿主交付）

这一目录是外部 AI 操作原型界面的公开客户端，与宿主使用同一套公开协议；
没有私有钩子、不内嵌模型服务。目录可随 app 一起搬移，命令中的路径请加引号。

## 依赖

- Python **3.10+**。先用 `python3 --version` 核对你实际调用的解释器版本；
  不满足时请换一个 3.10+ 的解释器运行（不要改写工具本身）。
- 除 Python 标准库外无其他依赖；图形应用本身零编译依赖。

## 文件

- `cjgui_generated_edit.py` — 发现能力、初始化首版结构、编辑计划本地预检、
  提交候选并拿精确读回、导入/导出界面文档。
- `cjgui_generated_client.py` / `client.py` — 同源 typed 公开客户端（上面工具的基座，
  也可被模型直接 import 使用）。
- `cjgui_ui_document.py` — 界面文档（cjgui.ui-document v1）读写。
- `readback.py` — 单区域 legacy 连接的字段状态读回。工作区连接可用 `client.py generated-fields --target` 检查指定区域。

## 多窗口工作区

```sh
python3 client.py "$DESCRIPTOR" context-summary
python3 client.py "$DESCRIPTOR" window-targets
python3 client.py "$DESCRIPTOR" window-context "$WINDOW_TARGET"
python3 client.py "$DESCRIPTOR" generated-targets
python3 client.py "$DESCRIPTOR" generated-fields --target "$REGION_TARGET"
python3 cjgui_generated_edit.py "$DESCRIPTOR" --target "$REGION_TARGET" show
```

把目录返回的窗口 token 填入 `WINDOW_TARGET`，区域 binding token 填入
`REGION_TARGET`。多窗口项目的目录行包含 `windowTarget`、`view`、
`entityHex`、`recordHex`、`recordMode`、`owner` 和 `readonly`。
`entityHex` 与 `recordHex` 是 UTF-8 十六进制，空记录用 `-` 表示。用实体与
稳定记录 key 匹配已打开视图，再以表单的 `FORM_STATE TARGET` 核对该区域的
数字 owner。字段 `AVAILABLE` 和 `ACTION_STATE` 给出该视图的实时可用性。
`generated-targets` 的 `readonly=1` 表示这个区域只读。
`READONLY` 是底层字段声明，同一字段在预览可返回 `READONLY 0` 与
`AVAILABLE 0 / readonly_region`。此时正文可阅读和选择，业务写入须定位同一
实体及记录的可写区域。结构操作权限见公开动作目录。
`CAN_APPLY` 和 `READONLY` 分别描述 owner 表单校验与字段定义。

对指定区域执行表单动作时，`FORM_VERSION` 取最新字段读回的 `FORM_STATE VERSION`，
`OWNER_ID` 取同一行的 `TARGET`。例如在 `ACTION_STATE APPLY_DRAFT` 可用时，应用窗口
刚输入的草稿。

```sh
python3 client.py "$DESCRIPTOR" invoke "$FORM_VERSION" APPLY_DRAFT \
  --target "$OWNER_ID" --arg "region=STRING:$REGION_TARGET"
```

同一实体内的 owner 可有多个区域，不同实体的 owner 数字可以相同。每次表单调用
都传区域 token 和该区域的 owner ID。`CANCEL_DRAFT`
用同样的参数。`EDIT_DRAFT_TEXT` 同时接收 `field=STRING:字段ID` 与
`text=STRING:正文`。`stale_version` 后重读字段再决定是否继续。
正常关窗后可在概览找对应的 `WORKSPACE_REOPEN_…` 动作。
遇到 `unknown_target` 时重新读取目录，后续使用新 binding。

### 从集合选择记录

从 `context-summary` 的 `collection_indexes` 取得目录资源 ID，按同一 ID
在 `resources[].fields` 读取 `entity`、`region`、`windowTarget`、
`selectedKey`、`selectionAction` 和 `selectionVersion`。分页读回的行
提供稳定 `key`、名称和该实体内的 `association`。

```sh
python3 client.py "$DESCRIPTOR" --json context-summary
python3 client.py "$DESCRIPTOR" collection-index "$COLLECTION_ID"
python3 client.py "$DESCRIPTOR" invoke "$SELECTION_VERSION" SELECT_RECORD \
  --target "$COLLECTION_ID" --arg "key=STRING:$RECORD_KEY"
```

目录 `version` 用于范围续读，动作版本取 `selectionVersion`。读取目录不会
执行选择或移动视口。当前手写列表会物化被裁剪的行，可用对应窗口的
`window-interaction` 检查滚动视口。选择后重读目录与 `generated-targets`。
`recordMode=fixed` 的视图继续绑定原记录。`recordMode=selection` 的视图在实际
换 owner 时获得新 token。匹配实体和 key 后才对可写表单操作。目录可能包含还没有
任何已打开编辑视图的记录。

### 保存与继续

通过概览的 `RESOURCE` 取得项目 ID 和最新上下文版本。使用项目 ID 读取持久化状态。

```sh
python3 client.py "$DESCRIPTOR" --json context-summary --target "$PROJECT_ID"
python3 client.py "$DESCRIPTOR" invoke "$CONTEXT_VERSION" WS_SAVE_UI
python3 client.py "$DESCRIPTOR" invoke "$CONTEXT_VERSION" WS_SAVE_SESSION
```

项目读回的 `owner_state` 在 `save_state=` 后有一段 JSON。
`work_session_dirty` 对照成功加载或保存的会话基线。`ui_documents` 按仍开放的区域
给出已接受界面的 `dirty`，待接受的结构继续查询候选票据。值 `null` 表示状态未知。
两个保存动作都可从项目读回后调用，调用后重读状态。

- `WS_SAVE_UI` 保存开放窗口已接受的界面文档，业务草稿和应用值各自保留。
- `WS_SAVE_SESSION` 保存工作区会话，包括各对象的草稿和应用值，以及选中项、筛选、
  列数和主题。未应用草稿可随会话恢复。
- 草稿是否尚待处理，读取目标字段的 `DRAFT_VERSION` 与 `APPLIED_VERSION`。
  即便会话已保存，窗口仍按现有脏保护提示是否继续关闭。

## 首次生成（生成区为空）

```sh
python3 cjgui_generated_edit.py "$DESCRIPTOR" capabilities      # 组件/字段/动作/预算
# 写 first-structure.json：顶层 {"node": {key, kind, properties{}, children[], field?}}
python3 cjgui_generated_edit.py "$DESCRIPTOR" init first-structure.json
python3 readback.py "$DESCRIPTOR"
```

初始化只要求生成区**没有节点**（版本号本身不代表内容；宿主在多会话版本带下会把
空区发布为非零版本）。已有节点的结构必须用编辑计划续改，init 会以
structure_not_empty 拒绝隐式覆盖。

## 续改（已有结构）

```sh
python3 cjgui_generated_edit.py "$DESCRIPTOR" show              # base_version 取 STRUCTURE_VERSION
# 写 plan.json：{"base_version": N, "operations": [{"op": "set_property"|"insert"|...}]}
python3 cjgui_generated_edit.py "$DESCRIPTOR" preview plan.json # 本地预检，不提交
python3 cjgui_generated_edit.py "$DESCRIPTOR" apply plan.json   # 一次候选 + 精确读回
python3 cjgui_generated_edit.py "$DESCRIPTOR" ui-export "$PROJECT/ui/main.json"
```

## 语义提醒

- `preview` 是本地预检；acceptance 由宿主端决定，以 `apply` 的读回为准。
- 编辑计划的 `base_version` 过期会被拒绝（stale_base_version）：重读 `show` 后重做计划。
- 结构提交只改界面结构，不替用户写业务值；字段写入走真实 owner（Apply/Cancel 同窗口）。
- 筛选把选中记录筛掉时，字段与 Apply/Cancel 以 record_not_in_filter 具名停用；
  此时不要写入，等用户清除筛选。
- 宿主关闭后 descriptor 失效；重开项目后重新生成 AI-CONNECTION.md 再继续。

# 发布 macOS 声明式原型

配套宿主用于单窗口 v1 声明项目。本版配套使用 CJGUI r73 macOS 源码 SDK
`b4d00a0af89981b143c78b02e253878ab0c63d988b5ab7871fbfc83f4c87d7cd`。
作者从此入口建项、运行和发布。接收方只需要具名的 `.app`，可以搬移后双击打开。

## 准备一次宿主

作者机器需要 Apple Silicon Mac、同版 SDK、Cangjie 1.1.3、Command Line Tools
和 Python 3.11 或更新版。给已有预构建宿主时，令 `HOST` 指向其目录，从下一节开始。
下面各路径可含空格，工作目录和发布目标的父目录须先存在。

```sh
KIT="/path/to/Prototype macOS Kit"
SDK="/path/to/CJGUI SDK"
HOST="/path/to/Prepared Prototype Host"
export CANGJIE_HOME="/path/to/cangjie-1.1.3"
python3 "$KIT/prototype_macos.py" prepare --sdk "$SDK" --work "$HOST"
```

`prepare` 核对 SDK 源锁和逐文件身份，以正常 Mac runner 编译并签名宿主。
使用相同的 SDK 和宿主编译输入再次准备时，`prepare` 返回 `compiled: false`。
`prepare`、`new`、`run` 和 `publish` 会核对配套宿主源码、实际使用的入口、构建配置和固定资源。
配套说明更新后仍可复用同源宿主。新版工具提示宿主不匹配时，将 `HOST` 改为另一个尚不存在的目录，
用上面的 `prepare` 命令准备一次。旧工作目录仍可和原配套使用。
`HOST/host-manifest.json` 记录来源源码、实际编译源码和固定资源的摘要。
`build-provenance.json`、`runner-inputs/`、`compiled-cjpm.toml`、`runner-cjpm.toml`
和链接原件记录实际配置和构建结果。
使用 `--build-log /path/to/new-file.log` 可保留完整编译日志。
每个项目的建项、运行和发布都使用已准备好的宿主。

## 建项并编写业务

```sh
PROJECT="/path/to/My New Project"
python3 "$KIT/prototype_macos.py" new --work "$HOST" --project "$PROJECT" --template blank-list
```

`blank-list` 是列表和详情起点，`blank-form` 用于单对象表单。
也可查看 `HOST/host-source/projects` 中同版列表、表单和卡片的完整声明。
编辑新项目里的 `prototype.json`，保留 `schema: "cjgui.prototype-project.v1"`。
给项目稳定的 `id`，给窗口可读的 `title`。
`fields` 的 `id` 同时供生成控件和业务读取；`sourceField` 指向记录属性。
文本字段可用 `required: true`、`maximumLength` 和 `error` 声明校验；
也支持 `integer`、`boolean` 与 `select`。动作从公开目录获取。

若用单独记录文件，把 `records.file` 设为 `data/records.json` 等项目内相对路径。
文件可以是记录数组，也可以是含 `records` 数组的对象。每条记录给稳定 `id`，
再填 `titleField`、`filterField` 和字段引用的属性。少量记录也可写在声明的
`records.records` 数组。已可运行的项目关闭后再修改初始记录，重新打开时读这份声明。
reader 视图将记录 `id` 用于正文保存文件名，请为每条记录填写单一文件名段，例如 `章节一`。
每条记录必须有独立的正文路径。即使声明中字符串不同，当前卷若将两个文件名视为同一路径，
发布验证也会指出冲突记录。已有项目若报告这种冲突，应先保留正文，再明确每份正文的记录归属。

### 在列表行显示会换行的摘要

单窗口 `view: "list"` 可在 `records` 中加入 `"summaryField": "abstract"`。
`abstract` 填已声明的 `kind: "text"` 字段 ID，字段的 `sourceField` 决定数据文件属性。
这会使用变高列表。摘要随可用宽度自然换行，最多显示四行，详情仍使用完整字段。
列表读取已应用的值。编辑详情后通过原有 Apply 更新摘要，再用「保存会话」持久化。
省略 `summaryField` 时使用原来的固定行高列表，`view: "cards"` 继续使用卡片网格。

每条记录使用唯一的稳定 `id`。在列表中按标题筛选，或把行上显示的键填入「记录键」并点「定位」。
定位使用当前筛选结果并保留原选择，看到目标后可点击标题或记录键进入详情。
在窄窗先展开「显示列表」。键不在当前筛选结果内时，清除或调整筛选后可再定位。

### 允许使用者新增记录

单窗口 `view: "list"` 可在 `records` 里声明 `"allowCreate": true`。
打开后点「新增记录」，输入并应用项目声明的字段，再保存会话。新记录采用字段默认值，
获得稳定键并成为当前选择。新增成功会清除筛选，使新的详情可编辑。原记录的草稿按各自的键保存。
空列表可以从第一条开始收录，已有的空列表表单内容会随首条记录保留。

用同一窗口开启本地协作后，从公开概览读取当前版本和 `CREATE_RECORD` 动作。
它以项目资源 2000 为目标，接受一个可选的文本参数 `key`。省略时由同一记录 owner 分配键。

```sh
python3 -B "$TOOLS/client.py" "$DESCRIPTOR" --json context-summary
python3 -B "$TOOLS/client.py" "$DESCRIPTOR" invoke "$VERSION" CREATE_RECORD \
  --target 2000 --arg "key=STRING:station-notes"
```

成功后重读集合目录和当前字段，继续操作新选中的 owner。空键或首尾带空白的键、重复键和陈旧版本返回具名拒绝。
「保存会话」持久化新增记录、各条草稿与已应用值。新进程从同一个项目会话恢复这些记录。

## 通过普通宿主生成并保存布局

```sh
python3 "$KIT/prototype_macos.py" run --work "$HOST" --project "$PROJECT" --collaboration
```

宿主输出 `CJGUI_PROTOTYPE_HOST_DESCRIPTOR` 和本次私有 descriptor 路径。
在另一终端设两个变量，之后的读取与提交均通过该公开客户端。
也可在窗口点「交给 AI」查看当前连接并写入连接说明。

```sh
TOOLS="$HOST/CJGUIPrototypeAuthor.app/Contents/Resources/model-tools"
DESCRIPTOR="/private/path/from-this-run"
python3 -B "$TOOLS/cjgui_generated_edit.py" "$DESCRIPTOR" capabilities
```

用当前返回的组件、字段、动作和预算写首版 `first-structure.json`，仅作生成结构的输入。
顶层是 `{"node": ...}`，树节点使用稳定 `key`、`kind`，可带
`properties` 和 `children`。下面是两种常用绑定，`note` 要改成项目中实际声明的文本字段。

```json
{
  "node": {
    "key": "detail", "kind": "vertical", "properties": {"gap": 12, "growX": 1},
    "children": [
      {"key": "heading", "kind": "label", "properties": {"text": "记录详情", "style": "heading"}},
      {"key": "edit-note", "kind": "textInput", "field": "note", "properties": {"style": "input"}},
      {"key": "apply", "kind": "action", "action": "APPLY_DRAFT", "properties": {"label": "应用", "style": "primary_action"}}
    ]
  }
}
```

```sh
python3 -B "$TOOLS/cjgui_generated_edit.py" "$DESCRIPTOR" init "$PROJECT/first-structure.json"
python3 -B "$TOOLS/cjgui_generated_edit.py" "$DESCRIPTOR" show
python3 -B "$TOOLS/readback.py" "$DESCRIPTOR"
```

检查提交结果已接受，再在窗口点「保存界面」。宿主会创建界面文档的缺失父目录。
也可直接用公开客户端导出同一已接受结构。空白项目首次用命令导出时先创建目标父目录。

```sh
UI_FILE="$PROJECT/ui/main.json"
mkdir -p "$(dirname "$UI_FILE")"
python3 -B "$TOOLS/cjgui_generated_edit.py" "$DESCRIPTOR" ui-export "$UI_FILE"
```

若声明设置了 `ui`，令 `UI_FILE` 指向该配置的路径。项目已有结构时参照
`$TOOLS/README.md` 中的 `preview/apply` 续改，并再次保存。
测试现有校验、应用和读回时使用窗口正常控件或公开动作。种子初始记录以声明和记录文件为准。
日常修改可用「保存会话」持久化。工具的 `-B` 选项保持签名资源目录整洁。

## 发布

```sh
python3 "$KIT/prototype_macos.py" publish \
  --work "$HOST" --project "$PROJECT" \
  --bundle-id org.example.my-inspection \
  --output "/path/to/delivery/My Inspection.app" \
  --display-name "My Inspection"
```

应用标识使用稳定、全小写的反向 DNS 名称。更新同一个项目时沿用应用标识及声明
`id`，发布到新路径。目标已存在时会保留原应用。发布包含声明允许的初始记录、
已保存的界面文档和引用的 PNG/JPEG 资源。使用项目内的相对路径和普通文件。
发布前请核对业务内容可交付。回执给出种子文件哈希、布局摘要和发布用时。
另行交付可读项目源时，从种子或作者项目取得可交付的声明、记录与界面。

应用采用本机 ad-hoc 签名，适用于本机试用。接收方无需源码、SDK、Cangjie、Python
或作者的连接。首次打开把完整初始项目准备到当前用户的
`~/Library/Application Support/<应用标识>/projects/<项目 id 的 SHA-256>/`；
以后直接打开此处的已有项目。不同应用标识或项目 `id` 使用各自的数据目录。
包中的种子没有作者的保存会话与连接说明。

### 发布同一应用的第二版布局

先保存并发布第一版，在新路径保留第一版成品。用作者项目打开并调整布局，再次保存界面。
沿用第一版的 `--bundle-id`、声明 `id`、业务字段与动作、记录和资源契约。
用同一条 `publish` 命令，给 `--output` 指定另一个尚不存在的 `.app` 路径。
如果两版使用本配套的同一宿主，第二次发布仍直接复用该宿主。

接收方打开第二版时还会先看到已有项目的业务和布局。出现新版布局提示后，点「查看新版布局」预览。
点「取消预览」可继续使用当前布局。选择「采用新版布局」后，用「保存界面」写回用户项目，
并再次打开核对。若新版布局与当前业务不兼容，或预览期间当前布局发生变化，界面会显示原因。
可继续使用当前布局，并按提示重新检查新版。跨业务契约或 schema 的迁移需由对应的应用场景处理。

接收方用「保存会话」保留已应用业务和项目会话，用「保存界面」保留界面改动。
需要协作时，在同一窗口点「交给 AI」→「开启本地协作」，再按需写入连接说明。
连接随进程正常退出而关闭，重开时由用户重新选择。客户端需要 Python，
包内仍随附同版工具，执行时使用 `python3 -B`。

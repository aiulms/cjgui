package cjgui_prototype_host

import std.collection.*

// ———「交给 AI」连接说明：基于当前实例与项目生成的自包含工作说明 ———
//
// 内容只引用两个可发现锚点：当前 descriptor（本会话私有连接）与随 app 交付的
// model-tools 目录（按可执行文件位置解析，无作者机器绝对路径）。命令里的路径都
// 加引号，交付目录含空格/中文时同样可用。

func prototypeQuoted(path: String): String {
    return "\"${path}\""
}

class PrototypeAiConnectionFacts {
    let projectTitle: String
    let projectId: String
    let projectRoot: String
    let uiDocumentPath: String
    let sessionPath: String
    let dataDirectoryHint: String
    let descriptorPath: String
    let generation: Int64
    let modelToolsDirectory: String

    init(projectTitle: String, projectId: String, projectRoot: String, uiDocumentPath: String,
        sessionPath: String, dataDirectoryHint: String, descriptorPath: String, generation: Int64,
        modelToolsDirectory: String) {
        this.projectTitle = projectTitle
        this.projectId = projectId
        this.projectRoot = projectRoot
        this.uiDocumentPath = uiDocumentPath
        this.sessionPath = sessionPath
        this.dataDirectoryHint = dataDirectoryHint
        this.descriptorPath = descriptorPath
        this.generation = generation
        this.modelToolsDirectory = modelToolsDirectory
    }
}

func prototypeAiConnectionDocument(facts: PrototypeAiConnectionFacts): String {
    let tools = facts.modelToolsDirectory
    let edit = prototypeQuoted("${tools}/cjgui_generated_edit.py")
    let readback = prototypeQuoted("${tools}/readback.py")
    let client = prototypeQuoted("${tools}/client.py")
    let descriptor = prototypeQuoted(facts.descriptorPath)
    let root = facts.projectRoot
    let uiExportTarget = prototypeQuoted("${root}/ui/main.json")
    let initExample = prototypeQuoted("${root}/first-structure.json")
    let builder = StringBuilder()
    builder.append("# AI 原型工作连接说明\n\n")
    builder.append("> 本文件由 CJGUI 原型宿主「交给 AI」入口生成，基于当前实例与项目；")
    builder.append("宿主关闭后失效。重开项目后请在窗口里重新生成并让 AI 读取新文件。\n\n")
    builder.append("## 当前项目\n\n")
    builder.append("- 项目：${facts.projectTitle}（id=${facts.projectId}）\n")
    builder.append("- 项目根：${root} —— 界面、数据、资源与会话的唯一路径锚点；项目可整体搬移后重开\n")
    builder.append("- 声明文件：${root}/prototype.json —— 可在用户授权下**新增字段/动作**（这是唯一支持")
    builder.append("的声明扩展；视图/记录集/主题等其他变化会被具名拒绝），改完后请用户在窗口点「重载声明」生效\n")
    builder.append("- 数据文件：${facts.dataDirectoryHint} —— 注意区别：**新增字段走「重载声明」**；")
    builder.append("**记录集（records）的变化不能靠重载**，契约会以 records_change_requires_project_switch 拒绝；")
    builder.append("需要不同记录集/视图时，请把新声明写好后由用户重新打开该项目（或换一个新项目）\n")
    builder.append("- 界面文档：${facts.uiDocumentPath} —— 保存界面后存在；也可用 ui-export 导出当前结构\n")
    builder.append("- 业务会话：${facts.sessionPath} —— 宿主管理的封装格式（非普通 JSON），不要手改\n\n")
    builder.append("## 连接状态\n\n")
    builder.append("- descriptor（本会话私有连接）：${facts.descriptorPath}\n")
    builder.append("- 连接目标代：${facts.generation}（每次打开/切换项目 +1）\n")
    builder.append("- 就绪判定：capabilities 能列出组件/字段即连接可用；返回 no_project_open 表示")
    builder.append("当前还没有打开项目\n\n")
    builder.append("## 模型客户端\n\n")
    builder.append("- 位置：${tools}\n")
    builder.append("- 依赖：Python 3.10+。先运行 `python3 --version` 核对你实际调用的解释器；")
    builder.append("不满足时换一个 3.10+ 的解释器再运行，不要降级改写工具。")
    builder.append("图形应用本身零编译依赖；仅模型工具需要 Python。\n")
    builder.append("- 工具：cjgui_generated_edit.py（发现/初始化/编辑计划/提交/导入导出）、")
    builder.append("readback.py（字段精确读回）。\n\n")
    builder.append("## 首次生成（生成区为空时）\n\n")
    builder.append("1. 发现能力（组件/字段/动作/主题角色/预算以该响应为准，不沿用旧数字）：\n")
    builder.append("   python3 ${edit} ${descriptor} capabilities\n")
    builder.append("2. 把首版界面写成一个 **init 计划 JSON**（格式：顶层 \"node\"，值为组件树；")
    builder.append("每个节点 {key, kind, properties{}, children[], field?, action?}；key 是稳定标识，")
    builder.append("kind 必须来自 capabilities 的组件；字段控件用 field=<字段id> 绑定真实 owner）。")
    builder.append("例如保存为 ${initExample}。\n")
    builder.append("3. 提交首版（空生成区以当前版本为基线，一次候选 + 精确读回）：\n")
    builder.append("   python3 ${edit} ${descriptor} init ${initExample}\n")
    builder.append("4. 读回确认结构、字段与版本：python3 ${readback} ${descriptor}\n")
    builder.append("5. 导出界面文档（之后用户「保存界面」也会写同一文件）：\n")
    builder.append("   python3 ${edit} ${descriptor} ui-export ${uiExportTarget}\n\n")
    builder.append("## 续改（生成区已有结构时）\n\n")
    builder.append("1. 读取当前 accepted 结构：python3 ${edit} ${descriptor} show\n")
    builder.append("2. 写 **编辑计划 JSON**（顶层 base_version = show 返回的 STRUCTURE_VERSION；")
    builder.append("operations[] 里的 op 取值：set_property / remove_property / insert / delete / move /")
    builder.append("set_declaration；insert 的 parent 必须是已存在 key）。\n")
    builder.append("3. 本地预检后提交：\n")
    builder.append("   python3 ${edit} ${descriptor} preview plan.json\n")
    builder.append("   python3 ${edit} ${descriptor} apply plan.json\n")
    builder.append("4. 字段状态读回（draft/applied/版本/校验/可用性）：python3 ${readback} ${descriptor}\n")
    builder.append("（导入整份界面文档可用 ui-import；对已接受结构的续改优先用 preview/apply 计划。）\n\n")
    builder.append("## 公开读取与操作\n\n")
    builder.append("- 页面短概览：python3 ${client} ${descriptor} --json context-summary（版本、资源、动作与参数、")
    builder.append("选中集合/窗口身份；完整的授权 scope 行请按需用 get 取，不在概览里铺开）\n")
    builder.append("- 字段草稿、已应用值、版本与可用性：generated-fields；界面结构与实例：")
    builder.append("generated-structure / generated-instances；生成式能力：generated-capabilities\n")
    builder.append("- 可写动作以 context-summary 或 get 的 ACTIONS 及生成式能力为准；字段编辑/Apply/Cancel 的")
    builder.append("动作名与参数从公开发现取得，target 取 generated-fields 的 TARGET，不猜记录 id\n")
    builder.append("- 集合目录（含屏外对象）：context-summary 的 collection_indexes 列出每个已声明目录资源")
    builder.append("（collection 语义名、total/visible、materialized 区间、selectedKey、version、indexBytes）。")
    builder.append("读整份逻辑目录：python3 ${client} ${descriptor} collection-index <目录资源 id>")
    builder.append("（--version 钉住版本，--segment-bytes/--max-bytes 控制有界分页，--raw-text 保留原文）。")
    builder.append("rows[] 的 key 是稳定业务键、name 是可理解名称、association 是该行自己的操作 owner；")
    builder.append("offscreen 列出当前没有物化窗口节点的行。目录是应用声明的整个/筛选后逻辑集合，")
    builder.append("不是当前屏幕区间；要选屏外对象就从这里取它的 key 与 association，不要靠滚动截图猜\n")
    builder.append("- 目录读取是纯读：不选择、不改草稿、不滚动、不为屏外行构造 UI 节点。分页途中 owner 改版")
    builder.append("会具名 version_conflict 并保留已读旧段，按 current_version 从 0 重读，不混用两版投影\n")
    builder.append("- 三种身份不可互换：项目 RESOURCE id 不是行级动作的 target；行/表单 owner 来自目录")
    builder.append("rows[].association 或 generated-fields 的 TARGET；窗口 token 只来自 window-targets\n")
    builder.append("- 拒绝原因（如 stale_version / unknown_target / record_not_in_filter）保留原状态；")
    builder.append("重新读取版本/目标后继续，不重放旧请求\n\n")
    builder.append("## 布局与主题配方要点\n\n")
    builder.append("- 颜色一律用 capabilities 里的主题角色/命名样式；不要写死黑或白（亮暗两套都要可读）。\n")
    builder.append("- 列表—详情填满窗口：根声明 growX=1、growY=1，卡片容器内只有一个 growY 的内容滚动区，")
    builder.append("操作行是普通兄弟行；短表单允许自然高度留白，不为填满拉长控件。\n")
    builder.append("- 字段行用「外部标签列 + 控件」时控件声明 labelVisible:false（label 仍是可访问名称）。\n")
    builder.append("- 控件宽度按当前实现的自然宽度测量即可；**只有在配方需要固定占位时才声明 fixedWidth**")
    builder.append("（例如让操作行按内容右对齐、输入列定宽），不要为每个 action 行机械加固定宽度。\n")
    builder.append("- 所有控件（含 segmented/select）声明 style: input 才用输入角色呈现；")
    builder.append("integerInput 可加 stepper:true。\n\n")
    builder.append("## 主动质量检查（每次界面改动后）\n\n")
    builder.append("- 结构自查：apply 后立刻 show/readback，对照预期结构、版本与字段状态。\n")
    builder.append("- 视觉自查：若你（模型）具备屏幕/窗口观察工具，优先自行查看真实窗口；")
    builder.append("仅在无观察手段时才请用户提供画面。检查：工作区利用与缩放（宽窄窗都可操作）、")
    builder.append("文字完整（两行文字、clip、padding）、对齐（按钮按配方、列表/输入按语义）、")
    builder.append("亮暗与状态（选中/禁用/校验错误可读）、内容（空态、无结果、长标题、非首条记录不显示旧详情）、")
    builder.append("语义（可访问名称与 owner 一致、键盘可达）。发现问题主动修复并说明。\n\n")
    builder.append("## 重开与拒绝语义\n\n")
    builder.append("- 宿主关闭后 descriptor 失效；重开项目后重新生成本文件，先 capabilities/show 重新读版本")
    builder.append("再续改，不重放旧版本号。\n")
    builder.append("- 过期候选、跨项目请求会被具名拒绝（stale_base_version / stale_session_generation /")
    builder.append("no_project_open 等）：这表示读到了新会话或旧基线，重新发现即可，不要重试旧行。\n")
    builder.append("- 人的输入/Apply/Cancel 与模型读写落在同一个 owner 上；模型不得绕过公开结构接口")
    builder.append("改运行中的界面。\n")
    return builder.toString()
}

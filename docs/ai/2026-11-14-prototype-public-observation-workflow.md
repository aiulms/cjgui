# 通用原型 E 线：公开入口理解与共同操作

接续日期：2026-11-27。当前状态只见 [ACTIVE E](../../runtime/cjgui/ACTIVE_DIRECTION.md#e--macos)，最近交付与独立复核见文末 §193–194；适用旧绿线与失败历史保留。

**2026-11-27 执行方式变更：** 旧 codex 执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 与指导线程 `01a1e807-5800-7b31-8021-b6c466972b7d` 已停止。E 线改为 GLM-5.4 主会话（ZCode，复核身份 `zcode:sess_2b9a5a9e-f90c-4101-b087-d7a8d8f650a9`）负责规划与独立复核，实现由 DeepSeek 4.1 flash 与 GLM-5.3-Flash 子智能体承担，开发身份按轮次记为 `zcode:prototype-public-rNN`。下文历史段落里的 codex 回传地址只作历史证据，不再发送。

**指导回传曾迁移（历史）：** 用户要求由 `01a1e807-5800-7b31-8021-b6c466972b7d`（host `local`）接续复核与派工。执行线程为 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`；出错的旧指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 只作历史证据。持续授权见 §36.6。

## 1. 唯一目标与接续关系

**仅凭应用提供的已授权公开连接入口，模型能发现并读懂当前应用、窗口/区域、选中对象、未应用草稿、已生效值和可用动作，完成修改与读回；电脑操作工具驱动同一界面后，公开入口仍返回一致事实。截图最后用于核对这些事实与实际画面。发现、理解、操作、拒绝后的恢复过程本身必须顺畅，不靠猜字段、查应用源码或反复截图才能继续。**

本阶段用通用原型压力验证框架的公开表达、共同状态与共同操作能力。[原任务§13](2026-11-11-prototype-workspace-multiwindow-continuation.md)已按[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261114/r10/RESUBMISSION_REVIEW.md)收口，布局、批量动效与生命周期均已completed。本文据[交付§44.32](../plans/2026-11-08-prototype-host-delivery.md#section13-r10-evidence-resubmission)和复核结果明确基线。旧任务页与交付节的冻结引用保留；本阶段新增结果写本页与交付报告新节，不继续修改冻结旧任务页。

**框架能力与开发脚手架必须分清：** CJGUI 自身负责运行时内容、身份、状态和动作的公开表达；`cjgui-app-dev` 只帮助开发、诊断与反馈。消费应用公开连接不以安装、加载 skill 为条件，也不要求模型知道仓库内部约定。可以复用随 SDK/应用提供的轻量公共客户端及普通读文件、连接或命令执行工具；不新增强制 MCP 服务、驻留 agent、模型 SDK、专用数据库或外部 GUI 运行时依赖。已有连接授权继续生效，不因本阶段把原本不开放的应用自动暴露出去。

手写、生成、混合界面应走同一框架定义。标准组件与绑定自动提供已有语义，不能让每个应用另写一套“给 AI 的界面”。自绘内容的必要语义由公共组件/语义声明接入，不声称框架能凭任意像素推断业务。沿用[项目方向](../core/GUI_PROJECT_DIRECTION.md)、[共同操作契约](../core/AI_NATIVE_UI_SEMANTICS.md)和[共同实现入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)。

## 2. 已知基线、未收口项与范围

开工重读 [AGENTS](../../AGENTS.md)、[ACTIVE 的 E 段](../../runtime/cjgui/ACTIVE_DIRECTION.md)和本文件，再查询统一反馈库。以下状态已在下发时核对，开工仍以库中实时认领为准。不得把 H/OHOS 报告当成本线成果。

| 项目 | 下发时已核事实 | 本阶段处理 |
| --- | --- | --- |
| `4b4637b2b6964053809a93440c53113c` 下半截留空 | `completed`，review `b4d69711…`；r2布局/末尾可达证据保留，稳定原件与当前增量已核 | 作为已完成基线；本阶段改变布局时才补受影响尺寸/滚动链，不重新处理原留空问题 |
| `190f62af43cf4b1e95b9d6dad328bd1a` 公共动效与采集 | `completed`，review `5d523065…`；r2完整采样/身份已复算，r10受影响消费与生命周期关联完整 | 复用批量和续帧能力，保留各版本边界；不混callback与实际呈现，不重复全量采样 |
| `68f020c8891b4d1295d9b9f8d217c863` 减少动态关闭后不自动恢复 | `completed`，review `20b9d290…`；最终 r10 独立首 tick 3/3≤2s，旧0.26s计时口径已纠正 | 作为 §6 既有绿色基线，不重新开发；只有本阶段实际改动影响该路径时做定向回归 |
| `66650b908ff64d3e89c73ed6ab0b523e` targeted-only 连接前提、`89c4521fb1804a13ac238c3c9dee655a` 两类 target 标识易混淆 | 两项均 `unclaimed`，来自 W 消费反馈；当前没有由此证明所有平台都缺功能 | 核共同契约、默认接线与错误说明；复现本线共同问题才认领修复。目标由发现结果返回，客户端不猜 token。W 真机适配/验收仍归 W |
| 技能 `095756cbabf74fa18323a088bc175ddd` / `91a78cab497a49f6af28793d46503cb5` | 余量布局与能力检索修订待独立复核 | 保留；不得把补技能说明当作完成本阶段运行时能力。若确需修改其冻结写集，先按正式流程协调 |

§12 T1–T4、交接修复及已经完成的 reader/文本定位/两行测量等成果按原版本和范围复用，不重开旧矩阵。Windows 当前输入/恢复/尺寸问题、HarmonyOS 组合实例/正文越界/续写问题由各自线程负责；本阶段交共同源码改动与接入条件，不声称其它平台已通过。`Cmd+Home/End` 平台差异、系统 IME 纯查询、完整 VoiceOver、GiB、全平台性能等旧未验边界保留。

当前已验生命周期与消费基线为 r10：SDK source-content `621a6184…`、exported-content `55f6b984…`、source-lock `f7d174af…`，仓内消费者 `4f95238d…`、仓外消费者 `324bf2aa…`；准确路径与完整身份见 [identity-r10.json](../../work/prototype-host-workspace-20261110/section13-motion-20261113/evidence/s1310/identity-r10.json)。r2 四尺寸/滚轮/完整负载仍按原版本复用。r7/r9的恢复失败仅为历史归因材料，不作为当前已验候选重新接入。开工核实际源码和依赖，不假设并行改动中的工作树等同r10。

## 3. 先接通已有公共能力，再补实际缺口

复用 [shared_operation_contract.cj](../../runtime/cjgui/shared_operation_core/src/shared_operation_contract.cj)、[transport](../../runtime/cjgui/shared_operation_core/src/shared_operation_transport.cj)、[公共 client](../../runtime/cjgui/shared_operation_core/client.py)、[生成式 typed client](../../runtime/cjgui/shared_operation_core/cjgui_generated_client.py)、[窗口投影](../../runtime/cjgui/src/composable_ui_window.cj)，以及宿主 [AI 连接入口](../../runtime/cjgui/examples/prototype_host_app/src/prototype_ai_connection.cj)、[targets](../../runtime/cjgui/examples/prototype_host_app/src/prototype_workspace_targets.cj)与 [bridge](../../runtime/cjgui/examples/prototype_host_app/src/prototype_workspace_bridge.cj)。已有 `GET_CONTEXT`、字段/实例/结构/变化、window projection、target session、候选结算与业务操作不是从零重造的对象。

指导源码核对提供了三条待运行验证的线索，不等同于已证根因：

1. `GET_UI_STRUCTURE` 已有服务端读取，但连接要显式安装 `enableUiStructureRead(window)`；只调用 generated-capabilities 也不能覆盖纯手写界面。检查普通创建器/宿主的正常公开连接是否能直接发现已支持的内容，未接入时是否明确返回能力缺失，而不是空界面或“成功”。默认公共客户端也应能读到它，不靠用户猜原始协议串。
2. 当前结构 dump 为带分隔符的文本行；验证值含 `|`、换行、中文、非 BMP 字符时能否无损表达，以及多窗口/层级/版本是否足以消歧。复用现有版本与投影，按反例作最小兼容扩展，不另建第二套 UI 树或状态数据库。
3. [动效消费者](../../work/prototype-host-workspace-20261110/section13-motion-20261113/ext-motion/src/motion.cj) 的文本事件先写控制器 `noteDraft`，Apply 时才调用 owner 的 `MOTION_SET_NOTE_DRAFT`；owner 的公开 `draft_note` 由另一字段提供。先证明键入未 Apply 时公开读回能否看到新草稿，再修真正责任处；不得把“打字期间 applied 版本未变”当作草稿一致的证明。IME 未提交组合态与应用草稿分层表达，不把组合态强行当正式值。

授权范围包括：共同公开契约/运输/轻量客户端、框架语义与状态投影、默认模板接线、正常原型宿主与现有包外消费者的共同绑定、相关生命周期及同源 SDK 导出。应用自行维护的重复状态若有问题，修应用；框架契约/默认接线有问题，修公共归属。已有通用能力先接通，不在宿主硬编码页面名、记录名或专门给验收输出答案。

## 4. 公开表达必须能指导下一步操作

先用当前入口完成一次真实消费，记录实际卡点，再做必要改进。公共入口应提供短小的起始概览与按需查询路径；不强求一个巨大的响应，也不规定机械调用次数。

| 模型需要回答 | 公开事实要求 |
| --- | --- |
| 我连到什么应用、看哪个页面？ | 连接/会话身份、支持的协议与能力、窗口/区域及其关系、当前活动和选中对象。选择目标从发现结果取得，不拼标题/数字 ID，不把窗口 target 与生成区域 target 混用 |
| 页面有什么、当前值是什么？ | 有意义的名称、角色、关系、绑定对象/字段、必要的内容与状态。明确业务数据集合、已实现/可见节点、屏外内容及分页/截断的区别；授权屏外读取不需要先滚动 |
| 有什么尚未提交或保存？ | 草稿与 applied 值及各自版本、校验错误、只读/禁用原因；业务 Apply、业务会话保存、UI 文档保存及脏状态各有明确对象，不把它们都叫“保存成功” |
| 我能怎么操作？ | 可用动作、参数类型/约束/作用对象/作用域、必要版本前提及当前不可用原因。人和公开请求进入同一业务操作；不靠技能中硬编码动作列表 |
| 这次调用到底完成没有？ | 排队、候选受理、场景接受、业务状态更新和可用的呈现进度分开报告；返回可继续查询的票据/版本。未知、未接入、权限不足、无数据、过期必须可区分 |
| 拒绝以后怎样继续？ | 稳定具名原因、相关字段/目标、可公开取得的当前身份或重新发现路径。旧目标/版本拒绝后状态不变，不靠重复提交碰运气 |

这些事实应来自既有 owner、编辑会话、声明、accepted 投影和平台事实。不得另建 AI 专属业务真相、给 UI/AI 各写一套权限或把私有日志当公共接口。读取不得暗中聚焦、滚动、Apply、重建场景或重新排版；诊断需要额外计算时与普通读取分开。返回授权范围内的信息，保持已有敏感字段遮蔽。

动画高频变化不应迫使模型每帧读取全部节点；利用已有 scope/版本/changes 与分页，文本和业务值无变化时不要被粒子帧掩盖。通用字段、动作与状态说明应当短而可理解；允许协议的机器标识，不能只返回一串应用作者才懂的内部 ID。

**易用性是验收对象：** 是否知道从哪里开始、能否发现下一步、返回是否有歧义、是否把 draft 当 applied、是否误导为操作成功、旧 target 如何恢复、是否必须查看源码才知道参数。把真实绕路与改进前后保存在正常消费记录里即可，不新建庞大评分系统。若缺口只在同版公共帮助/客户端输出，修那里；若缺运行时事实，补框架；不以“提醒模型以后注意”替代修复。

## 5. 主验收：公开理解在前，画面核对在后

### 5.1 模型通过公开入口完成连续操作

复用现有普通原型的列表—详情/多区域混合页面；另用现有包外手写动效消费者验证同一机制，不新建大应用。执行模型消费时只取得应用公开连接入口、该入口可发现的说明及随包公共客户端的常规帮助；不得从应用源码、私有状态文件、测试预置答案、AX 树或截图补出它声称“通过框架读懂”的信息。开发归因当然可以查源码，但验收输入/输出须单独留证。

1. 首次连接后，先用公开事实写出简短页面理解：当前窗口/区域、选中记录、草稿与正式值、未保存事项、可用与不可用动作。记录对应读回及版本，尚不看截图。
2. 按发现的合法动作修改选中对象，读回确认草稿；分别验 Apply 与 Cancel。另一个对象/区域保持预期状态；只读和陈旧版本请求具名拒绝且保旧。不得预先硬编码本轮记录 ID、字段名及动作字符串；回归脚本可以消费发现结果，但不能冒充模型推理过程。
3. 用电脑操作工具通过普通窗口选择另一记录、输入一个本轮独有且未 Apply 的标记；公共入口必须能再次发现对象切换、草稿及校验/可用性变化。然后由模型通过公开入口继续操作，再由界面正常输入/取消接续，不能靠重启、强制重新聚焦或重复发送刷成绿色。
4. 复用既有生成区域完成一次有意义的运行期局部修改（如增改说明或重排已有字段），读回 accepted 结构/版本与绑定；既有草稿、选中对象和 owner 不串。这一步验证界面可改，不另造脚本引擎。
5. 最后才检查受影响画面：选中记录、文字和值、草稿/错误/禁用反馈、操作可达性与读回一致。记录同一候选和对应版本；动画无需逐粒子像素对应，但业务控件和布局事实必须对应。语义正确而文字被裁、按钮遮挡或读回与画面错位仍需修复。发生差异先定位真实分层，不能为了通过而把公开值改成错误画面。

模拟客户端回归、真实模型公开消费、AX 动作、合成 HID 键鼠、系统文本注入分别标注。电脑操作技能可以替用户执行窗口交互，不要求用户亲自操作；它证明所走输入/事件路径，不能命名为真人体验测试、真实拼音 IME 或 VoiceOver 验收。AX 用于这一“人侧操作驱动”与辅助核验，不能代替本阶段模型从 CJGUI 公开入口读懂内容。

### 5.2 无 skill 依赖与正常消费

最终同源 SDK/应用的公开入口及最短说明不含作者工作树路径、不导入 skill 模块、不访问反馈库。使用仓库外普通消费者验证：不安装/加载 CJGUI skill 仍能从公开入口完成发现、读取、修改、读回；轻量参考客户端只作可替换适配器，应用运行不依赖 Python/特定模型进程。

开发者已读过 skill 不影响用它开发，但不能据此宣称完成“陌生模型盲测”。本轮以真实公开请求、无需技能的运行依赖和可复用的连接说明证明边界；不自动开新线程或调用外部顾问。给下一位普通模型的启动信息应只有连接入口与可用通用工具说明，不夹带应用内部字段答案。

代表性反例需覆盖：内容含换行/分隔符/emoji、正常空态与未注册能力、未知/退休目标、旧版本、只读/不可用动作、有限返回的截断提示；复用已绿反例，只为改动边界补必要项。公共结构展示的是 accepted 事实；若无法证明已呈现，明确未知/待呈现，不伪称已显示。

## 6. 保留已批准生命周期与布局成果

`68f020c8` 已按[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261114/r10/REVIEW.md)批准最终 r10。带序号原生事实、窗口缓存、1s 有界等待及策略变化后 refresh 已接通；最终候选系统设置 OFF→首 tick 三个上界为 0.127465/0.164164/0.128529s，另有同实例三循环自动恢复。原试验的“5/5≤0.26s”起钟晚且只看策略文本，不再引用为有效时延；callback 恢复不等于 physical present。

这是本阶段的既有绿色基线，不能再沿 r7/r9 旧 RED 开发同一修复。只在公开观察/共同操作的实际改动影响平台状态、动画调度或消费者循环时，补受影响的无补偿恢复短链；无新改动或反例则复用。保持输入/Apply/Cancel/滚动共存与正常关闭；性能仍按原0/64/256负载和各自候选身份表述。需要桌面验证时恢复用户原系统偏好，锁屏/用户接手时停止前台依赖操作。

布局问题保留“余量有去处、内容可达”的目标：根工作区与内部自然高度/滚动区各自负责，不能一律拉高按钮/文字或填空。已有 r2 四尺寸/末尾可达证据按身份复用，本轮修改涉及的普通窗口再核窄窗、纵向余量和列表末尾，最后用视觉收据检查实际画面。不存在的留空缺陷不因旧用户图重复修。

## 7. 实施、反馈与同源交付

按用户授权自主完成本阶段相关修复、验证与必要文档，不逐文件请示。新发现若属本目标且根因/方案可验证，可修并反馈；无关功能或其它线写集不顺手接管。先查询/去重，实修前用[统一反馈流程](../../runtime/cjgui/skills/cjgui-app-dev/references/feedback-workflow.md)认领；同一原执行者续领，换执行者先检查原线程与任务活跃状态，再正式交接，不靠超时标签抢占。

待复核提交的证据与写集按原冻结版本保留；若本阶段必须改其写集，按 CLI 支持的正式撤回/交接/重认领/重提路径处理，不能悄悄覆盖旧证据，不能手工修改库或由开发者自行 `completed`。每条记录 source_fix、sdk_inclusion、consumer_verification 和剩余范围，维护既有实修失败累计；复用旧结果注明版本，流程失败与实修失败分开。最后开发者只提交 `pending_review`，独立复核另行完成。

对改动做有区分力的最小反例与受影响测试；公共协议/兼容性、纯读取无状态副作用、草稿实时读回及生命周期按实际风险覆盖。框架变更汇合后执行必要根构建与 `git diff --check`；同一 cjpm target 的 build/test 串行。不要用陈旧测试二进制、全跳过过滤、日志采样行数冒充通过，也不为小改重跑全平台全矩阵。

汇合后用现有 source-lock 导出一个同源候选，核相关源/native/client/模板与 manifest；包外应用从该包重建并执行 §5 短链。只发生文档/证据更正且产物不变时不重导。不要求其它平台本轮追平，交出共同入口/版本和必要适配说明即可。

## 8. 完成条件、文档和容量

交付先回答四件事：**应用公开入口现能让模型读懂和完成什么；过程中哪些歧义/绕路已消除；人侧交互与公开事实怎样保持一致；已有生命周期/布局成果如何保留。** 附最短连接用法、修复前后证据、准确候选/SDK/消费者身份与反馈 ID。源码有接口、脚本能跑、截图好看均不能单独代替此结论。

本阶段完成要求：§5 公共理解与共同操作正常链、无 skill 运行依赖、受影响画面一致性、§6 既有成果保留及 §7 同源包外消费均有相应证据。布局/动效/生命周期已批准基线复用，本阶段新修复由执行者提交pending_review，不自批，也不重复要求旧问题再结项。若实质阻塞，明确已交付能力、精确剩余问题和最后一个有区分力的反例，按 AGENTS 升级；独立工作继续，不无限累积同义日志。

本页追加本阶段结果；交付报告新增当前节；ACTIVE 仅替换 E 一段、原则上≤600字，保留 H/W/其它线。实时 ACTIVE 不并入宽泛冻结写集；确需引用时冻结精确摘要快照。先完成文档与检查再 submit，提交后不继续修改该冻结范围。

按 [AGENTS 容量与收尾](../../AGENTS.md#artifact-space-budget)及[验证投入规则](../../AGENTS.md#verification-value)执行：复用 `work/prototype-host-workspace-20261110/`、现有 ext-motion 与仓库外消费者，不按轮复制整套；默认新增保留≤10GiB，峰值后宿主≥20GiB。保留当前候选与最近可用回退、必要 RED/GREEN 原件，失败/取消时驱动也须收尾。只关闭本线精确身份的实例、端点与自有无用产物，不碰用户/未知进程。报告新增、保留、实际释放和剩余空间；不 stage/commit/push，不发布，不自动调用外部顾问。

## 9. 本阶段结果（2026-11-14，执行者自验，待独立复核）

**公开入口实际可完成的操作。** 仅用随包公共客户端（不安装/加载 skill）：连接后 `context-summary` 得到版本、资源、动作与参数、窗口与选中集合（授权 scope 行只计数，完整明细按需 `get`）；`generated-fields` 读取选中对象 TARGET、草稿/已应用/版本/可用性；`generated-capabilities/structure/instances` 发现生成式区域。经公开入口完成备注草稿编辑→读回→Apply→Cancel→再编辑；陈旧版本 `stale_version`、错误 target `unknown_target` 均具名拒绝且状态保旧；跨记录 owner 不串。

**人侧交互接续。** AX（mwdrive activate/click/type）选择 asset-0002、在备注输入未 Apply 的 `UI-DRAFT-…`；公开入口立即读到选择键、TARGET 3001、草稿与版本。公开 Apply 后，人侧再输入并点 UI Cancel，公开读回草稿被丢弃、已应用值保留；切回 asset-0001 其已应用备注未被串改。

**运行期结构修改与画面核对。** 通过 `cjgui_generated_edit.py` 对 detail 标题执行 `set_property text=资产详情（运行期修改）`，accepted version 1→2，读回结构与绑定；选中对象、草稿与 owner 不变。截图 `window-after-structure.png` 核对标题、选中行、备注与底部状态一致，无裁切/遮挡。

**修复与易用性。** 宿主桥新增受授权的 `EDIT_DRAFT_TEXT/EDIT_DRAFT_BOOLEAN/APPLY_DRAFT/CANCEL_DRAFT`（target 取生成读回的 TARGET，版本为上下文版本；动作结果 before/after 正确；reader/欢迎态具名不可用），复用会话同一表单绑定；客户端新增 `context-summary` 短概览；`AI-CONNECTION.md` 增加公开读取/操作段，并把 model-tools 路径规范为绝对路径。上述改动均在正常原型宿主与随包客户端内，无新增运行依赖或 AI 专属业务状态。

**身份与边界。** 同源 SDK `sdk-public-r11`（647 files、content `8fffea89…`、source-lock `19e1520c…`、closure 621）；真实仓库外消费者 `Desktop/cjgui-ext-multiwindow` 以 r11 重建（binary `61967d86…`、archive `fa4232d1…`）短链 GREEN。遗留边界：记录列表除当前选中 key 外未公开枚举（本轮人侧切换接续）；IME 未提交组合态未测；滚动/布局/生命周期复用 r2/r10 已批准证据，无新改动不重跑。

**反馈。** issue `37d296f30c6c4ebea23c436adce21127`（attempt `e4435a02bc464092a7eddc5b44d842a1`，submission `5c737f7e153c4a84a749baaa3a2ccd39`）已提交 pending_review，未自批。

## 10. 独立复核与接续修复（2026-11-14）

**继续本文件§1–8的唯一目标：从公开入口理解并共同操作，截图最后核对一致性。** §9不能作为整阶段完成结论。issue `37d296f3…` 已由独立复核正式退回 `rework`（review `0559f95f70e94ecfb39e846961d471d7`）；下一轮原执行者续领并完成下列同一工作包，不等待再次批准、不另起功能目标。认领/写集按实际修复范围更新，保护并行工作。

复核原件见 [REVIEW](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-entry/REVIEW.md)。6份源码与11份提交证据的冻结身份均匹配；包外实测使用报告的最终二进制 `61967d86…`，非旧包。保留普通原型宿主的公开编辑/Apply/Cancel、选择与草稿接续、stale/unknown-target及结构修改证据；不重新实现已通的宿主桥。

### 10.1 先修手写消费者的人与公开操作不一致

复核以电脑操作工具键入未应用标记后，公开 `WINDOW_FIELD_VALUE` 是新文字，owner `draft_note/note` 却仍旧。公开 `MOTION_APPLY_NOTE` 返回成功、版本0→1，应用的仍是旧草稿。原件 [external-draft-red.json](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-entry/external-draft-red.json)。这不是 IME 组合态，也不是缺少截图。

责任在 `motion.cj` 输入事件只写控制器 `noteDraft`，可见 Apply 又额外调用 SET_DRAFT，而公开 Apply 直接消费 owner。核对仓内正常消费者与真正仓库外消费者的同源接线：已提交的普通文本输入应进入同一业务草稿；控件值、公开字段与可见/公开 Apply、Cancel 消费同一权威。复用既有 owner/绑定；不在公开读取时临时拼出“正确答案”，不增加第二份 AI 状态，不把正式值改成随键入直接应用。根因若在应用接线就修应用，不为此扩写 native。

验收使用最终同源 SDK 和真正包外 app：公开发现→UI 输入未 Apply 标记→公开读回新草稿/旧 applied→公开 Apply 后正式值精确一致→公开改草稿后 UI 正常取消/应用接续。空字符串也必须可编辑与取消；核草稿、正式值、版本和实际控件投影。只需针对这条普通交互链补证；选择零粒子作隔离不替代原动效负载，也不重开其性能矩阵。

### 10.2 修短概览中的误导，补可发现的读取路径

`client.py:1823` 的 `targets:[1,1]` 实为动作最少/最多目标**数量**，不能当作 owner ID 或授权范围。明确数量约束与真实目标的发现入口，区分业务 owner、窗口和区域身份。`summarize_context` 还丢失 ERROR 的具名原因；[纯函数反例](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-entry/summary-error-counterexample.json)中 unauthorized_action 被压成 ERROR+空数组。保留原错误、退出状态和可用的重新发现路径；未授权/未注册/无内容/截断分别表达，不通过扩大权限换通过。

按§4消费公开事实并说明页面、选择、草稿/正式值、未保存对象和可用/不可用动作。概览可以短，详情按需查询；集合全集、已实现节点、可见节点与有限返回不可混为一谈。沿现有公开查询/客户端接通必要入口，不靠源码、AX 或滚动截图补出缺失的业务答案。若当前只支持选中对象，明示范围及缺失能力；不能据此声称全部集合已被枚举。多窗口/集合存在时不要静默只取首项。公共帮助随同源包交付，消费仍不依赖 skill。

### 10.3 补原范围的代表例，按最终身份集中重交

- 两个消费者都完成上述连续链；普通原型保留旧绿色部分，只补修改影响及原来未取得的只读/不可用、特殊字符（换行、`|`、非BMP字符）、目标身份、正常空态与能力缺失/有限返回区别。已有适用旧证据给出具体身份与原件即可，不全量重跑。
- runtime结构修改保留已有accepted证据；若新改动影响绑定/版本才重跑受影响一段。只读、stale、未知/退休target拒绝时核状态保旧；读取不产生业务写入。电脑操作的AX/合成系统输入如实标注，继续免用户亲自操作；不新增真人、真实IME、VO或陌生模型盲测门。
- 提交选入的 `edit-chain/edit1.json`、`apply1.json` 是版本结果修正前回执（3→3、4→4）。正确后续原件在 `evidence/summary/edit-v.json`、`apply-v.json`、`stale-v.json`（2→3、3→4、stale保4）。保留历史但修正引用；下一次提交使用实际最终候选适用原件，不为修文档反复跑已绿链。
- 若客户端/公共源变化，按既有 source-lock 导出一次最终SDK，再用同一包外消费者完成受影响链。包外源码也纳入实际修复身份，不能只换SDK后沿用未经修复的应用。源修复、入包、正常消费分别回接同一反馈；结束只提交 `pending_review`，不自批。

按§7–8串行同target构建、保留必要RED/GREEN并复用输出。动效/布局/减少动态r2/r10、H/W、系统IME与全平台边界保留；只在新改动实际影响时补对应短链，不把整包变成重复验证工程。集中交付先说明共同操作解决了什么、公开入口还有什么缺口，再给最终身份、反馈、空间与清理结果。

## 11. 返工结果（2026-11-14，执行者自验，待独立复核）

**10.1 双草稿已统一。** 责任在两个手写消费者共用的 `motion.cj`：输入事件只写控制器草稿、可见 Apply 另走 SET_DRAFT，而公开 Apply 消费 owner。修复后普通输入直接写共同 owner 草稿，控件值、公开字段、可见与公开 Apply/Cancel 消费同一权威。仓内 ext-motion 与真正包外 `Desktop/cjgui-ext-multiwindow` 的 motion.cj 同为 `3aaa5f5a…`（main `63081222…`、domain `734c0ac6…`）。以最终同源 SDK r13 重建后各跑 27 项连续链全绿：UI 键入未 Apply 标记→owner 草稿立即等于控件值且已应用保旧→公开 Apply 正式值精确一致→公开改草稿后 UI Cancel/Apply 接续→空串可编辑可取消→换行/`|`/非BMP/控制字符无损→未知 target 保旧→读取无业务写入→正常关闭退出 0。原件 [包外链](../../work/prototype-public-observation-20261114/rework/green-external-r13/chain-result.json)、[仓内链](../../work/prototype-public-observation-20261114/rework/green-inrepo-r13/chain-result.json)（含 facts-*.json 与 window-final.png）。截图最后核对：已应用标签完整显示多行特殊字符值、状态行 owner=v12 备注已应用、列表选中与 offset 一致；单行备注控件仅显示首行，属单行控件显示边界，数据往返无损，已记录不冒充多行显示。

**10.2 概览语义已修。** `summarize_context` 的动作目标改为 `target_count{min,max}` 数量约束；真实目标身份经 `target_identity` 与发现入口（generated-fields 的 TARGET、window-targets、generated-instances）取得，不再把数量当 owner ID 或授权范围。ERROR 保留 `error.name/values` 与 `refusal_class/refusal_meaning/next_reads`，`content_state=refused` 明示"被拒绝、不是空页"；正常侧 `content_state` 区分 ok/limited/truncated/empty，`limited_return` 逐条说明集合仅物化区间、字段值行数/预览上限、多集合不静默取首项、projection NONE 与 TRUNCATED。12 项合成反例对 r11 基线客户端全红、对修复客户端全绿（[summary-counterexamples.json](../../work/prototype-public-observation-20261114/rework/summary-gate/summary-counterexamples.json)，baseline_red_cases=12），另有活体宿主核对。

**本轮一并修复的共同缺陷。** provider 的 capabilities/fields 为空时 transport 原样发 `PAYLOAD_LENGTH 0`+空行，公开客户端判 malformed（exit 2），欢迎态/无生成面应用因此不可读。修复在共同 `shared_operation_transport.cj` 分派处：空载荷回具名 `generated_ui_unavailable`。RED [core-test-red-r13.log](../../work/prototype-public-observation-20261114/rework/core-test-red-r13.log)（修复前源+新测试，定向 filter：TOTAL 155、FAILED 1、PASSED 0、SKIPPED 154，该用例确实执行并红）；GREEN [core-test-green-r13.log](../../work/prototype-public-observation-20261114/rework/core-test-green-r13.log)（TOTAL 155、PASSED 155、SKIPPED 0、FAILED 0，TEST_EXIT=0）。计数取 cjpm Summary 块，不用日志词频。契约更正：`generatedFieldsNamedTargetCommandsReachTheirHandler` 原以空信封证明路由，现断言具名 unavailable、无 invalid_request、无空行（更强断言，非跳过）。宿主重建后 16 项公开反例全绿（[host-counterexamples.json](../../work/prototype-public-observation-20261114/rework/host-counterexamples-r13/host-counterexamples.json)）：目标身份种类可区分、特殊字符草稿/已应用精确、空草稿是内容、cancel 恢复、stale_version（rc4/CONFLICT=true）、授权 owner id 当 invoke target→unknown_target（rc3）、字段 id/未授权 id→unauthorized_resource（rc5）、只读具名拒绝且字段级而非整页、有限返回被标记、读取无写入、欢迎态 NO_PROJECT_OPEN 与能力缺失具名 unavailable 区分。

**10.3 引用更正。** 上轮提交选入的 `evidence/edit-chain/edit1.json`（3→3）、`apply1.json`（4→4）是版本结果修正前回执，保留为历史；最终引用 `evidence/summary/edit-v.json`（2→3）、`apply-v.json`（3→4）、`stale-v.json`（stale 保 4）。本轮未为修文档重跑已绿链。

**最终身份。** SDK `sdk-public-r13`：647 files、closure 621、content `97f88b3022e500034c542477cf63c9e2eb12193d86b625b80033a7ddc691cfb5`，source-lock 见 [sdk-public-r13-source-lock.json](../../work/prototype-public-observation-20261114/rework/sdk-public-r13-source-lock.json)；宿主 exe `d974d2af…`；包外 exe `804ec1b2…`、仓内 exe `59752d25…`（均 BUILD_EXIT=0，source_origin 全部指向 r13）；随包 client `98c8c4a6…`（与 r12 相同）。身份与门结果的可复算收据见 [final-identity-r13.json](../../work/prototype-public-observation-20261114/rework/final-identity-r13.json)：提交前从实际产物重算 exe/源/client 哈希，核对两个消费者 cjpm 依赖与 run.sh 均指向 r13、`BUILD_EXIT=0`、`source_origin` 四项全 r13、当前 exe 与链中 exe 哈希一致；构建日志留在各应用目录（`build-ext-r13-sdk.log`、`build-ext-motion-r13.log`），不依赖临时任务输出。

**写集协调。** `shared_operation_transport.cj` 同时被 W 线 issue `89c4521fb1804a13ac238c3c9dee655a`（Windows 多窗口目标，dsh 线程）活动认领。本轮仅在该文件 capabilities/fields 分派处新增空载荷守卫，未触碰其 targeted-only provider 启动与文档范围，未覆盖其内容；本 issue 已按流程 release 后以不含该文件的实际写集重认领（generation 3），该共同文件改动在 progress `53e63ce75cce418d896aefb1a15656db` 具名登记。r13 闭包是该共享文件本轮导出时的快照；W 线后续改动需重新导出才入包。

**边界与未验（§12独立复核更正）。** 单行控件首行显示边界；记录列表除选中 key 外未公开枚举；IME 组合态未测；H/W 未接管。减少动态恢复已有 r10 独立通过结论，r13 窗口与 renderer 和 r10 相同，本轮未重新采样；撤销本节原“仍 RED”误述。布局/动效/生命周期复用 r2/r10 已批准证据，无新改动不重跑。

**反馈与空间。** issue `37d296f30c6c4ebea23c436adce21127` 本轮 attempt/submission ID 见 ACTIVE E 段与反馈库，仅 pending_review、不自批。空间：rework 本轮新增约 65MiB（r13 SDK 25MiB、RED 源快照 0.9MiB、两条链与反例原件等）；回收 RED scratch target 39MiB 与 3 个本轮自有 stale socket 目录；退役 target 保留 external r11/r12、inrepo r10/r12 各约 120MiB（r11 保留独立复核 RED 原件二进制）；宿主剩余 200GiB。本轮实例与 descriptor 已按准确身份清理，无残留进程。

<a id="public-r13-independent-review"></a>
## 12. r13 独立复核通过（2026-11-14）

issue `37d296f30c6c4ebea23c436adce21127` 的 submission `b22e1aaeaff449279131669ac060d52e` 已由独立指导线程批准，review `4dbdd33ebae7495ebf0261363ec5c282`，统一库读回 **completed**，历史实修失败计数 1 保留。§11 的 pending_review 是提交时状态，当前以本节与库为准。批准后由指导更新本页和交付页，不再要求执行者重复提交同义文档收口。

复核核过 33 项冻结源码/证据与 647 个 SDK 输出；在最终包外 `804ec1b2…` 上独立完成合成系统键入→公开草稿→公开 Apply→公开反向草稿→可见 Cancel，窗口与 owner 同一权威，版本依次 0/1/2/3/4。最后截图一致，正常 Close 后自有实例与 descriptor 消失。两处 transport 守卫、概览反例及原 core RED/GREEN 原件符合本次认领范围。详见 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-entry-r13/REVIEW.md)及[正常连续链](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-entry-r13/independent-owner-green.json)。未重新构建、导出或重复旧性能/VO矩阵。

纠正两点：减少动态恢复 issue `68f020c8…` 已 completed、无新回归观察，r13 与 r10 的相关窗口/renderer 哈希相同，旧 RED 不再列为当前问题；共同 transport 从本线 claim 排除并记 progress **不等于写集协调已完成**。本次仅采纳独立核实的两处兼容守卫快照，不批准或接管 W issue `89c4521f…`；后续重叠写入必须先核认领并按正式流程协调，不能以排除文件绕过冲突。

Python 边界：正常图形应用不靠 Python 运行；随包参考客户端需要 Python 3.10+，构建/验证和 skill 脚本另有开发依赖。公开协议与应用运行不以 skill 为前提。无需为本阶段重写客户端语言、引入驻留服务或拆出组件包。

<a id="public-collection-continuation"></a>
## 13. 下一步整包：公开发现集合并操作屏外对象

### 13.1 唯一目标与保留成果

**延续§1：模型仅凭应用公开入口，读懂有界返回的集合与当前选择，从中发现一个非当前、未物化到屏幕上的对象，按公开给出的身份选择它并编辑草稿、Apply/Cancel、读回；界面继续操作同一 owner，最后才截图核对。** 不把“能修改已选对象”扩大为“已能理解全部页面”，也不要求一次取回整个应用所有数据。

§12的双草稿、拒绝表达与空载荷修复已通过，基线为 SDK r13 `97f88b30…`、包外 `804ec1b2…`、宿主 `d974d2af…`。r2布局/滚轮/批量动效、r10生命周期仍按原身份复用。本包推进集合内容与动作目标的可发现性；不增加高密度粒子引擎、独立组件包、强制 MCP/skill 运行依赖或跨平台移植目标。

### 13.2 从现有能力接通，不能凭关键词判缺失

开工按§2读规则/ACTIVE/本页和统一库。先实际消费 r13 隔离项目的 descriptor、随包客户端帮助与公开结果，再定位卡点。现有资产必须复用：`CjguiSharedOperationWindowCollection` 已有总数、物化范围及选择 key；共享 tree/collection selection、业务资源/字段读回、`SELECT_RECORD`、`FILTER_RECORDS`、宿主稳定记录 key 与真实选择入口均应核查，不能另造列表或 AI 数据库。

指导已核宿主 discovery：`WINDOW_COLLECTION` 表示 200 条、物化 0..15；`GET_CONTEXT` 的 RESOURCE 是项目 owner，表单 `generated-fields` 的 TARGET 是当前记录 owner。**总数、项目 owner、记录 key、表单 owner、窗口/区域 token、权限 scope 不能互相替代。** 当前材料不能证明完整记录目录已经可公开读取，也不证明框架完全没有可复用的读取机制。先判断已有查询能否组合满足；只有现有契约确实缺少事实时才补最小的共同公开 facet/运输/客户端，应用声明供给它自己的记录内容。

目标选择、草稿与权限仍从既有 owner/绑定来。读取一条未选记录不得通过偷偷 SELECT 再切回实现；不得通过读取私有项目 JSON、滚动截图、AX 或猜 `asset-0199` 拼出公开发现结果。开发归因可以读源码，验收声称“公开理解”的信息必须留有公开来源。

### 13.3 本包授权与实现要求

1. **集合发现与有界读取。** 让调用者从公开概览/能力及常规帮助发现集合和正确读取入口。结果给稳定 key、可理解名称及操作所需的对象关联；明确是全体/筛选后的逻辑集合、当前页/已物化区间中的哪一种。复用已有分页/范围/版本机制；缺少时作最小兼容扩展，返回是否还有后续、版本或游标依据。不能靠无界全量 dump 掩盖入口缺失。
2. **动作可直接消费。** 接通已存在的选择/筛选与当前记录操作；参数、目标种类、版本前提和读取来源应能从公开入口获得。概览的下一步提示须指向真正可用的读取：项目 RESOURCE 不能被泛称为所有表单动作的目标，表单 TARGET 也不能充当窗口 token。优先修共同说明/声明或现有绑定，不在 skill 硬编码应用动作名。
3. **读取与修改边界。** 集合读取不改变选择、草稿、owner版本、滚动/焦点，也不为屏外读取创建所有可见节点。分页期间筛选/内容版本变化，应有可继续消费的稳定快照或具名失效，不静默混合两版数据。选择和写入走与界面相同的 owner 路径；旧目标/版本不能写到新选对象。权限不足、未接入、未知集合/目标、正常空结果各有明确结果；不扩大授权来换通过。
4. **正常消费与文档。** 以通用原型宿主现有 assets 和现有包外消费者的列表验证复用；如包外现有列表的状态结构不同，用同一公共接入表达其真实数据，不复制宿主验收答案，不造第三个大应用。必要的接线、公开帮助、创建/SDK分发入口随修复更新。共同源优先，平台桥差异保持窄；W/H 只记录可复用增量与待接入条件，不代验。

相关实现、自验与证实问题的修复均属本包范围；新发现照常走统一反馈并记录 source_fix/sdk_inclusion/consumer_verification。先查相关 issue；原 `37d296f3` 保持 completed，新集合缺口单独登记并关联它；只有实际复现旧能力回归才正式 reopen。实修前认领；尤其 `shared_operation_transport.cj` 等与 W 活动写集重叠时，先协调或等释放，独立工作继续。不得重复登记来抢占，也不能删除冲突文件后继续写它。

### 13.4 一条完整验收链与必要反例

用隔离实例及私有项目数据，保护用户进程。主链开始只给模型 descriptor 与随包帮助，不给预置记录 key、owner 数字或正确答案；回归驱动可消费发现结果，但标明它不是陌生模型盲测。

- 公开概览→发现集合/当前选择/草稿与操作→按公开有界读取取得至少两段内容（现有 200 条负载保留），选择一个非当前且在初始物化区间之外的返回 key。先证明纯读取没有选择/草稿/滚动副作用，再执行公开选择。
- 读回选中 key、对应表单 owner、草稿/applied 与可用性；公开编辑→Apply/Cancel 精确生效，先前对象的未应用草稿按既有契约保留、不隐式 Apply。再由电脑操作工具在普通窗口切换/输入一次未 Apply 标记，公开读取并继续处理；最后看受影响画面对应。合成键鼠、AX与真实用户/IME/VO分别标记，不增加用户亲自操作门。
- 正常筛选无结果与清除筛选有明确事实；未知/未授权对象、陈旧记录或分页依据具名拒绝/重新发现，状态保持。分页期间版本变化作一个确定性反例即可，不扩成并发压力专项；同名/多集合不得静默读首个。
- 包外消费者用最终同源 SDK 完成“发现自己的列表→取得未物化对象→选择/读回→同 owner 修改/取消”的受影响短链，证明不是 assets 专用实现。已通过的动效、减少动态及多窗口历史按各自身份保留；IME/VO、全平台等未验范围仍是未验，本轮不新增这些门。

测试优先针对新增契约/绑定的决定性反例，源码有变化后才跑相关测试与必要构建；同一 target 串行，不能靠陈旧测试二进制或重试刷绿。各改动汇合后导出一次锁定 SDK，核清单及正常包外消费；源码修复、入包、消费者验证分别陈述。能力若只得到有限读取，必须说明限制与可用下一步，不能把 `limited` 标签本身当作完成读取链。

### 13.5 收口与投入边界

本页是唯一实施依据，§1–8通用要求和本节一起生效，不另开执行卡。沿 [产物容量](../../AGENTS.md#artifact-space-budget) 与 [验证投入](../../AGENTS.md#verification-value) 规则复用构建树/消费者：开工核空间，默认新增保留≤10GiB、峰值后余量≥20GiB；完整包保留当前候选与最近可用版本，必要 RED 原件单独保留。不要把所有历史工作区递归带进 SDK，不清用户或别线产物。

结束集中说明公开入口现在多解决了什么、哪里仍有限；附同源身份、必要原件与截图核对、反馈 submission、空间账和自有实例清理。只提交 pending_review，独立复核完成；不自行 stage/commit/push/发布，不改 skill 来替代运行时接入。只有根因/安全方案仍不明确的实质阻塞才集中升级，正常接线与本包相关修复自主做完。

<a id="public-collection-r16-delivery"></a>
## 14. r14–r16 交付结果（执行者记录；独立复核退回见§15）

### 14.1 公开入口现在多解决了什么

- 集合发现：`context-summary` 的 `collection_indexes` 给出目录资源 id、声明版本、`index_bytes`、`read_catalog` / `read_first_segment` 提示；`window.collections` 给出总数、物化区间、selected/focused key，并按名字连到目录。宿主 200 条与包外 24 条轨迹列表用**同一** `CJGUI_COLLECTION_INDEX/1` + 既有 `READ_RANGE` 机制表达各自真实数据，无第二套列表或 AI 数据库。
- 有界读取：宿主 19261 字节、包外 1114 字节目录均分多段读全（包外 10 段 ×120B），返回稳定 key、名称、 acting owner、未物化标记、has-more 与版本依据；纯读取前后 owner 字段与 `WINDOW_COLLECTION` 逐字相等（无选择/草稿/版本/滚动副作用）。
- 屏外对象操作：从返回行中取非当前且不在初始物化区间的 key（宿主 asset-0108、包外 lane-23），公开 `SELECT_RECORD` / `MOTION_SELECT_LANE` 选择后读回选中 key、表单 owner、草稿/applied；编辑→Cancel 精确还原→Apply 精确提交；前一对象未应用草稿保留、无隐式 Apply。
- 人侧接续：mwdrive 合成 HID 在普通窗口键入未 Apply 标记（`人侧未应用标记 r16`），公开读取确认后公开 Apply 在同一 owner 接续；包外侧另以滚轮+`pressid motion-lane-23` 证明界面选择与公开选择同 owner（version 5→6、物化区间 14..24）。
- 具名结果：筛选无结果=正常空目录、清除筛选恢复全体；未知 key/别名 key=`record_not_found`；对 acting owner 做 range 读=`unauthorized_resource`(exit 5)；陈旧版本=`stale_version`；分页中版本移动=具名失效并保留旧部分、重新发现读全新投影；项目 RESOURCE 2000 读目录=`not_a_collection_index`；同名多集合不静默取首。

### 14.2 本轮修复与归因（source_fix）

1. 宿主/包外目录声明与客户端发现入口（r14 前段，已随 r14 SDK 验证）：应用声明目录资源，客户端 `read_collection_index` 有界分页。
2. 公开选择后表单 owner 换绑、概览目标语义与拒绝原因（r14，RED/GREEN 见 `rebind-red-green/`、`client-ambiguity-red-green/`、`client-resource-naming-red-green/`）。
3. **整份授权静默不安全**：只声明 `READ_RANGE` scope 而未 `connection.enableRangeReads(provider)` 时，`hasSafeAuthorization()` 判整份授权不安全，应用 exit 3 且无 descriptor、无具名原因（RED `red-external-r14-attach/`）。修复为消费者接线（两份 motion.cj 在 attach 前启用并 trace `range_reads=`），共同 transport 未改（W 写集）。
4. **目录与窗口集合名字不一致留下裸 null**：目录 `COLLECTION` 名 ≠ 窗口 semantic id 时 `catalog_resource_id=null` 且无解释。修复：消费者常量改为 `motion-scroll`；共同客户端对无匹配窗口集合的目录输出具名 `limited_return`（含双方 id 与名字不变量），RED/GREEN `client-name-link-red-green/`。
5. **契约说明未随 SDK 分发**：导出脚本把 `shared_operation_core/README.md` 替换为 558B 桩，源 README 的目录契约到不了消费者。修复：把发现来源、名字不变量与双声明前提写入随包 `client.py` 的 `collection-index` 子命令 description（导出字节上已核实可见），守卫测试 `test_bundled_help_states_the_catalog_serving_preconditions`（RED/GREEN `client-help-precondition-red-green/`）。

### 14.3 验证（consumer_verification，均非陌生模型盲测）

- 宿主公开链 13/13、反例链 11/11、人侧链 6/6：`collection-r14/green-r16/{chain-r16,counter-r16,human-r16}.log`，客户端为 r16 SDK 随包 client.py。
- 包外消费者 23/23、仓内同源消费者 23/23：`green-r16/{external-r16,inrepo-r16}.log`；两者 `window-final.png` 已整窗目视核对，见各自 `screen-consistency.md`（列表顶缘半行为非对齐 offset 的正常视口裁剪；公开选择不承诺滚动）。
- 客户端全量 `Ran 374 tests … OK (skipped=2)`（`client-full-suite-r6.log`），目录专项 20/20（`client-catalog-suite-r6.log`）。
- 失败原件保留：`red-external-r14-attach/`、`attempt-external-r14-naming/`(22/23)、`green-r16/attempt-external-r16-driver-type/`(驱动 int/str 比较错误)、`green-r16/attempt-human-r16-stale-label/`、`green-r16/attempt-r16-relative-out/`(驱动相对路径)。后三者为驱动缺陷，非产品缺陷。

### 14.4 同源身份（sdk_inclusion）

- 锁定 SDK `rework/sdk-public-r16`：648 文件、闭包 622、`exported_content_sha256=fb5b3a30665a25352951f5ce0129404c463ebf37ca73ee2464250263dbf0f522`、`source_content_sha256=c4de5ae5…`、`closure_sha256=eab1a909…`；`verify_sdk_r14.py` 复算 MANIFEST_VERIFY=PASS（`sdk-manifest-verify-r16.log`）。r14→r16 仅 `client.py` 一个文件变化，全部 `.cj`/native 输入哈希不变；`shared_operation_transport.cj=b46edd5c…` 未触碰。
- 逐文件哈希与二进制身份见 `collection-r14/final-identity-r16.json`：宿主 exe `ef166ac3…`（与 r14 同源未重建）、包外 exe `bef8650d…`、仓内 exe `0d242987…`；两份 motion.cj 同哈希 `9be3e1f4…`；两消费者 cjpm.toml/run.sh 均指向 r16 且 guard 一致。
- 宿主示例 `prototype_bridge.cj`/`prototype_domain.cj` 不在 SDK 闭包（NOT EXPORTED），宿主验证来自仓内构建；包外/仓内消费者不依赖宿主示例。

### 14.5 剩余边界

- 公开选择/读取不滚动列表（契约如此），屏外选中行需人侧滚动才可见；目录只覆盖声明集合，不等于理解全部页面。
- SDK 内 `shared_operation_core/README.md` 仍为导出桩；本轮只把目录契约迁入随包客户端帮助，其余源 README 内容仍未分发（导出脚本属他线写集，未改）。
- 减少动态及多窗口历史沿用各自已验身份，未验的 IME/VO、全平台边界继续保留，不表述为 r13 全部通过；`limited` 标签不作为完成依据。
- 驱动为回归驱动（消费发现结果），不是陌生模型盲测；合成 HID 已标记，未加用户亲自操作门。

### 14.6 反馈、空间与清理

- issue `7fa4c28f0df04f2aac2aa7337af45ebb`（关联 `37d296f3`，保持 completed），claim generation 2；attempt 与 pending_review submission 见统一库 `~/.cjgui/feedback/projects/prototype-host/`，由独立复核线程完成。
- 空间：开工/收尾宿主余量 192→193GiB（≥20GiB）。本轮新增保留≈SDK r14+r16 50M、两消费者当前 target 240M、最近可用 retired target 240M（包外 r13、仓内 r14）、host-test-package 103M、证据/日志/截图约 40M；本轮释放≈包外 r11/r12/r14 与仓内 r10/r12 retired target 600M、未消费的 r15 SDK 25M。目录实测：`work/prototype-public-observation-20261114` 302M、仓内 ext-motion 279M、包外 280M。
- 实例：各链 finally 关闭自有窗口（exit 0）并 unlink descriptor；收尾 `ps` 无 CJGUIPrototypeHost/CJGUIExtMultiWindow/CJGUISection13Motion 残留；/tmp 中旧 sample 与他线 app-cjgui-* 目录不属本轮，未动。

<a id="public-collection-r16-rework"></a>
## 15. r16 独立复核与原目标续修（2026-11-14）

**唯一目标仍为§1、§13：模型仅凭公开连接发现并正确理解集合和屏外对象，经同一 owner 完成选择、草稿、Apply/Cancel与读回；截图仅作最后的一致性核对。** 本节补入复核后的修复与交付要求，连同§1–8、§13构成完整执行依据，不替换原目标、不另开执行卡。§14是执行者自验记录，不能作为本包已完成的结论。

统一反馈 `7fa4c28f0df04f2aac2aa7337af45ebb` 的 submission `4aaeca87af2640e2b497c26bf4713050` 已正式退回 `rework`，review `7a0c5a2bd7ec489ba0324c8e22ed86e2`，实修失败累计1。原执行者按实时库状态续领本包；已完成的 `37d296f3` 保持 completed。独立原件：[复核报告](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-collection-r16/REVIEW.md)。

### 15.1 保留已通能力，只补实际失败边界

最终 r16 SDK 648 个输出逐项哈希匹配。独立启动报告中的包外 app `bef8650d…`，公开发现目录、按120B分段读全均可用；从返回目录取得当前物化范围外的 lane-23，公开选择后 owner 版本0→1、选中 key 与窗口集合投影一致，见 [独立选择 GREEN](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-collection-r16/independent-select-green.json)。保留宿主200条、包外24条集合的既有接通、共同草稿与相应反例，不重新造发现协议或重做整套历史。

本包要修的是下面两项已在最终候选实际复现的问题，并一次完成同源SDK、受影响正常消费及反馈收口。生产修复仍交原执行者，不要求再向指导逐项询问。

### 15.2 R1：读取预算必须在发请求前生效

最终 r16 随包客户端执行 `collection-index <公开发现的目录ID> --max-bytes 8 --segment-bytes 4096`，实际读1114字节、退出0并返回 complete。[RED](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-collection-r16/budget-red.json)。`client.py::read_collection_index` 每段 end 未限制剩余预算，且读完目录后跳过预算判断，是明确责任入口。

修复每次 READ_RANGE 的请求边界，使累计读取的目录内容不超过 max-bytes；不能先超读再截返回文本，也不能把有剩余内容的受限读取报成 complete。未读完时保留准确 bytes_read、has_more、版本与可用续读位置；足额时照常完成。预算指目录内容字节，不误称包含 GET_CONTEXT/协议信封的一切流量。

用小型确定性测试覆盖“预算小于单段”“预算不是单段整数倍”“恰好完整长度”，核实际请求范围与返回事实；保留本次8/4096反例的修前失败和修后结果。无需为这处客户端边界重建一批应用或重跑无关全套测试。

### 15.3 R2：同版本分页必须读取同一字节投影

最终包外实例：先读版本0的 `[0,120)`；只改变滚动位置，目录从1114字节、物化区间 `[0,10)` 变成1115字节、`[10,20)`，版本仍0；旧版本续读 `[120,1114)` 仍被接受，拼接缺少结束标记。[RED与原始分页](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-collection-r16/scroll-version-red.json)。这是 AX 滚动条写入后的公开事实，不当作物理滚轮/VO验收。

责任入口：两份同源 `motion.cj::laneIndexText/laneIndexResource/readRangeFromExternal`，以及宿主 `prototype_bridge.cj::collectionIndexText/readCollectionIndexRange`。目录正文包含实时物化范围，版本却只取业务 revision。共同 `composable_ui_collection_index.cj` 的契约说明也须明确版本覆盖全部序列化事实，不能让应用各自猜测。

优先在现有目录投影和 READ_RANGE 内解决：保证目录身份/版本、字节长度和每一段内容对应同一不可变投影；视口/过滤/内容等导致序列化字节变化后，要么继续服务明确的旧快照，要么具名拒绝并提供重新发现路径。可用目录派生快照/独立版本；若采用拆分稳定逻辑目录与实时视口元数据的方案，须保持公开区分与兼容说明。按证据选择最小方案，不新增通用数据库、AI专属状态或独立运输栈。

**目录版本与业务版本分清：** 单纯滚动/缩放不能抬升业务 owner、draft 或 applied 版本；动作仍使用公开上下文给出的业务前提，不能把目录修订号误当 invoke 的 expected_version。派生缓存只保存同一权威的投影，不成为第二份可修改业务数据。纯读取不触发聚焦、选择、滚动、布局重建或业务写入。不得通过禁滚动、偷偷选择再切回、扩大段大小一次读完、忽略结束标记、自动反复重试来绕过反例。

两消费者和普通宿主都接同一公共契约。补一个可控的“首段→滚动/视口变化→续段”反例，要求相同字节投影或具名失效；再保留一个过滤/内容变版反例，确认没有破坏原拒绝语义。截图只能在公开链之后检查受影响画面。若应用绑定是根因就修绑定，公共约定不足则在共同入口和随包帮助收束，不顺手改 renderer/输入或 W/H 适配。

### 15.4 汇合验证、冻结范围与一次交付

- 根因明确后修相关公共客户端/目录约定、宿主与仓内/真正包外消费者。先查并续领现有 issue 与实际写集；共同 transport 仍按实时认领协调，不能借“additive”绕过其他线程写权。当前两项反例不要求另造 transport；确需触及时按既有协作规则处理。
- 源码汇合后按已有 source-lock 流程一次导出最终 SDK，核同源输出；真正包外消费者用该包完成受影响短链。普通宿主保留200条、包外保留24条：公开发现→预算受限/足额读取→分页一致性→从返回行选屏外 key→同 owner 编辑/取消或应用并精确读回；人侧一次接续与最后画面核对按实际受影响处复用或补证。读取不改变业务值/版本、选择与视口；人为滚动不算读取副作用。
- 只跑修改影响的测试与必要构建，同一target串行；不要重开已经通过的动效、减少动态、完整历史矩阵。IME组合态、完整VO、全平台等原未验边界仍未验，不改写成“基线已通过”。没有新证据疑点时，不为增加测试数字重复采集。
- 本次提交把整个实时 `ACTIVE_DIRECTION.md` 同时列入源码与证据冻结，只有H/W变化也造成漂移；E段与提交时相同。[漂移证据](../../work/prototype-host-workspace-20261110/guidance-review-20261114/public-collection-r16/active-drift.diff)。下一次正常更新E段，提交仅冻结E段快照与实际本线源码、任务页、必要证据；不把实时ACTIVE整文件纳入冻结写集/证据，不回滚H/W，不改旧冻结哈希。交付报告如只追加本线节，也优先引用稳定节快照，避免与别线争用整份历史文档。
- 文档与身份定稿后再 attempt/submit，提交后不继续修改冻结集。source_fix、sdk_inclusion、consumer_verification按实际分别填写；两项功能RED归本次一次实修失败，文档冻结修正与工具拒绝不另计。只提交 `pending_review`，不自批；不要为同义文档反复补交一整轮。
- 继续遵守§7–8、[产物容量](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)：复用现有消费者/构建目录，只保留当前与最近可用完整包及必要RED，新增默认≤10GiB、峰后余量≥20GiB，按精确身份清理自有实例，不动用户或其他线程产物。不修改skill、不stage/commit/push/发布。

集中交付说明两项前后行为、正常公共入口现有能力与剩余边界，给出最终源/包/应用身份、关键原件、反馈submission和空间账。原目标完成到执行者自验且提交待复核即停；独立复核结论由另一线程记录。

<a id="public-collection-r17-rework"></a>
## 16. r17 返工结果（2026-11-14，执行者自验，待独立复核）

### 16.1 两项 RED 的前后行为

- **R1 读取预算**：修前包外 `bef8650d…` + r16 客户端 `--max-bytes 8 --segment-bytes 4096` 实读 1114B、exit 0、complete（[RED](../../work/prototype-public-observation-20261114/collection-r14/red-external-r17/budget-red.json)）；宿主单段变体同样 complete 19230B（`green-r17/catalog-r17c/budget-red-single-segment.json`）。修后 `client.py::read_collection_index` 在**发请求前**把每段 end 夹到剩余预算：包外 300B 预算→`limited/byte_budget_limited`、bytes_read=300、has_more、next_read 续读位；足额 1114→complete；宿主 8/250→limited、足额→complete。确定性单测 23/23 核**实际请求范围**（`client-catalog-suite-r17.log`），修前失败原件保留。
- **R2 分页投影一致性**：修前仅滚轮使目录 1114→1115B、物化 `[0,10)`→`[14,24)` 而版本 0→0，旧版本续段 AVAILABLE true 且服务混合字节（[RED](../../work/prototype-public-observation-20261114/collection-r14/red-external-r17/old-version-continuation.json)）。修后共同 `composable_ui_collection_index.cj` 投影跟踪器对**全部序列化事实**（含物化区间）派生目录修订：滚动⇒目录版本+1 而业务 owner/draft/applied 版本不变；旧版本续段 rc4 `version_conflict` 并给重新发现路径；目录版本用作 invoke expected_version⇒`stale_version` 且状态保留；同版本 10 段与单段读取逐字节相等。宿主 16/16（`green-r17/catalog-r17c.log`）含 97B 同版本分页字节相等、真实滚轮 `[0,15]→[4,19]` 业务 205 不变、过滤/内容变版反例保持原拒绝语义。未禁滚动、未偷选、未扩段绕过。

### 16.2 保留能力与受影响正常消费

- 宿主公开链 13/13、反例链 11/11、人侧链 6/6（not_run=0，真实合成键入）：`green-r17/{chain-r17,counter-r17,human-r17}.log`。
- 真正包外消费者 29/29、仓内同源消费者 29/29：`green-r17/{external-r17,ext-twin-r17}.log`；两者均按 r17 SDK 重建（`build-ext-r17.log`、`build-ext-twin-r17.log` 的 source_origin 指向 r17），链含发现→预算受限/足额→分页一致→屏外 lane-23 选择→同 owner 草稿/Cancel/Apply 精确读回→人侧滚轮+press→整窗截图核对→正常关闭。`external-r17/window-final.png` 已目视：轨迹 23 选中、标记已应用、列表末尾，与公开事实一致。
- 共同测试经 `verify_cjpm_mac_testing_link.py`：filter `*collectionIndex*` **11/11 PASSED**（含新增 `collectionIndexProjectionVersionCoversEverySerializedFact`），TOTAL 1211、FAILED 0（`green-r17/common-test-link-r17/cjpm-test-0.log`）。客户端全量 OK（skipped=2）。
- 未重跑已通过的动效/减少动态/历史矩阵；IME、完整 VO、全平台仍未验，不改写为通过。

### 16.3 同源身份（sdk_inclusion）

- 最终 SDK `rework/sdk-public-r17`：651 文件、闭包 625，`exported_content_sha256=0bd1fd5644b8eb234228d661563e99061889107f992e3ed40d84bdbb6e135a8d`、`closure_sha256=12f8865d71e5912046e2dd90483bbf45c3f848d2391edbb16a33b8b2ca4087b0`、`source_content_sha256=941eea346e8a0a8381e2f04e6af0328223687f437aa496158f61e20761e923c1`；定稿后复算 MANIFEST_VERIFY=PASS（`sdk-manifest-verify-r17.log`），source-lock `rework/sdk-public-r17-source-lock.json`。一次导出，未反复重导。
- 包内 `client.py=c3c360ec…` 与仓内逐字相同；`composable_ui_collection_index.cj=1c3a2578…`；`shared_operation_transport.cj=b46edd5c…` 未触碰（W 写集）。宿主 exe `3d174b99…`、包外 exe `d408b96a…`、仓内 exe `5f237839…`；修前包外 `bef8650d…` 保留于 `red-external-r17/prefix-bundle-r16/`。两份 motion.cj 同哈希 `583b36af…`，两消费者 cjpm.toml/run.sh 均指向 r17。
- 逐文件哈希见 `collection-r14/final-identity-r17.json`；宿主示例 bridge/domain 仍 NOT EXPORTED，宿主验证来自仓内构建。

### 16.4 剩余边界

- 沿用§14.5：公开选择/读取不滚动；SDK 内源 README 仍为导出桩（导出脚本属他线写集）；驱动为回归驱动非陌生模型盲测，合成 HID 已标记。
- 探针确认宿主 `SELECT_RECORD` 不校验 expected_version（表单动作严格校验）：既有行为、不在本轮两项 RED 范围，未静默改动，记为边界待后续阶段取舍。
- 目录版本只覆盖目录投影，不等于业务版本；业务动作前提仍取公开上下文 VERSION。

### 16.5 反馈、冻结与空间

- issue `7fa4c28f0df04f2aac2aa7337af45ebb`：写集补入 RED 驱动后 release/re-claim（generation 4，token `c03db4a83add43198c0773422940afd6`），失败计数 1 保留；attempt 与 `pending_review` submission 记入统一库 `~/.cjgui/feedback/projects/prototype-host/`，由独立复核线程完成，不自批。
- 冻结仅 E 段快照 `collection-r14/active-e-snapshot-r17.md` + 本线写集 `claim-scope-r17.json`（20 路径）；实时 ACTIVE 整文件不入冻结，H/W 并行更新不回滚。
- 空间：开工/收尾宿主余量 189GiB（≥20GiB）。本轮新增保留≈SDK r17 25M、修前 bundle 38M、test-link 图增量约 300M（host-test-package 401M，单一可复用测试图）、证据/日志/截图约 40M；释放≈两消费者旧 target+staging 304M（重建后净持平）。目录实测：work 树 609M、包外 280M、仓内 ext-motion 278M。
- 实例：各链 finally 关闭自有窗口（exit 0）并 unlink descriptor；收尾 ps 无三类 app 残留；/tmp 他线目录未动。

<a id="public-collection-r17-independent-review"></a>
## 17. r17 集合返工独立批准（2026-11-15）

issue `7fa4c28f0df04f2aac2aa7337af45ebb` 的 submission `d9f38891112a4fa1b88aad7642b3e7bc` 已独立 approve，review `5a0e346b4c4c41e2bf10eb12db319c74`，统一库返回 completed，实修失败历史 1 保留。§16是执行者提交时记录，本节是当前结论。批准集合发现、预算与分页一致性这一范围，不代表所有公开业务动作已可靠。

30项冻结源码/证据、651个SDK输出及4个二进制身份均匹配。在最终宿主 `3d174b99…` 的私有项目副本独立验证：8/250字节预算精确受限；19230字节目录161段与1段同版本逐字节一致；仅滚动使目录版本1→2、物化范围变化，业务版本仍205、字段载荷不变；旧版本续段具名version_conflict。滚动输入为AX滚动条，不冒称物理滚轮或VO。两消费者29/29及宿主原链按最终身份核查，未重复构建；共同过滤为11 passed/1200 skipped，不是1211全跑。原件见[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-collection-r17/REVIEW.md)、[预算](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-collection-r17/budget-independent-green.json)、[分页](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-collection-r17/paging-independent-green.json)。

同时新复现两个实际问题，已分别登记：`b5a06833c8b242c1b31b4f3bff5a8899`（陈旧公开业务动作仍写入）、`752c92f2378b469192f706a74e4f5f6b`（重复选择与空标题的误导反馈）。责任集中在宿主 `prototype_domain.cj`，其源与r16相同，是独立既有接线问题；不退回已通过的预算/投影实现，但也不再只列为“已知边界”。详见[动作RED原件](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-collection-r17/public-action-freshness-red.json)。下一包按§18处理。

<a id="public-action-freshness-and-selection"></a>
## 18. 下一包：公开业务动作的版本保护与选择语义

### 18.1 一个目标与实施边界

继续§1的唯一目标：**模型仅凭公开入口发现对象、理解状态并执行操作，旧观察产生的请求不能误改新选对象，成功、无变化和拒绝的反馈必须准确；电脑操作与公开操作仍消费同一权威。** 先完成下面两项，再用一次正常连续消费验证这条能力，不另开新应用、组件包或大型协议工程。

复用r17公共客户端、集合目录、分段读取与投影版本跟踪器、现有宿主桥/领域动作和原表单绑定，不新建另一份owner或AI专用业务状态。现已具备公开发现与写入能力，本包加强的是共同操作的可靠性和可理解性，不是重新做AI读取。查现有公开契约及共同入口后，优先在准确责任处修正；不把宿主局部缺陷预设为底层缺少框架能力。

开工读AGENTS、ACTIVE E、本文件§1–8与§17–18；加载当前cjgui-app-dev，识别实际消费者依赖，查询上述两个issue、复现原件与实时认领。原子认领实际写集，重叠按现有机制协调，集中实现、汇合后提交；不得删掉实际修改文件来绕过认领。不要修改已completed集合issue的失败计数或重新实现其修复。应用公开连接的消费过程不依赖安装skill；skill仅用于开发/反馈。

### 18.2 P1：版本不匹配先拒绝，禁止副作用

反馈：`b5a06833c8b242c1b31b4f3bff5a8899`。已复现的原例是：公开版本205观察A，当前已变207后，旧205的SELECT_RECORD仍选中B并到209；旧205的RESTORE_DEFAULTS又把B的applied值改为空/0/false，到210。全部在私有副本发生。不能用调用前再读一次、自动重发或客户端缓存刷新替代服务端拒绝。

先沿 `PrototypeHostBridge.executeFromExternal` 的版本带翻译和 `prototype_domain.cj::executeAction` 确认责任，在所有相关业务分支产生任何修改、选择换绑或刷新副作用之前，按既有契约核对**归一后的业务expectedVersion**。本包包括SELECT_RECORD、FILTER_RECORDS、声明动作RESTORE_DEFAULTS及同一路径内实际存在的修改动作；FILTER目前只有源码依据，先补最小反例。尽量复用既有具名拒绝/结果构造方式，不新增平行协议或更改公共版本含义。

- 陈旧及未来非负版本请求必须拒绝，保持选择/筛选、所有受影响记录draft/applied、owner版本及绑定；拒绝回执版本如实。
- 正确版本的合法动作继续工作。目录投影版本与业务版本用途分清；不要以“两个整数碰巧不同”作为唯一验证。
- 既有无版本请求（如允许的-1）和跨会话身份要求先查同版契约，保留明确允许的兼容行为，不能借本包静默扩大绕过范围。UI内部同一动作仍可正常执行。
- 继续使用稳定对象/target身份。当前动作若依赖“当前选中”，校验与执行须在同一服务端操作边界，不能校验A后再用已经切换的B。
- RESTORE_DEFAULTS既有约定是立即应用默认值。本包不擅自将其改成草稿动作，也不顺手重订默认值规则；需要保证陈旧请求不能执行。

用已保全RED+针对性领域/桥测试证明失败保旧，再用最终宿主私有assets副本公开请求重现“读取A→切B→旧请求拒绝→新版本合法动作成功”。包含真正陈旧恢复默认的applied前后逐字段读回，不能只检查一个exit code。正常链不要向用户项目执行恢复默认。

### 18.3 P2：选择存在、无变化与显示名称分清

反馈：`752c92f2378b469192f706a74e4f5f6b`。责任入口：`selectKey` 把“已经选中”和“找不到”均返回false，外部动作误报record_not_found；`statusLine` 用标题是否空判断是否选中。

- 对公开目录确实存在且已选中的key再次执行选择，按既有结果契约准确表达成功无变化/已选中，不报record_not_found；不为制造成功回执而无意义增加版本。不存在的key仍具名拒绝、保旧。
- 是否选中取稳定选择身份，标题只负责显示。选中对象标题为空时，用现有可理解占位或key描述，不显示“未选择记录”。真实无选择、空筛选、选中项被筛掉的现有产品策略保持，并分别如实表达；不把屏外等同于不存在。
- 公开selected_key、TARGET、字段owner、可见选中态与状态文案一致。必要时修正共用结果/状态生成处，不靠截图脚本替应用改文案。

在与P1同一最终候选上验证重复选择、未知key、合法选中但空标题、真实无选择/空筛选。空标题可沿现有合法恢复默认路径在私有数据上取得，不通过修改正式数据或放宽校验造通过。

### 18.4 一次正常公开消费与必要回归

以同一宿主私有项目完成：仅凭公开发现取得一个屏外对象与动作前提→公开选择/编辑→电脑操作切换或输入，使旧观察过期→公开陈旧动作拒绝且保旧→重新读取后合法编辑/Apply/Cancel→逐字段读回→重复选择/空标题反馈核对。最后才看受影响画面，核对选中、值、状态文字；标清AX操作、合成系统输入与真实真人/VO的证据边界。

保留r17的200条/24条集合、目录分页和共同草稿绿色成果。只做本包受影响的短链与相关测试；没有改变集合模块或两个motion消费者就不重跑其29项/动效/生命周期矩阵。无需为补样本另造业务项目。当前界面、业务及反馈已可公开发现，禁止回到先截图猜目标、硬编码target或查私有状态再冒充公开消费。

若只改宿主领域/桥/状态文案，应用不在SDK导出闭包中，**复用r17 SDK并写明sdk_inclusion=not_applicable，不为本包强制重导SDK/重建无关包外应用**。如果实际修到公共模块，才按相关影响完成同源锁定导出和一个正常包外短链。变更前后准确记录责任归属与身份，不能把checkout修复说成其它平台/应用已升级。

### 18.5 集中交付与停止边界

按AGENTS的受影响验证、同target串行和[容量规则](../../AGENTS.md#artifact-space-budget)执行。复用本线工作目录，默认新增保留≤10GiB、峰后宿主≥20GiB；保留必要RED/GREEN与输入读回原件，关闭并清理准确身份的自有实例/端点。不要批量清理已有SDK、他线或用户资源。

两项按实际source_fix/sdk_inclusion/consumer_verification、根因、反例与最终正常链集中写回统一反馈库并submit为pending_review，独立线程批准；完成前核对冻结身份和路径。新发现的同目标问题允许证实后修复并反馈；无关大扩展记录，不挤入本包。同一问题重复失败按AGENTS复盘/升级，不能靠重试掩盖拒绝缺口。

更新本页交付节、总交付报告新节及ACTIVE E一段（原则≤600字），H/W/L等并行内容原样保留。只冻结E快照与实际写集，不冻结实时ACTIVE整页。最后一次报告解决的真实问题、正常操作收益、未验边界、issue/submission及空间账；不为文档同义确认再开一轮。未经要求不改skill、不stage/commit/push、不发布；不调用外部顾问或接管其它平台。整体仍为experimental，IME/完整VO/跨平台等旧边界不冒称通过。

<a id="public-action-freshness-r18-delivery"></a>
## 19. r18 交付结果：公开动作版本保护与选择语义（2026-11-15，执行者自验，待独立复核）

按 §17–18 完成，r17 已批准成果不返工；认领 actor `zcode:prototype-public-r18`，两个 issue 原子认领（写集：`prototype_domain.cj`/`prototype_controller.cj`/`prototype_bridge_test.cj`），失败计数 0。

**P1（b5a06833）版本不匹配先拒绝。** 责任确认：桥 `inboundVersion` 已做版本带翻译，但 `PrototypeProjectDomain.executeAction` 对 SELECT_RECORD/FILTER_RECORDS/声明动作完全不核对版本。修复在 executeAction 顶部、任何副作用前按既有表单契约核对归一化业务版本（`version_conflict`、CONFLICT=true、版本保旧；负版本=不校验的既有兼容保留，UI 内部 -1 路径不受影响）。验证：4 项针对性桥测试修前全 FAILED（RED 原件保留）→修后 13 PASSED/0 FAILED；最终宿主公开链中，AX 行点击换绑后旧 v0 的 SELECT_RECORD（RED 原样场景：切换对象并推进版本）、RESTORE_DEFAULTS（改新选对象 applied）、FILTER_RECORDS 及未来版本全部具名拒绝且逐字段保旧；正确版本合法动作成功。

**P2（752c92f2）选择存在、无变化与显示名称分清。** `selectKeyState` 三态化（不存在/已选/完成选择）；重复选择已选 key 返回 applied=true/`already_selected` 且版本不变，不再报 `record_not_found`；未知 key 仍具名拒绝保旧。`selectionDisplayName`（标题空回退稳定 key）供 `statusLine` 与控制器切换文案共用：空标题选中显示“已选 asset-0002”而非“未选择记录”；“选中记录被筛掉”与空记录集既有策略保持并如实表达。

**一次正常公开消费（§18.4，20/20）。** 完整私有 assets 副本（prototype/data/ui/session，详情界面文档按 r17 同路径恢复呈现），r17 随包 client 驱动：发现→纯读无副作用→屏外对象选择/编辑/Apply/Cancel→电脑操作（mwdrive AX 行点击，合成输入已标注）使旧观察过期→陈旧动作拒绝且保旧→重新读取后合法编辑/Apply/Cancel→逐字段读回→重复选择/空标题反馈核对→最后截图核对选中高亮、详情校验态与状态行一致（[window-final.png](../../work/prototype-public-observation-20261114/r18/green-r18/window-final.png)）。驱动消费发现结果，非陌生模型盲测；不新增真人/IME/VO 门。

**身份与边界。** `prototype_domain.cj=5e09e80f…`（修前 6f972bc5…）、`prototype_controller.cj=58736e1e…`、`prototype_bridge_test.cj=8b7dfa4a…`；宿主 exe `86e3e3bb…`；sdk_inclusion=not_applicable（宿主示例不在 r17 SDK 闭包，`0bd1fd56…` 原样复用，client `c3c360ec…` 未变）。一并修正陈旧桥测试助手 `prototypeReadCatalog`（仍用业务版本当目录 READ_RANGE 版本，与 r17 R2 契约相悖；r17 投影落地后首次运行暴露，非本轮回归）。SELECT_RECORD 现在与表单动作同一版本契约，r17 记录的“SELECT_RECORD 不校验版本”边界就此关闭。200 条/24 条集合、目录分页、共同草稿 r17 绿色成果未重跑；IME/VO/全平台边界保留。反馈：两 issue 各 1 项 passed attempt 后 submit pending_review（submission：b5a06833→`6e0aac7c8786461997ac35ab234712b3`、752c92f2→`d21fba1f55e445b68e8fc0044411f578`），不自批；空间账见[交付报告 §44.39](../plans/2026-11-08-prototype-host-delivery.md)。

<a id="public-actions-r18-independent-review"></a>
## 20. r18 独立复核：P1批准，P2保留非空绿线、空记录集退回

P1 `b5a06833c8b242c1b31b4f3bff5a8899` submission `6e0aac7c8786461997ac35ab234712b3` 已approve，review `2c564facaa004c41823cdd4d2bc4707c`，completed/失败0。P2 `752c92f2378b469192f706a74e4f5f6b` submission `d21fba1f55e445b68e8fc0044411f578` 已reject，review `14dadffbfbff4910a2bc165a4d846f70`，rework/实修失败累计1。两项分别处理，不把一项剩余缺口扩大成整包成果作废。

独立核对19项冻结内容，最终宿主`86e3e3bb…`与r17客户端`c3c360ec…`匹配。私有正常assets中，公开发现屏外A并切B后，旧/未来业务版本各调用SELECT_RECORD、FILTER_RECORDS、RESTORE_DEFAULTS，六次全部version_conflict且业务版本/选择/整个字段投影不变；合法动作、重复选择、未知key、空标题稳定身份显示均通过。独立11项检查、AX状态与最后查看的截图一致。执行者桥测试为13 passed/34 skipped/0 failed，不是47全跑；目录测试助手按r17资源version改正合理。详见[复核说明](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r18/REVIEW.md)、[独立正常与拒绝链](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r18/independent-action-results.json)。

**P2确证剩余。** 同一exe的私有assets保留声明/UI，只将records改为空、移除旧session，启动成功，公开visible=0/业务版本2。用当前2选择不存在的`review-absent-record`，仍exit0、APPLIED true、already_selected。原因：selectKeyState搜索未命中后将index与objects.size比较，空记录集的fallback表单owner使0<1，进而误认为selection==0就是已经选中。原§18包含空记录集与未知key，因此本次按实修未完全有效退回；不新增重复issue。[原始反例](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r18/empty-selection-counterexample.json)

**归因校准。** 执行过程“详情渲染依赖session restore”的普遍结论未成立。用与最终fixture相同的prototype/data/ui，只去掉session.json，当前exe仍公开结构accepted、文档applied:accepted，AX可读详情字段及新建会话状态。不能把此前瞬时缺图认定为缺少会话文件；本次不据此修框架或新增强制恢复依赖。[独立对照](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r18/fresh-load-summary.json)

三个自有实例经正常AX关闭，PID/descriptor已消失。指导无生产源码、构建、SDK修改，未接管H/W/L；下一包按§21收口，旧绿矩阵保留。

<a id="public-selection-empty-records-rework"></a>
## 21. 接续整包：空记录集选择拒绝与公开事实一致

### 21.1 目标、复用与授权

继续§1“公开入口先理解和操作、同一owner、最后截图核对”的目标。**本包完成P2剩余的记录存在性判断：没有记录就不能声称已选择某个key，真实已选记录才可返回already_selected。** 复用r18版本门、三态选择、selectionDisplayName、r17目录及公共客户端；保留P1、非空列表、空标题和筛选策略成果，不重做实现。

原执行者读AGENTS、ACTIVE E、本页§1/§18/§20–21及P2最新review/原件，按当前统一反馈流程续领`752c92f2378b469192f706a74e4f5f6b`实际写集；失败1不因换actor/阶段清零。P1已经completed，不重新认领或提交。当前授权是在宿主责任处修复、验证、回接；不另建反馈工具、状态机或公共协议。

### 21.2 已定位责任与修复原则

`runtime/cjgui/examples/prototype_host_app/src/prototype_domain.cj::selectKeyState` 应以**recordsValue中是否真实命中key**判存在，再区分“已选无变化”和“切换成功”。不能用objects.size替代记录存在性：无记录时用于字段承载的fallback owner不是一条记录。采用清楚的命中判定；不要靠禁止空数组、伪造默认记录、强制非空key或让客户端先过滤非法请求绕开服务端缺陷。

保留UI/恢复路径布尔selectKey的调用契约，公共非空重复选择成功无变化且版本不增，未知key具名拒绝且owner/绑定/版本不变。空列表、无records的纯表单项目应按其现有能力声明如实拒绝不存在的记录选择；不把表单owner消失作为修复手段。无需趁机重订空筛选、恢复默认或业务默认值规则。

### 21.3 以最小反例和正常消费收口

1. 复用[同一最终exe反例](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r18/empty-selection-counterexample.json)作为RED。补针对性测试：真实空records、无records纯表单、非空集合的未知key/当前key/另一个存在key。按动作实际声明区分“不支持该动作”和record_not_found；均不得将不存在对象报成成功already_selected。
2. 修后在同一正常宿主的私有空assets副本，用公开入口读到visible=0，再发当前版本不存在key，确认具名拒绝、版本/字段/绑定保旧。不要只调用私有函数判绿。用现有settings等纯表单做一次短边界核对即可，不另造应用。
3. 同一最终候选跑一条短的非空公开消费：目录发现→合法选择→重复选择无变化→一次过期选择拒绝→当前版本编辑与Cancel或Apply读回，确认P1门和共同owner仍在。保留原空标题与完整20项证据；只有本次代码实际影响时补测对应状态，不强制重跑20项或全桥矩阵。
4. 最后核对受影响空态/状态文案与公开事实。电脑操作可用AX/合成输入，明确证据类型；不冒称真人或VO。没有新失败就停止重复取图、重编和补日志。

本包不把“无session无法显示详情”当成已证缺陷，§20的同源正常启动反例应在结果中保留。若再次见到详情缺失，先核同实例的公开文档结算/结构/画面及fixture差异，必要原件入库后再判断，不能通过补回session直接认定根因。

### 21.4 同源身份、反馈与集中交付

沿用r17 SDK、既有可复用宿主构建目录；仅示例源码改动仍为sdk_inclusion=not_applicable，不重导SDK、不重建无关motion消费者。若实际影响公共模块，才按影响范围补同源导出和正常包外短链，不默认扩至renderer/输入/平台矩阵。

按AGENTS同target串行、[验证投入](../../AGENTS.md#verification-value)和[容量规则](../../AGENTS.md#artifact-space-budget)执行：默认新增保留≤10GiB、峰后至少20GiB；保留精确RED/GREEN与身份，清理本轮准确归属实例/端点，既有用户/他线资源不动。无需为这处应用存在性判断重跑动效、减少动态、IME/VO、性能或跨平台全套。

P2登记一次有实质结果的attempt，source_fix/sdk_inclusion/consumer_verification分别写清，提交pending_review待独立复核；不要把P1重报成未修或用新的issue/actor清零历史。更新本页下一交付节、交付报告新节和ACTIVE E一段（原则≤600字），不改其他线或冻结整份实时ACTIVE。当前候选与必要原件定稿后再submit，避免提交后改冻结材料。

持续完成修复、受影响正常消费、反馈及文档后一次集中报告。新发现的相关问题可以证实后修复并记录，重大归属或低收益反复失败按AGENTS集中升级；不逐补丁请示。未授权不stage/commit/push、不发布、不改skill、不调用外部顾问；不把本包通过称为全框架成熟。

<a id="public-selection-empty-records-r19-delivery"></a>
## 22. r19 交付结果：空记录集选择拒绝（2026-11-15，执行者自验，待独立复核）

按 §20–21 续领 P2 `752c92f2…`（actor `zcode:prototype-public-r18`，generation 2 token `619b8b64…`，实修失败历史 1 保留；P1 已 completed 不重动）。

**source_fix。** 根因与复核一致：`selectKeyState` 未命中后用 `objects.size` 判存在，空记录集的 fallback 表单 owner 使 `0<1` 成立，`selection==0` 再判“已选”。修复改为以 **recordsValue 真实命中**判存在（命中后才区分已选/切换），无记录时不把承载字段的 fallback owner 当成一条记录；未命中一律 `-1` → 公开 `record_not_found`。UI/恢复路径布尔 `selectKey` 契约、非空重复选择 `already_selected` 不增版本、未知 key 拒绝、版本门、`selectionDisplayName` 空标题表达全部保持（r18 成果不重做）。

**RED→GREEN。** 新增针对性测试 `prototypeBridgeEmptyRecordSetRefusesAbsentKeySelection`（空 records 列表项目 + 无 records 纯表单项目两形，当前版本不存在 key）：修前 FAILED（`refused.applied==true` 复现复核反例；[red-empty-test.log](../../work/prototype-public-observation-20261114/r19/red-empty-test.log)）；修后桥套件 **14 PASSED / 0 FAILED**（[green-bridge-test.log](../../work/prototype-public-observation-20261114/r19/green-bridge-test.log)）。

**公开消费（§21.3，10/10，[chain_r19](../../work/prototype-public-observation-20261114/r19/chain_r19.py) / [summary](../../work/prototype-public-observation-20261114/r19/green-r19/summary.json)）。** ①复核同一空 assets fixture（无 session.json）：公开 owner_state `visible=0` 下当前版本 SELECT `review-absent-record` 具名 `record_not_found`、版本/owner_state 保旧（RED 原样场景不再 already_selected），陈旧版本仍 `version_conflict`（P1 门在空集同样有效）；末次截图 [empty-state-final.png](../../work/prototype-public-observation-20261114/r19/green-r19/empty-state-final.png)——无记录列表、fallback owner 字段默认值+校验错误、状态行无选中声明，公开事实与画面一致，且印证 §20 归因校准（详情不依赖 session.json）。②现有 `projects/settings` 纯表单短边界：SELECT_RECORD 已声明但无记录可选中，`record_not_found` 拒绝、版本不变。③非空 assets 私有副本短消费：目录发现→合法选择换绑→重复选择 `already_selected` 版本不变→一次陈旧选择 `version_conflict`→当前版本编辑+Cancel 同 owner 读回。驱动消费发现结果；AX 仅用于截图，标注合成输入。

**身份与边界。** `prototype_domain.cj=70dea84baffec994792cfdd91e8104dc70151379135ff2d23cf6ce264506a321`（r18 修后 `5e09e80f…` 仅 selectKeyState 存在性判定一处变化）、`prototype_controller.cj=58736e1e…` 不变、`prototype_bridge_test.cj=b58518d2…`；宿主 exe `8a46e853dfcf5f54ad6c8a2477b7ab19cd7ced69703c837bb597afcf3bbca0c5`；sdk_inclusion=not_applicable（宿主示例不在 r17 SDK `0bd1fd56…` 闭包，client `c3c360ec…` 未变）。测试临时目录泄漏观察：`prototypeTestTempProject` 每用例在 /tmp 建目录不回收（本轮测试已清本会话两批 24 个 + 8 个 socket 目录；helper 归属他写集，仅记录不改）。剩余边界：空记录集的状态文案走既有“纯表单分支”（activeObject().statusText()），未新增“空列表”专用文案——现有能力如实表达；其余沿 §19。

**反馈。** attempt `f15020e8…`（passed）后 submit pending_review（submission `d1cbd6215bb6431b8a06202f1671a193`），失败历史 1 保留。本段保留提交时状态，独立终态见§23。空间：新增 r19 证据 ≈1.5 MiB；清理本轮自有 8 个 socket 目录 + 24 个测试 fixture 目录；宿主余 187 GiB。未 stage/commit/push/发布。

<a id="public-selection-r19-approved"></a>
## 23. r19 独立批准与新发现（2026-11-15）

P2 `752c92f2378b469192f706a74e4f5f6b` 的 submission `d1cbd6215bb6431b8a06202f1671a193` 已批准，review `fec7f1c40c7440589fd15a8638dea6e2`，状态 completed、generation 2、失败历史 1 保留；P1和r17集合完成状态不变。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r19/REVIEW.md)

3份源码及8份提交证据哈希匹配。最终宿主 `8a46e853…` + r17 client `c3c360ec…` 独立运行：原空assets反例和settings纯表单均具名record_not_found，完整公开上下文/字段保旧；非空目录发现→合法选择→重复选择不增业务版本→未知/陈旧拒绝均成立。复用同身份编辑+Cancel原件；桥测试准确口径14 passed/34 skipped/0 failed。最后实看空态，无记录列表、fallback字段/校验与状态对应；正常关闭三个自有实例，未构建、未改生产代码，SDK not_applicable。[空集](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r19/empty-checks.json) · [纯表单](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r19/settings-checks.json) · [非空](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r19/assets-checks.json)

新反馈 `69f381cfce8e4550b5aa41ed3180f8de`（event `1e01dfdad02d402d9a0a80138e0b1a33`，api_usability/usability_improvement）：空与非空assets的context-summary均推荐window-targets/window-context，而同连接实际window-targets为exit5/unauthorized_action；get已经包含本窗口投影。责任线索为公共client的summarize_context无条件填入next_reads/target_identity。该事实不否定P2正确性，也不说明窗口能力不存在；下一包解决发现指路的可信度。[观察与原件](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r19/discovery-observation.json)

<a id="public-discovery-guidance-next"></a>
## 24. 下一整包：让公开发现直接指导正确操作

### 24.1 一个目标与实施边界

继续§1的唯一目标：**仅凭应用交出的公开连接和随包客户端，模型能知道当前可读什么、如何取得正确身份与版本、哪些操作受限以及怎样继续，并完成一次共同owner修改和读回；截图最后核对一致性。** 本轮增加的是能力与授权约束下可信的公开导航，不新增窗口系统、第二套AI状态或skill运行时依赖。

开工读AGENTS、ACTIVE E、§1–8原则与本节；§23提供已完成基线和真实RED，无需重放全历史。按当前cjgui-app-dev识别实际依赖、查询统一库，以实际线程actor原子认领 `69f381cf…` 和必要写集；指导已登记观察但未认领或实现。r13共同草稿、r17集合枚举、P1/P2版本与选择、r2/r10布局动效生命周期直接复用。

### 24.2 修复实际错误指路，保留权限边界

先用当前候选复核§23两份原始响应，不重新从截图寻找业务事实。沿[公共client](../../runtime/cjgui/shared_operation_core/client.py)的summarize_context、既有公开能力/授权事实、[transport](../../runtime/cjgui/shared_operation_core/src/shared_operation_transport.cj)与[宿主连接说明](../../runtime/cjgui/examples/prototype_host_app/src/prototype_ai_connection.cj)判断归属。优先接通已有信息；不要按应用名、项目名、平台名或“有窗口节点”猜测支持窗口枚举。

- next_reads和target_identity必须一致：对本连接已知不可用/未授权的查询，不写成必走的可用下一步。无独立窗口枚举时，明确现有get中的窗口投影及适用范围；有合法多target能力时，仍提供真实发现入口，不把window-targets全删掉换通过。
- 区分支持、授权、当前状态可用以及未知。动作出现在目录、权限允许、当前字段可写不是同一事实；缺少事实时应标明未知和验证入口，不能默认true/false。只处理本轮正常链实际用到的动作，不借机发明完整权限管理系统。
- 若现有公开协议无法表达所需读取能力，可在共同归属做最小兼容扩展，随包帮助同步；旧客户端/旧服务端仍可明确降级。不以增加授权、自动重试写入、内部源码路径或要求安装skill来消除拒绝。
- ERROR仍保留原具名原因和退出码；拒绝后的建议应导向当前可用的重新发现路径，不能循环推荐同一已拒绝命令。纯查询不得产生业务写入。

本轮授权涵盖实际相关公共客户端、窄契约/运输接线、默认说明及正常消费者。共享transport等若有他线认领，先按正式流程协调；不能因为“只加几行”绕过写集。无需接管W/H平台适配或改变协议安全模型。

### 24.3 用现有消费者完成公开导航连续链

保留一个有区分力的RED：当前assets概览推荐window-targets，但同descriptor拒绝。修后做以下必要覆盖，已有绿色部分引用身份和原件，不逐项重编：

1. **普通宿主**：公开概览→按返回指路取得窗口/集合/选中key/字段target/草稿与applied→选择一个目录发现的屏外对象→编辑草稿并Apply或Cancel→公开读回。目标、参数、版本从当次公开事实取得；不得硬编码owner id、私有数据或通过AX补缺失业务答案。一次陈旧或未知目标拒绝后，重新公开读取即可继续；版本门和状态保旧保持。
2. **有真实target的既有消费者**：选用已经交付的多target正常应用，验证合法窗口/区域发现未被误删，身份种类不混用；只补发现→读一个正确target的受影响短链，不重跑多窗口保存历史整包。不能只用伪造响应证明正例。
3. **有限/空/拒绝边界**：复用现有欢迎态、空assets或纯表单代表例，核无内容、不支持、未授权和有限返回不混称“空页面”。客户端解析层覆盖未知能力/旧响应降级；真实窗口只需覆盖发生变化的分支，不创建大量新应用。

首次消费前只允许读取应用交出的连接说明、descriptor、随包help/协议和公开返回；遇阻再查同版实现定位，准确记录绕路。不声称已经做了陌生模型盲测，不另启动顾问。电脑操作工具可以替代用户执行受影响交互，标注AX/合成输入；最后核画面与公共事实，不把截图作正常发现入口。无UI变化则复用旧视觉收据，无需全尺寸重拍。

### 24.4 同源交付、反馈与收尾

公共client/模块变化时，用现有source-lock流程导出一次最终SDK，以同一仓库外消费者验证受影响读取及正常操作；宿主私有修复且不在闭包时明确not_applicable。source_fix、sdk_inclusion、consumer_verification分别回接，新发现相关问题证实后可在同一目标内修复并记录；不冒称W/H或全框架已成熟。

测试只回答上述反例、正常消费和兼容问题，按[验证投入规则](../../AGENTS.md#verification-value)止于足以改变交付判断的证据。不重开动效/VO/IME/GiB/全平台矩阵，不以重试或放宽断言刷绿。沿[容量规则](../../AGENTS.md#artifact-space-budget)复用构建和SDK目录，同target串行，默认新增保留≤10GiB、峰后余量≥20GiB；本轮若使用临时项目helper，确保自身fixture/进程/端点有准确归属并在结束后回收，不扩大成历史清理工程。

更新本页新交付节、报告唯一新编号与ACTIVE E一段（原则≤600字）；报告先写模型实际少了哪些猜测/绕路，再列身份、证据、边界和空间。定稿后attempt→submit到pending_review，执行者不自批。未授权不stage/commit/push、发布、改skill或调用外部顾问。持续完成这一整包后集中报告，无需逐补丁确认。

<a id="public-discovery-guidance-r20-delivery"></a>
## 25. r20 交付结果：公开发现指路与实际能力一致（2026-11-15，执行者自验，待独立复核）

按 §23–24 认领 `69f381cf…`（actor `zcode:prototype-public-r20`，token `1589dcb6…`，gen1，失败 0）。复核两份原始响应确认：单窗 project 连接未声明 GET_WINDOW_TARGETS（同 descriptor 实际 exit5/unauthorized_action），而概览无条件推荐 window-targets/window-context；ACTION 行是客户端可得的授权事实来源。

**source_fix。** `client.py::summarize_context`（`a0297a6f…`，修前 `c3c360ec…`）按 ACTION 行三态化窗口指路：声明 GET_WINDOW_TARGETS → 保持真实推荐；声明其它动作但未声明它 → 已知不可用，不进 next_reads，`limited_return` 具名「window enumeration (GET_WINDOW_TARGETS) is not declared on this connection; window content is served through this context's WINDOW_* rows and no window token is needed for the declared actions」，`target_identity.window_targets` 如实指向本摘要 window 段与 get 的 WINDOW_NODE/WINDOW_FIELD_VALUE/WINDOW_COLLECTION 行；无 ACTION 行的旧/有限响应 → 标 unknown 并给验证入口，不虚报可用。顺带修正推荐文本的 CLI 语法（`window-context <returned id>`，位置参数）。ERROR 保留原具名原因与退出码；纯查询无业务写入；未新增授权、未改 transport/宿主。

**RED→GREEN。** 3 项新单测（未声明不推荐/声明保持推荐/旧响应未知标注）修前 2 FAILED；修后 3/3，客户端全量套件通过。

**consumer_verification（17/17，r20 安装客户端驱动）。** ①普通宿主 project 连接：概览无窗口枚举指路 + limited_return/目标身份如实标注 + window-targets 仍具名拒绝；按概览自身指路完成 collection-index→屏外 asset-0108 选择→编辑→Apply→读回（备注精确一致），一次陈旧拒绝→重读→合法编辑+Cancel；末次截图与公开事实一致。②同一宿主 v2 workspace 连接（`cjgui.prototype-workspace.v2`，声明 GET_WINDOW_TARGETS）：概览保持真实推荐，window-targets 返回 4 个 live target，`window-context <target>` 读回成功——合法窗口发现未被误删，身份种类不混用。③仓库外多 target 消费者（`Desktop/cjgui-ext-multiwindow` 对 r20 SDK 重建 `2e32795c…`）：概览与自身声明一致、generated 目标发现入口保持并读回正确 target。AX 仅截图（合成输入标注）；驱动消费发现结果，非陌生模型盲测。

**sdk_inclusion=included。** 公共 client 变化，两步 source-lock 一次导出 `sdk-public-r20-locked`：files=680、closure=653、content `e9676aeb…`（lock sha `c57a45e2…`）；安装 client 与生产 SHA 一致（`a0297a6f…`）。lock diff（r17→r20）除本轮 client.py 外还含树内既有批准状态漂移（§13 动效/窗口/文档若干 `.cj` 与文档，及一处未认领的 transport targeted-only 分派守卫两行——关联 W 反馈 `89c4521f…`，r18/r19 已批准宿主二进制即由含该改动的树构建；本轮未验证其行为、不冒称已验，归属 W 线）。

**边界。** 宿主 exe 未重编（`8a46e853…`，本轮无宿主源码改动）；ext 旧 r17 二进制 `d408b96a…` 保留于 `target.r12-retire` 待复核后退役。原“AUTH_SCOPES两类连接均未发布”结论撤销，原始get已有授权明细，见§26；W/H 平台与其它应用未测；陌生模型盲测不做。反馈：attempt `0e0d4f2c…`（passed，提交时失败 0）后 submit pending_review（submission `8d7583a7164a45c8af7b15ce77b467a3`，实际提交generation 2；本段保留提交时状态，终态见§26）。空间：新增 SDK 25MiB×2 + r20 证据 ≈2MiB + ext 重建 target 119MiB（旧 target 待复核后退役）；清理本轮自有 socket/描述符目录 10 个；宿主余 184GiB。未 stage/commit/push/发布。

<a id="public-discovery-r20-independent-review"></a>
## 26. r20独立复核：保留主链，导航事实与target入口续修

`69f381cfce8e4550b5aa41ed3180f8de` 已rework，review `b1aee4fa6b0240f59834a2f47a1f046e`、generation 2、实修失败累计1；追加观察event `5da517339f4e451d9017d0d96d367078`。P1/P2/r17已批准状态不动。[独立报告](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r20/REVIEW.md)

冻结2份源码+7份证据全部匹配；r20 SDK680文件逐项匹配。普通宿主业务链、有权限多窗口发现和3项原摘要单测保留。当前安装client `a0297a6f…` 的独立解析器探针3个正控通过、3个边界反例失败：仅声明GET_WINDOW_TARGETS仍推荐独立授权的GET_WINDOW_CONTEXT；明确WINDOW_PROJECTION NONE仍声称已有live投影；部分ACTION表推导为确定无能力。[反例与原输入](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r20/summary-boundary-results.json)

最终包外exe `2e32795c…` 独立公开只读核查：legacy capabilities无TARGET；原驱动以 `targets or rc2 == 0` 将targetless成功算作targeted通过。随包已记载的GET_GENERATED_UI_TARGETS实际可返回两个region token，显式show --target均可读，但当次结构为空/version0，不能称已显示完整生成内容。应接通既有目录协议，修正概览和验证，而非再造provider。[目录及读取原件](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r20/ext-discovery-checks.json)

授权明细并非缺失：包外get有AUTH_SCOPES/6行AUTH_SCOPE；原宿主摘要authorized_actions=19/resource行5607、多窗为17/0。短概览省略与服务端未发布不能混淆。实际库代次为2；冻结测试hash为18ba74b7，而非submission.identity中的旧f1495f6e。报告编号和重复ACTIVE由指导校准，不另起文档返工轮。SDK完整性不等于其中W守卫等全部随树改动已验；其归属和未验边界继续保留。

<a id="public-discovery-r20-rework"></a>
## 27. 完整续修包：可信公开导航与真实target发现

### 27.1 唯一目标、已保留成果和认领

继续§1目标：模型仅凭已授权连接、随包客户端与公共帮助，取得可信的窗口/区域/owner/草稿/动作事实并完成操作；截图最后核对一致性。**本包只把§24公开导航做正确、做通，不另起框架架构或平台工程。** 开工读AGENTS、ACTIVE E、§26反例和本节，按当前cjgui-app-dev识别依赖、查询统一库，以实际线程身份续领同一69f381cf；保留失败累计1，实际写集以公共client/相关测试与帮助为主。P1/P2/r17、动效/布局/生命周期和已绿业务链不重做。

### 27.2 按真实事实分别判断读取路径

1. **分别判断每个操作。** GET_WINDOW_TARGETS与GET_WINDOW_CONTEXT的授权在transport中独立检查。不能从可枚举推导可读详情；正例仍保留合法枚举及读取。仅可读详情却无目录时，只有公开事实已有合法target才给具体读取路径，否则说明缺少身份。不得从窗口标题、数组序号或日志拼token，不增加授权绕过。
2. **投影存在与能力存在分开。** 消费已计算的window_projection_present和WINDOW_PROJECTION等实际事实；NONE/无投影时如实表达。当前响应已含投影才指向window段/get；根响应只公布目标目录时指向有权限的target读取，不虚称内容已经在本摘要。
3. **先核完整性，再作否定。** 缺少ACTION行、明确截断、声明数量与取得数量不一致等，按协议区分未知/有限/非法；明确存在的动作可保持已知，不能靠其它ACTION存在就判未见动作不可用。合法有限返回标未知，非法帧具名拒绝，两者都不能伪造确定结论。原未声明反例可补齐它实际具备的完整动作表事实；不能删除反例或只改期望值保留错误逻辑。

优先复用原AUTH_SCOPE/ACTION/投影和公开契约，不新加一套权限数据库或反复试写探能力。错误原因、退出码、next_reads与target_identity保持一致；复用get取得明细，不把摘要有意省略误报为服务端没有。若确需公共小扩展仍须兼容旧响应，未知不强行变false；不为普通客户端修复扩写native。

### 27.3 接通已有生成target目录，修掉空目标也通过的验收

公共协议GET_GENERATED_UI_TARGETS已经能在本线包外应用返回真实window/region/binding token，见§26；复用它给公共Python client/CLI和概览提供可直接调用的发现入口（例如generated-targets），公开帮助注明与window-targets、业务owner的区别。既有typed编辑器已经支持--target，沿此接入；legacy单区域读取按原契约保留，targeted-only连接不要被导向默认首项。不要求安装skill、MCP、驻留agent或新的运行时依赖。

纠正chain_r20.py的兜底条件：**targetless结构成功不得代替“发现一个真实target并显式读取它”。** 在现有最终包外消费者取得非空目录，保存公开返回token及随后带该token的真实请求/响应；再核一个未知/退役token具名拒绝，不能悄悄回到legacy或另一区域。目标当前为空结构可以如实记录，但不能把空结构当作已验可见控件内容。现有协议/消费者足够，不新造业务应用或provider状态机。

### 27.4 按影响范围验证、交付与反馈

- 保留上述精确解析器反例和3个正控，补最少的独立权限/投影NONE/完整性/旧响应测试；期望从协议与原始输入计算，不复刻实现。ERROR具名信息与原单窗错误指路修复继续成立。
- 复用r20普通宿主公开编辑/Apply/Cancel及多窗口正例，只重跑受新条件影响的导航短链。包外补真实目录→显式target读→错误target拒绝；所有身份从公开发现取得。先公共事实，最后在可见输出实际变化时核画面。无需重拍完整尺寸矩阵、创建新GUI验收工程或启动陌生模型/顾问。
- 最终公共client入同源锁包，核client安装身份和锁增量。仅Python/测试/帮助改动时可复用已验exe，无需重编仓颉；准确注明复用二进制及其编译输入。锁中可编译源真有变化时才补必要构建/受影响消费，不把旧exe冒充新输入，也不冒称并行W/H改动已验。不要修改冻结SDK当作权威源码。
- 生产源码、入包、消费者验证分别追加同一反馈；用最终代次/测试hash/提交ID校准记录。本页新结果节、交付报告唯一新编号、ACTIVE E单段（原则≤600字）定稿后attempt→submit pending_review，执行者不自批。相关新问题可证实后修复并记录；重大归属/低收益反复失败按AGENTS升级，独立部分继续。
- 按AGENTS的[验证投入](../../AGENTS.md#verification-value)与[容量规则](../../AGENTS.md#artifact-space-budget)复用输出、同target串行；默认新增保留≤10GiB、峰后余量≥20GiB，正常关闭自有实例并按准确归属清理端点。无新失败不重开VO/IME/动效/性能或全平台矩阵。保留必要RED/GREEN；未授权不stage/commit/push、发布、改skill、接管H/W或调用外部顾问。

持续完成这一整包后集中报告：公开指路实际消除了哪些误判/绕路、真实target链结果、最终身份、反馈和剩余边界、空间账。无需逐补丁请示。

<a id="public-discovery-r21-delivery"></a>
## 28. r21 交付结果：独立权限判断、真实生成 target 目录与验收修正（2026-11-15，执行者自验，独立结论见§29）

按 §26–§27 续领 `69f381cf…`（actor `zcode:prototype-public-r21`，token `1eeac6a3…`，gen3，失败累计 1 保留）。复核三反例（r20 安装客户端 a0297a6f… 上枚举仍推荐详情读、NONE 仍称已有投影、部分 ACTION 表被判确定无能力）为 RED 原件；`fresh-load-summary.json` 同源正常启动对照按 §20 保留。

**source_fix。** `client.py`（`5a540600…`）：
- **独立权限判断**：GET_WINDOW_TARGETS 与 GET_WINDOW_CONTEXT 各自按 ACTION 行独立三态（声明→具体入口/未知→验证入口/完整表未声明→确定不可用），可枚举不再推导可读详情；仅可读详情却无目录时，只有响应已有合法 target 身份才给具体路径，否则说明缺少身份。
- **完整性先于否定**：TRUNCATED、ACTIONS 计数与实际行数不符、无 ACTION 行 → 未见动作标 unknown 并给验证入口；完整表才可作确定未声明。
- **投影诚实**：投影句子只补充在不可用/未知指引上——有 WINDOW_* 行指本摘要；WINDOW_PROJECTION NONE 如实表达“无 live 场景可读”；已声明读取独立成立（v2 workspace NONE 下 window-context 仍可读即为对照）。
- **接通既有生成 target 目录**：client/CLI 新增 `generated-targets`（GET_GENERATED_UI_TARGETS，授权随 GET_GENERATED_UI）与结构化解析（TARGET 行 token/window/region/binding/version）；概览在声明时把 `generated-targets` 写入 next_reads，`generated_ui_targets` 提示注明三类 token 区别、显式 --target 读取与 legacy-only 的具名 `targeted_generated_ui_unavailable` 降级。公共协议复用，未再造 provider，无新运行时依赖。

**RED→GREEN。** 8 项新单测（复核三反例 + 计数不符/截断/NONE/generated-targets 出现与缺席/解析与具名拒绝）+ 3 项旧断言按每操作语义校准；类内 34 全过，客户端全量套件 OK。

**consumer_verification（19/19，r21 安装客户端 `5a540600…` 驱动）。** ①普通宿主 project 连接：概览无窗口指路、limited_return 具名两个动作均未声明、window-targets 仍具名拒绝；按概览指路完成 collection-index→屏外 asset-0108 选择→编辑→Apply→读回（截图一致）；陈旧拒绝后重读继续。②同一宿主 v2 workspace 连接：两操作均声明均推荐，window-targets 返回 4 live target，window-context 读回（NONE 投影状态下声明读取独立成立）。③仓库外消费者（对 r21 重建 `9882180a…`）：generated-targets 返回 2 个真实 region/binding token，显式 `show --target` 读回成功（当次空结构 v0 如实记录），retired token 具名 `unknown_target` 拒绝；**chain 兜底 `targets or rc2 == 0` 已修正**——targetless 成功不再替代“发现非空目录并显式读取”。AX 仅截图；驱动消费发现结果。

**sdk_inclusion=included。** 公共 client 变化 → `sdk-public-r21-locked` files=680、closure=653、content `990e49a8…`（lock sha `47c08afc…`）；安装 client=生产 `5a540600…`。锁增量 r20→r21：client.py（本轮）+ GENERATED_EDITING.md、composable_ui_window.cj、runtime_renderer_session.cj（并行树状态，归属其它线，本轮未验证其行为）——因此对 r21 重建消费者（compile+run 覆盖该状态）；宿主 exe `8a46e853…` 无仓颉源码改动，按 §27.4 复用并注明编译输入为 r18 树状态。

**反馈与空间。** attempt `9c709999…`（passed）后 submit pending_review（submission `607f58593ccd459fb967540926a59178`），失败累计 1 保留；提交身份按最终代次 gen3/测试 hash `7fd44ce8…` 校准（r20 记录的 f1495f6e 为提交前旧哈希，复核指认的 18ba74b7 为冻结件，二者均不再代表当前测试文件）。空间：新增 r21 SDK 25MiB×2 + 证据 ≈2MiB + ext 重建 target 121MiB（r20 旧 target `target.r20-retire` 121MiB 保留至复核通过后退役）；清理本轮自有描述符/socket 目录 5 个；宿主余 184GiB。未 stage/commit/push/发布。

<a id="public-discovery-r21-independent-review"></a>
## 29. r21 独立复核：目录接通保留，两类导航矛盾续修

同一 issue `69f381cfce8e4550b5aa41ed3180f8de` 已退回 rework，review `ae6f734709cf40db9340d32fb6bb2157`，generation 3，实修失败累计 2 保留。[独立报告](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r21/REVIEW.md)

冻结 3 份源码与 6 份证据均匹配；r21 锁包 680 文件逐项匹配，安装 client `5a540600…`，包外 exe `9882180a…` 与运行原件一致。提交者 34 项测试独立重跑全过；新探针 5 正控通过、3 反例失败。真实生成目录的两个 token、显式读取与 unknown_target 拒绝，以及普通宿主业务链/有权限多窗正例保留；其 19 项来自已核原件，本次未重跑 UI。

剩余两类问题：①只声明 GET_WINDOW_CONTEXT 时仍固定指向 `window-context <target from window-targets>`，即使 GET_WINDOW_TARGETS 已明确不可用；缺 WINDOW_TARGET 时不说明缺身份，有该身份时也不用它。②NONE 已在 window_context 表达正确，但 limited_return 的另一段仍无条件声称窗口内容由 WINDOW_* 行提供，同摘要自相矛盾。三份完整输入/输出和独立判据见[复算结果](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r21/navigation-results.json)。这是原 §27.2 范围，不增加新功能。

文档由指导同步校准：r21 报告重复编号改为 §44.45，独立结论为 §44.46；ACTIVE r21 长段误附在历史导航后，合并回唯一 E 段。授权明细“未发布”表述不可复用：原摘要动作/资源行计数为宿主 19/5607、workspace 17/0、包外 6/6；完整明细应按 get 读取，不能把摘要省略当服务端没有。无需独立文档返工轮。

<a id="public-discovery-r21-rework"></a>
## 30. 完整续修包：使公开读取指路在权限、身份与投影间一致

### 30.1 单一目标、责任与保留成果

继续 §1 的原目标：模型仅凭已授权公开连接和随包客户端读懂并操作；截图最后核对一致性，运行不依赖 skill。本包收口 §29 的两类导航问题，不新建框架机制、平台工程或新应用。读 AGENTS、ACTIVE E、当前 cjgui-app-dev、§29 和本节后，以实际线程 actor 续领同一 69f381cf，保留失败累计 2。两次失败后先用下述事实表复盘组合分支，禁止继续仅补一个文案字段。写集以 client、相关测试/帮助和已有驱动为限；P1/P2/r17、target 目录、正常业务链和既有动效/布局/生命周期成果保留。

### 30.2 先判断身份来源，再给能执行的详情读取

沿用每操作独立三态，不回退为“可枚举就可读”。详情权限、当前已返回的 WINDOW_TARGET、目录是否可用是三个独立事实：

- 已声明详情读且当前响应有合法 WINDOW_TARGET：使用该公开身份或明确指向该字段，不要求先枚举；窗口 session、scene version、owner ID 和 region/binding token 不能替代 window target。
- 已声明详情读、没有身份但目录可用：指向 window-targets 取得真实 token，再带 token 读详情。
- 已声明详情读、没有身份且目录不可用：如实说“详情能力存在，但本响应缺可用目标身份”。不能把未授权目录写成必经路径；不能猜 token、偷用日志/源码或扩大授权。目录支持未知时仍标未知，验证入口与可执行下一步分开。
- 未声明详情读时保留原拒绝语义；当前响应若确有投影，仍可按公开 get/window 段读取已有事实。原双权限、仅枚举、有限响应和旧响应行为不回归。

复用已有 ACTION/完整性/WINDOW_TARGET/WINDOW_PROJECTION 事实即可，不新增 transport/provider/native API。

### 30.3 所有摘要字段消费同一投影判断

把“当前响应是否实际提供投影”作为一处共同判断，供 target_identity、next_reads、limited_return 和有关摘要状态使用。NONE/无投影时不能在任何段落声称窗口内容已经提供；有投影时才引导到已返回的 WINDOW_* 内容。已获详情权限与当前根响应 NONE 可同时成立，不应相互否定。不要把修复做成删除一段正确提醒，或只让测试检查到的字段变绿。

### 30.4 最小但完整的受影响验证

先保留 §29 三份反例，在当前 r21 安装客户端复算 RED；修后核同一输入。用一个小表覆盖枚举/详情权限四种组合及目标有/无，另核 NONE/实际投影、既有部分动作表正控。检查全部对外指路字段是否彼此一致，不以一个提示子串代替完整语义。已返回 target 必须被使用，缺身份必须被准确说明；测试期望来自公开契约，不从被测函数复制答案。

复用 r21 已核的 19 项业务/生成目录原件和已验 exe，不重跑完整功能链。最终安装客户端补一条正常 context-summary 导航短链，必要时沿其指路读目标；生成目录未改时复用其真实 token/显式读/拒绝证据。界面内容无变化不强制重拍截图；若可见输出变化，再做受影响画面核对。没有新失败不重跑 VO、IME、动效、性能、全平台或仓颉全套测试。

### 30.5 同源交付、反馈与收尾

最终 client 入锁定 SDK 并核安装哈希。仅 Python/测试/帮助改动时复用二进制并标明原编译输入；不要为追逐并行树最新状态被动扩包重编。若实际编译闭包改变，再补必要构建和受影响验证，不能把其它线改动的哈希一致写成其功能已验；H/W/L 边界不接管。

定稿同一任务新结果节、报告唯一新编号及 ACTIVE E 单段（原则 ≤600 字），核准确位置与本地链接。反馈按源码修复/入包/消费验证分别记录，同一 issue attempt→submit pending_review，执行者不自批；提交后冻结写集。重大风险、写集冲突或无新依据的反复失败按 AGENTS 升级，其余独立工作继续。

遵守 AGENTS 的[验证投入](../../AGENTS.md#verification-value)与[容量规则](../../AGENTS.md#artifact-space-budget)：复用现有工作目录、同 target 串行，默认新增保留 ≤10GiB、峰后可用 ≥20GiB；只清理准确归属且证据已保全的自有实例/端点/旧产物。未授权不 stage/commit/push、发布、改 skill 或调用外部顾问。一次完成这个包，集中报告实际消除的绕路、反例与正常消费、最终身份、反馈、剩余边界和空间账，无需逐补丁请示。

<a id="public-discovery-r22-delivery"></a>
## 31. r22 交付结果：身份来源先于命令、投影判断全段一致（2026-11-15，执行者自验，独立结论见§32）

按 §29–§30 续领 `69f381cf…`（actor `zcode:prototype-public-r22`，token `7384c1bd…`，gen4，失败累计 2 保留），写集不变。

**①身份来源先于命令。** GET_WINDOW_CONTEXT 已声明时按三事实排序：响应有合法 WINDOW_TARGET → 直接给 `window-context <该公开身份>`（不要求先枚举）；无身份但 GET_WINDOW_TARGETS 可用 → 先枚举取真实 token 再读；无身份且枚举未声明 → 如实说明「详情能力存在，但本响应缺可用目标身份」，不把未授权目录写成必经路径；session/scene version/owner id/region token 不替代 window target。未声明详情读时保留原拒绝语义，响应确有投影仍指向 get/window 段——原双权限、仅枚举、有限响应、旧响应行为均不回归（既有断言保留并通过）。

**②共用投影判断。** `projection_published`（有投影行且非 NONE）作为一处共同事实：『窗口内容由 WINDOW_* 行服务』的 limited_return 声明仅在投影确实发布时追加；NONE/无行改具名如实表述（「本响应不含窗口投影内容」），与已声明详情能力互不否定（v2 workspace 在 NONE 下 window-context 实测可读即为对照）。

**RED→GREEN 与验证（19/19）。** RED：chain 以 r21 安装客户端 `5a540600…` 复跑，两个导航断言失败（[chain-r22-red.log](../../work/prototype-public-observation-20261114/r20/chain-r22-red.log)；复核 navigation-results.json 同型）。单测 5 项新增（context+WINDOW_TARGET 用身份/无身份有目录先枚举/无身份无目录说明缺口/NONE 不声称 WINDOW_* 服务/published 正控）修前 4 FAILED、修后全过；全量套件 OK。GREEN：r22 安装客户端 `9e1d8fa9…` 复跑同输入 **19/19**——project 概览两操作未声明+投影指路一致、v2 workspace 枚举→window-context 实测可用、ext generated-targets 目录→显式 token 读→退役 token 拒绝；[截图](../../work/prototype-public-observation-20261114/r20/green-r22/host-project-final.png)核对一致。期望全部从公开协议计算。

**身份与口径。** `client.py=9e1d8fa9…`、`test_collection_index_client.py=7403b856…`；`sdk-public-r22-locked` files=680、content `9bb406df…`、closure 653（lock sha `af399a8a…`），**锁增量 r21→r22 恰为 client.py 一项**，安装 client=生产。纯 Python 改动：宿主 exe `8a46e853…`、仓库外消费者 `9882180a…` 复用已验二进制（分别复用r19宿主交付与r21包外构建，不混称同一编译输入）。『authorized_actions 明细未发布』表述已按 §29 校正：摘要行计数省略≠服务端未发布（host 19/5607、workspace 17/0、ext 6/6，完整明细走 get）。P1/P2/r17、生成目录、业务链成果保留；动效/VO/IME/全平台不重跑。

**反馈与空间。** attempt `7a1d3637…`（passed，失败累计 2 保留）后 submit pending_review（submission `94e7dc628c78439cab617e88bb0b3dc3`），不自批。空间：新增 r22 SDK 25MiB×2 + 证据 ≈1.5MiB；清理本轮自有端点目录 2 个；宿主余 184GiB。未 stage/commit/push/发布。

<a id="public-discovery-r22-independent-review"></a>
## 32. r22 独立复核与第三次失败指导（2026-11-16）

同一69f381cf / submission 94e7dc628c78439cab617e88bb0b3dc3经review `1f32d093afd542c592cbf7b43ef5dc73`退回并进入needs_guidance，失败累计3。指导已依据下述确定根因执行guide resume（event `0d2674fcef954acdab94a3d73250e7b7`），库返回unclaimed，可由实际执行者重新认领；旧token不可继续。失败3及前两次历史保留，不是重置计数或放宽验收。[独立复核与方案](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r22/REVIEW.md)

冻结3份源码+5份证据全部匹配，SDK680文件匹配，r21→r22锁增量仅client.py。原独立8项复算8/8、提交者类内39/39，真实19项链按核过原件保留，本次未重跑GUI。身份仍为client 9e1d8fa9、SDK content 9bb406df、宿主8a46e853、包外9882180a；宿主来自r19交付，包外在r21重建，不能统称两个exe的编译输入均为r21。

原§30要求的组合检查10项有2项失败：①详情已声明但无target/无目录，主提示说缺身份，limited_return却因两条read均None说“两项均未声明”；②详情已声明、目录unknown时，带unknown标签的验证字符串因非空被当成确定目录入口，详情计划失去条件。[10格输入/输出](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r22/matrix-results.json)。反例为公开解析边界，不冒称实际宿主当前有该权限组合。

责任明确在client的 `window_targets_read is not None` 和 `not window_targets_read and not window_context_read`：展示结果被反过来当作权限事实。指导已经给出下面的状态表，不再要求执行者猜根因，也不启动外部咨询。正确的身份优先路径、NONE主提示、生成目录和正常业务成果全部保留。

<a id="public-discovery-r22-guided-rework"></a>
## 33. 完整实施包：权限事实与可执行路径分离

### 33.1 原目标与当前授权

继续§1：仅凭应用公开入口读懂、操作并读回，截图只核对一致性；skill是开发脚手架，不是运行依赖。本包只修§32两处客户端导航混淆，不新增框架/native/transport/provider能力。开工读AGENTS、ACTIVE E、当前cjgui-app-dev、§32–33，查询统一库，以实际线程actor重新认领69f381cf，保留失败累计3和guide记录，不复用旧token。写集仍限client、直接相关测试/公开帮助和既有驱动。生成目录、P1/P2/r17及动效/布局/生命周期、H/W/L边界不动。

### 33.2 按下面的事实表实施，禁止从字符串反推权限

先在客户端私有逻辑为每操作计算明确状态：ACTION明确出现=available；已证完整动作表且缺席=unavailable；其余=unknown。复用现有动作表完整性规则。`read_guidance`可最小改为返回状态+文案/命令，或用一个私有状态函数；不必新增公共协议/枚举/状态库。

再独立计算详情读取路径：

| 详情状态 | 已有公开WINDOW_TARGET | 枚举状态 | 路径与输出 |
| --- | --- | --- | --- |
| available | 有 | 任意 | 使用该target直接读，不先枚举 |
| available | 无 | available | 先读目录，拿到真实token后读详情 |
| available | 无 | unknown | 只给标明unknown的目录验证入口；无身份前不列确定可执行的详情命令 |
| available | 无 | unavailable | 说明“详情能力存在但缺身份”，不宣称详情未授权 |
| unavailable | 任意 | 任意 | 如实未声明详情；已有投影仍可从当前响应读 |
| unknown | 有/无 | 任意 | 保持权限unknown；验证也须具备公开目标身份，缺失时先说明/发现身份 |

最小责任修正：`elif window_targets_read is not None`改为按**枚举状态**分available/unknown/unavailable；“两项均未声明”的分支只在**两个权限状态均unavailable**时出现。不能再用 `bool(hint)`、`not next_read` 或命令字符串非空推导授权。

`target_identity`、`next_reads`、`limited_return`从同一权限事实和路径结果生成。投影存在性仍由独立的projection_published决定，只说明本响应已有何种内容，不代替权限或目标身份。不要仅替换两个测试会命中的句子；同一事实在全部输出字段中须一致。现有known/unknown、具名拒绝、legacy与targeted-only行为保持，不能扩大授权来让导航成功。

### 33.3 有限验证与同源交付

直接复用[10格独立探针](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r22/probe_navigation_matrix.py)的输入与判据：4种权限组合×目标有/无，加2个目录unknown分支。先核r22安装client的2个RED，再用修后同输入核全部字段；补必要的生产单测，不复制被测逻辑当预期。原8项独立正控与39项相关测试保留/按影响重跑，一次汇合验证即可。

正常消费只补最终安装客户端的一条受影响概览→公开读取短链；不要重跑完整19项业务链、创建新的应用或专门引入权限模拟服务器。组合边界以明确标注的解析器反例证明，实际消费者的普通公开行为用现有实例/驱动证明，两者不混称。界面无变化不重拍全套截图，VO/IME/动效/性能/全平台矩阵沿旧身份保留。

最终client按既有source-lock流程进入新锁包，核客户端身份与锁增量。纯Python变化复用宿主8a46e853和包外9882180a，并分别标明其既有构建来源；不要追逐并行树最新状态被动扩包重编。实际编译闭包确有变化才补相应验证，不能把别人变化的文件包含称成已验功能；不原位改冻结SDK充当权威源码。

### 33.4 反馈、文档与空间

同一issue记录源码修复/SDK包含/正常消费及未验边界，定稿本页结果、交付报告唯一编号、ACTIVE E单段（原则≤600字）后attempt→submit pending_review，由独立线程复核。编辑ACTIVE时按E标题后的段落定位，核只有一段当前E摘要，不能追加到文件末尾的历史导航行。无需再单独回传一轮同义收口。

若出现无新依据的再次失败，按AGENTS集中升级，不能继续猜改；有明确新证据的普通局部问题依规则处理。此方案已由指导裁决，可直接执行，不需再次申请授权或自动咨询外部模型。

遵守[验证投入](../../AGENTS.md#verification-value)与[容量规则](../../AGENTS.md#artifact-space-budget)：同target串行、复用工作目录和适用旧绿线，默认新增保留≤10GiB、峰后余量≥20GiB；只清理归属明确且证据已保全的自有产物/实例/端点。未授权不stage/commit/push、发布、改skill或接管H/W/L。完成整包后集中报告实际消除的误导、反例与正常消费、最终身份、反馈、剩余边界和空间账。

<a id="public-discovery-r23-delivery"></a>
## 34. r23 交付：权限事实与可执行路径分离（2026-11-16，提交时记录；独立结论见§35）

§32退回（review `1f32d093…`，失败累计3）后按§33实施包续修：以实际线程actor重新认领同一 `69f381cf…`（gen5，actor `qoder:prototype-public-r23`，claim event `52b8efb4…`，token `b4f6bac5…`），失败累计3与guide记录（`0d2674fc…`）保留，旧token未复用。写集仍限client、直接相关测试与既有驱动；本轮新增只读短链驱动 `chain_r23_short.py`，`chain_r20.py` 未改（`b6f3cad1…`）。

**source_fix。** `client.py`（`c2a4ca83…`，修前r22 `9e1d8fa9…`）：
- 每操作私有 `operation_state` 三态：ACTION出现=available；已证完整动作表缺席=unavailable；其余=unknown（复用既有完整性规则）。`read_guidance` 返回状态+文案/命令，不再用 `bool(hint)`、`read is not None`、`not next_read` 或命令字符串非空反推授权。
- 详情读取路径按§33.2事实表独立计算：available+有公开WINDOW_TARGET直接读不先枚举；available+无身份+枚举available先枚举取真实token；available+无身份+枚举unknown只给标明unknown的目录验证入口、无身份前不列确定详情命令；available+无身份+枚举unavailable如实「详情能力存在但缺身份」，不称详情未授权；unavailable如实未声明且已有投影仍可读；unknown保持unknown，验证须带公开目标身份，缺失时说明/发现身份。「两项均未声明」仅在两状态均unavailable时出现。
- `target_identity`/`next_reads`/`limited_return` 从同一权限事实与路径结果渲染；`projection_published` 独立决定投影内容表述。生成目录、具名拒绝、legacy与targeted-only行为保留。
- 新增5项生产单测（期望取自公开契约，不复制被测逻辑）：缺身份不称未授权、双unavailable正控、unknown枚举不成确定计划、unknown详情验证用已返回公开身份、无身份时说明发现路径；类内共44项。

**RED→GREEN（一次汇合）。** RED在r22安装client `9e1d8fa9…` 上复算：[10格矩阵](../../work/prototype-public-observation-20261114/r23/red-r23/red-matrix-r22.log)8/10，两个反例为 `enum-0-detail-1-target-0`（缺身份被limited_return误称两项均未声明）与其partial分支（unknown验证入口被当成确定枚举→详情计划）；[新单测](../../work/prototype-public-observation-20261114/r23/red-unit-r22.log)4/5 FAILED（正控本过）。GREEN在r23 client：[10格10/10](../../work/prototype-public-observation-20261114/r23/green-r23/matrix/matrix-results.json)、[原8项独立探针8/8](../../work/prototype-public-observation-20261114/r23/green-r23/probe8/navigation-results.json)、[类内44/44](../../work/prototype-public-observation-20261114/r23/class-tests-r23.log)、[全量Ran 398 OK(skipped=2)](../../work/prototype-public-observation-20261114/r23/client-full-suite-r23.log)。组合反例为明确标注的公开解析边界，不冒称实际宿主当前存在该权限组合。

**consumer_verification。** 按§33.3只补一条受影响概览→公开读取只读短链（[chain_r23_short.py](../../work/prototype-public-observation-20261114/r23/chain_r23_short.py)，r23安装client+复用宿主 `8a46e853…`+assets fixture私有副本）：[8/8](../../work/prototype-public-observation-20261114/r23/green-r23/short-chain/summary.json)——两未声明操作的摘要各字段一致、published投影有真实内容且与get读回节点数一致、按概览指路完成catalog读取、window-targets具名 `unauthorized_action` 与摘要一致、公开关闭exit 0。完整19项业务链保留r22原件（`green-r22/summary.json`）不重跑；界面无变化不重拍截图；VO/IME/动效/性能/全平台沿旧身份。

**sdk_inclusion=included。** `sdk-public-r23-locked` files=680、closure=653、content `b82520ab…`（lock sha `28e0368a…`）；安装client=生产=`c2a4ca83…`。**锁增量r22→r23=client.py + `templates/macos_application/mixed_form/src/preset_cards.cj`**：后者为并行线模板变化，不是两个复用exe的编译输入，如实记为包含未验，不追逐重编。纯Python改动：宿主 `8a46e853…`（r19交付构建）与包外 `9882180a…`（r21重建）复用，来源分别注明，不混称同版编译输入。

**反馈与空间。** attempt `73921c3b22d44e2e980e35416d62906e`（passed，失败累计3保留）后submit pending_review，不自批，由独立线程复核。本轮新增≈53.5MiB（SDK 26MiB×2+证据≈1MiB），宿主余185GiB；短链实例公开关闭、端点已清理。未stage/commit/push/发布。可复算收据[final-identity-r23.json](../../work/prototype-public-observation-20261114/r23/final-identity-r23.json)、[space-account-r23.json](../../work/prototype-public-observation-20261114/r23/space-account-r23.json)。剩余边界：并行线preset_cards.cj包含未验；10格为解析器边界非实宿主权限场景；r15历史边界沿旧记录。

<a id="public-discovery-r23-independent-review"></a>
## 35. r23 独立批准与接续判断（2026-11-16）

`69f381cfce8e4550b5aa41ed3180f8de` 的 submission `151d7a9e993f4d2b865450ff898f9973` 已由独立 review `129c206ec6f044db98b27b53a146a19a` 批准，库返回 **completed**，失败累计3保留。[完整复核](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r23/REVIEW.md)及[原子状态返回](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-discovery-r23/review-result.json)。不要求执行者再交一轮同义文档确认。

独立核冻结源码/证据23/23、SDK680/680；用安装client重跑组合表10/10、原探针8/8，相关生产测试44/44。正常8项公开读取链和关闭核原件，19项业务链沿r22复用。本次未启动GUI、未重编、未修改生产代码。权限三态、目标身份路径、投影内容现已分开，满足§33承诺。

r23 client `c2a4ca83…`、SDK content `b82520ab…`/closure653；并行 `preset_cards.cj` 仅包含未验。宿主 `8a46e853…` 来自r19，包外 `9882180a…` 来自r21，不混称r23同源重编。批准限本导航修复，不等于框架成熟首版、陌生模型盲测或其它平台通过。

下一步的收益在**完整工作接续**：已有目录、显式target、共同表单动作、保存及退役机制，应由执行模型实际从公开入口发现并组合使用，核对草稿/持久化和跨窗口关系。继续增加摘要措辞测试不能替代这条能力证据。按[设计导航](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)和[共同操作验收](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#最小共同操作阶段)，下节复用现有应用，补被正常使用暴露的接线/事实缺口，不建设新控件包或新协议体系。

<a id="public-work-session-next"></a>
## 36. 下一包完整实施说明：公开入口驱动跨窗口工作接续

### 36.1 唯一目标与授权

继续§1，以一条普通跨窗口工作流程完成：**模型只凭已授权公开连接和随包帮助，读懂窗口/区域/owner关系与草稿、保存状态，选对目标完成修改；窗口输入能接续，过时目标能拒绝并重新发现；最终公开事实与画面相符。** skill服务开发与反馈，不是应用或外部模型运行依赖。当前执行模型亲自依据每次公开返回选择下一步，不用一份预先知道答案的回归脚本替代这一过程；这是知情执行模型的公开消费，不能命名为陌生模型盲测。

本节下发后，授权执行者自主完成同一目标内的归因、必要修复、验证、反馈及同源交付。允许修共同公开事实/绑定/路由/客户端和正常宿主接线；必要的兼容性公共字段扩展须有真实缺口与消费者证明。不要先定新协议、统一大快照或另建AI状态库。不得为让流程通过扩大权限、把只读改可写、把读取变成选择动作。

开工读AGENTS、ACTIVE E、当前cjgui-app-dev和§35–36；查询实际依赖、反馈状态与写集，再开始。69f381cf已完成，原10格/44项仅在改动影响时复用或定向回归，不再续领重做。指导本次核到W的 `89c4521f…` 已completed，`66650b90…` 为rework且当前无owner；这些属于其它线，**无owner不等于可自行接管**。依赖其修复时核责任与实际状态，保护现有冻结提交，继续独立部分。

### 36.2 复用入口和本包边界

- 主场景复用[notes-windows-v2](../../work/prototype-host-workspace-20261110/notes-windows-v2/prototype.json)：笔记库、A编辑、A只读预览、B编辑。制作一份本轮私有项目数据副本；不改用户项目，不另建专用多窗口宿主，也不退回仅一窗来冒充跨窗结果。
- 复用[声明驱动多窗口入口](../../runtime/cjgui/examples/prototype_host_app/src/prototype_workspace_multiwindow.cj)、[目标provider](../../runtime/cjgui/examples/prototype_host_app/src/prototype_workspace_targets.cj)、[共同表单动作](../../runtime/cjgui/examples/prototype_host_app/src/prototype_workspace_form_actions.cj)、既有session/UI文档与保存实现。它们已经存在；本包检验公开发现和组合消费是否完整，不从零重写。
- 基线client/锁包按§34–35；正常宿主和包外消费者分别核其编译身份。源码核查发现：多窗口已有按region+owner定向的表单动作和公开保存动作；一些target读取路径存在activation回调。**这是纯读副作用的核查线索，不是已证bug**；用实际公开前后读回区分改变路由上下文与改变用户活动窗口、选择、业务/文档版本，不能见函数名就直接删回调。
- 旧r17集合、P1/P2、r13共同草稿、多窗口生成/结算/保存/退役、布局/动效/生命周期按原身份保留。本包补的是模型公开工作接续，不重跑旧全矩阵；r15/IME/完整VO/性能及W/H/L未验边界不自动纳入。

### 36.3 一条连续的正常消费链

先消费，出现具体卡点才开发。验收记录中把公开消费与查源码归因分开；不能从fixture文件、应用源码、旧脚本硬编码答案、AX树或截图补出“模型读懂”的内容。准备夹具可按声明建项，模型决策阶段的身份、字段、动作、参数和版本必须来自实际公开返回。

1. **发现并说明当前工作。** 从descriptor/连接说明起步，使用公开概览、目录、目标读取与按需明细，写一段简短理解：有哪些live窗口和区域，谁可编辑、谁只读，哪些视图共享owner、哪个对象独立；当前draft/applied、可用动作及必要版本；业务草稿、会话未保存、UI文档未保存分别是什么。事实不存在时明确unknown/未发布并留具体卡点，不能从默认值猜“已保存”。不强求一次调用装下所有信息。
2. **界面输入与公开操作接续。** 用电脑操作工具在A普通输入控件键入本轮标记而不Apply；随后仅通过CJGUI公开入口定位并读回该草稿。穿插读取B和预览的target，确认这些读取不改变选择/草稿/版本，不以后台窗口前台化为读取前提。公开动作对A执行Apply，再由窗口输入第二个标记、公开Cancel；核共享视图按其既有draft/applied呈现策略同步，B独立，预览写入仍具名拒绝且owner不变。动作的region token与业务owner身份从读回获取，不能依赖“最近读了哪个窗口”暗选目标。
3. **结构与业务保存分清。** 在A保留一份未应用草稿时，从已发布能力选择一个小型局部结构修改（说明文字或已有控件顺序），经既有候选票据结算，读回accepted结构与绑定；不丢草稿、不写错owner。公开查业务草稿和UI文档脏状态，再按已公布动作保存界面、保存会话，说明各自实际范围。保存界面不得隐式Apply/Cancel业务草稿；会话保存是否包含草稿按既有契约核，不发明“只保存applied”的新产品规则。服务端未公开保存范围/脏状态而造成无法判断时，补同一权威来源的表达，不能读取私有session文件当运行时公开入口。
4. **失效后恢复工作。** 用正常窗口关闭/已公开重开入口对A完成一次关闭重开，按既有脏保护处理；旧target明确拒绝且其它目标不变。模型沿公开发现取得新身份，读回保存后的结构、业务状态和A/预览/B关系，继续一次合法编辑并Cancel。补一次因窗口侧真实改动而变旧的业务请求拒绝→公开重读→合法继续即可；已有跨进程/票据完整反例复用，不再铺全套排列矩阵。
5. **最后核对画面。** 公开理解和操作结果先写下，再查看受影响窗口：名称/值、选中对象、草稿/错误/只读反馈与accepted结构一致，操作可达、文字完整、窗口余量有合理用途。电脑操作可用AX语义定位与系统合成输入，不要求用户亲手操作；准确标注AX/HID路径，不能当真实IME或VO。只核受影响状态；没有视觉改动不重拍旧全尺寸矩阵。

关键效果是从公开入口能自然继续工作。已有语义足够就接通/改帮助；运行时缺事实就补共同责任处；宿主漏接或重复状态就修宿主。不把所有卡点都归为框架底层缺陷，也不以“以后提醒模型”代替可复用改进。只需留下本次决策所用原始请求/响应、简短理解、实际绕路和修复前后，不新增评分系统或重复台账。

### 36.4 缺陷处理与有限验证

真实缺陷先查询去重、原子认领、保留可区分RED，再做最小责任修复和受影响正常消费。完成项仅在新反例证明回归时正式reopen并保留旧通过范围；同一问题失败累计跨轮保留。冻结写集或其它线变更按现有机制协调，不覆盖、不手改反馈数据库。本包相关且已有确定方案的新发现可自行修并入库，无关场景如实记录后继续主链。

如果主链一次通过，可直接交付公开消费证明与现有入口说明，**不为本轮必须有源码改动而造功能**。反之公开表达不足但脚本靠硬编码跑通，不算本目标完成。完成最低条件是：公开关系/状态可解释、同owner人机接续、定向拒绝与恢复、保存范围和重开事实清晰、画面相符；仅完成目录读取不能报整包通过。

复用已有驱动和构建工作目录；回归脚本可在实际消费之后固定新反例，明确区别“模型操作”与“脚本复跑”。Cangjie/native变化才执行相关构建/测试；纯客户端变化核受影响解析/命令与安装客户端。只做有决策价值的检查，不为小改重复数小时全套编译、VO、动效或跨平台采样；不删断言、缩负载或重投刷绿。

### 36.5 交付、反馈与收尾

共同SDK闭包确有改动时，按既有source-lock流程导出一个最终候选并核输入/输出/安装client；用现有真正仓库外 `cjgui-ext-multiwindow` 的两region消费补**受影响短链**，不要求重新写第二个多窗口应用。仅宿主示例改动且不在导出闭包时如实sdk_inclusion=not_applicable，复用r23 SDK，不机械重导。依赖/编译输入发生变化才重编对应消费者；并行文件的“包含、编译、功能验收”分别记录，不能把未验模板打包说成已验。

交付应让下一位普通模型拿到连接入口与公共帮助即可开始；不夹带本轮固定token/内部答案，不依赖安装skill、反馈库、作者工作树或强制驻留服务。应用的正常窗口运行仍不依赖外部Python/模型进程。

定稿本任务新结果节、交付报告唯一新编号与ACTIVE E单段（原则≤600字），逐issue记录source_fix/sdk_inclusion/consumer_verification及未验边界，attempt→submit **pending_review**，不自批。最终集中报告实际消除的卡点、一次完整消费、精确身份、反馈状态与剩余项；不用再回传同义“确认完成”。

遵守AGENTS的[验证投入](../../AGENTS.md#verification-value)与[容量规则](../../AGENTS.md#artifact-space-budget)：开工查现有输出/可用空间，同一target串行；默认新增保留≤10GiB、峰后可用≥20GiB；优先复用，候选与上一可用产物按准确身份留存，关键RED/GREEN原件不丢。脚本补自有进程/端点的finally清理，退出后按实际归属回收；不动用户/他线进程或不明临时目录。报告新增/保留/实际释放量和剩余空间。未授权不stage/commit/push、发布、改skill、接管H/W/L或调用外部顾问；本文件准备完不代表开发已自动启动。

### 36.6 用户授权的持续执行与独立复核往返（2026-11-16，2026-11-17 接续更新）

本节是用户在指导线程 `01a1b890-7031-7561-96d6-63338d64e3f5` 的最新直接授权，优先于旧阶段不启用委派的默认安排。用户原话：

> 没有执行的话，你直接在左侧安排一条 6.1sol 线程来做吧。思考档位选到max，然后允许他可以调用6.1sol 和 terra以及luna，要调用几个按照需求来，思考档位也按照需求来。目标就是消化和修复哪些bug，以及持续把mac端打磨推进，他自行给你返回，你自行复核完给他下一步任务，不用等我确定。

指导已核：§36仍为待执行，没有该包交付或相关在修认领；已有Codex原型执行线程停在更早任务，不恢复其历史范围。现在由一个新建、用户可见的本地E主线程承接，主模型 **`gpt-6.1-sol` / `max`**。使用当前cangjie项目与现有工作区，不自行新建worktree或恢复暂停旧线。执行线程已创建：`01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`（host `local`），已写ACTIVE E；本节是协调授权，首包实际实施仍为§36.1–36.5。

长期目标是持续消化已确认的框架/正常消费缺陷，并打磨macOS能力、可靠性与使用质量。先完成当前完整包，再由指导依据反馈、正常应用证据及框架整体缺口指定下一包；优先处理会造成错误数据/目标、输入或保存失败、公开事实误导的缺陷，再处理实际阻碍消费的易用性与必要能力。不要只追测试数量、不断增加样例或无依据扩张新功能。

- **按需委派。** 主线程可以原生子代理调用 `gpt-6.1-sol`、`gpt-6.1-terra`、`gpt-6-luna`（当前可用Luna型号），数量和子任务思考档位按任务难度及并发额度选择，优先复用代理。明确方案可并行，根因/架构不明由主线程负责；写集互斥，同一cjpm target和前台桌面操作串行。子代理回报主线程，不另外开用户侧线程，不直接刷指导消息。该授权不扩至其它顾问服务或改变主线程指定型号。
- **明确双向消息授权。** 用户已允许执行线程主动回报、指导发送返工/下一包，无需用户人工转贴或逐轮确认。2026-11-17 用户明确要求“执行线程后续复核传回对象不要传给他了，避免陷入停摆”，唯一指导接收方改为 `01a1e807-5800-7b31-8021-b6c466972b7d`（host `local`）；执行线程仍为 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`。旧指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 已报 systemError / Bad Request，只读留作历史，不再回传。该路由变更优先于本文所有历史任务地址。
- **每个整包收口后回报一次。** 执行者定稿文档、反馈提交到pending_review并冻结写集后，主动发送简洁集中回报给指导：问题及submission ID、实修/验证/SDK范围、原件路径、失败累计、剩余边界和建议下一项。报告后停止修改该冻结写集，等指导复核；不把等待独立复核标成等待用户决定，也不擅自自批。确有重大风险或跨线写集冲突时可以提前集中升级，其余正常进展留本执行线程。
- **指导自动接续。** 指导收到回报后独立复核原件与实际源码/消费边界，批准或给出具体反例和可区分修复方案；随后将一个完整下一包写回同一任务文档并直接发送给执行线程，不等用户再次确认。指导不能把参与实现的子代理自验冒充独立批准。新阶段仍要服务同一长期目标，保留适用旧绿线。
- **打断与边界。** 用户暂停/接手优先；线程中断先查实际活动与认领，再按既有交接规则恢复。工具消息失败如实记录，不宣称已送达；不得循环发送同一报告。用户数据、并行H/W/L写集、发布和版本控制写入边界仍按原规则，当前授权不含stage/commit/push或对外发布。

使用完成回报触发复核，不额外创建轮询定时任务或自动化。阶段完成不等于成熟首版完成；重大路线、对外承诺或不可逆操作需要超出本授权的决定时，指导集中向用户提出，其它正常修复继续。

2026-11-17 用户再次明确：确认的框架缺陷本来就应该修，轮数多不构成停止修复或改方向的理由；同时继续允许执行者及新指导按实际需要使用 `gpt-6.1-sol`、`gpt-6.1-terra`、`gpt-6-luna` 原生子代理，数量、选择、分工与思考档位自行决定。执行者负责整包实现和自验，新指导负责独立复核与整体方向；每次先核事实与正确归属，不将工具故障、猜测或应用使用遗漏直接定性为框架缺陷。

<a id="public-work-session-r24-delivery"></a>
## 37. r24 交付 · 公开入口驱动跨窗口工作接续（2026-11-16）

执行者 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 自验完成。由现场公开返回决定下一步，从 descriptor 与随包帮助沿四窗读回 A/预览的 owner 3000 和 B 的 owner 3001。A 普通输入后跨读 B/预览，A 的活动窗口、选区、场景与表单版本保留。定向 Apply 同步预览，预览写入和旧版本 Cancel 具名拒绝，重读后继续。A 标签局部改动经票据 ACCEPTED，绑定与未应用草稿保留。显式项目读取显示会话与界面文档各自的脏状态，分别保存后均干净。正常关窗保护、旧身份拒绝、新 binding 接续通过。冷启动公开读回已存界面与独立的 draft/applied。最后实看四窗、Cancel 和关闭提示，A 原正文样式另记观察 `518c476c`。[完整交付](../../work/prototype-public-observation-20261114/r24-work-session/REPORT.md) · [公开消费原件](../../work/prototype-public-observation-20261114/r24-work-session/candidate/public-notes.md) · [复算](../../work/prototype-public-observation-20261114/r24-work-session/verified-receipts.json)。

- 公共客户端补齐目录 token 对应的目标读，安放到既有路由。issue `b0300c978b1643e89deebd168ddf41c1` 已提交 `740850b07be94e689748786114ec1f27` 待独立复核，失败累计 0。SDK full content `83b66fbd…`，680 文件、653 锁输入。安装与随包 client 同为 `1b2117a6…`。外部实际双 region 消费沿同版编译并执行短链。[反例](../../work/prototype-public-observation-20261114/r24-work-session/red/10-fields-a.json) · [锁与增量](../../work/prototype-public-observation-20261114/r24-work-session/sdk-identity.json)。
- 宿主显式项目读取复用已有会话及 UI 文档保存基线，去掉与运输层重复的生成动作描述，随包帮助说明定向和保存范围。issue `73a0a9e7a4214cada90776bf586a7a50` 已提交 `59441c7248714aa4bd0085272676889c` 待独立复核，失败累计 0。宿主签名 `7a62a272…`、包外 `8ce48ce2…`，都用最终锁包编译。宿主文件在该 macOS SDK 闭包外，sdk_inclusion=not_applicable。[反例](../../work/prototype-public-observation-20261114/r24-work-session/red/red-persistence-assert.log) · [最终身份](../../work/prototype-public-observation-20261114/r24-work-session/final-build-identity.json)。
- 本轮为执行模型的公开消费，实际输入为 AX 定位加系统合成事件。r23 导航已验结论和失败累计 3 保留。并行 `composable_ui_window.cj` 的专项行为、陌生模型盲测、物理键盘/IME/VO、窄窗、其它平台及性能按既有验收边界。五个私有实例 exit 0，端点清理，留存约 237 MiB，确认回收约 364 MiB，宿主余约 182 GiB。[视觉](../../work/prototype-public-observation-20261114/r24-work-session/visual-result.json) · [空间](../../work/prototype-public-observation-20261114/r24-work-session/space-account.json)。

<a id="public-work-session-r24-review"></a>
## 38. r24 独立批准与接续判断（2026-11-16）

`b0300c978b1643e89deebd168ddf41c1` submission `740850b07be94e689748786114ec1f27` 经 review `23fe28734fd54bb9a8f01fc3ac875f92` 批准；`73a0a9e7a4214cada90776bf586a7a50` submission `59441c7248714aa4bd0085272676889c` 经 review `8cc577eddea44bbf83bdecc164914045` 批准。两项统一库均 **completed，失败0**。无需执行者再交一轮同义收尾确认。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261116/public-work-session-r24/REVIEW.md)。

独立核冻结原件/写集36/36、SDK680/680、宿主490源输入/472 prepared/2 native；运行相关Python测试72/72，复算原始公开消费8组，最后查看四幅窗口原图。公共client `1b2117a6…`、SDK `83b66fbd…`、宿主 `7a62a272…`、包外 `8ce48ce2…` 身份一致。指导没有重跑GUI或构建；执行者真实窗口与冷重开原件作为正常消费证据，AX/合成输入不称IME/VO。并行window专项行为仍未单独验收。

下一步聚焦普通工作流中尚未接通的**集合发现、选择和已打开视图关系**。源码已确认多窗口人侧存在 `WS_SELECT`，且固定record与跟随选择两种绑定已有定义；目前MultiDomain只发布表单、工作区命令、保存/重开，未像单项目桥发布集合目录与选择入口。因此这是已有机制的接通候选，不以单项目r17已通过推定多窗口也完成；执行者先取得正常公开反例。A正文无输入边界的截图观察 `518c476cdf994727bfbac5c83229b305` 已核属实，纳入同一正常消费包。旧已验工作接续不被这两项新范围否定。

<a id="public-collection-work-session-next"></a>
## 39. 下一包完整实施说明：从公开集合进入正确视图并接续编辑

### 39.1 唯一目标与执行方式

继续§1与§36.6：**模型从应用公开入口发现一个工作区的记录，识别选中对象与已打开窗口/区域的业务绑定，按授权选择正确记录，找到正确编辑视图完成输入、Apply/Cancel和保存；人侧能辨认并继续使用同一输入。** 截图只在公开理解与操作之后核对一致性。主执行仍为 `gpt-6.1-sol/max` 的 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`；按§36.6自主委派、报告指导，不等待用户逐轮确认。

开工读AGENTS、ACTIVE E、当前app-dev、§38–39，识别实际依赖并查统一库。r24两项已完成；认领 `518c476c…` 的实际写集，集合缺口先从正常公开调用取RED，查重后单独登记认领，保留r17及r23原批准范围。不得把“宿主漏接”写成所有框架都没有能力；相反也不得因单项目有实现而省略多窗口消费。

### 39.2 已有资产、责任边界与方案约束

复用notes-windows-v2、现有MultiHost/WorkspaceSession/target provider，继续使用一个descriptor。复用[单项目集合桥](../../runtime/cjgui/examples/prototype_host_app/src/prototype_bridge.cj)的资源发现/有界READ_RANGE和[领域](../../runtime/cjgui/examples/prototype_host_app/src/prototype_domain.cj)的稳定key、applied名称、选择/版本拒绝；共同 `CjguiComposableUiCollectionIndexProjection`、编码/范围工具与随包 `collection-index` 已存在。把可共享投影接到工作区的实际实体/集合，避免复制另一套分页格式或AI专属记录缓存。

- 目录资源必须可从公开响应发现，集合身份对应真实窗口中的集合；按实体/区域区分，不能永远代理第一个baseDomain。row的owner关联必须明确作用域，不能把不同实体重复出现的数字owner ID视为全局唯一。目录版本仅用于目录读取，表单/业务版本沿自身公开契约。大小预算、续读、编码和错误沿r17共同实现，不能用一次无限大响应替代。
- **读与选择分开。** 目录/背景字段读取不改变活动窗、选择、焦点、草稿和业务版本，不为读取隐式滚动。先发现并读出，再显式选择。选择入口发布必要参数、目标、当前版本与作用域；实现复用人侧同一领域操作及换绑/刷新，而非按客户端最近读过哪个target猜目的地。重复选择不误报不存在、不制造版本增长；未知/空集合、过时请求具名拒绝且状态保旧。
- **固定绑定保留。** notes中的A编辑/预览固定 `record=note-a`、B固定note-b，库中改选不应让它们自动换对象。公开信息应足以把库的稳定key/owner与已打开区域对应，表达固定绑定与跟随选择的区别。没有对应live视图就如实说明，不能私自打开新窗或假称当前编辑器已换绑。既有跟随选择区域确实换owner时，才按既有代际规则退休旧target；不重写target生命周期。
- 当前共享函数 `rebindWorkspaceOwners`、`prototypeInvokeWorkspaceForm`、表单action与只读/保存机制继续复用。若涉及与H/W/L活动写集重叠，先按原子认领与现有协调办法处理，不能覆盖他线；独立样例外观工作继续，不据无owner自动接管其它线。

公开读取/选择缺口由宿主/共同协议实际责任层修，必要兼容字段可补；不引入新传输、强制skill、MCP服务、业务镜像或新控件库。只改帮助而运行时仍缺身份/权限/版本，不算完成。

### 39.3 一条正常消费与最小反例

1. 用本轮私有notes数据副本启动正常四窗。将现有记录补至足以有初始屏外记录的小规模（约20–40条即可），保留A/B/只读预览；不另造宿主。记录模型依据的公开原始返回，先说明集合、当前选择、稳定key、owner作用域及live视图关系，不从fixture/源码/截图填答案。分页中能拿到至少一条初始屏外记录；“已生成但被裁剪的行”与“虚拟列表未物化的行”按实际状态区分，不虚构物化范围。
2. 保留A一份未Apply草稿，读取完整必要目录与B/预览，确认这些纯读没有改变A的选择/焦点/草稿/版本。沿公开发现选择一个记录，读回库的选择与窗口关系；在固定A/B场景证明选库中B不会把A/预览换绑成B。按公开返回选择B的可写region，编辑→Apply→公开读回；A草稿/预览和其他记录保持。人侧点另一库行后，公开读回立即反映真实选择。
3. 补受影响的拒绝：人侧选择使旧观察失效→旧公开选择/编辑拒绝→重读合法继续；重复选择版本不变；未知key和空集合具名拒绝；再用一份现有多实体声明或小型数据反例，证明第二实体/同名key不会路由到第一实体或相同数字owner。测试针对实际路由责任，不铺所有参数排列。未影响r24的结构编辑、只读和关闭票据使用原证据。
4. 从当前公开状态保存会话，正常关闭并冷重开一次，重新发现身份，核选择及各对象draft/applied保持既有保存策略；不从私有session文件代替运行时读回。跟随选择模式若本次改到换绑路径，补一次原target拒绝及新target可用即可，不重做完整旧矩阵。

执行模型先实际逐步消费，再把新反例固化为回归；驱动复跑与模型实际决策分别记录。流程已有能力足够时只做接通/说明，不为本包一定修改底层而造新API。出现真实阻碍本链的布局/滚动/选择缺陷允许同包处理，先入反馈及认领；不以缩小记录到全部可见来刷绿。

### 39.4 输入外观与受影响画面

`518c476c…` 的已知事实是A正文可写却在未聚焦时像静态文本；B有可辨输入外观。先核项目accepted结构的样式声明，复用公开命名input/body/action样式和主题角色，在**可交付的示例来源**修正，再让私有消费同源；不得只改一次验收副本、覆盖用户保存结构，或在native按节点名硬编码。

核正常亮/暗、聚焦/未聚焦、只读预览与实际键入/Apply/Cancel，输入内容和公开owner一致；最小受支持窗口下输入、操作区和库尾行可达、不裁字。不要只修截图颜色而丢失焦点/只读语义。短表单不靠拉伸字形填满窗口；余量分配按内容用途决定，列表/编辑区可扩展时应利用空间，固定尺寸造成无理由空腔或裁切才修责任布局。复用既有布局机制，不重开原动效留空issue。

最后先写公开理解，再查看受影响画面并留visual_review收据；A的文本边界问题必须有修前/修后正常状态，不把API能写当可辨认输入已通过。AX语义定位与系统合成事件允许；无需用户亲手操作，但仍不冒称IME/VO或陌生模型盲测。

### 39.5 验证、交付与自动回报

先最小可区分RED，再修责任处，汇合后运行受影响测试/构建与一次正常链。已有green只在影响或新反例出现时重跑；不因每次小改重编全SDK或全平台。仅宿主/示例变更且不在闭包时复用r24 SDK；公共client/共同核心变更则用既有source-lock导出一个最终包，现有包外消费者补受影响短链，分别注明源码、SDK、编译输入及运行结果。保留并行包含未验的边界。

定稿本任务新结果节、主交付报告唯一新节、ACTIVE E单段（原则≤600字），更新各issue实际source_fix/sdk_inclusion/consumer_verification与未验范围。attempt→submit到**pending_review**并冻结写集，发送集中报告给指导线程 `01a1b890-7031-7561-96d6-63338d64e3f5`；等待独立复核，不自批、不另问用户要下一步。无依据重复失败按AGENTS升级，而不是加宽授权或降低断言。

复用现有工作目录/构建target，同一target与桌面输入串行。遵守[空间预算](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)：新增默认≤10GiB、峰后余量≥20GiB；本包既有可用余量约182GiB，产出前重查；保留当前候选和上一可用，关键RED/GREEN归档后回收本线无用副本，异常/正常退出均按确切归属清进程与端点。不删用户或他线数据，不stage/commit/push/发布，不改skill，不接管其它平台。不再要求执行者单独回传一次“收尾确认”。

<a id="public-collection-work-session-r25-delivery"></a>
## 40. r25 交付 · 从公开集合进入正确编辑视图（2026-11-16）

执行者自验完成，交独立复核。复用 r17 集合投影、有界范围和原有领域选择及换绑。32 条四窗笔记完整分页，模型定位初始屏外的第 32 条，再按实体、key 与公开版本选择 B 并应用正文。A 与预览的固定记录及未应用草稿保留。人侧改选使旧动作、表单和目录版本拒绝，重读后继续。重复、未知、空库及同 key/数字 owner 的第二实体有实际原件。团队选中项换 owner 后旧 token 拒绝，新 token 可编辑和取消。正常关窗冷重开恢复最后选择、A 草稿与 B 应用值。 [详报](../../work/prototype-public-observation-20261114/r25-workspace-collection/REPORT.md) · [原件复算](../../work/prototype-public-observation-20261114/r25-workspace-collection/receipt-recheck.json)

示例源 A 正文用 `input`，预览用 `body`，两者消费既有主题。核了亮暗、焦点、真实窗输入/取消和只读拒绝，560 点下输入、按钮与最后一行可达。预览的 `body` 修正来自本轮暗色反例，仍有只读淡化。 [视觉收据](../../work/prototype-public-observation-20261114/r25-workspace-collection/visual-result.json)

签名宿主 `ba930ebd…`，复用已锁定的 r24 full SDK `83b66fbd…` 和 client `1b2117a6…`，示例宿主及项目源不属于 SDK 闭包。集合 `83c0d83d…`、外观 `518c476c…` 两项提交 `pending_review`。物理输入、IME/VoiceOver、其它平台、专项性能及陌生模型盲测待验。正常退出四组候选及所有占用端点已经核对。 [身份](../../work/prototype-public-observation-20261114/r25-workspace-collection/identity-verification.json) · [两项提交与空间账](../../work/prototype-public-observation-20261114/r25-workspace-collection/REPORT.md#复核与收尾)

<a id="public-collection-work-session-r25-review"></a>
## 41. r25 独立复核：集合批准，只读正文显示退回（2026-11-16）

集合 `83c0d83d971746c187ad8678a8465b65` / submission `a731e07f0c4a49cfbc7299f3d2c38572` 经独立 review `42a82c8a90dc40c2bb24f574ce303af3` **completed**；外观 `518c476cdf994727bfbac5c83229b305` / submission `7669b906c0f84800bd38644428db18eb` 经 review `3e1f9b6be687446d855aecf4301dd3da` **rework**，保留 A 输入边界的已验成果，只续修只读正文灰化。 [复核原件](../../work/prototype-host-workspace-20261110/guidance-review-20261116/workspace-collection-r25/REVIEW.md)

独立核冻结304项、SDK680项、宿主491份源/473份prepared/2份native，全部匹配；原始请求复算9组通过，实看6幅原图。四窗32条、实体/key/owner隔离、固定与跟随绑定、过时拒绝和保存冷重开符合§39功能范围。宿主 `ba930ebd…`、SDK `83b66fbd…`、client `1b2117a6…`；指导未重新构建或启动GUI。

外观反例来自最终图，不是旧图：暗色只读正文109灰/45灰约2.66:1，亮色163灰/246灰约2.33:1，正文显著弱于说明行；补`body`样式改善了原黑字，却仍把主要阅读内容灰化。像素取实心字形而非抗锯齿边缘，复算及截图hash见[preview-contrast.json](../../work/prototype-host-workspace-20261110/guidance-review-20261116/workspace-collection-r25/preview-contrast.json)。`prototype_session.cj` 的区域availability为`readonly_region`，而同版生成字段仅为`descriptor.readOnly && field_read_only`保留enabled；这是需确认的状态接线入口，不能仅提高颜色或解除写限制。

另有公开指路的已证小缺口：目录资源已提供`windowTarget/entity/region`且窗口有同名`WINDOW_NODE`，概览仍因缺虚拟列表的`WINDOW_COLLECTION`写“only addressable by its own resource id”。它未破坏r25的原始公开发现和正常操作，故不推翻集合批准；下节修客户端对非虚拟集合的定位表达。批准/退回均限定本包，不重开r23权限矩阵、其它平台或成熟首版门。

<a id="public-readable-view-continuation"></a>
## 42. 下一完整包：公开入口定位并正确消费只读视图

### 42.1 唯一目标与持续授权

继续§1和§36.6：**模型仅凭公开返回找到记录所在的窗口/区域，正确理解该视图的读写限制；人侧能清楚阅读同一只读内容，编辑区仍可修改同一owner，所有写拒绝与画面一致。** 先公开发现和操作，最后截图核对。由现有 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、`gpt-6.1-sol/max` 执行；允许按§36.6调用已授权Sol/Terra/Luna子代理，保留同target/桌面串行。完成后直接回报指导，不等用户确认、不另开线程。

开工读AGENTS、ACTIVE E、当前app-dev与§41–42。续领 `518c476c…`，保留本次实修失败记录；先按实际方案扩大到必要责任写集再改，不越过他线认领。查重并登记上述“非虚拟集合已给窗口身份却被摘要称为仅目录可达”观察，独立认领公共client及直接测试/帮助；不要重开已批准的集合功能或r23旧权限问题。指导材料已经给出原件，不重复制造一套RED。

### 42.2 只读区域的显示与权限

复用现有 `PrototypeRegionBinding`、form feedback、共享字段descriptor、生成字段重建及命名主题。先核**本次编译依赖**的以下链路：宿主 `src/prototype_session.cj` 的 `fieldAvailability`/反馈投影 → 框架 `composable_ui_generated.cj` 的bound和unbound字段enabled/readOnly消费 → `composable_ui.cj` 的普通输入/交互态。同版`FIELD_CONTROLS.md`已经区分只读查看和禁用；不要创建第二套owner或native按语义ID特判。

确定区域只读究竟丢失在哪个适配点。允许在责任适配中传递**区域有效只读**，保留底层业务字段声明可写这一事实；不得把共享owner全局改只读。若现有公共事实已经足够，只补接线；若确需兼容字段/消费修复，以正常只读区域反例证明再最小实现。公开结果须说明字段声明与区域约束的区别，不能只改摘要字符串或把所有 unavailable 当可读写。

验收只需同owner的可写A和只读预览：A编辑/Apply后两边公开值和画面同步；预览亮暗正文使用清楚可读的角色，本包普通小字号正文以4.5:1作为检查目标，记录实际字形内部/背景，不做全局认证。预览的公开写入、实际文本输入不能改变owner或版本，A保持可写；正常只读查看/文本选择沿既有契约保留。再保留一个真正不可用字段对照，证明没有全面解除disabled。A未聚焦输入边界保留，不把它改成静态标签来省事。

最终图中的问题既可能来自区域适配，也可能来自共同状态消费，**由已确认责任决定修哪层**。不预设必须改renderer。采用一条能区分只读/禁用的针对性回归，加正常短链即可；既有r25目录32条、三实体、保存冷重开不全重跑，除非实际触及其路径。

### 42.3 公开集合到窗口的指路

复用r25资源 `collection/entity/region/windowTarget/materialization`、既有 `window-context`/`window-interaction` 和生成target目录，不新增协议或强制skill依赖。原件为r25 `green/02-overview.json`、`07-library-projection.json` 和指导的 `navigation-observation.json`。

公共client依据明确发布的身份区分：虚拟集合的`WINDOW_COLLECTION`关联；非虚拟集合有窗口target/同名节点的定位；确实缺身份或当前未发布视图。给出足以执行的下一读，但动作权限继续使用既有三态；缺窗口枚举权限不等于缺已发布目标，缺WINDOW_COLLECTION也不等于目录只能单独读。字段已明确发布时，摘要不能抹掉；字段缺失时不能按命名猜owner、窗口或region。不要把一个窗口的默认投影NONE扩大成全应用无live窗口。

用现有正常四窗私有项目，在同一descriptor下从概览→目录→明确窗口/region→只读预览/可写A，模型实际依据返回选择命令。针对r25矛盾保留一项确定RED→GREEN；兼容正控使用已有单项目虚拟集合与无身份响应即可，不扩大为新的权限排列工程。无需因纯Python改动重新编译未受影响的仓颉消费者。

### 42.4 身份、交付与回报

复用r25宿主工作目录、可复制示例与r24锁包作为基线；保护用户项目、已存会话、旧反例、H/W/L并行写集。只改宿主且在SDK闭包外则sdk_inclusion如实N/A；公共client/共同核心有改动则沿现有source-lock流程只导出一个最终候选，现有真正包外消费者验证受影响读取/只读短链。写明并行包含未验项，不把SDK入包等同于所有平台验证。

按风险做相关构建/测试、公开正常链、最后视觉收据及`git diff --check`。定稿同一任务的新结果节、主交付报告唯一新节及ACTIVE E单段≤600字，更新source_fix/sdk_inclusion/consumer_verification与失败累计。提交pending_review并冻结后，集中发指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，不自批，不另发同义“收尾确认”。本包无需重跑动效、VO、全平台、性能或无关旧矩阵。

遵守[容量规则](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：当前余量约181GiB，产出前重查；新增默认≤10GiB、峰后≥20GiB。复用一个构建目录和当前/上一可用候选，保全必要原件后回收本线无用副本，按准确归属清自有实例/端点。未授权不stage/commit/push/发布、不改skill、不接管其它平台。普通接线与可判定修复持续执行；重大未明风险集中向指导升级，其余独立工作继续。

<a id="public-readable-view-r26-delivery"></a>
## 43. r26 交付 · 只读视图与公开窗口指路（2026-11-16）

执行自验完成，交独立复核。生成表单的冻结反馈可表达区域内允许阅读与选择的文本字段。预览正文走既有只读文本状态，写入仍按 `readonly_region` 拒绝，同一 owner 的 A 保持可写。实际四窗从带精确目标的目录概览定位库和 A/预览。对 A 编辑并 Apply 后两窗显示同一正文，预览可选中 UTF-16 `0..19`。公开写请求与实际系统合成字符键均未改写共享值或版本。真正不可用的字段由仓颉定向对照核为禁用。亮色预览 5.31:1，暗色 5.08:1，A 失焦的输入边界保留。 [完整报告](../../work/prototype-public-observation-20261114/r26-readable-view/REPORT.md) · [视觉收据](../../work/prototype-public-observation-20261114/r26-readable-view/visual-result.json)

公开摘要按目录声明发布非虚拟窗口的精确下一读及权限状态，定向返回有同名节点。默认 `WINDOW_PROJECTION NONE` 仅描述当前查询投影。虚拟集合、缺窗口身份和权限分支的相关 Python 测试 76 通过。锁定 SDK `2268ae42…`，宿主 `bdb7df15…`，包外 mixed-form `5b267a19…`。外观 `518c476c…` 保留失败 1，导航 `7498f5d5…` 失败 0，两项提交 `pending_review`。物理输入、IME/VoiceOver、其它平台、专项性能及陌生模型盲测待验。 [身份与收尾](../../work/prototype-public-observation-20261114/r26-readable-view/REPORT.md#复核与收尾)

<a id="public-readable-view-r26-review"></a>
## 44. r26 独立批准与下一步（2026-11-16）

只读外观 `518c476cdf994727bfbac5c83229b305` submission `b0f9ad89827f4d669c903730b7d301d6` 经 review `bc8e18f48fa74fe6a32960edc21d66a1` 批准，失败累计 1 保留；导航 `7498f5d58f9d4e53bf723c97e63e9b02` submission `4cd57951d43e4162a6b06535fe296b27` 经 review `26a6abf8c5f74e438820ed8043464154` 批准，失败累计 0。两项均 **completed**，不需要执行者再发一轮同义确认。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261116/readable-view-r26/REVIEW.md)

冻结 141 项、当前 SDK 680 项、宿主 491 源/473 prepared/2 native、包外 483/465/2 均匹配；公开原件复算 6 组、相关 Python 76/76，最终四图已实际查看。亮/暗只读正文 5.3130:1 / 5.0781:1，写拒绝与共享 owner 保持。生成视图新参数的直接消费来自普通四窗宿主与定向回归，包外混合表单证明既有手写只读与客户端读取正常，不混称新 API 的第二应用覆盖。指导未重编或重新启动 GUI；物理输入/IME/VO、专项性能、其它平台和陌生模型盲测仍未验。

发现旧 r24 锁包的一份 `client.py` 已被替换成 r26 内容，原 manifest 未变。已保全不符内容和记录，并以 `prior-host-inputs/client.py` 中与原 manifest 精确匹配的原件恢复，r24 再核 680/680。当前生产源码及 r26 SDK 没有改变；无法确定覆盖者，不据此归责。后续试验用独立工作文件，禁止直接回填已锁定包。 [恢复收据](../../work/prototype-host-workspace-20261110/guidance-review-20261116/readable-view-r26/r24-baseline-recovery.json)

下一项选择共享框架的实际公开读取缺陷，而非继续扩样例：统一库 `98953e79f51a4aa3943749586cbf81e9` 保存的 Linux 原始响应，用当前 r26 客户端仍确定失败 `response field is malformed`。共同源码也仍由 `acceptedSceneDump()` 原样拼接 label/value，再按换行切成 NODE。此处会影响普通手写 UI 的机器可读性，优先于更多装饰或重复导航文案调整。下一节只接管共同机制和 macOS 正常消费；W 菜单焦点 `25f7027d…`、W 模板资源 `f8d9f613…` 及 Linux 设备验收不接管，不以本机结果替其它平台关闭问题。 [原件复现](../../work/prototype-host-workspace-20261110/guidance-review-20261116/readable-view-r26/next-ui-structure-red.json)

<a id="public-ui-structure-lossless-next"></a>
## 45. 下一完整包：普通界面内容的无损公开读取

### 45.1 唯一目标与开工

**普通手写/混合 CJGUI 应用只要明确启用了公开界面读取，模型就能从同一公开连接可靠读到实际 accepted 节点的内容与绑定；正常空格、换行、竖线、Unicode 不得破坏消息边界或让整页不可读。** 保持人和模型使用同一 owner；先发现和读取、完成一笔合法操作并读回，最后截图核对。不是新建 Agent、MCP 服务、专用业务镜像或 skill 运行时依赖。

继续 §36.6 的现有 Sol 6.1/max 线程及按需 Sol/Terra/Luna 委派，完成后直接报告指导。开工只需 AGENTS、ACTIVE E、当前 app-dev、§44–45 及相关同版源码。主任务为已有 `98953e79f51a4aa3943749586cbf81e9`，原始 event `89ec5de2f1de442980e820b94ea7b3ee`；先查实时状态和实际写集，原子认领共同实现与客户端/直接测试。当前只读观察为 unclaimed，不因此绕过开工时的冲突检查。新发现影响本目标的缺陷可同包查重、认领修复并反馈；保留已批准 r24–26 成果和旧失败历史。

### 45.2 已知责任与实现取舍

复用[共同源码导航](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)、`shared_operation_core/src/shared_operation_transport.cj` 的 `enableUiStructureRead`/`dispatchUiStructureRead`、`composable_ui_window.cj` 的 accepted 场景和 `uiStructureDump()`、公共 `client.py` 及既有窗口/生成结构的 UTF-8 编码工具。指导已核当前链：窗口将多字段以 `|` 拼接成调试行，transport 按 `\n` 切 NODE，通用响应解析器按空格分词；任意内容在生产方先失去边界，单改客户端 split 不能恢复。

- 在共同责任处形成**有明确版本和字段边界的无损读取**。优先复用已有 accepted 窗口节点投影、类型和编码，不在应用复制一份 AI 节点树。保持 `acceptedSceneDump()` 的诊断用途与公开机器格式分工；不要先损坏成调试字符串后再给整段套 hex/JSON 冒充字段无损。
- 核现有公开 provider 和实际调用方，选择最小、可兼容的入口或增量事实。已启用的 `GET_UI_STRUCTURE` 必须可实际消费；不能关闭该能力、仅推荐另一个入口或要求调用者安装 skill 来规避失败。若改变线格式，显式声明格式版本/编码与兼容行为，保留正常旧消费者的可行路径；不能默默把两种格式都称同一契约。对本身已含歧义的旧原始 dump 如实给出限制或具名拒绝，不伪称能还原丢失的信息。
- 字符串字段完整恢复原 UTF-8 文本，空值、内部/连续/首尾空格和换行区别保留；计数、节点身份、父子关系与边界、field/action/resource 等已有公开事实仍对应同一 accepted 场景，不把 pending 构建或日志当成用户已见画面。没有既有事实就不能编造。
- 保留 opt-in、授权、真实错误以及已有行数/字节预算。非授权或未注册 provider 不能返回空白成功；预算到达必须明确截断或拒绝，不能拆半字符串/节点后伪称完整。通用解析器继续严格检查消息、长度和格式，不能通过过滤空行、吞异常、合并空格或删除内容刷绿。不要顺带重写传输或全平台协议。
- 若共享源码已有别线活动认领，按原流程协调同一责任方；不直接覆盖 H/W/L 快照或 frozen overlays。只有确定责任处需要时改相应模块，不因问题来自 Linux 就转为平台迁移。

### 45.3 最小反例和正常 macOS 消费

1. 复用统一库原响应及指导的确定失败，记录当前同版客户端的 RED。补一组能区分生产方编码与消费者解析的反例：标签/值含连续及首尾空格、竖线、反斜杠、换行（含看似 END 的普通文本）、中文与非 BMP 字符、空值。对期望内容使用独立字面量/原始输入字节，不能拿被测解析结果反算正确答案。空场景、授权/未启用、预算边界按实际改动各补必要正反例即可，不展开全参数排列。
2. 用现有正常 mixed-form 或同等可复用消费者，按公开 API 启用该读取（不要求 generated provider），以 r26 为基线先复现，再以最终候选消费。先从 descriptor/随包帮助/能力获取正确调用，读取手写标签、输入值及其节点/字段关系；正常输入产生一份未 Apply 草稿，公开读回草稿与 accepted 内容对应，再按已有授权 Apply，读回 owner 和画面。纯结构读取前后核草稿、版本、选择/焦点不变，不能为读而 refresh、聚焦或提交。
3. 给同一正常窗口加入或复用一小段已有生成区域即可确认混合结构兼容，若已有同路径确定性测试足以覆盖则沿用，不要求另开四窗。读取和操作之后才实际查看受影响画面，核文本内容、换行/单行控件的真实展示约束、可读性及按钮可达。使用 agent-desktop/既有 AX+合成事件允许，准确标注，不能称真人/IME/VO。
4. 现有 r26 跨窗目录和只读成果无需全重跑，只补公共解析/格式变更会触及的最小兼容读；无需重做保存冷启动、32 条目录、动效、性能或全平台矩阵。未触及功能保留原版本证据。

### 45.4 包交付、反馈与持续接续

在实际责任文件完成最小修复和针对性测试，统一运行受影响构建、公开正常链及 diff 检查。共同源码/客户端改动沿现有 source-lock 导出一个最终 macOS SDK，在真正仓库外消费者以包内源码构建并运行上述短链；记录源、编译输入、SDK、exe 和原件对应。复用已有构建目录，保持已锁定 SDK 不变；不能把新 client 直接覆盖进旧 r24/r26 包再继续引用旧 hash。

统一库分开记录 source_fix、sdk_inclusion 和 consumer_verification：共同修复及 macOS 消费可交本包独立复核，Linux 原平台复验明确待其线程接回，不声称 Linux/Windows/HarmonyOS 已修并消费。在反馈和本任务写清其它平台需要接入的共同文件/版本、兼容条件和原始反例，不创建第二套跨线状态账。本包如尚不能满足原问题整体的平台消费范围，按真实限定提交共同修复，不通过删剩余边界换完成。

定稿同一任务的新结果节、主交付报告唯一新节、ACTIVE E 单段原则≤600字。attempt→submit 到 pending_review 并冻结后，直接向指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 报告问题/submission、修复与原件、失败累计、兼容及平台边界。执行者不自批，也不另问用户是否继续；重大根因/兼容风险集中交指导，独立工作继续。不得再写一份替代本任务的半截提示词。

遵守[容量预算](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)：复用现有消费者/target，同 target 和前台操作串行；新增默认≤10GiB，峰后可用≥20GiB。保留当前候选与上一可用以及必要 RED/GREEN，不逐轮复制整树； finally 按确切身份清理自有进程/端点，报告新增/保留/释放及剩余空间。未授权不 stage/commit/push/发布，不改 skill，不接管其它平台任务，不动用户实例或不明产物。旧 r24 客户端已经由指导精确恢复，无需再返工一次产物维护。

<a id="public-ui-structure-lossless-r27-delivery"></a>
## 46. r27 普通界面无损公开读取交付（2026-11-16，待独立复核）

统一反馈 `98953e79f51a4aa3943749586cbf81e9`，submission `6325cf91706b4fbf8a2581ead83cd174` 已进入 `pending_review`，失败累计 0。用 r26 同版客户端重放 Linux 原帧，再用同一仓库外 mixed-form 应用和 r26 SDK 获得实际旧协议失败。旧调试行把标题中的字面 `END` 拆成独立节点。两个原始响应和对应解析异常均已保留。 [Linux 原帧](../../work/prototype-public-observation-20261114/r27-ordinary-ui-structure/red/original-linux.bin) · [macOS 原帧](../../work/prototype-public-observation-20261114/r27-ordinary-ui-structure/red/external/response.bin)

共同实现从同一 accepted 场景读取类型化节点。公开请求 `GET_UI_STRUCTURE 1` 返回有显式边界的 UTF-8 字段、版本、父索引和绑定。同版客户端默认读取 v1，裸请求保留可解析的旧行，模糊旧格式具名拒绝。未启用、未授权、空场景及整节点截断由定向测试核对。Cangjie 定向 7 项通过，影响范围的 Python 136 项中 134 通过、2 个 Windows 专用项跳过。 [协议与兼容](../../runtime/cjgui/shared_operation_core/README.md#cli) · [证据](../../work/prototype-public-observation-20261114/r27-ordinary-ui-structure/REPORT.md)

最终 macOS full SDK `6c5c67ae…`，包外签名可执行 `abedddee…`。真实应用启用普通结构读，通过原启动入口加入同窗小型生成区域。输入 `2  7` 后，连续结构读保持 owner/草稿/已应用版本 `6/6/0`、场景 48、帧 119 和焦点及 UTF-16 选区 `[3,4]`。同一授权 Apply 后 owner 版本变为 `7/7/1`，applied/draft 与窗口值和提交反馈一致。最后实看三行手写标题、同窗生成文本、单行编辑和提交按钮。验证采用 AX 与合成键盘。 [消费回执](../../work/prototype-public-observation-20261114/r27-ordinary-ui-structure/green/external/final-receipts.json) · [画面核对](../../work/prototype-public-observation-20261114/r27-ordinary-ui-structure/green/external/visual-check.md) · [构建身份](../../work/prototype-public-observation-20261114/r27-ordinary-ui-structure/sdk-build-identity.json)

Linux 原平台仍需接回源锁列出的四个共享输入并用同版 SDK 与正常消费者复验。Windows、HarmonyOS、真人键盘/IME、VoiceOver、性能及陌生模型盲测待验。上轮我误将宿主暂存目录当作私有目录，写客户端时沿符号链接改到了 r24 SDK。指导已按原哈希恢复客户端，本轮核对 r24、r26、r27 均为 680/680。验证进程正常退出，端点清退，留存净增约 72 MiB，删除约 250 MiB 产物，宿主可用约 181 GiB。 [三套锁包复核](../../work/prototype-public-observation-20261114/r27-ordinary-ui-structure/sdk-build-identity.json) · [空间账](../../work/prototype-public-observation-20261114/r27-ordinary-ui-structure/space-account.json)

<a id="public-ui-structure-r27-approved"></a>
## 47. r27 独立复核与下一阶段取舍（2026-11-16）

`98953e79f51a4aa3943749586cbf81e9` submission `6325cf91706b4fbf8a2581ead83cd174` 已由指导 review `13ae226f4f724b25b51862580b5e0817` 批准为 **completed**，失败累计 0。批准范围为认领中列明的共同无损实现、同版客户端、macOS SDK 与正常包外消费；Linux 原平台接回和正常应用复验仍待 Linux 线，不把本次批准表述成 Linux 已验。

指导核冻结 7 个责任文件、25 个证据原件、SDK 680 项、包外来源 483/准备输入 465/原生归档 2 项均匹配；最终签名 app `abedddee…` 保留且 codesign strict/deep 通过，已退役的 unsigned target 不再作为当前实物。公共客户端定向模块 30/30；原始连续链离线复算通过；实看两张窗口图，未重编或重启窗口。纯读保持 owner/草稿/已应用 6/6/0、scene 48/frame 119、焦点和选区，Apply 后 7/7/1、scene 49；同帧手写/生成内容与各自绑定一致。 [独立复核原件](../../work/prototype-host-workspace-20261110/guidance-review-20261116/ordinary-ui-r27/REVIEW.md)

接下来检验当前主线尚缺的**没有实现上下文的模型首次消费**，不再用熟悉 owner/动作的回归驱动代替它。实时反馈库中的旧 AX 冻结、焦点计数和 Cmd+Home/End 多为未归因观察或平台约定，不因未认领状态重开猜改；Windows 菜单焦点与模板资源问题仍归 W 线。新一包以普通 macOS 应用的真实发现和操作障碍为修复依据，继续打磨公共入口和人机同一状态。不是扩 Agent 产品、组件包或全平台验收。

<a id="public-first-use-next"></a>
## 48. 下一完整包：无应用内情的模型首次消费，并修复实际障碍

### 48.1 唯一目标与执行方式

**让一个没有 CJGUI 应用实现上下文的模型，只凭应用公开连接与随包公开使用说明，读懂一项正常 macOS 工作任务的对象、草稿、可用动作和目标绑定，完成修改并确认结果；消除这条连续链中实际暴露的误导、缺失或错误。** 主执行仍为 §36.6 的 Sol 6.1/max 线程，完成后直接回报指导，由指导独立审阅后续发。保持公开读取/操作在先、画面一致性在后；不要求使用者安装 skill，不新建 MCP/Agent 服务或第二份 AI 业务状态。

开工读取 AGENTS、ACTIVE E、当前 app-dev、§47–48及必要同版入口；查询统一库当前相关状态。复用 r27 已批准 SDK、普通 mixed-form 或已交付的声明驱动 workspace 和现有仓库外工作目录，不先升级依赖、换渲染器或扩新业务。当前无确定新 bug，**不能为认领或填满本包凭空建缺陷**；真实障碍出现后查重、原子认领准确写集再修，开发者仅 submit 到 pending_review。已批准问题保留其证据及旧失败历史。

### 48.2 首次消费材料和独立性

主执行准备一个正常的私有测试项目，优先复用已有多个对象、可写表单及 Apply/Cancel 的实际入口。用户目标使用界面中的自然业务名称，例如“把某打印预设的任务名称和份数改成指定值并应用，另一对象保持不变”；对象名称和数据可小改，窗口/owner/node/token/action 等机器身份必须从公开连接发现。不要把异常字符压力标题当主要产品页面，也不要为测试另造一套应用规则。

按用户已有委派授权，使用一个 **fork_turns=none** 的新子代理做首次消费者，建议 Sol 6.1/high，难度需要时可自行调整。给它的材料仅包含：私有应用的 descriptor、随包客户端入口和公开帮助位置、自然语言任务与测试数据操作授权。不给仓库实现、既有测试脚本、预填 owner/target/node ID、确切动作调用答案、旧成功日志或截图。消费者可执行公开客户端/查看公开帮助，不修改应用源码、不读私人 fixture/session 文件、不用 AX 树或截图猜目标；开发脚手架由主执行使用，不成为消费者运行条件。完整保留实际首次问答与请求/响应，主执行未提示的首次结果与提示后/修复后结果分开。

首次消费控制在一条有价值的短任务内，建议 15 分钟内作出“能完成/卡在哪个公开事实”的判断。不能用超时冒充缺陷，也不要反复换模型或喂答案直到通过。卡住时记录最后可确定的事实、缺失的语义或失败请求，由主执行归因；工具本身不可用与框架缺陷分开。没有发现问题就如实交付新取得的首次消费证据，不强求改代码。

### 48.3 连续链和实际修复边界

1. 消费者先说明当前任务对象、目标视图/owner 的公开来源、已应用值与未应用草稿、只读/可写及可用动作。判断来自实际返回，不从可见性推导权限，不把动作 target 数量约束当身份。现有概览、普通无损结构、生成字段、集合和窗口读取按应用实际发布情况使用；没有发布的能力具名说明。
2. 完成一笔明确授权的修改：草稿改变而 applied 尚未改变，合法 Apply 后两者一致；另一对象保持不变。第一次真实任务保留自然输入/读取的完整序列。若现有材料允许，补一次 Cancel 或过时版本拒绝即可，不重跑旧全参数矩阵。
3. 同一实例追加一段人机接续：主执行用 agent-desktop/既有合成键盘产生一次真实未应用草稿，消费者重新读取正确对象后处理它，并按目标完成 Apply 或 Cancel。动作结束后再用键盘正常续写一次，核 owner 精确字节，避免只证明 API 可写而输入链已失活。不要以重复聚焦/重投/重启掩盖原失败；输入源与合成事件边界如实记载。
4. 最后才查看受影响窗口，核对象、内容、状态反馈、可读性、控件可达及剩余空间用途。截图/AX 仅作一致性和人侧验证，不能倒灌为消费者此前“已读懂”的证据。需要视觉审查时用现有收据入口，不重做全平台/HIG认证。

发现的问题优先修共同事实发布、字段/动作绑定、同一 owner 路由、公共客户端指路或确有误导的随包说明；框架已有能力但应用漏接就在正确接入处补齐。新增公共字段必须源于实际不可表达的事实，保持旧消费者的兼容和具名错误。不能把模型误用一律认定为框架 bug，也不能用私有脚本、泄露实现身份、放宽授权、忽略版本或 UI 专用镜像绕过。涉及输入/焦点或生命周期的实证缺陷可在本目标内修；根因不明先给可区分反例，不能把历史未证观察认定同因。H/W/L 写集不接管，确有共同模块重叠按原流程协调。

修复后先跑原失败的最小反例和受影响正常链；只有首次语义障碍的修复需要，再用新上下文、另一组等价业务数据做一次独立消费，防止把既有答案写进专用驱动。不用无关多轮盲测、全平台构建或巨型压力测试增加数量。

### 48.4 交付与收尾

没有生产改动时复用 r27 身份，不为轮号重导 SDK。若共同生产文件/客户端改变，用既有 source-lock 导出一个最终同源 SDK并在正常仓库外消费者补受影响短链；只改宿主且不进导出闭包时明确 sdk_inclusion=not_applicable。锁包不可原位写入，复用目录前核符号链接真实指向。公共契约/输入风险用针对性反例及相应构建验证，保持源码、包和运行身份一致。

同一任务追加结果节、交付报告唯一新节、ACTIVE E 单段≤600字，优先报告实际消除的使用障碍与可复用能力。列首次/引导后/修复后三种证据边界、具体 issue/submission、source_fix/sdk_inclusion/consumer_verification 和未验项。新缺陷完成自验后交 pending_review；无新缺陷则给受限验证结果，不能自封 stable。直接发指导线程，不再问用户是否继续。

遵守 [容量预算](../../AGENTS.md#artifact-space-budget) 和 [验证投入](../../AGENTS.md#verification-value)：默认新增≤10GiB、峰后余量≥20GiB，同 target/前台串行，私有实例和端点 finally 清理。保留当前/上一候选及必要原件，避免再按轮复制完整构建树。报告实际新增、保留、释放及余量。保留用户实例和他线产物；不 stage/commit/push/发布，不修改 skill，不接管平台线。r27 编码、r26 只读/导航、旧生命周期/动效矩阵按原身份复用。

<a id="public-first-use-r28-delivery"></a>
## 49. r28 首次公开消费与人机接续（2026-11-16，待独立复核）

两个 Sol 6.1/high 消费者分别以 `fork_turns=none` 启动，只提供私有 descriptor、随包客户端和公开帮助、自然任务及记录位置。首次消费者用 r27 在真实包外 mixed-form 完成卡片 B 的草稿和 Apply，A 逐项保留。它发现行上显示的选择接收方是卡片资源，授权实际接受集合 owner。按行公布目标重放得到 `unauthorized_resource`。旧目标查询 `unknown_resource` 与依语义标识推断卡片键的全过程保全。 [首次记录](../../work/prototype-public-observation-20261114/r28-first-model-consumption/first-model/README.md) · [直接拒绝](../../work/prototype-public-observation-20261114/r28-first-model-consumption/handoff/03-published-selection-target-refused.json)

模板列表/表格的选择公布实际接收方和不同的卡片资源。旧表格构造和作用域保留。模板复用定向 `GET_CONTEXT` 读真实卡片的 `cardKey`、草稿、已应用及各自版本，概览列出已启用的 `ui-structure`。定向 Cangjie 2 项和 Python 80 项通过。表格证据限于定向测试。最终 macOS full SDK `1f7b488a…`，实际包外签名 app `7112d3d0…`。 [构建与输入](../../work/prototype-public-observation-20261114/r28-first-model-consumption/sdk-build-identity.json) · [完整报告](../../work/prototype-public-observation-20261114/r28-first-model-consumption/REPORT.md)

修后新消费者用不同业务数据选择卡片 03，读到明确键、接收方及 owner，独立将「项目归档清单」和 6 份写进草稿后 Apply，A 的 9 项字段逐一相等。两次各用同一运行实例补键盘接续。最终候选以 AX 和合成按键录入 8，交模型取消回 6，仍在原输入框续写 7，定向 owner 和实际画面显示草稿 7、已应用 6。试验中的具名可选入口拒绝全部保留，无引导后重放冒充首次。 [修后首测](../../work/prototype-public-observation-20261114/r28-first-model-consumption/fixed/model/task.md) · [接续复算](../../work/prototype-public-observation-20261114/r28-first-model-consumption/fixed/handoff/verified.json)

反馈 `3597890150584173ad7b564a09d390ab` submission `1db3b7fbd5e54fc9ac585d803e83a866` 为 `pending_review`，实修失败累计 0。源码、SDK 和实际 macOS 消费均有对应原件。视觉核对六项有通过依据，短内容窗口底缘的深色背景主题用途仍未决。真实键盘/IME、VoiceOver、表格完整窗口链和其它平台保持各自验收边界。两实例正常退出、端点清退，约 74 MiB 留存、403 MiB 产物退役，宿主余量约 181 GiB。 [视觉收据](../../work/prototype-public-observation-20261114/r28-first-model-consumption/fixed/visual-receipt.json) · [空间账](../../work/prototype-public-observation-20261114/r28-first-model-consumption/space-account.json)


<a id="public-first-use-r28-approved"></a>
## 50. r28 独立批准与普通工作区显示接续（2026-11-16）

`3597890150584173ad7b564a09d390ab` submission `1db3b7fbd5e54fc9ac585d803e83a866` 经指导 review `a43570a5447d4cb4a8f3b78e82699877` 批准为 **completed**，失败累计 0。批准范围是列表/表格的公开接收方修正、真实卡片定向上下文、概览指路，以及两条实际新上下文模型消费与 macOS 人机接续。表格仍仅有定向测试，不推成表格窗口完整验收。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261116/first-model-r28/REVIEW.md)

指导核冻结源码8项/证据339项、SDK680项、包外483份源/465份准备输入/2份原生归档，全部匹配；最终签名 app `7112d3d0…` 与严格签名检查通过。受影响 Python 80/80，原始读回复算通过；直接读取两名子代理的初始及交接请求历史，确认其按公开帮助/连接执行，未先读应用实现或截图来取得答案。修后另一对象的草稿和 Apply 成立，A九项字段保留；系统合成输入8→模型取消回6→同框续写7，applied仍为6。两次短任务不代表普遍模型成功率；指导未重编或重新启动GUI。

最终原图另有明确观察：浅色客户区底部约48pt及窄右缝露出深色背景；accepted `preset-layers/preset-scroll` 高680，而 `preset-root` 自然高632。当前模板只在自然内容根设置 `theme.page`，外层viewport/承载未指定页面背景，作为责任线索而非已定根因。已登记新问题 **`2d93e70cc700482a997077f9ceed3300`**，沿实际包外应用注册归属存于统一库 `mixed-form-607405990e9c` 项目分区；所有线仍经同一hub发现。 [公开几何与原图](../../work/prototype-host-workspace-20261110/guidance-review-20261116/first-model-r28/short-page-background-observation.json)

正常短页留白本身不判缺陷。本次下一包修的是**整窗主题责任和长短内容可用性**，不把页面内容全部拉满、扩大控件或改成固定巨型面板。这是已被正常消费发现的模板易用性问题，优先于继续重复盲测、权限排列或扩粒子组件包；只有确证共享布局/绘制违约时才修共同机制。r27无损读取、r26只读、旧动效/生命周期及平台边界按原身份保留。

<a id="ordinary-workspace-viewport-theme-next"></a>
## 51. 下一完整包：普通工作区的整窗主题与长短内容承载

### 51.1 唯一目标、执行方式与现有成果

**SDK 默认 mixed-form 在客户区尺寸、内容长度和亮暗主题变化时，外层工作区与内容保持正确的背景归属，用户可读到并操作长内容末尾；公开 accepted 几何、当前选择/草稿与实际画面相符。** 修复 §50 的真实异色背景，并给默认组合留下后来者可正确使用的最小示范。允许合理的自然高度和留白，不按面积比例填满窗口，不重设计产品。

继续 §36.6 授权：原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、**gpt-6.1-sol / max** 执行，可按需委派已授权 Sol/Terra/Luna；指导独立复核后直接续发，无需用户逐轮确认。开工只需 AGENTS、ACTIVE E、当前 app-dev、§50–51及直接相关同版源。先核统一库，再原子认领 `2d93e70cc700482a997077f9ceed3300` 的实际写集；r28 已批准，无需重复同义收口或再交一次。

复用 r28 `sdk-public-r28-full-locked`、现有真实包外 Mixed Form 工作目录、公开客户端与既有输入/窗口驱动。原件为 r28 `fixed/handoff/after-continuation.png` 和 `14-final-structure.json`，指导观察在上节链接；r28最末状态为草稿7、已应用6，测试必须用私有数据，不覆盖用户项目或已冻结SDK。修复普通模板及必要共同责任，**不接管 H/W/L、不修改 skill、不新建组件包、业务状态镜像或AI运行依赖**。

### 51.2 定向归因与实施

沿 `runtime/cjgui/templates/macos_application/mixed_form/src/main.cj` 的 `MixedFormController.buildNode`，核同一主题在自然内容root、外层 `LayerHost`、scroll-row、`ScrollArea`、滚动条间隙和窗口清屏的归属。现有公共结构已有真实客户区/节点几何，先用它解释尺寸，不以截图猜硬编码偏移。已知线索：1000×680下内容984×632，外层680高；root使用`theme.page`，外层样式目前仅有grow/布局。沿同版公开样式/布局能力选择最小修法。

若是模板未给拥有整个客户区的承载层正确主题，只在该责任处补接并将简短说明放进现有模板README/相关注释，说明“自然内容”和“viewport背景”的区别；不另开规范模块。若公开声明已正确而布局/绘制不执行，用一条区分生产者/消费者的反例确定共同责任，再最小修共享文件。不得先改native默认背景来掩盖应用漏接，也不得为修亮色而写死全局白色。

禁止以固定客户区高度、强制所有滚动内容growY、覆一块与业务无关的大面板、移走状态栏、缩窗、取消滚动或删内容消除截图留白。短内容可以自然结束，剩余空间仍由正确主题绘制；长内容按真实测量滚动，不能新增虚假滚动范围。当前列表固定可见带是否合理，按其内部滚动与末尾可达验证，不把每个固定高度一律改掉。

### 51.3 验收：少量有区分力的正常连续链

1. **保全原RED，取得实际责任。** 直接复用 r28 同候选原图与结构，不再重造一套失败构建。必要时在修前正常私有实例重读本次实际尺寸/内容范围，验证责任假设；新观测准确标身份，不能把旧图当修后图。
2. **短内容与余量。** 同一个正常窗口检查约1000×680和更高的约1000×900客户区，记录工具取得的真实客户区数值。主题正确覆盖内容之外和滚动条间隙；自然内容高度、底部说明和控件不被无理由拉伸。内容不足一屏时不出现由本次修复新增的虚假可滚动距离。亮/暗至少各覆盖一种实际状态，主题切换和resize不改业务owner、草稿或applied版本；scene/frame变化可以发生，不能误作业务写入。
3. **长内容/窄窗可达。** 复用现有布局分支与内容，在实际约640×560或足以触发现有窄布局的尺寸验证真实溢出；优先不用人工加高占位。正常滚轮到内容末尾，确认最后的操作/说明可见可达，滚动量与公开几何相符；主题背景连续，输入不裁字。只做能区分短页/长页和亮暗的必要组合，不扩为全排列或像素级HIG认证。
4. **一笔受影响操作。** r28 模板已有list/table视图切换（`CjguiComposableUiCollectionViewState`），在现有表格模式做一次真实行选择，核公开行的业务resource、操作接收者、选中key、详情owner对应；按既有公开入口或人侧输入编辑一字段并Apply/Cancel其中一条，另一对象保持。此项补共享行接收方的正常窗口消费边界，不新造表格样例/协议，也不重跑全套初次模型实验。若实际发现同一组合的布局/绑定缺陷，查重认领后在本目标内修；无关问题记录后按影响排期。
5. **最后核图。** 从公开读取/操作开始，正常键鼠/AX合成事件完成窗口交互，最后查看有限几张全窗图并记录现有视觉收据。把背景连续、内容和控制可达、owner一致写清；精确标注合成输入，不能称真人、IME或VoiceOver通过。未见问题的旧部分不反复拍图。

### 51.4 同源交付、反馈与下一步

实际修改处补能防止该责任遗漏的必要针对性检查，避免为颜色常量写镜像测试。按影响完成构建、正常消费和 `git diff --check`。模板属于SDK闭包，沿既有source-lock流程导出一个最终候选，用公开创建/更新方式让真正仓库外消费者获得修复后构建运行；不能只改测试副本或覆盖旧锁包。只要没有触及公共client/核心就不重复其全部旧矩阵；如确需改共享核心，按实际差异补相应回归与兼容说明。

保留源/SDK/编译输入/运行身份和一条可复算连续链，source_fix、sdk_inclusion、consumer_verification 分别如实填。定稿本任务新结果节、主交付唯一新节、ACTIVE E单段≤600字，再 attempt→submit 到pending_review并冻结；直接回报指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，不得自批。需要归因或方案取舍时给具体反例与建议，其余独立工作继续；不因用户未回帖停住。

遵守 [容量规则](../../AGENTS.md#artifact-space-budget) 和 [验证投入](../../AGENTS.md#verification-value)：当前余量约181GiB，产出前重查；新增默认≤10GiB、峰后≥20GiB，复用当前构建目录，默认当前候选与上一可用。同target构建和桌面串行，结束按准确归属清实例/端点、回收本线冗余中间树并记空间账。保护所有用户/他线实例、已冻结原件、并行写集；不stage/commit/push/发布。旧公开发现、只读、动效、生命周期、VO、性能和全平台门不因本包重新打开。

<a id="ordinary-workspace-viewport-theme-r29-delivery"></a>
## 52. r29 普通工作区整窗主题与长短内容交付（2026-11-16）

原 r28 的 1000×680pt 同版结构与像素复算确认问题在模板的背景归属。自然页高 632pt，底缘余下 48pt 和滚动条前 6pt 缝露出窗口清屏。现由占满客户区的 `preset-scroll-row` 使用主题页色，自然内容沿既有视口测量。模板说明与指向此责任的定向回归随 SDK 导出。 [原观察与修复](../../work/prototype-public-observation-20261114/r29-ordinary-workspace-theme/REPORT.md#背景归属)

同一包外客户区实测 1000×680pt 浅色、1000×853pt 暗色，两处自然短页偏移均为 0，留白与右缝连为同一主题表面。约 900pt 的加高请求实际得到 853pt。640×560pt 暗色窄窗自然高 974pt，外层滚到 414pt，第 30 张卡片经内层 300pt 列表滚到末端后可达，底部说明和版本栏可见，打印任务与份数完整显示。窗口变化期间 A、B 字段与业务版本读回一致。 [实窗证据与复算](../../work/prototype-public-observation-20261114/r29-ordinary-workspace-theme/receipts/verified.json) · [视觉收据](../../work/prototype-public-observation-20261114/r29-ordinary-workspace-theme/receipts/visual-finished.json)

使用同一应用自带客户端挂载现有表格。AXPress 选中 B，行的业务资源为 `6302`，选择接收资源为集合 `6200`，选中键为 `data:cardB`。详情份数归 B，经公开入口编辑后应用为 5，A 的 9 个字段逐项一致。最终 SDK `cf774102…` 与包外签名运行件 `09263c70…` 已核身份，锁输入相对 r28 仅变更 3 项。实际输入范围为合成鼠标、AX 与公开写入。物理键鼠、IME、VoiceOver、性能和其它平台待验。 [应用与构建](../../work/prototype-public-observation-20261114/r29-ordinary-workspace-theme/sdk-build-identity.json) · [最终画面](../../work/prototype-public-observation-20261114/r29-ordinary-workspace-theme/receipts/table-dark-detail.png) · [空间账](../../work/prototype-public-observation-20261114/r29-ordinary-workspace-theme/space-account.json)

反馈 `2d93e70cc700482a997077f9ceed3300` 已提交 `66c89f5653344f37a13c384f233c659a`，状态为 `pending_review`，实修失败累计 0。 [集中报告](../../work/prototype-public-observation-20261114/r29-ordinary-workspace-theme/REPORT.md) · [提交回执](../../work/prototype-public-observation-20261114/r29-ordinary-workspace-theme/feedback/submit-result.json)


<a id="ordinary-workspace-theme-r29-approved"></a>
## 53. r29 独立批准与正常输入接续（2026-11-16）

`2d93e70cc700482a997077f9ceed3300` submission `66c89f5653344f37a13c384f233c659a` 经 review `77b99f209d764d7086a49f66a1336fb4` 批准为 **completed**，实修失败0。三个责任文件的增量仅为整窗背景接线、同版说明和针对性回归；自然内容、滚动范围与owner未另造。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261116/workspace-theme-r29/REVIEW.md)

指导核冻结源码3/证据170、新旧SDK各680、包外源483/准备465/配置2/native2，均匹配；签名运行件 `09263c70…` 与严格验签通过。阅读测试和原日志（1 passed/62 skipped），独立复算原始几何、像素及表格owner链，实际查看五张最终原图，未重新构建或打开GUI。短页偏移0、自然余量保留；窄窗974−560=414、内列表1740−300=1440，第30项及状态可见。真实AXPress表格B→公开草稿/Apply=5、A九项保留，补齐了r28表格实际消费这一边界。SDK `cf774102…` 与r28 `1f7b488a…` 沿各自身份保留。

下一步依[设计导航的系统输入入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)打磨正常输入，而非继续增加样例或重复布局验收。当前反馈 `25f7027d…` 明确属Windows菜单后焦点，由W线执行；`f7130c8c…`/`46646e70…`仍是旧AX失活/焦点计数观察，不能无新反例假定同因。已有模板README把Enter/Esc组字、owner与候选/UTF-16状态归属分开，但此前E正常消费主要是合成Unicode或AX，尚不足以证明真实系统IME。下节补一条有区分力的普通链，不重启已暂停旧执行线，也不自研输入法。

<a id="ordinary-ime-public-continuation-next"></a>
## 54. 下一完整包：普通系统输入法与公开操作连续接续

### 54.1 唯一目标与复用

**同一正常macOS应用里，用户通过系统输入法编辑实际单行字段，模型通过公开入口读取和操作同一owner，双方连续接续不丢字、不串对象、不因Return/Esc或正常刷新而失活。** 本包补真实系统组字消费证据并修复其实际障碍；不是完整IME认证、编辑器迁移或新输入法项目。继续§36.6的原Sol6.1/max执行线程及按需Sol/Terra/Luna委派；完成直接回报指导，不等用户逐轮确认。

开工读AGENTS、ACTIVE E、当前app-dev、§53–54。查询统一库相关输入问题与实际认领；旧问题有同一反例就复用，尚未发现缺陷不凭空立“缺陷”。复用r29最终SDK、现有真正包外Mixed Form工作目录、公开client和既有系统事件驱动。基线与必要原件保留，旧SDK不原位覆盖；用户项目/实例、H/W/L写集不动。不要另开新应用或按阶段复制整套target。

首选已有普通手写 `jobName` 与同owner生成详情，沿现有节点/字段/动作发现身份。无需重复陌生模型盲测，执行者可以按公开返回操作；仍保持先公开读取，最后画面核对。现有 `composition_check.cj` 检查的是组件/命令组合，并非系统IME，不得用名称相同把它当本包验收。

### 54.2 先确认系统路径和既有契约

复用模板README中“单行Return与组字Enter/Esc、domain草稿/应用值、原生选区/候选归属”和当前 `composable_ui_window.cj`、`runtime_renderer_session.cj`、macOS `cjgui_internal_renderer.m`、已有输入会话与测试。源端已有能力先接通；通用归因不明时按[现有参考入口](../plans/DESIGN_INTENT_INDEX.md#本地开源实现参考)对照AppKit文本协议/Flutter系统文字桥的状态与测试，参考只读，不引入其依赖。不能从符号存在或同名composition测试宣称系统链已通。

在自有窗口记录当前输入源及可用的已安装系统输入源，优先自带简体拼音。用电脑操作工具/合成**按键码**实际让系统输入法组字和选择候选；输入最终汉字的Unicode注入、AXValue、粘贴、直接调用setMarkedText或假IME，只能证明各自路径，不能替代这条链。需要临时切源时保全原状态并在结束恢复，不装第三方输入法、不改长期系统配置、不改锁屏策略。前台与其它执行者串行，用户接手时停止前台操作，独立分析继续。

先做一个短的输入源可用性检查；如真实系统链无法触发，区分输入源未进入、工具事件未投递和框架代理不消费，不靠反复切换/强制聚焦/重启刷绿。已有原生观测不足时允许按需加最小可关闭的观测，关联系统marked/commit/cancel与实际node/owner/版本；不增加第二份状态权威或常驻高频日志。源码调用/夹具只能补定位证据，正常窗口的系统事实仍需单列。若工具侧无法取得真实IME，保留准确边界，完成独立的Return与公开接续部分并给指导可区分的下一步，不耗数小时制造替代证据。

### 54.3 一条有区分力的正常连续链

1. **基线与Return接续。** 从descriptor、公开概览/结构/定向读定位一个可写文字字段、owner及另一对象，记录独立预期字节。普通键盘输入一段短ASCII，单行Return后不重新聚焦继续键入，读回无多余换行、焦点可续、草稿与applied符合既有契约。另一对象保持。无需重测全部Home/End/导航矩阵。
2. **真实组字提交与取消。** 在同一个正常字段通过真实系统输入法产生候选/marked阶段，至少一次确认提交中文、一次Esc取消后继续键入。输入目标预先定为可核对的短中文加ASCII，不从最终owner反算期望。记录实际输入源、送入方式以及系统marked/commit/cancel的可核事实；候选确认的Enter不得误当业务Apply或普通字段换行。草稿/已应用/字段版本按现有声明判断，先明确暂态属于哪一层，不把候选文字误称已提交业务值。
3. **读取不干扰与公开接续。** 在一段已确认的组字中做一次普通公开读取，核读取不改变owner、终止候选或触发意外滚动；不新增每帧采集。组字正常结束后，从新读回版本做一次公开修改及Apply或Cancel，再在原输入框正常续写一次，精确读回中文/ASCII和版本，另一对象保持。不靠换焦点、重投同字符或sleep修复原失败。原合成Unicode链可作对照，不混称真实系统输入法。
4. **同owner第二投影。** 复用现有“切到生成详情”入口，补一段最短的真实组字/提交和同owner读回，确认普通与生成字段消费相同输入责任；不要另开多窗或迁移完整阅读器。如果同版既有正常系统证据已覆盖这一路，可核身份复用。最后才核受影响画面中的候选/插入点、提交文字、选择对象和状态；如没有取得候选位置事实就明确未验，不把最终汉字截图等同于候选几何通过。

输入事件源须写清“系统合成键码驱动真实系统输入法”“直接Unicode”“AX动作”“公开写入”，不能统称真人或物理键盘。UTF-16原生范围与UTF-8公开正文分别按实际契约处理；只在本次确有范围操作时补必要换算反例，不新建位置测试矩阵。

### 54.4 修复、交付和反馈收口

发现可复现缺陷后，先保全最小RED并原子认领实际责任写集，再修框架共同输入/平台桥或应用漏接，不能在模板复制另一个IME/焦点状态机。原始反例→最小修复→同版正常连续消费即可。外部写与正在组字若确有冲突，先读取已定义的接受/拒绝与旧身份失效契约，不能按运行结果临时选择“接受也算过/拒绝也算过”；未明重大输入/FFI风险交指导给取舍，其余独立工作继续。旧AX失活与本次失败无证据不合并，W/H/L平台消费仍归其线。

没有生产改动时复用r29包和二进制，不为轮号导新包；取得的新证据如实补到本任务/相关既有反馈，不为凑数量创造缺陷。若生产改动，按影响跑相关构建、定向回归、必要公共/受保护声明检查和diff检查；包含共享/模板输入的改动沿既有锁流程导出一个最终候选，真实包外消费者重建复验该链。预编辑源、编译输入、SDK与运行件身份对应，诊断若改变生产候选须标明并收束，不让观测开销或工具对焦成为修复条件。

定稿同一任务新结果节、主交付唯一新节、ACTIVE E单段≤600字，分别写source_fix/sdk_inclusion/consumer_verification与失败累计。新增修复提交pending_review并冻结后直接回报指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，不自批、不再问用户是否继续。仅验证包按准确通过/未证范围交付，不称完整IME或成熟首版完成。

遵守[容量规则](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：产出前重查当前约180GiB余量；默认新增≤10GiB、峰后≥20GiB。复用一套包外工作目录和当前/上一候选，同target/桌面串行，必要输入取证短时限量。finally恢复输入源、按精确身份清自有实例/端点并记空间账，保留关键失败原件；不清用户和他线资源。不stage/commit/push/发布、不改skill、不重跑旧动效、布局、VO、GiB或全平台矩阵。

<a id="ordinary-ime-public-continuation-r30-delivery"></a>
## 55. r30 普通系统组字、公开选区与接续交付（2026-11-16）

用系统简体拼音和 ABC 的合成按键码在实际包外 Mixed Form 核对手写 Return 后续写、组字中一次公开读、Space 选“你好”、Esc 取消及组字 Return 写入 `ni`。当新场景接受公开修改与 Apply 后，同一手写焦点续写得到“复核你好s”。现有生成详情用真实系统候选编号 1 继续写入同一个 A owner，B 九字段逐项一致。候选图、提交图与实际原生首矩形和公开读回对应。 [验证与复算](../../work/prototype-public-observation-20261114/r30-ordinary-ime-continuation/REPORT.md) · [视觉收据](../../work/prototype-public-observation-20261114/r30-ordinary-ime-continuation/fixed/receipts/visual-finished.json)

新反馈 `52d3f2b35380467d9e6aad63ebd227a2` 的原生插入点 7、公开 5 反例保留。共同窗口只在源字段组字成功结算且绑定和焦点仍匹配时发布终态选区。修后手写确认读回 9，组字 Return 后为 11，生成确认的原生、公开与预声明终点均为 6。锁输入仅一项变化，最终 macOS full SDK `41df33bc…`、包外签名 `6c2fbe2e…` 已验身份。 [修后选区](../../work/prototype-public-observation-20261114/r30-ordinary-ime-continuation/fixed/receipts/green-caret-comparison.json) · [同源构建](../../work/prototype-public-observation-20261114/r30-ordinary-ime-continuation/sdk-build-identity.json)

更快的时序先收到公开 Apply 回执，首键已到原生宿主时还持旧场景。原键与新场景接受后的另一键均未写入，owner 安全，持续输入恢复留为 `a69e07da3e404e6fa590c78a1a6627d8`。现有证据支持单列故障，待区分单行恢复误入多行凭据分支、候选新投影被旧恢复请求打断，以及应如何结算早到键。组字选区修复已提交 `9f85f9f199434df1995b644bc4a8ce65` 至 `pending_review`，实修失败累计 0。三次私有运行已退场并恢复输入源。物理键鼠、真人、VoiceOver、性能与其它平台待验。 [快速交错观察](../../work/prototype-public-observation-20261114/r30-ordinary-ime-continuation/feedback/fast-resume-observation.json) · [提交回执](../../work/prototype-public-observation-20261114/r30-ordinary-ime-continuation/feedback/submit-result.json) · [空间账](../../work/prototype-public-observation-20261114/r30-ordinary-ime-continuation/space-account.json)


<a id="ordinary-ime-r30-guidance-approved"></a>
## 56. r30 独立批准与剩余接续故障（2026-11-16）

组字终态选区 `52d3f2b35380467d9e6aad63ebd227a2` submission `9f85f9f199434df1995b644bc4a8ce65` 经独立 review `10fc8c7686e24a52bb1f7cac7b1eec1c` 批准 **completed**，失败累计0。核源码1/证据311、两SDK各680、包外源483/准备465/生成清单2/native2全部匹配，签名件 `6c2fbe2e…` 严格验签通过。源码的settle只在decision.accepted时返回true，新发布还受同绑定/焦点/节点限制；拒绝和marked相对选区未纳入该发布。原始选区RED为7:7对5:5，GREEN为6:6一致；不同正文按各自预声明预期复算。实际查看候选裁图和提交图，未重新build或启动GUI。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261116/system-ime-r30/REVIEW.md) · [身份/复算](../../work/prototype-host-workspace-20261110/guidance-review-20261116/system-ime-r30/audit.json)

**§54整体连续接续还未完成。** `a69e07da3e404e6fa590c78a1a6627d8` 当前unclaimed，属于实际包外应用分区 `mixed-form-607405990e9c`。公开Apply后第一键7到旧scene31被拒，新scene56接受后另一键8仍被拒，原生caret4:4、公开12:12，owner保旧。顺序对照“复核你好s”通过只能证明新投影先接受这一条链，不能替代快速交错；r29附加probe没有命中旧scene时序，也不作为反证。下一包修此故障，保留本轮真实系统IME结果，不恢复旧大矩阵。

<a id="ordinary-input-recovery-next"></a>
## 57. 下一完整包：公开改值交错后原输入框自动恢复

### 57.1 唯一目标与工作边界

**公开操作更新当前owner后，旧场景输入即使依法被拒，框架也应依据最新接受场景和owner自动恢复同一原生输入代理，使下一笔正常输入可准确写入同一字段，公开选区与原生一致；不需要应用或用户换焦点、重启或补发字符。** 这是§54剩余目标的连续续修，不是另开IME项目。本包不要求凭空重放无法证明安全的旧按键，也不把旧键被拒称为无损输入。

按§36.6持续授权，由原执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT‑6.1 Sol/max执行；可按需委派6.1 Sol、6.1 Terra、Luna，档位随任务，明确写集与构建/桌面串行。完成直接回报指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，不等用户再次转发或确认。开工读AGENTS、ACTIVE E、当前app-dev、§55–57及上述issue；原子认领实际责任源码与测试，处理他线认领冲突，不能覆盖H/W/L的共同源码变更。`52d3f2b3`已批准结果不重新认领返工，除非出现新证据。

复用r30锁定SDK `41df33bc…`、真实包外Mixed Form工作目录、系统按键驱动、公开client与现有input-session/proxy恢复机制。已确认的正常手写/生成owner、系统输入法、布局和表格链作基线，不能在应用中加重试、焦点或选区权威。应用发现/状态/动作仍走公开入口，内部观测只定位根因，截图最后核对。Mac为本次运行证据，H/W/L接入各属其线。

### 57.2 已知事实、责任入口与最小区分实验

原件在 `work/prototype-public-observation-20261114/r30-ordinary-ime-continuation/`，重点 `feedback/fast-resume-observation.json`、`fixed/runtime/app.log`、receipts 43/46/91/92/95/100及顺序对照116/118。第一笔kind51在scene31、下一笔kind51在scene56，业务都不变。尚缺这两次的具名拒绝及恢复终态，不能凭猜测直接宣布根因。

源码入口以当前行号为准：`composable_ui_window.cj` 的 `recoverRefusedRangeTextProxy` 附近（当前21423/21453/21519/21562）、`requestRefresh`（4274附近）及正常代理恢复（26649附近）；`text_session.cj` 的校准、source selection rebase、恢复回执。已见两项需区分的机制：

- 普通单行恢复可能进入installed-range arm分支，而正常路径明确只对MULTILINE使用该凭据；arm失败发生在代理恢复/confirm之前，可能保留锁。
- 恢复发现旧场景时重复requestRefresh可cancelPreparedCandidate；有界次数可能在新候选被反复打断期间耗尽，之后恢复意图/锁仍存在。框架已有匹配待处理候选检查，应先查是否可复用，不另造调度器。

先保留r30原RED，做一对具有相同初态、只改变早键在新场景接受前/后的实验。允许最小、限量、可关闭的观测，把原生事件序号、node/resource/binding、owner/scene版本、具名拒绝、恢复attempt/arm结果、候选取消原因与恢复回执关联起来。优先现有观测和可控测试排程，不能靠毫秒sleep反复碰时序。诊断probe若键已到新场景，明确不命中RED。若一个机制被排除就停止为它加日志；必要时参考现有本地实现的恢复/事件归属，参考只读，不引入依赖。

**早到键的判据开工先固定。** 现有绑定/版本/范围证明不足时，保持具名拒绝、owner不变与完整事件记录；只允许使用既有可证明的重基契约，不能把旧范围套到新版正文、清锁冒充恢复、重新发送同键或建立无界队列。若要改变早到键接受策略，先给可区分证据与契约理由，不能修后选择“接受或拒绝都算过”。本包必须修复的是已接受新场景后的持续拒绝。无法无损接纳第一键这一限制要继续明示，不能借本包批准宣称快速交错零丢字。

### 57.3 修复与必要验收

1. 从命中的反例做最小责任修复，普通单行与多行installed-range凭据按已声明能力分流；只有匹配最新owner正文/版本、正确节点及原生安装回执后才解除恢复门。不得只增加重试次数、清pending、关版本校验或放宽scene身份。若实证为候选取消，修恢复与候选结算的协作，保留真实新请求仍能取消旧候选的语义。
2. 补能区分修前/修后的定向反例：普通单行恢复后的下一笔输入；若改到候选调度则补在途候选结算；受影响的多行凭据路径至少一个原有正控。拒绝的原键不写owner，后续新键只写一次，过期绑定/目标不能串写。只跑受影响过滤及必要构建，不重跑全部输入/VO/平台矩阵。
3. 同一真正包外消费者、同一原焦点复验公开改值+Apply→旧场景早键→新场景接受/恢复→另一新键。必须证明命中旧场景以及自动恢复；观察结算可以等待条件，不能用额外固定延时、refocus、resize、点击或重投来促成恢复。新键精确追加到已声明预期位置，draft/applied/版本正确，B九字段保持；公开UTF-16选区与原生相符。先定独立预期字符串，不从owner结果生成答案。
4. 用修后同源包补一段原r30正常系统拼音确认与Esc取消/公开读取的受影响短链，确认成功终态选区不退回；普通与同owner生成详情都正常。若此次修复只影响普通代理，生成侧采用最短正控，不复制整条长验证。最后看受影响画面和焦点/文字，仍明确合成系统键码、AX查询与物理真人的区别。

若无法命中实际RED，或问题属于尚不明确的FFI/并发/归属风险，保留原件并回指导具体假设与下一可区分实验，不猜第四次修复；独立工作继续。新发现仍走统一反馈，相关正常使用障碍可在本目标内修；无关功能不得扩包。

### 57.4 同源交付、反馈与收尾

共同源码改动按既有source-lock导出一个最终macOS候选，核锁增量与并行来源，真正包外消费者从同包重建并跑上面链；源码、准备输入、native归档、SDK、运行件对应。临时观测是否保留、默认是否关闭如实记录，修复不能依赖日志开关。沿用应用工作目录和当前/上一可用候选，不按尝试复制整套构建。

定稿本任务唯一结果节、交付报告唯一新节和ACTIVE E≤600字。反馈 `a69e07da…` 分别写source_fix/sdk_inclusion/consumer_verification和第一键/平台未验边界，保留历史失败累计，完成自验后submit pending_review，冻结后直接回报指导；不自批，不为同义收尾再等待一轮。若仅部分修复，清楚列出剩余门，不称§54整体完成。

遵守[容量规则](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：大产出前重查当前约180GiB余量，默认新增≤10GiB、峰后≥20GiB；日志短时限量、同target构建串行、前台不与其它线争用。finally恢复原输入源并按准确身份关闭自有实例/端点，保留必要RED/GREEN和空间账；不删他线/用户数据，不stage/commit/push/发布，不改skill，不重跑旧动效/全尺寸/GiB矩阵。

<a id="ordinary-input-recovery-r31-delivery"></a>
## 58. r31 公开 Apply 后同焦点恢复（2026-11-16）

包外原签名件重现 `j` 到旧场景4以 `owner_version_moved` 拒绝，场景5接受“新稿”后，原焦点 `s` 仍被 `recalibration_required` 拒绝。相同初态的顺序对照在场景接受后送两键，读回“新稿js” v4。诊断版观察到早键后旧场景三次耗尽，重复刷新取消在途候选。场景接受后，另一笔拒绝引发的恢复误走多行 arm，实际三次返回 `scene_stale`。 [原件与关联复算](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/verification/causal-trials.json) · [诊断轨迹](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/diagnostic/runtime/app.log)

共同窗口恢复意图绑定到节点与绑定代次，普通单行复用匹配的准备成果，待当前 owner 投影接受后恢复原生代理及精确选区，再确认会话回执。多行继续使用 installed-range 凭据。最终签名件的 `j`（3602）在旧场景6同样被具名拒绝。候选9在18个等待观测里身份与请求世代一致，恢复次数为0。场景7接受“新稿”后首个尝试恢复并确认 2:2，原焦点的 `s`（3603）仅写一次，A 草稿“新稿s” v3、已应用“新稿” v2，B 九字段一致。终态公开/原生选区 3:3。既有多行正控和会话定向用例通过。 [修后连续操作](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/fixed/receipts/recovery.json) · [源码差异](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/verification/r31-source.patch) · [多行正控](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/verification/multiline-control.log)

同一包手写系统拼音提交为“新稿s你好”并确认 5:5，期间公开读到原草稿，Esc 取消下一段。生成详情仍写同一 A，提交得到“新稿s你好你好”，公开/原生 7:7，已检视窗口。四个临时进程和端点均退场，输入源恢复。正式 full SDK `e6bd5466…` 与签名件 `27659a38…` 对应。问题 `a69e07da3e404e6fa590c78a1a6627d8` 交独立复核。早到键需重新输入，物理键盘、VoiceOver、性能与其它平台待验。 [集中交付](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/REPORT.md) · [反馈回执](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/feedback/submit-result.json) · [冻结原件](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/frozen-files.json)


<a id="ordinary-proxy-r31-guidance-approved"></a>
## 59. r31 独立批准与下一取舍（2026-11-16）

`a69e07da3e404e6fa590c78a1a6627d8` submission `cbf8871102404134a860da6b23380581` 经review `1a6fd991aa14493f8b01e04db21d7fcb`批准 **completed**，失败累计0。§57所指持续拒绝已在正常包外应用修复；第一次早到键仍需重新输入，不等于快速交错无损。

独立核源码1/证据151、两SDK各680、包外483源/465准备/2配置/2native均匹配，链接与签名 `27659a38…`实物匹配、严格验签通过。读责任代码、驱动及原始轨迹，复算原件四组时序并额外重新解码23份公开owner回包。旧景j具名拒绝；修后candidate9/request6保持至scene7，恢复回执确认后同焦点s仅写一次，新稿s v3/appliedv2，两端选区3:3。系统拼音/Esc及同owner生成正控保留，两图实看。指导未重编或启动GUI。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261116/proxy-recovery-r31/REVIEW.md) · [身份与复算](../../work/prototype-host-workspace-20261110/guidance-review-20261116/proxy-recovery-r31/audit.json)

候选永不结算/持续owner更新后的收敛、零代次事件跨换绑及完整多行窗口恢复未专门覆盖，没有本轮实证不追加无终点矩阵。下一包依据[首版普通性能/资源范围](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version)，处理当前同源消费者的空闲收敛与公开读取成本；历史 `46646e70` 仅混合Tab/焦点/输入的accepted102→329，未证忙循环。`f7130c8c`旧AX失活不与本轮自动合并；W菜单和资源、H/L平台不接管。

<a id="ordinary-idle-public-read-next"></a>
## 60. 下一完整包：普通交互后空闲收敛与公开只读成本

### 60.1 唯一目标

**同一正常macOS包外应用完成短交互后应进入可解释的低成本空闲；模型通过公开入口读取当前内容不得改变业务/场景或引发持续重建。** 用一组小而固定的真实负载核查并修复实际多余工作，形成可复用的普通负载基线。不是大渲染优化工程，不以增加样例/日志代替交付，也不承诺全框架性能或重新开启16/32ms/光子级门。

继续§36.6原Sol6.1/max线程，按需Sol/Terra/Luna协作；完成直接回报指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，由指导复核后续发。开工只读AGENTS、ACTIVE E、当前app-dev、§58–60和相关反馈。当前公开库的 `46646e70eb51458c9054e898748ed496` 为unclaimed/legacy待核查；先读原件并用history_review写清历史不足、本轮限定当前同源负载的验收，再认领窄实际写集。旧事件里的“尚未授权修复”是当时事实，本节已授权本目标内确认的修复；认领不覆盖他线。

复用r31 SDK `e6bd5466…`、现有真正包外Mixed Form与公开client、共同窗口/事务/accepted计数、native呈现与既有资源观测。先识别实际依赖及运行件。原有列表/表格/输入/公开Apply足够，不新建应用、不打开粒子或额外演示动画。沿[共同源码入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)找责任与既有测试，通用机制不明再查只读本地参考；不引外部框架依赖。

### 60.2 先固定负载与判据，再测量

先在本任务的新结果节或既有证据README记录机器/系统、实际客户区、应用/SDK身份、日志开关、计数来源和采样时间。优先生产默认日志关闭的正常运行。公开读取和AX/系统采样有开销，要分开标注；不让取证工具反过来制造刷新，再据此判应用忙循环。

同一实例做以下短序列，默认每个稳定观察段20秒，轮末内存以同位置同状态采样；每段允许至多2秒结算当前已知事务，完整时间线保留，未结算不能删掉该段改称空闲：

1. **初始无业务动作的空闲。** 完成正常首屏后暂停所有模型轮询/桌面探针，只取起止快照及低频系统进程CPU/RSS。记录是否有焦点与光标闪烁。
2. **普通编辑后的空闲。** 实际键入短ASCII并Apply，公开一次读回精确owner；停止输入，保持原焦点观察。区分光标的paint/present与场景build/layout/accepted，不能要求合法光标零呈现，也不能用关掉光标作为修复。
3. **同状态下的公开只读。** 按已发现的真实window/owner，用随包客户端每秒一次有限定向context/interaction读取，20次固定读请求，明确每次实际协议帧数；不调用全量巨型get做无关压测。核owner正文/版本、焦点/选择、结构版本和接受场景不因读取改变，再停读观察同样空闲。快照中的时间/观测计数变化不算业务写入。
4. **五轮相同短活动与轮末收敛。** 复用现有UI选择A/B、同一字段输入/Apply或Cancel、一次公开编辑和一次现有列表滚动，每轮结束回同一A记录、同一视口/焦点。每轮精确读回A/B与操作结果，记录轮末内存/可用原生资源计数和空闲accepted；不重测全部输入法/表格/尺寸门。只在发现相关回归时补那一段。

默认CPU预算：稳定无业务活动段按**进程累计CPU时间差/墙钟秒、单核100%**计算均值≤5%，同时保留样本与外部系统干扰；公开只读段单列CPU成本和每次响应延迟，不冒称native/present延迟或少样本p95。稳定静置不应继续生成业务/布局accepted或不断取代同基线候选；合法动画/光标/系统暴露重绘须按实际责任说明。内存先完成一轮固定预热，后续同端点相对预热后的预算为增加不超过 `max(32 MiB, 20%)`，同时检查各轮趋势及静置是否收敛；一次缓存填充不等于泄漏，五轮不增长也不等于长驻已证。预算必须在采样前固定，异常时归因或如实未过，不事后放宽、删慢样本或缩短真实负载刷绿。

CPU/内存系统采样采用既有轻量工具；应用计数优先公开现有诊断和既有统计。缺一个关键计数才补最少、可关闭、无状态写入的观测，不能为此新建诊断框架/常驻服务/第二套状态。先确认build、layout、native accepted、present和owner计数含义，单个accepted差值不直接判性能。若仪器不可用，明示对应未证，不用日志行数或截图帧数冒充。

### 60.3 实际问题才修到责任层

若当前存在重复请求、只读副作用、非必要全量投影/布局或资源持续增长，保存首次异常及同初态对照、原子认领实际源文件，沿应用声明→共同窗口/候选→native找最短责任链。不能靠sleep、限帧、屏蔽刷新、关掉功能、减小内容或跳过状态核对来达标；保留人和公开操作的真实更新。先修会改变本负载结论的主导问题，不直接扩成脏矩形、partial present、GPU管线或大型缓存工程。

没有新反例时不改已批准r30/r31输入。若异常指向新input recovery，按同issue追加证据及必要reopen，不偷偷覆盖旧验收。确认同历史46646e70机制才把修复回接它；不同机制新立或关联，旧混合序列不能充当因果RED。若当前同源负载正常，记录“当前未复现/无需本轮源码修复”，历史102→329成因仍未知，不说历史bug已修。认领核查的完成只覆盖其明确限定验收，证据不足项继续留开。

修复验证采用最小RED→修后同负载→受影响正常链，沿既有构建/定向测试；无需每补丁重跑整套。若生产变更，统一锁一个最终SDK，真正包外消费者从该包重建并复验受影响序列；否则复用r31包/运行件，不为轮号重导。先公开读懂和操作，最后按需核少量受影响画面；无可见变化不为新增截图重跑视觉矩阵。输出应能说明“解决了什么实际多余工作/无界增长”或“排除了哪个当前缺陷”，不是只交付统计数字。

### 60.4 反馈、交付与收尾

本任务追加唯一结果节、主交付唯一新节、ACTIVE E≤600字。保留原始采样、动作/版本、构建源/SDK/运行身份、预算及结果、反馈ID和准确未验边界，分别写source_fix/sdk_inclusion/consumer_verification。完成自验后提交pending_review，不自批；直接向指导回报，不要求用户确认或同义收尾。未发现缺陷可以按限定核查结果交付，不强行造修复或把全部历史未证改绿。

遵守[空间规则](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)：开工/大产出前重查余量（当前约180GiB），新增默认≤10GiB且峰后≥20GiB；复用同一包外构建、同target串行、桌面协调，日志有界且必要短录。保留当前/上一可用候选及关键原件，不复制整套旧树；finally关闭自有实例/端点，恢复临时系统状态并写空间账。不stage/commit/push/发布，不改skill，不接管W/H/L、不重跑GiB/VO/动效/全平台。

<a id="ordinary-idle-public-read-r32"></a>
## 61. r32 普通空闲和公开只读基线（2026-11-16）

沿用 r31 包外签名件 `27659a38…` 和 SDK `e6bd5466…`。默认观测中首屏、原焦点 Apply 后、停读和各轮同端点 20 秒的单核进程 CPU 均为 0.13%–0.99%，通过 5% 预算。首个有焦点段完整保留 8→28 的接受增长，另用同包诊断观测到 20 次交互绘制在约 160 ms 内完成，无 build/layout 或新候选。之后有焦点稳定段提交帧继续随光标增加，场景接受不动。 [全段读回](../../work/prototype-public-observation-20261114/r32-ordinary-idle-public-read/results.json) · [默认原日志](../../work/prototype-public-observation-20261114/r32-ordinary-idle-public-read/default/app.log)

定向 context/interaction 各 10 个请求，每次各一条请求及响应帧。读前、每次相关回包和读后复核 owner、焦点 5:5、公开结构与接受场景成立。单核 CPU 1.536%，本机往返总体范围 1.44–5.71 ms。预热后五轮 RSS 逐轮小幅增长，轮末最高 +3.59 MiB，相对 32 MiB 预算。A/B 各九字段按实际输入、还原和公开编辑逐项复算，回同一 A、原视口与焦点。 [20 个读原件](../../work/prototype-public-observation-20261114/r32-ordinary-idle-public-read/default/trials/public_read.json) · [轮次原件](../../work/prototype-public-observation-20261114/r32-ordinary-idle-public-read/default/trials/actions.jsonl)

历史 `46646e70eb51458c9054e898748ed496` 限定于本轮默认负载核查，102→329 的旧成因仍未知。启用诊断后另见 `unchanged` 终态的进度查询报 `invalid_window_progress`，独立记录 `f644d335295944b3b5666a13ed1ee1d2`。另一次诊断端点显示未结算，外层 owner-turn 导出不全，均保留原件。生产与 SDK 复用，两次私有运行正常关闭并恢复输入源。长驻、物理键盘、VoiceOver 与其它平台待验。 [集中交付](../../work/prototype-public-observation-20261114/r32-ordinary-idle-public-read/README.md) · [反馈提交](../../work/prototype-public-observation-20261114/r32-ordinary-idle-public-read/feedback/submit-result.json) · [冻结](../../work/prototype-public-observation-20261114/r32-ordinary-idle-public-read/frozen-files.json)

<a id="ordinary-idle-r32-guidance-approved"></a>
## 62. r32 独立批准与诊断缺口分开接续（2026-11-16）

`46646e70…` submission `e4d672c39296446699a9a959ebf62132` 经 review `18a642da94fe423689736e4c1ad60676` 批准 completed，失败累计0，**仅覆盖认领时限定的当前普通负载核查**。指导核冻结1/证据72/提交归档15、复用SDK680和签名件，严格验签通过；从原始累计计数和125/3时基复算13段，重新解码59份owner、46份interaction、39份progress回包，预热及五轮动作/版本核对一致。默认无业务CPU 0.134%–0.990%、读段1.536%，五轮末RSS最高+3.59MiB/预算32MiB。未重build或运行GUI。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261116/idle-public-read-r32/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261116/idle-public-read-r32/audit.json)

首个有焦点20秒段含8→28的短接受过渡，不能称整段零接受；约160ms的内部交互归因来自另一个同版诊断实例，默认实例原日志只提供同型短帧簇。后续默认段接受场景稳定。五轮RSS端点小幅单调增加，不证明长驻无泄漏；历史102→329仍未归因。

`f644d335…` 已复核为结果域缺口：窗口能写 `unchanged/cancelled`，transport校验只接纳 `none/accepted/rejected`；真实unchanged后出现具名错误。另一次成功回包中的 `interaction_paint_scene_stale` 跨2秒观察及后续20秒保留，不能随上述修复算结算通过；外层导出不完整不足以归因其CPU。下面§63为完整下一包，继续原执行线程，不等用户再确认。

<a id="window-progress-readability-next"></a>
## 63. 下一完整包：正常交互后的公共进度真实可读

### 63.1 唯一目标、复用和授权

**同一正常 macOS 应用在接受、拒绝、无变化和取消刷新后，模型能通过公开入口读到真实的窗口进度；正常输入能继续，未完成工作与失败终态不会被误报或靠清状态掩盖。** 本包修复已复现的合法结果拒绝，并对同轮残留的 `interaction_paint_scene_stale` 作有区分力的归因、必要修复和消费验证，推进共同公开契约的可靠性。它不是新建诊断系统或重做性能工程。

按§36.6持续授权，复用执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`，GPT‑6.1 Sol/max；可按实际需要委派6.1 Sol、6.1 Terra、Luna，档位和数量按任务，写集明确，同target和桌面串行。完成直接回报指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，由指导独立复核并续发，不问用户是否继续、不另建侧栏执行线程。

开工读AGENTS、ACTIVE E、当前app-dev、§61–63和统一库 `f644d335295944b3b5666a13ed1ee1d2`。先查相关反馈/活跃认领，原子认领真实责任文件；共享transport及window如与其它线重叠，按现有交接规则协调，不覆盖或私改库。复用r31 full SDK `e6bd5466…`、签名件 `27659a38…`、真正包外 Mixed Form、现有公开客户端、r32驱动与原始数据。使用同一可复用构建目录，不按轮次复制整套消费者。r30/r31输入批准结果及r32普通负载作为基线，H/W/L仍各归其线。

### 63.2 修复合法结果被公开接口拒绝

原RED是r32的 `cost-control/progress-unchanged-probe.json` 和 `progress-unchanged-correlation.json`：同字段尾点击后第六次进度请求返回 `invalid_window_progress`，前一个实际终态是unchanged，owner不变。它与源码结果域不一致吻合，但一条通用ERROR也可能来自其它字段，必须有下列定向因果反例，不能只改字符串后猜已修。

责任入口（行号以当前源为准）：

- `composable_ui_window.cj::beginWorkloadAttempt/finalizeWorkloadAttempt`（约8272、8300–38），生产者实际可写五值 `none/accepted/rejected/unchanged/cancelled`；窗口进度约10463–75发布，关闭观测或native不可用时保持既有none语义。
- `shared_operation_contract.cj::CjguiSharedOperationWindowWorkload`（约621–671）保存并编码结果；`shared_operation_transport.cj::windowProgressPayload`（约4220–83，结果校验4270–72）当前只接纳前三值。无目标与指定窗口入口共用它；Python当前为通用行解析，不是已知拒绝责任。
- 现有 `shared_operation_contract_test.cj` 约917–962仅有普通enabled正控，复用其fixture与真实transport路径补反例，不另造假协议服务。

先以一个其余事实完全合法的progress逐个验证五值；修前unchanged/cancelled必须被错误拒绝，修后以WINDOW_PROGRESS**原样返回**。未知字符串、非法计数及既有错误仍严格拒绝，target身份与旧单目标兼容保持。补清契约结果含义，优先修共同定义和校验，不映射成accepted、不放开任意字符串、不在Python吞ERROR、不加客户端重试。只有实际需要时才改客户端/公开说明，避免重复维护多套结果域。

### 63.3 把未结算观察归到正确责任

原件 `cost-control/trials/endpoint_cost_control.json` 是成功进度响应：scene/accepted/submitted均126、帧542→578，pending两端均为 `interaction_paint_scene_stale`、failure为none、owner保持，2秒观察后仍如此。`cost-control/app.log` 外层导出不全；不要用430行当完整7993行归因，不因CPU仍低于5%就判结算成功。

先核当前pending字段/失败终态契约及实际发送语义。当前 `noteInteractionPaintFailure`（约28245–73）记失败并停止主动刷新，`syncProjection`旧失败gate（约4603–07）在声明/视口未变时直接返回，因而**可能是失败终态被当成在途工作，也可能有真实待处理/恢复问题**；尚未证明根因。查现有反馈，存在同机制则续用，否则将这个独立观察以needs_evidence登记/关联，不把它混入f644后直接完成。

复用r32那一轮选择B→输入/还原→列表往返→A公开编辑/还原的短序列，先保留原默认/诊断区别，再用最小可关闭观测关联一次实际native拒绝的scene、候选/请求身份、pending和后续正常动作。只为能区分的假设补观测；采集器应在退出后等完整终止并检查截断，不无限延长日志或靠sleep改变应用时序。若完整日志对判断不必要，用更小的具名轨迹即可，不把修采集工具变成长工程。

若只是公共状态表达把历史失败混成在途工作，按已有契约发布真实事实、保留失败原因，正常查询不改运行状态；若是真实交互/候选无法恢复，修其最短共同责任链，保留版本和场景拒绝语义。不能直接清pending/失败、盲重试、抑制刷新或强制聚焦刷绿。要改变核心并发/生命周期而证据不足时集中回指导一个具体裁决，其它工作继续；没有命中实质问题则交付明确排除/未证，不能为了“全绿”猜改。

### 63.4 同版正常消费与整包交付

针对性测试后，在实际包外应用打开既有workload观测，以正常同字段点击取得unchanged，公开读回合法结果；cancelled由既有真实取消路径或最小生产者测试证明，不为碰窗口时序无界重跑。接续一次真实输入→Apply/Cancel→公开owner/版本/选区读回，另一对象保持。默认诊断关闭也做同入口短正控；读取不能产生业务写、终止输入或刷新副作用。对§63.3取得的结论，以相同反例和一次后续正常操作验证，分别报告默认/诊断、在途/拒绝/已结算，截图只核受影响画面。无需重复陌生模型盲测或完整IME、VO、动效、布局、200秒负载及五轮RSS矩阵；只有新改动确实影响它们时补相应最短回归。

共同源码有改动时，按影响做相关构建/定向测试、公共契约检查和diff检查，统一锁一个最终macOS SDK，真正包外消费者从该包重建并复验上述链。源码/锁增量/编译输入/签名件对应，区分并行来源，不拿先前二进制称新修通过；不改变W/H/L快照或对外发布。模型消费仍只需应用公开连接和随包客户端，不安装skill或增加GUI运行时依赖。

在本任务追加唯一结果节、主交付唯一新节、ACTIVE E单段≤600字；按实际填写source_fix/sdk_inclusion/consumer_verification、原件与反馈ID、失败累计和剩余项。实修提交pending_review，冻结后直接回报指导，不自批；新观察独立保留，不能把r32历史未证或其它线问题批量改完成。

遵守[空间规则](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：当前宿主约179GiB，产出前重查，默认新增≤10GiB、峰后≥20GiB。复用同target和当前/上一候选；日志/录屏短时有界，关键RED保真，中间树按归属退役；finally恢复临时系统状态、关闭自有实例及端点、记新增/保留/释放账。不动用户实例/目录或他线资源，不stage/commit/push/发布，不改skill。指导审完直接续派下一整包，执行者无需再回一轮同义收尾。

<a id="window-progress-readability-r33"></a>
## 64. r33 公共窗口进度与交互绘制结算（2026-11-16，待独立复核）

共同结果域与回包对齐为 `none/accepted/rejected/unchanged/cancelled`。定向 RED 只替换结果字段，单窗及指定窗口均拒绝后两值。修后五值原样回传，未知值、非法计数、目标校验均有对照，六个用例通过。签名包外实机同字段点击后指定窗口读回 `enabled/unchanged`，启动轨迹记录一次实际 `cancelled`。该瞬时终态的公开传输由定向用例覆盖。默认设置读回 `disabled/none`。 [共同协议原件](../../work/prototype-public-observation-20261114/r33-window-progress-contract/test/transport-red.log) · [实机回包与复算](../../work/prototype-public-observation-20261114/r33-window-progress-contract/consumer-verification.json)

r32 状态 33 的候选 118 在同一基线 117、request 16 被拒后约 2.02 ms 同步接受，后续两个成功回包仍携旧 `interaction_paint_scene_stale`。本次在同步接受处结算交互拒绝原因，保留独立刷新需求。受控 macOS 状态 99 复现同一分支，拒绝时两版都保留旧画面和具名原因，接受后修前残留、修后结算。真实包外短序列再现状态 33 仍待验。该序列结束后又出现正常资源待办，候选在读前创建并随后接受。原驱动提早断言已结算，保留该回包及同进程只读对照。后续 owner 与选区保持，pending/failure 均已结算。历史 CPU 成因仍待归因。 [r32 原件](../../work/prototype-public-observation-20261114/r33-window-progress-contract/setup/paint-original-proof.json) · [受控用例修前](../../work/prototype-public-observation-20261114/r33-window-progress-contract/test/window-red.log) · [受控用例修后](../../work/prototype-public-observation-20261114/r33-window-progress-contract/test/window-green.log) · [只读对照](../../work/prototype-public-observation-20261114/r33-window-progress-contract/diagnostics/post-apply-read-only.json)

r31 锁更新三个生产源，导出 r33 full SDK `211757e4…`，复核 680 文件、653 锁项和同源正常包外构建。签名件 `239c362c…` 严格验签通过。诊断和默认都用系统合成按键追加一次 `s` 并 Apply，A 为「资料 Ams」，草稿/应用分别为 v4/v4 与 v2/v2，公开与 AX 选区均为 6:6，续输入期间 B 九字段保持。诊断含 B/A 还原和列表往返，截图核见 A 正文和版本。两次私有进程退出、端点释放，原输入源恢复。物理键鼠、真人、VoiceOver、长驻及其它平台待验。 [同源身份](../../work/prototype-public-observation-20261114/r33-window-progress-contract/sdk-build-identity.json) · [验收图](../../work/prototype-public-observation-20261114/r33-window-progress-contract/diagnostics/after-apply.png)

反馈 `f644d335295944b3b5666a13ed1ee1d2` → `d05920798abc4b62b84d516e639895c0`，`149bd56f82894f11bd9ae2717b2a3d5c` → `b5e26c8d1de847c0abd838b8dc332354`，均为 `pending_review`，实修失败累计各 0。保留当前与上一可用签名和锁包，退役已核归属的旧 target 及测试中间树。 [集中交付](../../work/prototype-public-observation-20261114/r33-window-progress-contract/README.md) · [冻结](../../work/prototype-public-observation-20261114/r33-window-progress-contract/frozen-files.json) · [容量账](../../work/prototype-public-observation-20261114/r33-window-progress-contract/space-account.json)

<a id="window-progress-r33-guidance-approved"></a>
## 65. r33 独立批准与接续取舍（2026-11-17）

`f644d335…` submission `d0592079…` 经review `e4263042057d485ab1607c7d823c1e48`、`149bd56f…` submission `b5e26c8d…` 经review `4cd1710d74a940aea5c114cd45d698b4` 均批准completed，失败各0。核5源/6快照/136证据、两提交17/19份归档、两SDK各680/锁653、正常包外483/465/2/2编译输入及签名件全部匹配。七份owner回包重新解码，A续写一次s→Apply，B九字段保持，公开/AX均6:6；实际查看受影响图，未重编或启动GUI。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261116/window-progress-r33/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261116/window-progress-r33/audit.json)

批准的是严格五结果域和同步接受后结算旧交互拒绝；状态33原件与状态99受控回归区分保留。同步接受点恰有独立refreshRequested的交错由源码保留需求，现有夹具未直接命中，不新增无反例矩阵门。Apply首读资源待办的候选在读前创建、回包后接受，不能把该正常在途状态算只读触发刷新。历史CPU、长驻/物理/VO及其它平台仍未验。复核报告的一处内部方法名已按 `hasKnownLastAttemptResult` 更正，补充event `b5ea15ea9fd24116a8312caa368ddc2b` 保留原归档，结论不变。

下一步按[首版范围](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version)回到普通应用连续使用。当前公开读/系统组字/输入恢复/限定负载已有证据，不继续把诊断本身扩成主工程。本次队列复查没有把历史unclaimed或他线问题当新Mac故障；旧AX全输入冻结仍按其已有正常链与未证根因保留。系统复制/剪切/粘贴已有同版公开契约，下面补同owner、只读和公开操作交错的一条短消费链；真实发现才修，既有正确实现直接复用。

<a id="ordinary-clipboard-continuation-next"></a>
## 66. 下一完整包：系统剪贴板编辑与共同 owner 连续接续

### 66.1 唯一目标与现有实现

**普通macOS应用中，复制、剪切、粘贴和之后的连续输入，始终作用于当前合法字段及同一owner；模型公开读回与人侧文字一致，只读保护不被系统编辑动作绕过。** 本包补这条正常使用链的实际证据并修复遇到的真实障碍，不增加剪贴板服务、外部权限或第二套文本/选区状态。

原Sol6.1/max线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 按§36.6继续执行，可按需委派6.1 Sol、6.1 Terra、Luna，档位与数量按任务，保持写集和构建/桌面串行。完成自验pending_review后直接回指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，指导独立审后续发，无需用户再次转发或确认。

开工读AGENTS、ACTIVE E、当前app-dev、§65–66，核统一反馈现状和实际依赖。复用r33 full SDK `211757e4…`、现有真正包外Mixed Form、普通jobName和同owner生成详情、原公开客户端与系统按键驱动。该SDK [MACOS_APPLICATION_HOST](../../runtime/cjgui/MACOS_APPLICATION_HOST.md) 的“系统文本编辑与应用命令”明确普通TEXT/范围文档由现有TextKit代理处理⌘A、扩选、⌘C/⌘X/⌘V，手写FormBinding与生成region共用owner；复制不提交正文，剪切/粘贴经原编辑路径并受当前字段/owner限制。先查已有绑定、native系统编辑和测试，不按clipboard关键词缺失重造能力。

普通业务选择、版本、草稿、动作与拒绝先从公开入口读取；运行期无需安装skill。剪贴板属于本机系统编辑通道，既有shared-operation连接默认不授予读写系统剪贴板权限，**本包不新增该权限**。模型的公开操作仍只改授权owner，不以把系统剪贴板开放给AI来完成验收。

### 66.2 一条短而可复算的实际消费链

先固定测试短串与独立预期，包含中文和一个非BMP字符（如`星河🙂42`），不从最终owner生成答案。复用现有私有测试数据。系统按键用合成键码走正常⌘C/⌘X/⌘V，不能用AXValue、公开写入或直接调内部paste替代系统编辑的证明；这些可用于初态或单独对照，须准确标注。

1. **复制与剪切。** 在普通可写字段输入测试串，按既有选区路径选择一个明确子串。⌘C后核测试剪贴板内容和owner/版本不变；⌘X后只删除选中范围一次、进入声明的草稿，applied保持。公开读回精确字节及版本，B对象保持。原生UTF-16与业务UTF-8按已有契约换算，不劈半代理对，不扩成全套字素/导航测试。
2. **粘贴、Apply/Cancel与续写。** 原焦点⌘V恢复预期内容，公开读取不改变选区/owner；Apply后值一致，再做一次粘贴编辑并Cancel回到applied。随后不换焦点正常键入一个字符，只落到当前字段一次。使用独立预期校验，不通过重发、refocus或固定sleep修复失败。
3. **生成投影与公开修改接续。** 切到既有同owner生成详情，做最短一次系统粘贴和公开读回；从最新公开版本作一次合法改值及Apply，确认新场景已接受后在原框继续一次系统编辑。沿r31既有接受/恢复契约，不重开早到键无损重放。B及非目标字段保持，截图最后只核受影响文字/选区/草稿状态。
4. **只读边界。** 使用同版已有只读字段/声明，证明仍可按契约选择和复制，而剪切/粘贴不能改变其可见权威值、owner和版本。若当前模板没有只读投影，优先复用现有readonly声明/公共组件；必要时只在同一包外消费者增加最小正常投影，复用原owner，不另建应用或另造业务镜像。区分UI只读投影与owner全局写权限：公开写入是否允许以该字段已发布契约为准，不能因一个投影只读而擅自改变全局授权。拒绝后回合法可写字段的正常编辑应可继续。

不要求每个动作跨所有控件/平台重复。若已有同版正常消费者原件明确覆盖其中一步，核身份后复用，只补本次接缝。无实际缺陷则交付“现有机制可正常消费”的限定证据，不硬造新API或为了数量立缺陷。

### 66.3 用户数据保护与实际修复

桌面使用已授权，仍需与其它执行者串行并避开用户正在操作的窗口。沿既有helper保存和条件恢复系统剪贴板及临时输入源，保留可恢复的类型/数据；不把用户剪贴板原文写入日志、反馈或报告。测试写入后若用户/其它应用已改变剪贴板，不覆盖其新内容；临时备份只私有保存并在正确恢复/确认归属后清理。不要读用户文档，不安装工具或改变长期系统配置。

发现真实失败后，先保留可区分的原RED并检索/原子认领对应写集，再沿系统selector/原生代理→共同文本会话/版本→FormBinding/生成region→owner找责任。既有系统API继续窄桥接，共同规则不在应用中复制。拒绝保护与更新顺序保留，不能让剪切先删owner但剪贴板失败丢数据、不能把旧选区套新正文或为可写旁路而放开只读。实际问题按最小反例→修复→同版正常连续链验证；通用机制不明时按现有本地参考查实现与测试，只读借鉴，不引入依赖。

该目标内相关缺陷允许直接修并反馈，不再等逐项审批。旧历史AX冻结、Cmd+Home/End平台差异不因关键词相关自动复活；无新证据不重开已批准IME、进度、性能或平台矩阵。重大发现或根因/安全方案仍不清晰的跨线程/FFI风险集中回指导，其余独立工作继续。

### 66.4 同源交付与集中收口

仅消费者/验收接线变化时复用r33 SDK，准确记录新消费者编译身份；共同源码实修时做受影响构建、定向回归和公共契约检查，汇合后导出一个锁定最终SDK，由同一真正包外应用正常重建、复验受影响链。保持当前/上一可用件、明确并行输入，不拿旧绿色冒充新包。诊断默认关闭或有界可关闭，不因取证给产品加常驻依赖。

同一任务追加唯一结果节、主交付唯一新节、ACTIVE E≤600字，写清实际可用能力/修复、源与SDK及运行身份、原始输入/读回和失败保全、source_fix/sdk_inclusion/consumer_verification、反馈ID与失败累计。开发者只交pending_review，指导独立批准；没有缺陷则如实交限定验收，不把未验旧项改成completed。验收输入准确写成系统合成键码/AX查询/公开调用，不称真人、物理键盘或VoiceOver。

遵守[容量规则](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)：当前约179GiB，产出前重查；新增默认≤10GiB、峰后≥20GiB。同target串行复用，不按轮次复制整个SDK/target，不重跑完整性能、GiB或全平台；finally条件恢复剪贴板/输入源、关闭精确自有实例与端点、清理私有备份并记空间账。用户资源与H/W/L不动；不stage/commit/push/发布，不改skill。完成直接回报指导并接下一包，无需同义收尾确认。

<a id="ordinary-clipboard-continuation-r34"></a>
## 67. r34 系统剪贴板与同 owner 接续（2026-11-17，待独立复核）

手写 A 以公开动作设置固定初态「星河🙂42」。系统键码选中 UTF-16 2:5（UTF-8 字节 6:11），`⌘C` 精确复制「🙂4」且 owner 保持，`⌘X` 一次改为「星河2」且 applied 保持。系统粘回后选区为 5:5，公开读前后相等。Apply 后草稿/应用 v3，再粘贴和 Cancel 回原正文及 v5，原框续键只追加一次 `s`。 [固定期望](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/expectations.json) · [AppKit 按键与公开回包](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/ordinary/trial-receipt.json)

切换既有生成详情，发现同一 A/6301 的 `component-5-4`，粘贴「续」、公开改值及 Apply 后原框再粘贴「入」。接受场景 122→127→137，草稿「新章🙂42s续入」、已应用「新章🙂42s续」，草稿/应用/context 为 9/8/5，公开与 AX 9:9。A 非目标字段及 B 九字段逐项保持。 [业务复算](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/verification.json) · [生成终态图](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/ordinary/generated-final.png)

同一签名件的已有 `--fonts` 开关提供只读多行投影。字段资源 6201 读取 owner 6200 的草稿，节点自身无公开操作目标，owner 授权按公开目录执行。全选和复制精确「星河🙂42」，AppKit 截获的剪切及粘贴均保持正文、选区 0:6 和版本 1/0/1。回 A 可写字段续键正常。首次图只核正文，后续同窗选区 0:0→0:6、提交帧 26→27 的对照实看高亮。 [只读原件](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/readonly/trial-receipt.json) · [可见选区](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/readonly-visual/selected.png) · [视觉收据](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/setup/visual-finish.json)

复用 r33 full SDK `211757e4…` 和签名件 `239c362c…`，680 文件、653 锁项、483/465/2/2 原编译输入及严格验签复核。当前消费证据无实修轮次或新增反馈问题。三次剪贴板写入试验均按原项目、类型和字节条件恢复，输入源恢复，五次私有进程与端点退场。保留生成字段首次在视口外的驱动失败。主链关闭保护仍在视口外时按精确 PID 停止，单独对照正常经放弃临时界面变更退出。真人、物理键盘、VoiceOver、IME、长驻和其它平台待验。 [集中交付](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/README.md) · [证据冻结](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/frozen-files.json) · [容量账](../../work/prototype-public-observation-20261114/r34-ordinary-clipboard-continuation/space-account.json)

<a id="ordinary-clipboard-r34-guidance-review"></a>
## 68. r34 限定验收通过与关闭观察校准（2026-11-17）

指导独立核86份冻结证据、680 SDK输出/653锁项、483/465/2/2编译输入和签名件，重新解码13个owner时点、中文/非BMP选区及版本；B九字段保持。系统复制/剪切/粘贴、Apply/Cancel、生成同owner公开改值后续贴、只读投影拒绝系统写入均在本包范围成立。实际查看生成终态和只读折叠/全选三图。复用r33，无生产修复与新submission，不增设反馈批准。[复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-clipboard-r34/REVIEW.md) · [独立复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-clipboard-r34/audit.json)

§67的关闭描述收窄：**已证主链收到关闭请求、未保存UI保护拦截、最后由准确PID的SIGTERM结束；尚未证保护为何不可操作。** 主链缺关闭后guard AX/viewport/异常原件，「在视口外」不能直接升级成框架不可达缺陷。另一进程放弃后exit0是独立对照，不替代主链。下一包接通正常关闭确认与继续编辑；沿模板既有保护/滚动/refresh/owner，不新建状态机。首版仍需普通应用连续性，而不是持续增加诊断本身。

<a id="ordinary-close-guard-continuation-next"></a>
## 69. 下一完整包：关闭确认可达与继续编辑

### 69.1 唯一目标、执行与复用

**正常macOS包外应用在手写/生成编辑后请求关闭，未保存保护能被发现和操作；取消关闭后仍可继续编辑同一owner，确认放弃或保存后按既有契约正常退出。** 查清r34未闭合的主链，修复实际产品或公共接入障碍，并完成一条正常连续操作。不是要求预先证明框架有bug，不扩成新的弹窗系统或完整退出矩阵。

原执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 继续GPT‑6.1 Sol/max，按§36.6可按需委派6.1 Sol、6.1 Terra、Luna，模型数/档位按实际难度。指导已获用户授权独立复核和续派，不等待用户再次确定。完成直接回指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，不要另开用户线程或同义收尾轮。

只读AGENTS、ACTIVE E、当前app-dev与§68–69、相关证据和源码。先identify真实包外依赖，核反馈同项目/关闭/焦点相关记录及他线写集。复用r33 full SDK `211757e4…`、签名件 `239c362c…`、包外Mixed Form和r34私有消费驱动；r34系统剪贴板与r33进度契约已绿，不重做全链。应用状态先公开读取，桌面工具验证正常系统入口与可见确认；截图最后核对事实，不让应用依赖skill。

### 69.2 先区分责任，不猜改

r34原件起点：`r34-ordinary-clipboard-continuation/ordinary/close-action.json`、`app.log`、`run-outcome.json`、`exit.json`及`close-control/`。Close已送达且被未保存UI文档拦截，主链最终-15，独立对照exit0。当前模板 `templates/macos_application/mixed_form/src/main.cj` 关闭回调已设置保护、请求viewport offset0、revision与refresh，保护面板有保存/放弃/取消。先核实际锁包和编译来源对应实现，CodeGraph优先，覆盖不足再精读源码。

复现同版同尺寸、同生成布局与滚动位置；可用公开动作准备等价草稿/脏UI，不必重播整条剪贴板链。驱动先保存Close前后的公开文档/owner、接受场景、viewport、focus和原生动作结果，以及关闭后AX树和异常；再做一次正常选择，不能先丢证据重跑。区分：保护候选尚未接受、scroll请求未生效、内容已接受但被裁切/焦点不可达、还是驱动找错节点/异常没保存。轮询已有公开事实可作为结算观察，不用固定sleep/refocus/重发掩盖失败。原对照保留，不能用另一进程成功替代失败进程。

首先把这条已观察的消费障碍登记/追加到统一库，分类可为needs_evidence，不预设框架归因；确认实际责任写集后原子认领再实修。若正常入口本就可用，只修驱动定位/证据保全并记录无框架修复必要，不增公共API。若应用滚动/关闭保护配方有误，在模板/共同应用接线修并回接消费者；只有实证指向共同窗口、viewport、输入或生命周期时才改共同框架。保持owner、UI文档脏状态与完成协议原权威，禁止清dirty、跳过保护、隐藏按钮、无限refresh或退出进程来刷绿。机制不明才查相关本地参考实现，不引入外部GUI依赖。

### 69.3 最小正常链与验收

1. **脏状态受保护。** 当前A有可识别业务草稿及未保存生成UI，B与非目标字段取基线；请求关闭后进程仍在，数据及UI文档没有隐式保存/丢弃。仅按既有产品契约声明保护哪些状态；若「保存界面」不保存业务，不得写成保存全部。
2. **保护可达与取消接续。** 在原失败尺寸/滚动位置，通过正常可见确认入口取消关闭。公开/AX读回保护状态已解除、A/B与UI文档状态保持，合法字段能继续一次系统合成输入且只写A。按既有焦点契约判定：若应用规定返回原字段，应验证；若正常需要点回字段，一次普通用户点击可接受并如实标注，不能声称无补偿焦点恢复。原来不必点却失焦则保留反例后归因。模型公开可见事实与受影响画面一致。
3. **确认正常退场。** 同一主链再次请求关闭，从既有放弃入口确认，进程正常退出、descriptor/socket退休；清楚区分放弃UI与业务数据语义，不触用户文件。若修复触及保存分支，额外补一次保存到私有路径及重开核验；未触及则复用适用既有保存证据，不把所有模式都设新门。没有关闭后原件或仍需SIGTERM，正常退场不能判绿。

只需原失败尺寸和一个能区分滚动/布局假设的对照；没有新失败不扩全尺寸、VO、IME、性能、GiB或跨平台矩阵。若问题只是驱动，短链通过即收口。若实修，保留一个确定性RED、GREEN及上述同版正常消费；有具体新反例才补相关边界。

### 69.4 同源交付、反馈与持续推进

生产源无改则复用r33身份，不为轮号重编重导。模板或共同源码变更按实际导出闭包处理，汇合后一次最终锁定SDK，由同一真正仓库外消费者正常重建并跑受影响链；准确区分source_fix、sdk_inclusion和consumer_verification。不要从并行主树整树覆盖锁包，先核依赖、写集与必要增量。同target构建串行，桌面只由主执行者协调。

统一反馈保留原观察、实际归因、实修失败累计与证据，开发者只交pending_review，指导独立批准；无框架修改则按实际记录验证/无需框架处理，不造实修成绩。结果追加本任务唯一新节、主交付唯一新节、ACTIVE E≤600字；冻结后不再修改冻结写集。说明实际可用流程、源/SDK/消费者身份、拒绝与数据保持、正常/强制退出分别计、未验边界。

按[容量规则](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)执行：产出前重查约179GiB余量，默认本线新增≤10GiB且峰后≥20GiB；复用当前/上一可用件，核归属后退役无用中间树。finally保存关闭异常、条件恢复必要临时系统状态、精确清自有进程/端点，不能遗漏失败证据。保护用户实例和H/W/L，未授权不stage/commit/push/发布、不改skill。整包回指导即进入独立审阅与下一步，不需要用户转发；实质阻塞集中附反例和建议，其余独立工作继续。

<a id="ordinary-close-continuation-r35"></a>
## 70. r35 关闭确认与取消续写（2026-11-17，待独立复核）

同版 r33 包外签名件在实际 1000×680 点、偏移 680、生成框 y331 复现。生成框持焦点，Close 后保护已进入接受场景 80，偏移变为 506，取消/放弃按钮 y=-360，28 份完整 AX 原件均缺两按钮。保持同布局和偏移、让焦点留在详情按钮，对照偏移 0、按钮 y146，放弃后 exit 0。源码显示页内保护插入 147 点，普通焦点揭示将原生成框底边滚到视口，接受位置与 1186−680=506 一致。 [RED 与对照](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/consumer-verification.json) · [实际 RED](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/red/guard-1-00.json)

模板和同一包外应用将原关闭保护置于编辑 viewport 上方。保持原确认动作、刷新及业务契约。修后同位置 Close，接受场景 72→73，确认区 y0、高137，按钮 y95，编辑区 y137、高543，偏移仍680。取消后原生成文档摘要及 A/B 不变。按普通操作滚回并点击同一个字段一次，系统键码只追加 `s`，A草稿「新章🙂42s续入s」v3，已应用「新章🙂42s续」v1，context v3，公开与 AX 10:10。B 九字段以及 A 的非目标字段保持。再次 Close 并放弃界面变更，同一 PID exit 0、私有端点释放。实看两张受影响图，输入源已恢复。 [首次确认](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/fixed/normal/guard-1-00.json) · [取消](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/fixed/normal/after-cancel.json) · [续写](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/fixed/normal/after-key.json) · [退出](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/fixed/normal/exit.json)

锁定 r35 full SDK `cab5fbed…`，653 项仅 Mixed Form 模板增量，680 文件与正常包外编译 483/465/2/2、签名 `ecf8890e…` 已复核。反馈 `a1c776b0690c4334a6447a2f218c1db3` → `1f9134bad4c44a47a59c4ccb61bd18bf` 为 `pending_review`，实修失败 0。保留初次诊断误取早期窗口边框及修前 SIGTERM 原件。当前实机确认选择放弃，保存处理沿原分支。工作会话保护、其它尺寸、物理键鼠、真人、VoiceOver 和其它平台待验。 [交付与范围](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/README.md) · [身份](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/sdk-build-identity.json) · [冻结](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/frozen-files.json) · [容量账](../../work/prototype-public-observation-20261114/r35-ordinary-close-continuation/space-account.json)

<a id="ordinary-close-r35-guidance-approved"></a>
## 71. r35 独立批准与下一步取舍（2026-11-17）

`a1c776b0690c4334a6447a2f218c1db3` submission `1f9134bad4c44a47a59c4ccb61bd18bf` 经review `9be4d6193288475d8717a5e520b7b793` 批准completed，失败0。140冻结文件、2源快照、21份提交原件及归档匹配；r33/r35各680输出/653锁项，增量仅模板，正常包外483/465/2/2编译输入与签名一致。重新解码5个owner时点并核原始RED/焦点对照/同PID正常取消、一次重新点击续写、放弃退出；实看两图。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-close-r35/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-close-r35/audit.json)

应用模板把guard移出编辑滚动区，保留原owner、保存/放弃/取消动作；不改框架正常焦点揭示、不手清dirty，归属正确。批准仅覆盖原1000×680场景与取消/放弃链；一次正常点击不是自动焦点恢复，保存分支没有本轮新增实机证明，其它尺寸/工作会话/VO/平台仍未验。无具体新反例不把这些边界变成补矩阵任务。

依据[设计导航的轻量共同操作](../plans/DESIGN_INTENT_INDEX.md)和[首版范围](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version)，下一步回到用户强调的公开入口。已有多轮回归证明机制和拒绝，但报告反复限定「非陌生模型盲用」。用一个无本任务历史的实际模型消费现有连接，验证发现→理解未应用草稿→合法修改→读回是否顺畅，才能区别开发者已知路径成功和普通模型可用。当前统一库未认领数含历史/重复/他线，不把数字当新Mac缺陷，不为最近关闭问题无限扩控制矩阵。

<a id="public-entry-independent-consumption-next"></a>
## 72. 下一完整包：模型仅凭公开入口理解并完成一次业务修改

### 72.1 唯一目标与执行边界

**一个没有本任务实现历史的模型，仅拿到应用公开连接、配套公共客户端入口和自然语言业务要求，就能辨认当前选中对象、未应用草稿、可用动作及限制，正确完成一次修改并重新读回；最后由主执行者核画面一致。** 过程遇到的真实缺口直接归因、认领修复和反馈收口。不是再写一条提前知道owner/字段/命令序列的回归驱动，也不是安装skill后才允许操作应用。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 保持GPT‑6.1 Sol/max，完成后直接回指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，指导独立复核后续派，用户无需再次转发。按§36.6可委派6.1 Sol、6.1 Terra、Luna，档位数量按需求。本包需要一个任务上下文隔离的消费子代理（fork_turns=none），不要另开用户侧线程；默认一个足够，修复后需要真正新上下文复验时再另起一次，不做多模型评测工程。

主执行者开工读AGENTS、ACTIVE E、app-dev和§71–72，核统一反馈/并行写集及实际依赖。复用r35锁定full SDK `cab5fbed…`、正常包外Mixed Form签名件`ecf8890e…`、既有公开客户端、当前owner/字段/catalog/窗口投影。手写/生成共同语义已有实现，先补发现性/运输/调用接线，确证共同缺陷才改框架；不新造UI真相、Agent专属数据模型或外部服务。r33–35输入/剪贴板/关闭既有绿色按身份复用。

### 72.2 准备与诚实的首次消费

主执行者启动准确可辨识的私有实例，使用正常模板数据与既有合法入口准备一个可写的当前卡片、一个可辨识未应用草稿，另一对象和非目标字段作基线；原始公开快照和独立预期由主执行者保留，不发给消费模型。可公开初始化，不称其为真人输入。不修改业务以迎合固定答案，不泄漏用户数据，不操作用户实例。

先检查实际交付给普通使用者的公开入口。如果应用已有连接说明，原样使用；若只有descriptor和客户端入口，明确记录这一真实起点，不临时写含正确owner/命令流程的答案教程。允许模型查看随包公开说明、CLI帮助、能力目录和公开返回，使用客户端的CLI/API；运行期不加载app-dev/仓库规则来推断业务，更不读应用/框架源码、测试、旧报告、私有驱动或截图/AX树。少量调用脚本可以，目标、字段、版本、参数必须从公开事实取得。此处隔离是实际读取范围与任务上下文隔离，不宣称工具层安全沙箱或模型从未学过GUI知识；留存实际给出的prompt及全部追加提示。

给子代理的业务要求限自然语言，例如：

> 这是一个已启动的私有打印预设应用，公开连接为＜实际descriptor＞，配套公共客户端入口为＜实际路径＞。先说明当前选中的卡片、其打印任务的已应用值与草稿、可做的动作及限制。只把当前选中卡片的打印任务改为「公开独立消费🙂36」并应用，保持其它字段和其它卡片不变；完成后从公开入口重新读取确认。不要看截图、AX、源码、旧任务或安装skill。

不告诉6301、jobName、cardA、实际token、初始值、版本或按步命令。消费模型若无法确定对象或合法写入，应保留具名阻碍并回报，不猜ID或绕过拒绝。主执行者在首次任务期间不帮它执行正确请求、不补私有答案；需要人工/指导提示就如实标为guided而非无提示成功。

### 72.3 验收和实际修复

子代理保存实际命令/请求、公开响应与最终解释，主执行者独立核对：是否在写前识别真正选中卡片及draft/applied差别；用了公开授权的字段与动作、最新版本；最终草稿/已应用等于固定目标串且版本语义正确；其它对象/非目标字段逐项保持；错误、未知或未授权没有被摘要伪装成成功。少量明显拼写修正不自动当框架bug；反复搜不到、指路歧义、身份/单位混淆、缺具名原因、必须读私有源才会操作属于应保留的易用性障碍。

主执行者最后才从公开读回对应的正常窗口查看受影响字段/状态，必要AX查询和一张截图用于一致性核对，不把图回喂模型当公开发现成功。真实模型调用与已有脚本回归分别报告；一名模型的一次消费不作普遍成功率、性能或安全保证。

首次失败时保存实际卡点并查同问题记录，在改动/绕路前create或append；按实际拟改文件原子认领。先区分客户端提示/公共文档、应用授权/绑定/投影、共同协议或状态契约。沿既有context-summary、catalog/窗口/生成区域、owner和具名拒绝修最小责任处，不能硬编码当前应用ID、把不可用说可用、把读取改成隐式滚动/写入、放松版本或只读保护。技能不是运行期补丁；本包不改skill、不新增强制依赖或全新协议。

修复后做最小反例与该正常消费的受影响复验；再次宣称首次无提示消费时要用新上下文和相同信息边界，保留第一次失败，不把教过的同一模型重跑冒充独立盲用。能直接完成则接受现有能力，不硬造修复或再堆十个场景。复杂契约/FFI风险仍按AGENTS升级，其余授权内问题自主处理，不逐步骤等指导。

### 72.4 交付与后续

没有生产变化时复用r35，不为新轮号重编/重导。只有客户端变化按锁纳入且准确复用编译输入；模板/共同源码变化则汇合一次同源最终SDK，由同一真正包外应用正常重建，补受影响链。版本/来源/默认关闭诊断保持可解释，不混入他线未认领改动。

结果写入本任务唯一新增节、交付报告唯一新增节和ACTIVE E≤600字。说明实际初始交付入口、模型与上下文边界、是否给提示、发现路径与真实障碍、精确owner前后、画面核对、source_fix/sdk_inclusion/consumer_verification和未验范围。反馈实修失败历史保留，只交pending_review；无缺陷则交限定的实际消费证据，不制造认领数量。不把自动脚本和陌生上下文模型混写，不称成熟首版已完成。

按[容量规则](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)：当前约179GiB，产出前重查，新增默认≤10GiB且峰后≥20GiB；复用构建/SDK/实例，桌面串行，保存原始失败，正常关闭自有实例并核socket/descriptor退役。若涉及剪贴板/输入源沿既有条件恢复，不改用户长期设置。不stage/commit/push/发布、不接管H/W/L；旧VO/IME/尺寸/性能/GiB/跨平台门不重开。完成主动回指导，指导接着审和续派。

<a id="public-entry-independent-consumption-r36"></a>
## 73. r36 公开入口的首次实际模型消费（2026-11-17，待独立复核）

GPT‑6.1 Sol/high 以 `fork_turns=none` 获 r35 私有连接、原公共 SDK CLI、随附 README 与业务要求，追加提示 0。它从普通概览、已接受结构和定向读回判明卡片 A（`cardA`、owner 6301），写前记录已应用「资料 A」、未应用草稿「封面试印待确认🙂」、编辑／应用／还原及约束。两次实际调用按最新 context/draft CAS 编辑、应用，context 1→2→3。最终两值为「公开独立消费🙂36」，draft v2、applied v2。同一选中卡及其五条非变更字段和其余 29 卡 261 条字段、默认预设八字段均校核。主执行者最后查看实机同窗，接受场景 53、AX 和实际画面一致。PID 90058 正常关闭为 0，端点释放。 [提示与边界](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/setup/consumer-prompt.txt) · [写前记录](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/consumer/write-before.md) · [独立复算](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/after/independent-verification.json) · [同窗](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/visual/after-apply.png) · [退场](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/runtime/exit.json)

首次记录保留两个生成入口的具名拒绝和 33 个 `unknown_resource`。旧概览漏述普通控件的动作 owner，作用域候选含预留槽位。共享客户端补 `operation_resource_id`、owner 定向读和权限语义指引，生成探测限定在生成入口说明。RED 与 81 项相关验证完成。 `source_fix` 是 Python 概览指引，`sdk_inclusion` 为 r36 full `e38bfc15…`，653 锁项只改该客户端，复用 483/465/2/2 编译输入与 r35 签名。 `consumer_verification` 分为原 r35 真模型操作与修后同一签名进程定向只读复验。修后陌生模型首用、完整集合目录及其它平台仍待验。反馈 `c645aa19fe074375a9105e35b505519e` 的 `46c3c2099ce548fc9efccf7a69e0c5f3` 为 `pending_review`，实修失败 0。 [交付](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/README.md) · [首用审计](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/after/model-receipt-audit.json) · [修后读回](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/client-fix/live-verification.json) · [冻结](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/frozen-files.json) · [容量账](../../work/prototype-public-observation-20261114/r36-independent-public-consumption/space-account.json)

<a id="public-consumption-r36-guidance-approved"></a>
## 74. r36 独立批准与实际首用边界（2026-11-17）

`c645aa19…` submission `46c3c209…` 经 review `c653c63d761045359b7d5958fb27001c` 批准 completed，失败 0。核 448 冻结原件、2 源及快照、22 归档，r35/r36 各 680 输出/653 输入、单客户端锁增量和复用的正常编译签名。原始字段重算 context 0→1→2→3、先草稿后应用、其它 29 卡/默认 owner 保持；81 项相关测试独立通过，最后实看同窗。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/public-consumption-r36/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/public-consumption-r36/audit.json)

批准的是公共概览指引修复：普通已接受控件的 operation_resource_id、定向 owner 读取、权限槽与真实资源的区分。旧客户端真实模型已能完成，但 80 个调用含 35 个具名读拒绝，不能据此称发现流程顺畅；也不能把修后只读链说成修后陌生模型成功。fork_turns=none 隔离父任务历史，宿主仍注入规则、技能目录和通用记忆，故只称无本任务历史的公开消费，不称零先验或安全沙箱。没有新增完整 live 集合目录。

下一包只回答修后指引是否实际减少这种绕路。没有新失败就结束这段验证，继续正常 macOS 消费；不把独立模型首用扩成多模型评分、所有卡片逐一探测或大规模新增日志工程。既有输入、剪贴板、关闭、动效与其它平台证据按原身份保留。

<a id="public-entry-r36-client-first-use-next"></a>
## 75. 下一完整包：修后公共入口的一次独立首用与实障收口

### 75.1 唯一目标与执行责任

**用 r36 已批准公共客户端，让一个新的、未见本任务历史的模型仅凭公开入口辨认当前对象、已应用值/草稿、动作及限制，完成一次精确修改；证实普通应用可以直接消费这些公开事实，遇到真实阻碍就修其责任处。** 本包是 §72 的受影响实际消费收尾，不再重跑既有 81 项单测、GUI 全链或创建新评测系统。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 继续 GPT‑6.1 Sol/max，按 §36.6 自验后主动回指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，指导独立复核并直接续派，无需用户转发。允许按需委派 6.1 Sol、6.1 Terra、Luna，档位按任务；首次消费默认只需一个新的 Sol/high、fork_turns=none 子代理，不复用已学会对象/字段的 `public_entry_r36`，不另开用户侧线程。

主执行者读 AGENTS、ACTIVE E、当前 app-dev、§74–75，核统一反馈与并行写集。复用 r36 锁定 SDK `e38bfc15…` 的公共 client `905db333…`，运行仍是 r35 正常包外签名件 `ecf8890e…`。这两种身份分别记录，不能因换 Python 客户端把原二进制称为 r36 重编。未发生生产改动时不再导出 SDK、复制 target 或重跑旧绿色。

### 75.2 实际起点与不泄漏答案的单次消费

主执行者启动可辨识私有实例，用已有公开动作准备当前可写卡片及一个可辨识未应用草稿。其它字段/卡片的完整基线由主执行者私下留存；不修改业务产品规则、权限和集合内容来让模型容易通过。复用原应用随附 README，不新增含正确 owner/字段/命令顺序的专用攻略。

只给新消费子代理：实际 descriptor、r36 公共 CLI 入口、原随附 README、自然语言要求与自己的记录目录。要求例如：

> 先说明当前选中卡片的打印任务已应用值、未应用草稿、可用动作和限制，并在写前记录判断。只把当前卡片的打印任务改为「公开首用复验🙂37」并应用，保持其它字段和其它卡片不变；最后从公开入口重新读取确认。

沿 §72 限定它通过公开文档、CLI 帮助与实时回包取得目标/字段/权限/版本/参数，不读源码、旧报告、测试、私有驱动、截图或 AX，不安装/加载 skill。不要向它透露任何实际 ID、字段名、初始值、命令序列，也不要提前解释 r36 修了什么或提示如何避免 r36 的卡点。不要把「改其它卡片为零」变成必须逐个读取整个权限空间的消费要求；主执行者承担完整非目标保持核对，不能为了统计齐全强迫模型扫描不存在对象。模型自行选择读取路径，实际额外探测仍保留。

保留初始 prompt、任何后续消息、真实命令/退出码/原始回包、首次写前判断和结果。首次期间不从旁代做正确请求；必要提示后标明 guided。fork_turns=none 仍有宿主通用规则/记忆注入，如实描述任务历史隔离，不声称独立于所有先验或执行沙箱。

### 75.3 验收与实际障碍修复

独立核当前选择与 accepted 普通结构/owner 归属、draft/applied 区分、动作 grant、最新 CAS、精确目标字节和版本；先编辑时 applied 保持，Apply 后值一致，非目标字段和其它 owner 保持。最后主执行者才核同窗受影响画面/必要 AX，图不用于给消费模型指路。正常关闭自己的实例并确认端点释放。

如实比较发现路径：是否找到普通控件对应 owner；是否把权限预留槽当对象；是否遇到具名拒绝后能按公开说明恢复；是否必须靠未公开信息。记录足以说明路径的实际调用和拒绝，不以预设调用次数、耗时或「零错误」刷通过，不用不同任务负载的数字宣称效率提升。一名模型一次成功仅支持这一有限正常消费。

有真实阻碍则先保存原件，查询同问题并按责任写集原子认领。可在同一目标内直接修公共客户端/公共说明、应用绑定授权或确证的共同契约缺陷；先找已有公开结构与目录机制，不硬编码样例、不把 scope 改成伪目录、不绕开版本/只读或把只读变隐式写入。根因/跨线程安全不清时集中回指导，其余独立工作继续。修后只跑能区分该失败的反例和受影响正常链；若宣称修后无提示首用，再用新的任务上下文，保留首次失败。

若 r36 消费直接成立，不制造 issue 或为了数量改代码，也不再加一轮重复盲用。完整集合目录、模型操作任意屏外对象及其它平台不是本包隐含门；仅在本次实际任务需要但公开机制不足时登记准确缺口，不预先扩成新协议工程。

### 75.4 交付、反馈和容量

结果在本任务唯一新增节、交付唯一新节、ACTIVE E ≤600 字集中说明实际成功/卡点、是否给提示、源与 SDK/二进制身份、公开前后及画面一致、未验边界。没有生产变化就复用 r36/r35并写限定验收；有修复只提交 pending_review，保留跨轮失败累计，指导独立批准。共同变更汇合一次最终锁包并由同一正常包外应用消费，Python-only 变化准确复用编译输入，不混入其它线未认领改动。

遵守 [容量规则](../../AGENTS.md#artifact-space-budget) 与 [验证投入](../../AGENTS.md#verification-value)：产出前重查空间，默认新增≤10GiB、峰后≥20GiB。复用 SDK/构建目录；只保留实际失败、公开回包和必要画面，日志有界。无新源/失败不重复单测、签名、全尺寸/IME/VO/性能矩阵；finally 按准确身份退场并清本线端点，给新增/保留/释放账。不动用户实例与 H/W/L，不 stage/commit/push/发布，不改 skill。自验结束主动回指导，不等待用户重新发开工提示。

<a id="public-entry-r36-client-first-use-r37"></a>
## 76. r37 修后实际首用成立，窗口画面待验（2026-11-17）

新 GPT‑6.1 Sol/high 用 `fork_turns=none` 启动，宿主通用注入保留。只提供实际私有 descriptor、已批准的 r36 公共 CLI、原随附 README、业务要求和原件位置，追加提示 0。模型用普通概览、结构和定向读取确认 `cardA`/6301。打印任务靠控件的 `operation_resource_id` 定位，Apply 和 Cancel 的显式 ID 为 `-1`，公开 `RELATION TARGETS` 和 action grant 确认同一 owner。写前判明「资料 A」与「封面四色待审🙂」及可用动作。先编辑后 Apply，context 1→2→3，草稿/已应用皆为「公开首用复验🙂37」v2。主执行者验证中间 applied 保持、目标其它字段及 29 张卡的 261 字段和默认预设八字段保持。16 个记录调用含帮助，均 exit 0，服务器拒绝 0。模型附加的干净状态应禁用 Apply 的离线断言失败，实际启用状态与 r36 同版一致，无后续写入。 [原提示](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/setup/consumer-prompt.txt) · [写前](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/consumer/before-write.md) · [模型收据](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/after/model-receipt-audit.json) · [独立复算](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/after/independent-verification.json)

公开场景 57 已接受、Metal 完成。实机取图时 macOS 锁屏，呈现状态 `unavailable`，AX 和各取图通道原件均保留。视觉收据 skipped，实际画面仍待验。持续锁屏后用 macOS 标准退出按确切 PID 和 bundle 退场，同一进程 54393 exit 0、私有端点清除。复用 r36 full SDK `e38bfc15…` 的 client `905db333…` 与原 r35 签名件 `ecf8890e…`。此次首用业务与环境边界交指导复核，未新增生产修改或反馈 issue。限定证据只覆盖这一当前选中卡片的正常公开消费。 [交付](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/README.md) · [锁屏与场景](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/visual/locked-capture.json) · [视觉收据](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/visual/finish.json) · [退场](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/runtime/exit.json) · [冻结](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/frozen-files.json) · [容量](../../work/prototype-public-observation-20261114/r37-r36-client-first-use/space-account.json)

<a id="public-first-use-r37-guidance-acceptance"></a>
## 77. r37 公开业务链限定验收（2026-11-17）

独立核 139 冻结文件、已批准 r36 客户端及 r35 签名身份，重解码两笔 CAS、草稿/应用和非目标保持，接受新上下文模型的这一次公开业务消费。16 次 CLI 全成功，实际发现路径没有扫描权限预留槽。其它卡片比对本轮由父代理承担，故不把 80→16 当客户端净效率提升。模型附加的 Apply 禁用预期与既有公开 CAN_APPLY 契约不符，保留断言原件，不视为新缺陷。没有新的修复/提交，既有 completed 不变。 [复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/public-first-use-r37/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/public-first-use-r37/audit.json)

锁屏下实际画面未取得，公开 accepted/Metal/overlay 57 不等于显示器呈现；视觉 skipped 和正常退场成立。保留此门，桌面自然可用时补同版受影响画面即可，不为此重跑陌生模型或反复换截图方法。

下一步沿首版“手写/生成共同操作”推进屏外对象发现。Mixed Form 公开资源只有默认 owner，逻辑 30 个对象仅物化 [0,7)，collection_indexes 为空，这是普通消费者未接已有集合目录的缺口。共同编码/版本/有界读、原型宿主与工作区、Windows 的相关已完成反馈均复用；不把同一个协议重新实现，也不抢他线。下面明确授权接入和受影响修复。

<a id="ordinary-collection-public-discovery-next"></a>
## 78. 下一完整包：普通集合的公开目录与屏外对象操作

### 78.1 唯一目标与接续责任

**正常 macOS Mixed Form 的同一业务集合，不依赖当前物化行、截图或权限 ID 猜测，就能公开发现所有当前逻辑可见对象及其真实操作归属；模型按名称找到一个当前屏外对象，通过现有选择/草稿/应用入口精确修改，并与原窗口/owner一致。** 接通已有目录能力，修实际接缝，不创建新的 Agent 服务、第二份数据模型或粒子/组件包工程。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 继续 GPT‑6.1 Sol/max，按 §36.6 自主完成整包并回指导 `01a1b890-7031-7561-96d6-63338d64e3f5`。可按需委派 6.1 Sol、6.1 Terra、Luna，思考档位/数量依任务；写集、同 target 构建和桌面串行。指导独立复核后续派，无需用户再次确认。

开工读 AGENTS、ACTIVE E、app-dev、§77–78，识别当前包外应用的实际依赖、查反馈及并行认领。r36 SDK `e38bfc15…` 与 r35 正常签名是已验基线；当前主树和他线增量先对比再选择编译输入，不用整树覆盖冻结包。需要 Cangjie 修改时加载仓颉技能。既有主任务/反馈状态不新建竞争台账。

### 78.2 复用入口与责任判定

共同实现已存在：`runtime/cjgui/src/composable_ui_collection_index.cj` 的 `CjguiComposableUiCollectionIndexRow/Facts`、`CjguiComposableUiCollectionIndexProjection` 和 range helper；`runtime/cjgui/shared_operation_core/README.md` 的 “Collection catalog: reaching objects that are not on screen” 及既有 `context-summary`/`collection-index` 客户端；原型宿主 `prototype_collection_index.cj`/桥的 `resources/readRange` 是实际接入例子。

当前普通模板的真实业务在 `templates/macos_application/mixed_form/src/domain.cj`、`preset_cards.cj`（`PresetCardCollection/PresetCardList`）与 `main.cj`。复用它们已有集合顺序、筛选/排序、稳定 key、选择、每卡 owner、物化区间及 SELECT_CARD 等动作。原型宿主的 SELECT_RECORD 名称不能硬套该消费者，动作目标与参数以当前公开声明为准。代码图未覆盖仓颉符号时，按 AGENTS 用当前源补证，不将索引未命中当能力不存在。

优先在这个正常模板/领域公共外观接资源声明、已有 READ_RANGE 和最小授权，仅对真实目录资源开放读取。共同 helper 如有可区分反例才最小修其责任处；不把样例业务塞入框架、不复制另一套序列化/分页/版本状态机。新增资源身份由应用声明并可发现；预留权限槽不是 live 资源，不扫描猜测、不扩大所有资源授权。

### 78.3 最小实现与针对性反例

先保留当前 RED：同一实际连接的 WINDOW_COLLECTION total=30、物化 [0,7)，普通摘要无 collection_indexes，不能从目录获得屏外卡片身份。查询已有反馈，若没有该模板接入项则登记新问题，准确分类为应用接入/易用性缺口，实修前认领实际写集；不重开已批准的通用集合协议问题。

发布由**同一当前业务视图**派生的目录，包含 total/visible/物化区间/稳定 key/可读名称/acting owner 关联，以及既有 catalog version 与字节边界。随筛选/排序、增删/换绑和选择的相关事实变化，由共同投影版本机制出新版本；不要把 catalog version 当业务 expected_version。名称/键按共同编码处理，不另写简化解析器。

针对本次接线补最小反例：正常目录包含逻辑可见但未物化的真实对象、不含不存在权限槽；一次目录读取前后，选择/草稿/业务版本和 viewport 不变；一次改变当前投影后，旧 catalog version 的续读具名拒绝，新读精确对应现有顺序和归属；空筛选返回合法空目录。复用已有公共 helper 对转义/字节预算/非法范围的绿色，只有本次改动影响才重跑。不给每一个已有动作新开矩阵。

### 78.4 一条实际消费链

同一正常包外应用启动，保持当前卡片及未应用草稿作为非目标基线。先仅通过公开入口读概览→发现目录→有界读取，从目录中的名称确定一个实际未物化对象（例如当前正常数据中的“卡片 25”）。让一个新的 fork_turns=none 模型只拿 descriptor、随包客户端、原公开说明和自然语言任务，完成：识别该对象及可用动作、通过现有公开选择入口关联正确 owner、将其打印任务改为固定标记「屏外公开接续🙂38」并应用、重新读取确认。不给实际 key/owner/字段/版本/命令序列，也不把父代理的完整基线发给它。

主执行者先自行验证接线的技术正确性，再只做这一条真实模型消费；并独立核原卡未应用草稿、非目标字段、其它 owner 保持。若不存在可公开完成任务的必要信息，保留首次卡点再修最小责任，不教答案后宣称无提示成功。读取不引发选择、焦点、滚动或实体化；显式选择/揭示继续执行本应用既有语义，分开记录，不能拿选择后的滚动证明目录读取有副作用。

末尾检查已接受结构/窗口投影和业务一致。桌面可用时，按既有公开 reveal 或正常滚动核一张受影响实窗，并在同次图中补 r37 留存的「公开值与画面一致」门；这是新同版实例对照，不改写 r37 锁屏原件为已拍到。**若仍锁屏，仅做一次状态确认和一次适用取证尝试，记录实际画面待验；继续源码/公共链/反馈/交付，不反复调用多种截图、不等待解锁或改系统设置。** 该环境限制不阻塞其余已授权工作。正常关闭自己的实例与连接。

### 78.5 同源交付与集中回接

原模板是 SDK 公开建项内容，修复应落权威模板并回接现有真正包外消费者，不只修私人验证副本。相关生产改动汇合后按现有 source-lock 流程导出一个最终 SDK，由同一包外应用正常构建/运行受影响链；记录模板/公共 helper/客户端到底改了什么，source_fix/sdk_inclusion/consumer_verification 分开。没有改到的 renderer/生命周期和已批准 r33–37 证据按原身份复用，不另建全套应用或多平台包。

本任务追加一个结果节，交付追加唯一编号，ACTIVE E≤600字。实修只提交 pending_review，历史失败累计保留；无新缺陷的消费结果如实记录。集中报告必须写本次新增的可复用能力、公开发现路径和拒绝边界、实际 SDK/编译身份、画面是否取得及余项，不能只报测试数量。根因/公共契约有实质风险仍不明时交指导，其余工作继续，不逐文件请示。

遵守 [空间规则](../../AGENTS.md#artifact-space-budget) 与 [验证投入](../../AGENTS.md#verification-value)：开工和导出前重查余量，新增默认≤10GiB、峰后≥20GiB；当前约179GiB只作前次观测。复用已有一个构建目录，保留当前/上一可用 SDK 和必要 RED，不按轮复制整套树；finally 按准确身份清理自有进程/端点并记新增/保留/释放。用户实例、未知目录与 H/W/L 不动；不 stage/commit/push/发布，不改 skill、不复活旧全平台/IME/VO/性能门。完成直接回指导等独立结论，指导继续续派。

<a id="ordinary-collection-public-discovery-r38"></a>
## 79. r38 普通集合公开目录与屏外操作（2026-11-17，待独立复核）

r35 原签名普通集合逻辑 30、物化 [0,7)，摘要无目录。开启排序再新增，定向读取已见活 card31/6331，而窗口仍报 30。r38 在模板三份源接同一普通集合的既有共同目录、投影版本和有界 READ_RANGE，给该目录 6290 授范围读。增删换绑通知已有筛选排序缓存。初始 30 项与真实对象对应，分页和 96 字节前缀成立。目录读前后业务、选择、焦点、几何和已接受物化一致；卡片资源范围读拒绝，旧分页返回 `version_conflict`。空筛选有合法 0 行目录，排序中新增和删除 30→31→30 与视图同步。 [原反例](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/red/stale-order/verification.json) · [技术验证](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/fixed/technical/verification.json)

GPT‑6.1 Sol/high 用 `fork_turns=none` 消费，保留宿主通用注入，追加提示 0。仅凭公开摘要、目录和普通结构确定「卡片 25」零基索引 24、card25/6325 和集合选择目标 6200。实际 SELECT、编辑、Apply 最新 CAS 把 context 7→8→9→10，最终草稿/已应用为「屏外公开接续🙂38」v1。A 未应用草稿、29 卡 261 字段、默认预设及目标非打印字段通过独立对照。接受场景 76 的详情与业务一致，选择后列表仍物化 [0,7)。 [原任务输入](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/setup/consumer-prompt.txt) · [实录](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/consumer/offscreen-report.md) · [独立复算](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/fixed/model-after/verification.json)

`source_fix` 回接权威模板及真正包外应用，`sdk_inclusion` 为 r38 full `89547dad…`，680/653 核验且闭包只改三份模板源。正常构建 483/465/2/2，严格验签 `5fd2d6a1…`。`consumer_verification` 为本次正常 macOS 真实链。锁屏一次状态检查和一次取图失败，实际画面仍待验，私有同 PID exit 0、端点释放。反馈 `dc9200f8dc9e4813a55d7c4523e25b4e` / `e08ac60836dd4617bfb08f5ecb28eccf` pending_review，实修失败 0。 [交付](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/README.md) · [构建身份](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/fixed/sdk-build-identity.json) · [锁屏](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/visual/session.json) · [退场](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/fixed/run/exit.json) · [冻结](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/frozen-files.json) · [容量账](../../work/prototype-public-observation-20261114/r38-ordinary-collection-index/space-account.json)

<a id="ordinary-collection-r38-guidance-approval"></a>
## 80. r38 独立批准与后续取舍（2026-11-17）

`dc9200f8…` submission `e08ac608…` 经 review `841ae61885d047afb5142c4310a42be0` 批准 completed，实修失败 0。独立核 438 冻结文件、10 源快照、28 提交归档、两 SDK 和正常包外编译签名；重算原排序新增 RED、修后 30→31→30、有界目录/拒绝/纯读、模型三笔 CAS 及非目标保持。批准模板接入、排序结构失效修复和这条屏外公开消费；r37/r38 锁屏实际画面保留未验。 [复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-catalog-r38/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-catalog-r38/audit.json)

本轮源含 REBIND 的结构通知，现场尚只覆盖排序增删；目录又将当前业务顺序/关联与已接受物化事实组合。同数量换绑需要一条正常续用证据，不能仅凭潜在时间窗口定性为 bug。下一包聚焦这条真实公开动作、旧身份拒绝和新身份继续编辑，避免继续重复陌生模型首用。它服务首版“共同信息与正确对象操作”；其它平台、全套无障碍和性能门按原责任保留。

<a id="ordinary-collection-rebind-continuation-next"></a>
## 81. 下一完整包：集合换绑后的公开身份与正常续用

### 81.1 唯一目标、授权与基线

**同一正常 macOS Mixed Form 中，一个稳定卡片 key 换到新业务 owner 后，公开目录、普通详情和实际写入归属保持可解释；旧身份不能误写新对象，重新发现后能继续编辑和应用，其他卡片草稿不受影响。** 先查现有实现，保留实际反例再修；如果原实现已经正确，交这条有限正常消费，不为完成任务制造代码改动或新 issue。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 继续 GPT‑6.1 Sol/max，按 §36.6 自主实施、自验并回指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，无需用户再发开工。可按需用 6.1 Sol、6.1 Terra、Luna，明确写集并串行使用相同 target/桌面；不另建用户侧线程。

开工读 AGENTS、ACTIVE E、app-dev、§80–81，查统一反馈与并行认领。复用 r38 full SDK `89547dad…`、正常包外签名 `5fd2d6a1…` 和原 public client；身份和实际依赖分别核对。没有源变化不重编/重导；不要因主树并行变化整树覆盖冻结包。需要仓颉修改时加载仓颉技能。

### 81.2 既有责任与可区分问题

复用 Mixed Form `domain.cj` 的已声明 `REBIND_CARD`、目标授权和 CAS，`preset_cards.cj::PresetCardCollection.rebind/keyForOwner`、`PresetCardList.syncFilter`、`PresetCardIndex.project`，共同 collection index projection/range helper 以及既有 accepted scene 结算。换绑语义是稳定 key 指向一个新 owner；生成区域、普通控件和外部动作沿已有身份机制，不另造目标路由或双份草稿。

当前 `project()` 会检查活动/accepted/submitted/pending 状态与集合数量，再读取当前顺序和卡片关联。只把“同数量变化是否可能让对外事实混用不同阶段”当待区分问题。**不同独立请求允许观察到不同已提交版本；catalog version、业务版本、scene version 不应强行相等；业务已生效而画面待接受也不天然是错误。** 应核对每份响应所声称的事实：同目录版本必须对应同一字节内容；现时作用对象可被重新发现；若称为已接受物化/控件归属，其身份和阶段必须真实，不能把旧节点暗指向新 owner。

已有 r25 工作区换绑及 r38 排序增删证据按原身份复用，不将它们冒充本次普通模板同数量换绑，也不重做整个旧矩阵。不得通过读取隐式刷新/选择/滚动、固定 sleep、重投写入或关闭版本保护来避开真实问题。

### 81.3 一条有限正常链及必要反例

1. 用同一正常签名包外应用和私有数据启动，公开发现一张可换绑卡片及另一个非目标草稿。记录目录前缀/目录版本、真实 key/owner、业务版本、草稿/应用与接受结构。启用已有排序，使换绑标题或 owner 确实影响排序；使用公开声明允许且未占用的新 owner，不能猜权限槽就是活对象。
2. 走现有公开 REBIND，集合数量保持不变。以实际动作结果、公开读取与窗口进度做有界观察，保存首个响应和接受后的响应，不用重复写操作“刷绿”。如果无法自然观察到接受前间隔，诚实写未覆盖；只有明确源码疑点值得区分时才采用最小确定性测试，不能添加生产延时或诊断接口。
3. 验当前目录的同 key→新 owner、新名称/排序、选择和物化含义，旧目录版本的范围续读按现有契约拒绝。分别保留一次旧业务版本请求、以及重读业务版本后仍使用已退休 owner 的写请求；应具名拒绝且新 owner/其它对象不变，准确记录先命中的拒绝条件，不要求凭空发明新错误名。
4. 沿新目录重新发现新 owner、字段和权限，合法编辑→中间 applied 保持→Apply→公开精确读回；另一张卡片未应用草稿及非目标字段保持。核已接受普通详情确实绑定新 owner。不要为了复算强制模型扫描所有授权槽；复用已有定向对照驱动，不再安排重复陌生模型盲测。

同时检查现有 REBIND 对 newOwner 的约束是否足以保持公开操作不歧义。仅在当前公开契约或确定性反例证明“传另一个活 owner 会导致错对象读写”时，补这一小反例并在同包修责任处；不得把所有共享 owner 场景一概禁掉或引申为全框架唯一 ID 重构。

桌面自然可用时，按 agent-desktop 语义动作完成一次换绑后正常字段输入与公开读回，最后核一张受影响画面，注明是新实例证据，不改写 r37/r38 原锁屏事实。若仍锁屏，只确认一次、适用取证一次，保留人侧/画面未验并继续可独立完成的公开链与交付，不反复撞桌面、不等待解锁或改系统设置。最后正常关闭自有实例、核端点退役。

### 81.4 修复边界、交付与收尾

有真实失败就保留原版 RED，查重并原子认领实际文件；在同一目标内授权修普通模板接线、公共读写事实以及被证明有缺陷的共同身份/接受结算责任处。共同问题先找现有实现/调用及相关参考；不复制协议、不硬编码卡片、不把样例规则放入 native。没有实际错误就不要扩写核心。根因或跨模块安全仍不明确时集中带反例回指导，其余独立工作继续；失败历史跨轮保留。

修后只验证能区分原错的反例与上述连续链，汇合一次同源 SDK，并由同一真正包外应用正常重建消费；模板修复落权威模板，不能只改私有副本。纯验证则完整复用 r38 身份。既有输入、剪贴板、关闭、动效、VO/IME、性能和 H/W/L 不重开，未触及的 SDK/平台范围不冒称已修。

结果追加本任务唯一新节、交付报告唯一新编号、ACTIVE E≤600字，说明实际问题或被排除的假设、源/SDK/消费者身份、旧拒绝与新续写、画面边界、反馈与剩余。有实修仅 submit→pending_review，指导独立复核；无缺陷只交限定证据。按 [容量规则](../../AGENTS.md#artifact-space-budget) 和 [验证投入](../../AGENTS.md#verification-value)，产出前核余量，默认新增≤10GiB、峰后≥20GiB；复用一个构建目录，保存必要 RED/原回包，finally 精确清理本线实例与端点并给新增/保留/实际释放账。不动用户实例或并行写集、不 stage/commit/push/发布、不改 skill。完成直接回指导，指导继续续派。

<a id="ordinary-collection-rebind-r39"></a>
## 82. r39 普通集合换绑、旧身份拒绝与继续应用（2026-11-17，待独立复核）

r38 正常签名件先通过空闲 owner 的换绑及续用。决定性反例是把 `cardB` 换到另一现存卡的 `6303` 后，目录两个 key 共享同一 owner。显式选中 `card03` 后向其公开 owner 编辑，业务返回成功但实际写入 `cardB`。r39 在 Mixed Form 卡片分配处拒绝已占用号，ADD 沿已有游标跳过已占用号。正常包外 r39 签名实例验证同一冲突返回 `owner_in_use`，所有卡片、目录字节、版本和已接受场景保持。 [r38 原版结果](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/original/probe/verification.json) · [r39 修后结果](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/fixed/probe/verification.json)

30 卡同数量的合法 `6302 → 6500` 保留 `cardB`，新名称和排序对应新 owner，已接受普通详情绑定新 owner。旧续读 `version_conflict`、旧业务 `stale_version`、刷新后退休 owner 写 `unknown_target`、读 `unknown_resource`。重新发现后编辑、Apply 并精确读回「换绑公开续用🙂39」，29 张非目标卡及默认资源保持，包含 A 的未应用草稿。两版首批连续读都已结算，接受前间隔未观察到。 [字节核对](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/fixed/raw-read-audit.json) · [应用前](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/fixed/probe/middle-draft-and-applied.stdout) · [应用后](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/fixed/probe/final-owners.stdout)

r39 full SDK `6a1a21e8…` 与正常包外签名 `466a184a…` 已核，四项模板源锁差异，3 项换绑测试通过。锁屏单次取图无活跃显示，普通桌面输入和实际画面保留未验。两个自有实例正常退出并释放端点。反馈 `111d925570b942cf83edaa2707e95e69` 提交 `pending_review`，实修失败 0。 [交付证据](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/README.md) · [构建身份](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/fixed/sdk-build-identity.json) · [反馈](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/feedback/submit-result.json)

<a id="ordinary-rebind-r39-guidance-rework"></a>
## 83. r39 独立复核：活动碰撞修复成立，自动分配遗漏退回（2026-11-17）

独立核 473 冻结文件、12 源快照、33 归档、r38/r39 两 SDK 及正常包外编译签名，原版活动 owner 冲突错写与修后拒绝、合法换绑/旧请求拒绝/新 owner 应用和其它卡片保持均成立。原实窗边界、接受前间隔未观察到也如实保留。 [提交复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-rebind-r39/audit.json)

但自动 ADD 的新循环只检查活占用，未覆盖“用过后退休但游标尚未越过”的 owner。独立在相同 r39 签名 `466a184a…` 运行公开反例：cardB 6302→6331→6500，再 ADD 生成 card31/6331；用最新 context v3、draft CAS 0 向缓存旧 6331 写 `ABA_OLD_OWNER_MARKER_39`，成功 3→4，标记落 card31，原 B/6500 保持。不是旧 context 检查失效，而是自动分配令旧标识重新指向另一对象，违反当前分配责任的既有承诺。 [复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-rebind-r39/REVIEW.md) · [原请求/响应](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-rebind-r39/aba-probe/completed.json) · [独立重解码](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-rebind-r39/aba-audit.json)

`111d9255…` submission `d07d51eb…` 经 review `042ed482a87f4df6bdc54218880b2791` 退回 rework，实修失败累计 1。只续修自动分配的退休历史，不推翻本轮已有 GREEN、不重开 r38。显式回绑用于既有工作会话恢复测试，保持现有语义；不能将自动分配修复扩大成全框架 ID 永不可复用或禁止多个视图共享 owner。复核私有 PID 18002 以 SIGTERM -15 清理并核端点释放，此反例未验正常关闭，不混入原提交的正常退出证据。

<a id="ordinary-rebind-retired-allocation-rework-next"></a>
## 84. 完整返工包：自动新增不复用换绑后退休的 owner

### 84.1 目标、执行者与已通过基线

**保留 r39 的活 owner 唯一性修复，使普通 Mixed Form 的自动 ADD 不把曾成功分配/换绑后退休的编号分给另一张新卡；旧编号请求拒绝，新卡和换绑后的原卡都能正常继续编辑。** 这是 §81 的同一身份正确性收口，不另起框架全局身份协议、组件包或新示例。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 以 GPT‑6.1 Sol/max 继续。按 §36.6 允许按需委派 6.1 Sol/Terra/Luna；相同 target 与桌面串行。读取 AGENTS、ACTIVE E、当前 app-dev、§83–84，查同一 issue `111d925570b942cf83edaa2707e95e69` 的最新 review 和原件，以真实 actor 续领，不新建同义 issue、不清零失败 1。仓颉修改加载仓颉技能，原子认领实际文件后再改。

复用 r39 锁包 `6a1a21e8…` 与已签名包外应用 `466a184a…` 的实际 RED，以及已验的活动冲突拒绝、同数量正常换绑/目录/版本/应用链。保留这些 GREEN 和原 SDK/签名供对照；不用再次构建旧版或重跑完整 §81 才开工。独立反例已经使用最终二进制，不是源码模拟。

### 84.2 精确责任与明确取舍

责任入口为 `templates/macos_application/mixed_form/src/preset_cards.cj::PresetCardCollection` 的 `nextOwnerValue`、`addCard`、`rebind`，业务两入口继续共用 `domain.cj::executeRebind`。现有自动分配注释声明退休编号不能被后来的对象自动复用，而 `resourceIdInUse` 只知当前活占用。成功 REBIND 可临时占住未来游标号，离开后这个事实消失，是本次确定性反例的原因。

在同一分配责任内保留成功用过的 owner（初始化种子、成功 ADD、成功 REBIND），自动 ADD 在现有分配次序中跳过这些号及固定资源。可以用已用编号集合或等价的最小机制，具体实现由执行者核现有工具后决定。失败换绑/新增不得改变业务、分配身份或草稿。避免仅把游标跳到任意大 newOwner+1、使下一张卡落到现有授权范围之外；也不能靠客户端筛掉旧 ID、重读后自动替换 target、放宽 CAS 或静默重路由通过。

**本轮保持显式 REBIND 的既有产品策略。** `input_scene_invalidation_test.cj` 有 6302→6400→6302 后工作会话恢复的正控，不应为自动 ADD 修复删除它或全局禁止显式回绑。自动分配不复用历史号与用户明确要求回绑是不同操作；同步校准注释/README的承诺，不能宣称所有显式场景下旧 ID 永久不存在，也不修改跨窗口共享 owner 的框架规则。新进程沿原 endpoint 身份隔离，本轮不引入跨进程永久 ID 仓库。

### 84.3 必要反例与一次最终正常消费

补一项能区分现错的确定性测试：初始 next 自动号 6331；B 合法换到 6331 后再换到 6500；自动 ADD 必须得到从未用过的合法新号，不能是 6331。保留 r39 活占用拒绝、立即跳过活占用号、旧 owner 退休及显式回绑/恢复相关正控；只跑受影响过滤，准确记录跳过数量，不复跑框架全矩阵。

最终同源正常包外应用重放同一公开序列，原输入和新判据分开保留：

- 公开发现、两次成功 REBIND 后，B 当前 owner 和值正确；新 ADD 的目录行指向新的真实 owner。
- 使用**最新业务版本**和旧 owner 6331 发编辑，应具名拒绝，B、新卡、其它对象与相关版本保持；陈旧 context 拒绝不代替这条身份门。
- 从目录重新发现新卡，合法编辑→草稿读回→Apply 成功；B 和一份非目标未应用草稿保持。补一次已活 owner 冲突拒绝即可，不重跑全部排序/分页/陌生模型流程。
- 核受影响 accepted 普通控件归属与目录/owner；桌面可用时一次正常输入和最后画面对照。仍锁屏按一次确认/一次适用取证保留未验，继续独立工作，不等待用户、不更改锁屏设置。

原反例 `retired-read.stdout` 实际读取新 owner 6500，不能写成它证明了 6331 的中间拒绝；最终应按真实请求名字及内容报告。复核实例的 SIGTERM 只是私有清理，不是正常关闭通过。自验自己的最终实例按正常退出优先，异常保留原件后精确清理，不让另一进程结果替代。

### 84.4 同源交付、反馈与收尾

修复落权威模板并同步当前真正包外消费者；汇合后用既有 source-lock 一次最终导出，保留精确模板/SDK/普通编译/签名身份，受影响正常链运行该最终件。无关共同/native/client和并行树不带入；不另复制完整消费者树。遇同问题实质失败按累计规则复盘，带新反例集中回指导，独立工作继续。

只向同一 issue 提交 pending_review，source_fix/sdk_inclusion/consumer_verification 分开，失败 1 保留，不自审。任务追加一个结果节，主交付追加唯一编号，ACTIVE E≤600字，报告实际行为、原反例改变、正常消费与未验范围。按 [容量规则](../../AGENTS.md#artifact-space-budget) 和 [验证投入](../../AGENTS.md#verification-value)，产出前核余量，新增默认≤10GiB、峰后≥20GiB；复用一个构建目录、保留当前/上一可用及必要 RED，finally 精确清自有进程/端点并给容量账。不动用户实例/H/W/L、不 stage/commit/push/发布、不改 skill。完成直接回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 复核及续派，不等用户重新催。

<a id="ordinary-rebind-retired-allocation-r39"></a>
## 85. r39 返工交付：自动新增跳过退休 owner（2026-11-17，待独立复核）

Mixed Form 集合记录成功使用的 owner，自动新增沿原游标跳过退休号和固定资源。显式回绑仍可恢复当前空闲的编号，工作会话恢复正控通过。用返工签名件逐参数重放独立原四条请求，B 仍按 `6302 → 6331 → 6500` 换绑，ADD 生成 `card31/6332`。最新业务 v3、草稿 CAS 0 向 `6331` 写返回 `unknown_target`，ADD 前后定向读都返回 `unknown_resource`。全部活对象、目录字节和业务版本保持，活 owner 冲突仍拒绝。 [原件](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-rebind-r39/aba-audit.json) · [重放核对](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/retired-owner-rework/fixed/public-replay-audit.json) · [验证](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/retired-owner-rework/fixed/probe/verification.json)

从目录重新发现新卡后，编辑和 Apply 精确读回「新卡自动分配续用🙂」v1。核已接受的 B/6500 与新卡/6332 普通详情，B、A 未应用草稿和其他对象保持。三项模板源锁变化，返工 SDK `f8e5d8bb…`，正常包外签名 `a4924916…`，定向 5 项通过。接受前间隔仍未覆盖，锁屏普通输入与画面未验。返工实例正常退出 0 并释放端点。 [交付](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/retired-owner-rework/README.md) · [签名与构建](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/retired-owner-rework/fixed/sdk-build-identity.json) · [反馈](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/retired-owner-rework/feedback/submit-result.json)

同一反馈 `111d925570b942cf83edaa2707e95e69` 提交 `bbcf267d71f44bd39eb8a68e2d8dc6b9`，`pending_review`，实修失败累计 1。 [冻结清单](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/retired-owner-rework/frozen-files.json)

<a id="ordinary-rebind-r39-rework-guidance-approved"></a>
## 86. r39 返工独立批准与下一步取舍（2026-11-17）

`111d9255…` submission `bbcf267d…` 经 review `479d25bdb49d4eedb0b5404d8b3ee212` 批准 completed，失败累计 1 保留。独立核 235 冻结文件、10 源快照、37 归档及旧 473 原件；两 SDK 各 680 输出/653 输入，三项模板源锁差异，正常编译与签名一致。逐参数重放的退休 ID 反例已改变：新卡6332、旧6331写/读拒绝，32资源、目录与版本保持，新卡正常编辑应用和 B/A 草稿保持。最终接受 scene64 取 `apply-accepted-01` 同次原件，较早00批不冒称最终凭据。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-rebind-r39-rework/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-rebind-r39-rework/audit.json)

批准仅覆盖自动 ADD 历史避让；显式回绑到空闲旧编号仍允许。锁屏实际画面/普通输入和接受前间隔保留未验，不要求为了批准重跑旧完整矩阵。r36–39 已连续补齐普通公开发现、屏外目录与正确对象操作，下一包转向正常 macOS 建项和分发消费，避免继续只在同一个老消费者循环造证据。

公开建项和 bundle 资源解析是已有能力：复用 [Mac宿主契约](../../runtime/cjgui/MACOS_APPLICATION_HOST.md)、[正常创建器](../../runtime/cjgui/scripts/create_macos_application.sh)与 collaboration 模板。旧含空格/迁移证据保留，当前锁包的新建及独立 cwd 消费尚未由最近 Mixed Form 连续链证明。Windows `f8d9f613…` 的新建资源遗漏只是本次场景选择线索，不证明 Mac 同错、不接管 W；`25f7027d…` 菜单后输入观察也保持原平台归属。下面是一份完整已启用任务，不是等用户确认的草案。

<a id="macos-fresh-distribution-consumption-next"></a>
## 87. 下一完整包：macOS 当前 SDK 新建应用、资源自包含与搬迁消费

### 87.1 唯一目标与接续方式

**让正常开发者从当前已批准 SDK 新建一份含资源的 macOS 应用，经公开创建/构建入口得到可在干净工作目录启动、搬动后继续使用的 .app；发现真实建项、资源或公开连接障碍就修复并以同源正常消费收口。** 本包推进首版的可独立接入和分发能力，已有 UI/业务/协议直接复用；不新建 Agent 产品、组件包、第二套状态机或发布服务。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`，GPT‑6.1 Sol/max，按 §36.6 持续实施、自验、回指导 `01a1b890-7031-7561-96d6-63338d64e3f5`；指导复核及续派，无需用户转发。可按需用 6.1 Sol/Terra/Luna、按难度选档，明确写集并串行同 target 和桌面，不另开用户侧线程。

开工读 AGENTS、ACTIVE E、§86–87、当前 app-dev 与按需的来源/建项指南；查统一库相关症状和认领，真实 actor 原子认领后实修。有仓颉改动再按需加载仓颉技能。已完成的 r39 和更早 GREEN 保留，不重做其业务矩阵。无实证缺陷就限定交付验证结果，不为了“有修复”制造修改或同义 issue。

### 87.2 指定基线与旧资产复用

基线为已批准的 [r39返工 full SDK](../../work/prototype-public-observation-20261114/r39-ordinary-collection-rebind/retired-owner-rework/sdk-public-r39-rework-full-locked/)：content `f8e5d8bb0efe1af659f08f93904ef70ec117f126bd7254379765f5dc500f7a4c`，680输出、653输入。先核锁/清单，不能自动改用混有他线改动的“最新树”。采用包内 `scripts/create_macos_application.sh` 的 **collaboration** 模板，因为它通过 `cjgui_macos_app.sh` 声明已有 `composable-beacon.png`，main 使用 basename，适合检查真实资源消费。复用包内 normal runner、公共 client 与既有签名/溯源手段，不手工补模板漏文件后才宣称开箱成功。

历史同类证据按 [Mac宿主分发说明](../../runtime/cjgui/MACOS_APPLICATION_HOST.md) 和 [旧迁移交付](../plans/2026-09-23-incremental-text-style-binding-milestone.md) 按需取用，避免重造运输/解析工具。近期 r35–39 是已有 Mixed Form 应用接回 SDK 后重建，不代替当前版本从零创建；本包只新增一个确有独立用途的仓库外消费者构建目录，不能把旧 target/缓存/用户数据复制进去。

### 87.3 一次正常连续消费与搬迁短链

1. 从基线制作一份私有、可核哈希的干净分发根（已有对应 ZIP 就直接解压；只有目录则用现有打包方法保内容，排除 AppleDouble/缓存），放到仓库外含空格路径。用该根公开创建器创建一份全新 collaboration 应用，按生成说明构建。新应用先 identify；核 `run.sh`/依赖解析、source_origin/resource_origin、正常编译与资源/签名来源均落指定包。清除本次构建的显式 native-source 覆盖，不能继承工作树兜底。
2. 核最终完整 .app 中声明的图片/运行资源真实存在且与来源逐项匹配；从**不含同名 beacon 的非项目 cwd**正常启动同一 bundle，以公开 descriptor 和包内 client 发现当前内容/可用动作，完成该模板现有的一笔合法业务修改及读回，按正常入口退出并核端点释放。模型不靠截图找 owner，不注入私有动作或新调试协议；固定驱动明确标为回归消费，不称陌生模型盲测。
3. 将这一个已构建完整 .app 搬到另一含空格的本线私有路径，从另一干净 cwd 启动，核同一资源及公开连接仍可发现，读回/一次最短合法操作和正常退出。搬的是**发布形态的 bundle**，不是要求任意独立移动源码应用后仍能找到相对 SDK；移动源码和 SDK 只能按文档既有相对布局/重定位机制，不能凭本任务新增可重建承诺。需要对照时保留签名/哈希和原始请求，不常驻两份大构建树。
4. 桌面可用时只做一次受影响的正常界面输入与资源画面对照，最后核图片确实显示、状态与公开读回一致。bundle 含文件、READY、accepted/presented 或 stdout 都不单独等于图片像素通过。若仍锁屏，一次确认和一次适用取证后如实标未验，完成独立建项/身份/公开链，不反复截图或等待用户解锁、不改变系统锁屏；将必要补验条件回给指导，由指导安排，不伪称全链通过。

### 87.4 缺陷责任、允许修复与验证范围

按创建器复制/依赖路径→模板资源声明→runner打包→native现有图片解析→公开连接的顺序定位实际失败。Mac 文档允许相对图片先 cwd 再 NSBundle，干净 cwd 是排除开发文件掩盖的判据，不自行改变这个既有优先级。SDK 缺实际声明资源、错误相对路径或误导启动说明属于可修的公共消费问题；正常使用失败先保全 RED，再在其权威归属修，不只改私有消费者。

本包授权修复上述交付直接暴露的 Mac 创建器、模板、normal runner/打包与必要窄适配、对应公开说明及针对性测试。共同实现有实证缺陷时沿既有责任与其他平台调用核影响，再修共同处；新架构/公共语义不明确或与他线重叠，集中带反例回指导，独立工作继续。Windows `f8d9f613…`、`25f7027d…` 不因相似而认领/改状态或标已验，只在同机制证实时关联。

验证只用原失败反例和上述正常链；无改动复用已批准锁包，有改动以最小实际源增量沿既有 source-lock 最终导出并由这份新消费者正常重建验证。并行源差异不得静默混入，明确来源与未验范围。无需重跑 r36–39、全套 VO/IME/动效/性能、全平台或公证发布；不用 testing 模式证明普通 app 可分发，也不引入 Python/skill 为 GUI 运行时强制依赖。

### 87.5 交付、反馈和空间

同一任务追加一个实际结果节，主交付追加唯一编号，ACTIVE E≤600字；说明新建/资源/搬迁各自实际结果、修复入口或被排除假设、SDK/资源/二进制身份、公开状态与画面边界、反馈和剩余。实修经 attempt/submit 到 pending_review，由指导独立批准；无缺陷只交有边界的消费证据。新问题及时记录，失败历史不清零，不自批。

沿 [容量规则](../../AGENTS.md#artifact-space-budget) 和 [验证投入](../../AGENTS.md#verification-value)：先估新解压根/一个构建树/完整bundle的同时峰值，默认新增≤10GiB且峰后≥20GiB；复用现有工具，一个构建目录，最终留当前候选和必要对照，不能按每次启动复制SDK。新私有消费者归属在驱动明确，成功/失败/取消 finally 精确清本线进程与端点；保必要RED、请求/响应和身份，收尾给新增/保留/实际释放和余量。保护用户实例及H/W/L，不 stage/commit/push/发布，不改skill。完成主动回指导继续闭环。

<a id="macos-fresh-distribution-consumption-r40"></a>
## 88. r40 从新建应用到完整包搬迁（2026-11-17，待独立复核）

批准 r39 返工锁包经私有 ZIP 解压，用公开创建器新建仓库外含空格 collaboration 应用。正常构建同源，空 cwd 实际解码包内 beacon 并公开写读。基线标准 AppKit Quit 退出 0 仍留下 descriptor/socket，已保全原件和精确清理结果。权威模板接已有 Host 退出许可，原有关窗探针仍通过。 [交付与 RED](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/README.md) · [残留](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/normal/baseline-close/exit.json) · [源码差异](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/source/template-delta.patch)

r40 SDK `48bbc12a…` 唯一源锁增量为 collaboration `main.cj`。同一普通包外应用重建，签名 `a2882373…`。前后两处空 cwd 均核实际包内图片解码、两项自带库映射、公开发现和 v0→v1 写读，标准退出均由应用释放端点。完整 .app 搬迁保持 inode、六文件和严格签名。锁屏普通输入和实际画面未验。 [原路径](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/normal/final/verification.json) · [搬迁验证](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/relocated/verification.json) · [移动身份](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/relocated/move.json)

反馈 `537532d4e5934e639700f10910990335` 提交 `259c308ff313456a868d5fc217450bf1`，待独立复核，实修失败 0。 [提交](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/feedback/submit-result.json) · [冻结](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/frozen-files.json)

<a id="fresh-macos-distribution-r40-guidance-approved"></a>
## 89. r40 独立批准与默认 Host 退出新观察（2026-11-17）

`537532d4…` submission `259c308f…` 经 review `92d7d03960c749a6b3847a945feb347a` 批准 completed，失败 0。独立复算 164 冻结文件、2 源快照、33 归档，两 SDK 各680输出/653输入；批准基线 ZIP 的681文件、模式及无 AppleDouble 成立，源锁只增量 collaboration `main.cj`。最终普通编译、严格签名与完整 .app 搬迁身份成立。原版标准 Quit 退出0后遗留端点，修后原路径/搬迁路径均在驱动清理前自行释放；公开标题写读、实际包内图片解码及运行库映射成立。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/fresh-distribution-r40/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/fresh-distribution-r40/audit.json)

批准的是该内存任务模板显式接已有退出许可及正常分发消费。锁屏普通输入/图片实际像素仍未验，不把 decode/accepted 当可见通过，也不把模板恒 true 许可推广给有脏数据的应用。无需为此批准重跑旧矩阵。

另登记共同观察 `0c07252048144ed3ba04acf8bb144e89`（event `034b97670fa94aa48b804a8f89caf587`）：默认 Host 无 provider 时不持有 `exitApplication`；native 在无 key 窗口且 lifecycle owner 为0时可直接 `NSTerminateNow`，有 key 时却派发 consumer-owned Quit 意图。r40 原版是实际端点残留反例；源码还表明这是旧兼容分支，不能未经核对就声称所有 Host/Application 同错。宿主说明的默认 None 保持运行、Host/Application 区别与该路径需共同校准。旧 `c61db6fb…` 是已收口的应用退出接入/说明问题，保持 completed；本观察关联它和 r40，不复活旧修复或按标题自动合并。 [源码原件](../../work/prototype-host-workspace-20261110/guidance-review-20261117/fresh-distribution-r40/no-provider-source-excerpts.md) · [反馈原件](../../work/prototype-host-workspace-20261110/guidance-review-20261117/fresh-distribution-r40/no-provider-observation.json)

<a id="macos-default-host-quit-lifecycle-next"></a>
## 90. 下一完整包：普通 Host 默认 Quit 的许可、存活与连接收尾

### 90.1 唯一目标、执行者与基线

**让仍有活动 Cangjie Host 的 macOS 应用在标准 Quit 时遵循明确的退出责任：不因缺少 key 窗口而绕过应用许可或遗留公开连接；未许可时可继续使用，合法退出后由应用完成端点收尾。** 这是普通应用生命周期能力，复用现有 Host/Application 预检、commit、窗口退休和连接关闭，不为各模板再复制退出状态机。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 继续 GPT‑6.1 Sol/max；用户允许按需委派 6.1 Sol/Terra/Luna，构建 target 和桌面串行。读取 AGENTS、ACTIVE E、当前 app-dev/仓颉技能、§89–90，查询并原子认领新 issue `0c07252048144ed3ba04acf8bb144e89` 的实际写集，不认领旧 completed 项。完成自行回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 复核续派，无需用户转发。

批准 r40 SDK content `48bbc12a…` 和搬迁后签名应用 `a2882373…` 是显式许可正控；保留它的绿色分发链。r39 SDK `f8e5d8bb…` 下 r40 原版签名 `8be83f91…` 及 `normal/baseline-close` 已提供标准退出残留的真实 RED，无需重建旧版。复用 r40 私有消费者/构建入口和精确原件，禁止带入无关并行改动或回退已批准修复。

### 90.2 责任入口与兼容取舍

先用现有代码导航核 `macos_application_host.cj` 的 Host 初始化、`exitApplication`、普通 pump、`serviceHostExitAfterTurn`、`requestClose`/`close` 与 native `applicationShouldTerminate` 的 key/lifecycle-owner/pending/批量关闭路径。对照 `composable_ui_window.cj` 的退出意图保留和 `macos_application_host_standard_exit_test.cj` 的 legacy consumer-owned 正控。图覆盖不足回到这些精确源码，不把 not found 当不存在；公共/native/跨模块变化核影响，疑难机制按导航查本地只读参考，不引入外部框架依赖。

先区分 Host 和 Application 的真实契约，不能把文档一段默认行为不加区分套到两者。明确许可允许时继续现有预检→commit→实际窗口退休→连接关闭；拒绝、待决或缺少退出许可时，不能无条件允许退出或先关闭连接。默认 Host 的旧 consumer-owned 意图仍须可由应用消费并正常完成 `requestClose`/`close`，重复 Quit 不绕过拒绝、不丢意图、不重入提交；全部 Host 退休后无拥有者的正常 AppKit 退出保持可用。

优先在生命周期注册/运输/宿主结算的共同责任修，使有无 key 窗口不偷偷改变拥有者责任；具体最小实现由执行者据反例决定。不得用每模板添加恒 true、全局允许、atexit 删目录、手工清 pending、sleep/重试、长驻 activity 或 SIGTERM 把失败伪装成正常退出。`ui-only` 等有工作会话的调用方不应被机械放行，Application 默认 None 的独立语义也不能被混改。对应公开说明如有歧义随实际实现校准，不增设新审批或改持久数据产品策略。

### 90.3 针对性反例与一次最终正常消费

保留 r40 正常 RED，新增能区分默认无 provider、明确拒绝、明确允许的最小针对性用例；核重复请求、owner/端点保留、合法终态回收及 legacy 消费意图/程序关闭正控。只跑受影响过滤，记录实际 passed/skipped，失败先判断源码/产物身份，不能用 testing 构建代替正常应用交付。

最终同源正常包外应用走一条连续链：公开发现并合法写入→标准 Quit 未获许可时进程与同一连接仍活、正文/版本不丢→一次正常公开读写继续→通过应用既有公开生命周期机制明确许可→标准退出、exit0且端点在驱动清理前释放。可以用一个可控消费者分别覆盖 None/拒绝/允许，许可切换由应用正常逻辑承担，不能靠内部调试标志、清 pending 或新私有协议。显式允许的 r40 模板保持正控，不重跑完整新建/搬迁矩阵。

分别说明 key/unkey 证据。桌面可用时一次实际焦点和正常交互再最后核画面；若锁屏，一次确认后继续真实无 key 进程链，key 分支以适用的 native/窗口夹具补针对性证据并明确不是前台实操，不等待用户、不反复取图、不改锁屏设置。真正未覆盖的分支留未验，不能以资源存在、日志或 accepted 替代视觉。各次请求、源码/签名/SDK、owner前后值和清理前端点事实须能对应同一实例。

### 90.4 同源交付、反馈与空间

实修落权威共同源码、必要窄平台桥及相应契约说明，认领冲突先协调。汇合后一次普通构建、受影响检查和 source-lock 导出，由同一仓库外正常消费者验证新包。保留 r40/r35–39 适用旧绿，不扩全模板、VO/IME、性能或 W/H/L 矩阵；未验证平台如实保留。根因或安全方案不明的核心生命周期失败按既有累计规则带具体反例回指导，独立工作继续。

同一新 issue 记录 attempt 和 source_fix/sdk_inclusion/consumer_verification，只交 pending_review、不自批；在本任务追加一节结果，主交付追加唯一编号，ACTIVE E≤600字，报告解决的实际行为及未验边界。沿 [容量规则](../../AGENTS.md#artifact-space-budget) 与 [验证投入](../../AGENTS.md#verification-value)，复用一个构建目录，默认新增≤10GiB、峰后≥20GiB；保当前候选/上一可用和必要 RED，实际驱动 finally 仅清准确自有进程/端点并给新增、保留、释放、余量。保护用户实例和他线资源，不 stage/commit/push/发布、不改 skill。

<a id="macos-default-host-quit-lifecycle-r41"></a>
## 91. r41 默认 Host 的 Quit 许可和端点回收（2026-11-17，待独立复核）

默认 Host 纳入已有应用生命周期登记，无 key Quit 由唯一活动所有者在正常回合原子领取一次。默认 Host 的旧窗口消费和业务许可保持，既有关闭提交负责端点回收。最终正常包外同 PID 链实际三次无 key AppKit Quit。前两次未许可并保持同一连接、正文及 v1，随后正常续写 v2，通过现有提交动作明确许可 v3，第三次退出 0，端点在驱动清理前由应用释放。 [r40 原反例](../../work/prototype-public-observation-20261114/r40-fresh-macos-distribution/normal/baseline-close/exit.json) · [最终连续证据](../../work/prototype-public-observation-20261114/r41-legacy-host-quit/live/verification.json) · [实际终态](../../work/prototype-public-observation-20261114/r41-legacy-host-quit/live/exit.json)

原生夹具核有 key 42 FIFO、无 key 一次领取和重复合并、无所有者返回。三项定向仓颉测试通过，覆盖默认 Host、明确拒绝和允许、兄弟所有者。锁屏下真实前台 key、普通输入和画面未验。r41 SDK `f6041f3c…`，普通包外签名 `f7dedff8…`，五项源锁变化及宿主文档。 [交付](../../work/prototype-public-observation-20261114/r41-legacy-host-quit/README.md) · [原生夹具](../../work/prototype-public-observation-20261114/r41-legacy-host-quit/tests/native-run.log) · [构建身份](../../work/prototype-public-observation-20261114/r41-legacy-host-quit/build/identity.json)

反馈 `0c07252048144ed3ba04acf8bb144e89` submission `ec4f05904ea648c695d5287ed9023201` 为 `pending_review`，实修失败 0。 [提交](../../work/prototype-public-observation-20261114/r41-legacy-host-quit/feedback/submit-result.json) · [冻结](../../work/prototype-public-observation-20261114/r41-legacy-host-quit/frozen-files.json)

<a id="macos-default-host-quit-r41-guidance-approved"></a>
## 92. r41 独立批准与下一取舍（2026-11-17）

`0c072520…` submission `ec4f0590…` 经 review `9b23fd3a17464fbaad84502c779ca6ab` 批准 completed，失败0。独立核192冻结文件、11源快照、35归档与旧r40的164原件；两个680输出/653输入SDK、五项源锁变化、普通编译459/441/2/2及签名一致。重新解码同PID75877：两次Quit拒绝均保v1，原连接续写v2、明确提交许可v3、第三次退出0且端点在驱动清理前消失。源码与受控夹具的唯一领取、重复合并、兄弟所有者和退休顺序无已证实阻塞。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/default-host-quit-r41/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/default-host-quit-r41/audit.json)

真实前台key、普通输入/画面仍未验；原生key关联夹具不改名成前台实操，native确认的既有主线程调度不说成同步完成。没有新反例，不继续扩退出专项。r32普通空闲、r30–31输入恢复、r34剪贴板及r36–39公开消费按原范围复用。

本次统一库查得剩余Mac未认领 `b9b672c6288d433f9d8e56e15eab7956` 是 Cmd+Home/End 的旧no-op观察，不是已证框架硬缺陷。旧反馈和当前系统默认键表均提示应先核平台语义，r30–34不覆盖这两个键。下一包做有限对照并给正常使用者明确路径，避免用平台差异制造补丁；W/H/L与技能待审项保持原归属，不因未认领就接管。 [该项原观察](../../work/prototype-host-workspace-20261110/guidance-review-20261117/default-host-quit-r41/next-keybinding-observation.json)

<a id="macos-keybinding-intent-consumption-next"></a>
## 93. 下一完整包：Mac 文本导航的实际键位与正常消费

### 93.1 目标、执行与已批准基线

**收口 Cmd+Home/End 旧反馈：通过同机标准控件对照，区分真实框架漏接与平台键位差异；普通开发者能从随包说明找到可用的文本导航操作，且导航后的继续输入与共同owner一致。** 不预设要加别名，不把有限键位核查扩大成键盘/IME全矩阵。

原Sol6.1/max线程继续，允许按需用6.1 Sol/Terra/Luna。读取AGENTS、ACTIVE E、当前app-dev及§92–93，查询并认领 `b9b672c6288d433f9d8e56e15eab7956` 的实际写集；核旧身份/证据后再改。当前批准r41 full SDK `f6041f3c…`（680输出/653输入）为唯一消费基线，路径见r41构建身份。沿现有仓库外消费者和输入驱动复用，不造第二套编辑状态机；若旧消费者未接该包，识别实际依赖后只更新必要入口、用一个可复用构建目录。

### 93.2 有限对照与归因

先核同版公开承诺和原始报告，再查当前系统 `StandardKeyBinding.dict` 与是否存在用户自定义绑定，仅记录有关键，不改系统设置或披露无关内容。指导只读发现该机默认表缺 Cmd+Home/End 条目，Cmd+Up/Down指向文首/尾，裸Home/End指向滚动；**静态表不是实际派发证明**。r41 README相关段也不能推导所有平台物理键相同。精确入口为native `doCommandBySelector:` 的单行首尾/多行滚动处理，先图定位再按覆盖读同版源码。

以标准AppKit单行文本控件和CJGUI普通单行输入为对照，初值含中文、ASCII和一个emoji，初始插入点相同。范围限定 Cmd+Home/End 与本机文首/尾的标准正控；记录实际事件、修饰符、接收目标/selector、选区、正文以及一次后续插入的位置。必须先证明两者接收同一输入，不能把事件根本没到达算框架noop，或重发/重新聚焦直到绿。位置明确UTF-16与owner UTF-8转换，跟随输入后的完整owner字节作为应用语义证据，不单凭AX选区。

桌面可用时用正常前台输入完成一次对照；锁屏一次确认后，不等待用户、不改变系统锁屏，使用适用的NSWindow/NSEvent→真实TextKit解释路径受控对照，明确是AppKit机制验证而非物理键盘。受控调用不能直接指定期望selector来“验证”键映射；生产handler定向正控可另列。若环境连区分输入是否到达都做不到，保留未证并报告精确缺口，不用源表或模拟结果冒充运行通过。

### 93.3 按事实修复或说明，随后正常接续

同平台标准控件和CJGUI行为有可区分差异，或公开契约确已承诺但未兑现时，保全最小RED，在现有平台映射/输入代理责任修复，再跑同一反例；公共操作意图不等于应跨平台硬编码同一物理键。双方同为noop且无该键承诺时，按平台差异/易用性说明处理，源码可记录not_needed，不人为添加Cmd+Home/End别名。说明给出实测可用键、导航/滚动与扩选区别及环境范围，落现有随包Mac使用说明，不修改skill或另造键盘指南体系。

有实修时一次最终正常包外短链：公开读取初值→已明确键位导航→继续输入→同owner逐字节读回→原Apply/Cancel或保存动作→正常退出。若只改说明，复用编译身份与适用已绿输入链，补此次平台对照即可，不为文档重编整包；当前受控证据与旧前台证据分别标身份。新增发现与本目标直接相关可修并反馈，无关保留归属。保护已有菜单命令优先级、组合输入及退出许可，不重开r30–41或VO/性能/全平台矩阵。

### 93.4 交付与收尾

若代码或随包说明变化，沿既有source-lock流程交付最小同源增量；纯说明源锁未变与导出内容变化分别核，只有编译输入变化才重建正常消费者。统一库记录归因、source_fix/sdk_inclusion/consumer_verification和原未证范围，经attempt/submit到pending_review，由指导独立复核；不清旧历史、不自审。无须改框架也可用有证据的verification/not_needed收口，不将验证数量当交付。

本任务追加结果、主交付追加唯一编号、ACTIVE E≤600字，完成主动回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 续派。按[容量规则](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)，复用一个构建目录，默认新增≤10GiB、峰后≥20GiB；finally仅清自有实例/端点、保必要原件并给容量账。不stage/commit/push/发布、不动用户实例与其他执行线。

<a id="macos-text-navigation-r42"></a>
## 94. r42 macOS 文本首尾键位与随包说明（2026-11-17）

用批准 r41 签名普通包外协作应用与同机标准单行 `NSTextField` 对照。触发的两套 `NSWindow` → 真实 TextKit 事件有相同键码、字符、修饰符与时间戳，首响应者都收到。Cmd+Home/End 实际都派发 `noop:` 并留在 UTF-16 `{4,0}`，Cmd+↑／↓ 分别移到 `{0,0}`／`{6,0}`。每组随后输入 `x`，原 owner 8101 从 UTF-8 偏移 8／8／0／12 写入，完整字节与独立期望相同；原提交到 v9，退出 0，应用自行清端点。macOS 26.6 锁屏，前台物理键盘与画面待验。 [交付](../../work/prototype-public-observation-20261114/r42-macos-line-edge-key-equivalence/README.md) · [原件复算](../../work/prototype-public-observation-20261114/r42-macos-line-edge-key-equivalence/source/raw-audit.json)

按 macOS 默认键位和易用性处理。现有包根快速开始写明 Cmd+↑／↓、单行移动与多行滚动、Shift 扩选。full SDK `84a4268a…` 的 653 项锁定输入字节相同，680 项中的包根 `README.md` 变更，复用 r41 已签名应用 `f7dedff8…`。原反馈 `b9b672c6288d433f9d8e56e15eab7956` 以 verification／not_needed 提交为 `70c423b7188c4beea3ee597d92db161d`，待独立复核，实修失败 0。 [导出差异](../../work/prototype-public-observation-20261114/r42-macos-line-edge-key-equivalence/source/export-diff.json) · [提交](../../work/prototype-public-observation-20261114/r42-macos-line-edge-key-equivalence/feedback/submit-result.json) · [冻结](../../work/prototype-public-observation-20261114/r42-macos-line-edge-key-equivalence/frozen-files.json)

<a id="macos-text-navigation-r42-guidance-approved"></a>
## 95. r42 独立批准与稳定性接续（2026-11-17）

`b9b672c6…` submission `70c423b7…` 经 review `e40077bba015461c93d6cb698abf1d91` 批准 completed，实修失败0。独立核144冻结原件、1当前源快照、6本次提交归档、两个680输出/653输入SDK；源锁字节一致，实际交付仅README变化。原始四组事件与GET全部字段独立复算：导航不写owner，随后x的UTF-8插入8/8/0/12与版本2/4/6/8成立，原提交v9，exit0且端点由应用释放。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/macos-keybindings-r42/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/macos-keybindings-r42/audit.json)

批准的是默认平台键位说明，框架source_fix=not_needed。两个窗口分别接收等字段NSEvent，经原第一响应者与TextKit解释；签名正常二进制加载私有观测dylib，锁屏、非key范围不能推广为前台物理键盘或所有输入源。历史no-op保留，原“没有selector”推断改为实测noop。无需继续扩键位矩阵。

r36–42已经推进公开发现、正确对象操作、正常建项分发与退出。下一步按[完整性视角](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#规划大阶段时的完整性视角)和[设计导航](../plans/DESIGN_INTENT_INDEX.md)补普通持续使用的工作量与资源证据。r32只验短空闲/只读和五轮端点（RSS最高+3.59MiB）；20次交互接受可能是合法过渡，尚不能称无效重绘或泄漏。下面完整包既不预设优化，也不重新开启全平台、GiB或大型渲染工程。

<a id="ordinary-sustained-work-resource-next"></a>
## 96. 下一完整包：普通连续编辑的工作量与资源收敛

### 96.1 唯一目标、执行与基线

**让正常macOS消费者在反复选择、编辑、Apply/Cancel及公开更新之后，业务保持正确、必要绘制能结算，工作量与资源有可解释的上界；对实际发现的重复工作或资源不收敛缺陷完成修复与同源消费。** 这是首版稳定性与效率的一项能力，不添加业务功能，不先决定做脏矩形、partial present、粒子管线或新的监控产品。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 以 GPT‑6.1 Sol/max 继续，允许按需用6.1 Sol/Terra/Luna、按问题选档，保持写集及同target/桌面串行；结束主动回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 独立复核续派，不等用户转发。开工读AGENTS、ACTIVE E、当前app-dev、§95–96；查统一库同症状和认领。发现需实修的明确问题再登记/续用对应issue、原子认领实际写集，不以本包标题抢占整个renderer或重复打开已批准问题。

唯一批准分发基线为 r42 full SDK `84a4268aa2d7bec558097bdbeffa27c5dd7dea015cba323ae56ba5af16008440`，路径 `/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Mac Text Navigation SDK`，680输出/653输入；编译输入同r41。主树并行变更先核，不静默带入。复用r39已批准的**真正包外 Mixed Form 消费者**及其同一构建目录、集合/字段/公开驱动；识别依赖后更新到本包并只重建一次必要基线。r40/41 collaboration小模板用于分发和退出，不替代含集合、换绑和草稿的普通负载。r32原件和r33进度修复直接复用，不把旧SDK测量当本包结果。

### 96.2 先固定普通负载与测量责任

负载保持该消费者正常30卡集合、两个既有卡片owner、原字段/布局和真实业务动作。从公开目录发现两个对象，不凭数字槽猜身份；固定两组中文/ASCII/emoji短文本，循环只在这有限工作集之间切换，避免无限新字符串或新增owner造成合法历史增长。每轮至少包含：选择A→编辑并Apply→切B编辑后Cancel→返回A读回；具体动作、CAS和字段均按实际公开声明。初态、每轮期望、非目标字段、业务版本、最后状态独立计算，失败原件保留，不能重投成功替代初次失败。

复用既有采样工具记录同PID单调时间、累计CPU、RSS/可用的phys footprint，以及现有build/layout/accepted/submitted计数和资源计数；先明确计数归属、累计/当前值、采样开销与是否启用诊断。只为当前因果缺口补最少观测，不造独立监控框架、不让公开读取产生额外业务写入。进度域与错误来源沿r33既有契约。

先一遍预热上述固定工作集，再执行**30轮，三个连续10轮块**；每块结束恢复相同选择/值/布局并做20秒静置观察，最终30秒静置。循环以实际接受/公开状态结算作边界，超时具名失败；静置是观察资源收敛，不能用sleep替代失败操作结算。一次有限负载足够作初判，不加成通宵跑分。CPU沿r32静置≤5%单核预算，预热后静置RSS最高增量32MiB作为报警线；这些仅为此负载预算，不能凭低于阈值就断言没有泄漏。还要比较三块相同状态的活资源、缓存和RSS走势，区分合理有界缓存、内存分配器保留和持续未释放对象。

请求→owner/accepted的延迟按实际时钟、样本数和含工具开销如实报告，保留慢样本；不能称物理输入→屏幕延迟或套16ms门。GPU/present仅在本机确有对应可用观测时报告，锁屏下unavailable不能写为0ms。无稳定性疑点不扩大采样或重复整包。

### 96.3 对可疑重复工作做可区分归因并修复

先用r32已有原件快速核约160ms内20次interaction accepted的来源，避免把合法焦点过渡当重复提交。该旧现象不是本包必修bug：若已由声明动画解释、当前无异常，记录排除结论后继续有限持续负载，不重复重做r32/r33。若当前发现同一无变化状态被反复接受、停止输入后工作不止，或固定工作集的活资源持续增长，保全最小RED及首次慢样本；沿现有窗口交互/失效/提交、native缓存或资源释放责任定位，必要时按设计导航查本地GPUI等只读参考，不能引入外部框架依赖。

修复限于上述普通消费暴露的共同机制、窄Mac适配或模板真实接线；保持原owner、合法过渡、光标、输入反馈和版本拒绝。不靠禁用动画、阻止刷新、强制GC/反复重启、降低集合规模、缩小样本或删慢帧刷绿。资源增长必须把对象/字节与生命周期对应；仅RSS变化不够断言泄漏，孤立accepted次数也不够断言浪费。没有缺陷则交付有边界的实测结论，无需为了“修复数量”改代码。

有修复时先同一RED再用最终同源正常包重跑本有限负载；定向测试按影响补，已有绿矩阵复用。最多保基线/最终两份必要运行原件，额外复测须能回答新问题。核心归属或生命周期安全方案仍不明，带区分结果交指导，不继续猜改；独立资料/交付工作继续。

### 96.4 正常输入、画面与环境边界

桌面可用时，在最终同实例负载中穿插一段现有正常输入、列表滚动与Apply，核公开owner和末尾受影响画面；这是同一普通应用消费，不另开全套输入/VO矩阵。若仍锁屏，一次确认后完成公开真实操作和资源链，不改变系统设置、不等待用户、不反复试截图。受控NSEvent/AX/原生事件探针只按实际路径标注，不拿私有调用或直接改owner证明滚轮/物理键盘，也不因锁屏伪造呈现帧。无法观察的前台滚动/present独立保留，不阻塞可完成的业务、工作量和资源结论。

最终仍需正常退出并读回端点释放；r41退出根修复复用，不再全面复测。无源码变化不重导SDK；有变化在已批准基线上做最小同源source-lock增量，权威修复、SDK包含与包外消费分别记录，混入并行源不得冒称本线已验。动态状态与资源压力不要求skill运行依赖。

### 96.5 交付、反馈与容量

本任务追加一个结果节，主交付追加唯一编号，ACTIVE E≤600字。集中报告先回答实际消除了什么异常或排除了什么假设、普通负载预算/趋势和正常业务结果，再列SDK/二进制身份、源增量与未验边界。confirmed issue经attempt/submit到pending_review，指导独立批准；无缺陷不制造同义issue，验证结果记录本阶段即可。保留历史失败和已批准范围，不自批、不做无意义收尾确认轮。

遵守[容量规则](../../AGENTS.md#artifact-space-budget)及[验证投入](../../AGENTS.md#verification-value)：复用一个构建目录，默认新增≤10GiB、峰后≥20GiB；开工/大构建/导出前重查余量。原始请求响应可用单一有界JSONL，关键失败与慢样本原件保全；不按每轮复制SDK或target。finally按准确身份清自有进程/端点，必要RED与当前/上一可用交付保留，给新增/保留/实际释放及剩余空间。不动用户、H/W/L和归属不明资源，不stage/commit/push/发布，不改skill。

<a id="ordinary-sustained-work-resource-r43"></a>
## 97. r43 普通 Mixed Form 连续编辑与资源（2026-11-17）

正常包外 Mixed Form 直接消费批准 r42 full SDK `84a4268a…`，签名 `c727ff99…`。预热一次，30 卡原工作集跑三块各 10 轮。正式 210 次公开请求，180 次写到 v186，30 次原本已选择 A 的请求保留原业务／接受场景。每轮 31 个 owner 全量读回，A Apply 正确、B Cancel 恢复、29 个非目标 owner 的 260 字段匹配。标准退出 0，应用自清端点。 [交付](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/README.md) · [原始协议](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/pipe-observed/trace.jsonl) · [复算](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/audit.json)

20／20／20／30 秒静置中接受、提交和原生文字准备零增量，单核 CPU 峰值段均值 0.137%，RSS 静置峰相对预热 +5.33 MiB；三个同状态尾点为 135.84／158.36／143.84 MiB，文字/复用资源保持 3,472,160 B。首轮采样的 `SIGUSR1` 触发运行时堆转储，原异常保全；隔离为私有管道后按原负载完成。锁屏边界下末 Metal completion 1008，前台输入、滚动和实际呈现待验。 [资源样本](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/pipe-observed/summary.json) · [异常归因](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/sustained/signal-perturbation.json)

r32 的 20 次为变动 paint，同源过渡 180 ms。本轮 solve 每块增加 60，活动接受 195／184／605，已关联 417 次 interaction 接受的实际 paint 均变化。第三块有 28 次早于同场景双读结算的正确业务投影；请求→接受读回 p95 228.46 ms，保留原慢样本和详细日志限额后的归因边界。按本有限证据未确认需修的生产缺陷，沿用 r42 SDK，阶段提交独立复核。 [跨读分析](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/setup/settlement-read-analysis.json) · [构建身份](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/build/identity.json) · [冻结](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/frozen-files.json)

<a id="ordinary-sustained-r43-guidance-approved"></a>
## 98. r43 独立复核通过及范围校准（2026-11-17）

批准本固定负载的消费证据，无生产修复、无新增issue或feedback审批。指导独立核64冻结文件、r42 SDK680输出/653输入、正常构建483/465/2/2及严格签名，解码1685条原始记录、210正式动作和31个全量owner检查点；同状态静置CPU/RSS、v186、端点由应用释放成立，未重新运行GUI或构建。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-sustained-r43/REVIEW.md) · [离线复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/ordinary-sustained-r43/audit.json)

结论收窄为**四段采样内指定accepted/submitted/workload计数无持续增长，观察的资源类别稳定**，不等于所有后台工作、长期资源或全部活动帧都无缺陷。私有管道避免旧SIGUSR1堆转储，但诊断/调度仍有开销；20次及417次changed paint为有限关联，不证明每帧像素变化必要。双读同scene门会延长观测，228.46ms不是首个正确accepted或人侧端到端延迟。第三块605接受及不完整owner-turn日志原件保留，不继续为解释所有旧帧重复整包。

下一步回到“运行时可修改界面”这一框架主能力。r27–34已验证同owner接续和结构读取保草稿，近轮r38–43补了普通集合身份/分发/稳定性；尚缺当前同一普通消费者在**未Apply草稿存在时修改生成结构**后的手写/生成共同状态连续链。下面只补这个交叉边界，避免继续小键位或性能日志循环。

<a id="generated-structure-draft-continuity-next"></a>
## 99. 下一完整包：界面结构改版后的共同草稿与继续编辑

### 99.1 唯一目标和执行方式

**同一正常Mac Mixed Form中，手写详情与运行时生成控件引用同一字段；有未Apply草稿时公开修改生成结构，草稿、applied和绑定保持正确，随后可继续编辑、Apply/Cancel；坏候选被拒绝后原界面与业务仍可用。** 本包推进[运行时生成式界面验收](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#运行时生成式界面验收)，复用共同字段/owner与既有generated region，不另建业务镜像、Agent服务或私有编辑协议。

原Sol6.1/max线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 继续，允许按需用6.1 Sol/Terra/Luna、档位和数量按需求；同target/桌面和写集串行。完成直接回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 独立复核续派，无需用户再次确认。先读AGENTS、ACTIVE E、当前app-dev及§98–99，查反馈与实际依赖；有真实缺陷实修前原子认领具体写集，不预先占整个窗口/renderer。仓颉实现按需加载语言技能。

### 99.2 基线与复用入口

采用已批准r42 full SDK `84a4268a…`（680输出/653输入），r43正常包外 Mixed Form `c727ff99…`，原工作目录 `/Users/jiangxuanyang/Desktop/.cjgui-r26-external.vIbPk5/Mixed Form`。编译源、SDK路径和签名见r43身份原件。无源码改动先复用该实物，不整树换到混有他线变更的“最新”。

复用正常模板现有generated区、字段/动作目录、结构候选及公开`client.py`/生成编辑器；字段、owner、target和支持属性从实际响应发现。r43所见`print-preset-runtime-generated-empty`只是当前空结构，不证明生成能力不存在。先按同版能力导航确认如何从空结构进入合法候选，不手工造版本、直接改session或把源码中的owner号当发现结果。已有绑定/身份校验及正常场景接受是权威，源码检索遵循CodeGraph/直接证据边界。

### 99.3 一条最短正常连续链

1. 用公开入口记录当前选择、A/B及必要非目标字段的完整draft/applied/版本、手写详情和生成能力。通过既有结构入口构建一个小生成区域：同一当前A的文本字段、已有Apply/Cancel动作和一段说明。字段与动作引用既有声明，不注册第二份同义业务。等真实候选终态与场景接受，公开读回层级/绑定；不能把仅解析多文本或工具preview算控件可用。
2. 通过既有公开编辑动作向A写入固定标记`布局前未应用🙂`。确认手写与生成字段均投影相同草稿、applied保持原值，B不变。在不Apply、不切owner、不重建进程的前提下，公开重排生成字段与说明，并调整一个已声明的间距/宽度属性；保留字段semantic/binding身份。候选正常结算后，业务draft/applied/版本与编辑前完全相同，结构版本和实际几何按真实修改改变。
3. 继续同一字段写入`布局后继续🙂`，读回两份投影与同一owner，再用已有Apply使applied更新；再写一笔草稿并Cancel，核两投影都还原到已应用值。该业务变更不得改变其它owner。桌面可用时其中至少一笔经真实生成输入和可见按钮进入原业务链，手写字段显示对应变化；之后可由手写字段继续输入，公开再读回，证明交叉消费而非只存在两份相同静态文字。
4. 保留一份可用界面和一笔未Apply草稿，提交一份**语法合法但引用未注册字段或其它确有服务端契约错误**的生成候选，记录服务端具名拒绝。原接受结构、绑定、草稿/applied及业务版本保持，随后合法候选或原Apply/Cancel仍可继续。客户端预检拒绝只证明工具，不替代服务端负例；使用已有公开提交入口，不改校验为此放行、不注入私有操作。无需扩成所有非法组件/权限矩阵。

首次失败保全公开请求/回执、owner完整字节、结构和版本身份。结构版本、业务版本、场景版本各自解释，不强求数值相等；连续独立读允许跨自然paint更新，不再强行把不同响应同scene作为“第一帧”计时门。实际状态一致性按各响应身份和稳定业务检查，不靠重投/延迟刷绿。此次是确定性公开回归消费，非陌生模型盲测；r36–38真实模型证据按原身份复用，不为相同发现任务再开盲测。

### 99.4 修复边界与环境

若发现草稿分叉、结构变更隐式Apply、字段换绑、坏候选部分生效、生成控件未进入真实动作等问题，先查已有同症状issue与权威实现，最小修共同绑定/候选结算/失效或正常模板接入，再原样反例→正常链。修复须回权威源，不能只给私有验证副本增加备用owner或手工同步控件值。公共契约根本取舍不明或他线重叠时集中交指导，其余工作继续；无实证缺陷则交本链通过范围，不制造生产修改。

桌面可用按现有agent-desktop语义操作/正常系统输入，截图最后只核受影响画面。仍锁屏只确认一次，完成公开结构/owner/accepted链；可用的受控输入须具名标注，不等于前台真人/物理键/VO，不私自解锁或反复截屏。无法取得正常输入时把该子门保留未验，不将整包虚称人机双向通过，也不阻塞其余已授权工作。保护旧用户实例。

仅在源码变化时沿已批准包做最小source-lock增量并让同一包外消费者正常重建，核来源/签名；纯运行验证复用SDK。定向测试只覆盖实际影响，不重跑r30–43、长驻/VO/全平台。最终正常退出、端点自清沿既有生命周期。按source_fix/sdk_inclusion/consumer_verification准确记录，新缺陷submit到pending_review由指导审批；无缺陷留阶段证据即可，不自批。

### 99.5 完成交付和容量

本任务追加一个结果节，交付报告唯一编号、ACTIVE E≤600字；报告结构改版前后共同草稿、继续输入/动作与拒绝保旧的实际结果，明确源码/SDK/应用身份、旧证据复用与未验子门。遵守[容量](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：复用本消费者一个构建目录，默认新增≤10GiB、峰后≥20GiB，构建导出前重查；保最小原始RED/最终链，不复制整套旧target/SDK。finally按准确身份清自有进程/descriptor，给新增/保留/释放及余量。不改skill、不动H/W/L或不明目录，不stage/commit/push/发布。完成主动回指导继续闭环。

<a id="generated-structure-draft-continuity-r44"></a>
## 100. r44 正常生成结构改版保留共同草稿（2026-11-17）

同一正常包外 Mixed Form `c727ff99…` 消费批准 r42 `84a4268a…`。公开目录发现当前卡片 A 的 owner 6301、B 的 owner 6302、字段 `jobName`、组合 Apply／Cancel 与实际单区域入口。空结构先实际接受到 v1；给 A 写入 `布局前未应用🙂` 后，原子接受 ticket 2 重排组合卡与说明、间距 6→18，生成字段 y604→568，semantic/node、两投影、draft/applied 与业务 v1 保持。 [交付](../../work/prototype-public-observation-20261114/r44-generated-restructure-retains-draft/README.md) · [改前](../../work/prototype-public-observation-20261114/r44-generated-restructure-retains-draft/ordinary/04-before-structure.json) · [改后](../../work/prototype-public-observation-20261114/r44-generated-restructure-retains-draft/ordinary/06-after-structure.json)

接着 `布局后继续🙂` 经原公开 writer 写入，Apply 后为已应用值；再编辑／Cancel 恢复。带未应用草稿提交一个同时包含合法样式变化和未注册字段的编码候选，服务端 ticket 3 具名 `REJECTED/unknown_field`，结构 v2 与业务 v6、字段绑定、间距 18 和草稿保持，原 Cancel 到 v7。11 个检查点全量 31 owner，B 等其他 269 字段逐项一致。 [拒绝](../../work/prototype-public-observation-20261114/r44-generated-restructure-retains-draft/ordinary/17-bad-terminal.json) · [复算](../../work/prototype-public-observation-20261114/r44-generated-restructure-retains-draft/audit.json)

锁屏下走公开结构／业务与真实场景接受读回，前台物理键入、生成按钮实际点击及画面待验。标准 Quit 到原未保存保护，私有探针受控 AX 按一次现有放弃按钮，应用退出 0 自清端点。复用原 SDK、签名与构建目录，未确认需修的生产缺陷，阶段交独立复核。 [退出](../../work/prototype-public-observation-20261114/r44-generated-restructure-retains-draft/ordinary/normal-exit.json) · [签名身份](../../work/prototype-public-observation-20261114/r44-generated-restructure-retains-draft/setup/baseline.json) · [冻结](../../work/prototype-public-observation-20261114/r44-generated-restructure-retains-draft/frozen-files.json)

<a id="generated-draft-r44-guidance-approved"></a>
## 101. r44 独立批准与换绑接续（2026-11-17）

指导独立核38冻结文件、SDK680输出/653输入、正常构建483/465/2/2和严格签名，解码115条协议、11检查点31 owner、269非目标字段及两份接受控件。三次结构提交仅两次接受，混合合法gap24/非法字段候选由服务端拒绝，原结构v2、业务v6和草稿保持，原Cancel到v7。批准公开结构与同绑定消费证据；没有生产修复或本轮待审submission，不新增同义反馈。 [复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-draft-r44/REVIEW.md) · [独立复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-draft-r44/audit.json)

快照/进度/窗口树各自携带接受版本，不要求全部来自一个原子场景。锁屏下前台输入、生成业务按钮点击和画面仍未验；退出的私有管道仅触发原AX放弃按钮，应用自己关闭并释放端点。未更改源码或SDK，r43资源范围不扩张。

下一项按[生成式验收第4项](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#运行时生成式界面验收)接续正确对象操作：r39已验普通详情换绑，r44已验生成区同绑定重排，**生成控件在同key业务换绑后继续指向正确owner**仍需一条正常消费；不重复旧首用/键位/性能矩阵，也不把未测组合直接定为bug。

<a id="generated-owner-rebind-continuation-next"></a>
## 102. 下一完整包：生成控件换绑后的正确对象与继续编辑

### 102.1 唯一目标、执行与基线

**同一正常Mac Mixed Form内，已有生成卡片的稳定key换到新业务owner时，公开集合、生成字段/动作、手写详情与真正写入对象一致；旧请求不误写新对象，重新发现后能够编辑、Apply/Cancel，其他卡片未应用草稿保留。** 这是生成界面生命周期与共同信息能力，不添加新业务产品或第二套owner。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 以GPT‑6.1 Sol/max继续，可按需用6.1 Sol/Terra/Luna，数量和档位按需求，协调同target、桌面与写集。先读AGENTS、ACTIVE E、当前app-dev及§101–102，查相关反馈和实际依赖；真实缺陷实修前原子认领具体范围。完成主动回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 独立复核并续派，无需用户再次确认。

基线沿r42 full SDK `84a4268aa2d7bec558097bdbeffa27c5dd7dea015cba323ae56ba5af16008440`，680输出/653输入，根 `/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Mac Text Navigation SDK`；包外Mixed Form `/Users/jiangxuanyang/Desktop/.cjgui-r26-external.vIbPk5/Mixed Form`，r43/r44签名 `c727ff99…`。未改源先复用同一实物和构建目录，不把混有他线变更的主树整套带入。r44驱动的公开发现、合法生成卡、owner/结构读回和正常退出直接复用，按用途扩展，不复制整套SDK/target。

### 102.2 责任与契约先明确

复用公开 `REBIND_CARD`、目录稳定key和权限/版本事实，正常模板 `PresetCardCollection.rebind/keyForOwner`、索引投影与 `presetCard` 生成实例/绑定，以及共同generated region的已接受身份/动作校验。r39已修活动owner碰撞和退休ID复用，本包不改回也不重复其完整矩阵；r44的单区域provider是实际接入，不强制迁移成多窗口target。

**控件身份、实例key、业务owner和字段资源ID不能互相替代。** 结构相同而owner变化时，结构版本不必递增；应按现有binding/owner/accepted身份说明实际变化。旧实例控件失效不意味着业务owner必须被删除，反之退休owner不能因旧控件仍持引用而复活；被换出owner的草稿保留/退休沿应用已声明策略，不能为本测试暗改产品语义。新的业务请求若明确授权且显式指定仍存活的旧owner，不应仅因它不再显示就一律拒绝。

### 102.3 一条有限正常连续链

1. 从公开入口发现A、B及所需字段/动作，按r44正常方式生成绑定A的`presetCard`；取得真实接受结构、实例字段和手写详情。给B留一笔固定未应用草稿，逐字段记录B与必要非目标对象，作为隔离对照；若A也有草稿，先明确现有REBIND对此的处理契约。
2. 捕获当前A的公开业务版本、owner、生成实例/字段/动作及接受身份。通过既有声明执行一次同key合法REBIND到未占用新owner，选择新身份遵循公开参数、授权和当前占用事实。沿正常结算读取：目录该key→新owner，生成字段和动作的owner/值/可用性、手写详情均指新owner，B的草稿/applied/版本不变；保留首个回包与接受后回包，不用固定sleep或重投写操作救场。
3. 按r39已有退休规则分别发一次旧业务版本请求，以及重读业务版本后仍指定被退休旧owner的请求，核服务端具名拒绝、新owner/B/其他对象无副作用，记录先命中的真实拒绝条件。这里证明的是旧公开身份拒绝，**不能将它冒充原生输入队列中迟到事件的验证**。如既有定向测试可无新生产接口地覆盖携旧accepted/binding/owner身份的事件，按相同责任补一个反例；否则明确该子边界未验，不新增通用注入协议或硬要求整个控件重命名。
4. 沿新公开实例/字段事实重新定位，编辑固定标记→两份控件读回与同owner草稿相等、applied先保旧→Apply；再一笔编辑→Cancel。核生成卡不残留旧owner值、不把操作送到被退休对象，B未应用草稿和其余字段保持。正常结束可按既有策略取消B草稿并处理未保存UI保护；取证完清自有实例/端点。

每次变更通过真实公开动作/生成候选和原owner，不直接改session，不在驱动手工同步手写与生成控件。期望从初值和实际业务规则独立计算，首次失败保全；只读轮询允许场景推进，不设跨请求scene完全相等的额外计时门。若同源责任已有直接覆盖，应复用并补本正常链，无新疑点不扩全部换绑、并发或异常矩阵。

### 102.4 实修、环境和交付

若出现旧生成实例owner未刷新、草稿串写、失效引用被接受或合法新操作被拒，保全RED并查重/认领，在共同生成绑定、结算/失效或正常模板业务责任最小修复；不要只修私有验证副本，不能以隐藏控件、另建owner镜像或跳过校验规避。通用机制疑难先按设计导航查共同实现和本地只读参考，不引入外部框架运行依赖。核心安全取舍或写集冲突集中交指导，其余独立工作继续。

桌面可用时用现有agent-desktop正常输入或可见生成按钮补一次新owner实际交互，公开owner核回，截图最后核一致性。仍锁屏只确认一次，继续可独立完成的公开/accepted链；受控输入按实标注，人侧焦点/物理键/VO/画面未验不冒称。保护用户实例，不私自解锁或反复截屏。

无源码变更不重建/重导；有变更沿批准基线做最小source-lock增量，同一正常包外消费者重建，核真实来源/签名并跑受影响反例和连续链。source_fix/sdk_inclusion/consumer_verification分开记录，确认缺陷经attempt/submit到pending_review，指导独立批准；无缺陷只交有边界的阶段证据。不重跑旧性能/输入/VO/全平台，不改skill、不动H/W/L，不stage/commit/push/发布。

结果追加本任务唯一节、主交付唯一编号、ACTIVE E≤600字；先说错对象风险是否消除/排除、实际可复用能力和剩余，后附身份/原件。遵守[容量](../../AGENTS.md#artifact-space-budget)及[验证投入](../../AGENTS.md#verification-value)：复用一个构建目录，默认新增≤10GiB、峰后≥20GiB，大产出前核余量；只保必要原始失败/最终链，finally精确回收自有临时资源并报新增/保留/实际释放。完成直接回指导续派。

<a id="generated-owner-rebind-continuation-r45"></a>
## 103. r45 生成卡片同 key 换绑与继续编辑（2026-11-17）

旧签名应用接受 scene 4 后仍把生成字段和 Apply／Cancel 绑定在退休 owner 6301，手写详情已到 6331，表单读回 `unknown_instance`。共同 holder 在无结构候选的普通刷新中准备新 owner 的组合路由和 incarnation，随窗口场景接受发布，回滚保留旧绑定。定向用例证明准备、回滚及接受后拒旧，两个既有迟到字段／按钮用例通过。 [失败原件](../../work/prototype-public-observation-20261114/r45-generated-card-owner-rebind/settled/wire.jsonl) · [源码与回归](../../work/prototype-public-observation-20261114/r45-generated-card-owner-rebind/README.md)

同一正常签名包外 Mixed Form 从公开作用域选择 6331。修后 scene 4 接受、待办清空，目录 `cardA`、生成实例／动作和手写详情均指向新 owner。结构 v1、字段 semantic ID 和节点号保持。旧请求先 `stale_version`，重读版本后指定退休 owner 得 `unknown_target`，读旧对象得 `unknown_resource`。沿新路由编辑、Apply／Cancel 到业务 v6，B 草稿及 29 个其余 owner 完整保留。两次首批读的在途 `unknown_instance` 与修前接受后的失败分别留存。 [修后回包](../../work/prototype-public-observation-20261114/r45-generated-card-owner-rebind/final/wire.jsonl) · [协议复算](../../work/prototype-public-observation-20261114/r45-generated-card-owner-rebind/audit.json)

source_fix 落共同 holder，sdk_inclusion 为批准源锁单一生产文件增量 `a4792a68…`，consumer_verification 为原包外应用严格签名 `2cacd9b6…`。反馈 `04b4533d27c645f7a94cbf9fa4dd4efb` 的提交 `71fcca105a884a2194b53a3043b9cb72` 已到 `pending_review`。正常关闭由应用释放端点。锁屏前台输入、按钮点击、画面及原生迟到事件待验。旧签名应用已复位，释放中间产物 287.28 MiB。 [交付](../../work/prototype-public-observation-20261114/r45-generated-card-owner-rebind/README.md) · [构建身份](../../work/prototype-public-observation-20261114/r45-generated-card-owner-rebind/build/identity.json) · [反馈回执](../../work/prototype-public-observation-20261114/r45-generated-card-owner-rebind/feedback/submission.json)

<a id="generated-rebind-r45-guidance-approved"></a>
## 104. r45 独立批准与共同可用性接续（2026-11-17）

指导独立核126冻结文件、10提交归档及2源快照；新旧SDK680输出/653输入的真实增量仅共同holder，正常构建483/465/2/2、25份未改应用源和签名对应。修前54条协议确证scene4且pending清空后生成/手写owner分裂；修后121条协议、10个全量31-owner检查点、8次业务请求证明新owner接续、旧身份拒绝、B未Apply草稿和另29对象260字段保留。准备/回滚/接受接线及同源RED/GREEN已审。 [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-rebind-r45/REVIEW.md) · [独立复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-rebind-r45/audit.json)

`04b4533d27c645f7a94cbf9fa4dd4efb` submission `71fcca105a884a2194b53a3043b9cb72` 经指导review `7f63f264e9ad4190b71549c0107748e3` 批准，读回 `completed`、generation1、失败0。公开binding revision未递增的事实保留，不把结构/声明版本当业务owner身份。受控AX退出、holder旧事件与前台输入/原生队列证据各自限定；锁屏画面、IME/VO等不追认。 [库读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-rebind-r45/review-result.json)

统一库只读筛查未见适合本线重开的既有未认领Mac缺陷；Windows/HarmonyOS问题按其当前责任线保留，历史AXValue冻结没有当前反例，不重启低收益旧诊断。但本次追加源码核对发现**公开绑定版本遗漏owner变更**：`CjguiGeneratedUiObservationSource.bindingRevision` 注释明确要求key→owner重绑变化，`cjguiGeneratedUiBindingRevision` 实际只混key/element/role/field/action。r45同endpoint在接受scene3→4、owner6301→6331时该版本仍3046916385；INSTANCE_REVISION仅表身份/控制属性，不变不能混为此问题。新issue `b5ceee487e1b4be9a95453a3fd5843e1`，event `7521706a87674a80a76f9d019a1eab0a` 已登记。实际BINDINGS增量漏报与客户端影响待下一包直接消费，不冒称已证缓存误写。 [反例](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-rebind-r45/binding-revision-counterexample.json)

下一包先修该公开事实缺口，再沿[共同定义第3项](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#共同定义的接入成本验收)用现成 `SET_LOCK` 检查三入口当前资格，组成一次“换绑发现新身份→锁定拒旧资格→解锁继续”的正常链。不推翻r45已批准的接受路由修复，也不把本包扩成通用动态规则修改协议。

<a id="shared-availability-lock-continuation-next"></a>
## 105. 下一完整包：共同状态变化的公开事实与执行一致性

### 105.1 唯一目标与执行方式

**同一正常Mac Mixed Form中，owner换绑能被公开增量读者正确发现；读者沿新身份进入锁定/解锁链时，公开事实、手写控件、生成控件与业务执行遵循同一当前状态，保留未Apply草稿和非目标数据。** 优先修新issue `b5ceee487e1b4be9a95453a3fd5843e1` 的绑定版本遗漏，再用现成锁规则检查执行资格。一个完整包，不拆成等用户转发的半截提示词；不新增Agent运行依赖、通用声明更新或另一套权限/锁管理系统。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 继续，以GPT‑6.1 Sol/max为主，允许按需委派6.1 Sol/Terra/Luna，数量与档位按工作需要；同target构建、桌面和写集串行。先读AGENTS、ACTIVE E、当前app-dev与§104–105，识别实际依赖、查相关反馈和已验链；仓颉开发按需加载语言技能。若已有同版正常生成卡的完整锁定交叉证据，直接引用，不重复制造测试；只补缺失边界。完成主动回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 独立复核并续派，无需用户再确认。

### 105.2 基线、复用与契约

采用r45已批准SDK `/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Generated Owner Rebind SDK`，content `a4792a6886597a9f1411ac9f8b0b48e0852d9bb48c411fc095e928adb8941770`，680输出/653输入；同一正常消费者 `/Users/jiangxuanyang/Desktop/.cjgui-r26-external.vIbPk5/Mixed Form` 的独立签名应用 `target/release/CJGUIGeneratedOwnerRebindR45.app`，exe `2cacd9b6…`。原旧签名应用已复位，须核实际启动身份，不误跑旧应用。无源变更不重编/重导，不整树引入他线未验修改。

复用现成 `SET_LOCK`、共同owner规则、`EDIT_DRAFT_TEXT`/`APPLY_DRAFT`/`CANCEL_DRAFT`、字段availability/readOnly以及`presetCard`生成区域；沿r44/r45的公开发现、合法生成卡、完整owner读回、真实场景结算和正常退出工具扩展。定点核查确认卡锁归该 `PresetCard`，改变owner revision而不改正文、applied或draftVersion；目前锁定会拒编辑、Apply和Cancel，默认owner锁也能阻止卡写。本包先核同版与公开返回，确保默认owner未锁，只操作当前卡，不混淆默认锁和卡锁。锁后原draftVersion仍可能有效，旧请求首先命中什么CAS按实际返回；当前版本请求须再证明锁本身拒绝。公开元数据未知要如实记录，不用操作权限列表的槽位替代真实owner或运行期可用性。

普通字段 `copies` 已公开1–24范围，但本包不把上限改成新数字、不要求运行时改声明。先用现成锁规则证明当前执行资格变化；可参考同一规则的字段/动作声明，禁止给AI、生成区或手写控件另写同义校验。

### 105.3 先修公开绑定版本，再在同实例继续规则链

**P0：已登记的绑定版本遗漏。** 责任入口为共同 `CjguiGeneratedUiObservationSource.bindingRevision`、`cjguiGeneratedUiBindingRevision`、接受实例的实际owner事实及tracker的 `BINDINGS` 分类。先按代码导航查生产调用和既有测试；注释和r45原始快照构成现有RED，不先改客户端每次全量读来绕过。实修前原子认领本issue具体写集。

1. 沿r45正常创建生成卡并保留B草稿，换绑前取得公开snapshot与增量cursor。执行一次原 `REBIND_CARD` 到公开授权且未占用owner；真实scene接受后，从原cursor消费现有公开changes接口，保留首批与终态。证明绑定版本是否遗漏、是否缺 `BINDINGS`，不要只拿源码hash结论替代增量实测。不要强求每个scene都有该类别或绑定版本单调+1，遵守实际指纹/流契约。
2. 最小修共同接受绑定事实及指纹/观察生产责任，使owner变化在场景接受时体现在绑定版本与增量，纯重排或添加无绑定标签不误报；结构及实例身份版本按各自语义，不靠无关结构版本强制递增。新事实不得在候选准备/拒绝时提前发布。复用现有实例/owner字段或必要兼容增补，若类型目前未携owner须核调用方和序列化兼容，不能从label/节点号猜owner，也不新增业务镜像。
3. 最小定向RED/GREEN覆盖同key/同字段而owner不同、纯布局不误报和失败不发布；已有相同反例直接复用。用修后同一正常包外消费重做这一次增量读取：收到绑定变化后按公开指路重新读实例，得新owner，再进入下面P1。r45的所有旧请求/字段矩阵不重跑；只核受影响的绑定与一次正常继续。

**P1：同一新身份的共同锁定规则。** 复用P0已接受生成卡和同一进程，按下列链检查新owner的真实资格；若P0暂时实质受阻，P1可在批准r45基线上独立推进并分开身份。

1. 从公开入口发现当前A/B、锁动作与目标、字段和生成实例。沿P0已接受的生成卡给A留固定未Apply草稿，B的对照草稿继续保留，完整记录draft/applied/版本与其他owner。读取两份控件及公开动作可用性，保留锁定前的请求身份。不要直接改session、在驱动同步两份字段或注册测试专属owner。
2. 经现成公开 `SET_LOCK` 改变业务状态，先保留首个回包，沿正常场景接受后核手写与生成字段/动作的enabled/readOnly/availability及原因。以应用现有锁作用域解释哪些对象一起变为不可操作；**锁状态本身的合法变化与其他字段数据不变分开核算**。是否保留草稿、是否允许Cancel按前述契约，不为了方便悄悄Apply/清空草稿。
3. 先送一次锁定前保存的写请求，记录真实先命中的版本/资格拒绝；随后重读当前业务及草稿版本，用当前身份直接尝试一次编辑和一次Apply。后两次用于证明服务端当前规则在执行处生效，不能只凭旧版本冲突或灰显判通过。预期拒绝应具名、无部分写入，记录所有目标的草稿/applied/版本前后。读取应仍可按原授权完成，锁不凭空等于无读取权限。通过原公开入口发送，不移除客户端/服务端校验来凑反例。
4. 经现成动作解锁，等接受后核两份控件与公开可用性恢复。沿当前发现身份继续修改A→Apply，再编辑→Cancel，读回同一owner及两投影，B和其他非目标业务数据按锁作用域及原策略保持。只验证这次规则切换，不重跑换绑、坏候选、首次发现或全部非法值矩阵。

桌面可用时其中一笔由真正生成字段/可见动作进入原业务链，再公开核回；锁定时尝试现有可见输入或动作，不把AX强制改值等同真人操作。正常系统键鼠、受控AX和公开请求分别标明。截图最后核一致性。仍锁屏只确认一次，继续公开与accepted链，前台/画面/IME/VO保留未验；不解锁、不反复截图、不阻塞独立工作。

### 105.4 实修与交付边界

若发现声明与执行不一致、锁后仍写入、错误丢草稿、解锁后控件不恢复或生成区与手写区分叉，首次失败保存原件，查询并原子认领具体责任写集，沿共同owner规则/表单绑定/生成实例/运输投影最小修复。框架已有能力未接通先接通；应用重复规则则回到一份正常定义，修复权威源码而非只修私有消费副本。通过原样RED→正常链，必要针对性测试覆盖实际影响，不降低断言或重复投递刷绿。无实证缺陷则交有限正常消费结论，不制造生产改动或同义issue。

真实改动需核影响与相同机制他平台入口，不接管H/W/L。沿r45锁做最小增量导出、同一正常包外消费者重建与签名，分别记录source_fix/sdk_inclusion/consumer_verification；有实际问题只提交pending_review，指导独立批准。公共契约实质取舍不明或重叠写集集中回指导，其余独立工作继续。保留r43–45适用旧证据，不新开长驻、完整VO/IME、GiB或全平台矩阵。

本任务追加唯一结果节、交付唯一编号、ACTIVE E≤600字。先报告规则实际是否统一及修掉的用户问题，再给身份/原始请求/未验边界。按[容量](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：复用一个消费者构建目录，默认新增≤10GiB、峰后≥20GiB，大产出前重查；保必要RED与最终链，finally按准确身份清自有进程和端点，给新增/保留/释放及余量。保护用户实例、剪贴板和他线资源，不改skill、不stage/commit/push/发布。完成直接回指导进入下一轮复核。

<a id="shared-availability-lock-r46"></a>
## 106. r46 绑定增量与卡片锁定接续（2026-11-17）

已确认批准 r45 从换绑前 cursor 6 在真实 scene 4 接受后只见 `FIELDS`、`SCENE`。共同指纹纳入每条接受绑定的 owner，修后同游标在 scene 3 待结算只见 `FIELDS`，scene 4 接受后获 `BINDINGS`，重读字段到 6331。结构 v1 与实例身份指纹保持。末尾独立重排使结构 v2、几何变化，绑定指纹保旧。定向用例核 owner、无绑定标签和重排，复用实际 holder 准备／回滚的拒旧测试。 [修前原件](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/red/wire.jsonl) · [原 cursor 消费](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/final/07-settled-changes.json) · [布局对照](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/final/24-layout-changes.json)

同一正常实例中，A 有未 Apply 草稿时以 `SET_LOCK` 锁定。字段、手写与生成按钮已禁用，执行端拒绝，但修前 `FORM_STATE CAN_APPLY` 仍为 1。正常模板卡片快照改用同一 `APPLY_DRAFT` 资格和原因，修后锁前／锁中／解锁后为 1／0／1。锁前旧请求 `stale_version`，v4 与 draftVersion 1 的当前编辑／Apply 均具名卡片锁拒绝，业务版本、草稿和已应用值保留。解锁后编辑／Apply／再编辑／Cancel 到 v9。全量 31 owner 读回 16 次，默认 owner 6200 未锁，B 未应用草稿与其余 260 个非目标字段保留。 [锁汇总 RED](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/before-apply-gate/12-locked.json) · [GREEN](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/final/12-locked.json) · [原始协议复算](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/audit.json)

最终 SDK `2f8003a4…` 增量为共同 holder、卡片模板与其同版定向测试。同一包外应用同步模板两文件，正常重建并严格签名 `36a9108e…`，四项受影响定向用例通过。两个 issue 的提交 `dedf44ae22d44a01bfa290dbb3d611cb`、`8620c21e3387434c999ed8064d3485ee` 均为 `pending_review`，实修失败 0。应用正常退出自清端点，锁屏前台输入、按钮点击、画面、IME／VoiceOver 和原生迟到事件待验。 [交付](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/README.md) · [构建身份](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/build/identity.json) · [容量](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/setup/space.json)

<a id="binding-lock-r46-guidance-approved"></a>
## 107. r46 独立批准与默认锁范围校准（2026-11-17）

指导独立核272份冻结文件、两提交的12/14份证据与2/4份源码快照、新旧SDK各680输出/653输入及实际三文件增量、正常构建483/465/2/2来源与严格签名。44条旧协议复现接受换绑漏报BINDINGS；最终135条协议证明接受scene4才发布新owner绑定增量，纯布局不误报。另131条协议确证单卡锁时FORM_STATE误报可应用；修后汇总与动作资格同源。16次31-owner读回、12次业务操作证明锁时保草稿、当前版本写被锁拒绝、解锁接续及另29对象260字段不串。两个定向RED、最终3个框架过滤与1个模板过滤的源身份已核。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/binding-lock-r46/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/binding-lock-r46/audit.json)

`b5ceee487e1b4be9a95453a3fd5843e1` 经review `f3c8c8691d4b4aa5a34f9f633fe9e77c`、`c71d415e761842e9aa18d5598c408eb3` 经review `0cbc7f59d750427f8d37264930cadf3f` 独立批准，库读回均completed、generation1、失败0。[库读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/binding-lock-r46/review-results.json) 保留受控AX退出和锁屏前台/画面/IME/VO/原生迟到事件的证据边界；READONLY为静态声明，动态锁通过availability表达，不把两者混同。

本轮默认owner6200始终未锁。额外源码审查发现默认锁可能未统一进入默认formSnapshot及组合卡feedback，虽然实际执行端已有默认锁拒绝。已登记 `3f39ae06baf34afc978b298890fdb45d`、event `bdd2024d8601463ba6eab32ef4baf359`，状态needs_evidence；这是待运行确认的既有路径，不能叫作r46新回归或已实证误报。[源码观察](../../work/prototype-host-workspace-20261110/guidance-review-20261117/binding-lock-r46/default-lock-source-observation.json) 下一包只补这条共同资格传播和正常解锁继续，不再重跑已绿换绑、结构改版或输入矩阵。

<a id="inherited-lock-shared-availability-next"></a>
## 108. 下一完整包：默认锁与卡片锁的共同资格及解锁接续

### 108.1 唯一目标与执行方式

**正常Mac Mixed Form里，默认owner锁及独立卡片锁作用下，公开表单汇总/字段/动作、手写与生成控件和实际业务执行表达同一当前资格；锁不丢草稿，解除默认锁也不绕过仍在的卡片锁。** 先用公开连续链确认issue `3f39ae06baf34afc978b298890fdb45d`，属实再修正常权威模板；若反例不成立，给出可复算解释，不制造生产补丁。

原执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 以GPT‑6.1 Sol/max继续，允许按需委派6.1 Sol、6.1 Terra和Luna，数量与档位按需要；写集、同target构建和桌面互斥。先读AGENTS、ACTIVE E、当前app-dev及本§107–108，核实际依赖与反馈，实修前原子认领；仓颉代码按需用语言技能。完成主动回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 独立复核并续派，不等用户转发或再次批准。

本包推进的是共同定义的当前资格能被人和AI一致消费，复用已有owner、锁、表单绑定和生成区域；不新增权限引擎、动态规则协议或运行依赖，不把模板修复冒称全框架全部资格均通过。

### 108.2 已批准基线与责任入口

复用r46 SDK `/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Binding Changes and Card Lock SDK`，content `2f8003a44de7fd8997d821f8e6d880ad0b9655e4e8af673e8fb3b8811b030d9f`，680输出/653输入。正常消费者 `/Users/jiangxuanyang/Desktop/.cjgui-r26-external.vIbPk5/Mixed Form`，最终签名应用 `target/release/CJGUIBindingAndLockR46.app`、exe `36a9108e8cc6241f8c148503de69ba854fce1bf4c8d7897e1dd537db3a424b7a`。沿[原正常链](../../work/prototype-public-observation-20261114/r46-binding-changes-and-card-lock/README.md)复用一个构建目录和自有实例，不启动旧签名应用、不另造简化owner验证副本。

源码线索是正常模板 `domain.cj` 的formSnapshot、默认/卡片executeAction及MixedPresetProvider，`preset_cards.cj` 的snapshot/actionAvailability和collection.feedback。当前执行端已在默认locked时阻止默认和卡片编辑/Apply/Cancel；默认表单汇总只看校验/基线版本，卡片反馈主要看自身锁。上述是定位线索，开工核同版及实际调用，不能把静态推断当运行证据。优先复用一份有效资格及原因供汇总、控件和执行使用；不要分别给三种界面补不同if，也不为应用规则改native或新增通用框架开关。

默认锁、卡锁是既有产品规则。编辑、Apply、Cancel当前是否被锁拒绝、两个锁同时存在时的原因优先级，按现行实现及公开契约核定，不为了测试重订。锁变化影响context/owner revision，但不得凭空改正文、applied或draftVersion；静态readOnly与运行期不可用分开记录。版本陈旧先拒绝不等于锁资格已验证。

### 108.3 一条有限正常连续链

1. 仅凭公开入口发现默认owner、A/B及现成SET_LOCK、字段与动作。按已有正常路径准备A的生成卡，默认/A/B分别留可识别的未Apply草稿，并记录原业务版本、draft/applied、接受字段/动作及必要非目标数据。对象身份从发现取得，不把示例数字当协议常量；不需要重复r46换绑。
2. 通过既有公开SET_LOCK锁定默认owner，保留首个回包并等待正常场景接受。读默认表单及A/B的FORM_STATE、字段/动作资格和手写/生成接受投影，核各处作用域和原因是否对应实际执行。用当前context和正确draftVersion尝试被规则禁止的编辑/Apply/Cancel，至少覆盖默认对象与一个卡片的各自执行分支；逐项保留实际拒绝和完整前后状态。可以复用既有测试补其他同源分支，不扩全部对象排列。不能用旧版本冲突或灰显代替当前规则拒绝。
3. 通过原来允许的SET_LOCK使B保持独立卡锁，再解除默认锁；若现有规则不允许在默认锁时设置卡锁，则先设置B卡锁再锁默认，明确顺序即可，不新增绕过入口。接受后默认/A恢复原资格，B仍受自身卡锁约束，全部草稿保留。沿当前身份继续A编辑→Apply，再编辑→Cancel，核手写/生成同owner与非目标数据不串。只需一次有区分力的叠加/解除链，不穷举开关矩阵。
4. 按原关闭保护正常结束，自有草稿/未保存UI按既有流程处理，核应用退出和端点退役。首次失败原件保全，不重投写操作、临时解锁或客户端过滤刷绿；允许只读轮询观察正常结算。

若有桌面会话，选一笔真正生成字段或可见按钮的普通输入，经同owner公开读回，再截图核受影响画面。仍锁屏只检查一次，公开/接受链照常推进；受控AX、系统键鼠和公开调用分别标注，前台/像素/IME/VO保留未验。不私自解锁、不反复截屏，不因此暂停独立工作。

### 108.4 修复、验证、反馈与交付

确认矛盾后在上述issue补RED并认领精确写集，先定位共同模板的当前资格来源，再做最小修复。若已有同版共同实现，优先接通；如必须触及框架公共契约或与他线冲突，集中说明责任及方案交指导，其余独立项继续。保留既有单卡锁、校验和版本拒绝，不硬编码测试对象、不另造UI状态镜像。必要定向RED/GREEN围绕实际责任，随后同一正常消费者的上述连续链；无新失败或风险不重开旧生成换绑、结构重排、性能、完整VO/IME或全平台矩阵。

无生产变更不重建/重导。有变更沿r46锁做最小source-lock增量，保留他线冻结输入，不整树收进未验改动；模板与正常包外消费者同步，再核真实编译来源、签名和受影响运行链。source_fix/sdk_inclusion/consumer_verification分别记。修复经attempt/submit至pending_review，指导独立批准；若实际无缺陷，记录反证与有限覆盖，不自批或伪造修复状态。

结果追加本任务唯一节、主交付唯一编号、ACTIVE E≤600字，先说修复的真实使用问题及解锁后行为，再给身份、原始请求、剩余边界。遵守[容量](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：默认新增≤10GiB、峰后≥20GiB，产出前重查；复用一个消费者构建目录，保必要RED与最终候选及最近可用基线，finally精确清理自有进程/socket/临时材料，报告新增/保留/实际释放及余量。保护用户实例、剪贴板和他线资源，不改skill、不接管H/W/L、不stage/commit/push/发布。完成直接回指导续派。

<a id="inherited-lock-shared-availability-r47"></a>
## 109. r47 默认锁与卡片锁共同资格（2026-11-17）

批准 r46 应用经公开操作确认，默认锁场景已接受时，当前请求由锁拒绝，默认／A／B 三份汇总仍报可应用，卡片资格及多处接受控件仍启用。本轮把默认锁原因接入默认汇总和卡片有效资格，卡片自身锁优先。手写和生成默认控件共用既有锁感知反馈，执行端复用相同 owner 判断。 [修前原协议](../../work/prototype-public-observation-20261114/r47-default-and-card-lock/red/wire.jsonl) · [实现及定向 RED/GREEN](../../work/prototype-public-observation-20261114/r47-default-and-card-lock/README.md)

最终同一签名应用中，默认、A、B 都有未应用草稿时加默认锁，三处公开资格与接受控件禁用一致。默认及 A 在 v4 使用实际 draftVersion 1，各发编辑、Apply、Cancel 并均被默认锁拒绝。叠加 B 锁时 B 优先报卡片锁，解除默认锁恢复默认和 A，B 手写及生成仍禁用且当前请求被拒。A 继续编辑／Apply／编辑／Cancel，最终业务 v12，A 4／4，默认和 B 保原草稿 1／0。27 次全量 31 owner 读回，另 28 个对象的 252 字段一致。 [接受后读回](../../work/prototype-public-observation-20261114/r47-default-and-card-lock/final/12-b-remains-locked.json) · [最终协议](../../work/prototype-public-observation-20261114/r47-default-and-card-lock/final/wire.jsonl) · [复算](../../work/prototype-public-observation-20261114/r47-default-and-card-lock/audit.json)

最终 SDK `df9dd040…` 为三个模板生产输入与一个模板测试的源锁增量。正常包外应用重建并严格签名 `2fca0a3b…`，两项定向测试通过。反馈 `3f39ae06baf34afc978b298890fdb45d` submission `ef6c0dd8db284130a3dbddd614e97de4` 为 `pending_review`，实修失败 0。锁屏下用受控 AX 挂载既有默认手写折叠区并完成原关闭保护，应用退出并释放端点。前台物理键入、业务按钮点击、画面、IME／VoiceOver 和原生队列迟到事件待验。 [交付](../../work/prototype-public-observation-20261114/r47-default-and-card-lock/README.md) · [构建身份](../../work/prototype-public-observation-20261114/r47-default-and-card-lock/build/identity.json) · [回执](../../work/prototype-public-observation-20261114/r47-default-and-card-lock/feedback/submission.json)

<a id="inherited-lock-r47-guidance-approved"></a>
## 110. r47 独立批准与正常工作会话接续（2026-11-17）

指导独立核257冻结原件、15提交证据与8源快照、新旧SDK680输出/653输入的四模板增量、正常构建483/465/2/2及两签名。159条旧协议与163条最终协议直接复算；27次31-owner读回、20次实际调用中8次当前锁拒绝，业务和接受控件对应，解除默认锁保B独立锁、默认/B草稿1/0及另28对象252字段。493输入RED为真实断言失败、GREEN两个定向过滤通过。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/inherited-lock-r47/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/inherited-lock-r47/audit.json)

`3f39ae06baf34afc978b298890fdb45d` submission `ef6c0dd8db284130a3dbddd614e97de4` 经review `67375d0773824f44a4bb9ef7805570c4` 批准；库读回completed、generation1、失败0。批准公开业务资格、汇总及accepted禁用/恢复范围；不追认锁屏前台/像素、IME/VO或原生迟到事件。[库读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/inherited-lock-r47/review-result.json)

另有源码线索：模板仍把默认锁传给multiObject的前置阻挡，直接适配器方法先返回默认锁原因，卡片owner反馈/公开业务则在双锁时优先卡锁。accepted控件通常优先取formFeedback，未证其原因显示错误，也未运行直接生成动作反例。登记needs_evidence `5053a0d5f5a64a3788e7c5cc4f281b23`、event `61f32491939d4264b61a015a4e10d9ed`，下一包先作最小区分，不把此说成r47锁绕过。[源码观察](../../work/prototype-host-workspace-20261110/guidance-review-20261117/inherited-lock-r47/adapter-lock-source-observation.json)

整体取舍：锁的核心状态链已收口，不继续扩开关排列；按[设计导航](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)与[共同操作验收](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#最小共同操作阶段)，下一收益在正常包外Mixed Form的冷启动接续。r24已有原型宿主四窗会话证据，保留不重跑；当前模板只有相关内存往返/关闭夹具和恢复正控，不能拼接成其真实包外保存重开已经通过。

<a id="mixed-work-session-continuation-next"></a>
## 111. 下一完整包：正常混合界面的保存、冷启动与共同编辑接续

### 111.1 唯一交付目标与执行方式

**同一正常Mac Mixed Form里，A/B业务草稿与生成界面分别经各自真实保存入口持久化，正常关闭后冷启动，公开入口能重新发现同一业务对象及新运行身份，手写/生成投影与保存内容一致并继续编辑；当前资格始终由同一业务规则解释。** 先收束§110的适配器原因线索，再做一条正常冷启动链。一个完整包，不拆半截提示词，不为验证而增加第二套业务镜像、保存协议或Agent运行依赖。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT‑6.1 Sol/max继续；按需委派6.1 Sol/Terra/Luna，写集、同target构建和桌面互斥。先读AGENTS、ACTIVE E、本§110–111及当前app-dev，核依赖/反馈后认领具体实修写集；仓颉开发按需加载语言技能。完成直接回指导 `01a1b890-7031-7561-96d6-63338d64e3f5`，指导独立复核并续派，不等用户批准小步骤。

### 111.2 复用基线和明确保存范围

基线为r47 SDK `/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Default and Card Lock SDK`，content `df9dd0408f5cdf61a35be714dc2495677cf0697de5109b605ceaac3258828414`（680输出/653输入）。继续用 `/Users/jiangxuanyang/Desktop/.cjgui-r26-external.vIbPk5/Mixed Form` 和正常签名 `target/release/CJGUIInheritedLockR47.app`，exe `2fca0a3bf723c3aece788694faf3723c7d66a8e204428b4d9223808a6ee92213`。先核实际在用身份；无生产变化不重建/重导，不整树吸入他线冻结外改动。

已有入口：模板README的`--work-session`、`--ui-document`，`PresetCardCollection.workSessionPayload/restoreWorkSessionPayload`，controller `saveWorkSession`、工作区/关闭保护，以及随包client的`work-session-readback`和现有字段/动作/结构读写。业务会话只覆盖固定cardA/cardB的draft、applied、字段/业务版本、A/B选择和各自锁位；默认owner6200及其他卡片不在此保存范围。生成界面是独立文件，业务保存不隐式保存UI，两个文件没有联合原子提交承诺。endpoint、窗口target、候选ticket是新进程身份，不恢复旧值。以上开工按实际同版契约核对，有差异如实记录，不自行扩大产品持久化范围。

复用r24宿主保存、r44同绑定改版保草稿、r45换绑、r46–47资格和模板既有恢复单测；只补正常Mixed Form缺失的冷启动组合。用任务私有的会话和UI文件，不读取/覆盖用户工作文件，不用手工写payload冒充应用保存。

### 111.3 先处理一条原因线索

对issue `5053a0d5f5a64a3788e7c5cc4f281b23`，用正常模板同版装配与实际owner构造最小可区分反例：默认锁与B独立锁同时存在，比较B的formFeedback、multiObject直接field/actionAvailability和实际生成动作拒绝，与公开owner路径按原契约核因。源码入口是 `main.cj` 的multiObject装配、`composable_ui_generated_multi_object.cj` 的ownerBlockedReason前置分支，以及卡片`lockedReason`；本阶段不预判为共享适配器契约错。

若确认同一应用重复锁来源导致矛盾，认领后在正常模板消除重复规则或正确接通具体owner；保住默认对象资格、未知/退休目标及接受身份保护。不能为了卡锁原因直接删除共同适配器所有调用方的全局阻挡，也不放宽权限/版本拒绝。只补能区分该责任的一组定向RED/GREEN及正常消费关联，不重复r47整条锁矩阵。若差异是合法明确的适配器策略，说明与模板对外承诺的关系，校准误导处并交依据，不造补丁。生成/原生交互未实测的部分仍保留边界，不让源码结果冒充鼠标点击。

### 111.4 一条正常保存与冷启动连续链

1. 用私有工作会话和主UI文档路径启动正常应用并启用原协作。先核现有新文件策略；必要初始UI文件经已有正常创建/保存入口建立，不能脚本合成当前结果当作“保存成功”。只通过公开事实发现A/B、当前选择、字段/版本/锁、实例和窗口。公开生成或加载两张实际presetCard；确认真实场景接受，不手工设accepted。若已有同版保存对象结构可复用，直接复用。
2. 给A/B分别写不同的未Apply标记，保留applied原值；用既有SET_LOCK保留B独立锁，默认锁保持解除。选择B，确保选择和两份草稿成为实际待保存状态。对接受结构做一处有意义的标签或布局修改，使用已验结构提交。保存前记录业务完整字段/版本、生成结构及接受投影；别为了验证重排再次跑旧拒绝矩阵。
3. 分别通过现成UI文档保存入口、工作区按钮/File菜单或已有公开动作保存两份文件。先从公开/语义入口确定目标和范围，不能靠截图猜按钮。核两个保存各自成功且相应脏状态结算，读取任务私有文件作为实际磁盘证据；保存未Apply草稿不等于Apply。没有公开业务保存动作时可用现有可见按钮/菜单的语义动作，准确标成受控UI路径，不据此临时造通用协议。锁屏下如需进程内AX辅助，只允许精确触发现存语义控件，不能直接调用私有保存函数/改owner/伪造成功。
4. 正常退出并确认端点由应用退役，以相同私有路径冷启动。仅从新descriptor重新发现并读`work-session-readback`/生成实例和owner；等原UI文档按正常票据接受，再逐字段比较A/B的draft、applied、版本、选择与B锁及已保存结构。新endpoint/运行身份不同；不把旧窗口token沿用成新身份。默认owner和其他卡片按原初始化策略，不要求它们持久化。
5. 通过当前公开身份解除B锁，选择A，继续A编辑→Apply，再给B编辑→Cancel，核两份手写/生成投影与唯一owner一致。保留初次失败、前后字节及版本，不用反复恢复/重投写入救场。正常收尾保存或放弃本轮后续变更，走原关闭保护并清自有端点。一次冷重开足够，除非实际失败说明额外一次能改变结论。

桌面可用时择一笔生成字段/可见业务动作补正常输入，最后才截图核一致性。仍锁屏只确认一次，公开/accepted和受控语义路径能独立推进；物理输入、前台像素、IME/VO仍未验。不得解锁/改系统长期设置，保护用户实例与剪贴板。若环境阻断某一步，保全具体缺口，其余独立项继续，不把受控证据改称真人链。

### 111.5 实修、交付与容量

保存、恢复、结算或资格出现实际错误，先查已有反馈和原实现归属，原子认领后修权威模板或必要共同机制，正常消费重新经过原失败边界。优先复用已有文档工作区/会话文件绑定和owner校验，不新造持久化状态机；通用机制疑难按设计导航查只读参考，公共契约不明或写集冲突集中交指导。未验不改称完成；没有缺陷不为本包强制生产改动。

有生产改动沿r47批准锁做最小增量，正常包外应用同步并重建，核源锁/实际编译/签名和受影响消费；相关修改汇合后一次必要回归，无新失败不逐补丁重跑整包。没有源码变化则复用包与构建。source_fix/sdk_inclusion/consumer_verification分别写，确认问题attempt→submit至pending_review，由指导独立批准，不自审。

在本任务追加唯一结果节、主交付唯一编号、ACTIVE E≤600字。先说保存/重开后能继续什么、实际修复了什么及剩余，再给原始请求、文件、源/包/运行身份。遵守[容量](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：一个复用消费者构建目录，默认新增≤10GiB、峰后≥20GiB，大产出前重查；保必要RED、最终候选及最近可用基线，finally精确清理自有进程/socket/私有临时材料，报告新增/保留/实际释放/余量。不改skill、不接管H/W/L、不stage/commit/push/发布，不重开旧性能、VO/IME、全平台或所有文件故障矩阵。完成直接回指导接续。

<a id="mixed-work-session-continuation-r48"></a>
## 112. r48 普通 Mixed Form 保存、冷启动及共同编辑（2026-11-17）

A/B 工作会话和主界面文档经各自保存控件写出，正常退出后新端点逐字段读回草稿、已应用值、版本、B 选中与独立锁。生成文档按新票据接受。解除 B 锁后，经公开编辑和前台合成鼠标 Apply A，再编辑并 Cancel B。A/B 最终草稿与已应用版本为 2/2、3/3，手写及生成控件读回一致。走原关闭保护放弃试验续写，应用自行退役两个端点，原保存文件保持相同字节。 [原始文件、请求及运行身份](../../work/prototype-public-observation-20261114/r48-mixed-work-session-continuation/README.md) · [最终窗口](../../work/prototype-public-observation-20261114/r48-mixed-work-session-continuation/ordinary/reopened/final-window.png)

双锁拒绝由实际 owner 判因，修模板的文档区超长语义 ID 和生成卡片写入漏推进公开版本。最终签名在两个文档区的六次 GET_CONTEXT 均成功，前台 Apply 后公开版本 3→4，旧版本 SET_LOCK 返回 `stale_version`，继续到 7。 [复算](../../work/prototype-public-observation-20261114/r48-mixed-work-session-continuation/audit.json) · [定向测试](../../work/prototype-public-observation-20261114/r48-mixed-work-session-continuation/tests/context-green/result.json)

SDK `6099d7bc…`，包外签名 `d4bcc2e7…`。反馈 `5053a0d5…`、`0d1eefb7…`、`76ae7abe…` 已提交独立复核。当前验证覆盖 Mac 普通应用的公开、AX 及前台合成指针路径。IME、VoiceOver、原生迟到事件和其他平台未验。 [构建](../../work/prototype-public-observation-20261114/r48-mixed-work-session-continuation/build/identity.json) · [待复核](../../work/prototype-public-observation-20261114/r48-mixed-work-session-continuation/feedback/pending-review.json) · [容量](../../work/prototype-public-observation-20261114/r48-mixed-work-session-continuation/capacity.json)

<a id="mixed-work-session-r48-guidance-approved"></a>
## 113. r48 独立批准与正常无障碍消费接续（2026-11-17）

指导独立核466冻结文件、30提交归档证据和14源快照；最终SDK680输出／653输入、四模板真实增量、正常构建483／465／2／2及25应用源、严格签名均匹配。74+78条正常原始协议复算，31-owner检查点、898字节工作会话和684字节生成文档证明A/B未Apply草稿、字段版本、B选择及锁保留；新端点恢复的结构正文逐字节相同，结构版本按新会话从1开始。公开context从0开始，不把旧进程CAS版本当持久化数据。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-work-session-r48/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-work-session-r48/audit.json) · [结构对照](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-work-session-r48/structure-supplement.json)

修前六次文档区invalid_snapshot到修后六次成功；生成Apply修前改变applied却停在公共v3，修后3→4，旧v3请求拒绝保旧，继续到7。两个定向RED和四个GREEN过滤、owner写回调避免双增／恢复基线不增、双锁分流及旧身份拒绝均核过。最终截图已实际查看，与B选中和两卡业务值一致；两次正常退出释放端点，原保存文件不变。此为公开、受控AX及前台合成指针证据，非真人／VoiceOver／IME。[原始交付](../../work/prototype-public-observation-20261114/r48-mixed-work-session-continuation/README.md)

三项均由指导批准、库读回completed／generation1／失败0：`5053a0d5f5a64a3788e7c5cc4f281b23` review `5d89989fd0c94f41b2cee2becc3ef4d3`；`0d1eefb701804c05a2fe049c9a292f34` review `c3dc6db6d54d4254b2e7dfcd0d381564`；`76ae7abe28aa47819fd78994f58e5638` review `be983f875edc4fc1bc6717ada71a6e01`。[状态读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-work-session-r48/feedback-readback.json)

整体取舍：公共发现、资格、保存与冷启动已形成正常链，不再扩同一状态排列。按[完整性视角](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#规划大阶段时的完整性视角)和既有[F5边界](../plans/2026-09-26-framework-capability-roadmap.md#f-accessibility-consumption-review)，下一收益是正常Mixed Form的真实VoiceOver操作，检查共同语义是否也服务屏幕阅读器。旧H1已证滚动代理，不重造或重跑完整H1矩阵；本次补手写／生成业务控制的实际消费，不把所有旧F5要求压进一个包。

<a id="mixed-voiceover-normal-consumption-next"></a>
## 114. 下一完整包：正常混合表单的真实 VoiceOver 与公开业务接续

### 114.1 唯一目标与执行方式

**在同一正常Mac Mixed Form中，真实系统VoiceOver能导航到具体卡片及字段，读懂名称／值／当前资格，完成一笔实际编辑和Apply，再与公开入口、手写／生成控件及唯一owner对应；发现阻断这条正常链的缺陷，在其权威归属修复并交独立复核。** 一个完整包；不以AX查询、AXPress、普通按键或VoiceOver进程启动替代真实VoiceOver，不扩成所有辅助技术或全控件认证，也不增加应用运行依赖。

原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 继续，主模型GPT‑6.1 Sol/max；允许按需使用6.1 Sol／Terra／Luna，数量和档位按工作需要。桌面、同target构建和重叠写集串行。先读AGENTS、ACTIVE E、本§113–114与当前app-dev；消费方识别实际依赖，开发仓颉按需加载语言技能，桌面按agent-desktop既有技能。查相关反馈并原子认领实修写集；不抢占H/W/L。完成直接回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 独立复核和续派，无需用户转发或批准小步骤。

### 114.2 批准基线与复用入口

采用r48批准SDK `/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Mixed Work Session Continuation SDK`，content `6099d7bc2656dd8f8545e92321a2ce213bbfba0c9a0ef53b446354a1d930b0f1`（680输出／653输入）；正常消费者 `/Users/jiangxuanyang/Desktop/.cjgui-r26-external.vIbPk5/Mixed Form`，签名 `target/release/CJGUIWorkSessionR48.app`、exe `d4bcc2e7a83461e1381a23b7e23a277b24da9880299c31420e70310eba90d531`。先核真实启动/依赖，不跑旧签名包。私有数据复用r48保存格式与生成结构，保留原证据文件只读，当前实验文件另设确切归属；不再证明一次r48完整保存冷启动链。

复用共同accepted语义、owner字段／动作／availability和native AX wrapper、既有NSScrollView可访问代理；责任入口是 `runtime/cjgui/ACCESSIBILITY.md`、`src/composable_ui_window.cj`、`native/cjgui_internal_renderer.m` 的AX投影／rebuild／动作，以及模板字段与semanticHelp声明。应用漏声明在模板修；共同投影／系统桥缺陷在原责任修，不复制另一套AX业务、权限或编辑事务。通用机制不明按设计导航查只读参考，不引入外部GUI运行时。

可直接复用的旧工具与证据：

- [vo_keys.swift](../../work/prototype-host-20261108/tools/vo_keys.swift)、[vo_tools.swift](../../work/prototype-host-20261108/tools/vo_tools.swift)、[vo_nav.py](../../work/prototype-host-20261108/tools/vo_nav.py) 提供指定PID、完整修饰键按下/释放、逐步导航和字幕留证。核当前可用命令后复用；不按本轮号克隆整套驱动。
- [旧VO状态与边界](../../work/prototype-host-20261108/evidence/candidate/voiceover/final-observation.json)和[恢复记录](../../work/prototype-host-20261108/evidence/candidate/voiceover/state-restored.json)说明Quickstart、WindowSharing、VO游标/键盘焦点及窗口匹配的区别；不能见进程就当就绪。
- H1真实第24项滚动原件位于 `work/prototype-host-20261108/evidence/candidate/h1-h2-closure/`，按实际路径核对；旧方法可复用，旧SDK/进程证据不冒充本次正常Mixed Form通过。

### 114.3 一条有界正常消费链

1. **先从公开事实认识当前界面。** 用正常连接发现A/B、选中key、draft/applied、字段和可用动作、手写详情和实际生成卡。按原入口准备A可编辑、B独立锁且有可识别未Apply草稿；已有同版UI结构直接正常加载，不手工写accepted或另造测试owner。保留首次原始回包及非目标状态。读取AX只用于定位和区分投影问题，不当VoiceOver结果。
2. **建立真实VO就绪。** 开工只核一次桌面／锁屏和当前VO、字幕、Quick Nav／焦点设置，保护用户状态。用系统正常入口启动或使用VO、正常处理Quickstart，确认VO游标确实在本实例及至少一次实际读出；保留系统输出（字幕原图或其他可靠系统读出）和对应进程／窗口／语义对象。临时字幕/OCR仅辅助，须核字幕窗口身份和原图；不能靠普通Space或AX焦点宣称VO激活。用户桌面授权已在AGENTS，无需再请求让出电脑。
3. **读懂同一业务对象。** 经VO自己的导航／交互命令读到选中对象、手写字段当前值及一张生成卡字段/按钮；对B锁定字段至少辨明不可编辑或动作不可用，并核公开原因来自同一业务规则。原因可通过现有可访问说明／状态文本获得，不强迫VO按固定句式自动朗读，也不为过测试另起只读说明窗口。若生成卡在屏外，正常VO导航/滚动到达，复用viewport/reveal；不得先公开滚动或AXPress目标后称VO自主到达。只补这条链所需可达性，不重跑H1整套边界。
4. **真实编辑和激活。** 通过VO交互进入A的一个正常输入控件，实际系统键盘输入一个短、可区分标记（可含中文/emoji但不将Unicode注入称IME组合）；读取公开draft字节、applied和版本。再用VO自己的激活命令触发该owner的生成Apply或手写Apply，优先选择前一步尚未验证的呈现，确认applied精确、公共CAS推进、另一呈现同步且B草稿/锁未串。工具驱动VO、普通系统键入、直接AX操作分别标注；不得将直接owner写入当VO编辑，也不要求真实用户手动介入。
5. **公开与VO接续一次。** 公开入口沿当前身份做一笔小的草稿更新，VO导航回同一字段读到新值，并用现有Cancel恢复；或者若前面已完成等价双向链，直接引用避免重做。只核这次受影响的owner及非目标数据，不重开所有旧版本/保存矩阵。最后截图仅核公开/VO读出与可见受影响区域一致，不依截图先猜业务。按正常关闭保护结束并核端点由应用退役，恢复仅本次改动的VO/字幕等系统状态并读回，保护剪贴板和用户实例。

### 114.4 实修与环境边界

首次失败按“应用声明缺失／共同accepted投影缺失或错误／AppKit桥未接收／VO已收到但消费不同／工具或桌面环境限制”分层定位。保存对应原始输入、系统输出、owner前后和准确身份。相关已登记问题追加证据；新问题先查重再记录、原子认领。根因明确后自行修正确归属、必要定向RED/GREEN，再用最终正常消费者重过原失败边界，不只让探针变绿。共享修改按调用方/影响范围补最小回归；禁止改业务规则、直接伪造AX成功、延迟/重投刷新刷绿或把屏外对象删掉逃避可达性。

桌面真锁屏或现有工具拒绝时只保留一次明确边界，不擅自解锁或改长期系统设置，不反复切VO/重启凑成功。可独立完成源码归因、有明确反例的修复和定向检查；依赖真实VO的步骤保留未验并集中回指导，不自行改称整包通过。若就绪正控失败，先按已有工具/系统机制做一次能区分原因的校准，无新证据不继续多轮盲投键；其余独立工作继续。此包不追系统输入法本身、物理光子时延、全辅助技术／全平台或所有旧AX历史。

### 114.5 同源交付、反馈及收尾

无生产变更则复用r48正常签名/SDK，不为验证强制改源码或重导。有变更沿批准源锁做最小完整闭包增量，保留他线冻结输入；模板与包外消费者同步，实际编译来源/签名与同源SDK逐项核，按改动风险统一跑相关检查与正常受影响链。不要为每一小补丁重编／重验全套。公共接口新增先证明现有不能接通，维持experimental范围。

source_fix、sdk_inclusion、consumer_verification分别回接，实际缺陷经attempt/submit至pending_review，由指导独立批准；失败累计保留，无缺陷就写有边界的消费结果，不制造“修复完成”事件。追加本任务唯一结果节、主交付唯一编号、ACTIVE E≤600字；先报告VO实际完成的使用行为、真实修复和未验，再给原始请求/字幕/身份。临时采集/调试入口不混进最终正常运行。

遵守[容量](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)：默认新增≤10GiB、峰后≥20GiB，写前重查；复用一个正常消费者构建目录，保必要RED、最终候选与最近可用基线，不因新轮次复制整包。字幕截图/录像设有限时段，普通日志单文件≤64MiB、当轮≤512MiB；采集finally停止并按归属清自有进程、socket和临时物，不删用户/他线资源。报告新增/保留/实际释放/可用空间。不改skill、不stage/commit/push/发布。完成主动回指导，复核后直接接下一完整包。

<a id="mixed-voiceover-normal-consumption-r49"></a>
## 115. r49 真实 VoiceOver 正常消费与公开接续（2026-11-17）

同一签名 Mixed Form 中，系统 VoiceOver 读出选中 B、变暗的手写「打印任务」和独立锁原因。经 VoiceOver 导航选择 A、进入手写字段，普通系统按键键入 `490781`，再用 VoiceOver 滚动、定位生成卡和激活「应用」，公开版本 7→8。公开按当前版本把 A 草稿改成 `490782`，VoiceOver 顺序返回原「打印任务」读到 `490782`，激活「取消」后两处显示与已应用值均回到 `490781`，版本推进到 10。9 次 31-owner 读回中，B 的草稿/版本/锁和其他非 A 业务字段均通过核对。 [交付](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/README.md) · [B 锁原因字幕](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/final/captions/08-b-field-help.png) · [公开更新后的字幕](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/final/captions/36-read-fresh-generated-a_3.png) · [复算](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/audit.json)

r48 的 AX 通知与当前值已更新，VoiceOver 顺序返回仍读旧值。同字段的项目选取器可读最新文本，系统字符范围查询返回 `-25213`。同输入、单改原生桥的候选消除差异。修复将文本字段的 AX 范围查询接到现有当前编辑或已接受文本，涵盖锁定 B 含 emoji 的完整范围和越界检查。批准源锁 653 输入仅增量替换 macOS 原生桥，最终同源 SDK `239f2355…`、正常签名 `eb9fac0a…`，25 个应用源码逐一核哈希。 [旧值原图](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/current-value-probe/captions/12-comparison-sequential_3.png) · [单改原生桥原图](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/range-trial/captions/12-range-sequential_3.png) · [源码差异](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/source/workspace-native.diff) · [SDK 增量](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/source/sdk-delta.json) · [构建身份](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/build/identity.json)

最终正常窗口画面与公开状态一致。通过原关闭保护退出，端点由应用撤销，两个保存文件核哈希一致。VoiceOver、字幕与系统设置原页面已恢复。工具投递系统 VO 组合键和普通系统按键，设置和关闭使用 AX。反馈 `c6f59fd0…` 已提交独立复核，`pending_review`、代次 1、失败 0。真人/物理键盘、IME、原生迟到事件和其他平台未验。 [最终窗口](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/final/normal/final-window.png) · [正常退出](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/final/normal/normal-exit.json) · [反馈](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/feedback/pending-review.json) · [容量](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/disk.json) · [冻结原件](../../work/prototype-public-observation-20261114/r49-mixed-voiceover-normal-consumption/frozen-files.json)

<a id="mixed-voiceover-r49-guidance-approved"></a>
## 116. r49 独立批准与暗色说明文字遗漏（2026-11-17）

指导独立核1200冻结原件、18外部文件、16提交归档及1源快照；SDK680输出/653输入仅native范围读取增量，正常构建483/465/2/2、25应用源和严格签名对应。73条原协议、9次31-owner读回和实际系统字幕/VO组合键证明：普通键入490781后VO生成Apply到v8，公开写490782到v9，VO顺序返回读新值并Cancel到v10，B锁和其他30owner保持。旧顺序读491101、选取器读491102、单改native后顺序读491102的原图已看；UTF-16完整/末尾空/越界查询与正常退出、端点自清、VO恢复均核过。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-voiceover-r49/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-voiceover-r49/audit.json)

`c6f59fd0be8a46ffaa7f9284ec1611d4` 的提交 `bd8afaf7355341809553df824a525298` 经review `39530d155a8f41eab9fb0419c883bc25`批准，库读回completed/gen1/失败0。[读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-voiceover-r49/feedback-readback.json) 此批准是当前正常单行A/B的VO消费；整数/多行、富文本属性、密码、IME、原生迟到事件及其他平台未据此通过。attributed range接口未单独直读属性，不称全控件无障碍认证。

最终暗色图另有 `saved-mixed-note` “保存后继续处理的预设”近黑文字，实际几乎不可读。r48保存结构漏style；同版已发布主题 `mixed-workbench-body/note`，不引用则走固定深色默认字。独立记录issue `7a897cf13b8d46c4a493179cb3809a33`，event `b2882f101c914237bbc8b51bafe305a2`，作为接入遗漏/易用性问题，不称r49回归或已证内核契约错误。[同版线索及公开样式](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-voiceover-r49/dark-label-source-observation.json) · [登记](../../work/prototype-host-workspace-20261110/guidance-review-20261117/mixed-voiceover-r49/dark-label-create-result.json) 数值对比度未测，正确角色明暗对照待下包。整体取舍：VO主链已交付，下一包短平完成真实可读性和公共样式发现，避免一处说明文字再扩成长时全矩阵或另一套主题系统。

<a id="mixed-generated-theme-consumption-next"></a>
## 117. 下一完整包：生成说明文字的主题角色与正常保存消费

### 117.1 唯一目标、执行与基线

**修复正常Mixed Form保存生成结构中的暗色不可读说明，并验证模型只凭公开样式目录即可选用现有主题角色，明暗切换及保存重开后继续可读，业务owner保持原值。** 原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 以GPT‑6.1 Sol/max继续；允许按需求使用6.1 Sol/Terra/Luna，档位和数量自定，写集/构建/桌面互斥。先读AGENTS、ACTIVE E、本§116–117及当前app-dev，核实际依赖、查重并认领 `7a897cf13b8d46c4a493179cb3809a33` 的实际最小写集。修完主动回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 独立复核和下一包，不等用户转发或逐步批准。

复用批准r49 SDK `/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Mixed VoiceOver SDK`，content `239f235530e8d52cddc3fd0b84f789cb46cc3777c17253be79a40e41c46cf379`，正常包外应用 `/Users/jiangxuanyang/Desktop/.cjgui-r26-external.vIbPk5/Mixed Form/target/release/CJGUIMixedFormVoiceOverR49.app`，签名exe `eb9fac0a0af63c6433027ff39593e891109cb5bfea643bfb209e62d66d71d056`。只读保留r48/r49保存文件及证据，给本包一份小型私有工作数据，复用同一构建目录；不跑另造owner的视觉演示。不因下发新包重建已批准二进制。

### 117.2 复用入口与明确归因

现有生成结构的 `saved-mixed-note` 仅text/fixedHeight、没有style。同版模板 `templates/macos_application/mixed_form/src/main.cj` 的 `syncMixedWorkbenchNamedStyles` 已公开body/note等文字角色，当前build在外观变化时重发同一catalog。共同生成解析顺序是默认→命名style→显式属性，不承诺无style自动继承应用主题。本阶段消费现有样式和UI文档能力，不新增主题状态、内核默认强制色或依赖。

先从公开连接取当前structure和样式目录，记录说明文字、role名称/用途/当前颜色及正确提交入口，再看对应已有原图；不要由截图猜style名，也不要把本节给出的名称当运行发现结果。若正常公开目录和同版指引已足以说明用法，修应用结构即可；若发现真实误导、缺入口或示例反复诱导遗漏，只补那个现有公共说明/模板，保留具体前后证据，不为这一次漏读升级skill或加新的审批/审美系统。

### 117.3 一条有界正常连续链

1. 按原正常入口加载本包私有保存文件，记录公开结构、当前外观、A/B业务/锁/草稿及必要版本；复用r49暗色RED原图，必要时在当前同身份窗口核一次即可。已有未引用style结构是原失败，不能先改后补造RED。
2. 经已发现的公开结构编辑入口，只给该说明添加适用的命名文字role；等真实accepted，读回结构及主题样式。不得直接写accepted、手改保存摘要、清owner或把文字换成图片。正常查看暗色，再切一次亮色并回暗色，核同一个style引用仍在、主题角色随实际外观变化且文本完整可读；使用公开事实解释当前画面，不为切换再次提交固定颜色。保留显式自定义颜色的既有能力，不统一强刷所有控件。
3. 用已有公共/可见保存入口保存该生成UI到本包文件，正常关闭后重开一次，读回style引用、说明文字及A/B状态，再核受影响画面。只为验证这份样式声明的持久化，不重复r48全部业务保存、版本冲突/多对象矩阵；如初始业务有未保存草稿，按既有关闭保护处理并明确UI文件与业务会话分别保存的边界。正常滚动到说明即可，不重做VO滚动链。
4. 收集两三张有区分力的受影响明暗图，按现有visual_review留一次收据，实际看图；不把“像素不一样”当可读性通过，不伪造对比度比值。核owner业务未因改样式变化、正常退出/端点由应用退役；恢复本次临时外观/桌面状态，保护用户实例与剪贴板。

正确命名角色若仍不生效，保存当前公开声明、accepted投影和实际图，沿既有catalog更新/生成解析/绘制责任定位；授权修阻断此目标的明确共同问题，先原子认领并与他线协调写集，再做最小RED/GREEN与正常消费。没有该反例不修改native或全局默认。锁屏只检查一次，不能用不可用截图判绿，也不强改系统锁定；能独立做的公开读回继续，依赖画面部分如实回报。

### 117.4 交付、反馈与成本

本包优先是正常消费声明修正。若无框架/模板源码改动，复用r49 SDK和签名应用，`sdk_inclusion=not_applicable`并解释已有能力已在包内；不要为一个UI文件启动新编译/SDK导出。若实际修了生产源码或随包公共说明，沿批准源锁只纳入该增量，复用工作目录并做相称的同源/正常消费检查，保留他线冻结输入。源码/SDK/应用消费状态分别回填issue，attempt/submit到pending_review，禁止自批；既有r49 completed及未验边界保持。

追加本任务唯一结果节、主交付唯一编号及ACTIVE E≤600字，先说用户实际能读/保存/继续什么，再给正确归因、实际变更文件、原件与身份。无需另造执行卡、验证框架或全平台/HIG/IME/VO/性能门。遵守[验证投入](../../AGENTS.md#verification-value)和[容量](../../AGENTS.md#artifact-space-budget)：本包以小型UI/截图/日志为主，通常无需大构建；新增默认≤10GiB、峰后≥20GiB，写前查空间，保必要原失败和最终证据，及时清本包精确归属的实例/端点/临时文件，不触他线。集中报告新增/保留/实际释放和剩余空间，不stage/commit/push/发布、不改skill。完成主动回指导，不再发同义收尾确认占一轮。

<a id="mixed-generated-theme-consumption-r50"></a>
## 118. r50 生成说明角色与保存接续，窗口画面待验（2026-11-17）

复用 r49 已批准的 SDK `239f2355…` 和签名 Mixed Form `eb9fac0a…`。先从普通公开连接发现用途为 `workbench note` 的 `mixed-workbench-note`，再核原结构和 r49 暗色图。通过一次公开候选，仅给「保存后继续处理的预设」补 `style`，accepted v1→v2，原文字与固定高度保持。公开导出得到 837 B 文件，同版新端点冷启动读回原文字和引用。 [交付](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/README.md) · [可重开界面](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/files/print-layout-themed.cjgui-ui) · [候选回执](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/source-window/02-theme-style-candidate.json)

导出后通过现有公开历史撤销源窗口当次内存编辑，再走正常退出。82 条协议原件含 5 次 31-owner 读回，业务 VERSION 均为 0，选中 B 与 A/B 草稿、锁、已应用值和版本均核对一致。三个自有进程正常退出并自行退役端点，保存原件核过哈希。 [导出](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/source-window/public-export-receipt.json) · [冷重开](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/reopened-window/05-cold-readback.json) · [复算](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/audit.json)

开工时 macOS 会话已锁定。实际明暗切换及修后窗口可读性待验，原暗色截图已实看，视觉收据为中断。主反馈 `7a897cf1…` 的公开提交/保存范围处于 `pending_review`、代次 1、失败 0。导出器的 `requirements.styles` 漏列普通节点样式另记 `f2f2ceb2…`，同版冷启动读回结构中的引用已核。 [视觉收据](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/visual/receipt.json) · [主反馈](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/feedback/pending-review.json) · [摘要遗漏](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/setup/ui-document-style-summary.json) · [容量](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/disk.json) · [冻结原件](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/frozen-files.json)

<a id="mixed-theme-r50-guidance-partial"></a>
## 119. r50 独立复核：认可公开交付，保留视觉门及共同文档缺陷

2026-11-17。指导独立核75冻结原件、8外部文件、13提交归档及1写集文件；82条原协议的5次31-owner完整RESOURCE/FIELD及VERSION=0逐行相同。结构唯一新增note的命名style，v1→2接受；导出837B原件摘要正确，新端点结构正文除协议头外逐字节相同；B选择/锁/草稿保留，三个进程正常退出并自行撤销端点，原会话/UI文件不变。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-theme-r50/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-theme-r50/audit.json)

主issue `7a897cf13b8d46c4a493179cb3809a33` 提交 `ca59689bd035466a968eef16dfe4f076` 经review `0a4dd65fe5514671a7a3e2816dfa1a0d`退回仅补视觉，`repair_failed=false`；库读回rework/gen1/失败0。当前没有修后明暗及冷重开画面，不能把实际可读性标completed；执行者已如实记录锁屏，公开成果不返工、r49批准不重开。[库状态](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-theme-r50/feedback-readback.json)

新issue `f2f2ceb2dc3d452abbd51a6cb4049d30` 已独立确证：普通node引用style，Python `requirements_from_structure`和仓颉 `CjguiUiDocumentRequirements.addNode`均漏采。安装r49 parser接受旧空styles摘要，但只补真实styles摘要且结构SHA不变即 `ui_document_requirements_mismatch`。两端共同导出/读取必须一致修复，不能只改Python；直接全量严格推导还会拒绝已发行r50旧文件。客户端样式预检缺失、最终服务端存在拒绝守卫是源码结论，尚无新的在线缺目录试验。追加event `10db0c91816641d8850a53d27a9ff703`，建议framework_fix。[同版反例](../../work/prototype-host-workspace-20261110/guidance-review-20261117/generated-theme-r50/audit.json) 这条共同可移植文档能力可以不依赖桌面继续，优先于锁屏时反复补截图。

<a id="portable-style-requirements-and-theme-next"></a>
## 120. 下一完整包：主题样式文档的可靠导出、兼容读取与正常消费

### 120.1 唯一目标与执行方式

**让应用公开导出的界面文件准确说明命名样式依赖，Python与仓颉按同一契约读取，在保住已发行旧文件的前提下正常导入/重开，并在可用桌面补齐r50的实际明暗可读性。** 两项反馈服务同一份生成UI交付，不另开无关平台或新文档格式工程。原线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` GPT‑6.1 Sol/max继续，按需使用6.1 Sol/Terra/Luna，数量与档位自定；同target构建、桌面及写集串行。先读AGENTS、ACTIVE E、本§119–120和当前app-dev；仓颉修改按需加载语言技能，实修前原子认领 `f2f2ceb2dc3d452abbd51a6cb4049d30` 精确公共源码/测试写集，视觉项 `7a897cf1…` 原执行者续领补验。完成主动回指导 `01a1b890-7031-7561-96d6-63338d64e3f5` 独立复核续派，无需用户批准小步骤。

批准构建/SDK仍为r49：`/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Mixed VoiceOver SDK`，content `239f235530e8d52cddc3fd0b84f789cb46cc3777c17253be79a40e41c46cf379`；正常包外Mixed Form `target/release/CJGUIMixedFormVoiceOverR49.app`、签名exe `eb9fac0a…`。r50的 [837B实际旧文件](../../work/prototype-public-observation-20261114/r50-mixed-generated-theme-consumption/files/print-layout-themed.cjgui-ui) 是必须保留的兼容原件，hash `f4e2a0de4e428b7d7e2db77f061c6bc08278ee11af95d75182c010505258bdfc`，不要直接修改其摘要或覆盖旧证据。当前源码与r49安装的Python/Cangjie文件相同，后续开工复核并行变化。

### 120.2 共同归属与兼容决定

责任入口为 `shared_operation_core/cjgui_ui_document.py` 的requirements_from_structure/parse_ui_document、公开导入预览及 `_missing_declarations`，`src/composable_ui_ui_document.cj` 的addNode/uiDocumentDerivedRequirements/uiDocumentLoadText/cjguiExportUiDocument，以及既有相应测试。命名style的最终服务端校验在 `composable_ui_generated.cj`，当前已具名拒绝缺目录style并保旧accepted；优先复用，不另造授权状态。使用CodeGraph/CodeLattice定位实际调用，覆盖不足查精确源码；不因名字检索无结果认定能力没有。

本包授权共同补普通节点与组合模板的真实样式依赖并去重排序。按服务端当前契约核 `style`、`titleStyle`等确属样式引用的属性；只计实际语义，不把任意字符串都当资源。Python和仓颉出口/入口使用同一规则，不以平台副本形成第二权威。摘要是可发现性信息，不能替代服务端目录、权限、当前身份或候选结算。

**旧文件兼容采用明确窄规则：** 先按现有流程核格式、完整解码、structure SHA等；分别从真实结构算完整需求full和精确的已发行旧算法legacy。声明完整等于full则正常接受；完整等于legacy才允许作为旧摘要兼容读取，并按full派生事实继续展示/预检。其他六类需求仍严格一致；任意子集、额外名称、混搭漏项或哈希篡改不接受。新导出始终写full。现有结果/诊断或交付收据清楚记录旧摘要兼容，不把旧摘要当已完整；加载不擅自回写旧文件，输入文件hash与规范化输出hash分别陈述。若实际契约使这一窄方案不能成立，带最小反例回指导，不机械扩公开字段或取消检查。

新版可读旧文件，不等于旧reader可读新完整摘要；旧r49的mismatch事实须在公开迁移说明中准确表达。本轮不承诺所有旧SDK向后识别新文件，不靠降级导出继续漏依赖。保存计划内嵌文档沿同一parse/验证链，保原endpoint、baseline和候选摘要拒绝，不新增绕过入口。

### 120.3 先反例，再一条正常链

1. 复用r50实际遗漏与指导安装parser反例，在生产修复前补少量能区分的双端用例：普通node样式与模板样式联合去重；实际旧摘要可读并得完整需求；错误/混搭摘要或错误结构SHA仍拒。至少一个普通节点style与一个服务端承认的其他样式入口正控，别把同实现输出当期望。已有相关测试继续保留，不扩全控件组合。
2. 修公共导入预检的样式发现：从同版公开入口取得当前目标目录和完整性事实，对确定缺失的命名style具名拒绝且不提交；目录不可知/不完整时如实标未知或具名不能预检，不伪装“已通过”，不信文件摘要作授权。即使客户端预检存在，服务端真实校验仍保留。用一次受控缺目录输入验证preview无提交/无业务变化，再在实际有该role的正常端点走正例；不删除正常应用已注册样式来造不可追踪状态。
3. 沿批准源锁汇合同一新SDK，在现有真正包外Mixed Form重建一次。新仓颉读r50旧文件正常启动，公开读结构与完整需求；用修后公开客户端从真实accepted导出/导入，同一内容在Python与仓颉互读/正常重开，命名role与原文精确，A/B原业务/锁/草稿不串。原始文件只读，候选/摘要错误反例不改变旧accepted。只重跑文档加载/导出受影响链，不重开r48全保存矩阵、VO/IME/性能或全平台。纯文档/客户端预检反例可先离线，最终正常消费不能被夹具替代。
4. r50视觉补验只在当前可用桌面完成：正常打开同份角色声明，先公开读当前样式/结构，再通过已有正常外观入口亮→暗→亮或反向一次，实际查看说明完整可读，并核一次冷重开的受影响画面。按既有visual_review留收据，公开事实解释截图，不能用历史角色色/锁屏截图代替新画面。沿原关闭保护结束并确认端点退役。开工仍锁屏则只查一次、不解锁/改系统设置/循环截图，完成独立文档修复后明示该visual项未过；不得为等桌面重复已绿公开链。

### 120.4 范围、交付与收尾

依赖已有生成区域、style目录、UI文档和正常工作会话；不改主题默认色、native绘制、VO范围读取或应用业务权限。若碰到直接阻断本目标的明确缺陷，保存RED、按正确归属认领并修；并行写集冲突先协调，其余独立工作继续，不覆盖H/W/L。正常应用保持experimental，不称所有平台已消费。

生产变更沿r49冻结source-lock最小完整增量导出，核真实编译来源与签名；测试与最终公开消费相称地汇合，不按每个补丁重编/导出。两项反馈分别填source_fix/sdk_inclusion/consumer_verification/remaining并submit至pending_review，指导独立批准；视觉仍不可用时不得把主可读性issue写完成或再称整包通过。失败累计0保持，环境补验不算实修失败。结果追加唯一节、主交付唯一编号、ACTIVE E≤600字，公开迁移说明仅补现有文档，不新建长期流程台账，不改skill。

遵守[验证投入](../../AGENTS.md#verification-value)和[容量](../../AGENTS.md#artifact-space-budget)：默认新增≤10GiB、峰后≥20GiB，写前复查；复用一个消费者构建目录，保当前候选、最近可用基线、r50原件和必要RED，不逐轮留整套副本。正常退出、取消/失败finally清本包精确归属实例/端点/临时文件，不动用户/他线；报告新增/保留/实际释放与剩余空间。未授权stage/commit/push/发布。完成集中回指导，直接接其下一包，不另发同义确认。

<a id="portable-style-requirements-and-theme-r51"></a>
## 121. r51 文档样式依赖、精确兼容与明暗实看（2026-11-17）

新版 Python 和仓颉由结构联合推导普通 `style`、标签页 `titleStyle` 和组合模板角色。完整摘要与精确已发行旧摘要可读，混搭、额外角色和结构哈希错误具名拒绝。公开导入从同目标原子快照核目录与修订，受控缺样式或不可知目录未提交。171 项 Python、27 项仓颉测试通过。 [交付](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/README.md) · [定向差异](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/source/production-and-guide.diff) · [预检反例](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/interop/legacy-window/03-controlled-no-submit.json)

最终签名 Mixed Form 以原 r50 837 B 文件启动。公开导入 v2→v3，Python 完整导出冷重开，应用「保存界面」由 Python 反向读回。三份结构逐字节同一 399 B 和 SHA，两个新版文件完整列出 `mixed-workbench-note`。安装 r49 Python reader 对两份新版文件均报原 mismatch。70 原协议、6 次 31-owner 读回仍为业务 VERSION 0，B 锁/草稿保持，正常退出均应用自清端点。 [复算](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/audit.json) · [互读](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/interop/legacy-window/08-python-read-cangjie-save.json) · [冷重开](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/interop/new-format-window/09-cold-complete-file.json)

原 r50 文件单独用批准 r49 签名包完成亮→暗→亮和正常冷重开。公开色 `#4d5766ff → #a8bde0ff → #4d5766ff` 对应同一说明角色，实际三图可读。 [暗色](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/visual/first/dark.png) · [重开](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/visual/reopened/cold-light.png) · [视觉收据](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/visual/receipt.json)

同源 SDK `207457ad…`、正常签名 `83e4892f…`，653 输入仅两端实现和公共迁移说明增量。共同文档 `f2f2ceb2…` 与 r50 视觉 `7a897cf1…` 均待独立复核，失败累计 0。服务器直接缺目录拒绝未在新版线上重跑，IME、迟到原生事件及其他平台未验。 [构建](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/build/identity.json) · [文档反馈](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/feedback/framework-pending-review.json) · [视觉反馈](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/feedback/visual-pending-review.json) · [容量](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/disk.json) · [冻结清单](../../work/prototype-public-observation-20261114/r51-portable-style-requirements-and-theme/frozen-files.json)

<a id="portable-style-r51-guidance-approved"></a>
## 122. r51 独立批准与指导接续（2026-11-17）

新指导 `01a1e807-5800-7b31-8021-b6c466972b7d` 接续旧聊天的 Bad Request 停点，独立核两端源码和当前读取契约、157 份冻结原件、13 外部文件、26 提交归档及 6 源快照。680 SDK 输出、653 输入的三项增量、正常构建 483/465/2/2 和签名 `83e4892f…` 实物匹配。70 条原协议的 6 次 31-owner 全字段/版本一致，受控预检前缀无提交，正常导入 v2→v3 ACCEPTED；837/871/762 B 三文件结构同为 399 B，SHA `2e0d498f…`。独立安装解析检查仍拒错误样式、其他需求变更及结构摘要错误。三张明暗/冷开原图已实看可读，四次正常退出均应用自清。[复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/portable-style-r51/REVIEW.md) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/portable-style-r51/audit.json)

`f2f2ceb2dc3d452abbd51a6cb4049d30` / submission `08262cddbeae4520ae2c8d55b826ee07` 经 review `0357b74e0d3e4e3f96aee655b0543040` 批准；`7a897cf13b8d46c4a493179cb3809a33` / submission `dfcb09e84f494f0c9fe4536f82e15f30` 经 review `a159c7dbff2b41d1beaba76097c105f2` 批准。库读回均 completed，gen1/gen2，失败均0。视觉来自批准 r49，文件互读来自 r51，身份不混写。171 Python/27 仓颉为执行者原结果，本次未重编或重启 GUI。[反馈读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/portable-style-r51/feedback-readback.json)

整体取舍：r48 解决共同版本与保存接续，r49 接通真实读屏新值，r50 的应用样式遗漏引出 r51 真实共同文档缺陷；这些修复有交付收益，不因轮数多就跳过。当前公开发现、保存、样式及 VO 已形成有限正常链；下一缺口是系统组字仍在进行时，同一 owner 遭遇公开写后的安全结算和继续输入。§54、§58 及 r31 原件仅证组字期间公开读、结束后再写，不能覆盖此交错。本包补正常输入与共同操作的实际能力，已有空闲/资源、布局/样式及发布成果按原版本复用，不扩新样例或重复旧矩阵。

<a id="system-ime-public-write-next"></a>
## 123. 下一完整包：系统组字期间公开修改后的安全接续

### 123.1 交付目标、执行和回传

**在正常 macOS Mixed Form 中，系统拼音组字尚未结算时，公开入口能依当前版本修改同一 owner；旧组字按现有契约安全结束/拒绝并保全恢复信息，新值不会被旧范围覆盖，恢复后无需换焦点即可继续一笔正常中文输入和 Apply，另一 owner 保持。** 尚未证明现版有缺陷，先实际消费；确有框架问题则在权威归属修复，没有反例则交付有边界的正常能力结果，不制造代码改动。

原执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 以 **GPT‑6.1 Sol / max** 执行完整包。用户再次授权按需调用 **6.1 Sol、6.1 Terra、Luna** 原生子代理，数量、对象、分工和思考档位自行决定，主执行者负责实现、自验和集中报告；主指导亦获相同授权。写集、同 cjpm target 构建和前台桌面互斥，优先复用已有代理。

完成或需重大归因/跨线协调时，只向新指导 **`01a1e807-5800-7b31-8021-b6c466972b7d`，host `local`** 回传，不再发旧指导。先读 AGENTS、ACTIVE E/H、本 §122–123、当前 cjgui-app-dev 并识别实际依赖；开发仓颉、操作桌面时按需加载对应技能。用户授权已在 §36.6，无需逐小步批准或要求转贴。

### 123.2 复用基线与正确归属

使用已批准 r51 SDK `/Users/jiangxuanyang/Desktop/.cjgui-r40-fresh.fif_96ev/Mixed Portable Style SDK`，content `207457ad8c220217c0b6806efa0a391f887e450cc9c195b4b85e676d2ae08b4c`；包外应用 `/Users/jiangxuanyang/Desktop/.cjgui-r26-external.vIbPk5/Mixed Form`，正常签名 `target/release/CJGUIMixedFormPortableThemeR51.app` / exe `83e4892f4034c9a0ff91d9ab2d1dc542dfd49409ce0c41e4d1055f1cc714d8d7`。同一消费者工作目录、一份小型私有会话与界面文件，原件只读；无生产修改不强制重建/导出。

复用 r30/r31 的系统拼音键码工具、输入源恢复及已有公开 client；[r31 原报告](../../work/prototype-public-observation-20261114/r31-ordinary-proxy-recovery/REPORT.md) 的 `ordinary-ime.json`、`generated-ime.json` 与 recovery 原件仅复用方法和原通过范围，不冒充新版组字中公开写已验。业务依旧来自模板 `mixed_form` 的唯一 owner/公开 CAS，生成卡复用同一字段，不新造业务镜像。

共同责任入口是 `src/text_session.cj` 的 composition 基版本、recovery draft、结束 claim/校准确认，以及 `src/composable_ui_window.cj` 的组字结算、取消/恢复和代理接续；必要系统交互在 `native/cjgui_internal_renderer.m`。已有 `testDisruptedCompositionSavesRecoveryDraftAndRecoversInput` 可作为会话层契约，不能替代真实系统链。默认 Apple 拼音重锚实验未开启，本包不靠开启实验、强行重放或放宽范围/绑定校验刷绿。通用机制不明按设计导航查只读参考实现，不引入外部 GUI 依赖。

H 线仍在接续输入归属返工，最近写集主要为 `platforms/ohos/main_core/src/{composable_ui_window,runtime_renderer_session,text_session,range_text}.cj` 和 OHOS native/消费者；没有 claimed 条目不表示线程停止。修改共同主树对应文件前查现有反馈、当前变化和实际归属，遇冲突集中协调；不覆盖/同步整个 OHOS 副本，不接管 H/W/L。ACTIVE 只更新 E 段。

### 123.3 开工固定预期，再完成一条真实链

1. **认识当前工作并证明真的在组字。** 先从公开连接发现 A/B、字段、draft/applied、版本、资格和生成投影；预设独立可复算的字符串与 UTF-16 位置，保留非目标 B 的完整业务快照。使用真实系统简体拼音和合成系统键码进入 A 的普通手写字段，记录 marked 状态/组合身份及候选窗口依据。直接 Unicode 插入或 AXValue 不算系统组字。
2. **组字中执行一次合法公开写。** 在 marked 尚在且未人为切焦点/结束时，以当前公开 CAS 对同一 A 字段做合法全值 set。按现有全值 owner 契约应接受并推进对应草稿/版本，Apply 前 applied 保持；过期 CAS 则具名拒绝且不写。具体操作、初值、基版本与预期在调用前固定；不能把拒绝合法新版本写或接受过期写同样算通过。若真实声明/owner 类型与这条契约不同，先用确切源码和公开事实区分适用性，不能修后更换判据。
3. **安全结算并在原焦点继续。** 外部值接受后，旧 marked/commit 不得覆盖新值、重复写或串到 B。沿现有默认取消、`composition_base_stale` 等具名拒绝和校准机制结算；本应保留的恢复草稿须核内容、旧基范围/版本、组合 ID/token 及可取回路径，分清会话内部存有与用户/公开入口实际可取回。不能静默丢草稿后仅以 owner 安全判完整通过，也不要求强行将旧组字贴到新正文。确认恢复条件后，在同一焦点输入一段新的中文并正常确认、Apply；每笔只写一次，独立核 draft/applied、版本、公开与原生 UTF-16 选区以及真实窗口反馈。不得额外 refocus、resize、重投字符或固定延时诱导恢复；可有界等真实状态条件。
4. **同 owner 的生成呈现最短正控与收尾。** 用已有生成卡核一次同 owner 的中文输入/读回或承接操作，确认手写和生成投影一致、B 锁/草稿/字段不串。主交错覆盖手写路径；若修复命中生成专属分支，再补该分支必要反例，不复制所有排列。最后实际查看受影响画面，正常退出并确认端点由应用退役，恢复本次修改的输入源等状态。

记录系统键码、真正系统输入法、AX 观察/操作和公开协议各自的证据。无缺陷也应留下实际新覆盖的正常链与精确边界。锁屏或系统输入法不可用只查一次，保留环境限制并推进独立归因，不改锁屏设置、不把纯会话测试称真实系统链通过。首次新失败保存原件，查重、原子认领后实修；工具故障和假设不直接记为框架缺陷。

### 123.4 修复、结束条件与集中交付

有反例时先定位应用声明/共同 owner 与会话/系统桥的真实责任，区分当前版本、旧组合基版本、绑定/场景与 native 回执，复用既有机制。已确认且属于本目标的框架缺陷继续修复，不因轮数多跳过；重大并发/FFI/归属风险或累计失败按 AGENTS 集中升级，其余独立工作继续。禁止在应用塞另一套输入状态机、无限重试/队列、取消版本保护，或自研输入法引擎。

**本包结束条件：** 一次真实系统组字中合法公开写、旧事务安全结算/必要恢复资料、新中文在原焦点只提交一次并 Apply、手写/生成同 owner 与 B 保护，均在准确最终正常消费者得到对应原件；或清楚给出具体未过门/环境阻塞。真人物理键盘、旧组字无损重放、VoiceOver、性能/所有输入法及其它平台均不由本包顺带宣称通过。不将假设矩阵无止境扩展。

生产变更才沿 r51 已批准 source-lock 汇合最小完整闭包、核公开 API/影响范围并补受影响定向 RED/GREEN、必要 `cjpm build --skip-script` 与正常包外消费；统一验证一次，不逐补丁导出。保留 r30/r31、r49/r51 原绿线及失败史。source_fix、sdk_inclusion、consumer_verification 分开，实际反馈提交 pending_review 冻结后回新指导；无问题则不制造修复 issue。只追加一个结果节和主交付节，ACTIVE E 单段≤600字。

遵守 [容量规则](../../AGENTS.md#artifact-space-budget) 和 [验证投入](../../AGENTS.md#verification-value)：默认新增保留≤10GiB，峰后宿主≥20GiB；写前重查，多线高增长协调。复用一个构建目录、当前候选与最近可用基线，保必要 RED 和最终原件，短时限量采集，finally 按准确身份清自有进程/端点/临时物并恢复输入源；不删用户和他线资源。报告新增/保留/实际释放/剩余空间。不得 stage/commit/push、发布、改 skill 或恢复其它暂停线。完成后由新指导独立复核并直接续派，无需用户再转发。

<a id="system-ime-public-write-r52"></a>
## 124. r52 系统组字中公开写与原焦点续写（2026-11-17）

在 r51 签名正常 Mixed Form（SDK `207457ad…`，exe `83e4892f…`），Apple 系统简体拼音在手写 A/6301 的 `旧🙂稿` 末尾处于 `hao` marked，组合 1。公开 `EDIT_DRAFT_TEXT` 过期 CAS 以 `stale_version` 拒绝且版本 2 保持；当前双 CAS 2/2 接受 `公🙂新`，全局和草稿推进到 3，applied 仍为 `资料 A`。旧组字一次取消，公开与原生同一字段 UTF-16 `4:4`。原焦点以系统拼音和一次空格提交组合 2 的「你好」，草稿 `公🙂新你好`，全局/草稿 4，UTF-16 均 `6:6`。实际生成卡 A 按钮应用一次后全局 5，草稿/已应用 4/4。手写和生成投影同 owner，30 个非 A 业务上下文及 A 其他字段保持，B 锁与草稿保持。已查看最终窗口。 [交付](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/README.md) · [正常原协议](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/approved-run/wire.jsonl) · [按原件复算](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/audit.json) · [窗口](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/approved-run/final-window.png)

同版 SDK 只读探针独立签名 `756033bd…`。在替换正文为 7 字节的 `公A新` 后，SDK 窗口访问器实际读回 `hao`，源版本 2、旧字节 `10:10`、draft/组字 ID 1、epoch 1、token -1（默认路径无仲裁）、同一节点绑定，原因 `composition_reanchor_unavailable/native_context_lost`。新组合基范围为 `7:7`，确认「你好」后旧草稿仍可由访问器读取。显式消费/放弃、用户或公开协作协议取回仍欠应用消费验证，当前 Mixed Form 尚无相关入口。独立系统候选浮窗未可靠观察，探针窗口已看见 marked 下划线，真实系统回调与确认具备原件。真人物理键盘、专门迟到回调、跨绑定、其他输入法和平台未验。 [SDK 读回](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/probe-run/app.log) · [来源同版核对](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/probe/source-equivalence.json) · [取回边界](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/README.md#恢复草稿的消费者接口)

两实例经关闭守卫放弃测试草稿后退出 0，端点由应用退役，系统输入源已恢复，夹具原件与私有副本读回一致。此路径未发现框架缺陷，本轮交付为运行证据，生产源码零改动。执行者自验，回新指导 `01a1e807-5800-7b31-8021-b6c466972b7d` 独立复核。 [退役](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/setup/retirement.json) · [容量](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/disk.json) · [冻结清单](../../work/prototype-public-observation-20261114/r52-system-ime-public-write/frozen-files.json) · [主交付](../plans/2026-11-08-prototype-host-delivery.md#44-108-system-ime-public-write-r52)

<a id="system-ime-r52-guidance-reviewed"></a>
## 125. r52 独立复核：安全接续认可，正常恢复入口续做（2026-11-17）

新指导独立核 122 冻结原件、26 外部文件、457 SDK 编译输入；从正常应用及只读补丁重建探针源码，与构建记录一致。465 prepared sources 仅应用 main.cj 不同，正常包实物 SHA 与 strict/deep 签名通过。64/62 条协议及日志只读复算与冻结结果完全相同，正常最终图与探针 marked 原图已实看。正常安全链认可：系统拼音 marked 中过期写拒绝、合法 v2→3，旧组合一次取消，原焦点新「你好」一次提交 v4，生成卡 Apply 到 v5，B 与其他 30 owner 保持。两实例退出自清、输入源恢复。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/system-ime-r52/REVIEW.md) · [身份核验](../../work/prototype-host-workspace-20261110/guidance-review-20261117/system-ime-r52/identity-audit.json) · [原件复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/system-ime-r52/recomputed-originals.json)

同版只读探针中 `hao`、旧 version 2/UTF-8 10:10、组字身份在新输入后仍可读，只批准**同绑定 SDK 保全**。未追认正常用户/公开取回、consume/discard、跨解绑/关闭、候选浮窗或迟到回调。§123 的正常恢复可用部分尚未收口，由 §126 实现；没有生产修复失败，不计失败次数、不伪造修复批准事件。

已登记正常接入缺口 `84506ea9e44a4177bcefb10ae2d04cb3`，event `5872c8cbf9f34fd9b2a8fea0b48057a1`，初始 unclaimed/gen0/失败0，分类 application_integration/api_usability、usability_improvement。已有 SDK 会话基础和 range_text 人端示例可复用，不认定底层已丢稿；两份容量与解绑风险只是源码边界，待针对本消费核实。[观察及证据](../../work/prototype-host-workspace-20261110/guidance-review-20261117/system-ime-r52/recovery-consumption-observation.json) · [库读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/system-ime-r52/recovery-feedback-readback.json)

整体取舍：r52 新增了此前缺少的真实系统输入与公开写交错证据，没有继续猜改框架。下一步让被中断的输入在正常应用中可见、可处理，完成共同信息与操作这一实际缺口；已有公开发现、样式/保存、有限 VO 和输入安全绿线按准确版本复用。本阶段不把扩展控件、全平台或性能复测附加为恢复入口的前置门，也不将这些未做能力宣称完成。

<a id="normal-composition-recovery-next"></a>
## 126. 下一完整包：正常恢复草稿的人与公开共同处理

### 126.1 交付与执行

**正常 Mixed Form 中，被公开修改中断的系统组字能由人和已授权客户端发现并查看，以明确身份取回或放弃；取回是草稿原所属 owner/字段上的一笔显式新编辑，失败保留、成功不重复、切换对象不串稿。** 完成 §123 留下的正常恢复入口，交付可复用的共同接入和真实消费者，不以日志或私有探针替代。

原执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT‑6.1 Sol/max 负责实现、自验及整包交付。用户授权执行者与指导按实际需要调用 **GPT‑6.1 Sol、GPT‑6.1 Terra、GPT‑6 Luna** 原生子代理，数量、分工和档位自行决定，优先复用已有代理；不自动启动外部顾问。子代理回实际父代理，主执行者集中回新指导 **`01a1e807-5800-7b31-8021-b6c466972b7d`，host local**。旧指导不再收消息，无需用户逐步转发/批准。

开工只读 AGENTS、ACTIVE E/H、本 §125–126、cjgui-app-dev 及直接相关代码，识别实际 SDK 与工作区变更；查询并原子认领 `84506ea9e44a4177bcefb10ae2d04cb3`。这是待接入能力，先核已有实现，不按“新 issue”推定必须改 native。新发现的确证框架缺陷在正确归属修复；普通接线自行推进，重大归属/安全问题按现行规则集中升级。

### 126.2 复用已有能力与最小实现边界

继续复用 §123.2 的同一包外 Mixed Form 和 r51 SDK `207457ad…`、签名 `83e4892f…`；r52 两条原始链只读保留。新源码基于 r51 已批准 source-lock 汇合必要完整闭包，不整树导出当前混有他线变更的工作区。最终源码、SDK 和正常包身份分开记录。

直接复用 [text_session.cj](../../runtime/cjgui/src/text_session.cj) 的 `CjguiTextSessionRecoveryDraft`、`recoveryDraftsValue`/`canConsumeRecoveryDraft`/`consumeRecoveryDraft`/`discardRecoveryDraft`，以及 [window](../../runtime/cjgui/src/composable_ui_window.cj) 的当前会话与 `textSessionRecoveryDrafts()`。核对 [range_text 示例](../../runtime/cjgui/examples/range_text_window_app/src/main.cj) 的取回/放弃动作和当前源选区新编辑：这是可复用思路，不直接照搬其 `drafts[0]` 或先写后消费的简化失败处理。共同数据/操作沿已有 shared_operation_core、正常字段绑定/模板与轻量公开客户端接通；尽量让标准绑定提供可复用信息与操作，应用只负责所属 owner、字段和产品呈现，不为 Mixed Form 另造协议或第二份输入状态机。

先查当前反馈和 H 的实际写集/活动。修改共同 text_session/window/native 等文件前核归属，重叠则集中协调；未认领不等于他线停止。只给其它线共同源码入口与接入条件，不覆盖 OHOS 副本或接管 H/W/L。同一 cjpm target 串行构建，前台验收互斥。通用机制不明时按设计导航查只读参考实现及测试，不引入外部 GUI 依赖。

### 126.3 数据与操作必须满足的契约

1. **同一份恢复信息。** 人端可见未提交内容、所属对象/字段、来源及可用处理；公开入口能发现同一信息和动作及其资格/拒绝原因，不靠读源码或猜私有命令。draftId 仅会话内唯一，动作必须携带足以区分会话、窗口/绑定、owner/字段及该草稿的完整身份。归属在产生/接管时固定，不从执行时焦点猜。已有授权边界继续生效，纯 UI 消费不要求连接外部客户端。
2. **显式新编辑。** 用户/模型选定草稿并明确取回后，以草稿原所属 owner/字段的当前版本/资格和新的合法选择范围进行一次正常业务草稿编辑；applied 仍由原 Apply 决定。切到 B 不能把 B 当新目标；原目标不可用或锁定时保留草稿并具名拒绝，点击按钮前的旧选区也须重新确认有效。旧 sourceVersion/range、compositionId/token 仅为来源，不能重放旧事务、把旧 UTF-8 10:10 套在 7 字节新正文上或自动重投取消文字。确需先取回到待处理区时，必须明确是转交持有而非已经写回，且人机共读同一权威持有者。
3. **失败与一次性处理。** consume 会立即从会话移出；先确定持有/提交责任再落地。可以在既有串行归属内预检、提交、消费并证明不变量，也可明确一次转交给受控持有者再提交。无论方案，错版本、锁定、错身份、切换期间拒绝均不能失去可读草稿；正文成功后重试不能再次插入。禁止简单先删后写、失败只打日志，或长期保留两个独立权威副本。人端与公开端调用同一处理逻辑，放弃必须显式指定那份草稿。
4. **正常生命周期可解释。** 查看/按恢复按钮导致的焦点变化、切换 B、绑定释放或正常关闭不能静默遗失尚未处理的输入或误归给新对象。优先复用现有持有/关闭守卫，必要时补明确所有权交接；窗口当前的 retired caret recovery 不能当所有 composition 的持久化保证。选择最小清晰方案，并实际验证受影响边界。不扩为跨进程长期恢复库；若本包不持久化，关闭前须让待处理状态和明确放弃决定对用户可见。

### 126.4 有界正常验收

开工固定独立预期，保留首次反例；先以小型定向测试查身份与失败原子性，相关改动汇合后统一正常消费。复用 r52 已验系统输入工具/原链，不逐补丁重建或重复完整矩阵。

- 在最终正常签名包用真实 Apple 系统拼音和合成系统键码制造一次 marked 中公开写。旧稿成为正常 UI 与公开可发现的同一条恢复信息，owner 新值安全，新输入仍可继续。人端通过真实控件完成一次取回，读回正文/版本/可见反馈，Apply 仍保留原语义。
- 用另一份明确身份草稿覆盖公开端处理及显式放弃，使两条前端均经过共同处理链；无需把两动作与两前端做全排列。以同一有界链检验 stale/wrong identity 拒绝后草稿仍在、正确处理后重试不重复、B 的正文/草稿/锁不变。至少一条取回经过当前版本失配后的重新读取和合法新操作，不能把拒绝记录当丢稿恢复通过。
- 验证实际方案所影响的一次焦点/对象切换与关闭边界。会话两份容量已知，若本包使用两份待处理草稿，核身份不混、显式处理后能继续；没有实测满额故障不宣称修了容量缺陷，不为容量扩全 IME 压力工程。
- 最终看受影响正常窗口，人端与公开读回对应；手写/生成同 owner 选一条最短正控。正常退出与端点退役、输入源/自有临时物收尾齐全。系统候选浮窗、真人键盘、任意迟到回调、全 VO、所有输入法和其它平台不自动扩大为本包门；因本次改动产生的实质风险仍须定向验证。

### 126.5 整包交付与资源

交付实际可用的正常恢复链、公共数据/操作与边界、最小源码修改和适用 SDK；source_fix、sdk_inclusion、consumer_verification 分开。已有发布入口/客户端可复用，skill 不是运行依赖。修复有针对性的 RED/GREEN，运行必要 `cjpm build --skip-script`、声明/禁止行为检查与 `git diff --check`，无变化/证据疑点的 r48–52 旧矩阵按版本复用。冻结完整必要原件后提交反馈 pending_review，只由新指导独立批准；未完成点如实交代，不把内部保全改名成用户恢复。

遵守 [产物容量](../../AGENTS.md#artifact-space-budget) 和 [验证投入](../../AGENTS.md#verification-value)：本线默认新增保留≤10GiB、峰后宿主≥20GiB，高增长前重查/协调；一个复用构建目录、当前候选与最近可用基线，不按轮数克隆 SDK。实际驱动包含有界日志及成功/失败/取消 finally，按准确身份清自有实例/端点、恢复系统输入源，保原始失败与可复算证据，不动用户/他线实例或恢复原件。报告新增/保留/释放/剩余空间。只追加一节交付和主报告、替换 ACTIVE E 当前单段≤600字；不得 stage/commit/push、发布、改 skill 或恢复其他暂停线。整包完成回新指导复核并续派，无逐文件停工。

<a id="normal-composition-recovery-r53"></a>
## 127. r53 正常输入法恢复草稿（2026-11-17）

正常签名 Mixed Form 接通同一份恢复草稿的查看、取回和放弃。应用通过标准 region 按已接受 owner/field 接手 SDK 草稿，维护每窗口最多两份待处理记录。取回由同一业务 writer 追加到原字段当前草稿末尾，具名拒绝保护身份和版本，Apply 保持原语义。 [本轮交付](../../work/prototype-public-observation-20261114/r53-normal-composition-recovery/README.md) · [原件复算](../../work/prototype-public-observation-20261114/r53-normal-composition-recovery/audit.json)

人端正常包以 Apple 简体拼音交错公开写。旧 `hao`、源版本 2、字节 `10:10` 同时由窗口和公开入口读到，新正文末尾从 7 随新输入变为 13。版本不符后重新发现，实际恢复按钮得到 `公A新你好hao`，Apply draft/applied 5/5，手写和生成一致。另一同签名启动中，切到 B 后保全两份同号草稿，错 owner、错字段、锁定、过期拒绝后保留，正确公开取回写 A 的 `闭C关hao`，另一份继续待处理，B 及其他业务字段保持。关闭以同包另一有界正常链验证，先保留可见待处理状态，再明确放弃并从正常业务守卫退出 0，由应用自清端点。 [取回画面](../../work/prototype-public-observation-20261114/r53-normal-composition-recovery/desktop/human-retrieved-window.png) · [关闭画面](../../work/prototype-public-observation-20261114/r53-normal-composition-recovery/desktop/close-guard-window.png) · [退役](../../work/prototype-public-observation-20261114/r53-normal-composition-recovery/setup/retirement.json)

共同及应用侧各 7 个定向用例通过。SDK `966c1600…`、签名 `b73afb7f…`，锁闭包 654 项、681 输出，native 源码同 r51。反馈 `84506ea9…` 失败累计 2，执行端自验交独立复核。人端与公开取回实例在后续驱动检查处中止，正常自清归第三条关闭链。真人物理键盘、候选浮窗、迟到注入和他平台未验。 [身份](../../work/prototype-public-observation-20261114/r53-normal-composition-recovery/source/verified-export-and-build.json) · [容量](../../work/prototype-public-observation-20261114/r53-normal-composition-recovery/disk.json) · [冻结](../../work/prototype-public-observation-20261114/r53-normal-composition-recovery/frozen-files.json) · [主交付](../plans/2026-11-08-prototype-host-delivery.md#44-110-normal-composition-recovery-r53)

<a id="normal-recovery-r53-guidance-reviewed"></a>
## 128. r53 独立复核：正常恢复链认可，公共容量契约返工（2026-11-17）

独立核 370 冻结原件、20 外部文件、12 提交原件/归档、9 源快照，681 SDK 输出、654 锁输入的 7 项增量，正常构建 484/466/2/2 与签名实物；native 输入同 r51。83/85/62 条原协议复算一致，三张正常原图已实看。人端原焦点续中文、过期重读后取回/Apply，公开端 B 选中时两份同号草稿正确区分并只写原 A，第三条关闭保护/显式放弃/正常自清均认可。前两进程由驱动终止，不能挪用第三条退出结果。[复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-recovery-r53/REVIEW.md) · [身份](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-recovery-r53/identity-audit.json) · [复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-recovery-r53/recomputed-originals.json)

共同接口有明确源码反例：receiver 承诺从准入保槽到终态，却只有 canAccept/adopt，无后续拒绝、正常提交/取消的释放协议；工厂也未限定共享有界池只准一个活动会话。两会话串行先后 begin 可同时看见最后一槽，随后两次交接超额；直接在 canAccept 占槽则缺正常归还路径。当前 Mixed 同窗单 owned session/不同窗口分池可避开该组合，未据静态反例断言正常应用丢稿。该公共代码/契约需返工，review `2e380408cb3644f4ac8602b847b0bb7b` 退回 submission `8c1fdaea565b4108bb6274e79b84e2ed`，issue `84506ea9…` 读回 needs_guidance/gen1/失败3；指导以具体新方案经 guide `47b35333e878479c8f2eb4c9b615bf64` 恢复为 unclaimed，失败仍3，执行者按 §129 再认领。[精确反例和指导裁决](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-recovery-r53/CAPACITY_CONTRACT.md) · [复核回执](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-recovery-r53/review-result.json) · [指导接续](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-recovery-r53/guide-result.json)

指导选择显式容量凭据和一次终结，已定位生命周期缺口后续做，不是第4次无依据猜改。已绿的正常 UI/公开动作与原两次失败保留。人端 Apply 后合成 m 无 marked 尚未归因，AX 聚焦/选区不能单独证明系统键盘接收前提；此点在下一正常连续链有界区分，不算新框架缺陷。整体取舍仍是让人和 AI 使用同一份可恢复内容，同时把新增公共机制做成可复用的有界能力；不扩大恢复矩阵，r49 已验 VO 等按原版复用。

<a id="composition-recovery-reservation-next"></a>
## 129. 下一完整包：恢复容量的一次性归属与正常连续使用

### 129.1 目标、基线与分工

**修正 r53 新 receiver 的容量承诺：两个会话共享一个有界恢复池时不会重复占用最后一个槽，正常结束会归还，受扰中断只转交一次；最终正常 Mixed Form 取回/放弃后还能继续输入，并完成退出。** 这是 §126 可复用交付的必要收口，不重新开发人端恢复面板或重复 r48–53 无关矩阵。

原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` / GPT-6.1 Sol/max 实施，自验整包后只回新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local）。指导与执行者均继续获用户授权，按需选用 6.1 Sol、6.1 Terra、6 Luna 原生子代理及数量/档位，子代理回实际父代理；不恢复外部咨询。无需小步骤请示或向旧指导回传。

开工读 AGENTS、ACTIVE E/H、本 §128–129、当前技能及反馈实际状态。指导通过 guide 给出接续依据后，在同 issue `84506ea9e44a4177bcefb10ae2d04cb3` 重新原子认领，累计失败不清零。以 r53 冻结候选 SDK `966c1600…` / 正常 app `b73afb7f…` 为受审增量基线，r51 为此前批准源锁；复用现有 `r53-normal-composition-recovery/Recovery SDK`、`Mixed Form` 工作目录或本线现有单一可复用目录，先保留 r53 源码差异/必要原件再原位迭代，不复制整套 SDK/target。候选通过范围和批准状态分开写。

### 129.2 已作出的机制裁决

先把 [静态反例](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-recovery-r53/CAPACITY_CONTRACT.md) 落成最小仓颉反例，证明原接口究竟在哪条分支不完整。沿 `text_session.cj`、生成 region 工厂与应用恢复持有者的既有责任边界实施**显式容量凭据**，准确 API 命名由执行者决定：有界池串行预留一个可识别名额；成功准入的会话持有它；正常提交/取消、空内容、准入后拒绝及失效/解绑按真实终结路径释放一次；需要保存的中断把该凭据转换成同一池的待处理草稿一次，显式取回/放弃再归还待处理名额。

池应满足 `pending + reserved <= capacity`，凭据只有一个有效归属与一个终结。区别共享同一池的不同 receiver wrapper，不能仅按对象引用去重。未准入的字不能偷偷覆盖原稿，已准入但受扰的字不能在 adopt 时临时拒绝/丢弃；不可用“先删后写”守上限。仅改注释限定、仅给 adopt 增加 bool、由每个应用另猜输入终态都不解决根因。复用既有 claim/取消/结算责任，必要参考相近资源生命周期机制；不引入新输入法、通用配额平台或新的本地状态数据库。

保留现有不安装 receiver 的会话行为、应用原 owner/字段/实例及完整 key、当前 CAS 的一次新编辑、失败可读和显式放弃。系统 native 源未被本次容量反例指向，不预设需修改；确有真实输入阻断则依实证修正确责任。公共 Preview 改动说明签名/适用范围和实际调用方，同源 SDK/正常消费必须接通。改共同源前核 H 等实际写集及当前来源，不把无 claimed 当停止，不整树回灌平台副本。

### 129.3 一次有界验证与正常闭环

1. 用两个可区分会话、同一底层池只剩一槽，先后尝试准入。核实际 `reserved/pending` 与内容/身份，第二次具名拒绝且不抢第一份；第一个正常提交/取消或准入后校验失败归还后，另一个可重新准入。受扰交接只生成一条待处理记录，旧会话/重复终态不重复释放或接管；取回/放弃后可继续。正文/呈现两个入口只覆盖实际不同分支，默认未接收器的已有用例复用。
2. 相关改动汇合后，最终正常签名 Mixed Form 复用 r53 人端/公开共同动作，跑一条完整连续链：系统拼音中公开写 → 正常可见恢复信息 → 显式处理 → 正常重新聚焦原字段并继续一笔系统输入 → 正常业务守卫退出、自清。核原 owner/版本/选区、B 不变，实际看受影响窗口；不再次排列所有拒绝/前端组合。
3. 保留 r53 合成 m 失败原件，先核当时与本次输入源、前台/键盘窗口、AX 控件和事件投递/组字回调。正常重新聚焦允许，不能把 AXFocused 单独当键盘就绪；用能区分系统/工具前提和会话拒绝的最小证据定位，不能仅换字符、反复重投或加固定延迟刷通过。若环境不可用只核一次并报告边界，继续独立容量工作。未定位不得写“框架输入已修复”。
4. 统一跑受影响定向测试、`cjpm build --skip-script`、公共 API/受保护路径与禁止行为检查、`git diff --check`，同一 target 串行、前台互斥。已有 r53 数据/身份拒绝和单独关闭证据按准确版本复用，最终新增/受影响链明确标记。无新风险不重跑 VO、全输入法或其它平台；不能用只读探针替代最终正常链。

### 129.4 交付与结束

一个整包交付包含可区分 RED/GREEN、明确的预留/归还/转交实现、同源 SDK/正常签名身份、实际连续使用和准确未验边界；source_fix、sdk_inclusion、consumer_verification 分开。反馈冻结后提交 pending_review，由新指导审阅；不得拿局部正常链掩盖公共契约未完成。若仍出现未知的重大生命周期风险，带本轮反例/假设与原始结果集中升级，独立工作继续，不再第四次无依据试改。

遵守 [产物容量](../../AGENTS.md#artifact-space-budget) 与 [验证收益](../../AGENTS.md#verification-value)：新增保留默认≤10GiB、峰后≥20GiB，高增长前重查并协调，复用一个输出目录。实际驱动落实成功/失败/取消 finally、自有实例与端点精确清理、输入源复原，保存必要失败及最终原件，报告新增/保留/释放/剩余；不动用户/他线资源。只追加一个结果节和主交付，ACTIVE 只换 E 当前摘要≤600字。无 stage/commit/push、发布或其它暂停线恢复。本包完成后停止继续扩大恢复矩阵，按整体框架缺口与真实消费证据接续。

<a id="composition-recovery-reservation-r54"></a>
## 130. r54 组字恢复容量与正常续写（2026-11-17）

同一有界池只剩一槽时，仓颉 RED 实测第二个会话被错误准入。r54 用一次性容量凭据完成预留，再由会话真实终态归还或转换为待处理草稿。Mixed Form 共享窗口池以 `pending + reserved` 守容量。最终共同 14 项和应用 7 项定向通过，覆盖共享槽、两类入口的终态、原 owner 身份与原默认消费。[交付](../../work/prototype-public-observation-20261114/r54-composition-recovery-reservation/README.md)

同一正常签名包中，公开 CAS 中断 Apple 拼音 `hao`，窗口显示恢复草稿。取回并 Apply 后，确认键盘窗口并在同一原字段收到 `m`，AppKit 进入 marked，随后「妈妈」提交一次。95 条协议复算原 A 和含 B 的 30 个非目标资源，经正常业务守卫退出 0，应用自清。r53 的 `m` 未产生 marked 原件保留，历史原因仍未确定。两版签名保留。Preview SDK `7b836088…`，正常签名 `ad603c51…`，原 issue 第 2 代、累计失败 3，交新指导独立复核。[连续原件复算](../../work/prototype-public-observation-20261114/r54-composition-recovery-reservation/audit.json) · [输入对照](../../work/prototype-public-observation-20261114/r54-composition-recovery-reservation/source/input-observation-comparison.json) · [主交付](../plans/2026-11-08-prototype-host-delivery.md#44-112-composition-recovery-reservation-r54)

<a id="recovery-reservation-r54-guidance-approved"></a>
## 131. r54 独立批准与首版性能接续（2026-11-17）

指导核 158 阶段原件、46 外部文件、12 提交归档/6 源快照、681 SDK 输出/654 锁输入的四项变化、正常 484/466/2/2 编译与签名实物。共享池最后一槽的真实仓颉 RED→GREEN 对应显式预约、一次认领/终结和容量转换，正常非重入接收方的共同14/应用7定向成立。95条原协议复算一致，两张实际图已看；同进程系统拼音中公开写、取回/Apply、重聚焦后 m 实际 marked 与「妈妈」一次提交、非目标保护和正常退出自清均成立。r53旧m原因仍未知，不倒推归因。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/recovery-reservation-r54/REVIEW.md) · [身份](../../work/prototype-host-workspace-20261110/guidance-review-20261117/recovery-reservation-r54/identity-audit.json) · [原件复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/recovery-reservation-r54/recomputed-originals.json)

issue `84506ea9e44a4177bcefb10ae2d04cb3` submission `6f29e2dd902b440282a819e7cfd38712` 经 review `28745f0a7a0149d8986d416657969201` 批准，读回 completed/gen2/失败3。批准串行非重入使用与正常消费，不扩大为任意回调嵌套安全。[库读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/recovery-reservation-r54/feedback-readback.json)

另记录非重入契约/防误用静态线索 `2c9d322d25954cc7a8a0d772481333f4`，needs_evidence、未实修：当前只明确 settlement 不重入 window，reserve/settle 同步修改所属 session 的边界未写清，存在预约引用被覆盖或双份草稿的源码推演；正常 Mixed 无此调用，未运行嵌套反例，不计已证消费失败。下一包有限补契约与防御，关联原三次失败历史不因换条目清零，不扩回调排列。[范围与两条线索](../../work/prototype-host-workspace-20261110/guidance-review-20261117/recovery-reservation-r54/CALLBACK_SCOPE.md) · [登记](../../work/prototype-host-workspace-20261110/guidance-review-20261117/recovery-reservation-r54/callback-created.json)

整体取舍：r48保存接续、r49真实VO、r51样式互读、r52–54系统输入与恢复已形成有限正常链，停止扩大该矩阵。按[首版性能方向](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version)补普通集合前台滚动的真实呈现/资源；§97–98 的 r43 锁屏公开编辑/静置不能覆盖它，228.46ms也不是人侧端到端。旧Home滚动反馈保留：10/11原stage二进制/源路径已不在，对应19篇私有负载未定位，10/01的12份旧夹具不能混作同形验证。本包唯一消费者定为已核同源 r54 Mixed Form 30卡，不动用户Pharos实例，不声称因此关闭Home反馈。

<a id="normal-scroll-presentation-resource-next"></a>
## 132. 下一完整包：普通集合前台滚动、呈现与资源收敛

### 132.1 交付、执行与固定消费者

**在正常 macOS Mixed Form 的现成30卡集合上，让系统滚轮、可见行/viewport、实际显示器呈现和CPU/内存/图形资源有可对应的实测证据；修已归因的阻塞、重复准备或不收敛问题，正常滚动后仍可操作同一业务owner并正常退出。** 不预设当前一定泄漏或必须改代码，不用测试数量替代交付；无生产反例时交准确负载下的能力与未验边界。

原执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` / GPT-6.1 Sol/max 完整实施、自验、集中交付；完成/实质升级只回新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），旧指导不收消息。用户持续授权指导/执行者按实际需要用6.1 Sol、6.1 Terra、6 Luna原生子代理，数量/档位自定，子代理回父代理。无需小步骤请示，不另建用户线程或默认外部咨询。

唯一应用为 `/Users/jiangxuanyang/Desktop/cangjie/work/prototype-public-observation-20261114/r53-normal-composition-recovery/Mixed Form`，当前正常包 `target/release/CJGUIMixedFormRecoveryR54.app`、exe `ad603c512385ac6e1027076698c5e5df067a4866bca2ac746ff41c1350fc15ed`。同目录相邻 `Recovery SDK` 为 `7b836088f3d40275ea07904e413d6ed050ae911cc085ee0756ab0534c0f8a32e`。按 r54 `normal-run/launch.json` 的普通入口，复用 r54 `files/print-presets.session`（898B）和 `files/print-layout.cjgui-ui`（871B）的私有工作副本；原件只读。沿 source-lock 汇合最小完整闭包，工作目录/target原位复用，保留当前候选与最近批准基线及必要失败原件。真实依赖先按 cjgui-app-dev 识别。

先读 AGENTS、ACTIVE E/H、本 §131–132 和直接相关入口。查询相关反馈并核当前线程/写集；没有 claimed 不表示别线停止。只处理本次实际需要的共同机制和 macOS 桥，不接管 H/W/L、小说/PDF/Pharos 应用，不整树同步平台副本。旧Home反馈与旧GiB/16ms/32ms预算不由本包自动关闭或复活。

### 132.2 必要小项：非重入说明与防误用

先查询并原子认领 `2c9d322d25954cc7a8a0d772481333f4`。以 [CALLBACK_SCOPE](../../work/prototype-host-workspace-20261110/guidance-review-20261117/recovery-reservation-r54/CALLBACK_SCOPE.md) 两条同步嵌套序列做最小定向区分；明确 reserve/settle 都不得重入所属 session/window 或编辑 owner。依现有归属补最低成本防误用边界，让非法嵌套具名拒绝或在回调前将对应终态封闭，不覆盖预约、不生成第二份可操作草稿、不重复释放。文案澄清不冒充守卫已实现；不扩成任意恶意回调、异常或跨线程矩阵。若反例揭示受支持调用中的真实失败，沿关联原件/历史集中处理，不能用新issue清零重复失败。

这项与滚动资料/驱动准备可独立推进，相关源码汇合后统一构建/必要定向测试。复用 r54 已验非重入正常输入，不再全跑 IME/VO；新增修正确实影响正常终态时只补该影响证据。

### 132.3 优先复用的滚动与测量路径

共同 collection/index、accepted viewport和业务 owner 已存在，入口为模板 `mixed_form/src/main.cj` 的普通集合、`preset_cards.cj` 的 `PresetCardIndex`，以及 r33进度/r43固定业务工作集。macOS 沿 `scrollWheel:`、`routeScrollAtPoint` 与现有布局/提交责任，查 `native/cjgui_internal_renderer.m` 的 FrameCadence 和 `addPresentedHandler`。复用 `CJGUI_FRAME_CADENCE_TRACE_PATH`、已有私有资源管道及所需 renderer 计数，不能用旧 `SIGUSR1` 触发堆转储来采样。

局部目标/纹理复用已在 `CjguiEffectLocalPaintNodes`、`CjguiPrepareEffectTargets`、GPU-ready/位置/失效判据及 `CJGUI_EFFECT_LOCAL_TRACE` 中，不另写一套缓存。普通集合若没有命中旧Home alpha-mask路径，就如实写本负载未覆盖，不能拿这里的结果宣称旧纹理优化收益。参考[现有呈现采样说明](../plans/2026-10-24-sol-runtime-convergence.md)、[历史滚动原件](../../artifacts/scroll-memory-20261011/summary.json)，只复用方法/原范围，不启动旧80动作工程。

若已有诊断缺少建立因果对应的关键字段，只补同一通道的最小滚动/场景/帧关联，默认关闭、限时限量，不新增常驻采集器、数据平台或报告框架。优先完成真实前台链，再判断是否需要新增诊断；无可改变结论的缺口不继续造日志。

### 132.4 固定预期并一次完成有界正常消费

1. **固定可复算负载。** 记录实际硬件/显示器刷新率与scale、窗口尺寸、SDK/签名、30对象内容与顺序、可见集合/viewport。开工固定滚轮方向/步幅/节奏和检查点，先一次预热；正式段用相同往返序列，最多三段等量活动加同状态静置，用于区分首次准备、热态复用和重复增长。每段应让同一批行离开并回到视口，不通过缩短内容、改只读静态图或减少对象换通过。首个失败保原件，后续重复须有新依据。
2. **真实前台与共同事实。** 私有窗口真实接收系统滚轮，记录输入/目标viewport、accepted偏移/scene、相应frame与实际presentedTime，核屏上可见行及顺序与公开索引/owner相符。结束后选择一个实际可见对象，做一次最短正常业务操作和公开读回，非目标草稿/锁保持。语义工具按既有授权使用，系统合成事件与真人触控板分开，不把直接改offset当滚轮验收。
3. **量的含义不能互换。** 同一时间域内关联输入到首个对应实际呈现；输入合并、一帧承接多输入、无presented回调或无法关联样本单列，不删慢样本。accepted/submitted、GPU completion、实际显示和工具读回各有含义，不能再把双读结算或completion叫显示延迟。量取该负载端到端分布、长停顿、CPU，以及实际可观测的文字准备/solve、目标分配/在途持有、RSS或图形驻留与静置回落；指出观测类别与诊断开销，不把RSS峰值本身叫泄漏，不预设百分比收益。
4. **据归因修一个主问题。** 出现真实阻塞、重复准备或不收敛时先查共同/平台责任和已有实现，原子认领后做最小修正；必要按机制查本地参考，不引入外框架依赖。同一窗口、数据、事件序列和口径比较前后，核正确失效与可见内容，保完整慢样本。没有生产反例则交实测能力，不能仅为出现diff而优化。明显耗时失衡时收束到能区分主因的实验，不延长旧帧逐条解释。
5. **正常结束。** 实看首尾及受影响画面，正常退出并核应用自清端点，归还自有桌面/输入源状态。锁屏/系统工具不可用仅核一次，保环境限制并做独立源码工作，不能把纯公开读回或诊断计数称前台/显示通过。

### 132.5 整包交付与边界

报告先说明普通用户滚动是否连续、实际呈现和资源证据覆盖什么、修了哪一已归因主问题；附负载、同源身份、原始序列与可复算关系、失败/缺失样本、正常退出。若有修改，按影响做 RED/GREEN、必要 `cjpm build --skip-script`、公共声明/受保护路径/禁止行为检查和 `git diff --check`；同 target 串行、桌面互斥。最终源码/SDK/消费者分别记，反馈 pending_review 由新指导批准。其它平台、GiB、真人触控板、长时间泄漏判定、旧Home同形症状及全框架性能不自动过门。

遵守 [容量](../../AGENTS.md#artifact-space-budget) 与 [验证收益](../../AGENTS.md#verification-value)：新增保留默认≤10GiB，峰后宿主≥20GiB，写盘前重查/协调；单一复用构建目录，当前候选与最近可用基线，日志默认单文件≤64MiB/当轮≤512MiB。驱动成功/失败/取消都有精确自有实例/端点的finally收尾，保失败原件，不删除用户/他线资源，报告新增/保留/释放/剩余。只追加一节结果与主交付、替换ACTIVE E≤600字。不得stage/commit/push、发布、改skill或恢复其它暂停线；整包回新指导后直接审阅接续。

<a id="normal-scroll-presentation-resource-r55"></a>
## 133. r55 普通集合滚动、呈现与资源（2026-11-17）

r54 正常签名 Mixed Form 30 卡用系统 HID 三段往返 0→847→0，66 笔位移均接受，63 笔绑定实际呈现时间，接收到呈现 p50 32.71 ms、p95 37.81 ms、最大 44.57 ms。每段静置后首笔 GPU 完成但呈现时间为 0。一次孤立滚轮后实际窗口已移位，物理呈现时间仍未知。活动 CPU 22.6%–25.4% 单核，RSS 峰值 163.7 MiB，三段静置回到约 144 MiB，命令缓冲在途峰值 1、结束为 0。此负载未建立需修的渲染主因。选可见 A 后 Apply，B 和其它非目标保持，正常退出自清。 [交付与证据](../../work/prototype-public-observation-20261114/r55-normal-scroll-presentation-resource/README.md)

回调边界两条真实仓颉 RED 转 GREEN，共同 15+1、包外共池 1 项通过。原位 Preview SDK `eb820bb9…`，签名 `0f0fc6e6…`，最终默认配置 30 卡短链及正常退出通过。性能统计属于 r54 原签名。回调 issue `2c9d322d…` 第 1 代待复核，关联的原容量记录仍 completed/失败3。 [构建](../../work/prototype-public-observation-20261114/r55-normal-scroll-presentation-resource/source/verified.json) · [主交付](../plans/2026-11-08-prototype-host-delivery.md#44-114-normal-scroll-presentation-resource-r55)

<a id="normal-scroll-r55-guidance-approved"></a>
## 134. r55 独立批准与真实模型创作接续（2026-11-17）

指导核261阶段/36外部原件、9提交归档/2源快照、681 SDK输出/654锁输入，单一生产输入 `text_session.cj` 增量、484/466/2/2正常构建、核心468归档及应用494实物/归档均对应，两版签名通过。两条回调重入真实RED→GREEN，明确非重入契约及有限守卫，正常共池保持。issue `2c9d322d25954cc7a8a0d772481333f4` submission `1d6d1a79e29943beaeb313ecf2026ba7` 经 review `fba3c924e699410096cd930e5dcc985e` 批准，读回completed/gen1/失败0；原容量 `84506ea9…` 仍completed/gen2/失败3。presentation入口守卫已审但该重入分支未独立实测，不扩成任意嵌套/跨线程安全。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-scroll-r55/REVIEW.md) · [身份](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-scroll-r55/identity-audit.json) · [反馈读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-scroll-r55/feedback-readback.json)

201/47条协议复算证明基线与候选各自正常滚动、选A/Apply、30非目标保护和退出自清。r54签名 `ad603c51…` 的66正式滚轮各接受/solve/提交；63个非零drawable时间的AppKit命中至呈现p50/p95/max为32.714/37.814/44.569ms，三个静置首笔时间为0，未塞入下一帧补值。孤立单笔图证只说明该次后来实际更新，不证明正式三笔显示及精确时刻。诊断/40ms公开轮询下活动CPU22.6%–25.4%，RSS/footprint采样峰163.7/200.9MiB，三段静置尾约144/78MiB；仅是有限资源回落，不是120Hz达标、长期无泄漏或Home修复。[性能口径与原件](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-scroll-r55/PERFORMANCE_REVIEW.md)

整体取舍：本轮未建立渲染主因，不为零值追加无终点诊断。SDK `eb820bb9…` / 最终签名 `0f0fc6e6…` 默认短链成立，正式性能不从r54转移。结束恢复/输入矩阵，补[生成式验收第8项](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#运行时生成式界面验收)在当前正常消费者上的缺口：r36–37证明真实模型修改业务，r44–45证明结构/绑定路径；下一包把真实模型创作结构、活草稿、人端续写和文档接续连起来。发现框架缺陷照常修，交付按新增实际能力判定。

<a id="real-model-generated-layout-next"></a>
## 135. 下一完整包：真实模型改版界面与人机共同接续

### 135.1 目标、基线与责任

**让一个无本任务历史的真实模型，只凭授权公开入口和随附普通说明，在正常 Mixed Form 的未应用草稿仍存在时完成一次实际布局改版；随后电脑操作工具在新生成控件中继续编辑、Apply，模型读回同一业务事实，保存并重开后继续可用。** 界面结构由模型根据公开能力创作，结构进入原布局/自绘路径；草稿、校验、动作和应用值仍由原业务模块负责。不是新建应用或以源码热重编实现结构改版。

原主执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max 实现、自验整包；集中报告与实质升级只给新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local）。指导与执行者均按用户授权，自行选用 `gpt-6.1-sol`、`gpt-6.1-terra`、`gpt-6-luna` 原生子代理、数量及档位，子代理回实际父代理。无外部咨询或旧指导回传，也无需逐步批准。

执行读 AGENTS、ACTIVE E及相关并行线、本§134–135、当前应用开发技能，识别实际依赖并查询相关反馈。唯一消费基线为已批准r55 SDK `eb820bb9105a2355ed0801759272c33191d15dd65c79fbc28b20f7de81749bb9`、正常签名 `0f0fc6e6…`。继续复用 `r53-normal-composition-recovery/Recovery SDK` 与 `Mixed Form` 的现有输出、私有数据和可辨识bundle；核真实路径和哈希，保存候选与最近可用交付，不复制SDK/target。

### 135.2 复用机制与模型消费边界

复用§73–77/r36–37的公开首用方式，`shared_operation_core/cjgui_generated_edit.py` 的候选编辑/提交和当前公开client/catalog，§100–104/r44–45的同绑定结构替换及owner路由，r48–51已有工作会话、UI文档与样式互读能力。先从设计意图导航定位现成入口与实际调用方；原有组件、属性、绑定和动作定义直接供模型发现，不增加AI专用业务镜像、私有字段表或新解释器。已公开但未接通的能力补正确接线，公共机制缺陷修共同归属；普通调用错误自行纠正，来源、影响和失败累计不混写。

实际消费子代理以 `fork_turns=none` 启动，模型型号/档位由执行者选。只给当前私有公开descriptor、同版公开客户端/编辑器入口、原随附用户说明、自然语言改版目标、证据输出位置和操作授权。不要给owner/节点答案、预写DSL/候选、应用源码、先前审计脚本或修复提示；不得靠读取应用私有存储完成业务操作。宿主仍会注入规则/技能目录/通用记忆，准确称无本任务历史，不称零先验或安全隔离。普通工具可调用公开客户端，不把安装或加载技能作为运行时消费条件。

改版意图采用正常打印预设用途：把当前卡片的任务名称、份数及双面选项整理成易读的编辑分组，让应用/还原和当前限制原因位置清楚，同时保留手写区域及对象集合。由模型据公开组件与约束决定实际层次、分组和排列，至少包含一次真实结构调整；仅改标题/颜色或选择硬编码页面不算完成。原数据与锁定原因不得被设计文案覆盖。若已公开能力无法表达，保留实际阻碍并由主执行者归因，不能暗中给答案再报独立成功。

### 135.3 一次正常连续闭环

1. **准备可复判的活状态。** 使用现有私有工作会话/UI文档，正常选中可编辑A，以真实窗口操作保留一份未Apply草稿和当前编辑焦点；B继续有不同草稿并锁定。主执行者独立记录原业务值、草稿/版本、所选owner与字段，记录正常窗口，不把这些预期答案交给模型。复用30卡和既有完整身份，不新造大负载。
2. **模型发现并创作。** 模型自公开概览、组件/绑定目录、当前接受结构和状态判明可用能力及未应用内容，提交布局候选并读回实际接受结构/状态。保存原提示、完整工具调用与拒绝、候选原文、实际模型回复、追加帮助及采用的公共入口。记录实际时间、描述规模和必要往返；一次有意义的改版即可，不做模型评分或规定调用轮数。结构改版不得暗中Apply业务、重建业务owner或丢失草稿/选择；接受版本、当前身份与显示反馈分别核实。
3. **人在生成控件续写，模型读回。** 主执行者以AX语义操作及正常输入在改版后的原字段续写一笔，并通过该生成区域的真实Apply控件应用。独立核实际输入、窗口反馈、原owner草稿/应用版本，B和其它非目标保持。再让原消费模型仅凭公开入口报告变化与可用动作，不能把预期新值塞入提示。模型读取与主执行者输入原件/业务独立核算一致；电脑工具驱动如实标记，不冒称真人键盘测试。
4. **文档与生命周期接续。** 通过现有正常保存入口把新UI文档及必要工作会话存到本轮私有路径，正常关闭、自清，再用正常入口重新打开这两份文件。公开重新发现及真实窗口应呈现已保存改版、正确A值与B锁，原业务仍可操作；随后正常关闭。只做这条正常链，不重跑r48–51已验的所有格式/迁移/错误组合。结构修改期间无需重启/重编，重启仅用于明确的文件接续验证。

沿用已有候选拒绝/过期身份/换绑测试，不为覆盖表人为再排全套。过程中自然出现拒绝或失败须保留，确认是环境、应用使用遗漏、公开指引缺口还是框架缺陷；真实代码问题查询后原子认领，用可区分反例修正确责任、最终同源正常消费接通。改变输入信息或修复后需重验实际创作时，精确标明该模型获得的帮助，必要只重开一个干净消费上下文，不重复已绿无关链。连续失败按AGENTS累计；只停依赖问题，不清零、不猜第四次。

### 135.4 验收、空间与报告

交付应回答“真实模型能否用公共能力创作可用界面、人是否能在原数据上接着工作、保存后能否继续”，列能力范围和实际绕路。源码/SDK接入/脚本消费/真实模型/窗口实测各自标记；仅source存在、公共接受或模型口头声称不当完成。实看受影响的改版和重开画面，有限截图用于核对内容与布局，普通操作优先语义树。锁屏或工具限制核一次后保未验，独立源码工作继续，不用stdout替代窗口事实。

若有生产修改，汇合后按影响做定向RED/GREEN、`cjpm build --skip-script`、公共API/受保护路径/禁止行为检查及`git diff --check`，同target串行、桌面互斥；无源码变化不为轮次重建SDK。实际模型只写其候选/证据或调用授权公开入口，不与主执行者争生产写集。r55的有限性能、旧Home、VO、IME和其它平台按原身份保留，无新证据不扩验证；本包不修改技能维护源或启动其它暂停线。

遵守[容量](../../AGENTS.md#artifact-space-budget)与[验证收益](../../AGENTS.md#verification-value)：新增保留默认≤10GiB，峰后宿主≥20GiB，写盘前重查并协调；复用输出，日志默认单文件≤64MiB/本轮≤512MiB。实际驱动具备成功/失败/取消finally，按准确身份清理自有进程/端点，保原始失败和最终证据，不动用户/他线实例、数据或构建。报告新增/保留/释放/剩余和留存理由。反馈只提交pending_review由新指导独立批准；唯一任务追加一节结果、主交付追加一节，ACTIVE仅替换E当前≤600字。无stage/commit/push或发布。整包完成集中回新指导，指导直接审阅接续，不多要同义确认。

<a id="real-model-generated-layout-r56"></a>
## 136. r56 真实模型改版与混合表单接续（2026-11-17）

GPT-6.1 Sol/high 在无本任务历史的上下文，仅凭私有公开连接、同版客户端/编辑器与随包指南，发现并创作 A 的布局。两次提交用时距调度约 318／395 秒，2,205／2,583 B。第一次缺 `presentation` 被拒，模型循随包指南补齐，票号 3 由实际 r55 签名包接受为 v2，结构完整读回。生成区任务名称在左，份数和双面并排在右，应用/还原靠标题，原因沿用真实业务绑定。默认生成区与集合入口可完成发现，显式实例目录、泛化选区调用与未实例化 owner 各有原具名失败。[原件、身份与复算](../../work/prototype-public-observation-20261114/r56-real-model-generated-layout/README.md)

实际 AX/系统输入先在手写字段留下未应用稿，改版后原焦点和 UTF-16 13:13 保持。滚动露出生成控件后续写一笔并从该区「应用」，A 草稿及应用均到 v3，同一模型独立从公开接口读回 A 新文本、份数 4、双面关闭和动作状态，B 草稿与锁、其余非目标数据保持。窗口分别保存工作会话 996 B、UI 文档 4,304 B。同签名应用重开恢复相同结构及数据，生成「应用」仍可执行，两次正式进程正常退出自清。保留同名保存入口绕路、干净重开与深滚动脏稿守卫失败原件。守卫观察 `acf6c959…`，布局重复份数、留白及视觉边界观察 `46d75054…`，均待归因。键盘由电脑工具驱动，物理键盘、IME、VO 和其他平台沿用各自既有范围。[模型读回](../../work/prototype-public-observation-20261114/r56-real-model-generated-layout/consumer/post-window-readback.md) · [窗口复算](../../work/prototype-public-observation-20261114/r56-real-model-generated-layout/audit.json) · [重开画面](../../work/prototype-public-observation-20261114/r56-real-model-generated-layout/reopened/reopened-layout.png)

共同编辑器的必填项预检及随包说明已修，issue `850a93cf68a14aedb8706170ae330e4f` 交独立复核。定向 RED 转绿，172 项通过，同一正常构建 `cjpm build --skip-script -i -V` 及严格验签通过。送验 SDK `21565e90…` 的源锁仅变更编辑器与指南，在同签名和已存真实模型布局上，旧缺项预检 0、新错误 3、有效预检 0，文件、业务和票号一致。真实模型创作身份为原 SDK `eb820bb9…`。复用原输出，回收约 52.3 MiB 本轮私有暂存。本包交新指导 `01a1e807-5800-7b31-8021-b6c466972b7d` 独立接续。[SDK差异](../../work/prototype-public-observation-20261114/r56-real-model-generated-layout/setup/client-sdk-delta.json) · [反馈读回](../../work/prototype-public-observation-20261114/r56-real-model-generated-layout/feedback/final-readback.json) · [冻结](../../work/prototype-public-observation-20261114/r56-real-model-generated-layout/frozen-files.json)

<a id="real-model-layout-r56-guidance-approved"></a>
## 137. r56 独立批准与可逆改版接续（2026-11-17）

指导核545阶段/32外部原件、18提交归档/3源码快照、681输出/654锁输入及编辑器/指南两项变化、484/466/2/2正常构建和签名。47/62/8/32条协议复算一致，另从原始结构文本核模型候选、接受结构与保存文件的同一内容；两张实际图已看。认可真实模型自行修正缺项后创作、人端生成字段续写/应用、模型读回、保存及干净重开退出。实际创作仍属r55 SDK `eb820bb9…`，修后SDK `21565e90…` 另有同签名只读预检。`850a93cf68a14aedb8706170ae330e4f` submission `fa6a921dd95b4d1a95f63872b0c2feb1` 经 review `0dbd702a44284faca23afdde7ec8a4f5` 批准completed/gen1/失败0。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/real-model-layout-r56/REVIEW.md) · [身份与复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/real-model-layout-r56/identity-audit.json) · [库读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/real-model-layout-r56/feedback-readback.json)

新问题已分责。`acf6c9598fbe4abba2786cf9063e0c82` 的两次深滚动脏稿关闭确实被阻断，守卫整体在视口外；同源模板把工作会话守卫挂入滚动内容，已有UI文档守卫在视口外。283点回移强吻合正常焦点显露，但精确原生分支未实证，不能当底层AX缺陷。指导event `083f3248…` 明确复用原视口外编排。`46d750541a7b42e6b7773919b9df7ae3` 的重复标签和未引用现有主题角色属作者候选，可用公开声明改进；空投影默认高度保留，未判全局样式缺陷，event `99590aaa…`。两项仍unclaimed/gen0/失败0，原失败/强制清理原件保留。[归属与同源证据](../../work/prototype-host-workspace-20261110/guidance-review-20261117/real-model-layout-r56/GUARD_LAYOUT_REVIEW.md)

整体取舍：r56已证明实际模型能创作、人与模型能共享业务接续；原型迭代还应可撤销/重做，脏稿决策也须在深滚动下可用。下一包把必要模板修复与现有历史能力的正常混合消费合为一条链，作者层仅修清楚的控件识别问题。复用已验保存/输入/性能，不转为自动审美、条件隐藏、模态平台或渲染诊断工程。

<a id="reversible-layout-safe-close-next"></a>
## 138. 下一完整包：可逆界面改版与深滚动安全离开

### 138.1 目标与已批准基础

**在同一正常 Mixed Form 的活草稿上完成一次可见布局修订，窗口撤销、公开重做后仍能从原业务字段续写；深滚动关闭时可以看见并操作工作会话守卫，取消保留草稿、最终明确保存后正常退出。** 新增的是人和AI共同使用已有界面历史的正常消费，以及可复用模板在这种原型工作流中的可靠收尾。界面历史仍只改界面，业务草稿和应用值保持原owner权威。

执行仍为 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max，实现、自验、整包交新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local）。指导及执行者均按用户持续授权选择6.1 Sol、6.1 Terra、6 Luna原生子代理及数量/档位；子代理回实际父代理，不恢复旧指导或外部咨询。读当前AGENTS、ACTIVE E/相关并行线、本§137–138和应用技能，核实际依赖、反馈和写集后继续，不逐步请示。

基线为r56批准SDK `21565e905970ab24d0425e8bf0b42d3ba7c60f3a6d9365cd9098d113494699c8`、原签名 `0f0fc6e6…`、已保存的r56两份私有文档。仍复用 `r53-normal-composition-recovery/Recovery SDK` 与 `Mixed Form` 的单一构建输出。仅给下一轮数据建立必要的小私有副本，保留已冻结r56文件、原候选和失败原件；正常消费者的两处公开结构opt-in不能被模板同步覆盖。

### 138.2 必要修复与现有能力复用

修复前原子认领 `acf6c9598fbe4abba2786cf9063e0c82`，原件已有失败，先依据[独立归属](../../work/prototype-host-workspace-20261110/guidance-review-20261117/real-model-layout-r56/GUARD_LAYOUT_REVIEW.md)核确切路径，不重新排列全部前台尝试。首选在 `templates/macos_application/mixed_form/src/main.cj` 复用已验UI文档守卫的视口外挂载，把工作会话守卫从 `preset-root/preset-scroll` 内移出；保存、放弃、取消、脏态快照及关闭裁决继续复用原业务操作。候选实际显示前后应能解释几何和状态，取消后仍能正常回原编辑字段。保留两类守卫的既有顺序，不借机合并状态机。模板与包外接入形成同源最终SDK/正常签名，定向检查按实际风险选，不写仅镜像挂载行的测试。

不把反复requestOffset(0)、固定延迟、抢焦点或驱动直接调用私有关闭处理当修复；当前没有证据要求改正常焦点显露、AX、renderer或新建模态系统。若视口外同版正常链仍有具体失败，再据新证据定位受影响共同归属，保留累计，不无依据扩大写集。普通接入修复由主执行者完成。

可逆改版复用现有主文档 `HistoryPolicy`、`composable_ui_ui_document_workspace.cj` 的窗口历史动作以及公共 `GENERATED_EDITING.md` 的history baseline/CAS、digest、surface/epoch与票据完成规则，不另建历史栈、DSL或编辑代理。沿设计意图导航核共同入口与当前调用方，不整树同步其它平台。

作者修订部分按 `46d750541a7b42e6b7773919b9df7ae3` 有限认领：去掉重复份数标签，让输入/动作采用公开目录中现成的同主题角色，完整保留原字段绑定、错误和限制投影。由真实消费模型查询当前目录并形成这一小候选，可复用r56消费代理；若需新代理，记录实际上下文，不再当独立首用考试。给自然语言可读性问题和公共入口，不给完成候选或私有字段答案。没有要隐藏空投影、改默认样式、删提示或扩视觉规则库的授权；现行空投影布局如实保留为边界。

### 138.3 同进程一条完整链

1. 用正常入口打开私有复制的r56文档，确认A、B及其它非目标。在实际生成字段留一笔未Apply草稿，保留原已应用值、身份、选区与内容原件。模型从同版公开能力修订同key/同owner布局并提交，按票据核实际接受；不重建业务对象、不自动Apply。
2. 经窗口现有UI历史入口撤销，公开读回确认原结构与同一业务草稿。随后公共客户端读取最新history baseline，以正确CAS重做，等待对应票据和实际场景接受，核改版恢复、草稿/应用值和非目标保持；不能用再次提交备份文档冒充redo。无需穷举历史上限、跨端点旧票据和所有失败组合；已有测试按版本复用，遇自然失败保原件。
3. 实看改版后的输入/动作边界和标签，再从生成字段正常续写，核输入回执、owner/版本与画面对应。通过现有正常入口只保存UI文档，确认业务草稿仍未Apply、工作会话仍有未保存修改；这一步让随后关闭明确检验工作会话守卫，不用先保存业务或干净退出代替。
4. 保持生成字段的深滚动位置发正常系统关闭。核同一接受场景的视口、守卫几何、AX语义与实际窗口；守卫完整可见且操作可达。点取消后窗口继续存在，原草稿/应用值/B锁保持，可从原字段再输入一笔。再正常关闭，通过可见原保存动作明确保存本轮私有工作会话并退出，核落盘当前草稿与原已应用值、正常exit0及应用自清descriptor/socket。保留取消和保存各自回执；不通过强制清理把失败变成功。

正常重新聚焦允许，记录真实过程，不预设取消后必须自动恢复一个尚无契约的焦点。模型创作、公共历史调用、电脑工具输入与真人测试分别标记；无需为了这一包重做真人键盘、IME或VO。若环境锁屏或工具不可用，核一次保留边界，独立源码工作继续。具体关闭次序/命名以现有应用公开语义为准，不硬编码过期节点和owner映射。

### 138.4 验证与整包交付

源码变化汇合后做必要定向RED/GREEN、`cjpm build --skip-script`、公共声明/受保护路径/禁止行为检查和`git diff --check`；同target串行，桌面互斥。主执行者负责正常签名和驱动，消费模型只操作授权公共界面与自有候选/证据，不与主执行者争源码。复用r56明确失败与未改正常链，不重跑172项和全部平台只为增加通过数；受影响测试范围按真实改动确定。出现未知重大生命周期或重复低收益失败时集中交本指导，其他独立工作继续。

交付先说明模板解决的实际阻断，以及撤销/重做是否仅改变界面并保住业务；附原候选/改版、实际票据/状态/窗口、最终同源身份、正确取消及保存退出。source_fix、sdk_inclusion、consumer_verification分开，作者布局修订不能记成全局默认已修，空投影/其它平台/旧Home/r54呈现缺值等保留。统一反馈提交pending_review，由新指导独立批准，失败历史不因换问题或模型清零。

遵守[产物容量](../../AGENTS.md#artifact-space-budget)与[验证收益](../../AGENTS.md#verification-value)：新增保留默认≤10GiB，峰后宿主≥20GiB，高增长前重查/协调；复用构建目录与当前候选/最近可用交付，日志单文件默认≤64MiB、本轮≤512MiB。实际驱动成功/失败/取消finally精确清理自有进程/端点与输入状态，保必要原始失败，不动用户/他线资源。报告新增/保留/释放/剩余。唯一任务追加一节结果，主交付追加一节，ACTIVE仅换E摘要≤600字；无stage/commit/push、发布、技能维护修改或其它暂停线恢复。整包只回新指导，不再回传旧线程，不另要一轮同义收口确认。

<a id="reversible-layout-safe-close-r57"></a>
## 139. r57 可逆界面改版与深滚动安全离开（2026-11-17）

同窗工作会话守卫复用已有视口外位置，保留原保存、放弃、取消和裁决顺序。原 r56 深滚动几何在本轮定向探针为 RED。最终正常签名的两次系统关闭请求均保持偏移 452 点，守卫占 y=0–137，编辑视口从 y=137 开始。同代几何和 AX 均证三个动作可达。取消后草稿与已应用值保持，同一生成字段可续写。随后从可见保存动作明确落盘并正常 exit 0、自清。A 草稿 v6、已应用值 v3，B 原草稿及锁保持。关闭前已只保存 4,341 B 的 UI 文档，私有工作会话到最终决定才写为 1,008 B。[正常窗口](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/live/work-session-guard.png) · [几何及落盘复算](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/audit.json)

同一 GPT-6.1 Sol/high 消费模型沿 r56 上下文发现同主题角色，去掉重复份数标签，保留定义、绑定及错误/限制投影。实看生成字段有清楚边界，空投影留白保留。正式模型接受 v2，AX 窗口撤销票号 3 恢复 v1 的内容，公共客户端读 v3 新 CAS，重做票号 4 实际接受并恢复 v2 内容。156 条主驱动公开请求独立复算，原草稿、已应用值及 30 个非目标保持。首程验收驱动误判 epoch 恒定，第二程的窗口撤销已成功，重做遇后续刷新具名拒绝。两程强制清理原件保留，正式链按完成的刷新与当前 CAS 成功，三个端点的模型提交文本逐字节一致。[实际修订](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/consumer/README.md) · [重做回执](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/live/redo-receipt.json) · [完整失败与范围](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/README.md)

正常签名 `f21a26b5…`、同源 SDK `4153459c…` 验证通过。SDK 654 锁输入/681 输出仅模板和锁记录变化，普通编译闭包 484/466/2/2 中只有包外 `src/main.cj` 输入改变，两处公开结构 opt-in 保留。守卫 `acf6c959…`、有限作者修订 `46d75054…` 交新指导独立复核。放弃仅核可操作性，物理键盘、IME、VO、其他主题和平台本轮未验。保留约 41 MiB 签名候选和 14 MiB 证据，回收本轮暂存约 52 MiB。r56 冻结文件和签名可复判。[SDK 与构建](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/source/verified.json) · [库读回](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/feedback/final-readback.json) · [冻结](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/frozen-files.json)

<a id="reversible-layout-r57-guidance-approved"></a>
## 140. r57 独立批准与现有规则领域接续（2026-11-17）

指导核 453 阶段/40 外部原件、两份提交各 20 归档及 3/1 源快照、681/654 SDK、484/466/2/2 正常构建与严格签名；生产增量仅模板及包外 main 接入。原生 Terra/high 只读检查守卫编排，本指导独立复算 156 条正式协议、原始结构与两份落盘文件，并实看两张原图。工作会话守卫 `acf6c959…` submission `bb81d5e8…` 经 review `93ce132a…`，作者修订 `46d75054…` submission `eea04805…` 经 review `e1176e45…`，均批准 completed/gen1/失败0。[复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/reversible-layout-r57/REVIEW.md) · [身份](../../work/prototype-host-workspace-20261110/guidance-review-20261117/reversible-layout-r57/identity-audit.json) · [反馈读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/reversible-layout-r57/feedback-readback.json)

模型候选→窗口撤销→公开当前 CAS 重做保住原业务；正式重做只有一次提交。深滚动 452 点时守卫固定在编辑视口上方可见，实际取消保稿续写，最终明确保存 A 草稿 v6/原已应用 v3，B 锁及 30 个非目标保持，正常退出自清。放弃仅验可操作性，双脏守卫顺序只查源码保持。两次驱动失败原件保留：epoch 恒定断言错误、一次 scene_transaction_busy 拒绝；不再把它们计为反复框架实修。主题修改是有限作者修订，空投影默认留白仍在；同模型继续并非新上下文首用，旧性能和平台范围不扩。

整体取舍：按 `technical-judgment` 核既有资产后，DS46/50 已有第二规则领域生成消费，任务板已有 notes 单点派生，r24/r25 笔记已有定向改版和业务接续，不将它们重开为“缺失能力”。本轮正常打印原型的生成、可逆改版、共同草稿和收尾已有证据；下一包转到现成 Rules 的业务规则一致性。r57 SDK 中静态发现保留天数空草稿在生成资格与 owner 最终校验间可能分歧，issue `8107073dfb3e47cab93b8d01e87d3393` 仅登记 needs_evidence/未认领/失败0，先用同版正常入口证实。能力收益是手写、生成与公开操作消费同一 owner 判据，责任先在领域/生成接线，不预定内核缺陷。[取舍及静态原证](../../work/prototype-host-workspace-20261110/guidance-review-20261117/reversible-layout-r57/RULES_NEXT_EVIDENCE.md)

<a id="rules-owner-validation-next"></a>
## 141. 下一完整包：现有规则集的共同校验与正常接续

### 141.1 目标、责任与实际基线

**让现有规则集编辑器的手写输入、生成控件和公开操作对同一草稿及其业务限制给出一致事实；无效中间态可保留、最终 Apply 安全拒绝，修正后正常应用与保存。** 这是共同业务判据在另一个既有领域的实际接通，不新建应用或增加字段，不重新证明打印表单的所有输入、主题和历史组合。

主执行仍为 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max，负责实现、自验和完整交付。集中报告及实质升级只发新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local）；旧指导 `01a1b890…` 不再接收。指导与执行者按用户持续授权自选 `gpt-6.1-sol`、`gpt-6.1-terra`、`gpt-6-luna` 子代理、数量及档位，子代理回实际父代理，不另开用户线程、外部咨询或逐步审批。

开工读当前 AGENTS、ACTIVE E/相关并行写集、本 §140–141，应用部分加载 `cjgui-app-dev` 并识别实际依赖；按最新 `technical-judgment` 核已有机制与此建议，实质反证出现时重新判断。查询统一反馈，实修前原子认领 `8107073dfb3e47cab93b8d01e87d3393`。这是新静态线索，不继承容量问题失败3，也不能将本包失败清给别的问题。

唯一初始 SDK 为已批准 r57 `4153459c03d6b484f066645ba8a05e4937056baf0c2b2a9b8644d07192558adf`，物理路径仍复用 `work/prototype-public-observation-20261114/r53-normal-composition-recovery/Recovery SDK`。已有 `consumers/rule_set_window_app` 的三个相对依赖在本包，正常 `run.sh --open <私有规则文件>` 使用公共 macOS launcher；先核构建 provenance，不把 r57 Mixed Form 签名当 Rules 验证。使用 [DS50 固定小夹具](../../runtime/cjgui/artifacts/ds50-ui-document-workspace-20261024/evidence/rules-20261024/rules-data.cjgui-rules)的私有副本，保留原件。Rules 复用一个消费者构建目录，现有可用目录优先，不再复制 SDK/target 或建第二个解释器。

### 141.2 先核真实差异，再收回同一判据

从设计意图导航核已接通的 `examples/rule_set_application/src/rule_set_editing.cj`、`examples/rule_set_window_app/src/rule_set_generated.cj` 与 `main.cj`，复用 `CjguiSharedFormBinding`、已有快照/availability、正常业务 CAS、生成整数控件和公开客户端。DS46/50 的第二领域生成、任务板新增 notes 及 r24/r25 笔记证据保留原范围；共享机制不按这个消费者另造。指导冻结的三份源与 r57 SDK 当场逐字节一致，见[身份](../../work/prototype-host-workspace-20261110/guidance-review-20261117/reversible-layout-r57/rules-baseline-identity.json)。

候选反例是 `retentionCount`：当前字段描述符未 required，编辑函数允许空草稿，生成侧另算校验时跳过空值，owner 最终却按 `retention_count_required` 拒绝；当前 snapshot.canApply 仅核基线版本。先读当前契约并做一次正常同版反例，记录实际窗口、生成资格及公开回包，不把静态推断直接升级为已确认缺陷。**按钮允许点击以展示错误本身不等于缺陷，不能为统一界面把所有 Apply 机械禁用。** 区分“可发起动作”和“当前业务值可应用”的现有含义，真正需修的是已经承诺同一业务条件的表达与执行分裂。

若差异成立，优先由原规则 owner 提供一个无副作用的校验判据，最终 Apply 与只读资格/当前限制反馈复用；生成接线消费该结果，不再自行重解释业务规则。必填、范围和错误原因由原领域负责，描述符在现有含义内准确反映已执行约束。保留空草稿、原提交时错误发布、CAS/并发检查和现有手写点击反馈策略；拒绝可能为发布错误合法增加草稿/aggregate 版本，判据是已应用业务未变和草稿未丢，不要求所有版本冻结。label/excludedType 的现有字节长度与 notes 的 rune 长度各保原契约，不顺手改单位或泛化验证器。

预期写集为上述领域及生成接线、相应必要测试；手写反馈确受影响才调整窗口接入。先核所有权和未提交改动。公共协议、native、renderer、输入法及共享表单契约没有由此静态线索直接修改的依据；若真实反例指向共同缺陷，按实际归属给出具体方案、必要复用/本地参考和影响，再修其根因，不为了保持小 diff 绕回应用镜像。若基线证明现有契约无此问题，保原证并纠正静态判断，交真实接续能力；不制造生产改动或无限寻找相似问题。

### 141.3 一条正常连续消费

1. 正常打开私有非空规则数据，记录当前 SDK/源/签名、可辨识实例、目标记录与非目标基线。通过手写字段真实清空保留天数，核同 owner 草稿、已应用值、焦点/选择和可见反馈；生成区及公开入口读取同一状态和当前限制，不靠直接改私有存储制造结果。
2. 用当前公开基线执行一次真实 Apply，记录实际拒绝、错误发布/版本变化、保留的空草稿及未变的已应用记录。若生成前置检查与 owner 执行不同，区分各层职责和原因；不通过 stale CAS 的无关拒绝代替业务校验。此步骤也构成确认或推翻静态线索的基线。
3. 修复后从正常入口重复受影响短链，再使用现成生成数字控件/预设恢复一个合法值；手写区和公开事实随同一 owner 更新。实际正常 Apply，核新已应用值、原非目标记录及可见反馈一致；不重建 owner、自动偷偷 Apply 或用驱动私有调用补成功。源改动汇合后运行一次最终连续链，不每个补丁都重做全应用。
4. 经正常保存动作写本轮私有数据，按原格式核实际落盘和相应公开事实，正常退出并核自清。本包未改变持久化则复用 DS50/r57 的适用旧证据，不额外全量重开、改版、历史上限、主题或平台矩阵。实际输入、公开客户端、真实模型和真人测试分别标记；本包无需再组织模型首用考试。

目标一次基线反例与一次最终正常链；新改动、新失败或具体证据疑点才追加能改变结论的验证。这里不是硬性两次上限，也不允许删失败窗口或用等待/重投刷绿。窗口优先 `agent-desktop` 语义观察与动作，按技能做必要实际画面检查；桌面互斥、同 target 构建串行，保护用户旧实例。环境故障核一次后继续独立工作，未经实际通过不改名完成。

### 141.4 交付、验证和容量

交付先回答实际业务差异是否成立、归属和修了什么，以及这一条共同操作是否走通。按影响做校验/拒绝保稿的必要定向测试、`cjpm build --skip-script`、公共声明/受保护路径/禁止行为扫描与 `git diff --check`，保失败输入、原回包、源/SDK/正常签名和可复算状态。SDK 通过现有 exporter 只纳入本轮明确输入，保护 H/W/L 并行写集，不整树覆盖；source_fix、sdk_inclusion、consumer_verification 分开。反馈提交 pending_review，由新指导独立批准。

继续保留 r54 呈现时间缺值、Home、原容量失败史、r57 两次驱动失败及空投影边界；不借新包清零或声称其他平台已通过。必要框架缺陷照常修；一般语法、工具和局部接线由执行者自行完成，重大未解风险或明显低收益反复才集中升级，其他独立工作继续。

遵守[容量规则](../../AGENTS.md#artifact-space-budget)和[验证收益](../../AGENTS.md#verification-value)：默认新增保留≤10GiB、峰后宿主≥20GiB，高增长前重查并协调；复用构建/SDK，保当前候选与最近可用交付，不逐轮复制完整输出。日志默认单文件≤64MiB、当轮≤512MiB，实际驱动成功/失败/取消的 finally 精确收尾自有进程/端点/输入状态，保必要失败原件。报告新增/保留/释放/剩余及在用路径；不动用户/他线资源。结果只追加本页一节、主交付一节，ACTIVE 只换 E 摘要≤600字。不 stage/commit/push、发布、改技能或恢复其他暂停任务。整包只回新指导，复核后不另要一轮同义收口确认。

<a id="rules-owner-validation-r58"></a>
## 142. r58 Rules 共同草稿资格与正常保存（2026-11-17）

r57 SDK 的正常 Rules 基线上，以系统 Delete 清空手写保留天数后，规则 2 草稿为空、焦点和 UTF-16 0:0 实证，已应用 7。公开接受实例的生成 Apply 仍可用，字段未标必填，当前 CAS aggregate v2/draft v1 的真实 owner 写入却以 `invalid_draft` 拒绝。读回 aggregate v3/draft v2，字段 `retention_count_required`，原空草稿及 7 保持。指定路径的 302 B 数据实际为 DS51 后写版本，按原路径私有复制并核指纹。[基线、拒绝与实际身份](../../work/prototype-public-observation-20261114/r58-rules-owner-validation/README.md)

改由原 Rules 领域的同一校验决定表单资格与最终写入，保留在显式 Apply 时发布错误及 CAS。生成读同一次 owner 的表单与可用性，去掉重复解释。保留天数、规则名和排除类型的必填声明一致，原字节与 Rune 长度各沿用。手写 Apply 仍可尝试并给出可读提示。定向空草稿 RED 转绿，25 项领域测试通过。包外正常构建、严格验签及同源导出通过，SDK `ee1cd7eb…`、签名 `c98fe622…`，654/681 项仅 Rules 四输入和相应锁记录变化，公共框架编译输入同版。[源码与构建](../../work/prototype-public-observation-20261114/r58-rules-owner-validation/source/verified.json) · [RED](../../work/prototype-public-observation-20261114/r58-rules-owner-validation/setup/domain-red.log) · [GREEN](../../work/prototype-public-observation-20261114/r58-rules-owner-validation/setup/domain-green.log)

修后正式进程手写空稿的公开生成 Apply 禁用，同 CAS 拒绝仍保稿。公开挂载现成数值组件的票号 2 接受，AX 预设将草稿改为 90，已应用仍为 7。生成「应用草稿」后手写及公开均为 90，窗口保存的 303 B 私有文件只有规则 2 的天数变化。通过原界面守卫放弃临时挂载后 exit 0、自清。挂载后 owner-only 读回返回 `unknown_owner`，按同一进程发现的 `rule2` 实例接续，未重放预设。保留基线工具与滚轮驱动失败原件；物理键盘、IME、VO 及其他平台本轮未验。反馈 `8107073dfb3e47cab93b8d01e87d3393` 交新指导独立复核。[协议/文件复算](../../work/prototype-public-observation-20261114/r58-rules-owner-validation/audit.json) · [窗口](../../work/prototype-public-observation-20261114/r58-rules-owner-validation/final-continuation/normal-applied-rule.png) · [反馈](../../work/prototype-public-observation-20261114/r58-rules-owner-validation/feedback/final-readback.json) · [冻结](../../work/prototype-public-observation-20261114/r58-rules-owner-validation/frozen-files.json)

<a id="rules-r58-guidance-approved"></a>
## 143. r58 独立批准与表单能力簇收口（2026-11-17）

指导核 220/40 原件、25 提交归档/4 源快照、681/654 SDK、491/471/2/2 正常编译闭包及两签名；原生 Terra/high 审同锁校验/资格与原 CAS、错误发布和 byte/rune 语义。本指导独立解码 22/50 条原协议、核同 PID 与实际 AX 动作、实看错误/应用原图，并逐字节确认 302→303 B 文件唯一变化为规则2天数7→90。`8107073d…` submission `57b781cb…` 经 review `48474271e0b144df85f10909e9c635a0` 批准，读回 completed/gen1/失败0。[复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/rules-owner-validation-r58/REVIEW.md) · [身份/协议复算](../../work/prototype-host-workspace-20261110/guidance-review-20261117/rules-owner-validation-r58/identity-audit.json) · [反馈读回](../../work/prototype-host-workspace-20261110/guidance-review-20261117/rules-owner-validation-r58/feedback-readback.json)

空稿资格与最终写入差异已证，修后无副作用 owner 判据供两路使用；真实拒绝保稿、生成修正/Apply、窗口保存和正常退出成立。当前夹具实际为 DS51 后写，不是已缺失的 DS50 原字节。前序目标/按键/版本断言和滚轮驱动失败保留；本轮未验新进程重开、物理键盘、IME/VO及其他平台。

挂载后 OWNER2→两个实例的既有歧义被统一映射 unknown_owner，已登记 `3e120772c48f4fc5b1d307a6eeb76b53`；Rules 旧式字段回复缺 FORM_STATE/ACTION_STATE，已登记 `7c903b20662043e19747fbc99b8977f8`。两项为未认领/失败0，未跟随下一包开工。前者不是 owner 丢失，后者不是本轮回归；r58资格取 accepted instance、字段取 scoped read，不追认富表单状态完成，也不合并其他平台同名反馈。[精确边界](../../work/prototype-host-workspace-20261110/guidance-review-20261117/rules-owner-validation-r58/PUBLIC_READ_LIMITS.md) · [登记回执](../../work/prototype-host-workspace-20261110/guidance-review-20261117/rules-owner-validation-r58/public-limits-issues.json)

整体取舍：按 technical-judgment 复核资产后，当前表单簇的真实创作、可逆结构、共同草稿、校验和安全保存已形成有限正常链，收口本簇，不把上述局限自动变成连续补丁。下一优先落实[项目方向](../core/GUI_PROJECT_DIRECTION.md)中的用户撤回授权：已有 transport 撤权/新凭据真实 socket 与 CLI 证据，但普通共享文档窗口仅启动时启用连接。把这项已有核心能力接到正在使用的普通窗口，收益是人能控制外部协作寿命且继续自己的工作。不会恢复已暂停 H4，也不启动网络服务、权限模型重写或全平台安全审计。

<a id="document-connection-lifecycle-next"></a>
## 144. 下一完整包：普通文档窗口结束协作并重新授权

### 144.1 目标与责任

**在同一正常文档窗口中，用户能明确结束外部协作、继续本地编辑，再明确允许新连接接续；旧凭据失效，新连接按当前正文版本操作，最终正常保存与退出。** 正文、选择、历史和文件绑定仍由原 workspace 持有，授权资源/动作仍由应用拥有，传输复用框架已有生命周期。新增的是现成能力的普通窗口接入，不另造连接服务、权限状态机或正文副本。

主执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max 实现、自验和整包交付；报告/实质升级只给新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），不得再发旧指导。指导及执行者继续自选 gpt-6.1-sol、gpt-6.1-terra、gpt-6-luna 子代理、数量和档位，子代理回实际父代理。无外部咨询、另开用户线程或逐步审批。

读当前 AGENTS、ACTIVE E及相关并行写集、本§143–144；按 technical-judgment 核已有实现，应用消费先用 cjgui-app-dev 识别实际依赖和查询反馈。初始 SDK `ee1cd7eba883a44c1c9a08f874007dc3bb364bc2724c669555e328b756f950e1` 已批准，物理路径复用 `r53-normal-composition-recovery/Recovery SDK`。本包选其中已有 `consumers/shared_document_window_app`，正常入口 `run.sh --file <私有 UTF-8 文件> --with-connection`；先核本消费者实际构建/签名，不能拿 Rules 的签名替代。复用一个构建目录、短小私有数据及原公共客户端，不复制 SDK/target，不开产品新分支。

### 144.2 已有资产与必要接入

共同入口为 `shared_operation_core/src/shared_operation_transport.cj` 的 `revokeAuthorization`、`grantAuthorization`、`close/start` 与 `ensureOwnerWorkNotifier`，以及 `macos_application_host.cj` / `composable_ui_window.cj` 的原单窗泵送。r58 SDK 的文档 main、transport、Host 与主树逐字节一致，见[身份](../../work/prototype-host-workspace-20261110/guidance-review-20261117/rules-owner-validation-r58/next-window-identity.json)。已有 `shared_document_second_consumer/src/main.cj:193–261` 和 `test_shared_document_snapshot_lease.py:596–731` 可借撤权、重发布、旧凭据向新端点拒绝的机制与判据；[旧 E6 真实 socket 原件](</Users/jiangxuanyang/Desktop/Pharos Mark/artifacts/e1-lease-lifecycle-20260928/snapshot-lease-acceptance-20260929.log>)及同目录说明只按当时 transport/CLI 范围复用，不冒充本轮窗口通过，不重跑整套租约矩阵。

普通窗口 main 的启动接线当前仅在 `--with-connection` 建立连接，文档打开/关闭观察者捕获初始 authorization。优先在这个已明确启用协作的实例接入清楚的窗口命令与实际状态反馈，例如“结束外部协作”“重新允许外部协作”。复用原 controller 命令/窗口语义，不把 token、epoch 或内部错误步骤塞进用户操作流；不带 `--with-connection` 的既有本地模式保持原授权边界。

保持同一个已挂载的 connection 和同一 workspace/window，先真正 revoke，再按已有 close→grant 新授权→start 的生命周期重建端点；每一步根据实际结果呈现已结束/可用/失败，不把点击按钮当后端成功。拒绝撤回旧凭据后再安装它；每次显式重授权使用新的不透明凭据，初始凭据也不得沿用固定示例常量。凭据只在私有 descriptor/客户端内使用，证据、命令日志和消息脱敏，不输出 AUTH。保留现有动作集、只读资源限制和当前活文档集合，不扩大可访问路径。

把文档开关授权观察者接到当前 live grant，重新授权时从当前 workspace 重建允许资源，不能继续修改已退役 authorization。应用负责这段既有资源接线；正文和权限均不另建镜像。close 会清 owner notifier，但共同窗口调度在活端点 pump 前已有幂等 ensure，可复用下一轮恢复；不先假设 Host 缺接口或添加轮询/睡眠绕过。新端点首笔请求无需额外人侧点击才能结算，作为本包必要运行证据。

预计主要修改正常消费者接入、说明和必要测试。Host/transport 若出现同源真实阻断，先沿共同源码与本地参考定位，再在其责任处最小修正；不能只因触核心就停工，也不能在应用重造撤权逻辑。公共契约/FFI/生命周期的未解重大风险按现行升级规则集中交本指导，独立工作继续。当前两条 Rules 公开读取遗留不并入写集。

### 144.3 同窗口一条完整链

1. 通过正常入口打开本轮私有短文档并启用连接 A。公开发现目标及正文版本，A 实际读取、完成一笔当前正文版本 CAS，窗口可见同一结果。记录正文、选择、版本和非目标基线；聚合版本、正文版本、UTF-8/UTF-16 各按现有契约，不用私有存储改写代替业务操作。
2. 经实际窗口命令结束协作。以命令完成后的边界验证旧连接不再能读取或写入，旧 descriptor/socket 按原生命周期退役；连接已关闭与服务器具名拒绝分开记录。正文和选择没有被撤权改写，人可在同一窗口继续实际键入并保存自己的稿。已在边界前成功提交的动作不要求回滚，也不声称本轮穷尽所有在途竞态。
3. 经窗口明确重新允许协作，发布实际新端点/凭据 B。保持窗口、workspace 和原文档身份；无额外键鼠唤醒，B 首个发现/读取正常完成。A 的旧凭据针对新端点的读与写仍失败且正文不变，B 只获原声明动作和当前允许资源，不能用重启整个应用或复用旧凭据冒充恢复。
4. B 从公开入口取得当前正文版本做一笔 CAS，窗口看到同一新内容，人再从正文正常续写。针对已识别的 observer 旧对象风险，重新授权后通过现有窗口入口打开并关闭一份小的私有额外文档，核当前授权确实随活文档更新、退休目标不能写，原文档/非目标保持；只核这一个必要转换，不重跑完整文档生命周期矩阵。
5. 用正常保存/关闭处理落盘本轮私有正文，逐字节对照本次合法人/外部编辑结果，正常退出并核自清。若关闭有脏态，走可见现有守卫，不强制杀掉后声称通过。保留不带连接启动的既有模式检查及新改动确实影响的必要回归；不为本包重做 GiB、完整 IME/VO、多窗/多平台或重启后票据矩阵。

本包公共客户端是真实外部调用，不需要再次组织模型首用。电脑工具优先 agent-desktop 语义动作，按应用技能核必要实际画面；桌面互斥、同 target 构建串行，保护用户旧实例/剪贴板。每次验证回答具体问题：先有界基线与实现验证，汇合后一次最终正常链；自然失败保原件，有新证据才重试，不轮番猜改或增加无收益计数。

### 144.4 验证与集中交付

报告先说明用户能否实际结束/恢复协作且本地编辑不断、旧凭据是否确实失效、恢复首笔是否正常唤醒。附原/新端点身份和脱敏拒绝、同一窗口/正文连续关系、实际输入/画面/保存、同源源码/SDK/签名、失败与未验边界。源码变更按影响完成定向测试、`cjpm build --skip-script`、公共声明/受保护路径/禁止行为检查和 `git diff --check`；无新改动/疑点不重跑全量历史检查。真实缺陷先查反馈并原子认领，source_fix、sdk_inclusion、consumer_verification 分开，提交 pending_review 后由本指导批准。

遵守[容量规则](../../AGENTS.md#artifact-space-budget)与[验证收益](../../AGENTS.md#verification-value)：默认新增保留≤10GiB，峰后宿主≥20GiB，高增长前重查/协调；每消费者一个复用构建目录，只留当前候选与最近可用交付，保必要原件而不复制整树。日志默认单文件≤64MiB、当轮≤512MiB，驱动成功/失败/取消 finally 按准确身份收尾自有进程/端点，报告新增/保留/释放/剩余与在用路径；用户与他线资源不动。旧 H4 仍暂停，其他平台与 r54/Home/容量失败史不追认。本页和主交付各追加一节结果，ACTIVE 只替换 E 摘要≤600字；无 stage/commit/push、发布、技能维护或另开治理台账。整包只回新指导，不再追加同义确认轮次。

<a id="document-connection-lifecycle-r59"></a>
## 145. r59 普通文档窗口结束及恢复协作（2026-11-17）

签名普通共享文档窗口同一 PID／会话完成 A 的 CAS v0→1，窗口撤权时保留正文和选区，旧 socket 读写返回 `ENOENT`。人在断开期间续写并精确保存。窗口明确重新授权后，同一连接实例发布 generation 2 和新凭据。B 首次发现经约 303 ms 的无额外输入间隔后以本次 0.80 ms 往返返回。旧凭据在新端点的发现、范围读取和写入均返回 `unauthorized_caller`。B 从 v2 CAS 到 v3，人再续写到 v4。额外文档开关使当前 B 授权增加、删除原有八项动态范围，退休写入为 `unauthorized_resource`。最终 33 字节保存一致，关闭 exit 0 且端点自清。[集中交付](../../work/prototype-public-observation-20261114/r59-document-connection-lifecycle/README.md) · [36 个真实回包及 AX](../../work/prototype-public-observation-20261114/r59-document-connection-lifecycle/candidate/final/chain.jsonl)

窗口动作复用原 controller、connection、workspace 和 Host 泵送。应用从系统熵发新凭据，开关文档按当前授权增减资源。初始 SDK `ee1cd7eb…`、实际编译 `0a936bca…`、随后只修 README 的 SDK `83738c45…`、正常签名 `c251498f…`。真实窗口与 Document 菜单、无连接模式、失败启动清理、文件绑定定向测试均有原件。旧命令菜单标准测试在首帧前的 `window.refresh()` 断言失败，保留原二进制。脏稿明确放弃后守卫重复已在 r58 签名基线复现，反馈 `4c211a47…` 未认领／失败 0。自验交新指导独立复核。[身份](../../work/prototype-public-observation-20261114/r59-document-connection-lifecycle/identity/verified.json) · [空间](../../work/prototype-public-observation-20261114/r59-document-connection-lifecycle/disk.json) · [反馈](../../work/prototype-public-observation-20261114/r59-document-connection-lifecycle/feedback/readback.json)

<a id="document-connection-r59-guidance-approved"></a>
## 146. r59 正常协作能力独立批准与旧失败归属（2026-11-17）

批准本包 macOS 单窗协作生命周期范围。指导复算681/654 SDK、461/443/2普通编译闭包及两签名，确认实际构建 `0a936bca…` 到安装 `83738c45…` 仅 README 改变；唯一编译源变化为消费者 main。候选 signed Mach-O SHA `6637f818…` 与 CDHash `c251498f…` 分开。独立原协议字节复算 v0→v4、29→31→32→32→33 B，与实际保存一致；36真实回复、2旧socket失败、3旧凭据拒绝、同PID/窗口/stream、新代次与活文档八项授权增删成立。源码同 live grant、系统熵新凭据、原Host泵送和实际系统菜单接入无已证阻断，原图已实看。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261117/document-connection-r59/REVIEW.md) · [独立字节/授权](../../work/prototype-host-workspace-20261110/guidance-review-20261117/document-connection-r59/identity-audit.json) · [重算原审计](../../work/prototype-host-workspace-20261110/guidance-review-20261117/document-connection-r59/recomputed-delivery.json)

标准菜单测试保留为未通过，不以文件绑定或实际菜单替代该用例覆盖。指导要求仅补一次旧 main 对照；两份472输入归档唯 main不同、其余471哈希及用例正文相同，142行native诊断映射根路径后相同，archive字节并非相同。两版均在首帧前 refresh断言失败，只有base0 candidate1/2、无accepted，菜单/Undo/关闭未执行。这证明旧源码也可发生，未建立r59授权回归。测试就绪假设另记 `d4089ecae35e4455b66d55b2334771bb` 未认领/失败0，不把基线实验算实修失败。[原对照](../../work/prototype-public-observation-20261114/r59-document-connection-lifecycle/regression/r58-command-menu-baseline/README.md) · [独立核归档/日志](../../work/prototype-host-workspace-20261110/guidance-review-20261117/document-connection-r59/test-comparison-audit.json)

真实脏稿放弃重复守卫 `4c211a47…` 在旧正常签名已复现。应用返回允许关闭前清空按版本放弃表，撤守卫本身又改变界面版本，Host下一轮安全重检时决定已丢；源码支持此机制，需定向RED/正常GREEN落实。优先复用已有关闭完成回调，不改Host安全比较。这不是r57守卫滚出视口问题，也不是测试首帧失败。指导已将归因追加原issue，未实修/失败0。[归因与方案](../../work/prototype-host-workspace-20261110/guidance-review-20261117/document-connection-r59/DISCARD_CLOSE_ANALYSIS.md)

整体取舍：新授权能力已经形成正常链，本次接续优先修确实妨碍用户离开的旧消费者缺陷，并恢复受影响标准测试的真实业务覆盖。继续核验必要安全门，不增加无关组件或把每个旧边界扩成矩阵；Rules两项、r54/Home/原失败史及H4暂停保持。此次指导没有生产改动/构建/桌面操作。

<a id="document-safe-discard-next"></a>
## 147. 下一完整包：取消后继续、明确放弃后可靠关闭

### 147.1 目标与现有基础

**让用户在同一普通文档窗口里取消关闭后继续编辑，或明确放弃当前版本修改后一次正常关闭；原文件不被写入，旧放弃决定不能授权丢弃后来的新修改。** 复用现有 workspace、文件绑定、按版本关闭决定和Host安全重检；这包完成普通文档的可靠离开流程，同时修正一项会在业务检查前失效的标准测试夹具。

仍由 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max 负责实现、自验及整包报告，只回新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），不回旧指导。指导/执行者可按需调用 gpt-6.1-sol、gpt-6.1-terra、gpt-6-luna 原生子代理，数量与档位自定，子代理回实际父代理；不新增确认门槛或外部咨询。

开工读当前AGENTS、ACTIVE E/并行写集和§146–147，按technical-judgment复核此归因与已有实现；应用部分用cjgui-app-dev识别实际依赖，查询并原子认领 `4c211a47433a4dacbdd02f5f5e053aa7`、`d4089ecae35e4455b66d55b2334771bb`，两个问题和失败计数分开。唯一基线为已批准r59安装SDK `83738c456c228d117b3a06fcb878721b56e25fd310b1ea1190c20f260f824466`、signed Mach-O `6637f818…`；继续复用 `r53-normal-composition-recovery/Recovery SDK/consumers/shared_document_window_app` 单一正常构建目录和现有标准测试驱动。正常数据仅建必要短私有副本，保留r58真实放弃失败、r59可用签名和两份标准测试失败原件。

### 147.2 实现归属与可区分反例

先读[归因原件](../../work/prototype-host-workspace-20261110/guidance-review-20261117/document-connection-r59/DISCARD_CLOSE_ANALYSIS.md)，沿 `shared_document_window_app/src/main.cj` 的 `requestWindowClose`、`requestCloseDecision`、`resetCloseIntent` 和原按documentId/version决定核对。公共 `CjguiComposableUiWindowCloseLifecycle.windowCloseDidCommit()` 已存在，Mixed Form模板已有正确接入；直接复用，不新建状态机或全局退出许可。

先用原controller/文件绑定构造最小RED：一份脏文档形成守卫并作一次当前版本放弃；相同正文版本连续两次 `requestWindowClose()` 都应允许，文件不变。原实现过早清决定，应在第二次暴露反例。首选让共享文档controller实现既有关闭完成接口，返回允许时保留按版本决定，实际关闭提交后才清理。取消、关闭单篇完成、应用退出commit/cancel保持原责任；两次裁决间出现新正文版本必须重新阻挡，不能用旧决定丢新稿。

`requestWindowClose` 可以更新守卫投影，但不能在Host尚会重检时消费业务决定。不得放宽Host的界面/业务版本和preflight比较、重试强制close、预先保存/回滚正文骗成干净，或直接关闭native窗绕过原生命周期。现有接口若被证明漏调，再据同源反例修其责任处，不根据日志中的candidate/preflight等待就改框架。预计写集为当前消费者接入与必要测试/说明，继续保护并行公共源码。

标准命令菜单用例按当前 `start/refresh` 契约修就绪前提。复用原 owner/pump 与已有等待场景接受的测试方式，确知首帧accepted后才执行原正文修改和后续菜单/Undo/关闭检查；不以固定sleep、扩大重投次数、删断言、把期望直接改false或只验链接换通过。单项基线已充分保留，不再重做旧版对照。新增controller行为测试可不依赖首帧；旧图形用例按真实环境有界运行，若出现新的具体失败先区分它与当前修复，避免扩成测试工程。

### 147.3 汇合后正常验收

1. 在本轮正常同源签名里，用原r58复现入口打开短私有已绑定文件，公开当前正文版本CAS使其变脏。实际关闭显示现有守卫；点取消后仍为同一窗口、owner、版本和未保存正文，能正常再输入一笔。取消不得丢稿或偷偷保存。
2. 再关闭，对当前版本只点一次可见“明确放弃并继续关闭”，无需重启或再次确认即可正常exit0、自清descriptor/socket。原文件逐字节保持初始内容；不能以强杀、自行清端点、先保存或恢复旧文件抵销失败。保实际事件、正文版本、scene/原生命周期日志与最终文件，不为记录两次basis修改无关native代码。
3. controller定向测试证明同版本可重检、新版本重新阻挡、取消与实际commit后旧决定不复用。修好的标准菜单用例须真正进入其业务断言，并按影响核既有保存/关闭责任；r59授权链、无连接、失败启动及未改保存证据适用部分复用，只有新改动影响或新疑点才补最短正常正控，不再整套滚动/主题/IME/多窗/平台矩阵。

优先agent-desktop语义观察与动作，按应用技能核实际可见反馈；桌面互斥、同target串行。驱动错误、测试前提问题、消费者接入及框架缺陷分开。明确根因下的一次修正和连续正常消费优先，遇重大未解生命周期风险或明显低收益重复再集中升级，其他独立工作继续。

### 147.4 验证、交付和空间

改动汇合后做必要RED/GREEN、标准testing驱动的真实业务用例、`cjpm build --skip-script`、正常签名、公共声明/受保护路径/禁止行为扫描和`git diff --check`。通过现有导出器只纳入本轮明确变化，source_fix、sdk_inclusion、consumer_verification分开，两个反馈送pending_review由本指导独立批准。报告先回答一次明确放弃是否真的关闭且未写文件、新稿保护是否仍成立、原菜单业务检查是否恢复；如有未验具体保留，不将原失败改名通过。

遵守[容量](../../AGENTS.md#artifact-space-budget)与[验证收益](../../AGENTS.md#verification-value)：每线默认新增保留≤10GiB，峰后宿主≥20GiB，构建前复核余量/并行增长；复用正常构建与一个必要隔离测试图，保当前候选/最近可用交付，旧失败签名/二进制按确有复判用途保留并说明边界，不递归复制target/SDK。日志单文件默认≤64MiB、当轮≤512MiB，驱动成功/失败/取消的finally按准确身份清自有进程/端点并保原件，报告新增/保留/释放/剩余。用户/他线资源不动；不恢复H4或其他暂停线，不stage/commit/push、发布或改技能。只追加本任务与主交付各一节、替换ACTIVE E≤600字；整包只回新指导，无同义确认轮次。

<a id="document-safe-discard-r60"></a>
## 148. r60 普通文档取消续写与一次放弃关闭（2026-11-17）

正常签名同一窗口中，公开 CAS 造脏到 v1，实际取消后正文和版本保持，键入推进到 v2。对 v2 一次可见放弃后原生提交，exit 0 与私有端点自清。原文件 29 字节、inode、mtime、ctime 一致。原控制器第二次同版本裁决 RED，现将决定清理移至已有关闭提交回调。同版本重检、新版本重拦、取消和提交后旧决定失效均已验。[交付](../../work/prototype-public-observation-20261114/r60-document-safe-discard/README.md) · [真实回包、AX 和退出](../../work/prototype-public-observation-20261114/r60-document-safe-discard/normal/accepted/chain.jsonl)

标准菜单测试经现有 owner/pump 等接受首帧并验证更新、菜单、Undo 和关闭，七项定向检查实际通过。保留进程文件上限导致的退出码25及取消 AX 读回驱动失败。实际 SDK `34eb1b70…`、Mach-O `f7735a50…`、CDHash `cf8fdb2c…`，681/654 SDK 与 461/443/2 正常编译闭包已复算。两个反馈各待独立复核。保留约122.4 MiB，回收约237.2 MiB。[复算](../../work/prototype-public-observation-20261114/r60-document-safe-discard/identity/verified.json) · [反馈](../../work/prototype-public-observation-20261114/r60-document-safe-discard/feedback/readback.json) · [空间](../../work/prototype-public-observation-20261114/r60-document-safe-discard/disk.json)

<a id="document-safe-discard-r60-guidance-approved"></a>
## 149. r60 独立批准，关闭问题收口（2026-11-18）

批准普通 macOS 单窗取消续写、一次明确放弃当前版本后正常关闭，以及标准命令菜单业务覆盖恢复。指导重算681/654 SDK和461/443/2正常闭包，核签名 Mach-O `f7735a50…`、CDHash `cf8fdb2c…`；两份472项测试输入归档只有消费者main和菜单owner包装不同。独立按公开CAS核29→37B，取消保37B/v1，续写x为38B/v2；13真实回复、同PID/窗口/stream、一次放弃、commit_success/exit0及应用端点自清对应。原文件29B、SHA及inode/mtime/ctime保持，已实看取消后和v2守卫原图。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/document-safe-discard-r60/REVIEW.md) · [独立核算](../../work/prototype-host-workspace-20261110/guidance-review-20261118/document-safe-discard-r60/independent-audit.json)

消费者改用已有实际关闭完成回调清决定，同版本可重检、新版本重拦、取消/commit清理有定向RED/GREEN；共同Host安全比较未改。菜单用例在原AppKit owner/Host泵送上等accepted，实际更新、菜单、Undo和退休命令检查通过；不等于新增系统菜单/物理键盘验收。exit25与取消回执误判原件保留，r59旧失败不回写通过。`4c211a47…` review `9f9fecef…`、`d4089eca…` review `4034cc1e…`均completed/gen1/失败0。[反馈读回](../../work/prototype-host-workspace-20261110/guidance-review-20261118/document-safe-discard-r60/feedback-readback.json)

整体判断：r59协作生命周期和r60安全离开已在正常消费收束，不再给该文档样例继续追加无关功能/矩阵。下一包补人已有、公开生成尚缺的多行字段表现。Rules两项保留，已有DS47多owner、r38屏外操作与r39换绑能力可复用，不因某个consumer接线边界重造多对象协议。H4及旧性能/平台未验保持。指导只改文档与复核原件，无生产改动/构建/桌面操作。

<a id="generated-multiline-next"></a>
## 150. 下一完整包：公开生成多行备注并共同续写

### 150.1 交付目标与取舍

**普通应用通过公开能力目录声明多行纯文本表现，AI无需改应用源码即可生成和重排它；人和公开客户端持续编辑同一业务字段。** 在已有普通任务板 `generated_panel_consumer` 上使用同一 `notes`、writer `SET_NOTES` 和任务owner，交付通用生成层接入与一次正常消费，不另建备注应用或文本编辑器。

沿[完整性标准](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#运行时生成式界面验收)推进人/AI可用组件的对等。当前 `composable_ui_generated.cj` 的 `FIELD_TEXT` 只挂单行，而[现有多行控件](../../runtime/cjgui/src/composable_ui.cj)和任务板Typography历史输入已存在。旧Typography诊断消费只作为复用线索，不能替代本包普通入口验收。`CjguiTaskFields` 唯一定义notes（字段资源8103、任务owner8101、TEXT、SET_NOTES、参数notes、200 Rune上限），手写、生成、公开写入共用规则。该消费者是即时写owner，不能虚构独立未提交草稿。

指导按technical-judgment比较了新增组件kind、既有TEXT呈现扩展及多对象反馈补修。**首选现有 `textInput` 的明确可发现 BOOLEAN 属性 `multiline`，默认false，参照已有integerInput/stepper呈现扩展，保留FIELD_TEXT和原writer。** 它是输入行为声明，不是视觉样式；目录、校验、实际控件种类、观察和事件身份必须一致。省略它仍保持旧单行行为。只有现有契约确实不能安全表达时才在本阶段改用独立多行kind，说明证据即可，不逐符号请示；不新增平行字段类型、RPC或业务schema。

本包先交普通 `SUBMIT_GENERATED_UI` 节点。runtime composition definition的element slot有独立白名单/挂载，保留其当前支持范围，不把本包通过称为所有生成入口已支持；不为单一叶节点再开启第二整套组合/多窗验收。此取舍增加可复用组件接入，避免继续修磨已闭环文档样例。Rules富反馈/多实例OWNER歧义仍是明确遗留，不改名完成。

### 150.2 执行、复用与写集

仍由 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max 实现、自验并整包交付；只回新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local）。指导和执行者可按实际需求调用gpt-6.1-sol、gpt-6.1-terra、gpt-6-luna原生子代理，数量和档位自定，回实际父代理；不自动启用外部顾问，不回旧指导。阶段内实现与必要修复已授权，无须逐补丁报批。

开工读AGENTS、ACTIVE E/并行写集和§149–150；应用部分加载cjgui-app-dev，核实际成员依赖与反馈。基线是已批准SDK `34eb1b7025f9859859da77335bee9dd93b8366f07b894cb58325da2eaae30c6d`。复用 `r53-normal-composition-recovery/Recovery SDK`，本消费者仅一个正常构建目录；保r60签名文档交付和必要失败原件，不重新做其关闭链。当前主树相关生成入口与基线SDK一致，开工仍重核差量，不能把并行工作树整树导出。

必要入口是 `composable_ui_generated.cj` 的普通provider叶构造、BoundFormField反馈分支、稳定节点/实际kind映射；`composable_ui_generated_form_binding.cj` 的标准字段catalog；`composable_ui.cj` 已有 `cjguiComposableMultilineTextInput` 与绑定表单包装；以及任务板 `src/generated_region.cj` 的公开注册。保原公开入口默认值、owner的readOnly/可用性/校验事实、标签和错误投影。可用有默认值的窄参数/内部复用接通包装，不复制一套表单、owner或文字排版。

`composable_ui_generated_region.cj` 的 `wholeTextIsOwnedObservation` 目前只接受单行kind；若通用catalog允许已有owned-range provider消费新表现，同包核对并窄修其匹配，真实range提交和whole-value观察不得双写。保留node/semantic incarnation、field、writer、owner、instance和accepted绑定比较；不是把所有TEXT事件一律吞掉。普通任务板保原whole-value写入，不为验这项机制强开另一条输入通道。

同key且同多行类型的布局修改保留绑定与输入接续。单行↔多行改变了实际native node kind，应沿既有替换/退役规则处理；独立public kind同样按spec.key分配节点槽，本身不能代替退役。窗口分派/文本续接/焦点/owned退休已有kind比较，但普通holder的`resolveIntent`目前只核writer/field/resource；TEXT的挂载、kind读回及直接事件路由应复用同一有效kind判定，不能只依赖native入口。做一个同key切换并接受新kind后，旧TEXT_CHANGED零写、旧FOCUS不复绑、新控件合法输入一次的定向反例；不承诺类型切换保留所有输入状态。既有`labelVisible=false`的AX标签赋值也须识别多行叶。Tab保持现有导航默认；Return应插入换行，不能触发任务提交。短纯文本沿系统输入服务，不扩富文本、词库或IME引擎。

任务板main的既有transfer/notes改动已在SDK中，默认复用其手写投影和授权，不覆盖。若正常手写投影会丢失多行数据或阻断本包共同操作，核清归属后作必要适配。H的51/SDK闭包、W的v2宿主、L的native/window路径继续；目前反馈认领未见上述生成文件重叠，写前仍检查。预计不需native/FFI、`composable_ui_window.cj`、runtime_state/cjpm；出现确证相关缺陷按责任最小修，不把文件名当永久禁区。

### 150.3 有界验证与一次正常链

先用现有测试入口区分缺口和实现：目录可发现且默认单行；合法多行TEXT生成实际多行kind；普通provider和owner反馈两分支保持相同字段/权限/校验；非法属性值或非TEXT绑定拒绝整个候选，原结构/owner不变。覆盖新kind映射与相关迟到事件，若接owned-range则核一次编辑仅一次owner提交。复用既有未知属性、旧版本和其他布局测试，不重跑完整生成矩阵；所需源码/公共API变更按影响检查。

汇合后从正常SDK启动默认任务板，使用可辨识自有实例与短私有数据。不得以 `--typography`、诊断模式或状态harness替代普通窗口：

1. 一次真实原生子代理只依据授权descriptor、公开catalog及随包客户端说明发现能力，生成绑定现有notes的多行节点。开发执行者可查源码，作者代理不靠预先写好的应用私有字段/节点答案。保实际发现、作者输出、提交及accepted对应；明确模型调用和确定性客户端各证明什么。
2. 人的真实系统输入在该控件输入两行短Unicode文本，含一次Return；正常窗口显示真实换行，原notes公开读回逐字一致。核任务owner、版本、非目标title/marked未改变，Return没有执行任务提交。视觉/AX与真实回包交叉验证，不能用setValue或直接改owner冒充键入。
3. 公开客户端经既有SET_NOTES和当前版本修改同一任务，窗口出现合法新内容，人可继续编辑。再以同key/field/writer/owner修改多行节点布局，等待实际accepted后，在仍然有效的焦点继续输入，精确读回最终notes与版本；结构修改不产生业务写入。必要时从现成手写侧再编辑一个短标记，核同一owner；不得为三条入口维护三份状态。
4. 用一个有界当前版本超200 Rune写入核原规则拒绝和正文/版本保持；一次默认单行正控证明原textInput行为未退化。合法恢复后正常关闭自有实例、按原应用责任清端点。只核新功能影响的正常连续动作，不加保存/重启、IME、VO、多平台/多窗、GiB或完整主题矩阵。

记录实际构建/重启次数、运行时结构更新及可见结算耗时、请求量/正文规模、现有诊断能提供的工作量；不能把解析耗时当端到端性能，也不为统计另造探针工程。已有r54性能和资源边界保留，无新证据不重测。自然失败保存原件，归清驱动/输入环境/应用接入/框架责任；有新证据才重试，重大生命周期风险或明显低收益重复集中升级，其余独立工作继续。

### 150.4 交付和产物约束

按影响完成定向测试、`cjpm build --skip-script`、正常同源签名消费、公共声明/受保护路径/禁止行为扫描与写集内`git diff --check`。图覆盖不足用源码和真实行为补证。官方导出只纳入明确本包变更，交完整source-lock/manifest和实际二进制身份；应用README及公共能力说明与同版catalog对应，不修改技能待复核写集。新反馈按统一入口查询并在实修前原子认领，source_fix/sdk_inclusion/consumer_verification分开，待本指导独立复核。

报告先回答新增了何种可复用表现、唯一notes规则是否保持、人/模型/公共调用能否接续及无重编布局修改是否成立，再给证据与未验。runtime composition slot、富文本和其他平台仍按实际支持范围陈述；不把本包单叶接入宣称完整生成框架成熟。只追加本任务及主交付各一节，ACTIVE仅替换E摘要≤600字，整包回新指导一次，无同义确认轮次，不stage/commit/push、发布或恢复H4。

遵守[容量规则](../../AGENTS.md#artifact-space-budget)与[验证收益](../../AGENTS.md#verification-value)：每线默认新增保留≤10GiB、峰后宿主≥20GiB，高增长前重查并协调；单一可复用消费者构建/测试目录，保当前候选与最近可用交付，必要失败只留可复判原件，不按轮次复制SDK/target。日志默认单文件≤64MiB/当轮≤512MiB，设置限制须兼容真实工具运行，不能用先前exit25的限制掐断测试；超预算修采集，不删失败刷绿。驱动success/failure/cancel的finally按准确身份清自有进程和端点，保用户/他线实例，末尾报告新增/保留/实际释放/剩余及在用路径。

<a id="generated-multiline-notes-r61"></a>
## 151. r61 普通生成多行备注与同键续写（2026-11-18）

普通 `textInput` 发布可选 BOOLEAN `multiline`（默认 false），复用现有纯文本多行控件与两条生成挂载，接受实例报告实际 kind。任务板保原 notes、SET_NOTES、owner 和 200 Rune 规则。五个定向测试通过，覆盖拒绝保原状态、只读/标签/校验、同键换 kind 的旧 TEXT_CHANGED 零写与旧 FOCUS 不复绑，以及 owned range 只写一次。[交付](../../work/prototype-public-observation-20261114/r61-generated-multiline-notes/README.md) · [测试和身份](../../work/prototype-public-observation-20261114/r61-generated-multiline-notes/identity/verified.json)

正常签名同一窗口里，gpt-6.1-sol 据实时目录一次生成并接受。系统实际键入两行 `Ω\n≈` 到任务 v3，公开 CAS 后接续到 v5。同键重排结构 v1→v2，原节点/owner/焦点保持，业务保持 v5，再键入到 v6。201 Rune 拒绝且保正文，默认单行标题正控键入通过，正常退出 0 并清双端点。SDK `473393e6…`、签名 `01284b63…`，一构建四启动，最终窗含 90 条真实请求。保留 Option 驱动偏差并在同窗续验，普通预置结构的首帧拒绝另记 `7cb190a6…`。旧事件问题 `47d1f6d9…` 已待独立复核。Definition slot、富文本及其他平台按原范围。[作者](../../work/prototype-public-observation-20261114/r61-generated-multiline-notes/normal/accepted/author/receipt.json) · [连续原件](../../work/prototype-public-observation-20261114/r61-generated-multiline-notes/normal/accepted/chain.jsonl) · [反馈](../../work/prototype-public-observation-20261114/r61-generated-multiline-notes/feedback/readback.json)

<a id="generated-multiline-r61-guidance-approved"></a>
## 152. r61 新能力按范围批准，预置启动单列（2026-11-18）

普通公开多行生成和文字事件安全按范围批准。指导重算682/654 SDK、467/449/2正常闭包、177冻结文件及477/477/494测试输入归档，核Mach-O `80ba56fe…`/CDHash `01284b63…`。直接解原协议hex确认同owner8101/field8103的v0→7、真实Return、CAS、同key移动后续写、201 Rune拒绝、单行正控和退出自清；源码与五项测试支持默认兼容、两挂载、旧kind写/焦点及范围去重。`47d1f6d9…` review `be5a515f…` completed/gen1/失败0。构造事件RED不等于旧正常UI已发生错写。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/generated-multiline-r61/REVIEW.md) · [独立原件核算](../../work/prototype-host-workspace-20261110/guidance-review-20261118/generated-multiline-r61/independent-audit.json) · [反馈读回](../../work/prototype-host-workspace-20261110/guidance-review-20261118/generated-multiline-r61/feedback-readback.json)

四次普通启动的预置票据1均被拒绝，结构v0；作者从实际空结构生成后成功，不能称预置启动通过。`7cb190a6…`仍unclaimed/失败0，指导已追加原因转发假设。主入口和预置载荷未改，多行true不参与；旧相似迹象未构成同配置基线。任务板无参rollback丢原因，共同holder已有native_source_superseded同票接续，下一包以一次真实reason实验区分，不无依据改native或强制重投。

已实看图：深底默认深字确有可读性欠项，作者没使用目录已有颜色/样式，预置已有可复用亮底深字；未证明通用继承缺陷。Option导致p预期和实际π不符、首轮等待、字段封包及退出回收误判都保留；最终同进程接续成立，不回写旧失败。最终90请求含作者6条，不代表全部尝试成本或一般性能。下一包主增量为多行进入可复用definition slot，配合必要启动处置，继续保Rules两项、r54/Home、H4暂停等边界。

<a id="composition-multiline-startup-next"></a>
## 153. 下一完整包：可复用多行定义与可靠预置启动

### 153.1 目标、执行与复用

**让一份运行时组件定义中的多行字段服务多个业务对象，保持各自草稿、提交和保存；同时让现有任务板的原预置结构在正常启动真正接受。** 主增量复用r61多行控件、公共字段/owner、现有CTEMPLATE与definition事务，不把两个实例写成两套固定表单。必要旧问题是任务板预置场景接续，不以新生成成功掩盖启动失败。

原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max负责整个包；按需使用gpt-6.1-sol、gpt-6.1-terra、gpt-6-luna原生子代理，数量/档位自定，回实际父代理。整包与实质升级只回新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），不回旧指导。用户已授权阶段内实现与必要修复，不逐文件或补丁请示。

先读AGENTS、ACTIVE、§152–153，按technical-judgment核假设与直接相关旧实现；消费部分按cjgui-app-dev识别实际依赖。基线SDK `473393e6d6e5e8366da7e32ac469b68153f35473c9db3e05cc041fbc181056de`，任务板正常签名 `80ba56fe…`。沿Recovery SDK复用任务板与Rules各自一个普通构建目录，保r61失败和r60文档原签名。不迁移任务板整个提交适配：它当前只将decoded root交holder；现有Rules `ruleDetailCard`已有一份公开定义挂两个owner，正好用于本包复用验证。

### 153.2 启动问题按原因解决

查询并原子认领 `7cb190a6a959449888a075716af57902`，先核原失败和指导追加观察。首个最小实验在精确r61源上，只让任务板透出已有 `rollbackSceneRefresh(reason)` 原因，一次正常冷启动对齐票据1、preparation和场景；保完整原预置payload、图片/传输配置和负载。已有 `composable_ui_generated.cj::rollbackCandidateRefresh(reason)` 对 `native_source_superseded` 保同票重新携带，通用generated region及Rules候选拒绝测试有现成先例。

若实际命中该原因，修任务板main→region→holder的原因转发及相应待接受transfer元数据寿命：同票仍pending时保留，真正终止或实际接受时按原责任清理/提交。仍在同一个Host事务上完成，不建新调度器，不用sleep/任意重投/清失败、改简化预置或忽略真实拒绝刷绿。若原因不同，以原reason定位责任；需要明确是否r61回归时，再按冻结r60源锁补一次同配置控制。r40/41同名签名来自别的模板，不能当匹配基线；旧DS48/49只有相似迹象，不替代终态证据。

定向反例核同票保留与真正拒绝的界限，失败元数据不泄漏。最终普通任务板短链只要求原预置票据实际接受、原结构/notes及PNG传输目标对应、可见内容可读，正常关闭且资源/两个端点按原责任退役；不重跑完整拖放/PNG/多行编辑矩阵。沿原预置或现有命名样式修r61作者的低对比呈现，使用浅底深字等已支持属性；这是具体作者/消费配色修正，不据此引入新的全局继承机制或视觉工程。必要时只补一次公开样式改版，正文与owner保持。

### 153.3 新增definition slot多行表现

复用 `composable_ui_runtime_composition.cj` 的CTEMPLATE element presentation，增加明确可发现的multiline文本表现，沿已有r61纯文本leaf、字段/owner、accepted身份和拒绝事务挂载；仅接受已声明TEXT field，非TEXT/action/无绑定按现有候选事务具名拒绝，旧定义/实例/业务不能部分变化。保原text默认和公开格式兼容，型别、label、权限/校验和实例观察与实际控件一致。

同步Cangjie验证/挂载、Python client/editor的解析/编码/编辑白名单和同版说明。能力发现优先沿现有SUPPORT扩展，先核旧解析器兼容性，不向严格解析的COMPOSITION_BUDGET任意加字段。复用已有definition staging/registry，不新造字段、RPC、组件解释器或模型专属schema。定义修改后的旧节点/实例事件须由当前accepted身份拒绝；定向核新路径，不重跑所有历史变换/焦点时序。源码位置和可复用旧反例按需查，不在本页冻结每个符号。

正常消费用Rules现成两记录 `ruleDetailCard` 与notes持久字段，保留原数据模型、草稿owner与Apply/Cancel。相关文件已有本线/他线改动，开工核写集并只做必要delta；H的输入/SDK、W/L平台工作继续，不整树同步冻结副本。已知 `3e120772…` 的多实例OWNER歧义用公开INSTANCE精确目标完成本包；`7c903b20…`的缺FORM_STATE/ACTION_STATE保持未修，不能以control/字段值读回冒充富反馈已补齐。本包不是重写Rules协议。

### 153.4 正常验收与集中交付

汇合后用同源正常SDK，原Rules入口和短私有两记录文件完成一次连续链：

1. 公共客户端发现现有定义、两个实例与各自owner/字段，按当前结构版本只改一份ruleDetailCard的notes presentation与必要尺寸。两个实例实际成为多行，绑定各自原owner；结构修改不改草稿或生效值。r61真实模型首用按范围复用，本包是公开definition实际消费，不强制再开一轮模型首用验证。
2. 从实例定位规则B，在其多行备注真实键入两行短Unicode文本和Return；公开按INSTANCE精确读回B草稿，A及非目标字段保持，Return不能代替Apply。核可见显示/焦点与业务读回，不用setValue、直改owner或stdout冒充输入。
3. 在当前B实例执行一次正常Apply，核B生效备注逐字对应，A保持。再通过现成保存入口保存一次私有规则文件，读回文件中的B备注、A及非目标值；实际换行不能变成字面反斜杠n或被截断。正常退出和自清；不扩完整重开、多窗、IME/VO、富文本/平台矩阵。额外必要正控按实际影响选择，不复做r58/r60全部流程。

定向测试覆盖新presentation合法/非法、公开编解码和拒绝原子性、默认text兼容及新路径旧事件；任务板保相应RED/原因/同票GREEN。运行时定义修改无需重编/重启，报告实际构建/启动次数、请求和已有接受/可见结算数据；不因workload关闭编造性能。先解决必要启动问题，独立definition实现可以继续；未知重大状态/资源风险或明显低收益重复集中升级，不用换模型清零失败计数。

按影响完成 `cjpm build --skip-script`、正常签名和必要定向检查、公共声明/受保护路径/禁止行为扫描、写集内`git diff --check`；导出只含明确本包delta，source-lock/manifest与实际二进制闭包一致。新增真实反馈先查询认领，交pending_review由本指导独立批准。报告先给可复用多行定义的实际结果、启动根因/责任和用户可见收益，再给证据/未验；只追加本任务与主交付各一节，ACTIVE仅替换E≤600字。不stage/commit/push、发布、改技能待审范围或恢复H4，不要求同义收口回报。

遵守[容量](../../AGENTS.md#artifact-space-budget)与[验证收益](../../AGENTS.md#verification-value)：每线新增保留默认≤10GiB、峰后宿主≥20GiB，写盘前核余量及并行增长；每消费者一个复用构建目录、当前候选/最近可用交付，原失败证据保真而不复制SDK/target。日志单文件默认≤64MiB、当轮≤512MiB；采集上限须兼容工具，不重现文件限制掐断测试。键盘帮助入口显式控制修饰键并恢复原输入源，父启动者负责真实wait/exit，避免为已知驱动问题反复重启；finally按准确身份清本轮进程/端点，保护用户和他线。报告新增/保留/实际释放/剩余与在用路径。

<a id="composition-multiline-startup-r62"></a>
## 154. r62 可复用多行定义与任务板预置启动（2026-11-18）

在有运行时定义交付的公开目录发布 `composition_presentation multiline`。CTEMPLATE 只允许已声明的 TEXT 字段使用，缺字段、非 TEXT 和 action 具名拒绝并保已接受结构。挂载沿用原多行控件、字段、owner、权限和校验，实际 kind 切换后拒绝旧 TEXT_CHANGED。旧 r61 Python 已读本次目录，原预算同值。四项 Cangjie、20 项 Python 定向通过。[交付与测试](../../work/prototype-public-observation-20261114/r62-composition-multiline-startup/README.md)

正常 Rules 同窗只改一份 `ruleDetailCard`，结构 v1→2、业务仍 v1，两个已挂实例各自保有原字段和 owner。B 用系统键及 Return 输入 `Ω\n≈`，公开读回草稿、一次点击 Apply、普通保存后的换行字节均对应；A 记录行逐字节一致，B 其他字段与文件元数据一致。窗口 exit 0 自清。早期驱动错误要求 legacy FIELD 的 TARGET，停止后保留原件；最终用 INSTANCE 和 scoped FIELD 确认归属及值。Rules 的 OWNER 与 FORM_STATE 缺项保持未修。[连续原件](../../work/prototype-public-observation-20261114/r62-composition-multiline-startup/rules/continuity/chain.jsonl) · [身份与复算](../../work/prototype-public-observation-20261114/r62-composition-multiline-startup/identity/verified.json)

精确 r61 原因探针实测准备被 `request_changed` 替换，旧任务板终止原票据 1。共同 holder 与任务板接续相同 PENDING 票据及传输元数据，仍按原事务终止真实拒绝。普通签名启动的原票据 1 接受全部 39 节点、两处原备注与两个 PNG 端点，实际配色可读，正常关闭、双端点自清。早期位置采样为 0，位置动作与完整拖放此次未验。反馈 `7cb190a6…` 待独立复核，gen2/失败0。SDK `e62b283b…`，两普通构建加一次探针构建，共四次启动。执行自验完成，待指导独立复核。[旧失败原件](../../work/prototype-public-observation-20261114/r62-composition-multiline-startup/startup/probe/application.log) · [接受原件](../../work/prototype-public-observation-20261114/r62-composition-multiline-startup/startup/accepted/first-candidate.json) · [反馈和空间](../../work/prototype-public-observation-20261114/r62-composition-multiline-startup/README.md#验证与交付身份)

<a id="composition-multiline-r62-review"></a>
## 155. r62 启动修复批准，编译式多行兼容待修（2026-11-18）

启动反馈 `7cb190a6a959449888a075716af57902` 已按认领范围独立批准，review `6f374912e15441fb9fc0c38472b04699`，completed/gen2/失败0。精确 r61 原因探针实际记录 `request_changed`；同一 PENDING 票据续带后，普通任务板原票据1接受原39节点、双备注及双PNG端点，正常退出自清。源码未简化预置，没有外部重投。仅此启动/资源范围通过，持续请求下的无条件最终接受、完整拖放及早期位置采样仍未证明。

Rules 一份运行时定义同时改两 owner 的多行表现、B 系统键入/一次Apply/保存换行以及 A 不变的正常链成立。指导独立核200冻结文件、六份源码归档、签名/闭包与原始字段/文件字节；复算与交付一致。**r62 整体兼容验收未通过：** 编译式 factory 没有 runtime template，旧占位 `presentation=text` 却被新逻辑当作单行声明，合法多行节点的事件可能被拒绝。新反馈 `c5eed9e0f628492f9b22877af8a5929c` 保存源码反例；先取得针对性RED再修，不把它计入启动修复失败。旧 r61 客户端只验证能读新 capability 行，不代表能处理新的 multiline 定义。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/composition-multiline-r62/REVIEW.md) · [源码反例](../../work/prototype-host-workspace-20261110/guidance-review-20261118/composition-multiline-r62/COMPATIBILITY.md)

下一包修复必要兼容性并交付 scoped 表单公开反馈与明确实例选择。选择理由：原目标要求外部调用者通过公开事实理解草稿、资格与可用操作；Rules 已有同锁 owner 快照，但公开层仍只回 legacy FIELD，直接接通已有共同编码能形成可复用能力。优先此正常操作闭环，不继续堆任务板位置/拖放采样。r54/Home、H4暂停和其他平台边界保持。

<a id="rules-scoped-feedback-next"></a>
## 156. 下一完整包：公开表单反馈与精确实例接续

### 156.1 目标、执行与旧资产复用

**让外部调用者在同一多对象应用中，明确选择已接受实例，通过一次 scoped 读回获得该 owner 的草稿、校验原因、Apply资格及版本，再通过已有业务入口修正与提交。** 同时恢复 r62 编译式多行组件的合法事件兼容；不新增业务状态或另造给模型使用的表单。

原执行线程 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max 持续负责实现、自验和整包交付；可按实际需求使用 gpt-6.1-sol、gpt-6.1-terra、gpt-6-luna 原生子代理，数量与档位自定。以宿主实际可用型号为准，不为调度停工或擅自换成未授权顾问。子代理回实际父代理；交付与实质升级只回本指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），不得发旧指导。不逐补丁请示。

先读 AGENTS、ACTIVE E、§155–156；按 technical-judgment 核当前责任与方案，应用消费部分按 cjgui-app-dev 识别实际依赖。基线仍为 r62 SDK `e62b283b3a63d2f40049ba47725b1d810d0c6483703075fd6d22160c9ccc61cc`，复用 Recovery SDK 的 Rules 普通构建目录。共同层已有 `CjguiGeneratedUiFormFeedback`、通用 region 的 FORM_STATE/FIELD/ACTION_STATE 编码、accepted instance 目录和 typed form_state 解析；Rules 已有单锁 `formStateForRecord` 与 `formFeedback`。接通这些入口，替换 Rules 的手工 legacy 编码；不迁移整个消费者到另一套 holder，不增 RPC、schema、agent服务或 GUI运行时依赖。遇真正新通用机制或归属不明再按导航查本地参考，不为既有编码抽取重复咨询。

实修前查询并原子认领三项：兼容 `c5eed9e0f628492f9b22877af8a5929c`、富反馈 `7c903b20662043e19747fbc99b8977f8`、OWNER歧义 `3e120772c48f4fc5b1d307a6eeb76b53`。后两项下发时均 unclaimed/失败0。遵守真实写集与已有并行责任，不把不同根因硬链成同一修复。H/W/L继续各自任务；只同步必要delta，不整树覆盖冻结包。

### 156.2 兼容修正与共同反馈编码

先用现有公开 compiled composite factory 挂载合法多行 TEXT field 的最小反例验证 r62 拒绝路径。只让真实 runtime template 的 presentation 约束 runtimeTextNodeKind，或显式区分有声明与旧占位；保编译式工厂原有 node/semantic、field/writer、owner、资源和权限审计。配对核 runtime definition 同键换种类后的旧事件仍拒绝且业务不变。不要删除所有类型检查；不重做 r62 两行存盘/任务板启动整链。

抽取/复用 `composable_ui_generated_region.cj` 现有反馈编码，Rules 从**当前已接受实例确定的原 owner**获取一次同锁快照并编码。版本、草稿、生效值、校验、可用性、原因必须来自该快照；保无反馈 provider 的旧读法和 unknown/不一致语义。不得让任意 instance key 的 provider 回退到当前选中记录；移除、重绑或旧对象读回按原accepted身份与授权边界拒绝，不静默改目标。

作用域边界必须同时保住：

- FORM_STATE 中只携带同一记录 owner/版本的字段与动作资格。Rules 的布局动作属于规则集 owner，继续在原目录/操作入口表达，不把它们塞进记录表单、改目标或放宽 typed parser 的一致性检查。抽取的共同编码须允许如实限定动作范围。
- scoped 焦点/选区不能仅按 fieldId 扫整个场景。用精确 accepted 实例、owner 和实际 node/semantic 身份判断；B 的 notes 有焦点时 A 的同名字段不能报 FOCUS 1。保留 Rules 原有手写区焦点真值；工具/窗口无法判定时如实 unknown。
- 实际写入仍走已有字段/业务操作和原版本检查，Apply 只能提交该对象自己的草稿；不以表单读回代替写入授权，不直接改 owner 绕过公开链。

### 156.3 明确 OWNER 歧义与实例发现

复用 holder 的已接受绑定映射，按**不同实例 key**区分 OWNER 匹配 0/1/多个，不能把同一 composite 的多个字段误算多个实例。保持多实例 OWNER 保守拒绝；在现有 ERROR envelope 中给出可区分的 `ambiguous_owner`（或与现有原因命名一致的等价码），0项仍为 unknown_owner，单项沿原结果。先授权再解析映射，不通过拼接/反解析公开文本猜歧义，不自动选第一个，也不回落当前选中记录。只增加既有原因与 typed client 对应识别，不升级协议。

客户端/现有示例通过公开 GeneratedInstances 找到同 owner 的候选 key，由调用者明确选 INSTANCE 后继续；文档给一个普通 Rules 用法。旧客户端须能安全保留未知原因，不误当成功。只有服务端原因和实际发现/接续均满足原反馈期望，才能提交关闭 `3e120772…`；若仅完成客户端提示而服务端仍混为 unknown_owner，须保留未修范围，不换名收口。

### 156.4 一条正常连续链与集中交付

相关改动汇合后只建同源正常候选，复用短私有两记录文件和既有公开附加实例路径：

1. 同窗让 B 对应两个已接受实例。公开 OWNER 读明确返回歧义；目录找到两个真实 key，显式选择 B 的一个 INSTANCE。定向覆盖0/1/多个匹配及旧 key/无授权边界，不扩成全平台矩阵。
2. 人在正常 B 控件留下一个无效草稿并保持焦点。外部客户端一次 scoped form_state 读取同一 B owner 的草稿、确切拒绝原因、CAN_APPLY=false 与相关版本。A 同名字段焦点不串、A草稿/生效值不变；窗口反馈和公开读回一致。
3. 客户端依据该版本走已有公开字段操作修正 B，读回 CAN_APPLY=true，调用既有 Apply 一次。核返回/版本、B实际生效值与窗口对应，A及非目标字段保持。无效提交不能偷偷写入，旧版本请求按原契约拒绝。保留请求/响应原文、实际工具与业务前后值，不能用 stdout 或直接调用测试 owner 冒充。
4. 一次正常关闭/清理即可；r62多行保存和启动、r60文档关闭的原版本证据复用，不因为抽编码重新跑所有旧链。共同编码的旧单owner/无feedback路径做受影响定向回归；compiled factory修正配对反例、typed新原因/富反馈解析、相关构建与diff/声明检查按风险完成。CodeGraph覆盖不足用实际源码和反例补，不当零影响。

精确记录输入源码/SDK导出/普通签名闭包、公开请求和测量范围；SDK只补本包delta，复用已保存的r62原件与必要源码快照。新增公共helper若需要则维持EXPERIMENTAL与旧签名兼容，给实际消费样例，检查共享消费者影响。开发只提交 pending_review，由本指导独立复核；最终报告先写新增可复用能力、实际解决的问题与剩余边界，不以测试数代替交付。

遵守 [AGENTS产物容量与收尾](../../AGENTS.md#artifact-space-budget)：先记本线输出边界与可用空间，高写盘前重查，新增保留默认≤10GiB、峰值后至少20GiB；每消费者一个复用构建目录，当前候选与最近可用交付之外只保必要原失败/源码/日志，不按轮号复制完整SDK。实际脚本落实成功/失败/取消收尾，删除前核自有路径、进程和证据归属。集中报告本轮新增/保留/实际释放量、剩余空间及在用路径。无新风险不重跑已通过矩阵；普通修复自行推进，根因不明或反复低收益时按AGENTS集中升级，独立工作继续。

<a id="rules-scoped-feedback-r63"></a>
## 157. r63 Rules 公开表单反馈与精确实例接续（2026-11-18）

Rules 复用共同 FORM_STATE、FIELD、ACTION_STATE 编码与单锁记录快照。公开读从当前已接受实例确认 owner，同记录草稿、已生效值、版本及 Apply 资格一起读回。布局动作留在原规则集目录。INSTANCE 焦点按实际接受控件，手写焦点仍由未限定及唯一 OWNER 读反映。授权后的 OWNER 按不同键区分零、一、多个，现有 ERROR 报 `ambiguous_owner`，目录由调用者明确选键。旧 r62 Python 实回包保留该新原因并拒绝。[交付及公开用法](../../work/prototype-public-observation-20261114/r63-rules-scoped-feedback/README.md)

正常签名同窗给 B 附上第二接受实例，实际发现 `retentionEdit` 和 `rule2`。真实 Delete 清 B 名称，单次 scoped 读得空草稿、`rule_label_required`、CAN_APPLY 0，原 B 生效值仍在，A 与 B 另一实例焦点为 0。旧版本拒绝，外部经既有 writer 修正后一次 Apply，实际 B 与窗口对应，A 和非目标字段逐项比对。私有业务更改通过普通菜单放弃，关闭菜单后布局守卫结算并 exit 0 自清。早期 AX 空值及活动菜单阻挡关闭原件保留。[连续原件](../../work/prototype-public-observation-20261114/r63-rules-scoped-feedback/rules/continuity/chain.jsonl)

冻结 r62 复现已接受 compiled multiline 的合法 TEXT_CHANGED 被拒。修正后原 owner 一次写入，运行时同键换类型仍拒绝旧事件，旧单行与无反馈读也通过。7 项 Cangjie、53 项 Python，完整 SDK `f8ce4049…`、Rules CDHash `c60ab1e5…`。三项反馈 `c5eed9e0…`、`7c903b20…`、`3e120772…` 待指导独立复核，失败计数 0。实际运行限本次 macOS 单窗，targeted 多窗口及其他平台待验。[原件复算](../../work/prototype-public-observation-20261114/r63-rules-scoped-feedback/identity/verified.json) · [反馈](../../work/prototype-public-observation-20261114/r63-rules-scoped-feedback/feedback/readback.json)

<a id="rules-scoped-r63-review"></a>
## 158. r63 两项批准，校验表达补正（2026-11-18）

`c5eed9e0f628492f9b22877af8a5929c` compiled多行兼容已completed，review `f312d33fa952412797f912c82933a143`、gen1/失败0；`3e120772c48f4fc5b1d307a6eeb76b53` OWNER歧义已completed，review `c366d7900e8d4ace81c51a575d86eb84`、gen2/失败0。指导独立核264冻结原件、四份源码归档469/477/502/502项、10项delta、SDK摘要与普通签名闭包。正常Rules单窗的明确INSTANCE、真实Delete、旧版本拒绝、修正、一次公开Apply及A保持/退出自清成立。旧客户端解析实际rich回包并保留ambiguous_owner原因；其他平台和targeted多窗未验。

富反馈 `7c903b20662043e19747fbc99b8977f8` 退rework，review `1a9ff2d4b6f940079fad4147443f4b5c`、失败1。实际空label未Apply时，owner已算得CAN_APPLY=false及rule_label_required，但共同编码因“尚未显示字段错误”而报告VALIDATION_STATE valid。UI错误展示时机本身是原设计，修共同公开表达，不能提前发布UI错误凑绿。其余scoped事实和原操作链保留，不重跑整包。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/rules-scoped-r63/REVIEW.md) · [原始语义反例](../../work/prototype-host-workspace-20261110/guidance-review-20261118/rules-scoped-r63/validation-counterexample.json)

另将正常链暴露的旧Rules成功回执问题记录为 `215d3852b661475682f64be4e5216180`：实际编辑2→3、Apply3→4，RESULT却分别BEFORE3/AFTER3、BEFORE4/AFTER4。owner在变更后调用accepted helper，该helper把当前版本填两端；r62冻结owner源码与当前SHA完全相同。此为既有消费者回执缺陷，不撤销由FORM_STATE证明的业务版本轨迹，不计作本轮新增框架回归。[反例与源身份](../../work/prototype-host-workspace-20261110/guidance-review-20261118/rules-scoped-r63/receipt-version-counterexample.json)

整体取舍：共享布局、字段owner及正常人机操作已可连续消费；接下来把设计结果交付为普通独立应用，比继续追菜单驱动、位置采样或再跑跨窗矩阵更直接推进快速原型能力。下一包以可选包内只读UI文档作为无参默认布局，复用r57已存布局、DS50/r48/r51文档事务与r40普通资源分发，补正上述准确性；不恢复H4。

<a id="bundled-default-ui-next"></a>
## 159. 下一完整包：把设计好的界面交付为普通应用

### 159.1 目标、执行与现有能力

**开发者能把已接受并保存的运行时布局作为普通macOS应用的默认界面打包。下一位用户从搬迁后的签名.app无参启动即可使用该布局和原业务操作，不需额外界面文件或开启外部协作。** 继续减少UI迭代后的接线与恢复成本，让手写/生成/混合界面沿同一owner成为可交付应用，而非只在开发会话可用。

原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max负责完整包。用户授权按需使用gpt-6.1-sol、gpt-6.1-terra、gpt-6-luna原生子代理，数量与档位自定，按宿主可用能力执行；不擅自替换为其他顾问。子代理回父，整包与实质升级只回指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），不回旧指导、不逐小补丁请示。

先读AGENTS、ACTIVE E、§158–159，按technical-judgment核关键取舍；消费部分按cjgui-app-dev识别依赖。基线SDK `f8ce404911e13dc4dabb7cb2dc3d4fecbb1475e0c983066b3b19f42711d127bd`。沿既有Recovery SDK必要delta更新并保r63冻结原件，创建/复用一个包外含空格的普通mixed-form应用目录，不复制整套SDK。复用：

- `templates/macos_application/mixed_form` 已在正常业务页挂同一generated region；默认手写不需要连接。但当前 `--ui-document` 会请求协作、等connection才载入，不能直接把该CLI路径用于无参发布。
- `CjguiUiDocumentSession` 已负责解码、候选票据、接受摘要、dirty/保存历史及拒绝。当前startup接受会把path关联成保存目标；包内签名资源须作为只读初始来源，不能成为工作文件。优先在现有会话增加最小明确语义，不复制文档状态机。
- `run_macos_application.sh` 已保项目资源相对路径、构建临时bundle并签名；`styled_text.cj` 已从可执行文件相对的Resources/assets读取资源。沿该打包/定位路径接入，改动确有需要才动构建器，不加新发布工具。
- [r57已保存的模型布局](../../work/prototype-public-observation-20261114/r57-reversible-layout-safe-close/files/print-layout.cjgui-ui)可直接作为首个布局资产。先核它与当前mixed-form目录相容；需调整时用已有公开编辑/文档导出，不把新布局手抄为另一套默认Cangjie树。DS50/r48/r51的外部文件与工作会话、r40搬迁资源证据按原范围复用；本包新增的是无参、无自动协作、只读包内默认。

### 159.2 必要准确性修正

先读统一反馈并按现行状态接续 `7c903b20662043e19747fbc99b8977f8`、原子认领 `215d3852b661475682f64be4e5216180`。前者计1次真实未完整修复，原失败历史不清零；后者为新记录的旧消费者缺陷，不冒充本轮新框架回归。

表单编码不能从validationError为空推导valid。原owner已有同锁无副作用的字段/Apply判断与独立错误展示时机；公开字段若有同版本已评估事实，就如实编码；没有该事实则保现有unknown，不能猜有效。若需补共同投影的可选已知状态，保持旧构造/签名兼容和无反馈路径；不要求应用重做验证、不给Rules硬编码特判、不在读取时触发Apply或改变UI报错时机。保CAN_APPLY和ACTION_STATE原因、owner/版本一致性及typed严格检查。r63原件已是实际RED；补空名称未Apply、实际拒绝不改生效值、修正后无残留的定向证据即可。

成功回执在真实变更前捕获owner全局版本，after使用真实变更后值；核accepted helper的实际调用者及现有split-size先取before的先例。保持already_at_target、拒绝、幂等重放的原语义，不在transport机械减一或伪造增量。正常Rules短补链将上述两项一起验证：空名称未Apply→拒绝无写→正确版本修正→Apply，读回核BEFORE/AFTER与相邻owner状态。复用r63已验的实例发现、手写/生成焦点和退出，不重跑歧义/多行/启动矩阵。两项不阻塞独立的包内布局接入工作。

### 159.3 可选包内默认布局

在现有mixed-form模板公开一个可选应用布局资源的普通用法，例如 `assets/default.cjgui-ui`，通过既有资源配置随.app打包。未选择该功能的项目保持既有默认行为；不要要求所有旧应用新增文件。只面向兼容当前业务catalog的现有UI文档格式，不新增可执行代码、跨应用owner自动重绑或资源全量迁移。

启动从bundle资源定位该文档，与cwd、仓库及SDK绝对路径解耦；不借用外部协作socket来完成本地载入。沿原scene空闲边界、解码/目录校验、真实候选票据、提交与接受流程运行一次；只有真实接受才作为干净初始布局。保候选失败原因及默认可用界面，不用sleep/重投/更高版本冒充原票据接受。加载本地发布资源不申请外部连接、授权或写业务owner。

**载入来源与保存关联分开。** 包内布局只读，不能成为session save/保存退出的目标，也不能因采用初始布局就产生未保存提示。其后编辑、保存/另存、撤销或关闭沿原工作区；无可写路径时走原选择/另存流程，不能默默写回.app或另造隐式持久层。显式 `--ui-document`、已有work-session恢复优先于默认种子，不得重复提交两个启动候选或覆写用户会话；这些路径继续按原授权/保存语义，定向核优先级即可。无资源、坏/不相容文档、原候选拒绝须如实区分，不能声称布局已载入。

框架层只补“只读初始来源/不关联保存”确实缺失的共同语义；bundle定位留在现有平台宿主/模板窄接入。保业务数据、草稿、提交和焦点各自原owner；UI文档不夹带运行凭据、临时endpoint或业务草稿。相关native/runtime_state不因接入资源顺手扩写；H/W/L共同源码若重叠先协调，不整树同步各平台快照。

### 159.4 正常交付与验证边界

汇合后用同源正常SDK，在包外已有模板放入已保存布局，构建一次普通签名.app；复用正常目录，测试隔离且同cjpm target串行。把交付包移动到含空格私有路径，从空cwd无 `--ui-document`/协作参数启动（LaunchServices普通打开或等价普通入口，记录实际方式）。

1. 核真实原文档摘要、实际接受票据/结构、可见控件与正常业务入口。启动阶段没有协作descriptor/socket；不能仅凭READY日志说未开放。采用种子后是干净基线、无保存路径，资产字节和签名保持。
2. 人在可见生成控件编辑并Apply一次，原owner及手写投影对应；然后通过既有显式“开启协作”入口授权，公开读回同一业务对象和已接受布局。不得为验收预先加启动协作参数。
3. 在同一窗做一次小布局修改并通过原另存入口保存到私有包外路径（若普通Save会引导该入口，按实际操作），读回文档与当前接受结构对应。由真实接受的布局→新工作文件证明包内来源没有成为保存目标；不能绕过session直接拷贝文件代替保存。无需另建新应用或循环冷重开；现有r57/r60关闭语义按影响范围复用。
4. 正常退出，应用端点/进程按准确身份自清；包内UI资源哈希及codesign仍通过。一个坏/不相容资源的定向反例证明具名拒绝与原界面保留，另核显式文档/会话优先级和缺省不启用路径；不为这些小分支各开完整GUI/安装矩阵。

记录实际源、SDK、构建闭包、包内资源与普通签名、运行PID/端点、操作及原始结果；区分脚本客户端与真实模型，不要求重做r57真实模型首用。测量本包编译/重启/公开请求和必要启动成本，不能宣称未测普遍提速。公共helper维持EXPERIMENTAL、旧签名兼容、实际消费示例和声明/影响检查，相关代码定向测试及build --skip-script按风险完成。SDK导出只含所需delta，原导出数量可随明确的新资源变化，不为凑旧682强删新资产。

本包范围是macOS本机普通独立bundle；不包括公证/商店、安装器、任意应用迁移、多平台和H4。跨窗反馈、任务板完整拖放、旧性能/Home、系统IME/VoiceOver仍按旧边界，不把新成功当全框架完成。开发只交pending_review，整包交新指导复核。

遵守[AGENTS产物容量与收尾](../../AGENTS.md#artifact-space-budget)：开工记录本线输出、宿主余量和预计峰值，写盘前重查；新增保留默认≤10GiB、峰值后至少20GiB。每消费者一个复用构建目录，完整包保当前与最近可用交付，必要源码/失败原件单独保留；搬迁只保一个实际包和准确路径，不按轮号复制完整SDK。实际驱动落实成功/失败/取消收尾，删除前核自有路径、进程与保全证据。集中报告新增/保留/实际释放、剩余空间及在用路径。普通修复自主完成，反复低收益或重大根因风险按AGENTS集中升级，独立工作继续，不逐文件停工。

<a id="bundled-default-ui-r64"></a>
## 160. r64 普通应用包内默认界面与 Rules 准确性（2026-11-18）

Mixed Form 选择性打包 r57 已保存界面文档。搬迁后的签名 bundle 从空工作目录无参启动，票据 1 接受原布局 v1，`associated=false unsaved=false`，按 PID 查无协作 descriptor/socket。系统键修改生成卡片 A，点击一次 Apply，手写值对应。随后显式开启协作，公开读回 owner 6301 的「资料 Ax」和原票据。小布局改为 v2 后从原工作区另存到包外，实际文档与接受结构吻合。正常退出自清，包内资源和签名复验通过。初次路径 `type` 未投递，最终使用同一界面路径框的 AXValue。源路径保护、坏资源及显式文档/会话优先级均有定向证据。[交付](../../work/prototype-public-observation-20261114/r64-bundled-default-ui/README.md) · [窗口与公开原件](../../work/prototype-public-observation-20261114/r64-bundled-default-ui/mixed/continuity/chain.jsonl)

Rules 从原同锁评估公开真实字段状态，UI 错误沿原时机显示。正常 B 空名称在 v2 报 `invalid` 与 `rule_label_required`，无效 Apply 拒绝且生效值保持，v3 发布界面错误。修正后的成功回执 3→4，Apply 4→5，与邻接 owner 版本对应，A 逐项比对，正常退出。两项 `7c903b20…` gen3/失败1、`215d3852…` gen1/失败0 待独立复核。[Rules 短链](../../work/prototype-public-observation-20261114/r64-bundled-default-ui/rules/accuracy/chain.jsonl) · [反馈](../../work/prototype-public-observation-20261114/r64-bundled-default-ui/feedback/readback.json)

SDK `da0a2396…`（682/654），Mixed Form CDHash `244a755a…`，Rules CDHash `edba660a…`。两次普通构建各启动一次，74 项 Cangjie 与 88 项 Python 通过，新增留存约 169 MiB、实测回收约 1295 MiB。保留失败原件和已归档构建输入。运行范围为 macOS 本机单窗签名消费者，待指导独立复核。[身份复算](../../work/prototype-public-observation-20261114/r64-bundled-default-ui/identity/verified.json)

<a id="bundled-default-r64-review"></a>
## 161. r64 默认发布布局与字段评估批准（2026-11-18）

搬迁签名Mixed Form从空cwd无参启动包内可执行文件，原r57布局票据1真实接受、干净且无保存关联；两次实查无协作端点，系统键与一次生成Apply、显式协作读同owner、布局v2与原入口包外另存、正常退出及包内资源/签名不变均成立。此为普通无参启动，不改写成Finder双击实测。新能力按macOS本机范围批准。字段反馈 `7c903b20662043e19747fbc99b8977f8` 已completed，review `3b11260555bd4b4eb373e1dae7174ee0`、gen3/失败累计1：同版本评估与UI已发布错误分离，Rules实际空名称/拒绝/修正及Mixed两生产者成立，缺事实保unknown。

指导独立复算285冻结文件、9份测试源归档、13项delta、682/654 SDK摘要及两普通构建/签名闭包；Mixed已退役构建输入用保留归档核对，结果与退役前一致。74项Cangjie和88项Python原结果成立。运行证据限两次macOS单窗；其他平台、IME/VoiceOver、公证和targeted多窗不扩判。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/bundled-default-r64/REVIEW.md)

回执 `215d3852b661475682f64be4e5216180` 退rework，review `daf110820a3a4cdb990f9cf477a74f13`、失败1。成功3→4及4→5保留通过；无效Apply虽未写生效业务值，却发布UI错误使v2→v3，回执仍报3→3。原owner分支已捕获before但没交给rejected helper；只补此变更分支，保业务拒绝、错误发布时间及无变化拒绝语义，不重跑整包。[实际反例](../../work/prototype-host-workspace-20261110/guidance-review-20261118/bundled-default-r64/invalid-apply-version-counterexample.json)

下一包选择公共窗口绑定的系统文件选择，并接普通共享文档“浏览并打开”。当前该应用只能消费预置路径队列、最近文件或空白，缺少人从正常窗口选实际文件的日常入口；现有owner/文件绑定/保存已可复用。优先该可定位缺口，不把r64路径输入工具限制误判产品缺陷，不开启宽性能验证；r54/55旧采样及H4暂停保留。Save As面板另有覆盖目标语义，本包不顺带扩展。

<a id="window-file-choice-next"></a>
## 162. 下一完整包：窗口绑定的系统选文件与普通文档打开

### 162.1 目标、执行与复用

**人在普通共享文档窗口点击“浏览并打开”，通过系统面板选择一个此前未预置的本地文件，随后由原文档owner负责显示、编辑、保存及已授权公开读回。** 框架交付可复用的macOS单文件选择能力；业务文件读取、编码支持与保存仍属既有文档模块，不让应用再造一套原生面板状态机。

原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max持续负责实现、自验和整包。用户授权按需用gpt-6.1-sol、gpt-6.1-terra、gpt-6-luna原生子代理，数量/档位自定，按宿主可用能力运行；子代理回实际父代理。整包/实质升级只回新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），不回旧指导、不逐补丁停工。

先读AGENTS、ACTIVE E、§161–162，按technical-judgment核方案与当前写集；消费部分按cjgui-app-dev识别实际依赖。基线SDK `da0a23965d787371737bb1c6c3dc1800cdc9ea62ad6fcf7d22a3e4c12f436ac9`，沿Recovery SDK和已有shared_document普通构建目录复用。保r64搬迁包及必要原件，不复制新整套SDK。源码/public ABI/native变更先做实际影响检查，图覆盖不足用直接源码、链接和行为补；H/W/L重叠先协调，不整树覆盖快照。

现有入口与取舍：

- `CjguiComposableUiWindow.chooseDirectoryResult` 和macOS `CjguiChooseDirectoryOnMain`已有Selected/Cancelled/Failure边界、窗口身份与路径运输，但旧实现同步runModal会等待主线程/owner；**保旧目录接口，本包不迁移它**。旧Rules私有NSOpenPanel/NSSavePanel只能作实现先例，不把私有应用桥直接作为新公共能力。
- `native/cjgui_internal_renderer.m`已管理真实session、主线程派发、窗口销毁及owner唤醒。新入口复用这些责任，使用AppKit父窗sheet与一次性completion，结果交原owner回合处理，不把Cangjie业务回调直接塞进任意native线程。
- 本地只读参考 `/Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/ZED/zed/crates/gpui_macos/src/platform.rs` 的prompt_for_paths主线程异步面板/一次性完成；Linux目录请求、窗口代次及关闭取消原件见 [L目录接续](2026-11-15-linux-directory-project-continuation.md)。学其机制与反例，不引入任何外部GUI依赖，不机械复制其平台实现。
- `examples/shared_document_window_app/src/main.cj::performOpen/openNextDocument`、`shared_text_document_workspace.cj::openDocumentFromFileFromHuman`及`shared_text_document_file.cj`已负责真实文件owner和普通保存。接通该路径；现有预授权队列/空白文档入口保留，不把普通Open改成只认调试参数。

### 162.2 先窄补拒绝回执

按实时状态接续 `215d3852b661475682f64be4e5216180`（rework/失败1）。r64原件已是实际RED；无效Apply发布错误时用分支已捕获versionBefore和递增后的versionValue返回 `applied=false`，不改变业务未提交、原错误展示或版本推进。未变状态的冲突/未知目标等拒绝仍前后相同，成功/no-op/幂等重放保已验语义。核同helper是否还有“先变状态再填current,current”的同类直接调用，按现有调用范围修，不能机械减一。

补一个精确分支断言和一条短公开拒绝前后读回即可，生效值保持且RESULT 2→3与相邻FORM_STATE吻合。可复用普通Rules候选/既有驱动，不重开完整Rules、包内布局或多行矩阵；新文件选择工作独立推进。

### 162.3 异步、窗口寿命与公共边界

新公共能力只选一个现有本地文件，返回明确的pending/选中/取消/失败结果，并有可解释的一次性消费边界。沿现有命名与EXPERIMENTAL稳定性、owner轮转和窗口接口设计，不预设新通用调度器或自定义文件浏览器。native对象与指针不能外泄到公共API；字符串/结果的复制、归属、容量和释放按原窄FFI方式解释并验证。

面板在主线程绑定真实父窗；发起后立即让出owner回合，不能用runModal、阻塞dispatch等待、轮询sleep或重试重开来伪装异步。一次请求仅有一次终结；同窗尚有面板时具名busy或沿既有受控规则拒绝第二次，不叠加孤立面板。成功完成、取消、失败均唤醒原owner并及时释放本请求资源；父窗/应用退役时取消并使旧完成失效，迟到callback不能在新窗口/复用session或已关闭owner上开文档。按窗口代次/请求身份核对，不只按路径或裸指针。窗口本身仍沿既有关闭/未保存守卫决定能否退役。

不承诺未实现平台支持。新增共同声明/FFI若影响其他平台编译，沿现有平台门控或具名unsupported边界保持兼容；必要窄适配与当前线协调，不擅自构建/发布H/W/L整包。公共选文件与原目录接口分别标范围，不因一个新入口开启目录/多选/Save As/格式转换全套。

### 162.4 普通文档接入与权限

共享文档窗口增加清楚的“浏览并打开”人端入口，复用原命令/语义组件。成功选中路径交原工作区创建/选中准确的文档owner和文件绑定；取消、失败及迟到结果不创建空文档、不切换原选择或更改原正文/版本。面板结果不是文件已读成功，读取/编码/文件不存在等失败由原文件绑定具名反馈，不能先创建一个空成功对象掩盖失败。

这条新选择路径用 `createIfMissing=false`；现有明确新建/预授权路径的创建语义不改。沿已有有界UTF-8读取、支持限制和原子保存，不因面板能选任意文件就无界载入或把不支持文件截成一部分冒充完成。限制归消费者，必要提示说明实际可读范围；不借本包缩小旧大文件验收负载。不要自造通用导入框架、最近文件库或新的持久层。

公开OPEN_DOCUMENT继续只消费应用已授权队列，不接受任意外部路径、不让模型命令偷偷弹文件选择或取得新文件权限。人选中文档是否加入外部资源范围，沿现有有效协作授权；无协作时保持本地，显式开启后按原策略公开。不能因为本包增加人端浏览而扩大外部连接权限。

### 162.5 一条正常链与必要反例

汇合后由同源SDK正常签名shared_document应用完成一次连续链，使用本任务私有含空格和中文路径的短UTF-8文件，提前保原字节与预期输入。原用户窗口和文件不动。

1. 从正常窗口打开真实系统面板并取消。确认原文档数、选中owner、正文/版本不变，面板和请求已退役，键盘能回原窗口。
2. 再打开面板，通过普通系统控件选择私有文件；记录真实面板动作、所选路径、原文件字节、创建的owner和文件绑定。窗口显示与原文一致；不能用CLI --open-extra或直接后台改队列替代这次选择。
3. 在新文档中用真实系统输入修改短Unicode文本，经原Save写回；独立读磁盘得到精确预期字节。按既有显式协作入口读取同一owner与版本，旧对象/其他文档保持。记录实际授权先后，不以无效授权重试刷绿。
4. 正常关闭与本任务资源清理，保存文件保留证据，端点/请求/面板无遗留。新增的native窗口关联按影响范围核关闭，无新风险不重复r60全守卫或r64整包。

针对性补：未就绪/不支持平台具名结果、同窗重入、取消无业务写、无效/超界读取拒绝、父窗退役后的迟到完成只结算一次且不创建文档。生命周期是本包主要风险，须有真实native回调/关闭路径证据；可用一个隔离自有窗口或已有探针，不用伪造返回值当系统面板成功。核面板等待期间owner仍能处理已有轻量工作/唤醒，保一次有区分力的结果，不新增常驻采样循环或宽性能专项。

按AGENTS完成相关Cangjie/native定向测试、普通build --skip-script、公共声明/禁止行为扫描和diff检查。记录源码/SDK/native库与正常包实际闭包、PID/请求身份、操作原件、实测调用/构建/重启及等待成本；代码存在、模拟反例、真实native和正常窗口分别标清。开发只交pending_review，由本指导独立复核。H4暂停、旧性能/Home、IME/VoiceOver及其他平台未验边界保留。

遵守[产物容量与收尾](../../AGENTS.md#artifact-space-budget)：开工记录输出边界/宿主余量与native重建预计峰值，高写盘前重查，新增保留默认≤10GiB、峰后至少20GiB。每消费者一个复用构建目录，当前候选与最近可用包之外只保必要源码/失败原件。实际驱动落实成功/失败/取消清理，核自有路径、打开文件、进程/面板归属后才退役；不清用户文件或别线产物，不递归带旧target导出。集中报告新增/保留/实际释放、剩余空间和在用输出路径。普通问题自主推进；系统性生命周期风险或反复低收益才集中升级，其余独立工作继续。

<a id="window-file-choice-r65"></a>
## 163. r65 macOS 窗口选文件与 Rules 拒绝回执（2026-11-18）

共享文档正常签名应用在同一窗 PID 43426 / w-38020 实测系统面板取消、中文空格路径打开、真实系统键入和原保存。磁盘 38 字节与独立预期一致，显式重新允许协作后同 owner 7200 v1 读回。原 7101/7102 的正文和版本保持，公开传路径拒绝且资源不变，进程正常退出并清理两次协作端点。新浏览使用 8 MiB 有界 UTF-8 文件绑定。窗口打开沿现有权限，系统面板等待通过原 owner 唤醒继续处理工作。[交付](../../work/prototype-public-observation-20261114/r65-window-file-choice/README.md) · [连续原件](../../work/prototype-public-observation-20261114/r65-window-file-choice/document/continuity/chain.jsonl)

原生同源探针 24 项断言通过。父窗 sheet、owner 立即返回、同窗 busy、取消一次消费、退役撤销及受控延迟实际 AppKit 回调通过。同槽新代次保留自己的等待请求。Rules 原错误发布分支修为实际拒绝 2→3，保持 `applied=false` 与生效值。反馈 `215d3852…` gen2、失败累计1、submission `9d7b2b9e…` 待独立复核。[原生原件](../../work/prototype-public-observation-20261114/r65-window-file-choice/tests/file-choice-probe-idle.log) · [回执](../../work/prototype-public-observation-20261114/r65-window-file-choice/feedback/readback.json)

SDK `f7d694d8…`（682/654），正常共享文档与 Rules 各完成一次构建和一次实测启动。7 项 Cangjie 定向测试通过。新增净留存约 118.29 MiB，实际回收约 74.63 MiB。运行范围为 macOS 本机，其他平台和系统 IME/VoiceOver 未验，H4 继续暂停。[构建身份](../../work/prototype-public-observation-20261114/r65-window-file-choice/identity/verified.json) · [空间账](../../work/prototype-public-observation-20261114/r65-window-file-choice/disk.json)

<a id="window-file-choice-r65-review"></a>
## 164. r65 窗口选文件与拒绝回执独立批准（2026-11-18）

指导复算158个冻结文件、1451项归档输入、10项源码差量及682/654 SDK、两正常构建/native/签名闭包，结果与交付一致。普通同窗实际Cancel、中文空格路径选件、HID输入、原Save的38字节与独立预期/公开owner7200 v1对应；原7101/7102保持。公开OPEN_DOCUMENT任意路径拒绝、工作区不变，退出和两代端点自清成立。AXOpen的非零系统码依实际面板退出和文件状态判定，原失败工具动作与资源解析纠正保留，不当成产品失败。新能力按macOS本机单文件范围批准。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/file-choice-r65/REVIEW.md)

真实AppKit探针24项验证同窗busy、owner无上限等待的工作唤醒、一次消费、父窗销毁与延迟旧completion在同槽新代次的隔离；探针与普通文档renderer同源。7项Cangjie定向通过，编译失败型RED不冒充行为反例。非Mac仅有源码门控，其他平台/IME/VoiceOver与旧性能范围不扩判。

回执 `215d3852b661475682f64be4e5216180` 已completed，review `428bbc07e6d34490a4e0b6a8cf1d33e9`，gen2、累计失败1保留。实际无效Apply的RESULT与FORM_STATE均2→3，APPLIED=false、生效版0及原值不变，原UI错误发布时间保留。r64成功分支与本轮拒绝分支合并构成原缺陷收口，不再单列返工。[实际协议与磁盘复算](../../work/prototype-host-workspace-20261110/guidance-review-20261118/file-choice-r65/normal-chain-audit.json)

下一包优先普通新建文档首次保存。现有窗口能新建、编辑内存文档，但原Save在无绑定时拒绝；关闭只能取消回去或放弃。r64界面文档已有可用另存，优先把普通正文从创建贯通到持久保存，再考虑其他便利入口；H4保持暂停，无证据不重开性能或多窗矩阵。

<a id="first-document-save-next"></a>
## 165. 下一完整包：普通新建文档的首次保存

### 165.1 目标与执行

**人在普通共享文档窗口新建并编辑一份文档，点击原Save，经系统保存面板选择新路径；保存成功后仍由原文档owner继续编辑、普通保存与已授权读回。** 框架新增可复用的窗口异步保存目标选择，文档模块补可靠的首次保存及文件关联。目标是把正常创作留在磁盘上，面板选中路径本身不算保存成功。

原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max持续负责整包；用户授权按宿主实际可用能力委派gpt-6.1-sol、gpt-6.1-terra、Luna子代理，数量和档位按需，明确写集并串行协调同target构建。子代理回实际父代理，整包与实质升级只回指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），不回旧指导。先核AGENTS、ACTIVE E、本节和实际写集；应用消费用cjgui-app-dev，方案沿technical-judgment。已批准r65无待修阻断，不重做其整包。

基线SDK `f7d694d883e4ecae71cadb381cbbf5db0900d62a033c503e9f7ae14e42a298cc`；复用Recovery SDK及原shared_document构建目录。公共/native/工作区变更先核影响和H/W/L共同写集，图覆盖不足用源码/闭包补；不整树覆盖平台副本。

### 165.2 复用与能力边界

- `CjguiComposableUiWindow.beginFileChoice`、`runtime_renderer_session.cj`及macOS native请求槽已具备父窗代次、请求号、主线程异步sheet、owner唤醒、结果运输和取消退役。新保存目标选择沿同一机制，保持旧Open接口兼容；同窗Open与Save不能各自叠孤立面板。公共值保EXPERIMENTAL/additive_only，不泄露native对象或指针。
- 保存面板使用NSSavePanel，名称建议和最终路径按有界复制/FFI归属处理。可按需读本地只读参考 `/Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/ZED/zed/crates/gpui_macos/src/platform.rs::prompt_for_new_path` 的主线程和一次性完成；只借鉴机制，不引入依赖，也不照搬其未复现的系统扩展名workaround。
- `shared_text_document_file.cj::saveWhileClaimedUnlocked` 已具备有界写、跨进程claim、临时文件和新目标不覆盖原子发布；`shared_text_document_workspace.cj::attachFileBindingFromHuman` 已有文档归属及拒绝替换。补首次保存的共同衔接，不能在应用复制另一套文件事务。
- `examples/shared_document_window_app/src/main.cj::saveDocumentFromHuman/controllerBindingFor/controllerPathFor` 已有普通保存和说明文档legacy fallback。新入口给未绑定文档自己的路径与binding；不能把它的内容写入说明文档文件，也不更换原owner。已绑定文档继续沿原Save。

本包只做未关联文档保存到**不存在的新目标**。不扩已绑定改址、通用覆盖授权、界面文档第二消费者、多选、目录接口或其他平台实现。面板和正常状态应清楚说明本次新建文件的范围；已有目标即使被系统面板确认，也须具名拒绝，不能推断允许覆盖。非Mac保持现有平台门控/具名unsupported，运行验收只限Mac。

### 165.3 文档事务与交错

发起时固定documentId及所属窗口请求。选中结果回到原owner回合后，重新确认该文档仍存活、仍可写且未被绑定；当前选中对象切换不能把保存转给别的文档，原对象关闭/退役后不能创建文件或复活它。面板等待期间不持文档锁、不阻owner，也不在AppKit completion执行仓颉业务或文件写入。

沿既有工作区锁/事务边界取得当时真实快照、认领候选binding并调用原有界不覆盖保存，**写入成功后才发布文件关联和保存基线**。先在同一归属下排除关联失败的竞争窗口，不能先attach一个尚未成功的目标再把失败当成已绑定；失败释放本次claim，保原正文、历史、选择和未绑定/脏态，具名解释可重试原因。保存成功保documentId、stream和撤销历史；正文版本不因绑定而重置，工作区关联版本按现有契约推进。若存在快照取得后正文仍可变的通路，保存基线只能对应实际写出快照，不得把后来编辑误标为clean。

新目标在选择后被其他写者创建，仍必须原子拒绝，保持对方字节；继续使用原save_target_exists、save_in_progress与真实I/O失败边界，不用存在性预检查替代不覆盖rename。消费方沿既有8MiB有界策略，超限保原内容，不截断。选择取消、面板失败和busy不改变文档状态，不假报“已保存”。

关闭仍由现有守卫决定，pending不等于保存成功；未绑定文档的提示补充取消返回后可先保存，首次保存按钮不自动变成“保存并退出”。已绑定关闭保存与取消/放弃的原契约按影响保持。人端选路径不新增外部任意路径保存动作；已有协作授权、公开读回和文档资源范围继续沿原策略。

### 165.4 一条正常链与定向验证

同源SDK普通签名共享文档实例，复用本任务私有短Unicode文本与中文空格目标目录，保留用户旧实例。提前独立固定初始输入、继续输入和预期磁盘字节。

1. 从正常窗口新建一份未绑定文档，实际系统输入；记录原documentId、正文版本和未保存状态。原Save打开真实父窗保存sheet，第一次Cancel后正文/owner/版本、未绑定状态保持且没有新文件。
2. 再点原Save，系统面板选择私有不存在的新路径，完成后原owner关联该文件。独立读盘精确对应输入，保存状态与实际基线一致，不靠后台写文件或预置保存参数替代面板。
3. 在同一文档继续真实输入，经原Save写回同一路径；确认没有再索取新目标，字节对应第二份独立预期。沿既有显式协作读同owner及当前版本，原说明/笔记等其他文档保持。干净关闭，面板、请求和端点自清。

定向测试集中回答新增风险：目标在选择后出现时不覆盖且未绑定状态可重试；保存I/O失败不留下错误关联/假clean；请求发起对象与当前选择不同、原owner退役、或期间已绑定时不会错写；成功关联保持原正文版本与历史。明确方案下复用既有测试设施，不为每个小分支开GUI。

native主机制复用r65真AppKit唤醒/代次证据；新增Save模式至少有真实父窗Cancel/Selected及与Open共槽busy的证据，确认统一清理适用。只有新增代码确实改变退役/完成路径才窄补该反例，不重复r65整套探针、Rules链或跨平台矩阵。正常消费者链是最终判据，选中路径/单元测试不能替代磁盘和窗口结果。

按AGENTS完成相关定向测试、普通 `cjpm build --skip-script`、声明/禁止行为扫描与diff检查；交源码/SDK/native/实际编译闭包、签名、PID/请求和原件。记录必要构建、启动及首次保存成本，不宣称未测普遍提速。发现实质新缺陷走统一反馈原子认领，开发只交pending_review，本指导独立复核。H4、其他平台、IME/VoiceOver及旧性能边界保持。

遵守[产物容量与收尾](../../AGENTS.md#artifact-space-budget)：开工核输出边界与预计峰值，高写盘前重查；新增保留默认≤10GiB、峰后宿主至少20GiB。复用一个消费者构建目录，保当前及最近可用包，冻结精确源码/必要失败原件，不复制整套target。实际驱动覆盖成功/失败/取消清理，按准确归属退役自有进程/面板/临时文件；不动用户或别线输出。集中报告新增、保留、实释、余量与在用路径。普通问题自主推进，系统性风险或反复低收益才集中升级，独立工作继续。

<a id="first-document-save-r66"></a>
## 166. r66 普通共享文档首次保存交复核（2026-11-18）

执行自验通过。普通签名 macOS 共享文档在原窗口用实际系统键新建并编辑 owner 7200。首次真实 Save sheet 取消后 v1 与未绑定正文保留，关闭守卫提示尚未保存。第二次实际系统选择中文空格新文件，11 字节与独立预期一致。原文档继续通过系统空格和 `x` 输入，普通 Save 写回同路径 13 字节。显式恢复协作读到同 owner/stream v3，原说明与笔记经公开读取核对，窗口与两个端点正常清理。合成续写未到达应用的回执和夹具首次失败均留存。[交付](../../work/prototype-public-observation-20261114/r66-first-document-save/README.md) · [正常链](../../work/prototype-public-observation-20261114/r66-first-document-save/document/accepted/chain.jsonl)

保存与打开共用单窗请求槽和 owner 完成运输。定向 22 项和 10 项 native 断言通过。修复 macOS 新目标发布时的真实并发覆盖，竞争者保有原字节。反馈 `6376d27617bd42fdab29e376294efed3` 已交 `6d0ba64636b74d0db5ff8822df852254`，pending_review/gen1/累计失败0。SDK `ca71af65…`、签名 CDHash `2ab3458a…`、941 项实编及定向输入均已留存，保当前与 r65 可用包。复核由 `01a1e807-5800-7b31-8021-b6c466972b7d` 承接。H4 暂停，IME、VoiceOver、其他平台和广泛性能留待各自验收。[身份](../../work/prototype-public-observation-20261114/r66-first-document-save/identity/verified.json) · [反馈](../../work/prototype-public-observation-20261114/r66-first-document-save/feedback/readback.json)

<a id="first-document-save-r66-review"></a>
## 167. r66 首次保存批准与同原语影响（2026-11-18）

普通签名PID89391/w-38332新建owner7200，Save sheet取消保v1及未绑定草稿；首次11字节落盘，原owner继续系统空格/x输入到v3，普通Save续存13字节且不再索取路径。独立磁盘、窗口和公开READ_RANGE一致，原7101/7102保持，四次本地无端点检查及正常退出自清成立。174冻结文件、941归档输入、9项精确源码差异、SDK 682/654及普通签名/native闭包独立复算通过。合成续写无应用收件与夹具失败保留，不当IME证据。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/first-save-r66/REVIEW.md)

正文绑定反馈 `6376d27617bd42fdab29e376294efed3` 已completed，review `479f135a7d0344cfb1f7d816644a2c6a`，gen1/失败0。相同拦截器在真实发布前创建竞争目标：旧stdlib原语覆盖对方，Mac RENAME_EXCL拒绝且保竞争字节、未关联状态和锁清理。22项文档定向、10项native断言成立。非Mac面板具名unsupported；共同工作区首次保存API仍存在，其非Mac发布沿旧stdlib，尚未验原子性，不作跨平台批准。

UI文档saveAs仍经同一旧stdlib原语，当前源码与SDK一致；新记 `c7a154888b6949cba06ed477a1beed2c`，以related连接正文问题，未运行UI专属竞争反例、不合并验收状态。下一包先补真实反例，抽出共同排他发布接入UI新目标，保现有关联文件保存边界。[观察与来源](../../work/prototype-host-workspace-20261110/guidance-review-20261118/first-save-r66/ui-document-publication-observation.json)

主增量转向生成界面的键盘可操作性。普通命令系统已存在，当前生成action只声明业务按钮，generatedSceneCommands仅发布Select内部命令；给生成按钮加快捷键仍需另写应用源码。让应用目录提供有限预留选项，生成结构选择它们，复用候选身份/命令事务，比再扩文件对话框更直接推进人和模型共同开发界面。H4暂停，性能无已定位新热点，不开宽矩阵。

<a id="generated-action-commands-next"></a>
## 168. 下一完整包：应用预声明的生成动作快捷键

### 168.1 交付与执行

**普通生成按钮可引用应用已声明的命令选项，结构被接受后，真实快捷键沿该按钮原业务owner执行；结构改版、拒绝、撤销和移除时，命令随同一事务生效或撤销。** 同包把UI文档新目标另存接到已验证的Mac排他发布。前者新增可复用创作能力，后者补已知数据安全边界。

原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`、GPT-6.1 Sol/max负责完整实现、自验和交付。用户授权按宿主实际可用能力使用gpt-6.1-sol、gpt-6.1-terra、Luna子代理，数量/档位按需，明确写集，构建和桌面不并行争用。子代理回实际父代理，整包/实质升级只回新指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local），不回旧指导。按AGENTS、ACTIVE E、本节开工，技术取舍用technical-judgment，消费部分按cjgui-app-dev识别同版依赖；普通问题自主推进。

基线SDK `ca71af65cc8705446e12c825cfdc63dac329cefdc83d85c509fb1c6ea6a68f62`。复用Recovery SDK和已有包外Mixed Form候选构建目录，保r64已批准搬迁包及冻结输入。当前SDK没有notification_threshold消费者/领域闭包，本包不扩导出器迁入它。公共/窗口身份/native/共同文件变更先核调用与H/W/L写集；图覆盖不足用实际源码、声明、闭包和行为补，不整树同步平台副本。

### 168.2 必要旧问题：两个消费者共用新目标发布

先查询并原子认领 `c7a154888b6949cba06ed477a1beed2c`，失败0；正文问题6376已按自身范围批准，不重开其完整普通窗口验收。`composable_ui_ui_document_session.cj::uiDocumentAtomicWrite/saveAs` 的新目标仍用std.fs.rename；`shared_text_document_file.cj::publishNewTextDocumentFile`已有Mac排他实现。沿已有共同模块抽出窄发布原语，两消费者共用同一实现，保CString/临时路径资源和真实错误返回；不要复制FFI或另造存储服务。必要公共跨包入口遵守稳定性、签名和消费说明规则。

复用r66同一拦截器，先让真实UI session对私有新目标saveAs，在最终发布前创建竞争文件；留直接RED、原文件字节及会话路径/摘要/dirty。修后竞争字节保持、具名拒绝、会话关联/保存基线不变；无竞争新目标仍能正常另存。共同helper改变后只补正文原竞争反例和受影响定向回归，不再启动完整r66窗口链。更新旧原子性注释；已关联目标的协作基线/覆盖规则维持原边界，不声称任意外部写者原子CAS。非Mac旧发布路径未验，如实保留，不据Mac结果宣布其他平台安全。

工具链问题在现有仓颉问题入口核同记录并回链该反例/修复范围/移除条件：将来标准库升级须由相同竞争测试验证后才考虑撤掉Mac窄桥；不自动对外发帖、升级SDK或启动其他平台修复。

### 168.3 公开声明与场景事务

复用 `CjguiGeneratedUiActionSpec`/catalog、普通action属性声明和公开目录；应用一次注册有限选项，每项固定允许的业务action、快捷键、scope和可解释名称。生成文件只引用公开可枚举的选项值，不能自行提供键码、任意owner或native回调。开发者与模型读同一目录即可创作；保无选项的旧结构和旧构造兼容，导出/导入的摘要与验证必须包含实际新增语义。具体API名由执行者沿已有风格设计，不加新RPC、全局快捷键服务或另一份权限数据库。

本包只覆盖普通生成action节点，不扩复合definition slot/per-card实例命令。未知选项、action不匹配、重复使用或与已有命令冲突，按现有具名拒绝保留旧结构和旧命令，不静默丢快捷键后接受半个候选。业务资格/disabled及modal/text scope仍来自原节点/owner和既有输入优先级；不能绕过按钮原提交、取消与错误规则。

沿 `refreshIdentityForKey` 的实际候选节点身份、region的 `generatedSceneCommands`、应用 `candidateSceneCommands` 与窗口 `commandsValidForCandidateScene` 接通，命令和场景在同一原有事务stage/commit/rollback。未接受的结构没有新命令；拒绝保旧，移除/卸载立即撤销，Undo/Redo按已接受结构恢复正确声明。不能在提交后再独立replaceCommands形成窗口，也不能凭当前选中对象另做快捷键分派。

### 168.4 输入意图与旧绑定失效

当前命令origin比较通用 `node.actionName`；普通生成action统一是GENERATED_ACTION，实际业务动作另在operationActionName/semanticIncarnation。因此仅按同key/nodeId或这个通用名字复用origin，不能证明旧输入仍指同一业务意图。沿现有origin token/代次机制把实际operation、owner及必要语义身份纳入比较，或等效地退役旧绑定；不另建命令事件队列。

定向证明同key更换实际action/选项/owner后，已排队的旧命令不被当前节点解释为新动作；当前有效输入恰好一次。正常样例的owner固定不豁免该反例。原有手写命令、Select弹层及拒绝回滚按真实影响回归；没有新增风险不重跑整套IME/无障碍/全键盘矩阵。发生跨层身份疑难先核原调用及本地参考，再以可区分反例归因，不提高档位循环猜改。

### 168.5 唯一普通消费者与验收

选已在SDK模板中的包外Mixed Form。它直接使用共同region，默认 `candidateSceneCommands` 已合并生成区命令。使用原顶层表单owner **6200** 的普通生成field与APPLY_DRAFT/CANCEL_DRAFT；预设卡A/B各自的owner保持。预留两组与原⌘S等既有声明不冲突的窗口内键位，注册一次，实际键位和scope随目录公开。接线走原按钮/owner，不增加样例私有命令执行通路。

同源普通签名实例完成一条连续链：

1. 由已有已授权公开目录发现选项，提交带Apply选项的普通生成按钮并等原票据接受；实际系统输入改该表单草稿，真实快捷键使原Apply生效一次，窗口/owner公开事实一致，卡A/B保持。
2. 继续改原草稿，再以同key合法候选改为Cancel选项并等接受。旧Apply键零业务写、新Cancel键仅进入原Cancel一次；按事先固定预期核草稿、生效值、版本及已接受结构，不能把当前选择换对象当通过。
3. 用既有结构Undo/Redo或移除操作验证声明随已接受结构撤销/恢复，按影响选最短正常操作，避免为了覆盖名字重复整链。至少保一次候选命令冲突拒绝后的旧界面/旧命令仍可用的定向证据。
4. 原UI文档入口把含新命令引用的布局另存到私有新目标，独立读文件/导入验证选项与布局语义保留；不扩原生另存面板，不另开冷启动矩阵。正常退出，端点和本任务资源按身份自清。

主增量至少有上述真实键盘输入和正常owner链，脚本调用不能代替它；旧排队输入、候选冲突和UI发布竞争可做有针对性的真实机制测试。记录应用实际源码/SDK/native/编译闭包、签名、候选票据、命令身份和原始结果，区分模拟客户端与真实模型；本包不要求再做新模型首用。按AGENTS完成定向测试、普通 `cjpm build --skip-script`、公共声明/保护路径/禁止行为与diff检查。新增正确性问题走统一反馈，开发只交pending_review，指导独立复核；旧失败和工具限制保留。

遵守[产物容量与收尾](../../AGENTS.md#artifact-space-budget)：开工记录复用目录、可用空间和预计峰值，高写盘前重查；新增保留默认≤10GiB、峰后至少20GiB。只保当前候选和最近可用包，冻结源码/失败原件，不逐轮复制整SDK或target。实际驱动覆盖成功/失败/取消清理，自有临时文件/窗口/端点按精确归属退役，不动用户或别线产物。集中报告新增、保留、实释及余量；仅报告本样本构建、请求和交互成本，不夸称普遍提速。H4暂停、其他平台/IME/VoiceOver及旧性能边界不扩判。

<a id="generated-action-commands-r67"></a>
## 169. r67 生成动作快捷键与界面文档排他另存交复核（2026-11-18）

执行自验通过。签名 Mixed Form PID 62632/w-38875 由公开目录确认 Apply/Cancel 两选项。系统键在顶层 owner 6200 真改草稿并经 ⌘⇧J 应用一次，原 key 换成 Cancel 后旧键到达且零写，⌘⇧L 原取消动作一次。Undo/Redo 接受结构 v3/v4，重做后系统键实际恢复。公开 owner 业务 v0→5、生效版 1，卡 A/B 逐字段核对。原工作区另存 717 字节并独立读回布局语义，退出及端点自清。等价迟到来源和候选冲突反例按真实命令机制定向通过。[整包](../../work/prototype-public-observation-20261114/r67-generated-action-shortcuts/README.md) · [操作链](../../work/prototype-public-observation-20261114/r67-generated-action-shortcuts/mixed/accepted/chain.jsonl)

界面文档在真实发布点复现旧覆盖和错误基线。与正文共用 Mac 排他原语后保住竞争文件、原关联和 dirty，无竞争另存通过。反馈 `c7a154888b6949cba06ed477a1beed2c` 提交 `c254bc0d00c444c9b857789ca7591009`，pending_review/gen1/累计失败0。SDK `9236b641…` 及 974 项实编与定向输入归档。H4 暂停，非 Mac 文件原子性未验，IME/VoiceOver 和宽性能沿各自范围。复核由新指导 `01a1e807-5800-7b31-8021-b6c466972b7d` 承接。[反馈](../../work/prototype-public-observation-20261114/r67-generated-action-shortcuts/feedback/readback.json) · [工具链入口](../setup/CANGJIE_ISSUE_LEDGER.md#cj-20261118-001)

<a id="generated-action-commands-r67-review"></a>
## 170. r67 独立批准与下一阶段取舍（2026-11-18）

普通 macOS 签名窗口已独立核对。公开目录列出两种快捷键，系统键在同一个表单提交和还原。同一节点改绑后，原快捷键确实到达窗口，业务保持 v3。结构 Undo/Redo 依次接受，重做后的快捷键再执行一次。另存的布局逐行保留该命令引用。Undo 后额外按键缺应用收件；三种迟到来源有 getter 边界的定向证据。界面文档的并发覆盖由 r66 复核沿正文发布机制发现，直接复现后已修于共同文件模块。反馈 `c7a154888b6949cba06ed477a1beed2c` 独立批准，review `ab4b291451b04af993375832bb5363bc`，completed，gen1，实修失败 0。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/generated-commands-r67/REVIEW.md)

11 月已有从空白项目做出 26 条记录的章节管理原型、由人修改并保存重开的真实模型证据。那次接收方拿到通用宿主和项目目录，首次须自己选项目。r64 的打印预设可直接启动，包内承载生成布局，业务字段由仓颉模板定义。r67 的 SDK 有四种 Mac 建项模板，源锁未收录 v1 原型宿主。这次把两项能力接在一起，交付开发者能重复使用的声明项目发布入口。r55 的滚动与资源实测仍适用原样本，r67 本次普通构建 58.94 秒、窗口识别 1.077 秒。新包实测作者交付所需成本。[章节管理交付与验收](../plans/2026-11-09-ai-prototype-workflow-delivery.md) · [r64 搬迁应用](../../work/prototype-public-observation-20261114/r64-bundled-default-ui/README.md) · [r55 性能原件](../../work/prototype-public-observation-20261114/r55-normal-scroll-presentation-resource/README.md)

<a id="publish-declarative-project-r68-next"></a>
## 171. r68 把声明式原型项目发布成可直接打开的 macOS 应用

**交付给作者一个公开发布入口，交付给接收方一个具名 `.app`。** 作者输入单窗口 v1 项目，包含业务声明、初始记录、已接受的生成布局和它实际用到的资源。接收方只搬应用，双击就进入这个项目，能修改、保存、退出重开，也能在自己选择时开启协作。保留一个可实际打开的成品及其可读项目源，简短写清创作者今后如何自己发布。

### 实现边界

- 从已核 SDK `9236b641…` 及 v1 宿主出发，沿 `PrototypeProjectLoader`、原 session、controller、保存与连接桥接入；沿 Mac runner 的资源配置、应用标识与签名构建。可把发布入口随 SDK 或有明确版本和源码清单的配套 Mac 宿主分发。作者从包外按公开说明使用，第二个同类项目可以复用入口；领域名称、记录、字段及校验由项目提供。优先复用一次构建的宿主，实记发布中是否发生编译。业务、保存和公共读写保持同一份实现。[v1 加载器](../../runtime/cjgui/examples/prototype_host_app/src/prototype_declaration.cj) · [现有建项](../../runtime/cjgui/examples/prototype_host_app/src/prototype_project_creator.cj) · [原控制器](../../runtime/cjgui/examples/prototype_host_app/src/prototype_controller.cj) · [Mac 打包](../../runtime/cjgui/scripts/run_macos_application.sh)
- 将声明允许的初始内容放入签名包，运行期工作目录按稳定的应用与项目身份独立持久化。首次准备完成才交给控制器，后续启动打开已有数据。私有连接材料、作者的本机路径和历史会话不带入交付。用一次受控中断或已有同身份数据的最小反例证明初始化可重试且保住已有修改。v1 现有直达入口默认启用连接；发布模式无参启动保持本地可用，显式开启才接同一窗口的 bridge。保留原通用宿主的既有入口。
- 提前确认 Mac 发布源与 H/W/L 实际写集。优先窄 Mac 入口，必要 v1 源从同一归属复用并固定实编清单。W 正在接 v2 workspace/multihost、L 也消费宿主源，冻结平台副本、共享 v2 和已暂停的 H4 均沿现有责任边界。若发现必须改变共享归属或引入重大数据风险，带实际依赖和选项交现指导，其余独立工作继续。[设计意图与共同实现](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints) · [Windows 接续](2026-11-15-windows-shared-core-consumer-migration-prompt.md)

### 一次完整交付

给一名没有本次实现上下文的作者一个短需求：「做一个器材巡检工具，能选器材、编辑巡检情况，必填项校验通过后应用，重开保留结果。」使用虚构数据、至少两条记录、现有 v1 字段和规则。只交同版公开入口和正常用法，由作者做出业务声明和布局、保存已接受结果并发布。沿原协作工具，区分真实模型与确定性客户端。如果作者卡住，记录实际步骤，定位公开入口或框架阻碍并修到可继续；已有旧工程只供机制复用。保留作者做出的项目源和最终应用的直接入口。

仅搬 `.app` 到含空格的独立位置，用 Finder 或 Launch Services 无参打开，运行时仅有包及本次私有用户数据。核对业务标题、初始记录和已接受界面。选一条记录，用正常控件触发一次已有校验，修正并应用；显式开启协作后由公开接口读回同一业务归属和生效值，另一条记录核实保持。保存、正常退出、再次打开同一应用，读回已保存结果及布局，同时核包内种子和签名仍有效。归档能说明版本和实际结果的原件。测试作者给出可直接复用的发布命令，记录需求到首个可用界面、发布、首次启动的实耗，分别列出编译、手工步骤和实际阻碍，只对该样本下判断。

原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`（local，GPT-6.1 Sol/max）负责整包、自验与交付。用户授权执行者按实际需要选 6.1 Sol、6.1 Terra 或宿主可用 Luna，数量和思考档位自定，子代理只回直接父代理。整包及实质升级只回现指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local）。开工按 AGENTS 和 ACTIVE E，技术取舍用 technical-judgment，普通消费按 cjgui-app-dev，同类反馈先查、实修先认领，交 pending_review 由指导独立裁决。复用现有候选与受影响回归，保留旧批准包及必要失败原件。遵守[产物容量与收尾](../../AGENTS.md#artifact-space-budget)，峰后保留至少 20 GiB、各线新增保留默认 10 GiB，串行共享构建与桌面，收尾只处理本线确切归属并记录实际空间。

<a id="r68-reader-return-and-focus"></a>
### 171.1 本轮并入小说工作台发现的阅读位置和首字输入问题（2026-11-18）

用户指定公共修复归原 E 执行线程，小说工作台负责作者流程验收。继续交付 §171 的声明式项目发布入口。两个写集可独立推进，公共 SDK 与桌面验证由原执行者统筹。原线程的上一个回合中断，此次从已有现场接续。[归属、候选实测与公共版本核对](../../work/prototype-host-workspace-20261110/guidance-review-20261118/reader-r68/REVIEW.md)

1. **沿原反馈接正文阅读位置。** 三条记录均在 `novel-workbench` 分区。旧 `04745be1b6ce4dd4b6e9c42f5f20d589` 已 completed，讨论框实收文字、正文视口稳定的证据复用为有限回归。新增 `e8bcf1ee0a4847e28deeecefa5708a25` 包含「世界书回章跳回光标」与「短章继承长章位置」。指导已认可候选 29 在隔离 he3 的结果，将同一单退回补公共交付，历史失败仍为 1。开工按 `--project novel-workbench` 原子认领该原单，写集指向当前 CJGUI 公共实现、SDK 和本包必要消费者证据。使用实际同版的 `src/composable_ui_window.cj`、`src/runtime_renderer_session.cj`、macOS `native/cjgui_internal_renderer.{h,m}` 与受影响调用方，按源码差异吸收四文件补丁，保留现行 ABI、并行写集和授权边界。[第四包原件](</Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/04-reader-return/README.md>) · [原单复核回执](../../work/prototype-host-workspace-20261110/guidance-review-20261118/reader-r68/feedback-readback.json)
2. **查清书签丢失后的首次输入。** `d93bedbcbcb243d6acd2c2d618f5c22b` 仍由工作台认领，登记为应用接入。切换作品 A→B→A、连续九章淘汰书签后都已有首字未进正文的原件。把应用的「用户刚打开哪个作品/章节、预期哪里续写」与公共窗口的「匹配的已接受页面、资源和输入目标如何恢复」分别验证。在本包已有公共认领中负责通用入口和确认的框架缺口；若同版公开 API 已充分，给出可运行的最小消费写法和真实键入证据，再由工作台完成章节接线。隔离 31 两次返章的 AX 已显示 focused，但试验起点为折叠的 50,0，发送首字前后的正文相同，且没有对应应用收件。它只证到聚焦。用真实非空选区、开章意图及目标身份、已接受场景、原生键收件和该 owner 正文差分核实首笔；既有隔离 fallback 只作实现参考。现有书签成功时不重复恢复，其他页面的键盘焦点保持。应用私有工程、冻结候选及正式安装继续由工作台维护。[第五包原始观察](</Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/05-input-and-focus/feedback/observation.json>) · [已认领的应用写集](</Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/05-input-and-focus/feedback/claim.json>)
3. **以同一份公共候选交接。** 在正常 macOS 消费者上确认离屏光标的长文返页首帧仍在原阅读位置、短文第一次聚焦取自己的偏移，显式方向键或编辑仍能显露光标。分别覆盖有书签与缺书签时的已接受目标，验证真实首字在原 UTF-16 选区只写一次，旁页内容保持；保留焦点、选区、正文与视口的前后原件。可把正文检查集中到一个消费方，巡检发布验收沿 §171。给现指导可供工作台实际消费的 SDK/补丁与版本、原生库身份、最短接线和剩余边界，由工作台验「回到原处继续写」并读回保存。执行自验后提交原单，公共 SDK 与工作台接入分别记录实际版本和状态。整包及跨线交接只回现指导 `01a1e807-5800-7b31-8021-b6c466972b7d`。已知旧结果与已累计失败继续保留。

<a id="r68-delivery-review"></a>
## 172. r68 发布和阅读修复执行交付（2026-11-18）

作者工具和预构建宿主可从包外复用。独立作者从需求到真实窗口确认 2 分 26 秒，发布命令 0.292 秒且复用宿主。签名工坊器材巡检应用在含空格目录经 Launch Services 无参打开。真实控件必填校验、应用至 owner 3001，手动开启协作，正常保存重开并读回同一业务及布局；owner 3000 的全部字段保持。带图成品也经同一入口签名、搬迁，并读回 `ready / visible` 的包内 PNG。保留首次导出目录障碍，公开说明已按真实消费者修订并复验，记录 `ca3a51cb…`。[完整验收与成本](../../work/prototype-public-observation-20261114/r68-macos-project-publish-and-reader/README.md) · [作者发布入口](../../work/prototype-public-observation-20261114/r68-macos-project-publish-and-reader/publish-kit-final/README.md)

公共 SDK `68c11fdd17f2eeee89e312731c9469225696b06b1046369ebb5a659805b513b1` 从 r67 锁定闭包导出并逐项核验。真实书签、A→B→A、连续九页后返章保持首条绘制及稳定偏移 220，各有匹配的 accepted 正文、非空 UTF-16 选区、系统键收件及只写一次的独立计算。短章首聚焦为 0，显式编辑仍显露光标；讨论框输入保留正文与视口。原单 `e8bcf1ee0a4847e28deeecefa5708a25` 的提交 `2187a8b691924ce98986bab070600896` 待独立复核，gen2，历史失败 1。小说工作台的普通正文开章接线及真实作者验收沿 `d93bedbc…` 由工作台继续。[可消费 SDK 和最短接线](../../work/prototype-public-observation-20261114/r68-macos-project-publish-and-reader/reader/README.md) · [实链与首键原件](../../work/prototype-public-observation-20261114/r68-macos-project-publish-and-reader/reader/identity/acceptance.json) · [冻结清单](../../work/prototype-public-observation-20261114/r68-macos-project-publish-and-reader/frozen-files.json)

<a id="r68-independent-publish-reader"></a>
## 173. r68 独立通过与工作台交接（2026-11-18）

独立作者用同版公开配套从需求做出巡检项目，2 分 26 秒确认首个完整窗口，3 分 15 秒拿到应用。接收方无参打开搬迁后的 `.app`，实际经历必填拒绝、有效提交、显式协作、保存、退出、新 PID 重开。两条记录与两次公开布局分别对照种子和磁盘会话。复用预构建宿主发布 0.292 秒，同一作者与机器样本。公共 SDK `68c11fdd…` 的书签、跨作品和九页后返章均保持视口 220，系统键只替换原非空选区一次。`novel-workbench/e8bcf1ee…` 第 2 代 completed，review `3e3e2fd9…`，历史失败 1。SDK、签名和正常消费证据已交工作台主审，实际作品内开章、保存及重开由应用原单 `d93bedbc…` 验收。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/publish-and-reader-r68/REVIEW.md) · [工作台接线](../../work/prototype-public-observation-20261114/r68-macos-project-publish-and-reader/reader/README.md)

同一应用身份再次发布时，现有 `publishedProjectDirectory` 直接采用已安装的用户项目，控制器从私有 UI 路径加载；新版 `.app` 的新布局不会到达已有用户。项目方向要求人或 AI 逐版迭代界面时保住仍有效的业务与现场。本轮在实际使用的发布入口上补这一环，同时修复已独立证实的 reader 记录存储身份冲突。r55 的滚动测量、r68 的同机首次发布和启动成本各沿原范围使用。[运行时迭代方向](../core/GUI_PROJECT_DIRECTION.md) · [旧用户目录选择](../../runtime/cjgui/examples/prototype_host_app/macos_publish/published_main.cj)

<a id="r69-adopt-published-layout"></a>
## 174. r69 已有用户采用同一原型的新版布局

**交一个能让已安装用户决定是否采用新布局的第二版巡检应用。** 使用相同 bundle ID、项目 ID、领域声明、记录和资源契约；作者改布局后复用发布器。接收方已有业务修改和本地布局。新版打开仍能用旧工作内容，有清楚入口查看新版的具体变化，取消可继续原来工作；显式采用后，新结构经过正常接受票据，关联仍是用户自己的 UI 文件，用户可正常保存并重开。给出两个可重现版本的发布方法和实际成品，说明这一样本的发布、启动及采用成本。

- **接通已有实现。** 复用 r68 发布配套、签名种子和用户工作目录，复用 v1 controller/region 的候选、票据、原 UI 文档保存和既有冲突判断。比较签名种子的结构摘要与当前已接受布局；对 r68 已建且没有升级元数据的用户项目也成立。现有 `previewReloadPath` 接受时会把来源设为保存关联；导入新版时应让包内路径保持只读，保住原关联、草稿和本地文件。接受前再次核对当前项目、候选版本及必要基线。新布局不兼容或预览期间当前布局已变，保留当前结果，说明拒绝和恢复途径。只处理同一声明契约内的布局更新，业务数据和 schema 迁移留给对应场景。[控制器](../../runtime/cjgui/examples/prototype_host_app/src/prototype_controller.cj) · [公开生成入口](../../runtime/cjgui/examples/prototype_host_app/src/prototype_bridge.cj) · [文档会话](../../runtime/cjgui/src/composable_ui_ui_document_session.cj)
- **让宿主版本可区分。** 当前 `prepare` 遇已有工作目录只比较 SDK 身份；本轮会更改宿主行为，应用建项或发布应核对配套与预构建宿主的实际源码/入口身份。旧组合给可操作的处理方法，不覆盖使用中的工作目录，同源组合继续复用。来源和实际编译清单从 r68 的清单接通，不引入新的构建系统。[公开制作者入口](../../runtime/cjgui/examples/prototype_host_app/macos_publish/prototype_macos.py)
- **本包必要的旧问题。** 在 `--project prototype-host` 查并原子认领 `a7065172f1c744c788c203ddb4f732fd`，累计失败 0。公共发布已接受两个不同记录 `Chapter-A` 与 `chapter-a`，本机同卷保存目标是同一文件。沿实际 v1 loader 决定的有效记录 ID 和 reader 的 `saved/<id>.txt` 归属修复，使发布和已存在项目的正常打开都能保全正文。优先共用正式 loader/验证入口，碰到无法区分的旧数据时具名指出冲突记录，保留原件。用私有两章及一份已有正文核对旧版实读或保存、修后早期拒绝/保全，再验一对合法的独立记录可正常保存、重开。不要把小说工作台的应用单当作本单。[独立反例](../../work/prototype-host-workspace-20261110/guidance-review-20261118/publish-and-reader-r68/reader-record-names.json) · [reader 真实保存归属](../../runtime/cjgui/examples/prototype_host_app/src/prototype_reader.cj)
- **一条普通发布升级链。** 在隔离标识/数据根做 V1→V2，只在这两版之间使用同一身份。V1 实际保存一条业务修改与可识别的本地布局。V2 同身份无参打开，核对已保存业务、本地布局以及另一条记录；查看新版、取消，逐项核对。随后显式采用，等接受，用原保存动作保存，再重开。对照本地文件、原生窗口、公开结构/owner、签名种子；保留已有数据，验证尚未保存的业务草稿在结构替换时的表现。选一项最小的拒绝或版本变化反例证实取消/拒绝保旧，不重跑 r68 全部作者、首启、图片或宏观性能矩阵。已有绑定文件的竞争归属若出现直接反例，先以已复用的文件基线/claim 归因；无原件的推断不列为已修缺陷。

原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`（local，GPT-6.1 Sol/max）负责整包，可按需调用 6.1 Sol、6.1 Terra、Luna，数量与档位自定，子代理只回直接父代理。整包或实质升级仅回现指导 `01a1e807-5800-7b31-8021-b6c466972b7d`（local）。按 AGENTS、ACTIVE E 开工，用 technical-judgment 判断方案、cjgui-app-dev 核对消费版本。实修反馈先认领，执行只交 pending_review，由指导独立复核。先核 H/W/L 写集，使用本线 Mac 配套与受影响的共同实现；保护已交付 r68 SDK/成品、工作台私有数据及暂停 H4。需要顺序的构建与桌面验收串行，遵守[容量与收尾](../../AGENTS.md#artifact-space-budget)，峰后至少 20 GiB、新增留存默认 10 GiB，记录实际保留与释放。

<a id="r69-delivery-review"></a>
## 175. r69 新版布局采用和正文归属修复执行交付（2026-11-18）

同身份巡检 V1→V2 经 Launch Services 正常打开。V1 已保存的本地布局和业务在 V2 首开保持。窗口列出真实标题变化和字段重排，取消仍为 v1。预览期间外部正常编辑接受到 v2，旧预览拒绝且保持当时布局。刷新预览后，票据 3 接受为结构 v3，未保存业务草稿和生效值保留。原保存入口只更新用户 `ui/main.json`，新 PID 重开得到 V2 布局与原两记录业务，签名种子保持。V2 发布 0.270 秒，使用已有私有数据启动至布局 1.312 秒，采用至可见 0.564 秒。[整包、版本与成本](../../work/prototype-public-observation-20261114/r69-published-layout-upgrade/README.md) · [真实回读](../../work/prototype-public-observation-20261114/r69-published-layout-upgrade/inspection/adoption-from-originals.json)

最终宿主 `858cb8b9…` 沿 r68 SDK `68c11fdd…`，作者入口会对实际编译输入、runner 和签名资源核对，同 SDK 旧宿主具名拒绝。原宿主与原配套继续可用。reader 的 r68 实窗两章确实读到同一份 35 字节正文；正式 loader 在 r69 共享检查生效 ID，签名拒绝窗口列出两条记录并保留原文件，正常两章真实编辑、独立保存和重开通过。原单 `a7065172f1c744c788c203ddb4f732fd` 第 1 代提交 `814669d3cc7043d4acc55d6c85af3907` 待独立复核，实修失败 0。Unicode 多章检查需要实际保存卷可暂存探针。r68 冻结 1,664 项复算通过。[发布入口](../../work/prototype-public-observation-20261114/r69-published-layout-upgrade/publish-kit/README.md) · [reader 原件](../../work/prototype-public-observation-20261114/r69-published-layout-upgrade/reader/evidence/README.md) · [反馈回执](../../work/prototype-public-observation-20261114/r69-published-layout-upgrade/reader/feedback/submit-result.json) · [冻结清单](../../work/prototype-public-observation-20261114/r69-published-layout-upgrade/frozen-files.json)

<a id="r69-installed-layout-reviewed"></a>
## 176. r69 已安装用户布局升级和章节保存归属独立通过

巡检 V1→V2 保留旧用户的本地布局，明确展示新版差异，允许取消，拒绝已过期的预览。票据 3 采用新版后，器材 3001 的草稿和生效值各自保持。点普通保存只写原用户的界面文件，重开后新版布局和两条记录的已保存业务均读回。原型 reader 旧版串读的 35 字节正文已复现，现有冲突具名拒绝并保全原件，正常两章在两个进程中分别保存、读回；原单 `a7065172…` 第 1 代 completed，失败 0。多条含 Unicode 的记录要求保存卷允许探测文件名。已核对两轮冻结和五件应用签名。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/layout-upgrade-r69/REVIEW.md) · [反馈回执](../../work/prototype-host-workspace-20261110/guidance-review-20261118/layout-upgrade-r69/feedback-result.json)

工作台已在隔离候选 36 接入 r68 公共 SDK，跨作品和打开九章后的第一键均替换原选区，保存后可读回。现有记录覆盖同进程，退出重开与正式应用接入由工作台 `d93bedbc…` 的原 owner 继续。刚出现的长章跳行和行尾光标分别有新原单和不同的证据。当前选择用真实编辑场景推动可缩窗的公开原型和普通多行输入，两项框架工作与之同包。[应用实测](/Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/06-authoring-graph-and-settings/verify/focus36-1280) · [新反馈原件](/Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/review/scroll-and-caret/README.md)

<a id="r70-adaptive-long-text"></a>
## 177. r70 可缩窗的长文校阅原型与 macOS 正常多行输入

原 E 执行者 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 接整包。交付一个通过公共 SDK 和原型入口发布、可在真实窗口使用的长文校阅原型。用户能边读长章边写短评，缩窄窗口后接着输入和提交，放宽后仍使用同一条记录和同一组字段。它验证手写和运行时生成布局共用的正常能力，也提供长章跳行与光标两项反馈的公共消费者。依赖某一根因的工作可单独保留状态，其余继续交付。[项目方向](../core/GUI_PROJECT_DIRECTION.md) · [共同入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)

- **把宽窄适配交给实际可用宽度。** 先核同版布局约束、分栏、Wrap、生成目录及已有 adaptive 消费方。Mixed Form 现有分支以窗口宽度选择分栏或纵排，普通 Wrap 给不了编辑区所需的剩余宽度。优先接通能满足这种父容器约束的现有公共实现；确有缺口时只补同一套窄的手写和生成入口。以同一份运行中接受的布局在宽窄间切换，保留叶节点、业务 owner、草稿、选区及后续输入，记录宽窄几何和真实提交后的读回。带分隔条的现有应用保留其可拖动行为。计一次公开操作形成可用窗口的时间，留可重放的源、SDK 和签名成品。[已有 Mixed Form 分支](../../runtime/cjgui/templates/macos_application/mixed_form/src/main.cj) · [既有自适应消费者](../../runtime/cjgui/examples/adaptive_layout_public_consumer/) · [r69 发布入口](../../work/prototype-public-observation-20261114/r69-published-layout-upgrade/publish-kit/README.md)
- **解决普通多行短行末端的光标。** 沿 `novel-workbench/1fb3824352974a7c8ff217fc7c895123` 原单处理。现有 TextKit 对照中，300 点宽时「甲乙丙」行末应约 40.18 点，退格后约 26.79 点，现绘制公式两次都取到 300 点。复用系统排版和共同的插入位置，用正常窗口的点击、输入、退格和续打核实际选区、可见光标与正文，兼顾换行边界。按实际输入来源记录 ABC 或系统组字的结果。Windows、Linux、HarmonyOS 各沿自己的消费边界。[几何原件](</Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/review/scroll-and-caret/caret_geometry.json>) · [普通多行绘制](../../runtime/cjgui/native/cjgui_internal_renderer.m)
- **查清长章滚动何处产生跳跃。** 沿 `novel-workbench/9852a67759e04edd8a6aeaf06574475b`，作者录像中 5.433→5.467 秒同一句上移约 313 录像像素，工具栏稳定。录像没有绑定二进制或同步手势。使用身份可核的公共消费者、与实际长章相当的换行数据和正常滚动入口，保留慢滑、反向、停住的一段连续输入。把原生精细滚动量、接受的正文偏移和同一行的实际呈现位置对时，区分滚动路由、布局和显示间隔；按需用只读长文作一次对照。明确真实触控板或受控事件来源。若落在公共框架，凭能区分根因的反例修一次，再按同一负载复验；若只在工作台复现，交能区分两端的证据给本指导，由工作台继续。可复用工作台已有的像素滚轮投递与窗口帧采集工具，它目前只经编译及合成帧检查；测公共实际输入时仍需核目标收到了什么。讨论列表置底由工作台处理。已有 r55 卡片滚动、r68 返页和 r69 章节保存各沿原验收范围。[录像逐帧原数](</Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/review/scroll-and-caret/recording.json>) · [已有采集器与解释边界](/Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/06-authoring-graph-and-settings/verify/scroll-probe/README.md)
- **归属与交付。** 先查 v8 原单，实修前原子认领，在同一 renderer 写集只设一位实施者，按实际归属提交待复核。公共源码、实际编译的 native、公开 SDK 和正常消费者应能对上身份；阶段交付给出连续使用结果、失败及适用边界。工作台保有业务接线、正式作品与退出重开的验收。使用 `technical-judgment` 和消费端 `cjgui-app-dev`，可按实际需要调用 6.1 Sol、6.1 Terra、Luna，数量和思考档位自定。同一 target 构建及桌面验收协调串行，H4 继续暂停。按 [容量规则](../../AGENTS.md#artifact-space-budget) 复用构建和长文夹具、预留峰值、保留短而连续的必要证据。整包及真实升级只回本指导 `01a1e807-5800-7b31-8021-b6c466972b7d`。

<a id="r70-delivery-review"></a>
## 178. r70 可缩窗校阅原型和多行光标执行交付（2026-11-18）

公共 `cjguiComposableAdaptiveRow` 和 `horizontal.stackBelow` 同走既有横纵轴的测量与放置，以父容器扣除内边距后的宽度为准。正式作者通过同版目录生成「潮门校阅」，公开 `init` 到可读窗口 1.503 秒，签名发布复用宿主用 0.274 秒。成品 1120→650→1120 点保留同一结构、控件、owner 和初始短评选区，续写能替换原选字，提交保存后新 PID 读回。SDK `0ab4b11c…` 锁 655 输入，683 项导出，宿主 `c6e2bc74…`。手写布局两项定向测试通过。整包 `cjpm test` 本地旧库链接失败的记录保留。[交付说明](../../work/prototype-public-observation-20261114/r70-adaptive-long-text/README.md)

macOS 普通多行改共用已有 TextKit 主插入点，同版实窗 ABC 点击和键入证实短行末端、退格后、换行后的可见光标。原单 `1fb3824352974a7c8ff217fc7c895123` gen1 的提交 `baf533f37696416da0799df8ef00454e` 待独立复核，实修失败 0。长章 20,582 个 UTF-16 单元，只读、可编辑实际窗口 24+24 笔受控精细滚轮分别在 160/161 帧对齐，偏移和同一行一致反向返回，停留稳定。原录像的物理触控板输入与二进制待对齐，原单 `9852a67759e04edd8a6aeaf06574475b` 追加 `ab1947847e5941dc86877ed8cb9d38a4`，保留待归因。工作台正式应用接入仍归其原 owner。[光标原件](../../work/prototype-public-observation-20261114/r70-adaptive-long-text/caret/README.md) · [滚动复算](../../work/prototype-public-observation-20261114/r70-adaptive-long-text/scroll/matched-scroll-samples.json)

<a id="r70-adaptive-text-reviewed"></a>
## 179. r70 独立批准宽窄布局及普通多行光标

「潮门校阅」在 1120→650→1120 点切换时保留同一正文、短评、选区、owner 和结构版本。窄窗首键精确替换选中字，再输入第二行，正常提交保存及新进程读回通过。定向探针实证父内宽、阈值、自然高度和余量分配。原探针未实际进入子树缓存命中，阈值签名目前只有源码核对；原整包测试在旧 native 测试符号链接阶段失败，纯布局两项与正式宿主构建各沿实际范围。r70 共 1,448 项冻结记录，三件应用通过严格签名验证。[签名成品](<../../work/prototype-public-observation-20261114/r70-adaptive-long-text/application/release/潮门校阅.app>) · [独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/adaptive-text-r70/REVIEW.md)

公共 renderer 的行尾光标 `1fb38243…` 第 1 代已 completed，失败 0。真实短评框在末端、退格、换行后，光标分别距左边 54.5、39.0、7.0 点。SDK `0ab4b11c…` 已交工作台原指导，正式讨论框、首字及作品退出重开仍随消费方验收。长章 `9852a677…` 继续开放。框架各 24 笔只读和可编辑受控滚轮与工作台 build 37 的四组合成输入均未复现作者录像的 313 像素跳跃。需实际工作台与物理触控板的相位、惯性、偏移和连续帧才能进一步区分。另留性能起点，原生收件至首个匹配画面的 p95 为 77.3/84.0 ms，含采集，不能据此归因录像跳跃。下一包补已发布应用从系统打开用户文件的入口。[反馈裁决](../../work/prototype-host-workspace-20261110/guidance-review-20261118/adaptive-text-r70/feedback-result.json) · [两组滚动与成本原数](../../work/prototype-host-workspace-20261110/guidance-review-20261118/adaptive-text-r70/independent-checks.json)

<a id="r71-macos-open-documents"></a>
## 180. r71 从 Finder 打开用户文档，交回现有文档 owner

**交付普通仓颉应用能直接用的 macOS 文档打开入口和一个可运行成品。** 用户在 Finder 对现有 UTF-8 文本选择这件签名应用，应用应打开所选文件、允许编辑并保存回原路径。它运行期间再从 Finder 打开第二个文件，第一份尚未保存的修改仍可找回并按正常操作保存。r68–70 已能制作、发布和升级包含种子的原型。现有共享文档窗口已经能选择文件、校验、编辑、保存；普通打包入口和 AppKit 交接仍欠系统发起的文件打开。选这包是为了让原型可以直接接手用户已有的工作。[首版范围](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version) · [当前普通文档应用](../../runtime/cjgui/examples/shared_document_window_app/src/main.cj)

- **开发者接入。** 沿普通 macOS runner 和实际 SDK 的应用配置让应用按需申明支持的文档类型。给应用独立 bundle ID，以可重放的公开配置和正常构建产出签名应用。先核已有 manifest、平台生命周期、文件选择和 shared document 业务入口。若选择器和系统打开都交到同一已存在的 `performOpen`，保留 UTF-8、原有交互文件大小限额、文件绑定、协作端授权和原保存操作。提供可复用的 SDK 接口、配置写法和正常消费源码，让相同能力可用于第二个应用。现有未声明文件类型的应用继续沿其现行入口运行。[普通 runner](../../runtime/cjgui/scripts/run_macos_application.sh) · [共享文档 owner](../../runtime/cjgui/examples/shared_document_window_app/src/main.cj) · [Apple 文档类型声明](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundledocumenttypes)
- **启动与事件所有权。** 查清 AppKit 实际选择的文件打开回调及其与 launcher、窗口和应用 owner 的先后。需要时在普通应用窄桥暂存并唤醒 owner，按次序交付，平台层只负责运输。接通已有退出和 delegate 生命周期，保留嵌入方已有 delegate 的所有权。启动早到的文件能在窗口就绪后打开一次；已运行时的第二次请求进入同一活跃应用。拒绝时给出实际原因，读入失败不会显示成已打开并用示例正文代替。保存、脏状态及业务是否切换仍交原文档流程。可复用本地 GPUI 已注册的 AppKit 回调作交叉参考。 [普通启动桥](../../runtime/cjgui/native/cjgui_macos_application_launcher.m) · [现有应用生命周期](../../runtime/cjgui/native/cjgui_internal_renderer.m) · [AppKit 打开回调](https://developer.apple.com/documentation/appkit/nsapplicationdelegate/application%28_%3Aopen%3A%29) · [本地参考](</Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/ZED/zed/crates/gpui_macos/src/platform.rs>)
- **真实文件与用户操作。** 用两份自有的小 UTF-8 文件和独立应用，含空格或中文路径。核正确 bundle、进程、文件身份和窗口正文。至少一次从 Finder 实际选择「打开方式」；如另一段用 Launch Services 定向打开，说明入口。冷启动第一份，写一处仍未保存的修改；留下该编辑现场再从系统打开第二份，分别核正文、owner、保存路径。回到第一份后草稿仍在，分别保存并从两份原文件和新进程读回。再带一个会被现有文档策略明确拒绝的输入，核原正文和文件仍在。报告首次冷开、运行中再开至正确正文可读的耗时与计时起点。本包使用显式选择的应用和隔离文件，保留用户原有默认打开方式。
- **旧问题与收尾。** r70 的滚轮合成数据和工作台 build 37 可直接复用；实际物理手势样本由工作台沿原单采集，公共反例回到本指导。r71 若已有同版编译产物可直接链接，顺带用同一 depth 1 AdaptiveRow、固定外部 bounds/键，先命中再仅改阈值核 miss 和几何；若需要专门重编整框架，r70 继续按独立复核所列范围。以本包实际编译的源码、native、导出 SDK 和签名消费者证明所交公共能力。按 [共同实现](../../AGENTS.md#shared-implementation) 和 [容量规则](../../AGENTS.md#artifact-space-budget) 管理写集、实例、签名包与空间。使用 `technical-judgment` 和消费端 `cjgui-app-dev`，按需调用 6.1 Sol、6.1 Terra、Luna，人数和档位自定。原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 承接，H4 继续暂停。整包和确实需要指导的升级只回 `01a1e807-5800-7b31-8021-b6c466972b7d`。

<a id="r71-delivery-review"></a>
## 181. r71 普通应用打开并保存用户原文件（2026-11-18）

普通 macOS runner 的可选类型声明写入成品 plist，角色为 Editor、排名为 Alternate。AppKit 冷启动请求在首场景前到达，按序交给同一共享文档工作区 owner，原系统选择器继续共用 UTF-8、8 MiB 策略和绑定保存。实际签名应用由 Launch Services 冷开带中文和空格的第一份文件，同一 PID 从 Finder「打开方式」热开第二份。两份未存内容在无效 UTF-8 拒绝后保持。分别续写、保存后核原文件，各自用新进程读回。默认打开方式始终是文本编辑。冷开和热开至正确 AX 隔离读回为 5.209 和 2.953 秒，含观察工具。AppKit 收件到第一份、第二份对应场景各为 106.181、38.478 毫秒。[交付与成品](../../work/prototype-public-observation-20261114/r71-macos-open-documents/README.md) · [操作复算](../../work/prototype-public-observation-20261114/r71-macos-open-documents/application/desktop/verified-summary.json)

SDK `2cb0155a…` 由 655 输入、683 导出项构成，签名成品 `bbaebaa0…` 实际链接 renderer `f472f97a…` 和 launcher `24034baf…`。定向原生 25 项、runner 12 项、文档 owner 1 项均通过。复用正式产物补 r70 布局缓存，同外框和键、同阈值重放 3 节点，只改阈值则实际 miss、横转纵，随后新布局重新命中。保留已有应用委托和正式退出入口。H4 暂停，其他线按各自范围。[缓存补证](../../work/prototype-public-observation-20261114/r71-macos-open-documents/build-evidence/adaptive-cache/README.md) · [冻结清单](../../work/prototype-public-observation-20261114/r71-macos-open-documents/frozen-files.json)

<a id="r71-system-open-reviewed"></a>
## 182. r71 系统文档打开独立通过

批准普通 macOS 单窗口的可选系统打开入口。进程 69900 冷开第一份 UTF-8 文本，在已有草稿时从 Finder 的真实「打开方式」再开第二份，owner 分别为 7200、7201。无效编码拒绝保住三份原文件，回到第一份仍保留草稿。两个原路径分开保存，进程 76882 逐字读回，默认应用仍为 TextEdit。缓存补证实际得到同键同外框重放、阈值改变失效及新几何重放。SDK `2cb0155a…`，成品 `bbaebaa0…`。同路径重选、正常按时取件为已验范围；别名、多窗诊断和全部退出交错沿其边界。[独立复核与成品](../../work/prototype-host-workspace-20261110/guidance-review-20261118/system-open-r71/REVIEW.md)

工作台作者最新同场手测认为正文 B 目前顺滑，讨论 A 和素材等页面仍有延时。工作台候选 46 已链接 r70，旧 build 37 同进程四组受控输入可作历史定位依据。其中真实收件到采集帧首见对应位移，中位数为正文 47.2 ms、世界书 60.2 ms、讨论中段 94.5 ms、讨论末尾 101.5 ms。世界书与素材是不同页面，旧样本没有素材。工作台已登记专项 `novel-workbench/d8a3373afbe045f391e968ab0caa94f5`。E 与应用方各自从公共容器及真实应用定位，不再将旧章文录像或应用置底逻辑作为这次延时的根因。[96 笔复算](../../work/prototype-host-workspace-20261110/guidance-review-20261118/system-open-r71/scroll-comparison.json) · [原单与范围](../../work/prototype-host-workspace-20261110/guidance-review-20261118/system-open-r71/scroll-observation.json)

<a id="r72-scroll-area-latency"></a>
## 183. r72 让普通滚动容器及时显示首动、连续位移和反向

**交付目标。** 让使用公共 `cjguiComposableScrollArea` 的普通 macOS 应用在滚动消息、卡片或资料时及时给出可见反馈，人和外部读取者仍能观察同一已接受视口。当前实际使用最明确的差距集中在讨论和素材等通用视口。保留作者觉得已跟手的正文作为对照；保留「离开底部被拉回」`46ddbfc7…` 和旧章文录像跳行 `9852a677…` 的原范围。整包成果应是正常公开消费者可用的改进，或能把主要成本明确交给实际责任方的实证。 [首版优先级](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version) · [工作台四组原件](/Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/review/scroll-and-caret/build37-scroll-latency.json)

- **先做能区分归属的成对对照。** 复用 r55 普通滚动与呈现驱动、r70 的逐笔输入及帧定位、现有滚动视口与正常 consumer。用同一签名版本、窗口、可比内容、宽度、输入节奏，比较公共 ScrollArea 和普通多行。公共滚动区需要能代表实际讨论消息的多行子项；若简单表面已快，增加与讨论相当的可复用行组件，区分复杂内容与框架固定成本。在同版轻诊断配置检查采集开销。利用工作台 build 37 的真实原件；应用方补当前候选的讨论和真正的素材页。素材老数据缺口保持可见。合成精细滚动、物理触控和实际显示反馈分别标明来源。 [r55 原件](../../work/prototype-host-workspace-20261110/guidance-review-20261117/normal-scroll-r55/PERFORMANCE_REVIEW.md) · [r70 收件与画面](../../work/prototype-host-workspace-20261110/guidance-review-20261118/adaptive-text-r70/independent-checks.json)
- **找出主导的一段，再改其归属。** 从真实原生收件沿公共 owner 唤醒与派发、视口偏移接受、控制器回调、场景构建或复用、提交和首个显示新位置的帧对时。已有证据中的 24 次派发不直接说明哪段耗时。先核 `applyViewportScrollStep`、`frameworkScrollApplied`、已有滚动层和请求重建的调用方；区分静态子项滚动、应用确需重排内容、应用额外刷新三种情形。若公共机制在偏移变化时承担了可免的重建、绘制或等待，复用现有视口与场景提交修主导项。若公共路径已能满足，直接演示适用的公开接法，在原反馈交给工作台最小可验证改动和前后证据。跨层不明时参考本地 GPUI 的滚动及失效机制。 [公共事件与视口派发](../../runtime/cjgui/src/composable_ui_window.cj) · [已有滚动层回归](../../runtime/cjgui/src/composable_ui_scroll_rebuild_test.cj) · [本地参考](</Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/ZED/zed/crates/gpui/src/elements/div.rs>)
- **按交付效果验收。** 在相同普通负载、同版配置上比较改前改后。保留首笔、持续、反向、停住的真实事件、接受偏移与对应画面，给出中位数、p95、最大值、缺样数及测量口径；分开录屏帧时间与能按 drawable 身份核实的呈现时间。从同一可见内容独立核净位移和顺序。相关改动涉及裁剪、嵌套滚动、点击或焦点时，用受影响的正常操作核人能点到所见内容，既有权限和业务动作沿原 owner。可区分结果足以裁决就集中交付，未复现或采集不足的情形保留原状态。公共侧改进通过后给可识别的 SDK 和原件，工作台在讨论和真实素材页验作者手感；无物理样本时继续其它已授权工作。
- **归属及执行。** 使用已登记专项 `d8a3373afbe045f391e968ab0caa94f5`，先查现状，实修前在 v8 协调原子认领。公共 renderer/运行时只由 E 线实施，应用的消息列表、素材构建和实际作品由工作台原执行处理。两方复用同一反馈与基线。使用 `technical-judgment` 及消费侧 `cjgui-app-dev`，遵守 [共同实现](../../AGENTS.md#shared-implementation)、[验证投入](../../AGENTS.md#verification-value) 及 [产物容量](../../AGENTS.md#artifact-space-budget)；复用目录与夹具，同 target 和桌面串行。沿原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`，可按需用 6.1 Sol、6.1 Terra、Luna，数量和档位自选；H4 继续暂停，整包及重大升级只回 `01a1e807-5800-7b31-8021-b6c466972b7d`。

<a id="r72-scroll-area-delivery"></a>
## 184. r72 修正长正文聚焦时的相邻滚动反馈（2026-11-18）

自验通过并提交独立复核。工作台 build 37 的讨论中段和尾部在约 0.4 ms 发出视口请求，应用回调未修改声明。候选创建到接受耗时中位 61.0/67.1 ms，期间成批访问的是同窗正文来源。正常窗口里的焦点 A/B 和采样定位到 AppKit 准备器在同次批处理中逐步重复冻结和比较已接受文稿。现每步检查会话、场景、绑定、视口、焦点与选择等事实，每次主队列进入、批就绪和原提升门精确核对完整来源，无代次标记的临时属性变更仍可让旧候选失效。[整包报告](../../work/prototype-public-observation-20261114/r72-scroll-area-latency/README.md)

同源 20,582 UTF-16 单元、相同 24 张消息卡片，收件到场景接受中位 64.0→12.0 ms，可核 Metal 呈现 82.8→33.2 ms，首个正确录屏画面 84.7→33.6 ms，各 24 笔留存。高频候选 36/36 接受，按序至 72 pt、反向回 0，两处停顿稳定。原版本高频有两笔得不到独立单笔回执，实帧在停顿后仍追赶。正常窗口在偏移 254 pt 实际点到新进入视口的第 6 张卡片，正文下一次键入仍保留。[逐笔回执](../../work/prototype-public-observation-20261114/r72-scroll-area-latency/attribution/performance.json)

专项 `d8a3373afbe045f391e968ab0caa94f5` 提交 `0ab6c4c213cf402aaf37a0f05d7c0411`，代次 1，实修失败累计 0。SDK `ff6f4102…` 及签名普通消费已冻结，655 个锁定输入相对 r71 仅 macOS renderer 改变。保留约 652 MiB，已释放约 343 MiB，宿主约 150.7 GiB 可用。工作台实际讨论与「素材与笔记」作者手感仍待当前候选验证。讨论离底回拉及旧正文录像跳行保留原件与原范围。[交付冻结](../../work/prototype-public-observation-20261114/r72-scroll-area-latency/frozen-files.json) · [反馈回执](../../work/prototype-public-observation-20261114/r72-scroll-area-latency/feedback/submit-result.json)

<a id="r72-scroll-area-review"></a>
## 185. r72 公共滚动修复通过，工作台候选 48 确认素材页仍有迟滞（2026-11-18）

独立核过 r71/r72 冻结的 868/3,651 项、两份签名应用及全部 655 个 SDK 输入。同源长文稿聚焦时，公共窗口旁栏 24 笔慢滚的收件至场景接受中位 64.0→12.0 ms，至实际 Metal 呈现 82.8→33.2 ms，至录屏首个正确位置 84.7→33.6 ms。两版分别有 23 个非零 Metal 呈现和 24 个匹配录屏位置。一次同步批内完整来源核对由 9 次减到 2 次，新的准备调用和正式提升仍精确核来源。修后高频 36/36 接受，录屏共采到 25 个累进位置。裁剪、点击第 6 张卡片及原正文续写已核对。[公共修复、适用条件与原数](../../work/prototype-host-workspace-20261110/guidance-review-20261118/scroll-latency-r72/REVIEW.md)

工作台已从 r72 SDK 构建候选 48。真实讨论中段和尾部各 24 笔均接受且逐步移动，收件至首见位移中位分别为 85.3/86.8 ms，正文为 51.5 ms。素材页同期 24 笔只有两次场景接受，显示一去一回各 40 像素，布局中位 134.82 ms。这些是同一进程的受控系统输入。作者手指操作和惯性留给工作台核验。第 1 代公共修复已审过，按新版本素材原件在同一反馈 `d8a3373afbe045f391e968ab0caa94f5` 继续办理，失败累计 0。[候选 48 独立复算](../../work/prototype-host-workspace-20261110/guidance-review-20261118/scroll-latency-r72/workbench-48.json) · [两项裁决与读回](../../work/prototype-host-workspace-20261110/guidance-review-20261118/scroll-latency-r72/feedback-result.json)

<a id="r73-scroll-content-layout"></a>
## 186. r73 普通 macOS 应用能持续滚动复杂资料卡，并操作眼前这条记录

**本包交付。** 用公开 SDK 做出一件正常可运行的资料浏览器，用户能在长短混合、会换行、带状态和操作的卡片中慢滚、反向、停住，并点开所见记录。处理已经在工作台同版素材页实证的高布局成本，把可复用的实现或经过验证的公开接法交还应用方。r68–71 已验的发布、原型升级和系统文件打开可继续复用。r72 已解决长正文同时聚焦时的一处共同开销。本包推进首版普通应用的长列表、真实交互响应和相同记录身份。 [首版能力](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version) · [实际素材页构造](</Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/06-authoring-graph-and-settings/build/48/source/views.cj:1935>)

- **从已有反例开始。** 候选 48 素材页节点 360000，已接受场景 622 个节点，应用构建中位 0.97 ms，布局 134.82 ms，p95 为 146.26 ms。第 10 笔接受偏移 40，第 24 笔接受 0，另外 22 次准备被取消。公开消费者保留真实资料卡的行高、文字折行、状态、动作及相近的场景复杂度。先在冻结 r72 上把一次偏移变化沿派发、供数据、布局、候选替换、接受和可见位移对应起来。区分单纯滚动未变内容、内容或宽度真正变化，明确主要花费在哪个调用和哪一方。使用现成的工作台 48 及 r72 讨论原件作对照，执行者只操作自己的消费者。[原进程日志](</Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/06-authoring-graph-and-settings/verify/scroll48-timed/launch.log>) · [素材页已有逐笔及捕获帧](</Users/jiangxuanyang/Desktop/小说工作台/artifacts/round-20261118-ui-rebuild/06-authoring-graph-and-settings/verify/scroll-probe/scroll48-timed-materials/latency.json>)
- **依归属选择改动。** 检查公共 ScrollArea 对纯偏移更新的布局、测量复用和失效边界，先复用已有 scroll layer、共同布局及普通场景接受机制。针对工作台当前逐项声明整页卡片的接法，按需要用同一数据和宽度对照公开的变高虚拟列表。该入口已有共享 viewport、按需构建和按稳定 key 显露。若普通公开路径确有可免的重复布局、过期候选反复耗时等开销，先用可区分的反例验证再修责任模块。若现有公开方式已能承载，交付实际源码、接线办法和真实收益，由工作台决定如何接自己的页面。若两段成本均存在，按实测分别给归属，优先完成能改变持续反馈的一段。 [共享视口与变高列表](../../runtime/cjgui/LAYOUT_PRIMITIVES.md#固定与变高虚拟列表的共享视口) · [公共窗口](../../runtime/cjgui/src/composable_ui_window.cj) · [滚动和重建的既有回归](../../runtime/cjgui/src/composable_ui_scroll_rebuild_test.cj) · [共同实现入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)
- **验用户能做的事。** 同一组卡片、窗口、滚动输入和路线下，报实际构建行数或布局工作量、布局时间、取消/接受和可见位移。保留首动、持续、反向和停住，画面在手势途中应有与方向相符的中间位置，点击新露出的记录须落到相同稳定 key 并进入真实业务动作。变高列表的远端显露走同一 viewport，按已接受的行和几何核实可见与点击。内容或可用宽度真实改变时检查受影响行重排、裁剪和命中，保留原草稿及其它记录。数值以同版可核原件报告；高频帧合并、合成输入、物理手感分别写实。基线已能达到交付效果时，公布其工作接法和适用范围即可。
- **归属和回传。** 在 `novel-workbench/d8a3373afbe045f391e968ab0caa94f5` 沿素材原件接续，开工核原单，实修前由实际 owner 原子认领，保留第 1 代已验范围。共同运行时、native 或公开入口只由 E 线改。素材业务、章节草稿与实际工作台接入归工作台。本轮只回当前指导 `01a1e807-5800-7b31-8021-b6c466972b7d`，由原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 负责实现、自验和整包交付，可按需选 6.1 Sol、6.1 Terra、Luna 及档位。H4 继续暂停。按 `technical-judgment` 核已有机制和必要的本地参考，SDK 消费走 `cjgui-app-dev`。复用本线输出和采集，按实际身份串行 target 和桌面，保留关键失败及必要原件；默认每线新增保留 ≤10 GiB、峰后可用 ≥20 GiB，收尾交实际空间。[产物容量](../../AGENTS.md#artifact-space-budget) · [验证投入](../../AGENTS.md#verification-value)

<a id="r73-scroll-content-delivery"></a>
## 187. r73 资料卡连续滚动、重排和点击已提交独立复核（2026-11-18）

同源 68 张资料卡，整页 622 节点。r72 候选反复淘汰文字测量并从头遍历，r73 在 renderer 会话内复用前次有效布局的有界标量测量。三对独立 4 pt 滚轮的布局中位 538.708→12.023 ms，收件到首个对应画面中位 637.673→75.687 ms。r73 慢滚 24/24 接受且可见，0→48→0 pt 停顿稳定。整页 16 ms 高频仍只有 4 次接受、3 个可核画面，切窄一次布局 325.758 ms。[报告](../../work/prototype-public-observation-20261114/r73-scroll-content-layout/README.md) · [逐笔复算](../../work/prototype-public-observation-20261114/r73-scroll-content-layout/attribution/performance.json)

公开变高列表接共享视口及稳定 key，声明真实最小行高 96 pt，近顶部准备 9 张并发布 6 张。r72 和 r73 均接受高频 36/36，实际窗口停在 72 pt 后反向回 0。两条路线通过内容改长、808→542 pt 切窄、裁剪和点击新露出的资源 5，388 字节草稿逐字节保持。变高路线显露并点击资源 56。工作台候选 48 原始素材反例保留，工作台接入、惯性和作者手感由其原 owner 复验。

反馈 `d8a3373afbe045f391e968ab0caa94f5` 第 2 代提交 `7a45bf24bfe04eaca9b0d01e579d4823`，实修失败累计 0，r72 第 1 代已复核范围保留。新 SDK `b4d00a0a…` 有 655 个锁定输入和 683 项导出，两处生产源码变化。r72 冻结的 3,651 项和三份正常签名应用已核，定向测试通过。此次保留约 487 MiB，收回约 387 MiB，宿主约 148.8 GiB 可用。[提交回执](../../work/prototype-public-observation-20261114/r73-scroll-content-layout/feedback/submit-result.json) · [冻结清单](../../work/prototype-public-observation-20261114/r73-scroll-content-layout/frozen-files.json)

<a id="r73-scroll-content-review"></a>
## 188. r73 公共资料卡复核通过，工作台候选 49 已验证公开变高列表（2026-11-18）

相同应用源码、68 张卡，普通整页三对单笔滚动的布局中位 538.708→12.023 ms，原生收件至录屏首见该位置 637.673→75.687 ms。r73 普通慢滚 24/24 接受并显示；名义 16 ms 密集输入只接受 4 次，最后的回零在录屏结束约 454 ms 后才被接受。已有变高列表在 r72、r73 都能 36/36 接受至 72 点再反向归零，30 Hz 录屏分别捕获 26、25 个累进位置。重排后点击资源 5、远端显露并打开资源 56、原草稿保持已核。纠正测试计数：通过的定向用例为 1 个，包含 136 个测量键；单独的富文本键失效按源码核对。[独立复核](../../work/prototype-host-workspace-20261110/guidance-review-20261118/scroll-layout-r73/REVIEW.md) · [两条路线与原始读回](../../work/prototype-host-workspace-20261110/guidance-review-20261118/scroll-layout-r73/independent-checks.json)

小说工作台已经在候选 49 用 r72 的公开变高列表接通真实素材页。37 张卡，受控精细滚轮 24/24 逐笔接受并各移动 4 像素。布局中位由候选 48 的 134.82 降到 1.69 ms，收件至首见位移中位 57.43 ms。两种窗口宽度实际点击后分别仅 `mat-515`、`mat-516` 归入第 420 章，原正文和版本 v5 保持。第 2 代 `d8a3373a…` 已审过，失败累计 0。正式版本、物理惯性和作者手感仍由应用方验。下一包转入普通作者能交付的数据驱动原型。[候选 49 原件复算](../../work/prototype-host-workspace-20261110/guidance-review-20261118/scroll-layout-r73/workbench-49.json) · [反馈裁决](../../work/prototype-host-workspace-20261110/guidance-review-20261118/scroll-layout-r73/feedback-result.json)

<a id="r74-authorable-record-collection"></a>
## 189. r74 普通作者用公开项目声明制作可筛选、可编辑的变高资料集合

**交付一件仓库外作者能制作并发布的资料应用。** 作者准备一组真实的长短记录，用项目文件声明标题、摘要或明细字段和行内呈现。发布后，人能按标题筛选、定位远处的指定记录、点击眼前的卡片、编辑详情并保存；授权的外部调用能读到同一条业务记录及变更。目标是把 r73 已证明的变高列表接进快速原型作者平时使用的公开入口。记录 key、选中项、草稿、Apply、保存和外部能力均沿用已有归属。[首版框架方向](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version) · [公开建项和发布](../../runtime/cjgui/examples/prototype_host_app/macos_publish/README.md)

- **从正常作者入口补缺。** 现有项目已支持外部记录文件、稳定 id、标题和筛选字段。宿主普通记录列表已有固定行高虚拟列表；素材卡视图已有 `ScrollArea + Wrap` 的网格。已编译的 `generated_collection` 也能用手写或生成结构操作同一集合。先查当前安装的同版 SDK 与公开配套，确认作者可复用的接法。为需要自然高度内容的资料列表提供明确、可选的公开呈现方式，以最少必要声明和既有绑定完成。旧项目的固定列表和卡片网格沿用原有表现。若已有声明足够，直接用公开写法交出发布成品。 [现有记录列表](../../runtime/cjgui/examples/prototype_host_app/src/prototype_controller.cj:942) · [现有卡片网格](../../runtime/cjgui/examples/prototype_host_app/src/prototype_controller.cj:1026) · [记录和筛选来源](../../runtime/cjgui/examples/prototype_host_app/src/prototype_session.cj:332) · [已编译的共同集合](../../runtime/cjgui/examples/generated_collection/README.md)
- **用同一组业务记录贯穿两种操作。** 复用记录 owner、现有筛选/选择及列表行版本、共享 viewport、按稳定 key 显露、窗口接受、详情草稿和持久化。在声明里引用原字段，行随实际换行和宽度重排。最小行高若可由真实行结构推出，在接法中给出依据。显露须针对当前筛选后的活动源，检查已接受的对应行再点；隐藏或不存在的 key 给真实结果，原选择、草稿及业务记录保持。业务规则、写权和提交仍归原 owner。 [公开变高列表与显露](../../runtime/cjgui/LAYOUT_PRIMITIVES.md#固定与变高虚拟列表的共享视口) · [r73 同版正常消费](../../work/prototype-public-observation-20261114/r73-scroll-content-layout/application/candidate/src/materials.cj)
- **按作者的完整交付验一次。** 使用仓库外的普通项目和同版可发布宿主，用声明与自己的数据做出资料应用，提供可直接运行的签名成品和作者实际使用的最小项目。记录从建项到可交互窗口、到可分发成品的实际用时，并说明预编译宿主的使用。用足够跨多个屏幕的不同长度条目，在同一应用中筛选、按稳定 key 显露远处记录、实际点击，修改会换行的字段并 Apply。核读业务原件、外部读回、可见标题或摘要、保存和新进程重开。调整一处呈现或可用宽度，用所见行、点击归属及原草稿检验同一份声明。记录一次实际构建行数与显示条数。r73 的高频数据和工作台候选 49 的实测可直接复用。[公开发布流程](../../runtime/cjgui/examples/prototype_host_app/macos_publish/README.md) · [工作台已验公开接法](../../work/prototype-host-workspace-20261110/guidance-review-20261118/scroll-layout-r73/workbench-49.json)
- **执行和归属。** 使用原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3`，按需选 6.1 Sol、6.1 Terra、Luna 及档位。普通消费使用 `cjgui-app-dev`，技术取舍用 `technical-judgment`。需框架改动时沿公共归属及 v8 原单或已确认的新观察办理。工作台业务与正式发布由原应用 owner 负责，H4 继续暂停。遵守[共同实现](../../AGENTS.md#shared-implementation)、[验证收益](../../AGENTS.md#verification-value)和[容量约束](../../AGENTS.md#artifact-space-budget)，复用一个正常构建目录与可识别的自有窗口；默认每线新增保留 ≤10 GiB，峰后空间 ≥20 GiB，交付附实际空间。整包及需裁决的问题只回当前指导 `01a1e807-5800-7b31-8021-b6c466972b7d`。

<a id="r74-authorable-record-collection-delivery"></a>
## 190. r74 资料册从声明走通真实窗口、编辑和发布（2026-11-18）

单窗口列表加可选 `records.summaryField`，按现有文本字段 ID 以已应用值生成变高摘要。接公开共享 viewport、活动筛选源和稳定键显露。原先同比例宽窗带筛选切窄触发窄头部重复节点，现清除与展开各自独立。旧固定资产列表与三列素材网格实际验证。字段 ID 与另一字段源属性同名的反例已核。[作者项目](../../work/prototype-public-observation-20261114/r74-authorable-record-collection/project) · [正常签名成品](<../../work/prototype-public-observation-20261114/r74-authorable-record-collection/release/潮汐站资料册.app>)

成品 64 条筛为 22 条。隐藏和不存在的键保留原选择、原草稿。实际定位并点击 `station-58`，owner 3057，摘要 Apply 高度 21→72 pt。816 pt 窄窗把侧栏换成全宽列表，摘要改为 38 pt，点击归属及第一条草稿保持。磁盘 64 条只改目标摘要，新进程按同一项目恢复并可读回。一次重开后定位调用构建 25 次、涉及 20 条，最终视口显示 4 条。这次验收通过系统辅助功能发出窗口动作。[逐条核对与重开](../../work/prototype-public-observation-20261114/r74-authorable-record-collection/verification/recipient-verified.json)

使用冻结 r73 SDK，配套有 51 个宿主输入，一次性准备 66.367 秒。复用时从建项到交互 4.585 秒、到签名 7.652 秒，演练使用准备好的项目内容。窄窗反馈 `9a8d7a22a5194ad38605749fb1b3fead` 提交 `bafd252d134a4158acbfb26e811a4fd1`，实修失败 0。保留约 169 MiB，释放约 45 MiB，宿主约 149.0 GiB 可用。[实现及适用范围](../../work/prototype-public-observation-20261114/r74-authorable-record-collection/README.md) · [复核提交](../../work/prototype-public-observation-20261114/r74-authorable-record-collection/feedback/submit-result.json) · [冻结清单](../../work/prototype-public-observation-20261114/r74-authorable-record-collection/frozen-files.json)

<a id="r74-authorable-record-review"></a>
## 191. r74 资料册普通链与窄头部通过，合法记录键定位需补修（2026-11-18）

仓库外项目、冻结宿主及签名成品对应。64 条记录筛为 22 条，以 `station-58` 定位、点击并在 owner 3057 应用编辑。宽窄实际摘要高度 21→72→38 点，另一记录的草稿保留。独立解码会话，与原种子逐条比对仅目标摘要改变，新进程恢复同一记录。旧固定列表和三列卡片继续可用。一次性预编译宿主 66.367 秒，用准备好的数据和声明，从建项至可交互 4.585 秒、至签名 7.652 秒。原窄头部反馈 `prototype-host/9a8d7a22a5194ad38605749fb1b3fead` 第 1 代已独立通过，失败 0。[复核、作者项目与成品](../../work/prototype-host-workspace-20261110/guidance-review-20261118/author-records-r74/REVIEW.md) · [原单裁决](../../work/prototype-host-workspace-20261110/guidance-review-20261118/author-records-r74/feedback-result.json)

指导独立用同一发布配套构建了正常 64 条项目，只将第二条记录的稳定键改为 `key`。真实窗口中定位输入框和该记录标题按钮均公开为 `prototype-record-key`，资源号也均为 1。显露远端后，目标标题已经离开列表，同标识的输入框仍在列表上方。现有结算可将其当作已显露依据，且新请求可能先读旧场景。此次无争用返回最终到达了正确行。窄列表在途被隐藏时的状态文字另由源码确认。通用定位验收留待下一包，原正常示例与窄头部的结论保留。新反馈 `prototype-host/e4af8ef04e074d26b7af90d44e13215b`。[实窗对照](../../work/prototype-host-workspace-20261110/guidance-review-20261118/author-records-r74/reserved-looking-key/runtime.json) · [谓词与证据边界](../../work/prototype-host-workspace-20261110/guidance-review-20261118/author-records-r74/reserved-looking-key/predicate.json)

<a id="r75-author-create-record"></a>
## 192. r75 同一资料册支持运行时新增记录，同时收口真实定位回执

**交付一件能继续收录资料的正常签名应用。** 普通作者在项目声明启用「新增记录」。使用者在窗口新增、填写、Apply、保存和退出。应用显式开启既有本地协作后，外部调用也经相同业务入口新增另一条，可由人在同一窗口继续编辑。重开后种子和新记录可筛选、按稳定 key 找到，读到的是同一条已保存的业务记录。把 r74 的定位身份问题与新增记录的选择一起处理。[单窗口作者起点](../../work/prototype-public-observation-20261114/r74-authorable-record-collection/project/prototype.json) · [首版方向](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version)

- **先修受影响的定位判定，独立工作同时推进。** 沿新反馈 `prototype-host/e4af8ef04e074d26b7af90d44e13215b` 开工查询，实修前原子认领。第二条合法键 `key`、远处原记录以及一次被取代或隐藏的在途请求能判别错误。让宿主把本次请求与活动列表、可点击的记录标题、稳定业务身份和实际接受的可见几何联系起来。已在视口内的真实目标可以直接核实；屏幕外目标要有之后实际接受的对应结果。列表收起、查询改变或新操作接管时及时结束或取代旧状态。避免通过禁止作者使用 `key`、改造全部业务键或只改状态文案解决这个冲突。实证真实控件，不把普通无争用返回正常计作旧缺陷已排除。沿用 r74 对 `station-58`、窄头部、旧项目和保存重开的原件。[冻结宿主的定位与结算](<../../work/prototype-public-observation-20261114/r74-authorable-record-collection/Prototype macOS Kit/host/src/prototype_controller.cj:1814>) · [独立复现](../../work/prototype-host-workspace-20261110/guidance-review-20261118/author-records-r74/reserved-looking-key/runtime.json)
- **复用已有新增业务及公开协作。** 工作区已有 create 命令、字段检查、稳定键和失败回滚；单窗口宿主已持有源记录、各自草稿、应用动作和公开能力。先核 `canCreateRecord/createRecord`、空集合的占位 owner、当前选择、筛选、行版本和已授权外部动作。按实际声明和窗口动作把可复用部分接通。键由同一业务 owner 分配或校验，并明确新条目在既有筛选中的表现；保留原记录草稿，错误输入返回具名结果。新动作有明确的作者开启方式，原未声明项目沿原功能和协作权限运行。现有工作区创建可读作实现参考，本包作用于已发布单窗口，H4 保持暂停。[记录 owner](../../runtime/cjgui/examples/prototype_host_app/src/prototype_domain.cj:739) · [工作区已有命令](../../runtime/cjgui/examples/prototype_host_app/src/prototype_workspace_command.cj:42)
- **补足单窗口持久化。** 当前 `restoreSessionState` 先核会话对象数等于初始对象数，直接加入运行期记录不足以支持可靠重开。沿既有会话封装、种子声明、保存与损坏恢复机制处理原项目和动态记录，先校验完整形状、稳定键和字段，再接回各自 owner、选择和草稿。兼容已有只含种子记录的会话。保存的目标仍是应用自己的数据；拒绝输入、保存失败或读回失败时保持原有效数据及其可恢复性。按实际受影响的路径选一个足以判别部分写入的反例。[单窗口现有恢复入口](../../runtime/cjgui/examples/prototype_host_app/src/prototype_domain.cj:1217) · [已有动态记录恢复](../../runtime/cjgui/examples/prototype_host_app/src/prototype_domain.cj:1176)
- **把新增交给真实使用者。** 由仓库外声明发布成品，在正常窗口新增一条长短混排的资料并编辑 Apply；启用本地协作后从公开目录发现并调用同一业务入口再新增一条，核稳定键唯一、两个 owner 独立，人能接着选中并编辑。带一份原草稿、一个被过滤的记录及不合法的新增，核不会误操作眼前以外的记录。正常保存、新进程重开，从会话文件和公开读回核两条新增数据、原记录和必要的筛选或选择。以一个旧项目或旧会话核受影响的兼容入口。把真实作者输入、是否预编译及实际使用边界写清。发布源码、同版配套和原件集中交付；本包的业务动作是「新增」。[已有作者发布工具](../../runtime/cjgui/examples/prototype_host_app/macos_publish/README.md)
- **执行和回传。** 原执行 `01a1e33e-7895-77b2-8017-8cb7f6f7d5a3` 负责整包实现与自验，可按需选 6.1 Sol、6.1 Terra、Luna 及档位。需要时用 `technical-judgment` 核既有实现及代价，正常 SDK 消费使用 `cjgui-app-dev`。按[共同实现](../../AGENTS.md#shared-implementation)、[验证收益](../../AGENTS.md#verification-value)及[容量约束](../../AGENTS.md#artifact-space-budget)，复用正常构建及证据入口，同 target 与桌面串行，默认新增保留 ≤10 GiB、峰后 ≥20 GiB，收尾给实际空间。定位未通过之前保留其未验状态；可独立的新增与持久化照常推进。整包、技术升级仅回当前指导 `01a1e807-5800-7b31-8021-b6c466972b7d`。

<a id="r75-author-create-record-delivery"></a>
## 193. r75 资料册支持运行时新增记录并收口定位回执（2026-11-27，执行者自验，待独立复核）

单窗口列表声明 `records.allowCreate: true` 后，人点「新增记录」或外部经公开 `CREATE_RECORD`（目标资源 2000，可选 `key`）走同一业务 owner 新增。新记录取字段默认值、成为当前选择并清除筛选；空列表占位表单内容随首条记录保留，原记录草稿按各自键保存。会话写入 `createdKeys`，恢复先整体校验形状、键唯一、选择、列数和数量再接回各 owner；无 `createdKeys` 的旧会话照常恢复，载入失败拒绝保存并保留原文件。定位只接受同视口列表子树内、按钮且动作为 `SELECT_RECORD`、已启用、完整落在列表和自身裁剪内的同记录标题；远处只认请求之后新接受的场景，滚动、筛选、点选、新增、列表收起、清除筛选和新请求都会结算在途状态。外部键首尾带空白按 `invalid_record_key` 拒绝，会话文件解析未改。[实现及适用范围](../../work/prototype-public-observation-20261114/r75-author-create-record/README.md) · [作者项目](../../work/prototype-public-observation-20261114/r75-author-create-record/project) · [签名成品](<../../work/prototype-public-observation-20261114/r75-author-create-record/release-final/潮汐站收录册.app>)

新增 26 个单测，全量 74/74 通过；两次故意改坏实现（去掉按钮/动作/裁剪条件、去掉会话键唯一校验）都变红并已恢复。定稿成品真实窗口新增流程 46/46 核对通过，覆盖原草稿、旧格式会话重开、筛选筛除、三次不合法外部新增被拒、人与外部各新增并应用、独立解码会话和新进程重开；定位七个场景全部通过，同名冲突场景中定位前 `prototype-record-key` 只有输入框，`requested key=key` 后 `accepted key=key` 且成功时标题按钮在列表内，取代、收起、筛选变化和滚动接管四种在途均及时 `cancelled`。滚动接管最初因合成滚轮送不进应用未形成交错，改投系统 HID 事件流后一次形成。[单测全量](../../work/prototype-public-observation-20261114/r75-author-create-record/verification/unit-w3/evidence-full/cjpm-test-0.log) · [新增核对](../../work/prototype-public-observation-20261114/r75-author-create-record/verification/create-verified-final.json) · [定位七场景](../../work/prototype-public-observation-20261114/r75-author-create-record/verification/reveal-run/reveal-verified.json)

定稿配套 `Kit-r75-final` 的 `source_sha256` 为 `c8ba4267480a48139c33c6c18e26c080e7a94c6565763f94415959f494ec33dc`，预构建宿主可执行文件 `ed3bf7dec861635db4a4512918bade1eac0265e55b9a126f454f61b41c18834e`，成品可执行文件 `8a512df674f45a644a0a0cd9945e4587a216598f377d3e05ea719143c5e4690a`（bundle id `org.example.cjgui.r75.tidal-station-log`）。框架沿用冻结 r73 SDK `b4d00a0a…`，本次未改框架源码。空种子项目首条收录只有单测；同名标识仍靠角色区分；新增后列表不自动滚动到新行；真窗口验收为系统辅助功能与合成输入；其他平台未验。反馈 `e4af8ef04…` 的修复 attempt `bc8b3511…` 为 passed、失败计数 0，submission `e23cd9d3…` 已 `pending_review`；两条易用性观察另登记为 `11b6f487…`（不自动滚动）与 `83563e40…`（标识同名）。退役本 round 三个被取代目录和三个临时目录约 62 MiB，当前保留 133 MiB，宿主可用约 234 GiB。[冻结清单](../../work/prototype-public-observation-20261114/r75-author-create-record/frozen-files.json) · [复核提交](../../work/prototype-public-observation-20261114/r75-author-create-record/takeover-20261127/submit-result.json)

<a id="r75-author-create-record-review"></a>
## 194. r75 独立复核通过，滚动接管记为复核未复现（2026-11-27）

批准。反馈 `e4af8ef04…` 认领时的验收逐条成立，并由复核线程在定稿成品上独立复跑确认：同名键定位只接受活动列表内的同记录可点标题，复跑时定位前身份 `prototype-record-key` 只有输入框，原始跟踪为 `requested key=key` 后 `accepted key=key`；已在眼前的目标再定位只有 `already_visible`；远处只认请求之后新接受的场景；筛选变化、列表收起和新请求三种在途各一次形成交错，均为 `cancelled`，之后没有旧请求的 `accepted`；筛除与不存在的键返回具名结果，没有发出请求，选择与草稿不变。submission `e23cd9d3…` 由复核线程 `zcode:sess_2b9a5a9e…` 批准为 completed，失败 0。

复核独立核过的内容：逐行读了上一任实现相对 r74 冻结配套的差分，本 round 新增的实现改动只有三处，即 `prototype_runtime.cj` 补 `std.unicode` 导入、`prototype_controller.cj` 三个判定函数改为包内可见、`createAuthorRecord` 拒绝首尾空白键；仓库的框架源码与 native 共 452 个文件、公共操作核心 27 个代码文件与冻结 r73 SDK 逐文件一致，单测的编译基础与交付宿主相同；冻结清单 80 项哈希重算一致，提交后写集内文件未变；`create.py` 与 `reveal.py` 复制到独立目录各自复跑，新增流程 46 项再次通过，会话文件由复核者自己解码，定位 R1 至 R5、R7 均复现。

滚动接管（R6）不计入复核通过项。执行者有两次原始观察为 `requested` 后 `cancelled`，原始 stderr 已核对；复核者共 17 次尝试，无在途请求时滚轮确实送达并滚动了列表，但有在途请求时每次都先 `accepted`，未复现。这是滚动事件与定位接受之间的先后竞速，触发窗口约一到两帧；不视为缺陷，也不写成已验证，且不在该 issue 的验收条件内。其余未验边界与 §193 相同。[复核记录](../../work/prototype-public-observation-20261114/r75-author-create-record/review-20261127/REVIEW.md) · [复核结果](../../work/prototype-public-observation-20261114/r75-author-create-record/review-20261127/review-result.json) · [复核者复跑的新增流程](../../work/prototype-public-observation-20261114/r75-author-create-record/verification/create-verified-review.json)

接续：原型宿主到 r75 为止不再加功能，保留为参考消费者。下一阶段转入首版收口，从冻结 r73 SDK 的《macOS 首版候选公共子集》出发。

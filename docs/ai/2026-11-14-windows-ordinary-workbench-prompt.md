# Windows 普通工作台与运行时界面编辑接入（2026-11-14）

交给原 Windows 执行 AI 的下一整包任务。沿既有真机、SDK 和工作目录继续，不新开执行线。本阶段推进可复用的普通工作台组件与运行时界面编辑，必要旧问题随包完成；不把每条补证拆成独立阶段。

**2026-11-15最新接续见[可复现SDK与公开消费提示词](2026-11-15-windows-reproducible-sdk-public-consumption-prompt.md)。** §9的两窗输入往返已独立通过，三条旧认领已释放为unclaimed。d3d8仅剩共同层结构失效补证：本轮WM_SIZE先走native取消，helper线程GetCapture也不能证明目标窗口捕获状态。当前候选22f764b4/fa51b12f，保留所有适用绿线；后文旧候选与要求作为阶段历史，不重复执行已完成项。详见[独立复核](../../work/windows-workspace-collaboration-review-20261114/final-s9b-20261115/REVIEW.md)。

## 1. 起点、范围与复用

先读 [AGENTS](../../AGENTS.md)、[ACTIVE W](../../runtime/cjgui/ACTIVE_DIRECTION.md)、[preview16 复核](../../work/windows-workspace-collaboration-20261113/REPORT.md#preview16-independent-review)和本页。加载宿主实际可访问的最新版 `cjgui-app-dev`；技能更新与应用 SDK 更新分开核对，按实际依赖识别/检索。开工查统一反馈，实修前认领窄写集；实际线程身份、旧失败累计与独立复核规则不变。

冻结 preview16：manifest `078bdfaea301212b22cd7ba1c82785e18eef958f878375e83484f4bb8bb28b0b`，EXE `47ee59c3c242f48626866e2ae22bd0a2f018a1b9bf84276eb93f82c71f0e98c9`。保留 preview13 RED。现有应用 `D:\cjgui\验收 20261113\应用 工作区工作台`、构建根 `D:\cjgui\work\ws-final10-build` 继续复用；新候选不得覆盖仍需复核的冻结原件。

沿[共同资产导航](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)复用：

- `CjguiWindowsWorkspaceHost`、每视图上下文、共同文档 owner、targeted 客户端与既有 workspace 模板继续使用。
- 普通组件与布局取共同 `composable_ui`；列表/详情、split/tabs 和 owner 适配参考现有 `prototype_host_app`，迁移公共机制与同版配方，不复制整个 Mac 产品状态机。
- 界面结构、文档保存/载入和历史沿已有 generated workspace、公共客户端/界面文档及共同工作会话接通。业务撤销与 UI 结构撤销保持各自归属。
- 先核实际依赖闭包与稳定来源，再按文件哈希导入必要公共源；Windows 冻结包作为消费边界，不另生长期核心。Mac 在途公开观察任务及动效写集不接管、不整树覆盖，不要求 Windows 追每个在途特性。

阶段结果应是普通应用能通过 SDK 消费这些能力，而不只是一个更大的样例。

## 2. 先收束 preview16 的必要接缝

三条原提交已由指导实际退回 `rework`，本次均 `repair_failed=false`；不是等待复核未处理。966e/a04f 等已批准项不重开。

### 2.1 441a：保留功能绿线，仅校正并重交证据

独立复算已确认外部前插/续输、拖选替换、折叠后插入、键盘扩选替换完整字节一致。无需为本条重建或重跑五条链。

原 submission `e55015ce…` 引用的 SUMMARY 在提交后从 `e9a12f0c…` 变为 `35f3acaf…`；用已验原件生成不可变的窄摘要并重新提交。`after_AA.json` 实际已被后来拖选结果覆盖，不能称该中间文件通过；外部修改后与最终正文仍可由原基准和完整操作序列独立算出。REPORT 的 BB 范围应按原日志写 `19..19/20..20`，不是 `128/129`。`app_pin_sha256` 若为整个配置文件哈希，须另列真正的 `sdkManifestSha256`。

先完成摘要、文档及全部证据校正，再 attempt/submit。后续观察追加到新文件，不能继续覆盖 submission 已冻结的文件。若同一模板还要修改，汇合后再提交，避免刚提交又撤回。

### 2.2 b009：恢复后的第一笔输入

冻结 open/closed 输入与 installed `5:5/20:20`、`7:7` 的对应关系已有证据，保留。具体疑点是 `restore/closed-stdout.log` 在 installed `7:7` 后，五次已送达 Left 返回 `at_document_start sel=0:0`。后来在默认 A 点击后的键盘成功，不覆盖这段恢复路径。

先核原驱动/焦点历史，排除中间确实改变了位置的操作。若不能由原件解释，只做一条同候选短链：冻结 closed 输入 → 恢复 B 7:7 → 不点击/重聚焦 → Shift+Left → 替换一个字符 → 完整 owner/client 字节比较。成功就保留原实现；失败则沿共同文本会话与 native 安装接缝修复。

已有源码线索：公开 `requestTextSelectionRestore` 的请求默认不提交新的 semantic selection；模板在请求成功时先写 view。检查是否只更新了 native/view 而共同键盘会话仍为0。应复用已有 accepted 选择事务及真实完成结果，统一版本/绑定/选择；不能应用直接维护第二套正文或选区状态机，不能靠点击、置尾、延迟掩盖。根因明确后在共同归属或正确调用方最小修改，并带入本阶段最终包。

### 2.3 f3936c12：尺寸单位与窄窗可达性

正文内部滚动 `001→037` 已看图确认，默认/较宽缩放画面可读，保留。尚欠两点：

- 声称物理 `700×560` 的 PNG 为 `1575×1260`，`900×650` 对应 `2025×1462`。说明截图是否缩放、坐标是否虚拟化；记录 DPI awareness 调用是否成功、实际线程上下文、窗口/客户区/accepted 视口及各自单位。不能只凭调用过 DPI API 就断言根因已查清。
- 窄窗留存外层偏移，标题与首行动作部分在视口上方。保持同显示器 DPI216，补一次外层回顶和必要动作操作，核正文区与外层滚动各自归属；不要求多 DPI 矩阵，也不以清零全部视图状态掩盖恢复错误。

两项合并为一次有限尺寸短链；若确有布局缺陷再修。跨重启精确滚动偏移仍允许后置，具名 fallback 不记通过。

## 3. 新能力：普通工作台的三个连续场景

在既有工作区消费基础上接通以下三组，不另造大产品，也不增加无关控件目录：

1. **列表—详情共同操作。** 复用 Mac 现成的列表/搜索/稳定 key 机制与字段 owner。普通窗口可筛选、选择、编辑、Apply/Cancel，空结果有正常反馈；外部按公开目标读到当前选择、草稿与正式值并接续操作。至少两个业务对象验证切换不串，应用规则仍定义一次。只读、非法字段和过期版本保持具名拒绝与状态不变。
2. **工作区布局与视图。** 接通已有 split/tabs 或等价公共工作区组件，鼠标调整与切换后继续编辑；选择和草稿属于正确对象/视图。宽窄尺寸下工具/状态/必要动作可达，正文或列表获得剩余空间，避免固定高度造成无意义空白。保持第二窗口可以正常继续工作。
3. **运行期修改界面与保存。** 通过同版公开入口对一个区域重排字段并增改说明，保持另一窗口/区域与已有草稿不串；核 accepted 结构与拒绝保旧。复用现有 UI 文档保存/载入和有界结构 Undo/Redo，重启后载入同一文档可继续操作。结构历史不暗中回滚业务 owner，失效旧 target 必须重新发现。已有共同能力未接通就补适配，不另造 JSON 解释器、历史栈或保存系统。

新能力进入本包公开声明、模板/最短用法和正常包外消费者；未支持或未验证的项目具名说明。库中有符号、样例里可见、公共客户端可消费及同版 SDK 已交付分别记录。

## 4. 顺带处理当前相关反馈

查询 `66650b90…`（targeted-only provider 前提/启动诊断）、`89c4521f…`（两类 target 语法）及 `fc30e764…`（混合表单状态行）。只在本包实际接入触及的责任处处理：已有文档已解决的用证据结案，公共 API 不清楚的补稳定说明/具名错误，仍有布局问题的最小修复。不要为了消灭队列重跑旧应用全矩阵，也不把有 workaround 写成底层已经修复。

技能自身待复核项和 Mac/H 反馈只读参考，不抢占；新问题若属于本目标，及时记录、定位并完成，超出范围则留下事实及后续归属。旧任务的 pending/rework 与当前可用能力分开说明。

## 5. 验证与同源交付

先用能区分根因的最小反例，再把相关改动汇合到一个候选；不要每补丁整包构建。代码/公共 API/native 变更按 AGENTS 做影响分析、受影响检查与必要 `cjpm build --skip-script`，同一 target 串行。新机制有不明责任时按导航查本地只读参考，不引入外部 GUI 框架依赖。

最终在真机中文/空格路径包外应用 + ASCII WorkRoot 完成一条连续链：列表选择 → 编辑草稿 → 公开客户端续接 → Apply/Cancel → split/tab 切换 → 运行期改区域 → UI 文档保存/载入与结构撤销/重做 → 关闭/重开继续使用。包含本轮修复影响到的恢复首键、范围/版本负控与窗口身份衔接；其他旧绿线引用其版本，不冒充新包全验。

完整正文/业务值用独立操作模型核对，输入、owner/client 读回和画面相互对应。公开消费使用随包入口与 descriptor，不靠私有临时驱动补产品功能；脚本客户端、执行模型实际调用、注入键鼠和系统 IME 如实区分。实际看图后按当前技能留显示收据；新的 UI 才审新画面，不重复纯证据补交的旧显示链。

只采普通负载的必要资源/耗时端点，延续已有基线，明确 handler/ready/present 边界；不宣称未经测量的性能提升。当前阶段不扩粒子/材质、完整读屏、多 DPI、跨窗拖放、安装签名或大文件工程。

## 6. 完成与收尾

先完成本页 §2 两条短接缝与证据校正，再持续推进 §3 新能力；不因待复核无人回复空等，独立的能力定位与接入继续。若真实正确性风险阻塞相关路径，只暂停依赖它的工作，按 AGENTS 集中升级。

集中交付实际新增能力、复用入口/必要差异、源码/包/应用身份、正常消费、反馈与边界。原阶段 REPORT 追加 preview16 校准；本阶段结果写本页末尾或一个集中报告，不开逐项执行卡。ACTIVE 仅替换 W ≤600字，不改 E/H。开发者 submit 到 pending_review，不自行 completed；指导无需再收到一轮同义收口确认。

遵守 [AGENTS 容量规则](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：复用当前真机和全局工具链（Windows1.1.5/Mac1.1.3分别记录），工作优先 `D:\cjgui`，SDK 若需独立目录仍放 D 盘。先计峰值、每线新增保留默认≤10GiB、峰后至少20GiB可用；复用构建缓存和小夹具，保留必要 RED/GREEN，输出归属与 finally 收尾接入实际驱动。只清本线确认不用的临时件与自有进程，报告保留/释放/余量。未授权不 stage/commit/push、不新开执行线、不外部咨询。

<a id="preview17-resume-decision"></a>
## 7. preview17 阻塞后的接续裁决（指导端 2026-11-14）

### 7.1 范围与已有成果

恢复原阶段，执行者仍为原 DSH 线程。本裁决允许为同一交付修正应用接线、必要共享框架/native 和公开声明；这属于原目标范围，不再因触及共享文件逐项请求授权。**保留窗口选择/编辑、公开 Apply/Cancel、运行期改结构、UI 文档保存载入/Undo/Redo及关闭重开验收。** 先复用现有公开机制，证明确有框架缺口才修共同责任入口。

保留 preview16 冻结身份和 preview17 当前普通工作台骨架。b009 的工作候选已由指导独立复算：68B 的 B 正文按 UTF-8 15..17→Z 得到67B、`2bb3f814…`，与7:7→6:7→5:7→RANGE_EDIT原件相符；不再从头试恢复方案。它仍须随最终包明确源码/EXE身份与受影响短链，不把工作候选视为最终分发通过。`internalRendererInstalledRangeSupported` 与其它 installed-source 能力分别核对，不能凭一个 false 推导所有 accepted 事务都不存在；最终同步必须绑定同一文档/版本/视图并保留恢复失败的处理。

### 7.2 先核最新技能与共同资产，接对公开动作

重新读取宿主实际最新版 `cjgui-app-dev`，分别记录技能与应用实际SDK来源。查询统一反馈并检查原认领，不清零失败历史，不抢占待指导/待复核线程。

重点读 `37d296f30c6c4ebea23c436adce21127` 的最新提交和返工：Mac侧已有公开表单动作的桥接，以及“控件编辑必须立即进入同一 owner 草稿”的反例。它目前 pending_review，只读参考，不把其 Mac结果当Windows通过，不接管该 issue。参考入口为：

- `runtime/cjgui/examples/prototype_host_app/src/prototype_bridge.cj` 的 `formActionDescriptors`、`executeFormAction` 和 `executeFromExternal`；复用已有 form binding 的 `applyExternalFieldIntent` / `executeExternalFormAction` 及具名拒绝，不照搬该产品的会话版本带。
- 同版 `shared_operation_core/cjgui_generated_client.py` 的 `GeneratedUiSession.invoke_action/action_signatures`；前者是 DOMAIN 动作，先读根 GET_CONTEXT，unknown_action 可在请求发出前产生。
- 当前 Windows `workspace_workbench/src/main.cj` 创建外部连接时绑定的是 `app.workspace` 文档 owner；A/B 的 `domain.cj` 虽有 EDIT_DRAFT_TEXT / SAVE_UI_DOC 等声明，尚未由这个根业务连接发布和分派。

因此先接应用的公开业务桥：通过已有 domain/provider/form binding，让已发布签名、授权、显式业务资源与实际执行指向同一 A/B owner，并保留文档 workspace 的原范围读写和定向区域能力。先找现成组合/委派入口，必要时补薄应用适配；不要另建正文、草稿或版本权威，不用当前焦点/最后构造窗口猜目标，不绕过客户端签名校验。若公开契约确实少了通用分派能力，以最小反例定位后修共同实现及同版客户端，不先设计另一套 Windows 协议。

另需修正当前 UI 文档钩子归属：两窗口控制器都对共享 `app.taskObjectB.setUiDocumentHooks` 写入捕获自己的闭包，后者会覆盖前者。由明确对象/区域服务拥有 UI 文档，动作携带并校验实际需要的资源/区域身份，复用现有 `CjguiUiDocumentWorkspace`、document session和有界历史。旧/关闭区域拒绝，不能悄悄写到另一窗口；业务 owner 的版本与 UI 结构版本仍各有权威。

先完成一条很短的公开正控：发现A/B和动作签名 → 编辑B草稿 → 读回B草稿、A保旧 → Apply/Cancel之一 → 非法或过期目标拒绝。它用于确认接线，不替代后面的真实窗口连续验收。

### 7.3 焦点读取按现有契约配置，不做旁路激活

共同 transport 的 `dispatchWindowInteractionRead/dispatchWindowInteractionTargetRead` 明确要求 `allowsAllResources("GET_WINDOW_INTERACTION")`，因为该投影包含全窗口的焦点、选择和层信息。模板当前对这个动作配置空资源列表+false，拒绝符合契约，并不证明焦点能力缺失。

在本应用授权范围内，可**只对这个只读动作**提供全窗口交互读取授权；其它写动作/资源隔离维持原约束，未授权客户端仍须拒绝。先核实际Windows包的同版实现，不直接修改transport绕过鉴权。若定位不需要该读接口，不额外把它设成完成门；不能用伪造ACTIVATE或设置内部焦点替代真实按钮操作。

### 7.4 嵌套按钮：一次有判别力的几何/事件定位

指导已登记 `443df1f0f5b140f78d3368496bfc2ed3`，分类待定。先补齐失败运行的候选/驱动身份与必要原件，再由原执行者认领拟改文件；不要继续坐标扫描、Tab/Enter扫掠或重复prepare/commit。

当前 `windows_node_at_accepted_point` 逆序扫描 acceptedScene，依次核 interactive/readOnly、矩形、translate和clip。对一个已知可见按钮，仅采同一 accepted版本下这些事实：按钮与node60的顺序、身份、可交互性、原始/变换后矩形、有效裁剪；HWND、DPI awareness、物理屏幕点→客户区点→逻辑点；down/up命中和最终ACTIVATE/应用处理。优先复用已有scene契约诊断入口；缺少的量才加限时日志，保留对应截图。

用同一个普通按钮作最小层级对照：无scroll、单层scroll、当前tabs/split/scroll嵌套。比较有效命中区域，不批量新增验收工程。依次区分应用重复节点/挂载或布局、坐标与裁剪、accepted排序与native命中、以及ACTIVATE到应用的分发。尤其核绘制顺序与场景数组顺序是否真有契约保证，不能仅见scroll就硬编码跳过它。

查明责任后最小修复：应用组合问题留应用；共同裁剪/布局/事件定义修共同实现；Windows转换或命中适配问题修native。通用机制仍不明时，按资产导航查相关Mac/本地参考实现，只读借鉴，不引入外部GUI依赖。保留被裁剪/被遮挡按钮不应激活及旧gesture/scene失效的必要反例，修复后回到真实工作台点列表项和UI文档按钮。移除scroll或私下调用保存函数仅可作诊断对照，不能据此宣称嵌套交互已修复。

### 7.5 两条补交一次收窄，不再围绕旧绿线循环

指导已实际把 `441a/5cc1b3f9…` 与 `f393/87cfe63f…` 退回 rework，均 `repair_failed=false`。两者 source_snapshot 仍包含持续修改的 main.cj 和整份REPORT，提交后已变化；新建窄摘要没有自动缩小原claim scope。

- 441a：旧五条字节证据保留。release旧范围，再以冻结preview16 SDK中有关实现、不可变窄摘要及具体原件认领/提交，排除活动主树、REPORT、ACTIVE、整个证据根。无需重建/重跑。
- f393：1575×1260的回顶和切到A图片已独立查看，单显示器边界保留。但归档 `action-stdout.txt` 只有runps.py不存在错误，DPI/线程上下文原始输出也未归档。优先补取原运行的成功driver/stdout/identity，保留失败原件并正确标记；若无法恢复，就如实说明该证据缺失，把有限的单位/点击核对并入最终候选正常验收。不要伪造原日志或反复重跑preview16。
- b009：完成新包后用最终身份提交，工作候选原件保留。其它已completed项不重开。

具体反例、哈希核对和复核回执见 [指导原件](../../work/windows-workspace-collaboration-review-20261114/preview17/review-findings.md)。`76e50e65…` 已记录宽范围冻结问题，当前按现有工具收窄scope，不为过关改反馈系统。`66650/89c4521f/fc30`只处理本阶段触及的原范围。改共同transport前查看37d296f3的最新跨线说明，保留其空载荷具名拒绝改动；不要覆盖另一线或把主树变化自动算入旧Windows包。

### 7.6 汇合、验收与停止条件

将上述相关改动汇合到一个最终候选，按实际编译文件哈希接入SDK，不整树升级。完成原§3—§5连续链：窗口搜索/选择B → 键盘草稿与公开owner一致 → 公开续接并Apply/Cancel → 切回A不串 → split/tab交互 → 定向改区域 → UI文档保存/载入/结构Undo/Redo → 第二窗继续 → 关闭重开。结构历史不回滚业务数据；保留代表性的stale/非法字段/未授权/旧target负控。真实按钮、公共调用、磁盘/owner和画面结果必须对应。

只复验被本轮改动影响的边界，b009最终首键短链可合并其中。按当前技能做一次最终显示审查及必要性能端点，区分注入输入与真实系统IME。没有新改动或证据疑点的旧矩阵复用；pending_review不使独立实施空等，不因等待增加目标轮次。

本轮有新源码证据与明确方案，可以继续；旧失败累计保留。若一次有判别力的定位仍暴露未决公共契约/重大正确性问题，集中交回精确反例、假设与原结果，只暂停依赖路径；不要重入没有新证据的第四次猜改。完整交付仍写原REPORT，ACTIVE仅替换W≤600字。容量、D盘优先、真机、全局工具链和禁止stage/commit/push/新执行线/外部咨询均按§6执行，不新开执行卡或清理工程。

<a id="preview17-split-continuation"></a>
## 8. split 指针接入与 tab 内容闭合（2026-11-14）

### 8.1 决定与已核起点

恢复原目标。**修 Windows native 的 split 指针接入，继续由共同 split state 拥有尺寸、上下限和视图归属。** 不另造应用split状态/尺寸控制器，不把静态布局当拖拽验收。必要的native、共同接缝、应用样式及同版SDK接入已在授权范围，无需再次因文件归属询问。当前自动目标的blocked只表示执行暂停，不表示已接受降级交付。

指导已只读核实真实Windows配置、SDK、构建inputs、EXE及现存日志：preview17 manifest `ec719f0c…`，EXE `8b1f1cb9…`；native renderer `518225b1…`，composable_ui `add594a6…`，composable_ui_window `7204c1a6…`。后三项与本仓已冻结preview16的对应文件相同，当前主树Windows native也同哈希；共同主树已有后续变化，不直接拿主树整体覆盖包。完整证据见[本轮独立复核](../../work/windows-workspace-collaboration-review-20261114/final17/REVIEW.md)。

沿当前最新 `cjgui-app-dev` 查询实际SDK与反馈，实修前认领明确写集。新增 split issue `d3d8f3e1b3e24bc1b3948ce43df6a325`，可读性 issue `577455808d20426fa7c455d0a76c8d4e`。旧失败历史保留；现已有新源码断点，继续以它验证，不再做无依据坐标扫描。

### 8.2 split 的具体修复方向

已核源码断点：`CJGUI_INTERNAL_RENDERER_COMPOSABLE_SPLIT_DIVIDER=13`，slider为14。`windows_handle_mouse_down`的控制类POINTER_BEGIN/SetCapture入口只接受slider；split也不在button/boolean/tab的pressable集合，所以命中后直接返回。共同 `dispatchPointerEventWithCapture` 已有绑定 `CjguiComposableUiSplitState` 的分支，无需应用处理SET_SPLIT_SIZE业务动作。

按这个顺序落实：

1. 固定当前候选，以一个分隔条的down确认“命中kind13却没有POINTER_BEGIN”的最小RED。原报告物理客户区589,729除以2.25为逻辑261.78,324，确在258,192,8,264矩形内；向右60物理像素约26.67逻辑单位，不能期待宽度增加60逻辑单位。仍以当次accepted几何为准。已取回的taskui22命中trace属于工作EXE `441b941b…`，不要重标成最终EXE。
2. 在Windows桥复用现有指针事件、捕获、手势身份/序号、终态预留与取消机制，让split进入BEGIN→UPDATE→END/CANCEL。不要把split伪装成普通ACTIVATE按钮，也不硬编码节点ID8000…或node105。相关数字仅为这次原件身份，驱动使用Int64/UInt64或十进制字符串，不能经浮点数丢低位。
3. 同时检查首次尺寸变化后的接续。`windows_current_mouse_target`目前严格比较冻结x/y/尺寸、clip和layout lease；split自身重绘会移动分隔条。只补BEGIN白名单可能让下一次MOVE立即取消。复用同版共同 `rememberSplitCaptureBinding`、`splitCaptureBindingMatches`、`reconcilePointerCaptureAfterProjection` 已有的合法自身变化规则：稳定状态身份、绑定、轴、轨道、上下限、clip/translate等，区分本手势尺寸写入与外部写入。不无条件忽略所有几何/版本，也不放宽button/text/slider原有约束。
4. Mac `CjguiComposableNodeAcceptsPointerCapture`已包含split，可对照其平台适配与既有capture continuation测试；只迁移必要机制，不照搬Mac专用证书/原生对象。若现有packet确实无法表达必要事实，再按共同责任最小补接并分析影响，不另建一套选择/布局权威。
5. 给这条缺口保留一个针对性回归，随后用正常工作台验证同一次按住中多次MOVE跨accepted重绘：共同firstSize、accepted node105宽度及画面同向变化；释放结束，第二次拖动仍可用。保持上下限；另核一个会使原捕获失效的代表反例（如切tab移除handle或绑定改变），旧MOVE不落到新对象。第二窗口split状态不被主窗拖动改写。其它旧输入矩阵只按影响范围复用。

### 8.3 tab 的准确验收路径与可读性

模板初始页是 `tasks`，第二页是 `runtime`（“运行区说明”）。共同 `applyTabsActivationStep` 已会选择pageKey并请求新投影；再次点击当前页，本来就是无内容变化的已消费动作。不能只用kind17或“点到了标题”作为切页通过。

- 先按当前accepted的semanticId/pageKey定位 **`workspace-task-tabs-tab-runtime`**，真实点击“运行区说明”。确认state.activeKey为runtime、新accepted场景呈现说明节点121（“运行区保留在任务页详情中；切换本页不写业务owner。”），原任务页列表/详情/动作不再可见或命中。用状态、accepted节点及实际画面对应，不要求把所有诊断做成新的公共API。
- 再点击 `workspace-task-tabs-tab-tasks` 返回。确认先前对象选择、未提交草稿与本窗split尺寸在有效布局边界内保留，另一窗口继续可用；切页本身不写业务owner。
- 若选中了目标key但没有新accepted内容，沿共同层的didApply/requiresProjection→宿主refresh/commit定位；若key没变，查实际点击的pageKey及PRESS/ACTIVATE，不先加应用自己的tab切换状态机。
- 当前最终帧的tab标题和B生成区正文/动作文字在深色底上对比度低，先按同版公开主题/role/style修应用配方。已核SDK有tabs `titleStyle/titleInteraction`，无需为该入口升级整树；生成区使用其实际公开主题/样式接线，保留交互状态。修后用户应能直接看到两页标题和当前页，再做上述点击。此项属于当前正常消费门，不扩主题重构。

### 8.4 反馈和证据只补真正剩余处

- **441a与443df1f0已由指导实际approve/completed**，分别为review `f7b584bd…` / `7a964b7b…`。后者限任务行/UI文档按钮原问题，不包括新split。保留原件，不重开。
- **b009为rework，repair_failed=false**：最终包恢复7:7→Shift+Left×2→Z、67B字节证据已独立确认；但旧claim仍冻结整份REPORT，提交后再次漂移。指导已准备可直接使用的[窄claim JSON](../../work/windows-workspace-collaboration-review-20261114/final17/b009-narrow-claim.json)及同目录不可变身份摘要，冻结模板副本已核与真实SDK同哈希。原执行者用自己的身份release旧范围，再按该JSON认领、记录verification并submit；提交evidence引用新摘要和具体原件，保留旧摘要的拼写错误记录，不为此重跑恢复链。真实receipt SHA256为 `9a81adee48c94c1b62606bf87cbb0c89367f3375e0534dc8ff3e698d2d669306`。scope明确排除了活动主树、REPORT、ACTIVE和整个证据根，不要重新加回。
- **f393为rework，repair_failed=false**：缺失原件已诚实记录，但最终候选有限窄窗链仍未做。与本轮新候选正常交互合并一次：同DPI216，记录实际DPI awareness/线程上下文、窗口/客户区/accepted几何及单位，窄窗回顶、点击一个必要动作、观察结果并保留原始输出/帧。原1575×1260物理窗口是可复用对照，不扩多DPI矩阵，不重跑preview16。
- 66650/89c4521f/fc30仍按实际状态保留，碰到其责任范围才处理；不得称所有反馈已清空。37d296f3在本轮查询中已completed，其接线修复参考继续保留，不接管Mac应用。

指导补取了同final17的真实close run：任务B/保存/退出命中、UI文档原件和exit0可核，保存退出成果保留。重开的close3有startup提交和B点击，但回执exit -1且缺正常关闭标记：它不自动等于崩溃，不能称正常退出。收尾时在实际最终候选正常关闭重开后的实例一次，留原因和终态；不要重新展开旧关闭矩阵。

### 8.5 最终汇合与交付

冻结当前preview17及其证据；代码变化后导出新候选身份，不覆盖原manifest/EXE。复用 `D:\cjgui\work\ws-final17-build` 和工具链/编译缓存，按构建输入决定必要native重编、链接和消费者更新；不为native一处变化手工破坏pin或混搭旧archive，也不机械重编所有共同源。

在同一新候选上汇合必要的正常连续消费：可读tab → split连续拖动 → runtime/tasks往返 → B键盘编辑与公开草稿/Apply或Cancel接续 → 定向改区域和UI文档载入/结构Undo/Redo → 第二窗继续 → 保存退出/重开后正常退出。已验项只做受改动影响的衔接，保留旧候选证据的明确范围；f393有限尺寸链并入其中，结构历史不回滚业务owner，旧target/版本拒绝选代表例核对。

完成当前技能的最终显示审查，包含新tab页、拖动后和窄窗的必要画面；不以静态截图通过取代交互。阶段集中报告实际新增能力、身份、反馈与未验边界，ACTIVE只替换W≤600字。遵守§6引用的AGENTS容量/验证投入规则、真机/D盘优先、全局工具链、无stage/commit/push、无新执行线/外部咨询。等待复核不空跑；如果出现新且不能由本方案解释的公共契约/生命周期风险，附单一可区分反例集中升级，独立工作继续。

<a id="preview17-final-review-resume"></a>

## 9. 当前接续：结构失效取消、输入往返与积压处置

### 9.1 已裁决事项，不再请求同样确认

沿原 Windows 线程继续完成本整包，先读[11月15日独立复核](../../work/windows-workspace-collaboration-review-20261114/final-rework-20261115/REVIEW.md)与[实际反馈回执](../../work/windows-workspace-collaboration-review-20261114/final-rework-20261115/review-results.json)。本阶段继续推进普通应用可消费的split/tabs、混合文本输入与公开共同操作；复用共同组件/捕获状态机、Windows文字渲染、生成字段owner和现有UI文档历史，不另建应用状态机。

当前候选：manifest `0684dc65d7f6797f4ddb5852592dd5077460fe9f8f88b7b30a2d19d79da92569`、EXE `bec8db24e66dbbd616ac5b10bb9a0c4a610e930988b9dde454c76ab820bca47e`、receipt `9265e71d2e0f3311c0a9034228ebc29bc944e105fda8fd7d421d94ab13c98449`。旧候选原件保留。应用 `D:\cjgui\验收 20261114\应用 工作区工作台 final17`、WorkRoot `D:\cjgui\work\ws-final17-build` 继续复用。没有新失败或产品修改，就在此候选补证，不重建、不重新导SDK、不为改版本名称重跑。若短链确实暴露缺陷，修复汇合后再一次导出新版本名，不能继续覆盖preview17身份。

- b009 `3725aa5c…` 已 completed，review event `8dd33d57…`。批准冻结 ec719f0c/8b1f1cb9 恢复后第一笔输入的67B完整字节链；不重跑、不重开。
- f393 `9eec5166…` 已 completed，event `8a6d98c6…`。批准 bbc80e2a/edafc6c6 的DPI216单位、回顶和必要动作短链；不扩多DPI，也不再追已声明缺失的旧preview16原件。
- d3d8 `c34919cc…` 已 rework，event `4b899d3b…`，`repair_failed=false`。本次冻结来源无漂移，正向拖动与ESC主动取消成果保留；欠的是结构失效自动取消，不再用ESC路径替代。
- 5774 `fb3f308d…` 已 completed，event `ef021961…`。同候选任务/运行区说明标题实际绘出、内容切页成立；不重开、不重跑这项。
- 441a/443/966e/a04f及其他已批准范围保持，等待复核不空跑。

重新加载宿主最新版 `cjgui-app-dev`，再识别当前应用实际SDK；技能更新不等于SDK升级。查统一反馈后，由你使用真实宿主/线程身份处理自己的认领；d3d8退回后已解除旧claim，验证/实修前按实际任务原子认领窄写集。5774已批准不再次认领。不冒用指导身份、不自审、不抢占别线。

### 9.2 已完成的标题绘制保持冻结

`final-rework` 的三帧已由指导实际看图：两页标题可见，runtime说明和tasks内容可切。native `1247c9d9…` 的TAB_TITLE文字准备与label正文接线已入真实SDK/编译输入。保留旧缺字RED与当前GREEN，不为本条重新调色、重导包或添加叠字控件。批准不扩到完整主题/动态文字资源矩阵；runtime帧左侧蓝色背景的selected/focus含义仅留显示观察，本轮不展开主题重构。

### 9.3 补两条受影响短链，合入一次正常消费

这两条是上轮已下发但未完成的工作，不是最新候选全量回归。下一次集中报告必须分别给出已执行事实或具体失败，不能再用“是否需要重跑第二窗/历史全链”替代它们。

1. **混合输入往返与第二窗继续。** 最新候选新增native owned/plain切换、模板FOCUS release/bind和共同负值guard；已有B字段EDGE/Apply、邮件W/Cancel是真实成果。现在补“主窗文档输入 → 聚焦生成字段输入并公开Apply/Cancel → 返回同一文档第一笔输入 → 第二窗口继续编辑”的短链。分别用文档owner、业务owner、完整预期字节与画面核无丢首键/串写/多提交，另一窗的视图与输入归属不被改坏。正常切换需要的一次聚焦可以使用，不能靠额外点击、置尾、延迟或重投救回失败；当前公开或键盘焦点入口若已承诺支持，核其共用责任，不把切换只补在mouse_down。当前trace并未证明这条往返，不能用“单次生成字段输入成功”替代。
2. **split失效取消。** 保留正向连续拖动，不再重复坐标扫描。当前native对split在身份/绑定检查后提前放行，几何/clip约束实际由共同 `splitCaptureBindingMatches`/reconcile继续负责。补一个能检验此边界的反例，优先祖先滚动/clip/translate改变，或明确的绑定/节点退役：按住后的旧MOVE不能继续改错误尺寸，取消要到达平台捕获，释放后新手势正常。用既有公开入口或针对性native/共同契约夹具，不增加生产测试后门；不要求所有失效矩阵。若确有错再按共同责任修，不能无条件放开所有几何或复制应用split状态机。

输入短链期间两窗保持存活；本轮stdout在字段输入前已经retire第二窗，这不能证明第二窗接续。先在主窗文档输入一个明确标记，再进入字段并公开Cancel/Apply，返回文档后立即输入第二标记，再正常聚焦第二窗继续输入。用独立预期核全文字节及业务草稿，没有串写或额外重投。

split反例全程不按ESC：记录初始捕获及绑定 → 使真实accepted的translate/clip或绑定变化 → 共同层判失效并调用原有 `cancelPointerCapture` → native终结原捕获 → 发送旧MOVE/UP并确认不再改变目标 → 新手势可正常开始。现有共同代码已通过 `internalRendererCancelComposablePointerCaptureGestureKey/Epoch` 通知native，优先验证这条既有接线。若滚轮实际只滚动正文、没有改变捕获面的几何，说明本次刺激没有命中目标，不算反例通过；换用现成确定性入口/契约夹具一次。保存必要驱动原件、真实前后状态及取消结果，不只写一个结果摘要数字。

**明确不要求最新候选全量重跑旧UI文档载入/结构Undo/Redo。** 本次native/FOCUS/guard差异未改共同历史存储模块，可按原候选及证据复用。第二窗口只补本轮输入切换涉及的短接续；保存/重开按最终正常消费收尾一次，不重新展开旧关闭、恢复、IME或大文件矩阵。后续实际修改若触及历史/保存责任，再补对应的最短链。

### 9.4 汇合修复来源，并处理积压认领

实际Windows编译的共同窗口仍是 `102c20f7…`，不是本轮result.json列出的主树 `cffa7e8b…`。不要覆写已批准提交引用的原result，另补准确的不可变身份说明。包内含 `selectionStart/End/resourceId/nodeKind<0` guard，共同树当前只有selection guard；核共同归属和适用契约，记录可重现的窄backport/overlay来源，确保正常导出会带上修复。先核并行写集，不整树覆盖Mac/H。已有输入修复若没有同责任反馈，按技能查询/关联后补事实记录，明确源码修复、包纳入和消费验证各自范围。

原执行者名下三条长期claimed本轮必须给出明确处置，不能再次集中报告“仍claimed，未处理”：

- `89c4521f…`：核两类target的实际语法/命名空间、发现入口及不可互换规则；已有准确文档与实际调用证据即可窄scope提交，不为文档重建框架。
- `66650b90…`：区分“公开表单动作已接通”与“targeted-only provider即可启动”这两个承诺。若当前同包已有同责任解决及证据，提交；若仍需显式legacy provider，明确保留的兼容前提与具名诊断缺口，本轮不为此扩公共连接协议，完成事实记录后释放自有claim待后续处理，不能标repaired/completed。
- `fc30e764…`：它是旧混合模板默认首屏状态行问题，不用工作区截图代替。已有同责任证据可提交；否则本轮明确后置并释放自有claim，保留未解决及原件，不要求回去重建旧混合应用全矩阵。

释放认领不等于问题解决；报告列真实剩余，不称队列清空。只有原持有者处置自己的claim；活动告警不授权其他线程抢占。其他平台/技能维护issue只读参考。

### 9.5 一次交付与冻结

相关修改先汇合，再按实际编译输入复用缓存，原生/消费者及必要共同模块只构建所需部分。最终包身份、应用pin、编译输入、EXE及证据对应；正常消费者使用随包公开入口。公开读回文件保存为明确UTF-8/原始bytes，避免将终端乱码当成业务值。

完成最新版技能要求的显示审查，实际看两页标题、生成字段和本轮交互结果；不以accepted结构、style声明或有色背景代替文字已经显示。对本轮修改做必要检查、`cjpm build --skip-script`和`git diff --check`，无新失败不重复整套检查。

**先完成全部代码、文档与证据，再record verification/submit。** d3d8及本轮实际处理的其他问题使用不可变窄源码快照和具体证据文件；排除活动REPORT/ACTIVE、整个work根及仍会修改的模板文件。5774等已批准范围不重开；后续改动的版本范围另记。如果要改已冻结scope，按流程撤回、验证受影响处、重提。提交只到pending_review。

本轮收口条件是两条短链有可复核结果、三条旧claim有按既定范围提交或释放后置的真实处置、实际编译来源说明准确。补证本身不要求新代码或新包；出现具体缺陷才修改并做相应回归。达到这些条件后集中交付，不再补一轮同义“收尾确认”。

集中报告新增可复用能力、四项复核后的实际状态、三项积压处置、候选身份和未验边界；更新原REPORT，ACTIVE仅替换W≤600字。继续遵守 [AGENTS容量规则](../../AGENTS.md#artifact-space-budget)与[验证投入规则](../../AGENTS.md#verification-value)：Windows真机、D盘优先、既有全局工具链；每线新增保留默认≤10GiB、峰后可用≥20GiB；复用工作根、保留关键原件、只清理本线已退役临时件及自有进程，给出空间账。未stage/commit/push，不新开执行线，不外部咨询。遇本方案之外的重大正确性/生命周期问题才集中升级，其余独立工作继续；不逐补丁请求方向确认。

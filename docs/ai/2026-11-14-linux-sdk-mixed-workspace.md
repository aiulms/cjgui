# Linux 下一整包：默认 SDK 消费与混合界面工作区

2026-11-14，指导线程 `01a1d9f3-99ae-73a1-9404-1f8acb0415ab` 下发，执行仍为 `01a1d9fb-bd4c-7872-8a2a-2c6cd6189521`。按[用户授权的持续交付安排](2026-11-14-linux-x11-transfer-continuation.md#continuous-delivery)自主完成实现、自验与整包提交，随后集中回报指导独立复核。

## 目标与取舍

让普通开发者取得一个可搬运的 Linux SDK，直接按公开创建/构建入口得到当前共同框架的混合应用；手写字段、运行时生成区、公开客户端和界面文档工作区共用实际 owner，并能在一条连续会话中相互接续。

上一包 r34 的 X11 交换已独立通过，review `e29cf39eec4e475cb7189e5fc9321f5e`，issue `588469d4593c4d4cb5fc8965614e3a27` 读回 completed。[复核与原件](../../runtime/cjgui/platforms/linux/evidence/x11-transfer-r34-20261114/independent-review/REVIEW.md)。本包承接实际使用阻断：默认 66 项 Linux 源清单无法构建当前共同核心，r34 的 85 项私有清单尚未成为普通开发者入口；旧 Linux mixed-form 也只消费较早的单 owner 切面。

本次 macOS 已验参照为 E 的 SDK r13 `97f88b30…`、包外消费者 `804ec1b2…`，其公开草稿/Apply/Cancel 与 owner 连续链已独立通过；布局/动效及生命周期分别沿原 r2/r10 证据。见[E 当前](../../runtime/cjgui/ACTIVE_DIRECTION.md)、[r13 独立复核](2026-11-14-prototype-public-observation-workflow.md#public-r13-independent-review)。E 正在推进的公开集合不算已验参照。本包先打通普通分发和混合工作区，为后续原型宿主、多窗口、系统服务/输入、视觉动效及性能追齐提供同源消费基础；这些剩余差距继续保留。

## 复用入口与实际源

开工读 [AGENTS](../../AGENTS.md)、ACTIVE 的 L/E 摘要、本任务与直接相关源码；应用部分用 `cjgui-app-dev` 识别实际依赖。查统一反馈库，认领默认入口问题 `42f2c360328a446ca34bb79dcc7ec346`，新发现先关联已有 issue。原 r34 保持 completed，真实回归才重开。

- 构建、来源回执、打包与收尾复用 [Linux 工具](../../runtime/cjgui/platforms/linux/APPLICATION_TOOLS.md)、`platforms/linux/scripts/linux_application.py`、`create_linux_application.sh` 与现有 runner。消除必须由执行者补私有源清单的条件，默认入口覆盖所支持公共应用实际引用的生产闭包。不能以固定文件数作为完整性判据。
- SDK 复用 `scripts/export_framework_preview.sh` 的源锁/输出 manifest 与输入漂移拒绝机制。可增加 Linux profile 或窄适配，继续共享冻结与核验实现；源、Linux native、构建脚本、模板、公共 client、资源和使用说明均须进入可复算交付，支持含空格路径和离开作者 checkout 的消费。只带必要源与资产，保护旧 SDK。
- 混合应用以 `templates/macos_application/mixed_form` 现有打印预设、双 owner、双生成区域和 UI 文档工作区为能力来源；核对 `templates/application/mixed_form` 的旧 Linux 薄消费者差距。复用同一业务/controller/组件声明，适当提取共用入口或条件适配；平台差异限于宿主、系统服务、渲染与构建，避免长期复制一套 Linux 业务模板。
- 共同基础已在 `src/application_host.cj` 的 `CjguiApplicationHost` / `cjguiCreatePlatformApplicationHost`，以及 `src/linux_application_host.cj` 的 Linux host/group。复用 `CjguiUiDocumentWorkspace`、generated region/session/history、共享表单与公开客户端；不用平台实现重造草稿、Apply/Cancel、候选接受或保存状态机。Mac 专属 Application/Inspector 的入口按当前必要消费做窄适配。

本包以实际冻结的源码与构建回执为准，记录相对已验 macOS 基线的增量；当前主树中的在途修改不能自动视为已验。CodeGraph 无覆盖时用直接源码补证，公共契约/native/跨模块变化按影响范围核对。

**开工接缝校准。** 执行者已查明 W 占用共同 transport/两份客户端说明，E 占用 client/collection index/ACTIVE；本包先消费这些源的明确快照。基础 `framework-sources.txt` 继续保护 Windows 的现有消费。指导核对 `native/scripts/lib_cjgui_source_set.sh`：普通 cjpm/SDK 已有按生产目录派生源集合的入口，命名数组只供选择性探针。Linux 默认共同源优先沿该正式包集合或 SDK 源锁派生；额外清单只表达有依据的平台差异，不能把缺失的共同模块永久改为逐个维护第二份手工表。若实际编译边界迫使临时补充，保留具体差异、适用源身份和回接条件，默认建项仍须无私有参数成立。创建器从同一打印预设源复制到新用户应用属于正常建项；权威模板继续只有一份，平台入口保持窄。第二区域可使用 W 已有显式目标协议的冻结快照，最终以 Linux 实际消费验证，不预先计作 W 或全平台通过。

**正常消费后的接缝校准。** 本轮默认全目录编译暴露旧 `cjgui_native_bridge_*` 链接依赖；排除已核实的历史 renderer 探针属于必要平台边界，保留失败符号及对应源原件。排除策略应明确已确认的旧模块，并记录输入/排除集合；新共同生产模块应自动纳入或具名报告待判定，避免 `runtime_renderer_*` 前缀加固定四项白名单静默排除未来公共模块。

无目录相对文件名另存导致 `uiDocumentAtomicWrite` 的空 parent 检查抛异常，已由 L 纳入本包实际认领。修复归共同文档入口：相对文件名使用当前工作目录语义，路径解释/目录检查的异常也纳入具名失败边界，保留空路径拒绝与原 no-clobber/合作式覆盖契约。以原窗口反例、合法相对/绝对路径、已有目标拒绝后的原字节与继续操作、临时资源及正常关闭验证。

`GET_UI_STRUCTURE` 的当前 dump 原样插入 label/value，transport 再按换行拆行；通用 `parse_response` 对连续空格报 malformed。指导已用同版 client 的最小输入确认空格反例，源码同时显示换行和 `|` 的表达歧义。将其查重登记为共同公开契约缺口；raw exchange 和 X11 几何可用于诊断及人侧输入驱动，不据此声明该结构端点可完整消费。本包的公开 catalog/目标/owner/草稿/生成结构优先由现有正常 typed/公开接口完成。若这些接口已满足本包发现链，可保持旧 dump 端点可选未启用并明确遗留；若必需能力仍缺，提交最小协议/消费者反例协调当前共同 owner，不能靠丢弃字段、特殊文本清洗或私有解析补造通过。未挂载区域的 `candidate_not_prepared` 按现有场景契约保留清晰拒绝，核实拒绝不改 owner，挂载后同目标可接续即可。

**关闭接缝校准（2026-11-15）。** 未保存主结构 v4/摘要 v1 时，普通 `WM_DELETE_WINDOW` 直接退出的 RED 已由执行者发现。指导核源码确认：window 层先置 `close_requested`；session 层又置 `exitRequested`，发 terminal 1 和 application-exit；共同窗口收到 1 立即 discard，而 24 才调用既有关闭裁定。由 L 按实际认领修 Linux window/session/header：普通 WM 请求进入可裁定事件，关闭通过前不立终止闩锁、不发全应用退出；DestroyNotify/已接受的关闭仍按真实资源生命周期终结。同步旧 header 的“收到请求恒置位”注释。特别核对 `drop_ready`、新拖放准入和 pump 对闩锁的依赖，取消关闭后仍须可用；保留单窗关闭与显式全应用停止的区别。

本包最后用同一修后 SDK/应用验证：双脏区域请求关闭出现既有确认，取消后保留结构与 owner，继续真实输入/公开操作及拖放；再次保存关闭并重开核保存内容；双窗中关闭一窗后另一窗继续操作；独立自有窗口的强制销毁保留 terminal 与资源回收。按改动影响复用此前 A/B、重排和历史等证据，保全这次失败与实际补验。r34 的无未保存文档关闭结论维持原范围，未曾证明文档 guard；本次新缺口查重记录并关联本包，不用已退出的进程或未写文件作为“正常完成”依据。

## 实施与并行边界

1. 先使默认构建入口和既有轻量建项成立，再把当前混合工作区接到同一入口。相关框架接线、实际缺陷、脚本、模板、公开说明及测试修正均在本包授权内，按整包推进。
2. `platforms/linux/framework-sources.txt` 同时被 Windows 导出消费；`export_framework_preview.sh`、Mac mixed-form、共同窗口/transport/client 都可能有 E/W 活动写集。改前查询实际认领，先协调一个实现责任方。保留并行脏改动；不能通过把冲突文件排除出 claim 后继续修改。遇冲突将具体符号、最小差分和接入方案集中给指导，其余 Linux 工作继续。
3. 复用 r34 X11 输入/传输及现有 Linux 字体、Vulkan、host 调度。需新的系统能力时先核自身与本地参考的对应机制，按 AGENTS 只借鉴实现。未实现的目录选择、系统减少动态、完整 PNG 资源租约等具名保留；本包正常 UI 文档可以用显式文件路径及已有公开保存入口验收，不能把空实现返回成功。
4. 修正 21/23 套件中的陈旧断言前先核其原意，用实际公共行为/依赖关系保留对应检查；不能只删除失败或改成无条件通过。既有 r33/r34 原件与失败历史保留。

## 同一最终候选的验收

1. **普通开发者入口。** 从最终 SDK 解包到仓库外、含空格的新路径，按随包说明建 `ui-only` 和混合应用，使用默认 source selection 完成构建。依赖、native、实际 ELF、运行库和输入/输出锁相互对应。UI-only 保持可独立运行；客户端使用不依赖作者 checkout、skill 模块或反馈库。至少一条可运行应用预览包可直接启动。
2. **同 owner 连续操作。** 混合应用普通窗口中输入本轮唯一未 Apply 草稿，公共读取即见；由公开入口编辑/Apply，再由窗口修改/Cancel，正文、草稿、版本与可用性逐次一致。切换 A/B 后保留各自契约内草稿，不串 owner 或隐式 Apply。重复输入失败不能靠重启/强制重聚焦刷成通过。
3. **运行时界面与文档。** 由随包公共客户端发现 catalog/目标并生成或修改结构，两区域保持各自身份。结构接受后人在生成字段继续输入；重排/切换后 owner、草稿与焦点按现有契约接续。对真实 UI 文档做修改、保存、正常关闭和重开，读回保存结构和文件关联；至少一条取消/陈旧候选/业务拒绝证明失败后仍能继续使用。已有撤销重做随共同实现接入，按实际影响验证。
4. **平台窗口与反馈。** 默认尺寸和一次较窄尺寸下，输入、滚动、主要操作与状态可见且可命中；公开读回、实际业务状态和最终画面相符。复用 XTest/X11 peer 驱动，明确这是系统合成输入；Xvfb、桌面 WM、物理输入、系统 IME/读屏分开陈述。当前参照中 Mac 尚未验的项目不作为 Linux 伪成功依据。
5. **性能/资源与回归。** 开工固定普通窗口/负载、操作序列和采样窗口，记录空闲及连续交互的 CPU/RSS、可见反馈和关闭资源；处理新出现的忙循环、明显卡顿、输入丢失或持续增长。llvmpipe 记录 CPU 设备事实，不能推为硬件 GPU 结果。共享接缝有改动才补受影响 r34 路径；已通过无新疑点的整包不重复。相关脚本测试、必要 Linux `cjpm build --skip-script`、diff/声明扫描完成，同一 target 串行。

交付区分 `source_fix`、`sdk_inclusion`、`consumer_verification`。最终锁定一次候选，在该 SDK 上完成正常连续链；若修复后又变更来源，重验受影响部分。不能用仓内候选的通过替代最终包外应用。

## 收尾与下一次回报

遵循 [产物容量与收尾](../../AGENTS.md#artifact-space-budget)：本线默认新增保留≤10 GiB，宿主峰后≥20 GiB；开始和高写盘前核宿主/来宾空间。默认每消费者复用一个构建目录，完整候选留当前与最近可用交付；本轮清理接入实际驱动的成功/失败/取消路径，保全必要 RED/GREEN 原件。使用同一 openEuler 来宾，初始 jobs=2，依据实际负载调节，不与其他线争用前台或暂停的 Windows 虚拟机。

本次复核临时目录与 Xvfb 已清理，openEuler 留运行供本包接续。完成更新本页交付段和 ACTIVE 的 L 摘要，集中报源码/SDK/ELF身份、连续消费、未通过项、反馈 issue/提交和空间账。只提交 `pending_review`，由指导独立裁定后继续派下一阶段。最后按最新 E 已验基线简列仍缺的能力与推荐下一完整簇，避免只追最近一个缺陷。

<a id="linux-sdk-delivery"></a>
## 2026-11-15 同一候选交付，待独立复核

开发 SDK `bcc51350…`、独立运行包 `3e73d009…`，混合 ELF `77bf4292…`。在 openEuler aarch64 的 X11/Xvfb＋llvmpipe 来宾从包外含空格路径默认构建三个模板。双 owner、双生成目标、人机草稿接续、窄窗滚动与焦点、重排与撤销重做、空路径与已有文件拒绝、相对另存、绝对路径保存关闭重开均有最终候选原件。真实 X11 关闭保护的额外反例在同版复验，取消后可继续编辑和拖放，单窗关闭与强制销毁分别结算。详见[包、源码身份、原件和重放](../../runtime/cjgui/platforms/linux/evidence/sdk-mixed-workspace-20261114/README.md)。

- 默认 SDK 问题 `42f2c360328a446ca34bb79dcc7ec346`，提交 `4bb9119c369c47518488075f0850ca2f`。[回读](../../runtime/cjgui/platforms/linux/evidence/sdk-mixed-workspace-20261114/green/sdk-feedback-readback.json)
- 原生关闭问题 `38aa3f3aac9f469a9983cb8b47381bf6`，提交 `a31bf82ab0d244d39da1371026cc0a2c`。[回读](../../runtime/cjgui/platforms/linux/evidence/sdk-mixed-workspace-20261114/green/close-feedback-readback.json)
- 旧 `GET_UI_STRUCTURE` 解析 `98953e79f…` 和窄窗保存状态重叠 `615888f7…` 已按观察登记。macOS r17 此时仍待复核；Linux 本轮对应范围沿已验 macOS r13。外部普通原型宿主、跨窗口目标/集合、布局与动效、较长期负载、系统 IME／读屏及硬件验证继续保留。
- 宿主本阶段回收约 123 MiB 私有临时文件，剩约 191 GiB，集中证据与包保留约 28 MiB。来宾回收约 1.31 GiB 私有输出，磁盘余约 34.54 GiB，VM 留运行供独立复核。[宿主凭据](../../runtime/cjgui/platforms/linux/evidence/sdk-mixed-workspace-20261114/resources/host-cleanup.txt) · [来宾凭据](../../runtime/cjgui/platforms/linux/evidence/sdk-mixed-workspace-20261114/resources/guest-cleanup.txt)

<a id="linux-sdk-independent-review"></a>
## 2026-11-15 独立复核与下一阶段

默认 SDK 提交已批准，review `c1f686e791024269bfc91e92e31b366c`；关闭提交已批准，review `41c7f79cad9144bfb9a63e50e65a4f02`。两项库内读回 completed、failure_count 0。上节 pending_review 保留提交时事实，当前以本节为准。

指导核提交快照、SDK 全部输出和源锁，以及四个原构建回执与包内输入；另从冻结 SDK 在来宾含空格的兄弟目录默认重建混合应用，独立 ELF `02efdee0…`，连续人机编辑、双区域结构、取消关闭后继续、相对/绝对文件保存重开及旧目标拒绝通过。原生拖放/双窗/强制销毁采纳已核源码身份与原始日志的提交证据，未机械重复整套构建。[独立报告与原件](../../runtime/cjgui/platforms/linux/evidence/sdk-mixed-workspace-20261114/independent-review/REVIEW.md)。

窄窗状态文字确有重叠，本阶段的完整视觉要求仍未通过；`615888f7…` 连同[原型宿主与跨窗口工作区](2026-11-15-linux-prototype-workspace.md)作为下一整包继续，不把局部批准扩大成 Linux 已全面追齐 Mac。旧场景协议及实体输入/系统服务/硬件边界保留。复核额外来宾目录实际释放约 157.6 MiB，原始证据与独立二进制在宿主约 10.6 MiB；宿主剩约 191 GiB。自有进程、`:97` 和临时目录均已清理，VM 留运行供接续。

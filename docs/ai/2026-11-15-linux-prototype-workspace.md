# Linux 下一整包：公开原型宿主与跨窗口工作区

2026-11-15。指导 `01a1d9f3-99ae-73a1-9404-1f8acb0415ab`，执行仍为 `01a1d9fb-bd4c-7872-8a2a-2c6cd6189521`。沿[持续交付授权](2026-11-14-linux-x11-transfer-continuation.md#continuous-delivery)直接完成本包实现、自验、集中提交，再由指导独立复核；不逐小步请示，不另开用户线程或外部咨询。

## 目标与已接受基线

让普通开发者取得同一 Linux SDK，直接运行现有通用原型宿主，打开一个外部声明的工作区，在两个真实窗口、多个区域中由人和公开客户端共同编辑实际 owner。界面结构、业务草稿、区域绑定、窗口生命周期和保存恢复继续各守原有归属。普通工作区的打开与修改不依赖改宿主源码或重编译。

上包默认 SDK 与关闭修复已独立批准：SDK issue `42f2c360…` review `c1f686e791024269bfc91e92e31b366c`，关闭 issue `38aa3f3a…` review `41c7f79cad9144bfb9a63e50e65a4f02`，均读回 completed、failure_count 0。SDK `bcc51350…` 的独立包外构建及人机草稿、双区域、文档保存重开连续链通过；[复核原件](../../runtime/cjgui/platforms/linux/evidence/sdk-mixed-workspace-20261114/independent-review/REVIEW.md)。600×480 状态文字与路径栏重叠明确未通过，作为本包必要旧问题修复。

此时 Mac 已接受基线仍为[公开操作 r13](2026-11-14-prototype-public-observation-workflow.md#public-r13-independent-review)，布局/动效及生命周期沿 r2/r10 的各自证据；E r17 集合交付仍 pending_review。选择本包是因为 Linux 已有可消费 SDK，但通用原型工作区仍显式耦合 Mac Application，多窗口的目标退役和共同操作尚未由 Linux 正常消费者证明。先接通这些已有共同能力，再处理布局/动效、系统服务与更完整性能，避免停在三个固定模板。若开工时 E 有新独立结论，记录实际基线增量，不把主树最新源码直接当作跨平台验收。

## 复用位置与平台接缝

按 AGENTS、ACTIVE 的 L/E/H/W 摘要和本任务开工；应用部分继续使用 `cjgui-app-dev`，识别实际依赖。源码导航遵循 CodeGraph/CodeLattice 的实际覆盖；读[共同实现入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)，不默认重放全部历史。

- **权威宿主只保留一份。** `examples/prototype_host_app/src/prototype_workspace.cj`、`prototype_workspace_session.cj`、`prototype_workspace_controller.cj`、`prototype_workspace_targets.cj` 及 `prototype_runtime.cj` 是现有声明、owner、会话、生成区域和目标入口；同时核对 OHOS 已有 `ohos/ohos_consumer_seam.cj` 与业务文件选择，不整树覆盖 H 的接入。
- **只拆必要宿主差异。** `prototype_workspace_multiwindow.cj` 的 `PrototypeWorkspaceMultiHost` 当前直接持有 `CjguiMacosApplication` 和 Mac 窗口标识。先核其开窗、回合、关闭、连接接入与标识需求，对接已有 `CjguiLinuxApplicationHostGroup` 的排队生命周期和 owner 调度；单窗沿 `CjguiApplicationHost`/`cjguiCreatePlatformApplicationHost`。可提取应用内窄宿主适配面，使现有 controller/session/目标 provider 被两端复用；不复制完整业务控制器或给 Linux 再建一套工作区状态机，也不为命名一致大改所有平台公共 API。
- **公开契约沿共同实现。** 使用同版 `shared_operation_core` transport、typed client、`PrototypeWorkspaceTargetProvider`、文档 workspace/history 与现有工作会话格式。复用真实目标注册/退役；不要继续增加每个样例专用的目标协议。窗口实例、区域绑定、业务资源和结构版本分别核算，旧目标不能因新对象版本碰巧相等而复活。读取不抢焦点、不改变人的绑定。
- **正常分发沿上包工具。** 复用 Linux create/build/run/package 与 `linux-dev` 源锁导出，加入真正需要的原型宿主、声明模板与资产；无私有源清单、作者 checkout 或 skill 运行依赖。公开给出外部项目目录的创建/打开入口，继续支持含空格路径。相同声明通过两组不同业务数据消费即可，不建立 Linux 专属项目格式。

本包接入新的窗口/资源归属时，按[只读参考规则](../../AGENTS.md#shared-implementation)查相关现有 CJGUI/Mac/Linux 路径及本地 GPUI/SDL 等生命周期机制。借鉴队列、失效与清理，不引入外部 GUI 运行时或依赖。已有契约内普通接线不反复咨询。

## 必要旧问题：窄窗文档反馈

认领 `615888f7d4a8446383e8d554804603c4`，先用上包相对另存后的原图与同一内容复现。区分 `CjguiUiDocumentWorkspace` 的自然高度/换行布局、应用外层约束和 Linux 文本测量/绘制边界；比较 accepted 几何与实际文字行数后落在真正责任处。共同机制缺陷修共同归属，平台测量差异留窄适配。长路径、拒绝原因和保存状态不能压住可编辑路径与操作，也不能靠删状态、只留一行或缩短本轮文本掩盖。

用默认尺寸、600×480 和同一内容的一次增宽回到默认验证：状态/路径可读，必要动作可滚到且可命中，保存拒绝与成功的 owner/文件不变性仍成立。保留原 RED，合并到本包正常运行补验，不再另建纯截图工程。

旧场景 dump `98953e79f51a4aa3943749586cbf81e9` 继续具名保留。公开发现优先消费已有无损 catalog/target/字段与结构接口；若旧端点确为本包必要环节，先交具体协议反例协调共同 owner，不用私有解析或清洗文本伪造通过。

## 同一最终候选的连续验收

采用外部工作区项目和普通 Linux 宿主，至少两个真实窗口、两个不同 owner，其中同一 owner 在两个窗口有投影；至少三个活区域。沿已有 v2 声明、组件和业务模块构造，不为验收新增产品功能。按依赖合并为一条连续会话，失败只暂停其依赖部分。

| 范围 | 必须证明的行为 |
| --- | --- |
| 公开入口与人机共同操作 | 执行者本人先仅凭 descriptor、随包帮助和公开结果发现窗口/区域、能力及实际 owner，再选目标编辑；不能预读源码中的测试 ID 充作公开发现。窗口真实键入未 Apply 草稿，公开立即读回；公开 Apply 后窗口继续改写/Cancel。另测空串、换行、`\|` 与一个非 BMP 字符的公开无损往返，单行显示边界单独说明。脚本回归与本次模型实际操作分别留证，最后才看图核对。 |
| 跨窗口与跨 owner | 两窗交替编辑同一 owner，accepted 值按契约同步，局部选择/滚动/结构不被无关重置；另一个 owner 的草稿/版本不串写。公开读取、后台窗口更新不抢人的焦点；有效焦点下继续输入，不加额外重聚焦/重投掩盖丢失。 |
| 定向运行时结构 | 在指定区域经公开入口新增或重排已有组件，无重编译/重启；人随后继续编辑同一 owner。兄弟区域结构不改；稳定身份保留有效草稿/焦点。一次陈旧结构、非法绑定或业务拒绝保留已接受状态，随后正常操作可接续。 |
| 目标退役与生命周期 | 关闭一窗后另一窗继续人侧和公开操作；重开取新目标。保留旧 target 并让新旧有关版本相等仍拒旧目标；区域换绑只退役受影响绑定。脏 UI 文档取消关闭可继续；真正销毁、最终退出各结算自有窗口/连接/资源，不能由任一普通关闭停止整个应用。 |
| 保存与恢复 | 用现有工作会话/界面文件保存逻辑工作区，退出重开后区域文件关联、accepted 结构及格式支持的状态一致，活目标重新生成。合并一次外部文件修改冲突或已有目标拒绝，核磁盘原字节和失败后的继续使用；不另造全文备份或恢复格式。 |
| 画面与资源 | 两窗不同尺寸，窄窗状态/路径问题通过，实际字段、结构和状态与公开读回一致。记录一窗→双窗→关闭一窗→重开→退出的 CPU/RSS/FD、可得 native 资源计数和端点。一次有界连续编辑/定向更新负载核响应与回落，空闲不能忙循环，关闭重开不能持续累积；不设无依据的毫秒口号。 |

最终只锁一次源/SDK/实际 ELF 身份，正常包外应用用该 SDK 默认重建；最终有变更只重验受影响链。保留窗口输入为 XTest 合成、公开调用为真实本机协议、软件 llvmpipe 的事实，不扩写为物理输入/硬件 GPU。系统 IME、读屏、Wayland、系统文件选择、完整 PNG 租约、减少动态与动效整簇仍在后续能力差距中；本包只处理正常操作实际遇到的阻断，不缩小验收条件或借未验宣称追齐。

## 写集、回报与容量

开工查询相关 issue 后原子认领。E 当前占用公开集合/client 相关源，W 的 `89c4521f…`、`66650b90…` 正在接共同多窗 transport；H 有原型宿主消费。先消费明确快照，重叠实现只由一个责任方完成。需要共同源码改动时列具体符号、最小修复和受影响消费协调，不能将路径从 claim 排除后继续写。W 的 `fc30e764…` 当前作用于 Windows 自己的 mixed_form，不等于本包状态重叠已解决。保护所有并行改动和已冻结证据。

复用上一包工作目录和驱动，不逐轮克隆全树。遵守 [容量与收尾](../../AGENTS.md#artifact-space-budget)：本线默认新增保留≤10 GiB，宿主峰后≥20 GiB；开工和高写盘前核宿主与来宾。初始 jobs=2，同一 target 串行；多窗口运行仍在自有 display，避免前台争用。驱动落实成功/失败/取消清理，先归档必要 RED/GREEN，再回收明确自有临时产物。

报告写本页交付段及一个集中证据目录，区分 source_fix、sdk_inclusion、consumer_verification，列源/SDK/ELF、正常公开消费、具体未验能力、issue/提交与空间账。仅替换 ACTIVE 的 L 摘要，≤600字。提交 pending_review 后集中回报指导，不自行批准，也不重写本轮已批准提交。下一轮由指导按最新 Mac 已验能力继续安排；不能把本包结束写成 Linux 全面追齐。

<a id="linux-prototype-candidate-20261115"></a>
## 实施交付与独立复核

开发 SDK `a14e25bd…`、源闭包 `c6fd2d1e…`。同一包默认重建 Linux 原型 ELF `e1ad0fc7…` 和打印预设 ELF `f0800742…`。经现有原型 v2 声明、业务绑定、公开协议及工作会话接通应用级连接。Linux 平台宿主负责 X11 回合、窗口终态与连接收尾。旧场景响应问题 `98953e79…` 沿原事项保留。

- 原型 `bf20473204ad4a5fbbd5e67b4883c88d`，提交 `00d2929001594b79a9631a3e6fea8870`。两窗四区脚本通过真实 XTest、公开草稿与结构连续链、目标退役与换绑、文件冲突、保存恢复。执行模型从另一个外部项目公开发现目标，完成窗口键入、公开 Apply、原焦点接续、Cancel、定向结构增加与保存关闭。不同记录的草稿、应用及字段版本独立，实体上下文 CAS 版本沿既有共同时间线。[原型提交读回](../../runtime/cjgui/platforms/linux/evidence/prototype-workspace-20261115/green/prototype-feedback-submission.json)
- 窄窗 `615888f7d4a8446383e8d554804603c4`，提交 `a2f47b1a1c7f4affabdfe916a3139046`。同候选在 1000×680、600×480、恢复增宽实际看到完整长状态与独立操作行。600×480 原文件存在拒绝后仍可改长路径并成功另存，原文件字节保留。保留多行标签重叠及先修状态后暴露的单行控件第二个绘制反例，实修失败累计 1。[窄窗提交读回](../../runtime/cjgui/platforms/linux/evidence/prototype-workspace-20261115/green/mixed-feedback-submission.json)

两项提交时读回 `pending_review`。测试环境为 openEuler aarch64、Xvfb、XTest 和 llvmpipe。实体键鼠、IME、读屏、Wayland、硬件 Vulkan、真实呈现延迟、较长负载、系统动效及图片租约仍待验证。来宾自有产物已回收约 625 MiB，宿主临时产物已回收约 111 MiB，来宾保持运行。[SDK、源码身份、原件与空间账](../../runtime/cjgui/platforms/linux/evidence/prototype-workspace-20261115/README.md)

<a id="linux-prototype-independent-review"></a>
## 2026-11-15 独立批准与接续

两项现已读回 completed：原型 review `50d7bd59aecc4aed85cdb3bb19a7027a`，窄窗 review `a6f71187594a47e6a1ae107df2d99300`，失败计数 0/1 保留。指导核 39/14 项提交快照、SDK 全部输出与原始源锁，另在包外含空格兄弟目录默认重建两种消费者（原型 ELF `26a50420…`、打印预设 `046e441b…`），原样复跑两窗四区、关闭重开/换绑、同版本旧目标拒绝、文件冲突/恢复及窄窗短长路径连续链，实际看图确认状态与路径行分离。[独立结论及完整原件](../../runtime/cjgui/platforms/linux/evidence/prototype-workspace-20261115/independent-review/REVIEW.md)。

单行横向光标跟随尚未验；旧场景协议、系统服务、动效、长负载和实体/硬件边界保留。下一包为[持续动效、窗口生命周期与输入可见性](2026-11-15-linux-motion-input.md)，继续复用共同机制追齐 Mac 已验范围。独立复核新增宿主保留约 21.3 MiB，来宾私有目录释放约 291.4 MiB，余约 34.5 GiB；自有窗口、进程、`:97` 及临时树已清理，VM 留运行。

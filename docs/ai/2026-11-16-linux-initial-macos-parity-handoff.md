# Linux 初步对齐 macOS：整包接续提示词

2026-11-16，按用户要求交给接替模型。以下是实施任务与交接快照；现行状态仍维护在 ACTIVE 的 L 段，本文件不另建竞争状态表。主模型由用户选择，本文件不自行更换模型或启动线程。

---

你接手 CJGUI 的 Linux L 线，工作目录 `/Users/jiangxuanyang/Desktop/cangjie`。用户已授权持续实施：完成一个完整阶段，向原指导线程集中交付，独立复核通过后继续下一阶段，不逐文件、逐补丁或逐阶段向用户重新索取确认。**目标是让 Linux 在当前支持环境中，初步对齐 Mac 已独立验收的普通应用能力，并交付真正可用的 SDK 与普通应用。** 直接从已有成果继续，不从 r33 重新移植。

本任务维护用户自己的 GUI 框架和自己的 Linux 虚拟机，工作包括正常功能开发、崩溃修复、构建和应用验收。上一个执行回合因平台自动内容判定中断；该中断不是代码验收结论。按当前工具规则正常工作，遇不可用操作具名记录，继续不依赖它的已授权工作。

## 1. 目标、基线与工作节奏

- 初步对齐的基线是**接手时 Mac 已独立复核通过的能力及对应契约**，不是主树所有最新文件，也不是把 Mac 的待审、失败和实验项都当成熟能力。先核 ACTIVE 的 E/L/V 段和它们的证据，将本包采用的范围简记在阶段说明。执行期间 Mac 新增能力留作下一轮增量，避免不断移动本包终点；重大共同缺陷仍及时协调。
- 通用能力留在共同仓颉核心；Linux 补窗口、输入、字体、系统服务和 Vulkan 渲染的必要适配。先找已实现能力再补接，不另造 owner、文档/选区权威、生成界面状态机或公共客户端。平台快照与来宾副本只消费明确来源，不成为第二主树。
- 已授权整体顺序是：**A 当前 AT-SPI 返修收口 → B 已验视觉组合接入 → C 普通工作区与公共客户端整合 → D 独立 SDK 和日常使用收口**。阶段内自己完成实现、相关测试、必要文档和集中报告，不修一个点就停工。发现影响本目标的相关缺陷，一并归因修复；无关扩展留给后续。
- 复核按已有反馈工作流完成。开发者提交 `pending_review`，不自己批准。原指导线程是 `01a1d9f3-99ae-73a1-9404-1f8acb0415ab`，原 Linux 执行线程是 `01a1d9fb-bd4c-7872-8a2a-2c6cd6189521`。用户已授权这条线向指导报告并接续任务。宿主支持线程通信时集中发送阶段报告；不支持时在当前对话给出可转交的报告。等待复核时推进独立准备，不把待审写成完成。
- 可按需使用用户已授权的 6.1 Sol、6.1 Terra、Luna 协作，思考档位按任务选择，写集清楚，子代理向当前执行者报告。主执行者对整包负责；型号不可用时自行完成独立工作，不恢复已取消的外部咨询安排。

## 2. 开工只读必要上下文

先读以下文件，再按问题追直接源码；不要重放全部历史任务：

1. `/Users/jiangxuanyang/Desktop/cangjie/AGENTS.md`
2. `/Users/jiangxuanyang/Desktop/cangjie/runtime/cjgui/ACTIVE_DIRECTION.md`
3. `/Users/jiangxuanyang/Desktop/cangjie/docs/plans/DESIGN_INTENT_INDEX.md` 的共同源码、相关机制和只读参考入口。
4. `/Users/jiangxuanyang/Desktop/cangjie/docs/ai/2026-11-15-linux-accessibility-continuation.md`，重点为 `linux-atspi-independent-review`。
5. `/Users/jiangxuanyang/Desktop/cangjie/runtime/cjgui/platforms/linux/evidence/accessibility-20261115/independent-review/REVIEW.md`。

普通应用部分先使用 `cjgui-app-dev` 并识别实际 SDK；仓颉开发先读 `cangjie-coding`。本仓库存在 `.codegraph`，理解/定位代码先用 CodeGraph；覆盖不足再定向源码核对。反馈按仓库 `runtime/cjgui/skills/cjgui-app-dev/references/feedback-workflow.md` 处理，查询相关问题，实修前认领，保留旧失败和原件。

优先在原执行线程换模型接续。同一线程保留真实身份和有效认领；若换新线程，先确认旧线程、子代理及自有构建已停止，再按实际身份办理认领交接，不冒用旧线程身份、不打印认领令牌，也不只凭等待时长抢占。

## 3. 现有成果与中断断点

以下已有独立验收范围直接复用，只有本轮受影响边界需要回归：X11 文本交换、默认包外 SDK/混合表单、原型工作区、动效与长值、系统 IME、PNG/JPEG 与集合消费、目录项目流程及批准 r19 公共客户端。干净 Cancel 已单独批准：全新干净卡片拒绝且上下文 0→0；正文相同但 draft/applied 版本为 2/0 时，正常取消结算为 2/2。不要重新修这些已绿问题。

当前系统桥问题 `bb79f300c4ae44e89144d229323ee2e1` 在接续核对时为 **claimed，generation 2，失败累计 2**；它不是已通过。Cancel `57747a05643e4888a6308f8cbe52672d` 为 **completed，failure 0**，批准事件 `be6ca922b6be448b97e1e69c8ac2e1fb`。开工再读实际状态，不能用此快照覆盖后续进展。

前候选 SDK `e0407b3f6a164536591a057be7af41a974ac3de41e676931aa256328ce0b0982` 的系统桥整包被独立退回。返修已修改以下四个文件，并已生成新候选、完成两款普通应用的默认构建：

- `runtime/cjgui/platforms/linux/native/cjgui_linux_atspi.c`
- `runtime/cjgui/platforms/linux/native/cjgui_linux_atspi_text.c`
- `runtime/cjgui/platforms/linux/native/cjgui_linux_atspi_text.h`
- `runtime/cjgui/platforms/linux/native/cjgui_linux_session.c`

接续核对时四文件当前内容与返修候选一致。通知改为比较客户端所见选区；session 内的 AT-SPI 节点临时数组改为可复用的有界存储。编译器栈占用记录为 **131,376 B → 272 B**。这是已经完成的改动与测量，**不能只凭栈帧变小宣称首次崩溃已修复**，仍需把候选与原始故障因果、普通运行结果对应起来。

现存工作目录、包和构建身份见文末断点附录。先核身份并复用这些结果，源码未变且构建收据匹配时，不重新编译相同输入。新候选的受影响运行回归及独立复核还未收口。

## 4. A 包：完成系统无障碍与崩溃返修

**选区通知。** 复用原标准 libatspi 普通应用反例。正文 `A中文😀éZ`，系统坐标为 Unicode scalar：折叠光标 1:1→选区 1:3，随后 1:3→1:4，原候选均受理且读回正确，却只有 caret 事件；改变 anchor 到 2:4 的正控有选区事件。原执行者另发现折叠光标移动会误发选区事件。接续已有修复，验证固定起点扩展/收缩、建立/移除选区、Unicode 转换、必要的方向变化，以及折叠光标移动和纯读静置的负控。不要把 anchor/caret 只要变化就一律算选区变化。

**首次输入崩溃。** 独立复核第一轮在系统发现后立即 GrabFocus、SetTextContents，owner 已接受修改，随后 SIGSEGV。栈经过 `FT_Load_Glyph → FT_Get_Advance → hb_shape_full → lt_shape_run`，正在整形普通标签 `卡片 A · 6301`；下一轮未崩溃不抵消首轮。原始 core、日志、线程栈已归档。先沿已经发现的栈占用、owner 调用路径与节点存储变更完成因果核对；必要时再检查字体 face/size、测量/绘制与资源生命周期。复用已有诊断，不重复收集大量相同日志，不仅凭库名归因 FreeType。不得用延迟、预热、重投、扩大栈预算或放宽断言代替应有的修复。

**整包闭合。** 让同一最终正常候选通过必要反例和一次受影响连续链：系统发现 → 手写/生成字段编辑 → 人的键盘输入接续 → 公开同 owner 读回/Apply → 锁定拒写与解锁 → 相关退役/关闭。若改动影响总线、模态或双窗，再补对应短链；其余适用旧证据保留，不机械重跑 54 步、图片、IME、目录全部矩阵。普通系统客户端与 Orca 真实读屏分别标记。完成源码、SDK、真实 ELF/native 对应与资源收尾，提交指导独立复核。

## 5. B 包：对齐已验绘制组合

复用共同场景、图片资源和 Linux 现有 Vulkan 路径，以 Mac 已批准的正常消费者契约为目标，补普通应用实际缺少的绘制组合。

- 先查现行 Linux 能力。2026-10-19 的旧视觉表曾写 Linux 缺图片管线，但 11 月图片/集合包已经推进；旧表用于定位契约和原反例，不能照单重新实现。
- 核并补需要的图片 tint、组 opacity 的隔离合成、有效圆角/裁剪，以及与现有文字、图片、阴影/动效的组合。组内内容重叠时应先成组再合成，不能逐节点乘 alpha 冒充组透明度。只把 Mac 已有正常消费证据的范围列入本包；仅有实验或探针的高级效果，明确保留边界。
- 对齐已接受的变换顺序与恢复，包含非等比 `2×/0.5× + 45°`、`3×/0.5× + 90°` 的必要对照；复用普通入口和已有期望，不复制整套视觉框架。
- 严守当前契约：translate 要核可见位置命中及原位置负控；scale/rotate 若基线仍为 paint-only，保持其布局、命中与编辑几何边界，不能悄悄扩大为全交互变换，也不能宣称已全交互对齐。
- 几何/裁剪、实际画面和可操作状态分别确认；先保留能区分缺陷的反例，相关改动汇合后做一次普通连续消费。新增离屏资源须有尺寸/数量边界、失效和释放，不以无界缓存换通过。

定位入口为 ACTIVE 的 V 段、`runtime/cjgui/examples/range_text_window_app`、`runtime/cjgui/platforms/ohos/evidence/visual-capabilities-20261018/README.md` 及当前 Linux 图片/动效阶段。需要参考变换与合成机制时按 DESIGN_INTENT_INDEX 查只读源码，不引入 Flutter/Qt/SDL/Skia/GPUI 等外部 GUI 运行时。

## 6. C 包：普通工作区与公共客户端整合

以现有 `mixed-form` 和 `prototype-host` 为两款真实消费者，在同一最终 Linux SDK 上完成 Mac 已批准能力的接通与必要补缺，不为演示另造大应用。

覆盖正常建项/打开与切换目录、列表/集合选择、详情字段编辑、Apply/Cancel、保存/重新打开、合法草稿保留、脏关闭提示、不同 owner、双窗关闭后另一窗继续，以及手写/生成/混合界面的共同操作。已有完整链可按源和影响范围复用，重点验证新增组合后的衔接。

公开操作继续走真实 owner：发现对象/字段/动作 → 有界读取 → 用新鲜版本编辑 → owner 读回及画面反馈 → 人继续输入。保留过期上下文、失效绑定、关闭窗口的准确拒绝；区分请求受理、业务写入和画面呈现。生成区域重排/替换复用既有定义、stable key 与候选事务，不重做公共编辑器或第二份业务数据。实际模型消费与脚本客户端证据分别记录。

开工核 Mac 最新独立批准的公共客户端。交接时 Linux 沿批准 r19，Mac r23 仍待复核。保持明确来源；只有后续版本真正获批且属于本次接入范围，才选择性接入。保护 E/H/W 并行修改，不整树复制主树，也不按文件“更新”时间选版本。

## 7. D 包：SDK、正常桌面与普通负载收口

通过现有唯一导出/建项/构建入口形成最终开发包。在仓库外含空格路径解压，默认创建、构建并运行两款普通应用；正常入口不依赖旧会话目录、私有启动替身、手改依赖或未随包的源码。指导此前用原 ELF launcher 作独立复核，不等于允许它成为交付入口。

系统输入、图片/集合、工作区和无障碍已经具备的正常链，在最终候选中按受影响范围接起来。除隔离 Xvfb 外，在现有来宾普通桌面条件可用时补一条窗口管理器下的真实窗口、焦点、键鼠、resize、目录/输入法短链，保护用户实例；不可用时保留明确未验，不用后台探针冒充前台使用。

记录一段代表性普通使用的启动/输入/滚动反馈、CPU、RSS、FD 及必要 GPU 资源变化，定位会打断使用的阻塞、丢输入、重复准备或持续增长。沿既定普通负载做一次有意义的验证，无新改动/失败/疑点不重复；不新增极端 GiB、长时间循环或跨平台同数字考核。虚拟 GPU 数据只说明该环境，不能外推物理 GPU 性能。

补准确用法、依赖、支持范围、限制与正常失败反馈。最终交付应满足：普通开发者可用同一个 SDK 创建和修改界面，手写/生成及人/外部操作接续，正常连续使用没有遗留的已知崩溃或数据/状态破坏，包外消费可复现，剩余平台边界如实列出。

## 8. 范围、验证与收尾规则

本次默认支持 **openEuler 26.09 aarch64 / X11**。Wayland、Linux x86_64、物理 GPU、完整 Orca、复杂富文本及完整虚拟集合无障碍等，按实际已验范围列明；没有对应设备/实现证据，不写成通过。Mac 自己尚未通过的能力不强行算作 Linux 落后项。初步对齐不等于所有 Linux 发行版正式发布，也不自动启动 Pharos 全部产品迁移。

遵守 AGENTS 的工程、重复失败、产物容量与验证投入规则：

- 保护混合脏工作区，不 reset/stash、切分支、覆盖别线改动或随意新开工作树；未经用户要求不 stage/commit/push。构建产物按准确任务归属处理，不关闭未知进程和窗口。
- 桌面开发/验收已有授权，按需使用，无需重新等用户让出；用户明确接手或暂停时停止前台操作，独立工作继续。多个执行者不争用同一个桌面。
- 同一 cjpm target 串行，默认 jobs=2。先核宿主/来宾空间，新增保留默认每线 ≤10 GiB，预计峰值后宿主至少剩余 20 GiB。复用工作目录，完整产物只保留当前候选和最近一个可用交付；保留必要失败原件，及时退役重复构建/搬运副本。不得删除别线、用户数据、SDK 或虚拟机镜像。
- 每次验证要回答具体实现、风险或交付问题；保留失败原件，不以重试和缩小负载改绿。连续无收益修复按 AGENTS 复盘/升级，普通明确接线自己完成；只暂停依赖具体阻塞的工作。
- ACTIVE 只更新 L 的一段当前摘要，原则上 ≤600 字。原阶段页记录证据和剩余项，不逐轮增建台账、执行卡或“当前”目录。

每个完整阶段集中报告：实际新增/修复能力、复用入口、源码/SDK/ELF/native 身份、正常消费者与原始反例结论、反馈状态及剩余边界、本轮新增/保留/释放空间。最终交一份简洁的“Mac 已验范围—Linux 对应结果—尚未覆盖”对照，逐项关联真实证据。**先核断点和现存成果，然后从 A 包开始实际推进，直到上述初步对齐目标完成；不要停在计划、代码存在或编译通过。**

## 断点附录：2026-11-16 实时核对

临时目录可能随后退役，使用前核身份；不存在时从正式证据与冻结包恢复，不能从未知同名目录取源。

- 宿主返修工作根：`/private/tmp/cjgui-atspi-rework.8eb9eze3`
- 来宾返修工作根：`/var/tmp/cjgui-atspi-rework.i9DX2k`
- 来宾新 SDK：`/var/tmp/cjgui-atspi-rework.i9DX2k/Rework SDK`
- 现有标准客户端回归驱动：`/private/tmp/cjgui-atspi-selection-regression-20261116/selection_event_regression.py`
- 返修包 `linux-dev-atspi-rework.tar.gz`：`67d2deb0f4e14c597dd318c4996124f67ceb03a17a8c160a3e25bee752eeded5`
- 去宿主归档元数据的等内容包 `linux-dev-atspi-release.tar.gz`：`652b22b4c81772e0d156834c953817033fc3fdb23ff05cfb174a3f318e294dc5`。原执行记录核过内容/类型/模式相同；接替时结合 `rework-provenance.json`、`atspi-rework-lock.json` 核实际输入，不混用压缩包哈希与内容闭包哈希。

两款新候选 `framework_source_selection=production`，正常构建收据及 ELF/native 实物哈希已读回匹配；这里不声明运行验收：

| 消费者 | build_id | ELF SHA-256 | native SHA-256 |
| --- | --- | --- | --- |
| Linux Mixed | `fa5b81183913402dbe6128a40a764356` | `36ffa8884334f3fb60bebea130e2800a4a6422d03c56ab98d8bcf6683d1eb41f` | `b8c1a45777080a12e881e25b9cd99d8c88ba7774ed9a716f6f6dc6f5045ab3ab` |
| Linux Prototype | `877545f239844490bd8c3b1dd2eead61` | `99fceac0ac687a95631a07c16eafab085f1cfa27cc44141834be0c6404ff9755` | `4da7582bb778e90a9402d8ba88eff82fb0eb308baeb5e56e0a9dc4050752e0b2` |

来宾连接：`ssh -o BatchMode=yes -o ConnectTimeout=8 oeuser@10.211.55.4`。Parallels 来宾为 openEuler 26.09 DevStation，UUID `{d6b759f8-a089-4c3b-a70c-d804942c5829}`，既有配置 8 vCPU / 16 GiB；不因接续重建或改配。工具链 `/home/oeuser/cangjie-dl/cangjie/envsetup.sh`，普通构建设置 `CJGUI_CANGJIE_TOOLCHAIN`。宿主工具链按 AGENTS。核对时无 cjpm/cjc 进程，来宾可用空间约 36.5 GB；这些都是即时快照，开工重查。

正式原件根：`/Users/jiangxuanyang/Desktop/cangjie/runtime/cjgui/platforms/linux/evidence/accessibility-20261115`。其中 `independent-review/review-results.tar.gz` SHA-256 为 `3e0f2b034eba6c65e61058f4caa609260d74c9dd4938db05166a3b88bd1cc4ea`，含首次失败、第二轮通知反例、压缩 core、堆栈和复现脚本。指导私有复核根已清理，不要寻找它作为新构建输入。

前序阶段按需查：`docs/ai/2026-11-14-linux-x11-transfer-continuation.md`、`2026-11-14-linux-sdk-mixed-workspace.md`、`2026-11-15-linux-prototype-workspace.md`、`2026-11-15-linux-motion-input.md`、`2026-11-15-linux-image-collection-consumption.md`、`2026-11-15-linux-directory-project-continuation.md`。它们解释各自已验边界，不要求开工逐份全文重读。

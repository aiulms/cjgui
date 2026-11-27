# CJGUI 当前方向与实施状态

更新：2026-11-14。方向保持“仓颉核心、高性能自绘 GUI、人和 AI 共同理解/操作/生成界面”；具体能力按正常消费者证据分层，不以某个编辑器样例替代框架完整度。**2026-10-19 起执行主线收束为「共同 CJGUI + macOS 参考实现」，其他平台按稳定能力簇接入，见下。**

**阅读与更新：** 执行者读 [AGENTS](../../AGENTS.md)、本页自己这一线和当前任务，再查直接相关源码；不默认读历史全文。每线只替换下面一段当前摘要，原则上不超过600字；逐笔原数、哈希清单与过程写既有阶段页/证据目录，不继续扩长摘要。指导规划另看[共同源码与资产导航](../../docs/plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)。

**共享优先：** 按 [共同实现与平台复用](../../AGENTS.md#shared-implementation)，先复用主树与已接通消费者，平台只补必要差异。主树、OHOS snapshot、Windows 冻结包尚未宣称全量同版；本任务记录实际输入源和共同回接边界，禁止整树覆盖并行改动或再造同一套 owner/交接规则。

**咨询与授权：** 已取消默认/强制 Pi→GLM5.3 及自动换顾问；向指导升级不等于外部咨询。只有用户当前明确授权才调用，见 [唯一咨询规则](../../AGENTS.md#independent-model-consultation)。执行对象以用户最新分工和下方当前任务为准，文档历史不自动恢复旧线。

**空间与保护：** 复用工作目录、默认每线新增保留≤10GiB、峰后宿主至少20GiB，具体已批准的更严限制/例外见各线；实际驱动落实限量与收尾，见[容量规则](../../AGENTS.md#artifact-space-budget)。旧存量、其他线及用户资源不清理，未经要求不 stage/commit/push。

## 执行主线：共同 CJGUI + macOS 参考实现（2026-10-19）

用户决定收束平台并行：**通用能力在仓颉核心实现，macOS 先做成真实可用的参考实现。2026-10-27用户明确鸿蒙已有独立线程正在执行同源复用，沿H当前任务接续；DS仍与Sol负责框架，不把DS下一包派成鸿蒙移植。W保留已有交付与缺口。2026-11-14 用户授权 [L 线](#linux-current)从 Linux r33 恢复独立推进。** Pharos 继续做真实消费者、暴露框架问题，但编辑器全部需求不再决定框架进度；新簇若破坏它原本可用的输入、保存或关闭，按回归缺陷修复，旧 GiB 与性能门不重新成为新能力的前置。集中 Mac 验证不等于把通用逻辑写进 Objective-C：组件、布局、状态、事件、资源声明与共同操作入口仍归仓颉核心，Metal、系统输入、线程与原生资源留在平台层。

**首个成熟版本优先（用户最新决定，2026-10-19）：** 以高性能、可供普通应用稳定使用的公共框架为目标，先补齐[首版范围内的实际缺口](../../docs/plans/2026-09-26-framework-capability-roadmap.md#first-mature-version)，再扩展平台与高级能力。布局表达、正常输入与无障碍、手写/生成共同接入、开发分发与轻量诊断、普通负载性能和资源责任共同收束；已有能力复用，不能凭组件名或关键词缺失重造，也不能凭测试数宣称成熟。后续每簇解决一个有交付收益的缺口，不继续堆样例功能；必要验证随实现汇合，不为每个小修复重跑历史矩阵。

**2026-10-23 用户优先级确认：** Linux 在 r33 复核后封存，保留交付与未完成项，不再下发平台扩展或为封存补跑旧验证；资源转向共同框架缺失能力。Sol 主责共同运行时/Mac 连续输入、普通负载性能与资源，DS 主责公共声明、手写/生成接入和唯一 SDK，并在下一包统一接管原 C 的公共客户端与编辑工具。有限运行时组合定义、保存计划/跨进程执行/票据接续已有交付，后续复用现有 region、typed client、字段/动作与 owner，收束真实使用和开发成本，不从零重造。C 已关闭，不再独立派工；Mac 首版独立验收，共同能力不取各平台当前支持的交集；Linux 恢复须有用户新指令。详见[关键缺口与首版结束条件](../../docs/plans/2026-09-26-framework-capability-roadmap.md#first-mature-three-lines-20261021)。

**2026-10-23 方向补充（交付后校准）：** 减少 UI 修改的编译/重启与现场恢复继续是主目标。有限组合、不同 owner 复用与零重启公开修改已有证据；DS47 已补最终包的不同 owner 输入/Select/Apply 和正常关闭，本批真实模型消费与普通性能仍分开判断。下一步 Sol 修连续交互与成本，DS 按[统一施工图](../../docs/plans/2026-10-23-ds-runtime-ui-development-blueprint.md)推进多定义一次提交、界面文档保存/载入、公共工作区组件与低重复接线的多对象接入，贯通客户端、正常消费者和 SDK。依据实际接入代码、构建/重启次数、反馈和资源成本判断收益。当时 Linux 保持封存，现行安排见 [L 线](#linux-current)。

既有三阶段及其范围：

1. **普通应用组件组合与公共接入收束（已按原范围交付）**：复用组件、虚拟列表、可搜索面板、主题、弹层与视觉效果，打通列表筛选、详情编辑、菜单与弹层、键盘导航、窗口缩放、图片及状态反馈。已有能力直接消费，缺失才补；沿用现有普通消费者，不新造大应用。完成标准：**既定七类操作完成一条正常连续会话，并实际换一次业务字段和布局，不需要修改 native，也不需要在应用里复制输入或提交状态机。** 满足后进入阶段 2，不顺手扩成完整控件库；必要失败检查仍按改动风险执行。
2. **手写与动态界面的共同接入与开发分发（已交付）**：通知混合表单与新建 `mixed-form` 打印预设共用字段、动作和 owner；公开生成／同 key 重排后人继续编辑，独立客户端可读写／Apply，默认手写无需连接。复用现有创建脚本与公共 catalog，未另造解释器或控件库。最终候选受影响连续链通过；共享target测试结束后一次根skip-script成功、输入前后无漂移。开发预览包从仓库外解压根完成独立创建／编译与人＋公开客户端短链，实际分发出口已交付。后续新能力另按完整任务簇安排。
3. **稳定能力簇的跨平台复用**：迁移同一组组件和同一个消费者，检查平台还需补哪些接口；若仍要复制大量业务或共同状态逻辑，先修正共享边界。H、W、L 的平台接入各沿下方当前任务推进，Mac 首版按共同框架和参考实现的范围独立验收。

性能随能力做，不做无限专项：普通操作卡顿、输入丢失、内存持续增长仍须处理；已确认的滚动纹理反复分配在相关绘制能力中优化；1GiB 极端编辑、轻微残余顿挫、所有平台统一性能数字保留未完成状态，退出主线关键路径。每簇采用「必要反例 + 一次正常连续消费」，没有新问题不重复整包；不能用缩小负载把旧门改成通过，但可以明确后置旧门。

阶段2候选、公共接入和根构建已按原范围收口，不等于首个成熟版本已完成。2026-10-29按用户指令，由下方同一Mac主执行线程持续补首版能力与使用质量，旧Sol/DS两线保持停止。各平台当前任务和同版证据见下方各段。

## 当前阶段与执行状态


### E · macOS

**2026-11-27 E 当前 · r75 独立复核通过，下一阶段转入首版收口。** 执行改为 GLM-5.4 主会话规划复核、两个 flash 子智能体（DeepSeek 4.1、GLM-5.3）执行；旧 codex 线程已停并交接。r75：列表声明 `allowCreate` 后，人在窗口或外部经公开 `CREATE_RECORD` 走同一 owner 新增记录，`createdKeys` 随会话恢复，兼容旧格式；定位只认同视口列表内可点击的同记录标题，只认请求后新接受的场景，筛选、收起、新请求均结算在途状态；外部键首尾空白按 `invalid_record_key` 拒绝。复核在定稿成品独立复跑：新增 46 项通过、会话解码一致，定位 R1–R5、R7 复现；单测 74/74。反馈 `e4af8ef0…` 已 completed，失败 0；观察 `11b6f487…`、`83563e40…` 未认领。未验：滚动接管（执行者观察到两次，复核 17 次未复现）、空种子首条、定位输入框与键 `key` 的标题同名、新增后列表不滚到新行、真手感、其他平台。Kit `c8ba4267…`、宿主 `ed3bf7de…`、成品 `8a512df6…`，框架沿 r73 SDK `b4d00a0a…`。原型宿主到 r75 不再加功能，留作参考消费者。[r75 复核](../../work/prototype-public-observation-20261114/r75-author-create-record/review-20261127/REVIEW.md) · [r75 交付](../../work/prototype-public-observation-20261114/r75-author-create-record/README.md) · [§194](../../docs/ai/2026-11-14-prototype-public-observation-workflow.md#r75-author-create-record-review)


### CJGUI 应用开发技能

**2026-11-13 当前：** v9 原视觉收据机制已独立批准（9d6d2170），本轮新增两项易用性修订待独立复核：需求词能定位已有绘制/动画能力，布局指南与 scroll-layout.space 明确余量用途、滚动自然高度和手机组合；40项相关/基础测试通过，不代表GUI自动审美。Windows页面外空区7d1b3868、鸿蒙详情卡内余量462e28e6已分别保全用户图与疑似审查，身份/同候选几何待各平台补证，不合并根因、不宣称底层已修。链接安装跟随维护源，冻结SDK未改；检索91a78cab/空间095756cb交待复核。见[增补交付](../../work/cjgui-skill-usability-20261113/README.md)，保留[原独立审查](../../work/cjgui-skill-visual-workflow-20261112/independent-review/REPORT.md)。

### C · 公共运行时界面编辑入口（2026-10-23 当前）

**2026-10-23 C 当前：**第九包已复核收口，248项原结果、票据保存/退出码、公开多定义/三owner链按原范围保留。client b2b5f2c7、edit 09295e5e、example 47444f16、用法98c50340已入DS47最终SDK57810d48；DS已补不同owner的HID输入、实例Select、Apply和正常关闭，双方证据不混写。C不再派工、追加验证或轮询；其Python客户端/编辑器/示例/测试/指南写权在下一DS整包统一转交，旧实现与反例复用。无新增应用/构建树、无代理/Git写；沿原空间账及≤10GiB/峰后≥20GiB规则。[指导复核](artifacts/c-runtime-edit-20261023/RESULT.md#guidance-c9-accepted-20261023)。

### H · HarmonyOS

**2026-11-16 H 当前（au8真实51进展保留，限域补交，原执行者接续）。** unsupported claim归普通owned及接受后重声明修正成立；真实插入typed v93/origin0、delivery commitv7与受控替换/删空至v94有原件。SDK仅替换两文件，缺session/range配套方法、inner641两项失配、身份仍au-final；需补完整闭包/公开owned配置并包外消费。重投旧事件、静置未消费和Will拒绝未覆盖完整typed重复、发布干扰及owner拒绝，按原ticket窄补；受控包原件身份另核。955/b552同修复review`3989a3a8…`退rework，repair_failed=false，失败仍2。HAP`a71e8931…`为O1，继承au6有效范围；因字段改走51补一次受影响人链。O2/外部门未验，不称移植完成。[复核/提示词](../../work/harmonyos-port-20261109/REPORT.md#h-au8-guidance-sdk-closure-20261116)

### W · Windows

**2026-11-16 W 当前（preview27复核完成，§10待执行）。** 03a7e500/66650b90已批准completed，失败0；preview27 `59f1773f…`303文件及导出一致。已核B可见→窗口输入→Apply、图片v2可见、移除/再加入后首笔、双窗图片关闭链；未证明异步旧完成/在途关闭。新确认正常建项缺resources/图片`f8d9f613`，菜单后焦点`25f7027d`未修。原执行AI按[§10](../../docs/ai/2026-11-15-windows-shared-core-consumer-migration-prompt.md#windows-v2-workspace-next)修两项，并复用共同PrototypeWorkspaceSession/MultiHost和Windows宿主接通v2两窗四区域；目录选择器/安装签名/全DPI与IME后置。保留冻结包，不重跑旧矩阵。见[复核](../../work/windows-shared-core-review-20261116/preview27/REVIEW.md)、[报告](../../work/windows-shared-core-migration-20261115/REPORT.md)。未stage/commit/push。

**历史摘要（2026-10-18，候选81，用户决定收口）：** W交付完成，未证项按用户决定保留。**交付**`delivery/Pharos Windows Preview 81.zip`（sha 28a35e3b…，8,016,927B；EXE 1fd5530d…；源 046f7e00…）。**四项验收在 81 上实跑为绿**：发布包开箱运行、连续操作链（保存252035B/v23/`82df1664…`→新PID续写）、真实系统IME外部改版（failures=0）、设备恢复（failures=0）。**用户决定（2026-10-18）**：屏幕像素100ms门保持未证（呈现104ms；本机几何仪器分辨不出），主树三特性移植暂不进行。主树已回接`refreshIfNeeded`门并经独立消费者验证；三特性闭包、补丁与清单留在 evidence/…/W-BACKPORT-TO-MAIN-TREE.md。固定15GiB；无咨询/Git写。

<a id="linux-current"></a>
### L · Linux

**2026-11-16 L 当前（待独立复核）。** 接替 `dsh:session-61e721e1`。A：选区通知按系统所见区间、发布栈帧 272B、旧 5/6 轮 SIGSEGV vs 新 8/8、51/51 链；最终 SDK 复验后重交 `f208fdaa`。B：组透明度隔离合成等绘制组合探针 30/30（RED 27/27）。C：目录项目、R19 公共操作、双窗继续、普通负载（启动 0.3s、静置 0 重绘、FD 稳定）通过。D：仓库外含空格路径建项构建（`720a0ee9`/`0652cd7d`），mutter 两流程 8/8、6/6，修首帧映射竞态。余：Wayland/物理 GPU/读屏/IME 未验。[A](platforms/linux/evidence/accessibility-20261115/rework-20261116/README.md) · [B](platforms/linux/evidence/visual-composition-20261116/README.md) · [C](platforms/linux/evidence/workspace-integration-20261116/README.md) · [D](platforms/linux/evidence/sdk-delivery-20261116/README.md)

### V · 跨平台视觉能力（2026-10-19 收口）

普通入口 `runtime/cjgui/examples/range_text_window_app`：点击验证 translate 可见命中、zIndex 顶/同值后写者命中、组 0.45/0.65 隔离合成、tint 乘色、1.5×+20° 与恢复。修 macOS 首帧纹理竞态（补一次 completion+snapshot），首帧即出图。effectGroup 含组自身 `[i,i+count)`，OHOS 两端改齐用 SaveLayer；OHOS translate 命中/tint MODULATE 已接；macOS effect hash 含 scale、输出范围按旋转包络；局部快路遇组内非单位 scale/非零 rotation 退出到通用路径，纯平移复用保留。非等比 2×/0.5×+45°、3×/0.5×+90° 确认 macOS 先 scale 后 rotate，恢复后复用正控通过；OHOS/Windows/Linux 未跑该组合，不写四端同序。Windows 仅 mingw 语法编译，R7 未动，来宾未跑；OHOS 新计数/交互/双素材未真机重验，HAP 构建受既有 ArkTS 错误阻塞。[阶段页与证据](platforms/ohos/evidence/visual-capabilities-20261018/README.md)。

**2026-11-16 L 视觉组合（B 包）：** Linux 已消费 `effectGroup` 有效组不透明度的隔离合成（在途 slot×嵌套深度上限 4 的离屏目标 + 预乘 over 合成；非 normal/mask/backdrop/超深按内联，不逐节点乘 alpha）。普通探针 30/30 像素与真实命中读回通过，同源码 RED 27/27 按修复前行为通过；已消费图片 tint、有效圆角裁剪、2×/0.5×+45° 与 3×/0.5×+90° 的「先 scale 后 rotate」、translate 可见命中/原位不中、1.5× 恢复。共同层修复 `sameStyle` 漏比较 `scaleX/scaleY`（只改缩放不提交 native present）。边界：全视口目标、无局部目标/内容签名复用，multiply/mask/backdrop 未绘制。[证据](platforms/linux/evidence/visual-composition-20261116/README.md)

## 已接受的交付

既有功能、各版本正常链和RED/GREEN只按原范围复用；本页E/H的“整包未完成”不撤销其已验子集，W原R7交付也不使后续拖选性能自动通过。精确构建身份和原件以各线当前链接为准，不混用不同版本汇成一次最终验收。

其他通用框架资产（样式、动效、材质、图片、语义与诊断）保留于[能力路线与阶段入口](../../docs/plans/2026-09-26-framework-capability-roadmap.md)。F5的实际VoiceOver及性能边界仍按[原复核](../../docs/plans/2026-09-26-framework-capability-roadmap.md#f-accessibility-consumption-review)留开，本次不恢复旧执行线。

## 保留边界与下一步

- 每次阶段接续同时检查通用框架能力、平台接入和真实产品体验；先解决影响当前使用的共同缺陷，再安排同一任务簇中的新增能力，不无限延长验证脚手架工程。
- 手写/生成/混合界面、人和AI共同操作、资源与性能、系统输入及语义仍属完整目标。缺口留在对应阶段与[设计导航](../../docs/plans/DESIGN_INTENT_INDEX.md)，不用“平台各自实现”或样例全绿代替。
- 首页滚动Metal资源增长的用户反馈仍随E线接续：已有局部纹理复用成果及收益未证边界见E当前证据；历史四轮峰值与静置回落保留于[原诊断](../../artifacts/scroll-memory-20261011/summary.json)，不据此称内存泄漏或承诺降幅。
- [收束前完整历史快照](DIRECTION_HISTORY_20261013.md)保留所有旧轮次、失败累计、咨询事实和原件链接。它不是另一份当前状态；仅在查具体旧问题时定位读取，旧“在途/阻塞/下一步”不自动恢复。

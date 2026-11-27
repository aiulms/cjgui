# CJGUI 鸿蒙：保留真实51进展，补完整SDK与原票据证据

2026-11-16。au8真实51插入、typed诊断结果、delivery画面提交及受控替换/删空进展保留。独立复核发现SDK只替换两文件、缺配套方法且内层清单失配；边界证据不足以证明完整回执重复、owner拒绝及未消费票在发布后的行为。955/b552经review `3989a3a8…`退回rework，repair_failed=false，共享失败仍2次。原执行者完成限域补交与一次公开独立消费，不重开旧整矩阵。本指导未改实现、构建、运行测试或设备。见[REPORT §31.31](../../work/harmonyos-port-20261109/REPORT.md#h-au8-guidance-sdk-closure-20261116)、[复核](../../work/cjgui-guidance-au8-review-20261116/review.json)与[复制提示词](../../work/cjgui-guidance-au8-review-20261116/next-prompt.txt)。

```text
继续鸿蒙 H 线，执行 au8 独立复核后的限域补交。必须实际加载当前版 cjgui-app-dev；仓颉实现同时使用 cangjie-coding。按整包推进，定位、修复、验证、装配后集中报告，不逐补丁请示。

本包交付目标：完整、可独立消费的 owned-51 SDK 与最终 HAP，并补齐尚未证明的原票据终态。保留已成立的真实51进展，不重做整个鸿蒙移植或旧测试矩阵。

仓库：/Users/jiangxuanyang/Desktop/cangjie
现有消费者：/Users/jiangxuanyang/Desktop/CJGUI Prototype SDK Consumer F
技能入口：/Users/jiangxuanyang/Desktop/cangjie/runtime/cjgui/skills/cjgui-app-dev/SKILL.md
独立复核：/Users/jiangxuanyang/Desktop/cangjie/work/cjgui-guidance-au8-review-20261116/review.json
集中报告：/Users/jiangxuanyang/Desktop/cangjie/work/harmonyos-port-20261109/REPORT.md §31.31
原件：/Users/jiangxuanyang/Desktop/cangjie/work/harmonyos-port-20261109/evidence/continuity-au4-20261114/b552/au8

先读 AGENTS.md、ACTIVE H、上述复核和直接相关源，识别实际消费成员/编译配置。955为canonical、b552为same_fix；submission ddc35734…经review 3989a3a8…退回rework，repair_failed=false，共享失败数仍为2。重新认领真实源写集，不清零历史，不新建同义问题。

一、保留的成果

保留TEXT_SERVICE_UNSUPPORTED→(false,None)的分派修正，以及owner接受后刷新/重声明owned source的修正。真实IME插入在诊断包上已有完整typed读取；delivery a71e8931…上已有ticket1 owner_v93/post_origin0及accepted commit v7。受控包的替换→93、删空→94和可见空标题也保留。

诊断包、受控包和delivery分别陈述。最终净源HAP无诊断getter，不能说它也打印过诊断包的三项readback。au6的普通28/保存/独立导入证据按原范围继承。

二、补完整SDK闭包与消费配置

当前au8-export只从au-final替换两个文件，不能作为完整同源SDK：
- 新window调用ohosInputSourceBasis/ohosVerifyPostimage，但包内main_core没有这两个方法的定义；text_session.cj/range_text.cj未带入au7配套实现。
- outer清单2316项通过，但inner641项中window/runtime_renderer_session两项失配；VERSION/README仍声明au-final。
- native/header也不与当前责任源完全一致；仅两个文件哈希相同不能推出完整依赖相同。
- rangeTextEditDeltaDelivery=true目前只落在Consumer F的ohos_app.cj，责任模板/原型示例没有对应公开配方。

以最后完整冻结基线加实际维护增量恢复闭包，复用现有导出器。纳入本次真实依赖的session/range/native/header及消费配置，不整树覆盖主树/E/W的并行改动，也不只改清单数字。消费者text_session与责任源的已见差异仅一处行尾空格，不把它当功能缺陷；native差异需按实际构建宏及测试专用入口核对。

将owned-51配置放入同版原型宿主的公开接缝/配置配方，不硬编码消费者路径，不无依据强开所有普通应用的行为。装配稳定后一次生成完整内外清单、VERSION及README，保证实际内容、身份和声明一致。

三、补原票据证据，先复用再补验

现有边界原件不能扩大结论：
- edge_run4的替换/删空后查询分别为rc=-1、ticket=0；这不撤销native已记录的成功写入，但尚不是按原ticket读取的完整typed结果。
- 重投旧事件后owner94不变，证明没有再次写入，不等于重复完整typed回执已幂等确认。
- 未消费ticket3只在静置、无新提交下读回0，未覆盖无关发布/重绘和原预算边界。
- choice_source_invalid发生在Will准入，不能替代“已入队51经owner拒绝并完成原票”的证据。

使用已返回的明确ticket ID，关联原owner判决、version/postOrigin/basis、registry终态与实际依赖消费，避免用稍后被下一事件清空的last-event槽查询。补一个原owner明确拒绝且零写入的51反例；补相同完整回执重复确认，以及未消费票在真实无关发布后仍不终态。预算沿用同版有效原件，缺失时才补有界验证，不扩大上限。

顺带核清现有重投样例的完成状态：如果已接受旧票因陈旧场景被再次送入finish(false)，native会拒绝与既有成功终态冲突的回执，当前队列可能持续重试。现有日志没有记录这条路径，不能直接写成设备已发生故障。按原ticket查看终态、完成返回值、pending completion及后续正常输入；若可达就保留原终态并修精确重复处理，不能重执行业务、改写旧终态或清队列刷绿。

声明的测试HAP 924d35b4…所指构建输出目前已是90da32f1…，证据目录只有clean备份、未见该次接缝源码快照。优先从已有原件恢复准确测试差异和库身份；确实找不到时，只补一次同版受控运行并冻结必要源码/差异、配置、库身份与日志。不要为了补材料重跑全部真实51历史。

四、完成正常消费与独立构建

本轮host启用range delta后，部分原本28的字段改走51；“非51直接返回None”不能证明这些字段仍由旧28证据覆盖。在最终同版消费者上集中跑一次受影响链：正常输入→选择替换/退格→应用/取消→A/B转焦续输→targeted后续编→保存会话/界面→正常关闭重开，核owner完整值、草稿/applied和版本。

对真实选择替换的choice_source_invalid先保全准确原件，当前closure指向的/tmp描述不够定位。确认当前有效选择及来源；若正常操作仍被拒，按首次失败字段修最小接线；若工具没有产生合法选择来源，明确证据边界，不放松生产准入，也不把失败操作写成拒绝验收通过。不扩真实拼音或新的输入法实现。

实现与受影响验证稳定后，导出一个完整SDK，在仓库外含空格路径用公开创建器和明确配方构建一个消费者；不得借Consumer F旧产物或手工补源码/库。可以用已披露的O1，但选项/配置必须可复现，不能冒充O2公开构建成功。只做这次有意义的独立构建，O2 llc边界继续保留，不展开编译器专项。

最终delivery HAP由该消费构建产出，安装同一文件并验证受影响正常链；构建输入、库、HAP与SDK对应，SDK消费前后清单不变。受控接缝和生产包的差异明确，测试入口不进入分发。按cjgui-app-dev对受影响画面做只读视觉审查，不用截图替代owner读回。

五、集中收口

更新REPORT、交付说明、提示词当前入口与ACTIVE H（单段≤600字），清楚区分真实输入、受控注入、注册表证据、SDK包含与独立消费。真实修改源码全部纳入claim；共享ACTIVE的其他线变更按段保留，不回滚他线来满足整文件快照。

完成后attempt→submit并读回pending_review，交独立复核，不自审completed。若仍有阻塞，报告精确剩余门和当前可用交付，不把整个51进展重置为失败。

遵守AGENTS.md共同实现、验证投入与artifact-space-budget：默认新增保留≤10GiB、峰后宿主至少20GiB，构建前核模拟器/data空间；复用工作目录，只回收本线确认无用产物，给空间账。保护用户草稿、并行写集和归属不明进程/转发。不stage/commit/push、不发布、不启子代理或外部咨询。真实拼音IME、读屏、真机签名/性能、迟到票据、隐藏ABA及未跑平台维持原边界，不称鸿蒙移植完成。
```

## 已完成归档：an 双区域包

2026-11-14 当前结论：本包三个问题 `1f7d561f`、`19fc2e22`、`8d097404` 已由独立指导按原验收范围批准为 completed。责任源、an SDK、包外 F 构建输入、最终 HAP、项目往返和受影响窗口原图均已复核；见 [REPORT §31.11](../../work/harmonyos-port-20261109/REPORT.md#prototype-crossplatform-an-accepted-20261114)。下方是已执行提示词，保留历史，不按旧 pending/rework 重复开工。

当前批准范围为共享 owner 双区域正常消费、区域只读、行动行可达和 an 候选分发，不是全平台移植或整体布局优化完成。Mac 当前重建产物为 `3a0041e6…`；提交里沿用的 `2b46050d…` 是旧身份，不能标新图已在旧包通过。原运行未同步冻结 exe 哈希的边界保留，详见独立复核。OHOS `uitest inputText` 属系统注入输入，不等于真人拼音 IME；旧 `ohos-f-after-reopen.txt` 没有 OHOSHumanA1，最终标记恢复以 delivery-install-readback 和 Mac 回导为准。Mac 外观收据不覆盖完整 scroll-layout，不能将 pass/0 findings 扩称留白优化已完成。

后续若继续布局工作，复用本次 stretch/有界滚动/键盘让位与已通过链，区分声明需要的留白、固定可见带和真正未分配的空间；先取同内容的必要尺寸对照，不以填满空白作为正确性标准。E 线动效/留空问题仍按其原任务和反馈处理，本次 H 线通过不替它结案。target fields/instances、真实拼音/读屏、真机签名性能等保持未验；Settings 两次 llc SIGSEGV 的原因未解决。本段不启动新的实现任务。

## 已执行提示词

2026-11-13。跨平台项目/资源与会话恢复已有证据；本包保留其绿线，补活动字段路由、表单可达性、人输入和 SDK 分发。见[REPORT §31.9](../../work/harmonyos-port-20261109/REPORT.md#prototype-crossplatform-ro-guidance-20261113)与[独立复核](../../work/harmonyos-port-20261109/evidence/guidance-shared-readonly-review-20261113/review.json)。指导未启动实现或新线程。

```text
继续鸿蒙 H 线，完成“同源双区域正常消费、只读拒绝与 SDK 交付收口”。按整包持续推进，不逐文件请示。

必须实际加载 cjgui-app-dev 当前版；仓颉修改同时使用 cangjie-coding，视觉检查按 v9 prepare→实际看图→finish。
仓库：/Users/jiangxuanyang/Desktop/cangjie
技能：/Users/jiangxuanyang/Desktop/cangjie/runtime/cjgui/skills/cjgui-app-dev/SKILL.md
先读 AGENTS.md、ACTIVE_DIRECTION.md 的 H 段，以及：
/Users/jiangxuanyang/Desktop/cangjie/work/harmonyos-port-20261109/REPORT.md §31.9
/Users/jiangxuanyang/Desktop/cangjie/work/harmonyos-port-20261109/evidence/guidance-shared-readonly-review-20261113/review.json
旧滑块活动目标已过时，不再返回重审。先识别消费者实际依赖和本轮写集，保护 E/W 并行改动。

一、保留已通过部分，认领三个具体问题

保留 f33ecaf0 HAP 的跨平台项目导入/导出、资源与 UI 文档保持、Mac 人输入、OHOS MARK_REVIEWED 真写入及会话恢复，以及 formFeedback 使用 frozen.snapshot.contextVersion 的修复。
数据基线 data/notes.json 未变化；本次编辑值保存在 session.json。分别核基线文件、恢复后的 draft/applied 值，不用原数据文件哈希代替编辑保存证明。
中央项目 cjgui-harmonyos-port：
- 1f7d561f46c54ced87da61c31db57774：已独立退回 rework，repair_failed=false，补执行原件与只读验收，不推翻源码修复。
- 19fc2e22b8df4fd78a69b1a2aef249e3：活动区域字段路由，已追加明确源码调用链。
- 8d097404e1c546b29c3bcf12f2844be2：本次双表单布局与行动行可达性。
按真实文件认领，交付只 submit 到 pending_review，不自审。此前 am 已批准的问题不重开。

二、修通活动区域的公开字段接线

已核实：ohos_consumer_seam.cj 的 initialize 先注册 bridge；实际宿主 ohos_app.cj 随后 enableGeneratedUiProvider(cjguiOhosConsumerGeneratedRegion())，又把 provider 替换成固定 A。transport setter 在启动前直接覆盖，所以重复提前注册 bridge 无效。
从实际编译输入追到公共模板责任源，把 region 的窗口/渲染生命周期接入与公开 provider 选取分清，保留动态 bridge。复用 prototype_session、prototype_workspace_bridge、prototype_workspace_targets 和共同 transport，不在鸿蒙另造区域/权限状态机。
沿真实公开入口验证 A→B→A：当前区域、字段所属、available/blocked_reason、表单版本与画面一致；B 为 readonly_region，A 可继续写。用合法 capability 发起 B 区域绑定写入，核明确拒绝且 owner 正文/版本/受理数不变；独立授权的全局命令仍可合法写。
冻结 transport 缺 target fields/instances 是已知事实。先用同版已有入口完成本包；若定向验收确需补协议，从共同实现窄回接并带同版客户端，明确核心增量，不整树同步主树 WIP。未补的命令仍标未支持。
公共模板不得要求标准 Settings/负载消费者实现原型私有符号。

三、让两区表单真正可用，并完成鸿蒙人输入

独立原图已确认：Mac A 卡只露部分字段、行动行被裁；OHOS B 行动行被卡片边界裁切，键盘出现时 A 被压到只余首部。动态滚动能否到达仍缺原件；空白比例本身不是根因。
沿共同控制器核 right/bottom 表单、父容器约束、交叉轴拉伸、滚动自然高度和键盘可用高度。先保留能区分原因的最小反例，再修责任处。复用已有键盘遮挡/焦点/草稿机制，不能仅调大固定220/240高度、缩字号或硬编码设备坐标救绿。
桌面/手机允许不同排布，手机键盘出现可让非活动区让位；当前编辑字段和行动行须可经正常操作完整到达，区域切换不丢草稿。
在正常宿主完成：A 真实键盘输入独特标记→应用，B 投影同步；另一次输入→取消，草稿回退且 applied 不变。B 触摸/动作反例须以当前几何或语义目标确认命中，不能以点偏后的 owner 不变判拒绝。B 可聚焦或打开键盘本身也不等于写入越权。
本轮输入工具没写入正文尚未证明系统 IME 缺陷；用同机 A 正对照区分驱动、焦点、布局与接线。公开全局命令不能替代 A 的人输入验收。

四、补有限证据，然后一次完成分发

具名测试 prototypeReadonlyRegionFeedbackVersionsStayConsistent 的“1 passed/40 skipped”目前只有文字，没有执行原件。先找已有完整日志；找到则复用，否则只按受控入口跑该受影响测试并保留命令、输入身份、退出码，不重跑无关矩阵。
mac-form-readonly-green.txt 中 typed 模型已返回，但取 action.reason 后 AttributeError。修验证客户端以实际同版公开属性读取 blocked_reason，保留正常结束的请求/回复及只读正反对照；不改生产契约迁就测试脚本。
当前 am 示例未含本次 session/controller/seam 等维护增量，消费者 E 手工增量成功不能代表 SDK 已交付。修复汇合后，从已识别 am 冻结核心加精确维护增量导出一个干净新候选；必要核心回接单列，排除并行 WIP、target 和缓存，不手改导出包制造一致。
通过该候选公开建项器与 tools/build-and-run.sh，在仓库外含空格路径构建原型消费者；无需消费者私补源码。复用稳定工作目录，同 target 串行，不 rm-rf 活跃目录再撞旧 hvigor daemon。若公共模板/transport 改动，补一个默认 Settings 消费者的受影响构建启动检查，复用缓存，不扩完整功能矩阵。
最终 HAP 从 delivery 安装，完成必要短链：同一项目导入→A 人输入应用/取消→B 只读与 A 正对照→保存、正常退出重开→公开导出→Mac 正常导入重开。确认鸿蒙独特编辑值、稳定 key、两区 UI/只读声明、资源内容都保留。旧无关端点/滑块矩阵直接继承。
核责任源→SDK→消费者→HAP 身份；消费前后 SDK 清单与实际文件集均核对，输出留消费者侧。对最终候选真实看图，记录行动行、键盘和只读反馈的通过/发现/未知，不沿用旧图冒充新包。

五、集中交付与边界

更新原 REPORT、交付说明与 ACTIVE H 一段≤600字，列新候选身份、实际能力、剩余门和反馈 submission。遵守 AGENTS 的 shared-implementation、artifact-space-budget、verification-value：复用目录，新增保留默认≤10GiB，峰后宿主≥20GiB，收尾给空间账，只清理本线可退役产物和自有实例。
不 stage/commit/push、不发布，不启动子代理或外部咨询，不停归属不明的7856实例/其他线程转发。
不新增账户/角色，不把区域只读称为外部只读身份。真实拼音 IME、系统朗读、真机签名/性能、设备迟到票据、隐藏宽度 ABA 及未跑平台保持原边界，不称鸿蒙移植完成。
```

## 已完成归档：AX 状态原地更新与交付接续

2026-11-13。本工作包已独立批准，AX与交付反馈均completed。下方为已执行提示词，保留作历史，不再按其旧rework状态重复开工。当前结论及未验范围见[REPORT §30.6](../../work/harmonyos-port-20261109/REPORT.md#guidance-ax-in-place-accepted-20261113)；后续工作另由用户接续，指导未启动执行线程。

```text
继续鸿蒙 H 线。必须实际加载 cjgui-app-dev v9 与 references/visual-review.md；涉及仓颉代码时使用 cangjie-coding。
技能入口：/Users/jiangxuanyang/Desktop/cangjie/runtime/cjgui/skills/cjgui-app-dev/SKILL.md
仓库：/Users/jiangxuanyang/Desktop/cangjie

只先读 AGENTS.md、ACTIVE_DIRECTION.md 的 H 段、REPORT §30.6 的最新独立复核，以及：
/Users/jiangxuanyang/Desktop/cangjie/work/harmonyos-port-20261109/evidence/guidance-review-r93-final-20261113/review.json
按需查 DESIGN_INTENT_INDEX 的共同源码入口。已有应用先 identify 实际 cjpm 成员，公开 API 查其实际同版 SDK。

一、接续基线与反馈

第93轮正式 submission 0e0c2a7c224b4f1f91cd02b58393479f 已独立复核，review 1d11f454a15a401eafd6962defb7b47c，61c7dd715f824869ac65c32edded7d5c 为 rework；repair_failed=false，消费者修复没有被推翻。
已认可：共同 owner 快照驱动树选择、公开 SET_TREE_NODE 授权与旧版本拒绝、级别保留 fromTheme 基础、ad 干净装配及负载正常消费。保持这些实现，不再回到旧 isSelected 绕行或仅点击分支同步。
当前基线：
/Users/jiangxuanyang/Desktop/cangjie/work/harmonyos-port-20261109/sdk/cjgui-ohos-sdk-20261112ad-final/cjgui-ohos-sdk-20261112ad
MANIFEST 5ade460e… / 2230项；核心 81a1a58a… / 641项；delivery 负载 8fcae200…。
复用 /tmp/CJGUI Load Fixture Delivery，重核当前状态，不沿用旧 PID。

固定几何 AX 标记滞后已有 issue d0739e7de5a346b8b0cf862c67cb90e7；先查询并按实际写集认领，不新建同义 issue。平台修复归该 issue，原 61c7dd… 保留最终消费复核关系；有重叠写集按现行反馈流程协调，不覆盖其他线程。两项配色发现沿现有视觉收据/问题记录关联。
不使用旧 attempt/submission 充当新提交，不自审 completed。

二、补可复用的鸿蒙 AX 状态更新

推进的是 accepted 语义在鸿蒙平台的持续更新能力，应用不新增第二套选择权威。共同 owner、树/列表选择和 accepted 语义继续复用；只补窄平台桥及必要的分发接线。

责任入口：
/Users/jiangxuanyang/Desktop/cangjie/runtime/cjgui/platforms/ohos/arkts/cjgui-accessibility.ets
当前 source/aa/ad/消费者均为 d0b25c0c…：
- refreshAxNodes 的 signature 只含 id/name/value/geometry，没有 selected、checked、enabled 等；相等就提前返回。
- ForEach 复用 key 只含 id/geometry。补 signature 后是否仍有旧属性或闭包，须用可区分验证判断，不能只改一处就宣称闭合。
- 当前刷新周期600ms。接受状态来自既有 axSnapshot，不从颜色、业务副本或临时探针反推。

保留现成 RED：round93-final-20261112 的 dark-tree-B-ax.json、dark-tree-B-after-viewport-move-ax.json 及对应 owner/structure。owner 同为 B/v3，轻移视口才出现“已选择”。不需要再重造同样 RED。

定位 accepted 快照→刷新判定→ArkUI 属性更新的最小修复。核所有实际消费的状态/属性及动作坐标，区分逻辑节点身份与可变属性；同身份纯状态更新不靠滚动、重新聚焦、刷新页面或每次销毁全部 AX 节点实现。不要通过缩短轮询刷绿，也不扩成新的无障碍系统。
先用生产责任函数的针对性检查区分“仅状态变化”和“不变快照”，再做正常消费者验证；必要的局部平台接线自主完成。若涉及尚未明确的跨层权威/生命周期重构，保留反例集中升级，其余独立工作继续。

三、修两处已实看的消费者配色

最新六图和两份 v9 收据均确认：
- 深色级别标题偏暗，记录约2.95:1；
- 浅色级别选中白字对蓝底约4.20:1；深色选中约5.33:1。

沿现有主题角色与 fromTheme 基础局部修正标题/选中样式，不重写共同核心默认主题，不丢正常、焦点、禁用等状态。浅色选中正文以大于4.5:1作为本包质量目标，深色标题提高可读性并注明字号/角色与判断依据。实际查看浅深完整窗口，不用颜色常量或旧截图替代。上述比值不是全平台规范认证。

四、按真实平台差异装配一次新候选

ad 的核心和维护成果已核实，继续作为基线；不可整树引入主线并行 WIP。
注意 --core-from 当前连 arkts 一起冻结，只用旧 ad/aa 重导会丢失本次桥修复。在现有导出入口用显式、可复现、限定路径的方式纳入这次平台补丁；缺少该输入能力时允许最小补齐。保留基线身份与补丁来源/路径/哈希，在生成最终清单前完成装配，不手改最终 SDK 后补清单。
本次允许 arkts 的已核修复及必要维护文件不同；main_core 等未改部分继续与 ad 相同。不要再要求整个闭包等于 aa，也不要修改旧 ad/aa 来伪造一致。
用新候选名，沿用非空目标保护。核实际变更路径和最终清单，证明 SDK、消费者桥和交付 HAP 包含同一修复。
改动汇合后由该 SDK 统一构建负载并更新 delivery。设置/书籍如本次未重建，明确仍用旧桥及旧证据，不写成本次已升级；本包不要求三应用全重建。

五、只做受影响验收，再集中提交

在最终 delivery 的同一实例，滚到树区后固定视口：
1. 人点 A；公开写 B；旧版本写 A 被拒。每步核 owner、既有 accepted 语义、平台 AX 标记和可见选择；B 选中时 A 的选中标记消退，拒绝后全部保持 B。
2. 观察期按既有600ms刷新机制设置有界窗口并记录实际更新时刻；不通过移动视口、重聚焦、重发操作或无限等待救绿。保留首次结果。
3. 同一桥的 checked/enabled 等变化按改动影响做针对性检查；实际多选/级别与一次原有动作链作回归，确认没有重复提交或失效节点动作。不新增长期测试入口，不把 AX 投影通过写成系统读屏朗读通过。
4. 浅深看受影响树/多选/级别与标题，完成 v9 prepare→实际看图→finish，绑定最终 HAP、真实状态和新截图。已有冷启动路径可复用，运行中外观热切换仍另列未验。

只补相关构建、必要测试、正常消费与差异检查。旧滑块端点/捕获/性能/保存、已验导出守卫与冻结基线不重开整套矩阵。树内独立触摸滚动保留未验，不在本包扩修嵌套滚动。
源修复、SDK包含、消费者验证分别记录；按当前代次真实 attempt/submit，show 确认 pending_review，开发者不自审。
更新现有 REPORT §30.6、交付说明及 ACTIVE H 一段≤600字，保留原件与本轮实际新ID，不另建逐轮台账。缺项如实说明；不把轻移视口后的 AX 读回标为原地同步通过。

遵守 AGENTS.md 的共同实现、artifact-space-budget、verification-value：同 target 串行，复用工作目录；新增保留默认≤10GiB，峰后宿主≥20GiB；仅清理本线明确可退役输出，给空间账。未授权不 stage/commit/push、不发布，不启动子代理或咨询。
IME真实拼音、系统读屏、真机、迟到票据、隐藏ABA、热切换、未跑平台按原边界保留。整包自主推进，完成受影响交付后集中报告，不称“鸿蒙移植完成”。
```

**2026-11-15 当前结果：** au6 输入终态修复已提交独立复核（955 submission `29eb2d00…`，pending_review）。最终 HAP `312656f3…`（O1 功能构建），SDK `cjgui-ohos-sdk-au6-final` outer2318/inner641；O2 cjpm/llc 138 与外部平台边界保留。详见 [REPORT §31.25](../../work/harmonyos-port-20261109/REPORT.md#h-au6-owner-completion-20261115) 和 [交付说明](../../work/harmonyos-port-20261109/delivery/AU6-OWNER-COMPLETION-UNVERIFIED.md)。

**2026-11-15 au7 接续（真实 51 typed 仍 RED）：** 51 成功已从实际会话取 contentVersion、postimage origin 与完整 basis 并转给精确完成入口；注册表 RED/GREEN 与 18/18 源守卫通过。最终净源 O1 HAP `6328179c…`（40,732,941B）已从 delivery 安装：启动正常，8 次真实输入形成 ticket 5–12、units 80→88、无 input_budget，强停重开恢复昨日会话；保存/A-B/targeted/导出未重跑，保存点击未产生新文件写入，继承 au6。测试 HAP 再核：真实键盘路径无 `ime range delta`，`accepted=1` 但 QUERY version/origin=-1，属 28 untyped；synthetic 51 到 dequeue 但帧 binding 1≠node 2、value_match=0，无 typed 回执；presentation 采纳升 epoch 未同步新帧，旧帧 `owned_frame_source_mismatch` 重绘拒绝，是接线缺陷，不记为 51 通过。955/b552 失败计数 2，attempt 仍 inconclusive、submit 被拒、release 回 unclaimed。源已恢复 O2；O2 llc139 与旧 138 分开保留。详见 [REPORT §31.27](../../work/harmonyos-port-20261109/REPORT.md#h-au7-typed-owner-result-20261115) 与 [交付说明](../../work/harmonyos-port-20261109/delivery/AU7-TYPED-OWNER-RESULT-UNVERIFIED.md)。

**2026-11-16 au8 结果（真实 51 typed GREEN；边缘用例设备闭合；待独立复核）：** 首个断点 claim `TEXT_SERVICE_UNSUPPORTED` 被映射为 installed-range owned，51 被吞；改为 `(false,None)` 后真实 IME 51 走通 owned：`owner_v=93/post_origin=0`，typed `version=93 origin=0 accepted/dependency/body=1`，`accepted commit v=7`。第二个断点 owner 接受后候选 81 units 对镜像 80，刷新并重声明 owned source 后无 reject2。受控同版 range-edit（测试包 `924d35b4…`，不入交付）闭合替换 `0:1→owner_v93`、删空 `0:80→owner_v94`（标题为空）、重投同票 `94→94` 无新回执、未消费 ticket3 `input_result rc=0` 且 `94→94`、无新提交；真实 IME 在选择 [8,80) 上输入 `R` 被 Will 门 `choice_source_invalid` 拒绝、`body_v=92` 未写 owner，作为真实输入待查项保留。delivery `a71e8931…`（40,732,941B）未改，重装后工作区正常；测试接缝与 clean 源已还原；SDK 仍为 au8-export，未再导出。au6 的 28/保存/导入未重跑（非 51 路由直接返回 None，继承 au6）；真实拼音 IME、读屏、签名/性能、迟到票据、隐藏 ABA 保持原边界。955/b552 共享 failure_count=2，提交待独立复核，见 [REPORT §31.30](../../work/harmonyos-port-20261109/REPORT.md#h-au8-closure-20261116)。

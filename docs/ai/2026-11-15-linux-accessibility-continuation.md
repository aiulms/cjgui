# Linux 下一整包：系统无障碍与同 owner 操作

2026-11-15。指导 `01a1d9f3-99ae-73a1-9404-1f8acb0415ab`，执行 `01a1d9fb-bd4c-7872-8a2a-2c6cd6189521`。目录/r19 包已独立批准，review `f64be97f4fd241338ebd300664554423`（[复核](../../runtime/cjgui/platforms/linux/evidence/directory-project-20261115/independent-review/REVIEW.md)）；收到指导下发后实施。沿[用户连续授权](2026-11-14-linux-x11-transfer-continuation.md#continuous-delivery)，阶段完成后指导复核再派工，不逐阶段等待用户确认；可按需使用 6.1 Sol、6.1 Terra、Luna 协作。

## 目标与取舍

让普通 Linux 混合表单能被系统无障碍客户端从应用入口发现，读出控件名称、角色、状态和当前文本，聚焦/编辑并执行 Apply、Cancel 等正常动作；系统工具、公开客户端和人的键盘操作最终进入同一 owner，并可相互接续。覆盖手写和生成区域、不同 owner 与双窗退役，形成可供其他普通应用复用的窄系统桥，不给样例另写一套语义或业务服务。

本包基线是最终 SDK `4b1f4c077970b763920011b45fac0d9ab8b7e572193f7a2abb0343910008327a`，已含 r19、目录服务及前序输入/图片/集合能力。Mac 已有 AX 查询、焦点/动作与普通输入的限域证据，但完整 VoiceOver 仍未收口；Linux 本包按系统 AT-SPI 客户端的真实发现和操作验收，不把两端完整读屏或硬件能力改名为完成。Mac r20 公开导航目前 rework；不吸入它的未批准客户端，也不为等它停掉本包。

这是平台系统可访问性接缝，不重做共同字段、生成目录或全新控件库。更多绘制组合、分发整合及硬件验收后续继续；不以无障碍工具的所有功能目录扩张本包。

## 已核入口与复用

开工读 AGENTS、ACTIVE、本页及直接源码，应用消费先按 `cjgui-app-dev` 识别实际 SDK。查询反馈、实修前原子认领；按[共同源码入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)核既有实现和并行写集。

- Linux `cjgui_linux_session.c` 的 accepted 场景已有 node、geometry、label/value、semanticId/semanticLabel、bindingKey 与稳定窗口 token，另有真实 focus、文本代理和共同事件泵。指导定向检索当前 Linux native 未发现 AT-SPI 系统桥；开工用标准客户端对普通窗口形成实际“未发现/不可操作”的 RED，不能仅凭 grep 0 项宣布现场结果。
- Mac `native/cjgui_internal_renderer.m` 的 `CJGuiInternalComposableAccessibilityAction`、`reconcileAccessibilityActions`、`accessibilityPerformPressForNode` 是既有 accepted 语义投影和动作接线参考；先核当前源码及对应证据，不机械复活 [F5 历史问题](../plans/2026-09-26-framework-capability-roadmap.md#f-accessibility-consumption-review)。Cangjie 的字段、可用性、提交/拒绝、焦点与文本会话仍归共同实现；Mac wrapper 不是新的公共数据权威。
- 目录包已带 libdbus-1 依赖及窗口 wake/poll 经验。可复用系统 D-Bus 能力，目录临时请求和无障碍长期通道分别管理生命周期；不要复制目录同步等待成一个长期阻塞 owner 的服务循环。
- 协议按 GNOME 官方 [架构](https://gnome.pages.gitlab.gnome.org/at-spi2-core/devel-docs/architecture.html)、[DBus 接口目录](https://gnome.pages.gitlab.gnome.org/at-spi2-core/devel-docs/xml-interfaces.html)、[Accessible](https://gnome.pages.gitlab.gnome.org/at-spi2-core/devel-docs/doc-org.a11y.atspi.Accessible.html)、[Action](https://gnome.pages.gitlab.gnome.org/at-spi2-core/devel-docs/doc-org.a11y.atspi.Action.html)、[Text](https://gnome.pages.gitlab.gnome.org/at-spi2-core/devel-docs/doc-org.a11y.atspi.Text.html)、[EditableText](https://gnome.pages.gitlab.gnome.org/at-spi2-core/devel-docs/doc-org.a11y.atspi.EditableText.html) 及来宾实际版本核对。优先窄桥直接接系统协议；不引入 GTK/Qt/SDL/Flutter 作为 CJGUI 后端或框架依赖。
- 本地只读参考：[Flutter Linux 节点](</Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/flutter/engine/src/flutter/shell/platform/linux/fl_accessible_node.cc>)、[文本字段](</Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/flutter/engine/src/flutter/shell/platform/linux/fl_accessible_text_field.cc>)、[对应测试](</Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/flutter/engine/src/flutter/shell/platform/linux/fl_accessible_text_field_test.cc>)。指导已核角色/状态派生、动作传回语义入口和 Unicode 子串/选区的分工；其 GTK buffer、ATK、Pango 和 Flutter engine 不能搬入 CJGUI。先沿自己的 accepted 文本与测量接入，不能建立第二正文副本作为权威。

## 同一个完整实施范围

**发现与只读事实。** 通过系统无障碍总线正常注册应用、窗口和控件，从现有 accepted 声明派生名称、角色、父子关系、enabled/checked/selected/focused 等实际状态。支持普通按钮、开关/复选、文本输入及其必要容器；只宣布实际可用接口。几何与当前绘制/裁切、滚动和窗口坐标一致；屏外不等于身份已销毁。已物化节点的屏外聚焦/reveal 复用已有机制，虚拟集合不为无障碍全量物化，也不把可见十几项冒称完整逻辑集合。

**焦点、文字和动作。** 正式 Component/Action/Text/EditableText 等实际需要的系统接口，接回现有焦点、范围编辑和激活入口。系统动作按协议准确表示受理/失败，业务最终结果仍由 owner、公开状态和画面确认；native 不能直接改应用草稿或 applied。只读/禁用/过期目标不得修改状态。Unicode 字符偏移、UTF-8 字节和内部 UTF-16 坐标必须转换清楚，用中文、非 BMP 字符与组合字符判据，不靠 ASCII 单例。查询必须有界，不能因读一个范围而触发全文布局或写状态。

**身份、更新与生命周期。** 引用绑定窗口 token、节点身份和必要绑定代；普通重排/resize 保持有效身份，真实删除、换绑、关闭及 XID 复用不能让旧引用操作新 owner。查询读已接受事实，候选拒绝时不提前发布；按真实 accepted 差异更新属性/状态/焦点/结构事件，空闲无事件风暴。调用接既有 owner 线程和 wake；如选用其他接收线程，只能传有界意图/快照，不能持裸窗口指针直接写 owner，也不能让 owner 同步等待自己才能完成的回调。

**必要旧接缝。** 本包改到泵和系统服务后，保持目录选择的取消/失败/关闭以及 r19 正常操作。在应用级目录模态期间，无法执行的无障碍动作按实际可用性明确拒绝或有界结算，不进入挂起 owner；取消后能继续。无障碍服务缺失、晚到或退出/恢复不得拖死正常键鼠与公开操作。恢复注册后，旧对象引用和旧在途动作不能落到新实例；窗口关闭有准确退役和资源回收。

## 一次正常消费与有区分力的反例

1. 从最终 SDK 的普通包外含空格目录默认创建/构建打印预设。标准 libatspi 客户端仅凭系统应用发现列出窗口及控件，不预置内部 nodeId、私有 socket 或 CJGUI descriptor 来替代系统发现。先做一个已知系统应用正控，区分验收工具/服务未就绪和 CJGUI 桥缺失。
2. 在手写及生成区域分别发现字段和动作，读当前值、设置真实焦点/非空 Unicode 选区、编辑草稿、Apply/Cancel；公开客户端读回同 owner，人的 XTest 输入接续，无关 owner 保持。切换只读/禁用后状态和实际拒绝一致，恢复合法操作可继续；不能只积累拒绝用例。
3. 同进程两窗、重排/滚动、生成节点删除或换绑、关 A 后 B 继续；持有旧系统引用再请求，准确拒绝且没有新 owner 副作用。普通系统通知的类别和时序可读回，纯查询与静置不推进业务版本或反复提交画面。
4. 私有无障碍总线/registry 的退出、晚到和恢复，以及目录模态期间至少一条正常取消/返回链。记录 CPU/RSS、FD/对象/队列和一条代表性调用到业务读回的端到端耗时，足以发现轮询、阻塞或持续增长，不用虚拟 GPU 推导硬件目标。
5. 最终同一候选 default build/run、准确源码闭包、真实 ELF/native 和声明/依赖检查；原型或现有第二普通消费者补必要发现/动作短链，证明没有打印预设特例。只验证受影响输入/生命周期和当前能力，不重跑全部 JPEG、IME、动效或旧 GiB 门。

正式 AT-SPI 客户端与真实读屏分开记证。若隔离环境已有可用 Orca，可补一条导航/读出/激活的短链；不能用普通按键或日志冒称读屏成功，也不为启动工具反复耗时把本包变成全读屏专项。复杂富文本、完整虚拟集合无障碍接口、所有控件/平台和完整读屏覆盖保留后续边界。

## 交付与收尾

在本页追加一次整包交付：解决的实际使用问题、共同资产复用与必要平台差异、source_fix / sdk_inclusion / consumer_verification、系统服务与客户端版本、精确支持的接口/动作、失败与恢复语义、反馈 ID 和未验项。源码存在、系统客户端操作和实际读屏分别说明。开发者提交 pending_review，回报本指导线程；指导复核通过后直接下发后续整包。

按 AGENTS 做影响分析、针对性测试、正常 `cjpm build --skip-script`、`git diff --check`、公共声明/受保护路径/禁止依赖扫描；共同写集重叠先协调，不覆盖 E/H/W。重大归属/并发方案不明时携原始反例和建议集中升级，独立工作继续，不自动调用外部顾问。

遵守[产物容量](../../AGENTS.md#artifact-space-budget)与[验证投入](../../AGENTS.md#verification-value)：每线新增保留默认 ≤10 GiB，宿主峰后 ≥20 GiB；高写盘前重查来宾和宿主。同 cjpm target 串行、默认 jobs=2，复用构建目录。私有 bus/registry、窗口、端点、原始日志和临时目录须在实际驱动中按准确归属收尾，保护用户服务与设置。ACTIVE 只更新 L 一段 ≤600 字，不增建逐轮台账；未经要求不 stage/commit/push。

## 集中交付

2026-11-16。打印预设与原型均可由系统 libatspi 从桌面发现并操作。Linux 平台桥读取已接受场景，复用普通 owner 的焦点、文字代理和激活队列。可写性随当前锁定和模态状态改变，引用能跨越普通重排。换绑、关闭和总线恢复隔离旧引用。另在打印预设 owner 修复干净 Cancel 的拒绝，保留版本仍需结算时的正常 Cancel。[交付与失败原件](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/README.md)

- **source_fix**。Linux native 增加内部 AT-SPI 与 Unicode 坐标适配，接入现有场景提交与窗口事件泵。普通打印预设模板补 Cancel 守卫。无公共声明新增。使用系统 AT-SPI 2.60.6 与既有 D-Bus 1.16.2。
- **sdk_inclusion**。SDK SHA-256 为 `e0407b3f6a164536591a057be7af41a974ac3de41e676931aa256328ce0b0982`，301 路输入，相对 r19 基线变化 10 路。共享客户端沿用批准版。含空格目录中默认建项、串行构建了两款普通应用。[SDK](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/package/linux-dev-atspi.tar.gz) · [构建与闭包身份](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/build/build-identity.json)
- **consumer_verification**。打印预设 54 个实操步骤覆盖手写和生成字段、Unicode 非空选区、XTest 接续、公开同 owner、Apply/Cancel 与过期请求。原型验证真实 GTK 模态拒绝与取消恢复，以及关 B 后 A 编辑和公开 Apply、重开 B 后旧引用拒绝。最终同版 r19 重放通过。同一窗口在整个隔离无障碍总线退出和冷启动服务晚到时仍接受键盘输入，服务恢复后标准客户端继续操作。纯读与 0.5 s 静置时事件增量 0，present 进入次数 17→17，草稿版本 1→1。[系统消费](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/green/final-system-consumption.tar.gz) · [静置实测](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/green/quiet-present.tar.gz)

两项均已提交待独立复核。系统桥 issue `bb79f300c4ae44e89144d229323ee2e1`，submission `a500bd32ff2e423fa270285e9203f63b`，保留锁定错误退役的一次实际修复失败。干净 Cancel issue `57747a05643e4888a6308f8cbe52672d`，submission `24a6c0f1d23d4733b8c47c14c1d65490`，实修失败数 0。[反馈读回](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/resources/feedback-receipt.json)

验证覆盖私有 X11/Xvfb、Vulkan 软件渲染和标准系统客户端。Orca、Wayland、实体键鼠与真实 WM、硬件 GPU、复杂富文本和完整虚拟集合导航未验。进程资源和延迟是本轮短样本。异平台打印预设未随本轮运行。

宿主实际撤下自有临时目录与缓存 116756 KiB，卷可用剩余 194240188 KiB。当前包、实际二进制、必需原件和失败候选保留约 42240 KiB。来宾清除本轮根及 23 个早期运行的失效端点，卷可用增加 869792 KiB，剩余 36100400 KiB。[宿主清理](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/resources/host-cleanup.txt) · [来宾清理](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/resources/guest-cleanup.txt)

<a id="linux-atspi-independent-review"></a>
## 独立复核与返修接续

2026-11-16。指导已核最终包和两款消费者身份，系统桥提交快照 20 项、Cancel 7 项均一致。使用同一交付原 ELF 的独立系统客户端复现两项未闭合问题：固定 anchor 扩展选区时漏发 TextSelectionChanged；首次系统发现后编辑出现一次 FreeType/HarfBuzz 文字整形 SIGSEGV。第二轮保留前一失败，明确通知反例及监听正控，不以重跑通过消除崩溃。见[独立复核与原件](../../runtime/cjgui/platforms/linux/evidence/accessibility-20261115/independent-review/REVIEW.md)。

系统桥 `bb79f300c4ae44e89144d229323ee2e1` 已退回 rework，review `567feee6f8454b07bfd4a0929a475bca`，反馈累计失败 **2**。干净 Cancel `57747a05643e4888a6308f8cbe52672d` 已独立批准，review `be6ca922b6be448b97e1e69c8ac2e1fb`，failure 0。指导在最终原 ELF 上核干净 Cancel 上下文 0→0，并核正文相同但版本不同的正常 Cancel：draft/applied 2/0→2/2、上下文 2→3。批准仅含本次源码/包和 Linux 消费范围。

**原执行者继续完成本整包返修，无需用户再次确认。** 重新原子认领系统桥，保留已有历史与本次两轮原件；根因若需独立反馈条目，链接本次原件，不能把历史清零。沿用已授权的 6.1 Sol、6.1 Terra、Luna 协作，按实际任务选择档位与独立写集。

- 通知修复留在 accepted 场景到 AT-SPI 投影这一窄接缝。比较系统所见的选区区间及空/非空状态，覆盖固定 anchor 扩展、收缩/取消，保留 Unicode scalar/UTF-16 转换。以原普通消费者复现为 RED，保留 changed-anchor 正控；补普通折叠光标移动与只读静置负控，避免伪选区事件与事件风暴。无需重造共同 selection owner。
- 崩溃先读原始 core/堆栈。栈停在 `lt_shape_run` 调用 `hb_shape`，正在整形 `卡片 A · 6301`，不能仅凭库名归因 FreeType。核现有 `cjgui_linux_text.c` 的 face/size/font buffer 生命周期与测量/绘制调用归属，比较新系统请求和既有公开/键盘输入接线；必要时以窄 instrumentation/sanitizer 区分初次绘制、重入、并发或对象失效。按仓库规则查相关只读参考实现，不引入外部运行时。根因证据出来后做最小责任修复，不能加启动等待、预热、重投或放宽断言刷绿。已确认的普通接线自行推进；出现重大归属风险或连续无收益猜改则集中升级。
- 本次目标仍是可用的系统无障碍桥与正常输入接续。通知与文字崩溃修复可按实际独立性拆写集，但同 cjpm target 构建串行。复用已绿发现/锁定/换绑/目录/服务恢复证据，最终汇合一次受影响正常连续消费、精确源/ELF/native 身份和必要检查，不重跑旧 IME、图片、GiB 或其他平台整包。已批准 Cancel 只核受影响衔接，不另开同义复核。
- 容量与收尾继续遵守 AGENTS：先查宿主/来宾余量，默认每线新增保留 ≤10 GiB、峰后宿主 ≥20 GiB；复用工作目录，日志有界。指导已退役私有复核目录，完整原件含压缩 core 归档于报告；系统原 core 另保留约 16.6 MB。复现脚本 `setup.py` 使用原包/原 ELF，应清楚标识；新候选必须通过正常构建出口。无 Git 暂存/提交/推送。

整包修复、自验并提交 pending_review 后集中回报本指导线程；通过后再接绘制组合。Mac r23 尚待该线复核，Linux 公共客户端仍沿批准 r19，不整树吸入并行修改。此次取舍是先修实际正常输入和系统消费缺陷，避免带着崩溃推进下一能力簇；绘制组合的已定方向保持。

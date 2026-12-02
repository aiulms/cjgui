# Windows 下一阶段：共同核心同步与成熟消费者迁移

2026-11-15。交给原 Windows 执行 AI `dsh:session-b2950cb7-640f-4e09-9c4a-8c80eb83ad62`。用户转交本页即为实施指令，连续完成实现、自验、反馈和集中交付。本页替代此前“图片资源与公开集合消费”提示词；旧页保留为历史，不叠加成另一组任务。不开新执行线、不调用外部顾问、不逐文件请示。

**2026-11-16 最新接续：两条旧反馈已批准，按 §10 接入成熟 v2 工作区。** preview27 的303文件及正常导出已独立复算；03a7e500/66650b90已completed。保留集合、B区域、图片换版与适用旧证据。本包修正常建项缺资源、菜单动作后输入接续，并把已有v2声明式工作区接到Windows宿主。开工读当前AGENTS/ACTIVE、本文§2/§7/§10、[最新独立复核](../../work/windows-shared-core-review-20261116/preview27/REVIEW.md)与直接源码；§8/§9为历史，不重复执行。

## 1. 核心目标

**把 Windows 的正常消费接到 Mac 已批准的共同实现上。图片和集合用于检验同步与迁移结果。**

当前 preview20 仍以 `2258623f` 的共同源码子集为底，再逐项加入 overlay/backport。早期冻结交付继续保留；本阶段要把正常消费所需的共同核心集中对齐到一批明确、已批准的来源，并让 Windows exporter/build 持续消费这批来源。不要继续每遇到一个功能就补一份临时副本。

直接复用布局、组件、文档/业务 owner、版本与冲突、生成界面、集合和图片资源契约，以及成熟应用的业务/界面定义。Windows 只承担自己的窗口、输入、字体/GPU、资源和系统服务适配。应用业务不因平台变化重写，通用框架机制不再造一套。

本阶段交付三个实际结果：

1. **来源明确、可正常导出和构建的 Windows 共同核心组合**，所需依赖成套接入，保留必要 Windows 修复。
2. **一个成熟消费者的 Windows 真机迁移**，优先复用资产库，并按需复用打印预设入口；核心业务、界面结构和公开操作沿共同实现。
3. **同一最终候选的正常消费证据及少量真实平台差异**，用图片、屏外集合和人与公开客户端交接验收；同时收尾两条旧反馈。

不以工作台新增多少控件、SDK 文件数、测试数量或 preview 轮次衡量完成。不启动全仓清理、完整原型产品迁移、全部平台重验或安装签名工程。

## 2. 开工入口与保留基线

读当前 [AGENTS](../../AGENTS.md)、[ACTIVE](../../runtime/cjgui/ACTIVE_DIRECTION.md) 的相关摘要、本页、[共同源码导航](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)及[preview20独立复核](../../work/windows-workspace-collaboration-review-20261115/REVIEW.md)。按问题展开直接源码和已批准来源，不通读历史 plans，不另开执行卡或盘点工程。

加载宿主当前实际最新版 `cjgui-app-dev`，确认真正加载的路径与版本；应用消费按 identify/lookup、owners、diagnostics、visual-review 和 feedback-workflow 执行。仓颉实现按规则读取 `cangjie-coding`。技能版本、SDK 版本、编译输入和运行实例分别核实。已有应用先 identify，新应用用指定 SDK 建项后 identify；包外项目接入宿主实际读取的技能规则。

冻结保留：

- SDK `D:\cjgui\sdk\cjgui-windows-dev-preview-20261115.preview20`，manifest `12d16aff1fad57fcd6c49e119eac74f741601bcee13ad733fff0451c7f72fa9a`。167 文件及正常 exporter 复算已经独立核准，无变化不再构建/导出基线。
- workspace EXE `e69f37a3…`、mixed EXE `996aa2f7…`；共同窗口 `102c20f7…`、native `1247c9d9…`、transport `972ac730…`、Windows client `45b2dc32…`。完整身份在复核原件中；目录名 preview19 不代表实际依赖旧包。
- Windows 真机 x64、winbox/Tailscale、已有全局仓颉 1.1.5、PowerShell 7、MinGW；Mac 1.1.3。继续复用，不重新安装或升级工具链，不退回虚拟机。

先查脏工作区、活动认领和并行写集。源码定位按 AGENTS 优先 CodeGraph/CodeLattice；图未覆盖再读准确源码。保护 E/H/L 和用户改动，不切换分支、不 reset/stash、不 stage/commit/push。

## 3. 第一项主工作：集中同步共同核心

从一个明确的已批准 Mac 交付快照及其 source-lock/清单出发，复用现有依赖解析和导出机制，确定成熟消费者需要的共同框架、shared-operation core、公开客户端及应用模块。正常构建实际需要哪些模块，就一起接通其依赖；不能仍只在旧 Windows 白名单零散加几个文件而宣称完成共同核心同步。

当前可用批准入口：

- [r17 集合能力](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-collection-r17/REVIEW.md)，issue `7fa4c28f…` completed：目录发现、稳定身份、读取预算、分段与投影版本。SDK content `0bd1fd56…`，以实际锁定清单消歧。
- `b5a06833…` completed 和 [r19 选择修复](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r19/REVIEW.md) `752c92f2…` completed：业务动作版本前提、空集、不存在/重复选择、稳定身份反馈。这些 domain/controller 修复不在 r17 SDK 内，须连同已批准应用来源接入。
- [Mac 普通/生成图片成果](../../runtime/cjgui/artifacts/ds51-normal-workspace-delivery-20261024/RESULT.md#ds51-section14-guidance-review)和 [Linux 已批准迁移](2026-11-15-linux-image-collection-consumption.md#linux-image-collection-independent-review)：复用资源声明、成熟消费者、夹具及原始判据，平台解码/GPU实现按各自系统保留。

写本页时 `69f381cf…` 的 r21 公开导航仍 pending_review。开工查询实际技能反馈区；已批准才按准确身份纳入，仍待审就采用前一已批准范围和真实可用公开入口，不等待、不复制他线在途文件。也不能只因某个包整体较新，就把其全部内容视为已经批准。

本阶段允许修改 exporter、共同依赖选择、构建/运输脚本、Windows host/native、模板/薄适配及必要公共入口。具体做法：

- **统一共同来源。** 同一共同文件以选定快照/显式已批准增量为依据，记录版本与哈希；平台构建配置只承担平台差异。不要以整个活动主树为来源，也不要为 Windows 重新设计源管理系统。
- **迁移已有 Windows 修复。** 比较新共同来源与 preview20，逐项辨别修复已包含、仍需接入或已被新机制替代。保留输入/选区 guard、焦点回绑、split 捕获/取消、tab 文字、targeted-only、客户端 Windows 权限/DACL 和 mixed 首屏成果。不能机械叠旧补丁，也不能为编译通过删掉必要契约。
- **修平台依赖的归属。** 共同模块若直接夹带 Mac 系统调用，优先把这个必要差异放回现有平台边界；不要复制整个模块为 Windows 版本。共同逻辑缺陷在共同责任处修，窄系统实现留 Windows。遇到真实重叠写集先协调该处，独立模块继续。
- **形成可持续导出。** 正常 exporter/build 能再次选到这批共同来源及必要平台增量，不能依赖手工改包或某次构建目录。已被新基线包含的活动 backport/overlay 在验证后退出新导出路径，旧冻结交付仍保留。保留项注明实际平台理由或待回接条件。

在原阶段报告用一小段说明“共同来源、必要增量、平台差异、尚未纳入项”，直接引用机器清单；不额外维护手工逐文件台账，不用形式上的零差异牺牲正确性。关键结果是相同共同机制被实际消费。

## 4. 第二项主工作：迁移成熟消费者

直接复用资产库现有 domain、controller、界面/生成定义、集合公开桥、图片声明和测试数据；按实际需求共用打印预设入口。先查现有 Mac/Linux 普通消费者与模板，不新写一份同名 Windows 业务应用。

只补正常建项所需的 Windows 薄宿主、入口、路径与配置适配。数据仍归原 owner，手写/生成/公开客户端消费同一份定义；不要另建 Windows 字段表、集合协议、选择状态机或图片缓存。不能靠往旧 workspace_workbench 加静态列表和图片替代成熟消费者迁移。

保留已有公开 client 的 Windows 安全与连接能力，接入同源集合/图片入口；不为迁移扩大权限。缺系统服务若不影响本包主要正常链，明确能力不可用或复用已有配置入口，留后续；不以成功占位或测试私有后门伪装支持，也不因此把整个产品搬迁拉入本包。

Windows 已有 WIC 的 PNG 解码入口、D3D11 后端及共同图片 owner。先沿普通消费者定位实际缺口：共同资源声明/调度可直接复用；JPEG 等系统解码接缝优先补 WIC；纹理上传、使用后回收、窗口/资源代次留在现有平台资源域。必要系统 API 可用；Qt/SDL/Flutter/Slint 等只读参考不进入依赖。通用资源归属或生命周期方案不明时，再查导航中的本地参考实现与测试。

## 5. 用一组正常链检验同步结果

先按实际构建暴露接缝，缺陷保留有区分力的短 RED 再修；不要先造庞大验证脚手架。汇合相关改动后，在**同一最终候选、同一主要消费者**里完成以下真实操作，复用既有驱动与独立预期：

1. **包外建项与启动。** 仅凭新 SDK 的公开 create/build/run 与配方，在中文/空格应用路径、ASCII WorkRoot 原生构建并启动，不依赖源码仓库私有入口。应用 pin、实际源、native、EXE、回执和运行实例对应。
2. **集合与共同操作。** 执行模型仅凭 descriptor、随包帮助和公开入口发现屏外记录，取得稳定 key/owner，选择→编辑→Apply/Cancel→窗口继续输入→公开读回。夹具只作事后独立判据，不提前用私有 JSON/硬编码 key 替代发现。脚本测试与实际模型操作分别标记，不为此新开代理。
3. **必要集合反例。** 复用 r17/r19 负控：预算不超读且有明确续读；同版本分段与单段一致；投影变化后的旧版本续段拒绝；纯读不改变业务/焦点/草稿；过期业务动作拒绝；空集/不存在 key 与重复选择反馈正确。正常场景不缩负载，单纯 scene 结算不误判业务变化。共同源码不变的既有单测可按身份复用，Windows 重点证明实际接通。
4. **图片与输入接续。** 普通和生成区域显示 PNG/JPEG，fit/fill、版本替换、移除/重新加入正确；保留未 Apply 草稿和原焦点，资源完成后直接续输不丢首笔、不覆盖 owner。两窗使用资源后关一窗，另一窗继续正常。用独立原图/解码预期核画面，JPEG使用合理容差，不以有损压缩前像素严格相等为判据。
5. **实际改动的资源风险。** 新接解码路径有损坏/截断、越界或超预算失败及合法恢复；分配前检查限额，不退出宿主。按风险核在途关闭、替换和旧完成不得写回新代资源/窗口，纹理在实际使用结束后回收。复用现有探针/可控钩子，正常消费与风险测试分别留证，不扩全渲染矩阵。

记录代表性连续链中可用的启动/响应端点和 CPU、Working Set/Private、句柄/线程、图片在途/纹理趋势，判断新增路径是否阻塞或持续增长。端点和单位写清，handler 时间不当呈现延迟，不另开完整性能工程。

回归由依赖/行为影响决定。同步确实改变输入、窗口泵、销毁或公共契约时，补相应的首笔、IME 提交取消、split/关闭或权限短链；源码和路径未变的旧绿色直接复用。不能一概说“老测试都不用跑”，也不能一升级就机械重跑全部文档、多窗、IME、DPI和历史矩阵。无新改动、失败或证据疑点就结束验证。

## 6. 旧反馈并入收尾，不再独立空转

2026-11-16 指导已完成两条 preview20 提交的独立复核：`89c4521f…` 的 `4aebec3d…` 和 `66650b90…` 的 `941ce21a…` 均批准旧版本范围，见[原件和依据](../../work/windows-shared-core-migration-20261115/independent-review/old-feedback-review.md)。无需再重提交、重建或复验 preview20。

preview26 已修复 `03a7e5002d54434a9933432d55e5f871` 和 `66650b908ff64d3e89c73ed6ab0b523e` 的源码遗漏。最新复核两条均退回rework、repair_failed=false：前者功能实质通过，只因提交后REPORT/result变化需窄重提；后者另缺B区域可见结构与窗口输入→公开Apply短链。见§9和最新复核。preview20批准范围、89c/d3d8/fc30等完成状态保持。开工以工具实际状态为准，保护其他执行者写集。

以实际宿主/线程身份原子认领，先完成文档和受影响检查再 attempt/submit，实际责任来源和原件必须包含在窄 scope。保留冻结交付，不能提交后继续改待审写集。统一库分别写 source_fix、sdk_inclusion、consumer_verification；提交 pending_review，不自批；等待复核不妨碍独立工作，不靠空跑维持自动目标。

本阶段发现的实际平台/共性问题及时登记，修复前认领；范围外问题记录归属，保持反馈历史，不无限扩修。普通契约内修复由原执行者完成，修改核心文件本身不是请示理由。系统性根因、安全归属仍不明或反复无收益时，按 AGENTS 带精确反例和推荐方案集中升级，只暂停依赖该问题的工作。

## 7. 交付与约束

完成文档后锁定一个新版本候选，再通过正常 exporter/build 交付；preview20 原件保留，不覆盖同名已交付包。新 SDK 必须包含实际共同来源、必要 Windows 增量、成熟消费者配方/模板、同版公开客户端、技能和真实支持边界。正常导出可复算按现有清单/内存比较完成，不为核身份复制多套包。

按 AGENTS 执行相关针对性测试、`cjpm build --skip-script` 或实际正常 Windows 构建的等价编译回执、限定本线的 diff/link/公共声明与禁止依赖检查。共同文件若有新增语义改动，做其受影响平台的针对性检查；消费未改的已批准共同来源，不要求为本阶段重建 Mac 全产品。可见链完成后按当前技能实际看图、留显示审查收据。

严格遵守[产物容量](../../AGENTS.md#artifact-space-budget)及[验证投入](../../AGENTS.md#verification-value)：

- 应用、SDK、缓存、构建和证据尽量放 `D:\cjgui` 的明确子目录，不散落 D 盘根目录，不在 C 盘堆大产物。必要独立工具目录可另设 D 盘子目录，全局仓颉环境保持。
- 开工和高写盘前核 Mac、Windows C/D 空间及同时峰值；新增保留默认 ≤10GiB，峰值后相关卷可用 ≥20GiB。每消费者复用一个构建根，同 target 构建串行。
- 仅保留本阶段当前候选、最近可用交付和必要原始证据；及时回收本轮无用中间树，不借此清理用户、他线或既有冻结存量。驱动在成功/失败/取消时按准确身份收尾自有进程、端点及临时输出。
- 未授权 stage/commit/push，不引入外部 GUI 依赖，不启动顾问或其他执行线。

集中报告使用 `work/windows-shared-core-migration-20261115/REPORT.md`；若上一提示词已建立同用途阶段页则复用它，不另复制工作根。本页不充当逐轮执行日志。ACTIVE 只替换 W 当前段，≤600字，保留 E/H/L。

最终报告先回答：**哪些共同能力已经直接接入，成熟消费者哪些部分原样复用，Windows 实际新增了哪些适配，正常导出是否能持续复现，以及剩下哪些是真实平台缺口。** 附准确来源、正常消费/受影响回归、反馈状态、未验边界和空间账；不把快照同步量或样例完善程度当框架完成度。

持续完成上述整包后一次集中回报，独立复核由指导处理。不要在每个模块或测试后请求继续，也不要把旧反馈提交完成当作本阶段主目标完成。

## 8. preview24 复核后的接续实施（2026-11-16）

### 8.1 保留同步成果，补齐两个实际接入遗漏

沿用 preview24 选定的批准 r17 共同源及已接入的成熟业务模块，不再重选整个基线，不拉入 E 线待复核的 r21/r22 导航实现。preview24 manifest `daae0443…` 和 preview20 原件冻结；后续实际代码变化在新候选交付。

1. **随包公开客户端接齐。** preview24 仍无条件覆盖为旧 Windows client `45b2dc32…`，缺少 r17 client `c3c360ec…` 的 `collection_index_declaration`、`collection_index_offscreen`、`collection_index_unescape`、`parse_collection_index`、`read_collection_index`。从批准来源复用这些接口及完整依赖，保留 Windows endpoint/DACL 等安全适配；检查它们的公开说明和正常装载入口。解决 exporter 的来源选择，让再次导出仍得到同一组合，不能在消费者里重写一份解析/预算逻辑，也不能手改 SDK 后宣称可持续导出。认领 `03a7e500…`。
2. **targeted-only 修复带入新共同源。** preview20 transport `972ac730…` 的动作声明接受 legacy 或 targeted provider；preview24 的 r17 `b46edd5c…` 两处又只检查 legacy provider。先保留同包动作声明反例，在新的共同来源上带入已有契约修复；不回退整个 transport 到旧基线、不加入假 legacy provider。用已有 workspace 模板的 targeted-only 模式做一次短消费：正常启动→发现 target/动作→提交可见结构→正常编辑与公开 Apply；配一组 unknown/bad token 不改状态。除此不重跑旧多窗、历史、split 全矩阵。认领原 `66650b90…` 的 preview24 回归。

先合并本轮必要来源、客户端与文档改动，再进行一次正常候选导出/构建；有新失败再按具体原因修。共同机制修改按责任回接，当前 E/H/L 活动源不覆盖；只为这两个接入点保留可复算窄增量，不另建同步系统。

### 8.2 用已有两个消费者完成公开集合与人机交接

保留 asset-library 和 prototype-host 分工，使用同一最终 SDK；无需第三个业务应用，也不要求把原型宿主 v2 整体迁移到 Windows。

- 原型宿主通过 descriptor、随包帮助、公开声明发现集合及稳定 key；使用接齐的 `read_collection_index`，验证预算/续读、同版本分段与单段一致、旧投影版本拒绝。禁止预知 resource 2001 或固定 asset key 代替发现；现有原始 transport 读取正反例按实际范围保留，执行模型自主调用与预写脚本分别标明。
- 合并一条真实交接：公开发现屏外记录→选择→窗口真实输入→公开 Apply/Cancel→窗口原焦点继续输入→公开读回；对业务值、版本和未串写的对象用独立输入计算预期。可在最适合的成熟消费者完成其相应部分，但同一对象的一段交接必须连续，不跨应用/运行拼装。
- 已有200条夹具不缩水。保留空集、未知/重复选择、过期动作等受影响短负控；同源已批准算法测试按版本复用。
- `proto24_final_collection.py` 把一基 key 序号与零基 materializedEnd 比较，原“186条屏外”需校正；按已记录 `[0,15)` 应为185条，`asset-0001` 是屏内。改用同版公开 helper 判定，勿把驱动计数错误登记为框架缺陷。
- 资产库 view-state 三次拒绝需如实归因：当前 driver 传的是业务全局版本，源码要求对应 collectionView/viewPreferences 的 revision。查同版公开声明及正确版本读回，不削 CAS；若本阶段正常链使用这些动作，就补正确正控及一个旧版本拒绝。若主链不需要，明确旧调用误用及公开入口现状即可，不扩为独立视图偏好工程。

### 8.3 图片真正可见，完成同会话输入和退出

preview24 两次图片实例均 `visible=false`，bounds 在当时视口下方；`scene_accepted/resource_state=ready` 不证明画面已绘制。保留这组原件，沿现有布局/滚动把实际图片区域带入视口，核 PNG/JPEG 与独立素材一致。完成原 §5 的普通/生成图片、fit/fill、替换/移除再加入、保留未 Apply 草稿及原焦点直接续输。发现真实平台缺陷在现有 WIC/D3D11/资源边界修，不改业务 owner 或另建图片缓存。

原 §5 的资源生命周期检查按实际改变的解码和销毁路径实施。双窗共享资源/关一窗后另一窗继续，直接复用已有 Windows 多窗宿主做最小正常场景；不以它为理由实现完整 prototype v2。损坏输入、限额、旧代完成/关闭等风险优先复用已有驱动与独立判据，无需扩成全平台 GPU 测试工程。

资产库操作会话 `asset24` 为 exit -1，stdout 显示未保存 UI 文档阻止关闭；另一个干净启动会话 exit0 只能证明干净关闭。最终连续链应通过应用真实保存/放弃流程处理脏状态并正常退出，日志、owner/文件读回和窗口对应；不要把 -1 擅自归为崩溃，也不要用新启动代替编辑会话收尾。保留自有进程清理和异常证据。

代表性链顺带记录原 §5 要求的实际可测端点与资源趋势，避免额外长跑。随后完成当前技能的显示审查，实际看图，收据只覆盖本候选可见范围。

### 8.4 导出、支持边界与本阶段收口

- 先完成真实支持文档，再锁定新版本。VERSION/source-manifest 的来源描述必须与 shared 模式实际选择一致；不能继续把已跳过的旧 transport overlay 或旧基线笼统写成当前共同源。用现有 exporter 内存/哈希复算验证，不复制多套包。
- 本轮两个消费者曾共用 app/workroot 并相继覆盖；原资产库发布 EXE 已不在原路径，现存是原型宿主。下一次本就必要的最终构建应保留两者可辨识的最终交付与各自回执；可复用缓存，不为补历史缺失单独重建 preview24，不新增按轮号整树。
- Windows 目录选择 ABI 当前返回不可用，prototype v2 多窗仍为占位；在 SUPPORT 中明确，必要正常消费继续使用已有路径配置。这两项不在本轮新增实现目标内，不能把“ABI 链接成功”写为系统选择器可用。
- 原结构化 result 中 preview20 mixed 全哈希有误，应引用冻结实测 `996aa2f79bdc0c6832fa53843c42013f5535400b8673215f498759fb8ef3e4a7`，保留原件并附校正，不重建基线。
- 对未改源码和旧绿色复用适用范围；实际改动的公共入口、输入/销毁路径做必要回归。不要全矩阵重跑，也不把代码接入未完成改名成“仅补证”。

完成本节后在原 REPORT 集中回答两个实际接入遗漏如何解决、成熟消费者哪些正常操作已经成立、哪些平台能力仍未接入，更新 W 当前段并窄提交两条反馈。无需等待旧反馈，也无需再问是否可以修上述 exporter/client/transport/薄平台适配；这些属于已授权原阶段。遵守 §7 的 D盘、空间预算、冻结证据、禁止 Git 提交及并行保护约束；不启动安装签名、多 DPI、第三方 IME 或完整产品迁移。只有真实系统性方案不明或写集冲突才集中升级。

## 9. preview26 复核后的有限接续（2026-11-16）

### 9.1 接续依据与本轮目标

原执行者继续原阶段。目标是让已迁移共同核心的正常生成界面与跨窗图片资源链成立，直接复用既有业务/资源机制和宿主。不是重新同步Mac，也不再修已经成立的集合客户端。

当前基线为preview26 manifest `be328498…`；client `c3c360ec…`、transport `c3d1a40e…`已核。preview25→26只有VERSION和SUPPORT差异，编译源码完全相同：25上的适用消费证据保留，不能写成26当轮新执行。prototype26 `9c53c11e…`、asset26 `a6b6d032…`、workspace25 `00714fce…`已在本地evidence留存并核哈希；原Windows部分delivery路径已清理，引用真实留存位置，不重建归档。

加载当前cjgui-app-dev并查询反馈。03a7e500/66650当前rework，两项失败计数未增加。client功能修复实质通过，源码和typed原件未变；只需最终窄重提。66650补下述可见链。不要重开89c/d3d8/fc30、重做200条集合预算链、重导preview20或重复已经核准的PNG/JPEG静态显示。

### 9.2 targeted-only：先把正确区域激活，再判断缺陷

现有原件中B目标 `candidate_version=1 / structure_version=0 / scene_pending`、instances空；截图却选中对象A。已核模板 `activeTaskRegion()` 只在 `selectedTaskKey()=="B"` 时选B，begin/prepareSceneRefresh也走该活动区域。日志 `legacy_generated=true` 是跳过legacy注册时的启动哨兵，不能据它重新加假provider。

用已有普通对象列表选择B，把B生成区带到视口，然后通过公开结构/实例读回观察结算。取得同一运行的 **B结构实际可见→窗口输入一段可辨识文本→公开Apply→owner/窗口一致**。F9原链是公开EDIT→公开Apply，不能代替这一步。已有target发现、动作声明、unknown/bad token拒绝证据按同源范围复用。

先用这一实验区分未激活区域与真实接线缺陷；不因为scene_pending就改渲染核心或绕过接受协议。若激活后仍不结算，沿既有region准备/提交、当前窗口投影及Windows宿主查明；共同逻辑归共同入口，必要平台差异留窄适配。根因明确的局部修复自行完成。

### 9.3 图片资源：完成换版与双窗消费

复用已有Mac成熟消费者的图片声明/owner/版本机制、Windows WIC/D3D11资源域以及 `CjguiWindowsWorkspaceHost`。本轮允许给正常消费者补所需资源注册和第二视图的薄接线；“workspace模板没有图片资源”不是范围外理由。无需实现完整prototype v2，也不另造图片缓存或Windows业务状态机。

把下列内容汇合为一段有实际收益的正常操作：

1. 普通区与生成区消费同一既有资源；通过正常菜单或同一业务的公开动作把v1换为可辨识v2，实际看到新图，确认旧完成不能回写v1。不要用测试专用setState或直接调用私有回调制造成功。fit/fill若尚无可区分画面，沿已有非等比容器做一次核对；不反复拍同样的96×96图。
2. 保留未Apply草稿和原焦点；资源变更完成后**不额外点击/重聚焦，输入一次新标记**，公开读回与独立输入预期一致。已有HANDOFF/HANDOFFX及移除再加入的状态证据继续复用，只补缺失的首笔行为。
3. 两个真实窗口使用该资源，关闭一个后另一个继续显示/交互，再正常退出。针对本次实际新接的解码/销毁路径，复用已有夹具补损坏输入、限额、在途关闭和旧代完成的必要反例。只测受影响资源边界，不扩全平台GPU、DPI或IME矩阵。

资源契约与生命周期由已有共同层/平台资源域负责；窗口关闭不得释放另一窗仍使用的资源。状态归属或资源安全方案不明确时，按AGENTS查本地参考与既有反例后集中升级，停止该问题猜改，其余独立工作继续。

### 9.4 用已有证据收尾，避免再因提交回填返工

- asset25的lifecycle/handoff原件已由指导从Windows找回，保存在 `work/windows-shared-core-review-20261116/`；原Mac报告链接需改成实际可用路径。asset25旧会话最终forced=true/runner124，适用中间操作可复用；asset26正常放弃脏UI后退出0另行保留，不能拼成一个会话。无需为归档重跑旧操作。
- 先检查现有 `resources.jsonl` 与run结果，摘取原阶段要求的端点和资源趋势；新增资源链补其缺失项即可，不另开长时间性能工程。完成一次同版实际显示审查，保留收据与真实支持边界。
- 如果只是补现有候选的证据，保持preview26，不升级版本。只有必要薄接线/实际实现变动才汇合后正常导出一个新候选，并做对应消费者构建；复用框架缓存，不逐补丁建整包。正常导出复算优先内存/清单比较。
- 完成代码、支持文档、REPORT和检查后，生成一份**不可变窄交付摘要**，再attempt/submit。scope只取实际责任源码、精确清单与必要原件：exporter/backports、真正编译的批准来源、受影响模板等。不要认领整个阶段根或无关活动主树transport，也不要把随后需回填提交号的REPORT/result放进冻结scope。submission号写在不属于冻结scope的阶段状态处，提交后不再修改冻结摘要或原件。
- 03a7e500引用已核的typed原件与源码身份窄重提即可，无需再运行预算/分段链；66650连同正确B区域短链重提。分别标明source_fix、sdk_inclusion、consumer_verification及25/26证据复用范围，不自审。

遵守§7和AGENTS的D盘目录、每线新增保留默认10GiB、峰值后至少20GiB余量、同target串行、保护E/H/L和用户实例等约束。系统目录选择器、完整原型v2、安装签名、多DPI与第三方IME继续后置。未授权stage/commit/push或外部咨询。

上述工作连续完成后一次集中报告；原阶段是否收口按实际正常链判断，不以反馈提交成功或“模板尚未接入”替代能力验收。无需逐项询问是否继续，也不等待旧版本复核。

<a id="windows-v2-workspace-next"></a>
## 10. 成熟 v2 工作区接入与正常消费收束（2026-11-16）

### 10.1 目标、复用入口与当前状态

原 Windows 执行 AI 连续完成本包。**交付一个仅凭 SDK 可建项运行的 v2 声明式工作区：两窗、四区域、共享与独立记录、窗口和公开客户端交接、保存与恢复。** 同包收尾下面两项正常消费问题，不只做反馈重提。用户转交本节即授权实施相关平台接线、必要共同机制修复、模板/导出与验证，不逐文件请示。

preview27 `59f1773f1327d6cf140e5e3657ac2ff50803b2ab39376feda34d205909490150`保留；preview26的client `c3c360ec…`、transport `c3d1a40e…`在27未变。03a7e500 submission `3b663a41…`已批准（event `952fe0f5…`）；66650b90 `1f25d1fc…`已批准（`92b3af8a…`），两项失败计数0。它们及89c/d3d8/fc30等已批准项不重开、不重跑旧200条集合矩阵。

按§2加载**执行时实际最新版**cjgui-app-dev，识别指定SDK与真实消费项目，查询反馈当前状态；技能升级不等于SDK升级。实现前认领 `f8d9f61306af449c835c3250739d07aa`（模板缺资源）和 `25f7027d88c94e9ab32d1a7736d32a7c`（菜单后焦点观察），使用真实宿主/线程身份与窄责任路径，不认领整个阶段根。其他新发现先查询同责任入口，避免重报/占用并行写集。

复用关系：`prototype_host_app`的`PrototypeWorkspaceSession`、`PrototypeWorkspaceMultiHost`、controller/targets/bridge及v2声明继续负责业务、owner、区域与公开协议；Windows当前`prototype_workspace_platform.cj`的`PrototypeWindowsWorkspacePlatform`仍是None/false占位，本包将它替换为真实平台接入。优先复用`CjguiWindowsWorkspaceHost`和已有Windows单窗宿主的窗口、泵、连接、关闭/重开能力。普通workspace-workbench保留为平台能力消费者，不把其演示业务搬进原型宿主。

先核批准来源、实际编译输入和依赖闭包。继续以已批准r17共同源组合为底；若v2确需Mac后续已批准改动，按文件/依赖成套纳入并记录固定哈希，核当前E线交付，保留Windows backport。不要整树覆盖并行主树，也不把Windows模板长期维护成第二份业务核心。对线程/生命周期等新接缝按AGENTS查既有框架与相关本地参考后实施，参考框架只读、不引入依赖。

### 10.2 修复 SDK 模板资源分发

指导已在真机仅用preview27正常create_app建项：输出7文件、186690B，配置`workingDirectory=resources`、正文引用`workspace-beacon.png`，但目录与文件均不存在；现有验收项目中另有这张图片。原件见复核目录`normal-create-resource-check.*`。包能重复导出不代表资源闭包完整。

让必要资源通过模板/正常exporter/create_app自动到位，或用包内明确的共享资源规则正常解析。复用既有图片及来源信息，不让用户手工从验收目录补图，不硬编码D盘验收路径，不靠创建空目录掩盖缺图片。同时核工作目录变化对workspace.cfg/session与文档相对路径的影响，保持公开的应用根/资源根语义。

在中文/空格新项目路径从最终SDK正常建项、识别、复用ASCII WorkRoot构建运行；仅使用已说明的应用参数和包内资源，验证图片实际可见、第二窗关闭后主窗继续及正常退出。该新建项目可作为本轮最终消费方，不再另复制一套完整测试工程。

### 10.3 菜单关闭后继续输入

25f7027d报告“更多→切换图标”后模型仍focused、native INPUT_STATE node=0。先保全一次正常菜单→动作→直接首笔的失败链，核真实接收窗口与输入送达；`after_firstkey.txt`现有GREEN属于公开移除/再加入，不能拿来证明菜单路径。已有注入驱动可复用，失败不靠重聚焦、重投或延迟刷绿。

沿实际资产库菜单调用、共同窗口的layer/focus-return/bookmark与Windows native安装路径查明归属，并对照Mac同一路径。现有`composable_ui_context_command_menu.cj`明确将命令执行/焦点返回交给window；先确认应用实际使用哪类菜单。已有共同实现漏接就补接；若较新批准共同源已修复，取必要依赖；确为Windows差异再窄修平台桥。应用不硬编码“菜单结束就focus notes”，也不复制输入/选区状态机。

必要验收：有未Apply草稿时菜单动作完成、菜单Esc取消后各直接输入一次标记，owner字节/草稿与窗口一致；再用一个相关反例证明用户已转到另一目标或原目标已失效时不会抢回旧焦点/串写。尽量复用现有共同测试和正常消费者，不为负控制造额外产品功能。新菜单行为不修改原批准图片/集合结论。

### 10.4 用既有 v2 声明驱动 Windows 两窗四区域

以已有`examples/prototype_host_app/templates/workspace/`为正常消费入口：library包含navigation/detail，review包含shared/separate；同一notes实体有当前/first/second记录绑定。先核实际批准版本并把prototype.json、ui、data和所需运行参数纳入正常SDK建项路径。需要适配项目根或目录分隔符时沿已有paths/project加载入口完成；本轮可以使用公开项目路径参数，不依赖尚未实现的系统目录选择器。

实现`PrototypeWorkspacePlatform`的Windows分支；可为此给现有Windows宿主补必要通用支撑。处理启动顺序、真实窗口会话身份、窗口查询、一次连接附着、公平泵、关闭与重开代次；不能用成功占位、定时强制刷新或多份业务owner绕过。尊重原型宿主自身的target/region/owner绑定，平台宿主的token不得冒充其公开身份。窗口创建失败须具名且清理已创建的自有资源，不能把部分启动写成完整ready。

在同一正常会话串起下列操作，随后保存退出与重开：

1. v2项目打开两个真实窗口、四个声明区域；窗口选记录/编辑一字段，公开发现接口读取对应owner和绑定关系，无硬编码resource/key代替发现。
2. shared与detail指向同一记录时，窗口编辑→公开Apply→另一视图同步；separate绑定的另一记录保持不变。再公开定向修改后，原输入焦点直接续输，读回完整值与独立预期相同。
3. 旧版本写入被既有CAS拒绝且值不变；关一个窗口后另一窗继续工作，旧窗口/区域目标按原契约失效；通过已有正常入口重开得到新身份，不让旧请求落入新实例。
4. 用现有保存/关闭业务入口完成保存、正常exit0；重开后读回保存值及声明绑定，未保存关闭按既有策略处理，不绕过关闭许可。

这是v2薄接线的正常验收范围；保留已有v1集合消费者，不用v1成功代表v2。模板、业务字段、生成结构与公共客户端都沿同版共同实现；不要求本轮穷举所有项目、任意窗口数或改造原型产品定位。

### 10.5 验证、反馈与交付

先小反例定位，改动汇合后正常导出一个新版本，再做受影响消费者验证；不逐补丁重建整包或重复旧矩阵。最终包不可沿用preview27版本名覆盖内容。exporter复算、清单/资源闭包、pin、实际编译输入、EXE和回执对应同一交付；只补证时不重建。

修正REPORT中“旧v1候选被拒”被扩写为“旧异步完成不能回写”的表述。未改的WIC/解码/限额路径按既有证据范围保留；若本包确实修改资源完成或销毁责任，才补对应在途关闭/旧代完成反例，不能用scene accepted替代。菜单和v2窗口/连接生命周期的必要反例仍要完成。

按实际源码风险运行仓库要求的相关检查、构建与diff检查；cjgui-app-dev显示审查要看真实目标窗口。复用现有runner/resources记录启动ready、两窗运行及关一窗后的资源趋势，注明端点，不另开长时间性能工程或宣称未经同口径测量的Mac性能对齐。无障碍、多DPI、第三方IME、安装签名、系统目录选择器继续如实列边界。

用本阶段REPORT承接，不另开执行卡；只替换ACTIVE的W当前段≤600字。完成实现/支持文档/检查后再生成不可变窄摘要并提交两项反馈pending_review，不自审，不因等复核空跑。scope取实际责任源码、最终包身份与必要原件；本轮已发现旧scope漏写`framework/cjgui`，新提交须核路径确实存在。提交后不改冻结摘要，提交号写在scope外。

沿用§7和[AGENTS容量规则](../../AGENTS.md#artifact-space-budget)：D:\cjgui内组织SDK、应用、工作根、证据；现有全局仓颉1.1.5保持。每消费者复用一个构建目录，新保留默认≤10GiB，峰值后宿主/真机仍≥20GiB；保护preview20等明确冻结原件和用户文件，清理仅本线无用临时产物。报告新增/保留/释放量及剩余空间。不开新执行线或外部咨询，不stage/commit/push，不占用E/H/L写集。

连续完成整个工作包后集中报告实际新增能力、两项修复、可复现交付和剩余边界。个别问题依赖不明时按AGENTS集中升级，其余独立工作继续。后续优先接系统目录/文件选择等正常用户入口，再按真实消费需要处理平台体验与分发；当前不追加旧平台全量审计。

<a id="windows-preview31-followup"></a>
## 11. preview31 复核后的 Windows 接续

给原 Windows 执行者 ZCode。基线是 `D:\cjgui\sdk\cjgui-windows-dev-preview-20261115.preview31`（清单 `0fa1a1f766fe…`）。切到文档 B、同一运行内重开次窗后显示详情、资源分发、“更多”后首笔的四张原单均已独立结单。保留旧包和已验结果。以下三项按顺序实施，每项动手前用真实身份查原单、并行写集和实际编译来源，原子认领准确路径。[独立复核与原件](../../work/windows-shared-core-migration-20261115/independent-review/preview31-completion-review.md)

1. **先让从关闭布局恢复的次窗真正打开。** 认领 `546a111b511849e3a026c7d84d7f103f`。授权窄改主树 `runtime/cjgui/src/windows_workspace_host.cj` 的 Windows 专用宿主，必要时修 Windows 工作区样板的布局落盘。现有候选补上了“已注册、本进程从未创建”的分支。样板也要区分请求已排队与原生窗口已打开，在能确认实际结果时保存布局。复用现有驱动，从“只开主窗且在 B”的会话重启，实际点击重开，核次窗、新代次、详情和按钮重复触发时的窗口数。带着两窗退出再启动，核布局与实窗一致。用针对性失败对照确认未打开时布局仍记关闭。[原始反例](../../work/windows-shared-core-migration-20261115/evidence/ws-p31-reopen-after-restart/summary.json) · [宿主候选](../../work/windows-shared-core-migration-20261115/evidence/s10-starter/proposed-host-deferred-reopen-fix.diff)
2. **让重开的编辑器从第一笔操作起就有有效的视图登记。** 认领 `32961d80fa9f4614bfb5f85ca1ec8e0e`。授权修共同 `runtime/cjgui/src/composable_ui_view_context.cj` 的登记器及针对性测试。样板已通过同一登记器分配代次。查清注销与分配的计数由谁推进，使下次分配严格晚于被注销的绑定，保留同文档同代次的幂等性和对旧代次的拒绝。先用“分配、绑定、注销、下一次分配立即重绑”的反例覆盖实际注销入口。再在真机同一次运行里关次窗并重开，直接选一段能识别的文字并滚到可区分的位置，核文档、绑定代次、选区、滚动与会话位置。逐笔看日志的 `window=`，核主窗位置。preview31 的重开探针两笔都来自次窗，首次打开对照的第二笔来自主窗。
3. **再修资产库“视图预设”关闭后丢首笔。** 认领 `eb81933d60b847b4a5ce2d3c998a1be4`。授权在写集可用时窄改主树 `runtime/cjgui/src/composable_ui_window.cj` 的 `prepareCandidateModalReturn` 及相关测试。基于开工时的主树移植候选，保留已结单的 16 行 `updateModalFocus` 和 Pharos 改动。只有关闭非模态层且原编辑器在新场景里仍可接收焦点时才归还输入，保持对话框内的焦点范围。用新包资产库实际走“视图预设 → Esc / 选择合适的预设 → 直接打字”，核首笔、选区和未应用草稿，再用换字段、旧编辑器失效和对话框内菜单做对照。共同层改动安排针对性单测和 macOS 同路径复验，按实际执行的平台记录。若主树文件被别线认领，先交付前两项，保留该单交接。[候选及旧对照](../../work/windows-shared-core-migration-20261115/REPORT.md)

**诊断工具按症状使用。** 上述功能先查应用日志、原生窗口身份、截图、会话文件与同版回执。工具均已安装在 winbox。

| 什么时候用 | Windows 真机入口 |
| --- | --- |
| 窗口在工作，要区分应用是否仍在提交帧、提交间隔是否变长 | PresentMon CLI `D:\cjgui\tools\PresentMon\PresentMon-2.6.0-x64.exe`。已有虚拟屏 DISPLAY5 样本用 `--no_track_display --no_track_gpu` 落 CSV，只能读应用提交节奏。物理上屏和 GPU 耗时需要各自有效的观测字段。 |
| 可重复卡顿已出现，应用日志无法判清主线程、CPU 或 I/O 花在哪里 | WPR `C:\Windows\System32\wpr.exe` 录短 ETL，用 WPA `C:\Users\izeiw\AppData\Local\Microsoft\WindowsApps\wpa.exe` 打开。用独立录制实例，只停止本线录制。 |
| 应用状态与场景正确但 D3D11 画面仍缺失或画错，需要看某一帧的绘制和纹理 | RenderDoc 命令行 `D:\cjgui\tools\RenderDoc-1.47\RenderDoc_1.47_64\renderdoccmd.exe`，查看抓帧用同目录 `qrenderdoc.exe`。当前已核过版本，实际抓帧与重开 .rdc 留到出现图形疑点时验证。 |

把实际修改接进正常 exporter 选用的窄增量来源，记录主树和 SDK 各自的输入。候选按新版本导出一次，用包内 create_app、build_app、run_app 在中文空格路径验受影响的正常消费者。随包支持说明以这次验证为准。沿用原 REPORT 和[容量规则](../../AGENTS.md#artifact-space-budget)，保留必要的修前修后证据。按原单分别提交 pending_review，由独立复核人结单。Git 保持只读。

<a id="windows-secondary-editor-scroll"></a>
### 11.1 次窗正文滚动位置的读回与保存（2026-11-30）

**2026-12-01，②只补回执身份核对。** 第 5 代 `ac74e3c6d7ab4affbce6d97646dc7f1a` 的原件 15 步和已有六个反例都已独立复现。将退出 PID 从 44996 改为 44997，其余字段照旧，回放仍判通过。七个单字段副本及实际结果见复核原件。回执 `70c021c8e05c4b8a8cfb6b5871a006a0` 已将原单退回 `rework`，实修失败次数仍为 1。preview42 的源码、导出、真机输入与保存结果沿用第 4 代复核。[第 5 代回放与反例](../../work/windows-shared-core-migration-20261115/independent-review/32961d80-driver-identity.json) · [第 4 代产品验收](../../work/windows-shared-core-migration-20261115/independent-review/32961d80-preview42.md)

ZCode 在原单认领验收驱动和离线证据。对 s10s16 构建回执的原始字节算 SHA-256，分别核启动和退出回执的 `receipt_sha256`。将摘要、导出、构建、启动、退出的 SDK 清单对齐，将构建、启动、退出的 EXE SHA-256 和字节数对齐，再核启动与退出的 PID。必需字段缺失或不符时，身份检查和整轮结论均判失败，原因指出具体字段。把 `ws-s11b-scroll3` 原件与七个单字段副本逐一交给同一个最终判据，原件须通过，副本须各自因所改字段失败，保留已有六个反例。附可复算结果重交②。此次只需本机离线回放，Windows 产品源码、Pharos 共享文件、SDK 和原始证据只读。

① 已在 preview32 结单。③ 第 4 代 `f4fcc1ca…` 已通过，复核回执 `e4648c6d…`。preview36 无启动文档的资产库在第一次关闭时保留业务草稿，用户通过“更多 → 放弃修改”明确放弃后，同一 PID 38868 窗口归零，自然退出，退出码 0。此前四条菜单首笔沿用 preview35 证据，两包 framework、native 逐文件同哈希。[③ 原始日志](../../work/windows-shared-core-migration-20261115/evidence/ws-s11b-asset3/run1-stdout.log) · [③ 退出回执](../../work/windows-shared-core-migration-20261115/evidence/ws-s11b-asset3/run1-run-result.json)

② 第 2 代 `71fff69a…` 已退回 `rework`，回执 `7d398320…`。preview32 的 s10e2 运行和真机会话一致，首次绑定 A 代次 4，两笔输入均来自次窗，次窗选区 `1000..1024@2`，主窗 `0..0`，双窗布局正确。次窗滚动仍是 `0@-1`。另一次滚轮探针看见首行从 A001 变为 A010，验收驱动的滚动两步却为 `ok=null`。此次复核已附 s10e2 的正确构建回执，其 SHA 与运行回执一致。[② 构建回执](../../work/windows-shared-core-migration-20261115/evidence/s10-builds-20261130/build-one-20261130-workspace-s10e2.json) · [② 会话原件](../../work/windows-shared-core-migration-20261115/evidence/ws-s11b-second8/workspace.session.payload.txt) · [② 驱动记录](../../work/windows-shared-core-migration-20261115/evidence/ws-s11b-second8/summary.json)

原单为 `32961d80fa9f4614bfb5f85ca1ec8e0e`。preview40 从 p34 派生 p35 并接入只读接口，preview42 使用 `sdk-common-r17-plus-windows-p36` 完成窗口线程读取和同偏移新版记录。主树 `runtime/cjgui/src/composable_ui_window.cj` 只作参考。以下是已验产品路径的原始任务范围。[第 3 代返修依据](../../work/windows-shared-core-migration-20261115/independent-review/32961d80-preview40.md)

1. 正文滚轮命中多行编辑器后，Windows 渲染器直接更新已接受节点的 `multilineScrollY`。复用 `ownedMultilineViewport(nodeId)` 的读接口、返回类型和身份检查，接通 Windows 仓颉读桥及对应 C 入口。在渲染器所属线程核对窗口、场景、节点、资源和绑定代次，读取逻辑点偏移、可见高度与内容高度。顶部可返回有效的零。身份过期或布局不可用时返回无观测。生产数据取自已接受的正文节点。页面偏移、轮数和截图都无法给出这个数值。
2. 在工作区正文绑定仍有效时读取，按源窗口、文档及当前版本更新既有视图登记，保留到保存或窗口退役。读回不改变焦点、选区或正文。沿用当前会话格式，写明逻辑点到会话整数的取整方式。本单验收到落盘，启动时主动滚回旧位置留在原有边界。
3. 走正式 exporter。仓颉增量走 `--shared-source`，Windows 原生实现及头文件声明按固定基线和现有 `native-backports.json` 进入新包，逐项核对实际导出字节。用包内 create/build/run 在含中文空格的路径验同一工作区项目。版本来源、窄补丁和哈希要足以从输入重建。
4. 复用独占配置和 240 行带行号的文档。先留存旧包“正文移动、会话仍为 `0@-1`”的反例。新包在同一进程中让次窗切 B、关窗、重开，核首条 bind 和两笔标记输入。用真滚轮和拖选得到可辨首行、已知非空选区及非零偏移，操作停止后在同一窗口、节点和版本比较原生 `SCROLL_STATE` 的 `scrollY`、应用读值、退出后磁盘 `VIEW second`。按既定取整核对，另核 `VIEW main` 保持自身位置、布局正确、正常保存、窗口归零且 `exit_code=0 forced=false`。原生探针仅作测试对照。把缺值、跳过、版本不符或保存遭拒都计为验收失败。附本轮包清单、正确构建回执、EXE、原始帧、日志及会话，提交原单待独立复核。

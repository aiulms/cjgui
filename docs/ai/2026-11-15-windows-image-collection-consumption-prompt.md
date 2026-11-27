# Windows 下一阶段：图片资源与公开集合消费

**已被用户确认的新方向替代：** 请执行[共同核心同步与成熟消费者迁移](2026-11-15-windows-shared-core-consumer-migration-prompt.md)。共同来源集中同步与既有消费者复用成为主任务，图片/集合作为验收场景；本页仅保留历史，不再作为独立或叠加任务下发。

2026-11-15。交给原 Windows 执行 AI `dsh:session-b2950cb7-640f-4e09-9c4a-8c80eb83ad62` 连续完成。用户转交本页即为实施指令；本页已含目标、范围、验收，不再另开执行卡、线程或外部咨询。原执行者负责实现、自验、反馈重提和集中交付，不逐文件请示。

## 1. 本阶段要交付什么

让 Windows 普通应用通过正式 SDK 使用 PNG/JPEG 图片资源，并让外部消费者通过公开集合入口发现屏外对象、取得稳定身份、进入同一业务 owner 操作，再接回窗口输入。这是资源和公开数据能力的接入，不能以给工作台增加几张静态图片或硬编码列表作为完成。

复用 Windows 已有窗口、D3D11/WIC、共同图片 owner，以及 Mac 已批准的集合读取与业务修复；接通同版公开客户端、导出和包外建项。本阶段同时收完 preview20 的两条反馈重提。先保证正常消费可复现，再扩大平台能力；不重新跑已批准的 split、文档、多窗、混合表单全矩阵。

Windows 尚未全面追平 Mac。图片和屏外集合是当前优先缺口；之后再按实际结果安排系统文件/目录服务、系统无障碍、资源性能和分发。跨重启精确滚动、多 DPI、完整 IME/读屏及大文件工程仍按原边界保留，本包不把它们一起拉入验收。

## 2. 开工上下文与冻结基线

先读当前 [AGENTS](../../AGENTS.md)、[ACTIVE](../../runtime/cjgui/ACTIVE_DIRECTION.md) 的 W 及有关并行线摘要、本页和 [preview20 独立复核](../../work/windows-workspace-collaboration-review-20261115/REVIEW.md)。按[设计导航的共同源码入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)查本次责任；不通读历史阶段。

加载宿主当前实际最新版 `cjgui-app-dev`，按需使用 development、owners、diagnostics、visual-review、feedback-workflow；仓颉实现按规则加载 `cangjie-coding`。分别记录已加载技能、随包技能、实际 SDK、构建输入/native 和运行实例，升级技能不等于升级 SDK。新应用先用指定包建项再 identify；已有应用先 identify 后 lookup。包外应用要接入宿主实际读取的技能触发规则。

- 基线 SDK：`D:\cjgui\sdk\cjgui-windows-dev-preview-20261115.preview20`；manifest `12d16aff1fad57fcd6c49e119eac74f741601bcee13ad733fff0451c7f72fa9a`，167 文件。指导已核真机文件，并通过正常 exporter 在内存逐项复算路径、长度、哈希、origin 和 VERSION；无需为开工再导出或构建一次基线。
- workspace EXE `e69f37a3807cbb3833768cc3329e719f5644f2a62a05d0f5cc70c94256bbbf0e`，mixed EXE `996aa2f79bdc0c6832fa53843c42013f5535400b8673215f498759fb8ef3e4a7`。真实应用目录仍含 preview19，但配置 pin 已为 preview20；以依赖和回执判断身份。
- 编译共同窗口 `102c20f7…`、native `1247c9d9…`、transport `972ac730…`、Windows client `45b2dc32…`。保持正常 exporter 中的 guard/native backports 和显式来源选择，不把冻结包变成另一份长期核心。
- Windows 真机 x64、Tailscale/winbox、全局仓颉 1.1.5、已有 PowerShell 7 和 MinGW 继续复用；本阶段不升级工具链。Mac 1.1.3 的验证范围单独记。

源码理解先按 AGENTS 使用 CodeGraph/CodeLattice；图覆盖不足再沿准确路径读源码。UNKNOWN 或零影响不当作安全结论。检查脏工作区和认领，保护 E/H/L 在途修改；不整树同步、不切分支、不 stage/commit/push。

## 3. 必要旧问题：只做最终身份重提

统一反馈已由独立指导实际操作，见 [review-results.json](../../work/windows-workspace-collaboration-review-20261115/review-results.json)：

| issue | 当前结论 | 本阶段动作 |
| --- | --- | --- |
| `d3d8f3e1…` | `ead94edd…` 已批准，completed | 共同层祖先 ScrollArea 失效取消和目标窗口线程捕获释放已闭合；不重开。 |
| `fc30e764…` | `e8843507…` 已批准，completed | 默认 940×800 首屏状态/校验可见已闭合；不重跑旧表单矩阵。 |
| `89c4521f…` | `ee8a6088…` 退回 rework，`repair_failed=false` | 当前文档完成后按最终 preview20 身份窄重提。 |
| `66650b90…` | `830d8225…` 退回 rework，`repair_failed=false` | 同样重提，另核区域 token 负控原件。 |

后两项的共同原因是提交后 `GENERATED_EDITING.md` 从 `bc8a772c…` 变为 `a8ee0ff6…`；两条冻结检查分别只有这一项漂移。功能成果保留，不判实修失败，不需要重新构建/导出。先核反馈区最新状态，未被他人接续才以实际宿主/线程身份认领；不得使用泛称身份或接管仍活跃的其他线程。

重提用最终 manifest `12d16aff…`、最终 EXE 和已保存运行原件，明确旧提交与最终包的版本范围。`66650` 已有 targeted-only 启动、4 target 发现、结构真实可见、窗口 F9→公开 Apply→owner 读回；`submit-b.out` 的 `scene_pending` 由后续真实帧补足，不改写成当时已呈现。优先找回 generated-region 的 unknown/bad token 原始请求响应与前后状态读回；摘要不能替代原件，window target 的错误不能替代 region target。确实没有原件时，只补这组公开负控，不重跑整条编辑链。

先完成文档和检查再 attempt/submit。冻结 scope 必须覆盖真实责任来源和可复判原件，不能通过删掉相关文件掩盖漂移；也不要认领整个工作根、活动报告或其他线的源。新能力若会改同一文件，用真实的 preview20 冻结来源承接旧提交，或汇合写集后一次提交，不能刚提交又改待审来源。修复方提交 pending_review 后继续独立新能力，不因等待指导复核空跑，不自批。5774/b009/f393/441a/443 等已完成范围保持。

## 4. 复用资产与依赖闭包

在阶段页用一小段写清复用入口、平台接缝和实际编译来源，不另开盘点表。

**图片：** 从共同 [image owner](../../runtime/cjgui/shared_operation_core/src/shared_operation_image_owner.cj)、资源声明/catalog/生成 UI、accepted scene 到 Windows 图片上传和释放路径核对。Windows [WIC 文件](../../runtime/cjgui/platforms/windows/native/cjgui_windows_wic.c) 已有 `cjgui_windows_wic_decode_png_rgba8`，带尺寸/编码与解码预算检查；这个 PNG 入口不能单独证明普通 PNG/JPEG 资源消费已完整接通。优先补现有资源域和 WIC 系统解码接缝，保留 D3D11 提交、资源代次和实际使用后的回收责任，不另造应用图片缓存或第二套资源状态机。

Mac 普通/注册/生成图片参考 [DS51 §14–15](../../runtime/cjgui/artifacts/ds51-normal-workspace-delivery-20261024/RESULT.md#ds51-section14-guidance-review)；Linux 已批准的 [图片/集合消费](2026-11-15-linux-image-collection-consumption.md#linux-image-collection-independent-review) 提供普通资产库/打印预设、`preview-swatch.png`、两版 JPEG 和损坏图夹具及独立判据。复用声明、业务模块、夹具和可复算预期，Windows 自己完成真实消费，不移植 Linux 解码库或把其他平台的截图算成 Windows 通过。系统 WIC 可以使用；Qt/SDL/Flutter/Slint 等只读参考不成为依赖。若通用生命周期方案不明，按导航查看相关本地参考实现和测试后再做区分实验。

**集合：** preview20 只含 selection/generated_collection 等子集，不能假定已包含 `composable_ui_collection_index/view/workspace` 及公开桥的闭包。复用 [r17 集合批准实现](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-collection-r17/REVIEW.md)（`7fa4c28f…` completed）的版本化投影、有界分段读取与公开客户端；沿 [prototype_bridge](../../runtime/cjgui/examples/prototype_host_app/src/prototype_bridge.cj) 的现有 owner 接口定位，但取已批准冻结来源，不直接复制正在变化的文件。

资产库消费同时保留已批准的 `b5a06833…` 业务动作 expectedVersion 拒绝，以及 [r19 选择修复](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-actions-r19/REVIEW.md) `752c92f2…`：空集真实不存在、重复选中为幂等反馈、选择身份不取决于标题非空。这些应用 domain/controller 修复不在 r17 SDK 闭包里，要分别核 source_fix、sdk_inclusion 和消费者接线，不能只升级客户端就宣称包含。

指导规划时 E 的公开导航 r20/r21 仍有在途/待审内容；开工读实际反馈状态，只接入身份明确的已批准成果。比较 r17 客户端与 Windows 冻结客户端时，保留 Windows 端点、权限/DACL、targeted-only 和窗口目标契约，按所需功能接入最小依赖闭包。闭包确需增加共同模块可在本阶段完成；不机械整树升级，不覆盖 E/H/L 在途源，也不另写 Windows 专用集合/业务协议。共同源码已有能力就补适配，确有共同缺陷才在责任模块修复并回接，窄平台副本需记录移除/回接条件。

## 5. 正常消费与验收

沿已批准资产库和打印预设复用一个主要正常消费者，按需保留两个入口；采用 Windows 薄宿主适配或 SDK 模板/配方，不启动完整原型产品迁移。应用通过公开 API 声明图片、集合、owner 和动作，脱离仓库私有脚本仍能 create/build/run。不可为了演示给原 workspace 不断堆新业务。

### 5.1 公开集合与人侧接续

在包外真实应用中，先只凭 descriptor、随包帮助和公共客户端发现集合，分页获得一个屏外稳定 key 及对应 owner/动作，完成选择、读草稿/applied、编辑、Apply/Cancel，再由 Windows 窗口真实输入接续并公开读回。正常消费者不得靠事先读取夹具、私有 JSON、硬编码 key 或测试后门发现目标。夹具只供事后独立判据。当前执行模型亲自按公开入口操作即可，不为这一项新开代理；固定脚本回归与实际模型探索分别标记。

复用 r17/r19 契约，在 Windows 消费链中确认：

- 小字节预算不超读，明确 complete/has_more/续读位；同一版本多段与足额单段逐字节一致。只滚动引起物化范围变化时目录版本按契约推进，旧版本续段具名拒绝；业务版本不能因此变化。
- 逻辑集合、筛选结果、物化范围分开表达。纯读取不改选择、滚动、焦点、草稿、applied 或业务版本；异步 scene 正常结算不混作业务变更。
- 已过期的业务动作在 mutation 前被拒绝，当前版本正控可执行；重复选择已有 key 为幂等，空集合/不存在 key 不伪造记录，版本和 owner 值保持。使用足够包含屏外项的既有规模，不能缩负载或扩大预算绕过失败。

Windows 滚动/选择必须进入真实窗口路径；明确实际使用的输入桥、系统事件或语义操作，不把注入写成人工输入，不用 Mac AX 证据替代。

### 5.2 图片资源的正常链与失败边界

先由普通消费辨别“已接通/缺接线/确有缺陷”；缺陷保留短 RED 再修，不为已有效的能力人为制造 RED。合法 PNG/JPEG 在手写与生成区域正常 ready 且可见，至少覆盖双图、fit/fill、版本替换、移除/重新加入。两个窗口使用同一资源声明后关闭其中一个，另一窗口和资源保持可用。

保持一笔未 Apply 草稿和原焦点贯穿图片替换、解码完成与 UI 刷新，再直接键入、Apply/Cancel，确认文本首笔、业务版本和 owner 不被资源完成覆盖。用原图和独立预期核画面；JPEG 按解码参考及合理容差，不用有损编码前逐像素相等当判据。核节点和祖先裁切，发现实际影响消费的 fit/fill、遮挡或纹理错误就修责任路径，不扩全部特效矩阵。

新解码路径必须有损坏/截断、未知格式、越界尺寸或预算不足的具名失败；在分配前限额，失败不终止宿主，不破坏其他图片和输入，合法新版本可恢复。资源替换或窗口退役期间的旧完成不得写回新代资源/窗口。以可控的在途案例验证取消/关闭/旧完成被丢弃，复用已有测试钩子和实际资源判据；探针证明风险边界，正常消费者证明真实接通，两者不能互相替代。

### 5.3 性能与受影响回归

在代表性图片替换、集合滚动与连续编辑中记录现有可用端点及 CPU、Working Set/Private、句柄/线程、图片在途/缓存/纹理趋势，回答新资源路径是否阻塞交互或持续增长。明确测量起止和单位；handler 耗时不写成输入到呈现延迟，不凭截图数量声称帧率达标。不另开全平台性能工程。

新 native/FFI 的错误清理、容量和生命周期跑针对性测试或可用的内存检查；工具不可用就给等价判据及限制，不能直接略过责任。只在触碰输入会话/泵/销毁时补相应首笔输入、IME 提交取消或双窗关闭短链；split/tab、文档保存、旧 UI 文档历史等未受影响绿线按身份复用。

## 6. 正常 SDK 交付、反馈和收尾

相关改动汇合后通过正常 exporter 交付一个新版本候选，preview20 冻结保留；不再原位覆盖同名已交付包。逐项记录共同、平台、模板、客户端来源和实际编译输入；必要 overlay/backport 进入正常导出，不依赖手工改包。现有 Windows guard、targeted-only、client 权限和 mixed 首屏修复不能丢失。先完成最终文档，再锁清单、构建和提交；纯文档后改也要显式处理清单/反馈冻结，不能事后称同名即同身份。

只需一次最终包外正常消费汇合：含中文/空格的应用路径、ASCII WorkRoot、create/build/run、公开客户端和两条受影响正常链，确认应用 pin、SDK、构建回执、EXE、运行实例对应。导出可复算优先用既有逐文件比较/内存 collect，不为核清单额外复制完整包。未变代码的旧绿色说明版本范围；不能把所有旧绿一律当成新候选已跑。

按 AGENTS 做相关测试、实际目标的 `cjpm build --skip-script`（Windows 正常构建入口可留等价编译回执）、限定本线的 `git diff --check`、公共声明/受保护路径/禁止依赖与链接检查。应用功能完成后按最新版技能实际看图并留显示审查收据；不能只靠 scene accepted、stdout 或截图存在判显示通过。

反馈开工查询、首次障碍及时记录、实修前原子认领；区分 source_fix、sdk_inclusion、consumer_verification。旧两项重提、实际新增问题及其归因/边界集中写入现有反馈项目，不创建散落反馈库、不抢他线。所有文档和验证完成后提交 pending_review，由独立指导复核；新发现的范围外问题记录归属和后续，不无限扩修。普通契约内局部接线由执行者完成，不因修改 native/共同文件就停工；根因不明的高风险或多次无收益实修按 AGENTS 集中升级，只暂停依赖该问题的工作。

遵守 [产物容量规则](../../AGENTS.md#artifact-space-budget)和[验证投入规则](../../AGENTS.md#verification-value)：

- 所有可放 D 盘的应用、SDK、构建、缓存和证据在 `D:\cjgui` 的明确子目录，禁止散落 D 盘根目录；如确需独立工具目录可用明确的 D 盘子目录，全局仓颉环境保持。避免在 C 盘新增大产物。
- 开工与高写盘前检查 Mac、Windows C/D 的实际空间及同时峰值；每线新增保留默认 ≤10 GiB，峰值后相关卷可用 ≥20 GiB。复用每个消费者一个构建根，同 target 构建串行。
- 完整产物默认只保留当前候选和最近可用交付；原已冻结历史和必要 RED/GREEN 原件保留，不自动清理既有存量。新中间树及时退役，不按轮次复制整包、缓存和夹具。
- 驱动落实成功/失败/取消收尾。按准确身份结束自有进程/端点，仅删本线无用临时件；不操作用户或其他线实例。记录新增、保留、实际释放量和最终剩余空间。

本阶段建立一个集中交付页 `work/windows-image-collection-20261115/REPORT.md`，保存必要原件和实际身份即可，不复制历史工作区。报告先写新增可复用能力与真实正常消费，再写来源选择、受影响回归、技能/反馈状态、未验范围和空间账；ACTIVE 仅替换 W 一段，≤600字，保留 E/H/L 的并行状态。本页提示词和基线复核原件不作逐轮执行日志。

完成后一次集中回报。没有独立复核结论就标待复核，不能自审；无需因等待再跑无关测试或回传同义收口确认。下一阶段由指导依据实际交付与反馈继续给出。

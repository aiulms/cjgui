# Linux 下一整包：系统输入法与多窗口编辑接续

2026-11-15。指导 `01a1d9f3-99ae-73a1-9404-1f8acb0415ab`，执行 `01a1d9fb-bd4c-7872-8a2a-2c6cd6189521`。沿[连续推进授权](2026-11-14-linux-x11-transfer-continuation.md#continuous-delivery)实施、自验、集中交付，由指导独立复核后接续下一包。实际启动以指导下发及 ACTIVE 的 L 段为准。

**用户补充授权（2026-11-15）：** 执行者可调用 6.1 Sol、6.1 Terra 和 Luna 协助推进，思考档位按需选择；主执行者负责整包实现、自验和集中交付，协作者写集分开，构建产物和桌面操作仍按 AGENTS 协调。用户已直接告知执行者，指导在后续阶段任务中承接此权限即可，无需反复提醒或逐阶段等待用户确认。

## 目标与取舍

让正常 Linux SDK 的手写、生成和多窗口应用使用系统中文输入法，与公开 owner 操作连续接续；输入服务晚到或重启时，既有窗口能够恢复输入，退役窗口不再接收旧回调。已有长单行视口要覆盖预编辑、提交、取消和系统候选位置，不能只在无 XIM 的 XTest 英文链上正确。

前包来源是 SDK `735d3288c987a828148dd182a9d747f716bf1f4a4a39b146e2cff3d3fba9e8d2` 的[动效与长值交付](../../runtime/cjgui/platforms/linux/evidence/motion-input-20261115/README.md)及[指导独立复核](../../runtime/cjgui/platforms/linux/evidence/motion-input-20261115/independent-review/REVIEW.md)。已有普通 SDK、多窗多区、保存恢复、X11 运输、256 动效和长值输入继续复用；前包未验系统 IME，不将旧包证据外推到新包。

这次接续核对了 ACTIVE：Mac E r17 集合仍为 pending_review；对齐基线仍是已批准 r13 的公开共同操作及 r2/r10 的动效、生命周期范围，不把 Mac 待复核能力算作已验。整体还剩系统输入/无障碍、系统文件服务、复杂图片与绘制资源、正常分发及硬件平台差距。本包优先让人可靠输入中文并与外部操作接续，暂不扩更多业务样例或重跑整套性能矩阵。

## 复用入口和当前事实

开工只读 AGENTS、ACTIVE 相关摘要、本任务及直接源码；应用消费先按 `cjgui-app-dev` 识别实际 SDK。查询统一反馈，实修前原子认领准确写集；保留原失败累计和兄弟线的 claimed/pending_review。按需查[共同源码入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)，不要在应用里再造组字、焦点或 owner 状态机。

- Linux 已有 XIM 接缝在 `platforms/linux/native/cjgui_linux_window.c`，当前建窗映射后调用 `XOpenIM` / `XCreateIC`，以 preedit callbacks 运输系统组合态，`XFilterEvent` / UTF-8 lookup 运输提交。查明现有服务失效、重连与窗口清理责任后补缺；不能仅凭符号搜索就宣布运行失败。
- `cjgui_linux_session.c` 的 proxy、binding epoch、composition 及 restore 路径与共同 `composable_ui_window.cj` / text session 接续；新单行塑形、scrollLeft、caret、命中及候选定位沿前包坐标。正文、草稿、版本与 Apply/Cancel 仍归现有 owner；系统输入法拥有候选生成与选择，CJGUI 只集成系统服务。
- [2026-10-22 系统 IME 与候选定位原件](../../runtime/cjgui/platforms/linux/evidence/ime-candidate-spot-20261022/RESULT.md)已经覆盖旧 Linux 包的 IBus、手写/生成字段、组合外改和候选窗。复用其驱动与输入，不搬旧二进制冒充新 SDK。旧 spot 修复的窗口内像素约定保留；系统候选是独立窗口，不能只截应用客户区或凭 spot 日志判定候选可见。
- 本次只读探测：来宾有 IBus 1.5.34、ibus-libpinyin、Fcitx5 及中文组件，`dbus-run-session` / Xvfb 可用；真实 `:0` 为 Xorg/UKUI，探测时根窗口未发布 XIM_SERVERS，未发现运行中的 IBus/Fcitx 进程。这只描述当时环境，开工重新核对。优先复用旧 IBus 路径并在私有 HOME、D-Bus、显示中启动自己的服务；已有软件足够时不安装另一套运行时。
- 系统资源生命周期参考本机只读 [SDL X11 keyboard](</Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库/SDL/SDL/src/video/x11/SDL_x11keyboard.c>) 的 `im_instantiate_handler`、`im_destroyed_handler`、`ic_destroyed_handler`、输入上下文创建/销毁与对应事件处理。指导已核其服务重建和窗口上下文恢复思路；执行者按自己的线程/窗口代际边界取舍，不能引入 SDL、GTK、Qt 等 GUI 框架作为 CJGUI 依赖。系统 IBus/Fcitx 自己的候选界面不是 CJGUI 内嵌后端。

## 必要旧问题：长值与组合态的实际对应

在同一普通包外消费者中，使用含中文和非 BMP 字符的长值，先公开写入再保持原焦点：End 后开始中文组字，检查预编辑可见、候选贴近当前 caret，提交后全文与 UTF-16 位置对应；Home、反向选择后替换、缩窄/增宽及鼠标定位都沿同一塑形视口。组合中 Escape 取消应恢复 accepted 内容，不能吞掉先前已提交文字。

在原型的两窗多区及打印预设/普通多行字段中，复用少量有区分力的链：同 owner 两区看到同一草稿；A/B owner 切换或绑定替换后旧组合不能落入新字段；组合期间公开改正文应按共同契约结算旧组合，随后无需重启或重新点击即可继续输入、Apply/Cancel。组合期间纯样式刷新、无关区域重排及被拒的结构候选不应破坏合法预编辑。只对影响到的路径补回归，旧不相关门沿身份复用。

## 新能力：输入服务与窗口生命周期接续

先以正常入口验证当前行为，缺口形成短 RED 后补到窄平台桥。服务在应用启动之后出现、已有服务退出后恢复、关闭一窗而另一窗继续、关闭后同名窗口重开，都需要明确 XIM/XIC 及回调的归属和撤销顺序。建立/销毁回调不能悬挂已释放窗口；迟到的旧组合不提交到新 binding；失败状态不能伪报就绪。无需每帧查询服务或无界重试。

无输入服务时普通英文、公开操作和正常退出仍可用；服务回来后应在同一进程、已有窗口恢复系统中文输入。恢复时同步真实焦点和当前候选位置，不重新创建业务 owner 或丢失草稿。只控制本线准确身份的输入服务，禁止杀用户或归属不明的桌面进程，也不修改用户持久输入法/锁屏设置。

若涉及共同契约，先确认已有实现与跨线责任，再最小回接共同源码；本阶段相关修复已获授权，无需逐符号审批。E 的两份 motion.cj、runner/manifest 及其集合待复核写集继续冻结；W 的共享传输认领以实时库为准。新源锁必须辨明实际编译来源，不能整树覆盖另一平台快照。普通局部故障自行归因；重大生命周期风险或反复低收益失败按 AGENTS 集中升级，不调用外部顾问。

## 同一最终候选的验收与交付

| 范围 | 所需证据 |
| --- | --- |
| 普通 SDK 消费 | 默认 create/build/run，包外含空格目录；源锁、ELF/native 与实际运行对应。应用没有私有输入法实现或强制重聚焦的补丁。 |
| 真实系统输入 | 实际 IBus/Fcitx 引擎的预编辑、候选、提交、取消；输入刺激、owner 全文/版本、选区和画面对应。XTest 是自动键入，不能写成实体键盘；自造组合事件只能作针对性反例。 |
| 多窗口共同操作 | 两窗及多 owner 的同焦点续写、组合外改、换绑、关闭/重开；脚本链与模型通过公开目录发现目标后实际操作分开留证。 |
| 服务恢复与释放 | 启动晚到、退出/恢复及窗口代际交错；旧目标/回调失效，新窗可输入，存活窗不受牵连；最终自有进程、socket/descriptor 与回调释放。 |
| 位置与普通成本 | 组合候选跟随长字段、窗口移动/缩放及必要滚动；保留根窗口/候选几何和画面。用短段空闲及接续观察 CPU/RSS/FD、无忙轮询/无增长、一次实际输入到读回端点，不预设硬件时延或重做所有动效矩阵。 |

私有 Xvfb 的真实系统输入、真实 Xorg 桌面及实体输入分别标记。隔离链完成后，若来宾桌面可用，按既有桌面授权用独立标题/临时数据做一次正常桌面消费与候选定位，保护用户实例；锁屏或环境限制如实保留，不改系统锁屏规则。Wayland、读屏、硬件 GPU 仍是后续差距，不能由本包替代。

遵守 [产物容量](../../AGENTS.md#artifact-space-budget)和[验证投入](../../AGENTS.md#verification-value)：每线新增保留默认 ≤10 GiB，宿主预计峰值后 ≥20 GiB，检查来宾余量；同一 cjpm target 串行，默认 jobs=2，避免重演多路编译 OOM。复用每个消费者的构建目录和已有工具；默认只保留当前候选、最近可用交付及必要 RED/GREEN 原件。证据采集有界，成功/失败/取消均清理自有临时实例，保留失败原件，不清其他线或用户数据。

在本页追加集中交付，记录 source_fix、sdk_inclusion、consumer_verification、旧资产复用/必要差异、实际系统服务、未验范围及空间账；更新 ACTIVE 的 L 当前段至 ≤600 字。开发者只提交 pending_review，回报指导后等待裁定。若已有实现已满足某项，以同源正常消费证明即可，不为增加改动量重写。

## 集中交付（2026-11-15，自验完成）

**source_fix。** Linux 窗口在各自的 X11 连接观察 XIM 服务发布，利用 Xlib 销毁回调撤销旧句柄，在事件泵恢复真实焦点。首个有效预编辑重发窗口内 spot，覆盖长字段坐标不变但 IBus 面板晚到的反例。Linux session 以实际声明的绑定代次提交已有共同组合事件，在 accepted 正文变化或绑定失效时结算旧组字。普通应用、共同仓颉 owner、共同渲染 ABI 和业务输入路径沿用前包。两项实修失败及先前候选的延迟面板反例保留原件。

**sdk_inclusion。** 特定 Linux 源锁 295 项，较已批准动效 SDK 只改 4 项，来宾校验交付清单 302 条。最终包 SHA-256 为 `a3ff1cd28cde81ae6fc0bc57a826ac63599c94bfb11ee799453305971655bcac`，包外默认原型 ELF `e35be171…`，打印预设 ELF `c9a1ee4b…`。[SDK 与构建身份](../../runtime/cjgui/platforms/linux/evidence/system-ime-20261115/README.md#交付身份)

**consumer_verification。** 同候选八项退出 0。长值组字、取消、反向替换和点击位置，样式/重排/拒绝期保留组合，同 owner 外改、A/B 换绑、服务晚到与重启、关闭重开和旧目标退出均已验。正常打印预设和手写多行都经过真实 ibus-libpinyin。执行模型通过公开目录自行发现目标并写入、Apply、读回；夹具负责原焦点 XTest。真实 Xorg :0 短链的应用、系统候选与公开 owner 对应。两段短空闲的 FD 为 13→13，单核 0.00% 和约 0.40%，一次确认键到读回约 35.19 ms。[原始记录和未验范围](../../runtime/cjgui/platforms/linux/evidence/system-ime-20261115/README.md#同一候选的实际消费)

IBus 1.5.34 的已有 GTK3 面板在下一次候选内容刷新应用窗口位置。实体键鼠、Fcitx5、Wayland、硬件 GPU、读屏和其他发行版仍留待验证。来宾清理本线临时目录约 1.004 GiB，余 34.48 GiB，47 份临时连接目录及私有 X11 socket 均归零。宿主退役约 163.1 MiB 临时实物，保留约 50 MiB SDK 与必需证据，余约 193 GiB。Xorg 用户会话仍在。[清理与复现](../../runtime/cjgui/platforms/linux/evidence/system-ime-20261115/README.md#采样清理与范围)

反馈 `ca6615307b314ebfaea1edfd665d1aae` 第 2 代，修复尝试 `c3484754821a4bbc82bcc90341057719`，提交 `fffb0257a9cd4d8b81083b5d80c2c28e`，提交事件 `635d9e130ea44305bc95d72f84910404`，执行时读回 `pending_review`。[反馈回执](../../runtime/cjgui/platforms/linux/evidence/system-ime-20261115/resources/feedback-receipt.json)

<a id="linux-ime-independent-review"></a>
## 指导独立复核与接续（2026-11-15）

本阶段已批准。issue `ca6615307b314ebfaea1edfd665d1aae` 读回 `completed`，review `43458fa3ea35403b8193497c3acc709a`，两次实修失败保留。上文 `635d9e13…` 是提交事件 ID；实际 submission 为 `fffb0257a9cd4d8b81083b5d80c2c28e`。

17 项冻结内容匹配，最终 SDK 在私有来宾中默认包外重建两个普通消费者，各 187 项框架输入一致。新的实际 ELF 通过面板晚到、候选定位、组合中外改/换绑、服务恢复/窗口退役和打印预设五条 IBus 链。执行者的 Xorg、多行及模型公开操作按原件身份核查，不冒充本次重复实跑。范围仍限 X11/IBus/软件来宾；实体键鼠、Fcitx5、Wayland、读屏及硬件 GPU 未验。[独立报告与原件](../../runtime/cjgui/platforms/linux/evidence/system-ime-20261115/independent-review/REVIEW.md)。

复核新增保留约 25.3 MiB；本线五份 descriptor、私有 :97 与自有进程全部释放，来宾实际回收约 318.1 MiB，宿主冗余输入约 5.0 MiB，余量分别约 34.5/186.5 GiB。未改生产源码、未提交/推送。下一整包为[图片资源与公开集合消费](2026-11-15-linux-image-collection-consumption.md)：接 Mac 新批准 r17 的正常 Linux 消费，沿已有图片域补 PNG/JPEG，不重复实现共同集合或 E 正在修的业务动作；原执行者收到指导下发后连续推进。

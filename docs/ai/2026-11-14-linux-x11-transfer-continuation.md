# CJGUI Linux L 线恢复：X11 文本交换与交付

2026-11-14，用户授权在本机新增一条 Linux 执行线程。首包从 r33 继续，在 openEuler aarch64 的 X11 会话交付外部应用之间的文本复制与拖放。用户或外部客户端修改同一业务目标之后，复制应取当前正文。文本拖入时，X11 请求与目标身份须贯穿到业务 owner 的裁定，来源端收到与裁定一致的唯一终态。继续使用仓颉共同核心、自绘 Vulkan 和窄平台桥。

<a id="continuous-delivery"></a>
## 持续交付与指导复核

2026-11-14，用户在指导线程 `01a1d9f3-99ae-73a1-9404-1f8acb0415ab` 明确授权后续循环。

> 可以，后续就是这样，他完成一阶段，就让他给你反馈，你复核完，然后继续给他安排任务，一直到追上mac 这边进度。能理解吗？

指导与执行线程均在 `local`。执行线程为 `01a1d9fb-bd4c-7872-8a2a-2c6cd6189521`。这条人类指令授权执行线程向上述指导线程提交阶段结果，也授权指导线程在复核后持续下发返工或下一完整阶段。需要核对消息权限时，用 `read_thread` 读取指导线程中的这条人类消息。

1. 执行者完成阶段实现、自验和证据保全，更新当前阶段交付与 ACTIVE 的 L 段，将反馈项提交 `pending_review`，通过 `send_message_to_thread` 向指导线程集中报告一次。报告交付入口、源码/二进制身份、正常消费与失败反例结果、遗留缺口、反馈 issue 和空间账。待指导复核期间保全候选与原件。
2. 指导收到报告后核查最终候选、关键源码/差异、原始证据和受影响的正常消费者。必要时补有区分力的独立验证，按反馈闭环记录复核结论。发现缺口就给出具体返工及验收，已通过范围复用其证据。通过后在同一执行线程下发下一完整阶段，推进必要旧问题和新框架能力。
3. 每次阶段接续，由指导按 [ACTIVE 的 E 段](../../runtime/cjgui/ACTIVE_DIRECTION.md)及其实际交付确认当时最新已验 macOS 基线，简记版本、对应能力和 Linux 剩余差异。按 [设计意图导航](../plans/DESIGN_INTENT_INDEX.md)与[框架验收](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md)覆盖组件/布局/样式与资源、文字与系统输入/无障碍、手写/生成/混合界面、共同数据与公开操作、多区域/多窗口生命周期、普通 SDK 消费与开发工具、性能及资源责任。任务顺序由实际依赖和交付收益决定，阶段完成后继续推进整体差距。
4. 追齐以 Linux 正常应用的已验行为、公共能力和可分发消费为依据，每项保留实际平台服务和运行环境证据。完成前重新核对当时 macOS 已验交付，列清对应能力与剩余差异。macOS 尚未验收的在途项保留其状态，Linux 的虚拟机运行数据按实际设备类型解释。影响追齐结论的缺口继续安排阶段或提交具体环境依赖。

本循环由指导负责推进与复核，用户可随时调整优先级。阶段内按 AGENTS 自主实施，需用户判断的实质范围变化或环境依赖集中说明。阶段交付与需要指导裁决的阻塞使用同一回报路径，常规进展留在执行线程。

## 从可复现基线开始

先读 [AGENTS](../../AGENTS.md)、[L 线当前状态](../../runtime/cjgui/ACTIVE_DIRECTION.md#linux-current)、[r33 封存与反例](../../runtime/cjgui/platforms/linux/evidence/ordinary-transfer-r33-20261023/README.md#guidance-seal-20261023)和 [Linux 应用工具](../../runtime/cjgui/platforms/linux/APPLICATION_TOOLS.md)。在同一 Parallels `openEuler 26.09 DevStation` 来宾复用已有工具链、X11 驱动和较小的源码闭包。启动后核实发行版与架构、接入通道、显示、Vulkan 设备类型、工具链版本、宿主/来宾可用空间。历史输入为仓颉 1.1.3 aarch64、X11/Vulkan llvmpipe，按本次实测记录。核对 r33 包、构建回执和实际共同源差异，保留旧输入与失败原件。用已有正常入口先取建窗、外部读和正常退出的基线。

保留来宾已配置的 8 vCPU、16 GiB。构建从 `--jobs 2` 起步，串行复用单个 L 线私有构建输出。比较构建前、构建中、闲置后的宿主内存压力、swap 变化和 CPU 负载，据实调整并行度或错开其他重编高峰。按 [容量规则](../../AGENTS.md#artifact-space-budget)计量来宾虚拟磁盘增长及峰值，默认新增保留 ≤10 GiB、峰后宿主可用 ≥20 GiB。使用私有显示会话、测试数据和 descriptor 复用自有实例。完成后按身份清理本轮临时副本与进程，保留失败复现材料及空间账。

## 实施边界

- 复用 `examples/generated_panel_consumer` 的手写/生成混合窗口、文本与 PNG 目标，沿 `composable_ui_window.cj`、`runtime_renderer_session.cj`、`shared_operation_core` 和 Linux `cjgui_linux_{window,session,aux}.c` 核对提交、accepted 声明、事件身份及已存在的公开回执链。先定位 r33 的正文已提交但 source offer 仍陈旧出在哪一层。参考 [共同源码入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)及本机 Zed/GPUI、SDL 的 X11 剪贴板和拖放源码，对照请求相关性、所有权和失败回收机制。参考代码只读，依赖维持系统 API。
- L 线写集集中在 Linux 适配、复现驱动及其独占交付。默认用私有输入清单和输出做差分。Windows 导出脚本读取 `platforms/linux/framework-sources.txt`，把它与共同核心、ABI 头、共享示例和 SDK 都按共享写集处理。若定位到共同缺陷，保留可区分反例、影响和最小补丁建议，协调一个实现责任方，同时继续独立的 Linux 工作。用现有构建回执记录精确源码与安装物，保护其他执行线脏改动和旧实例。
- 消费方按 `cjgui-app-dev` 识别真实依赖。开工查本机 `~/.cjgui/feedback`，核对已有问题和活跃写集。根据 [v8 反馈闭环](../../runtime/cjgui/skills/cjgui-app-dev/references/feedback-workflow.md)查重，实修前按实际线程身份认领，保留失败与修复证据，提交待独立复核。

<a id="common-transfer-seam"></a>
### 共同文本接缝的实现归属

2026-11-14 指导核对了当前源码。`dataTransferBindingsFor` 仅为 PNG 目标采样 owner 版本，`applyDataTransfer` 的文本分支未传已有的 bindingEpoch、expectedOwnerVersion、nativeEventId，`beginTransferReceipt` 将格式固定为 `image/png`。分发层已有 `transferResult` 和 `owner_result_unavailable`，可沿该链返回业务裁定。当前统一库的活动及待复核 scope 没有覆盖 `composable_ui_window.cj`、`runtime_renderer_session.cj`，两文件已有未提交改动须保全。CodeGraph 未覆盖相关仓颉符号，CodeLattice impact 返回项目路由歧义，本次依据源码调用、现有测试和认领范围作判断。

本包由 L 承担上述共同接缝与 Linux 完成桥的实现责任。先以实际线程身份认领必要的文件，再从当前内容最小回接；本段明确实现责任，实际并行冲突仍按反馈库检查结果协调。复用已有事件、owner 结果和回执类型，按以下范围落实。

- 文本分发携带接受场景中的目标绑定、捕获时的 owner 版本和 native eventId，回执使用实际接受格式。旧 provider 的默认 `dataTransferOwnerVersion() == -1` 有明确兼容语义；版本守卫与实际 owner 写入共同验证。正常消费者返回真实 `transferResult`，记录版本前后和拒绝原因。
- Linux 完成桥使用窗口会话与请求身份匹配等待中的 Xdnd，请求冻结信息从捕获到 owner 裁定持续对应。成功由 owner 的接受结果触发，公开回执继续区分 owner 已接受与场景已接受。`didApply` 而无 owner 结果的旧路径继续可见为 `owner_result_unavailable`。
- 实际 terminal 路径覆盖 owner 接受/拒绝、过期绑定、收据容量拒绝、超时、关闭和重复回调。已拒绝或退役的事件在 owner 写入前退出，迟到的 A 只能结算 A，B 的有效回应仍可完成。各路径的源端终态恰好一次，完成后释放本请求持有的资源。
- 新 native 完成入口采用 Linux 条件声明和实现，维护其他平台的 ABI 与旧 provider 调用兼容。必要的公共签名或头文件增量按同一修复认领并检查实际调用方。验收复用现有 transfer receipt lifecycle、stale binding 与 PNG 正常链，补本次文本回归和真实 X11 对端，再按影响范围完成构建检查。

私有源码清单已经把构建推进到链接，后续补 `observed_reduce_motion`、`choose_directory` 和 `copy_to_pasteboard` 的 Linux 接入。逐个按真实调用约定处理，前者采用“是否取得观测”的返回约定，后两者采用 renderer status；不可用时给出可识别结果，正常文本复制继续使用实际 X11 数据交换。目录选择与系统减少动态的完整能力仍按实际实现列入后续追齐差距。本包继续完成原首包交付。

## 同一候选的交付验收

1. 旧反例按生产入口验证。外部粘贴写到目标并被接受后，按 `Ctrl+C`，用独立 X11 对端读回复制字节，逐字节与当前目标正文比对；公开读回、窗口显示和正文版本一致。保留旧字节与修正后的原始输出。
2. 受控 Xdnd 对端覆盖 A 超时、B 已开始、A 回应迟到的重叠顺序。A 迟到时 B 保持等待，B 的有效回应到达后才完成写入。覆盖投递后 owner 接受与拒绝，以及请求在途时目标换绑或移除。按请求核对目标、正文版本、源端 `XdndFinished` 和公开回执，终态恰好一次。被拒或退役的请求须保持原正文和后续绑定的状态。
3. 用现有 `linux_application.py` 做可搬运预览包，从干净目录走一次正常连续链，启动自绘窗口 → X11 输入及文本收发 → 公开客户端读写同一目标 → 人继续操作 → 正常关闭。涉及共享传输路径时补一条既有 PNG 正常链，PNG 的 owner 终态与资源租约按实际证据保留其边界。记录最终包/EXE/输入身份、实际 X11 会话和渲染设备、宿主与来宾资源量。首包证据范围为此 aarch64 X11 来宾。

结果写入 Linux 证据目录，替换 ACTIVE 的 L 段。独立复核据最终候选与原始结果判定通过范围。

## r34 独立收口与接续（2026-11-14）

反馈 `588469d4593c4d4cb5fc8965614e3a27` 的提交 `ca91685cd08346dfb2b15e59e538cfac` 已批准，review `e29cf39eec4e475cb7189e5fc9321f5e`，统一库读回 completed。指导核对冻结源/包身份，并在独立 Xvfb `:97` 上重跑最终 ELF `172131d2…` 的正常连续链；当前复制、迟到请求隔离、业务拒绝/版本/换绑、PNG及正常关闭均符合原件。见[独立复核与空间账](../../runtime/cjgui/platforms/linux/evidence/x11-transfer-r34-20261114/independent-review/REVIEW.md)。本结论保留报告中的平台、输入和资源租约边界。

默认源码清单问题另记 `42f2c360328a446ca34bb79dcc7ec346`，已纳入[下一整包：Linux SDK 与混合工作区](2026-11-14-linux-sdk-mixed-workspace.md)。同一执行线程继续，无需重复报告同义收口。上一交付和失败原件保留。

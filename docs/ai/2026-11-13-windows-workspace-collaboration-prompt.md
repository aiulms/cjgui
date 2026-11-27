# Windows 多文档、多区域与多窗口协作：原执行线程接续提示词

准备日期：2026-11-13。交给原 Windows 执行 AI 连续完成。本文包含实施范围和验收，无需再开执行卡；指导线程此次只准备提示词，不启动构建、设备操作或其他执行线。

## 1. 本阶段要交付什么

在已独立验收的 Windows 文档工作台之上，交付普通开发者能从 SDK 建项、原生构建和运行的**多窗口工作区消费者**：至少两个文档、两个同时存活的 Windows 原生顶层窗口、多个可明确寻址的区域。共享同一文档的视图引用同一正文/版本/历史/文件绑定；不同文档、窗口和区域的编辑目标不混淆。人通过窗口操作，原执行 AI 通过随包公开客户端接续，运行时可以定向修改一个生成区域。

本阶段增加的框架能力是：**多视图状态归属、Windows 多窗口宿主与生命周期、同版公开目标路由、可分发的工作区消费入口**。文档工作台是正常消费者，不把它的功能丰富度当框架完整度。沿用仓颉核心、自绘/GPU、窄平台桥、共同信息单一定义；手写/生成/混合界面与人和 AI 的同等数据权均保留。

实施顺序为：核依赖与接入共同能力 → 多文档/多区域状态 → 真机双窗及生命周期 → 定向公开操作与运行时结构更新 → 同一候选整合验收、SDK 和文档交付。作为一个完整阶段自主推进，不按文件、补丁逐次请示。

## 2. 开工上下文与已验基线

仓库 `/Users/jiangxuanyang/Desktop/cangjie`。先读 [AGENTS](../../AGENTS.md)、[ACTIVE 的 W 当前段](../../runtime/cjgui/ACTIVE_DIRECTION.md)、本文及 [preview7 最终复核](../../work/windows-document-workbench-20261113/REPORT.md#preview7-final-approval)。按需读[设计意图导航](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)、[共同状态/生成契约](../core/AI_NATIVE_UI_SEMANTICS.md)和[验收标准](../core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md)，不通读所有历史阶段。

保留基线：

- SDK `cjgui-windows-dev-preview 20261113.preview7`，manifest `5c5b9efea2195d82c64baeea3f97a810459df893892c79d1308fa8de719e8019`；文档 EXE `64fac0702ed45aef8e9d854e4e065e11cf987840c2d073e239d5a8977785288b`。
- 包外应用 `D:\cjgui\验收 20261113\应用 文档工作台`；既有手写、混合应用和 preview7 关键 RED/GREEN 原件保留。
- 六项反馈 `c0a4af6e`、`7d1b3868`、`6daae4f3`、`e834605a`、`e196556e`、`a77d1554` 均已独立 completed；页脚 `3693d63e` 保持 completed。旧补证任务已经结束。
- Windows 真机、Tailscale、桌面桥、PowerShell 7、MinGW、全局仓颉 1.1.5 沿用；Mac 工具链基线 1.1.3。框架/应用/输出放 `D:\cjgui` 下，工具链保持既有独立目录；不重新安装、不引入虚拟机、不为本阶段升级编译器。

先检查脏工作区和实际运行实例，保护其他执行线、用户数据与旧窗口。使用当前合适 checkout，不 reset/stash/切换分支，不自行 stage/commit/push。

## 3. 最新技能和统一反馈必须接入实际流程

### 3.1 技能与 SDK 分开识别

原宿主重新加载实际 `cjgui-app-dev`，已有应用先 identify，核参考源码、编译输入/native 和运行 EXE；新应用先用明确候选 SDK 建项，再 identify。语言问题按宿主现有 `cangjie-coding` 处理。

指导准备时核得：本机 Codex/agents 链接指向仓库维护源，技能为 v9，入口 SHA `e62b5cca…`。入口、`capabilities.md`、`layout-theme.md`、`visual-review.md`、`feedback-workflow.md`、`lookup.py` 和 `visual-checks.json` 与 preview7 对应文件相同。**这不是未来内容不变的保证，也不证明 DSH 正在加载正确副本。** 开工核原宿主实际加载路径、包内内容和相关更新；不能只比较版本号，也不要因“技能最新”自动升级整树 SDK。

使用同版 lookup 分别查询文档 workspace、目标路由、窗口、生成区域、工作会话。查无结果时换精确符号并核包内文件：区分共同源已实现、当前包未收入、平台未接通和真正机制缺失。布局与显示审查使用当前 `scroll-layout.space/viewport/reach` 等适用检查，不把短内容留白或相似截图直接归因于内核。

### 3.2 反馈区开工核对

权威反馈根沿用 Mac `/Users/jiangxuanyang/.cjgui/feedback`。先 `list --app /Users/jiangxuanyang/Desktop/cangjie/runtime/cjgui --compact`，再跨项目按“多窗口”“多区域”“目标”“选区”等查重；对相关项逐条 `show` 最新观察、修复史、状态和 scope。Windows 本机空库不代表没有问题，不按阶段新建孤立库，不把 SQLite 放网络共享盘或复制覆盖两端数据库。

本提示词准备时的相关信息如下，开工以工具当前记录为准：

| 反馈 | 当前事实与本阶段用途 |
| --- | --- |
| preview7 六项 + `3693d63e` | 已完成，复用适用证据；新版本只回归实际受影响处，有新反例才按流程追加/重开。 |
| `4223fcf0d22f466d8beb86dada8c45d5` | prototype-host 多窗口/多区域公开生成契约已 completed；读取其 he3 接入与独立复核，不把 Mac 通过直接标为 Windows 通过。 |
| `095756cbabf74fa18323a088bc175ddd` | 布局余量指引 pending_review，技能线所有；读取并用于各窗/区域的空间判断，不抢写技能或替它审批。 |
| `91a78cab497a49f6af28793d46503cb5` | 能力检索改进 pending_review，技能线所有；按需求拆机制、核实际包，避免把漏接当缺能力。 |
| `76e50e6584fa464484531b372aaaa595` | 共享 ACTIVE 整文件冻结造成无关漂移的观察；提交仅冻结本线必要源码和固定证据，ACTIVE/可变报告放在 scope 外，必要状态取本线段落快照。 |
| `a9c7b065f3a94938bb70f2e668a72094`、`075d1383c8554a5488e9e85b52f61201` | Mac 线已认领文字诊断、派生节点 ID 工作，涉及 `composable_ui_window.cj`、`runtime_renderer_session.cj`、header、grid 等共同写集；先核实际 scope，不覆盖在途改动，也不因超时提示抢占。 |
| `251a9f1ad06b44ecbe7f65155c982f64` | H 线已认领目标接缝/模板兼容补交。借鉴旧 target 拒绝和可选接入的反例，不修改 H 模板、不引入新必需函数破坏旧消费者。 |

`legacy_status_unreviewed` 或历史导入的 unclaimed 不能解读为旧功能重新失效。混合首屏提示 `fc30e764`、连续动效 `190f62af` 等不作为本阶段新任务。

新发现影响本阶段交付的障碍，先保存事实和原件、查重，实修前用实际宿主/线程 actor 原子认领。原 DSH actor 只有确属同一线程才沿用。已明确范围内自主修复；同一修复/写集一个实现责任方，重叠时协调该部分，独立工作继续。最终只提交 pending_review，不自审。

## 4. 先复用共同实现，再补 Windows 接入

### 4.1 已核入口与包内缺口

| 复用资产 | 本阶段如何使用 |
| --- | --- |
| `runtime/cjgui/shared_operation_core/src/shared_text_document{,_workspace,_file}.cj` | 复用正文、版本、历史、文件绑定、CAS、生命周期授权；不为每个窗口复制可独立写入的文档 owner。 |
| `runtime/cjgui/src/composable_ui_generated_region.cj`、`composable_ui_generated_workspace.cj`、`composable_ui_ui_document_workspace.cj`、`composable_ui_work_session.cj` | 复用生成区域、工作区容器、结构文档与有界会话保存；结构文档与正文文档职责分开，避免两套正文权威。 |
| `shared_operation_contract.cj` / `shared_operation_transport.cj` 的 `CjguiSharedOperationTargetedGeneratedUiProvider`、`targetedResolve`、`enableTargetedGeneratedUiProvider` | 接通公开发现与完整定向操作；保留单目标旧入口兼容，目标失效不得回退到前台或第一个活窗口。 |
| `shared_operation_core/cjgui_document_client.py`、`cjgui_generated_client.py`、`client.py` | 随新包提供实际可用入口，复用当前 TCP/ACL 与应用 descriptor；不用私有临时目录驱动代替公开客户端。 |
| `examples/prototype_host_app/src/prototype_workspace{,_targets,_session,_multiwindow}.cj` 等 | 复用声明、共享 owner、目标代次、退役、会话与关闭/重开编排。`PrototypeWorkspaceTargetProvider` 是消费者实现，不冒充现成框架公共类；需要的通用能力接到共同层或公开模板。 |
| `src/macos_application_host.cj`、`composable_ui_window.cj`、`runtime_renderer_session.cj` 与 Windows native | 对照已验多窗协调、accepted 就绪、延后重开、窗口代次和逐窗回收；Mac 宿主含平台责任，不能照搬名字或把声明存在当 Windows 已支持。 |
| Windows `scripts/{export_windows_sdk.py,create_app.ps1,build_app.ps1,run_app.ps1}`、`native-backports.json` 和现有模板 | 复用导出、staged codegen、缓存、建项、运行回执与桌面驱动；只补必要多窗采集和打包输入。 |

指导已核到：preview7 **没有** `CjguiSharedOperationTargetedGeneratedUiProvider` / `targetedResolve` / `enableTargetedGeneratedUiProvider`，也没有 `composable_ui_generated_workspace.cj` 和 `composable_ui_work_session.cj`；这些在 he3 和当前共同源存在。窗口 projection target 接口已在 preview7 存在。由此先做依赖闭包接入，不宣称从零实现所有机制。

参考冻结 he3：`work/prototype-host-workspace-20261110/sdk-section11-he3-locked/framework/cjgui`。preview7 与 he3 的既有 89 同/7 差比较仅覆盖当时 96 个 `.cj` 交集，**没有证明新增模块齐全**；上述缺失文件必须纳入本轮构建输入。以 he3 已验契约为起点，结合主树必要且可核的修正，明确源版本/逐文件来源及窄回接；不整树覆盖，不盲取 E 线在途源码。Windows 导出当前借用的源清单只是消费子集，按本次依赖闭包扩展 Windows 输入，不据此恢复 Linux 执行线。

允许为本目标新增通用视图上下文、宿主接口或兼容可选 facet，明确实验稳定性和实际消费者；不复制 transport/协议解析器，不把新 Windows 私有协议留作长期核心。现有 API 足够时优先组合，公共接口有变化就做签名、旧消费者与声明检查。

### 4.2 视图状态是本阶段必须解决的共同问题

当前 `CjguiTextDocumentWorkspace` 只有一组 `selectedDocumentIdValue/selectionStartValue/selectionEndValue`，`selection()` 表达当前选择；preview7 模板在打开/切换后聚焦正文并置尾。这些不能直接充当所有窗口/区域各自的视图状态。

明确区分：

- 文档 owner：正文、文档版本、撤销/重做、dirty 与保存基线。相同 documentId 的所有投影共用它。
- 视图上下文：所属窗口/区域、绑定文档、焦点、选区及其文档版本、滚动/阅读位置。切换一个视图不改另一个视图的绑定；后台刷新不抢系统焦点。
- 目标生命周期：应用实例、窗口生命周期、区域绑定及其代次；不能只凭相同标题、resource 数字或文档版本判断旧请求仍有效。

先复用既有节点/文本会话/target 身份机制，不平行造一套状态机。必要时在共同层补兼容的视图上下文，原单视图入口继续有效；正文 owner 仍唯一。首次打开允许清楚的初始光标策略，往返切换应保留仍有效的位置，不能每次刷新一律置尾。外部正文变化按现有坐标契约重定位或明确失效，不能拿旧范围写到另一文档。

### 4.3 平台差异与参考

先核两个 Windows renderer 会话、HWND、输入/命令队列、唤醒、DPI 和资源的实际责任；复用已有会话数组与窗口桥，不预设必须重造线程模型。通用宿主负责公平推进、共享 owner 调度和关闭编排，Windows 桥负责相应系统调用。关闭一个窗口不能结束另一个窗口的消息处理；回调中的新开/重开不得造成未处理的重入。

出现线程、事件、焦点或回收机制疑难时，按[本地参考导航](../plans/DESIGN_INTENT_INDEX.md#本地开源实现参考)核对应实现和测试。已核可用只读入口包括本地 Zed `crates/gpui_windows/src/window.rs`、SDL `src/video/windows/SDL_windowsevents.c` / `SDL_windowswindow.c`；根在 `/Users/jiangxuanyang/Desktop/仓颉GUI 开发工具仓库` 的对应 checkout。只借鉴实现思路，不引入这些框架为构建、测试、运行依赖，不自动咨询外部模型。

## 5. 一个正常工作区消费者完成整条链

建议在现有 Windows 建项体系加入 `workspace-workbench` 模板（目录 `templates/workspace_workbench`），复用 `document-workbench` 及既有混合消费资产，保持原模板可用。名称可按现有规范调整，不另造一套建项工具。

最小正常场景：

- 同一应用进程中两个真实顶层窗口；至少 A/B 两个独立文档。主窗至少两个同时存活、公开可区分的区域，另一窗显示并可编辑其中一个共享文档。至少两个可独立寻址的生成区域，保留手写导航/动作作为混合界面。区域可复用文档相关字段或已有业务 owner，不为凑场景引入复杂业务。
- A/B 有可辨识正文和独立文件；复用既有长正文夹具验证视口。同文档跨窗通过共享 documentId 接视图，不各自重新读磁盘创建互不知情的 owner。至少一次在两窗交替编辑同一文档，再让其中一个视图切到 B，证明共享与隔离均成立。
- 界面清楚显示窗口/区域所绑定的文档、dirty/只读/冲突及必要状态；各窗按实际客户区分配正文余量，窄窗下必要动作可达。实现细节和长调试信息放诊断，不塞入日常操作流程。
- 保存进入原文件绑定；关闭视图、关闭窗口、关闭文档分别处理。关闭仍有其他视图引用的窗口不销毁共享文档；最后引用或显式关闭文档时按应用保存/放弃/取消策略处理。一个对象取消关闭不得让其他窗口进入半释放状态。
- 会话持久化复用共同 work-session 能力，保存必要的文档关系、窗口/区域绑定与视图恢复信息；恢复的是逻辑工作区，新运行产生新的活目标身份。未保存正文继续走既有文档策略，不另写一份会话文本镜像或扩展自动恢复产品。

## 6. 公开定向协作与运行时更新

公开客户端能发现实际存活的窗口/区域，读到对应文档/owner、能力、结构与相关版本，然后显式指定目标读取或修改。完整定向链包括 fields/instances/snapshot/changes 及已发布的动作，不能仅 `capabilities/structure` 定向正确而数据操作仍落到“当前区域”。具体命令、签名和拒绝 reason 使用实际同版契约，不发明 API。

正文 CAS 使用文档身份与版本；结构提交使用目标身份和结构版本；选区引用标明视图作用范围和坐标单位。旧目标在关闭、重开或换绑后必须失效，即使新目标恰好有相同版本值也不能命中；未知/退役目标不得替换成当前焦点对象。读取目标不隐式改变人的文档绑定、焦点或选区。

在一个指定生成区域运行时新增/重排已有受限组件或绑定字段，无需重编译、重启窗口；候选失败保留旧 accepted 结构和业务状态。稳定身份重排保留仍有效草稿/焦点；换绑、移除、只读或组字交错使用共同失效/拒绝策略，旧输入不能投给新对象。

区分两种“非目标”：**不同 owner 的区域数据与结构均不得被误改；同一 owner 的其他投影应反映已接受业务变化，但其结构、绑定与局部视图状态不应被无关改写。** 不把正常共享投影更新误判为串写；共同 aggregate/context 版本的推进与非目标文档自身版本分别核对。

原执行 AI 亲自通过同一随包公开入口完成一次发现→选择目标→读能力→提交受限结构/业务操作→读取结果，并与窗口输入接续。固定脚本回归与真实模型操作分别记录；这不要求另开模型或外部咨询。接口调用成功、候选接受、窗口实际显示分别取证。

## 7. 按依赖顺序实施与最小验收矩阵

先做能区分责任的小反例，再合并到一个最终候选的正常连续操作；下面是本阶段必要范围，不为每行另跑完整构建/整套验收。

| 验收 | 可区分的实际结果 |
| --- | --- |
| A/B 文档及多视图 | 两窗交替编辑 A 后全文/版本一致；一视图切到 B 后输入只改 B；切回保留有效光标/滚动。外部改 A 后原焦点可直接续输，不额外点击、重投或延迟掩盖问题。 |
| 选择与输入边界 | 在受影响多视图链中合并一次键盘/拖选替换、一个非 BMP 字符及系统拼音提交/取消；切窗/换绑后文字归属正确，旧组合输入不串到新对象。沿用已验证驱动，说明注入、系统 IME 各自证据范围。 |
| 目标路由 | 发现至少两个活区域并分别读/写；不同 owner 保持隔离，同 owner 投影按预期同步；正文旧 CAS 拒绝，值和版本不额外前进。 |
| 定向生成 | 在选定区域提交真实结构变更，人继续编辑且公开读回一致；另一区域结构保持。一次过期结构提交和一次非法/越权绑定拒绝，旧结构及业务不受部分破坏。 |
| 退役身份 | 保留旧 target，关闭/重开一个窗或换绑该区域后重放；构造新旧相关版本相同的情况仍拒旧 target，兄弟窗/区域继续可用。 |
| 生命周期与持久化 | 关闭一个窗，另一窗继续输入/外部操作；重开取得新身份。最后窗口脏文档取消关闭可继续编辑；保存退出→重启后文件字节与逻辑工作区恢复一致。合并一次外部文件修改冲突验证，不覆盖磁盘。 |
| 布局与可观察性 | 两窗不同尺寸、一个窄窗仍可阅读/滚动/到达必要动作，后台刷新不抢焦点。实际看图完成适用显示审查；owner、目标、accepted 场景/状态与画面对应。 |
| 资源与普通负载 | 一次连续编辑/滚动/定向更新与关闭重开中，记录一窗→双窗→关闭一窗→重开→退出的 WS/Private、句柄/线程及可得会话资源。验证关闭只回收自有对象、无持续累积、空闲窗不阻塞活跃窗；记录端点明确的响应/处理耗时和未量到的屏幕延迟。 |

优先先跑共同层的文档/视图及目标失效反例，再跑 Windows 受影响 bridge/宿主路径；必要检查遵循 AGENTS 的 runtime/native/脚本要求。图分析用于影响范围，不当运行证明。共同改动对 Mac 有影响时做该边界的针对性兼容验证，协调 E 写集；不把 H/Linux 全平台重跑作为 Windows 普通交付门。

旧 preview7 性能与单窗绿线按其身份引用，不能充作新候选通过。不要预设毫秒通过口号；检查多窗调度是否造成饥饿、每轮无必要全文复制或无界资源增长，实测显著退化时再做能改变结论的定位。`elapsed_ms` 仍是会话寿命，不是关闭耗时。

## 8. SDK、普通消费和证据交付

交付新的开发预览版本，保留 preview7 原身份。导出器须收入实际需要的共同模块、依赖与公开客户端，记录来源/窄 backport、manifest 与 API 边界，缓存按真实编译输入失效；不要只把主树代码放到包外临时目录编译成功。

在 `D:\cjgui` 下创建/保留含中文和空格的包外工作区应用，用 ASCII `-WorkRoot` 和一份可复用构建根。普通开发者只拿新 SDK、已列工具链和应用即可建项/运行/使用公开客户端；公开说明不依赖本仓库 work/tmp 或私有辅助脚本。更新 create/build/run、模板 README、包 README/DEVELOPER_GUIDE/SUPPORT，说明技能 Python、GUI 运行依赖的区别。原手写/混合/单窗模板仅做受改动影响的兼容验证，不为发布形式重跑无关旧矩阵。

默认集中到 `work/windows-workspace-collaboration-<实际开工日>/REPORT.md` 与必要 evidence；只维护这一份阶段报告，不逐轮另造台账。最终提供：

1. 新增可复用能力、源责任位置、复用/窄接入与未收入部分；公共 API 的稳定性与普通消费方式。
2. SDK manifest、源/回接身份、最终 EXE、应用 pin、实际构建根及每次关键运行身份；双窗属于同一正常进程的证据。
3. 原始输入/选区/目标请求响应、完整 owner/client 字节读回与独立预期、保存文件、必要画面、关闭/重开回执；每份证据绑定实际候选，不混用旧轮。
4. 技能实际来源、反馈 issue/attempt/submission 状态、显示审查收据、明确剩余边界与性能测量端点。
5. 空间账和自有实例/端点收尾。只替换 ACTIVE 的 W 当前段，≤600字；不改 E/H 当前摘要。

相关实现汇合、原件归档后再冻结源码和证据、提交 pending_review；不把整个阶段根、构建目录或共享 ACTIVE 冻结进 scope。冻结后继续改源码须按工具撤回并验证实际影响，不改历史通过原件。旧唯一 RED/GREEN 和仍在用交付保留。

## 9. 执行边界、容量与终点

遵守 [共同实现](../../AGENTS.md#shared-implementation)、[验证投入](../../AGENTS.md#verification-value)和[产物容量规则](../../AGENTS.md#artifact-space-budget)：开工及大写盘前核 Mac、Windows C/D 空间；默认本线新增保留≤10GiB，峰值后至少余20GiB。一个消费者一个复用构建根，完整包默认保留当前候选与最近可用交付；不逐轮复制整套源码/target，不为验收制造 GiB 夹具。修改会反复造目录的驱动时落实成功/失败/取消收尾，删除前核准确归属和进程已退出。原件先归档，再回收本轮无用临时件；不清理用户、其他任务或归属不明文件。

保留窗口工具已有桌面授权，不每批索要确认；用户接手或暂停时停止前台操作。键盘注入先证实际送达，避免复发扫描码/EXTENDED、DPI helper 的旧问题。只清理自己的进程、descriptor/socket 和临时目录，不批量关闭用户实例。

本阶段不扩展远程多人编辑/CRDT、通用停靠系统、任意多进程同时保存矩阵、GiB/富文本、安装器/签名、完整读屏/多DPI/第三方IME、粒子动效或其他平台移植。未验边界如实保留。系统性状态归属、FFI/线程/GPU 生命周期风险无法形成安全方案，或反复低收益失败时按 AGENTS 集中向指导升级；只暂停相关部分，不自行调用外部顾问或开启新线程。

**终点：普通开发者拿新 Windows SDK，能运行一个真正共享 owner、目标明确、可正常关闭恢复的双窗多区域工作区；人和 AI 通过同版公开能力接续编辑与生成，旧目标/过期请求不能串写，证据与最终身份一致。** 完成实现、自验、文档和反馈提交后一次集中交付，不用测试数量代替能力，不宣称 Windows 已全量追平 Mac。

<a id="preview8-continuation"></a>
## 10. preview8 指导验收后的原阶段接续（2026-11-13）

**本节是给原执行 AI 的完整接续指令，继续本阶段，不另开下一阶段。** preview8 的双窗宿主、共享文档、定向区域及正常退出基础保留；目前还不满足阶段终点。复核依据见[阶段报告 §8](../../work/windows-workspace-collaboration-20261113/REPORT.md#guidance-review-preview8)，源码快照、真机原件及逐项边界见[指导证据](../../work/windows-workspace-collaboration-review-20261113/findings.json)。指导没有修改产品源码、重建或重跑 GUI；除跨运行 token 重复已有日志实证，下面的错误路径来自同版源码，需要执行者保留最小运行反例后修复。

### 10.1 接续与反馈入口

重读当前宿主实际加载的 `cjgui-app-dev` 及其反馈闭环，核本阶段 app→SDK→构建→运行身份。preview8 为 `b0582fdf…` / EXE `44a011ef…`，保持只读；修改汇合后导出一个新候选，不原位换包。技能更新与 SDK 升级分别识别，不自动整树同步或升级编译器。

先 `list/show` 下列四项，用原线程真实 actor 原子认领窄写集，读原观察和本节方案；它们是新观察，尚无修复 attempt/submission。不得冒用指导身份、自审，或把整个 work 根/ACTIVE 纳入冻结。

| 问题 | issue |
| --- | --- |
| 视图隔离与真实接线 | `441a24488fdb46e8990f06ac61681490` |
| 跨运行目标身份 | `966e76fd982240d5952088943dc854dc` |
| 非默认工作区恢复 | `b0096b7fdcdd4229a1f9f768219d9173` |
| 最后脏窗口放弃关闭 | `a04fcb37a38040ba85aeed147a00847a` |

已完成的 preview7 六项和 `3693d63e` 不重开。`89c4521f` 的两类 token 字符/长度约束、`66650b90` 的 targeted-only/legacy 可见性观察继续保留；当前显式 legacy 接线可以沿用，不为本次返工扩大到 transport 重写。workaround 不等于框架问题已修，收尾准确区分 `pending/not_started` 与有依据的 `not_needed`。

可参考已完成的 H 反馈 `251a9f1a` 中“旧运行 target→新 descriptor 同版本拒绝、新 target 正控”原件和共同 `prototype_workspace_targets.cj`；原型 `4223fcf0` 的既有定向能力也按原范围复用，不重开总括问题。先核依赖和活动写集，按共同实现规则接入，不复制平台整树，也不把其他平台通过当 Windows 通过。

### 10.2 修复顺序与具体方案

1. **让视图上下文接到真实来源。** 当前两个 view 都 `setFocused(true)`，`recordSelection` 不带来源窗口却遍历写所有同文档 focused view；`view.bind()` 的失败也被忽略。沿实际事件传递 window/view、document 与 binding generation，只更新来源视图。复用已有 native 光标/滚动状态，明确唯一的局部状态来源和快照/恢复边界，不能再维护一个未被消费的镜像。关闭文档/窗口、换绑和重开要退休相应旧 view；新 controller 从 1 计数不能撞上 registry 的旧代次。正文版本变化应重定位或明确使范围失效，实际滚动/恢复必须接通；保持 legacy 单视图接口与正文 owner 不变。
2. **补应用运行身份。** 两次不同 PID 的最终 run 都发布 `win-main-1`、`win-second-2`，区域 token 也从相同数值重建。沿共同注册/身份机制为每次应用运行分配新的 incarnation，再派生窗口与区域 token；不要仅靠标题、PID、重置计数或文档版本。满足现有两类 grammar 与长度限制。对新 descriptor 重放旧 target 必须拒绝，不能靠旧连接已销毁来判过；新 target 同版本提交为正控。
3. **恢复非默认逻辑工作区。** `addWindow(initiallyOpen:false)` 必须真的影响建窗；`active=B` 要解析成 B；DOC 的 opened/path/title 不能只写不读。按已有 work-session 实现补齐有用字段的校验、文档关系和必要视图位置。区分用户主动关窗与应用退出销毁，不让最后两次退役回写把有效布局都变成 `open=0` 后默认重建双窗。内容身份已变化时位置失效须具名回退，不能恢复旧运行 resource/token 或另存正文副本。用 B/A 或明确只开一窗、关闭一文档等非默认状态验，不能再只用 A/A 证明恢复。
4. **消费一次有效的放弃关闭决定。** 当前 discard 只改提示，dirty 不变，下一次 `requestCloseFromApplication()` 再进入同一提示。复用既有关闭协议，让确认作用于明确的文档/版本与本次关闭；不伪造 clean、不写盘、不永久绕过后来的新输入。取消保留原状态，保存失败不得关闭；放弃后安全释放自有窗口并正常退出，重新打开读到原保存字节。

这些是宿主/公开模板的局部接线与生命周期问题，由当前执行者按既有契约完成。根因明确后合并必要测试与构建，不逐补丁重跑整包；若实际发现公共契约/线程资源方案不明，再按 AGENTS 集中升级，不猜改共同核心。

### 10.3 一次合并验收与必要补证

保留 preview8 原件，先用短反例核四项错误路径；修复汇合后在一个新候选、一个复用构建根完成正常工作区链。允许为保存/放弃/恢复开必要的独立 run，名称和 EXE 身份明确，不以重投、额外聚焦或延迟刷绿。

- 两窗绑定 A，分别设置不同选区/阅读位置；只改一窗选区，另一窗局部状态保持。两窗交替编辑 A，再让一窗切 B 并回 A；外部改 A 后原焦点直接续输，正文/版本与独立预期一致。合并受影响的非 BMP、键盘/拖选，以及本阶段原已要求的系统拼音提交/取消；切窗/换绑时组合输入不得串到新对象。系统 IME 与 Unicode 注入分开记录。
- 通过随包公开入口保全目标发现、对应 fields/instances/snapshot/changes 与已发布动作的实际请求响应；同 owner 数据同步、局部结构不互改，不同文档/owner 保持隔离。合并一次旧正文 CAS、旧结构版本、非法/越权绑定拒绝及外部文件冲突不覆盖。已有同候选原件能回答的项直接复用，缺原件才补该项。
- 将一窗切到 B、另一窗 A，并设置可辨识位置；关窗/重开/文档关闭后旧绑定不能命中。按明确退出策略保存并重启恢复非默认逻辑状态；保留旧窗口/区域 token，在新 descriptor 上以相同数值版本重放，旧值拒绝、新值成功。最后脏窗口取消与放弃各有终态，磁盘字节独立核对。
- 复用长正文夹具，在不同尺寸双窗及一个窄窗检查正文余量、滚动、必要动作和焦点。原归档帧有非活动正文低对比残留的线索，先绑定候选/run 再判断；不能仅用 `fixedHeight:0` 假定节点已经隐藏。按当前技能实际看图留显示审查收据，不把截图存在等同于显示通过。最终包外 app 路径含中文和空格，构建继续用 ASCII work root。
- 资源和性能只检查本次关闭/重开、输入/刷新改动的边界，给出端点和完整采样；单次关闭后下降、重开后升高只能算一次观测，不能直接写“无持续增长”。若怀疑泄漏，先查会话存活与回收计数，再做有区分力的有限复测，不无限跑整套。

证据优先从原线程执行记录找回已做项：最终候选的原始客户端响应、owner 全文字节、独立预期、磁盘原件及每帧 run 身份。取回的三个 run 目录只有启动/退出、输入 trace 和资源采样，`SUMMARY.json` 不能替代这些数据；没有找回的项保持未证实并合并补验。运行失败原件不删除，先归档再清理临时驱动；原件有其他可信保存位置时引用该位置即可，不重复制造全量副本。

### 10.4 收口

仍集中到原 REPORT，逐条区分源码修复、SDK 收入、最终包外消费与未验；四项按实际证据提交 `pending_review`，由独立线程复核。只替换 ACTIVE W 当前段，不改 E/H。保存签名/安装器、跨窗拖拽、第三方 IME、多 DPI/读屏与大文件等原未启动边界；原本必验的系统拼音和正常恢复不能移到这些边界中。

继续遵守本文件 §9 和 AGENTS 容量规则：Mac/Windows 峰值后各余 ≥20GiB、本线新增保留默认 ≤10GiB，复用 app/build，保留当前候选与最近可用交付及必要 RED/GREEN；不 stage/commit/push、不另开执行线或咨询。完成这一整包后集中报告，不为每个文件再请求批准。

<a id="preview13-continuation"></a>
## 11. preview13 独立复核后的收束接续（2026-11-14）

**原执行 AI 按本节恢复原阶段执行。** 四条 pending_review 已实际处理，不再等待“独立复核线程出现”，也不按等待轮数空跑。当前还有正文位置错误和恢复证据缺口。本节更新 §10 的当前状态与范围；依据见[报告 §12](../../work/windows-workspace-collaboration-20261113/REPORT.md#preview13-independent-review)及[复核原件](../../work/windows-workspace-collaboration-review-20261114/)。不新开阶段、执行卡或执行线。

### 11.1 反馈、身份与保留范围

- `966e76fd982240d5952088943dc854dc` / submission `0fac80646111498bb2fb77127b5ed145`：**completed**，跨运行目标身份与旧 target 拒绝批准。
- `a04fcb37a38040ba85aeed147a00847a` / `97f792583a684e688cffa400da58668d`：**completed**，最后脏窗口放弃关闭及对应磁盘不变范围批准。
- `441a24488fdb46e8990f06ac61681490` / `63c854226ff84524b28b2cfc424f7da4`：**rework**，本次有效修复失败记 1，已有来源隔离与拖选进展保留。
- `b0096b7fdcdd4229a1f9f768219d9173` / `ef045e0921634da2b0474725a0203d77`：**rework**，证据补交退回、`repair_failed=false`，没有判定恢复实现已失败。
- `f3936c12146d43409ec307fdb331366f`：新尺寸观察，窄窗裁切可见，但应用布局/工具/DPI 归因尚未确定，先区分后实修。

加载当前宿主实际使用的 `cjgui-app-dev`，查询统一反馈最新状态，认领必要窄写集；使用真实原线程 actor，不自审、不冻结整个工作根或共享报告。旧六项、3693d63e 及本次批准两项不机械重开，按实际 diff 做受影响兼容检查。

冻结 preview13：manifest `648cce2abd9e42f5d7fac9ed75ad246c2659e5eec903d4c05053089ecdb28455`，EXE `889492186962aa479b5d509083d8833302c46e090ecb3153062849451ecea8b2`。`f865c4b3…` 是整个 cjgui-app.json 文件 SHA，实际 SDK pin 仍为 `648cce2a…`。preview11/13 清单均 167 项逐一匹配，仅 VERSION 与模板 main 的 reconcile 增量不同；复用适用原件，不改标旧运行版本。

### 11.2 优先修两个编辑反例

**外部续输错位已有真机原件。** AA 后 caret 为 UTF-16 21，公开前插 `EXT ` 后框架 AUTO 已安装 25，reconcile 又用旧范围 21 恢复，BB 随后写入字节 27/28。独立预期为 `EXT LONG-LINE-001 最终候选长AABB正文`，实际为 `EXT LONG-LINE-001 最终候BB选长AA正文`；长度同为 33627B，应有 SHA `c29233ab…`，实际 `d1151663…`。见[离线独立重算](../../work/windows-workspace-collaboration-review-20261114/external-continue-counterexample.json)、原 stdout/owner-state/画面。

沿已有文本会话自动范围映射、native 安装完成和 owner 版本接续查明：谁已有正确位置、谁仍持旧副本、原先为何 drop。接通权威路径，不能重复写回旧范围；不能只删 reconcile 又恢复丢字符，也不能靠重聚焦、置尾、延迟或钳制旧坐标通过。请求 ID 不等于最终 installed，更新视图状态须绑定真实完成结果、文档版本和绑定代次。责任若在共同 range-session/native 边界，最小修共同入口并窄接入本包，不在应用另造 diff/范围状态机。

**旧选区缓存有待实证的源码反例。** `noteNativeSelection` 对折叠范围直接返回而不清缓存，`takeSelectionForReplace` 仅按同起点、同版本使用旧范围。`ABCDE` 选 `[1,3)` → 折叠 `[1,1)` → 输入 X，应为 `AXBCDE`，当前控制流可能产生 `AXDE`。先保留小反例，再按实际选区 revision、绑定与编辑事务修接线；取消、折叠、换绑、退休后的旧范围不能重用，不按起点相等猜测删除替换。保留原拖选替换绿线。

两项汇合后做一次双窗正常连续消费：共享 A 交替编辑、一窗切 B、外部前插后原焦点续输、拖选替换、取消选区后插入。预期由独立输入序列生成，比较完整 owner/client 字节，不只验长度、版本或是否包含 AA/BB/EXT。

### 11.3 恢复补一条准确短链

提交的 runb-workspace.session 为 `second_open=0`、主窗 B `17:17@v11`，但对应 run2 为双窗、两窗 restored `0:0`；runb 自身没有 v11 编辑。先找回真正被读入的 session 与正文身份，能证明则复用，不据错误归档重写恢复实现。

否则在最终候选设置 B/A 与两个不同非零位置，保存正文和会话，**在重启读取前**冻结输入 session/正文哈希，再记录正常启动、实际绑定、installed 范围与公开读回。合并一个只开一窗或关闭一文档状态。运行后输出另存，不用被后续覆盖的文件冒充启动输入；内容身份改变时验证具名回退。

**指导裁决：跨重启精确滚动偏移恢复允许后置。** 保持 unavailable/fallback，不记通过。逻辑绑定及 caret/选区恢复仍须闭合；同一运行的正常阅读、长正文内部滚动及视图切换位置处理不因此整体移出范围。

### 11.4 有限处理键盘、滚动与尺寸

Shift 原件只说明这些注入未正确送达，不能判应用通过或失败。复用已成功的 `work/windows-document-workbench-20261113/evidence/preview7-followup/support/shiftleft.ps1`、同目录 keyseq/step_shiftleft 及 `run/05-input-state-selection-emoji.txt`：扫描码、EXTENDED、整段按下/抬起一次执行；使用当前自有 HWND 和真实交互 session，核前台/修饰键送达，不沿用旧 HWND 或在 SSH session0 注入。不要再用两个串行 bridge 调用分别 hold Shift 和 Left。只有仍失败且能区分原因时做一次旧 preview7/当前 owned 窗口短对照；旧窗成功、新窗失败须查输入/焦点责任。不重跑旧矩阵、不重装系统；仍不能投递可保留本预览未验输入边界，不无限重试、不自动要求用户提供环境。

**普通长正文滚动与固定 DPI 窄窗仍属本阶段。** 不扩多 DPI 矩阵，但疑似桥问题不足以豁免正常尺寸变化。保持同一显示器/DPI，以既有 DPI 感知驱动或实际窗口边框调整一次尺寸，记录窗口 DPI、物理客户区和 accepted 逻辑视口前后值。先分清采集/注入坐标与真实布局，再最小修复，不盲改标题高度。复用长正文，核滚轮实际到达目标、正文/外层滚动的可见反馈、必要动作可达；缺跨重启恢复 API 不等于正文不能滚。最终实际看图留技能收据，默认尺寸 pass 不覆盖窄窗失败帧。

### 11.5 公共消费与证据校准

preview13 client-client-evidence.json 的资源7200结果是 Python `DocumentTarget has no attribute resource_type`，并非应用越权拒绝。修使用中的驱动，以同版公开入口留下真正送达的拒绝响应和前后不变；unknown_resource 不替代已存在但未授权的目标/绑定拒绝。

第二次 init 的 `structure_not_empty` 不等于服务器旧结构版本 CAS 拒绝。完整同候选原件已有就引用，否则把旧版本结构提交、非法/越权绑定及定向 fields/instances/snapshot/changes、已发布动作缺项合并为一次公共消费链；区分同 owner 同步与不同 owner 隔离，不逐项重建。

preview11 run1 原回执为 `exit_code=-1, forced=false`，摘要写 exit0 不一致。保留原件并解释终态采集含义，不改写原值，也不凭 -1 推断崩溃；后续 runb/run2/preview13 exit0 分别引用。显示审查 pass 不替代正文正确顺序、实际滚动或窄窗证明。

### 11.6 收口与约束

完成 441a 实修、b009 有限补证、尺寸/滚动定位与公开客户端缺项，汇合后导出一个新候选，中文/空格路径包外 app + ASCII WorkRoot 真机消费。只重建受影响输入，已批准机制只做受影响衔接，不重开旧 issue。441a/b009 重新提交 pending_review；尺寸观察按查明结果进入反馈闭环，不自审。开发与自验完成后一次集中提交，指导负责独立复核，不因无人回复重复空等。

更新原 REPORT，ACTIVE 只替换 W ≤600字，不改 E/H。沿用 AGENTS 共同实现、验证投入、容量规则：Windows 真机与既有全局工具链，工作放 D:\cjgui；峰后各盘余 ≥20GiB、本线新增保留默认 ≤10GiB，复用构建根、保留原 RED/GREEN 与仍用交付、先归档再清本线临时件。不 stage/commit/push，不另开执行线或咨询，不扩安装签名、跨窗拖拽、第三方 IME、多 DPI/读屏或大文件工程。按整包推进，真实系统性风险才集中升级，不逐文件请示。

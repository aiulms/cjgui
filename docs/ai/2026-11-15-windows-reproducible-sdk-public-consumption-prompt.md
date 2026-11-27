# Windows 下一阶段：可复现 SDK 与公开接入正常消费

**2026-11-15 接续状态：** preview20 已完成正常导出和真机包外消费；[独立复核](../../work/windows-workspace-collaboration-review-20261115/REVIEW.md)批准 d3d8/fc30，89c/66650 仅余最终身份重提和区域负控原件核对。接续执行[图片资源与公开集合消费](2026-11-15-windows-image-collection-consumption-prompt.md)，本页保留为原阶段任务，不重开旧矩阵。

交给原 Windows 执行 AI 连续完成；本页已包含目标、范围和验收，不再另开执行卡。先读当前 AGENTS、ACTIVE 的 W 段、宿主实际最新版 `cjgui-app-dev`、本页和[本次独立复核](../../work/windows-workspace-collaboration-review-20261114/final-s9b-20261115/REVIEW.md)。技能若升级，按实际版本重新加载；分别记录技能、SDK、编译输入和运行实例身份，不把更新技能等同升级框架。涉及仓颉实现时按现有规则读取 `cangjie-coding`。

## 1. 目标与取舍

Windows 已有文档、多窗、列表详情、split/tab、生成字段与公开业务操作的正常消费成果。当前主要风险是：这些能力经历包内补丁和多次同名候选，普通开发者能否通过仓库的正常导出/建项入口稳定取得，以及公开 targeted 接入是否仍依赖隐含 legacy provider。

本阶段交付**正常 exporter 可再生的 Windows 开发预览 SDK，以及无需私有接线的公开目标接入**；同时完成一条 split 剩余补证和三条已释放问题。复用现有共同 owner、transport、targeted provider、Windows host、模板和脚本，保留系统输入/绘制的窄平台差异。不要再给工作台追加业务功能，不整树追平 Mac/H，不引入另一套动作协议或外部 GUI 框架依赖。

整体目标仍是仓颉自绘框架、人和 AI 共同操作，而非做大一个样例。下一优先级先是可复现正常消费；跨重启精确滚动、多 DPI、完整读屏、第三方 IME、安装签名和大文件工程继续保留边界。普通负载只记录已有端点和资源趋势，不把 handler 时间写成输入到呈现延迟，不另开性能测试工程。

## 2. 接续基线与已批准范围

当前应用 `D:\cjgui\验收 20261114\应用 工作区工作台 final17`，复用 ASCII WorkRoot `D:\cjgui\work\ws-final17-build`。

- manifest `22f764b48e67e03122d80fc5354436d0b4b31402ee950e5fcd8e70083ad9a8d3`；EXE `fa51b12fc501287762d1bdf982ab8ce7f249771315c38bcd6792c69957e77229`。
- receipt 的准确值是 `546201fcbe4e4af1d1e52846eb57194159f3732b6a6bd76182531fae29dbaeec`；旧摘要结尾写错，不覆盖冻结原件。
- 模板 main 为 `599373b1…`，实际应用及编译 input 为 `48496156…`；native `1247c9d9…`；SDK/编译共同窗口 `102c20f7…`。主树上轮记录 `cffa7e8b…`，本次收尾实测已为 `334025ce…`，两者都不能冒充该编译输入；开工重核实际主树及并行写集，见[收尾身份校正](../../work/windows-workspace-collaboration-review-20261114/final-s9b-20261115/current-source-correction.json)。
- 共同窗口包内有 `selectionStart/End/resourceId/nodeKind<0` guard，主树仅 selection guard。下一次正常导出须保全这一窄差异并明确共同归属。
- 两窗存活的 M1→G1+Apply→M2→S1 已独立核对：旧基线33619B与最终33625B全字节相符。FOCUS回绑修复已检查；无新相关改动不用再跑此链。旧 UI 文档载入/结构 Undo/Redo 继续按版本复用。
- `57745580`、`b009`、`f393`、`441a`、`443` 等既有批准范围不重开。d3d8 的 `beff14fe…` 已退回 **rework / repair_failed=false**，原因仅为路径与仪器证据不足，详见下节。

## 3. 一条必要补证：共同层发现 split 失效

保留拖动、ESC、顶层 resize 后宽度不再变化的已有成果。本轮 `SetWindowPos` 引起 `WM_SIZE`，native 会先取消手势，未证明共同 `splitCaptureBindingMatches → reconcilePointerCaptureAfterProjection → native cancel`；外部 PowerShell 线程 `GetCapture=0` 也不能证明应用捕获释放。

沿现有候选补一条即可，默认不重建：

1. 核对已接受场景里 split 的外层 `workspace-scroll` 及其 translate/clip。顶层窗口尺寸/DPI/激活窗口保持不变；鼠标按住 split 并先小幅拖动，确认确有活动捕获。
2. 让滚轮落在 split/外层空白，改变祖先 ScrollArea 的 accepted translate/clip；避开正文内部滚动及其 native coordinate-epoch 取消。先证实几何实际变化，别扫描大量坐标或通过强制 cancel 制造通过。模板已经把 root 放在外层 ScrollArea，native outer-wheel 路径已有 SCROLL 事件，可直接复用。
3. 用已有 `CJGUI_CAPTURE_RECONCILE_TRACE` 记录共同取消决定；以目标 HWND 的 `GetWindowThreadProcessId` 查询 `GetGUIThreadInfo`，记录线程/PID及成功返回的 `hwndCapture`。捕获前必须是目标 HWND，结构变化后应清零。初始化 `cbSize`，检查返回值和错误；失败不是0。不得用 helper 自己的 `GetCapture` 作判据。
4. 同一手势后续 MOVE/UP 不继续改 split/错误对象；释放后一次新手势正常。保留前后 accepted 几何、共同取消原因和平台捕获结果。不按ESC、不resize顶层、不转移焦点，仅此一种确定性失效足够。

若已有同候选原件能回答这些问题，直接复用。若外层没有发生有效投影变化，先定位触发条件，改用已有公开结构/视图入口造成一项确定性祖先变化或绑定退役；不要再把 native 主动取消换名为共同失效。确有产品失败才按责任层最小修复，不增加应用 split 状态机。只有一个具体路径受阻时，继续下面独立工作，不因等待复核空跑。

## 4. 正常导出能再生已验证能力

从[共同源码入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)及现有 `runtime/cjgui/platforms/windows/scripts/export_windows_sdk.py`、`framework-backports.json`、`native-backports.json`、明确锁定的 COMMON_OVERLAYS 接续。先核实际参数与依赖，不猜接口、不把整个当前主树直接打进包。

将已采纳的 split/TAB_TITLE/native 修复、共同负值 guard、模板 FOCUS 回绑、公开业务桥和本阶段必要变更纳入可复算的源选择：固定基线、具名窄补丁或已核 hash 的共同 overlay。说明原始来源、派生结果、补丁上下文和验证身份；来源不符时具名拒绝。不得把某台机器上手工修改的 SDK 目录当唯一源码或长期核心。可从已验证冻结源提取必要补丁，但须回到正常导出入口，保护并行主树改动。

实际用正常 exporter 生成一个新的、明确命名的开发预览候选；旧 final17 的原件保持冻结。这次导出是本阶段的功能验收，不为补报告反复换包。分别核框架、native、客户端、模板及技能文件的来源；差异只需解释影响本交付的部分。source-manifest、VERSION、应用 pin、实际 build inputs 和运行 EXE 应相互对应。

复用框架构建缓存，受影响实现汇合后统一构建一次候选；不要每项补丁从头编译整个框架。验证导出可复算时比较所选文件内容/来源即可，不追求编译器未承诺的 EXE 位级可重现，也不为证明脚本再次做整包编译。

## 5. 处理三条已释放反馈，增加公开消费能力

开工查询统一反馈区的最新观察、认领、关联和原件。当前三项是 unclaimed，不是 completed；以真实原线程身份按窄写集原子认领，不抢占其他线程。相关源码若有在途重叠，先协调具体写集，独立工作继续；不私改反馈库或更换 actor 绕过限制。

### 5.1 `89c4521fb1804a13ac238c3c9dee655a`：目标语法可被开发者正确使用

按实际同版 validator 在协议/角色文档中命名 window target 与 generated-region target 两种 grammar，列允许字符、长度/首字符规则、发现/生命周期和具名错误。沿现有目标发现接口消费，不靠客户端拼猜 token。保持已合法 token 的兼容行为；此项不要求统一两种字符集或改协议版本。

用已有发现成功原件和一组有区分力的合法/非法 token 检查支撑文档。新增运行检查只覆盖说明新增或修正的边界；不重跑所有版本冲突矩阵。不要把宿主选择安全字符串当协议文档已经齐全。

### 5.2 `66650b908ff64d3e89c73ed6ab0b523e`：targeted-only 正常接入

本阶段目标是让只注册 targeted generated provider 的普通 Windows 消费者可以在明确授权下建立连接、发现目标并定向操作，不再为了启动而挂一个无业务用途的 legacy 占位 provider。先核当前共同实现是否已支持；已支持只补真实消费与文档，缺接线则在共同可见动作/授权/启动诊断归属最小补齐。

复用已有 GET/SUBMIT、catalog、authorization 和 action dispatch；不另建 Windows 协议，不放宽无 provider/越权资源的安全拒绝。旧 legacy 与 additive 用法保留兼容，零目标/歧义/未知或退役目标采用同版契约的具名结果。

在包外消费者中经正常公共 API 配置 targeted-only（可用既有模板支持的应用配置或一项薄消费变更），证明：连接启动 → 发现真实目标和能力 → 对一个生成区域提交结构并看见 → 窗口编辑同一 owner 字段 → 公开 Apply/Cancel 之一 → 读回对应业务值。公开动作与描述仍来自同一 owner，不复制一套AI业务。至少保留一个越权或过期负控，拒绝后状态不变。给出最短公开用法；模板不是唯一可用入口。

### 5.3 `fc30e7641e3f411c896618adb7b9f0ba`：混合模板首屏反馈

只处理 mixed_form 默认窗口的状态/校验行，不用工作区截图替代。依当前技能布局指引，优先让状态/错误在视口中有稳定位置，正文/生成区合理分配剩余空间；不要只把默认窗口加高直到当前设备能装下，也不要缩字/隐藏业务信息。

使用正常 exporter 产生的同一新包建立/更新一个中文空格路径混合消费者；同显示器 DPI216，记录实际逻辑/物理单位，验证默认窗口初始状态和一次合法/非法 Apply 的反馈无需滚到底部才见，输入/必要动作仍可达。只查这一布局影响面，不重开旧 IME/键盘/多窗口全矩阵。窗口已有布局正确则记录 not_needed 的同版原件，不强改。

## 6. 验证、提交和集中交付

把新增普通消费安排在同一最终SDK上；优先复用现有工作区应用及一个 mixed_form 包外消费，不新增大产品。公开接入链由执行模型实际调用随包客户端时，保留调用与应用结果；预写脚本、键鼠注入和真实系统IME分别标明。只依赖包内公开工具与 descriptor，验收辅助脚本不得补产品能力。

先用小反例区分责任，再做受影响正常链。公共/native变更按 AGENTS 完成影响检查、必要针对性验证、`cjpm build --skip-script` 与 `git diff --check`；同一 target 串行。旧绿色证据注明版本与适用条件；无新改动、失败或证据疑点不重复构建、重导和整套验收。共同状态/生命周期根因不清时按导航查本地参考实现，仅借鉴思路，不引入其依赖。

新可见布局按最新技能实际看图并留显示收据；纯证据补交不重新审已批准全部画面。保留原RED、准确源码/包/运行身份、原始输入与独立值比较。已有 `chain-result` 的15625是Unicode标量数、UTF-8为33625B、UTF-16为16025单位；校正说明引用原件，不覆盖冻结文件。

相关修复汇合、校验和报告稳定后再 attempt/submit，避免提交后写集漂移。每条分别写 source_fix、sdk_inclusion、consumer_verification 和 remaining，开发者只提交 pending_review，不自批。新发现按同版责任判断是否相关；无关问题留事实和后续归属，不为“清零队列”扩范围。等待复核不反复空跑；完成授权实施与自验后集中交付实际结果和待复核项。

成果集中到一个本阶段 REPORT，引用已有报告 §25 和既有原件，不复制整套历史；ACTIVE 仅替换 W ≤600字。交付应能回答：普通开发者如何取包/建项/运行；targeted-only是否实际工作；哪些能力可复用；四项反馈各自状态；仍未验证什么。只完成补证不能代替本阶段SDK/公开消费目标。

遵守 [AGENTS 容量规则](../../AGENTS.md#artifact-space-budget)和[验证投入规则](../../AGENTS.md#verification-value)：Windows真机、全局仓颉1.1.5与现有工具链继续复用，Mac1.1.3分别记录，不另用VM或擅自升级工具链。工作优先 `D:\cjgui`，SDK需独立目录也在D盘；开工及大产出前核空间，默认新增保留≤10GiB，峰值后可用≥20GiB。一个消费者复用一个构建根，当前候选及最近可用交付保留，必要失败原件不丢；清理仅限本线明确归属的无用临时件/进程，纳入实际驱动finally。报告新增/保留/释放和Mac、Windows C/D余量。

原 AI 连续完成已授权范围，普通接线与最小修复不逐项请示；不 stage/commit/push，不新开执行线或外部咨询，不接管 E/H/L。真实重大正确性风险或明确写集冲突才集中升级，只暂停依赖部分。完成后直接集中报告，无需再问是否需要完成本页已经列出的工作。

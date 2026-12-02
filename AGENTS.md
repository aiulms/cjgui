# CJGUI 开发协作规则

## 先读什么

读[当前方向与状态](runtime/cjgui/ACTIVE_DIRECTION.md)中本线的一段、本次任务和相关源码。用户定目标、执行模型和授权。指导选阶段并验收，执行者自主交付、集中回报。草案和历史记录不启动任务。

规划查[设计意图与资产导航](docs/plans/DESIGN_INTENT_INDEX.md)，说明复用、新能力和实测缺口。ACTIVE 每线只更新一段，原则上不超过 600 字，证据留在阶段页。例外见[治理总则](docs/core/GUI_GOVERNANCE.md)和[协作分工](docs/core/HUMAN_COLLABORATION_GOVERNANCE.md)。

## 工程边界

<a id="shared-implementation"></a>

- 仓颉核心、macOS 首发、高性能自绘、窄平台桥。手写、生成、混合界面共用业务状态。人和 AI 有同等开发权与数据权，外部调用进入真实操作。见[项目方向](docs/core/GUI_PROJECT_DIRECTION.md)、[架构契约](docs/core/AI_NATIVE_UI_SEMANTICS.md)和[验收标准](docs/core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md)。
- 通用问题先查[共同源码和消费者](docs/plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)。正文、选区、版本和提交协议共用定义，平台只补系统差异。注明实际编译的源和快照回接位置。新机制或归属不明时查[本地参考实现](docs/plans/DESIGN_INTENT_INDEX.md#本地开源实现参考)。外部 GUI 框架及 CangjieSDL 仅供只读借鉴，禁止作为开发、测试、构建、运行或发布依赖。
- 核对 FFI 生命周期。输入法沿用系统服务。开发、构建、诊断消费方或查同版公开 API 先用 [cjgui-app-dev](runtime/cjgui/skills/cjgui-app-dev/SKILL.md)，核对具体 workspace 成员和实际 SDK。新应用用指定 SDK 建项，外部应用将入口写入自身规则。
- 有 `.codegraph/` 时先用 CodeGraph 定位。公共契约、native/FFI、运行状态、渲染提交及跨模块变更用 CodeLattice 查影响面。图缺项查源码并实测，广泛变更报 HIGH/CRITICAL 时暂停相关改动并核实。

<a id="module-size"></a>

## 模块职责与文件规模

手写生产代码按能独立说明和验证的职责组织。新增一项有自己状态、生命周期或调用方的能力时，放入对应模块，原有宿主通过清楚的内部入口调用。每份可变状态有明确的写入者，模块之间通过参数、结果或已有交接协议通信。

在现有变更复核中检查新增文件及继续增长的文件。新手写生产文件达到 2,000 行，或已过此线且本次净增长时，核对新增职责、依赖方向及状态归属。能独立维护的职责随本次变更拆出，确需共同维护的在现有提交或复核说明中简记原因。行数用于发现风险，实际实现、调用方和可验证的边界决定如何拆分。生成文件与冻结副本回到权威来源治理。

## 持续推进与重复失败

<a id="independent-model-consultation"></a>

先查工作区，保留并行改动。未经要求不切分支或执行 stage/commit/push。同一 `cjpm` target 串行构建和测试。普通问题两次实修无进展先复盘，跨阶段累计三次仍失败须有新证据才再改。系统性归属、并发或 FFI/GPU 风险未明，或返工收益很低，带反例、已试办法与建议交指导，其余工作继续。外部模型咨询只按用户当前明确授权和指定型号进行，顾问只读。

已报告问题走[本机反馈闭环](runtime/cjgui/skills/cjgui-app-dev/references/feedback-workflow.md)。先查原单，实修前认领。认领中补文件用 `amend-scope`。执行者提交待复核，由未参与该项修复的复核者关单。日常开发无需逐操作登记。

<a id="verification-value"></a>

## 完成前验证

执行者边改边用能暴露原问题的最小检查自验。只有正常窗口能复现时，就先试原操作。

**同一版能一起验的就一起验。** 相关改动汇合后，同目标构建一次，需签名时共用同一签名包。可连续操作的场景用同一轮实窗。源码、产物、依赖、平台和场景相同的结果直接复用。独立复核可一次处理多单，逐单核对原反例、验收条件和结果。遇到变化、新失败或证据疑点只补受影响项。指定的新进程、独立样稿、负载或稳定性采样照做。

| 改动影响 | 验到哪里 |
| --- | --- |
| 仅文档 | 查差异、本地链接、规则冲突和本次写集。 |
| runtime、native、脚本 | 跑相应测试、探针或脚本入口。触及构建链或 runtime/native 时跑 `cjpm build --skip-script`。运行 `git diff --check`，核公共声明、受保护路径和禁止行为。 |
| 外观、交互、写作 | 纯外观看正常窗口的调整处。交互核真实输入、状态和画面。涉及正文、选区、历史或落盘时，在实际消费者里定位或选字、打字、撤销和重做、保存退出再重开，以原稿核对落点和正文。涉及输入法时验系统组合与提交。 |
| 公共 API、SDK、外部调用、状态写入 | 核签名、稳定性及实际消费。外部调用核真实入口、状态和画面。写入核位置、前后值、读回及失败/撤回。区分模拟与真实模型。 |

各单共用定稿原件，回执写回原单，README、STATUS 放链接。须验收的文档核提交版本或账本支持的段落。提交后源码或证据有变按闭环处理，保留失败、慢样本和未验范围。

<a id="artifact-space-budget"></a>

## 桌面与产物

桌面已授权，一次一个操作者。用自有实例和临时数据，保护用户实例与剪贴板。用户接手或锁屏时停前台操作。同轮复用，结束按身份回收。

阶段提示词引用本节。宿主峰后至少留 20 GiB，每线默认新增保留至多 10 GiB。大构建、导出、录屏或 GiB 夹具按[容量与收尾细则](docs/core/GUI_GOVERNANCE.md#artifact-retention)算峰值、复用和回收。

[旧模型与工具归档](docs/archive/2026-12-01-collaboration-history.md)。

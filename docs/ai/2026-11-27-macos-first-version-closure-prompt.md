# CJGUI macOS 首版的交付范围与验收

2026-11-27 拟定，2026-11-28 按用户决定扩大首版范围。**范围已确定，实施尚未启动。** 当前进度见 [ACTIVE E](../../runtime/cjgui/ACTIVE_DIRECTION.md#e--macos)。

执行方式沿 2026-11-27 的安排：GLM-5.4 主会话负责规划、分包和独立复核，DeepSeek 4.1 flash 与 GLM-5.3-Flash 子智能体负责实现。各包的写集、完成标准和停止条件见第 4、6 节。

## 1. 首版交付目标

基于 E 线 r1–r75 及此前交付，普通开发者应能从仓库外用一个 SDK 做出可交付的 macOS 应用。首版须同时交付以下结果。

1. 一份机器可读、有扫描守护的首版公共 API 清单，写明哪些符号是 `supported`、哪些仍是 `experimental`。
2. 一套稳定性等级与兼容规则，只有一种说法，并且能被开发者发现。
3. 首页反复滚动时图形资源有界，第一次切窄窗口能及时响应，正常操作达到既定的 16/32 ms 延迟目标，实际 1 GiB 文稿可编辑并保存重开。验收见第 3 节 C。
4. 在最终候选上，仓库外的全新开发者完成建项、手写与生成界面的共同操作、换业务和布局、保存重开、打包。
5. 真人用物理触控板和系统 VoiceOver 完成第 3 节 E 的操作。普通应用经公开 SDK 用上第 3 节 F 的特效、动画和矢量图形，三类都进入首版支持清单。

**实施边界**

- r75 原型宿主封板，供复用和对照。首版所需修复落在实际负责的框架、平台桥或普通消费者，沿用现有公开入口，保护已有调用方与冻结的 SDK。
- 不宣布版本号，不把包版本从 `0.0.0` 改掉，不宣布 stable。本阶段只做到「首版候选：清单内符号为 `supported`」，正式版本号和稳定承诺由用户另行决定。
- 不承诺二进制 ABI。SDK 仍是源码交付，native 归档仍是私有构建产物。
- 不动 Windows、OHOS、Linux 的平台目录，不重跑历史矩阵，不接入任何外部 GUI 框架。

本任务落实[首个成熟版本的结束条件](../plans/2026-09-26-framework-capability-roadmap.md#first-mature-version)。第 5 节任一项缺证，macOS 首版就保留待验。

## 2. 已知基础

2026-11-27 的只读调研结论，已对照原文核实：

| 事实 | 位置 |
| --- | --- |
| SDK 里已有《macOS 首版候选公共子集》，用八行范围表描述公共面，全部标 experimental | [MACOS_CANDIDATE_SUBSET.md](../../runtime/cjgui/preview/MACOS_CANDIDATE_SUBSET.md) |
| 导出清单里已有一段 First-version support subset，写明支持范围与未验边界 | [FRAMEWORK_PREVIEW_MANIFEST.md](../../runtime/cjgui/preview/FRAMEWORK_PREVIEW_MANIFEST.md) 第 91 行起 |
| README 写明「版本 0.0.0，不承诺稳定公共 API」，各节标题基本都带 experimental | [README.md](../../runtime/cjgui/README.md) 第 4 行 |
| 生成面的稳定性只有一处机器可读声明：`SURFACE version=1.0 stability=experimental compatibility=additive_only` | [composable_ui_generated_surface.cj](../../runtime/cjgui/src/composable_ui_generated_surface.cj) 第 9–13 行；Python 客户端在 `cjgui_generated_client.py` 第 601–607 行检查 |
| 能力目录用 `macos:supported`、`experimental_supported` 等字符串表达平台支持，只覆盖效果、效果组和窗口背景 | `composable_ui.cj` 第 686、888 行 |
| 顶层 public 声明：`runtime/cjgui/src` 813 个（class 334、struct 11、interface 49、enum 20、func 174、let 223、var 2），`shared_operation_core/src` 115 个 | 440 个非测试源文件 |
| 导出入口与身份机制：`--profile full|macos-dev|linux-dev`，source-lock 锁 655 个输入，source-manifest 记逐文件哈希 | [export_framework_preview.sh](../../runtime/cjgui/scripts/export_framework_preview.sh)；导出测试在 `scripts/tests/test_export_framework_preview.py` |
| 最近的候选是 r73 SDK：profile `full`，683 个导出文件，内容 sha256 `b4d00a0a…`；仓库的框架源码、native 与公共操作核心的代码文件与它逐文件一致 | `work/prototype-public-observation-20261114/r73-scroll-content-layout/CJGUI SDK` |

当日的公共契约缺少逐符号的稳定性扫描、子集与仓颉符号的对应关系，以及可逐版引用的发布说明。表中的数量和源码身份属于当日快照，实施时核对实际构建输入。运行验收还需补第 3 节 C、E、F 的结果。

## 3. 交付物

### A. 公共 API 清单与扫描

**唯一事实源**是 `runtime/cjgui/public_api_stability.json`。清单里没有的公共符号一律按 `experimental`，所以清单只需要列出被普通消费者实际使用的符号。

```json
{
  "format": 1,
  "compatibility": "additive_only",
  "abi_promise": "none",
  "levels": {
    "supported": "首版候选线内向后兼容：不改名、不删除、不改既有参数；只允许增量添加。",
    "experimental": "随时可能变化，没有兼容承诺。"
  },
  "symbols": [
    {"symbol": "cjguiComposableText", "kind": "func", "module": "cjgui",
     "file": "src/composable_ui.cj", "level": "supported", "area": "layout",
     "consumers": 30}
  ]
}
```

**扫描脚本**是 `runtime/cjgui/scripts/check_public_api.py`，Python 3.11+，只用标准库，和仓库里其他脚本一致。

| 子命令 | 做什么 |
| --- | --- |
| `inventory` | 列出两个源码目录的顶层 public 声明：符号、种类、文件、行号、声明头指纹。排除 `*_test.cj`。 |
| `usage` | 统计每个符号被多少个普通消费者引用。普通消费者指 `runtime/cjgui/templates` 下的应用模板和 `runtime/cjgui/examples` 下除原型宿主以外的示例，统计时排除测试文件。 |
| `propose` | 按第 4 节 F2 的规则生成清单草稿。 |
| `check` | 核对支持入口的存在与签名指纹，检查两个普通消费者用到的符号均有归属。第 3 节 F 的三类必需入口逐项检查，遗漏整类、删除入口或降级也报错。 |
| `write-doc` | 从清单生成 `runtime/cjgui/PUBLIC_API.md`，不手改这份文档。 |
| `compare` | 对比两份 inventory，列出被移除或指纹变化的符号，供开发者升级候选时使用。 |

声明头指纹从 `public` 起到签名结束，多行合并并压缩空白。扫描覆盖顶层声明。若第 3 节 F 的公共用法还依赖构造器或工厂方法，将用到的成员连同所属类型、参数签名纳入检查，在 `PUBLIC_API.md` 列出实际覆盖范围。

### B. 兼容规则与可发现性

- **`supported` 的含义。** 同一首版候选线内向后兼容：不改名，不删除，不改既有参数的顺序、类型和是否必填，不改默认值的语义。允许新增符号、新增可选的命名参数。枚举新增取值会让使用方的穷举匹配失败，按不兼容变更处理。
- **废弃。** 需要移除或破坏性变更时，先在清单里标 `deprecated` 并写进发布说明，至少保留一个候选周期。
- **随包可见。** 导出的 SDK 包根放 `PUBLIC-API.json`、`PUBLIC-API.md`、`RELEASE-NOTES.md` 和 `MACOS-PERFORMANCE-BASELINE.md`；`check_public_api.py` 随包进 `scripts/`。清单和这些文档加入 source-lock 的锁定范围，做法与 `GENERATED_EDITING.md` 相同。
- **文档口径统一。** 新候选的 `MACOS_CANDIDATE_SUBSET.md`、`FRAMEWORK_PREVIEW_MANIFEST.md` 和 README 均列出清单内的 `supported` 入口、三组视觉用法和源码兼容规则。1 GiB 编辑列在普通消费者的实测范围，指向同版验收结果。清单外的入口维持 `experimental`，SDK 沿用源码交付。
- **发布说明。** 新增 `runtime/cjgui/preview/RELEASE-NOTES.md`，是累积文件。首条写首版候选引入了什么，之后每个候选追加一条。

### C. 性能、资源和 1 GiB 编辑

以下项目都在 macOS 首版验收范围内。在 `runtime/cjgui/preview/MACOS_PERFORMANCE_BASELINE.md` 写明机器、系统、显示刷新率、窗口尺寸、输入节奏、预热条件、SDK 与应用身份。保留原始慢样本、合并及丢失的事件和不可观测项。历史启动、空闲和普通操作数据可直接引用 [r32](../../work/prototype-public-observation-20261114/r32-ordinary-idle-public-read/README.md)、[r43](../../work/prototype-public-observation-20261114/r43-ordinary-sustained-work-resource/README.md)、[r55](../../work/prototype-public-observation-20261114/r55-normal-scroll-presentation-resource/README.md)、[r70](../../work/prototype-public-observation-20261114/r70-adaptive-long-text/README.md) 和 [r72](../../work/prototype-public-observation-20261114/r72-scroll-area-latency/README.md)。每项标明原版本及测量终点。

| 首版必须解决的问题 | 最终候选如何判定 |
| --- | --- |
| 首页滚动时 Metal 资源上涨 | 复用 19 篇笔记首页、相同尺寸、效果和滚动轨迹，对照基线和候选，在同一进程完成四轮滚动、停住及静置。开测前固定静置时长，并用基线重复观测确定波动范围。逐轮留图形驻留峰值、静置后值、纹理新分配及在途资源，进程总内存单列。通过要求暖态重复位移能复用未变纹理，静置后资源回到有界范围，各轮无持续累积，改内容后能正确重绘。以同负载对照说明具体消除了哪项增长；若原增长来自正常缓存，须证明其持有上限、回收及画面正确。历史四轮能看到回落，原路径缺少采样文件时按同口径补采。[首页既有诊断摘要](../../runtime/cjgui/DIRECTION_HISTORY_20261013.md) |
| 第一次切窄窗口卡顿 | 沿用 68 张变高卡片和视口 808→542 pt，测原整页接法，另留变高列表作对照。r73 首次切窄的布局分别为 325.758 与 5.494 ms。本次新增用户可见的目标，同机三次独立首次切窄，从接收切窄操作到首个正确窄版画面每次 ≤100 ms。分别记布局耗时与显示耗时，确认换行、裁剪、草稿及下一次点击正确。原高频整页 36 笔仅接受 4 次的原数也保留，结合触控板验收转向和停住。[r73 同稿同窗原测](../../work/prototype-public-observation-20261114/r73-scroll-content-layout/README.md) |
| 正常交互 16/32 ms | 按原 1000 条规则负载，筛选、名称输入、滚动、选择各采 20 个有效动作，沿用各类既有责任点。暖输入和选择从接收至业务状态实际生效 p95 ≤16 ms，对应动作从接收至真实上屏 p95 ≤32 ms。按类逐笔关联事件和实际呈现，20 笔的 p95 取排序第 19 笔，保留全部尝试。缺有效样本或超标均待修验。提交、GPU 完成、录屏首帧各按自己的口径记录。[原负载与计时口径](../plans/2026-11-03-macos-performance-first-version-package.md) |
| 1 GiB 文稿 | 用该 SDK 构建既有 macOS 编辑器消费者，从正常窗口打开真实的 1 GiB（1,073,741,824 字节）文稿。首、中、尾定位编辑，中部跨读取分块选择并替换，撤销、重做、保存、退出，在新进程重开并再写一笔。用独立算出的期望字节和流式全文 SHA-256 核对保存与重开，保留相邻多字节字符、选区和未编辑内容。记录打开到可写、输入响应、保存用时和内存峰值。沿用已有大稿和私有写副本，普通交互的 16/32 ms 按上一行独立计量。 |

### D. 候选导出与全新开发者链

- 用 `export_framework_preview.sh DEST --profile full` 导出新候选，先写 source-lock，再按同一锁复导一次，两次导出的内容哈希必须相同。输出放在 `work/first-version-closure-20261127/`。
- 在导出的闭包上跑一次 `check`。
- 仓库外的全新开发者链，在新候选上走一遍：用包内 `create_macos_application.sh mixed-form` 建项，完成手写、生成与外部客户端的共同操作，换一个业务字段和一处布局，保存后在新进程重开，再发布成应用；另用 `ui-only` 建项，确认不开启连接也能正常使用。记录从建项到可交互、到成品的实际用时和构建次数。验收驱动复用 r74、r75 的 `desktop.py`，放在新目录里跑。

### E. 真人触控板与 VoiceOver

- 在本机物理触控板上，由体验者在首页和长内容窗口完成慢滚、快甩并等待惯性停止、途中反向、停住后点击刚看到的一项。记录设备、系统、应用身份和体验者实际观察。画面要跟随手指、反向生效，松手后自然停稳，点击落在眼前那一项。复现可见跳动、回弹到旧位置、错点或吞首笔，修后回到原操作复验。
- 由体验者使用系统 VoiceOver，从正常应用窗口自行找到并听辨输入框、复选框、按钮、页签和滚动内容。完成读名称/角色/状态、改一项、保存、重开读回，以及弹层返回后继续导航。记录实际读出、焦点去向与保存结果，走完整段时仅用读屏导航。已有 VO 选取并触发保存的实证可复用；旧包关闭前曾用 AX 辅助聚焦，该步补独立读屏导航。合成滚轮和 AX 可留作诊断，人工结果单列。安排不到真人时本项标为待人工验收。[既有 VoiceOver 最终复核](../plans/2026-11-02-macos-voiceover-normal-use-package.md#guidance-final-vo-acceptance-20261102)

### F. 普通开发者能使用的特效、动画和矢量图形

首版支持三组已有公共用法。特效覆盖线性渐变与裁剪内阴影，动画覆盖可中途改目标的位置过渡、结束后停帧及减少动态效果设置，矢量图形覆盖折线与带填充或描边的简单多边形、缩放与已声明的几何命中。复用现有[视觉与动效消费者](../plans/2026-09-26-framework-capability-roadmap.md#f-position-motion-acceptance-review)和[公开矢量图形消费者](../../runtime/cjgui/probe/framework_preview_vector_consumer.cj)。

在包外普通应用里做一张带阴影、渐变和矢量图的状态卡。经现有公开操作改状态，在窗口看到过渡和更新后的图形，人在缩放后的目标上点击并从同一业务状态读回结果。核对中途改目标、减少动态效果和空闲停止。把这三组需要的公开入口、用到的成员及限制写入清单和包内示例。每组都有签名检查、窗口结果和独立复核后才发布为 `supported`。

## 4. 分包

| 包 | 内容 | 执行者 | 写集 | 完成标准 |
| --- | --- | --- | --- | --- |
| F1 | 扫描脚本的 `inventory`、`usage`、`propose` 与单测 | DeepSeek | `scripts/check_public_api.py`、`scripts/tests/test_check_public_api.py` | 单测通过；inventory 的数量与 grep 口径一致；输出清单和用量两份 JSON |
| F2 | 现有公共符号和三组视觉用法的分类 | 指导 | `public_api_stability.json` | 普通消费者常用符号均有归属，三组用法的必需入口和成员可逐项核对 |
| F3 | `check`、`write-doc`、`compare`；导出接线；文档口径；发布说明 | DeepSeek | 扫描脚本及其测试、导出脚本及其测试、`preview/` 下三份文档、README、`PUBLIC_API.md`、`RELEASE-NOTES.md` | `check` 通过；反向验证能报错；导出测试通过 |
| F4 | 第 3 节 C 的首页、切窄、交互延迟和大稿 | 两个 flash 按责任分工 | 实际负责的布局、图形资源、交互或编辑消费模块及性能基线文档 | 原负载有可复算的结果，四行各自通过 |
| F5 | 导出候选、复导一致性、闭包上的 `check` | DeepSeek | `work/first-version-closure-20261127/` | 身份记录齐全，两次导出一致 |
| F6 | 包外开发者链、真人使用和三组视觉用法 | 两个 flash 按责任分工，真人参与现场体验 | 现有普通消费者、受影响的框架实现、包内用法及工作目录 | 第 3 节 D、E、F 在最终候选上有实测原件 |
| 复核 | 每包的抽查与整阶段的独立复核 | 指导 | 复核目录 | 见第 5 节 |

**F2 的分类规则。** 将 `usage` 的结果与第 3 节 F 的包外用例合并核对。

- 原候选子集八行范围内被至少两个普通消费者使用的符号，按已有消费证据列入支持清单。第 3 节 F 的三组用法另按具名入口纳入支持清单草稿，即使只由一个包外消费者演示也必须验收。
- 其余被至少两个普通消费者使用的符号在清单说明等级与理由。只被一个消费者或原型宿主使用，且不在首版必需范围的，默认 `experimental`。数据传输与诊断叠加沿用原范围。
- 内部测试桩、探针和名字带 `Internal` 的符号不进 `supported`。

F1 结束后由指导执行 F2，再用 F1 的输出逐条核对，不凭印象归类。

**F3 的反向验证。** 在私有副本分别改掉一个支持入口的参数、移除一个被两个普通消费者使用的符号、将一组必需视觉入口降级。每次 `check` 都应指出具体缺项，恢复副本后通过。

## 5. 完成条件

1. 清单与扫描通过，三种反向验证都能报错，`PUBLIC_API.md` 由清单生成。
2. 边界可发现：导出的 SDK 包根有 `PUBLIC-API.json`、`PUBLIC-API.md`、`RELEASE-NOTES.md`、`MACOS-PERFORMANCE-BASELINE.md`；清单被 source-lock 锁定；README、候选子集文档和导出清单三处口径一致。
3. 第 3 节 C 四行逐项通过。独立复核从逐笔原件重算延迟、核对图形资源收敛和首次切窄的显示时刻，并从 1 GiB 成稿核对字节与重开结果。
4. 开发者链：仓库外从新候选建项，一次走通共同操作、换业务和布局、保存重开、发布；`ui-only` 不依赖连接；用时和构建次数有记录。
5. 第 3 节 E 两段均有真人观察，第 3 节 F 三类用法均在包外窗口可用、在清单可查。`compare` 核对既有调用方的签名兼容性。指导逐项独立判定，任一项超标、失败或待人工验收，保留复现和责任方，首版继续开放。

## 6. 规则与停止条件

- 沿用 [AGENTS](../../AGENTS.md) 的[共同实现](../../AGENTS.md#shared-implementation)、[验证投入](../../AGENTS.md#verification-value)与[容量约束](../../AGENTS.md#artifact-space-budget)。
- 同一构建目标串行。先核实基线、清单和已有消费者，由负责模块修复实测缺口。F4、F6 和指导错开使用桌面，每次只运行本线需要的窗口。F5 固定候选身份后在该包合流验收。返修改变候选时重新核对身份，只重验受影响链路。
- 实现沿用仓颉共同机制与现有 macOS 平台桥。发现已登记的问题，按[统一反馈与复核工作流](../../runtime/cjgui/skills/cjgui-app-dev/references/feedback-workflow.md)在下一轮开工前认领原单。累计两次实修仍未解决时，指导根据原件给方案及可区分实验，再继续该项，其他独立工作照常推进。
- 证据和候选复用 `work/first-version-closure-20261127/`。原件、只读大稿和可用基线只留必要份数。1 GiB 验证前按[容量规则](../../AGENTS.md#artifact-space-budget)估算原稿、私有副本、保存临时文件和恢复日志的并存峰值，峰后宿主至少留 20 GiB，退出后回收可再生副本并给实占空间账。
- 未经用户要求不 stage、commit、push。

## 7. 与既有资产的关系

原候选子集的八行表、生成面的 `SURFACE` 与 Python 客户端兼容检查、导出脚本和 source-lock/source-manifest 继续使用。r74、r75 的桌面驱动可复用在自动化步骤。历史性能数据保留原版本和测量终点，本次只对必需门槛、原反例及受影响的正常操作补证。

## 8. 留给用户决定

1. **是否现在启动。** 准备提示词不是启动指令。
2. **版本号与正式稳定承诺。** 本阶段只到「首版候选：`supported`」。什么时候改包版本、什么时候对外宣布，由用户决定。

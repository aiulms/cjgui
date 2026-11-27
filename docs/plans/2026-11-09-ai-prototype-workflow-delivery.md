# 2026-11-09 AI 原型工作流交付报告（开箱可用的 CJGUI 原型宿主）

**2026-11-10 指导复核：部分完成，尚未接受整包完成。** 下文保留执行者的交付事实与原结论；同源声明、空筛选呈现、首次生成及最终可见验收的更正见本页末尾“指导复核”。继续同一个任务，不重开上一阶段。

执行依据：[完整实施任务](../ai/2026-11-09-ai-prototype-workflow-prompt.md)。
证据根：`work/prototype-host-20261108/evidence/workflow/`（截图 `screens/`、模型请求/回执 `model-*.txt/json`、
HTML 对照 `html/`、旧项目冒烟 `smoke-old-projects.txt`）。反馈：`work/prototype-host-20261108/evidence/feedback/`
（开工 29 issue / 127 event；本轮新增 6 条 create，其中 fb1/fb3 各含 1 条 evidence 路径重试造成的重复条目，
有效新观察 5 项：4 项已修、1 项未修有公开替代）。

## 实际解决了什么

1. **无参开箱入口**：双击 `.app` 进入起始界面——新建项目（名称/位置/5 个起点模板，模板复制自包内
   `prototype-templates/`，不含会话文件）、按绝对路径打开已有项目、空生成区有下一步说明
   （`prototype_welcome.cj` 薄壳 + `prototype_project_creator.cj` 模板复制/声明改写/具名失败清理）。
2. **「交给 AI」连接说明**：面板 + 「写入连接说明」在项目根生成 `AI-CONNECTION.md`——当前项目位置/
   可编辑文件/descriptor/连接代、包内 `model-tools` 的准确命令与 Python 3.10+ 依赖说明、
   capabilities→show→plan→apply→readback→ui-export 最短流程、主题/布局配方要点、主动质量检查清单、
   重开与拒绝语义（`prototype_ai_connection.cj`）。
3. **连接桥欢迎态**：空桥具名拒绝 `no_project_open`，项目打开后收养会话；宿主级动作占位描述保证连接
   启动授权校验通过（`prototype_bridge.cj`）。
4. **修复（宿主侧，均登记反馈）**：
   - 欢迎页项目切换竞态：事件在一次刷新 begin/commit 之间派发时当场换控制器导致区域事务不配对、
     启动载入永久门控（4/5 复现）→ 会话构造/接管延迟到主泵回合边界（`consumePendingOpen`），修复后 6/6。
   - 模板项目无 `ui/` 目录致「保存界面」被拒 → 保存前补建文档目录，实测 `applied:saved`。
   - 列表行次列硬编码「数量」→ 取声明字段标签（书籍显示「字数 N」，资产库语义不变）。
   - 筛选筛掉选中记录时详情把旧章节当当前项 → 字段/Apply/Cancel 以 `record_not_in_filter` 具名不可用，
     列表空态文案 + 筛选行「清除」入口。
5. **未修（已登记）**：欢迎页打开的空项目区域落在 v1（直达为 v0），`init` 拒绝 `structure_not_empty`；
   根因未定位，公开替代 `ui-import` 提交首版全程可用（本轮即用此路径）。

## 最短使用步骤（普通使用者）

1. 双击交付目录里的 `CJGUIPrototypeHost.app`（无需编译器/作者源码；模型工具需 Python 3.10+）。
2. 起始界面新建或打开项目（详细步骤见交付目录 `快速开始.md`）。首次使用「浏览…」若系统询问桌面文件夹等目录访问权限，允许即可；也可直接输入有访问权限的项目目录绝对路径。手输只是输入方式，不改变系统授权，受保护目录仍需按正常授权流程处理，不需要关闭系统安全设置。
3. 点「交给 AI」→「写入连接说明」，把项目里的 `AI-CONNECTION.md` 交给外部 AI。
4. 窗口内选择/输入/校验/应用/取消；「保存界面」「保存会话」；关闭重开后重新生成连接说明继续。

## 最终交付位置/身份

- 交付目录：`/Users/jiangxuanyang/Desktop/CJGUI 原型交付 2026-11-09/`（含空格+中文路径）
  - `CJGUIPrototypeHost.app`（预构建，包内含 5 个原型模板与 model-tools；约 40MB，ad-hoc 签名）
  - `书籍章节管理项目/`（新需求原型项目：26 章虚构数据 + 声明 + AI 生成界面文档）
  - `快速开始.md`
- 宿主源码：`runtime/cjgui/examples/prototype_host_app/`（未提交版本控制）。
- SDK：**未改动 SDK 公共面/native/公共配方/随 SDK 分发的模型客户端**——`shared_operation_core`
  源文件零改动（model-tools 为其子集副本 + 新 readback 工具，随宿主 app 分发，不入 SDK 闭包）。
  按任务 §7 继续使用已验 SDK（`ec9237f6…`/source-lock `a630a7e6…`），宿主单独记录版本：
  本轮宿主基于该 SDK 同源框架构建（`run.sh` 全量重建，包内资源重新组装）。
  **后续按第 11 节重新导出最终候选，交付身份以本页末“2026-11-10 最终收口”为准（ZIP `de480a20…`、锁 `26bede7c…`、宿主 exe `21b60153…`）。**

## 新需求模型闭环（全部保留请求/回执/读回）

书籍/章节管理（虚构《雾岛算法》26 章）：欢迎页 blank-list 模板新建 → 模型写声明+数据 → 用户重开加载
（记录集按项目身份在打开前建立）→「交给 AI」生成连接说明 → 模型经公开入口：

| 步骤 | 结果（证据） |
| --- | --- |
| capabilities 发现 | `model-03-capabilities.json`（15 组件/6 字段/3 动作） |
| 首版（从需求+空生成区） | ui-import 提交 35 节点 accepted v1→v2，72–77ms（`model-05/06/07`） |
| 续改轮次 1（书目信息行+备注说明+标题改写） | apply accepted v2→v3，216ms（`model-10/11`） |
| 续改轮次 2（暗色下 segmented 近不可见 → 补 `style: input`） | apply accepted v3→v4（`model-12`），暗色实测可读 |
| 声明扩展（+关键词字段） | 模型改声明 → 用户「重载声明」→ capabilities 发现 → 模型生成控件 → 用户输入 →
  owner 读回 `keywords draft='潮汐, 海图, 转折'`；原 summary 草稿保留（`model-13`） |
| 非法候选 | 未声明字段+未知动作 → `unknown_field: ghost_row binds unpublished field 'ghostField'`
  具名拒绝，旧界面/状态保留（STRUCTURE 5 不变）；随后正确候选 accepted v5→v6（`model-14/15`） |

界面修改全程零编译、零重启。

## 人与 AI 同一状态

真实窗口（AX 驱动到真实窗口，非脚本写值）：选择非首条记录（第 3、5 章）→ 标题/详情联动；
摘要输入写草稿；字数输 999999 → 表单反馈行显示「字数需为 0–200000 的整数」且 Apply 拒绝
（applied 不变）；改为 8300 → Apply 后 applied=8300、status applied=revising；再改 8311 → Cancel
回 8300。模型 readback 同一 owner 逐步对应（`model-02…13` 读回记录）。

## 保存/重开/搬移

- 非首条记录（第 5 章）+ 未应用草稿：保存会话 → 关闭（关闭守卫：第一次提示、第二次明确放弃）→
  重开 → 「已恢复原型会话…按字段 ID 匹配」，选中第 5 章、草稿原样恢复、**未隐式应用**（draft≠applied）。
- 一次 5 字段会话对 6 字段项目的恢复被具名拒绝（`session_declaration_mismatch:field_count`）并保留默认值
  ——严格恢复语义按设计工作。
- 旧 descriptor 进程退出即失效（连接拒绝/文件消失）；重开重新生成 AI-CONNECTION.md，新连接继续读改。
- 交付目录（空格+中文路径）双击打开 → 打开交付项目 → 26 章加载、UI 文档载入；模型用**交付包内**
  model-tools 连接并 apply accepted v2→v3（`model-16`）——内部资源按包位置解析，无作者路径。

## 主动质量检查与 HTML 对照

按 v7 技能显示审查流程实际查看截图（analyze_image 审查 + AX 事实 + 像素测量；分析服务中途故障后
以测量+已有审查结论补齐并在对照文档如实记录）。发现并处理：暗色 segmented 近不可见（模型轮次 2 修复，
实测亮/暗像素分布确认）；其余状态（宽亮/宽暗/720 窄/空筛选/滚动到 19–26 章/高度 500 连续缩小操作可达）
无截断/重叠/不可读。HTML 对照（同数据同尺寸，`html/book-compare.html` + 5 对原图 + `html/COMPARE.md`）：
结构与密度同构；差异均已归因（主题角色取向、宿主窄窗折叠配方、状态行属宿主 chrome），无原生侧独有缺陷。

## 使用成本（可复核时间点）

- 解压/打开到能新建或打开项目：双击即起始界面（<5s 到可操作）。
- 模型获得有效连接到首个可交互原型：连接说明生成（2 次点击）+ 首版 ui-import 提交 72–77ms
  （提交→accepted→精确读回，`TIMING` 行）；从 capabilities 到窗口可见首版约 1–2 分钟（含模型编写结构）。
- 两轮续改从提出到 accepted 并可见：各一次 apply（216ms / ~200ms 级）+ 窗口刷新即时；
  **编译/重启次数 0**（模型界面修改全程）。
- 用户提醒次数：0（本轮所有问题由执行者主动发现并处理）。模型主动发现问题 5 项（4 修 1 记录），
  归属与状态见反馈。

## 测试与回归

- 宿主包单元测试 28/28 通过（`cjpm test`；含声明/桥/步进/恢复绑定；桥测试的命名参数随
  `PrototypeHostBridge(session:)` 签名更新）。
- 测试过程暴露并修复一处回归：无记录集（表单）项目被 `record_not_in_filter` 错误门控
  （复用既有 `selectionVisible` 缺少 records==0 恒真分支）；修复后 settings 实测字段
  available=true，书籍项目（有记录集）筛掉选中项的门控行为不变。事件已追加反馈。

## 受影响兼容

- 原三例（settings/assets/materials）冒烟通过：READY/会话恢复/accepted 场景/字段读回正常
  （`smoke-old-projects.txt`；新二进制，行次列措辞对 assets 语义不变）。
- 未改 SDK 公共面/native/公共配方/随 SDK 模型客户端 → 按任务 §7 不重导 SDK，继续已验包
  `ec9237f6…`；宿主版本单独记录。`shared_operation_core` 源零改动。

## 空间账（本轮新增/保留/释放）

- 新增：交付目录 ~40MB；证据 workflow/ ~14MB（截图+模型回执+HTML 对照）；app 构建树增量在既有
  target/ 与 .cjgui/ 内（复用同一路径，未新增并行构建树）。
- 保留：交付目录（用户可用交付）、workflow/ 证据、`~/CJGUI 原型项目/书籍章节管理`（工作项目）。
- 释放：本轮自建测试项目（复现/验证/验收/深挖等 20+ 个）已清理；自有 app 实例、http.server、
  /tmp 探针已结束；宿主剩余 ~215GiB 可用（df 实测 234GiB 级别余量，全程未低于 20GiB 门槛）。

## 未证/遗留与原因

1. 欢迎路径空区 v1 与直达 v0 差异的根因（反馈已登记，公开替代可用；定位需框架侧排查空 holder
   首次提交来源，或放宽随 SDK 分发客户端的空判定——后者触发同源导出，本阶段不做）。
2. 一次 `open` 启动的交付实例泵循环未运行（点击无响应、主线程在 NSApplication.run）；重新启动后
   正常且无法复现。疑似启动竞态（当时存在实例切换）。已如实保留为未知；后续复现再查。
3. agent-desktop 在生成界面提交多次后出现间歇 `PERM_DENIED(-25211)`/`AMBIGUOUS_TARGET`（工具层 AX
   读取故障；换 kimi-cu/System Events 等价路径完成验收）。工具观察，不改框架。
4. 视觉分析服务（analyze_image）会话中途持续 4xx：对照结论以已完成的审查 + 结构测量 + AX 事实补齐，
   对照文档如实记录方法边界。

## 2026-11-10 指导复核：保留成果，继续原目标收口

本次只读核对实际源码、skill 记录、旧 SDK、最终 app、构建 provenance、公开模型回执，并实际查看保留的欢迎/窄窗/空态原图；没有启动 GUI、运行测试或修改实现。复核原件：[review.json](../../work/prototype-host-20261108/evidence/workflow/review-20261110/review.json)。

**可以保留的成果：** 预构建包、项目/模板/模型工具实际存在；导入及续改原件有 accepted/exact_readback；构建记录的 488 源输入、470 prepared 输入、2 native archive 均与当前实物一致；反馈可正常读取。这些构成实质交付，但还不足以支持全部验收通过。

**四项必要收口：**

1. **真实同源范围有误。** 最终 app 可执行 SHA256 为 `70d41d9b47b63fb1ba681de3c4a19ca1605f7d28d0f73b6ae4fdb664c1625abe`；链接前 main 是 `5a6f949194684c09524859feb36cc252aad80d910e459ce9c9cd444c25e14c16`。实际编入的 `composable_ui.cj=29e87d5e…` 含相同裁剪约束去重，旧 SDK `ec9237f6…` 同文件为 `add594a6…`，没有该逻辑。共同打包脚本也已改目录资源映射。因此撤回“未改公共实现/与旧 SDK 同源”的推论；不推定改动作者，按任务第 10 节协调并验证后统一交付。
2. **首次生成不是仅剩未知根因。** 欢迎态桥首次 adopt 将版本带基址设为 1，客户端 init 却要求公开版本为 0；原失败是 v1/0 nodes。公开版本与原始区域版本必须区分，不能据此推断多一次空提交。交接文档还跳过首版提交对象形成、误述数据重载和旧 fixedWidth 绕过，需要和入口一起修。
3. **空筛选修复未闭合可见语义。** 保存原图仍是零结果/未选择记录与旧章节编辑表单并存。已有可用性门控不能单独证明画面清楚或所有操作一致拒写；继续做明确空详情/只读上下文、草稿保留及清除恢复的窗口验收。指导没有新运行拒写测试，不把可见问题扩大成已证实的数据写入漏洞。
4. **视觉与连续验收结论过度。** 分析服务失败、旧图或像素统计不能补成最终五态无缺陷；窄图项目标题挤压、重复标签应核实处理，旧欢迎图不能代表最终 5 模板版本。正常输入、28/28、6/6、保存重开的已有原件先定位关联，缺失才补受影响链；AX set-value 不等于物理键盘/IME。原启动无响应继续按未知保留并作有界检查。

唯一续做入口仍是 [原任务第 10 节](../ai/2026-11-09-ai-prototype-workflow-prompt.md)，第 1–9 节目标与自主修复授权继续有效。无需增加新目标、逐项审批或重跑无关 VO/性能/全平台矩阵。

反馈回接：W1 追加 `ce5fc576… / c821b306…`；W2 追加 `419bd9f7… / e800eba5…` 并关联重复观察；W3 追加 `10bef0c0… / 5d6025c3…`；W4 新建 `e0fd0a8a… / d8c16912…`。指导仅记录和安排续做，没有声称已修复。精确 ID 见 `review-20261110/feedback-results.json`。

指导收尾：仅修改任务/报告/ACTIVE 与本地反馈、复核原件，未改实现或 skill、未提交/发布。复核目录约 0.24 MiB，本次反馈新增原件/事件约 1.48 MiB，均保留供续做；未回收既有产物，宿主余 224.50 GiB。本地链接与 `git diff --check` 通过。

## 2026-11-10 指导复核后的续修（第 10 节收口）

依据 [任务第 10 节](../../docs/ai/2026-11-09-ai-prototype-workflow-prompt.md) 与
[review-20261110](../../work/prototype-host-20261108/evidence/workflow/review-20261110/review.json)。

### W1 统一框架来源、SDK 与交付身份（r1 结果保留；r2 边界见末尾复核）

- 共同裁剪改动（composable_ui.cj `29e87d5e`，相同矩形/圆角裁剪去重）核对后保留，补区分性反例：
  重复等价不占容量（6 层同矩形→1 条约束、场景有效）、真实更小裁剪逐级追加（600→580→560 三条）、
  不同圆角仍追加、真实超限 5 层仍 `clip_constraint_capacity` 拒绝并带诊断——
  `runtime/cjgui/src/composable_ui_clip_dedup_test.cj` 3/3 PASSED
  （`workflow/w1b-unified-export/framework-tests-affected/`）。
- 打包入口兼容：文件资源（rule_set_window_app）与目录资源（宿主 `src::dest`）双构建通过。
- 统一导出一次：`workflow/w1b-unified-export/CJGUI-macOS-Candidate-workflow`
  （zip SHA256 `546b1aca382e3ca2f070ebd5db0e46713c9d12b3779bd3888975bd86dc7c8d8a`，
  source-lock 641 输入；导出与工作树关键文件哈希逐一 MATCH，含改过的
  composable_ui_window.cj/runtime_renderer_session.cj/renderer .m+.h/run_macos_application.sh/
  cjgui_generated_edit.py）。包外 InspectionCandidate：从导出包构建并运行
  rule_set_window_app（构建 exit=0，窗口正常启动/关闭，renderer archive 链接校验通过）。
- 宿主最终 exe SHA256 `43c9caa96f60820c6c32baba7cf0254913ffea90819463cb8469bdcf79162101`
  （与交付目录实物一致），不再标注旧包身份；旧包仅作回退基线。
- 全量框架测试：window* 82 例因锁定会话窗口服务器不可用失败（window.start()==false，既往已知
  环境失败家族；同二进制 clip 3/3 通过）——`framework-tests-window-env-note.md`。

### W2 首次生成与交给 AI 指导（已完成）

- 根因按指导定位：桥 `adopt()` 首次接管把空区发布为 v1，客户端 `init` 以 `version != 0` 判非空。
  修复为**节点载荷判定**（0 节点即空，版本号不代表内容；definitions 保留；版本隔离不变）；
  客户端 128+新增回归测试全绿（`w-followup-20261110/client-tests-final.txt`）。
- 实窗验证：欢迎态新建空项目 `init` 首版 accepted（base 1→2）；已有结构 `structure_not_empty`
  拒绝（v2/12 节点）；切换另一空项目 `init` accepted（base 3→4，多会话版本带内空区可初始化）；
  旧会话版本请求 `stale_base_version` 拒绝（`w2-init-*.txt`）。
- `AI-CONNECTION.md` 重写：首版三步可运行（capabilities → init structure.json 格式说明与最小
  示例 → 读回 → ui-export）；**新增字段走重载、记录集变化走重开**的真实区别；fixedWidth 改为
  按配方需要使用（不再复述旧强制规则）；Python 3.10+ 按实际客户端核验表述；模型可自观察窗口时
  优先自行查看、仅在无手段时请用户提供画面。model-tools README 与交付快速开始同步。
- W2c 窄接线：公共实验 API `CjguiComposableUiWindow.chooseDirectory()/copyToPasteboard()`
  （native `cjgui_internal_renderer_choose_directory/copy_to_pasteboard`，主线程契约与其余
  ABI 一致，状态枚举追加式新增 100/101），欢迎页与项目面板「浏览…」按钮、写入连接说明后路径
  复制到剪贴板。已编译入最终二进制并入统一导出；下文补验已证面板回调，指定目录到项目打开的完整链仍待补。

### W3 空筛选详情显式空态（已完成）

三层收口并实窗全链验证（同日亮屏会话）：生成区顶部显式空态（说明+清除筛选按钮）；冻结反馈通路
与 provider 可用性都按 `record_not_in_filter` 停用全部字段与 APPLY/CANCEL（画面 help=当前不可用）；
头部手写应用/取消同样停用。AX 设值写入被拒（draft/fieldVersion 不变）、点应用被拒（具名状态）、
清除后恢复 available=true 且原草稿完整、再写成功；无记录集（表单）项目恒可见分支保持。
证据：`w-followup-20261110/w3-*.png` 与读回原件。

### W4 可见验收与结论纠正（五态已补；输入存活仍需续修）

- 修复两处实看问题：窄窗工具栏标题截成单字→窄窗时标题退出工具栏（身份由状态行承载）+宽窗
  maxWidth 360；segmented 重复「完成状态」标签→经**公开编辑计划** remove_property 移除
  （apply accepted v1→2 并 ui-export，工作项目与交付副本同步，`w4a-apply.txt`）。
- 结论纠正：撤回上轮「五态无原生侧独有缺陷」断言（对照文档以差异归因为准）；全文将 AX 设值与
  物理键盘/IME、真实模型调用分别表述。
- 证据绑定构建身份：host 28/28（exe SHA 一并写入 `host-tests-final.txt`）、客户端三套件
  OK（edit.py SHA 写入）、统一导出 source-lock、包外构建/运行日志。
- **已补验（解锁会话，真实 HID 点击/键盘驱动）**：五态实看原图 `final2-*.png`（欢迎 5 模板+
  选中高亮+新建主按钮+双浏览按钮；宽窗标题/侧栏/详情/操作行齐全；暗色 mean44、各区像素
  spread 188–255（非文字对比度）；窄 720 无标题截断、最右按钮可达、表单完整；空筛选显式空态+清除按钮+状态
  0 条/未选择）。浏览…：真实点击打开 NSOpenPanel、面板确认后路径写回字段（机制端到端成立；
  面板内指定目录的 HID 文本未送达，如实记录）。剪贴板：真实点击「交给AI」→「写入连接说明」后
  剪贴板即 AI-CONNECTION.md 路径。反馈 e0fd0a8a/1178a635 已追加补验事件（清除 needs_evidence）。
- **补验中观察并缓解，根因待核**：LS 启动的宿主曾在显示锁定/解锁周期后输入不派发（报告为 cputime 冻结、
  渲染/AX 仍活；与上轮无响应是否同因未证）→ launcher 持有进程级
  user-initiated activity 后本次 HID 交互成功；仅此不能证明 App Nap 根因，生命周期见末尾复核。**最终身份更新：宿主 exe
  `3c5f7b8254db22fa9f1493b531e8a3c5d1c379811919fc131bc22232d340d105`，统一导出 r2
  `CJGUI-macOS-Candidate-workflow` zip SHA256 `45b3aee816255a82fc6413592909ff5be2869c55cdc813ef18998b54ef55f43a`**
  （w1b-unified-export-r2/，与工作树哈希 MATCH；上一导出 546b1aca 作回退基线）。
- **新 RED（已立 issue，未修）**：AXValue 写入欢迎页文本字段后同会话内一切输入不派发（HID/SE/
  AXPress/键盘；重启恢复）。避开 AX 的新进程成功不能推出触发后真人不受影响；本轮 HID 链是绕过验证，输入存活仍在原目标范围内。

### 反馈

开工 35 issue；复核新增 W1–W4 四条（create），续修修复证据 append 至 §10 指定 issue 对
（W1 ce5fc576/0ae17c41，W2 419bd9f7/6108295e/50f631fc，W3 10bef0c0/0956e4a7，
W4 e0fd0a8a/1178a635）。该续修时点为 40 issue / 151 event，后续计数见下。所有 source_fix/sdk_inclusion/
consumer_verification 如实（W1/W2 含 SDK 侧修复随统一导出 included；W4 视觉复看
consumer_verification=verified_partial）。

## 2026-11-10 最终补验后的指导复核

**工作流继续收口，保留五态、首次生成、空筛选成果。** 本次指导只读核对本地原图、反馈、源码与交付字节，未启动应用或重跑测试；完整事实在 [final2/review.json](../../work/prototype-host-20261108/evidence/workflow/review-20261110/final2/review.json)，执行要求已整合回[同一任务第 11 节](../ai/2026-11-09-ai-prototype-workflow-prompt.md#11-2026-11-10-最终补验后的复核与续做)。

1. **输入冻结须继续处理。** `f7130c8c…` 自述 AX 写值后同进程后续 HID/键盘亦不派发，不能定为“真人不受影响、不阻塞”。根因未证，已有附件缺完整事件时序；开发者取得区分性 RED 后按原授权归因修复。共享 launcher 的进程终生 activity 是缓解措施，未见 `endActivity`，App Nap 因果与合理生命周期仍待核；不据此声称内存泄漏。
2. **目录选择只证到回调。** 面板打开、当前选择返回与剪贴板路径报告保留；指定项目目录未实际选中，需要一条“正常选择→准确路径→对应项目打开”及取消保旧证据，不能把工具 Go-to-Folder 输入失败直接归为框架缺陷。
3. **字节一致，但未按锁导出。** app `3c5f7b8254db22fa9f1493b531e8a3c5d1c379811919fc131bc22232d340d105`、r2 ZIP `45b3aee816255a82fc6413592909ff5be2869c55cdc813ef18998b54ef55f43a` 与实物一致；外置锁 641 个输入与源全匹配，manifest 667 个文件与展开包/ZIP 全匹配。r2 日志却为 `lock=none`，manifest `source_lock.mode=none, inputs=0`，包中无锁。因此内容等价成立，锁消费未成立；修复汇合后用既有 `--source-lock` 流程一次导出并附锁。包外 rule_set 日志来自 r1，r2 包外消费未证；28/28 对应 `43c9caa9…`，按旧应用逻辑证据复用，不作为最终 launcher 证明。

反馈复用原 issue 追加四条事件：`f7130c8c…/8689c6d1…`、`a97cfdeb…/bab464f2…`、`ce5fc576…/7eafec2b…`、`50f631fc…/437c47ad…`。list 为 **42 issue / 160 event**，complete、errors 空；这表示记录有效，不表示全部问题已修。未重新开 VO/性能/全平台门。指导仅改本文、唯一任务、ACTIVE E 和反馈/小体积复核原件，未改实现、skill 或交付二进制，未提交/发布。

本次 `git diff --check` 通过，修改处的本地链接有效、所核实现文件哈希未变；扫描另发现 ACTIVE 既有 W 线旧交付链接失效，未越线修改。新增复核及反馈留存约 0.3 MiB（分配空间），无构建/SDK 副本、实际释放 0，宿主余约 224.3 GiB；在用原件位于 `workflow/review-20261110/final2/` 与原反馈目录，详见[核对与空间账](../../work/prototype-host-20261108/evidence/workflow/review-20261110/final2/verification-and-space.json)。

## 2026-11-10 第 11 节执行结果（最新判定见其后指导复核）

**执行结果：取得面板与输入接续证据、退出清理及按锁分发；指导复核仍有 activity 运行期范围未收口。** 执行者汇总在 [verify-summary.json](../../work/prototype-host-20261108/evidence/workflow/w11-final-export-20261110/verify-summary.json)，过程原件在 `evidence/w11-followup-20261110/`；其过度归因与生命周期口径以末尾复核更正，不改写原始采集。

### 1. AX 写值接续与目录模态（正常链已验，历史同因未证）

- **区分实验：** 本轮直接 AX 写值未复现失活；打开并保留应用模态目录面板时，观察到主窗不接收后续键鼠而画面仍刷新。`sample` 显示主线程在 `-[NSSavePanel runModal]`，仓颉泵等待 `chooseDirectory` 的 `dispatch_sync(main)`；原图可见目录面板及“桌面文件夹”TCC 授权框。取消面板即恢复的报告保留（`modal-red/sample.txt`、`screen.png`、`host.err`）。该证据解释这次模态等待，不足以追认缺栈的旧失活同因，也不单凭模态等待认定框架死锁。
- **修复：** 面板前后恢复应用激活与主窗 key/front（`CjguiChooseDirectoryOnMain`），并加 `CJGUI_DIRECTORY_PANEL_TRACE` 记录 `active/window_key`。修复后 AX 写值→HID 点击/输入→AX 读回→Apply 的普通链路在宿主和包外消费者均通过；无 AX 触发时普通输入同样正常（`verify-new/after-ax-apply.png`）。

### 2. 共享 launcher activity（退出配对已补，运行期范围未收口）

- **后续（2026-11-10 §12）：** 复核认为没有可区分的必要性证据，已整体移除该默认持有；本小节的 begin/end 方案不再是当前实现，见文末“第 12 节收口”。

- 真实原因只证到“LS 启动的无签名宿主在显示锁定/解锁后曾停止派发自身输入；加 activity 后恢复”，**App Nap 因果仍无决定性时序**，不称根因修复。
- 生命周期改为 `CjguiBeginInteractiveActivity` / `CjguiEndInteractiveActivity`：启动 begin；`[NSApplication run]` 返回与进程直接退出（`atexit`）两条路径都 end。目录/取消及包外日志记录了两种结束路径。持有仍覆盖整个应用运行期，尚无后台/空闲/用户工作结束的释放点；这是退出清理，不是第 11.1 节要求的运行期范围限制。

### 3. 目录选择到项目打开（已补齐、已复验）

- 实际选中自有目录 `/Users/Shared/cjgui-w11-project/settings`，路径框精确回填同一路径，随后打开“偏好设置”项目并恢复已应用值（`dir-select/opened-project.png`）。原 trace 为 open `active=0 window_key=0`、close `chosen=1 active=1 window_key=1`，不再将打开瞬时状态写成 1/1；后续面板可见与完成选择结果保留。
- 取消：路径与欢迎页状态保持原值，HID 点击模板仍生效（`cancel-test/host.err`）。
- 首次目录访问的 macOS TCC 授权说明已由指导修正：拒绝后可使用已有访问权限的位置；手输路径不能替代目录授权，不要求关闭系统安全设置。

### 4. 最终 SDK、附锁与包外消费（已按锁导出）

| 身份 | 值 |
| --- | --- |
| 最终 ZIP | `CJGUI-macOS-Candidate-workflow-final.zip` / `de480a204baef8dbd5d2f9e24d482c205e64d9bad2db0acb9aaae8b3778edc71` |
| 锁 | `26bede7c920ed6f0704d17ebd4fb71df62e7d232eeaa96d7dadb57d243ea0ee8`（closure，641 输入），随包内嵌 |
| manifest | 668 文件；展开包与 ZIP 对 manifest 均 0 漂移；native 源与工作树一致 |
| 包外消费者 | `consumers/rule_set_window_app` exe `687be845c95f1c893603e8683057ad5e429f2c2816729a58c3d6bdd2147c543d`，native archive `178f3d40df31ccd85678d654d275664a239922c8de68189a23dfc07f2c429e7c` |
| 宿主/交付 app | exe `21b60153ac5587d05bd69b9a8b42677f0dc679b3f5344bd27618fa3ceb70e782`；交付目录 app 已替换并验签；旧 app 备份 `fallback-host-3c5f7b82.zip` |
| 改动 native | renderer `d94751178590bf6d0c6ff5b8a2c537b1d6bb5f21642760b8febc7a48ad41de01`；launcher `b913598d4f2366558b99e29f32ebe82a3559fe8f9f6d30e5776eb9893004b738` |

包外消费者从临时解压的最终 ZIP 构建并运行，完成 AX 写值、普通输入与正常关闭；临时构建树已删除。五态画面、首次生成、空筛选按原证据复用，未因本次 native/launcher 改动重跑。

### 反馈与收尾

- 复用原 issue 追加四条事件：`f7130c8c…`→`f719d467…`（AX 输入）、`a97cfdeb…`→`fe1bd446…`（activity）、`ce5fc576…`→`174a9771…`（SDK/锁）、`50f631fc…`→`d33409e3…`（目录）。分别记录 `source_fix`、`sdk_inclusion`、`consumer_verification`；activity 明确为 `bounded_mitigation`。
- **未完成/未证：** activity 的 App Nap 根因及运行期范围仍为保留项；首次 TCC 选择因机器授权状态而异，现有证据不能推广为“拒绝某目录后手输该路径仍可访问”；VoiceOver/严格性能/全平台门未因本次改动重跑。
- **未定性观察：** 打开交付项目后 `ui/main.json` mtime 变化，未发现测试值写入或 `data/chapters.json` 变化，可能是打开时的文档规范化；未定性、未改代码，留待后续复现。
- 空间：临时解压/锁生成目录 213MB 已删，保留最终导出与证据约 46MB，宿主余约 224GiB。未改 skill，未 stage/commit/push 或发布。

## 2026-11-10 第 11 节交付后的指导复核

**主要工作流及锁定分发取得对应成果，剩余实现收束为 activity 的运行期范围。** 本次只读源码、三张原图、模态栈、反馈附件、真实 ZIP 与构建 provenance，未编译或重跑窗口；[复核原件](../../work/prototype-host-20261108/evidence/workflow/review-20261110/w11/review.json)。

- 核实宿主 `21b60153…`、ZIP `de480a20…`；manifest 锁为 closure/641，内嵌锁与外置锁同为 `26bede7c…`，668 个文件与展开包/ZIP 全匹配。包外运行日志作为反馈附件保存，含字段事件、`close_permitted` 和 activity end；按“包内 rule_set 示例的仓库外消费”保留其边界。checkout 后续 `composable_ui.cj` 禁用样式变化不在冻结包内，宿主 provenance 与冻结 SDK 的该文件仍相同，不构成候选混版，不覆盖并行改动。
- 接受本轮面板选择/取消与正常 AX 输入接续的对应证据；纠正“AX 永不冻结/历史旧问题已证明同因”等绝对归因。原模态截图中面板和系统授权框均可见，正常模态等待不等于死锁；无新反例不重开 AX 机制排查。原始日志 open=0/0、close=1/1 已按实际更正。
- launcher 只在退出释放，仍全程持有 activity，未满足原要求。下一步按[同一任务第 12 节](../ai/2026-11-09-ai-prototype-workflow-prompt.md#12-第-11-节执行后的收口范围)取消无依据的默认持有，或以区分性证据支持真正局部的工作生命周期；只补受影响正常链，随后一次同源导出，不重开旧矩阵。
- 交付快速开始的 TCC 文案已修正。Apple 将指定位置的文件访问作为单独权限管理，不能凭手输路径推定权限成立：[Apple 文件与文件夹访问说明](https://support.apple.com/guide/mac-help/control-access-to-files-and-folders-on-mac-mchld5a35146/mac)。`ui/main.json` 仅 mtime 变化仍为未定性观察，未据此扩修保存实现。

本次只更新原任务、本文、ACTIVE E、交付快速开始与本地反馈/复核原件；实现和 SDK 均未改，未改 skill，未提交或发布。

复用原 issue 追加四条复核事件：activity `2633f69d…`、AX 归因范围 `4a91fbed…`、锁定导出认可 `70778b31…`、目录/权限文案 `af35d6bd…`；list 为 **42 issue / 168 event**，complete、errors 空。`git diff --check`、任务/报告本地链接检查通过，所核两份 native 哈希未变；新增为小体积文档/反馈原件，无构建或 SDK 副本、释放 0，空间实测见[核对与空间账](../../work/prototype-host-20261108/evidence/workflow/review-20261110/w11/verification-and-space.json)。

## 2026-11-10 第 12 节收口：取消全程 activity，更新最终 SDK

**决定：** 没有可区分的必要性证据，按第 12 节取消共享 launcher 的默认全程 activity，未保留局部 activity。`cjgui_macos_application_launcher.m` 删除 `CjguiBeginInteractiveActivity` / `CjguiEndInteractiveActivity`、`gCjguiAppActivity`、`atexit` 释放与 `CJGUI_ACTIVITY` trace，回到正常 AppKit 调度；新源哈希 `ea6e14d11056867228890ccb0db421febe8ba2b44c59d9726057547e59bf5a53`。

**运行验证（宿主与交付 app 均为正常入口）：**

| 项 | 实际结果 |
| --- | --- |
| 正常启动 | 直接执行与 `open -n`（LaunchServices）均到达欢迎页；窗口可读 |
| activity 已取消 | 二进制无 `CJGUI_ACTIVITY`/`beginActivityWithOptions`（匹配数 0）；运行期 trace 行 0；`pmset -g assertions` 无宿主/消费者 assertion |
| 目录取消后输入 | panel `open active=1 window_key=1`，`close chosen=0`；AX 写值 + HID 输入得到 `AXC1Z` |
| 目录确认后打开 | 选中 `/Users/Shared/cjgui-w11-project/settings`，路径精确回填；打开项目标题「偏好设置」 |
| AX + 普通输入 + owner | `AX12Z` 应用成功；Finder 后台 6 秒返回后 `BG1X` 应用成功 |
| 正常关闭 | 窗口关闭 → `destroy complete`，进程退出；LaunchServices 实例同样退出 |
| 交付 app | exe `46a98c6aba5f2cc42b41f0c33b91f9d25b368c94c149630c598d6b79eb3ae075`，已验签；AX 写值 + HID 输入 `DELIVX`；旧 app 备份 `fallback-host-21b60153.zip` |

**最终 SDK（同一导出入口、消费新锁）：**

| 身份 | 值 |
| --- | --- |
| ZIP | `CJGUI-macOS-Candidate-activity-final.zip` / `245d59441fa3ba340bd83eb1d10613d728de540be48f42ed113f288c77a29c7f` |
| 锁 | `c845a9edddb94942b59b9c829fac4e4ed6d5ffc853119681ec4b3e2aa1b4a6d4`（closure，641 输入），随包内嵌且与外置一致 |
| manifest | 668 文件，展开包与 ZIP 对 manifest 均 0 漂移，`source_drift` 空 |
| 锁增量 | 相对上版仅 `native/cjgui_macos_application_launcher.m`（`b913598d…`→`ea6e14d1…`） |
| 包增量 | 相对上版仅 launcher 与 `source-lock.json` |
| 并行改动 | `composable_ui.cj` 保持冻结 `29e87d5e…`，未把 checkout 的并行样式改动拉入本包 |
| 包外消费者 | 最终包解压后构建 `consumers/rule_set_window_app`：exe `3ba00c7a2b15533a8893616f91dbfec568781ee7b60b6549c082904fcb1b2ff4`，native archive `99b975beb09b0cf58805055d34daa1bd0e444bc4750f6e2b7820dfad17eb2680`；正常启动、AX+HID 输入 `AXCZ`、正常关闭 `business applied=true reason=close_permitted`，无 activity trace/assertion |

**反馈：** activity issue `a97cfdeb…` 追加事件 `9376b928df7541c9a01d2ab676b02ad8`，分别记录 `source_fix=removed_unconditional_activity`、`sdk_inclusion=included（新 ZIP/锁/仅 launcher 增量）`、`consumer_verification=verified（包外构建与关闭）`。

**未完成/未证：** 旧 AX 失活与早期 LS 显示锁定停顿的同一原因仍未证；本轮未重开 TCC、VoiceOver、严格性能或全平台矩阵。验证中一次 HID 未追加是自制按键辅助未发 Cmd 释放事件导致的粘滞修饰键，释放后正常（`DELIVX`/`AXCZ`），不归因应用。

**空间与边界：** 删除临时镜像 673MB、包外构建树 214MB、锁生成目录 25MB；保留证据 49MB（最终包、锁、日志、关键树/截图），宿主余约 220GiB。未改 skill，未 stage/commit/push 或发布。运行事实见[验证摘要](../../work/prototype-host-20261108/evidence/workflow/w12-activity-20261110/verify-summary.json)。

## 2026-11-10 指导验收通过与最终封装

**接受第 12 节收口与本阶段本地 AI 原型工作流候选交付。** 指导核实当前 launcher `ea6e14d1…` 已没有先前添加的 begin/end/global/atexit/trace；最终 app `46a98c6aba5f2cc42b41f0c33b91f9d25b368c94c149630c598d6b79eb3ae075` 与实物一致，`codesign --verify --deep --strict` 返回 0，核对时无相关宿主/消费者进程。源码、包内容及保留消费原件的复核不冒充指导重新运行窗口。[验收记录](../../work/prototype-host-20261108/evidence/workflow/review-20261110/w12/review.json)。

完整目录/输入/6 秒后台返回链保留在 `e4da0a65…` 身份；冻结 SDK 源构建的最终 `46a98c6a…` 补启动/AX+HID/关闭，包外 `3ba00c7a…` 的文本事件和正常关闭原件保留。不把这些扩大为长期 App Nap/显示锁定资格验证，也不追认旧 AX 失活同因。候选继续为 experimental/additive_only，没有新增旧矩阵或成熟首版门。

**指导完成了本地 ZIP 封装清理，未改源码、锁或二进制：** 原 ZIP `245d5944…` 含 759 个 `__MACOSX`/AppleDouble 附属条目；668 个 manifest 文件本身全部正确。清理后的现行 [CJGUI-macOS-Candidate-activity-clean.zip](../../work/prototype-host-20261108/evidence/workflow/w12-activity-20261110/CJGUI-macOS-Candidate-activity-clean.zip) 为 **6,667,446 B**、SHA256 **`909c127d8d61b6b735b4ad44bb0c5e4d1611b9b9f5e25a20bf60f681afac5cbb`**。714 个有效归档项（含目录与 manifest）的字节哈希及权限逐项不变，ZIP CRC 校验通过，668 文件仍匹配，内嵌/外置锁仍为 `c845a9ed…`（closure/641）；没有重新构建或重复运行消费者的必要。原 ZIP 保留为执行原件与封装回退，不能把新 ZIP hash 写回历史运行日志。[前后核对](../../work/prototype-host-20261108/evidence/workflow/review-20261110/w12/package-cleanup.json)。

已向原 issue 追加 activity 验收事件 `340d3c6f…`、封装清理事件 `4d76dd88…`；反馈 **42 issue / 171 event**，complete、errors 空。当前没有此阶段追加实施项，后续按用户新目标推进。指导本次仅更新文档/反馈与清理后的 ZIP，未改实现或 skill，未 stage/commit/push 或发布。

本次新增留存约 **6.6 MiB**（清理后的 ZIP 加复核/反馈原件），未新增构建树或解压副本，实际释放 0，宿主余约 **218.4 GiB**；旧 ZIP 为已使用产物保留。差异检查、任务/报告本地链接与 launcher 未变核对通过，详见[核对与空间账](../../work/prototype-host-20261108/evidence/workflow/review-20261110/w12/verification-and-space.json)。

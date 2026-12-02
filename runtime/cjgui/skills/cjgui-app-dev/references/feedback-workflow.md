# 本机修复闭环（v8）

用于已报告问题的认领、接续与复核，不把普通应用开发变成逐操作登记。
观察字段与版本证据见 [feedback.md](feedback.md)。命令只用 Python 标准库，不联网、不启动模型、不控制旧线程。
`SKILL` 为实际加载的技能源；下例 ISSUE/ACTOR/TOKEN 都必须换成工具返回值或真实身份。
只走一遍流程见[速查卡](feedback-quickcard.md)；`feedback.py template NAME` 打印各命令的输入骨架
（无参仍是观察记录模板），`<…>` 是占位符，未替换会被解析器拒绝。

## 开工入口与稳定项目

```sh
python3 "$SKILL/scripts/feedback.py" report
python3 "$SKILL/scripts/feedback.py" projects
python3 "$SKILL/scripts/feedback.py" list --app "$APP" --todo --compact
python3 "$SKILL/scripts/feedback.py" list --query "组件 症状" --compact
python3 "$SKILL/scripts/feedback.py" who-owns --path /实际/文件或目录
python3 "$SKILL/scripts/feedback.py" show --issue ISSUE
```

`list --todo --compact` 是日常工作入口：按账本字段收起正常完成项，以及尚未认领且
`legacy_status_unreviewed` 的历史项；有新增观察的完成项、返工、待复核、认领中、待指导、
等用户和暂停项仍显示。完整历史继续用 `list`、`list --query` 和 `show`，不因待办视图隐藏。
不要按标题里的“已解决”批量关单，状态只认 workflow 字段。

`who-owns --path PATH` 只读查询与文件或目录冲突的有效认领，输入实际绝对路径，
可用 `--project ID` 限定项目。返回 issue、执行者、状态、代次和命中的 scope 路径，不返回 token；
目录认领覆盖其子文件。它和 claim/amend-scope 使用同一路径匹配函数。
查询全程只读：已有账本以只读连接打开（`PRAGMA query_only`），不建库、不建表、不迁移、不改权限，
也不改变任何认领。指定路径下没有账本时返回空 owners 并说明，目录保持不存在。
缺 `root_events` 等与本查询无关的表的旧库照常可查；缺 workflows/issues/links 等本查询要读的表，
或文件不是 SQLite 账本时，明确提示先运行一次普通读取命令（如 `list`）初始化或升级。

默认根 `~/.cjgui/feedback`，也可用 `CJGUI_FEEDBACK_HOME` 或每条命令 `--hub`。
同一电脑的线程必须使用同一根；根之间没有自动同步。共享根只用于本机文件系统，不放网络共享盘。
问题原件位于 `projects/<id>/issues/<uuid>/{events,evidence}`。`hub.sqlite3` 保存认领状态、流程历史和可从观察原件重建的查询摘要。
`workflow-evidence/<sha256>` 保存按内容去重的附件。每条观察原有的附件路径通过硬链接引用同一归档文件。
备份时同时包含 SQLite、projects 和 workflow-evidence。工作中的日志和录屏由工具复制后归档。

`report` 显示一屏中文战报，`report --json` 提供机器可读结果，项目范围可加 `--project ID` 或 `--app PATH`。
问题记录按原 ID 计数，维修状态按 same_fix 归并。复核通过、打回按操作次数计数。
战报直接读取已入账内容和最近一次接入异常。新工具写入即更新摘要，旧工具直接写入目录后，运行一次 `list` 即可同步。
`list --compact` 从 SQLite 读取队列，同时检查目录变化以接入旧写入或恢复中断的事务。
扫描结果写入缓存前，以及提交或批准在事务内落地前，都会核对已登记来源的退役/恢复版本
（`root_events` 只追加，可作版本依据）。期间有来源变化就重新扫描（最多三次），仍不稳定时明确要求重试；
过期的扫描结果不会发布，既不会据此关单，也不会据此拒绝。只有本问题所属项目的来源读取异常会拦住提交/批准，
其他项目的异常照常列出但不阻塞。没有变化时，日常 `list --compact` 与 `report` 仍只读 SQLite，不取写锁。
`show --issue ID` 核验该问题和关联维修历史的原件。`audit` 逐条核验本机归档，可用 `--project ID` 限定范围。
`audit` 的 `errors` 列出归档核验失败，`intake_errors` 列出另外登记的来源读取异常。

对已有账本运行 `dedupe` 会先核对观察与附件的 SHA-256，再将内容相同的归档文件原子替换为硬链接。
旧事件字节、文件名及 issue ID 均可照常使用。中途退出可重跑，已经共享的文件会跳过。

`register --project novel-workbench --app /实际项目路径 --name "小说工作台"` 登记稳定 ID。
本机 Git worktree 用共享的 Git 目录和应用在仓库里的相对路径识别同一成员。同仓的不同成员分别登记。
已有的同成员自动 ID 作为别名，旧 ID、登记路径和历史文件仍可访问。`projects` 输出有效项目及别名。
没有 Git 的应用沿用路径登记。多个不同成员、独立克隆或搬家后需要归到一个项目时，可显式登记同一 ID。
按项目保存发现场景，按 same_fix 关联共同修复；Windows/macOS、任务名、SDK 身份不是每轮新库。
只有相同症状还不足以归并。`link --issue SOURCE --actor ACTOR --input link.json` 示例：

```json
{"target":"目标issue的32位ID","relation":"same_fix","reason":"同版反例与责任入口相同，消费场景分别保留"}
```

related/affected 只关联；same_fix 共用一份认领、失败历史和复核状态。两边有活动认领/待复核时先协调，
工具拒绝静默合并；禁止循环。同一修复可有多个消费项目，完成不自动声明所有项目已升级验证。

## 认领与修复

状态：`unclaimed → claimed → pending_review → completed`；复核退回为 `rework`。
`needs_guidance`、`waiting_user`、`paused` 分别表示需方案指导、等用户决定、用户暂停，不属于失活抢占。

ACTOR 用实际宿主和线程身份，例如 `codex:<thread-id>`，不是随意取的模型昵称。
工具按该身份约束，不会认证调用者；不能更换字符串伪装独立复核。它是合作式协调，不是权限系统或源码写锁。

认领前读原失败、最新事件、阶段交付和同版源码，先定位拟改范围。claim.json：

```json
{
  "scope":["/实际仓库/将修改的文件.cj"],
  "acceptance":"原反例不再失败；正常消费正文/版本读回相等；本轮SDK与平台范围明确",
  "history_review":"仅历史导入项必填：核过哪些旧交付，为什么本轮仍需处理"
}
```

```sh
python3 "$SKILL/scripts/feedback.py" claim --issue ISSUE --actor ACTOR --input claim.json
python3 "$SKILL/scripts/feedback.py" check --issue ISSUE --actor ACTOR --token TOKEN
```

claim 原子认领，返回 TOKEN、当前写集和代次 `generation`（`handoff` 同样返回新代次）；竞争者会看到已认领状态。scope 使用实际绝对文件/目录，
与其他执行者的活动或待复核写集重叠会拒绝。不要声明整个仓库或 target；最多快照4096文件/256MiB。
check 在实际写入前及恢复长时间中断后调用；旧 token 被交接/释放后不可再推进流程。
原生编辑工具不受它锁定，无法核实旧线程是否仍写时不要并行改同一写集。

认领后需要调整写集时，用同一 actor/token 原地 `amend-scope`，不要先释放再重新认领：

```json
{
  "scope":["/实际仓库/新的受影响文件或目录"],
  "reason":"实验后确认问题位于新的责任入口",
  "expected_generation":1
}
```

```sh
python3 "$SKILL/scripts/feedback.py" amend-scope --issue ISSUE --actor ACTOR --token TOKEN --input amend.json
```

`expected_generation` 取 claim/check 返回的当前代次。工具在同一 SQLite 事务里校验代次、
用 claim 相同的规则检查新写集、更新认领并记录调整前后 scope、代次和 reason；冲突时整笔回滚，
原认领、原 scope 和 token 完整保留。成功后代次按规则推进、token 不变，原线程继续工作。
写集真实变化会推进代次，之前 passed 的 attempt 不能再用于 submit；即使 A→B→A 回到原清单也一样，
必须按最终写集重新验证。重复提交同一清单安全：返回 `changed:false`，代次不变，既有通过记录仍有效。
同一 token 并发提交两个不同调整时，只有代次匹配的一笔成功，后到的过期请求返回 `stale_amendment`，
不会静默覆盖前一版。`release` 只用于撤回待复核或放弃认领，不能用来悄悄换写集。
响应丢失时，同一 actor/token 原样重发刚才生效的同一请求是安全的：工具认出它就是产生当前代次的那次调整，
返回 `changed:false`、`replayed:true`、原调整事件以及当前范围和代次，不重复变更、不重复记账。
判重看完整请求：同一旧代次但范围或 reason 不同，以及 A→B→A 之后的旧请求，都仍是 `stale_amendment`。

授权范围内确认的新问题可以登记、认领并修复；用户当前明确的范围/暂停仍优先。
认领不是扩权，不自动升级应用 SDK、不无依据重构框架、不调用外部顾问。

有效进展用 `progress --issue ISSUE --actor ACTOR --token TOKEN --input progress.json`：

```json
{"summary":"可区分实验排除了缓存假设，下一步检查投影","evidence":["/实际实验结果.json"],"substantive":true}
```

长构建/等待任务的实际状态用 substantive=false，只更新活跃时间，不刷新实质进展时钟。
不靠重复空汇报保住认领；正常里程碑更新即可。没有新事实不用刷记录。

## 实修轮次与失败升级

每次有意义的修复/验证结果用 `attempt`，保留失败，不按读文件/重编次数计轮：

```json
{
  "hypothesis":"本轮根因假设及依据",
  "change":"实际修改或区分实验，原反例与修后表现",
  "kind":"repair",
  "result":"failed",
  "identity":{"source":"实际源码/产物身份"},
  "evidence":["/实际RED-GREEN结果.json"]
}
```

`attempt --issue ISSUE --actor ACTOR --token TOKEN --input attempt.json` 返回 attempt ID。
kind=repair/environment/verification；result=passed/failed/inconclusive。锁屏、工具失败、单纯重跑不是实修失败。
证据在本机内容寻址归档；工作日志后来覆盖，不会丢失原尝试证据。passed 也快照本轮声明写集，
之后源码变化不得沿用其通过记录提交。假设和命令文字只作为数据保存，工具不执行它们。

### 共享状态文档只核声明的一段

多条执行线按仓库要求各更新同一份状态文档的一段（如 `ACTIVE_DIRECTION.md`）。整文件冻结会让别段的
正常更新迫使本线重交。只有调用者显式声明时，写集和 evidence 才改为只核那一段；不声明一律整文件校验，
不按文件名或扩展名放宽。在 `attempt`（以及把它列为 evidence 的 `submit`/`review` 等）的输入里加 `sections`：

```json
{
  "evidence":["/实际/回归结果.json","/实际仓库/runtime/cjgui/ACTIVE_DIRECTION.md"],
  "sections":{
    "/实际仓库/runtime/cjgui/ACTIVE_DIRECTION.md":{"headings":["当前阶段与执行状态","E · macOS"]}
  }
}
```

- 选择器两种：`headings` 是从任意一级直接父标题到目标标题的路径，到下一个同级或更高级标题为止；
  `anchor` 是唯一的 `<a id="…"></a>` 行，紧跟着标题时覆盖该标题整节，否则到下一个任意级别标题为止。
  选择器必须唯一命中；找不到或有多个命中都会拒绝，并提示加长路径或改用锚点。
- `attempt` 通过时冻结本段原文、选择器和摘要；`submit` 与独立 `review` 按同一规则重取、比对，`show` 可读回当时原文。
- 段原文按磁盘字节读取：LF、CRLF、混合换行都原样进入快照，只改本段一处换行也会被拒。UTF-8 BOM 不计入任何段；
  段尾到下一个标题之间的空行不计入内容。
- 段的边界只认真正的 Markdown 结构，即 ATX 标题和独立成行的锚点。围栏代码块（缩进 0–3 个空格，含信息串）
  和 HTML 块（含注释，按 CommonMark 的七类规则）里的 `#` 行、锚点都不算结构，示例之后的正文仍属于本段。
- 同一份文档上：改别段、在前面加行都能过；改本段、删本段、选择器变得歧义都会拒绝。
- `sections` 只对 Markdown 文档（`.md` / `.markdown`）生效。普通源码、日志、构建产物、截图误填选择器会被明确拒绝，
  既不悄悄放宽，也不改成按段。键必须是本次 evidence 中的文件，或（仅 `attempt`）认领写集内的普通文件；
  同一文件既在写集又在 evidence 时，两条校验路径都按该声明走；每段上限 256 KiB。
- 没有声明段的文件、旧提交和旧证据沿用整文件校验；已经冻结的快照按当时的选择器重取。
  认领冲突仍按文件/目录路径计算，不因按段冻结而放宽：两条执行线不能同时认领同一份文档。
- 不解析的写法：Setext 标题不当文档结构，也不会结束上一个 ATX 段（该段会把它一并包含）；
  只有 CR 的换行不识别为换行，会报找不到段；CommonMark 之外的扩展（如 `$$` 数学块）里的 `#` 行按普通标题处理。
  共享状态文档的段内不要用这些写法。

连续两次实修失败提示 rethink_method；累计三次仍失败进入 needs_guidance，不允许第四次无依据猜改。
跨线程、交接与 same_fix 归并保留累计；新模型不会清零。环境/纯验证失败不计实修次数。
重大正确性、资源生命周期或公共契约风险可提前 `hold`，不机械等待次数。
复核者能提供方案时用 `guide` 写清新证据、责任层、可区分实验、被否定的旧做法与验收，更新原任务完整提示词。
无法给出安全方案时记录建议由旗舰模型分析还是接手，并在当前对话告知用户，由用户决定；不自动启动其他模型。

hold 输入：`{"kind":"needs_guidance","reason":"具体阻塞"}`，由当前 actor/token 提交。
guide 输入：`{"decision":"resume","reason":"新依据","plan":"完整接续思路","evidence":["/指导原件.md"]}`，
由不同指导线程提交。需要等待时 decision=keep_waiting。恢复 waiting_user/paused 还需
`user_authorization:true` 与真实用户决定证据；不能把超时当批准。指导恢复后重新认领，旧次数保留，
记录该次指导已审到的失败数；之后再有失败会重新要求指导判断，不自动反复换模型。

## 失活检查与交接

默认30分钟无活跃记录提示 check_activity；120分钟无实质进展提示 review_method。
`config` 可查看，`config --input limits.json` 可设 stale_minutes/no_progress_minutes（正数，单位分钟）。
查询触发提示，不是后台定时器；无人查询时不会自行启动开发。

明确被关闭的线程可以立即检查，不必等30分钟。不能只凭文件 mtime、线程无聊天或超时判断死亡：
查看宿主线程状态，以及它启动的构建/测试/写入任务。状态未知、任务仍跑或用户暂停，不能抢占。
确认停止后 `handoff --issue ISSUE --actor NEW_ACTOR --token OLD_TOKEN --input handoff.json`：

```json
{
  "reason":"原线程已关闭，所启动任务已停止；已核对未提交改动和剩余工作",
  "checked_at":"实际检查的带时区ISO时间",
  "thread_state":"closed",
  "tasks_state":"none",
  "evidence":["/实际线程及自有任务检查.json"]
}
```

thread_state 仅 closed/stopped/completed，tasks_state 仅 none/stopped；检查须在5分钟内且晚于最后活动。
工具校验输入与代次，不能替代模型对宿主的实际检查；证据不可伪造。转交事务生成新 token，
旧线程若在检查后更新进展会使该检查失效。原工作和失败史保留，2小时无进展计时不会因换人清零。
接手者先核旧改动与证据再续修，不 reset/stash/清理别人的工作，不重跑无关已绿矩阵。

### 整组交接（成员写集互相重叠）

同一停止线程可能同时持有多条写集两两重叠的认领；那时逐项 `handoff` 会互相以
`write_scope_conflict` 拒绝，形成循环。用一次 `handoff-batch` 原子转交：

```json
{
  "reason":"原线程已关闭，所启动任务已停止",
  "checked_at":"实际检查的带时区ISO时间",
  "thread_state":"stopped",
  "tasks_state":"none",
  "evidence":["/实际线程及自有任务检查.json"],
  "issues":[
    {"issue":"<32位issue id>","token":"<该issue当前token>"},
    {"issue":"<32位issue id>","token":"<该issue当前token>"}
  ]
}
```

`handoff-batch --actor NEW_ACTOR --input batch.json` 要求：1–64 个成员、ID 不重复、
全部 claimed 且同一旧 owner、逐项 token 匹配、同一份停止检查在5分钟内且晚于每项
最后活动。只忽略**本批成员内部**的写集重叠；组外 claimed/pending_review 的冲突仍
整体拒绝。任一项校验失败或事务中途异常时整批回滚，不留下部分换代；成功后每项获得
新 token/代次，旧 token 失效，scope/acceptance/尝试和失败史保留。单项 `handoff`
继续可用；不得为绕过冲突增加无条件忽略开关。

## 提交与独立复核

完成受影响验证后 `submit --issue ISSUE --actor ACTOR --token TOKEN --input delivery.json`：

```json
{
  "attempt":"当前认领代次的passed attempt ID",
  "summary":"实际解决的问题",
  "identity":{"source":"源码身份","build":"产物身份"},
  "evidence":["/受影响回归原件.json","/本轮交付说明.md"],
  "source_fix":"fixed：责任位置和版本",
  "sdk_inclusion":"included：具体包；或明确pending/not_applicable及原因",
  "consumer_verification":"具体场景、版本、实际结果与未验范围",
  "remaining":[]
}
```

submit 只能到 pending_review，返回 submission ID。当前原件、源码快照及关联观察集合一起冻结；
待复核期间不要继续改该写集，变了就撤回、验证受影响处并重新提交。
提交与 `approve` 都在同一个 SQLite 事务里先确认扫描以来没有已登记来源被退役或恢复：有变化就重扫再判。
拒绝和成功都依据当前的来源状态，既不会拿过期的扫描结果拦住一笔本可完成的操作，也不会据此误关单。
独立复核线程运行 `list --status pending_review --compact`，show 查看所有相关 issue 原件与修复史，
核具体承诺、原失败与正常消费，不把开发者总结或测试数字当独立验证。

`review --issue ISSUE --actor REVIEW_ACTOR --input review.json`：

```json
{
  "submission":"工具返回的submission ID",
  "decision":"approve",
  "reason":"核对了哪些原件与适用条件，是否满足认领时的验收范围",
  "evidence":["/独立复核结果.json"]
}
```

该问题任何参与修复的 actor 不能自审；用户明确确认可由独立用户身份带其决定原件记录，不伪造用户身份。
approve 验证提交后源码/证据/观察集合未变化（声明了段的共享文档只比对该段），再原子标记 completed；并发复核只能有一个终态写入。
reject 附具体反例，退回 rework；仅文档/打包补交而非修复无效时设置 repair_failed=false，避免误增实修失败。
重复退回纳入同一失败历史。新的观察可追加到完成项但会提示新证据，不能自动改写旧验收结论；
确认回归用 `reopen` 附 reason、identity、evidence，保留旧通过范围后接续。

“完成”只覆盖 acceptance 和已验证版本。未升级应用继续记录未验证，未验平台不自动变绿。
没有框架缺陷也可认领核查、记录 verification passed 并提交 not_needed 的依据，由独立复核关闭。

### 声明 SDK 交付时先对照实物

提交输入可以带 `delivery`；带了，`submit` 就先逐项核对磁盘上的文件，
不符即拒绝，通过才冻结。不带 `delivery` 的工单走原流程。

```json
{
  "sdk":{"root":"/导出包根目录","manifest_sha256":"包根 MANIFEST.sha256 的 sha256","core_manifest_sha256":"可选：核心清单的 sha256"},
  "artifacts":[{"path":"/实际构建并测试的包或可执行文件","sha256":"声明值","role":"package 或 executable"}],
  "receipts":[{"path":"/构建或运行回执","sha256":"可选：声明值"}]
}
```

目前接通 OHOS 导出包（根目录有 `VERSION` 和 `MANIFEST.sha256`）。核对项：包清单与 `main_core/MANIFEST.sha256` 每一条对文件重算；
`VERSION` 的 `sdk_name` 等于包目录名，`core_manifest_sha256`、`core_manifest_entries` 等于核心清单实物；声明的包清单、核心清单、
交付件哈希各对自己代表的文件；回执里的 `core_manifest_sha256`（如 `consumer_identity_*.txt`）必须等于所声明 SDK 的核心清单，
`hap_sha256`（`hap_sha256.txt`）或 JSON 回执顶层的 `executable_sha256` 必须等于某个声明的交付件。`build-identity.sha256`
按内容识别，因此原路径与账本内容寻址归档同样处理；每个条目都会对照当前文件。每个声明的 HAP 都须由至少一份这类回执关联所声明 SDK 的
整包 `MANIFEST.sha256` 与该 HAP，不能只凭核心相同或另一个 HAP 的证明通过。报告的每个 artifact 以 `identity_status` 和
`build_identity_receipts` 标明覆盖；缺证明时会指出具体路径和哈希并拒绝该消费者交付。任何不符都 exit 2，
逐条列出文件、声明值和实际值；认领原样保留，改好后用同一 token 重提。通过时结果存入 submission 的 `delivery_check`，`show` 可读。
包里有清单未列入的文件只记入 `notes`。其它清单布局（如 `source-manifest.json`）会被具名拒绝为“未接通、未核对”，不会静默放行；
`delivery_check` 只能由工具生成。可先用只读命令 `check-delivery --input delivery.json` 单独核对，输入是 `delivery` 本身或含它的提交输入，
它不读写账本。这一步只核身份，实际行为仍由独立复核判断。`template submit` 的骨架尚未列出 `delivery`。

## 历史接入与兼容

```sh
python3 "$SKILL/scripts/feedback.py" discover --path /已知任务证据父目录
python3 "$SKILL/scripts/feedback.py" register --project PROJECT --app /项目路径
python3 "$SKILL/scripts/feedback.py" import --root /旧feedback目录 --project PROJECT --dry-run
python3 "$SKILL/scripts/feedback.py" import --root /旧feedback目录 --project PROJECT
```

只导入明确的实际反馈库，不把测试夹具/SDK快照一起扫入。原 issue/event ID、事件字节、证据哈希保留，
不删除旧库。重复导入幂等；同 ID 内容冲突拒绝覆盖。旧 v7 写入已登记目录后，v8 下次查询接入新事件；
v8 使用旧 --root 则路由至中央项目。未登记的新旧根不自动可见，正在运行且缓存旧技能的线程需要重读入口。
新归档观察在数据库事务中断后可由下次查询恢复索引；空未发布目录具名报错，不静默当成功。
历史修复状态不按最后一条字符串自动推断 completed；先查后续交付，history_review 说明本轮处理依据。
仅迁移数据不代表已独立复核旧问题；旧源码修复、SDK和各应用验证仍分别保留。

已经登记、但所属轮次已结束的旧导入目录可以显式退役，即使源目录已从磁盘消失：

```sh
python3 "$SKILL/scripts/feedback.py" retire-root --path /旧feedback绝对路径 \
  --actor ACTOR --input retire.json      # {"reason":"轮次已复核收口且已完整导入，原目录已删除"}
python3 "$SKILL/scripts/feedback.py" restore-root --path /旧feedback绝对路径 \
  --actor ACTOR --input restore.json     # {"reason":"需要接入一条新的旧来源观察"}
python3 "$SKILL/scripts/feedback.py" projects
```

退役按登记路径匹配，不要求目录仍存在；保存项目、路径、操作者、时间和原因，
`projects` 的 `legacy_roots` 显示 `state: retired` 及 `last_change`。退役后 sync 跳过该来源，
不再重复报“目录不存在”，但原 issue/event/evidence/origin 仍按原 ID 和原路径读取，
`show`、`list`、`audit` 与正常提交/复核都不受影响；恢复后继续增量导入，重复退役/恢复幂等。
退役期间显式 `import` 会被拒绝并提示 `source_retired`，避免误复活旧来源。
其他仍在使用的来源若损坏，仍按原规则返回 `status: partial` 和具名 errors，并保留提交/复核保护。
退役是账本状态，不是删除原件；只有凭登记、已导入内容核对和停用依据都充分时才操作，
证据不足的目录先留在待确认清单，不要仅凭“目录不存在”退役。

本机安装使用维护源链接即可消费新工具；copy 安装/冻结 SDK 保持原版本，不能宣称已全部升级。
纯框架任务也可直接调用本指南的工具，不需要为反馈强行加载全部应用开发流程。

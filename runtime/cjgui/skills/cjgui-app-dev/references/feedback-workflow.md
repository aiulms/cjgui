# 本机修复闭环（v8）

用于已报告问题的认领、接续与复核，不把普通应用开发变成逐操作登记。
观察字段与版本证据见 [feedback.md](feedback.md)。命令只用 Python 标准库，不联网、不启动模型、不控制旧线程。
`SKILL` 为实际加载的技能源；下例 ISSUE/ACTOR/TOKEN 都必须换成工具返回值或真实身份。

## 开工入口与稳定项目

```sh
python3 "$SKILL/scripts/feedback.py" projects
python3 "$SKILL/scripts/feedback.py" list --app "$APP" --compact
python3 "$SKILL/scripts/feedback.py" list --query "组件 症状" --compact
python3 "$SKILL/scripts/feedback.py" show --issue ISSUE
```

默认根 `~/.cjgui/feedback`，也可用 `CJGUI_FEEDBACK_HOME` 或每条命令 `--hub`。
同一电脑的线程必须使用同一根；根之间没有自动同步。共享根只用于本机文件系统，不放网络共享盘。
记录按 `projects/<id>/issues/<uuid>/{events,evidence}` 保存；`hub.sqlite3` 是唯一协调状态与追加日志，
`workflow-evidence` 按内容哈希保留修复/检查证据。备份需同时包含数据库和这两类文件；操作时不要手改数据库。

`register --project novel-workbench --app /实际项目路径 --name "小说工作台"` 登记稳定 ID。
多个成员、搬家或另一个 checkout 使用同一 ID 再登记路径；最长路径前缀优先。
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

claim 原子认领，返回 TOKEN 和代次；竞争者会看到已认领状态。scope 使用实际绝对文件/目录，
与其他执行者的活动或待复核写集重叠会拒绝。不要声明整个仓库或 target；最多快照4096文件/256MiB。
check 在实际写入前及恢复长时间中断后调用；旧 token 被交接/释放后不可再推进流程。
原生编辑工具不受它锁定，无法核实旧线程是否仍写时不要并行改同一写集。
调整写集或撤回待复核用 `release`（reason 必填）再认领，既有尝试和失败计数保留。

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
approve 验证提交后源码/证据/观察集合未变化，再原子标记 completed；并发复核只能有一个终态写入。
reject 附具体反例，退回 rework；仅文档/打包补交而非修复无效时设置 repair_failed=false，避免误增实修失败。
重复退回纳入同一失败历史。新的观察可追加到完成项但会提示新证据，不能自动改写旧验收结论；
确认回归用 `reopen` 附 reason、identity、evidence，保留旧通过范围后接续。

“完成”只覆盖 acceptance 和已验证版本。未升级应用继续记录未验证，未验平台不自动变绿。
没有框架缺陷也可认领核查、记录 verification passed 并提交 not_needed 的依据，由独立复核关闭。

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

本机安装使用维护源链接即可消费新工具；copy 安装/冻结 SDK 保持原版本，不能宣称已全部升级。
纯框架任务也可直接调用本指南的工具，不需要为反馈强行加载全部应用开发流程。

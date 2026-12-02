# 反馈闭环速查卡

一页走完「认领 → 记录 attempt → 提交 → 独立复核」。字段与筛选见 [feedback.md](feedback.md)，
完整规则、交接、历史接入与来源退役见 [本机修复闭环](feedback-workflow.md)。

`SKILL` 为实际加载的技能目录；ISSUE、ACTOR、TOKEN 换成工具返回值和真实线程身份（如 `zcode:<session-id>`、`codex:<thread-id>`）。
`template NAME` 打印该命令 `--input` 的骨架：`<…>` 是占位符，`expected_generation: 0` 不是合法代次，
没替换的模板会被解析器拒绝，不会带着占位值生效。

## 0　先查，不重复报

| 目的 | 命令 |
| --- | --- |
| 日常待办（收起正常完成项） | `feedback.py list --app "$APP" --todo --compact` |
| 按组件/症状查重 | `feedback.py list --query "组件 症状" --compact` |
| 谁认领了这个文件（只读） | `feedback.py who-owns --path /实际/文件或目录` |
| 原件与修复史 | `feedback.py show --issue ISSUE` |
| 一屏战报 | `feedback.py report` |

## 1　认领 claim

```sh
python3 "$SKILL/scripts/feedback.py" template claim > claim.json    # 填 scope 绝对路径、acceptance
python3 "$SKILL/scripts/feedback.py" claim --issue ISSUE --actor ACTOR --input claim.json
```

返回 `token` 和 `generation`（首次为第 1 代）。与其他执行者的活动/待复核写集重叠会被拒绝，先 `who-owns`。
历史导入项另需 `history_review`，见[认领与修复](feedback-workflow.md#认领与修复)。

## 2　记录 attempt

```sh
python3 "$SKILL/scripts/feedback.py" template attempt > attempt.json   # kind / result / evidence
python3 "$SKILL/scripts/feedback.py" attempt --issue ISSUE --actor ACTOR --token TOKEN --input attempt.json
```

- 每次有意义的修复或验证记一条；`result: failed` 也记，证据按内容归档，之后覆盖工作日志不会丢。
- 只有 `passed` 冻结写集快照，返回的 `attempt` ID 才能用于提交；之后改了写集要重新 passed。
- 连续 2 次失败提示 `rethink_method`，累计 3 次进入 `needs_guidance`；环境/纯验证失败不计。
- 长构建期间用 `template progress` 续活跃，`substantive:false` 不刷新进展时钟。
- 多条执行线共用的 Markdown 状态文档只核自己一段（其他文件不能用）：见[共享状态文档只核声明的一段](feedback-workflow.md#共享状态文档只核声明的一段)。

## 3　提交 submit

```sh
python3 "$SKILL/scripts/feedback.py" template submit > delivery.json   # attempt 填上一步返回的 ID
python3 "$SKILL/scripts/feedback.py" submit --issue ISSUE --actor ACTOR --token TOKEN --input delivery.json
```

只能到 `pending_review`，返回 `submission` ID。三项进展分别写清：`source_fix`、`sdk_inclusion`、
`consumer_verification`；`remaining` 如实列未验边界。提交后不要再动该写集：此时只有 `release`、`hold` 可写，
确实变了就先 `release` 撤回，重新认领（新 token 和代次）、重新 passed，再提交。
声明 SDK 交付时加 `delivery`（`sdk.root`、`sdk.manifest_sha256`，可选 `artifacts`、`receipts`）：`submit` 先对照实物，
`build-identity.sha256` 原文件或账本归档按相同内容规则处理，每个 HAP 都须有回执关联整包清单与该 HAP；部分覆盖会指出未核实的交付件。不符 exit 2 并列出差异，认领保留；可先 `check-delivery --input delivery.json`。字段与已接通的包布局见[闭环指南](feedback-workflow.md#声明-sdk-交付时先对照实物)。

## 4　独立复核 review

```sh
python3 "$SKILL/scripts/feedback.py" list --status pending_review --compact
python3 "$SKILL/scripts/feedback.py" template review > review.json     # submission 填上一步返回的 ID
python3 "$SKILL/scripts/feedback.py" review --issue ISSUE --actor REVIEW_ACTOR --input review.json
```

REVIEW_ACTOR 必须没参与过该问题的认领、交接或 attempt，否则 `independent_review_required`。
`approve` 会重核源码、证据和观察集合未变；`reject` 写明反例，仅文档/打包补交时加 `repair_failed:false`。

## 5　卡住时

| 情况 | 做法 |
| --- | --- |
| 需要方案指导、等用户决定或用户暂停 | `template hold` → `hold`，由当前 actor/token 提交 |
| 指导线程给出接续方案 | `template guide` → `guide`，由独立线程提交；恢复 `paused`/`waiting_user` 需 `user_authorization:true` 与真实用户决定证据 |
| 原线程已停，要接手 | [失活检查与交接](feedback-workflow.md#失活检查与交接) |

## 何时用 check / amend-scope

| 命令 | 何时用 | 结果 |
| --- | --- | --- |
| `check --issue ISSUE --actor ACTOR --token TOKEN` | 动手改之前；长时间中断后恢复；不确定当前代次 | 只读返回当前 `generation` 和 `scope`；token 已失效报 `stale_claim` |
| `template amend-scope` → `amend-scope` | 认领后确认还要改别的文件 | 同一 actor/token 原地改写集，代次 +1，此前的 passed attempt 作废；不要 release 再 claim |

`expected_generation` 填 `claim`/`check` 返回的代次。响应丢失时原样重发同一请求是安全的：返回
`changed:false`、`replayed:true` 和原调整事件，不重复变更。同一旧代次的不同调整、A→B→A 之后的旧请求仍是 `stale_amendment`。

## 模板一览

```sh
python3 "$SKILL/scripts/feedback.py" template                 # 观察记录，create/append 的输入
python3 "$SKILL/scripts/feedback.py" template claim           # 同上：amend-scope attempt submit review progress hold guide
```

## 罕见场景

[关联 same_fix](feedback-workflow.md#认领与修复) · [整组交接](feedback-workflow.md#整组交接成员写集互相重叠) ·
[旧库接入](feedback-workflow.md#历史接入与兼容) · [退役/恢复来源](feedback-workflow.md#历史接入与兼容) ·
[时间阈值 config](feedback-workflow.md#失活检查与交接) · [观察字段](feedback.md)。

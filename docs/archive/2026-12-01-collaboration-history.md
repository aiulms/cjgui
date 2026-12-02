# CJGUI 旧模型分工与工具说明

2026-12-01 从日常协作入口移出。以下记录用于解释旧阶段的名称和日志。执行权限、模型和阶段范围以用户当前指令、[项目规则](../../AGENTS.md)和[当前状态](../../runtime/cjgui/ACTIVE_DIRECTION.md)为准。

原规则全文可在 CJGUI 仓库运行 `git show de77954e68a10d40ef8015c2f50fbdcc64bd3499` 查看。

## 曾用执行模式

- Terra/Luna 模式曾用 `gpt-5.6-terra` 的 xhigh 档负责阶段判断、复杂实现与关键审查，`gpt-5.6-luna` 的 high 档承担方案明确的工作包，纯检查整理可用 medium。默认复用一个子代理，必要衔接由主执行者处理。
- Sol/Luna 模式由 Sol 负责完整阶段、归因和复杂实现，Luna 承担方案清楚、写集明确的整包工作。档位和执行对象由当时的 ACTIVE 指定。遇根因不明时由父执行者接回。两种安排均沿用同一失败历史。
- 旧阶段曾单独指定由指导 AI 亲自校准治理文档。该次分工随任务结束。

## 旧咨询与工具

- 2026-10-08 取消了 E/H/W 默认或强制通过 Pi 咨询 GLM5.3 的安排。Kimi/K3 的常规咨询也已取消。旧任务的 CLI 模板、认证/额度检查和“咨询在途”描述属于当时记录。现行授权见[外部咨询](../../AGENTS.md#independent-model-consultation)。
- GitNexus 已于 2026-10-20 卸载，其 MCP 和技能副本也已移除。逐符号强制影响分析、固定 preflight/closure 循环以及 stage145–892 的同构 Bool 审计链均已退役。更早的操作入口见[治理历史快照](2026-09-11-direction-governance/README.md)。

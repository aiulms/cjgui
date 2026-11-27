# 视觉审查快捷命令

功能链验证后，用已有完整窗图和必要局部查看受影响状态。命令找本地资料、准备检查并保存收据。
审查者实际看图、解释判断，必要时对照同版诊断和正常操作。[显示判断依据](layout-theme.md#显示判断依据)
说明怎样识别裁切、遮挡与正常对照。工具不自动看图或认证 HIG/HDS。

## 开始与收尾

沿用 `feedback.py projects` 返回的稳定 `PROJECT` 和同一反馈库。尚未登记的项目使用
[本机修复闭环](feedback-workflow.md#开工入口与稳定项目)中的 `register`。
将资料目录写入反馈根的本机 `visual-reference.json`（`{"schema":1,"reference_root":"/本地/资料目录"}`）。
相对路径从反馈根解析。命令优先用 `--reference-root "$REFS"`，其次 `CJGUI_VISUAL_REFERENCE_ROOT`，
再用本机配置。该目录应含 `reference-index.json`。没有资料时继续查看应用证据，明确缺口与判定范围。

```sh
python3 "$SKILL/scripts/visual_review.py" prepare --project "$PROJECT" \
  --platform macos --component button --state "工具栏正常与禁用态" \
  --actor "$ACTOR" --candidate "$CANDIDATE" --image "$CAPTURE" --reference-root "$REFS"
python3 "$SKILL/scripts/visual_review.py" finish --project "$PROJECT" --run "$RUN" --input "$RESULT"
python3 "$SKILL/scripts/visual_review.py" list --project "$PROJECT"
python3 "$SKILL/scripts/visual_review.py" show --project "$PROJECT" --run "$RUN"
```

- `prepare` 输出 `run`、`template`、检查提示和素材路径。用实际审查者身份，候选填截图对应的构建/运行标识。
  未知候选可省略标识，收据会记录 unknown。可重复指定 `--component`、`--state`、`--image`、`--diagnostic`。
  组件有 button、text-input、two-line-list、scroll-layout、appearance。
  改根布局、主工作区、滚动承载或响应式尺寸时包含 `scroll-layout`，不要只审按钮局部图。
  其 `space` 项写明余量用途、空白所在层与相关尺寸/内容对照；合理短表单留白可通过，
  缺证写 unknown 或 suspected。只改局部颜色等无关路径，不扩成整窗矩阵。
  `--source` 记录本轮来源（developer、user-reminder、independent-review），同一轮内发现可各填来源。
- 读匹配的原文与同设备图片，实际打开候选图。用 `template` 指向的 JSON 填写结果，再把路径给 `finish`。
  每项填 `result`（pass、finding、unknown、skipped）、`basis`（实际现象及判断依据）与
  `viewed`（例如 `[{"input":"image-1","region":"完整窗口的顶部工具栏"}]`）。
  局部图注明对应的全窗图。可在 `references` 填实际引用的资料 ID。尚未看或缺证的项填 unknown 并解释缺什么。
  整轮没做或中断时把顶层 `status` 改为 skipped 或 interrupted，填 `reason`，允许保留已记录的部分结果。
- `result=finding` 时，`findings` 每条写 `observation`、`impact`、`certainty`（confirmed 或 suspected）及
  `source`；疑似项再写 `missing_evidence`。可用 `prepare --issue` 或结果的 `issues` 关联同项目已登记 ID。
  值得保留的问题用 [feedback.py create/append](feedback.md) 入库，再填返回 ID。审查命令不改变 issue 或认领状态。
- `finish` 校验已登记的候选输入、所引用资料和检查记录。图片或诊断已变动时，用 interrupted 记录原轮的缺口，
  有新输入时另开一轮。候选未知、未声明受影响状态或检查含未知/跳过时，无发现的完成收据给出 inconclusive。
  `finding_count: 0` 只表示没有记录发现。pass 限于审查者实际检查的候选和状态。

收据位于 `projects/<project-id>/visual-reviews/<run>/`，同一轮只能终结一次。
`--hub` 或 `CJGUI_FEEDBACK_HOME` 可指向已有反馈根。开始收据保存图像、诊断和资料的路径及哈希；
保留必要原件才能复核。收据保存和备份可与项目反馈一起进行。

## 资料索引约定

资料库维护 `reference-index.json`。顶层为 `{"schema":1,"entries":[...]}`。
每项提供 `id`、`title`、`components`、`platforms`、`document`、`source_url`、`snapshot_at`，
可附 `gallery`（分图说明 Markdown）和 `images`。路径相对于资料根。每张图提供 `path`、`sha256`、
`platform`，可附 `device`、`title`、`theme`。图片标签来自资料库的图级核对。鸿蒙多设备需明确指定
`--device desktop`、phone 或 tablet，且图片有对应 device；平台或设备未知的图不作为匹配对照。
macOS、Windows、Linux 默认 desktop，iOS 默认 phone，iPadOS 默认 tablet。

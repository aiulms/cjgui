# Linux 下一整包：图片资源与公开集合消费

2026-11-15。指导 `01a1d9f3-99ae-73a1-9404-1f8acb0415ab`，执行 `01a1d9fb-bd4c-7872-8a2a-2c6cd6189521`。系统 IME 已独立批准（review `43458fa3…`）；本页为接续实施任务，收到指导下发后启动。沿[连续推进授权](2026-11-14-linux-x11-transfer-continuation.md#continuous-delivery)，无需逐阶段等待用户确认；执行者可按需调用 6.1 Sol、6.1 Terra、Luna，整包实现、自验与回报仍由主执行者负责。

## 目标、对齐基线与取舍

让正常 Linux 应用可以使用共同 PNG/JPEG 资源声明，运行时替换或移除图片后仍可连续编辑；外部消费者仅凭公开连接发现集合中屏外对象、取得稳定身份，进入同一 owner 完成操作。沿现有原型资产列表和打印预设消费，不新增一款产品或 Linux 专用集合协议。

前包为[系统 IME](2026-11-15-linux-system-ime-continuation.md)，候选 SDK `a3ff1cd28cde81ae6fc0bc57a826ac63599c94bfb11ee799453305971655bcac`。普通建项、多窗多区、UI 文档、动效、长值输入和 X11 运输按各自已批准范围复用。Mac E 的 r17 集合预算与分页已由独立线程批准（issue `7fa4c28f…`、review `5a0e346b…`），见[复核](../../work/prototype-host-workspace-20261110/guidance-review-20261115/public-collection-r17/REVIEW.md)。指导比对确认当前 Linux SDK 已含同哈希的 `prototype_bridge.cj`、`composable_ui_collection_index.cj` 和 `client.py`；本阶段先消费这些共同实现，不能以平台名义另写读取/版本机制。

Mac 的 PNG/JPEG 普通、注册与生成资源绿证见 [DS51 §14–15 交付及复核](../../runtime/cjgui/artifacts/ds51-normal-workspace-delivery-20261024/RESULT.md#ds51-section14-guidance-review)。Linux 当前文件解码只有 PNG，正是需要补的接缝。Mac 新复现的业务动作版本与选择反馈问题 `b5a06833…` / `752c92f2…` 仍由 E 负责；本线记录受影响范围，只有正式交接或已批准改动才接入，不并行重写其应用业务。系统文件服务、无障碍、进一步绘制效果、分发和硬件平台仍是后续缺口，不把本包称为全面追平。

## 复用入口与写集

开工读 AGENTS、ACTIVE 的相关摘要、本任务及直接源码；应用消费加载 `cjgui-app-dev` 并识别实际 SDK。查询统一反馈，实修前原子认领；冻结快照和各线现有认领均保留。按[共同源码入口](../plans/DESIGN_INTENT_INDEX.md#shared-code-entrypoints)确认责任。

- Linux `native/cjgui_linux_image.c/.h` 已有两 worker、有界队列/编码与解码预算、资源代次和异步完成；`cjgui_linux_vulkan.c` 已按上传及最后使用的实际序号回收纹理。复用这些机制及 [2026-10-21 生命周期原件](../../runtime/cjgui/platforms/linux/evidence/application-image-reclaim-20261021/RESULT.md)，不另造 JPEG 线程池或缓存。
- 共同图片声明、catalog、注册资源及生成 UI 的校验/身份沿现有实现。普通图片、注册路径、运行时修改都进入同一平台资源域；应用只声明资源与业务动作。原有 `cjgui-transfer:` PNG 运输契约保持，JPEG 文件能力不自动扩张剪贴板/拖放的编码协议。
- Linux 默认建项已搬运 `preview-swatch.png`、`preview-swatch.jpg`、`preview-swatch-v2.jpg`、`preview-corrupt.jpg`。复用其独立像素原件、普通预览和生成资源接缝，缺少 Linux 可用操作入口才做必要接线。允许修改本阶段所需 Linux native、构建/导出入口、测试和 Linux 宿主适配；共同文件只在确有缺陷并协调写集后最小维护，不改 E 在途 domain/bridge 业务。
- PNG 与 JPEG 文件解码优先用必要的系统图像编解码库；窄桥内管理错误和内存，不让第三方错误处理终止宿主。来宾 `pkg-config libjpeg` 在指导探测时不可用，执行者查实际库/头与构建依赖；必要系统开发包按现有开发授权处理并记录版本，不引入 GTK/Qt/SDL/Flutter 等 GUI 框架后端或自研编解码器。
- 新格式接入前核 Mac 同一资源路径和直接相关的本地只读参考实现/测试，尤其错误退出、取消、代次与资源回收。参考用于机制，不成为运行依赖；普通已明确接线无需重做大范围研究。

## 必要旧能力：公开集合的正常 Linux 消费

先在同源普通原型上完成一条真实链：只给模型 descriptor、随包帮助和公共客户端，发现集合读取入口，分页得到屏外稳定 key 与 owner/操作关联，选择屏外对象、读草稿与 applied、修改/Apply/Cancel，再由人侧 XTest 接续并公开读回。集合原数据可作为事后独立判据，不能在发现阶段泄露给消费者替代公开入口。模型实际消费与固定脚本分别留证。

复用 r17 原反例：小读取预算不得超读且必须明确未完；同版本多段与足额单段逐字节一致；仅滚动改变物化范围时目录版本推进而业务状态不变，旧版本续段具名拒绝；纯读取不得改变选中、滚动、草稿、焦点或 owner 版本。逻辑集合、筛选集合与可见范围分别表达。Linux 鼠标滚轮/公共滚动或键盘入口需实际经过正常窗口，不能把 Mac AX 结果当 Linux 已验。

已有共同实现满足时，以正常消费接通和精确输入身份交付即可，无需为本阶段另造修复。若遇 E 已登记的陈旧业务动作或选择反馈缺陷，关联原 issue 并保留边界；不要通过猜 key、扩大预算、绕到私有 JSON 或重试旧版本刷绿。

## 新能力：同一资源域中的 PNG/JPEG 与运行时替换

先用普通建项和真实 JPEG 形成短 RED，再补窄平台解码。文件身份与共同 catalog 一致；合法 PNG/JPEG 正确 ready 并可见，资源版本变化更新画面，同版本非法改指向仍由既有契约拒绝。损坏/截断、未知格式、越界尺寸或预算不足应具名失败，保留其他正常资源和编辑能力，随后合法新版本可恢复。解码失败、取消、关闭不泄漏、不越界、不调用进程级退出；限制在分配前验证，不能靠降低真实负载掩盖资源问题。

在同一最终包的正常手写与生成区域中覆盖双图同显、fit/fill、切换资源、移除/重新加入、两窗共享声明及关闭一窗后的另一窗继续。至少保留一笔未 Apply 草稿和原焦点贯穿图片替换，再真实键入/Apply/Cancel；图片完成与 UI 刷新不能覆盖 owner 或退役窗口。用可复算原图及正确容差检查画面，JPEG 不用有损编码前的逐像素相等冒充判据。实际消费所需布局、裁切和纹理生命周期相关缺陷在本包修复，不扩成所有特效矩阵。

针对新解码错误与取消路径运行有区分力的 native 测试/ASan 或等价检查；复用原有容量和纹理序号判据。受控解码中关闭、同 key 新代替换后旧完成不得覆盖、两窗口交错和失败后续写是本次风险门。未触碰的旧 Vulkan 全矩阵按身份复用。记录一个代表性连续链的输入响应、CPU/RSS、缓存/在途/纹理与 FD，足够判断新增路径是否阻塞或持续增长，不用 llvmpipe 软件样本宣称硬件帧率。

## 汇合、验收与收尾

最终交付一个默认 SDK 候选，保留既有 IME 修复。实际编译取用的共同与平台源逐项锁定，导出不吸入他线未核在途改动，不整树覆盖或复制 target/cache。包外含空格目录经默认 create/build/run 至少验证普通原型的公开集合链、正常图片消费及其真实输入接续。若触碰输入/泵/销毁路径，再补受影响的中文预编辑/确认/取消或服务恢复短链；不无差别重跑前包八项。

按 AGENTS 完成针对性测试、正常 `cjpm build --skip-script`、`git diff --check`、受保护/公共声明和禁止依赖扫描。外部动作与画面、状态、版本需对应；样例自报或 stdout 不单独构成可见成功。保留 Wayland、Fcitx5、实体键鼠、读屏、硬件 GPU 等未验事实。

遵守[产物容量](../../AGENTS.md#artifact-space-budget)及[验证投入](../../AGENTS.md#verification-value)：每线新增保留默认 ≤10 GiB，宿主预计峰值后 ≥20 GiB，开工和高写盘前重查来宾/宿主；复用每个消费者一个构建目录，同 cjpm target 串行，默认 jobs=2。完整候选保留当前和最近可用交付，必要失败原件独立归档。驱动落实成功/失败/取消收尾，仅释放本线准确归属的进程、descriptor、socket 和无用临时输出，保护用户及其他线实例。

本页追加一次集中交付：实际新增能力、source_fix / sdk_inclusion / consumer_verification、共同实现复用和必要差异、证据/反馈 ID、剩余缺口、失败累计及空间账。ACTIVE 只替换 L 一段至 ≤600 字。开发者提交 pending_review 并回报指导，不自批；指导复核通过后继续派下一整包。

## 集中交付

Linux 普通应用已有 PNG/JPEG 文件图片消费。窄 native 层按签名选择系统解码库，复用图片队列、代次、缓存和 Vulkan 纹理生命周期。修复图片 `fill` 绘制超出节点与手写圆角缺失，复用同一节点和祖先裁切，保留缩放后的纹理坐标。文件解码限额与失败恢复经过 native 及普通窗口验收。PNG 剪贴板和拖放运输沿原契约。来宾开发依赖为已核签名的 `libjpeg-turbo-devel-3.1.4.1-1.oe2609.aarch64`。[实现与证据](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/README.md)

| 交付字段 | 实际结果 |
| --- | --- |
| `source_fix` | Linux `cjgui_linux_image.c` 与 `cjgui_linux_session.c`，加默认构建依赖和 PNG/JPEG 使用说明。Linux native 与普通消费驱动有相应回归。集合直接消费已经批准的 r17 共同实现。 |
| `sdk_inclusion` | [Linux 开发候选](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/package/linux-dev-image-collection.tar.gz) SHA-256 `81e02ecb7046d86e8431967eab31d38a5d5f503f042feae19488c7055af89348`。锁定 295 个输入。E 线在途的 controller/domain 取前一批准包原件，关联 `b5a06833c8b242c1b31b4f3bff5a8899`、`752c92f2378b469192f706a74e4f5f6b` 仍由 E 处理。 |
| `consumer_verification` | 含空格的包外默认入口构建并运行打印预设与资产库。手写和生成图片同显、替换、裁切、版本拒绝、恢复及 XTest 编辑连续通过。双窗共享资源后关 A，B 保持原窗口和草稿并继续编辑。资产库固定脚本验证 200 项分页、旧版本拒绝、纯读与滚动，独立 Luna 模型完成屏外选取、Cancel、续接 XTest 草稿后 Apply。实际筛选返回 200 条逻辑、119 条筛选、物化 `[0,15]`。 |

反馈 `4b75edc0c88d4735a634948cc4ac1c36` 在第 2 认领代次提交独立复核。裁切 RED 验证记录 `f8a480c9b0a1430e80e540aceefef351`，累计实修失败 0。首轮模型交接误判 v1 字段行应给出 TARGET，改为核对应 owner 的 `FORM_STATE` 后从新连接完整复验。随包文档在构建后补齐，最终包回核一份文档及清单是全部差异，以原 ELF 从交付包重跑两个普通入口。[反馈回执](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/resources/feedback-receipt.json) · [交付包复验](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/green/published-replay.tar.gz)

实体键鼠、Wayland、Fcitx5、读屏、硬件 GPU、其他平台、EXIF 方向及 ICC 色彩管理未验。JPEG 上限和软 GPU 资源采样详见证据页。交付保留当前 SDK、实际双应用 ELF 与回执、RED 及必要原帧，完整产物约 50 MiB。来宾释放 694772 KiB，余 36137184 KiB；本轮 29 个已观察 descriptor 均已清理，Xvfb `:96`、`:97`、`:98` 已退出。宿主本轮临时输出与释放量见回执。[来宾空间与进程收尾](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/resources/guest-cleanup.txt) · [宿主空间](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/resources/host-cleanup.txt)

<a id="linux-image-collection-independent-review"></a>
## 指导独立复核与接续

2026-11-15，review `5a228b88ec2e4f12a4942274aa028272` 已批准 submission `9cb733fea0cb4dea888fa3edb14890d5`，读回 completed、实修失败累计 0。指导核最终 SDK 与两个默认构建实际输入/产物，独立重编 native ASan 和裁切探针、重跑普通图片/集合/双窗链通过；普通应用使用身份核准的交付 ELF，未声称指导重复完整默认构建。原始模型消费另核原件。[独立结论与边界](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/independent-review/REVIEW.md) · [批准回执](../../runtime/cjgui/platforms/linux/evidence/image-collection-20261115/independent-review/review-receipt.txt)

指导只清理自有复核临时目录，来宾释放 334.21 MiB，宿主释放约 32.98 MiB 搬运包；执行者交付和必要失败原件保留。下一整包为[系统目录选择与正常项目打开](2026-11-15-linux-directory-project-continuation.md)，同包接入已批准 Mac r19 业务修复，沿用户连续授权推进。本段在批准事件后追加，冻结提交原件及指导复核报告不重写。

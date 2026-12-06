# CJGUI 首版候选发布说明

本文件是累积文件：每个候选追加一条，旧条目保留。当前包版本仍是 `0.0.0`；
这里只记录「macOS 首版候选」的源码范围，不宣布正式版本号、stable 或二进制 ABI。

## 2026-12-05 · Wave 14 公共 API

本候选将 114 个入口纳入 `public_api_stability.json`（format 1）。清单共 632 项，
其中 `supported` 383 项（顶层 351、成员 32），`experimental` 249 项。
`CjguiMacosApplicationHost.requestClose` 和 `CjguiComposableUiWindow.consumeApplicationExitRequest`
纳入源码兼容承诺。其余新增的 112 项覆盖弹层语义、文本上下文命中与恢复、滚动期间的按压接管，
均登记为 `experimental`。

## 2026-12-05 · SDK 文档与链接对账

**清单计数。** 唯一事实源 `public_api_stability.json`（format 1）共 518 项：
`supported` 381 项（顶层 351、成员 30）和 `experimental` 137 项。30 个成员含
23 个三组视觉成员和 7 个 F6 状态卡使用的宿主/事件/节点生命周期成员
（`CjguiComposableUiEvent.eventKind`、`CjguiComposableUiNode.add`、
`CjguiMacosApplicationHost.close/isOpen/pumpOneTurn/start/window`）。按检查器
声明单元计，为 394 个 `supported` 声明。清单外公共符号默认 `experimental`；
兼容规则仍为 `additive_only`，`abi_promise=none`。本条目同时把 2026-12-04
条目中的旧计数更正为清单实际的 381/30。

**三组视觉入口。** 特效 8 项、动画 18 项、矢量图形 16 项均登记为 `supported`。
F6 包外状态卡的自动窗口证据记录 19/19 项断言通过（渐变、裁剪投影、折线、
填充/描边多边形、缩放命中、tween 重定目标与减少动态效果）。人工观察仍待完成，
正式签核由包外验证账本按最终导出身份登记。

**1 GiB 与跨稿容量。** v1 已完成真实 1 GiB 文稿编辑：原稿 1,073,741,824 B，
SHA-256 `5a12178877d7fd4f8335e873b582075b6ab8b4810a66b91fd1224463c7905283`；
PharosMarkR73 可执行文件 SHA-256
`e84fff6cb0d3c17f737ae6110a4e575509d34c89d6baeabbf143c6a1ab5af47e`。
首/中/尾编辑、跨读取分块选择替换、撤销/重做、保存、退出和新进程重开续写均完成，
两个进程 exit 0；首存 1,073,741,333 B，SHA-256
`3e7d997e4d5d9a3f87e50c63712993fc94fefb2c2b820729898517635917f59f`；
二存 1,073,741,336 B，SHA-256
`9638e09e86a9030457ac3c9756da561be2fd4a99562a5a19e9c0445c4154ab54`。
整篇跨文稿复制粘贴的最高干净往返档为 128 MiB：32 MiB 与 128 MiB 均完成复制、
粘贴、撤销/重做、保存、新进程全文读回和续写，B 为 33,554,517 B 与
134,217,813 B；1 GiB 整篇跨稿未测，不据此宣称通过。

**样例链接。** `adaptive_layout_public_consumer` 的 `polyline`/`simplePolygon`
可运行用法随样例交付：源码为
[矢量示例说明](../examples/adaptive_layout_public_consumer/README.md)，
full 导出包内为 `consumers/adaptive_layout_public_consumer/README.md`。相关文档
使用相对链接，导出时按实际包内路径重定位。

**保留契约。** 包版本仍为 `0.0.0`，源码兼容规则仍为 `additive_only`，
`abi_promise=none`；Cangjie 1.1.3 与 macOS SDK 的工具链 fallback（Xcode 27
的 TAPI/`.tbd` 解析错误时改用 Command Line Tools macOS 15.4 SDK）保持不变。
历史 r32/r43/r55/r70/r72 原数只对原版本有效。

## 2026-12-04 · macOS 首版候选

**公共 API 清单。** 新增唯一事实源 `public_api_stability.json`（format 1）：
381 个 `supported` 入口（顶层 351、成员 30）和 137 个 `experimental` 入口。
清单外公共符号默认 `experimental`；`Internal` 符号和 macOS 不可用的平台专用符号
未进入 `supported`。兼容规则为 `additive_only`，`abi_promise` 为 `none`。

**源码兼容规则。** 同一首版候选线内，`supported` 入口不改名、不删除，不改既有
参数的顺序、类型、是否必填和默认值语义；允许新增符号、新增重载和新增可选命名
参数。枚举新增或删除取值会破坏使用方的穷举匹配，按不兼容变更处理。需要移除或
破坏性变更时，先把入口标为 `deprecated` 并写入本文件，至少保留一个候选周期。

**生成文档。** 新增 `PUBLIC_API.md`，由 `scripts/check_public_api.py write-doc`
从清单确定性生成；不要手改。它列出 `supported` 顶层与成员签名范围、三组视觉
入口及限制、兼容及废弃规则。

**三组视觉入口。** 特效 8 项、动画 18 项、矢量图形 16 项已列入 `supported`
供签名检查。F6 包外状态卡的自动窗口证据记录 19/19 项断言通过；正式关单签署
由包外验证账本登记，本文件不宣告通过。特效组的容器裁剪限制包括：容器内保留
子节点投影，容器边界外按裁剪链裁掉子节点外投影；矢量组包含缩放后的几何命中
与几何外空白判定。

**随包交付。** 导出包根新增 `PUBLIC-API.json`、`PUBLIC-API.md`、
`RELEASE-NOTES.md`、`MACOS-PERFORMANCE-BASELINE.md`；
`check_public_api.py` 随包进入 `framework/cjgui/scripts/`。上述清单、文档和
扫描脚本都进入 format-2 source-lock / source-manifest 的交付闭包。包内可运行：

```sh
python3 framework/cjgui/scripts/check_public_api.py check \
  --root framework/cjgui --stability PUBLIC-API.json
```

**性能与容量。** 历史 r32/r43/r55/r70/r72 原数和版本终点见
[macOS 性能与容量基线](MACOS_PERFORMANCE_BASELINE.md)。v1 的首页滚动资源与真实
1 GiB 文稿编辑已通过。受改动影响的首页资源、首次切窄窗口和 16/32 ms 交互延迟仍待合流复测。v1 的
整篇跨文稿复制粘贴最高干净往返档为 128 MiB（32 MiB 与 128 MiB），
1 GiB 整篇跨稿未测。本候选不据此宣布其余项通过。

**交付边界。** SDK 继续按源码交付，native 归档是私有构建产物，不承诺二进制
ABI。其他平台不因本清单自动获得同版支持。正式版本号与稳定承诺由用户另行决定。
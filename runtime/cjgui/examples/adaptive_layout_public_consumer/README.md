# adaptive_layout_public_consumer：`polyline` + `simplePolygon` 公开 SDK 示例

这是普通 macOS 应用 `adaptive_layout_public_consumer` 内的可运行 `visual_vector` 示例。
新增的形状构造与节点声明使用登记为 `supported` 的矢量工厂与组件入口，演示
**折线（polyline）**、**简单多边形（simplePolygon）**、**非法几何返回 `None`**、
**viewBox 随布局尺寸缩放**，以及**点击多边形切换真实 `TOGGLE_RESOURCE` 业务 owner**。

源码树位置：

```text
runtime/cjgui/examples/adaptive_layout_public_consumer/
  src/main.cj                          # 普通窗口；把示例节点接到真实 TOGGLE_RESOURCE owner
  src/supported_vector_example.cj      # 形状、非法检查、缩放与几何命中规则
  run.sh / cjgui_macos_app.sh          # 正常应用入口
```

导出 SDK 位置相同，根换成：

```text
consumers/adaptive_layout_public_consumer/README.md
```

导出的 `cjpm.toml` 通过 `../../framework/cjgui` 引用同一份公开 SDK 源码。

## 窗口里演示什么

用 `--worked-vector` 打开同一个应用的矢量示例窗口，直接查看两种图形和 owner 状态。

| 节点 | semantic id | 内容 |
| --- | --- | --- |
| 18 | `adaptive-supported-vector-polyline` | 120×60 viewBox 内的 5 点折线，圆头/圆角、可见描边 |
| 19 | `adaptive-vector-beacon` | 160×100 viewBox 内的 5 点简单多边形，填充+描边；布局放大到 240×150 |
| 20 | `adaptive-supported-vector-status` | 当前 owner 状态、领域版本、非法几何检查结果 |

父子顺序与外接矩形由正常布局引擎解析，示例本身不手写窗口坐标。

### 1. `polyline`

`src/supported_vector_example.cj` 中的 `supportedVectorExamplePolyline()`：

```cangjie
let points: Array<CjguiComposableUiVectorPoint> = [
    CjguiComposableUiVectorPoint(8.0, 44.0),
    CjguiComposableUiVectorPoint(34.0, 16.0),
    CjguiComposableUiVectorPoint(58.0, 36.0),
    CjguiComposableUiVectorPoint(82.0, 12.0),
    CjguiComposableUiVectorPoint(112.0, 32.0)
]
return CjguiComposableUiVectorGeometry.polyline(
    120.0, 60.0, points,
    CjguiComposableUiVectorPaint(None, Some(stroke), 3.0,
        CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND, CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND))
```

- 2–12 个点、全部有限且落在正 viewBox 内；
- 折线没有填充区域，必须有 alpha > 0 且宽度 > 0 的描边，否则工厂返回 `None`。

### 2. `simplePolygon`

`supportedVectorExamplePolygon(marked:)` 使用 160×100 viewBox 和 5 个点：

```text
(80, 8) → (148, 42) → (122, 92) → (38, 92) → (12, 42)
```

- 3–12 个点，首尾点不同，面积非零，边不自交；
- 填充 alpha 随 durable owner 状态改变，描边保持可见；
- 组件 style 把同一个 viewBox 放进 240×150 的布局边界，几何随解析后的布局尺寸
  等比放大（1.5 倍），不需要重新生成点数组。

### 3. 非法几何返回 `None`

`main.cj` 的状态行会显示 `非法几何=None`。示例显式调用并检查：

- 只有 2 个点的多边形；
- 5 个点但边自交、且面积非零的多边形；
- 点超出 viewBox（`x=200` 而 viewBox 宽 100）；
- 含 `Float64.NaN` 的点；
- 只有填充、没有可见描边的 polyline。

工厂一律返回 `None`；调用方保留既有场景/显示明确失败，**不截断点数组、不替换成矩形**。
`supportedVectorExampleInvalidCallsAllReturnNone()` 把上述结果汇总成一个布尔值。

### 4. `viewBox` 与布局缩放

`supportedVectorExampleLayoutPoint` 展示框架的映射规则：

```text
layoutX = viewBoxX * layoutWidth  / viewBoxWidth
layoutY = viewBoxY * layoutHeight / viewBoxHeight
```

同一个 160×100 viewBox：

- 放到 240×150：中心 `(80, 50)` → `(120, 75)`；
- 放到 480×300：中心 `(80, 50)` → `(240, 150)`。

几何命中也在 viewBox 坐标中判定，再映射回节点局部坐标，而不是把整个外接矩形当作命中区域。

### 5. 真实 `TOGGLE_RESOURCE` owner

多边形节点在 `main.cj` 中声明：

```cangjie
cjguiComposableVectorGraphic(19, "adaptive-vector-beacon", vectorBeacon,
    CjguiComposableUiStyle(fixedWidth: 240, fixedHeight: 150, ...),
    interactive: true, actionName: "TOGGLE_RESOURCE", resourceId: 7101,
    interactionStyle: theme.primaryActionInteraction,
    ownerInteractionState: ...)
```

框架只在**已接受几何路径**内派发激活事件。点击多边形内部会进入普通
`TOGGLE_RESOURCE` 事件分支，`main.cj` 与所有切换按钮共用同一个 owner 操作：

```cangjie
supportedVectorExampleToggleResource(domain)
// → domain.setMarkedFromHuman(7101, !当前 isMarked)
```

因此：

- 点击右侧突出部分（以节点左上角为原点，布局坐标约为 `(207, 66)`）：该点在
  放大后的多边形内，已超出原 160 点宽的 viewBox 布局。owner 的 `isMarked` 反转，
  状态行与领域版本更新；
- 点击外接矩形内、但多边形外的空白（示例取 viewBox `(20, 20)`）：不派发
  `TOGGLE_RESOURCE`，owner 保持原值；
- 再次点击多边形可切回。

窗口启动后会打印一次只读探针：

```text
CJGUI_ADAPTIVE_VECTOR_HIT polygon=adaptive-vector-beacon w=240 h=150 \
  center=(120.0,75.0) centerHit=1 blank=(30.0,30.0) blankHit=0 owner=0 verdict=PASS
```

探针使用窗口声明给多边形的同一组布局常量
（`SUPPORTED_VECTOR_POLYGON_LAYOUT_WIDTH` / `SUPPORTED_VECTOR_POLYGON_LAYOUT_HEIGHT`），
不需要读取 accepted 边界；该行只用消费者侧的几何命中规则复核“框内空白不命中”。
真正的指针命中仍由框架 native 路径负责，探针不是第二个命中 owner。

## 构建与运行

需要 Cangjie 1.1.3 工具链。先选择工具链：

```zsh
source /path/to/cangjie-1.1.3/envsetup.sh
```

### 导出 SDK

```zsh
cd consumers/adaptive_layout_public_consumer
zsh run.sh --build-only     # 物化 native 归档并构建 .app
zsh run.sh --worked-vector  # 打开矢量示例的正常窗口
```

`run.sh` 调用 `../../framework/cjgui/scripts/run_macos_application.sh`，使用公开
SDK 源码与原生宿主。原生归档已物化后，也可以直接：

```zsh
cjpm build --skip-script
```

### 源码树

```zsh
cd runtime/cjgui/examples/adaptive_layout_public_consumer
zsh run.sh --build-only
zsh run.sh --worked-vector
```

### 测试

先执行一次 `zsh run.sh --build-only`（或任何已生成 `.cjgui/native/lib` 的普通构建），
然后：

```zsh
cjpm test --skip-script --filter "*Wave13Vector*"
```

预期 4 个用例全部通过：

```text
Wave13VectorPolylineAndPolygonConstructValidGeometry
Wave13VectorInvalidGeometryCallsReturnNone
Wave13VectorViewBoxScalesWithLayoutBounds
Wave13VectorPolygonHitTogglesOwnerAndBlankKeepsIt
```

最后一个用例用真实 `CjguiComposableUiLayoutEngine.layout` 建立 240×150 的交互多边形
节点，再用消费者正常 `applyUiEvent()` 入口触发 `TOGGLE_RESOURCE`：中心命中会反转
`CjguiSharedOperationList` 的 `isMarked`；外接框内空白点不命中，也不改变 owner/版本。

## 使用的公开矢量入口

以下符号均登记为 `supported`（见 `public_api_stability.json` 的
`visual_groups.visual_vector`）：

- `cjguiComposableVectorGraphic`
- `CjguiComposableUiVectorGeometry`
- `CjguiComposableUiVectorGeometry.polyline`
- `CjguiComposableUiVectorGeometry.simplePolygon`
- `CjguiComposableUiVectorPoint` / `CjguiComposableUiVectorPoint.init`
- `CjguiComposableUiVectorColor` / `CjguiComposableUiVectorColor.init`
- `CjguiComposableUiVectorPaint` / `CjguiComposableUiVectorPaint.init`
- `CJGUI_COMPOSABLE_UI_VECTOR_CAP_BUTT`
- `CJGUI_COMPOSABLE_UI_VECTOR_CAP_ROUND`
- `CJGUI_COMPOSABLE_UI_VECTOR_JOIN_MITER`
- `CJGUI_COMPOSABLE_UI_VECTOR_JOIN_ROUND`

`CjguiComposableUiVectorGeometry.line` 与 `.ellipse` 未登记、属 `experimental`，
本示例**不使用**。需要其它 cap/join 时可选 `CAP_SQUARE`、`JOIN_BEVEL`，它们同样是
`supported` 常量。

## 仅使用 `supported` 公共 API

`main.cj` 与 `supported_vector_example.cj` 引用的 CJGUI 顶层符号全部登记为
`supported`；`check_public_api.py` 的 usage 扫描对该示例报告
`0` 个 `experimental`、`0` 个未登记顶层符号。窗口的可交互控件、自适应布局、
`TOGGLE_RESOURCE` owner 与四个 `Wave13Vector` 测试保持原有行为；启动探针不再
调用未登记的 `acceptedNodeBounds` 成员。

## 相关文档

- [公开 API 与限制](../../PUBLIC_API.md)中的“矢量图形组（`visual_vector`，16 个入口）”。
- [发布状态与清单](../../public_api_stability.json)。
- [框架总览](../../README.md)的矢量章节。
- [候选子集](../../preview/MACOS_CANDIDATE_SUBSET.md)和[包内容说明](../../preview/FRAMEWORK_PREVIEW_MANIFEST.md)。

## 边界

- 只演示一段折线和一个简单多边形；洞、自交、超过 12 点、非有限 viewBox 都会失败，
  不在应用侧修补。
- `Style.scaleX/scaleY` 只改变绘制；本示例的放大来自**布局边界**，命中沿未缩放的
  布局矩形与几何路径。
- 消费者侧命中函数用于测试和启动探针；真实窗口的指针、无障碍与合成输入命中仍由
  框架 native 路径和包外窗口证据负责。
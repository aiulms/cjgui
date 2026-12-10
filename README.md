<div align="center">

# CJGUI

**纯仓颉核心 · GPU 原生自绘 · 人与 AI 共同操作的桌面 GUI 框架**

从组件树、约束布局、虚拟集合到场景事务全部由仓颉实现，直连平台 GPU 管线，**零 SDL / Qt / Flutter / Skia / GPUI / WebView 依赖**；
将「运行时生成界面」与「人机共享同一业务状态」直接做进渲染主链。

[官网 cjgui.com](https://www.cjgui.com) · [快速开始](#快速开始) · [渲染管线](#纯自绘渲染管线) · [开发文档](runtime/cjgui/README.md) · [实时进展](runtime/cjgui/ACTIVE_DIRECTION.md) · [GitHub](https://github.com/aiulms/cjgui) · `Apache-2.0`

[![AtomGit](https://atomgit.com/aiulms/cjgui/star/new_badge.svg)](https://atomgit.com/aiulms/cjgui)

<sub>当前阶段：macOS 首版已达成（2026-12-06 有条件封版收口 · 源码与独立 SDK 随仓库分发 · 公共 API 清单零漂移 · 尚无预编译二进制安装包）</sub>

</div>

---

| 深色星尘首页 · Metal | 浅色星尘首页 · Metal |
| :---: | :---: |
| ![CJGUI 驱动的深色星尘首页](docs/assets/demo/cjgui-home-particles-dark.png) | ![CJGUI 驱动的浅色星尘首页](docs/assets/demo/cjgui-home-particles-light.png) |

<p align="center"><sub>Pharos Mark 新版首页实窗——CJGUI Metal 管线绘制星尘、光雾、实时搜索、笔记列表和代码卡片，亮暗主题共享同一套场景与业务状态。</sub></p>

## 纯自绘渲染管线

CJGUI 不做系统控件的浅层包装，也不在渲染主链中嵌入第三方跨平台引擎，而是用仓颉把整条界面管线自己握在手里：

```text
  [ 手写仓颉 UI ]          [ 运行时生成 UI ]          [ 外部 Agent 与客户端 ]
         \                        |                        /
          +-----------------------+-----------------------+
                                  |
                                  v
            同一份业务 Owner · 字段声明 · 约束与版本
                                  |
                                  v
  +-------------------------------------------------------------------+
  |  仓颉核心 (CJGUI Core)                                            |
  |  组件树 · 约束布局 (Vertical / Horizontal / Wrap / Stack /        |
  |  AspectRatio / Split / Tabs / ScrollArea) · 虚拟列表 / 树 / 网格  |
  |  交互态 Copy-on-Write 场景 · 原子候选事务与资源代次               |
  +-------------------------------------------------------------------+
                                  |
             一次布局，五处共用（不重复计算，不错位）
      [ GPU 绘制 ] · [ 鼠标命中 ] · [ 键盘焦点 ] · [ 文本选区 ] · [ 系统无障碍 ]
                                  |
                                  v
  +-------------------------------------------------------------------+
  |  极窄原生桥                                                       |
  |  · GPU 渲染与合成：macOS 直连 AppKit + Metal（他端接原生底座）    |
  |  · 系统原生服务：CoreText / TextKit 排版 · 系统 IME 输入法        |
  |    剪贴板与跨窗拖拽 · 系统全屏与多窗 · VoiceOver / AX 语义        |
  +-------------------------------------------------------------------+
```

## 自绘引擎的核心能力

### 1. 现代 GPU 视觉合成
- **基础与图层合成**：圆角裁剪、线性渐变、阴影，以及 `effectGroup` 离屏隔离合成（支持 `normal` / `multiply`、线性 Alpha 遮罩、应用内高斯 `backdropBlur` 背景模糊，带 96 MiB 离屏目标与嵌套深度上限保护）。
- **矢量图形与精确命中**：支持折线与填充/描边多边形绘制、非等比缩放与旋转组合变换，以及与显示位置同步的几何命中。
- **多通道属性动画**：支持节点透明度、组透明度与可中途改目标的位置过渡动画，支持空闲自动停帧并遵守系统「减少动态效果」设置。

### 2. 面向持续交互的低开销设计
- **局部重绘免重排**：hover、press、focus 等纯交互态切换走 **copy-on-write paint scene**，零 `buildUi()`、零重新布局、零文本重新测量。
- **大集合视口虚拟化**：长列表、树形投影与变高卡片网格只物化可见区域及少量缓冲行，稳定 key 保持滚动与选择锚点。
- **纹理与文字瓦片复用**：排版、文字瓦片与图片资源按内容签名与场景代次复用，窗口静置时**零持续重绘**。

### 3. 自绘像素，原生桌面体验
- 不照搬“游戏主循环”思路，把桌面软件最容易掉链子的原生细节接进自绘管线：
- 原生接入**中文系统输入法**（组字、选区、候选框精准跟随光标、撤销/重做）、**系统剪贴板与跨窗拖拽**、**系统全屏与多窗生命周期**，以及 **VoiceOver / AX 辅助功能**。

### 4. AI 运行时原生：改界面不重启，也不丢现场
- **共同信息只定义一次**：同一份 `CjguiSharedFormFieldDescriptor` 同时驱动手写表单、AI 能力发现、运行时生成控件与业务校验，无需维护多套镜像。
- **运行中热构建与多对象隔离**：应用开放受限组件/字段/动作目录，外部调用方在运行期提交结构候选；支持多对象复合组件实例隔离，不串写、不越权。
- **界面文档热切换与独立历史**：支持 `cjgui.ui-document` 的保存、差异预览、热载入与独立会话撤销/重做；界面重排或换肤后，原本正在填写的草稿、焦点与选区继续保留。

<p align="center">
  <img src="docs/assets/demo/cjgui-shared-document-real-demo.gif" alt="人与外部调用方在同一窗口接续操作" />
</p>
<p align="center"><sub>实窗演示：人与外部调用方在同一窗口接续操作同一份业务状态，改写即时落回真实控件。</sub></p>

## 一眼看懂仓颉写法

节选自仓库模板 [ui_only/src/main.cj](runtime/cjgui/templates/macos_application/ui_only/src/main.cj)，普通应用开发不直接触碰 Metal 或 C ABI：

```cangjie
class UiOnlyStarterController <: CjguiComposableUiController {
    // ...
    public func buildUi(): CjguiComposableUiNode {
        let theme = CjguiComposableUiTheme.beaconDark()
        let action = theme.actionStyle(primary: true)

        let root = cjguiComposableLayerHost(1, "ui-only-root", theme.page)
        let content = cjguiComposableVertical(2, "ui-only-content", CjguiComposableUiStyle(
            padding: 16, gap: 10, growY: 1, cornerRadius: 18, clipsContent: true,
            background: CjguiComposableUiColor(0.12, 0.18, 0.30, 0.86),
            border: CjguiComposableUiColor(0.25, 0.38, 0.60, 0.82)
        ))
        content.add(cjguiComposableText(3, "ui-only-title", "我的本地工具", theme.heading))
        content.add(cjguiComposableTextInput(6, "ui-only-note", "短注释", work.note, 0,
            theme.fieldStyle().boundStyle(),
            fieldId: "note", operationActionName: "EDIT_TEXT", displayValueRole: "local"))
        content.add(cjguiComposableButton(7, "ui-only-increment", "计数 +1", "INCREMENT", 0,
            action.boundStyle()))
        root.add(content)
        return root
    }
}
```

## 与其他桌面 GUI 路线的差异

| 常见路线 | CJGUI 的不同 |
| --- | --- |
| **SDL / 底层图形库** | 不止于开窗、事件与 2D 贴图；CJGUI 在仓颉内完整实现布局、虚拟集合、状态事务、中文 IME 与无障碍，macOS 直连 Metal。 |
| **AppKit / SwiftUI 控件封装** | 保留系统窗口、文字与输入服务，按钮、列表、输入区、弹层与合成效果由统一仓颉场景自绘，可跨应用与跨端复用。 |
| **Flutter / Qt** | 逻辑与界面引擎都留在仓颉，不携带庞大的 C++/Dart 第三方 GUI 运行时；通过极窄原生桥直连平台图形与输入服务。 |
| **GPUI** | 同样坚持原生自绘与 GPU 加速路线；CJGUI 进一步把字段契约、业务 owner、运行时生成与人机共同操作做进框架主模型。 |
| **Electron / WebView** | 编译为原生可执行程序并通过 GPU 管线绘制；AI 通过结构化目录和真实动作交互，不靠截图猜测或模拟点击坐标。 |

## 平台矩阵与当前进展

> 各平台均按独立实测证据验收，不互相代证；详细记录与未验边界见 [实时开发动态](runtime/cjgui/ACTIVE_DIRECTION.md)。

| 平台 | 角色与图形底座 | 当前进展 |
| --- | --- | --- |
| **macOS** | 参考主平台 · `AppKit + Metal` | **首版已达成（2026-12-06 有条件封版收口）**：双导出源码 SDK 逐字节一致（`source-lock` 997/997、`PUBLIC_API.md` 零漂移、生产归档 0 原生测试符号）；原始 68 卡整页首次切窄 808→542 pt 首帧 54.5–58.0 ms（<100 ms）；真实长文消费者 Pharos Mark 完成全选/剪贴/中文输入/撤销重做/返回首页与惯性一击选中实测（0 刷新报错）；规则集保存/关闭与「更多」弹层旁白实测通过。保留项（千条规则 Metal 呈现 p95 33.2–36.4 ms vs 32 ms、查找规则弹窗旁白抢焦、两例合成 0 字节边界）记入后续迭代。 |
| **Windows** | 同核推进 · 共享核心迁移 | 已完成独立预览包、双窗连续编辑、部分预设菜单与系统 IME 验证，持续向共享核心收口。 |
| **Linux (X11)** | 同核推进 · 共享核心 | 已跑通窗口、组透明度隔离合成、普通负载（启动约 0.3s、静置 0 重绘）与包外建项；Wayland、物理 GPU、读屏与 IME 待验。 |
| **HarmonyOS** | 同核推进 · 共享核心 | 正在复用仓颉共享核心推进原生接入与真机验证。 |

## 快速开始

环境要求：`macOS (Apple Silicon)` · `仓颉 1.1.3` · `Xcode Command Line Tools` · `Python 3.11+`

### 1. 运行仓库示例

```sh
git clone https://gitcode.com/aiulms/cjgui.git
cd cjgui
zsh runtime/cjgui/examples/rule_set_window_app/run.sh
```

上面用的是 GitCode 镜像；国内也可从 AtomGit 托管克隆：`git clone https://atomgit.com/aiulms/cjgui.git`。

### 2. 创建自己的 macOS 应用

```sh
# 可选模板：ui-only（纯手写 UI）| collaboration（人机共同操作）| mixed-form（手写 + 运行时生成混合）
zsh runtime/cjgui/scripts/create_macos_application.sh ui-only /tmp/MyCJGUIApp
zsh /tmp/MyCJGUIApp/run.sh
```

### 3. 导出独立源码 SDK

```sh
zsh runtime/cjgui/scripts/export_framework_preview.sh /tmp/cjgui-sdk --profile full
```

仓库与 SDK 随附 `cjgui-app-dev` 技能，帮助开发 AI 检索同版公开 API、生成应用代码并自动核对布局与渲染诊断。

## 文档与生态

- 官方网站：[https://www.cjgui.com](https://www.cjgui.com)
- AtomGit 托管：[https://atomgit.com/aiulms/cjgui](https://atomgit.com/aiulms/cjgui)（国内镜像）
- [macOS 开发者快速上手](runtime/cjgui/preview/MACOS_DEVELOPER_QUICKSTART.md) · [macOS 首版候选公共子集](runtime/cjgui/preview/MACOS_CANDIDATE_SUBSET.md)
- [Runtime 与 API 文档](runtime/cjgui/README.md) · [macOS 应用宿主与打包](runtime/cjgui/MACOS_APPLICATION_HOST.md)
- [AI 原生共同操作契约](docs/core/AI_NATIVE_UI_SEMANTICS.md) · [项目方向](docs/core/GUI_PROJECT_DIRECTION.md)
- [实时开发动态](runtime/cjgui/ACTIVE_DIRECTION.md) · [完整文档目录](docs/README.md) · [协作规则](AGENTS.md)

## 许可证

[Apache License 2.0](LICENSE) · Copyright 2026 CJGUI contributors · [NOTICE](NOTICE)

# visual-card starter（Linux 建项入口）

F6 视觉状态卡的 Linux 版：渐变/圆角/阴影、tween/spring 动画与 reduce-motion、折线/多边形矢量徽章，
全部走公开 composable API；徽章点击回读同一个 controller 业务状态。

## 建项

```bash
runtime/cjgui/platforms/linux/scripts/create_linux_application.sh visual-card \
  /abs/path/to/new-application --framework /abs/path/to/runtime/cjgui
```

## 构建与启动

```bash
cd /abs/path/to/new-application
export CJGUI_CANGJIE_TOOLCHAIN=/abs/path/to/cangjie/envsetup.sh
./run.sh run                # 自带相位断言，无 ack 等待
./run.sh run -- --phase-dir /tmp/card-phases   # 按 ack 文件逐个相位停住（截图/点击驱动）
```

启动后 stdout 打印 `F6_VISUAL_READY`、`F6_VISUAL_PHASE …`、`F6_ASSERT …`、`F6_VISUAL_RESULT failed=…`。

## 与 macOS 原件的差异

只有宿主类型：macOS 的 `CjguiMacosApplicationHost` 换成 Linux 的 `CjguiLinuxApplicationHost`；
其余控制器、视觉声明与断言与 macOS 原件一致。`--phase-dir` 的 ack 协议保留，用于
“标记 → 截图/点击 → ack”的外部驱动。

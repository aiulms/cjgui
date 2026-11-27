# 负载夹具示例（load_app_application）

纯手写 CJGUI 鸿蒙消费者示例：20 个可编辑字段 + 计数滑块 + 树/多选/级别选择，
演示**指针捕获接线的责任入口**（与 macOS 同一语义）：

- owner 真实写入历史：`acceptedCountWrites()` 记录全部受理写入；
- 捕获自写排除：`pointerCaptureVersion` 返回 `acceptedCountWrites - captureSelfWrites`，
  一次合法拖动不会因自身写入被撤销；
- 转移入口累计历史：可见性/紧凑布局切换在责任入口推进
  `sliderTransferTransitions()`，映射查询按差量推进 `sliderMappingRevision`；
  两次查询之间 A→B→A 各记一次，历史不丢；
- 公开动作走统一 owner：`TOGGLE_SLIDER`/`COMPACT_ON`/`COMPACT_OFF` 经
  `execute()` 路由到 `setSliderVisible`/`setCompactSlider`（同值不算新转移）；
- owner 写入前有效性检查：`intent.isCurrent()` 不通过直接拒绝，不写 owner、
  不推进受理计数；
- 真实回执链：受理写入 → 同值 `intent.commit` → 映射 `outputReadback` 读回 owner。

外部协议作用域：`SET_COUNT`/`EDIT_FIELD`/`TOGGLE_SLIDER`/`COMPACT_*`/
`GET_CONTEXT`/`GET_UI_STRUCTURE` 等。测试用自动隐藏、resize、竞速驱动（ARM_*
装置、场景 3 钩子）**不在本示例**——它们属于框架测试输入。

树用同版的虚拟列表共享视口入口，保留树源和树语义。树内拖动先用树的滚动余量，
到边界后共同滚动路径把剩余位移交给外层表单。

「暂停/恢复计数加一」和公开的 `SET_BUMP_ENABLED(enabled: BOOLEAN)` 写入同一 owner
字段 `bumpEnabled`。关闭时 `BUMP` 在共同入口拒绝，数字输入和滑块仍可用
`SET_COUNT` 写计数。`GET_CONTEXT` 提供 `bumpEnabled`、`count` 和 `countAcceptedWrites`，
后者累计受理的计数写入。

建项/构建（SDK 内，TARGET 可为含空格的仓库外路径）：
```sh
bash <SDK>/tools/create-ohos-application.sh "<TARGET>" \
  --bundle com.example.cjguislidercapture --app-name "负载夹具" \
  --business <SDK>/runtime/cjgui/examples/load_app_application/src \
  --business-package cjgui_load_app_application --business-dir load_app
bash <SDK>/tools/build-and-run.sh "<TARGET>" --core-profile main
```
注意：`--business` 指向示例的 `src` 目录（建项器把该目录内容复制为业务包源码，
传包根会在业务 src 内嵌套一层包结构导致编译失败）；公开入口是连字符命名的
`tools/create-ohos-application.sh`。默认构建输出位于 `<TARGET>/build/cjgui-build-artifacts`，
可用 `CJGUI_BUILD_ARTIFACT_ROOT` 显式覆盖。

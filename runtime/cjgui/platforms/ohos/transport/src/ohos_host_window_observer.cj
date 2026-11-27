// 可选宿主窗口观察者（2026-11-13，OHOS 平台包）。
//
// 平台宿主创建窗口后把同一实例送进来；业务接缝可注册观察者取得窗口
// （布局/键盘几何需要）。未注册的标准消费者安全无操作，不要求任何业务包
// 实现新的必需符号，也不建立第二个窗口所有者。
package cjgui_ohos_transport

import cjgui.*

private var HOST_WINDOW_OBSERVER: ?(CjguiComposableUiWindow) -> Unit = None

public func cjguiOhosRegisterHostWindowObserver(observer: (CjguiComposableUiWindow) -> Unit): Unit {
    HOST_WINDOW_OBSERVER = Some(observer)
}

public func cjguiOhosOfferHostWindow(window: CjguiComposableUiWindow): Unit {
    match (HOST_WINDOW_OBSERVER) {
        case Some(observer) => observer(window)
        case None => ()
    }
}

// 书籍清单的宿主接缝：平台模板 ohos_app.cj 只调用这些函数。
//
// 与设置示例的差别就是"业务替换"本身：不同的字段/规则/布局、不同的 capability
// 文本，没有一行 native、没有一个框架内部符号需要修改。
package cjgui_reading_list_application

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*

private var readingDomain: ?CjguiReadingDomain = None
private var readingController: ?CjguiReadingController = None
private var readingStartupNote: String = ""

public func readingAuthorization(): CjguiSharedOperationExternalAuthorization {
    let all = ArrayList<Int64>()
    return CjguiSharedOperationExternalAuthorization("书籍清单本地客户端", "cjgui-reading-list-agent-20261109",
        ArrayList<CjguiSharedOperationExternalActionScope>([
            CjguiSharedOperationExternalActionScope("GET_CONTEXT", all, true),
            CjguiSharedOperationExternalActionScope("GET_CHANGES", all, true),
            CjguiSharedOperationExternalActionScope("ADVANCE", all, true),
            CjguiSharedOperationExternalActionScope("EDIT_TITLE", all, true),
            CjguiSharedOperationExternalActionScope("SET_FINISHED", all, true)
        ]))
}

public func cjguiOhosConsumerInitialize(filesDir: String, exitRequest: () -> Unit): CjguiComposableUiController {
    let _ = exitRequest
    let statePath: Option<String> = if (filesDir.size == 0) {
        None
    } else {
        Some("${filesDir}/reading_list.state")
    }
    let domain = CjguiReadingDomain(persistPath: statePath)
    let snapshot = domain.snapshot()
    let controller = CjguiReadingController(domain)
    readingDomain = domain
    readingController = controller
    readingStartupNote = "reading state: ${domain.lastPersistReason} version=${snapshot.version} " +
        "progress=${snapshot.progress} finished=${snapshot.finished}; generated region: disabled (handwritten only)"
    return controller
}

public func cjguiOhosConsumerStartupNote(): String {
    return readingStartupNote
}

public func cjguiOhosConsumerExternalConnection(): CjguiSharedOperationExternalConnection {
    match (readingDomain) {
        case Some(domain) => return CjguiSharedOperationExternalConnection(domain, readingAuthorization(), domain)
        case None => throw IllegalStateException("reading consumer not initialized")
    }
}

/// 本应用只提供手写界面：不注册运行时生成提供者（宿主据此跳过，不伪称支持）。
public func cjguiOhosConsumerGeneratedRegion(): ?CjguiGeneratedUiWindowRegion {
    return None
}

public func cjguiOhosConsumerSettleDocument(): Bool { return false }

public func cjguiOhosConsumerDocumentStatus(): String { return "界面文档：未启用（纯手写应用）" }

public func cjguiOhosConsumerTakePendingFocus(): ?String { return None }

public func cjguiOhosConsumerGeneratedDiagnostics(): String { return "" }

public func cjguiOhosConsumerPrepareShutdown(): String { return "界面文档：未启用（纯手写应用）" }

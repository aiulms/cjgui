// Experimental per-view context for applications that project the same shared
// owner into more than one window or region. It owns only the VIEW state:
// which document this view is bound to, its globally unique binding generation,
// focus, the last native selection snapshot (UTF-16 units plus the document
// version it was read at), the last native scroll observation and read-only
// presentation. The document body, version, history and file binding stay in
// the single shared owner (CjguiTextDocumentWorkspace). This class never writes
// the owner, and it never invents a second long-lived document copy.
//
// Authority boundary: the native input surface is the producer for caret,
// selection and scroll observations within one run. A view context is a
// snapshot/validity record consumed by application work sessions, restore and
// diagnostics; it is not an independent writer that other views may update.
package cjgui

import std.collection.*

/// One view's selection snapshot. `valid=false` means the selection was recorded
/// for another document version and must be re-derived from the native view (or
/// explicitly relocated through a native restore entry) before it is used for an
/// edit. Invalid selections are never written into the document owner.
public class CjguiComposableUiViewSelection {
    public let start: Int64
    public let end: Int64
    public let documentVersion: Int64
    public let valid: Bool

    public init(start: Int64, end: Int64, documentVersion: Int64, valid: Bool) {
        this.start = start
        this.end = end
        this.documentVersion = documentVersion
        this.valid = valid
    }
}

/// Experimental API (multi-view workspaces). The identifier pair is
/// application-owned and target-token safe (ASCII letters, digits, '-', '_',
/// ':'); it is a logical address, never a native handle or process identity.
public class CjguiComposableUiViewContext {
    public let windowId: String
    public let viewId: String
    private var boundDocumentId: Int64 = -1
    private var bindingGenerationValue: Int64 = 0
    private var focused: Bool = false
    private var selectionStartValue: Int64 = 0
    private var selectionEndValue: Int64 = 0
    private var selectionVersionValue: Int64 = -1
    private var selectionValidValue: Bool = false
    private var scrollValue: Int64 = 0
    private var scrollVersionValue: Int64 = -1
    private var readOnlyValue: Bool = false

    public init(windowId: String, viewId: String) {
        this.windowId = windowId
        this.viewId = viewId
    }

    public func documentId(): Int64 { return boundDocumentId }

    public func bindingGeneration(): Int64 { return bindingGenerationValue }

    /// Bind this view to one document identity. `generation` must be allocated
    /// by the application's single monotonic allocator so a new controller (or a
    /// reopened window) cannot collide with a retired binding generation.
    /// Repeating the same (documentId, generation) is an idempotent success.
    public func bind(documentId: Int64, generation: Int64): Bool {
        if (documentId < 0 || generation <= 0) { return false }
        if (documentId == boundDocumentId && generation == bindingGenerationValue) { return true }
        if (generation <= bindingGenerationValue) { return false }
        boundDocumentId = documentId
        bindingGenerationValue = generation
        selectionValidValue = false
        selectionVersionValue = -1
        scrollValue = 0
        scrollVersionValue = -1
        return true
    }

    /// Explicit unbind (retire this view's document binding). The last valid
    /// selection and scroll observation are dropped. The retired generation is
    /// kept as this view's last binding instead of being advanced here: the
    /// registry is the single allocator, and a value this view invented would
    /// make the next allocation equal to it (a reopened window's first bind
    /// would then be rejected as "not newer"). The next bind must still carry a
    /// strictly newer allocation, so an old generation stays rejected.
    public func unbind(): Bool {
        boundDocumentId = -1
        selectionValidValue = false
        selectionVersionValue = -1
        scrollValue = 0
        scrollVersionValue = -1
        focused = false
        return true
    }

    /// Focus is per-window view state. The registry's focus helper clears the
    /// other views of the same window only; two windows may each have one
    /// focused editor.
    public func setFocused(value: Bool): Unit { focused = value }

    public func isFocused(): Bool { return focused }

    /// Record the native selection for THIS view. The document version is the
    /// owner version the native projection was built from; a call without the
    /// exact current version marks the selection invalid instead of guessing.
    public func setSelectionFromNative(start: Int64, end: Int64, documentVersion: Int64): Bool {
        if (start < 0 || end < start || documentVersion < 0) {
            selectionValidValue = false
            return false
        }
        selectionStartValue = start
        selectionEndValue = end
        selectionVersionValue = documentVersion
        selectionValidValue = true
        return true
    }

    /// External document change: a selection recorded at another version is
    /// kept only as an invalid reading anchor so the caller re-reads the native
    /// view (or reports a named fallback) instead of writing an old range into a
    /// new body.
    public func noteDocumentVersion(documentVersion: Int64): Bool {
        if (selectionValidValue && selectionVersionValue != documentVersion) {
            selectionValidValue = false
            return false
        }
        return true
    }

    public func invalidateSelection(): Unit { selectionValidValue = false }

    public func selection(): CjguiComposableUiViewSelection {
        return CjguiComposableUiViewSelection(selectionStartValue, selectionEndValue,
            selectionVersionValue, selectionValidValue)
    }

    /// Native scroll observation for this view. It is diagnostic/session input,
    /// not an independent scroll writer; the native multiline surface stays the
    /// single producer within one run.
    public func setScrollFromNative(position: Int64, documentVersion: Int64): Unit {
        scrollValue = if (position < 0) { 0 } else { position }
        scrollVersionValue = documentVersion
    }

    public func scrollPosition(): Int64 { return scrollValue }

    public func scrollDocumentVersion(): Int64 { return scrollVersionValue }

    public func setReadOnly(value: Bool): Unit { readOnlyValue = value }

    public func isReadOnly(): Bool { return readOnlyValue }

    /// Stable logical snapshot for diagnostics and an application work-session
    /// payload. It carries no native handle, endpoint identity or target token.
    public func snapshotText(): String {
        return "window=${windowId};view=${viewId};document=${boundDocumentId};" +
            "binding=${bindingGenerationValue};focus=${focused};" +
            "selection=${selectionStartValue},${selectionEndValue}," +
            "${selectionVersionValue},${selectionValidValue};" +
            "scroll=${scrollValue},${scrollVersionValue};readonly=${readOnlyValue}"
    }
}

/// Registry over application-created view contexts. It owns the single monotonic
/// binding-generation allocator, source-tagged focus and explicit retirement; it
/// never copies the document owner and never takes part in owner writes.
public class CjguiComposableUiViewRegistry {
    private let entries: HashMap<String, CjguiComposableUiViewContext> = HashMap<String, CjguiComposableUiViewContext>()
    private var nextGenerationValue: Int64 = 0

    public init() {}

    /// Allocate a process-global binding generation. A reopened window or a new
    /// controller asks for a fresh value; it can never reuse a retired one.
    public func allocateBindingGeneration(): Int64 {
        nextGenerationValue += 1
        return nextGenerationValue
    }

    /// Keep the allocator strictly ahead of every binding it must retire. The
    /// allocator already handed these values out, so this normally does
    /// nothing; it makes the "next allocation is newer than any retired
    /// binding" invariant hold even when a caller bound a value that did not
    /// come from this instance.
    private func noteRetiredGeneration(generation: Int64): Unit {
        if (generation > nextGenerationValue) { nextGenerationValue = generation }
    }

    public func register(windowId: String, viewId: String): Bool {
        let key = "${windowId}/${viewId}"
        if (entries.contains(key)) { return false }
        entries.add(key, CjguiComposableUiViewContext(windowId, viewId))
        return true
    }

    public func view(windowId: String, viewId: String): ?CjguiComposableUiViewContext {
        return entries.get("${windowId}/${viewId}")
    }

    public func views(): ArrayList<CjguiComposableUiViewContext> {
        let result = ArrayList<CjguiComposableUiViewContext>()
        for (view in entries.values()) { result.add(view) }
        return result
    }

    public func viewsForWindow(windowId: String): ArrayList<CjguiComposableUiViewContext> {
        let result = ArrayList<CjguiComposableUiViewContext>()
        for (view in entries.values()) {
            if (view.windowId == windowId) { result.add(view) }
        }
        return result
    }

    public func viewsForDocument(documentId: Int64): ArrayList<CjguiComposableUiViewContext> {
        let result = ArrayList<CjguiComposableUiViewContext>()
        for (view in entries.values()) {
            if (view.documentId() == documentId) { result.add(view) }
        }
        return result
    }

    /// Focus one view as the source of a focus event: views of the SAME window
    /// lose focus; other windows keep their own focused editor.
    public func focus(windowId: String, viewId: String): Unit {
        for (view in entries.values()) {
            if (view.windowId == windowId) { view.setFocused(view.viewId == viewId) }
        }
    }

    /// Retire one view: clear focus and unbind its document. The context object
    /// stays registered (still addressable by its logical pair) until the window
    /// itself retires; a later bind must use a new generation.
    public func retireView(windowId: String, viewId: String): Unit {
        if (let Some(view) <- entries.get("${windowId}/${viewId}")) {
            noteRetiredGeneration(view.bindingGeneration())
            let _ = view.unbind()
        }
    }

    /// Retire every view of one closing window so a reopened window can never
    /// inherit old document bindings, focus or selection anchors. The allocator
    /// is advanced past every retired generation, which makes the first bind of
    /// the reopened window strictly newer.
    public func retireWindow(windowId: String): Unit {
        for (view in viewsForWindow(windowId)) {
            noteRetiredGeneration(view.bindingGeneration())
            let _ = view.unbind()
        }
    }

    /// Document close: every view bound to that document loses its binding and
    /// selection; the caller rebinds explicitly after reopening.
    public func retireDocument(documentId: Int64): Unit {
        for (view in viewsForDocument(documentId)) {
            noteRetiredGeneration(view.bindingGeneration())
            let _ = view.unbind()
        }
    }
}

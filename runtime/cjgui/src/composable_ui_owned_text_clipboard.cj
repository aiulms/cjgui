package cjgui

import std.convert.*

/// Opt in to token-only paste directed at this window's installed visual text.
public interface CjguiComposableUiOwnedTextClipboardProvider {
    func applyOwnedTextClipboardPaste(event: CjguiOwnedTextClipboardPaste): CjguiComposableUiDispatchResult
}

/// Immutable native target of one token paste. Compare against the window's
/// current completion before accepting work, and again before an asynchronous commit.
public class CjguiOwnedTextClipboardInstallation {
    public let transferId: UInt64
    private let session: UInt64
    private let raw: InternalRendererPumpResult
    private let generation: UInt64
    private let window: UInt64
    private let proxy: UInt64
    private let selectionRevision: UInt64
    private let projection: UInt64
    private let context: Int64
    private let ownerRevision: Int64
    private let ownerVersion: Int64

    init(session: UInt64, raw: InternalRendererPumpResult, values: Array<UInt64>, ownerRevision: Int64,
        ownerVersion: Int64) {
        this.session = session
        this.raw = raw
        this.generation = values[0]
        this.window = values[1]
        this.transferId = values[2]
        this.proxy = values[3]
        this.selectionRevision = values[4]
        this.projection = values[5]
        this.context = Int64(values[6])
        this.ownerRevision = ownerRevision
        this.ownerVersion = ownerVersion
    }

    public func matches(completion: CjguiInstalledSelectionCompletion): Bool {
        return completion.windowSession == session && completion.rendererSessionGeneration == generation &&
            completion.windowInstanceToken == window && completion.transferId == transferId &&
            completion.targetBindingEpoch == raw.bindingEpoch && completion.targetNodeId == Int64(raw.nodeId) &&
            completion.targetResourceId == raw.resourceId && completion.targetNodeKind == Int64(raw.nodeKind) &&
            completion.targetSceneVersion == Int64(raw.projectionVersion) &&
            completion.targetProjectionVersion == Int64(projection) && completion.targetProxyGeneration == proxy &&
            completion.targetSelectionRevision == selectionRevision &&
            completion.targetSelectionStart16 == Int64(raw.selectionStart) &&
            completion.targetSelectionEnd16 == Int64(raw.selectionEnd) &&
            completion.semantic.contextEpoch == context && completion.sourceSelection.version == ownerVersion &&
            completion.sourceSelection.revision == ownerRevision
    }
}

/// An opaque clipboard token and the authority present at its original paste.
/// Receiving this event does not grant a write or settle the owner's operation.
public class CjguiOwnedTextClipboardPaste {
    public let token: String
    public let windowIdentity: String
    public let nativeEventId: UInt64
    public let deliveryOrdinal: UInt64
    public let ownerResourceId: Int64
    public let ownerVersion: Int64
    public let installation: CjguiOwnedTextClipboardInstallation

    init(token: String, windowIdentity: String, nativeEventId: UInt64, deliveryOrdinal: UInt64,
        ownerResourceId: Int64, ownerVersion: Int64, installation: CjguiOwnedTextClipboardInstallation) {
        this.token = token
        this.windowIdentity = windowIdentity
        this.nativeEventId = nativeEventId
        this.deliveryOrdinal = deliveryOrdinal
        this.ownerResourceId = ownerResourceId
        this.ownerVersion = ownerVersion
        this.installation = installation
    }
}

extend CjguiComposableUiWindow {
    /// Enable the private token consumer on this open window.
    public func enableOwnedTextClipboard(): Bool {
        let installed = match (this.installedSelectionCompletion()) {
            case Some(value) => value
            case None => return false
        }
        return internalRendererEnableOwnedTextClipboard(installed.windowSession,
            installed.rendererSessionGeneration, installed.transferId)
    }

    /// Publish one small opaque token. At most 1 MiB of optional text can share the same clipboard item.
    public func publishOwnedTextClipboard(token: String, standardText!: ?String = None): Bool {
        return this.isOpen() && internalRendererOwnedTextClipboardToken(token,
            publish: true, standardText: standardText)
    }

    /// Verify that the original publication is still the actual system clipboard item.
    public func ownsTextClipboardToken(token: String): Bool {
        return this.isOpen() && internalRendererOwnedTextClipboardToken(token, publish: false)
    }
}

const CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_OWNED_TEXT_CLIPBOARD_PASTE: UInt32 = 57u32

func cjguiOwnedTextClipboardPaste(event: InternalRendererPumpResult,
    lifetime: CjguiWindowNativeLifetime): ?CjguiOwnedTextClipboardPaste {
    let window = match (lifetime.liveWindowIdentity()) { case Some(value) => value; case None => return None }
    let session = lifetime.sessionToken
    if (lifetime.closeStopsNewOwnerWork() || event.dataTransferEventId == 0u64 ||
        event.bindingEpoch == 0u64 || event.nodeId == 0u64 || event.projectionVersion == 0u64 ||
        event.nodeKind != UInt32(CJGUI_COMPOSABLE_UI_TEXT) || event.selectionStart > event.selectionEnd ||
        internalRendererDataTransferEventFormat(session) != "cjgui.owned-text-clipboard-token" ||
        internalRendererDataTransferEventSourceKind(session) != "owned_text_clipboard") { return None }
    let ordinal = internalRendererDataTransferEventDeliveryOrdinal(session)
    let resource = internalRendererDataTransferEventSourceId(session)
    let version = internalRendererDataTransferEventExpectedOwnerVersion(session)
    if (ordinal == 0u64 || resource <= 0 || version < 0) { return None }
    let fields = internalRendererDataTransferEventSourceIdentity(session).split(":")
    if (fields.size != 8) { return None }
    let values = Array<UInt64>(7, repeat: 0u64)
    for (index in 0..7) {
        values[index] = UInt64.tryParse(fields[index]) ?? 0u64
        if (values[index] == 0u64) { return None }
    }
    let revision = Int64.tryParse(fields[7]) ?? -1
    if (revision < 0 || values[6] > UInt64(Int64.Max)) { return None }
    let bytes = match (internalRendererDataTransferEventBinary(session, event.dataTransferEventId, maximumBytes: 256u32)) {
        case Some(value) => value
        case None => return None
    }
    let token = String.fromUtf8(bytes)
    if (!internalRendererOwnedTextClipboardToken(token, publish: false)) { return None }
    let installed = CjguiOwnedTextClipboardInstallation(session, event, values, revision, version)
    return Some(CjguiOwnedTextClipboardPaste(token, window, event.dataTransferEventId, ordinal, resource, version, installed))
}

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_enable_owned_text_clipboard(session: UInt64, generation: UInt64, transfer: UInt64): Int32
    func cjgui_internal_renderer_publish_owned_text_clipboard(token: CPointer<UInt8>, length: UInt32,
        plain: CPointer<UInt8>, plainLength: UInt32): Int32
    func cjgui_internal_renderer_owns_text_clipboard_token(token: CPointer<UInt8>, length: UInt32): Int32
}

@When[os == "macOS"]
func internalRendererEnableOwnedTextClipboard(session: UInt64, generation: UInt64, transfer: UInt64): Bool {
    return unsafe { cjgui_internal_renderer_enable_owned_text_clipboard(session, generation, transfer) } == CJGUI_INTERNAL_RENDERER_OK
}

@When[os != "macOS"]
func internalRendererEnableOwnedTextClipboard(_session: UInt64, _generation: UInt64, _transfer: UInt64): Bool { return false }

@When[os == "macOS"]
func internalRendererOwnedTextClipboardToken(token: String, publish!: Bool,
    standardText!: ?String = None): Bool {
    let plain = standardText ?? ""
    if (token.size == 0 || token.size > 256 || plain.size > 1024 * 1024) { return false }
    let bytes = token.toArray()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let raw = acquireArrayRawData(bytes)
        status = if (publish) {
            let plainBytes = plain.toArray()
            let contents = acquireArrayRawData(plainBytes)
            let result = cjgui_internal_renderer_publish_owned_text_clipboard(raw.pointer, UInt32(bytes.size),
                contents.pointer, UInt32(plainBytes.size))
            releaseArrayRawData(contents)
            result
        } else {
            cjgui_internal_renderer_owns_text_clipboard_token(raw.pointer, UInt32(bytes.size))
        }
        releaseArrayRawData(raw)
    }
    return status == CJGUI_INTERNAL_RENDERER_OK
}

@When[os != "macOS"]
func internalRendererOwnedTextClipboardToken(_token: String, publish!: Bool,
    standardText!: ?String = None): Bool { return false }

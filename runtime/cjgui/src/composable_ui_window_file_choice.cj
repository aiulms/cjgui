package cjgui

/// One native file sheet and its owner callback. The window keeps the
/// readiness gate and calls delivery from the normal owner pump.
class CjguiComposableUiFileChoice {
    private var pendingFileChoice: ?(UInt64, Array<UInt8>, (CjguiFileChoiceResult) -> Unit) = None

    func begin(sessionToken: UInt64, suggestedSaveName: ?String, initialDirectory: String,
        onCompleted: (CjguiFileChoiceResult) -> Unit): CjguiFileChoiceStart {
        if (pendingFileChoice.isSome()) { return CjguiFileChoiceStart.Failed("busy") }
        let (admission, request) = internalRendererBeginFileChoice(sessionToken, suggestedSaveName, initialDirectory)
        if (request != 0u64) {
            pendingFileChoice = Some((request, Array<UInt8>(CJGUI_FILE_CHOICE_PATH_CAPACITY, repeat: 0u8), onCompleted))
        }
        return admission
    }

    func deliver(sessionToken: UInt64): Bool {
        if (let Some((request, buffer, completed)) <- pendingFileChoice) {
            if (let Some(outcome) <- internalRendererTakeFileChoice(sessionToken, request, buffer)) {
                // Clear before calling the owner so an admitted result cannot
                // be delivered again by a reentrant turn or close.
                pendingFileChoice = None
                completed(outcome)
                return true
            }
        }
        return false
    }

    func retire(): Unit {
        pendingFileChoice = None
    }
}

package cjgui

/// One native file sheet and its owner callback. Both admission and delivery require the same live close gate.
class CjguiComposableUiFileChoice {
    private var pendingFileChoice: ?(UInt64, Array<UInt8>, (CjguiFileChoiceResult) -> Unit) = None

    func chooseDirectory(lifetime: CjguiWindowNativeLifetime): CjguiDirectoryChoice {
        return internalRendererChooseDirectory(lifetime.sessionToken)
    }

    private func ready(lifetime: CjguiWindowNativeLifetime, closeRequests: CjguiWindowCloseRequests): Bool {
        return lifetime.isOpen && !lifetime.hasCloseIntent && !closeRequests.deferred && !closeRequests.hostDecisionPending
    }

    func begin(lifetime: CjguiWindowNativeLifetime, closeRequests: CjguiWindowCloseRequests, suggestedSaveName: ?String, initialDirectory: String,
        onCompleted: (CjguiFileChoiceResult) -> Unit): CjguiFileChoiceStart {
        if (!this.ready(lifetime, closeRequests)) { return CjguiFileChoiceStart.Failed("window_not_ready") }
        let sessionToken = lifetime.sessionToken
        if (pendingFileChoice.isSome()) { return CjguiFileChoiceStart.Failed("busy") }
        let (admission, request) = internalRendererBeginFileChoice(sessionToken, suggestedSaveName, initialDirectory)
        if (request != 0u64) {
            pendingFileChoice = Some((request, Array<UInt8>(CJGUI_FILE_CHOICE_PATH_CAPACITY, repeat: 0u8), onCompleted))
        }
        return admission
    }

    func deliver(lifetime: CjguiWindowNativeLifetime, closeRequests: CjguiWindowCloseRequests): Bool {
        if (!this.ready(lifetime, closeRequests)) { return false }
        let sessionToken = lifetime.sessionToken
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

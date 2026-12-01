package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

/// A retained suffix of native visual input intents from one renderer session.
/// The window verifies accepted text tickets and acknowledges native completion.
class CjguiVisualInputQueue {
    private let intents = ArrayList<CjguiVisualInputIntent>()
    private var generation: UInt64 = 0u64

    func isEmpty(): Bool { return intents.isEmpty() }
    func rendererGeneration(): UInt64 { return generation }

    func pending(): ?CjguiVisualInputIntent {
        if (intents.isEmpty()) { return None }
        return Some(intents[0])
    }

    func headSequenceOr(missing: UInt64): UInt64 {
        return if (intents.isEmpty()) { missing } else { intents[0].sequence }
    }

    func containsHead(sequence: UInt64): Bool {
        return !intents.isEmpty() && intents[0].sequence == sequence
    }

    func clear(): Unit {
        intents.clear()
        generation = 0u64
    }

    func retainInstalled(proof: CjguiInstalledTextIntentProof, preferredX: Float64): Bool {
        if (!intents.isEmpty()) { return false }
        let key = proof.direction
        if (key != "left" && key != "right" && key != "up" && key != "down" &&
            key != "deleteBackward" && key != "deleteForward") { return false }
        generation = proof.rendererSessionGeneration
        intents.add(CjguiVisualInputIntent(proof.rendererSessionGeneration,
            proof.sequence, proof.previousSequence, None, key,
            (proof.modifierFlags & CJGUI_UI_MODIFIER_SHIFT) != 0, preferredX, 0u64,
            sourceChoice: Some(proof.completed.sourceSelection), installedSource: Some(proof)))
        return true
    }

    func retain(inputSequence: UInt64, previousInputSequence: UInt64, rendererSessionGeneration: UInt64,
        sourceTicket: CjguiAcceptedSelectionTicket, direction: String, shift: Bool, preferredX: Float64,
        transferId: UInt64, ownerChoice: () -> ?CjguiSourceSelectionSnapshot): Bool {
        if (generation == 0u64) {
            generation = rendererSessionGeneration
        } else if (generation != rendererSessionGeneration) {
            clear()
            return false
        }
        let expectedPrevious = if (intents.isEmpty()) {
            // This is the head of a new retained suffix. Earlier physical
            // keys may have settled immediately in the product, so the native
            // event's own exact predecessor is the only valid baseline here.
            previousInputSequence
        } else {
            intents[intents.size - 1].sequence
        }
        if (previousInputSequence != expectedPrevious || intents.size >= 64) {
            return false
        }
        intents.add(CjguiVisualInputIntent(rendererSessionGeneration,
            inputSequence, previousInputSequence, Some(sourceTicket), direction, shift, preferredX, transferId,
            sourceChoice: ownerChoice()))
        return true
    }

    func bindTransfer(sequence: UInt64, transferId: UInt64): Bool {
        if (intents.isEmpty() || transferId == 0u64) { return false }
        let head = intents[0]
        if (head.sequence != sequence || head.transferId != 0u64 ||
            head.rendererSessionGeneration != generation) { return false }
        intents[0] = head.withTransfer(transferId)
        return true
    }

    func settle(sequence: UInt64, isCommitted: Bool, isAborted: Bool,
        acceptedSource: ?CjguiAcceptedSelectionTicket, acceptedPreferredX: Float64,
        ownerChoice: () -> ?CjguiSourceSelectionSnapshot): Bool {
        intents.remove(at: 0)
        if (isAborted) {
            clear()
            return true
        }
        if (isCommitted && !intents.isEmpty()) {
            let next = intents[0]
            if (next.previousSequence != sequence) {
                clear()
                return false
            }
            intents[0] = next.rebased(acceptedSource.getOrThrow(), acceptedPreferredX,
                choice: ownerChoice())
        }
        if (intents.isEmpty()) {
            generation = 0u64
        }
        return true
    }

    func pop(): Unit {
        intents.remove(at: 0)
        if (intents.isEmpty()) { generation = 0u64 }
    }

    func confirmHead(ticket: CjguiAcceptedSelectionTicket, transferId: UInt64, preferredX: Float64): Unit {
        intents[0] = intents[0].withConfirmation(ticket, transferId, preferredX)
    }

    func associateNativeTransfer(sequence: UInt64, previousSequence: UInt64,
        rendererGeneration: UInt64, transferId: UInt64): Unit {
        let head = match (pending()) { case Some(value) => value; case None => return }
        if (head.sequence == sequence && head.previousSequence == previousSequence &&
            head.rendererSessionGeneration == rendererGeneration) {
            intents[0] = head.withTransfer(transferId)
        }
    }
}

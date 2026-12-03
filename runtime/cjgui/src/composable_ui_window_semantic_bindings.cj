package cjgui

import std.collection.*

func cjguiWindowNativeSemanticBindingKey(node: CjguiComposableUiLayoutNode): String {
    // Length-prefix each caller-controlled part. Equal numeric node ids
    // cannot make an old AX object follow a different field or operation.
    // A scroll animation belongs to the same viewport identity as wheel
    // admission. Rebinding the node retires its old native AX proxy now,
    // without treating each accepted scene version as a new binding.
    let viewportBinding = match (node.scrollViewport) {
        case Some(viewport) => ":viewport:${viewport.viewStateIdentity()}"
        case None => ""
    }
    return "${node.identityKey.size}:${node.identityKey}" +
        "${node.semanticId.size}:${node.semanticId}" +
        "${node.semanticKey.size}:${node.semanticKey}" +
        "${node.actionName.size}:${node.actionName}" +
        "${node.fieldId.size}:${node.fieldId}" +
        "${node.operationActionName.size}:${node.operationActionName}" +
        "${node.pointerControlRole.size}:${node.pointerControlRole}" +
        "${node.resourceId}:${node.operationResourceId}:${node.nodeKind}:${node.semanticIncarnation}" +
        ":${node.tabsState.isSome()}:${CjguiComposableUiProjectionComparison.tabsBindingOwner(node.tabsState)}:${node.tabsPageKey.size}:${node.tabsPageKey}" +
        viewportBinding
}

/// Epochs follow accepted semantic identities. A candidate can look up the
/// epoch it would get without exposing a rejected identity to input or AX.
class CjguiWindowSemanticBindings {
    private var accepted = HashMap<Int64, (String, UInt64)>()

    func currentEpoch(node: CjguiComposableUiLayoutNode): UInt64 {
        return acceptedEpochForKey(node.nodeId, cjguiWindowNativeSemanticBindingKey(node))
    }

    func candidateEpoch(node: CjguiComposableUiLayoutNode, sceneVersion: Int64): UInt64 {
        let prior = currentEpoch(node)
        return if (prior == 0u64) { UInt64(sceneVersion) } else { prior }
    }

    func publishAccepted(scene: CjguiComposableUiScene): Unit {
        // Resolve every node against the old full table so a retained node can
        // move ahead of its old index in the new scene.
        let next = HashMap<Int64, (String, UInt64)>()
        for (node in scene.nodes()) {
            let key = cjguiWindowNativeSemanticBindingKey(node)
            let prior = acceptedEpochForKey(node.nodeId, key)
            let epoch = if (prior == 0u64) { UInt64(scene.version) } else { prior }
            next.add(node.nodeId, (key, epoch))
        }
        accepted = next
    }

    func clear(): Unit { accepted.clear() }

    private func acceptedEpochForKey(nodeId: Int64, key: String): UInt64 {
        if (let Some((acceptedKey, epoch)) <- accepted.get(nodeId)) {
            if (acceptedKey == key) { return epoch }
        }
        return 0u64
    }
}

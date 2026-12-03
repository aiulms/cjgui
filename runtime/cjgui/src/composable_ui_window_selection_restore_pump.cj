package cjgui

/// 安装决策。返回 `(carriesInstalledSource, sourceInstall)`：前者表示本次准入的
/// 正文能作为已安装源区间的基，后者表示本次尝试走 owner 源安装。
func cjguiSelectionRestoreInstallDecision(request: CjguiPendingSelectionRestore, rangeSupported: Bool,
    deltaDeliveryEnabled: Bool, ownedNodeId: Int64, ownedResourceId: Int64,
    sharedBudgetAttached: Bool): (Bool, Bool) {
    // This path installs an ordinary source-range basis. Cross-selection
    // transfer support is a separate capability; Windows also needs this
    // receipt after IME/Undo/public writes replace the owner version.
    let carriesInstalledSource = rangeSupported && deltaDeliveryEnabled &&
        request.nodeId == ownedNodeId && request.resourceId == ownedResourceId &&
        request.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
    // A ranged source restore needs the actual installation receipt even when
    // its caller has not attached a shared owner budget. Keep the same ticket
    // on the prepared-proxy path; the legacy focus-then-arm path cannot
    // establish this candidate's input provenance.
    let sourceInstall = (sharedBudgetAttached || carriesInstalledSource) && request.nodeId == ownedNodeId &&
        request.resourceId == ownedResourceId &&
        request.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT && request.value.size <= 65536
    return (carriesInstalledSource, sourceInstall)
}

/// Arm the basis for this scene after the owner has confirmed its source version.
func cjguiSelectionRestoreArmBasis(sourceBasis: ?CjguiInstalledRangeBasis, sessionToken: UInt64,
    request: CjguiPendingSelectionRestore, installScene: Int64): String {
    let basis = match (sourceBasis) {
        case Some(value) => value
        case None => return "source_basis_unavailable"
    }
    if (basis.text != request.value) { return "source_basis_text_changed" }
    let status = internalRendererArmInstalledRange(sessionToken, basis,
        UInt64(installScene), UInt64(request.nodeId), request.resourceId)
    return if (status == CJGUI_INTERNAL_RENDERER_OK) { "" } else { "source_basis_arm:${status}" }
}

/// 这里只承接真正连续的工作：共享 turn 的 deadline 与 native 安装操作，仍在
/// identity 复核之后才读取 budget。回执原样交回宿主，由宿主在 native 返回后重读 binding 和
/// 票据、记录阶段并决定 defer 与安装是否被接受。
func cjguiSelectionRestoreNativeInstall(sessionToken: UInt64, request: CjguiPendingSelectionRestore,
    installScene: Int64, sourceInstall: Bool, ownerTurnBudget: ?CjguiOwnerTurnBudget,
    ordinaryPaintNative: CjguiSelectionPaintNativeRestoreBox): (Int32, Int64, Int64, Bool) {
    if (sourceInstall) {
        let sharedDeadline = match (ownerTurnBudget) {
            case Some(budget) => budget.deadlineNs()
            case None => 0u64
        }
        let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
        // No active shared turn still gets a bounded preparation
        // unit, rather than deadline=0's synchronous legacy tail.
        let deadline = if (sharedDeadline != 0u64) { sharedDeadline } else {
            if (now <= UInt64.Max - 8000000u64) { now + 8000000u64 } else { UInt64.Max }
        }
        return internalRendererInstallOwnedSourceSelection(sessionToken, request.nodeId, request.resourceId,
            installScene, request.bindingEpoch, request.id, deadline,
            request.value, request.anchor16, request.focus16)
    }
    let legacy = internalRendererRestoreComposableSelectionForPaint(sessionToken, request.nodeId, request.resourceId,
        request.nodeKind, installScene, request.value, request.anchor16, request.focus16,
        request.bindingEpoch, request.id)
    ordinaryPaintNative.value = legacy[3]
    return (legacy[0], legacy[1], legacy[2], false)
}

/// 带冻结源选择的请求经 owner mirror 票提交，其余直接安装。`install` 是泵构造的
/// 原阶段安装函数值；提交期间由选择提交门界定。
func cjguiSelectionRestoreCommitInstalled(session: CjguiTextSession,
    request: CjguiPendingSelectionRestore, install: () -> Bool,
    transfer: CjguiWindowSelectionTransfer): Bool {
    transfer.beginInstall()
    if (request.commitSourceSelection) {
        if (request.sourceCoordinatesAreBytes) {
            return session.commitSourceSelectionInMirrorTicket(request.semantic,
                request.sourceAnchor16, request.sourceFocus16, install)
        }
        return session.commitSelectionTicket(request.semantic, request.sourceAnchor16, request.sourceFocus16, install)
    }
    return install()
}

/// 普通路径还要在发布前确认它刚安装的 native 选择仍对得上同一会话票据；带源选择
/// 的请求走自己的 mirror 票，不需要这一步。
func cjguiSelectionRestoreConfirmRefused(request: CjguiPendingSelectionRestore,
    session: CjguiTextSession): Bool {
    if (request.commitSourceSelection || !session.needsNativeSelectionRestore()) { return false }
    let start = if (request.sourceAnchor16 < request.sourceFocus16) {
        request.sourceAnchor16
    } else { request.sourceFocus16 }
    let end = if (request.sourceAnchor16 > request.sourceFocus16) {
        request.sourceAnchor16
    } else { request.sourceFocus16 }
    return !session.confirmNativeSelectionRestored(request.semantic.contentVersion, start, end)
}

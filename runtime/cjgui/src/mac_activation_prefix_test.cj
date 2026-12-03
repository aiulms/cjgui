package cjgui

import std.collection.*

private func prefixFixture(kind: UInt32, ordinal: UInt32, nonce!: UInt64 = 1u64,
    generation!: UInt64 = 7u64, binding!: UInt64 = 1u64, resource!: Int64 = 102, eventBinding!: UInt64 = 0u64): InternalRendererPumpResult {
    var p = InternalRendererActivationPrefix()
    p.sessionGeneration = generation
    p.nonce = nonce
    p.sceneVersion = 1u64
    p.nodeId = 4u64
    p.resourceId = resource
    p.nodeKind = 4u32
    p.bindingEpoch = binding
    p.ordinal = ordinal
    p.secondKind = 27u32
    p.memberCount = 2u32
    p.memberKind = kind
    return InternalRendererPumpResult(0, kind, 0u32, 0u32, 0u32, 4u64, 1u64, resource, 4u32,
        0, 0, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0,
        0u64, eventBinding, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64, activationPrefix: p)
}

@Test
func activationPrefixNoneAndBudgetYieldDoNotEndActualPair(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(prefixFixture(31u32, 1u32), 1u64, true), 1)
    @Assert(gate.admit(prefixFixture(0u32, 0u32, nonce: 0u64), 1u64, false), 0)
    @Assert(gate.pending(), true)
    @Assert(gate.admit(prefixFixture(27u32, 2u32), 1u64, true), 2)
    gate.settleSecond()
    @Assert(gate.pending(), false)
    @Assert(gate.admit(prefixFixture(27u32, 2u32), 1u64, true), -1)
}

@Test
func activationPrefixRebindClosesAndRejectsOriginalSuffix(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(prefixFixture(31u32, 1u32), 1u64, true), 1)
    @Assert(gate.admit(prefixFixture(27u32, 2u32), 2u64, true), -1)
    @Assert(gate.pending(), false)
    @Assert(gate.admit(prefixFixture(31u32, 1u32, nonce: 2u64, binding: 2u64), 2u64, true), 1)
}

@Test
func activationPrefixIndependentEventCannotExtendOldNonce(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(prefixFixture(31u32, 1u32), 1u64, true), 1)
    @Assert(gate.admit(prefixFixture(31u32, 0u32, nonce: 0u64), 1u64, true), 0)
    @Assert(gate.admit(prefixFixture(27u32, 2u32), 1u64, true), -1)
}

@Test
func activationPrefixCloseAndSlotReuseCannotAuthorizeLateSecond(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(prefixFixture(31u32, 1u32), 1u64, true), 1)
    gate.cancel()
    @Assert(gate.admit(prefixFixture(27u32, 2u32), 1u64, true), -1)
    @Assert(gate.admit(prefixFixture(31u32, 1u32, generation: 8u64), 1u64, true), 1)
}

@Test
func activationPrefixStaleTargetAndAlteredResourceAreRejected(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(prefixFixture(31u32, 1u32), 1u64, false), -1)
    @Assert(gate.pending(), false)
    @Assert(gate.admit(prefixFixture(31u32, 1u32), 1u64, true), 1)
    @Assert(gate.admit(prefixFixture(27u32, 2u32, resource: 103), 1u64, true), -1)
    @Assert(gate.pending(), false)
}

private func physicalPrefixFixture(kind: UInt32, ordinal: UInt32, count: UInt32,
    nonce!: UInt64 = 1u64, generation!: UInt64 = 7u64, node!: UInt64 = 4u64,
    sequence!: UInt64 = 0u64, terminal!: UInt32 = 45u32,
    memberKind!: UInt32 = 0u32): InternalRendererPumpResult {
    var p = InternalRendererActivationPrefix()
    p.sessionGeneration = generation
    p.nonce = nonce
    p.sceneVersion = 1u64
    p.nodeId = node
    p.resourceId = -1
    p.nodeKind = 4u32
    p.bindingEpoch = 1u64
    p.ordinal = ordinal
    p.secondKind = terminal
    p.memberCount = count
    p.memberKind = if (memberKind == 0u32) { kind } else { memberKind }
    return InternalRendererPumpResult(0, kind, 0u32, 0u32, 0u32, node, 1u64, -1, 4u32,
        0, 0, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0,
        0u64, sequence, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64, activationPrefix: p)
}

@Test
func activationPhysicalPrefixKeepsEachMemberAcrossNoneAndYield(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    let terminal = physicalPrefixFixture(45u32, 4u32, 4u32, node: 12u64, sequence: 2u64)
    for (event in [physicalPrefixFixture(44u32, 1u32, 4u32, node: 11u64),
        physicalPrefixFixture(43u32, 2u32, 4u32, node: 12u64),
        physicalPrefixFixture(31u32, 3u32, 4u32, node: 12u64)]) {
        @Assert(gate.admit(event, 1u64, true), 1)
        @Assert(gate.admit(prefixFixture(0u32, 0u32, nonce: 0u64), 1u64, false), 0)
        @Assert(gate.pending(), true)
    }
    @Assert(gate.admit(terminal, 1u64, true), 2)
    gate.settleTerminal(terminal.activationPrefix)
    @Assert(gate.pending(), false)
    @Assert(gate.admit(physicalPrefixFixture(44u32, 1u32, 4u32, node: 11u64), 1u64, true), -1)
}

@Test
func activationPhysicalSingleAndMaximumPrefixHaveRealTerminal(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    let one = physicalPrefixFixture(45u32, 1u32, 1u32, sequence: 1u64)
    @Assert(gate.admit(one, 1u64, true), 2)
    gate.settleTerminal(one.activationPrefix)
    @Assert(gate.pending(), false)
    var ordinal = 1u32
    while (ordinal < 64u32) {
        @Assert(gate.admit(physicalPrefixFixture(43u32, ordinal, 64u32, nonce: 2u64), 1u64, true), 1)
        ordinal += 1u32
    }
    let last = physicalPrefixFixture(45u32, 64u32, 64u32, nonce: 2u64, sequence: 2u64)
    @Assert(gate.admit(last, 1u64, true), 2)
    gate.settleTerminal(last.activationPrefix)
    @Assert(gate.pending(), false)
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 65u32, nonce: 3u64), 1u64, true), -1)
}

@Test
func activationPhysicalOldCancelOnlyPermitsOriginalSequenceCleanup(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(physicalPrefixFixture(47u32, 1u32, 2u32, node: 99u64), 1u64, false), -1)
    @Assert(gate.admit(physicalPrefixFixture(47u32, 1u32, 2u32, node: 99u64, sequence: 8u64), 1u64, false), 1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 2u32, 2u32, node: 12u64, sequence: 9u64), 1u64, false), -1)
    @Assert(gate.pending(), false)
}

@Test
func activationPhysicalWrongCountCannotReclaimCancelledPrefix(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 3u32), 1u64, true), 1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 2u32, 2u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 3u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 3u32, 3u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 3u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 1u32, 1u32, nonce: 2u64), 1u64, true), 2)
}

@Test
func activationPhysicalOutOfOrderReplayAndForeignEventCancel(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 3u32), 1u64, true), 1)
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 3u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 3u32, 3u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 3u32, nonce: 2u64), 1u64, true), 1)
    @Assert(gate.admit(prefixFixture(31u32, 0u32, nonce: 0u64), 1u64, true), 0)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 3u32, 3u32, nonce: 2u64), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 1u32, 1u32, nonce: 3u64), 1u64, true), 2)
}

@Test
func activationPhysicalMemberKindTerminalAndBindingMustRemainExact(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 3u32, memberKind: 44u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 3u32), 1u64, true), 1)
    @Assert(gate.admit(physicalPrefixFixture(31u32, 2u32, 3u32, terminal: 27u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 3u32, 3u32), 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 2u32, nonce: 2u64), 1u64, true), 1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 2u32, 2u32, nonce: 2u64), 2u64, true), -1)
    @Assert(gate.pending(), false)
}

@Test
func activationPhysicalLateOldTerminalCannotLowerGenerationWatermark(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 2u32), 1u64, true), 1)
    gate.cancel()
    let fresh = physicalPrefixFixture(45u32, 1u32, 1u32, generation: 8u64)
    @Assert(gate.admit(fresh, 1u64, true), 2)
    gate.settleTerminal(fresh.activationPrefix)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 2u32, 2u32), 1u64, true), -1)
    @Assert(gate.admit(fresh, 1u64, true), -1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 1u32, 1u32, nonce: 5u64), 1u64, true), -1)
}

@Test
func activationPhysicalClosedGenerationsDoNotExhaustNewSessionOrRevokeItsPrefix(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    var generation = 7u64
    while (generation < 107u64) {
        @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 2u32, generation: generation), 1u64, true), 1)
        gate.cancel()
        generation += 1u64
    }
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 2u32, generation: generation), 1u64, true), 1)
    @Assert(gate.admit(physicalPrefixFixture(45u32, 2u32, 2u32, generation: 7u64), 1u64, true), -1)
    @Assert(gate.pending(), true)
    let last = physicalPrefixFixture(45u32, 2u32, 2u32, generation: generation)
    @Assert(gate.admit(last, 1u64, true), 2)
    gate.settleTerminal(last.activationPrefix)
    @Assert(gate.pending(), false)
}

@Test
func activationCommandOriginRequiresThisAdmittedActualAXTerminal(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    let focus = prefixFixture(31u32, 1u32)
    let terminal = prefixFixture(27u32, 2u32)
    @Assert(gate.commandActionSequence(terminal, 2, 1u64), 0u64)
    @Assert(gate.admit(focus, 1u64, true), 1)
    @Assert(gate.commandActionSequence(focus, 1, 1u64), 0u64)
    @Assert(gate.admit(terminal, 1u64, true), 2)
    @Assert(gate.commandActionSequence(terminal, 0, 1u64), 0u64)
    @Assert(gate.commandActionSequence(terminal, 1, 1u64), 0u64)
    @Assert(gate.commandActionSequence(terminal, 2, 2u64), 0u64)
    @Assert(gate.commandActionSequence(terminal, 2, 1u64), 1u64)
    gate.settleTerminal(terminal.activationPrefix)
    @Assert(gate.commandActionSequence(terminal, 2, 1u64), 0u64)
    @Assert(gate.admit(terminal, 1u64, true), -1)
    @Assert(gate.commandActionSequence(terminal, 2, 1u64), 0u64)
}

@Test
func activationCommandOriginRejectsShapeOnlyWrongOrderOldGenerationAndBinding(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    let terminal = prefixFixture(27u32, 2u32)
    @Assert(gate.admit(terminal, 1u64, true), -1)
    @Assert(gate.commandActionSequence(terminal, 2, 1u64), 0u64)
    @Assert(gate.admit(prefixFixture(31u32, 1u32), 1u64, true), 1)
    @Assert(gate.admit(prefixFixture(27u32, 2u32, resource: 103), 1u64, true), -1)
    @Assert(gate.commandActionSequence(terminal, 2, 1u64), 0u64)
    @Assert(gate.admit(prefixFixture(31u32, 1u32, nonce: 2u64, generation: 8u64), 1u64, true), 1)
    @Assert(gate.admit(terminal, 1u64, true), -1)
    @Assert(gate.commandActionSequence(terminal, 2, 1u64), 0u64)
    let fresh = prefixFixture(27u32, 2u32, nonce: 2u64, generation: 8u64)
    @Assert(gate.admit(fresh, 1u64, true), 2)
    @Assert(gate.commandActionSequence(terminal, 2, 1u64), 0u64)
    @Assert(gate.commandActionSequence(fresh, 2, 1u64), 2u64)
}

@Test
func activationCommandOriginNeverBorrowsSameNumericPhysicalSequence(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(prefixFixture(31u32, 1u32, eventBinding: 1u64), 1u64, true), 1)
    let disguised = prefixFixture(27u32, 2u32, eventBinding: 1u64)
    @Assert(gate.admit(disguised, 1u64, true), 2)
    @Assert(gate.commandActionSequence(disguised, 2, 1u64), 0u64)
    gate.settleTerminal(disguised.activationPrefix)
    let physical = physicalPrefixFixture(45u32, 2u32, 2u32, nonce: 2u64, sequence: 2u64)
    @Assert(gate.admit(physicalPrefixFixture(43u32, 1u32, 2u32, nonce: 2u64), 1u64, true), 1)
    @Assert(gate.admit(physical, 1u64, true), 2)
    @Assert(gate.commandActionSequence(physical, 2, 1u64), 0u64)
}

@Test
func activationCommandOriginRequiresNonzeroOwnerBindingAndRejectsCancelledPair(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    @Assert(gate.admit(prefixFixture(31u32, 1u32, binding: 0u64), 1u64, true), 1)
    let unbound = prefixFixture(27u32, 2u32, binding: 0u64)
    @Assert(gate.admit(unbound, 1u64, true), 2)
    @Assert(gate.commandActionSequence(unbound, 2, 1u64), 0u64)
    gate.settleTerminal(unbound.activationPrefix)
    @Assert(gate.admit(prefixFixture(31u32, 1u32, nonce: 2u64), 1u64, true), 1)
    gate.cancel()
    let cancelled = prefixFixture(27u32, 2u32, nonce: 2u64)
    @Assert(gate.admit(cancelled, 1u64, true), -1)
    @Assert(gate.commandActionSequence(cancelled, 2, 1u64), 0u64)
}

private class PumpedPrefixFixtureController <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(400, "prefix-root", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

@Test
func queuedActivationRetainsExactTerminalUntilCleanupWithoutWindow(): Unit {
    let gate = CjguiMacActivationPrefixGate()
    let lifetime = CjguiWindowNativeLifetime()
    let binding = CjguiWindowTextBinding()
    binding.advanceNativeEpoch()
    let scenes = CjguiWindowScenePublication()
    let box = CjguiComposableUiRect(0, 0, 50, 50)
    let button = cjguiComposableButton(4, "prefix-button", "Button", "activate", 102, CjguiComposableUiStyle())
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    nodes.add(CjguiComposableUiLayoutNode(button, box, box))
    scenes.acceptInput(CjguiComposableUiScene(1, box, nodes))
    let basis = CjguiWindowCandidateBasis(PumpedPrefixFixtureController(), 1, lifetime, scenes, binding,
        CjguiWindowRefreshState(), CjguiWindowFocusState(), CjguiWindowViewState(1), CjguiComposableUiAnimationDriver(1),
        CjguiWindowInteractionPaint(), CjguiWindowScrollState())
    let turns = CjguiWindowOwnerTurns(lifetime, CjguiWindowLayoutSliceTrace(false), CjguiWindowLayoutPreparation(),
        basis, CjguiWindowPreparationCorrelation(enabled: false, endSemantic: "", selection: false))
    let first = prefixFixture(31u32, 1u32)
    let terminal = prefixFixture(27u32, 2u32)
    let (focusTarget, focusMember) = gate.admitPumpedInput(first, scenes, binding, turns)
    @Assert(focusTarget.nodeId, 4)
    @Assert(focusMember, 1)
    gate.notePumpBoundary(turns)
    @Assert(gate.pending(), true)
    let (activationTarget, terminalMember) = gate.admitPumpedInput(terminal, scenes, binding, turns)
    @Assert(activationTarget.nodeId, 4)
    @Assert(terminalMember, 2)
    @Assert(gate.commandActionSequence(terminal, terminalMember, binding.nativeEpoch), 1u64)
    gate.finishPumpMember(terminal.activationPrefix, turns)
    @Assert(gate.pending(), false)
    @Assert(gate.commandActionSequence(terminal, terminalMember, binding.nativeEpoch), 0u64)
    @Assert(gate.admitPumpedInput(terminal, scenes, binding, turns)[1], -1)

    let secondFocus = prefixFixture(31u32, 1u32, nonce: 2u64)
    @Assert(gate.admitPumpedInput(secondFocus, scenes, binding, turns)[1], 1)
    binding.advanceNativeEpoch()
    let oldTerminal = prefixFixture(27u32, 2u32, nonce: 2u64)
    let (stillAccepted, refusedMember) = gate.admitPumpedInput(oldTerminal, scenes, binding, turns)
    @Assert(stillAccepted.nodeId, 4)
    @Assert(refusedMember, -1)
    @Assert(gate.pending(), false)
    scenes.acceptInput(CjguiComposableUiScene(2, box, nodes))
    let staleFocus = prefixFixture(31u32, 1u32, nonce: 3u64, binding: 2u64)
    let (staleTarget, staleMember) = gate.admitPumpedInput(staleFocus, scenes, binding, turns)
    @Assert(staleTarget.nodeId, -1)
    @Assert(staleMember, -1)
    @Assert(lifetime.sessionToken, CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

private func legacyRangeFixture(epoch: UInt64, owned!: Bool = false, node!: UInt64 = 410u64,
    resource!: Int64 = 102, kind!: UInt32 = 5u32): InternalRendererPumpResult {
    return InternalRendererPumpResult(0, 51u32, 0u32, 0u32, 0u32, node, 1u64, resource, kind,
        0, 0, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0,
        0u64, epoch, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64, installedRangeOwned: owned)
}

@Test
func capturedLegacyRangeRejectsOldBindingButKeepsInstalledReceiptWithoutWindow(): Unit {
    let binding = CjguiWindowTextBinding()
    let source = makeSession(FakeTextOwner("range"), nodeId: 410)
    binding.publishSource(source, 410, 102, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    binding.advanceNativeEpoch()
    @Assert(binding.rejectCapturedLegacyRange(legacyRangeFixture(1u64)), false)
    @Assert(binding.rejectCapturedLegacyRange(legacyRangeFixture(1u64, node: 411u64)), true)
    @Assert(binding.rejectCapturedLegacyRange(legacyRangeFixture(1u64, resource: 103)), true)
    @Assert(binding.rejectCapturedLegacyRange(legacyRangeFixture(1u64, kind: 10u32)), true)
    binding.advanceNativeEpoch()
    @Assert(binding.rejectCapturedLegacyRange(legacyRangeFixture(1u64)), true)
    @Assert(binding.rejectCapturedLegacyRange(legacyRangeFixture(1u64, owned: true, node: 411u64)), false)
    @Assert(binding.rejectCapturedLegacyRange(legacyRangeFixture(0u64)), false)
    binding.retireSession()
    @Assert(binding.rejectCapturedLegacyRange(legacyRangeFixture(2u64)), true)
}

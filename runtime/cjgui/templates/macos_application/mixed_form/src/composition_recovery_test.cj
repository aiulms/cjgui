package cjgui_mixed_form_starter

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func printPresetCompositionRecoveryDiscoveryUsesTheSharedContext(): Unit {
    let domain = PrintPresetDomain()
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>([
        CjguiSharedOperationExternalActionScope("GET_CONTEXT", ArrayList<Int64>(), true),
        CjguiSharedOperationExternalActionScope("RETRIEVE_COMPOSITION_DRAFT", ArrayList<Int64>([6301]), false),
        CjguiSharedOperationExternalActionScope("DISCARD_COMPOSITION_DRAFT", ArrayList<Int64>([6301]), false)
    ])
    let connection = CjguiSharedOperationExternalConnection(domain,
        CjguiSharedOperationExternalAuthorization("recovery-test", "recovery-test-capability", scopes))
    @Assert(connection.enableTargetedContextReads(domain), true)
    let header = "PROTOCOL CJGUI_SHARED_OPERATION/2\nAUTH recovery-test-capability\n"
    let reply = connection.dispatchPayload(header + "GET_CONTEXT 0")
    @Assert(reply.contains("\nACTION RETRIEVE_COMPOSITION_DRAFT "), true)
    @Assert(reply.contains("\nACTION DISCARD_COMPOSITION_DRAFT "), true)
    @Assert(reply.contains("\nFIELD 6291 pendingCount INTEGER 0\n"), true)
    @Assert(connection.dispatchPayload(header + "GET_CONTEXT 1\nID 6291").contains(
        "\nFIELD 6291 pendingCount INTEGER 0\n"), true)
    let restricted = CjguiSharedOperationExternalConnection(domain,
        CjguiSharedOperationExternalAuthorization("recovery-read-scope", "recovery-read-capability",
            ArrayList<CjguiSharedOperationExternalActionScope>([
                CjguiSharedOperationExternalActionScope("GET_CONTEXT",
                    ArrayList<Int64>([PrintPresetDomain.ownerId]), false)
            ])))
    @Assert(restricted.enableTargetedContextReads(domain), true)
    @Assert(restricted.dispatchPayload("PROTOCOL CJGUI_SHARED_OPERATION/2\nAUTH recovery-read-capability\n" +
        "GET_CONTEXT 1\nID 6291").contains("\nERROR unauthorized_resource\n"), true)
}

@Test
func printPresetCompositionRecoveryMissingIdentityRefusesWithoutAWrite(): Unit {
    let domain = PrintPresetDomain()
    let card = domain.cards.card("cardA").getOrThrow()
    let initial = domain.contextSnapshot().version
    let invoke = CjguiSharedOperationActionInvocation("RETRIEVE_COMPOSITION_DRAFT", initial,
        ArrayList<Int64>([card.ownerId]), ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("fieldId", CjguiSharedOperationValue.string("jobName")),
            CjguiSharedOperationActionArgument("recoveryKey", CjguiSharedOperationValue.string("missing")),
            CjguiSharedOperationActionArgument("expectedDraftVersion", CjguiSharedOperationValue.integer(0))
        ]))
    let refusal = domain.executeFromExternal(invoke)
    @Assert(refusal.applied, false)
    @Assert(refusal.reason, "recovery_draft_not_found")
    @Assert(domain.contextSnapshot().version, initial)
    @Assert(card.draftVersionValue(), 0)
}

private func cardRecoverySession(domain: PrintPresetDomain, windowId: Int64): CjguiTextSession {
    let card = domain.cards.card("cardA").getOrThrow()
    let form = CjguiGeneratedUiFormBinding(domain, PrintPresetDomain.ownerId)
    let provider = MixedPresetProvider(form, domain.cards, domain).withCards()
    let field = CjguiGeneratedFieldRangeSession(provider, "jobName", instanceKey: "cardA", ownerTarget: card.ownerId)
    let session = CjguiTextSession(CjguiRangeTextWindow(910, "job", field, field),
        compositionRecoveryReceiver: domain.compositionRecoveryReceiver(windowId, card.ownerId, "jobName"))
    session.bind()
    return session
}

private func prepareCardRecovery(domain: PrintPresetDomain, windowId: Int64, text: String): PresetCompositionRecoveryDraft {
    let card = domain.cards.card("cardA").getOrThrow()
    @Assert(card.setText("jobName", "旧🙂稿"), true)
    let session = cardRecoverySession(domain, windowId)
    @Assert(session.updateComposition(text, 4, 0, 4, 3, 3, compositionId: 1).accepted, true)
    @Assert(card.setText("jobName", "公A新"), true)
    let _ = session.disruptComposition(1, "composition_reanchor_unavailable", "native_context_lost")
    @Assert(session.recoveryDraftValue().isNone(), true)
    let pending = domain.compositionRecovery.forWindow(windowId)
    let adopted = pending[pending.size - 1]
    @Assert(adopted.source.sourceStartByte, 10)
    @Assert(adopted.source.content, text)
    return adopted
}

private func presetRecoveryCall(action: String, domain: PrintPresetDomain, draft: PresetCompositionRecoveryDraft,
    target: Int64, expectedDraft: Int64): CjguiSharedOperationActionInvocation {
    let args = ArrayList<CjguiSharedOperationActionArgument>([
        CjguiSharedOperationActionArgument("fieldId", CjguiSharedOperationValue.string(draft.field.fieldId)),
        CjguiSharedOperationActionArgument("recoveryKey", CjguiSharedOperationValue.string(draft.key))
    ])
    if (action == PresetCompositionRecovery.retrieve) {
        args.add(CjguiSharedOperationActionArgument("expectedDraftVersion",
            CjguiSharedOperationValue.integer(expectedDraft)))
    }
    return CjguiSharedOperationActionInvocation(action, domain.contextSnapshot().version,
        ArrayList<Int64>([target]), args)
}

@Test
func printPresetCompositionRecoveryRejectsStaleWrongOwnerAndLockThenWritesOnce(): Unit {
    let domain = PrintPresetDomain()
    let windowId = domain.compositionRecovery.newWindow()
    let pending = prepareCardRecovery(domain, windowId, "hao")
    let a = domain.cards.card("cardA").getOrThrow()
    let b = domain.cards.card("cardB").getOrThrow()
    let bBefore = b.snapshot(0).fieldForResourceId(6201).draftText
    let current = a.draftVersionValue()
    let take = PresetCompositionRecovery.retrieve

    @Assert(domain.executeFromExternal(presetRecoveryCall(take, domain, pending, a.ownerId, current - 1)).reason,
        "stale_draft")
    @Assert(domain.executeFromExternal(presetRecoveryCall(take, domain, pending, b.ownerId, current)).reason,
        "recovery_identity_mismatch")
    a.setLocked(true)
    @Assert(domain.executeFromExternal(presetRecoveryCall(take, domain, pending, a.ownerId, current)).applied, false)
    @Assert(domain.compositionRecovery.forWindow(windowId).size, 1)
    @Assert(a.draftVersionValue(), current)
    a.setLocked(false)
    @Assert(domain.executeFromHuman(presetRecoveryCall(take, domain, pending, a.ownerId, current)).applied, true)
    let field = a.snapshot(0).fieldForResourceId(6201)
    @Assert(field.draftText, "公A新hao")
    @Assert(field.appliedValue.displayText(), "资料 A")
    @Assert(a.draftVersionValue(), current + 1)
    @Assert(b.snapshot(0).fieldForResourceId(6201).draftText, bBefore)
    @Assert(domain.executeFromExternal(presetRecoveryCall(take, domain, pending, a.ownerId, current + 1)).reason,
        "recovery_draft_not_found")
    @Assert(a.draftVersionValue(), current + 1)
}

@Test
func printPresetCompositionRecoveryDoesNotTargetAReusedOwnerId(): Unit {
    let domain = PrintPresetDomain()
    let windowId = domain.compositionRecovery.newWindow()
    let pending = prepareCardRecovery(domain, windowId, "hao")
    let original = pending.ownerId
    let defaults = ArrayList<CjguiSharedOperationValue>([
        CjguiSharedOperationValue.string("新对象"),
        CjguiSharedOperationValue.integer(3),
        CjguiSharedOperationValue.boolean(false)
    ])
    @Assert(domain.cards.rebind("cardA", 6501, "中间对象", defaults), true)
    @Assert(domain.cards.rebind("cardA", original, "另一个对象", defaults), true)
    let replacement = domain.cards.card("cardA").getOrThrow()
    @Assert(domain.executeFromExternal(presetRecoveryCall(PresetCompositionRecovery.retrieve,
        domain, pending, original, replacement.draftVersionValue())).reason, "recovery_owner_unavailable")
    @Assert(domain.compositionRecovery.forWindow(windowId).size, 1)
    @Assert(replacement.snapshot(0).fieldForResourceId(6201).draftText, "新对象")
    @Assert(domain.executeFromExternal(presetRecoveryCall(PresetCompositionRecovery.discard,
        domain, pending, original, replacement.draftVersionValue())).applied, true)
    @Assert(domain.compositionRecovery.forWindow(windowId).size, 0)
}

@Test
func printPresetCompositionRecoveryKeepsTwoSessionsWithTheSameLocalDraftIdDistinct(): Unit {
    let domain = PrintPresetDomain()
    let windowId = domain.compositionRecovery.newWindow()
    let first = prepareCardRecovery(domain, windowId, "hao")
    let second = prepareCardRecovery(domain, windowId, "yue")
    @Assert(first.source.content, "hao")
    @Assert(second.source.content, "yue")
    @Assert(first.source.bindingIdentity, second.source.bindingIdentity)
    @Assert(first.source.draftId, second.source.draftId)
    @Assert(first.key != second.key, true)
    @Assert(domain.executeFromExternal(presetRecoveryCall(PresetCompositionRecovery.discard,
        domain, second, second.ownerId, 0)).applied, true)
    let remaining = domain.compositionRecovery.forWindow(windowId)
    @Assert(remaining.size, 1)
    @Assert(remaining[0].source.content, "hao")
}

@Test
func printPresetCompositionRecoveryAdoptionAdvancesPublicContextAndLeavesTheOwnerDraftVersion(): Unit {
    let domain = PrintPresetDomain()
    let before = domain.contextSnapshot().version
    let windowId = domain.compositionRecovery.newWindow()
    let draft = prepareCardRecovery(domain, windowId, "hao")
    @Assert(domain.contextSnapshot().version, before + 3)
    @Assert(draft.card.getOrThrow().draftVersionValue(), 2)
}

@Test
func printPresetCompositionRecoverySharedPoolReleasesAndConvertsOneSlot(): Unit {
    let domain = PrintPresetDomain()
    let pool = domain.compositionRecovery
    let windowId = pool.newWindow()
    let old = prepareCardRecovery(domain, windowId, "hao")
    let a = cardRecoverySession(domain, windowId)
    let b = cardRecoverySession(domain, windowId)
    @Assert(a.updateComposition("ma", 0, 0, 0, 2, 2, compositionId: 2).accepted, true)
    @Assert(pool.reservedCount(windowId), 1)
    @Assert(b.updateComposition("ni", 0, 0, 0, 2, 2, compositionId: 3).reason, "recovery_draft_capacity")
    @Assert(pool.forWindow(windowId)[0].key, old.key)
    a.cancelComposition(compositionId: 2)
    a.cancelComposition(compositionId: 2)
    @Assert(pool.reservedCount(windowId), 0)
    @Assert(b.updateComposition("ni", 0, 0, 0, 2, 2, compositionId: 4).accepted, true)
    let interrupted = b.disruptComposition(4, "composition_reanchor_unavailable", "native_context_lost")
    b.cancelComposition(compositionId: 4)
    @Assert(!interrupted.accepted)
    @Assert(pool.reservedCount(windowId), 0)
    let recovered = pool.forWindow(windowId)
    @Assert(recovered.size, 2)
    @Assert(recovered[0].key, old.key)
    @Assert(recovered[1].source.content, "ni")
    @Assert(domain.executeFromExternal(presetRecoveryCall(PresetCompositionRecovery.discard,
        domain, old, old.ownerId, 0)).applied, true)
    @Assert(a.updateComposition("ma", 0, 0, 0, 2, 2, compositionId: 5).accepted, true)
    a.cancelComposition(compositionId: 5)
    @Assert(pool.reservedCount(windowId), 0)
}

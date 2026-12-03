package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func projectionRevisionsDistinguishRefusedAttemptFromAcceptedBasis(): Unit {
    let revisions = CjguiWindowProjectionRevisions()
    let accepted = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 500u32, 300u32, 4u64, 7u64)
    let attempted = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 500u32, 300u32, 5u64, 9u64)
    revisions.recordAcceptedOwner(21, 12)
    revisions.recordAcceptedViewport(accepted.resizeVersion, accepted.resourceCompletionVersion)
    revisions.recordAttempt(22, attempted)

    @Assert(revisions.matchesAccepted(21, accepted), true)
    @Assert(revisions.acceptedOwnerRevision, 12)
    @Assert(revisions.matchesAccepted(22, attempted), false)
    @Assert(revisions.matchesAttempt(22, attempted), true)
    @Assert(revisions.matchesAttempt(21, attempted), false)
    @Assert(revisions.matchesAttempt(22,
        InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 500u32, 300u32, 4u64, 9u64)), false)
    @Assert(revisions.matchesAttempt(22,
        InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 500u32, 300u32, 5u64, 7u64)), false)

    revisions.recordAcceptedOwner(22, 13)
    @Assert(revisions.matchesAccepted(22, accepted), true)
    @Assert(revisions.acceptedOwnerRevision, 13)
    revisions.recordAcceptedViewport(attempted.resizeVersion, attempted.resourceCompletionVersion)
    @Assert(revisions.matchesAccepted(22, attempted), true)
    @Assert(revisions.matchesAccepted(22, accepted), false)
}

@Test
func projectionRevisionsResetNativeBasisAndKeepIssuedSequence(): Unit {
    let revisions = CjguiWindowProjectionRevisions()
    let actual = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 500u32, 300u32, 5u64, 9u64)
    let unobserved = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 500u32, 300u32, 0u64, 0u64)
    @Assert(revisions.candidateVersion(), 1)
    @Assert(revisions.candidateVersion(), 1)
    revisions.recordIssuedVersion(14)
    revisions.recordAttempt(22, actual)
    revisions.recordAcceptedOwner(22, 13)
    revisions.recordAcceptedViewport(actual.resizeVersion, actual.resourceCompletionVersion)
    revisions.resetForOpen()
    @Assert(revisions.matchesAccepted(-1, unobserved), true)
    @Assert(revisions.matchesAttempt(-1, unobserved), true)
    @Assert(revisions.acceptedOwnerRevision, -1)
    @Assert(revisions.matchesAttempt(22, actual), false)
    @Assert(revisions.candidateVersion(), 15)
}

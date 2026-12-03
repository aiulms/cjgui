package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func selectionPaintStateRetainsClearDebtAndMonotonicBasis(): Unit {
    let state = CjguiWindowSelectionPaintState()
    let native = CjguiSelectionPaintNativeRestore([1u64, 2u64, 3u64, 4u64, 5u64, 6u64, 7u64,
        UInt64(CJGUI_COMPOSABLE_UI_TEXT), 1u64, 2u64])
    let selected = CjguiSourceSelectionSnapshot(8, 9, 1, 2,
        documentId: "paint-owner", sessionEpoch: 10, viewGeneration: 11)
    let first = state.reserveRestoreBasis(12u64, 13u64, native, 4u64, "text", selected)
    @Assert(first.publicationId > 0u64, true)
    state.retainRestore(first, CJGUI_INTERNAL_RENDERER_OK)
    let firstPending = match (state.current()) {
        case Some(CjguiPreviewSelectionPaintPublication.Restore(basis, pending)) =>
            @Assert(basis.publicationId, first.publicationId)
            pending
        case _ => true
    }
    @Assert(firstPending, false)
    state.retire()
    @Assert(state.current().isNone(), true)
    let second = state.reserveRestoreBasis(12u64, 13u64, native, 4u64, "text", selected)
    @Assert(second.publicationId > first.publicationId, true)
    state.retainRestore(second, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
    let pending = match (state.current()) {
        case Some(CjguiPreviewSelectionPaintPublication.Restore(basis, clearPending)) =>
            @Assert(basis.publicationId, second.publicationId)
            clearPending
        case _ => false
    }
    @Assert(pending, true)
    state.finishInvalidation(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
    let clearPending = match (state.current()) {
        case Some(CjguiPreviewSelectionPaintPublication.Clear) => true
        case _ => false
    }
    @Assert(clearPending, true)
    state.finishInvalidation(CJGUI_INTERNAL_RENDERER_OK)
    @Assert(state.current().isNone(), true)
}

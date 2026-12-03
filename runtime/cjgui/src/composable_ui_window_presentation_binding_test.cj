package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private func presentationBindingTestSession(): CjguiTextSession {
    let owner = FakeTextOwner("source")
    let session = CjguiTextSession(CjguiRangeTextWindow(9701, "source", owner, owner))
    session.bind()
    return session
}

@Test
func presentationBindingStagesTargetAndPreservesSceneUntilNativeResult(): Unit {
    let binding = CjguiWindowTextBinding()
    binding.publishSource(presentationBindingTestSession(), 9701, 9801, CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
    let sourceEpoch = binding.sourceEpoch
    @Assert(binding.stagePresentationTarget(9704, 9804), true)
    binding.recordPresentationScene(12)
    let initialNativeEpoch = binding.nativeEpoch
    @Assert(binding.stagePresentationTarget(9702, 9802), true)
    @Assert(binding.nativeEpoch, initialNativeEpoch + 1u64)
    @Assert(binding.presentation.nodeId, 9702)
    @Assert(binding.presentation.resourceId, 9802)
    @Assert(binding.presentation.sceneVersion, 12)
    @Assert(binding.sourceEpoch, sourceEpoch)
    let declaration = binding.nativeDeclaration()
    @Assert(declaration[0], true)
    @Assert(declaration[1], 9702u64)
    @Assert(declaration[2], 9802)
    @Assert(declaration[3], UInt32(CJGUI_COMPOSABLE_UI_TEXT))
    @Assert(binding.stagePresentationTarget(9702, 9802), false)
    @Assert(binding.nativeEpoch, initialNativeEpoch + 1u64)
    binding.recordPresentationScene(13)
    @Assert(binding.presentation.sceneVersion, 13)
    @Assert(binding.sourceEpoch, sourceEpoch)
    binding.refusePresentationTarget()
    @Assert(binding.presentation.nodeId, -1)
    @Assert(binding.presentation.resourceId, -1)
    @Assert(binding.presentation.sceneVersion, 13)
    @Assert(binding.nativeEpoch, initialNativeEpoch + 2u64)
    @Assert(binding.sourceEpoch, sourceEpoch)
    let restoredSource = binding.nativeDeclaration()
    @Assert(restoredSource[0], true)
    @Assert(restoredSource[1], 9701u64)
    @Assert(restoredSource[2], 9801)
    @Assert(restoredSource[3], UInt32(CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT))
}

@Test
func presentationBindingHandoffRestoresPriorEpochAndSurface(): Unit {
    let binding = CjguiWindowTextBinding()
    binding.publishSource(presentationBindingTestSession(), 9701, 9801, CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
    let sourceEpoch = binding.sourceEpoch
    @Assert(binding.stagePresentationTarget(9702, 9802), true)
    binding.recordPresentationScene(21)
    let priorEpoch = binding.nativeEpoch
    let saved = binding.beginSourceHandoff(77u64)
    @Assert(binding.nativeEpoch, 77u64)
    @Assert(binding.presentation.nodeId, -1)
    @Assert(binding.presentation.resourceId, -1)
    @Assert(binding.presentation.sceneVersion, -1)
    @Assert(binding.sourceEpoch, sourceEpoch)
    binding.restoreSourceHandoff(saved)
    @Assert(binding.nativeEpoch, priorEpoch)
    @Assert(binding.presentation.nodeId, 9702)
    @Assert(binding.presentation.resourceId, 9802)
    @Assert(binding.presentation.sceneVersion, 21)
    @Assert(binding.sourceEpoch, sourceEpoch)
    binding.adoptSelectionReceipt(88u64, CjguiPresentationTextSurface(9703, 9803, 22))
    @Assert(binding.nativeEpoch, 88u64)
    @Assert(binding.presentation.nodeId, 9703)
    @Assert(binding.presentation.resourceId, 9803)
    @Assert(binding.presentation.sceneVersion, 22)
    @Assert(binding.sourceEpoch, sourceEpoch)
    let declaration = binding.nativeDeclaration()
    @Assert(declaration[1], 9703u64)
    @Assert(declaration[2], 9803)
    @Assert(declaration[3], UInt32(CJGUI_COMPOSABLE_UI_TEXT))
    binding.retireSession()
    let disabled = binding.nativeDeclaration()
    @Assert(disabled[0], false)
    @Assert(disabled[1], 0u64)
    @Assert(disabled[2], -1)
    @Assert(disabled[3], 0u32)
}

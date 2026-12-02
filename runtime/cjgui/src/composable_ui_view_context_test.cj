// Per-view binding generation: the registry is the single allocator, and a
// retired binding must not block the next allocation. A window reopened in the
// same process asks for the next generation right after its previous binding
// was retired, so "allocate -> bind -> retire -> allocate -> bind" has to
// succeed while an old generation stays rejected.
package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func reopenFirstBindAfterRetireUsesNextAllocation(): Unit {
    let registry = CjguiComposableUiViewRegistry()
    @Assert(registry.register("second", "editor"), true)
    let view = match (registry.view("second", "editor")) {
        case Some(value) => value
        case None =>
            @Assert(false, true)
            return
    }
    let first = registry.allocateBindingGeneration()
    @Assert(first, 1)
    @Assert(view.bind(100, first), true)
    @Assert(view.documentId(), 100)
    @Assert(view.bindingGeneration(), first)
    // Window closes: every view of the window is retired without an allocator
    // call in between.
    registry.retireWindow("second")
    @Assert(view.documentId(), -1)
    @Assert(view.bindingGeneration(), first)
    // Reopen: the application asks the same allocator for the next value and
    // binds immediately. This is the real reopen order and must succeed.
    let second = registry.allocateBindingGeneration()
    @Assert(second > first, true)
    @Assert(view.bind(200, second), true)
    @Assert(view.documentId(), 200)
    @Assert(view.bindingGeneration(), second)
}

@Test
func retiredGenerationStaysRejectedAfterUnbind(): Unit {
    let registry = CjguiComposableUiViewRegistry()
    let _ = registry.register("main", "editor")
    let view = match (registry.view("main", "editor")) {
        case Some(value) => value
        case None =>
            @Assert(false, true)
            return
    }
    let generation = registry.allocateBindingGeneration()
    @Assert(view.bind(10, generation), true)
    registry.retireView("main", "editor")
    // The exact retired generation cannot be replayed, and neither can an older
    // one: the protection against a stale controller writing through its old
    // binding stays in place.
    @Assert(view.bind(10, generation), false)
    @Assert(view.bind(11, generation), false)
    if (generation > 1) {
        @Assert(view.bind(11, generation - 1), false)
    }
    let fresh = registry.allocateBindingGeneration()
    @Assert(fresh > generation, true)
    @Assert(view.bind(11, fresh), true)
}

@Test
func sameDocumentGenerationRebindIsIdempotent(): Unit {
    let registry = CjguiComposableUiViewRegistry()
    let _ = registry.register("main", "editor")
    let view = match (registry.view("main", "editor")) {
        case Some(value) => value
        case None =>
            @Assert(false, true)
            return
    }
    let generation = registry.allocateBindingGeneration()
    @Assert(view.bind(7, generation), true)
    @Assert(view.bind(7, generation), true)
    // Same generation with another document would relabel a live binding.
    @Assert(view.bind(8, generation), false)
    @Assert(view.documentId(), 7)
    @Assert(view.bindingGeneration(), generation)
}

@Test
func documentRetireAdvancesTheSingleAllocator(): Unit {
    let registry = CjguiComposableUiViewRegistry()
    let _ = registry.register("main", "editor")
    let _ = registry.register("second", "editor")
    let mainView = match (registry.view("main", "editor")) {
        case Some(value) => value
        case None =>
            @Assert(false, true)
            return
    }
    let second = match (registry.view("second", "editor")) {
        case Some(value) => value
        case None =>
            @Assert(false, true)
            return
    }
    let mainGeneration = registry.allocateBindingGeneration()
    let secondGeneration = registry.allocateBindingGeneration()
    @Assert(mainView.bind(5, mainGeneration), true)
    @Assert(second.bind(5, secondGeneration), true)
    // Closing the document retires both views.
    registry.retireDocument(5)
    @Assert(mainView.documentId(), -1)
    @Assert(second.documentId(), -1)
    let reopened = registry.allocateBindingGeneration()
    @Assert(reopened > secondGeneration, true)
    @Assert(mainView.bind(5, reopened), true)
    let secondReopened = registry.allocateBindingGeneration()
    @Assert(secondReopened > reopened, true)
    @Assert(second.bind(5, secondReopened), true)
}

@Test
func unboundViewNeverBoundKeepsZeroGeneration(): Unit {
    let registry = CjguiComposableUiViewRegistry()
    let _ = registry.register("main", "editor")
    let view = match (registry.view("main", "editor")) {
        case Some(value) => value
        case None =>
            @Assert(false, true)
            return
    }
    // A view that never bound has no generation to retire; retiring it must not
    // consume or fabricate an allocation.
    registry.retireWindow("main")
    @Assert(view.bindingGeneration(), 0)
    @Assert(view.documentId(), -1)
    let first = registry.allocateBindingGeneration()
    @Assert(first, 1)
    @Assert(view.bind(1, first), true)
}
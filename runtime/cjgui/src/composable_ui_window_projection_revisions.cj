package cjgui

/// Revision history for projection admission. A refused attempt cannot change
/// the accepted basis used by geometry, text and interaction-only paint.
class CjguiWindowProjectionRevisions {
    private var lastIssuedVersion: Int64 = 0
    private var acceptedUi: Int64 = -1
    private var acceptedOwner: Int64 = -1
    private var acceptedResize: UInt64 = 0u64
    private var acceptedResources: UInt64 = 0u64
    private var attemptedUi: Int64 = -1
    private var attemptedResize: UInt64 = 0u64
    private var attemptedResources: UInt64 = 0u64

    prop acceptedUiVersion: Int64 { get() { return acceptedUi } }
    prop acceptedOwnerRevision: Int64 { get() { return acceptedOwner } }
    prop acceptedResizeVersion: UInt64 { get() { return acceptedResize } }
    prop acceptedResourceCompletion: UInt64 { get() { return acceptedResources } }
    prop attemptedUiVersion: Int64 { get() { return attemptedUi } }

    // The native session resets its basis. The window's projection sequence survives.
    func resetForOpen(): Unit {
        acceptedUi = -1
        acceptedOwner = -1
        acceptedResize = 0u64
        acceptedResources = 0u64
        attemptedUi = -1
        attemptedResize = 0u64
        attemptedResources = 0u64
    }

    func candidateVersion(): Int64 {
        return if (lastIssuedVersion <= 0) { 1 } else { lastIssuedVersion + 1 }
    }

    func recordIssuedVersion(version: Int64): Unit { lastIssuedVersion = version }

    func matchesAttempt(declared: Int64, viewport: InternalRendererViewportResult): Bool {
        return declared == attemptedUi && viewport.resizeVersion == attemptedResize &&
            viewport.resourceCompletionVersion == attemptedResources
    }

    func matchesAccepted(declared: Int64, viewport: InternalRendererViewportResult): Bool {
        return declared == acceptedUi && viewport.resizeVersion == acceptedResize &&
            viewport.resourceCompletionVersion == acceptedResources
    }

    func recordAttempt(declared: Int64, viewport: InternalRendererViewportResult): Unit {
        attemptedUi = declared
        attemptedResize = viewport.resizeVersion
        attemptedResources = viewport.resourceCompletionVersion
    }

    func recordAcceptedOwner(declared: Int64, ownerRevision: Int64): Unit {
        acceptedUi = declared
        acceptedOwner = ownerRevision
    }

    func recordAcceptedViewport(resize: UInt64, resources: UInt64): Unit {
        acceptedResize = resize
        acceptedResources = resources
    }
}

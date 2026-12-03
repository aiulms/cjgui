package cjgui

/// Result of one value-only platform color-scheme delivery. `needsRefresh`
/// carries the window's own repaint request back to its caller, so this owner
/// never reaches into refresh state. A plain value keeps the hot path free of
/// closures and heap allocation.
struct CjguiPlatformColorSchemeDelivery {
    let delivered: Bool
    let needsRefresh: Bool

    init(delivered: Bool, needsRefresh: Bool) {
        this.delivered = delivered
        this.needsRefresh = needsRefresh
    }
}

/// Result of one accent observation/selection step. `changed` is the value the
/// public window methods report; `needsRefresh` is the refresh the window must
/// request itself, because only the window owns repaint state.
struct CjguiPlatformAccentActionResult {
    let changed: Bool
    let needsRefresh: Bool

    init(changed: Bool, needsRefresh: Bool) {
        this.changed = changed
        this.needsRefresh = needsRefresh
    }
}

/// Owns the platform appearance facts one window has offered and delivered:
/// the effective color scheme plus the accent preference, tracker and delivery
/// tokens. The window stays the only owner of settlement, projection and
/// repaint state, so every entry point takes those facts as parameters and
/// reports the refresh it needs back as a value.
class CjguiWindowPlatformAppearance {
    private var pendingPlatformColorScheme: ?CjguiComposableUiColorScheme = None
    private var deliveredPlatformColorSchemeToken: String = ""
    private let platformAccentTracker = CjguiComposableUiPlatformAccentTracker()
    private var accentPreference = CjguiComposableUiAccentPreference.systemFollow()
    private var pendingPlatformAccentColor: ?CjguiComposableUiColor = None
    private var pendingPlatformAccentSource: String = ""
    private var deliveredPlatformAccentToken: String = ""
    private var deliveredPlatformAccentSource: String = ""
    private var adoptedPlatformAccentToken: String = ""
    private var adoptedPlatformAccentSource: String = "unconsumed"
    private var adoptedPlatformAccentSceneVersion: Int64 = 0
    private var platformAccentDeliveryFailure: String = ""

    func deliveredColorSchemeToken(): String { return deliveredPlatformColorSchemeToken }
    func deliveredAccentToken(): String { return deliveredPlatformAccentToken }

    /// The host offers a value-only platform fact. A pending native candidate
    /// keeps its original controller projection; the new palette is delivered
    /// to the controller only after that ticket settles.
    func offerColorScheme(scheme: CjguiComposableUiColorScheme, hasPendingPresent: Bool,
        controller: CjguiComposableUiController,
        acceptedWindowBackgroundToken: String): CjguiPlatformColorSchemeDelivery {
        let token = CjguiComposableUiPlatformStateCodec.colorSchemeToken(scheme)
        if (token == deliveredPlatformColorSchemeToken && pendingPlatformColorScheme.isNone()) {
            return CjguiPlatformColorSchemeDelivery(false, false)
        }
        pendingPlatformColorScheme = Some(scheme)
        return deliverPendingColorScheme(hasPendingPresent, controller, acceptedWindowBackgroundToken)
    }

    func deliverPendingColorScheme(hasPendingPresent: Bool, controller: CjguiComposableUiController,
        acceptedWindowBackgroundToken: String): CjguiPlatformColorSchemeDelivery {
        if (hasPendingPresent) {
            return CjguiPlatformColorSchemeDelivery(false, false)
        }
        let scheme = match (pendingPlatformColorScheme) {
            case Some(value) => value
            case None => return CjguiPlatformColorSchemeDelivery(false, false)
        }
        let token = CjguiComposableUiPlatformStateCodec.colorSchemeToken(scheme)
        if (token == deliveredPlatformColorSchemeToken) {
            pendingPlatformColorScheme = None
            return CjguiPlatformColorSchemeDelivery(false, false)
        }
        var needsRefresh = false
        if (let Some(consumer) <- (controller as CjguiComposableUiPlatformThemeConsumer)) {
            let _ = consumer.applyPlatformColorScheme(scheme)
            needsRefresh = true
        } else if (acceptedWindowBackgroundToken == CjguiWindowBackgroundPolicy.SYSTEM_CONTENT_AREA) {
            // The material host still needs the resolved system appearance
            // even when this controller has no theme-specific content.
            needsRefresh = true
        }
        deliveredPlatformColorSchemeToken = token
        pendingPlatformColorScheme = None
        return CjguiPlatformColorSchemeDelivery(true, needsRefresh)
    }

    /// The host samples the system on its AppKit turn. The tracker retains the
    /// last successful sRGB8 value if conversion fails; a failed read never
    /// pushes an invented color into application paint.
    func observeSystemAccent(hasPendingPresent: Bool,
        controller: CjguiComposableUiController): CjguiPlatformAccentActionResult {
        let changed = platformAccentTracker.observeSystem()
        var needsRefresh = false
        if (changed) { needsRefresh = offerEffectiveAccent(hasPendingPresent, controller) }
        return CjguiPlatformAccentActionResult(changed, needsRefresh)
    }

    /// Deterministic platform-source seam for controlled tests and alternate
    /// hosts. Native reports -1 for unavailable and 0x1000000|RRGGBB otherwise.
    func observeAccentPacked(packed: Int64, hasPendingPresent: Bool,
        controller: CjguiComposableUiController): CjguiPlatformAccentActionResult {
        let changed = platformAccentTracker.observePacked(packed)
        var needsRefresh = false
        if (changed) { needsRefresh = offerEffectiveAccent(hasPendingPresent, controller) }
        return CjguiPlatformAccentActionResult(changed, needsRefresh)
    }

    func selectAccentPreference(token: String, hasPendingPresent: Bool,
        controller: CjguiComposableUiController): CjguiPlatformAccentActionResult {
        let choice = match (CjguiComposableUiAccentPreference.fromToken(token)) {
            case Some(value) => value
            case None => return CjguiPlatformAccentActionResult(false, false)
        }
        let oldFixed = match (accentPreference.fixedColor) {
            case Some(value) => cjguiComposableUiColorToken(value)
            case None => ""
        }
        let newFixed = match (choice.fixedColor) {
            case Some(value) => cjguiComposableUiColorToken(value)
            case None => ""
        }
        if (choice.source == accentPreference.source && newFixed == oldFixed) {
            return CjguiPlatformAccentActionResult(false, false)
        }
        accentPreference = choice
        let needsRefresh = offerEffectiveAccent(hasPendingPresent, controller)
        return CjguiPlatformAccentActionResult(true, needsRefresh)
    }

    /// True only when a delivery actually happened, which is also the only
    /// path where the window must request one coalesced refresh.
    private func offerEffectiveAccent(hasPendingPresent: Bool,
        controller: CjguiComposableUiController): Bool {
        let color = match (accentPreference.effectiveColor(platformAccentTracker)) {
            case Some(value) => value
            case None => return false
        }
        let token = cjguiComposableUiColorToken(color)
        let source = accentPreference.effectiveSource(platformAccentTracker)
        if (token == deliveredPlatformAccentToken && source == deliveredPlatformAccentSource &&
            pendingPlatformAccentColor.isNone()) { return false }
        pendingPlatformAccentColor = Some(color)
        pendingPlatformAccentSource = source
        platformAccentDeliveryFailure = ""
        return deliverPendingAccent(hasPendingPresent, controller)
    }

    func deliverPendingAccent(hasPendingPresent: Bool, controller: CjguiComposableUiController): Bool {
        if (hasPendingPresent) { return false }
        let color = match (pendingPlatformAccentColor) {
            case Some(value) => value
            case None => return false
        }
        let token = cjguiComposableUiColorToken(color)
        let source = pendingPlatformAccentSource
        pendingPlatformAccentColor = None
        pendingPlatformAccentSource = ""
        if (token == deliveredPlatformAccentToken && source == deliveredPlatformAccentSource) { return false }
        if (let Some(consumer) <- (controller as CjguiComposableUiPlatformAccentConsumer)) {
            if (!consumer.applyPlatformAccentColor(color, source)) {
                platformAccentDeliveryFailure = "consumer_rejected"
                return false
            }
            deliveredPlatformAccentToken = token
            deliveredPlatformAccentSource = source
            return true
        }
        platformAccentDeliveryFailure = "no_consumer"
        return false
    }

    func promoteAcceptedAccent(acceptedSceneVersion: Int64): Unit {
        if (deliveredPlatformAccentToken.size > 0) {
            adoptedPlatformAccentToken = deliveredPlatformAccentToken
            adoptedPlatformAccentSource = deliveredPlatformAccentSource
            adoptedPlatformAccentSceneVersion = acceptedSceneVersion
        }
    }

    func accentStatus(): CjguiComposableUiPlatformAccentStatus {
        let requested = match (accentPreference.effectiveColor(platformAccentTracker)) {
            case Some(value) => cjguiComposableUiColorToken(value)
            case None => "unavailable"
        }
        return CjguiComposableUiPlatformAccentStatus(CJGUI_COMPOSABLE_UI_PLATFORM_SYSTEM_ACCENT_COLOR,
            platformAccentTracker.readStatus(), platformAccentTracker.colorToken(),
            platformAccentTracker.observationRevision(), accentPreference.source, requested,
            adoptedPlatformAccentToken, adoptedPlatformAccentSource, adoptedPlatformAccentSceneVersion,
            deliveryFailure: platformAccentDeliveryFailure)
    }
}
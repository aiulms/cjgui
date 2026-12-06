package cjgui_rule_set_window_app

import cjgui.*
import cjgui_rule_set_application.*

// ---------------------------------------------------------------------------
// Wave 14 U2 stable popup keys. The window declares the same keys it uses for
// the accepted opener / menu / item relationship, so a test addresses them by
// meaning rather than by node number.
// ---------------------------------------------------------------------------
public let CJGUI_RULE_SET_MORE_TRIGGER_KEY = "rules-more"
public let CJGUI_RULE_SET_MORE_MENU_KEY = "rules-more-menu"
public let CJGUI_RULE_SET_MORE_MENU_LABEL = "更多菜单"
public let CJGUI_RULE_SET_DIALOG_MORE_TRIGGER_KEY = "rules-dialog-more"
public let CJGUI_RULE_SET_DIALOG_MORE_MENU_KEY = "rules-dialog-more-menu"
public let CJGUI_RULE_SET_DIALOG_MORE_MENU_LABEL = "编辑对话框更多菜单"
public let CJGUI_RULE_SET_FIND_OPENER_KEY = "rules-find"
public let CJGUI_RULE_SET_FIND_OPENER_LABEL = "查找规则"

// ---------------------------------------------------------------------------
// Wave 14 U1 close actions. The three UI-document action names are unchanged;
// the two rules-document actions are new and live on the same panel. A
// disposition applies to exactly ONE asset and never silently mutates the
// other one.
// ---------------------------------------------------------------------------
public let CJGUI_RULE_SET_CLOSE_SAVE_UI = "RULE_UI_CLOSE_SAVE_ALL"
public let CJGUI_RULE_SET_CLOSE_DISCARD_UI = "RULE_UI_CLOSE_DISCARD"
public let CJGUI_RULE_SET_CLOSE_CANCEL = "RULE_UI_CLOSE_CANCEL"
public let CJGUI_RULE_SET_CLOSE_SAVE_RULES = "RULE_CLOSE_SAVE_RULES"
public let CJGUI_RULE_SET_CLOSE_DISCARD_RULES = "RULE_CLOSE_DISCARD_RULES"
public let CJGUI_RULE_SET_CLOSE_UI_PATH_FIELD = "rule-ui-close-path"
public let CJGUI_RULE_SET_CLOSE_RULES_PATH_FIELD = "rule-close-path"

/// The two independent facts a close decision sees. The UI side comes from the
/// document session (it already distinguishes a real file baseline, a read-only
/// baseline and a pathless accepted surface); the rules side comes from the
/// business owner's own unsaved-content predicate. Neither side is inferred
/// from the other.
public class CjguiRuleSetCloseState {
    public let uiPath: String
    public let uiSavedDigest: String
    public let uiAcceptedVersion: Int64
    public let uiAcceptedDigest: String
    public let uiMode: String
    public let uiUnsaved: Bool
    public let uiTicketState: String
    public let uiStartupPending: Bool
    public let rulesVersion: Int64
    public let rulesHasDrafts: Bool
    public let rulesHasUnsaved: Bool
    public let rulesPath: String

    public init(uiPath: String, uiSavedDigest: String, uiAcceptedVersion: Int64, uiAcceptedDigest: String,
        uiMode: String, uiUnsaved: Bool, uiTicketState: String, uiStartupPending: Bool,
        rulesVersion: Int64, rulesHasDrafts: Bool, rulesHasUnsaved: Bool, rulesPath: String) {
        this.uiPath = uiPath
        this.uiSavedDigest = uiSavedDigest
        this.uiAcceptedVersion = uiAcceptedVersion
        this.uiAcceptedDigest = uiAcceptedDigest
        this.uiMode = uiMode
        this.uiUnsaved = uiUnsaved
        this.uiTicketState = uiTicketState
        this.uiStartupPending = uiStartupPending
        this.rulesVersion = rulesVersion
        this.rulesHasDrafts = rulesHasDrafts
        this.rulesHasUnsaved = rulesHasUnsaved
        this.rulesPath = rulesPath
    }

    /// The UI fact a disposition settles. Two accepted versions with the same
    /// digest are the same authored surface; a path/baseline change is a new
    /// fact and must ask again.
    public func uiFingerprint(): String {
        return "${uiAcceptedVersion}:${uiAcceptedDigest}:${uiPath}:${uiSavedDigest}"
    }

    /// The rules fact a disposition settles. Any owner mutation advances the
    /// business version, so an unchanged version means the same dirty state.
    public func rulesFingerprint(): String {
        return "${rulesVersion}:${rulesHasDrafts}:${rulesHasUnsaved}:${rulesPath}"
    }

    public static func capture(domain: CjguiRuleSetEditingDomain,
        session: CjguiGeneratedUiDocumentSession, surface: CjguiUiDocumentSurface,
        startupPending: Bool): CjguiRuleSetCloseState {
        let ui = session.stateFor(surface)
        let snapshot = domain.snapshot()
        return CjguiRuleSetCloseState(ui.path, ui.savedDigest, ui.acceptedVersion, ui.acceptedDigest,
            ui.mode, ui.unsaved, ui.ticketState, startupPending,
            snapshot.version, domain.hasUnappliedDrafts(), domain.hasUnsavedContent(),
            snapshot.filePath)
    }
}

/// One read-only close decision over both assets. The application renders this
/// fact and records the user's disposition; the coordinator never writes
/// business data or a UI file itself.
public class CjguiRuleSetCloseDecision {
    public let canClose: Bool
    public let uiBlocks: Bool
    public let uiNeedsPath: Bool
    public let uiPending: Bool
    public let uiSettled: Bool
    public let rulesBlocks: Bool
    public let rulesNeedsPath: Bool
    public let rulesHasDrafts: Bool
    public let rulesSettled: Bool
    public let uiReason: String
    public let rulesReason: String
    public let message: String

    public init(canClose: Bool, uiBlocks: Bool, uiNeedsPath: Bool, uiPending: Bool, uiSettled: Bool,
        rulesBlocks: Bool, rulesNeedsPath: Bool, rulesHasDrafts: Bool, rulesSettled: Bool,
        uiReason: String, rulesReason: String, message: String) {
        this.canClose = canClose
        this.uiBlocks = uiBlocks
        this.uiNeedsPath = uiNeedsPath
        this.uiPending = uiPending
        this.uiSettled = uiSettled
        this.rulesBlocks = rulesBlocks
        this.rulesNeedsPath = rulesNeedsPath
        this.rulesHasDrafts = rulesHasDrafts
        this.rulesSettled = rulesSettled
        this.uiReason = uiReason
        this.rulesReason = rulesReason
        this.message = message
    }

    public static func empty(): CjguiRuleSetCloseDecision {
        return CjguiRuleSetCloseDecision(true, false, false, false, false,
            false, false, false, false, "", "", "")
    }

    public func describe(): String {
        return "canClose=${canClose} uiBlocks=${uiBlocks} uiPending=${uiPending} " +
            "uiNeedsPath=${uiNeedsPath} uiSettled=${uiSettled} rulesBlocks=${rulesBlocks} " +
            "rulesNeedsPath=${rulesNeedsPath} rulesHasDrafts=${rulesHasDrafts} " +
            "rulesSettled=${rulesSettled}"
    }
}

/// ONE idempotent close state machine shared by the red close button, `⌘W`,
/// `⌘Q` and the application's Close command (all reach `requestWindowClose` on
/// this window). A disposition is recorded against the exact asset fact it
/// settled; while that fact is unchanged the same asset is not prompted again.
/// Any real change to either asset invalidates only that asset's disposition.
public class CjguiRuleSetCloseCoordinator {
    private var active = false
    private var attempts = 0
    private var uiSettledFingerprint = ""
    private var rulesSettledFingerprint = ""
    private var lastDecision = ""

    public init() {}

    /// Start (or join) one logical close attempt. Repeated red-X/⌘W/⌘Q events
    /// while the window is still open join the SAME attempt, so a disposition
    /// that already settled one asset is not thrown away by a second request.
    public func beginAttempt(): Bool {
        if (!active) {
            active = true
            attempts += 1
        }
        return active
    }

    public func attemptActive(): Bool {
        return active
    }

    public func attemptsCount(): Int64 {
        return attempts
    }

    public func uiSettled(): Bool {
        return uiSettledFingerprint.size > 0
    }

    public func rulesSettled(): Bool {
        return rulesSettledFingerprint.size > 0
    }

    /// The red X / ⌘W / ⌘Q / Close decision. The caller supplies the current
    /// facts; no state is mutated except the diagnostic summary.
    public func evaluate(state: CjguiRuleSetCloseState): CjguiRuleSetCloseDecision {
        var uiBlocks = false
        var uiNeedsPath = false
        var uiPending = false
        var uiSettled = false
        var uiReason = ""
        if (state.uiStartupPending || state.uiMode == "submitted") {
            uiBlocks = true
            uiPending = true
            uiReason = "界面载入仍在结算（${state.uiTicketState}）；请稍后重试或取消关闭"
        } else if (state.uiMode == "preview") {
            uiBlocks = true
            uiPending = true
            uiReason = "有尚未确认或取消的界面预览；请先确认或取消预览再关闭"
        } else if (state.uiMode == "mismatch") {
            uiBlocks = true
            uiReason = "界面会话与区域身份不符（ui_document_surface_mismatch）"
        } else if (state.uiUnsaved) {
            if (uiSettledFingerprint == state.uiFingerprint()) {
                uiSettled = true
            } else {
                uiBlocks = true
                uiNeedsPath = state.uiPath.size == 0
                uiReason = if (uiNeedsPath) {
                    "有未保存的界面变更，且尚未关联界面文件"
                } else {
                    "有未保存的界面变更"
                }
            }
        }
        var rulesBlocks = false
        var rulesNeedsPath = false
        var rulesSettled = false
        var rulesReason = ""
        if (state.rulesHasUnsaved) {
            if (rulesSettledFingerprint == state.rulesFingerprint()) {
                rulesSettled = true
            } else {
                rulesBlocks = true
                rulesNeedsPath = state.rulesPath.size == 0
                rulesReason = if (state.rulesHasDrafts) {
                    "有未应用的规则草稿"
                } else {
                    "有未保存的规则修改"
                }
                if (rulesNeedsPath) {
                    rulesReason = rulesReason + "，且尚未关联规则文件"
                }
            }
        }
        let canClose = !uiBlocks && !rulesBlocks
        var message = ""
        if (uiBlocks && rulesBlocks) {
            message = "界面文档和业务规则都还有未保存内容；下面两项分别处理，互不覆盖。\n" +
                "界面文档：${uiReason}\n业务规则：${rulesReason}"
        } else if (uiBlocks) {
            message = "界面文档：${uiReason}"
        } else if (rulesBlocks) {
            message = "业务规则：${rulesReason}"
        }
        let decision = CjguiRuleSetCloseDecision(canClose, uiBlocks, uiNeedsPath, uiPending, uiSettled,
            rulesBlocks, rulesNeedsPath, state.rulesHasDrafts, rulesSettled, uiReason, rulesReason, message)
        lastDecision = decision.describe()
        return decision
    }

    /// The user chose to discard UI-document changes for THIS exact UI fact.
    /// The session/scene is not rewritten; only the close decision remembers
    /// that this unchanged asset was already settled.
    public func noteUiDiscarded(state: CjguiRuleSetCloseState): Unit {
        uiSettledFingerprint = state.uiFingerprint()
    }

    /// The user chose to discard rules changes. `discardUnsavedContentFromHuman`
    /// has already reset the owner; the fingerprint keeps the decision stable
    /// for the rest of this close attempt.
    public func noteRulesDiscarded(state: CjguiRuleSetCloseState): Unit {
        rulesSettledFingerprint = state.rulesFingerprint()
    }

    public func noteUiSaved(): Unit {
        uiSettledFingerprint = ""
    }

    public func noteRulesSaved(): Unit {
        rulesSettledFingerprint = ""
    }

    /// An explicit "cancel close" discards every disposition: the next close
    /// starts a fresh decision over the then-current facts.
    public func cancelAttempt(): Unit {
        active = false
        uiSettledFingerprint = ""
        rulesSettledFingerprint = ""
        lastDecision = ""
    }

    public func noteCloseAccepted(): Unit {
        cancelAttempt()
    }

    public func summary(): String {
        return "active=${active} attempts=${attempts} uiSettled=${uiSettledFingerprint.size > 0} " +
            "rulesSettled=${rulesSettledFingerprint.size > 0} last=[${lastDecision}]"
    }
}

/// Seed baseline provenance. The app-authored default generated detail is NOT
/// an authored UI document: it is the software's own starting seed. It may
/// become the clean UI baseline only when ALL of the following hold: the
/// application authored it (a seed ticket exists), no explicit `--ui-document`
/// path was supplied, no file/startup baseline owns the session, and the
/// session is idle. A real loaded document never enters this branch.
public func cjguiRuleSetSeedBaselineEligible(uiDocumentPath: String, documentLoaded: Bool,
    startupPending: Bool, seedSubmitted: Bool, state: CjguiUiDocumentSessionState): Bool {
    return seedSubmitted && uiDocumentPath.size == 0 && !documentLoaded && !startupPending &&
        state.path.size == 0 && state.savedDigest.size == 0 && state.mode == "idle" &&
        state.acceptedVersion > 0
}

/// A seed baseline is adopted only for the exact accepted structure the seed
/// ticket produced. A later accepted replacement is a real UI edit.
public func cjguiRuleSetSeedBaselineMatches(ticketAcceptedVersion: Int64,
    currentAcceptedVersion: Int64, ticketKnown: Bool): Bool {
    return ticketKnown && ticketAcceptedVersion > 0 && ticketAcceptedVersion == currentAcceptedVersion
}

/// The visible close panel. It names both assets when both are dirty and gives
/// each one its own save/discard actions. A pathless UI asset gets a REAL path
/// entry; an empty path is refused visibly instead of being written as "".
public func cjguiRuleSetBuildClosePanel(decision: CjguiRuleSetCloseDecision,
    uiPath: String, rulesPath: String, notice: String, theme: CjguiComposableUiTheme,
    headingStyle: CjguiComposableUiStyle, bodyStyle: CjguiComposableUiStyle): CjguiComposableUiNode {
    let panel = cjguiComposableVertical(2830, "rule-ui-close-guard",
        CjguiComposableUiStyle(gap: 6, padding: 10, border: theme.card.border,
            borderWidth: 1, cornerRadius: theme.card.cornerRadius, fixedWidth: 480))
    let titleStyle = CjguiComposableUiStyle(fontSize: 14.0, fontWeight: 1,
        textColor: theme.heading.textColor, fontFamily: headingStyle.fontFamily)
    panel.add(cjguiComposableText(2831, "rule-ui-close-guard-title",
        "关闭前的检查", titleStyle))
    let reasonStyle = CjguiComposableUiStyle(fontSize: 12.0, lineHeight: 17.0,
        textColor: bodyStyle.textColor, fontFamily: bodyStyle.fontFamily)
    // A save/discard refusal is a NEW fact for the same dirty asset: show it
    // beside the decision instead of leaving only the generic asset reason.
    let reasonText = if (notice.size > 0 && notice != decision.message) {
        decision.message + "\n" + notice
    } else {
        decision.message
    }
    panel.add(cjguiComposableText(2832, "rule-ui-close-guard-reason",
        reasonText, reasonStyle))
    if (decision.uiBlocks) {
        let section = cjguiComposableVertical(2840, "rule-ui-close-guard-ui-section",
            CjguiComposableUiStyle(gap: 4))
        section.add(cjguiComposableText(2841, "rule-ui-close-guard-ui-title",
            "界面文档：${decision.uiReason}", reasonStyle))
        if (decision.uiNeedsPath) {
            section.add(cjguiComposableTextInput(2842, CJGUI_RULE_SET_CLOSE_UI_PATH_FIELD,
                "界面文件路径（不会向空路径写入）", uiPath, -1,
                CjguiComposableUiStyle(fixedHeight: 28, growX: 1, fontSize: 12.0,
                    textColor: theme.input.textColor, background: theme.input.background,
                    border: theme.input.border, borderWidth: theme.input.borderWidth,
                    cornerRadius: 5, fontFamily: bodyStyle.fontFamily),
                displayValueRole: "close-ui-path"))
        }
        // A submitted/preview UI operation must settle first; save/discard are
        // not meaningful until then, so the panel offers only Cancel.
        if (!decision.uiPending) {
            let uiBar = cjguiComposableWrap(2843, "rule-ui-close-guard-ui-actions",
                CjguiComposableUiStyle(gap: 6), rowGap: 4)
            uiBar.add(cjguiComposableButton(2834, "rule-ui-close-guard-save",
                if (decision.uiNeedsPath) { "另存界面并关闭" } else { "保存界面并关闭" },
                CJGUI_RULE_SET_CLOSE_SAVE_UI, -1, theme.primaryAction,
                interactionStyle: theme.primaryActionInteraction))
            uiBar.add(cjguiComposableButton(2835, "rule-ui-close-guard-discard",
                "放弃界面变更", CJGUI_RULE_SET_CLOSE_DISCARD_UI, -1, theme.secondaryAction,
                interactionStyle: theme.secondaryActionInteraction))
            section.add(uiBar)
        }
        panel.add(section)
    }
    if (decision.rulesBlocks) {
        let section = cjguiComposableVertical(2844, "rule-ui-close-guard-rules-section",
            CjguiComposableUiStyle(gap: 4))
        section.add(cjguiComposableText(2845, "rule-ui-close-guard-rules-title",
            "业务规则：${decision.rulesReason}", reasonStyle))
        if (decision.rulesNeedsPath) {
            section.add(cjguiComposableTextInput(2846, CJGUI_RULE_SET_CLOSE_RULES_PATH_FIELD,
                "规则文件路径（取消则保留草稿）", rulesPath, -1,
                CjguiComposableUiStyle(fixedHeight: 28, growX: 1, fontSize: 12.0,
                    textColor: theme.input.textColor, background: theme.input.background,
                    border: theme.input.border, borderWidth: theme.input.borderWidth,
                    cornerRadius: 5, fontFamily: bodyStyle.fontFamily),
                displayValueRole: "close-rules-path"))
        }
        let rulesBar = cjguiComposableWrap(2847, "rule-ui-close-guard-rules-actions",
            CjguiComposableUiStyle(gap: 6), rowGap: 4)
        rulesBar.add(cjguiComposableButton(2848, "rule-ui-close-guard-rules-save",
            if (decision.rulesHasDrafts) { "应用草稿并保存关闭" } else { "保存规则并关闭" },
            CJGUI_RULE_SET_CLOSE_SAVE_RULES, -1, theme.primaryAction,
            interactionStyle: theme.primaryActionInteraction))
        rulesBar.add(cjguiComposableButton(2849, "rule-ui-close-guard-rules-discard",
            "放弃规则修改", CJGUI_RULE_SET_CLOSE_DISCARD_RULES, -1, theme.secondaryAction,
            interactionStyle: theme.secondaryActionInteraction))
        section.add(rulesBar)
        panel.add(section)
    }
    let cancelBar = cjguiComposableWrap(2833, "rule-ui-close-guard-actions",
        CjguiComposableUiStyle(gap: 6), rowGap: 4)
    cancelBar.add(cjguiComposableButton(2836, "rule-ui-close-guard-cancel",
        "取消关闭", CJGUI_RULE_SET_CLOSE_CANCEL, -1, theme.secondaryAction,
        interactionStyle: theme.secondaryActionInteraction))
    panel.add(cancelBar)
    return panel
}
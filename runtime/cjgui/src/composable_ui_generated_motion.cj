package cjgui

import std.collection.*

/// One bounded tween declaration. A malformed value has a stable named refusal
/// and cannot be converted into a fallback animation.
public class CjguiGeneratedMotionRule {
    public static let MAX_NAME_LENGTH: Int64 = 64
    public static let MIN_DURATION_MS: Int64 = 40
    public static let MAX_DURATION_MS: Int64 = 2000
    public static let TOKEN_EASE_IN_OUT: String = "ease_in_out"
    public static let TOKEN_EASE_OUT: String = "ease_out"

    public let name: String
    public let durationMs: Int64
    public let easingToken: String

    public init(name: String, durationMs: Int64, easingToken: String) {
        this.name = name
        this.durationMs = durationMs
        this.easingToken = easingToken
    }

    public static func isKnownEasingToken(token: String): Bool {
        return token == TOKEN_EASE_IN_OUT || token == TOKEN_EASE_OUT
    }

    public func rejectionReason(): String {
        if (name.size == 0) {
            return "motion_name_empty"
        }
        if (name.size > CjguiGeneratedMotionRule.MAX_NAME_LENGTH) {
            return "motion_name_too_long"
        }
        let nameBytes = name.toArray()
        let first = nameBytes[0]
        let firstLetter = (first >= 65 && first <= 90) || (first >= 97 && first <= 122)
        if (!firstLetter && first != 95) {
            return "motion_name_invalid"
        }
        for (byte in nameBytes) {
            let letter = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
            let digit = byte >= 48 && byte <= 57
            if (!letter && !digit && byte != 95 && byte != 45 && byte != 46) {
                return "motion_name_invalid"
            }
        }
        if (durationMs < MIN_DURATION_MS || durationMs > MAX_DURATION_MS) {
            return "motion_duration_out_of_range"
        }
        if (!CjguiGeneratedMotionRule.isKnownEasingToken(easingToken)) {
            return "motion_easing_unknown"
        }
        return ""
    }

    public func isAccepted(): Bool {
        return rejectionReason().size == 0
    }

    public func spec(): ?CjguiComposableUiAnimationSpec {
        if (!isAccepted()) {
            return None
        }
        let easing = if (easingToken == TOKEN_EASE_OUT) {
            CjguiComposableUiAnimationEasing.EASE_OUT
        } else {
            CjguiComposableUiAnimationEasing.EASE_IN_OUT
        }
        return Some(CjguiComposableUiAnimationSpec.tween(durationMs: durationMs, easing: easing))
    }
}

/// App-owned bounded registry of rules that generated declarations may name.
/// Registration is explicit and idempotence is rejected, so a published name
/// cannot silently change meaning midway through an accepted interface.
public class CjguiGeneratedMotionRegistry {
    public static let OPACITY_TRANSITION: String = "generated.opacity"
    public static let INTERACTION_TRANSITION: String = "interaction.state"
    public static let POSITION_TRANSITION: String = "generated.position"
    public static let MAX_REGISTERED_RULES: Int64 = 32

    private let rules: HashMap<String, CjguiGeneratedMotionRule>
    private let orderedNames: ArrayList<String>
    private var lastIssueValue: String

    public init() {
        this.rules = HashMap<String, CjguiGeneratedMotionRule>()
        this.orderedNames = ArrayList<String>()
        this.lastIssueValue = ""
    }

    /// Framework presets live next to the contract; applications register the
    /// returned value into their own catalog registry.
    public static func opacityTransitionRule(): CjguiGeneratedMotionRule {
        return CjguiGeneratedMotionRule(OPACITY_TRANSITION, 160, CjguiGeneratedMotionRule.TOKEN_EASE_IN_OUT)
    }

    public static func interactionTransitionRule(): CjguiGeneratedMotionRule {
        return CjguiGeneratedMotionRule(INTERACTION_TRANSITION, 180, CjguiGeneratedMotionRule.TOKEN_EASE_OUT)
    }

    public static func positionTransitionRule(): CjguiGeneratedMotionRule {
        return CjguiGeneratedMotionRule(POSITION_TRANSITION, 240, CjguiGeneratedMotionRule.TOKEN_EASE_IN_OUT)
    }

    public func registerRule(rule: CjguiGeneratedMotionRule): Bool {
        lastIssueValue = ""
        let rejection = rule.rejectionReason()
        if (rejection.size > 0) {
            lastIssueValue = rejection
            return false
        }
        if (rules.contains(rule.name)) {
            lastIssueValue = "motion_rule_duplicate:${rule.name}"
            return false
        }
        if (rules.size >= CjguiGeneratedMotionRegistry.MAX_REGISTERED_RULES) {
            lastIssueValue = "motion_rule_capacity"
            return false
        }
        rules.add(rule.name, rule)
        orderedNames.add(rule.name)
        return true
    }

    public func lastIssue(): String {
        return lastIssueValue
    }

    public func ruleFor(name: String): ?CjguiGeneratedMotionRule {
        return rules.get(name)
    }

    public func specForName(name: String): ?CjguiComposableUiAnimationSpec {
        return match (ruleFor(name)) {
            case Some(rule) => rule.spec()
            case None => None
        }
    }

    public func rejectionReasonForName(name: String): String {
        return match (ruleFor(name)) {
            case Some(rule) => rule.rejectionReason()
            case None => "motion_rule_unregistered"
        }
    }

    public func ruleNames(): ArrayList<String> {
        let names = ArrayList<String>()
        for (name in orderedNames) {
            names.add(name)
        }
        return names
    }

    public func describe(): String {
        let builder = StringBuilder()
        for (name in ruleNames()) {
            if (let Some(rule) <- ruleFor(name)) {
                builder.append("MOTION_RULE ${rule.name} duration_ms=${rule.durationMs} " +
                    "easing=${rule.easingToken} stability=experimental backend=tween\n")
            }
        }
        return builder.toString()
    }

    // Compatibility discovery functions used by existing framework callers.
    // Generated catalogs use the instance methods above. Resolve framework
    // constants directly through the SAME rule factories: a per-node paint
    // query must not allocate/register/validate an unrelated three-rule map.
    public static func motionRuleFor(name: String): ?CjguiGeneratedMotionRule {
        if (name == OPACITY_TRANSITION) { return Some(opacityTransitionRule()) }
        if (name == INTERACTION_TRANSITION) { return Some(interactionTransitionRule()) }
        if (name == POSITION_TRANSITION) { return Some(positionTransitionRule()) }
        return None
    }

    public static func specFor(name: String): ?CjguiComposableUiAnimationSpec {
        return match (motionRuleFor(name)) {
            case Some(rule) => rule.spec()
            case None => None
        }
    }

    public static func rejectionReasonFor(name: String): String {
        return match (motionRuleFor(name)) {
            case Some(rule) => rule.rejectionReason()
            case None => "motion_rule_unregistered"
        }
    }

    public static func interactionSpec(): CjguiComposableUiAnimationSpec {
        return match (specFor(INTERACTION_TRANSITION)) {
            case Some(spec) => spec
            case None => CjguiComposableUiAnimationSpec.tween(durationMs: 0,
                easing: CjguiComposableUiAnimationEasing.EASE_OUT)
        }
    }

    public static func supportedRuleNames(): ArrayList<String> {
        return ArrayList<String>([OPACITY_TRANSITION, INTERACTION_TRANSITION, POSITION_TRANSITION])
    }

    public static func capabilityLine(): String {
        return "motion_rule=${OPACITY_TRANSITION} interaction_rule=${INTERACTION_TRANSITION} " +
            "position_rule=${POSITION_TRANSITION} position_unit=logical_points " +
            "position_local_limit=-1024..1024 position_cumulative_limit=-4096..4096 " +
            "duration_range=${CjguiGeneratedMotionRule.MIN_DURATION_MS}..${CjguiGeneratedMotionRule.MAX_DURATION_MS} " +
            "easing_tokens=${CjguiGeneratedMotionRule.TOKEN_EASE_IN_OUT}|${CjguiGeneratedMotionRule.TOKEN_EASE_OUT} " +
            "backend=CjguiComposableUiAnimationSpec.tween stability=experimental " +
            CjguiComposableUiColorInterpolation.describe()
    }
}

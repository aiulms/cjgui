package cjgui

import std.convert.*
import std.collection.*

/// Structure value model: one node of a candidate description.
/// Action family of the generated integer stepper's two buttons. The region
/// resolves the step against the field's declared bounds and commits through
/// the SAME `applyFieldIntent` path as a typed integer edit; no second owner
/// state machine exists. The field id is appended after the colon.
public let CJGUI_GENERATED_STEP_DECREMENT_PREFIX: String = "cjgui-step-decrement:"

public let CJGUI_GENERATED_STEP_INCREMENT_PREFIX: String = "cjgui-step-increment:"

public class CjguiGeneratedUiNodeSpec {
    public let key: String
    public let kind: String
    public let properties: HashMap<String, String>
    public let fieldId: String
    public let actionName: String
    public let children: ArrayList<CjguiGeneratedUiNodeSpec>

    public init(key: String, kind: String, properties!: HashMap<String, String> = HashMap<String, String>(),
        fieldId!: String = "", actionName!: String = "",
        children!: ArrayList<CjguiGeneratedUiNodeSpec> = ArrayList<CjguiGeneratedUiNodeSpec>()) {
        this.key = key
        this.kind = kind
        this.properties = properties
        this.fieldId = fieldId
        this.actionName = actionName
        this.children = children
    }

    public func property(name: String): String {
        if (let Some(value) <- properties.get(name)) {
            return value
        }
        return ""
    }
}

func generatedTextInputNodeKind(spec: CjguiGeneratedUiNodeSpec): Int64 {
    return if (spec.property("multiline") == "true") {
        CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
    } else {
        CJGUI_COMPOSABLE_UI_TEXT_INPUT
    }
}

/// Validation outcome with the specific position and reason.
public class CjguiGeneratedUiValidation {
    public let accepted: Bool
    public let reason: String
    public let path: String

    public init(accepted: Bool, reason: String, path: String) {
        this.accepted = accepted
        this.reason = reason
        this.path = path
    }

    public static func ok(): CjguiGeneratedUiValidation {
        return CjguiGeneratedUiValidation(true, "", "")
    }

    public static func reject(reason: String, path: String): CjguiGeneratedUiValidation {
        return CjguiGeneratedUiValidation(false, reason, path)
    }
}

/// Validates a candidate description against the catalog and the size bounds.
public class CjguiGeneratedUiValidator {
    private let catalog: CjguiGeneratedUiCapabilityCatalog
    // Nodes visited in the current validation walk. The counter lives on the
    // validator (reset per validate call) because the tree walk must count
    // every node once, not only the current path.
    private var nodesSeen: Int64
    // Reserved for future NON-FATAL declaration advisories. The encoded-effect
    // path no longer uses it: a malformed `shadow`/`gradient` now refuses the
    // whole candidate through the ordinary rejection path with a stable reason.
    private var lastAdvisory: String

    public init(catalog: CjguiGeneratedUiCapabilityCatalog) {
        this.catalog = catalog
        this.nodesSeen = 0
        this.lastAdvisory = ""
    }

    public func validate(root: CjguiGeneratedUiNodeSpec): CjguiGeneratedUiValidation {
        let seen = HashSet<String>()
        nodesSeen = 0
        lastAdvisory = ""
        return validateNode(root, "root", 0, seen, HashSet<String>())
    }

    /// Readable note of the last non-fatal declaration problem seen by this
    /// validator ("" when none). It is reserved for future advisories; a
    /// malformed `shadow`/`gradient` is no longer advisory and instead rejects
    /// the candidate with a stable reason.
    public func lastAdvisoryNote(): String {
        return lastAdvisory
    }

    private func validateNode(node: CjguiGeneratedUiNodeSpec, path: String, depth: Int64, seen: HashSet<String>,
        seenActionCommands: HashSet<String>): CjguiGeneratedUiValidation {
        if (depth > catalog.maxDepth) {
            return CjguiGeneratedUiValidation.reject("max_depth_exceeded", path)
        }
        nodesSeen += 1
        if (nodesSeen > catalog.maxNodes) {
            return CjguiGeneratedUiValidation.reject("max_nodes_exceeded", path)
        }
        if (nodesSeen > CJGUI_GENERATED_UI_COMPONENT_INSTANCE_CAPACITY) {
            // The framework's component registry caps one generated structure
            // at this many live instances; declaring it here keeps the failure
            // at validation time with a specific reason.
            return CjguiGeneratedUiValidation.reject("component_instance_capacity", path)
        }
        if (node.key.size == 0) {
            return CjguiGeneratedUiValidation.reject("empty_key", path)
        }
        if (seen.contains(node.key)) {
            return CjguiGeneratedUiValidation.reject("duplicate_key", "${path}/${node.key}")
        }
        seen.add(node.key)
        if (let Some(spec) <- catalog.componentFor(node.kind)) {
            if (!spec.isImplemented()) {
                return CjguiGeneratedUiValidation.reject("component_not_implemented", "${path}/${node.key}")
            }
            if (node.properties.size > catalog.maxPropertiesPerNode) {
                return CjguiGeneratedUiValidation.reject("too_many_properties", "${path}/${node.key}")
            }
            for ((name, value) in node.properties) {
                if (name == "windowBackground") {
                    if (!catalog.windowBackgroundEnabled()) {
                        return CjguiGeneratedUiValidation.reject("window_background_not_enabled",
                            "${path}/${node.key}/${name}")
                    }
                    if (depth != 0) {
                        return CjguiGeneratedUiValidation.reject("window_background_root_only",
                            "${path}/${node.key}/${name}")
                    }
                    if (!CjguiWindowBackgroundPolicy.isValidToken(value)) {
                        return CjguiGeneratedUiValidation.reject("window_background_value_invalid",
                            "${path}/${node.key}/${name}")
                    }
                    continue
                }
                // A small common semantic vocabulary is available to every
                // registered author without copying role properties into each
                // application component catalog. Kind/role admission remains
                // strict so a label cannot claim to be an actionable tree row.
                if (name == "semanticRole") {
                    if (!((value == "outline" && spec.presentation == CJGUI_GENERATED_PRESENTATION_SCROLL) || (value ==
                        "row" && spec.presentation == CJGUI_GENERATED_PRESENTATION_ACTION))) {
                        return CjguiGeneratedUiValidation.reject("semantic_role_kind_invalid",
                            "${path}/${node.key}/${name}")
                    }
                    continue
                }
                if (name == "semanticSelected" || name == "semanticExpandable" || name == "semanticExpanded" || name ==
                    "disabled") {
                    if ((value != "true" && value != "false") || (name != "disabled" && node.property("semanticRole") !=
                        "row") || (name == "disabled" && spec.presentation != CJGUI_GENERATED_PRESENTATION_ACTION)) {
                        return CjguiGeneratedUiValidation.reject("semantic_boolean_invalid",
                            "${path}/${node.key}/${name}")
                    }
                    continue
                }
                if (name == "semanticLevel") {
                    let level = match (parseGeneratedInteger(value)) {
                        case Some(number) => number
                        case None => -1
                    }
                    if (node.property("semanticRole") != "row" || level < 0 || level > 32) {
                        return CjguiGeneratedUiValidation.reject("semantic_level_invalid", "${path}/${node.key}/${name}")
                    }
                    continue
                }
                if (name == "semanticRowKey" || name == "semanticParentKey") {
                    if (node.property("semanticRole") != "row" || value.size == 0 || value.size > 64 ||
                        !CjguiComposableUiNamedStyleCatalog.isValidName(value)) {
                        return CjguiGeneratedUiValidation.reject("semantic_key_invalid", "${path}/${node.key}/${name}")
                    }
                    continue
                }
                if (name == "semanticLabel") {
                    if (value.size == 0 || value.size > 256) {
                        return CjguiGeneratedUiValidation.reject("semantic_label_invalid", "${path}/${node.key}/${name}")
                    }
                    continue
                }
                if (name == "commandOption") {
                    let propertyPath = "${path}/${node.key}/${name}"
                    if (spec.presentation != CJGUI_GENERATED_PRESENTATION_ACTION) {
                        return CjguiGeneratedUiValidation.reject("command_option_requires_action", propertyPath)
                    }
                    let option = match (catalog.actionCommandOptionFor(value)) {
                        case Some(entry) => entry
                        case None => return CjguiGeneratedUiValidation.reject("unknown_action_command_option", propertyPath)
                    }
                    if (option.actionName != node.actionName) {
                        return CjguiGeneratedUiValidation.reject("action_command_option_mismatch", propertyPath)
                    }
                    if (seenActionCommands.contains(value)) {
                        return CjguiGeneratedUiValidation.reject("duplicate_action_command_option", propertyPath)
                    }
                    seenActionCommands.add(value)
                    continue
                }
                if (let Some(property) <- propertySpec(spec, name)) {
                    let rejected = validatePropertyValue(property, value, "${path}/${node.key}/${name}")
                    if (let Some(reason) <- rejected) {
                        return CjguiGeneratedUiValidation.reject(reason, "${path}/${node.key}/${name}")
                    }
                } else {
                    return CjguiGeneratedUiValidation.reject("unknown_property", "${path}/${node.key}/${name}")
                }
            }
            if (node.property("semanticRole") == "row") {
                if (node.property("semanticExpanded") == "true" && node.property("semanticExpandable") != "true") {
                    return CjguiGeneratedUiValidation.reject("semantic_expanded_without_group", "${path}/${node.key}")
                }
                if (node.property("semanticParentKey").size > 0 && node.property("semanticParentKey") == node.property(
                    "semanticRowKey")) {
                    return CjguiGeneratedUiValidation.reject("semantic_parent_cycle", "${path}/${node.key}")
                }
            }
            // Required properties must actually be present; an omitted required
            // attribute is not the same as an empty value.
            for (property in spec.properties) {
                if (property.required && !node.properties.contains(property.name)) {
                    return CjguiGeneratedUiValidation.reject("missing_required_property",
                        "${path}/${node.key}/${property.name}")
                }
            }
            if (spec.presentation == CJGUI_GENERATED_PRESENTATION_IMAGE) {
                let imageIssue = validateImageResource(node, path)
                if (let Some(reason) <- imageIssue) {
                    return CjguiGeneratedUiValidation.reject(reason, "${path}/${node.key}")
                }
            }
            let fontKey = node.property("fontResource")
            let fontVersion = Int64.tryParse(node.property("fontVersion")) ?? 0
            if (fontKey.size > 0 || fontVersion > 0) {
                if (fontKey.isEmpty() || fontVersion < 1) {
                    return CjguiGeneratedUiValidation.reject("font_resource_reference_incomplete", "${path}/${node.key}")
                }
                if (catalog.fontResourceFor(fontKey, fontVersion).isNone()) {
                    return CjguiGeneratedUiValidation.reject("font_resource_unavailable_or_version_mismatch", "${path}/${node.key}")
                }
            }
            if (!node.property("textRuns").isEmpty()) {
                if (spec.presentation != CJGUI_GENERATED_PRESENTATION_LABEL || cjguiStyledTextSupportVersion() < 1) {
                    return CjguiGeneratedUiValidation.reject("text_runs_backend_unsupported", "${path}/${node.key}")
                }
                let decoded = cjguiDecodeGeneratedTextRuns(node.property("text"), node.property("textRuns"),
                    CjguiComposableUiStyle(), { key, version => catalog.fontResourceFor(key, version) })
                if (!decoded.reason.isEmpty()) {
                    return CjguiGeneratedUiValidation.reject(decoded.reason, "${path}/${node.key}")
                }
            }
            let bindingIssue = validateBinding(node, spec, path)
            if (let Some(reason) <- bindingIssue) {
                return CjguiGeneratedUiValidation.reject(reason, "${path}/${node.key}")
            }
            if (spec.presentation == CJGUI_GENERATED_PRESENTATION_SPLIT && node.children.size != 2) {
                return CjguiGeneratedUiValidation.reject("split_requires_two_children", "${path}/${node.key}")
            }
            if (spec.presentation == CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO) {
                if (node.children.size != 1) {
                    return CjguiGeneratedUiValidation.reject("aspect_ratio_requires_one_child", "${path}/${node.key}")
                }
                let width = match (parseGeneratedInteger(node.property("aspectWidth"))) {
                    case Some(value) => value
                    case None => 16
                }
                let height = match (parseGeneratedInteger(node.property("aspectHeight"))) {
                    case Some(value) => value
                    case None => 9
                }
                if (width <= 0 || height <= 0 || width > CJGUI_COMPOSABLE_UI_MAX_ASPECT_TERM ||
                    height > CJGUI_COMPOSABLE_UI_MAX_ASPECT_TERM) {
                    return CjguiGeneratedUiValidation.reject("invalid_aspect_ratio", "${path}/${node.key}")
                }
            }
            if (spec.presentation == CJGUI_GENERATED_PRESENTATION_TABS) {
                // A bounded working set of pages, each with a STABLE page key: the
                // key is what a restored active page refers to, so a duplicate or
                // a missing key is refused as a whole candidate.
                if (node.children.size < 2 || node.children.size > 3) {
                    return CjguiGeneratedUiValidation.reject("tabs_require_two_or_three_pages", "${path}/${node.key}")
                }
                let seenKeys = ArrayList<String>()
                for (child in node.children) {
                    // A page is its own kind, so the key/title binding is explicit
                    // and an arbitrary content node cannot smuggle a page identity.
                    let childPresentation = match (catalog.componentFor(child.kind)) {
                        case Some(childSpec) => childSpec.presentation
                        case None => ""
                    }
                    if (childPresentation != CJGUI_GENERATED_PRESENTATION_TAB_PAGE) {
                        return CjguiGeneratedUiValidation.reject("tabs_child_must_be_page",
                            "${path}/${node.key}/${child.key}")
                    }
                    if (child.children.size != 1) {
                        return CjguiGeneratedUiValidation.reject("tabs_page_requires_one_content",
                            "${path}/${node.key}/${child.key}")
                    }
                    let pageKey = child.property("pageKey")
                    if (pageKey.size == 0) {
                        return CjguiGeneratedUiValidation.reject("tabs_page_key_required",
                            "${path}/${node.key}/${child.key}")
                    }
                    if (child.property("pageTitle").size == 0) {
                        return CjguiGeneratedUiValidation.reject("tabs_page_title_required",
                            "${path}/${node.key}/${child.key}")
                    }
                    for (existing in seenKeys) {
                        if (existing == pageKey) {
                            return CjguiGeneratedUiValidation.reject("tabs_duplicate_page_key",
                                "${path}/${node.key}/${child.key}")
                        }
                    }
                    seenKeys.add(pageKey)
                }
                let declaredPage = node.property("initialPage")
                if (declaredPage.size > 0) {
                    var declaredFound = false
                    for (key in seenKeys) {
                        if (key == declaredPage) {
                            declaredFound = true
                        }
                    }
                    if (!declaredFound) {
                        return CjguiGeneratedUiValidation.reject("tabs_initial_page_unknown", "${path}/${node.key}")
                    }
                }
            }
            if (spec.presentation == CJGUI_GENERATED_PRESENTATION_SCROLL) {
                // Nested GENERATED scroll is not supported: with two nested
                // viewports the wheel route would have to guess which one owns a
                // gesture. The check walks the WHOLE descendant subtree, because a
                // `scroll -> vertical -> scroll` shape would otherwise slip past a
                // direct-children test and be accepted with two viewports.
                let nested = nestedScrollDescendant(node)
                if (nested.size > 0) {
                    // `path` names this node's PARENT, so the offending path is the
                    // parent chain plus this node's key plus the descendant chain.
                    return CjguiGeneratedUiValidation.reject("nested_scroll_not_supported",
                        "${path}/${node.key}/${nested}")
                }
            }
            if (!spec.allowsChildren && node.children.size > 0) {
                return CjguiGeneratedUiValidation.reject("children_not_allowed", "${path}/${node.key}")
            }
            if (spec.childLimit > 0 && node.children.size > spec.childLimit) {
                return CjguiGeneratedUiValidation.reject("child_limit_exceeded", "${path}/${node.key}")
            }
        } else {
            return CjguiGeneratedUiValidation.reject("unknown_component", "${path}/${node.key}")
        }
        var index: Int64 = 0
        while (index < node.children.size) {
            let result = validateNode(node.children[index], "${path}/${node.key}", depth + 1, seen, seenActionCommands)
            if (!result.accepted) {
                return result
            }
            index += 1
        }
        return CjguiGeneratedUiValidation.ok()
    }

    /// An image node must name a resource this application registered AND the
    /// exact version. The public reason distinguishes an unknown key from a
    /// version mismatch; a candidate that would silently drop the image is
    /// rejected as a whole, leaving the accepted interface untouched.
    private func validateImageResource(node: CjguiGeneratedUiNodeSpec, path: String): ?String {
        let key = node.property("resource")
        if (key.size == 0) {
            return Some("image_resource_missing")
        }
        let version = match (parseGeneratedInteger(node.property("resourceVersion"))) {
            case Some(value) => value
            case None => return Some("image_resource_version_invalid")
        }
        if (let Some(_) <- catalog.imageResourceFor(key, version)) {
            let mode = node.property("contentMode")
            if (mode.size > 0 && mode != "fit" && mode != "fill") {
                return Some("image_content_mode_unsupported")
            }
            return None
        }
        if (catalog.imageResourceKeyRegistered(key)) {
            return Some("image_resource_version_mismatch")
        }
        return Some("image_resource_not_registered")
    }

    private func propertySpec(spec: CjguiGeneratedUiComponentSpec, name: String): ?CjguiGeneratedUiPropertySpec {
        for (property in spec.properties) {
            if (property.name == name) {
                return Some(property)
            }
        }
        return None
    }

    /// Enforces the declared property value type and numeric range. A declared
    /// type is a contract: a non-numeric value for an INTEGER property or an
    /// out-of-range number is rejected with its own reason instead of being
    /// forwarded to the renderer as text.
    private func validatePropertyValue(property: CjguiGeneratedUiPropertySpec, value: String, path: String): ?String {
        if (property.valueType == "STRING") {
            if (property.maxLength > 0 && value.size > property.maxLength) {
                return "property_too_long"
            }
            // Scalar vocabularies are an acceptance contract, including the
            // registered references of compiled composites. Structured tokens
            // (shadow/gradient, etc.) have their own declared grammar and may
            // also publish a named `none` form; those keep their parser below.
            if (property.encoding.isEmpty() && property.values.size > 0 && !property.values.contains(value)) {
                return "property_value_not_allowed"
            }
            if (property.name == "style" || property.name == "titleStyle") {
                if (catalog.namedStyles().forName(value).isNone()) {
                    return "style_reference_not_registered"
                }
            } else if (property.name == "textOverflow") {
                if (value != "clip" && value != "ellipsis") {
                    return "text_overflow_value_invalid"
                }
            } else if (property.name == "letterSpacing" || property.name == "lineHeight") {
                if (cjguiComposableUiParseTypographyScalar(value, property.name == "lineHeight").isNone()) {
                    return "typography_value_invalid"
                }
            } else if (property.name == "translateX" || property.name == "translateY") {
                if (value.size > 0 && cjguiComposableUiParseTranslationScalar(value).isNone()) {
                    return "translation_value_invalid"
                }
            } else if (property.name == "shadow" || property.name == "gradient" || property.name == "effectGroup") {
                // An encoded effect is a real contract, not an advisory: `none`
                // and the empty value explicitly CLEAR the effect, a legal token
                // REPLACES it, and malformed text refuses the WHOLE candidate
                // with a stable reason (the caller adds the property path). A
                // bad effect never half-applies while the previous accepted
                // structure is silently kept.
                if (!cjguiComposableUiEffectTokenIsNone(value)) {
                    if (property.name == "shadow") {
                        if (cjguiComposableUiParseShadowToken(value).isNone()) {
                            return "shadow_value_invalid"
                        }
                    } else if (property.name == "gradient") {
                        if (cjguiComposableUiParseGradientToken(value).isNone()) {
                            return "gradient_value_invalid"
                        }
                    } else {
                        if (cjguiComposableUiParseEffectGroupToken(value).isNone()) {
                            return "effect_group_value_invalid"
                        }
                    }
                }
            } else if (property.name == "motion") {
                let reason = catalog.motionRuleRegistry().rejectionReasonForName(value)
                if (reason.size > 0) {
                    return reason
                }
            } else if (CjguiGeneratedUiPresentation.isPaintPropertyName(property.name)) {
                if (cjguiComposableUiParseColorToken(value).isNone()) {
                    return "color_value_invalid"
                }
            }
            return None
        }
        if (property.valueType == "BOOLEAN") {
            if (value != "true" && value != "false") {
                return "property_not_boolean"
            }
            return None
        }
        if (property.valueType == "INTEGER") {
            let parsed = parseGeneratedInteger(value)
            if (let None <- parsed) {
                return "property_not_integer"
            }
            let number = match (parsed) {
                case Some(number) => number
                case None => 0
            }
            if (property.maximum > property.minimum) {
                if (number < property.minimum || number > property.maximum) {
                    return "property_out_of_range"
                }
            }
            return None
        }
        return "unknown_property_type"
    }

    /// Field/control compatibility: a field presentation is only valid with a
    /// registered field of the matching editor kind, an action node must
    /// reference a registered action, and a structural node must not carry a
    /// field or action binding at all.
    /// Path of the first DESCENDANT of `node` (at any depth) whose kind presents
    /// a scroll area, or "" when the subtree nests none. The whole subtree is
    /// walked, so an intermediate container cannot hide a second viewport from
    /// the nesting refusal.
    private func nestedScrollDescendant(node: CjguiGeneratedUiNodeSpec): String {
        for (child in node.children) {
            if (let Some(childSpec) <- catalog.componentFor(child.kind)) {
                if (childSpec.presentation == CJGUI_GENERATED_PRESENTATION_SCROLL) {
                    return child.key
                }
            }
            let deeper = nestedScrollDescendant(child)
            if (deeper.size > 0) {
                return "${child.key}/${deeper}"
            }
        }
        return ""
    }

    private func validateBinding(node: CjguiGeneratedUiNodeSpec, spec: CjguiGeneratedUiComponentSpec, path: String): ?String {
        if (spec.presentation == "FIELD_SELECT" || spec.presentation == "FIELD_RADIO_GROUP" ||
            spec.presentation == "FIELD_SEGMENTED") {
            if (node.fieldId.isEmpty()) { return "field_binding_required" }
            if (let None <- catalog.fieldFor(node.fieldId)) { return "unknown_field" }
            // A choice presentation needs the field's declared options; without
            // them the node would pass validation and fail at render time with
            // an unnamed gap. Reject by name here.
            if (let None <- catalog.choiceOptionsFor(node.fieldId)) {
                return "choice_options_not_declared:${node.fieldId}"
            }
            return None
        }
        let requiredEditor = CjguiGeneratedUiPresentation.requiredEditorKind(spec.presentation)
        if (requiredEditor.size > 0) {
            if (node.fieldId.isEmpty()) {
                return "field_binding_required"
            }
            let field = match (catalog.fieldFor(node.fieldId)) {
                case Some(value) => value
                case None => return "unknown_field"
            }
            if (field.editorKind != requiredEditor) {
                return "field_editor_kind_mismatch"
            }
            return None
        }
        if (spec.presentation == CJGUI_GENERATED_PRESENTATION_ACTION) {
            if (node.actionName.isEmpty()) {
                return "action_binding_required"
            }
            if (let None <- catalog.actionFor(node.actionName)) {
                return "unknown_action"
            }
            let declared = node.property("action")
            if (declared.size > 0 && declared != node.actionName) {
                return "action_property_mismatch"
            }
            return None
        }
        if (!node.fieldId.isEmpty()) {
            return "field_not_allowed"
        }
        if (!node.actionName.isEmpty()) {
            return "action_not_allowed"
        }
        return None
    }
}

/// Parses one generation-side integer property value. Returns None for
/// anything that is not a plain optionally-signed decimal integer, so a
/// declared INTEGER contract is enforced instead of silently becoming text.
/// Every stable key in one accepted generated structure, root included. The
/// holder uses it to release the per-instance view state of elements that are no
/// longer present, instead of keeping a removed instance's size or offset alive.
func cjguiCollectGeneratedSpecKeys(spec: CjguiGeneratedUiNodeSpec, keys: ArrayList<String>): Unit {
    keys.add(spec.key)
    for (child in spec.children) {
        cjguiCollectGeneratedSpecKeys(child, keys)
    }
}

/// Resolves every declared motion reference to its app-registered rule value.
/// The validator has already proved each reference exists, so a missing value
/// here is treated defensively by omitting it; such a candidate cannot reach
/// this helper through the public submit path.
func cjguiCollectGeneratedMotionRules(spec: CjguiGeneratedUiNodeSpec, registry: CjguiGeneratedMotionRegistry,
    bindings: HashMap<String, CjguiGeneratedMotionRule>): Unit {
    let motionName = spec.property("motion")
    if (motionName.size > 0) {
        if (let Some(rule) <- registry.ruleFor(motionName)) {
            bindings.add(spec.key, rule)
        }
    }
    for (child in spec.children) {
        cjguiCollectGeneratedMotionRules(child, registry, bindings)
    }
}

func parseGeneratedInteger(value: String): ?Int64 {
    if (value.size == 0) {
        return None
    }
    var result: Int64 = 0
    var negative = false
    var index = 0
    for (byte in value.toArray()) {
        if (index == 0 && byte == 45) {
            negative = true
            index += 1
            continue
        }
        if (byte < 48 || byte > 57) {
            return None
        }
        result = result * 10 + Int64(byte - 48)
        index += 1
    }
    return Some(if (negative) {
        -result
    } else {
        result
    })
}

// Stable, bounded binding generation for generated action rows. Reordering
// keeps the same AX wrapper; changing the public action target under the same
// key retires it even though its numeric layout id stays stable.
func generatedSemanticActionIncarnation(actionName: String): Int64 {
    var result: Int64 = 7
    for (byte in actionName.toArray()) {
        result = (result * 31 + Int64(byte)) % 2147483647
    }
    return result
}

func generatedCommandActionIncarnation(spec: CjguiGeneratedUiNodeSpec, owner: Int64): Int64 {
    return generatedSemanticActionIncarnation("${spec.actionName}/${spec.property("commandOption")}/${owner}")
}

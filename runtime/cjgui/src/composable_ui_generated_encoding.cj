package cjgui

import std.collection.*

/// One decoded candidate (or a specific decode failure).
public class CjguiGeneratedUiDecoded {
    public let ok: Bool
    public let reason: String
    public let root: ?CjguiGeneratedUiNodeSpec
    /// The optional runtime composition definitions carried by the SAME payload
    /// (`GENERATED_UI_STRUCTURE 2`). Empty means an ordinary structure
    /// submission that does not touch any definition. Every definition of a
    /// multi-definition ticket is staged or the whole ticket is refused.
    public let definitions: ArrayList<CjguiCompositionPayload>
    /// Legacy single-definition view: Some only when exactly one definition was
    /// submitted.
    public let definition: ?CjguiCompositionPayload
    /// Explicit definition deletions carried by the SAME payload. Empty means
    /// the submission says nothing about existing definitions (they stay).
    public let removals: ArrayList<String>

    public init(ok: Bool, reason: String, root: ?CjguiGeneratedUiNodeSpec,
        definitions!: ArrayList<CjguiCompositionPayload> = ArrayList<CjguiCompositionPayload>(),
        removals!: ArrayList<String> = ArrayList<String>()) {
        this.ok = ok
        this.reason = reason
        this.root = root
        this.definitions = definitions
        this.definition = if (definitions.size == 1) { Some(definitions[0]) } else { None }
        this.removals = removals
    }
}

/// Hex alphabet for encoding arbitrary text (labels/captions) on one protocol
/// token, so a caption containing any character can never split a line.
private let CJGUI_GENERATED_UI_HEX_DIGITS: Array<String> = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B",
    "C", "D", "E", "F"]

private func cjguiGeneratedUiHexEncode(text: String): String {
    let builder = StringBuilder()
    for (byte in text.toArray()) {
        let value = Int64(byte)
        builder.append(CJGUI_GENERATED_UI_HEX_DIGITS[value / 16])
        builder.append(CJGUI_GENERATED_UI_HEX_DIGITS[value % 16])
    }
    return builder.toString()
}

/// Hard decode ceilings. They are looser than every catalog default the framework
/// installs, so a legal candidate is never rejected here, and they are enforced
/// before any container grows: a short number in the candidate text can no longer
/// drive an allocation, and a rejected candidate leaves the accepted structure
/// untouched because `decode` returns no partial root.
public let CJGUI_GENERATED_UI_DECODE_MAX_DEPTH: Int64 = 32

public let CJGUI_GENERATED_UI_DECODE_MAX_NODES: Int64 = 4096

public let CJGUI_GENERATED_UI_DECODE_MAX_PROPERTIES_PER_NODE: Int64 = 32

public let CJGUI_GENERATED_UI_DECODE_MAX_STRING_LENGTH: Int64 = 4096

public let CJGUI_GENERATED_UI_DECODE_MAX_BYTES: Int64 = 262144

/// Strict bounded decimal parse for a decode depth: digits only (no sign, no
/// whitespace), and overflow-safe - a value above `limit` is rejected instead of
/// wrapping into a small number that would pass a later bound check.
private func parseDecodeDepthStrict(value: String, limit: Int64): ?Int64 {
    if (value.size == 0) {
        return None
    }
    var result: Int64 = 0
    for (byte in value.toArray()) {
        if (byte < 48 || byte > 57) {
            return None
        }
        let digit = Int64(byte - 48)
        if (result > (limit - digit) / 10) {
            return None
        }
        result = result * 10 + digit
    }
    if (result > limit) {
        return None
    }
    return Some(result)
}

/// Replaceable line-based encoding for capability descriptions, accepted
/// structures and candidates. The value model above is the core contract; a
/// JSON or S-expression adapter may replace this text format without changing
/// validation, expansion or state-continuation behavior.
public class CjguiGeneratedUiEncoding {
    /// The style-DEFINITION section a client re-reads after a `STYLES` change.
    /// It is the same directory text `describe` publishes, so an application
    /// keeps ONE definition and ONE encoder instead of a second style table.
    public static func stylesPayload(catalog: CjguiGeneratedUiCapabilityCatalog): String {
        // The revision line is ALWAYS present: a legally EMPTY directory is then
        // distinguishable from a missing/truncated section, and a client can see
        // that the directory it re-read is the one the change reported.
        return "STYLE_REVISION ${catalog.namedStyles().revision()}\n" + catalog.namedStyles().describe()
    }

    public static func describe(catalog: CjguiGeneratedUiCapabilityCatalog, runtimeCompositions!: Bool = false): String {
        let builder = StringBuilder()
        let actionCommandOptions = catalog.actionCommandOptions()
        builder.append("GENERATED_UI 1\n")
        // The first public surface declaration. Old readers ignore this line;
        // new readers get the version/stability/compatibility facts from the
        // same payload that carries the registered catalog.
        builder.append(
            "SURFACE version=${CJGUI_GENERATED_UI_SURFACE_VERSION} " +
                "stability=${CJGUI_GENERATED_UI_SURFACE_STABILITY} " +
                "compatibility=${CJGUI_GENERATED_UI_SURFACE_COMPATIBILITY} " +
                "protocol=2 subset=${CJGUI_GENERATED_UI_PUBLIC_SUBSET}\n")
        builder.append("STYLE_REVISION ${catalog.namedStyles().revision()}\n")
        builder.append(catalog.namedStyles().describe())
        builder.append(
            "BOUNDS ${catalog.maxDepth} ${catalog.maxNodes} ${catalog.maxPropertiesPerNode} " +
                "${catalog.maxStringLength}\n")
        // Candidate-wide composition capacity, published from the SAME constants
        // the decoder enforces. A client that does not see this line keeps the
        // legacy one-definition behaviour instead of optimistically batching.
        builder.append(
            "COMPOSITION_BUDGET version=1 definitions=${CJGUI_COMPOSITION_CANDIDATE_MAX_DEFINITIONS} " +
                "elements=${CJGUI_COMPOSITION_CANDIDATE_MAX_ELEMENTS} " +
                "template_nodes=${CJGUI_COMPOSITION_CANDIDATE_MAX_TEMPLATE_NODES} " +
                "bytes=${CJGUI_COMPOSITION_CANDIDATE_MAX_BYTES}\n")
        if (runtimeCompositions) {
            builder.append("SUPPORT composition_presentation ${CJGUI_COMPOSITION_PRESENTATION_MULTILINE} " +
                "state=available reason=text_field_only source=catalog_admission\n")
        }
        builder.append(
            "SEMANTIC_PROPERTY semanticRole outline:scrollArea,row:action " +
                "semanticLabel semanticSelected semanticExpandable semanticExpanded semanticLevel " +
                "semanticRowKey semanticParentKey disabled stability=experimental\n")
        builder.append(
            "PLATFORM_ACCENT ${CJGUI_COMPOSABLE_UI_PLATFORM_SYSTEM_ACCENT_COLOR} " +
                "scope=window source=system,fixed color=srgb8 status=PLATFORM " +
                "support=macos_appkit,ohos_unverified stability=experimental\n")
        builder.append(catalog.motionRuleRegistry().describe())
        if (catalog.windowBackgroundEnabled()) {
            // This property belongs to the structure root, not to a component
            // presentation. Its grammar and support labels come from the same
            // public policy contract that the validator consumes.
            builder.append(
                "WINDOW_BACKGROUND_PROPERTY windowBackground STRING root_only=1 " +
                    "encoding=${CjguiGeneratedUiEncoding.windowBackgroundEncoding()} " +
                    "default=${CjguiWindowBackgroundPolicy.OPAQUE} omitted=${CjguiWindowBackgroundPolicy.OPAQUE} " +
                    "stability=${CjguiWindowBackgroundPolicy.STABILITY} " +
                    "support=${CjguiWindowBackgroundPolicy.BACKEND_SUPPORT}\n")
        }
        // PUBLIC discovery is the ACCEPTED directory only. A submitted but not
        // yet scene-accepted definition is visible to validation/rendering, not
        // to an external reader; final rollback must not be the first time the
        // caller learns that the advertised kind did not exist.
        for (kind in catalog.acceptedComponentKinds()) {
            if (let Some(spec) <- catalog.acceptedRegisteredComponentFor(kind)) {
                builder.append(
                    "COMPONENT ${spec.kind} ${if (spec.allowsChildren) { 1 } else { 0 }} " + "${spec.childLimit}\n")
                var hasCommandProperty = false
                for (property in spec.properties) {
                    if (property.name == "commandOption") { hasCommandProperty = true }
                    // The optional trailing tokens publish an enumerated value
                    // list and the effective default, so an external reader never
                    // has to guess either.
                    let extras = StringBuilder()
                    if (property.values.size > 0) {
                        extras.append(" values=")
                        var valueIndex: Int64 = 0
                        while (valueIndex < property.values.size) {
                            if (valueIndex > 0) {
                                extras.append(",")
                            }
                            extras.append(property.values[valueIndex])
                            valueIndex += 1
                        }
                    }
                    if (property.defaultValue.size > 0) {
                        extras.append(" default=${property.defaultValue}")
                    }
                    // Structured-value discovery: grammar, unit, domain, the
                    // `none`/omitted meaning, the stability marker and the
                    // backend support surface. A client that only reads this
                    // line can still assemble a legal value, and the tokens come
                    // from the same constants acceptance uses.
                    if (property.encoding.size > 0) {
                        extras.append(" encoding=${property.encoding}")
                    }
                    if (property.unit.size > 0) {
                        extras.append(" unit=${property.unit}")
                    }
                    if (property.valueRange.size > 0) {
                        extras.append(" range=${property.valueRange}")
                    }
                    if (property.semantics.size > 0) {
                        extras.append(" semantics=${property.semantics}")
                    }
                    if (property.stability.size > 0) {
                        extras.append(" stability=${property.stability}")
                    }
                    if (property.backendSupport.size > 0) {
                        extras.append(" support=${property.backendSupport}")
                    }
                    builder.append(
                        "PROPERTY ${spec.kind} ${property.name} ${property.valueType} " +
                            "${if (property.required) { 1 } else { 0 }} ${property.minimum} ${property.maximum} " +
                            "${property.maxLength}${extras.toString()}\n")
                }
                if (actionCommandOptions.size > 0 && !hasCommandProperty &&
                    spec.presentation == CJGUI_GENERATED_PRESENTATION_ACTION) {
                    builder.append("PROPERTY ${spec.kind} commandOption STRING 0 0 0 64 stability=experimental\n")
                }
            }
        }
        // Application composites are published as their own declaration, beside
        // the derived COMPONENT line: which elements exist, what each element
        // binds (field and the writer's ARGUMENT name), what a preset writes, and
        // which action/label it carries. An external caller can therefore compose
        // an instance of the kind without reading the application source. The
        // element label is the LAST token (labels may contain spaces); every
        // other field is a single token, `none` when unset.
        for (kind in catalog.acceptedCompositeKinds()) {
            if (let Some(composite) <- catalog.acceptedCompositeFor(kind)) {
                builder.append(
                    "COMPOSITE ${composite.kind} " + "children=${if (composite.allowsChildren) { 1 } else { 0 }} " +
                        "child_limit=${composite.childLimit} " + "expanded_nodes=${composite.expandedNodeLimit} " +
                        "expanded_depth=${composite.expandedDepthLimit}\n")
                for (element in composite.elements) {
                    builder.append(
                        "ELEMENT ${composite.kind} ${element.elementKey} ${element.role} " +
                            "parent=${if (element.parentKey.size > 0) { element.parentKey } else { "root" }} " +
                            "field=${if (element.fieldId.size > 0) { element.fieldId } else { "none" }} " +
                            "argument=${if (element.argumentName.size > 0) { element.argumentName } else { "none" }} " +
                            "preset=${if (element.presetValue.size > 0) { element.presetValue } else { "none" }} " +
                            "action=${if (element.actionName.size > 0) { element.actionName } else { "none" }}" +
                            // The projection source token is ADDITIVE: a
                            // non-projection element's published line stays
                            // exactly what existing readers already parse.
                            (if (element.source.size > 0) { " source=${element.source}" } else { "" }) +
                            " label=${element.label}\n")
                }
            }
        }
        for (name in catalog.actionNames()) {
            if (let Some(spec) <- catalog.actionFor(name)) {
                // The action's declared ARGUMENT names come before its label,
                // which stays last because it may contain spaces.
                var argumentNames = ""
                var argumentIndex: Int64 = 0
                while (argumentIndex < spec.parameterNames.size) {
                    if (argumentIndex > 0) {
                        argumentNames += ","
                    }
                    argumentNames += spec.parameterNames[argumentIndex]
                    argumentIndex += 1
                }
                builder.append(
                    "ACTION ${spec.name} " + "argument=${if (argumentNames.size > 0) { argumentNames } else { "none" }} " +
                        "${spec.label}\n")
            }
        }
        for (option in actionCommandOptions) {
            let scope = if (option.focusScopeId.isEmpty()) { "window" } else {
                "focus:${cjguiGeneratedUiEncodeTextToken(option.focusScopeId)}"
            }
            builder.append("ACTION_COMMAND_OPTION ${option.id} " +
                "action=${cjguiGeneratedUiEncodeTextToken(option.actionName)} " +
                "shortcut=${cjguiGeneratedUiEncodeTextToken(option.shortcut.encoded())} scope=${scope} " +
                "label=${cjguiGeneratedUiEncodeTextToken(option.displayName)}\n")
        }
        // One line per declared field, carrying everything an external caller
        // needs to use it: the business type (editor kind), the generated input
        // kind that presents it, the shared resource it binds, the declared
        // constraints, the owner operation that performs a write and the ARGUMENT
        // name that operation takes, and whether that write is currently callable.
        // The first two tokens stay `FIELD <id>` so existing readers keep working;
        // the added tokens replace nothing, and the human label is last because it
        // may contain spaces.
        for (fieldId in catalog.fieldIds()) {
            if (let Some(field) <- catalog.fieldFor(fieldId)) {
                builder.append(
                    "FIELD ${field.fieldId} ${field.editorKind} resource=${field.resourceId} " +
                        "writer=${if (field.writeActionName.size > 0) { field.writeActionName } else { "none" }} " +
                        "required=${if (field.required) { 1 } else { 0 }} " +
                        "min=${field.minimum} max=${field.maximum} " + "maxlen=${field.maximumLength} " +
                        "callable=${if (field.isWritable() && !field.readOnly) { 1 } else { 0 }} " +
                        "argument=${if (field.argumentName.size > 0) { field.argumentName } else { "none" }} " +
                        "input=${field.inputKind()} label=${field.label}\n")
            } else {
                builder.append(
                    "FIELD ${fieldId} unknown writer=none required=0 min=0 max=0 maxlen=0 " +
                        "callable=0 argument=none input= label=\n")
            }
        }
        // One line per option of every declared choice field, published from
        // the SAME live table the three choice presentations consume. An
        // external client can build a select, a radio group or a segmented bar
        // for the field without a second round trip. Every machine token uses
        // the shared bounded text encoding (safe ASCII stays verbatim, other
        // text becomes `u8:<hex>`); the human label is last and encoded too so
        // one option is always exactly one line. `reason` is the option's
        // current disabled reason, `none` when the owner publishes none.
        let choiceFieldIds = catalog.choiceFieldIds()
        if (choiceFieldIds.size > 0) {
            builder.append("CHOICE_FORMAT version=1 encoding=token fields=fieldId,key,value,enabled,reason,label\n")
        }
        for (fieldId in choiceFieldIds) {
            if (let Some(options) <- catalog.choiceOptionsFor(fieldId)) {
                for (option in options) {
                    builder.append("CHOICE ${fieldId} key=${cjguiGeneratedUiEncodeTextToken(option.key)} " +
                        "value=${cjguiGeneratedUiEncodeTextToken(option.value)} " +
                        "enabled=${if (option.enabled) { 1 } else { 0 }} " +
                        "reason=${if (option.disabledReason.size > 0) { cjguiGeneratedUiEncodeChoiceTextToken(option.disabledReason) } else { "none" }} " +
                        "label=${cjguiGeneratedUiEncodeTextToken(option.label)}\n")
                }
            }
        }
        // One line per registered image resource, published from the SAME table
        // the generated builder resolves against. The human name is last because
        // it may contain spaces.
        for (spec in catalog.imageResourceSpecs()) {
            // Discovery publishes the logical identity, type, version and human
            // name. The application's resolved raster path stays IN the
            // application: an external caller references the key, never a path.
            builder.append("IMAGE_RESOURCE ${spec.key} ${spec.contentType} ${spec.version} ${spec.name}\n")
        }
        for (font in catalog.fontResourceSpecs()) {
            builder.append("FONT_RESOURCE ${font.key} ${font.version} " +
                "${if (font.isRegistered()) { font.state } else { "withdrawn" }} u8:${cjguiGeneratedUiHexEncode(font.resolvedFamily)}|u8:${cjguiGeneratedUiHexEncode(font.name)}\n")
        }
        // Support facts are derived from the registered tables, not from a
        // second hand-maintained list. Evidence is a separate delivery state.
        for (fact in catalog.supportFacts()) {
            builder.append("SUPPORT ${fact.kind} ${cjguiGeneratedUiEncodeTextToken(fact.item)} " +
                "state=${fact.state} reason=${cjguiGeneratedUiEncodeTextToken(fact.reason)} " +
                "source=${fact.source}\n")
        }
        var backendEvidencePublished = false
        for (fact in catalog.deliveryEvidenceFacts()) {
            builder.append("EVIDENCE ${cjguiGeneratedUiEncodeTextToken(fact.item)} state=${fact.state} " +
                "reason=${cjguiGeneratedUiEncodeTextToken(fact.reason)}\n")
            if (fact.item == "backend:${CjguiComposableUiRuntimeBackend.TOKEN}") {
                backendEvidencePublished = true
            }
        }
        if (!backendEvidencePublished) {
            builder.append("EVIDENCE backend:${CjguiComposableUiRuntimeBackend.TOKEN} " +
                "state=unverified reason=delivery_evidence_not_declared\n")
        }
        builder.append("END")
        return builder.toString()
    }

    private static func windowBackgroundEncoding(): String {
        return "${CjguiWindowBackgroundPolicy.OPAQUE}|${CjguiWindowBackgroundPolicy.SYSTEM_CONTENT_AREA}"
    }

    /// Line protocol for accepted generated instances. One `INSTANCE` line per
    /// accepted node, addressed by its DECLARED key; `element`/`role` identify a
    /// composite element, `effectGroup` is the canonical accepted declaration,
    /// and the label is the LAST token because a caption may contain spaces.
    /// This does not assert completed renderer presentation.
    public static func acceptedInstancesPayload(instances: ArrayList<CjguiGeneratedUiAcceptedInstance>): String {
        let builder = StringBuilder()
        var index: Int64 = 0
        while (index < instances.size) {
            let instance = instances[index]
            if (index > 0) {
                builder.append("\n")
            }
            builder.append(
                "INSTANCE ${instance.key} " +
                    "element=${if (instance.elementKey.size > 0) { instance.elementKey } else { "-" }} " +
                    "role=${if (instance.role.size > 0) { instance.role } else { "-" }} " +
                    "id=${instance.nodeId} kind=${instance.kindToken} semantic=${instance.semanticId} " +
                    "field=${if (instance.fieldId.size > 0) { instance.fieldId } else { "-" }} " +
                    "action=${if (instance.actionName.size > 0) { instance.actionName } else { "-" }} " +
                    "resource=${if (instance.imageResourceId.size > 0) { instance.imageResourceId } else { "-" }} " +
                    "resource_version=${instance.imageResourceVersion} " +
                    "resource_state=${if (instance.imageResourceId.size > 0) { instance.imageResourceState } else { "-" }} " +
                    "effectGroup=${instance.effectGroupToken} " +
                    "control_role=${instance.controlRole} selected=${if (instance.controlSelected) { 1 } else { 0 }} " +
                    "expandable=${if (instance.controlExpandable) { 1 } else { 0 }} " +
                    "expanded=${if (instance.controlExpanded) { 1 } else { 0 }} " +
                    "enabled=${if (instance.controlEnabled) { 1 } else { 0 }} level=${instance.controlLevel} " +
                    "row_key=${if (instance.controlRowKey.size > 0) { instance.controlRowKey } else { "-" }} " +
                    "parent_key=${if (instance.controlParentKey.size > 0) { instance.controlParentKey } else { "-" }} " +
                    "visible=${if (instance.visible) { 1 } else { 0 }} " +
                    "owner=${instance.ownerTargetResourceId} " +
                    "bounds=${instance.bounds.x},${instance.bounds.y}," +
                    "${instance.bounds.width},${instance.bounds.height} " +
                    "label_hex=${if (instance.label.size > 0) { cjguiGeneratedUiHexEncode(instance.label) } else { "-" }}")
            index += 1
        }
        return builder.toString()
    }

    /// The transport rejects an EMPTY field on ANY one-line protocol response
    /// (`client.parse_response` -> "response field is malformed"), so an empty
    /// property value can never be written as a trailing space. The structure
    /// protocol therefore gives the empty string an explicit, non-empty token
    /// (`\e`) and - to stay reversible - doubles the leading backslash of any
    /// value that already begins with one. Decoding strips the escape. This keeps
    /// `none`, the empty string and an ABSENT property three distinguishable
    /// states: `none`, `""` (encoded as `\e`) and no property line at all.
    private static let CJGUI_GENERATED_UI_EMPTY_VALUE_TOKEN: String = "\\e"

    /// Encode one property value for the accepted-structure payload. Empty is
    /// the only value that cannot ride the protocol literally; a value that
    /// already starts with a backslash is escaped so the mapping is lossless.
    public static func encodePropertyValue(value: String): String {
        if (value.size == 0) {
            return CJGUI_GENERATED_UI_EMPTY_VALUE_TOKEN
        }
        if (value[0] == 92) {
            return "\\" + value
        }
        return value
    }

    /// Inverse of `encodePropertyValue`. An empty token (a legacy trailing space
    /// that older clients still submit) is read as the empty string too, so the
    /// pair stays backward compatible.
    public static func decodePropertyValue(token: String): String {
        if (token == CJGUI_GENERATED_UI_EMPTY_VALUE_TOKEN) {
            return ""
        }
        if (token.size > 0 && token[0] == 92) {
            return token[1..token.size]
        }
        return token
    }

    /// One ATOMIC accepted readback: the structure version, every accepted
    /// runtime definition in submission grammar, then the nodes that use them.
    /// `definitions` is empty for an ordinary structure without runtime
    /// compositions. The whole text is produced under the caller's lock and
    /// describes ONE accepted structure version.
    public static func encode(structure: ?CjguiGeneratedUiNodeSpec, version: Int64,
        definitions!: String = ""): String {
        let builder = StringBuilder()
        builder.append("STRUCTURE ${version}\n")
        builder.append(definitions)
        if (let Some(root) <- structure) {
            encodeNode(root, 0, builder)
        }
        builder.append("END")
        return builder.toString()
    }

    /// The portable `cjgui.ui-document` structure text: the SAME candidate
    /// grammar the Python exporter/importer and the window submit use, with the
    /// format header instead of the accepted-state version line.
    public static func encodeCandidate(structure: ?CjguiGeneratedUiNodeSpec,
        formatVersion: Int64, definitions!: String = ""): String {
        let builder = StringBuilder()
        builder.append("GENERATED_UI_STRUCTURE ${formatVersion}\n")
        builder.append(definitions)
        if (let Some(root) <- structure) {
            encodeNode(root, 0, builder)
        }
        builder.append("END")
        return builder.toString()
    }

    private static func encodeNode(node: CjguiGeneratedUiNodeSpec, depth: Int64, builder: StringBuilder): Unit {
        builder.append("NODE ${depth} ${node.key} ${node.kind}")
        if (node.fieldId.size > 0) {
            builder.append(" field=${node.fieldId}")
        }
        if (node.actionName.size > 0) {
            builder.append(" action=${node.actionName}")
        }
        builder.append("\n")
        for ((name, value) in node.properties) {
            builder.append("PROPERTY ${depth} ${node.key} ${name} ${encodePropertyValue(value)}\n")
        }
        for (child in node.children) {
            encodeNode(child, depth + 1, builder)
        }
    }

    /// Strict, bounded parse of one candidate structure.
    ///
    /// EVERY budget is checked BEFORE its container grows, so a short number in
    /// the text can never drive a large allocation, and a depth is a real
    /// non-negative decimal bounded by the decode ceiling rather than a
    /// parse-as-zero or a silently wrapped value. The line stream must be fully
    /// consumed: a missing `END`, non-empty content after `END`, a skipped depth
    /// level (a node whose parent level has no node), a property targeting a
    /// different node, a repeated property name and an unknown line are
    /// rejections, not silently ignored input. A rejected candidate never yields
    /// a partial root, so callers cannot accidentally submit half a structure.
    public static func decode(candidate: String): CjguiGeneratedUiDecoded {
        if (candidate.size > CJGUI_GENERATED_UI_DECODE_MAX_BYTES) {
            return CjguiGeneratedUiDecoded(false, "candidate_too_large", None)
        }
        let lines = ArrayList<String>(candidate.split("\n"))
        if (lines.size < 2 || (lines[0] != "GENERATED_UI_STRUCTURE 1" &&
            lines[0] != "GENERATED_UI_STRUCTURE 2")) {
            return CjguiGeneratedUiDecoded(false, "invalid_header", None)
        }
        // The optional definition section shares this ONE submission: a client
        // cannot submit an instance of a definition the same candidate did not
        // declare, and a failed definition never leaves a half-installed name.
        let composition = cjguiRuntimeCompositionDecode(lines)
        if (!composition.ok) {
            return CjguiGeneratedUiDecoded(false, composition.reason, None)
        }
        let compositionPayloads = ArrayList<CjguiCompositionPayload>()
        for (definition in composition.definitions) {
            compositionPayloads.add(CjguiCompositionPayload(definition))
        }
        // Pending nodes per depth keep parent/child relationships without a
        // second pass; the root is the depth-0 node. `seenProperties` is the
        // parallel per-node property-name set, so a repeated name is rejected and
        // the per-node count is enforced before the map grows.
        let stack = ArrayList<ArrayList<CjguiGeneratedUiNodeSpec>>()
        let seenProperties = ArrayList<ArrayList<HashSet<String>>>()
        var root: ?CjguiGeneratedUiNodeSpec = None
        var nodeCount: Int64 = 0
        var endSeen = false
        var index: Int64 = 1
        while (index < lines.size) {
            let line = lines[index]
            if (line.size == 0) {
                index += 1
                continue
            }
            if (endSeen) {
                return CjguiGeneratedUiDecoded(false, "trailing_content:${index}", None)
            }
            if (line == "END") {
                endSeen = true
                index += 1
                continue
            }
            let fields = ArrayList<String>(line.split(" "))
            if (fields[0] == "COMPOSITION" || fields[0] == "CPARAM" || fields[0] == "CELEMENT" ||
                fields[0] == "CTEMPLATE" || fields[0] == "COMPOSITION_END" ||
                fields[0] == "COMPOSITION_REMOVE") {
                index += 1
                continue
            }
            if (fields[0] == "NODE") {
                if (fields.size < 4) {
                    return CjguiGeneratedUiDecoded(false, "malformed_node:${index}", None)
                }
                // NODE <depth> <key> <kind> field=<id> action=<name>
                let depth = match (parseDecodeDepthStrict(fields[1], 1000000)) {
                    case Some(value) => value
                    case None => -1
                }
                if (depth < 0) {
                    return CjguiGeneratedUiDecoded(false, "malformed_node_depth:${index}", None)
                }
                if (depth > CJGUI_GENERATED_UI_DECODE_MAX_DEPTH) {
                    return CjguiGeneratedUiDecoded(false, "depth_budget_exceeded:${index}", None)
                }
                let key = fields[2]
                let kind = fields[3]
                if (key.size > CJGUI_GENERATED_UI_DECODE_MAX_STRING_LENGTH || kind.size >
                    CJGUI_GENERATED_UI_DECODE_MAX_STRING_LENGTH) {
                    return CjguiGeneratedUiDecoded(false, "node_text_too_long:${index}", None)
                }
                nodeCount += 1
                if (nodeCount > CJGUI_GENERATED_UI_DECODE_MAX_NODES) {
                    return CjguiGeneratedUiDecoded(false, "node_budget_exceeded:${index}", None)
                }
                var fieldId = ""
                var actionName = ""
                var fieldSeen = false
                var actionSeen = false
                var tokenIndex: Int64 = 4
                while (tokenIndex < fields.size) {
                    let token = fields[tokenIndex]
                    if (token.startsWith("field=")) {
                        // A repeated or empty binding token is a malformed
                        // description: silently taking the last one would hide
                        // which field the author really meant.
                        if (fieldSeen) {
                            return CjguiGeneratedUiDecoded(false, "duplicate_node_field:${index}", None)
                        }
                        fieldSeen = true
                        fieldId = token[6..token.size]
                        if (fieldId.size == 0) {
                            return CjguiGeneratedUiDecoded(false, "empty_node_field:${index}", None)
                        }
                    } else if (token.startsWith("action=")) {
                        if (actionSeen) {
                            return CjguiGeneratedUiDecoded(false, "duplicate_node_action:${index}", None)
                        }
                        actionSeen = true
                        actionName = token[7..token.size]
                        if (actionName.size == 0) {
                            return CjguiGeneratedUiDecoded(false, "empty_node_action:${index}", None)
                        }
                    } else {
                        // An unknown extra token is not a comment: dropping it
                        // would accept a description the framework never defined.
                        return CjguiGeneratedUiDecoded(false, "unknown_node_token:${index}", None)
                    }
                    tokenIndex += 1
                }
                let node = CjguiGeneratedUiNodeSpec(key, kind, fieldId: fieldId, actionName: actionName)
                // Return to this depth's own level: deeper levels belong to a
                // sibling branch that is now closed, so a later PROPERTY at that
                // depth can never attach to a stale node.
                while (stack.size > depth + 1) {
                    let _ = stack.remove(at: stack.size - 1)
                    let _ = seenProperties.remove(at: seenProperties.size - 1)
                }
                while (stack.size <= depth) {
                    stack.add(ArrayList<CjguiGeneratedUiNodeSpec>())
                    seenProperties.add(ArrayList<HashSet<String>>())
                }
                if (depth > 0) {
                    if (stack[depth - 1].size == 0) {
                        return CjguiGeneratedUiDecoded(false, "orphan_node:${index}", None)
                    }
                    stack[depth - 1][stack[depth - 1].size - 1].children.add(node)
                } else if (root.isSome()) {
                    return CjguiGeneratedUiDecoded(false, "multiple_roots:${index}", None)
                } else {
                    root = Some(node)
                }
                stack[depth].add(node)
                seenProperties[depth].add(HashSet<String>())
            } else if (fields[0] == "PROPERTY") {
                if (fields.size < 5) {
                    return CjguiGeneratedUiDecoded(false, "malformed_property:${index}", None)
                }
                let depth = match (parseDecodeDepthStrict(fields[1], 1000000)) {
                    case Some(value) => value
                    case None => -1
                }
                if (depth < 0) {
                    return CjguiGeneratedUiDecoded(false, "malformed_property_depth:${index}", None)
                }
                if (depth > CJGUI_GENERATED_UI_DECODE_MAX_DEPTH) {
                    return CjguiGeneratedUiDecoded(false, "depth_budget_exceeded:${index}", None)
                }
                let key = fields[2]
                let name = fields[3]
                if (name.size > CJGUI_GENERATED_UI_DECODE_MAX_STRING_LENGTH || name.size == 0) {
                    return CjguiGeneratedUiDecoded(false, "malformed_property_name:${index}", None)
                }
                if (depth >= stack.size || stack[depth].size == 0) {
                    return CjguiGeneratedUiDecoded(false, "orphan_property:${index}", None)
                }
                let targetIndex = stack[depth].size - 1
                let target = stack[depth][targetIndex]
                if (target.key != key) {
                    return CjguiGeneratedUiDecoded(false, "property_key_mismatch:${index}", None)
                }
                let names = seenProperties[depth][targetIndex]
                if (names.contains(name)) {
                    return CjguiGeneratedUiDecoded(false, "duplicate_property:${index}", None)
                }
                if (names.size >= CJGUI_GENERATED_UI_DECODE_MAX_PROPERTIES_PER_NODE) {
                    return CjguiGeneratedUiDecoded(false, "property_budget_exceeded:${index}", None)
                }
                // Values may contain spaces: take everything after the fourth
                // space (PROPERTY depth key name value...).
                var spacesSeen = 0
                var scan: Int64 = 0
                var rawValue = ""
                while (scan < line.size) {
                    if (line[scan] == 32) {
                        spacesSeen += 1
                        if (spacesSeen == 4) {
                            rawValue = line[scan + 1..line.size]
                            break
                        }
                    }
                    scan += 1
                }
                // The empty string rides the one-line protocol as an explicit
                // token (the transport rejects an empty field) and a leading
                // backslash is escaped, so `\e` decodes back to "". A value that
                // would still begin or end with a space cannot be framed
                // unambiguously, so it is refused instead of silently trimmed.
                let value = CjguiGeneratedUiEncoding.decodePropertyValue(rawValue)
                if (value.size > 0 && (value[0] == 32 || value[value.size - 1] == 32)) {
                    return CjguiGeneratedUiDecoded(false, "property_value_edge_space:${index}", None)
                }
                if (value.size > CJGUI_GENERATED_UI_DECODE_MAX_STRING_LENGTH) {
                    return CjguiGeneratedUiDecoded(false, "string_budget_exceeded:${index}", None)
                }
                names.add(name)
                target.properties.add(name, value)
            } else {
                return CjguiGeneratedUiDecoded(false, "unknown_line:${index}", None)
            }
            index += 1
        }
        if (!endSeen) {
            return CjguiGeneratedUiDecoded(false, "missing_end", None)
        }
        if (compositionPayloads.size > 0 && root.isNone()) {
            // A definition without its instances is a legal DECLARATION-ONLY
            // candidate? No: this channel always carries a structure. Refusing
            // keeps the payload's two halves tied together.
            return CjguiGeneratedUiDecoded(false, "composition_without_structure", None)
        }
        return CjguiGeneratedUiDecoded(true, "", root, definitions: compositionPayloads,
            removals: composition.removals)
    }
}

// --- observation seam (package B3/B4) --------------------------------------
// A single atomic generated-UI snapshot and a lightweight change cursor. The
// versions below are the tracker's INTERNAL comparison sources; an external
// reader only ever passes `stream_epoch + cursor`, so "the draft changed while
// the structure stayed the same" and "the scene was resized" both produce a
// cursor instead of being invisible behind one structure version.

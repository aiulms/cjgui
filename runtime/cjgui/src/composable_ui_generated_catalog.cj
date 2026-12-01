package cjgui

import std.collection.*
import cjgui_shared_operation_core.*

/// Typed capability catalog. The application registers what generated
/// structures may use; the query result is what an external client reads
/// before submitting a candidate.
public class CjguiGeneratedUiCapabilityCatalog {
    private let components: ArrayList<CjguiGeneratedUiComponentSpec>
    private let actions: ArrayList<CjguiGeneratedUiActionSpec>
    private let actionCommands = ArrayList<CjguiGeneratedUiActionCommandOption>()
    private let fields: ArrayList<CjguiGeneratedUiFieldSpec>
    // Choice-option declarations, one list per choice field. The select, the
    // radio group and the segmented bar all consume this same list, and the
    // discovery text publishes it verbatim.
    private let choiceOptions: HashMap<String, ArrayList<CjguiSelectOption>>
    // A live option source for a field whose application can change its
    // options at runtime. The snapshot above stays as the registration
    // declaration; discovery and validation read the CURRENT source, so a
    // disabled/removed option cannot be published from a stale copy.
    private let choiceOptionBindings: HashMap<String, CjguiSelectFieldBinding>
    // Delivery evidence is app-declared and deliberately separate from the
    // registration support facts: a registered component is available to
    // admission, but it is not "verified on this backend" until a real
    // consumer run publishes that evidence.
    private let deliveryEvidenceDeclarations: ArrayList<CjguiGeneratedUiDeliveryEvidence>
    // App-declared reduced/unavailable capabilities. `available` is never
    // declarable: it is derived from the registration tables that admission
    // reads. A declared state that contradicts those tables is refused.
    private let declaredSupportFacts: ArrayList<CjguiGeneratedUiSupportFact>
    // Application composites: the declared kind/elements and the compiled
    // factory. Both are registered together, so a kind that claims the COMPOSITE
    // presentation can never exist without a real implementation.
    private let composites: ArrayList<CjguiCompositeComponentSpec>
    private let compositeFactories: ArrayList<CjguiCompositeComponentFactory>
    // Candidate-scoped overlay for RUNTIME composition definitions. Staged
    // definitions are visible to validation and rendering while a structure
    // candidate is pending, but the accepted catalog is only changed by
    // commitStagedComposites(). A rejected candidate discards the overlay, so
    // the old definition and every accepted instance keep working.
    private let stagedComponents: ArrayList<CjguiGeneratedUiComponentSpec>
    private let stagedComposites: ArrayList<CjguiCompositeComponentSpec>
    private let stagedCompositeFactories: ArrayList<CjguiCompositeComponentFactory>
    // Explicit deletions travel in the SAME candidate as the update they
    // accompany. They are applied to the accepted directory only at commit.
    private let stagedCompositionRemovals: ArrayList<String>
    // Accepted RUNTIME definitions, published in the SAME atomic structure
    // snapshot as the instances expanded from them. A compiled application
    // composite has no runtime definition payload and is not listed here.
    private let acceptedCompositionDefinitions: ArrayList<CjguiRuntimeCompositionDefinition>
    // Application image resources: ONE declaration per logical key, published
    // through the same capability text the external caller already reads.
    private let imageResources: ArrayList<CjguiGeneratedUiImageResourceSpec>
    private let fontResources: ArrayList<CjguiFontResourceReference>
    // Raster each published `(key, version)` identity has already denoted. ONE
    // published identity must keep denoting ONE resolved resource: replacing the
    // actual description behind it would let an accepted instance (still holding
    // the old path) and a freshly resolved candidate share a public identity
    // while resolving to different files. A content change therefore requires a
    // NEW version, while a metadata-only change is legal on the same version.
    // This is an identity guard, not a history ledger: it is bounded, the oldest
    // entries are dropped past the cap, and the current declaration stays the
    // authoritative check.
    private let imageContentIdentities: HashMap<String, String>
    private let imageContentIdentityOrder: ArrayList<String>
    // App-owned motion declarations accepted by this catalog. The window's
    // built-in interaction rule is separate; generated candidates may only name
    // rules this application registered here.
    private let motionRuleRegistryValue: CjguiGeneratedMotionRegistry
    // Application-visible named styles. ONE definition feeds handwritten helpers,
    // generated nodes and registered composites through the same resolution, and
    // the capability text publishes it beside the kinds/properties.
    private let namedStyleCatalog: CjguiComposableUiNamedStyleCatalog
    // Window appearance changes affect the host window rather than a generated
    // node. Each application must explicitly opt its generated directory in
    // before the root-only declaration is discoverable or accepted.
    private var windowBackgroundEnabledValue: Bool = false
    public let maxDepth: Int64
    public let maxNodes: Int64
    public let maxPropertiesPerNode: Int64
    public let maxStringLength: Int64

    public init(maxDepth!: Int64 = 12, maxNodes!: Int64 = 512, maxPropertiesPerNode!: Int64 = 8,
        maxStringLength!: Int64 = 256) {
        this.components = ArrayList<CjguiGeneratedUiComponentSpec>()
        this.actions = ArrayList<CjguiGeneratedUiActionSpec>()
        this.fields = ArrayList<CjguiGeneratedUiFieldSpec>()
        this.choiceOptions = HashMap<String, ArrayList<CjguiSelectOption>>()
        this.choiceOptionBindings = HashMap<String, CjguiSelectFieldBinding>()
        this.deliveryEvidenceDeclarations = ArrayList<CjguiGeneratedUiDeliveryEvidence>()
        this.declaredSupportFacts = ArrayList<CjguiGeneratedUiSupportFact>()
        this.composites = ArrayList<CjguiCompositeComponentSpec>()
        this.compositeFactories = ArrayList<CjguiCompositeComponentFactory>()
        this.stagedComponents = ArrayList<CjguiGeneratedUiComponentSpec>()
        this.stagedComposites = ArrayList<CjguiCompositeComponentSpec>()
        this.stagedCompositeFactories = ArrayList<CjguiCompositeComponentFactory>()
        this.stagedCompositionRemovals = ArrayList<String>()
        this.acceptedCompositionDefinitions = ArrayList<CjguiRuntimeCompositionDefinition>()
        this.imageResources = ArrayList<CjguiGeneratedUiImageResourceSpec>()
        this.fontResources = ArrayList<CjguiFontResourceReference>()
        this.imageContentIdentities = HashMap<String, String>()
        this.liveImageIdentities = HashMap<String, Int64>()
        this.imageContentIdentityOrder = ArrayList<String>()
        this.motionRuleRegistryValue = CjguiGeneratedMotionRegistry()
        this.namedStyleCatalog = CjguiComposableUiNamedStyleCatalog()
        this.lastRegistrationIssue = ""
        this.maxDepth = maxDepth
        // The declared node bound can never exceed what the framework can
        // actually mount: one component instance per node, capped by the
        // per-controller registry. Reporting a larger bound would advertise a
        // structure size that can only fail later.
        this.maxNodes = if (maxNodes > CJGUI_GENERATED_UI_COMPONENT_INSTANCE_CAPACITY) {
            CJGUI_GENERATED_UI_COMPONENT_INSTANCE_CAPACITY
        } else {
            maxNodes
        }
        this.maxPropertiesPerNode = maxPropertiesPerNode
        this.maxStringLength = maxStringLength
    }

    /// Registers one component kind. A kind whose presentation is not
    /// implemented, or whose declared layout properties do not map onto a real
    /// layout attribute, is rejected here - registration itself is the
    /// guarantee that a generated node can actually be presented.
    public func registerComponent(spec: CjguiGeneratedUiComponentSpec): Bool {
        if (spec.kind.size == 0 || !spec.isImplemented()) {
            lastRegistrationIssue = "component_presentation_not_implemented:${spec.kind}"
            return false
        }
        if (let Some(_) <- componentFor(spec.kind)) {
            lastRegistrationIssue = "duplicate_component_kind:${spec.kind}"
            return false
        }
        if (!spec.allowsChildren && spec.childLimit > 0) {
            lastRegistrationIssue = "child_limit_without_children:${spec.kind}"
            return false
        }
        for (property in spec.properties) {
            if (property.valueType != "STRING" && property.valueType != "INTEGER" && property.valueType != "BOOLEAN") {
                lastRegistrationIssue = "unknown_property_type:${spec.kind}:${property.name}"
                return false
            }
            if (!CjguiGeneratedUiPresentation.isPropertyImplemented(spec.presentation, property.name, property.valueType)) {
                lastRegistrationIssue = "property_not_implemented:${spec.kind}:${property.name}"
                return false
            }
        }
        components.add(spec)
        lastRegistrationIssue = ""
        return true
    }

    /// Registers one rule the application's generated descriptions may use.
    /// It shares the framework tween value contract with handwritten motion but
    /// remains scoped to this catalog/application.
    public func registerMotionRule(rule: CjguiGeneratedMotionRule): Bool {
        let accepted = motionRuleRegistryValue.registerRule(rule)
        lastRegistrationIssue = if (accepted) {
            ""
        } else {
            motionRuleRegistryValue.lastIssue()
        }
        return accepted
    }

    /// Explicitly publishes and enables the generated root `windowBackground`
    /// declaration for this application. The default remains disabled.
    public func enableWindowBackground(): Unit {
        windowBackgroundEnabledValue = true
    }

    public func windowBackgroundEnabled(): Bool {
        return windowBackgroundEnabledValue
    }

    public func motionRuleRegistry(): CjguiGeneratedMotionRegistry {
        return motionRuleRegistryValue
    }

    public func registerAction(spec: CjguiGeneratedUiActionSpec): Bool {
        if (spec.name.size == 0) {
            lastRegistrationIssue = "empty_action_name"
            return false
        }
        if (let Some(_) <- actionFor(spec.name)) {
            lastRegistrationIssue = "duplicate_action:${spec.name}"
            return false
        }
        actions.add(spec)
        lastRegistrationIssue = ""
        return true
    }

    /// Experimental (additive_only). Register once after the business action.
    /// Chord conflicts between mounted declarations are decided by the window
    /// in its candidate transaction, alongside the application's other commands.
    public func registerActionCommandOption(option: CjguiGeneratedUiActionCommandOption): Bool {
        if (!CjguiComposableUiNamedStyleCatalog.isValidName(option.id) || option.id.size > maxStringLength ||
            !cjguiGeneratedUiDiscoveryTextIsValid(option.displayName, maxStringLength) ||
            (!option.focusScopeId.isEmpty() && !cjguiGeneratedUiDiscoveryTextIsValid(option.focusScopeId, maxStringLength)) ||
            !option.shortcut.isValid() ||
            (!option.shortcut.usesCommand && option.focusScopeId.isEmpty())) {
            lastRegistrationIssue = "invalid_action_command_option"
            return false
        }
        if (actionFor(option.actionName).isNone()) {
            lastRegistrationIssue = "action_command_action_not_registered"
            return false
        }
        if (actionCommandOptionFor(option.id).isSome()) {
            lastRegistrationIssue = "duplicate_action_command_option"
            return false
        }
        actionCommands.add(option)
        lastRegistrationIssue = ""
        return true
    }

    func actionCommandOptions(): ArrayList<CjguiGeneratedUiActionCommandOption> {
        return ArrayList<CjguiGeneratedUiActionCommandOption>(actionCommands)
    }

    func hasActionCommandOptions(): Bool { return actionCommands.size > 0 }

    func actionCommandOptionFor(id: String): ?CjguiGeneratedUiActionCommandOption {
        for (option in actionCommands) {
            if (option.id == id) { return Some(option) }
        }
        return None
    }

    /// Registers one application field from its derived definition. Callers
    /// build these from their existing form binding
    /// (CjguiGeneratedUiFieldSpec.fromFormBinding), so there is exactly one
    /// authored field list.
    public func registerField(spec: CjguiGeneratedUiFieldSpec): Bool {
        let existing = fieldFor(spec.fieldId)
        if (let Some(_) <- existing) {
            lastRegistrationIssue = "duplicate_field:${spec.fieldId}"
            return false
        }
        if (spec.resourceId <= 0) {
            lastRegistrationIssue = "field_without_resource:${spec.fieldId}"
            return false
        }
        fields.add(spec)
        lastRegistrationIssue = ""
        return true
    }

    private static let imageContentIdentityLimit: Int64 = 256

    private static func imageContentIdentityKey(key: String, version: Int64): String {
        return "${key}\u{1f}${version}"
    }

    /// How many live ACCEPTED/candidate bindings still reference one identity.
    /// The recorded raster may only be forgotten when this reaches zero.
    private var liveImageIdentities: HashMap<String, Int64>

    /// Declares that one accepted/candidate binding holds this published identity.
    /// A live identity occupies its slot, so eviction can only drop records no
    /// holder references any more.
    public func retainImageIdentity(key: String, version: Int64): Unit {
        let identity = CjguiGeneratedUiCapabilityCatalog.imageContentIdentityKey(key, version)
        let current = match (liveImageIdentities.get(identity)) {
            case Some(value) => value
            case None => 0
        }
        liveImageIdentities.add(identity, current + 1)
        if (!imageContentIdentities.contains(identity)) {
            // Occupies a slot even before the raster is known, so the bounded
            // table reflects real references.
            imageContentIdentities.add(identity, "")
            imageContentIdentityOrder.add(identity)
        }
    }

    public func releaseImageIdentity(key: String, version: Int64): Unit {
        let identity = CjguiGeneratedUiCapabilityCatalog.imageContentIdentityKey(key, version)
        let current = match (liveImageIdentities.get(identity)) {
            case Some(value) => value
            case None => 0
        }
        if (current <= 1) {
            let _ = liveImageIdentities.remove(identity)
        } else {
            liveImageIdentities.add(identity, current - 1)
        }
    }

    private func imageIdentityIsLive(identity: String): Bool {
        return match (liveImageIdentities.get(identity)) {
            case Some(value) => value > 0
            case None => false
        }
    }

    /// How many published identities the accepted/candidate bindings still hold.
    /// Observation only: no raster path or native handle is exposed.
    public func liveImageIdentityCount(): Int64 {
        var count: Int64 = 0
        for ((_, held) in liveImageIdentities) {
            if (held > 0) {
                count += 1
            }
        }
        return count
    }

    /// The total number of holds. One accepted binding owns exactly one hold, so
    /// repeated successful commits of the same identity must not grow this.
    public func liveImageIdentityHoldCount(): Int64 {
        var total: Int64 = 0
        for ((_, held) in liveImageIdentities) {
            if (held > 0) {
                total += held
            }
        }
        return total
    }

    /// Admits the raster a published identity denotes, or reports the conflict.
    /// A recorded identity may only be reused with the SAME raster: a removal
    /// does not lift this, because an accepted instance can still hold the
    /// retired identity, so re-registering the same version under another file
    /// would make the public identity mean two different things.
    /// Reasons this admission can refuse: "" (accepted),
    /// `image_resource_content_identity_conflict` (the same published identity
    /// already means another raster) or `image_resource_identity_capacity` (every
    /// slot is held by a live reference and nothing may be forgotten).
    private func admitImageContentIdentityReason(key: String, version: Int64, rasterPath: String): String {
        // The current directory is authoritative and does not depend on the
        // bounded history table: a declared key/version already means the raster
        // it was declared with, so reclaiming its history slot can never let the
        // same published identity be re-pointed at another file.
        for (declared in imageResources) {
            if (declared.key == key && declared.version == version) {
                return if (declared.rasterPath == rasterPath) {
                    ""
                } else {
                    "image_resource_content_identity_conflict"
                }
            }
        }
        let identity = CjguiGeneratedUiCapabilityCatalog.imageContentIdentityKey(key, version)
        if (let Some(existing) <- imageContentIdentities.get(identity)) {
            if (existing.size == 0) {
                // A live reference occupies the slot before a raster is known.
                imageContentIdentities.add(identity, rasterPath)
                return ""
            }
            return if (existing == rasterPath) {
                ""
            } else {
                "image_resource_content_identity_conflict"
            }
        }
        if (imageContentIdentityOrder.size >= CjguiGeneratedUiCapabilityCatalog.imageContentIdentityLimit) {
            // Drop the oldest record that NO accepted/candidate binding holds.
            var index = 0
            var evicted: Option<String> = None
            while (index < imageContentIdentityOrder.size) {
                let candidate = imageContentIdentityOrder[index]
                if (!imageIdentityIsLive(candidate)) {
                    evicted = Some(candidate)
                    let _ = imageContentIdentityOrder.remove(at: index)
                    break
                }
                index += 1
            }
            if (let Some(evictedIdentity) <- evicted) {
                let _ = imageContentIdentities.remove(evictedIdentity)
            } else {
                return "image_resource_identity_capacity"
            }
        }
        imageContentIdentities.add(identity, rasterPath)
        imageContentIdentityOrder.add(identity)
        return ""
    }

    /// The recorded raster of one published identity, or "" when it is unknown
    /// (never admitted / already reclaimed).
    public func imageContentIdentityRasterFor(key: String, version: Int64): String {
        // The current directory answers first: its declaration is authoritative
        // even when the bounded history slot was reclaimed.
        for (declared in imageResources) {
            if (declared.key == key && declared.version == version) {
                return declared.rasterPath
            }
        }
        let identity = CjguiGeneratedUiCapabilityCatalog.imageContentIdentityKey(key, version)
        return match (imageContentIdentities.get(identity)) {
            case Some(value) => value
            case None => ""
        }
    }

    /// Registers ONE application image resource. The declaration is the only
    /// place a raster path exists: an external candidate names the logical key
    /// and version, never a file. A duplicate key, an unsupported type, a
    /// non-positive version or an empty name/path is rejected at registration.
    public func registerImageResource(spec: CjguiGeneratedUiImageResourceSpec): Bool {
        lastRegistrationIssue = ""
        if (!spec.isValid()) {
            lastRegistrationIssue = "image_resource_declaration_invalid:${spec.key}"
            return false
        }
        for (existing in imageResources) {
            if (existing.key == spec.key) {
                lastRegistrationIssue = "duplicate_image_resource_key:${spec.key}"
                return false
            }
        }
        let identityReason = admitImageContentIdentityReason(spec.key, spec.version, spec.rasterPath)
        if (identityReason.size > 0) {
            lastRegistrationIssue = identityReason
            return false
        }
        imageResources.add(spec)
        return true
    }

    /// Replaces the declaration of an ALREADY registered key (for example a new
    /// version hosting a different raster). The identity stays the same logical
    /// resource; the version is part of the declaration, so a caller that still
    /// references the old version stops resolving. Declaring a version the key
    /// never had is an error, not an implicit registration. The SAME version may
    /// not be re-pointed at another raster: that would change what an accepted
    /// instance's published identity means. A metadata (name) change is legal on
    /// the same version.
    public func updateImageResource(spec: CjguiGeneratedUiImageResourceSpec): Bool {
        lastRegistrationIssue = ""
        if (!spec.isValid()) {
            lastRegistrationIssue = "image_resource_declaration_invalid:${spec.key}"
            return false
        }
        var index: Int64 = 0
        while (index < imageResources.size) {
            if (imageResources[index].key == spec.key) {
                let identityReason = admitImageContentIdentityReason(spec.key, spec.version, spec.rasterPath)
                if (identityReason.size > 0) {
                    lastRegistrationIssue = identityReason
                    return false
                }
                imageResources[index] = spec
                return true
            }
            index += 1
        }
        lastRegistrationIssue = "image_resource_not_registered:${spec.key}"
        return false
    }

    /// Removes a declaration. Any accepted reference to it stops resolving; the
    /// resource revision moves so observers are told the reference set changed.
    public func removeImageResource(key: String): Bool {
        lastRegistrationIssue = ""
        var index: Int64 = 0
        while (index < imageResources.size) {
            if (imageResources[index].key == key) {
                let _ = imageResources.remove(at: index)
                return true
            }
            index += 1
        }
        lastRegistrationIssue = "image_resource_not_registered:${key}"
        return false
    }

    /// Strict resolution: the key must be registered AND the declared version
    /// must equal the registered one. A newer/older version is not silently
    /// served by the closest resource.
    public func imageResourceFor(key: String, version: Int64): ?CjguiGeneratedUiImageResourceSpec {
        for (spec in imageResources) {
            if (spec.key == key && spec.version == version) {
                return Some(spec)
            }
        }
        return None
    }

    public func imageResourceSpecs(): ArrayList<CjguiGeneratedUiImageResourceSpec> {
        let specs = ArrayList<CjguiGeneratedUiImageResourceSpec>()
        for (spec in imageResources) {
            specs.add(spec)
        }
        return specs
    }

    /// Whether ANY version of the key is registered (used only to distinguish
    /// "unknown resource" from "wrong version" in the public rejection).
    public func imageResourceKeyRegistered(key: String): Bool {
        for (spec in imageResources) {
            if (spec.key == key) {
                return true
            }
        }
        return false
    }

    public func imageResourceNames(): ArrayList<String> {
        let names = ArrayList<String>()
        for (spec in imageResources) {
            names.add(spec.key)
        }
        return names
    }

    /// The application's named-style registry. The same object is consumed by the
    /// application's handwritten helpers and by the generated resolution below.
    /// Publish the SAME application font reference; this catalog never opens a
    /// font path or owns another registration. A new version replaces discovery,
    /// while accepted generated structures keep their resolved binding snapshot.
    public func registerFontResource(reference: CjguiFontResourceReference): Bool {
        lastRegistrationIssue = ""
        if (!reference.isRegistered()) { lastRegistrationIssue = "font_resource_withdrawn"; return false }
        var index = 0
        while (index < fontResources.size) {
            let old = fontResources[index]
            if (old.key == reference.key) {
                if (reference.version < old.version || (reference.version == old.version &&
                    reference.fontFamily != old.fontFamily)) {
                    lastRegistrationIssue = "font_resource_identity_conflict"; return false
                }
                fontResources[index] = reference
                return true
            }
            index += 1
        }
        if (fontResources.size >= 128) { lastRegistrationIssue = "font_resource_capacity"; return false }
        fontResources.add(reference); return true
    }
    public func fontResourceFor(key: String, version: Int64): ?CjguiFontResourceReference {
        for (reference in fontResources) {
            if (reference.key == key && reference.version == version && reference.isRegistered()) { return Some(reference) }
        }
        return None
    }
    public func fontResourceSpecs(): ArrayList<CjguiFontResourceReference> {
        return ArrayList<CjguiFontResourceReference>(fontResources)
    }

    public func namedStyles(): CjguiComposableUiNamedStyleCatalog {
        return namedStyleCatalog
    }

    /// Fingerprint of the registered resource declarations (key, type, version,
    /// NAME and path). A declaration change moves it, so public discovery and
    /// observation can report that references may have been withdrawn - including
    /// a metadata-only name change, which does not need a new image version but
    /// must still invalidate what was published. Register, update and remove all
    /// feed this one source.
    public func imageResourceRevision(): Int64 {
        var hash: Int64 = 17
        for (spec in imageResources) {
            hash = (hash * 131 + spec.version) % 2147483647
            for (byte in spec.key.toArray()) {
                hash = (hash * 131 + Int64(byte)) % 2147483647
            }
            for (byte in spec.contentType.toArray()) {
                hash = (hash * 131 + Int64(byte)) % 2147483647
            }
            for (byte in spec.name.toArray()) {
                hash = (hash * 131 + Int64(byte)) % 2147483647
            }
            for (byte in spec.rasterPath.toArray()) {
                hash = (hash * 131 + Int64(byte)) % 2147483647
            }
        }
        return hash
    }

    /// Registers several derived field definitions at once (one definition per
    /// application form binding).
    public func registerFields(specs: ArrayList<CjguiGeneratedUiFieldSpec>): Bool {
        for (spec in specs) {
            if (!registerField(spec)) {
                return false
            }
        }
        return true
    }

    /// ONE choice-option declaration per choice field. The three choice
    /// presentations (select, radio group, segmented) consume the same list,
    /// and the public discovery text publishes it so an external client can
    /// build any presentation without asking the application a second time.
    public func registerChoiceOptions(fieldId: String, options: ArrayList<CjguiSelectOption>): Bool {
        var known = false
        for (field in fields) {
            if (field.fieldId == fieldId) { known = true }
        }
        if (!known) {
            lastRegistrationIssue = "unknown_field:${fieldId}"
            return false
        }
        if (let Some(_) <- choiceOptionsFor(fieldId)) {
            lastRegistrationIssue = "duplicate_choice_options:${fieldId}"
            return false
        }
        let keys = HashSet<String>()
        let values = HashSet<String>()
        for (option in options) {
            if (option.key.size == 0 || option.label.size == 0 || option.value.size == 0) {
                lastRegistrationIssue = "choice_option_identity_required:${fieldId}"
                return false
            }
            if (!keys.add(option.key)) {
                lastRegistrationIssue = "choice_duplicate_key:${fieldId}:${option.key}"
                return false
            }
            if (!values.add(option.value)) {
                lastRegistrationIssue = "choice_duplicate_value:${fieldId}:${option.value}"
                return false
            }
        }
        choiceOptions.add(fieldId, ArrayList<CjguiSelectOption>(options))
        lastRegistrationIssue = ""
        return true
    }

    /// Binds a LIVE option source to its field. Discovery, validation and every
    /// presentation then resolve the CURRENT options; the registration snapshot
    /// below is only the initial declaration. The binding's own updateOptions
    /// enforces bounded identity and leaves the old list on refusal, so the
    /// catalog never needs a second option state machine.
    public func bindChoiceOptions(fieldId: String, binding: CjguiSelectFieldBinding): Bool {
        var known = false
        for (field in fields) {
            if (field.fieldId == fieldId) { known = true }
        }
        if (!known) {
            lastRegistrationIssue = "unknown_field:${fieldId}"
            return false
        }
        choiceOptionBindings.add(fieldId, binding)
        lastRegistrationIssue = ""
        return true
    }

    public func choiceOptionsFor(fieldId: String): ?ArrayList<CjguiSelectOption> {
        if (let Some(binding) <- choiceOptionBindings.get(fieldId)) {
            return Some(binding.options())
        }
        return match (choiceOptions.get(fieldId)) {
            case Some(value) => Some(ArrayList<CjguiSelectOption>(value))
            case None => None
        }
    }

    public func choiceFieldIds(): ArrayList<String> {
        let result = ArrayList<String>()
        for (field in fields) {
            if (choiceOptions.contains(field.fieldId) || choiceOptionBindings.contains(field.fieldId)) {
                result.add(field.fieldId)
            }
        }
        return result
    }

    private var lastRegistrationIssue: String = ""

    /// Registers an application composite kind together with its compiled
    /// implementation. The kind is validated against the SAME rules a built-in
    /// kind obeys (no override of a built-in kind, no duplicate, known property
    /// value types, real field/action references, budgets within the catalog's),
    /// and the derived component spec uses the COMPOSITE presentation. Because
    /// spec and factory are stored atomically, a kind can never be registered
    /// with the composite presentation but no real implementation.
    public func registerComposite(spec: CjguiCompositeComponentSpec, factory: CjguiCompositeComponentFactory): Bool {
        lastRegistrationIssue = ""
        if (spec.kind.size == 0) {
            lastRegistrationIssue = "empty_component_kind"
            return false
        }
        if (CjguiGeneratedUiPresentation.forBuiltInKind(spec.kind).size > 0) {
            lastRegistrationIssue = "built_in_kind_not_overridable:${spec.kind}"
            return false
        }
        if (let Some(_) <- componentFor(spec.kind)) {
            lastRegistrationIssue = "duplicate_component_kind:${spec.kind}"
            return false
        }
        if (spec.elements.size == 0) {
            lastRegistrationIssue = "composite_has_no_elements:${spec.kind}"
            return false
        }
        if (spec.expandedNodeLimit <= 0 || spec.expandedNodeLimit > maxNodes) {
            lastRegistrationIssue = "composite_expanded_node_limit:${spec.kind}"
            return false
        }
        if (spec.expandedDepthLimit <= 0 || spec.expandedDepthLimit > maxDepth) {
            lastRegistrationIssue = "composite_expanded_depth_limit:${spec.kind}"
            return false
        }
        // Element keys are the scoped identities: unique within the kind, and
        // every declared parent must itself be an element.
        let elementKeys = HashSet<String>()
        for (element in spec.elements) {
            if (element.elementKey.size == 0 || elementKeys.contains(element.elementKey)) {
                lastRegistrationIssue = "composite_duplicate_element_key:${spec.kind}:${element.elementKey}"
                return false
            }
            elementKeys.add(element.elementKey)
        }
        for (element in spec.elements) {
            if (!element.parentKey.isEmpty() && !elementKeys.contains(element.parentKey)) {
                lastRegistrationIssue = "composite_unknown_parent:${spec.kind}:${element.elementKey}"
                return false
            }
            validateCompositeElement(spec, element)
            if (!lastRegistrationIssue.isEmpty()) {
                return false
            }
        }
        // Property value types must be real, and a declared property nothing can
        // consume is rejected exactly like a built-in property that no
        // presentation reads.
        for (property in spec.properties) {
            if (property.valueType != "STRING" && property.valueType != "INTEGER" && property.valueType != "BOOLEAN") {
                lastRegistrationIssue = "unknown_property_type:${spec.kind}:${property.name}"
                return false
            }
        }
        let derived = CjguiGeneratedUiComponentSpec(spec.kind, spec.properties, spec.allowsChildren,
            childLimit: spec.childLimit, presentation: CJGUI_GENERATED_PRESENTATION_COMPOSITE)
        if (!registerComponent(derived)) {
            return false
        }
        composites.add(spec)
        compositeFactories.add(factory)
        return true
    }

    private func validateCompositeElement(spec: CjguiCompositeComponentSpec, element: CjguiCompositeElementSpec): Unit {
        let role = element.role
        if (role == CJGUI_COMPOSITE_ELEMENT_CONTAINER) {
            if (!element.fieldId.isEmpty() || !element.actionName.isEmpty()) {
                lastRegistrationIssue = "composite_container_binding:${spec.kind}:${element.elementKey}"
                return
            }
            if (!element.argumentName.isEmpty()) {
                lastRegistrationIssue = "composite_container_argument:${spec.kind}:${element.elementKey}"
            }
            return
        }
        if (role == CJGUI_COMPOSITE_ELEMENT_FIELD || role == CJGUI_COMPOSITE_ELEMENT_PRESET) {
            if (element.fieldId.isEmpty()) {
                lastRegistrationIssue = "composite_field_required:${spec.kind}:${element.elementKey}"
                return
            }
            if (let None <- fieldFor(element.fieldId)) {
                lastRegistrationIssue = "unknown_field:${spec.kind}:${element.fieldId}"
                return
            }
            let field = match (fieldFor(element.fieldId)) {
                case Some(value) => value
                case None => CjguiGeneratedUiFieldSpec("", "", "", -1)
            }
            if (!field.isWritable()) {
                lastRegistrationIssue = "composite_field_has_no_writer:${spec.kind}:${element.fieldId}"
                return
            }
            if (role == CJGUI_COMPOSITE_ELEMENT_PRESET && element.presetValue.size == 0) {
                lastRegistrationIssue = "composite_preset_value_required:${spec.kind}:${element.elementKey}"
                return
            }
            if (element.argumentName.isEmpty()) {
                // Without the writer's argument the framework could only hand the
                // consumer a writer name, and every consumer would guess the
                // argument again. The application declares it once, here.
                lastRegistrationIssue = "composite_field_argument_required:${spec.kind}:${element.elementKey}"
                return
            }
            // When the FIELD itself declares the argument its writer takes, the
            // element must use that same argument: otherwise the framework would
            // hand the consumer an argument the owner's operation does not accept,
            // which is exactly the drift the single definition exists to prevent.
            if (field.argumentName.size > 0 && element.argumentName != field.argumentName) {
                lastRegistrationIssue = "composite_element_argument_mismatch:${spec.kind}:${element.elementKey}"
                return
            }
            if (!element.actionName.isEmpty()) {
                lastRegistrationIssue = "composite_field_element_action:${spec.kind}:${element.elementKey}"
            }
            return
        }
        if (role == CJGUI_COMPOSITE_ELEMENT_ACTION) {
            if (element.actionName.isEmpty()) {
                lastRegistrationIssue = "composite_action_required:${spec.kind}:${element.elementKey}"
                return
            }
            if (let None <- actionFor(element.actionName)) {
                lastRegistrationIssue = "unknown_action:${spec.kind}:${element.actionName}"
                return
            }
            if (!element.fieldId.isEmpty()) {
                lastRegistrationIssue = "composite_action_element_field:${spec.kind}:${element.elementKey}"
                return
            }
            if (!element.argumentName.isEmpty()) {
                // An action owns its declared parameters; a composite action
                // element does not bind a field argument.
                lastRegistrationIssue = "composite_action_argument:${spec.kind}:${element.elementKey}"
            }
            return
        }
        if (role == CJGUI_COMPOSITE_ELEMENT_PROJECTION) {
            // A projection presents ONE owner fact and never writes, so it must
            // carry a readable source, must name the fact's owner object, and must
            // not smuggle a writer, argument or preset through the declaration.
            if (element.source.isEmpty()) {
                lastRegistrationIssue = "composite_projection_source_required:${spec.kind}:${element.elementKey}"
                return
            }
            if (!element.argumentName.isEmpty() || !element.presetValue.isEmpty()) {
                lastRegistrationIssue = "composite_projection_is_read_only:${spec.kind}:${element.elementKey}"
                return
            }
            if (element.source == CJGUI_COMPOSITE_PROJECTION_FIELD_ERROR || element.source ==
                CJGUI_COMPOSITE_PROJECTION_FIELD_REASON) {
                if (element.fieldId.isEmpty()) {
                    lastRegistrationIssue = "composite_projection_field_required:${spec.kind}:${element.elementKey}"
                    return
                }
                if (let None <- fieldFor(element.fieldId)) {
                    lastRegistrationIssue = "unknown_field:${spec.kind}:${element.fieldId}"
                    return
                }
                if (!element.actionName.isEmpty()) {
                    lastRegistrationIssue = "composite_projection_field_action:${spec.kind}:${element.elementKey}"
                }
                return
            }
            if (element.source == CJGUI_COMPOSITE_PROJECTION_ACTION_REASON) {
                if (element.actionName.isEmpty()) {
                    lastRegistrationIssue = "composite_projection_action_required:${spec.kind}:${element.elementKey}"
                    return
                }
                if (let None <- actionFor(element.actionName)) {
                    lastRegistrationIssue = "unknown_action:${spec.kind}:${element.actionName}"
                    return
                }
                if (!element.fieldId.isEmpty()) {
                    lastRegistrationIssue = "composite_projection_action_field:${spec.kind}:${element.elementKey}"
                }
                return
            }
            if (element.source == CJGUI_COMPOSITE_PROJECTION_OWNER_STATUS) {
                if (!element.fieldId.isEmpty() || !element.actionName.isEmpty()) {
                    lastRegistrationIssue = "composite_projection_status_binding:${spec.kind}:${element.elementKey}"
                }
                return
            }
            lastRegistrationIssue = "composite_unknown_projection_source:${spec.kind}:${element.source}"
            return
        }
        lastRegistrationIssue = "composite_unknown_role:${spec.kind}:${element.elementKey}"
    }

    public func compositeFor(kind: String): ?CjguiCompositeComponentSpec {
        for (spec in stagedComposites) {
            if (spec.kind == kind) { return Some(spec) }
        }
        for (spec in composites) {
            if (spec.kind == kind) {
                return Some(spec)
            }
        }
        return None
    }

    public func compositeFactoryFor(kind: String): ?CjguiCompositeComponentFactory {
        var stagedIndex: Int64 = 0
        while (stagedIndex < stagedComposites.size) {
            if (stagedComposites[stagedIndex].kind == kind) {
                return Some(stagedCompositeFactories[stagedIndex])
            }
            stagedIndex += 1
        }
        var index: Int64 = 0
        while (index < composites.size) {
            if (composites[index].kind == kind) {
                return Some(compositeFactories[index])
            }
            index += 1
        }
        return None
    }

    /// Stages one runtime definition for the CURRENT candidate. The accepted
    /// catalog is untouched until commitStagedComposites(); the same kind may
    /// be staged more than once (later wins), which is how a definition update
    /// and its affected instances travel in ONE candidate.
    public func stageComposite(spec: CjguiCompositeComponentSpec,
        factory: CjguiCompositeComponentFactory): Bool {
        lastRegistrationIssue = ""
        if (spec.kind.size == 0) {
            lastRegistrationIssue = "empty_component_kind"
            return false
        }
        if (CjguiGeneratedUiPresentation.forBuiltInKind(spec.kind).size > 0) {
            lastRegistrationIssue = "built_in_kind_not_overridable:${spec.kind}"
            return false
        }
        // Replacing a previously ACCEPTED runtime definition is legal only when
        // it already is a composite; a built-in/normal component is never
        // shadowed by a runtime definition.
        if (let Some(existing) <- acceptedComponentFor(spec.kind)) {
            // Replacing a runtime COMPOSITE is the definition-update path; any
            // other registered component keeps its kind.
            if (existing.presentation != CJGUI_GENERATED_PRESENTATION_COMPOSITE) {
                lastRegistrationIssue = "duplicate_component_kind:${spec.kind}"
                return false
            }
        }
        if (spec.elements.size == 0) {
            lastRegistrationIssue = "composite_has_no_elements:${spec.kind}"
            return false
        }
        if (spec.expandedNodeLimit <= 0 || spec.expandedNodeLimit > maxNodes) {
            lastRegistrationIssue = "composite_expanded_node_limit:${spec.kind}"
            return false
        }
        if (spec.expandedDepthLimit <= 0 || spec.expandedDepthLimit > maxDepth) {
            lastRegistrationIssue = "composite_expanded_depth_limit:${spec.kind}"
            return false
        }
        let elementKeys = HashSet<String>()
        for (element in spec.elements) {
            if (element.elementKey.size == 0 || elementKeys.contains(element.elementKey)) {
                lastRegistrationIssue = "composite_duplicate_element_key:${spec.kind}:${element.elementKey}"
                return false
            }
            elementKeys.add(element.elementKey)
        }
        for (element in spec.elements) {
            if (!element.parentKey.isEmpty() && !elementKeys.contains(element.parentKey)) {
                lastRegistrationIssue = "composite_unknown_parent:${spec.kind}:${element.elementKey}"
                return false
            }
            validateCompositeElement(spec, element)
            if (!lastRegistrationIssue.isEmpty()) { return false }
        }
        for (property in spec.properties) {
            if (property.valueType != "STRING" && property.valueType != "INTEGER" &&
                property.valueType != "BOOLEAN") {
                lastRegistrationIssue = "unknown_property_type:${spec.kind}:${property.name}"
                return false
            }
        }
        let derived = CjguiGeneratedUiComponentSpec(spec.kind, spec.properties, spec.allowsChildren,
            childLimit: spec.childLimit, presentation: CJGUI_GENERATED_PRESENTATION_COMPOSITE)
        removeStagedKind(spec.kind)
        stagedComponents.add(derived)
        stagedComposites.add(spec)
        stagedCompositeFactories.add(factory)
        return true
    }

    private func acceptedComponentFor(kind: String): ?CjguiGeneratedUiComponentSpec {
        for (spec in components) { if (spec.kind == kind) { return Some(spec) } }
        return None
    }

    private func removeStagedKind(kind: String): Unit {
        var index: Int64 = 0
        while (index < stagedComposites.size) {
            if (stagedComposites[index].kind == kind) {
                let _ = stagedComposites.remove(at: index)
                let _ = stagedComponents.remove(at: index)
                let _ = stagedCompositeFactories.remove(at: index)
            } else {
                index += 1
            }
        }
    }

    /// Candidate-scoped copy for restore-on-rejection. See
    /// CjguiStagedCompositeSnapshot.
    public func snapshotStagedComposites(): CjguiStagedCompositeSnapshot {
        return CjguiStagedCompositeSnapshot(
            ArrayList<CjguiGeneratedUiComponentSpec>(stagedComponents),
            ArrayList<CjguiCompositeComponentSpec>(stagedComposites),
            ArrayList<CjguiCompositeComponentFactory>(stagedCompositeFactories),
            ArrayList<String>(stagedCompositionRemovals))
    }

    public func restoreStagedComposites(snapshot: CjguiStagedCompositeSnapshot): Unit {
        stagedComponents.clear()
        stagedComposites.clear()
        stagedCompositeFactories.clear()
        stagedCompositionRemovals.clear()
        for (spec in snapshot.components) { stagedComponents.add(spec) }
        for (spec in snapshot.composites) { stagedComposites.add(spec) }
        for (factory in snapshot.factories) { stagedCompositeFactories.add(factory) }
        for (name in snapshot.removals) { stagedCompositionRemovals.add(name) }
    }

    /// Requests deletion of one ACCEPTED runtime definition. Deleting a
    /// compiled application composite, an unknown name or a name already being
    /// defined by the same candidate is refused with a stable reason.
    public func stageCompositionRemoval(name: String): String {
        for (existing in stagedCompositionRemovals) {
            if (existing == name) { return "composition_remove_duplicate:${name}" }
        }
        for (staged in stagedComposites) {
            if (staged.kind == name) { return "composition_remove_and_define:${name}" }
        }
        var isRuntime = false
        for (definition in acceptedCompositionDefinitions) {
            if (definition.name == name) { isRuntime = true }
        }
        if (!isRuntime) { return "composition_remove_unknown:${name}" }
        // §16: a definition that REMAINS in the accepted directory (minus the
        // names already staged for removal) may compose the removed name;
        // deleting it would strand the reference. The instance-structure side
        // is checked by the region (`cjguiCompositionReferences`) when the
        // whole candidate is known; this covers the definition graph.
        for (definition in acceptedCompositionDefinitions) {
            if (definition.name == name) { continue }
            var skip = false
            for (pending in stagedCompositionRemovals) {
                if (pending == definition.name) { skip = true; break }
            }
            if (skip) { continue }
            var stack = ArrayList<CjguiCompositionTemplateNode>()
            stack.add(definition.template)
            while (stack.size > 0) {
                let node = stack.remove(at: stack.size - 1)
                if (node.composeName == name) {
                    return "composition_remove_still_referenced:${name}"
                }
                for (child in node.children) { stack.add(child) }
            }
        }
        stagedCompositionRemovals.add(name)
        return ""
    }

    /// Accepted-only views. Candidate rendering/validation uses the staged
    /// overlay (`componentFor`/`compositeFor`); PUBLIC discovery reads these.
    public func acceptedComponentKinds(): ArrayList<String> {
        let result = ArrayList<String>()
        for (spec in components) { result.add(spec.kind) }
        return result
    }

    public func acceptedRegisteredComponentFor(kind: String): ?CjguiGeneratedUiComponentSpec {
        for (spec in components) {
            if (spec.kind == kind) { return Some(spec) }
        }
        return None
    }

    public func acceptedCompositeKinds(): ArrayList<String> {
        let result = ArrayList<String>()
        for (spec in composites) { result.add(spec.kind) }
        return result
    }

    public func acceptedCompositeFor(kind: String): ?CjguiCompositeComponentSpec {
        for (spec in composites) {
            if (spec.kind == kind) { return Some(spec) }
        }
        return None
    }

    /// The accepted runtime definitions in the SAME format a candidate submits.
    /// Omitted definitions stay here unchanged; an accepted update replaces the
    /// entry and an accepted removal deletes it.
    public func acceptedCompositionPayload(): String {
        let builder = StringBuilder()
        for (definition in acceptedCompositionDefinitions) {
            builder.append(cjguiCompositionDefinitionPayload(definition))
        }
        return builder.toString()
    }

    /// §16: the accepted runtime definitions verbatim, for the candidate-wide
    /// compose-reference graph check. The array is copied so a caller cannot
    /// mutate the accepted directory.
    public func acceptedRuntimeCompositionDefinitions(): ArrayList<CjguiRuntimeCompositionDefinition> {
        return ArrayList<CjguiRuntimeCompositionDefinition>(acceptedCompositionDefinitions)
    }

    public func hasAcceptedComposition(name: String): Bool {
        for (definition in acceptedCompositionDefinitions) {
            if (definition.name == name) { return true }
        }
        return false
    }

    private func removeAcceptedRuntimeKind(kind: String): Unit {
        var index: Int64 = 0
        while (index < composites.size) {
            if (composites[index].kind == kind) {
                let _ = composites.remove(at: index)
                let _ = compositeFactories.remove(at: index)
            } else {
                index += 1
            }
        }
        var componentIndex: Int64 = 0
        while (componentIndex < components.size) {
            if (components[componentIndex].kind == kind) {
                let _ = components.remove(at: componentIndex)
            } else {
                componentIndex += 1
            }
        }
        var definitionIndex: Int64 = 0
        while (definitionIndex < acceptedCompositionDefinitions.size) {
            if (acceptedCompositionDefinitions[definitionIndex].name == kind) {
                let _ = acceptedCompositionDefinitions.remove(at: definitionIndex)
            } else {
                definitionIndex += 1
            }
        }
    }

    private func publishAcceptedDefinition(definition: CjguiRuntimeCompositionDefinition): Unit {
        var index: Int64 = 0
        while (index < acceptedCompositionDefinitions.size) {
            if (acceptedCompositionDefinitions[index].name == definition.name) {
                acceptedCompositionDefinitions[index] = definition
                return
            }
            index += 1
        }
        acceptedCompositionDefinitions.add(definition)
    }

    /// Installs every staged definition and its derived component spec. Called
    /// only in the SAME acceptance step that publishes the candidate structure.
    public func commitStagedComposites(): Unit {
        for (index in 0..stagedComposites.size) {
            let spec = stagedComposites[index]
            let derived = stagedComponents[index]
            let factory = stagedCompositeFactories[index]
            var acceptedIndex: Int64 = 0
            var found = false
            while (acceptedIndex < composites.size) {
                if (composites[acceptedIndex].kind == spec.kind) {
                    composites[acceptedIndex] = spec
                    compositeFactories[acceptedIndex] = factory
                    found = true
                    break
                }
                acceptedIndex += 1
            }
            if (!found) {
                composites.add(spec)
                compositeFactories.add(factory)
            }
            // A runtime definition is published in the SAME commit as its
            // derived component spec, so the atomic snapshot can return the
            // exact template and the accepted instances together.
            match (factory) {
                case runtime: CjguiRuntimeCompositionFactory =>
                    publishAcceptedDefinition(runtime.runtimeDefinition())
                case _ => ()
            }
            var componentIndex: Int64 = 0
            var componentFound = false
            while (componentIndex < components.size) {
                if (components[componentIndex].kind == spec.kind) {
                    components[componentIndex] = derived
                    componentFound = true
                    break
                }
                componentIndex += 1
            }
            if (!componentFound) { components.add(derived) }
        }
        // Deletions are explicit candidate content; they settle with the same
        // acceptance step as the update they travel with.
        for (name in stagedCompositionRemovals) {
            removeAcceptedRuntimeKind(name)
        }
        stagedComponents.clear()
        stagedComposites.clear()
        stagedCompositeFactories.clear()
        stagedCompositionRemovals.clear()
    }

    /// Discards candidate-scoped definitions; the accepted catalog stays as it
    /// was. Safe when nothing is staged.
    public func rollbackStagedComposites(): Unit {
        stagedComponents.clear()
        stagedComposites.clear()
        stagedCompositeFactories.clear()
        stagedCompositionRemovals.clear()
    }

    public func hasStagedComposites(): Bool {
        return stagedComposites.size > 0
    }

    public func stagedCompositeNames(): ArrayList<String> {
        let names = ArrayList<String>()
        for (spec in stagedComposites) { names.add(spec.kind) }
        return names
    }

    /// Declared composite kinds, so an external reader can discover them beside
    /// the built-in component kinds.
    public func compositeKinds(): ArrayList<String> {
        let result = ArrayList<String>()
        let seen = HashSet<String>()
        for (spec in stagedComposites) {
            if (seen.add(spec.kind)) { result.add(spec.kind) }
        }
        for (spec in composites) {
            if (seen.add(spec.kind)) { result.add(spec.kind) }
        }
        return result
    }

    /// Reason text of the most recent rejected registration ("" when the last
    /// registration succeeded).
    public func lastRegistrationRejection(): String {
        return lastRegistrationIssue
    }

    /// The reason the most recent registration call was refused. Empty after a
    /// successful registration. Consumers can report the concrete vocabulary
    /// failure instead of turning it into a generic registration exception.
    public func registrationIssue(): String {
        return lastRegistrationIssue
    }

    public func componentFor(kind: String): ?CjguiGeneratedUiComponentSpec {
        for (spec in stagedComponents) {
            if (spec.kind == kind) { return Some(spec) }
        }
        for (spec in components) {
            if (spec.kind == kind) {
                return Some(spec)
            }
        }
        return None
    }

    public func actionFor(name: String): ?CjguiGeneratedUiActionSpec {
        for (spec in actions) {
            if (spec.name == name) {
                return Some(spec)
            }
        }
        return None
    }

    public func fieldFor(fieldId: String): ?CjguiGeneratedUiFieldSpec {
        for (field in fields) {
            if (field.fieldId == fieldId) {
                return Some(field)
            }
        }
        return None
    }

    public func hasField(fieldId: String): Bool {
        return fieldFor(fieldId).isSome()
    }

    public func componentKinds(): ArrayList<String> {
        let result = ArrayList<String>()
        let seen = HashSet<String>()
        for (spec in stagedComponents) {
            if (seen.add(spec.kind)) { result.add(spec.kind) }
        }
        for (spec in components) {
            if (seen.add(spec.kind)) { result.add(spec.kind) }
        }
        return result
    }

    public func actionNames(): ArrayList<String> {
        let result = ArrayList<String>()
        for (spec in actions) {
            result.add(spec.name)
        }
        return result
    }

    public func fieldIds(): ArrayList<String> {
        let result = ArrayList<String>()
        for (field in fields) {
            result.add(field.fieldId)
        }
        return result
    }

    public func fieldSpecs(): ArrayList<CjguiGeneratedUiFieldSpec> {
        return ArrayList<CjguiGeneratedUiFieldSpec>(fields)
    }

    /// Publishes the app's own delivery evidence for one discovered item
    /// (`backend:<token>`, `component:<kind>`, `command:<id>`, ...). The state
    /// is a closed set; the framework never upgrades it by inference.
    public func declareDeliveryEvidence(item: String, state: String, reason: String): Bool {
        if (!cjguiGeneratedUiDiscoveryTextIsValid(item, CJGUI_GENERATED_UI_EVIDENCE_ITEM_MAX_BYTES) ||
            !cjguiGeneratedUiDiscoveryTextIsValid(reason, CJGUI_GENERATED_UI_EVIDENCE_REASON_MAX_BYTES) ||
            !cjguiGeneratedUiEvidenceStateIsKnown(state)) {
            lastRegistrationIssue = "invalid_delivery_evidence:${item}:${state}"
            return false
        }
        var index: Int64 = 0
        while (index < deliveryEvidenceDeclarations.size) {
            if (deliveryEvidenceDeclarations[index].item == item) {
                deliveryEvidenceDeclarations[index] = CjguiGeneratedUiDeliveryEvidence(item, state, reason)
                lastRegistrationIssue = ""
                return true
            }
            index += 1
        }
        deliveryEvidenceDeclarations.add(CjguiGeneratedUiDeliveryEvidence(item, state, reason))
        lastRegistrationIssue = ""
        return true
    }

    public func deliveryEvidenceFacts(): ArrayList<CjguiGeneratedUiDeliveryEvidence> {
        return ArrayList<CjguiGeneratedUiDeliveryEvidence>(deliveryEvidenceDeclarations)
    }

    private func supportFactKindIsKnown(kind: String): Bool {
        return kind == "component" || kind == "action" || kind == "field" || kind == "composite" ||
            kind == "image_resource" || kind == "font_resource" || kind == "capability"
    }

    /// Admission, not bare registration: a registered component whose
    /// presentation this build cannot build is not "available" on this target.
    private func supportItemRegistered(kind: String, item: String): Bool {
        if (kind == "component") {
            for (spec in components) { if (spec.kind == item && spec.isImplemented()) { return true } }
        } else if (kind == "action") {
            for (spec in actions) { if (spec.name == item) { return true } }
        } else if (kind == "field") {
            for (spec in fields) { if (spec.fieldId == item) { return true } }
        } else if (kind == "composite") {
            for (spec in composites) { if (spec.kind == item) { return true } }
        } else if (kind == "image_resource") {
            for (spec in imageResources) { if (spec.key == item) { return true } }
        } else if (kind == "font_resource") {
            for (reference in fontResources) {
                if (reference.key == item && reference.isRegistered()) { return true }
            }
        } else if (kind == "capability" && item == "window_background") {
            return windowBackgroundEnabledValue
        }
        return false
    }

    /// Declares a capability this application knows is reduced (`fallback`) or
    /// unavailable, with a reason an external client can display. `available`
    /// is NOT declarable: it comes from registration/admission. A declaration
    /// that contradicts that table is refused instead of producing two
    /// discovery answers for the same item.
    public func declareSupportFact(kind: String, item: String, state: String, reason: String): Bool {
        lastRegistrationIssue = ""
        if (!cjguiGeneratedUiDiscoveryTextIsValid(item, CJGUI_GENERATED_UI_SUPPORT_ITEM_MAX_BYTES)) {
            lastRegistrationIssue = "support_fact_item_invalid"
            return false
        }
        if (!cjguiGeneratedUiDiscoveryTextIsValid(reason, CJGUI_GENERATED_UI_SUPPORT_REASON_MAX_BYTES)) {
            lastRegistrationIssue = "support_fact_reason_invalid"
            return false
        }
        if (state != "fallback" && state != "unavailable") {
            lastRegistrationIssue = "support_fact_state_not_declarable:${state}"
            return false
        }
        if (!supportFactKindIsKnown(kind)) {
            lastRegistrationIssue = "support_fact_kind_unknown:${kind}"
            return false
        }
        let admitted = supportItemRegistered(kind, item)
        if (state == "unavailable" && admitted) {
            lastRegistrationIssue = "support_fact_unavailable_but_admitted:${item}"
            return false
        }
        if (state == "fallback" && !admitted) {
            lastRegistrationIssue = "support_fact_fallback_without_admission:${item}"
            return false
        }
        for (fact in declaredSupportFacts) {
            if (fact.kind == kind && fact.item == item) {
                lastRegistrationIssue = "support_fact_duplicate:${item}"
                return false
            }
        }
        declaredSupportFacts.add(
            CjguiGeneratedUiSupportFact(kind, item, state, reason, "application_declaration"))
        return true
    }

    public func declaredSupportFactsSnapshot(): ArrayList<CjguiGeneratedUiSupportFact> {
        return ArrayList<CjguiGeneratedUiSupportFact>(declaredSupportFacts)
    }

    /// One support fact per item that admission actually knows. `available` is
    /// derived from the same registered tables the validator/acceptance path
    /// reads, so discovery cannot advertise an item that admission would reject.
    /// One effective fact per (kind,item). A registered item is `available`
    /// only when this build's admission accepts it; an application declaration
    /// replaces that fact instead of being appended beside it. The client also
    /// refuses a duplicate, so a producer cannot hide a conflict behind order.
    public func supportFacts(): ArrayList<CjguiGeneratedUiSupportFact> {
        let facts = ArrayList<CjguiGeneratedUiSupportFact>()
        for (spec in components) {
            if (spec.isImplemented()) {
                addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("component", spec.kind, "available",
                    "admission_accepted", "catalog_admission"))
            } else {
                addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("component", spec.kind, "unavailable",
                    "component_not_implemented", "catalog_admission"))
            }
        }
        for (spec in actions) {
            addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("action", spec.name, "available",
                "admission_accepted", "catalog_admission"))
        }
        for (field in fields) {
            addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("field", field.fieldId, "available",
                "admission_accepted", "catalog_admission"))
        }
        for (spec in composites) {
            addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("composite", spec.kind, "available",
                "admission_accepted", "catalog_admission"))
        }
        for (spec in imageResources) {
            addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("image_resource", spec.key, "available",
                "admission_accepted", "catalog_admission"))
        }
        for (reference in fontResources) {
            if (reference.isRegistered()) {
                addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("font_resource", reference.key,
                    "available", "admission_accepted", "catalog_admission"))
            }
        }
        if (windowBackgroundEnabledValue) {
            addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("capability", "window_background",
                "available", "enabled", "catalog_opt_in"))
        } else {
            addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("capability", "window_background",
                "unavailable", "window_background_not_enabled", "catalog_opt_in"))
        }
        addOrReplaceSupportFact(facts, CjguiGeneratedUiSupportFact("backend",
            CjguiComposableUiRuntimeBackend.TOKEN, "available", "build_target", "platform_build"))
        for (fact in declaredSupportFacts) {
            addOrReplaceSupportFact(facts, fact)
        }
        return facts
    }

    private func addOrReplaceSupportFact(facts: ArrayList<CjguiGeneratedUiSupportFact>,
        fact: CjguiGeneratedUiSupportFact): Unit {
        var index: Int64 = 0
        while (index < facts.size) {
            if (facts[index].kind == fact.kind && facts[index].item == fact.item) {
                facts[index] = fact
                return
            }
            index += 1
        }
        facts.add(fact)
    }
}

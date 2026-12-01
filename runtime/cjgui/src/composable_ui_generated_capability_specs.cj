package cjgui

import std.collection.*
import cjgui_shared_operation_core.*

/// One application field as seen by generated UI. It is *derived* from the
/// application's existing shared form binding, so the handwritten form, the
/// public description and the generated editor all read one definition
/// instead of three hand-maintained lists. `writeActionName` is the framework
/// operation a generated editor must use for this field; it is derived here,
/// in one place, from the form editor kind - consumers never switch on field
/// names or hardcode `EDIT_DRAFT_TEXT`/`EDIT_DRAFT_BOOLEAN`.
public class CjguiGeneratedUiFieldSpec {
    public let fieldId: String
    public let label: String
    public let editorKind: String // "TEXT" | "INTEGER" | "BOOLEAN"
    public let resourceId: Int64
    public let writeActionName: String // "" when the framework has no writer
    public let minimum: Int64
    public let maximum: Int64
    public let required: Bool // declared by the application's binding

    // Declared TEXT length limit in Unicode scalar values (Rune); 0 = none.
    public let maximumLength: Int64
    /// The writer operation's own ARGUMENT name, from the application's single
    /// field definition. It travels with the field so a consumer (or an external
    /// reader) never has to guess which argument the owner operation takes.
    public let argumentName: String
    /// When the application declared a shared select for this field, the
    /// generated leaf must present that select instead of the editor kind's
    /// default input. The override is the selection's own declaration, not a
    /// second component list.
    public let declaredInputKind: String
    /// The application's declared read-only fact, derived from the SAME shared
    /// form binding as every other constraint. Generated structures cannot
    /// override it: no candidate property sets this, the declaration wins.
    public let readOnly: Bool

    /// `writeActionName` may be given explicitly by an application whose owner
    /// writes immediately (for example SET_TITLE) instead of through the
    /// shared draft operations. It is still a single declared value, so no
    /// consumer re-derives the writer from a field name.
    public init(fieldId: String, label: String, editorKind: String, resourceId: Int64, minimum!: Int64 = 0,
        maximum!: Int64 = 0, writeActionName!: String = "", required!: Bool = false, maximumLength!: Int64 = 0,
        argumentName!: String = "", declaredInputKind!: String = "", readOnly!: Bool = false) {
        this.declaredInputKind = declaredInputKind
        this.readOnly = readOnly
        this.fieldId = fieldId
        this.label = label
        this.editorKind = editorKind
        this.resourceId = resourceId
        this.writeActionName = if (writeActionName.size > 0) {
            writeActionName
        } else {
            CjguiGeneratedUiFieldSpec.writeActionForEditorKind(editorKind)
        }
        this.minimum = minimum
        this.maximum = maximum
        this.required = required
        this.maximumLength = maximumLength
        this.argumentName = argumentName
    }

    /// The single place that maps a shared-form editor kind to the framework
    /// draft write operation. An unknown kind has no writer, and an editor
    /// bound to it is rejected instead of silently writing the wrong field.
    public static func writeActionForEditorKind(editorKind: String): String {
        if (editorKind == "BOOLEAN") {
            return "EDIT_DRAFT_BOOLEAN"
        }
        if (editorKind == "TEXT" || editorKind == "INTEGER") {
            return "EDIT_DRAFT_TEXT"
        }
        return ""
    }

    /// The generated input kind that presents this editor kind. A declared
    /// shared select wins: the field's owner, options and transaction are the
    /// select's, so publishing the plain boolean input would make a generated
    /// consumer build a second, divergent editor for the same field.
    public func inputKind(): String {
        if (declaredInputKind.size > 0) { return declaredInputKind }
        if (editorKind == "BOOLEAN") {
            return "booleanInput"
        }
        if (editorKind == "INTEGER") {
            return "integerInput"
        }
        if (editorKind == "TEXT") {
            return "textInput"
        }
        return ""
    }

    public func isWritable(): Bool {
        return writeActionName.size > 0
    }

    /// The human event kind that carries a change for this editor kind. The
    /// native bridge reports a toggled boolean as a *boolean change* (kind 29,
    /// with the projected next value in `text`) and an edited text/integer
    /// projection as a text change (kind 28) - never as a bare activation.
    /// Publishing this beside `writeActionForEditorKind` keeps the contract in
    /// one definition: a consumer asks its field what a change looks like
    /// instead of hardcoding kinds and silently dropping real input when the
    /// framework reports a different one.
    public func changeEventKind(): Int64 {
        if (editorKind == "BOOLEAN") {
            return CJGUI_COMPOSABLE_UI_EVENT_BOOLEAN_CHANGED
        }
        return CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED
    }

    /// Whether `eventKind` is a change for this editor kind. Anything else
    /// (focus, scroll, activation) must not be turned into a field write.
    public func acceptsChangeEventKind(eventKind: Int64): Bool {
        return eventKind == changeEventKind()
    }

    /// Derives the generation-side field definition from the application's
    /// shared form binding. The binding stays the only authored definition.
    ///
    /// `textArgument`/`booleanArgument` are the writer operation's own ARGUMENT
    /// names from the SAME application definition that publishes the write
    /// operations. When the application declares them, the capability description
    /// carries them with the field, so an external caller (or a composite element)
    /// never guesses which argument `EDIT_DRAFT_TEXT`/`EDIT_DRAFT_BOOLEAN` takes.
    public static func fromFormBinding(binding: CjguiSharedFormBinding, textArgument!: String = "",
        booleanArgument!: String = "", selectFieldIds!: ?ArrayList<String> = None): ArrayList<CjguiGeneratedUiFieldSpec> {
        let result = ArrayList<CjguiGeneratedUiFieldSpec>()
        for (descriptor in binding.allFields()) {
            let declaredInput = match (selectFieldIds) {
                case Some(ids) =>
                    if (ids.contains(descriptor.fieldId)) { "select" } else { "" }
                case None => ""
            }
            // The declared business constraints travel with the field: the
            // generated spec (and therefore the validator and the external
            // capability description) enforces and publishes exactly what the
            // application declared in its one binding.
            let declaredArgument = if (descriptor.editorKind == "BOOLEAN") {
                booleanArgument
            } else {
                textArgument
            }
            result.add(
                CjguiGeneratedUiFieldSpec(descriptor.fieldId, descriptor.label, descriptor.editorKind,
                    descriptor.resourceId, minimum: descriptor.minimum, maximum: descriptor.maximum,
                    required: descriptor.required, maximumLength: descriptor.maximumLength,
                    argumentName: declaredArgument, declaredInputKind: declaredInput,
                    readOnly: descriptor.readOnly))
        }
        return result
    }
}

/// Hard upper bound on the number of component instances one generated
/// structure may mount. It is a real framework limit (the per-controller
/// component registry), so the validator enforces it as an explicit rejection
/// instead of letting the render fail later with an internal capacity issue.
public let CJGUI_GENERATED_UI_COMPONENT_INSTANCE_CAPACITY: Int64 = 64

/// One property an application-registered component accepts.
public class CjguiGeneratedUiPropertySpec {
    public let name: String
    public let valueType: String // "STRING" | "INTEGER" | "BOOLEAN"
    public let required: Bool
    public let minimum: Int64
    public let maximum: Int64
    public let maxLength: Int64
    /// Allowed values for an enumerated STRING property (empty = free text).
    /// Publishing them is how a generated description states the accepted
    /// vocabulary without the reader guessing.
    public let values: ArrayList<String>
    /// The effective default the framework applies when the description omits
    /// the property ("" = no framework default / the property is optional and
    /// simply not set). It is published so a reader never has to guess what an
    /// omitted property means.
    public let defaultValue: String
    /// Wire grammar of a structured STRING value ("" = a plain scalar token).
    /// Published from the SAME constant the parser/encoder obey, so discovery
    /// and acceptance cannot drift apart.
    public let encoding: String
    /// Unit of a structured/numeric value ("" = unitless).
    public let unit: String
    /// Accepted value domain for a structured value ("" = described by the
    /// numeric minimum/maximum or the enumerated `values`).
    public let valueRange: String
    /// Meaning of the explicit empty/`none` form and of an omitted property
    /// ("" = the property has no such dual meaning).
    public let semantics: String
    /// Stability marker of the property's contract ("" = stable).
    public let stability: String
    /// Backend support surface of the property ("" = all publishing backends).
    public let backendSupport: String

    public init(name: String, valueType: String, required!: Bool = false, minimum!: Int64 = 0, maximum!: Int64 = 0,
        maxLength!: Int64 = 0, values!: ArrayList<String> = ArrayList<String>(), defaultValue!: String = "",
        encoding!: String = "", unit!: String = "", valueRange!: String = "", semantics!: String = "",
        stability!: String = "", backendSupport!: String = "") {
        this.name = name
        this.valueType = valueType
        this.required = required
        this.minimum = minimum
        this.maximum = maximum
        this.maxLength = maxLength
        this.values = values
        this.defaultValue = defaultValue
        this.encoding = encoding
        this.unit = unit
        this.valueRange = valueRange
        this.semantics = semantics
        this.stability = stability
        this.backendSupport = backendSupport
    }
}

/// Typed presentation an application-registered component kind maps onto. The
/// framework implements exactly these presentations with existing components
/// and layout; a kind that declares anything else is rejected when it is
/// registered, so a registered-but-unimplemented component can never silently
/// degrade into a label.
public let CJGUI_GENERATED_PRESENTATION_VERTICAL: String = "CONTAINER_VERTICAL"

public let CJGUI_GENERATED_PRESENTATION_HORIZONTAL: String = "CONTAINER_HORIZONTAL"

public let CJGUI_GENERATED_PRESENTATION_LABEL: String = "LABEL"

public let CJGUI_GENERATED_PRESENTATION_ACTION: String = "ACTION_BUTTON"

public let CJGUI_GENERATED_PRESENTATION_IMAGE: String = "IMAGE"

/// A scroll container published by the generated catalog. It is a REAL viewport
/// on the same public `CjguiComposableUiScrollViewport` the handwritten tree
/// uses, not a description of some container the application wrapped around it.
public let CJGUI_GENERATED_PRESENTATION_SCROLL: String = "CONTAINER_SCROLL"

/// A two-pane split published by the generated catalog. It reuses the scoped
/// split view (and therefore the framework-allocated divider identity and the
/// existing pointer-capture/keyboard size rule); the declaration supplies only
/// the INITIAL first size and both minimums.
public let CJGUI_GENERATED_PRESENTATION_SPLIT: String = "CONTAINER_SPLIT"

/// A bounded page container published by the generated catalog. It reuses the
/// SAME public component, page identity and tab view state the handwritten tree
/// uses: the declaration supplies the initial page, the page titles and which
/// page each child presents, and the framework owns the active page afterwards.
public let CJGUI_GENERATED_PRESENTATION_TABS: String = "CONTAINER_TABS"

/// ONE page of a generated tab container. The wrapper carries the page's stable
/// key and title; its single child is the page's content. Keeping the page
/// metadata on a DEDICATED kind is what lets the validator bind a key to a page
/// without inventing properties on every possible content kind.
public let CJGUI_GENERATED_PRESENTATION_TAB_PAGE: String = "CONTAINER_TAB_PAGE"

/// Shared layout presentations. They map onto ordinary containers/metadata in
/// the canonical layout engine; no generated-only layout engine exists.
public let CJGUI_GENERATED_PRESENTATION_STACK: String = "CONTAINER_STACK"

public let CJGUI_GENERATED_PRESENTATION_WRAP: String = "CONTAINER_WRAP"

public let CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO: String = "CONTAINER_ASPECT_RATIO"

public let CJGUI_GENERATED_PRESENTATION_SPACER: String = "SPACER"

/// Named refusal from the five-argument action default: the accepted element
/// carried a real per-object owner target, but the provider implements only the
/// older owner-less overloads. Executing anyway would re-resolve the instance
/// key against whatever object the provider maps it to now, so the framework
/// refuses instead of writing to a different object.
public let CJGUI_GENERATED_ACTION_OWNER_TARGET_UNSUPPORTED: String =
    "instance_owner_target_requires_five_argument_execute"

/// ONE application image resource, declared once and shared by handwritten
/// code, the generated side and the public capability discovery.
///
/// `key` is the stable logical identity an external caller references; `rasterPath`
/// is the application's own resolution of that key inside its bundle or
/// distribution. An external caller can never inject a path or a native handle:
/// only the registered key plus a matching version resolves, and everything else
/// is rejected as a whole candidate.
public class CjguiGeneratedUiImageResourceSpec {
    public let key: String
    /// Only decoded raster types the existing native path supports: PNG and
    /// static RGB JPEG on macOS. Other backends are not claimed by this set.
    public let contentType: String
    public let version: Int64
    /// Human name/purpose published for discovery.
    public let name: String
    /// Application-resolved raster path (bundle-relative or absolute as the
    /// application decides). It is never accepted from an external caller.
    public let rasterPath: String

    public init(key: String, contentType: String, version: Int64, name: String, rasterPath: String) {
        this.key = key
        this.contentType = contentType
        this.version = version
        this.name = name
        this.rasterPath = rasterPath
    }

    public func isValid(): Bool {
        let formatKnown = contentType == "PNG" || contentType == "JPEG"
        return key.size > 0 && formatKnown && version >= 1 && name.size > 0 && rasterPath.size > 0
    }
}

/// Compose ONE ordinary image node from a registered resource declaration. The
/// key/version/path pairing comes from the SAME spec the catalog publishes, so a
/// handwritten image never repeats those three fields by hand. The caller keeps
/// the style/content mode.
public func cjguiComposableImageResource(nodeId: Int64, semanticId: String,
    resource: CjguiGeneratedUiImageResourceSpec, style: CjguiComposableUiStyle,
    contentMode!: Int64 = 1): CjguiComposableUiNode {
    return cjguiComposableImage(nodeId, semanticId, resource.rasterPath, style,
        contentMode: contentMode, imageResourceId: resource.key, imageResourceVersion: resource.version)
}

public class CjguiGeneratedUiPresentation {
    public static func isImplemented(presentation: String): Bool {
        return presentation == CJGUI_GENERATED_PRESENTATION_VERTICAL || presentation ==
            CJGUI_GENERATED_PRESENTATION_HORIZONTAL || presentation == CJGUI_GENERATED_PRESENTATION_LABEL ||
            presentation == CJGUI_GENERATED_PRESENTATION_ACTION || presentation == CJGUI_GENERATED_PRESENTATION_IMAGE ||
            presentation == CJGUI_GENERATED_PRESENTATION_SCROLL || presentation == CJGUI_GENERATED_PRESENTATION_SPLIT ||
            presentation == CJGUI_GENERATED_PRESENTATION_TABS || presentation == CJGUI_GENERATED_PRESENTATION_TAB_PAGE ||
            presentation == CJGUI_GENERATED_PRESENTATION_STACK || presentation == CJGUI_GENERATED_PRESENTATION_WRAP ||
            presentation == CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO || presentation ==
            CJGUI_GENERATED_PRESENTATION_SPACER ||
            // An application composite is presented by its own registered
            // factory; the catalog only stores this presentation together with
            // that factory, so accepting it here cannot degrade an unregistered
            // kind into a label.
            presentation == CJGUI_GENERATED_PRESENTATION_COMPOSITE || presentation == "FIELD_TEXT" || presentation ==
            "FIELD_INTEGER" || presentation == "FIELD_BOOLEAN" || presentation == "FIELD_SLIDER" ||
            presentation == "FIELD_SELECT" || presentation == "FIELD_RADIO_GROUP" || presentation ==
            "FIELD_SEGMENTED"
    }

    /// Presentation inferred from a built-in kind. An application kind must
    /// declare its presentation explicitly.
    public static func forBuiltInKind(kind: String): String {
        if (kind == "slider") { return "FIELD_SLIDER" }
        if (kind == "select") { return "FIELD_SELECT" }
        if (kind == "radioGroup") { return "FIELD_RADIO_GROUP" }
        if (kind == "segmented") { return "FIELD_SEGMENTED" }
        if (kind == "vertical") {
            return CJGUI_GENERATED_PRESENTATION_VERTICAL
        }
        if (kind == "horizontal") {
            return CJGUI_GENERATED_PRESENTATION_HORIZONTAL
        }
        if (kind == "label") {
            return CJGUI_GENERATED_PRESENTATION_LABEL
        }
        if (kind == "action") {
            return CJGUI_GENERATED_PRESENTATION_ACTION
        }
        if (kind == "image") {
            return CJGUI_GENERATED_PRESENTATION_IMAGE
        }
        if (kind == "scrollArea") {
            return CJGUI_GENERATED_PRESENTATION_SCROLL
        }
        if (kind == "split") {
            return CJGUI_GENERATED_PRESENTATION_SPLIT
        }
        if (kind == "tabs") {
            return CJGUI_GENERATED_PRESENTATION_TABS
        }
        if (kind == "tabPage") {
            return CJGUI_GENERATED_PRESENTATION_TAB_PAGE
        }
        if (kind == "stack") {
            return CJGUI_GENERATED_PRESENTATION_STACK
        }
        if (kind == "wrap") {
            return CJGUI_GENERATED_PRESENTATION_WRAP
        }
        if (kind == "aspectRatio") {
            return CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO
        }
        if (kind == "spacer") {
            return CJGUI_GENERATED_PRESENTATION_SPACER
        }
        if (kind == "textInput") {
            return "FIELD_TEXT"
        }
        if (kind == "integerInput") {
            return "FIELD_INTEGER"
        }
        if (kind == "booleanInput") {
            return "FIELD_BOOLEAN"
        }
        return ""
    }

    /// Opt-in multiline presentation of a plain TEXT field on an ordinary generated node.
    public static func multilineTextProperty(): CjguiGeneratedUiPropertySpec {
        return CjguiGeneratedUiPropertySpec("multiline", "BOOLEAN", defaultValue: "false",
            semantics: "true=multiline_plain_text;false=single_line", stability: "experimental")
    }

    /// Content properties of the built-in `tabs` kind: the page a NEW instance
    /// starts on (never a business value, and never a way to move an existing
    /// instance) plus the title row height.
    public static func tabsContentProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("initialPage", "STRING", maxLength: 64))
        properties.add(CjguiGeneratedUiPropertySpec("titleHeight", "INTEGER", minimum: 0, maximum: 200,
            defaultValue: "28"))
        // The title row consumes ONE registered named style: the reference
        // carries the title's base paint AND its interaction states together,
        // exactly like the handwritten `titleStyle`/`titleInteraction` pair.
        // Validation refuses an unregistered reference as a whole candidate.
        properties.add(CjguiGeneratedUiPropertySpec("titleStyle", "STRING", maxLength: 64))
        return properties
    }

    /// Content properties of one generated tab PAGE: its stable key plus the
    /// title a person reads. The key is what a restored active page refers to.
    public static func tabPageContentProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("pageKey", "STRING", required: true, maxLength: 64))
        properties.add(CjguiGeneratedUiPropertySpec("pageTitle", "STRING", required: true, maxLength: 64))
        return properties
    }

    /// Content properties of the built-in `split` kind. The declared `firstSize`
    /// is the INITIAL pixel size of the first pane (the same unit the scoped
    /// split already uses); both minimums bound the divider so a narrow window
    /// can never produce a negative or overlapping pane.
    public static func splitContentProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("firstSize", "INTEGER", minimum: 0, maximum: 10000,
            defaultValue: "0"))
        properties.add(
            CjguiGeneratedUiPropertySpec("firstMinimum", "INTEGER", minimum: 0, maximum: 10000, defaultValue: "120"))
        properties.add(
            CjguiGeneratedUiPropertySpec("secondMinimum", "INTEGER", minimum: 0, maximum: 10000, defaultValue: "120"))
        return properties
    }

    /// Content properties of the built-in horizontal `wrap` kind. `rowGap=0`
    /// reuses `gap`; a positive value separates rows without changing item gaps.
    public static func wrapContentProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("rowGap", "INTEGER", minimum: 0, maximum: 4096, defaultValue: "0"))
        return properties
    }

    /// Content properties of the built-in `aspectRatio` kind. Both terms are
    /// positive integers; the layout engine rejects an invalid pair as a whole
    /// candidate instead of producing a zero-size success.
    public static func aspectRatioContentProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("aspectWidth", "INTEGER", minimum: 1, maximum: 1000000,
            defaultValue: "16"))
        properties.add(CjguiGeneratedUiPropertySpec("aspectHeight", "INTEGER", minimum: 1, maximum: 1000000,
            defaultValue: "9"))
        return properties
    }

    /// Content properties of the built-in `spacer` kind. It is a thin wrapper
    /// over the ordinary grow/min-size allocation, not a second flex system.
    public static func spacerContentProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("axis", "STRING", maxLength: 16,
            values: ArrayList<String>(["horizontal", "vertical"]), defaultValue: "horizontal"))
        properties.add(CjguiGeneratedUiPropertySpec("minimum", "INTEGER", minimum: 0, maximum: 4096, defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("weight", "INTEGER", minimum: 1, maximum: 100, defaultValue: "1"))
        return properties
    }

    /// Content properties of the built-in `scrollArea` kind: the declaration's
    /// INITIAL offset (a request the first accepted solve clamps) and the inner
    /// padding. After the first solve the view state belongs to the instance, so
    /// re-submitting the same structure never resets a human's scroll position.
    public static func scrollContentProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("offset", "INTEGER", minimum: 0, maximum: 1000000, defaultValue: "0"))
        return properties
    }

    /// Content properties of the built-in `image` kind: the logical resource
    /// key, the exact version and the fit/fill mode the existing native image
    /// path implements. ONE definition, so both applications publish the same
    /// vocabulary instead of hand-copying it.
    public static func imageContentProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("resource", "STRING", required: true, maxLength: 64))
        properties.add(
            CjguiGeneratedUiPropertySpec("resourceVersion", "INTEGER", required: true, minimum: 1, maximum: 1000000))
        properties.add(
            CjguiGeneratedUiPropertySpec("contentMode", "STRING", maxLength: 8,
                values: ArrayList<String>(["fit", "fill"]), defaultValue: "fit"))
        return properties
    }

    /// The style property names the generated side really consumes: size
    /// constraints, growth, alignment and font. They map onto the SAME
    /// `CjguiComposableUiStyle` the handwritten tree uses.
    /// The paint vocabulary every presentation carries: strict color tokens plus a
    /// named-style reference, plus the two encoded effects (`shadow` and
    /// `gradient`) whose tokens carry their own color stops. `borderWidth` is a
    /// numeric style name because it is a real layout/paint field on the shared
    /// Style.
    public static func isPaintPropertyName(name: String): Bool {
        return name == "trackColor" || name == "fillColor" || name == "thumbColor" ||
            name == "background" || name == "border" || name == "textColor" || name == "shadow" || name == "gradient" ||
            name == "effectGroup"
    }

    public static func isStylePropertyName(name: String): Bool {
        return name == "fixedWidth" || name == "fixedHeight" || name == "minWidth" || name == "maxWidth" || name ==
            "minHeight" || name == "maxHeight" || name == "growX" || name == "growY" || name == "alignX" || name ==
            "alignY" || name == "fontSize" || name == "fontWeight" || name == "borderWidth" || name == "translateX" ||
            name == "translateY" || name == "textMaxLines" || name == "textOverflow" ||
            name == "letterSpacing" || name == "lineHeight" || name == "fontResource" || name == "fontVersion" || name == "textRuns"
    }

    /// Whether one presentation consumes one style property. A container also
    /// consumes its own gap/padding; a leaf does not (a leaf's padding would be
    /// declared but the same leaf the handwritten builder writes carries none).
    public static func consumesStyleProperty(presentation: String, name: String): Bool {
        if (name == "textRuns") { return presentation == CJGUI_GENERATED_PRESENTATION_LABEL }
        if (name == "trackColor" || name == "fillColor" || name == "thumbColor") { return presentation == "FIELD_SLIDER" }
        if (presentation != CJGUI_GENERATED_PRESENTATION_VERTICAL && presentation !=
            CJGUI_GENERATED_PRESENTATION_HORIZONTAL && presentation != CJGUI_GENERATED_PRESENTATION_SCROLL &&
            presentation != CJGUI_GENERATED_PRESENTATION_SPLIT && presentation != CJGUI_GENERATED_PRESENTATION_TABS &&
            presentation != CJGUI_GENERATED_PRESENTATION_TAB_PAGE && presentation != CJGUI_GENERATED_PRESENTATION_LABEL &&
            presentation != CJGUI_GENERATED_PRESENTATION_ACTION && presentation != CJGUI_GENERATED_PRESENTATION_IMAGE &&
            presentation != CJGUI_GENERATED_PRESENTATION_STACK && presentation != CJGUI_GENERATED_PRESENTATION_WRAP &&
            presentation != CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO && presentation !=
            CJGUI_GENERATED_PRESENTATION_SPACER &&
            presentation != "FIELD_TEXT" && presentation != "FIELD_INTEGER" && presentation != "FIELD_BOOLEAN" &&
            presentation != "FIELD_SLIDER" && presentation != "FIELD_SELECT" && presentation != "FIELD_RADIO_GROUP" &&
            presentation != "FIELD_SEGMENTED") {
            return false
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_VERTICAL || presentation ==
            CJGUI_GENERATED_PRESENTATION_HORIZONTAL || presentation == CJGUI_GENERATED_PRESENTATION_TABS ||
            presentation == CJGUI_GENERATED_PRESENTATION_WRAP) {
            // A tab container stacks its title row above the active page, so it
            // consumes the same gap/padding vocabulary as any other container.
            if (name == "gap" || name == "padding") {
                return true
            }
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_STACK ||
            presentation == CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO || presentation ==
            CJGUI_GENERATED_PRESENTATION_SPACER) {
            if (name == "padding") {
                return true
            }
        }
        if (name == "textMaxLines" || name == "textOverflow") {
            return presentation == CJGUI_GENERATED_PRESENTATION_LABEL || presentation ==
                CJGUI_GENERATED_PRESENTATION_ACTION
        }
        if (name == "letterSpacing" || name == "lineHeight" || name == "fontResource" || name == "fontVersion") {
            // The common style decoder resolves these on every supported box,
            // just like fontSize/fontWeight. leafStyleProperties() also serves
            // images; rejecting its inherited typography silently withdrew the
            // existing image component from normal catalogs. Read-only overflow
            // above remains restricted to text/action presentations.
            return true
        }
        if (CjguiGeneratedUiPresentation.isPaintPropertyName(name) || name == "style") {
            return true
        }
        return isStylePropertyName(name)
    }

    /// The properties each presentation actually reads. A registered property
    /// that no presentation consumes is rejected, so a declared attribute
    /// cannot pass validation and then be ignored by the renderer.
    public static func isPropertyImplemented(presentation: String, name: String, valueType: String): Bool {
        if (presentation == "FIELD_SLIDER") {
            if (name == "step" || name == "thumbDiameter" || name == "trackThickness") { return valueType == "INTEGER" }
            if (name == "label") { return valueType == "STRING" }
        }
        if (presentation == "FIELD_SELECT") {
            if (name == "label" || name == "placeholder" || name == "searchable") {
                return valueType == "STRING" || (name == "searchable" && valueType == "BOOLEAN")
            }
        }
        if (presentation == "FIELD_RADIO_GROUP" || presentation == "FIELD_SEGMENTED") {
            // Deliberate narrower vocabulary: the always-visible presentations
            // have no query and no placeholder, so naming those properties is
            // a named rejection here instead of a silently ignored attribute.
            // Every other property the catalog publishes is a real style
            // property consumed by the group's container/rows (validated by
            // the shared style checks below), so none is accepted-but-ignored.
            if (name == "label") { return valueType == "STRING" }
            if (name == "searchable" || name == "placeholder") { return false }
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_COMPOSITE) {
            // A composite's declared properties are consumed by the
            // application's own factory, which the framework cannot inspect
            // statically. The declaration itself is the contract: a property
            // only exists here because registerComposite accepted it with a real
            // value type, and a description carrying anything else is still
            // rejected as unknown_property against the SAME declaration.
            return valueType == "STRING" || valueType == "INTEGER" || valueType == "BOOLEAN"
        }
        if (name == "alignX" || name == "alignY") {
            return consumesStyleProperty(presentation, name) && valueType == "STRING"
        }
        if (name == "textOverflow") {
            return consumesStyleProperty(presentation, name) && valueType == "STRING"
        }
        if (name == "translateX" || name == "translateY" || name == "letterSpacing" || name == "lineHeight" || name == "fontResource" || name == "textRuns") {
            return consumesStyleProperty(presentation, name) && valueType == "STRING"
        }
        if (CjguiGeneratedUiPresentation.isPaintPropertyName(name) || name == "style") {
            return consumesStyleProperty(presentation, name) && valueType == "STRING"
        }
        // A motion reference is consumed by the holder's accepted key→rule
        // binding. It is valid on an implemented node because the public window
        // animation entry addresses every accepted node identity.
        if (name == "motion") {
            return isImplemented(presentation) && valueType == "STRING"
        }
        if (isStylePropertyName(name)) {
            return consumesStyleProperty(presentation, name) && valueType == "INTEGER"
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_SCROLL) {
            return name == "offset" && valueType == "INTEGER"
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_TABS) {
            // The declaration supplies the page a NEW instance starts on plus the
            // title row height; the ACTIVE page afterwards is window view state.
            // A tab container also stacks its title row above the page body, so it
            // consumes the container gap/padding vocabulary. `titleStyle` is a
            // registered named-style reference feeding the title row's base
            // paint AND interaction states through the same resolution as `style`.
            return (name == "initialPage" && valueType == "STRING") || (name == "titleHeight" && valueType == "INTEGER") ||
                (name == "titleStyle" && valueType == "STRING") || ((name == "gap" || name == "padding") && valueType ==
                "INTEGER")
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_TAB_PAGE) {
            return (name == "pageKey" && valueType == "STRING") || (name == "pageTitle" && valueType == "STRING")
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_SPLIT) {
            return (name == "firstSize" || name == "firstMinimum" || name == "secondMinimum") && valueType == "INTEGER"
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_STACK || presentation ==
            CJGUI_GENERATED_PRESENTATION_WRAP) {
            if (name == "gap" || name == "padding") {
                return valueType == "INTEGER"
            }
            if (presentation == CJGUI_GENERATED_PRESENTATION_WRAP && name == "rowGap") {
                return valueType == "INTEGER"
            }
            return false
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_ASPECT_RATIO) {
            if (name == "padding") {
                return valueType == "INTEGER"
            }
            return (name == "aspectWidth" || name == "aspectHeight") && valueType == "INTEGER"
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_SPACER) {
            if (name == "padding") {
                return valueType == "INTEGER"
            }
            if (name == "axis") {
                return valueType == "STRING"
            }
            return (name == "minimum" || name == "weight") && valueType == "INTEGER"
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_VERTICAL || presentation ==
            CJGUI_GENERATED_PRESENTATION_HORIZONTAL) {
            return (name == "gap" || name == "padding" ||
                (presentation == CJGUI_GENERATED_PRESENTATION_HORIZONTAL && name == "stackBelow")) &&
                valueType == "INTEGER"
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_LABEL) {
            return name == "text" && valueType == "STRING"
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_ACTION) {
            // `label` is the button caption; `action` is the declared action
            // name the validator checks against the node's own binding. A
            // generated action may also declare a transfer endpoint; the
            // application validates its role/format and stages a real window
            // provider binding with the scene before it becomes accepted.
            return (name == "label" || name == "action" || name == "commandOption" || name == "transferRole" ||
                name == "transferFormat" || name == "transferFileSource") && valueType == "STRING"
        }
        if (presentation == CJGUI_GENERATED_PRESENTATION_IMAGE) {
            // The logical resource key and its version are resolved against the
            // application's OWN resource table; the external caller never ships a
            // local path. `contentMode` is the fit/fill mode the existing native
            // image path already implements.
            if (name == "resource" || name == "contentMode") {
                return valueType == "STRING"
            }
            if (name == "resourceVersion") {
                return valueType == "INTEGER"
            }
            return false
        }
        if (presentation == "FIELD_TEXT" || presentation == "FIELD_INTEGER" || presentation == "FIELD_BOOLEAN") {
            if (name == "label" && valueType == "STRING") {
                return true
            }
            // R7: visible-label control; the declared label is still the AX name.
            if (name == "labelVisible" && valueType == "BOOLEAN") {
                return true
            }
            // R9: stepper presentation reuses CjguiNumericStepper over the SAME
            // integer field; only integer leaves accept it.
            return valueType == "BOOLEAN" &&
                ((presentation == "FIELD_INTEGER" && name == "stepper") ||
                    (presentation == "FIELD_TEXT" && name == "multiline"))
        }
        return false
    }

    /// The ONE shared declaration of the style properties a generated kind
    /// accepts, so both applications register the same vocabulary instead of
    /// hand-maintaining their own subset. The values are the ones the mapping in
    /// `styleFor` really applies; a property listed here is never ignored.
    public static func boxProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = ArrayList<CjguiGeneratedUiPropertySpec>()
        properties.add(CjguiGeneratedUiPropertySpec("fixedWidth", "INTEGER", minimum: 0, maximum: 4096,
            defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("fixedHeight", "INTEGER", minimum: 0, maximum: 4096,
            defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("minWidth", "INTEGER", minimum: 0, maximum: 4096, defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("maxWidth", "INTEGER", minimum: 0, maximum: 4096, defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("minHeight", "INTEGER", minimum: 0, maximum: 4096, defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("maxHeight", "INTEGER", minimum: 0, maximum: 4096, defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("growX", "INTEGER", minimum: 0, maximum: 8, defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("growY", "INTEGER", minimum: 0, maximum: 8, defaultValue: "0"))
        properties.add(
            CjguiGeneratedUiPropertySpec("alignX", "STRING", maxLength: 8,
                values: ArrayList<String>(["start", "center", "end", "stretch"]), defaultValue: "stretch"))
        properties.add(
            CjguiGeneratedUiPropertySpec("alignY", "STRING", maxLength: 8,
                values: ArrayList<String>(["start", "center", "end", "stretch"]), defaultValue: "start"))
        // Shared paint vocabulary: a strict color token or a named-style
        // reference. `borderWidth` joins the numeric style names so its range is
        // validated by the same INTEGER path.
        properties.add(CjguiGeneratedUiPropertySpec("style", "STRING", maxLength: 64, defaultValue: ""))
        properties.add(CjguiGeneratedUiPropertySpec("background", "STRING", maxLength: 9, defaultValue: ""))
        properties.add(CjguiGeneratedUiPropertySpec("border", "STRING", maxLength: 9, defaultValue: ""))
        properties.add(CjguiGeneratedUiPropertySpec("textColor", "STRING", maxLength: 9, defaultValue: ""))
        // Encoded effects: an outer shadow / linear gradient carried on one
        // string token. The grammar, unit, domain, `none` semantics, stability
        // and backend support are all published from the ONE shared effect
        // contract, so a client can assemble a legal effect from discovery
        // alone. `none` and the empty string CLEAR the effect; an absent
        // property INHERITS the named base; malformed text is refused as a
        // whole candidate with a stable reason, never ignored.
        properties.add(
            CjguiGeneratedUiPropertySpec("shadow", "STRING", maxLength: 64, values: ArrayList<String>(["none"]),
                defaultValue: "", encoding: CjguiComposableUiEffectValidation.SHADOW_ENCODING,
                unit: CjguiComposableUiEffectValidation.SHADOW_UNIT,
                valueRange: CjguiComposableUiEffectValidation.SHADOW_RANGE,
                semantics: CjguiComposableUiEffectValidation.EFFECT_NONE_SEMANTICS,
                stability: CjguiComposableUiEffectValidation.EFFECT_STABILITY,
                backendSupport: CjguiComposableUiEffectValidation.EFFECT_BACKEND_SUPPORT))
        properties.add(
            CjguiGeneratedUiPropertySpec("gradient", "STRING", maxLength: 256, values: ArrayList<String>(["none"]),
                defaultValue: "", encoding: CjguiComposableUiEffectValidation.GRADIENT_ENCODING,
                unit: CjguiComposableUiEffectValidation.GRADIENT_UNIT,
                valueRange: CjguiComposableUiEffectValidation.GRADIENT_RANGE,
                semantics: CjguiComposableUiEffectValidation.EFFECT_NONE_SEMANTICS,
                stability: CjguiComposableUiEffectValidation.EFFECT_STABILITY,
                backendSupport: CjguiComposableUiEffectValidation.EFFECT_BACKEND_SUPPORT))
        properties.add(
            CjguiGeneratedUiPropertySpec("effectGroup", "STRING", maxLength: 256, defaultValue: "",
                encoding: CjguiComposableUiEffectValidation.EFFECT_GROUP_ENCODING,
                unit: CjguiComposableUiEffectValidation.EFFECT_GROUP_UNIT,
                valueRange: CjguiComposableUiEffectValidation.EFFECT_GROUP_RANGE,
                semantics: "none_or_empty=clear,absent=inherit,mask=sx,sy,ex,ey,pos:alpha|...,stops=2..4,blur=radiusPoints,unblurred",
                stability: CjguiComposableUiEffectValidation.EFFECT_STABILITY,
                backendSupport: CjguiComposableUiEffectValidation.EFFECT_GROUP_BACKEND_SUPPORT))
        properties.add(CjguiGeneratedUiPropertySpec("borderWidth", "INTEGER", minimum: 0, maximum: 64, defaultValue: "1"))
        properties.add(
            CjguiGeneratedUiPropertySpec("translateX", "STRING", maxLength: 12, defaultValue: "",
                encoding: "signed decimal, at most 3 fractional digits", unit: "logical points",
                valueRange: "[-1024,1024]; cumulative [-4096,4096]",
                semantics: "absent=inherit named style; empty=clear to 0", stability: "experimental",
                backendSupport: "macOS; other backends unsupported"))
        properties.add(
            CjguiGeneratedUiPropertySpec("translateY", "STRING", maxLength: 12, defaultValue: "",
                encoding: "signed decimal, at most 3 fractional digits", unit: "logical points",
                valueRange: "[-1024,1024]; cumulative [-4096,4096]",
                semantics: "absent=inherit named style; empty=clear to 0", stability: "experimental",
                backendSupport: "macOS; other backends unsupported"))
        // A registered app rule may be referenced by any accepted generated
        // instance. The holder publishes the resolved rule only with that
        // instance's accepted structure transaction.
        properties.add(
            CjguiGeneratedUiPropertySpec("motion", "STRING", maxLength: 64, stability: "experimental",
                backendSupport: "accepted generated node animation"))
        return properties
    }

    /// The overlapping-container vocabulary: the box properties plus padding.
    /// Stack children share one rect, so there is no gap between them to
    /// publish; advertising `gap` here would accept a property the layout never
    /// consumes.
    public static func stackStyleProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = boxProperties()
        properties.add(CjguiGeneratedUiPropertySpec("padding", "INTEGER", minimum: 0, maximum: 32, defaultValue: "0"))
        return properties
    }

    /// The container style vocabulary: the box properties plus its own gap and
    /// padding. A leaf gets `fontProperties()` instead: a container's padding is
    /// consumed by its own layout, a leaf's is not.
    public static func containerStyleProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = boxProperties()
        properties.add(CjguiGeneratedUiPropertySpec("gap", "INTEGER", minimum: 0, maximum: 32, defaultValue: "4"))
        properties.add(CjguiGeneratedUiPropertySpec("padding", "INTEGER", minimum: 0, maximum: 32, defaultValue: "0"))
        return properties
    }

    /// The ordinary horizontal container can also stack at a declared inner width.
    public static func horizontalContainerProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = containerStyleProperties()
        properties.add(CjguiGeneratedUiPropertySpec("stackBelow", "INTEGER", minimum: 1,
            maximum: CJGUI_COMPOSABLE_UI_MAX_STACK_BELOW, unit: "logical points",
            semantics: "inner_width_below_threshold=vertical; otherwise=horizontal; absent=horizontal",
            stability: "experimental"))
        return properties
    }

    /// The leaf style vocabulary: box properties plus font size/weight. Font
    /// size is published in whole points (the generated value model has no
    /// fractional type); the mapping passes it to the same Float64 Style field.
    /// Experimental styled LABEL vocabulary. Public offsets are UTF-8 bytes.
    public static func styledTextStyleProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = readonlyTextStyleProperties()
        properties.add(CjguiGeneratedUiPropertySpec("textRuns", "STRING", maxLength: 16384, defaultValue: "",
            encoding: "v1 start:end:size:weight:fontKey:fontVersion:color;...", unit: "UTF-8 bytes; logical points",
            valueRange: "64 spans; 16384 wire bytes; size 0..144; weight -1..1000",
            semantics: "base:0=base font; size0/weight-1/color inherit use base; registered fonts only; ordered ranges",
            stability: "experimental", backendSupport: "macOS styled measurement v1; unsupported elsewhere"))
        return properties
    }

    public static func leafStyleProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = boxProperties()
        properties.add(CjguiGeneratedUiPropertySpec("fontSize", "INTEGER", minimum: 1, maximum: 128, defaultValue: "13"))
        properties.add(CjguiGeneratedUiPropertySpec("fontWeight", "INTEGER", minimum: 0, maximum: 1, defaultValue: "0"))
        properties.add(CjguiGeneratedUiPropertySpec("fontResource", "STRING", maxLength: 64, defaultValue: "",
            semantics: "application-registered logical font key; never a path", stability: "experimental",
            backendSupport: "macOS resource fonts; other platforms explicit fallback"))
        properties.add(CjguiGeneratedUiPropertySpec("fontVersion", "INTEGER", minimum: 0, maximum: 1000000,
            defaultValue: "0", stability: "experimental", backendSupport: "same registered font generation"))
        for (name in ["letterSpacing", "lineHeight"]) {
            properties.add(CjguiGeneratedUiPropertySpec(name, "STRING", maxLength: 12, defaultValue: "",
                encoding: "signed decimal, at most 3 fractional digits", unit: "logical points",
                valueRange: if (name == "lineHeight") { "0=natural; (0,1000)" } else { "(-1000,1000)" },
                semantics: "absent=inherit named style; empty or 0=natural/default", stability: "experimental",
                backendSupport: "macOS TextKit; other backends not verified"))
        }
        return properties
    }

    public static func readonlyTextStyleProperties(): ArrayList<CjguiGeneratedUiPropertySpec> {
        let properties = leafStyleProperties()
        properties.add(
            CjguiGeneratedUiPropertySpec("textMaxLines", "INTEGER", minimum: 0, maximum: 1024, defaultValue: "0",
                stability: "experimental", backendSupport: "macOS read-only text"))
        properties.add(
            CjguiGeneratedUiPropertySpec("textOverflow", "STRING", values: ArrayList<String>(["clip", "ellipsis"]),
                defaultValue: "clip", stability: "experimental", backendSupport: "macOS read-only text"))
        return properties
    }

    /// The field editor kind a field presentation requires ("TEXT", "INTEGER",
    /// "BOOLEAN"), or "" when the presentation is not a field presentation.
    public static func requiredEditorKind(presentation: String): String {
        if (presentation == "FIELD_TEXT") {
            return "TEXT"
        }
        if (presentation == "FIELD_INTEGER" || presentation == "FIELD_SLIDER") {
            return "INTEGER"
        }
        if (presentation == "FIELD_BOOLEAN") {
            return "BOOLEAN"
        }
        return ""
    }
}

/// One component kind the current application registers as generatable.
public class CjguiGeneratedUiComponentSpec {
    public let kind: String
    public let properties: ArrayList<CjguiGeneratedUiPropertySpec>
    public let allowsChildren: Bool
    public let childLimit: Int64
    /// Typed presentation this kind is drawn with. Empty for an unknown custom
    /// kind (which registration rejects).
    public let presentation: String

    public init(kind: String, properties: ArrayList<CjguiGeneratedUiPropertySpec>, allowsChildren: Bool,
        childLimit!: Int64 = 0, presentation!: String = "") {
        this.kind = kind
        this.properties = properties
        this.allowsChildren = allowsChildren
        this.childLimit = childLimit
        let declared = if (presentation.size > 0) {
            presentation
        } else {
            CjguiGeneratedUiPresentation.forBuiltInKind(kind)
        }
        this.presentation = declared
    }

    public func isImplemented(): Bool {
        return CjguiGeneratedUiPresentation.isImplemented(presentation)
    }
}

/// One business action the application exposes to generated buttons.
public class CjguiGeneratedUiActionSpec {
    public let name: String
    public let label: String
    public let parameterNames: ArrayList<String>

    public init(name: String, label: String, parameterNames!: ArrayList<String> = ArrayList<String>()) {
        this.name = name
        this.label = label
        this.parameterNames = parameterNames
    }
}

/// Experimental (additive_only). An application-owned window command option
/// for an ordinary generated action button. Generated documents store only
/// the option id. The scope must match the actual mounted button.
public class CjguiGeneratedUiActionCommandOption {
    public let id: String
    public let actionName: String
    public let displayName: String
    public let shortcut: CjguiComposableUiShortcut
    public let focusScopeId: String

    public init(id: String, actionName: String, displayName: String, shortcut: CjguiComposableUiShortcut,
        focusScopeId!: String = "") {
        this.id = id
        this.actionName = actionName
        this.displayName = displayName
        this.shortcut = shortcut
        this.focusScopeId = focusScopeId
    }
}

/// One candidate-scoped snapshot of the runtime-definition overlay. A rejected
/// replacement restores it, so an invalid B can never retire the definition of
/// a still-pending A. It copies references only; definitions are immutable.
public class CjguiStagedCompositeSnapshot {
    let components: ArrayList<CjguiGeneratedUiComponentSpec>
    let composites: ArrayList<CjguiCompositeComponentSpec>
    let factories: ArrayList<CjguiCompositeComponentFactory>
    let removals: ArrayList<String>

    init(components: ArrayList<CjguiGeneratedUiComponentSpec>,
        composites: ArrayList<CjguiCompositeComponentSpec>,
        factories: ArrayList<CjguiCompositeComponentFactory>, removals: ArrayList<String>) {
        this.components = components
        this.composites = composites
        this.factories = factories
        this.removals = removals
    }
}

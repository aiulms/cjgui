// Generated interface commands use the provider that owns their target.
package cjgui_shared_operation_core

import std.convert.*


// Callbacks are scoped to one dispatch. Endpoint identity and authorization
// are read at the same boundary as before, including after provider callbacks.
struct CjguiGeneratedUiRequest {
    let authorization: () -> CjguiSharedOperationExternalAuthorization
    let generation: () -> Int64
    let instance: String
    let refresh: () -> Unit

    init(authorization: () -> CjguiSharedOperationExternalAuthorization,
        generation: () -> Int64, instance: String, refresh: () -> Unit) {
        this.authorization = authorization
        this.generation = generation
        this.instance = instance
        this.refresh = refresh
    }

    func endpointHeader(): String {
        return "ENDPOINT_EPOCH ${generation()}\nENDPOINT_INSTANCE ${instance}\n" +
            "ENDPOINT_BIND_GENERATION ${generation()}\n"
    }
}

/// Owns the generated-UI ports and their target routing. The connection still
/// validates the envelope and serializes provider installation.
class CjguiSharedOperationGeneratedUiTransport {
    private var generatedUiProvider: ?CjguiSharedOperationGeneratedUiProvider = None
    private var targetedGeneratedUiProvider: ?CjguiSharedOperationTargetedGeneratedUiProvider = None

    func install(provider: CjguiSharedOperationGeneratedUiProvider): Unit {
        generatedUiProvider = Some(provider)
    }

    func installTargeted(provider: CjguiSharedOperationTargetedGeneratedUiProvider): Unit {
        targetedGeneratedUiProvider = Some(provider)
    }

    func isAvailable(): Bool {
        return generatedUiProvider.isSome() || targetedGeneratedUiProvider.isSome()
    }

    func dispatch(command: String, lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (command == "GET_GENERATED_UI_TARGETS") {
            return dispatchTargetedGeneratedUiTargets(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_CAPABILITIES ")) {
            return dispatchTargetedGeneratedUiCapabilities(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_STRUCTURE ")) {
            return dispatchTargetedGeneratedUiStructure(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_CANDIDATE ")) {
            return dispatchTargetedGeneratedUiCandidate(lines, request)
        }
        if (command.startsWith("SUBMIT_GENERATED_UI_TARGET ")) {
            return dispatchTargetedGeneratedUiSubmit(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_FIELDS ")) {
            return dispatchTargetedGeneratedUiFields(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_INSTANCES ")) {
            return dispatchTargetedGeneratedUiInstances(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_SNAPSHOT ")) {
            return dispatchTargetedGeneratedUiSnapshot(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_CHANGES ")) {
            return dispatchTargetedGeneratedUiChanges(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_SECTION ")) {
            return dispatchTargetedGeneratedUiSection(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_TARGET_HISTORY ")) {
            return dispatchTargetedGeneratedUiHistory(lines, request)
        }
        if (command.startsWith("SUBMIT_GENERATED_UI_TARGET_HISTORY ")) {
            return dispatchTargetedGeneratedUiHistoryAction(lines, request)
        }
        if (generatedUiProvider.isNone() &&
            (command.startsWith("GET_GENERATED_UI") || command.startsWith("SUBMIT_GENERATED_UI") ||
             command.startsWith("APPLY_GENERATED_UI_HISTORY"))) {
            return legacyGeneratedUiUnavailable()
        }
        if (command == "GET_GENERATED_UI_CAPABILITIES") {
            return dispatchGeneratedUiCapabilities(lines, request)
        }
        if (command == "GET_GENERATED_UI_HISTORY") { return dispatchGeneratedUiHistory(lines, request) }
        if (command.startsWith("APPLY_GENERATED_UI_HISTORY ")) { return dispatchGeneratedUiHistoryAction(lines, request) }
        if (command == "GET_GENERATED_UI_STRUCTURE") {
            return dispatchGeneratedUiStructure(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_FIELDS")) {
            return dispatchGeneratedUiFields(lines, request)
        }
        if (command == "GET_GENERATED_UI_INSTANCES") {
            return dispatchGeneratedUiInstances(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_CANDIDATE ")) {
            return dispatchGeneratedUiCandidate(lines, request)
        }
        if (command == "GET_GENERATED_UI_SNAPSHOT") {
            return dispatchGeneratedUiSnapshot(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_CHANGES ")) {
            return dispatchGeneratedUiChanges(lines, request)
        }
        if (command.startsWith("GET_GENERATED_UI_SECTION ")) {
            return dispatchGeneratedUiSection(lines, request)
        }
        if (command.startsWith("SUBMIT_GENERATED_UI ")) {
            return dispatchGeneratedUiSubmit(lines, request)
        }
        return sharedOperationErrorPayload("invalid_request")
    }

    private func dispatchGeneratedUiCapabilities(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        if (lines.size != 3 || lines[2] != "GET_GENERATED_UI_CAPABILITIES") {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- generatedUiProvider) {
            let payload = provider.capabilitiesPayload()
            // A provider with no live surface answers unavailable, never an
            // empty body: the line protocol rejects the blank line it leaves.
            if (payload.size == 0) {
                return sharedOperationErrorPayload("generated_ui_unavailable")
            }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return sharedOperationTextPayload("GENERATED_UI_CAPABILITIES", payload)
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    private func dispatchGeneratedUiFields(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        if (lines.size != 3) {
            return sharedOperationErrorPayload("invalid_request")
        }
        let command = lines[2].split(" ")
        if (command.size != 1 && command.size != 3) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (command[0] != "GET_GENERATED_UI_FIELDS") {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- generatedUiProvider) {
            var payload = ""
            if (command.size == 1) {
                payload = provider.fieldsPayload()
                if (payload.size == 0) {
                    return sharedOperationErrorPayload("generated_ui_unavailable")
                }
            } else if (command[1] == "INSTANCE") {
                if (!isSafeSelectionKey(command[2])) {
                    return sharedOperationErrorPayload("invalid_request")
                }
                let owner = provider.instanceOwnerResourceId(command[2])
                if (owner >= 0 && !request.authorization().permitsResource("GET_GENERATED_UI", owner)) {
                    return sharedOperationErrorPayload("unauthorized_resource")
                }
                payload = provider.fieldsPayload(command[2], authorizedOwner: owner)
                if (payload.size == 0) {
                    return sharedOperationErrorPayload("unknown_instance")
                }
            } else if (command[1] == "OWNER") {
                if (let Some(owner) <- Int64.tryParse(command[2])) {
                    if (!request.authorization().permitsResource("GET_GENERATED_UI", owner)) {
                        return sharedOperationErrorPayload("unauthorized_resource")
                    }
                    let (fields, ambiguous) = provider.readFieldsForOwner(owner)
                    if (ambiguous) {
                        return sharedOperationErrorPayload("ambiguous_owner")
                    }
                    payload = fields
                    if (payload.size == 0) {
                        return sharedOperationErrorPayload("unknown_owner")
                    }
                } else {
                    return sharedOperationErrorPayload("invalid_request")
                }
            } else {
                return sharedOperationErrorPayload("invalid_request")
            }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return sharedOperationTextPayload("GENERATED_UI_FIELDS", payload)
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    /// Accepted generated instances, addressed by declared key. The provider
    /// supplies the `INSTANCE ...` lines; this handler adds the same version /
    /// candidate / scene context as the structure read, so a client can tell
    /// which generation the identities belong to.
    private func dispatchGeneratedUiInstances(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        if (lines.size != 3 || lines[2] != "GET_GENERATED_UI_INSTANCES") {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- generatedUiProvider) {
            let payload = provider.acceptedInstancesPayload()
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            let body = CjguiSharedOperationBoundedTextBuilder()
            if (!body.append(
                "PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND GENERATED_UI_INSTANCES\n" +
                "STRUCTURE_VERSION ${provider.acceptedStructureVersion()}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (!body.append("CANDIDATE_VERSION ${provider.candidateStructureVersion()}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (!body.append(
                "SCENE_STATE ${if (provider.sceneState().size > 0) { provider.sceneState() } else { "none" }}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (!body.append("INSTANCE_LENGTH ${payload.size}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            // An empty projection is a legitimate answer (no window attached or
            // nothing accepted yet); it must not leave a blank line, which the
            // line protocol rejects.
            if (payload.size > 0) {
                if (!body.append(payload)) {
                    return sharedOperationErrorPayload("response_too_large")
                }
                if (!body.append("\nEND")) {
                    return sharedOperationErrorPayload("response_too_large")
                }
            } else {
                if (!body.append("END")) {
                    return sharedOperationErrorPayload("response_too_large")
                }
            }
            return body.toString()
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    /// Compact terminal read for ONE submission attempt. It answers with the
    /// attempt's own state only: a token outside the bounded table is reported
    /// as UNKNOWN, never as another attempt's rejection.
    private func dispatchGeneratedUiCandidate(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        let header = lines[2].split(" ")
        // COMMAND <token> [<instance> <bind_generation>]
        if (lines.size != 3 || (header.size != 2 && header.size != 4) ||
            header[0] != "GET_GENERATED_UI_CANDIDATE" || !isSafeInteger(header[1])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (header.size == 4) {
            // The caller names the endpoint instance its ticket belongs to. A
            // different instance is answered BEFORE the holder table is read, so
            // a restarted endpoint can never satisfy an old ticket with a
            // coincidentally equal token.
            if (header[2] != request.instance || !isSafeInteger(header[3]) ||
                parseInt64OrZero(header[3]) != request.generation()) {
                return sharedOperationErrorPayload("endpoint_replaced")
            }
        }
        if (let Some(provider) <- generatedUiProvider) {
            let token = parseInt64OrZero(header[1])
            let payload = provider.candidateTicketPayload(token)
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            let body = CjguiSharedOperationBoundedTextBuilder()
            if (!body.append(
                "PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND GENERATED_UI_CANDIDATE\n" +
                "ENDPOINT_EPOCH ${request.generation()}\nENDPOINT_INSTANCE ${request.instance}\nENDPOINT_BIND_GENERATION ${request.generation()}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (payload.size > 0) {
                if (!body.append(payload)) {
                    return sharedOperationErrorPayload("response_too_large")
                }
            } else {
                // A provider without an attempt table cannot attribute the
                // token; say so instead of inventing a terminal state.
                if (!body.append("CANDIDATE_TOKEN ${token}\nTERMINAL_STATE UNKNOWN")) {
                    return sharedOperationErrorPayload("response_too_large")
                }
            }
            if (!body.append("\nEND")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            return body.toString()
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    /// ONE atomic snapshot from the provider, with the endpoint epoch attached
    /// so a reader can tell which endpoint the stream identity belongs to.
    private func dispatchGeneratedUiSnapshot(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        if (lines.size != 3 || lines[2] != "GET_GENERATED_UI_SNAPSHOT") {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- generatedUiProvider) {
            let payload = provider.snapshotPayload()
            if (payload.size <= 0) {
                return sharedOperationErrorPayload("generated_ui_unavailable")
            }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return sharedOperationTextPayload("GENERATED_UI_SNAPSHOT",
                "ENDPOINT_EPOCH ${request.generation()}\nENDPOINT_INSTANCE ${request.instance}\nENDPOINT_BIND_GENERATION ${request.generation()}\n${payload}")
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    /// Bounded change read. A provider without the observation seam is
    /// unavailable, not "no changes": those are different facts.
    private func dispatchGeneratedUiChanges(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        let header = lines[2].split(" ")
        // COMMAND <stream_epoch> <cursor>
        if (lines.size != 3 || header.size != 3 || header[0] != "GET_GENERATED_UI_CHANGES" ||
            !isSafeInteger(header[1]) || !isSafeInteger(header[2])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- generatedUiProvider) {
            let payload = provider.changesPayload(parseInt64OrZero(header[1]),
                parseInt64OrZero(header[2]))
            if (payload.size <= 0) {
                return sharedOperationErrorPayload("generated_ui_unavailable")
            }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return sharedOperationTextPayload("GENERATED_UI_CHANGES",
                "ENDPOINT_EPOCH ${request.generation()}\nENDPOINT_INSTANCE ${request.instance}\nENDPOINT_BIND_GENERATION ${request.generation()}\n${payload}")
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    /// ONE guarded snapshot section. The provider decides whether the cursor
    /// still matches; the transport only carries the answer.
    private func dispatchGeneratedUiSection(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        let header = lines[2].split(" ")
        // COMMAND <section> <expected_cursor>
        if (lines.size != 3 || header.size != 3 || header[0] != "GET_GENERATED_UI_SECTION" ||
            !isSafeInteger(header[2])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        let section = header[1]
        // STYLES is a section of its own: a client that observed a style
        // definition change re-reads the directory without pulling a tree.
        if (section != "FIELDS" && section != "STRUCTURE" && section != "INSTANCES" &&
            section != "STYLES" && section != "EFFECTS" && section != "PLATFORM") {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- generatedUiProvider) {
            let payload = provider.sectionPayload(section, parseInt64OrZero(header[2]))
            if (payload.size <= 0) {
                return sharedOperationErrorPayload("generated_ui_unavailable")
            }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return sharedOperationTextPayload("GENERATED_UI_SECTION",
                "ENDPOINT_EPOCH ${request.generation()}\nENDPOINT_INSTANCE ${request.instance}\nENDPOINT_BIND_GENERATION ${request.generation()}\n${payload}")
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    private func dispatchGeneratedUiStructure(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        if (lines.size != 3 || lines[2] != "GET_GENERATED_UI_STRUCTURE") {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- generatedUiProvider) {
            let payload = provider.acceptedStructurePayload()
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            let body = CjguiSharedOperationBoundedTextBuilder()
            if (!body.append(
                "PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND GENERATED_UI_STRUCTURE\n" +
                "STRUCTURE_VERSION ${provider.acceptedStructureVersion()}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (!body.append("CANDIDATE_VERSION ${provider.candidateStructureVersion()}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (!body.append(
                "SCENE_STATE ${if (provider.sceneState().size > 0) { provider.sceneState() } else { "none" }}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (!body.append("STRUCTURE_LENGTH ${payload.size}\n")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (!body.append(payload)) {
                return sharedOperationErrorPayload("response_too_large")
            }
            if (!body.append("\nEND")) {
                return sharedOperationErrorPayload("response_too_large")
            }
            return body.toString()
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    private func dispatchGeneratedUiSubmit(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("SUBMIT_GENERATED_UI")) {
            return sharedOperationErrorPayload("unauthorized_action")
        }
        let header = lines[2].split(" ")
        if (lines.size < 4 || header.size != 2 || header[0] != "SUBMIT_GENERATED_UI" ||
            !isSafeInteger(header[1])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- generatedUiProvider) {
            // Everything after the header line is the candidate payload.
            let builder = StringBuilder()
            var index: Int64 = 3
            while (index < lines.size) {
                if (index > 3) { builder.append("\n") }
                builder.append(lines[index])
                index += 1
            }
            let candidate = builder.toString()
            if (candidate.size <= 0 || candidate.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            let result = provider.submitStructure(candidate, parseInt64OrZero(header[1]))
            return generatedUiSubmissionReply(result, request)
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    private func dispatchTargetedGeneratedUiTargets(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        if (lines.size != 3) { return sharedOperationErrorPayload("invalid_request") }
        if (let Some(provider) <- targetedGeneratedUiProvider) {
            let payload = provider.uiTargetsPayload()
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return targetedUiPayload("GENERATED_UI_TARGETS", payload, request)
        }
        return sharedOperationErrorPayload("targeted_generated_ui_unavailable")
    }

    private func targetedUiPayload(kind: String, payload: String, request: CjguiGeneratedUiRequest): String {
        let body = CjguiSharedOperationBoundedTextBuilder()
        if (!body.append("PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND ${kind}\n" +
            "ENDPOINT_EPOCH ${request.generation()}\nENDPOINT_INSTANCE ${request.instance}\n" +
            "ENDPOINT_BIND_GENERATION ${request.generation()}\n" +
            "PAYLOAD_LENGTH ${payload.size}\n${payload}\nEND")) {
            return sharedOperationErrorPayload("response_too_large")
        }
        return body.toString()
    }

    private func dispatchTargetedGeneratedUiCapabilities(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || parts.size != 2 || parts[0] != "GET_GENERATED_UI_TARGET_CAPABILITIES" ||
            !isSafeTargetToken(parts[1])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- targetedGeneratedUiProvider) {
            let payload = provider.targetedCapabilitiesPayload(parts[1])
            if (payload.size == 0) { return sharedOperationErrorPayload("unknown_target") }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return targetedUiPayload("GENERATED_UI_TARGET_CAPABILITIES", payload, request)
        }
        return sharedOperationErrorPayload("targeted_generated_ui_unavailable")
    }

    private func dispatchTargetedGeneratedUiStructure(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || parts.size != 2 || parts[0] != "GET_GENERATED_UI_TARGET_STRUCTURE" ||
            !isSafeTargetToken(parts[1])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- targetedGeneratedUiProvider) {
            let payload = provider.targetedStructurePayload(parts[1])
            if (payload.size == 0) { return sharedOperationErrorPayload("unknown_target") }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return targetedUiPayload("GENERATED_UI_TARGET_STRUCTURE", payload, request)
        }
        return sharedOperationErrorPayload("targeted_generated_ui_unavailable")
    }

    private func dispatchTargetedGeneratedUiCandidate(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || parts.size != 3 || parts[0] != "GET_GENERATED_UI_TARGET_CANDIDATE" ||
            !isSafeTargetToken(parts[1]) || !isSafeInteger(parts[2])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- targetedGeneratedUiProvider) {
            let payload = provider.targetedCandidateTicketPayload(parts[1], parseInt64OrZero(parts[2]))
            if (payload.size == 0) { return sharedOperationErrorPayload("unknown_candidate") }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return targetedUiPayload("GENERATED_UI_TARGET_CANDIDATE", payload, request)
        }
        return sharedOperationErrorPayload("targeted_generated_ui_unavailable")
    }

    private func dispatchTargetedGeneratedUiSubmit(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("SUBMIT_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let header = lines[2].split(" ")
        if (lines.size < 4 || header.size != 3 || header[0] != "SUBMIT_GENERATED_UI_TARGET" ||
            !isSafeTargetToken(header[1]) || !isSafeInteger(header[2])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (let Some(provider) <- targetedGeneratedUiProvider) {
            let builder = StringBuilder()
            var index: Int64 = 3
            while (index < lines.size) {
                if (index > 3) { builder.append("\n") }
                builder.append(lines[index])
                index += 1
            }
            let candidate = builder.toString()
            if (candidate.size <= 0 || candidate.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            let result = provider.targetedSubmitStructure(header[1], candidate, parseInt64OrZero(header[2]))
            return generatedUiSubmissionReply(result, request)
        }
        return sharedOperationErrorPayload("targeted_generated_ui_unavailable")
    }

    private func isSafeTargetToken(token: String): Bool {
        if (token.size == 0 || token.size > 160) { return false }
        for (byte in token.toArray()) {
            let ok = (byte >= 0x30u8 && byte <= 0x39u8) || (byte >= 0x41u8 && byte <= 0x5Au8) ||
                (byte >= 0x61u8 && byte <= 0x7Au8) || byte == 0x2Du8 || byte == 0x5Fu8 || byte == 0x3Au8
            if (!ok) { return false }
        }
        return true
    }

    /// Resolve a live target to the SAME provider that owns its scene. The
    /// transport never guesses from focus or array order: an unknown/retired
    /// token stays unknown.
    private func targetedResolvedProvider(token: String): ?CjguiSharedOperationGeneratedUiProvider {
        if (let Some(targeted) <- targetedGeneratedUiProvider) {
            return targeted.targetedResolve(token)
        }
        return None
    }

    /// Legacy generated-UI reads carry no target. When only the targeted
    /// catalog exists with more than one live target, the request is refused
    /// as ambiguous instead of being answered by a first/current window.
    private func legacyGeneratedUiUnavailable(): String {
        if (let Some(targeted) <- targetedGeneratedUiProvider) {
            var count: Int64 = 0
            for (line in targeted.uiTargetsPayload().split("\n")) {
                if (line.startsWith("TARGET ")) { count += 1 }
            }
            if (count > 1) { return sharedOperationErrorPayload("ambiguous_target") }
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    private func dispatchTargetedGeneratedUiFields(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || (parts.size != 2 && parts.size != 4) ||
            parts[0] != "GET_GENERATED_UI_TARGET_FIELDS" || !isSafeTargetToken(parts[1])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        let provider = match (targetedResolvedProvider(parts[1])) {
            case Some(value) => value
            case None => return sharedOperationErrorPayload("unknown_target")
        }
        var payload = ""
        if (parts.size == 2) {
            payload = provider.fieldsPayload()
        } else if (parts[2] == "INSTANCE") {
            if (!isSafeSelectionKey(parts[3])) { return sharedOperationErrorPayload("invalid_request") }
            let owner = provider.instanceOwnerResourceId(parts[3])
            if (owner >= 0 && !request.authorization().permitsResource("GET_GENERATED_UI", owner)) {
                return sharedOperationErrorPayload("unauthorized_resource")
            }
            payload = provider.fieldsPayload(parts[3], authorizedOwner: owner)
            if (payload.size == 0) { return sharedOperationErrorPayload("unknown_instance") }
        } else if (parts[2] == "OWNER") {
            let owner = match (Int64.tryParse(parts[3])) {
                case Some(value) => value
                case None => return sharedOperationErrorPayload("invalid_request")
            }
            if (!request.authorization().permitsResource("GET_GENERATED_UI", owner)) {
                return sharedOperationErrorPayload("unauthorized_resource")
            }
            let (fields, ambiguous) = provider.readFieldsForOwner(owner)
            if (ambiguous) { return sharedOperationErrorPayload("ambiguous_owner") }
            payload = fields
            if (payload.size == 0) { return sharedOperationErrorPayload("unknown_owner") }
        } else {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
            return sharedOperationErrorPayload("generated_ui_payload_too_large")
        }
        return targetedUiPayload("GENERATED_UI_TARGET_FIELDS", "TARGET ${parts[1]}\n${payload}", request)
    }

    private func dispatchTargetedGeneratedUiInstances(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || parts.size != 2 || parts[0] != "GET_GENERATED_UI_TARGET_INSTANCES" ||
            !isSafeTargetToken(parts[1])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        let provider = match (targetedResolvedProvider(parts[1])) {
            case Some(value) => value
            case None => return sharedOperationErrorPayload("unknown_target")
        }
        let payload = provider.acceptedInstancesPayload()
        if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
            return sharedOperationErrorPayload("generated_ui_payload_too_large")
        }
        let body = CjguiSharedOperationBoundedTextBuilder()
        if (!body.append("TARGET ${parts[1]}\nSTRUCTURE_VERSION ${provider.acceptedStructureVersion()}\n")) {
            return sharedOperationErrorPayload("response_too_large")
        }
        if (!body.append("CANDIDATE_VERSION ${provider.candidateStructureVersion()}\n")) {
            return sharedOperationErrorPayload("response_too_large")
        }
        if (!body.append(
            "SCENE_STATE ${if (provider.sceneState().size > 0) { provider.sceneState() } else { "none" }}\n")) {
            return sharedOperationErrorPayload("response_too_large")
        }
        if (!body.append("INSTANCE_LENGTH ${payload.size}\n")) { return sharedOperationErrorPayload("response_too_large") }
        if (payload.size > 0) {
            if (!body.append(payload) || !body.append("\nEND")) { return sharedOperationErrorPayload("response_too_large") }
        } else {
            if (!body.append("END")) { return sharedOperationErrorPayload("response_too_large") }
        }
        return targetedUiPayload("GENERATED_UI_TARGET_INSTANCES", body.toString(), request)
    }

    private func dispatchTargetedGeneratedUiSnapshot(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || parts.size != 2 || parts[0] != "GET_GENERATED_UI_TARGET_SNAPSHOT" ||
            !isSafeTargetToken(parts[1])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        let provider = match (targetedResolvedProvider(parts[1])) {
            case Some(value) => value
            case None => return sharedOperationErrorPayload("unknown_target")
        }
        let payload = provider.snapshotPayload()
        if (payload.size <= 0) { return sharedOperationErrorPayload("generated_ui_unavailable") }
        if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
            return sharedOperationErrorPayload("generated_ui_payload_too_large")
        }
        return targetedUiPayload("GENERATED_UI_TARGET_SNAPSHOT", "TARGET ${parts[1]}\n${payload}", request)
    }

    private func dispatchTargetedGeneratedUiChanges(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || parts.size != 4 || parts[0] != "GET_GENERATED_UI_TARGET_CHANGES" ||
            !isSafeTargetToken(parts[1]) || !isSafeInteger(parts[2]) || !isSafeInteger(parts[3])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        let provider = match (targetedResolvedProvider(parts[1])) {
            case Some(value) => value
            case None => return sharedOperationErrorPayload("unknown_target")
        }
        let payload = provider.changesPayload(parseInt64OrZero(parts[2]), parseInt64OrZero(parts[3]))
        if (payload.size <= 0) { return sharedOperationErrorPayload("generated_ui_unavailable") }
        if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
            return sharedOperationErrorPayload("generated_ui_payload_too_large")
        }
        return targetedUiPayload("GENERATED_UI_TARGET_CHANGES", "TARGET ${parts[1]}\n${payload}", request)
    }

    private func dispatchTargetedGeneratedUiSection(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || parts.size != 4 || parts[0] != "GET_GENERATED_UI_TARGET_SECTION" ||
            !isSafeTargetToken(parts[1]) || !isSafeInteger(parts[3])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        let section = parts[2]
        if (section != "FIELDS" && section != "STRUCTURE" && section != "INSTANCES" &&
            section != "STYLES" && section != "EFFECTS" && section != "PLATFORM") {
            return sharedOperationErrorPayload("invalid_request")
        }
        let provider = match (targetedResolvedProvider(parts[1])) {
            case Some(value) => value
            case None => return sharedOperationErrorPayload("unknown_target")
        }
        let payload = provider.sectionPayload(section, parseInt64OrZero(parts[3]))
        if (payload.size <= 0) { return sharedOperationErrorPayload("generated_ui_unavailable") }
        if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
            return sharedOperationErrorPayload("generated_ui_payload_too_large")
        }
        return targetedUiPayload("GENERATED_UI_TARGET_SECTION", "TARGET ${parts[1]}\n${payload}", request)
    }

    private func dispatchTargetedGeneratedUiHistory(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let parts = lines[2].split(" ")
        if (lines.size != 3 || parts.size != 2 || parts[0] != "GET_GENERATED_UI_TARGET_HISTORY" ||
            !isSafeTargetToken(parts[1])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        let provider = match (targetedResolvedProvider(parts[1])) {
            case Some(value) => value
            case None => return sharedOperationErrorPayload("unknown_target")
        }
        let payload = provider.uiDocumentHistoryPayload()
        if (payload.size == 0) { return sharedOperationErrorPayload("ui_document_history_unavailable") }
        if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
            return sharedOperationErrorPayload("generated_ui_payload_too_large")
        }
        return targetedUiPayload("GENERATED_UI_TARGET_HISTORY", "TARGET ${parts[1]}\n${payload}", request)
    }

    private func dispatchTargetedGeneratedUiHistoryAction(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("SUBMIT_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let h = lines[2].split(" ")
        // SUBMIT_GENERATED_UI_TARGET_HISTORY <target> <action> <version> <digest> <surface> <history_epoch>
        if (lines.size != 3 || h.size != 7 || h[0] != "SUBMIT_GENERATED_UI_TARGET_HISTORY" ||
            !isSafeTargetToken(h[1]) || (h[2] != "UI_DOC_UNDO" && h[2] != "UI_DOC_REDO") ||
            !isSafeInteger(h[3]) || !isSafeInteger(h[5]) || !isSafeInteger(h[6])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (parseInt64OrZero(h[3]) < 0 || parseInt64OrZero(h[5]) <= 0 ||
            parseInt64OrZero(h[6]) <= 0 || h[4].size != 64) {
            return sharedOperationErrorPayload("invalid_request")
        }
        for (byte in h[4].toArray()) {
            if (!((byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102))) {
                return sharedOperationErrorPayload("invalid_request")
            }
        }
        let provider = match (targetedResolvedProvider(h[1])) {
            case Some(value) => value
            case None => return sharedOperationErrorPayload("unknown_target")
        }
        let result = provider.submitUiDocumentHistory(h[2], parseInt64OrZero(h[3]), h[4],
            parseInt64OrZero(h[5]), parseInt64OrZero(h[6]))
        return generatedUiSubmissionReply(result, request)
    }

    private func generatedUiSubmissionReply(result: CjguiSharedOperationGeneratedUiSubmit, request: CjguiGeneratedUiRequest): String {
        if (result.accepted) {
            // An accepted structure is an external mutation of this
            // window's declarations: request the same bounded refresh the
            // business-action path uses.
            request.refresh()
        }
        let body = CjguiSharedOperationBoundedTextBuilder()
        if (!body.append(
            "PROTOCOL ${CJGUI_SHARED_OPERATION_PROTOCOL}\nKIND GENERATED_UI_SUBMIT\n" +
            "APPLIED ${result.accepted}\nREASON ${if (result.reason.size > 0) { result.reason } else { "none" }}\n" +
            "PATH ${if (result.path.size > 0) { result.path } else { "none" }}\n" +
            "VERSION_BEFORE ${result.versionBefore}\nVERSION_AFTER ${result.versionAfter}\n" +
            // Candidate receipt and scene acceptance are reported
            // separately: VERSION_AFTER stays the scene-accepted version,
            // so a client cannot read a received candidate as an accepted
            // interface.
            "CANDIDATE_ACCEPTED ${result.candidateAccepted}\n" +
            "SCENE_ACCEPTED ${result.sceneAccepted}\n" +
            "CANDIDATE_VERSION ${result.candidateVersion}\n" +
            // The attempt token and the endpoint it belongs to travel with
            // the reply: they are the caller's ONLY way to ask later what
            // happened to this exact submission.
            "ENDPOINT_EPOCH ${request.generation()}\nENDPOINT_INSTANCE ${request.instance}\nENDPOINT_BIND_GENERATION ${request.generation()}\n" +
            "CANDIDATE_TOKEN ${result.candidateToken}\n" +
            "RECEIPT ${if (result.receipt.size > 0) { result.receipt } else { "none" }}\nEND")) {
            return sharedOperationErrorPayload("response_too_large")
        }
        return body.toString()
    }

    private func dispatchGeneratedUiHistory(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("GET_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        if (lines.size != 3) { return sharedOperationErrorPayload("invalid_request") }
        if (let Some(provider) <- generatedUiProvider) {
            let payload = provider.uiDocumentHistoryPayload()
            if (payload.size == 0) { return sharedOperationErrorPayload("ui_document_history_unavailable") }
            if (payload.size > CJGUI_SHARED_OPERATION_MAX_GENERATED_UI_BYTES) {
                return sharedOperationErrorPayload("generated_ui_payload_too_large")
            }
            return sharedOperationTextPayload("GENERATED_UI_HISTORY", payload, endpointHeader: request.endpointHeader())
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

    private func dispatchGeneratedUiHistoryAction(lines: Array<String>, request: CjguiGeneratedUiRequest): String {
        if (!request.authorization().permitsAction("SUBMIT_GENERATED_UI")) { return sharedOperationErrorPayload("unauthorized_action") }
        let h = lines[2].split(" ")
        if (lines.size != 3 || h.size != 8 || (h[1] != "UI_DOC_UNDO" && h[1] != "UI_DOC_REDO") ||
            !isSafeInteger(h[2]) || !isSafeInteger(h[4]) || !isSafeInteger(h[5]) || !isSafeInteger(h[7])) {
            return sharedOperationErrorPayload("invalid_request")
        }
        if (h[6] != request.instance || parseInt64OrZero(h[7]) != request.generation()) {
            return sharedOperationErrorPayload("endpoint_replaced")
        }
        if (parseInt64OrZero(h[2]) < 0 || parseInt64OrZero(h[4]) <= 0 ||
            parseInt64OrZero(h[5]) <= 0 || h[3].size != 64) { return sharedOperationErrorPayload("invalid_request") }
        for (byte in h[3].toArray()) {
            if (!((byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102))) {
                return sharedOperationErrorPayload("invalid_request")
            }
        }
        if (let Some(provider) <- generatedUiProvider) {
            let result = provider.submitUiDocumentHistory(h[1], parseInt64OrZero(h[2]), h[3],
                parseInt64OrZero(h[4]), parseInt64OrZero(h[5]))
            return generatedUiSubmissionReply(result, request)
        }
        return sharedOperationErrorPayload("generated_ui_unavailable")
    }

}

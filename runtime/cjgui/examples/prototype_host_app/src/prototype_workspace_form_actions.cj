package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*

private let prototypeWorkspaceFormActions = ["EDIT_DRAFT_TEXT", "EDIT_DRAFT_BOOLEAN", "APPLY_DRAFT", "CANCEL_DRAFT"]

func prototypeIsWorkspaceFormAction(name: String): Bool {
    for (action in prototypeWorkspaceFormActions) {
        if (action == name) { return true }
    }
    return false
}

func prototypeWorkspaceFormActionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
    let result = ArrayList<CjguiSharedOperationActionDescriptor>()
    for (name in prototypeWorkspaceFormActions) {
        let parameters = ArrayList<CjguiSharedOperationParameterDescriptor>([
            CjguiSharedOperationParameterDescriptor("region", "STRING", true),
            CjguiSharedOperationParameterDescriptor("instance", "STRING", false)])
        match (name) {
            case "EDIT_DRAFT_TEXT" =>
                parameters.add(CjguiSharedOperationParameterDescriptor("field", "STRING", true))
                parameters.add(CjguiSharedOperationParameterDescriptor("text", "STRING", true))
            case "EDIT_DRAFT_BOOLEAN" =>
                parameters.add(CjguiSharedOperationParameterDescriptor("field", "STRING", true))
                parameters.add(CjguiSharedOperationParameterDescriptor("value", "BOOLEAN", true))
            case _ => ()
        }
        result.add(CjguiSharedOperationActionDescriptor(name, name, parameters, 1, 1))
    }
    return result
}

/// Ordinary INVOKE, addressed by the public region token and the numeric
/// business target published by that region. Re-resolve both before using the
/// same binding that dispatches a rendered form's controls.
func prototypeInvokeWorkspaceForm(runtime: PrototypeWorkspaceRegionRuntime,
    invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
    let instance = prototypeArgument(invocation, "instance")
    let binding = runtime.regionBinding
    let feedback = match (if (instance.isEmpty()) { binding.formFeedback() } else { binding.formFeedback(instance) }) {
        case Some(value) => value
        case None => return CjguiSharedOperationActionResult(false, false, 0, 0, "unknown_owner")
    }
    let before = feedback.snapshot.contextVersion
    let owner = feedback.ownerResourceId
    if (invocation.targetResourceIds.size != 1 || invocation.targetResourceIds[0] != owner ||
        (!instance.isEmpty() && runtime.region.instanceOwnerResourceId(instance) != owner)) {
        return CjguiSharedOperationActionResult(false, false, before, before, "unknown_owner")
    }
    if (invocation.expectedVersion != before) {
        return CjguiSharedOperationActionResult(false, true, before, before, "stale_version")
    }
    let action = invocation.actionName
    let result = if (action == "APPLY_DRAFT" || action == "CANCEL_DRAFT") {
        let availability = feedback.actionAvailability(action)
        if (!availability.known || !availability.isAvailable) {
            CjguiGeneratedUiActionResult(false, availability.reason)
        } else {
            binding.executeAction(action, "", instance)
        }
    } else {
        let field = prototypeArgument(invocation, "field")
        let available = feedback.fieldAvailability(field)
        if (!available.known || !available.isAvailable) {
            CjguiGeneratedUiActionResult(false, available.reason)
        } else {
            let argumentName = if (action == "EDIT_DRAFT_TEXT") { "text" } else { "value" }
            var applied = false
            for (argument in invocation.arguments) {
                if (argument.name == argumentName) {
                    applied = binding.applyFieldIntent(CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT,
                        "", "external", fieldId: field, writerOperation: action, ownerTargetResourceId: owner,
                        argumentName: argumentName, value: argument.value, instanceKey: instance)).didApply
                    break
                }
            }
            CjguiGeneratedUiActionResult(applied, if (applied) { "" } else { "form_edit_refused" })
        }
    }
    let after = (if (instance.isEmpty()) { binding.formFeedback() } else { binding.formFeedback(instance) })
        .map({ value => value.snapshot.contextVersion }) ?? before
    let reason = if (result.applied) { "none" } else if (result.reason.isEmpty()) { "form_action_refused" } else { result.reason }
    return CjguiSharedOperationActionResult(result.applied, false, before, after, reason)
}

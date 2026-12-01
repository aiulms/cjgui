package cjgui

struct CjguiInternalInputIntentSource {
    let isSynthetic: Bool
    let isPlatformOrigin: Bool
    let isUserOrigin: Bool

    init() {
        this.isSynthetic = true
        this.isPlatformOrigin = false
        this.isUserOrigin = false
    }

    init(
        isSynthetic: Bool,
        isPlatformOrigin: Bool,
        isUserOrigin: Bool
    ) {
        this.isSynthetic = isSynthetic
        this.isPlatformOrigin = isPlatformOrigin
        this.isUserOrigin = isUserOrigin
    }
}

// 内部 input intent kind:
// - 这是脱水 kind facts, 不是 platform event object。
// - 默认 activation intent 只作为 internal ingress sanity baseline。

struct CjguiInternalInputIntentKind {
    let isActivationIntent: Bool
    let isTextIntent: Bool
    let isPointerIntent: Bool
    let isLifecycleIntent: Bool

    init() {
        this.isActivationIntent = true
        this.isTextIntent = false
        this.isPointerIntent = false
        this.isLifecycleIntent = false
    }

    init(
        isActivationIntent: Bool,
        isTextIntent: Bool,
        isPointerIntent: Bool,
        isLifecycleIntent: Bool
    ) {
        this.isActivationIntent = isActivationIntent
        this.isTextIntent = isTextIntent
        this.isPointerIntent = isPointerIntent
        this.isLifecycleIntent = isLifecycleIntent
    }
}

// 内部 input intent:
// - 这是 runtime ingress 的脱水 value model。
// - 它不表示平台事件对象、queue item、scheduler tick 或 runtime cycle request。

struct CjguiInternalInputIntent {
    let source: CjguiInternalInputIntentSource
    let kind: CjguiInternalInputIntentKind
    let isInputIntentPresent: Bool

    init(
        source: CjguiInternalInputIntentSource,
        kind: CjguiInternalInputIntentKind,
        isInputIntentPresent: Bool
    ) {
        this.source = source
        this.kind = kind
        this.isInputIntentPresent = isInputIntentPresent
    }
}

// 内部 input intent admission:
// - 这是 admission summary, 不是 queue admission、event loop admission 或 public API。
// - 它只消费 input intent value, 不执行 runtime cycle / step。

struct CjguiInternalInputIntentAdmission {
    let intent: CjguiInternalInputIntent
    let canAdmitInputIntent: Bool
    let shouldDeferInputIntent: Bool
    let shouldReportInputIntentBlocked: Bool

    init(
        intent: CjguiInternalInputIntent,
        canAdmitInputIntent: Bool,
        shouldDeferInputIntent: Bool,
        shouldReportInputIntentBlocked: Bool
    ) {
        this.intent = intent
        this.canAdmitInputIntent = canAdmitInputIntent
        this.shouldDeferInputIntent = shouldDeferInputIntent
        this.shouldReportInputIntentBlocked = shouldReportInputIntentBlocked
    }
}

// 内部 input routing result:
// - 它只消费 input intent admission, 表达 future runtime ingress candidate。
// - didPreserveInputIntent 只是把脱水 intent 作为 candidate 继续携带,
//   不是 enqueue、event dispatch、scheduler tick 或 runtime cycle execution。

struct CjguiInternalInputRoutingResult {
    let admission: CjguiInternalInputIntentAdmission
    let isRuntimeIngressCandidate: Bool
    let shouldDeferInputRouting: Bool
    let shouldReportInputRoutingBlocked: Bool
    let didPreserveInputIntent: Bool

    init(
        admission: CjguiInternalInputIntentAdmission,
        isRuntimeIngressCandidate: Bool,
        shouldDeferInputRouting: Bool,
        shouldReportInputRoutingBlocked: Bool,
        didPreserveInputIntent: Bool
    ) {
        this.admission = admission
        this.isRuntimeIngressCandidate = isRuntimeIngressCandidate
        this.shouldDeferInputRouting = shouldDeferInputRouting
        this.shouldReportInputRoutingBlocked = shouldReportInputRoutingBlocked
        this.didPreserveInputIntent = didPreserveInputIntent
    }
}

// 内部 input-to-runtime ingress:
// - 它把脱水 input routing candidate 与 runtime state boundary context 合成 acceptance value。
// - didPreserveRuntimeIngressCandidate 只表示二者作为 candidate 一起携带,
//   不是 enqueue、dispatch、scheduler tick、state write 或 runtime cycle execution。

struct CjguiInternalInputRuntimeIngress {
    let routing: CjguiInternalInputRoutingResult
    let stateTransition: CjguiInternalRuntimeStateStoreTransition
    let canEnterRuntimeIngress: Bool
    let shouldDeferRuntimeIngress: Bool
    let shouldReportRuntimeIngressBlocked: Bool
    let didPreserveRuntimeIngressCandidate: Bool

    init(
        routing: CjguiInternalInputRoutingResult,
        stateTransition: CjguiInternalRuntimeStateStoreTransition,
        canEnterRuntimeIngress: Bool,
        shouldDeferRuntimeIngress: Bool,
        shouldReportRuntimeIngressBlocked: Bool,
        didPreserveRuntimeIngressCandidate: Bool
    ) {
        this.routing = routing
        this.stateTransition = stateTransition
        this.canEnterRuntimeIngress = canEnterRuntimeIngress
        this.shouldDeferRuntimeIngress = shouldDeferRuntimeIngress
        this.shouldReportRuntimeIngressBlocked = shouldReportRuntimeIngressBlocked
        this.didPreserveRuntimeIngressCandidate = didPreserveRuntimeIngressCandidate
    }
}

func cjguiInternalDefaultInputIntentSource(): CjguiInternalInputIntentSource {
    return CjguiInternalInputIntentSource()
}

func cjguiInternalDefaultInputIntentKind(): CjguiInternalInputIntentKind {
    return CjguiInternalInputIntentKind()
}

func cjguiInternalBuildInputIntent(
    source: CjguiInternalInputIntentSource,
    kind: CjguiInternalInputIntentKind,
    isInputIntentPresent: Bool
): CjguiInternalInputIntent {
    return CjguiInternalInputIntent(
        source,
        kind,
        isInputIntentPresent
    )
}

func cjguiInternalInputIntentSourceIsValid(
    source: CjguiInternalInputIntentSource
): Bool {
    let syntheticOnly = source.isSynthetic &&
        source.isPlatformOrigin == false &&
        source.isUserOrigin == false
    let platformOnly = source.isSynthetic == false &&
        source.isPlatformOrigin &&
        source.isUserOrigin == false
    let userOnly = source.isSynthetic == false &&
        source.isPlatformOrigin == false &&
        source.isUserOrigin
    return syntheticOnly || platformOnly || userOnly
}

func cjguiInternalInputIntentKindIsValid(
    kind: CjguiInternalInputIntentKind
): Bool {
    let activationOnly = kind.isActivationIntent &&
        kind.isTextIntent == false &&
        kind.isPointerIntent == false &&
        kind.isLifecycleIntent == false
    let textOnly = kind.isActivationIntent == false &&
        kind.isTextIntent &&
        kind.isPointerIntent == false &&
        kind.isLifecycleIntent == false
    let pointerOnly = kind.isActivationIntent == false &&
        kind.isTextIntent == false &&
        kind.isPointerIntent &&
        kind.isLifecycleIntent == false
    let lifecycleOnly = kind.isActivationIntent == false &&
        kind.isTextIntent == false &&
        kind.isPointerIntent == false &&
        kind.isLifecycleIntent
    return activationOnly || textOnly || pointerOnly || lifecycleOnly
}

func cjguiInternalEvaluateInputIntentAdmission(
    intent: CjguiInternalInputIntent
): CjguiInternalInputIntentAdmission {
    if (intent.isInputIntentPresent == false) {
        return CjguiInternalInputIntentAdmission(
            intent,
            false,
            true,
            false
        )
    }
    if (
        cjguiInternalInputIntentSourceIsValid(intent.source) &&
        cjguiInternalInputIntentKindIsValid(intent.kind)
    ) {
        return CjguiInternalInputIntentAdmission(
            intent,
            true,
            false,
            false
        )
    }
    return CjguiInternalInputIntentAdmission(
        intent,
        false,
        false,
        true
    )
}

func cjguiInternalExecuteDefaultInputIntentAdmissionDraft(
): CjguiInternalInputIntentAdmission {
    let intent = cjguiInternalBuildInputIntent(
        cjguiInternalDefaultInputIntentSource(),
        cjguiInternalDefaultInputIntentKind(),
        true
    )
    return cjguiInternalEvaluateInputIntentAdmission(intent)
}

// 内部 input routing boundary:
// - 它只路由已脱水 admission facts。
// - 它不接平台事件、不写 queue / event loop / scheduler、不执行 cycle / step。

func cjguiInternalRouteInputIntentAdmission(
    admission: CjguiInternalInputIntentAdmission
): CjguiInternalInputRoutingResult {
    if (
        admission.canAdmitInputIntent &&
        admission.shouldDeferInputIntent == false &&
        admission.shouldReportInputIntentBlocked == false
    ) {
        return CjguiInternalInputRoutingResult(
            admission,
            true,
            false,
            false,
            true
        )
    }
    if (
        admission.canAdmitInputIntent == false &&
        admission.shouldDeferInputIntent &&
        admission.shouldReportInputIntentBlocked == false
    ) {
        return CjguiInternalInputRoutingResult(
            admission,
            false,
            true,
            false,
            false
        )
    }
    return CjguiInternalInputRoutingResult(
        admission,
        false,
        false,
        true,
        false
    )
}

func cjguiInternalExecuteDefaultInputRoutingDraft(
): CjguiInternalInputRoutingResult {
    let admission = cjguiInternalExecuteDefaultInputIntentAdmissionDraft()
    return cjguiInternalRouteInputIntentAdmission(admission)
}

// 内部 input-to-runtime ingress boundary:
// - 它只组合 routing result 与 state-store transition context。
// - 它不接平台事件、不写 queue / event loop / scheduler、不执行 cycle / step。

func cjguiInternalBuildInputRuntimeIngress(
    routing: CjguiInternalInputRoutingResult,
    stateTransition: CjguiInternalRuntimeStateStoreTransition
): CjguiInternalInputRuntimeIngress {
    let routingReady = routing.isRuntimeIngressCandidate &&
        routing.shouldDeferInputRouting == false &&
        routing.shouldReportInputRoutingBlocked == false &&
        routing.didPreserveInputIntent
    let routingDeferred = routing.isRuntimeIngressCandidate == false &&
        routing.didPreserveInputIntent == false &&
        routing.shouldDeferInputRouting &&
        routing.shouldReportInputRoutingBlocked == false
    let routingInconsistent = (
        routing.isRuntimeIngressCandidate &&
            (routing.shouldDeferInputRouting ||
                routing.shouldReportInputRoutingBlocked)
        ) ||
        (routing.didPreserveInputIntent &&
            routing.isRuntimeIngressCandidate == false) ||
        (routing.didPreserveInputIntent == false &&
            routing.isRuntimeIngressCandidate) ||
        (routing.shouldDeferInputRouting &&
            routing.shouldReportInputRoutingBlocked)
    let transitionReady = stateTransition.didTransitionRuntimeStateStore &&
        stateTransition.shouldDeferRuntimeStateStoreTransition == false &&
        stateTransition.shouldReportRuntimeStateStoreTransitionBlocked == false
    let transitionDeferred = stateTransition.didTransitionRuntimeStateStore == false &&
        stateTransition.shouldDeferRuntimeStateStoreTransition &&
        stateTransition.shouldReportRuntimeStateStoreTransitionBlocked == false
    let transitionInconsistent = (
        stateTransition.didTransitionRuntimeStateStore &&
            (stateTransition.shouldDeferRuntimeStateStoreTransition ||
                stateTransition.shouldReportRuntimeStateStoreTransitionBlocked)
        ) ||
        (stateTransition.shouldDeferRuntimeStateStoreTransition &&
            stateTransition.shouldReportRuntimeStateStoreTransitionBlocked)
    let canEnter = routingReady && transitionReady
    let shouldDefer = canEnter == false &&
        routingInconsistent == false &&
        transitionInconsistent == false &&
        routing.shouldReportInputRoutingBlocked == false &&
        stateTransition.shouldReportRuntimeStateStoreTransitionBlocked == false &&
        (routingDeferred || transitionDeferred)
    if (canEnter) {
        return CjguiInternalInputRuntimeIngress(
            routing,
            stateTransition,
            true,
            false,
            false,
            true
        )
    }
    return CjguiInternalInputRuntimeIngress(
        routing,
        stateTransition,
        false,
        shouldDefer,
        shouldDefer == false,
        false
    )
}

func cjguiInternalExecuteDefaultInputRuntimeIngressDraft(
): CjguiInternalInputRuntimeIngress {
    let routing = cjguiInternalExecuteDefaultInputRoutingDraft()
    let stateTransition = cjguiInternalExecuteDefaultRuntimeStateStoreTransitionDraft()
    return cjguiInternalBuildInputRuntimeIngress(
        routing,
        stateTransition
    )
}

// 内部 runtime step ready sanity helper:
// - 这是普通顶层函数, 使用默认 internal 可见性。
// - 它只复用既有 root state builder 与 first internal runtime step。
// - 它返回 step didAdvance Bool, 不新增 runtime behavior。
// - 它不改变 step behavior、root state shape、bootstrap builder behavior、
//   projection、coordination、constructor shape、public runtime API 或 public C ABI。

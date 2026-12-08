package cjgui


foreign {
    func cjgui_internal_renderer_request_application_stop(): Unit

    func cjgui_internal_renderer_complete_application_exit_request(): Unit

    func cjgui_internal_renderer_retain_application_exit_lifecycle_owner(): Unit

    func cjgui_internal_renderer_release_application_exit_lifecycle_owner(): Unit

    func cjgui_internal_renderer_has_unkeyed_application_exit_request(): UInt8

    func cjgui_internal_renderer_create(
        config: CPointer<CjguiInternalRendererConfig>,
        outStatus: CPointer<Int32>
    ): UInt64

    func cjgui_internal_renderer_coordinate_lifetime(session: UInt64,
        outSessionGeneration: CPointer<UInt64>): UInt64

    func cjgui_internal_renderer_owner_consumed_pointer_coordinate_lifetime(session: UInt64,
        outSessionGeneration: CPointer<UInt64>, outCoordinateEpoch: CPointer<UInt64>): Int32

    @When[os == "macOS" || os == "Windows" || cjgui_ohos_slider_capture == "on"]
    func cjgui_internal_renderer_owner_consumed_pointer_fifo(session: UInt64,
        generation: CPointer<UInt64>, binding: CPointer<UInt64>, first: CPointer<UInt64>,
        last: CPointer<UInt64>, previous: CPointer<UInt64>, phase: CPointer<UInt32>): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_pointer_begin_frame_retained(session: UInt64, publication: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_publish_pointer_begin_source(session: UInt64, generation: UInt64,
        publication: UInt64, scene: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_consume_pointer_begin_origin(session: UInt64, gesture: UInt64,
        origin: CPointer<CjguiInternalRendererPointerBeginOrigin>): Int32

    // 选区背景能力版本：macOS=2（AppKit 平台选区色），Windows=1、Linux=1
    // （显式选区色，无平台选区色）。Linux 侧 native sidecar 必须实现本符号并返回 1；
    // 返回 0 会让 composable_ui_window.cj 的候选场景整场被拒
    // （selection_background_backend_unsupported），不是少画一层背景。
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_selection_background_version(): UInt32

    func cjgui_internal_renderer_set_window_title(session: UInt64, title: CString): Int32

    func cjgui_internal_renderer_choose_directory(session: UInt64,
        outPath: CPointer<UInt8>, capacity: UInt32, outChosen: CPointer<UInt8>): Int32

    func cjgui_internal_renderer_copy_to_pasteboard(text: CPointer<UInt8>): Int32

    func cjgui_internal_renderer_stage_window_background(
        session: UInt64, projectionVersion: UInt64, mode: UInt32, colorScheme: UInt32
    ): Int32

    func cjgui_internal_renderer_window_background_snapshot(
        session: UInt64, outSnapshot: CPointer<CjguiInternalRendererWindowBackgroundSnapshot>
    ): Int32

    func cjgui_internal_renderer_set_composable_range_edit_delta(session: UInt64, enabled: Int32): Int32

    func cjgui_internal_renderer_set_composable_owned_text_session(
        session: UInt64,
        nodeId: UInt64,
        resourceId: Int64,
        nodeKind: UInt32,
        bindingEpoch: UInt64,
        enabled: Int32
    ): Int32

    func cjgui_internal_renderer_set_composable_context_menu_guard(
        session: UInt64,
        sceneVersion: UInt64,
        layerScope: UInt64,
        requestId: UInt64,
        layerNodeId: UInt64,
        resourceId: Int64,
        nodeKind: UInt32,
        x: Int64,
        y: Int64,
        width: Int64,
        height: Int64,
        enabled: UInt32
    ): Int32

    func cjgui_internal_renderer_recover_active_text_proxy(
        session: UInt64,
        nodeId: UInt64,
        resourceId: Int64,
        nodeKind: UInt32,
        acceptedValue: CString,
        outSelectionStart: CPointer<UInt32>,
        outSelectionEnd: CPointer<UInt32>
    ): Int32

    func cjgui_internal_renderer_present_clear(
        session: UInt64,
        color: CPointer<CjguiInternalRendererClearColor>,
        outObservation: CPointer<CjguiInternalRendererFrameObservation>
    ): Int32

    func cjgui_internal_renderer_begin_composable_preparation(session: UInt64, preparationId: UInt64,
        baseSceneVersion: UInt64, projectionVersion: UInt64, nodeCount: UInt32): Int32
    func cjgui_internal_renderer_prepare_composable_node(session: UInt64, preparationId: UInt64, nodeIndex: UInt32,
        node: CPointer<CjguiInternalRendererComposableNode>, geometry: CPointer<CjguiInternalRendererComposableGeometry>,
        label: CString, value: CString, semanticId: CString, bindingKey: CString, rowKey: CString,
        parentRowKey: CString, semanticLabel: CString, encodedRuns: CString): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_prepare_composable_image_node_resource(session: UInt64, preparationId: UInt64,
        index: UInt32, path: CString, identity: CString, version: UInt64): Int32
    @When[os == "macOS" || os == "Windows"]
    func cjgui_internal_renderer_prepare_composable_node_batch(session: UInt64, preparationId: UInt64,
        firstIndex: UInt32, count: UInt32, nodes: CPointer<CjguiInternalRendererComposableNode>,
        geometry: CPointer<CjguiInternalRendererComposableGeometry>, strings: CPointer<CString>,
        deadlineNs: UInt64, outCopied: CPointer<UInt32>): Int32
    @When[os == "macOS" || os == "Windows"]
    func cjgui_internal_renderer_reuse_composable_node_batch(session: UInt64, preparationId: UInt64,
        firstIndex: UInt32, count: UInt32, nodes: CPointer<CjguiInternalRendererComposableNode>,
        geometry: CPointer<CjguiInternalRendererComposableGeometry>, deadlineNs: UInt64,
        outReused: CPointer<UInt32>): Int32
    func cjgui_internal_renderer_advance_composable_preparation(session: UInt64, preparationId: UInt64,
        deadlineNs: UInt64, outReady: CPointer<UInt32>): Int32
    func cjgui_internal_renderer_promote_composable_preparation(session: UInt64, preparationId: UInt64): Int32
    func cjgui_internal_renderer_cancel_composable_preparation(session: UInt64, preparationId: UInt64): Int32

    func cjgui_internal_renderer_configure_composable_scene(
        session: UInt64,
        projectionVersion: UInt64,
        nodeCount: UInt32
    ): Int32

    func cjgui_internal_renderer_set_composable_scene_geometry(
        session: UInt64, projectionVersion: UInt64, nodeIndex: UInt32,
        geometry: CPointer<CjguiInternalRendererComposableGeometry>
    ): Int32

    func cjgui_internal_renderer_discard_composable_scene_candidate(session: UInt64): Int32

    func cjgui_internal_renderer_set_composable_scene_node(
        session: UInt64,
        nodeIndex: UInt32,
        node: CPointer<CjguiInternalRendererComposableNode>,
        label: CString,
        value: CString,
        imageResourcePath: CString,
        imageResourceId: CString,
        imageResourceVersion: UInt64
    ): Int32

    func cjgui_internal_renderer_set_composable_scene_node_bytes(
        session: UInt64, nodeIndex: UInt32, node: CPointer<CjguiInternalRendererComposableNode>,
        label: CString, value: CString, imageResourcePath: CString, imageResourceId: CString,
        imageResourceVersion: UInt64, bytes: CPointer<UInt8>, length: UInt32
    ): Int32

    func cjgui_internal_renderer_prepare_composable_png_transfer(
        session: UInt64, resourceIdentity: CString, bytes: CPointer<UInt8>, length: UInt32,
        outWidth: CPointer<UInt32>, outHeight: CPointer<UInt32>, outDecodeMicros: CPointer<UInt64>
    ): Int32
    func cjgui_internal_renderer_finish_composable_png_transfer(
        session: UInt64, resourceIdentity: CString, accepted: UInt8
    ): Int32

    func cjgui_internal_renderer_set_composable_node_semantic_identity(
        session: UInt64,
        nodeIndex: UInt32,
        semanticId: CString
    ): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_set_composable_node_semantic_help(session: UInt64, preparationId: UInt64,
        nodeIndex: UInt32, help: CString): Int32

    func cjgui_internal_renderer_set_composable_node_semantic_metadata(
        session: UInt64,
        nodeIndex: UInt32,
        bindingKey: CString,
        rowKey: CString,
        parentRowKey: CString,
        semanticLabel: CString
    ): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_set_composable_scene_node_batch(
        session: UInt64, projectionVersion: UInt64, firstIndex: UInt32, count: UInt32,
        nodes: CPointer<CjguiInternalRendererComposableNode>, nodeCount: UInt32,
        nodeSlots: CPointer<UInt32>, imageVersions: CPointer<UInt64>,
        geometry: CPointer<CjguiInternalRendererComposableGeometry>,
        flags: CPointer<UInt32>, stringBases: CPointer<UInt32>, stringCount: UInt32,
        strings: CPointer<CString>, byteOffsets: CPointer<UInt32>, byteLengths: CPointer<UInt32>,
        bytes: CPointer<UInt8>, byteLength: UInt32, deadlineNs: UInt64
    ): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_scene_transfer_entry_count(): UInt64

    func cjgui_internal_renderer_configure_composable_data_transfer(
        session: UInt64,
        projectionVersion: UInt64,
        itemCount: UInt32
    ): Int32

    func cjgui_internal_renderer_set_composable_data_transfer_item(
        session: UInt64,
        itemIndex: UInt32,
        item: CPointer<CjguiInternalRendererComposableDataTransferItem>,
        format: CString,
        payload: CString,
        sourceKind: CString,
        sourceIdentity: CString
    ): Int32

    func cjgui_internal_renderer_set_composable_data_transfer_item_bytes(
        session: UInt64, itemIndex: UInt32, bytes: CPointer<UInt8>, length: UInt32
    ): Int32

    func cjgui_internal_renderer_present_composable_scene(
        session: UInt64,
        outObservation: CPointer<CjguiInternalRendererFrameObservation>
    ): Int32

    func cjgui_internal_renderer_cancel_composition(
        session: UInt64,
        outHadMarked: CPointer<Int32>,
        outCancelReturned: CPointer<Int32>
    ): Int32

    func cjgui_internal_renderer_window_number(
        session: UInt64,
        outNumber: CPointer<Int64>
    ): Int32

    func cjgui_internal_renderer_observed_reduce_motion(
        outSeq: CPointer<UInt64>,
        outValue: CPointer<Int32>
    ): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_window_state(session: UInt64, words: CPointer<UInt64>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_request_full_screen(session: UInt64, enabled: UInt32): Int32

    func cjgui_internal_renderer_probe_image_texture(
        session: UInt64,
        nodeId: UInt64,
        outFound: CPointer<Int32>,
        outHasTexture: CPointer<Int32>,
        outCacheKeyLength: CPointer<Int32>,
        outFailed: CPointer<Int32>
    ): Int32

    func cjgui_internal_renderer_declare_input_caret(
        session: UInt64,
        nodeId: Int64,
        x: Float64,
        y: Float64,
        width: Float64,
        height: Float64
    ): Int32
    // A1 票据协议：查询原提交（只读终态，不 configure/build/Flush）与确认回执。
    func cjgui_internal_renderer_query_present(
        session: UInt64,
        ticketId: UInt64,
        outReceipt: CPointer<CjguiInternalRendererPresentReceipt>
    ): Int32

    func cjgui_internal_renderer_acknowledge_present(session: UInt64, ticketId: UInt64): Int32

    func cjgui_internal_renderer_present_ticket_stats(
        session: UInt64,
        out: CPointer<CjguiInternalRendererPresentTicketStats>
    ): Int32

    func cjgui_internal_renderer_configure_composable_command_menu(
        session: UInt64,
        projectionVersion: UInt64,
        itemCount: UInt32
    ): Int32

    func cjgui_internal_renderer_set_composable_command_menu_item(
        session: UInt64,
        itemIndex: UInt32,
        commandId: CString,
        title: CString,
        menuGroup: CString,
        shortcut: CString,
        menuSection: UInt32,
        focusScope: UInt64,
        enabled: UInt8,
        checked: UInt8,
        presentationOnly: UInt8
    ): Int32

    func cjgui_internal_renderer_commit_composable_command_menu(session: UInt64): Int32

    func cjgui_internal_renderer_prepare_composable_image_resource(
        session: UInt64,
        resourcePath: CString,
        resourceId: CString,
        resourceVersion: UInt64,
        outState: CPointer<UInt32>
    ): Int32

    func cjgui_internal_renderer_composable_image_resource_state(
        session: UInt64,
        resourcePath: CString,
        resourceId: CString,
        resourceVersion: UInt64,
        outState: CPointer<UInt32>
    ): Int32

    func cjgui_internal_renderer_composable_viewport(
        session: UInt64,
        outViewport: CPointer<CjguiInternalRendererViewport>
    ): Int32

    func cjgui_internal_renderer_composable_display_progress(
        session: UInt64,
        outProgress: CPointer<CjguiInternalRendererComposableDisplayProgress>
    ): Int32

    func cjgui_internal_renderer_diagnostic_node_geometry(
        session: UInt64, nodeIndex: UInt32,
        outGeometry: CPointer<CjguiInternalRendererDiagnosticNodeGeometry>
    ): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_diagnostic_text_layout(
        session: UInt64, sceneVersion: UInt64, nodeIndex: UInt32, nodeId: UInt64,
        outLayout: CPointer<CjguiInternalRendererDiagnosticTextLayout>
    ): Int32

    func cjgui_internal_renderer_diagnostic_resources(
        session: UInt64, outResources: CPointer<CjguiInternalRendererDiagnosticResources>
    ): Int32

    func cjgui_internal_renderer_diagnostic_workload(
        session: UInt64, outWorkload: CPointer<CjguiInternalRendererDiagnosticWorkload>
    ): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_workload_attempt_counts(session: UInt64,
        expectedGeneration: UInt64, outCounts: CPointer<CjguiInternalRendererWorkloadAttemptCounts>): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_diagnostic_scalar_snapshot(session: UInt64,
        expectedGeneration: UInt64, expectedSceneVersion: UInt64,
        outProgress: CPointer<CjguiInternalRendererComposableDisplayProgress>,
        outWorkload: CPointer<CjguiInternalRendererDiagnosticWorkload>,
        outTiming: CPointer<CjguiInternalRendererDiagnosticTiming>): Int32

    func cjgui_internal_renderer_set_diagnostic_timing(session: UInt64, enabled: UInt32): Int32

    // Internal, opt-in phase clock. Zero means diagnostics are disabled.
    func cjgui_internal_renderer_owner_trace_ns(): UInt64
    func cjgui_internal_renderer_owner_clock_ns(): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_trace_session_generation(session: UInt64): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_fallback_trace(session: UInt64, generation: UInt64, handoff: UInt64,
        preparation: UInt64, stage: UInt32, status: Int32, base: UInt64, target: UInt64,
        request: UInt64, binding: UInt64, transfer: UInt64, owner: Int64, context: Int64,
        nonce: UInt64, sequence: UInt64, sourceStart: UInt64, sourceEnd: UInt64, flags: UInt64): Unit
    func cjgui_internal_renderer_owner_thread_cpu_ns(): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_thread_id(): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_work_revision(): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_notify_work(): Unit
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_idle_wait_support_version(): UInt32
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_wait_idle_work(observedRevision: UInt64, absoluteDeadlineNs: UInt64,
        outIdleWaitNs: CPointer<UInt64>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_wait_work(observedRevision: UInt64, absoluteDeadlineNs: UInt64,
        outIdleWaitNs: CPointer<UInt64>): Int32
    // 诊断观测：私有准备图与有界退休的计数/字节（字段码见 Windows 侧调试入口）。
    @When[os == "Windows"]
    func cjgui_internal_renderer_debug_preparation_scalar(session: UInt64, field: UInt32): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_record(kind: UInt32, session: UInt64,
        turn: UInt64, request: UInt64, dispatch: UInt64, generation: UInt64,
        phase: UInt32, span: UInt64): UInt64
    func cjgui_internal_renderer_owner_trace_managed_record(kind: UInt32, session: UInt64,
        turn: UInt64, request: UInt64, dispatch: UInt64, generation: UInt64,
        phase: UInt32, span: UInt64, managedId: UInt64, withWatch: UInt8): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_boundary(session: UInt64, turn: UInt64,
        stage: UInt32, relatedKind: UInt32, relatedPhase: UInt32, value: UInt64,
        managedId: UInt64): Unit
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_target_begin(session: UInt64, generation: UInt64,
        raw: UInt64, receiptNs: UInt64): Unit
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_target_bind(session: UInt64, generation: UInt64, request: UInt64): Unit
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_target_accepted(session: UInt64, generation: UInt64,
        request: UInt64, scene: UInt64, frame: UInt64): Unit
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_target_selected_raw(session: UInt64, generation: UInt64): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_dispatch_begin(session: UInt64, turn: UInt64,
        request: UInt64, generation: UInt64, phase: UInt32, span: UInt64): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_set_turn(turn: UInt64): Unit
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_dispatch_event(kind: UInt32, session: UInt64,
        turn: UInt64, request: UInt64, dispatch: UInt64, generation: UInt64,
        phase: UInt32, span: UInt64): Unit
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_export(): Unit
    @When[os == "macOS"]
    func cjgui_internal_renderer_finalize_owner_trace(): UInt8
    @When[os == "macOS"]
    func cjgui_internal_renderer_acquire_application_cleanup(): UInt64
    @When[os == "macOS"]
    func cjgui_internal_renderer_complete_application_cleanup(ticket: UInt64): UInt8
    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_trace_legacy_span(session: UInt64, turn: UInt64,
        request: UInt64, generation: UInt64, phase: UInt32, startedNs: UInt64): Unit
    func cjgui_internal_renderer_source_install_pending_scalar(session: UInt64): UInt8
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_installed_range_arm(session: UInt64,
        candidate: CPointer<CjguiInternalInstalledRangeCandidate>): Int32
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_installed_range_receipt(session: UInt64, nonce: UInt64,
        receipt: CPointer<CjguiInternalInstalledRangeReceipt>): Int32
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_installed_range_active_receipt(session: UInt64, nonce: UInt64,
        receipt: CPointer<CjguiInternalInstalledRangeReceipt>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_unchanged_capture_receipt(session: UInt64, nonce: UInt64,
        scene: UInt64, gesture: UInt64, node: UInt64, resource: Int64, captureBinding: UInt64,
        receipt: CPointer<CjguiInternalInstalledRangeReceipt>): Int32
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_installed_range_activate(session: UInt64, nonce: UInt64,
        proxyGeneration: UInt64, selectionRevision: UInt64): Int32
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_installed_range_cancel(session: UInt64, nonce: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_stage_modal_return(session: UInt64, request: CPointer<UInt64>, body: CString): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_modal_return_receipt(session: UInt64, scene: UInt64,
        request: UInt64, receipt: CPointer<UInt64>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_modal_exit_interaction(session: UInt64, identity: CPointer<UInt64>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_settle_modal_exit(session: UInt64, identity: UInt64,
        decision: UInt32, request: UInt64, reason: CString): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_set_context_menu_return_rows(session: UInt64, scene: UInt64,
        request: UInt64, nodes: CPointer<UInt64>, count: UInt32): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_bind_context_menu_return_handoff(session: UInt64, interaction: UInt64,
        request: UInt64, handoff: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_finish_context_menu_return(session: UInt64, interaction: UInt64,
        request: UInt64, installedTransfer: UInt64, reason: CString): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_stage_candidate_caret_identity(session: UInt64, preparationId: UInt64,
        sceneVersion: UInt64, present: UInt8, nodeId: Int64, localByte: Int64, affinity: UInt32,
        identity: CPointer<UInt64>, origin: CPointer<Int64>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_accepted_caret_value(session: UInt64, generation: UInt64,
        scene: UInt64, node: Int64, byte: Int64, affinity: UInt32, identity: CPointer<UInt64>,
        meta: CPointer<UInt64>, rect: CPointer<Float64>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_stage_candidate_caret(session: UInt64, preparationId: UInt64,
        sceneVersion: UInt64, present: UInt8, nodeId: Int64, localByte: Int64, affinity: UInt32): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_capture_candidate_selection(session: UInt64,
        candidate: CPointer<CjguiInternalSelectionTransferCandidate>, sourceReceipt: CPointer<CjguiInternalSelectionTransferReceipt>,
        aBytes: CPointer<UInt8>, capacity: UInt32, targetContext: UInt64, targetMirror: UInt64,
        ownerRevision: Int64, gestureEpoch: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_prepare_candidate_selection(session: UInt64, transfer: UInt64,
        deadlineNs: UInt64, ready: CPointer<UInt8>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_candidate_selection_receipt(session: UInt64, scene: UInt64,
        transfer: UInt64, receipt: CPointer<CjguiInternalSelectionTransferReceipt>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_create(session: UInt64, outTransferId: CPointer<UInt64>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_publish_pending(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_begin_finalizing(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_request_cancel(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_commit(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_finish_abort(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_recovery_blocked(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_state(session: UInt64, transferId: UInt64,
        outState: CPointer<UInt32>, outCancelled: CPointer<UInt8>, outReferences: CPointer<UInt32>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_admit_input(session: UInt64, transferId: UInt64,
        outAdmission: CPointer<UInt32>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_retain(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_release(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_capture_a(session: UInt64,
        candidate: CPointer<CjguiInternalSelectionTransferCandidate>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_capture_current(session: UInt64,
        candidate: CPointer<CjguiInternalSelectionTransferCandidate>, bytes: CPointer<UInt8>, capacity: UInt32): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_prepare_b(session: UInt64, transferId: UInt64,
        deadlineNs: UInt64, outReady: CPointer<UInt8>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_install_b(session: UInt64, transferId: UInt64,
        outReceipt: CPointer<CjguiInternalSelectionTransferReceipt>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_install_b_retiring(session: UInt64, transferId: UInt64,
        outReceipt: CPointer<CjguiInternalSelectionTransferReceipt>, outNativeRetired: CPointer<UInt8>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_verify_b(session: UInt64, transferId: UInt64,
        outReceipt: CPointer<CjguiInternalSelectionTransferReceipt>): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_restore_a(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_replay_input(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_selection_transfer_discard_capsule(session: UInt64, transferId: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_source_handoff_arm(session: UInt64,
        candidate: CPointer<CjguiInternalInstalledRangeCandidate>, expectedBindingEpoch: UInt64,
        expectedNodeId: UInt64, expectedResourceId: Int64, expectedNodeKind: UInt32): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_source_handoff_confirm_selection(session: UInt64, nonce: UInt64,
        selectionStart16: UInt32, selectionEnd16: UInt32): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_source_handoff_activate(session: UInt64, nonce: UInt64,
        proxyGeneration: UInt64, selectionRevision: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_source_handoff_finish(session: UInt64, nonce: UInt64): Int32
    @When[os == "macOS"]
    func cjgui_internal_renderer_source_handoff_cancel(session: UInt64, nonce: UInt64): Int32
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_claim_last_pumped_range(session: UInt64, node: UInt64,
        resource: Int64, binding: UInt64, scene: UInt64,
        intent: CPointer<CjguiInternalInstalledRangeIntent>): Int32
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_copy_claimed_range_bytes(session: UInt64, seq: UInt64,
        preBody: CPointer<UInt8>, preCapacity: UInt32,
        replacement: CPointer<UInt8>, replacementCapacity: UInt32,
        postBody: CPointer<UInt8>, postCapacity: UInt32): Int32
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_ack_installed_range(session: UInt64,
        intent: CPointer<CjguiInternalInstalledRangeIntent>, accepted: UInt32, versionAfter: Int64): Int32
    @When[os == "macOS" || os == "Windows" || os == "Linux"]
    func cjgui_internal_renderer_release_installed_range(session: UInt64,
        document: UInt64, binding: UInt64): Int32
    func cjgui_internal_renderer_set_source_install_gate(session: UInt64, bindingEpoch: UInt64,
        requestId: UInt64, pending: UInt8): Int32
    func cjgui_internal_renderer_diagnostic_timing(
        session: UInt64, outTiming: CPointer<CjguiInternalRendererDiagnosticTiming>
    ): Int32

    func cjgui_internal_renderer_set_diagnostic_overlay(
        session: UInt64, flags: UInt32, selectedNodeId: UInt64, hasSelection: UInt8
    ): Int32

    func cjgui_internal_renderer_focus_composable_node(session: UInt64, nodeId: UInt64): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_locate_composable_multiline(session: UInt64, nodeId: UInt64, resourceId: Int64,
        sceneVersion: UInt64, expectedValue: CString, expectedBytes: UInt64, start16: UInt32, end16: UInt32): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_restore_composable_multiline(session: UInt64, nodeId: UInt64, resourceId: Int64,
        sceneVersion: UInt64, expectedValue: CString, expectedBytes: UInt64, start16: UInt32, end16: UInt32): Int32

    func cjgui_internal_renderer_restore_composable_selection(
        session: UInt64,
        nodeId: UInt64,
        resourceId: Int64,
        nodeKind: UInt32,
        sceneVersion: UInt64,
        expectedValue: CString,
        selectionStart: UInt32,
        selectionEnd: UInt32,
        outSelectionStart: CPointer<UInt32>,
        outSelectionEnd: CPointer<UInt32>
    ): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_restore_composable_page_selection(session: UInt64, node: UInt64,
        resource: Int64, kind: UInt32, scene: UInt64, body: CString, start: UInt32, end: UInt32,
        outStart: CPointer<UInt32>, outEnd: CPointer<UInt32>): Int32

    @When[os == "Windows"]
    func cjgui_internal_renderer_restore_composable_selection_paint_result(session: UInt64,
        node: UInt64, resource: Int64, kind: UInt32, scene: UInt64, body: CString,
        start: UInt32, end: UInt32, binding: UInt64, request: UInt64, facts: CPointer<UInt64>): Int32

    func cjgui_internal_renderer_install_owned_source_selection(
        session: UInt64, nodeId: UInt64, resourceId: Int64, sceneVersion: UInt64,
        bindingEpoch: UInt64, requestId: UInt64, deadlineNs: UInt64, value: CString,
        start: UInt32, end: UInt32, outStart: CPointer<UInt32>, outEnd: CPointer<UInt32>,
        outDeferred: CPointer<UInt8>): Int32

    func cjgui_internal_renderer_read_composable_selection(
        session: UInt64,
        nodeId: UInt64,
        resourceId: Int64,
        nodeKind: UInt32,
        sceneVersion: UInt64,
        expectedValue: CString,
        outSelectionStart: CPointer<UInt32>,
        outSelectionEnd: CPointer<UInt32>
    ): Int32

    // Linux only (platforms/linux/native/cjgui_linux_selection_receipt.c): read back
    // the selection an owned proxy actually holds, with its native installation identity.
    @When[os == "Linux"]
    func cjgui_internal_renderer_read_installed_selection(
        session: UInt64,
        nodeId: UInt64,
        resourceId: Int64,
        nodeKind: UInt32,
        bindingEpoch: UInt64,
        sceneVersion: UInt64,
        expectedValue: CString,
        expectedStart: UInt32,
        expectedEnd: UInt32,
        requireFocus: UInt8,
        outInstallSequence: CPointer<UInt64>,
        outProxyGeneration: CPointer<UInt64>,
        outSelectionStart: CPointer<UInt32>,
        outSelectionEnd: CPointer<UInt32>
    ): Int32

    func cjgui_internal_renderer_reanchor_composition(
        session: UInt64,
        nodeId: UInt64,
        resourceId: Int64,
        nodeKind: UInt32,
        sceneVersion: UInt64,
        newBaseText: CString,
        replacementStart16: UInt32,
        replacementLength16: UInt32,
        outMechanism: CPointer<UInt32>,
        outMarkedStart16: CPointer<UInt32>,
        outMarkedLength16: CPointer<UInt32>,
        outInnerStart16: CPointer<UInt32>,
        outInnerEnd16: CPointer<UInt32>
    ): Int32

    func cjgui_internal_renderer_arm_composition_reanchor(
        session: UInt64,
        nodeId: UInt64,
        resourceId: Int64,
        nodeKind: UInt32,
        baseText: CString,
        replacementStart16: UInt32,
        replacementLength16: UInt32
    ): Int32

    func cjgui_internal_renderer_cancel_composable_pointer_capture(session: UInt64): Int32
    func cjgui_internal_renderer_cancel_composable_pointer_capture_epoch(session: UInt64,
        gestureEpoch: UInt64): Int32
    func cjgui_internal_renderer_cancel_composable_pointer_capture_gesture_key(session: UInt64,
        appInstance: UInt64, componentInstance: UInt64, surfaceGeneration: UInt64,
        pointerId: Int64, gestureEpoch: UInt64): Int32

    func cjgui_internal_renderer_node_rect(
        session: UInt64,
        nodeId: UInt64,
        outX: CPointer<Int64>,
        outY: CPointer<Int64>,
        outWidth: CPointer<Int64>,
        outHeight: CPointer<Int64>
    ): Int32

    func cjgui_internal_renderer_window_activation_state(
        session: UInt64,
        outKey: CPointer<Int32>,
        outMain: CPointer<Int32>,
        outAppActive: CPointer<Int32>
    ): Int32

    func cjgui_internal_renderer_activate_window(session: UInt64): Int32

    func cjgui_internal_renderer_window_frame(
        session: UInt64,
        outX: CPointer<Int64>,
        outY: CPointer<Int64>,
        outWidth: CPointer<Int64>,
        outHeight: CPointer<Int64>
    ): Int32

    func cjgui_internal_renderer_hit_test_composable_text(
        session: UInt64,
        nodeId: UInt64,
        x: Float64,
        y: Float64,
        expectedSceneVersion: UInt64,
        outByteOffset: CPointer<UInt32>,
        outAffinity: CPointer<UInt32>
    ): Int32

    func cjgui_internal_renderer_set_composable_text_runs(
        session: UInt64,
        nodeId: UInt64,
        encoded: CString
    ): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_set_composable_text_runs_batch(
        session: UInt64, projectionVersion: UInt64, count: UInt32,
        nodeIds: CPointer<UInt64>, encoded: CPointer<CString>
    ): Int32

    func cjgui_internal_renderer_measure_composable_text(
        session: UInt64,
        text: CString,
        fontSize: Float64,
        fontWeight: UInt32,
        fontFamily: UInt32,
        maximumWidth: UInt32,
        outMeasurement: CPointer<CjguiInternalRendererTextMeasurement>
    ): Int32

    func cjgui_internal_renderer_measure_composable_multiline_natural_height(
        session: UInt64,
        text: CString,
        fontSize: Float64,
        fontWeight: UInt32,
        fontFamily: UInt32,
        contentWidth: UInt32,
        outHeight: CPointer<UInt32>
    ): Int32

    func cjgui_internal_renderer_composed_prefix_utf8_length(
        utf8: CString,
        inputBytes: UInt64,
        maxOutputBytes: UInt64,
        maxClusters: UInt64,
        inputComplete: UInt8,
        outPrefixBytes: CPointer<UInt64>
    ): Int32

    func cjgui_internal_renderer_pump_event(
        session: UInt64,
        timeoutMs: UInt32,
        outEvent: CPointer<CjguiInternalRendererEvent>
    ): Int32

    func cjgui_internal_renderer_pump_event_measured(session: UInt64, timeoutMs: UInt32,
        outEvent: CPointer<CjguiInternalRendererEvent>, outIdleWaitNs: CPointer<UInt64>): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_pump_event_with_input_trace(session: UInt64, timeoutMs: UInt32,
        outEvent: CPointer<CjguiInternalRendererEvent>, outIdleWaitNs: CPointer<UInt64>,
        outTrace: CPointer<CjguiInternalInputTrace>): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_pump_has_unconsumed_input(session: UInt64): UInt32

    @When[os == "macOS"]
    func cjgui_internal_renderer_owner_pump_claim_refresh_demand(
        session: UInt64, demanded: UInt32): UInt32

    func cjgui_internal_renderer_pumped_pointer_geometry(
        session: UInt64,
        outGeometry: CPointer<CjguiInternalRendererPointerEventGeometry>
    ): Int32

    func cjgui_internal_renderer_configure_shared_operation(
        session: UInt64,
        visibleRecordCount: UInt32
    ): Int32

    func cjgui_internal_renderer_set_shared_operation_title(
        session: UInt64,
        recordIndex: UInt32,
        title: CString
    ): Int32

    func cjgui_internal_renderer_set_shared_operation_state(
        session: UInt64,
        state: CPointer<CjguiInternalRendererSharedOperationState>
    ): Int32

    func cjgui_internal_renderer_configure_shared_form(session: UInt64, fieldCount: UInt32): Int32

    func cjgui_internal_renderer_configure_shared_collection_form(
        session: UInt64,
        fieldCount: UInt32,
        visibleRecordCount: UInt32
    ): Int32

    func cjgui_internal_renderer_set_shared_collection_row(
        session: UInt64,
        rowIndex: UInt32,
        title: CString,
        isSelected: UInt8,
        viewportStart: UInt32,
        totalRecordCount: UInt32
    ): Int32

    func cjgui_internal_renderer_set_shared_collection_filter(
        session: UInt64,
        filterText: CString
    ): Int32

    func cjgui_internal_renderer_set_shared_form_field(
        session: UInt64,
        fieldIndex: UInt32,
        label: CString,
        draftText: CString,
        validationError: CString,
        editorKind: UInt32,
        isFocused: UInt8,
        selectionStart: UInt32,
        selectionEnd: UInt32
    ): Int32

    func cjgui_internal_renderer_set_shared_form_status(session: UInt64, statusText: CString): Int32

    func cjgui_internal_renderer_form_event_text(session: UInt64): CString
    @When[os == "Linux"]
    func cjgui_internal_renderer_visual_text_drag_cross_fragment(session: UInt64): Int32

    func cjgui_internal_renderer_data_transfer_event_format(session: UInt64): CString

    func cjgui_internal_renderer_data_transfer_event_source_kind(session: UInt64): CString

    func cjgui_internal_renderer_data_transfer_event_source_identity(session: UInt64): CString

    func cjgui_internal_renderer_data_transfer_event_source_id(session: UInt64): Int64
    func cjgui_internal_renderer_data_transfer_event_expected_owner_version(session: UInt64): Int64
    func cjgui_internal_renderer_data_transfer_event_delivery_ordinal(session: UInt64): UInt64

    @When[os == "Linux"]
    func cjgui_internal_renderer_linux_drop_ready(session: UInt64, eventId: UInt64): Int32

    @When[os == "Linux"]
    func cjgui_internal_renderer_linux_finish_drop(session: UInt64, eventId: UInt64, accepted: UInt8): Unit

    @When[os == "Linux"]
    func cjgui_internal_renderer_linux_publish_text_copy(session: UInt64, eventId: UInt64,
        text: CString, length: UInt32): Int32

    @When[os == "Linux"]
    func cjgui_internal_renderer_linux_hold_keyboard(session: UInt64, hold: UInt8): Int32
    func cjgui_internal_renderer_data_transfer_event_binary_size(session: UInt64, eventId: UInt64): UInt32
    func cjgui_internal_renderer_copy_data_transfer_event_binary(
        session: UInt64, eventId: UInt64, outBytes: CPointer<UInt8>, capacity: UInt32
    ): Int32

    func cjgui_internal_renderer_request_close(session: UInt64): Int32

    func cjgui_internal_renderer_destroy(session: UInt64): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_exit_preflight(session: UInt64, generation: CPointer<UInt64>): Int32

    @When[os == "macOS"]
    func cjgui_internal_renderer_exit_commit(sessions: CPointer<UInt64>, generations: CPointer<UInt64>,
        count: UInt32): Int32

    func cjgui_internal_renderer_occupied_session_count(): UInt32
}

// ---- centralized unsafe call wrappers ----
//
// Each wrapper copies the POD argument into a local var (required for inout),
// performs the single foreign call inside an unsafe block, and returns a plain
// result record. No Objective-C / Metal pointer ever escapes.

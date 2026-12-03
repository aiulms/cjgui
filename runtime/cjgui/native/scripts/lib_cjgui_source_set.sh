#!/usr/bin/env zsh
# The arrays below are the existing selective standalone-cjc probe profiles.
# They are intentionally NOT a cjpm package manifest. Package exports use the
# filesystem-derived functions below so new public modules ship automatically.

typeset -ga CJGUI_FRAMEWORK_SOURCE_NAMES
CJGUI_FRAMEWORK_SOURCE_NAMES=(
  composable_ui.cj
  composable_ui_component_instance.cj
  composable_grid.cj
  composable_vector_graphics.cj
  composable_vector_graphics_component.cj
  range_text.cj
  text_grapheme.cj
  text_selection_authority.cj
text_session.cj
  installed_range_input.cj
  owner_turn_budget.cj
  composable_ui_window.cj
  composable_ui_window_caret_input.cj
  composable_ui_window_command_state.cj
  composable_ui_window_commands.cj
  composable_ui_window_context_menu.cj
  composable_ui_window_effect_projection.cj
  composable_ui_window_events.cj
  composable_ui_window_file_choice.cj
  composable_ui_window_focus.cj
  composable_ui_window_focus_requests.cj
  composable_ui_window_input.cj
  composable_ui_window_installed_source.cj
  composable_ui_window_layer_focus.cj
  composable_ui_window_layout_preparation.cj
  composable_ui_window_modal_return.cj
  composable_ui_window_observation.cj
  composable_ui_window_pointer_capture.cj
  composable_ui_window_pointer_input.cj
  composable_ui_window_preparation.cj
  composable_ui_window_present_settlement.cj
  composable_ui_window_projection_comparison.cj
  composable_ui_window_scene_nodes.cj
  composable_ui_window_scroll.cj
  composable_ui_window_scroll_state.cj
  composable_ui_window_selection_restore_state.cj
  composable_ui_window_selection_transfer.cj
  composable_ui_window_transfer.cj
  composable_ui_window_transfer_ledger.cj
  composable_ui_window_turn.cj
  composable_ui_window_view_state.cj
  composable_ui_window_visual_input_queue.cj
  mac_text_pointer_capture.cj
  mac_slider_pointer_capture.cj
  mac_activation_prefix.cj
  composable_ui_wheel.cj
  composable_ui_diagnostics.cj
  composable_ui_animation.cj
  composable_ui_position_motion.cj
  composable_ui_tree.cj
  composable_ui_named_style.cj
  composable_ui_platform_state.cj
  composable_ui_platform_accent.cj
  macos_application_host.cj
  windows_application_host.cj
  linux_application_host.cj
  application_host.cj
  macos_application_cleanup.cj
  runtime_renderer_text_geometry_query.cj
  async_multiline_measure.cj
  native_text_typography.cj
  runtime_renderer_session.cj
  composable_ui_selection_completion.cj
  composable_ui_source_recovery.cj
  composable_ui_selection_paint.cj
  # 平台替身文件：每个文件都带 `@When[os != "macOS"]` 分支，正是其它平台需要的
  # 声明。common 窗口引用了它们（owner handoff、边缘滚动 ack、文字捕获续写、
  # 有界准备退休），遗漏会让 Windows 目标编译报未声明；它们与
  # mac_text_pointer_capture.cj 等既有条目同类。
  composable_ui_mac_owner_handoff.cj
  composable_ui_mac_edge_scroll.cj
  composable_ui_mac_text_continuation.cj
  composable_ui_mac_retirement.cj
  composable_ui_mac_caret_edit.cj
  # 2026-10-18 Linux 接入补齐：共同窗口在这些文件里新增了跨文件类型/提供者声明，
  # 命名集合当时未同步，standalone 闭包编译会报 undeclared type name。用
  # platforms/linux/scripts/resolve_source_closure.py 迭代得到，缺一即编译不过。
  composable_ui_scroll_owner_rebase.cj
  composable_ui_command_completion.cj
  composable_ui_candidate_selection.cj
  composable_ui_selection_observation.cj
  composable_ui_installed_text_intent.cj
  composable_ui_preparation_dependency.cj
  composable_ui_windows_selection_gesture.cj
  composable_ui_mac_resident_source.cj
)
typeset -ga CJGUI_GENERATED_SOURCE_NAMES
CJGUI_GENERATED_SOURCE_NAMES=(composable_ui_composite_component.cj composable_ui_generated.cj)

cjgui_framework_source_names() {
  local include_generated="${1:-false}" source_name
  print -rl -- "${CJGUI_FRAMEWORK_SOURCE_NAMES[@]}"
  if [[ "$include_generated" == "true" ]]; then
    print -rl -- "${CJGUI_GENERATED_SOURCE_NAMES[@]}"
  fi
}

# Emit the exact framework source paths for use by standalone cjc consumers.
# Generated definitions stay in the source set for consumers that expose the
# generated API; callers testing the handwritten window path may omit them.
cjgui_framework_source_paths() {
  local runtime_dir="$1" include_generated="${2:-false}" source_name
  for source_name in "${CJGUI_FRAMEWORK_SOURCE_NAMES[@]}"; do
    print -r -- "$runtime_dir/src/$source_name"
  done
  if [[ "$include_generated" == "true" ]]; then
    for source_name in "${CJGUI_GENERATED_SOURCE_NAMES[@]}"; do
      print -r -- "$runtime_dir/src/$source_name"
    done
  fi
}

# Both current cjpm packages declare src-dir="src". Match their production
# directory rather than a second list of public module names. Test sources and
# separate probe/examples directories are not package production inputs.
cjgui_package_source_paths() {
  local package_dir="$1" source_path
  [[ -f "$package_dir/cjpm.toml" && -d "$package_dir/src" ]] || return 2
  for source_path in "$package_dir/src/"*.cj(N); do
    [[ "${source_path:t}" == *_test.cj ]] && continue
    if [[ -L "$source_path" || ! -f "$source_path" ]]; then
      print -u2 -- "cjgui package source is not a regular local file: $source_path"
      return 2
    fi
    print -r -- "$source_path"
  done
}

# The normal macOS runner builds the top-level native translation units,
# their headers and private implementation includes. Native tests and generated native/lib remain outside this set.
cjgui_macos_native_source_paths() {
  local native_dir="$1" source_path
  for source_path in "$native_dir/"*.(m|h|inc)(N); do
    if [[ -L "$source_path" || ! -f "$source_path" ]]; then
      print -u2 -- "cjgui native source is not a regular local file: $source_path"
      return 2
    fi
    print -r -- "$source_path"
  done
}

# Resolve the archive and cache inputs for the selected native directory.
# A deliberately selected old snapshot still builds its four original units.
# New renderer sources opt in by carrying the shared private header.
cjgui_macos_renderer_inputs() {
  local native_dir="$1"
  local native_name
  typeset -ga CJGUI_MACOS_RENDERER_UNITS CJGUI_MACOS_RENDERER_INPUTS CJGUI_MACOS_RENDERER_FLAGS
  local -a unit_names header_names
  unit_names=(
    cjgui_internal_renderer.m
    cjgui_native_bridge.m
    cjgui_async_multiline_measure.m
    cjgui_async_multiline_bridge.m
  )
  header_names=(
    cjgui_internal_renderer.h
    cjgui_native_bridge.h
    cjgui_async_multiline_measure.h
    cjgui_composable_font_snapshot.h
  )
  CJGUI_MACOS_RENDERER_FLAGS=()
  if [[ -f "$native_dir/cjgui_macos_native_private.h" ]]; then
    unit_names+=(
      cjgui_macos_owner_trace.m
      cjgui_macos_vector_geometry.m
      cjgui_macos_scene_geometry.m
      cjgui_macos_presented_scene.m
      cjgui_macos_renderer_records.m
      cjgui_macos_text_geometry.m
      cjgui_macos_text_style_wire.m
      cjgui_macos_text_tiles.m
      cjgui_macos_textkit_layout.m
      cjgui_macos_text_work.m
      cjgui_macos_preparation_packet.m
      cjgui_macos_window_placement.m
      cjgui_macos_pasteboard.m
      cjgui_macos_selection_geometry.m
      cjgui_macos_system_menu.m
      cjgui_macos_text_input_transactions.m
      cjgui_macos_image_transfer_codec.m
      cjgui_macos_image_domain.m
      cjgui_macos_frame_cadence.m
      cjgui_macos_session_snapshots.m
      cjgui_macos_frame_pipelines.m
      cjgui_macos_effect_resources.m
      cjgui_macos_interaction_queue.m
      cjgui_macos_selection_transfer_ledger.m
      cjgui_macos_drawable_owner.m
      cjgui_macos_input_observations.m
      cjgui_macos_file_transfer.m
      cjgui_macos_metal_view.m
      cjgui_macos_accessibility_state.m
      cjgui_native_bridge_tokens.m
      cjgui_macos_bridge_programs.m
      cjgui_macos_system_preferences.m
    )
    header_names+=(
      cjgui_macos_native_private.h
      cjgui_macos_owner_trace.h
      cjgui_macos_vector_geometry.h
      cjgui_macos_scene_geometry.h
      cjgui_macos_presented_scene.h
      cjgui_macos_renderer_records.h
      cjgui_macos_text_geometry.h
      cjgui_macos_text_style_wire.h
      cjgui_macos_text_tiles.h
      cjgui_macos_textkit_layout.h
      cjgui_macos_text_work.h
      cjgui_macos_preparation_packet.h
      cjgui_macos_window_placement.h
      cjgui_macos_pasteboard.h
      cjgui_macos_selection_geometry.h
      cjgui_macos_system_menu.h
      cjgui_macos_text_input_transactions.h
      cjgui_macos_image_transfer_codec.h
      cjgui_macos_image_domain.h
      cjgui_macos_frame_cadence.h
      cjgui_macos_session_snapshots.h
      cjgui_macos_frame_pipelines.h
      cjgui_macos_effect_resources.h
      cjgui_macos_interaction_queue.h
      cjgui_macos_selection_transfer_ledger.h
      cjgui_macos_drawable_owner.h
      cjgui_macos_input_observations.h
      cjgui_macos_file_transfer.h
      cjgui_macos_metal_view.h
      cjgui_macos_accessibility_state.h
      cjgui_macos_bridge_private.h
    )
    CJGUI_MACOS_RENDERER_FLAGS=(-DCJGUI_MACOS_SEPARATE_NATIVE_MODULES)
  fi
  CJGUI_MACOS_RENDERER_UNITS=()
  CJGUI_MACOS_RENDERER_INPUTS=()
  for native_name in "${unit_names[@]}"; do
    CJGUI_MACOS_RENDERER_UNITS+=("$native_dir/$native_name")
  done
  CJGUI_MACOS_RENDERER_INPUTS=("${CJGUI_MACOS_RENDERER_UNITS[@]}")
  for native_name in "${header_names[@]}"; do
    CJGUI_MACOS_RENDERER_INPUTS+=("$native_dir/$native_name")
  done
  CJGUI_MACOS_RENDERER_INPUTS+=("$native_dir/"cjgui_macos_*.inc(N))
  for native_name in "${CJGUI_MACOS_RENDERER_INPUTS[@]}"; do
    if [[ ! -f "$native_name" ]]; then
      print -u2 -- "cjgui native renderer: missing input $native_name"
      return 2
    fi
  done
}

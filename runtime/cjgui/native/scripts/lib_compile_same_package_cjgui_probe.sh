# Compile probes that use package-internal window seams against the same
# production source closure as cjpm. Build the renderer in the probe output.
cjgui_compile_same_package_probe() {
  local runtime_dir="$1" probe="$2" output="$3"
  local probe_dir="${output:h}"
  local sdkroot_path="${CJ_GUI_SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
  local native_dir="$probe_dir/framework-native/native"
  local archive_dir="$native_dir/lib"
  local shared_root="$probe_dir/shared_operation_core"
  local shared_release="$probe_dir/shared-target/release/cjgui_shared_operation_core"
  local scripts="$runtime_dir/native/scripts" source_path
  local -a sidecar_args framework_sources
  sidecar_args=()
  if [[ "${4:-}" == --testing ]]; then
    sidecar_args=(--testing)
    archive_dir="$native_dir/testing/lib"
  fi

  set +u
  source "${CJGUI_CANGJIE_HOME:-${CANGJIE_HOME:-/Users/jiangxuanyang/cangjie-toolchains/cangjie-1.1.3}}/envsetup.sh" || return
  set -u
  source "$scripts/lib_cjgui_source_set.sh" || return
  cjgui_macos_renderer_inputs "$runtime_dir/native" || return
  framework_sources=("${(@f)$(cjgui_package_source_paths "$runtime_dir")}")
  mkdir -p "$native_dir/scripts" "$shared_root/src" || return
  cp -p "$scripts/build_cjgui_internal_renderer_sidecar.sh" "$scripts/lib_cjgui_source_set.sh" "$native_dir/scripts/" || return
  for source_path in "${CJGUI_MACOS_RENDERER_INPUTS[@]}"; do
    cp -p "$source_path" "$native_dir/" || return
  done
  cp -p "$runtime_dir/shared_operation_core/cjpm.toml" "$shared_root/" || return
  for source_path in "${(@f)$(cjgui_package_source_paths "$runtime_dir/shared_operation_core")}"; do
    cp -p "$source_path" "$shared_root/src/" || return
  done

  CJ_GUI_SDKROOT="$sdkroot_path" zsh "$native_dir/scripts/build_cjgui_internal_renderer_sidecar.sh" "${sidecar_args[@]}" || return
  (
    cd "$shared_root" || exit
    SDKROOT="$sdkroot_path" cjpm build --target-dir "$probe_dir/shared-target" --skip-script
  ) || return

  SDKROOT="$sdkroot_path" cjc --sysroot "$sdkroot_path" --cfg cjgui_ohos_slider_capture=off \
    --import-path "$shared_release" "${framework_sources[@]}" "$probe" \
    -L "$shared_release" -lcjgui_shared_operation_core -L "$archive_dir" -lcjgui_internal_renderer \
    --link-options '-framework AppKit -framework Metal -framework MetalKit -framework QuartzCore -lobjc' \
    -o "$output"
}

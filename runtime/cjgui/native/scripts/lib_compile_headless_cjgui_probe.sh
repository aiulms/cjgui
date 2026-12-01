# Compile a leaf probe against CJGUI's actual package so layout and UI sources
# follow the same package closure as applications. The probe does not open a
# native window. The linker still needs the renderer that the package declares.
cjgui_compile_headless_probe() {
  local runtime_dir="$1" probe="$2" output="$3"
  local probe_scripts_dir="$runtime_dir/native/scripts"
  local probe_dir="${output:h}"
  local sdkroot_path="${CJ_GUI_SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk}"
  local target_dir="$probe_dir/framework-target"
  local native_dir="$probe_dir/framework-native/native"
  local release_dir="$target_dir/release"
  local source_path

  mkdir -p "$probe_dir" "$native_dir/scripts" || return
  set +u
  source "${CJGUI_CANGJIE_HOME:-${CANGJIE_HOME:-/Users/jiangxuanyang/cangjie-toolchains/cangjie-1.1.3}}/envsetup.sh" || return
  set -u

  source "$probe_scripts_dir/lib_cjgui_source_set.sh" || return
  cjgui_macos_renderer_inputs "$runtime_dir/native" || return
  cp -p "$probe_scripts_dir/build_cjgui_internal_renderer_sidecar.sh" "$probe_scripts_dir/lib_cjgui_source_set.sh" "$native_dir/scripts/" || return
  for source_path in "${CJGUI_MACOS_RENDERER_INPUTS[@]}"; do
    cp -p "$source_path" "$native_dir/" || return
  done
  CJ_GUI_SDKROOT="$sdkroot_path" zsh "$native_dir/scripts/build_cjgui_internal_renderer_sidecar.sh" || return
  (
    cd "$runtime_dir" || exit
    SDKROOT="$sdkroot_path" cjpm build --target-dir "$target_dir" --skip-script -i
  ) || return
  SDKROOT="$sdkroot_path" cjc --sysroot "$sdkroot_path" \
    --import-path "$release_dir/cjgui" --import-path "$release_dir/cjgui_shared_operation_core" \
    "$probe" -L "$release_dir/cjgui" -lcjgui \
    -L "$release_dir/cjgui_shared_operation_core" -lcjgui_shared_operation_core \
    -L "$native_dir/lib" -lcjgui_internal_renderer \
    --link-options '-framework AppKit -framework Metal -framework MetalKit -framework QuartzCore -lobjc' \
    -o "$output"
}

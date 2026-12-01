#!/usr/bin/env zsh
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
runtime_dir="$(cd "$script_dir/../.." && pwd)"
mode=production
if (( $# > 0 )); then
  if (( $# != 1 )) || [[ "$1" != --testing ]]; then
    print -u2 'usage: build_cjgui_internal_renderer_sidecar.sh [--testing]'
    exit 2
  fi
  mode=testing
fi
sdkroot_path="${CJ_GUI_SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"

if [[ ! -d "$sdkroot_path" ]]; then
  echo "cjgui native sidecar: unavailable SDKROOT=$sdkroot_path" >&2
  exit 2
fi

output_dir="$runtime_dir/native/lib"
if [[ "$mode" == testing ]]; then
  output_dir="$runtime_dir/native/testing/lib"
elif [[ "${CJGUI_NATIVE_CLANG_FLAGS_APPEND:-}" == *CJGUI_INTERNAL_TESTING* ]]; then
  print -u2 'cjgui native sidecar: testing macro requires --testing; use verify_cjpm_mac_testing_link.py for package tests'
  exit 2
fi
mkdir -p "$output_dir"
source "$script_dir/lib_cjgui_source_set.sh"
cjgui_macos_renderer_inputs "$runtime_dir/native"
typeset -a renderer_objects
for unit in "${CJGUI_MACOS_RENDERER_UNITS[@]}"; do
  renderer_objects+=("$output_dir/${${unit:t}:r}.o")
done
archive="$output_dir/libcjgui_internal_renderer.a"
fingerprint_file="$output_dir/cjgui_internal_renderer_sidecar.fingerprint"
typeset -a compile_flags
compile_flags=(-O2 -fobjc-arc -fno-objc-msgsend-selector-stubs -fmodules -fstack-protector-strong -mmacosx-version-min=12.0)
compile_flags+=("${CJGUI_MACOS_RENDERER_FLAGS[@]}")
if [[ "$mode" == testing ]]; then
  compile_flags+=(-DCJGUI_INTERNAL_TESTING)
fi
# Keep the package build hook aligned with the macOS application host.  A
# caller may explicitly add a temporary native compile flag for an isolated
# reproducer; it must reach the sidecar which cjpm links, and participate in
# the cache key.  Normal builds leave this input empty.
if [[ -n "${CJGUI_NATIVE_CLANG_FLAGS_APPEND:-}" ]]; then
  compile_flags+=( ${=CJGUI_NATIVE_CLANG_FLAGS_APPEND} )
fi
source_fingerprint() {
  print -r -- "mode=$mode sdk=$sdkroot_path flags=${(j: :)compile_flags}"
  shasum -a 256 "$script_dir/build_cjgui_internal_renderer_sidecar.sh" "$script_dir/lib_cjgui_source_set.sh" "${CJGUI_MACOS_RENDERER_INPUTS[@]}"
}
fingerprint="$(source_fingerprint)"

needs_rebuild=0
if [[ ! -f "$archive" || ! -f "$fingerprint_file" ||
      "$(< "$fingerprint_file")" != "$fingerprint" || "$sdkroot_path" -nt "$fingerprint_file" ]]; then
  needs_rebuild=1
fi
for object in "${renderer_objects[@]}"; do
  if [[ ! -f "$object" ]]; then
    needs_rebuild=1
  fi
done
for input in "${CJGUI_MACOS_RENDERER_INPUTS[@]}"; do
  if [[ "$input" -nt "$archive" ]]; then
    needs_rebuild=1
  fi
done

if (( ! needs_rebuild )); then
  exit 0
fi

staging_dir="$(mktemp -d "$output_dir/.cjgui-sidecar.XXXXXX")"
cleanup() { rm -rf "$staging_dir"; }
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
typeset -a staged_objects
for unit in "${CJGUI_MACOS_RENDERER_UNITS[@]}"; do
  object="$staging_dir/${${unit:t}:r}.o"
  clang "${compile_flags[@]}" -isysroot "$sdkroot_path" -c "$unit" -o "$object"
  staged_objects+=("$object")
done
ar rcs "$staging_dir/libcjgui_internal_renderer.a" "${staged_objects[@]}"
if [[ "$(source_fingerprint)" != "$fingerprint" ]]; then
  print -u2 'cjgui native sidecar: inputs changed during compilation; previous archive preserved'
  exit 2
fi
for object in "${staged_objects[@]}"; do
  mv "$object" "$output_dir/${object:t}"
done
mv "$staging_dir/libcjgui_internal_renderer.a" "$archive"
print -rn -- "$fingerprint" > "$staging_dir/fingerprint"
mv "$staging_dir/fingerprint" "$fingerprint_file"
print -r -- "cjgui native sidecar: mode=$mode archive=$archive"

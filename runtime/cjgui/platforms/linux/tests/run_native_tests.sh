#!/usr/bin/env bash
# Build the production sidecar, then link the requested native probes against it.
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "usage: $0 OUTPUT_DIR [TEST_NAME ...]" >&2
    exit 2
fi

tests_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
linux_dir="$(cd "$tests_dir/.." && pwd)"
framework="$(cd "$linux_dir/../.." && pwd)"
mkdir -p "$1"
output="$(cd "$1" && pwd)"
shift

if [[ $# -eq 0 ]]; then
    set -- linux_session_harness_test linux_scene_paint_harness_test \
        composition_caret_mapping_probe linux_image_harness_test linux_image_gpu_lifecycle_test \
        preparation_ticket_invalidation_probe linux_command_menu_rollback_test
fi

"$linux_dir/scripts/build_sidecar.sh" --output-dir "$output/native"
archive="$output/native/libcjgui_internal_renderer.a"
packages=(vulkan xcb x11 x11-xcb xkbcommon freetype2 harfbuzz fontconfig libpng libjpeg dbus-1)
cflags="$(pkg-config --cflags "${packages[@]}")"
libflags="$(pkg-config --libs "${packages[@]}")"
read -r -a cflags <<< "$cflags"
read -r -a libflags <<< "$libflags"
cc="${CJGUI_LINUX_CC:-cc}"

failed=0
for name in "$@"; do
    case "$name" in
        linux_session_harness_test|linux_scene_paint_harness_test|composition_caret_mapping_probe|\
        linux_image_harness_test|linux_image_gpu_lifecycle_test|preparation_ticket_invalidation_probe|\
        linux_command_menu_rollback_test) ;;
        *) echo "unknown Linux native test: $name" >&2; exit 2 ;;
    esac
    extra_flags=()
    if [[ "$name" == linux_command_menu_rollback_test ]]; then
        # The shortcut test sends real keys through XTest; it needs the XTest development package.
        read -r -a extra_flags <<< "$(pkg-config --cflags --libs xtst)"
    fi
    "$cc" -O2 -g -std=c11 -D_DEFAULT_SOURCE -I"$framework/native" -I"$linux_dir/native" \
        "${cflags[@]}" "$tests_dir/$name.c" "$archive" "${libflags[@]}" "${extra_flags[@]}" -lm -pthread -o "$output/$name"
    if timeout 60s "$output/$name" > "$output/$name.log" 2>&1; then
        echo "$name exit=0"
    else
        code=$?
        echo "$name exit=$code ($output/$name.log)" >&2
        failed=1
    fi
done
exit "$failed"

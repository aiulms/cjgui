#!/usr/bin/env bash
# Create an application from the platform's public starter sources.
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage: create_linux_application.sh ui-only|mixed-form|edit-preview|prototype-host DESTINATION [--framework FRAMEWORK_ROOT] [--template TEMPLATE_DIR]
  DESTINATION must not exist. FRAMEWORK_ROOT defaults to this framework.
  ui-only stays the lightweight default; mixed-form uses the shared print
  preset and UI-document workspace; edit-preview adds the
  two-window editor/preview consumer sharing one owner, font registry and
  generated region (host group, not a second platform stack).
  prototype-host opens an external v2 prototype workspace with the same
  shared controller, regions, and business owners.
EOF
  exit 2
}

[[ "$#" -ge 2 ]] || usage
KIND="$1"
DESTINATION="$2"
shift 2
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
FRAMEWORK_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
TEMPLATE_DIR=""
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --framework) [[ "$#" -ge 2 ]] || usage; FRAMEWORK_ROOT="$2"; shift 2 ;;
    --template) [[ "$#" -ge 2 ]] || usage; TEMPLATE_DIR="$2"; shift 2 ;;
    *) usage ;;
  esac
done

case "$KIND" in
  ui-only|mixed-form|edit-preview|prototype-host) ;;
  *)
    printf 'cjgui linux create: unknown kind: %s (expected ui-only, mixed-form, edit-preview or prototype-host)\n' "$KIND" >&2
    exit 2
    ;;
esac
[[ -d "$FRAMEWORK_ROOT" && -f "$FRAMEWORK_ROOT/cjpm.toml" && -d "$FRAMEWORK_ROOT/src" ]] || {
  printf 'cjgui linux create: framework root is unavailable: %s\n' "$FRAMEWORK_ROOT" >&2
  exit 2
}
[[ -x "$FRAMEWORK_ROOT/platforms/linux/scripts/run_linux_application.sh" ]] || {
  printf 'cjgui linux create: Linux application runner missing under %s\n' "$FRAMEWORK_ROOT" >&2
  exit 2
}
case "$KIND" in
  ui-only) DEFAULT_TEMPLATE="$FRAMEWORK_ROOT/templates/application/ui_only" ;;
  mixed-form) DEFAULT_TEMPLATE="$FRAMEWORK_ROOT/templates/macos_application/mixed_form" ;;
  edit-preview) DEFAULT_TEMPLATE="$FRAMEWORK_ROOT/templates/application/edit_preview" ;;
  prototype-host) DEFAULT_TEMPLATE="$FRAMEWORK_ROOT/examples/prototype_host_app" ;;
esac
TEMPLATE_DIR="${TEMPLATE_DIR:-$DEFAULT_TEMPLATE}"
RUN_TEMPLATE="$TEMPLATE_DIR/linux/run.sh"
GUIDE_TEMPLATE="$TEMPLATE_DIR/README.md"
if [[ "$KIND" == "mixed-form" && -f "$TEMPLATE_DIR/src/linux_main.cj" ]]; then
  GUIDE_TEMPLATE="$TEMPLATE_DIR/linux/README.md"
  if [[ ! -f "$RUN_TEMPLATE" ]]; then
    RUN_TEMPLATE="$FRAMEWORK_ROOT/templates/application/ui_only/linux/run.sh"
  fi
fi
if [[ "$KIND" == "prototype-host" ]]; then
  RUN_TEMPLATE="$FRAMEWORK_ROOT/templates/application/ui_only/linux/run.sh"
  GUIDE_TEMPLATE="$TEMPLATE_DIR/linux/README.md"
fi
[[ -f "$TEMPLATE_DIR/src/main.cj" && -f "$TEMPLATE_DIR/linux/cjpm.toml" && -f "$RUN_TEMPLATE" &&
   -f "$GUIDE_TEMPLATE" ]] || {
  printf 'cjgui linux create: %s template is unavailable: %s\n' "$KIND" "$TEMPLATE_DIR" >&2
  exit 2
}
if [[ "$KIND" == "ui-only" ]]; then
  [[ -f "$FRAMEWORK_ROOT/resources/composable-beacon.png" ]] || {
    printf 'cjgui linux create: starter image missing under %s/resources\n' "$FRAMEWORK_ROOT" >&2
    exit 2
  }
  [[ -f "$FRAMEWORK_ROOT/resources/composable-beacon-coral.png" ]] || {
    printf 'cjgui linux create: second starter image missing under %s/resources\n' "$FRAMEWORK_ROOT" >&2
    exit 2
  }
fi
if [[ "$KIND" == "mixed-form" && ! -f "$TEMPLATE_DIR/client.py" ]]; then
  printf 'cjgui linux create: mixed-form client is unavailable: %s/client.py\n' "$TEMPLATE_DIR" >&2
  exit 2
fi
if [[ "$KIND" == "edit-preview" ]]; then
  [[ -f "$TEMPLATE_DIR/src/preview_window.cj" && -d "$TEMPLATE_DIR/resources" ]] || {
    printf 'cjgui linux create: edit-preview preview sources/resources are unavailable: %s\n' "$TEMPLATE_DIR" >&2
    exit 2
  }
fi
if [[ -e "$DESTINATION" || -L "$DESTINATION" ]]; then
  printf 'cjgui linux create: destination already exists: %s\n' "$DESTINATION" >&2
  exit 2
fi
[[ -d "$(dirname "$DESTINATION")" ]] || {
  printf 'cjgui linux create: destination parent does not exist: %s\n' "$DESTINATION" >&2
  exit 2
}
DESTINATION="$(cd "$(dirname "$DESTINATION")" && pwd)/$(basename "$DESTINATION")"
FRAMEWORK_ROOT="$(cd "$FRAMEWORK_ROOT" && pwd)"
TEMPLATE_DIR="$(cd "$TEMPLATE_DIR" && pwd)"

RELATIVE="$(python3 -c 'import os,sys; print(os.path.relpath(sys.argv[2], sys.argv[1]))' "$DESTINATION" "$FRAMEWORK_ROOT")"
python3 - "$TEMPLATE_DIR" "$DESTINATION" "$FRAMEWORK_ROOT" "$KIND" "$RUN_TEMPLATE" "$GUIDE_TEMPLATE" <<'PY'
from pathlib import Path
import json, os, shutil, sys

template, destination, framework = map(Path, sys.argv[1:4])
kind = sys.argv[4]
relative = os.path.relpath(framework, destination)
destination.mkdir()  # Atomic refusal also covers a concurrent creator.
ignore = shutil.ignore_patterns("._*", ".DS_Store")
try:
    mixed_workspace = kind == "mixed-form" and (template / "src/linux_main.cj").is_file()
    source_ignore = ignore
    if mixed_workspace:
        source_ignore = shutil.ignore_patterns("._*", ".DS_Store", "*_test.cj",
            "resource_cycle_consumer.cj", "composition_check.cj", "font_check.cj")
    elif kind == "prototype-host":
        source_ignore = shutil.ignore_patterns("._*", ".DS_Store", "*_test.cj", "*.cj.orig", "*.cj.rej")
    shutil.copytree(template / "src", destination / "src", ignore=source_ignore)
    manifest = (template / "linux/cjpm.toml").read_text().replace(
        "__CJGUI_FRAMEWORK_RELATIVE_PATH__", json.dumps(relative, ensure_ascii=False)[1:-1])
    (destination / "cjpm.toml").write_text(manifest)
    shutil.copy2(sys.argv[5], destination / "run.sh")
    shutil.copy2(sys.argv[6], destination / "README.md")
    if kind == "mixed-form":
        client = template / "client.py"
        shutil.copy2(client, destination / client.name)
        if mixed_workspace:
            path = destination / client.name
            data = path.read_text().replace("__CJGUI_FRAMEWORK_RELATIVE_PATH__",
                                            json.dumps(relative, ensure_ascii=False)[1:-1])
            path.write_text(data)
            # The composition preview looks up these paths from the app cwd.
            for name in ("composable-beacon.png", "preview-swatch.png", "preview-swatch.jpg",
                         "preview-swatch-v2.jpg", "preview-corrupt.jpg"):
                shutil.copy2(framework / "resources" / name, destination / name)
    elif kind == "edit-preview":
        shutil.copytree(template / "resources", destination / "resources", ignore=ignore)
    elif kind == "prototype-host":
        project_templates = destination / "prototype-templates"
        shutil.copytree(template / "templates", project_templates, ignore=ignore)
        for sample, name in (("settings", "settings-form"), ("assets", "assets-list"),
                             ("materials", "materials-cards")):
            source = template / "projects" / sample
            project = project_templates / name
            project.mkdir()
            shutil.copy2(source / "prototype.json", project / "prototype.json")
            for folder in ("data", "ui", "assets"):
                if (source / folder).is_dir():
                    shutil.copytree(source / folder, project / folder, ignore=ignore)
        tools = destination / "model-tools"
        tools.mkdir()
        for name in ("client.py", "cjgui_generated_client.py", "cjgui_generated_edit.py", "cjgui_ui_document.py"):
            shutil.copy2(framework / "shared_operation_core" / name, tools / name)
    else:
        shutil.copy2(framework / "resources/composable-beacon.png", destination / "composable-beacon.png")
        shutil.copy2(framework / "resources/composable-beacon-coral.png",
                     destination / "composable-beacon-coral.png")
    (destination / "run.sh").chmod(0o755)
except BaseException:
    shutil.rmtree(destination)  # Only this invocation's newly created directory.
    raise
PY
printf 'cjgui linux create: kind=%s destination=%s framework_relative=%s\n' "$KIND" "$DESTINATION" "$RELATIVE"

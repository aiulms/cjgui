#!/usr/bin/env python3
"""Wave 3 core-alignment gate for the CJGUI Windows first release.

The gate has four groups:

1. ``r17`` selection-gesture guard: the Windows gesture entry must reject the
   two negative Int32 encodings, a negative resource id and both missing
   endpoints *before* it reads the native gesture fact, while the valid
   forward, reverse and zero selections keep going.
2. Native C ABI contract: the public header must expose
   ``cjgui_internal_renderer_owned_multiline_viewport`` in the Windows
   production view (``__APPLE__ || _WIN32``), the Cangjie foreign block and
   wrapper must carry the same gate, ``CjguiOwnedMultilineViewport`` must
   publish ``contentVersion``, and a C probe must compile the production
   struct layouts and close the 19-unit MinGW archive.
3. ABI delta snapshot: exactly the accepted 21 Cangjie foreign prototypes are
   absent from the production header, exactly 7 equal-width signedness
   differences remain, and exactly the accepted 14 silent non-macOS OK/true
   wrappers exist.  Any new header-missing symbol, signedness difference or
   silent success fallback fails the gate.
4. Full SDK acceptance (``CJGUI_W3_SDK``): manifest/VERSION same-source
   identity, the pinned native closure, the six Windows starter templates and
   the targeted-only catalog / SUBMIT gate.  A local Cangjie private view is
   used for an optional compile check when one is available; a missing view is
   reported as SKIP instead of a hard-coded path failure.

Environment:
  CJGUI_W3_REPO  checkout to inspect; defaults to the repository containing
                 this script (``runtime/cjgui/platforms/windows/scripts``).
  CJGUI_W3_SDK   exported Windows SDK root.  When unset the gate runs the
                 source/baseline groups only.
  CJGUI_W3_CJC   cjc executable for the optional SDK compile check; the value
                 ``skip`` (or ``none``/``off``) disables that check.
  CJGUI_W3_VIEW  optional private Cangjie view root (containing ``bin/cjc``)
                 when the staged W3_0B view is not next to the checkout.
"""

from __future__ import annotations

import functools
import hashlib
import importlib.util
import json
import operator
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path, PurePosixPath

PREFIX = "cjgui_internal_renderer_"
VIEWPORT = "cjgui_internal_renderer_owned_multiline_viewport"


@functools.lru_cache(maxsize=1)
def load_exporter():
    """Load the sibling exporter once; the gate reuses its path-tree rules."""
    spec = importlib.util.spec_from_file_location(
        "wave3_export_windows_sdk", Path(__file__).resolve().parent / "export_windows_sdk.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

# ---------------------------------------------------------------------------
# Accepted Wave 3 baselines.
# ---------------------------------------------------------------------------

# Windows-owned native exports that are defined in C but whose Cangjie foreign
# declaration is still absent from every public-header view.  W3.1 restores
# exactly one prototype (owned_multiline_viewport), so this list must not move.
EXPECTED_MISSING_CJ = frozenset({
    "ack_install_recovery_v1",
    "cancel_composition",
    "clear_preview_selection_decoration",
    "debug_preparation_scalar",
    "declare_input_caret",
    "finish_source_install",
    "grapheme_cluster_range",
    "install_recovery",
    "observed_reduce_motion",
    "peek_install_recovery_v1",
    "probe_image_texture",
    "selection_position_viewport_readonly",
    "selection_reveal_accepted",
    "source_install_gate_state",
    "source_install_receipt",
    "stage_preview_selection_decoration",
    "text_geometry_caret",
    "text_line_rect_count",
    "text_line_rect_value",
    "text_visual_neighbor",
    "window_number",
})

# The remaining accepted header-missing entries: two test seams and six
# Windows-only native helpers that have no Cangjie foreign counterpart.
EXPECTED_MISSING_NON_CJ = frozenset({
    "test_hold_next_composable_present",
    "test_resolve_pending_composable_present",
    "debug_last_exec_identity",
    "debug_last_pump_tid",
    "debug_source_install_state",
    "reap_orphaned_command",
    "selection_position_readonly",
    "windows_observe_candidate",
})

EXPECTED_HEADER_MISSING = EXPECTED_MISSING_CJ | EXPECTED_MISSING_NON_CJ

# The two test seams are also declared by Cangjie, so this subset is what a
# ``missing - Cangjie foreign`` computation can observe.
EXPECTED_MISSING_NO_CJ = EXPECTED_MISSING_NON_CJ - {
    "test_hold_next_composable_present",
    "test_resolve_pending_composable_present",
}

# name, zero-based parameter index, C type, Cangjie type (equal width).
EXPECTED_SIGNEDNESS = frozenset({
    ("set_composable_owned_text_session", 5, "uint32_t", "Int32"),
    ("text_line_rect_count", 1, "uint64_t", "Int64"),
    ("text_line_rect_value", 1, "uint64_t", "Int64"),
    ("text_position_v1", 1, "uint64_t", "Int64"),
    ("text_stop_neighbor", 1, "uint64_t", "Int64"),
    ("text_stop_resolve", 1, "uint64_t", "Int64"),
    ("text_visual_neighbor", 1, "uint64_t", "Int64"),
})

# ``@When[os != "macOS"] func ...: Int32|Bool { return OK/true }`` wrappers
# whose macOS counterpart calls the native entry point.  Wave 4 retires them
# intentionally; Wave 3 freezes the current 14 and rejects unregistered ones.
EXPECTED_SILENT_FALLBACKS = {
    "internalRendererAckDragEdgeViewport": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererBindPointerSelectionDispatch": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererCancelCaretPrefix": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererCancelComposableDrawable": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererCompletePointerSelectionDispatch": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererPublishInstalledSelectionOwner": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererRefusePointerSelectionDispatch": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererRefusePointerSelectionUpdateOrigin": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererSetComposableCommandCompletionPolicy": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererSetComposableCommandIdentity": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererSetComposableSemanticHelp": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererSetEffectObservation": "true",
    "internalRendererStageSelectionPaint": "CJGUI_INTERNAL_RENDERER_OK",
    "internalRendererTerminateDragEdgeRequest": "CJGUI_INTERNAL_RENDERER_OK",
}
# A fifteenth non-macOS true wrapper exists but has no native macOS counterpart;
# it is registered here so any *new* silent success wrapper is still refused.
EXPECTED_EXTRA_FALLBACKS = {"cjguiMultilineLocateBoundary": "true"}
EXPECTED_ALL_FALLBACKS = {**EXPECTED_SILENT_FALLBACKS, **EXPECTED_EXTRA_FALLBACKS}

# The exact SDK native closure: sixteen renderer units plus three siblings (19 C units); Pharos stays out.
SDK_NATIVE_UNITS = frozenset({
    "cjgui_windows_platform_answers.c",
    "cjgui_windows_renderer_api_scene_diagnostics.c",
    "cjgui_windows_renderer_api_services.c",
    "cjgui_windows_renderer_api_window_selection.c",
    "cjgui_windows_renderer_app.c",
    "cjgui_windows_renderer_geometry.c",
    "cjgui_windows_renderer_gfx.c",
    "cjgui_windows_renderer_installed_range.c",
    "cjgui_windows_renderer_kernel.c",
    "cjgui_windows_renderer_ownedtext_gate.c",
    "cjgui_windows_renderer_plain_engine.c",
    "cjgui_windows_renderer_pointer_input.c",
    "cjgui_windows_renderer_present.c",
    "cjgui_windows_renderer_probes_and_answers.c",
    "cjgui_windows_renderer_scene.c",
    "cjgui_windows_renderer_scroll_bands.c",
    "cjgui_windows_renderer_textraster.c",
    "cjgui_windows_system_services.c",
    "cjgui_windows_wic.c",
})
EXCLUDED_NATIVE_UNITS = frozenset({
    "cjgui_windows_posix_compat.c",
    "pharos_windows_app_support.c",
})
# Private ABI header of the excluded Pharos units; never exported.
EXCLUDED_NATIVE_HEADERS = frozenset({"pharos_windows_abi.h"})
SDK_NATIVE_HEADERS = frozenset({
    "native/include/cjgui_internal_renderer.h",
    "native/src/cjgui_windows_renderer_internal.h",
    "native/src/cjgui_windows_wic.h",
})

SDK_TEMPLATES = {
    "ui_only": "windows-ui-only",
    "mixed_form": "windows-mixed-form",
    "document_workbench": "windows-document-workbench",
    "workspace_workbench": "windows-workspace-workbench",
    "prototype_host": "windows-prototype-host",
    "asset_library": "windows-asset-library",
}

WINDOWS_LINK_LIBS = (
    "-ld3d11", "-ld3dcompiler", "-ldxgi", "-ldxguid", "-ldwrite", "-limm32",
    "-luuid", "-luser32", "-lgdi32", "-ladvapi32", "-lole32",
    "-lwindowscodecs", "-lws2_32",
)

OLD_PACKAGE_MARKER = "sdk-common-r17-plus-windows-p36"
OLD_COMMIT_MARKER = "2258623f"

ANSI = re.compile(r"\x1b\[[0-9;]*m")


class Gate:
    """Collect PASS/FAIL/SKIP rows and the final exit status."""

    def __init__(self) -> None:
        self.passed = 0
        self.failed: list[tuple[str, str]] = []
        self.skipped: list[tuple[str, str]] = []

    def check(self, label: str, condition: bool, detail: str = "") -> bool:
        if condition:
            self.passed += 1
            print(f"PASS  {label}")
            return True
        self.failed.append((label, detail))
        print(f"FAIL  {label}" + (f": {detail}" if detail else ""))
        return False

    def skip(self, label: str, detail: str = "") -> None:
        self.skipped.append((label, detail))
        print(f"SKIP  {label}" + (f": {detail}" if detail else ""))

    def summary(self) -> int:
        print()
        print(f"[summary] pass={self.passed} fail={len(self.failed)} skip={len(self.skipped)}")
        for label, detail in self.failed:
            print(f"  FAILED {label}" + (f": {detail}" if detail else ""))
        for label, detail in self.skipped:
            print(f"  SKIPPED {label}" + (f": {detail}" if detail else ""))
        return 0 if not self.failed else 1


# ---------------------------------------------------------------------------
# Small text utilities.
# ---------------------------------------------------------------------------


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def mask_comments(text: str) -> str:
    """Blank out C/Cangjie comments while preserving offsets and newlines."""
    out = list(text)
    index = 0
    length = len(text)
    in_line = False
    in_block = False
    while index < length:
        char = text[index]
        if in_line:
            if char == "\n":
                in_line = False
            else:
                out[index] = " "
        elif in_block:
            if text.startswith("*/", index):
                out[index] = " "
                out[index + 1] = " "
                index += 2
                in_block = False
                continue
            if char != "\n":
                out[index] = " "
        elif text.startswith("//", index):
            out[index] = " "
            out[index + 1] = " "
            index += 2
            in_line = True
            continue
        elif text.startswith("/*", index):
            out[index] = " "
            out[index + 1] = " "
            index += 2
            in_block = True
            continue
        index += 1
    return "".join(out)


def matching_brace(text: str, open_index: int) -> int:
    depth = 0
    for index in range(open_index, len(text)):
        char = text[index]
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return index
    return -1


def strip_ansi(text: str) -> str:
    return ANSI.sub("", text)


def cleaned_diagnostics(text: str) -> tuple[list[str], list[str]]:
    clean = strip_ansi(text)
    errors = [line for line in clean.splitlines() if re.search(r"\b(?:fatal )?error:", line)]
    warnings = [line for line in clean.splitlines() if re.search(r"\bwarning:", line)]
    return errors, warnings


# ---------------------------------------------------------------------------
# Compile-time condition evaluation (header ``#if`` and Cangjie ``@When``).
# ---------------------------------------------------------------------------


def _eval_boolean(expr: str) -> bool | None:
    """Evaluate a boolean expression that was already reduced to 0/1/and/or."""
    if re.search(r"[A-Za-z_]", re.sub(r"\b(?:and|or|not)\b", "", expr)):
        return None
    try:
        return bool(eval(expr, {"__builtins__": {}}, {}))  # noqa: S307 - reduced to 0/1
    except Exception:
        return None


def eval_c_expression(expr: str, macros: dict[str, bool]) -> bool | None:
    expr = re.sub(
        r"defined\s*\(\s*(\w+)\s*\)",
        lambda match: "1" if macros.get(match.group(1), False) else "0",
        expr,
    )
    expr = re.sub(
        r"defined\s+(\w+)",
        lambda match: "1" if macros.get(match.group(1), False) else "0",
        expr,
    )
    expr = re.sub(
        r"\b[A-Za-z_]\w*\b",
        lambda match: "1" if macros.get(match.group(0), False) else "0",
        expr,
    )
    expr = re.sub(r"\b(0x[0-9A-Fa-f]+|\d+)[uUlL]+\b", r"\1", expr)
    expr = expr.replace("&&", " and ").replace("||", " or ")
    expr = re.sub(r"!\s*(?!=)", " not ", expr)
    return _eval_boolean(expr)


def preprocess_c_view(
    text: str, macros: dict[str, bool]
) -> tuple[str, list[tuple[str, ...]]]:
    """Return the active lines and the enclosing directives of each line."""
    active_lines: list[str] = []
    stacks: list[tuple[str, ...]] = []
    stack: list[dict[str, object]] = []
    active = True

    for line in mask_comments(text).splitlines():
        directive = re.match(r"\s*#\s*(if|ifdef|ifndef|elif|else|endif)\b(.*)", line)
        if not directive:
            if active:
                active_lines.append(line)
                stacks.append(tuple(str(entry["directive"]) for entry in stack))
            continue
        kind = directive.group(1)
        rest = directive.group(2).strip()
        if kind == "if":
            value = bool(eval_c_expression(rest, macros))
            stack.append({
                "parent": active, "value": value, "taken": value,
                "directive": f"#if {rest}",
            })
            active = active and value
        elif kind == "ifdef":
            value = macros.get(rest, False)
            stack.append({
                "parent": active, "value": value, "taken": value,
                "directive": f"#ifdef {rest}",
            })
            active = active and value
        elif kind == "ifndef":
            value = not macros.get(rest, False)
            stack.append({
                "parent": active, "value": value, "taken": value,
                "directive": f"#ifndef {rest}",
            })
            active = active and value
        elif kind == "elif":
            if stack:
                entry = stack[-1]
                value = (not bool(entry["taken"])) and bool(eval_c_expression(rest, macros))
                entry["value"] = value
                entry["taken"] = bool(entry["taken"]) or value
                active = bool(entry["parent"]) and value
        elif kind == "else":
            if stack:
                entry = stack[-1]
                value = not bool(entry["taken"])
                entry["value"] = value
                entry["taken"] = True
                active = bool(entry["parent"]) and value
        elif kind == "endif":
            if stack:
                entry = stack.pop()
                active = bool(entry["parent"])
    return "\n".join(active_lines), stacks


ACCEPTED_HEADER_GUARDS = frozenset({
    "defined(__APPLE__)||defined(_WIN32)",
    "defined(_WIN32)||defined(__APPLE__)",
})
ACCEPTED_WHEN_GATES = frozenset({
    'os=="macOS"||os=="Windows"',
    'os=="Windows"||os=="macOS"',
})


def normalized_directive(directive: str) -> str:
    value = re.sub(r"^#\s*(?:if|ifdef|ifndef)\s+", "", directive)
    return re.sub(r"\s+", "", value)


def normalized_attribute(attribute: str) -> str:
    return re.sub(r"\s+", "", attribute)


def eval_when(attribute: str, os_name: str) -> bool | None:
    expr = re.sub(
        r'os\s*==\s*"([^"]*)"',
        lambda match: "1" if match.group(1) == os_name else "0",
        attribute,
    )
    expr = re.sub(
        r'os\s*!=\s*"([^"]*)"',
        lambda match: "0" if match.group(1) == os_name else "1",
        expr,
    )
    expr = expr.replace("&&", " and ").replace("||", " or ")
    expr = re.sub(r"!\s*(?!=)", " not ", expr)
    return _eval_boolean(expr)


def attribute_before(text: str, start: int) -> tuple[str | None, str]:
    """Return the ``@When`` attribute directly preceding ``start``."""
    attributes = list(re.finditer(r"@When\[([^\]]*)\]", text[:start]))
    if not attributes:
        return None, "no @When attribute"
    last = attributes[-1]
    between = text[last.end():start]
    if between.strip():
        return None, f"unrelated text between @When and function: {between.strip()[:60]!r}"
    return last.group(1), ""


# ---------------------------------------------------------------------------
# C / Cangjie symbol extraction.
# ---------------------------------------------------------------------------


def c_signatures(text: str, tail: str) -> dict[str, str]:
    pattern = r"\b(" + re.escape(PREFIX) + r"\w+)\s*\(([^;{}()]*)\)\s*" + tail
    return {match.group(1): match.group(2) for match in re.finditer(pattern, text)}


def read_tree(paths) -> str:
    return "\n".join(read_text(path) for path in sorted(paths))


def cangjie_signatures(text: str) -> dict[str, str]:
    return dict(
        re.findall(
            r"\bfunc\s+(" + re.escape(PREFIX) + r"\w+)\s*\(([^()]*)\)",
            text,
        )
    )


def fallback_rows(text: str) -> dict[str, str]:
    text = re.sub(r"(?m)^\s*//[^\n]*", "", text)
    pattern = (
        r'@When\[os != "macOS"\]\s*func\s+(\w+)\([^{}]*?\)\s*:\s*(?:Int32|Bool)\s*\{'
        r'\s*(?:return\s+)?(CJGUI_INTERNAL_RENDERER_OK|true)\s*\}'
    )
    return dict(re.findall(pattern, text))


def mac_native_calls(text: str) -> dict[str, set[str]]:
    result: dict[str, set[str]] = {}
    for match in re.finditer(
        r'@When\[os == "macOS"\]\s*func\s+(\w+)\([^{}]*?\)\s*:[^{}]*\{', text
    ):
        depth, end = 1, match.end()
        while depth and end < len(text):
            depth += (text[end] == "{") - (text[end] == "}")
            end += 1
        refs = set(
            re.findall(r"\b(" + re.escape(PREFIX) + r"\w+)\s*\(", text[match.end():end])
        )
        if refs:
            result[match.group(1)] = refs
    return result


def c_param_type(parameter: str) -> str:
    """Normalize a C parameter to its type, dropping the parameter name."""
    value = re.sub(r"\s+", " ", parameter.strip())
    match = re.match(r"^(.*?)([A-Za-z_]\w*)$", value)
    if match:
        head = match.group(1).rstrip()
        type_like = (
            head.endswith("*")
            or re.search(
                r"\b(?:void|char|short|int|long|float|double|_Bool|size_t|"
                r"u?int(?:8|16|32|64)_t|Cjgui\w+)\s*$",
                head,
            )
        )
        if head and type_like:
            value = head
    return re.sub(r"\s*\*\s*", "*", value).strip()


def normalized_param_types(signature: str) -> list[str]:
    if not signature.strip():
        return []
    return [c_param_type(part) for part in signature.split(",")]


# ---------------------------------------------------------------------------
# Repository discovery.
# ---------------------------------------------------------------------------


def locate_repo() -> Path:
    override = os.environ.get("CJGUI_W3_REPO")
    marker = Path("runtime/cjgui/native/cjgui_internal_renderer.h")
    if override:
        candidate = Path(override).expanduser().resolve()
        if not (candidate / marker).is_file():
            raise SystemExit(f"CJGUI_W3_REPO is not a CJGUI checkout: {candidate}")
        return candidate
    current = Path(__file__).resolve().parent
    for candidate in (current, *current.parents):
        if (candidate / marker).is_file():
            return candidate
    raise SystemExit(
        "cannot locate the CJGUI repository; set CJGUI_W3_REPO to the checkout"
    )


# ---------------------------------------------------------------------------
# Group 1: r17 selection-gesture guard.
# ---------------------------------------------------------------------------

GUARD_FIELDS = ("resourceId", "nodeKind", "selectionStart", "selectionEnd")
GUARD_TYPES = {
    "resourceId": "Int64",
    "nodeKind": "UInt32",
    "selectionStart": "UInt32",
    "selectionEnd": "UInt32",
}
OPS = {
    "<": operator.lt,
    "<=": operator.le,
    "==": operator.eq,
    ">=": operator.ge,
    ">": operator.gt,
}


def pump_result_types(source: str) -> dict[str, str] | None:
    marker = "struct InternalRendererPumpResult {"
    if marker not in source:
        return None
    block = source.split(marker, 1)[1].split("\n}", 1)[0]
    return dict(re.findall(r"\blet\s+(\w+)\s*:\s*(Int64|UInt32)\b", block))


def parse_guard_literal(token: str) -> int | None:
    token = token.strip()
    known = {
        "UInt32.Max": 0xFFFFFFFF,
        "UInt64.Max": 0xFFFFFFFFFFFFFFFF,
        "Int32.Max": 0x7FFFFFFF,
        "Int32.Min": -0x80000000,
        "Int64.Max": 0x7FFFFFFFFFFFFFFF,
        "Int64.Min": -0x8000000000000000,
    }
    if token in known:
        return known[token]
    match = re.fullmatch(
        r"(-?)\s*(0x[0-9A-Fa-f]+|\d+)\s*(?:u32|u64|i32|i64|u|i|U|L)?", token
    )
    if not match:
        return None
    sign = -1 if match.group(1) == "-" else 1
    return sign * int(match.group(2), 0)


def parse_guard_terms(condition: str) -> tuple[list[tuple[str, str, int]] | None, str]:
    terms: list[tuple[str, str, int]] = []
    for raw in condition.split("||"):
        match = re.fullmatch(
            r"\s*event\.(\w+)\s*(<=|>=|==|<|>)\s*(.+?)\s*", raw, re.S
        )
        if not match:
            return None, f"unrecognized early-return clause {raw.strip()!r}"
        field, op, literal = match.group(1), match.group(2), match.group(3)
        if field not in GUARD_TYPES:
            return None, f"unexpected event field {field!r} in early-return guard"
        value = parse_guard_literal(literal)
        if value is None:
            return None, f"unrecognized guard literal {literal!r}"
        terms.append((field, op, value))
    return terms, ""


def guard_rejects(
    terms: list[tuple[str, str, int]], values: dict[str, int]
) -> bool:
    return any(
        OPS[op](values[field], limit)
        for field, op, limit in terms
        if field in values
    )


def extract_windows_gesture_guard(source: str) -> tuple[str | None, str]:
    masked = mask_comments(source)
    match = re.search(r"\bfunc\s+finishWindowsSelectionGestureDecision\s*\(", masked)
    if not match:
        return None, "finishWindowsSelectionGestureDecision is missing"
    open_index = masked.find("{", match.end())
    if open_index < 0:
        return None, "gesture decision body is missing"
    close_index = matching_brace(masked, open_index)
    if close_index < 0:
        return None, "gesture decision body is unbalanced"
    body = masked[open_index + 1:close_index]
    native_index = body.find("cjguiWindowsSelectionGestureNative")
    if native_index < 0:
        return None, "first cjguiWindowsSelectionGestureNative call is missing"
    prefix = body[:native_index]
    guards = list(
        re.finditer(r"if\s*\(([^{}]*)\)\s*\{\s*return\s*\}", prefix, re.S)
    )
    if not guards:
        return None, "no early-return guard precedes the first native gesture call"
    return guards[-1].group(1), ""


def check_r17_guard(repo: Path, gate: Gate) -> None:
    print("\n[group 1] r17 selection-gesture guard")
    values_path = repo / "runtime/cjgui/src/runtime_renderer_session_values.cj"
    geometry_path = repo / "runtime/cjgui/src/composable_ui_window_selection_geometry.cj"
    if not values_path.is_file():
        gate.check("r17: runtime_renderer_session_values.cj present", False, str(values_path))
        return
    if not geometry_path.is_file():
        gate.check("r17: composable_ui_window_selection_geometry.cj present", False,
                   str(geometry_path))
        return

    types = pump_result_types(read_text(values_path))
    if types is None:
        gate.check("r17: InternalRendererPumpResult is present", False,
                   "struct marker not found")
        return
    mismatched = {
        field: (types.get(field), GUARD_TYPES[field])
        for field in GUARD_FIELDS
        if types.get(field) != GUARD_TYPES[field]
    }
    gate.check(
        "r17: gesture wire field types are Int64/UInt32 as expected",
        not mismatched,
        f"expected {GUARD_TYPES}, got {mismatched}",
    )

    condition, reason = extract_windows_gesture_guard(read_text(geometry_path))
    if condition is None:
        gate.check("r17: early-return guard exists before the native gesture read",
                   False, reason)
        return
    gate.check("r17: early-return guard exists before the native gesture read", True)

    terms, reason = parse_guard_terms(condition)
    if terms is None:
        gate.check("r17: early-return guard has a recognized shape", False, reason)
        return
    gate.check(
        "r17: early-return guard has a recognized shape", True,
        f"{len(terms)} clause(s): {re.sub(r'\\s+', ' ', condition.strip())}",
    )

    def rejects(field: str, value: int) -> bool:
        return any(
            OPS[op](value, limit) for name, op, limit in terms if name == field
        )

    missing_clauses: list[str] = []
    if not rejects("resourceId", -1):
        missing_clauses.append("resourceId < 0")
    if not (rejects("nodeKind", 0x80000000) and rejects("nodeKind", 0xFFFFFFFF)):
        missing_clauses.append(
            "nodeKind negative-encoding guard (>= 0x80000000u32)"
        )
    if not rejects("selectionStart", 0xFFFFFFFF):
        missing_clauses.append("selectionStart == UInt32.Max")
    if not rejects("selectionEnd", 0xFFFFFFFF):
        missing_clauses.append("selectionEnd == UInt32.Max")
    gate.check(
        "r17: guard rejects negative resource, both negative kind encodings "
        "and both missing endpoints",
        not missing_clauses,
        "missing " + "; ".join(missing_clauses),
    )

    base = {"resourceId": 7, "nodeKind": 10, "selectionStart": 12, "selectionEnd": 19}
    cases = [
        ("valid forward", base, False),
        ("valid reverse", {**base, "selectionStart": 19, "selectionEnd": 12}, False),
        ("valid zero resource and start",
         {**base, "resourceId": 0, "selectionStart": 0}, False),
        ("valid zero-length selection",
         {**base, "selectionStart": 0, "selectionEnd": 0}, False),
        ("negative resource", {**base, "resourceId": -1}, True),
        ("negative resource Int64.Min",
         {**base, "resourceId": -(2 ** 63)}, True),
        ("negative kind 0xFFFFFFFF", {**base, "nodeKind": 0xFFFFFFFF}, True),
        ("negative kind 0x80000000", {**base, "nodeKind": 0x80000000}, True),
        ("missing start", {**base, "selectionStart": 0xFFFFFFFF}, True),
        ("missing end", {**base, "selectionEnd": 0xFFFFFFFF}, True),
    ]
    wrong: list[str] = []
    for name, values, expected in cases:
        rejected = guard_rejects(terms, values)
        print(f"      {name}: early_return={rejected} expect={expected}")
        if rejected != expected:
            wrong.append(name)
    gate.check(
        "r17: valid forward/reverse/zero controls still reach the native call",
        not wrong,
        "mismatched cases: " + ", ".join(wrong),
    )


# ---------------------------------------------------------------------------
# Group 2: native C ABI contract and owned_multiline_viewport.
# ---------------------------------------------------------------------------


def check_header_viewport(repo: Path, gate: Gate) -> bool:
    header_path = repo / "runtime/cjgui/native/cjgui_internal_renderer.h"
    if not header_path.is_file():
        gate.check("native: public header present", False, str(header_path))
        return False
    header = read_text(header_path)
    windows_text, windows_stacks = preprocess_c_view(
        header,
        {"__APPLE__": False, "_WIN32": True, "CJGUI_INTERNAL_TESTING": False},
    )
    apple_text, _ = preprocess_c_view(
        header,
        {"__APPLE__": True, "_WIN32": False, "CJGUI_INTERNAL_TESTING": False},
    )
    windows_signatures = c_signatures(windows_text, ";")
    apple_signatures = c_signatures(apple_text, ";")

    visible = VIEWPORT in windows_signatures
    gate.check(
        "native: owned_multiline_viewport is declared in the Windows production view",
        visible,
        "prototype is hidden or missing for _WIN32",
    )
    gate.check(
        "native: owned_multiline_viewport remains declared on macOS",
        VIEWPORT in apple_signatures,
        "the Windows fix must not retire the Apple declaration",
    )

    condition_ok = False
    enclosing: tuple[str, ...] = ()
    if visible:
        lines = windows_text.splitlines()
        for index, line in enumerate(lines):
            if re.search(r"\b" + re.escape(VIEWPORT) + r"\s*\(", line):
                enclosing = windows_stacks[index]
                condition_ok = any(
                    normalized_directive(condition) in ACCEPTED_HEADER_GUARDS
                    for condition in enclosing
                )
                break
    gate.check(
        "native: viewport prototype is guarded by defined(__APPLE__) || defined(_WIN32)",
        condition_ok,
        f"enclosing conditions: {list(enclosing)}",
    )

    native_dir = repo / "runtime/cjgui/platforms/windows/native"
    definitions: dict[str, str] = {}
    if native_dir.is_dir():
        definitions = c_signatures(read_tree(native_dir.glob("*.c")), r"\{")
    if visible and VIEWPORT in definitions:
        header_types = normalized_param_types(windows_signatures[VIEWPORT])
        native_types = normalized_param_types(definitions[VIEWPORT])
        gate.check(
            "native: viewport prototype signature matches the Windows C definition",
            header_types == native_types,
            f"header={header_types} native={native_types}",
        )
    else:
        gate.check(
            "native: viewport prototype signature matches the Windows C definition",
            False,
            "prototype or C definition is missing",
        )
    return visible


def check_cangjie_viewport(repo: Path, gate: Gate) -> None:
    text_path = repo / "runtime/cjgui/src/runtime_renderer_text_geometry.cj"
    if not text_path.is_file():
        gate.check("cangjie: runtime_renderer_text_geometry.cj present", False,
                   str(text_path))
        return
    text = read_text(text_path)
    masked = mask_comments(text)

    foreign_attributes: list[str] = []
    for match in re.finditer(r"@When\[([^\]]*)\]\s*foreign\s*\{", masked):
        open_index = masked.find("{", match.start(), match.end())
        close_index = matching_brace(masked, open_index)
        block = masked[open_index + 1:close_index]
        if re.search(r"\bfunc\s+" + re.escape(VIEWPORT) + r"\s*\(", block):
            foreign_attributes.append(match.group(1))
    gate.check(
        "cangjie: viewport foreign declaration is present",
        len(foreign_attributes) == 1,
        f"found {len(foreign_attributes)} foreign block(s) containing it",
    )
    if len(foreign_attributes) == 1:
        attribute = foreign_attributes[0]
        gate.check(
            'cangjie: viewport foreign gate is @When[os == "macOS" || os == "Windows"]',
            normalized_attribute(attribute) in ACCEPTED_WHEN_GATES
            and eval_when(attribute, "macOS") is True
            and eval_when(attribute, "Windows") is True,
            f"@When[{attribute}]",
        )

    wrappers = list(
        re.finditer(r"\bfunc\s+internalRendererOwnedMultilineViewport\s*\(", masked)
    )
    native_wrappers: list[tuple[str, str]] = []
    fallback_wrappers: list[tuple[str, str]] = []
    for match in wrappers:
        open_index = masked.find("{", match.end())
        close_index = matching_brace(masked, open_index)
        body = masked[open_index + 1:close_index]
        attribute, reason = attribute_before(masked, match.start())
        if attribute is None:
            gate.check(
                "cangjie: every internalRendererOwnedMultilineViewport is gated",
                False, reason,
            )
            continue
        if VIEWPORT in body:
            native_wrappers.append((attribute, body))
        elif re.search(r"\bNone\b", body):
            fallback_wrappers.append((attribute, body))

    gate.check(
        "cangjie: one native viewport wrapper exists",
        len(native_wrappers) == 1,
        f"found {len(native_wrappers)}",
    )
    if len(native_wrappers) == 1:
        attribute = native_wrappers[0][0]
        gate.check(
            'cangjie: native viewport wrapper gate is '
            '@When[os == "macOS" || os == "Windows"]',
            normalized_attribute(attribute) in ACCEPTED_WHEN_GATES
            and eval_when(attribute, "macOS") is True
            and eval_when(attribute, "Windows") is True,
            f"@When[{attribute}]",
        )
    gate.check(
        "cangjie: one complementary None fallback exists",
        len(fallback_wrappers) == 1,
        f"found {len(fallback_wrappers)}",
    )
    if len(fallback_wrappers) == 1:
        attribute = fallback_wrappers[0][0]
        gate.check(
            "cangjie: None fallback is disabled on macOS and Windows",
            eval_when(attribute, "macOS") is False
            and eval_when(attribute, "Windows") is False,
            f"@When[{attribute}]",
        )


def check_content_version(repo: Path, gate: Gate) -> None:
    scroll_path = repo / "runtime/cjgui/src/composable_ui_window_scroll.cj"
    if not scroll_path.is_file():
        gate.check("cangjie: composable_ui_window_scroll.cj present", False,
                   str(scroll_path))
        return
    masked = mask_comments(read_text(scroll_path))
    class_match = re.search(r"\bclass\s+CjguiOwnedMultilineViewport\s*\{", masked)
    if not class_match:
        gate.check("cangjie: CjguiOwnedMultilineViewport class is present", False)
        return
    open_index = class_match.end() - 1
    close_index = matching_brace(masked, open_index)
    body = masked[open_index + 1:close_index]
    field = re.search(
        r"(?m)^\s*((?:(?:public|private|protected|internal|static|mut)\s+)*)"
        r"let\s+contentVersion\s*:\s*Int64\b",
        body,
    )
    if not field:
        gate.check(
            "cangjie: CjguiOwnedMultilineViewport.contentVersion is declared",
            False, "contentVersion: Int64 not found",
        )
        return
    modifiers = field.group(1).split()
    gate.check(
        "cangjie: CjguiOwnedMultilineViewport.contentVersion is public",
        "public" in modifiers,
        f"modifiers={modifiers or ['<none>']}",
    )


# ---------------------------------------------------------------------------
# Native probe and MinGW closure.
# ---------------------------------------------------------------------------

PROBE_SOURCE = r"""
#include <stddef.h>
#include <stdint.h>
#include "cjgui_internal_renderer.h"

typedef uint8_t (*cjgui_owned_multiline_viewport_fn)(uint64_t, uint64_t, uint64_t,
    int64_t, uint64_t, double *, double *, double *);

_Static_assert(CJGUI_INTERNAL_RENDERER_ABI_VERSION == 8u, "renderer ABI version");
_Static_assert(sizeof(CjguiInternalCommandSource) == 104, "command source size");
_Static_assert(sizeof(CjguiInternalRendererEvent) == 184, "renderer event size");
_Static_assert(sizeof(CjguiInternalRendererPreparationOperation) == 64,
               "preparation operation size");
_Static_assert(offsetof(CjguiInternalCommandSource, retirementReason) == 100,
               "command source retirement field");
_Static_assert(offsetof(CjguiInternalRendererEvent, textNotificationPair) == 44,
               "renderer event notification pair");
_Static_assert(offsetof(CjguiInternalRendererPreparationOperation, commandRows) == 56,
               "preparation operation command rows");

/* The volatile initializer forces a relocation against the real C symbol, so
   the archive link fails if the viewport entry point is missing. */
static cjgui_owned_multiline_viewport_fn volatile cjgui_probe_viewport =
    cjgui_internal_renderer_owned_multiline_viewport;

int main(void) {
    return cjgui_probe_viewport == 0;
}
"""


def find_mingw() -> tuple[str | None, str | None, str | None]:
    return (
        shutil.which("x86_64-w64-mingw32-gcc"),
        shutil.which("x86_64-w64-mingw32-ar"),
        shutil.which("x86_64-w64-mingw32-nm"),
    )


def run_command(command: list[str], timeout: int = 300) -> subprocess.CompletedProcess:
    return subprocess.run(
        command,
        text=True,
        capture_output=True,
        timeout=timeout,
        check=False,
    )


def first_diagnostics(errors: list[str], warnings: list[str], limit: int = 3) -> str:
    rows = [line.strip() for line in (*errors, *warnings) if line.strip()]
    return " | ".join(rows[:limit])


def check_native_closure(
    gate: Gate,
    label: str,
    native_dir: Path,
    include_dirs: list[Path],
    units: set[str],
    expect_exact_units: bool,
) -> None:
    """Compile the native closure, the layout probe and the static link."""
    gcc, ar, nm = find_mingw()
    if not (gcc and ar and nm):
        gate.skip(
            f"{label}: MinGW native compile and link closure",
            "x86_64-w64-mingw32 toolchain is not installed",
        )
        return
    if not native_dir.is_dir():
        gate.check(f"{label}: native source directory present", False, str(native_dir))
        return

    disk_units = {path.name for path in native_dir.glob("*.c") if path.is_file()}
    gate.check(
        f"{label}: expected native units are present",
        units <= disk_units,
        f"missing {sorted(units - disk_units)}",
    )
    if expect_exact_units:
        gate.check(
            f"{label}: native closure is exactly the {len(units)} SDK units",
            disk_units == units,
            f"extra {sorted(disk_units - units)}; missing {sorted(units - disk_units)}",
        )

    with tempfile.TemporaryDirectory(prefix="cjgui-w3-native-") as temporary:
        build = Path(temporary)
        objects: list[Path] = []
        compile_errors: dict[str, str] = {}
        compile_warnings: dict[str, str] = {}
        for name in sorted(units):
            source = native_dir / name
            if not source.is_file():
                continue
            obj = build / (source.stem + ".o")
            command = [gcc, "-std=c11", "-O2", "-D_WIN32_WINNT=0x0A00"]
            for directory in include_dirs:
                command += ["-I", str(directory)]
            command += ["-c", str(source), "-o", str(obj)]
            result = run_command(command)
            errors, warnings = cleaned_diagnostics(result.stderr)
            if result.returncode != 0:
                errors = errors or [result.stderr]
            if errors:
                compile_errors[name] = first_diagnostics(errors, warnings)
            if warnings:
                compile_warnings[name] = first_diagnostics([], warnings)
            if result.returncode == 0 and not errors:
                objects.append(obj)

        gate.check(
            f"{label}: {len(units)} native units compile with 0 errors / 0 warnings",
            not compile_errors
            and not compile_warnings
            and len(objects) == len(units),
            f"compiled {len(objects)}/{len(units)}; "
            + " | ".join(
                f"{name}: {detail}"
                for name, detail in sorted({**compile_errors, **compile_warnings}.items())
            )[:1200],
        )

        probe = build / "viewport_probe.c"
        probe.write_text(PROBE_SOURCE, encoding="utf-8")
        probe_obj = build / "viewport_probe.o"
        command = [gcc, "-std=c11", "-O2", "-D_WIN32_WINNT=0x0A00"]
        for directory in include_dirs:
            command += ["-I", str(directory)]
        command += ["-c", str(probe), "-o", str(probe_obj)]
        probe_result = run_command(command)
        probe_errors, probe_warnings = cleaned_diagnostics(probe_result.stderr)
        probe_ok = probe_result.returncode == 0 and not probe_errors and not probe_warnings
        gate.check(
            f"{label}: viewport C probe compiles and production struct layouts match "
            "104/184/64 bytes",
            probe_ok,
            first_diagnostics(probe_errors, probe_warnings),
        )

        if not probe_ok or len(objects) != len(units):
            gate.check(
                f"{label}: static archive closes the viewport entry point",
                False,
                "probe or native units failed before the archive step",
            )
            return

        archive = build / "libcjgui_internal_renderer.a"
        archive_result = run_command([ar, "rcs", str(archive), *map(str, objects)])
        if archive_result.returncode != 0:
            gate.check(
                f"{label}: static archive closes the viewport entry point", False,
                archive_result.stderr.strip()[:800],
            )
            return
        nm_result = run_command([nm, "-g", str(archive)])
        definitions = set(
            re.findall(r"(?m)^[0-9A-Fa-f]+\s+T\s+(\S+)$", nm_result.stdout)
        )
        gate.check(
            f"{label}: static archive exports owned_multiline_viewport",
            VIEWPORT in definitions,
            f"{VIEWPORT} is not a global T symbol",
        )

        dll = build / "cjgui_w3_probe.dll"
        link_command = [
            gcc, "-shared", "-o", str(dll), "-Wl,--gc-sections",
            str(probe_obj), str(archive), *WINDOWS_LINK_LIBS,
        ]
        link_result = run_command(link_command)
        link_errors, link_warnings = cleaned_diagnostics(link_result.stderr)
        if link_result.returncode != 0 and not link_errors:
            link_errors = [link_result.stderr]
        gate.check(
            f"{label}: probe links against the static archive (closure complete)",
            link_result.returncode == 0 and not link_errors,
            first_diagnostics(link_errors, link_warnings),
        )
        if link_result.returncode == 0 and dll.is_file():
            dll_nm = run_command([nm, "-g", str(dll)])
            gate.check(
                f"{label}: linked image carries the viewport definition",
                bool(re.search(
                    r"(?m)^[0-9A-Fa-f]+\s+T\s+" + re.escape(VIEWPORT) + r"$",
                    dll_nm.stdout,
                )),
                "symbol is absent from the linked image",
            )


def check_native_contract(repo: Path, gate: Gate) -> None:
    print("\n[group 2] native C ABI contract and owned_multiline_viewport")
    check_header_viewport(repo, gate)
    check_cangjie_viewport(repo, gate)
    check_content_version(repo, gate)

    native_dir = repo / "runtime/cjgui/platforms/windows/native"
    disk_units = {path.name for path in native_dir.glob("*.c")} if native_dir.is_dir() else set()
    gate.check(
        "native: POSIX shim and Pharos support stay outside the 19-unit SDK closure",
        disk_units - set(SDK_NATIVE_UNITS) == set(EXCLUDED_NATIVE_UNITS),
        f"unregistered native units: "
        f"{sorted(disk_units - set(SDK_NATIVE_UNITS) - set(EXCLUDED_NATIVE_UNITS))}; "
        f"missing excluded units: "
        f"{sorted(set(EXCLUDED_NATIVE_UNITS) - disk_units)}",
    )
    missing_headers = [h for h in EXCLUDED_NATIVE_HEADERS
                       if not (native_dir / h).is_file()]
    gate.check("native: Pharos ABI header stays beside its excluded POSIX/Pharos units",
               not missing_headers, f"missing excluded headers: {missing_headers}")
    include_dirs = [repo / "runtime/cjgui/native", native_dir]
    check_native_closure(
        gate,
        "native",
        native_dir,
        include_dirs,
        set(SDK_NATIVE_UNITS),
        expect_exact_units=False,
    )


# ---------------------------------------------------------------------------
# Group 3: ABI delta, signedness and silent-fallback snapshot.
# ---------------------------------------------------------------------------


def diff_detail(actual: set, expected: set) -> str:
    extra = sorted(actual - expected)
    gone = sorted(expected - actual)
    parts = []
    if extra:
        parts.append("unregistered/extra: " + ", ".join(extra))
    if gone:
        parts.append("missing from accepted baseline: " + ", ".join(gone))
    return "; ".join(parts)


def check_abi_snapshot(repo: Path, gate: Gate) -> None:
    print("\n[group 3] ABI delta snapshot")
    cj = repo / "runtime/cjgui"
    header_path = cj / "native/cjgui_internal_renderer.h"
    native_dir = cj / "platforms/windows/native"
    src_dir = cj / "src"
    if not header_path.is_file() or not native_dir.is_dir() or not src_dir.is_dir():
        gate.check(
            "abi: repository layout is complete",
            False,
            f"header={header_path.is_file()} native={native_dir.is_dir()} src={src_dir.is_dir()}",
        )
        return

    header = read_text(header_path)
    windows_text, _ = preprocess_c_view(
        header,
        {"__APPLE__": False, "_WIN32": True, "CJGUI_INTERNAL_TESTING": False},
    )
    apple_text, _ = preprocess_c_view(
        header,
        {"__APPLE__": True, "_WIN32": False, "CJGUI_INTERNAL_TESTING": False},
    )
    test_text, _ = preprocess_c_view(
        header,
        {"__APPLE__": False, "_WIN32": True, "CJGUI_INTERNAL_TESTING": True},
    )
    head_signatures = c_signatures(windows_text, ";")
    apple_signatures = c_signatures(apple_text, ";")
    test_signatures = c_signatures(test_text, ";")

    native_functions = c_signatures(read_tree(native_dir.glob("*.c")), r"\{")
    all_cj = read_tree(src_dir.glob("**/*.cj"))
    cj_signatures_map = cangjie_signatures(all_cj)

    missing = set(native_functions) - set(head_signatures)
    apple_visible = missing & set(apple_signatures)
    test_visible = missing & set(test_signatures)
    unlisted = missing - apple_visible - test_visible
    matched = unlisted & set(cj_signatures_map)

    print(
        f"      native internal definitions={len(native_functions)} "
        f"windows header prototypes={len(head_signatures)} "
        f"missing={len(missing)} apple_visible={len(apple_visible)} "
        f"test_visible={len(test_visible)} unlisted_cangjie={len(matched)}"
    )

    gate.check(
        "abi: owned_multiline_viewport is no longer missing from the production header",
        VIEWPORT not in missing,
        "the Wave 3 viewport prototype is still absent",
    )
    gate.check(
        "abi: exactly the accepted 21 Cangjie foreign prototypes remain unlisted",
        {name.removeprefix(PREFIX) for name in matched} == EXPECTED_MISSING_CJ,
        diff_detail(
            {name.removeprefix(PREFIX) for name in matched},
            EXPECTED_MISSING_CJ,
        ),
    )
    gate.check(
        "abi: the full header-missing set is exactly the accepted baseline",
        {name.removeprefix(PREFIX) for name in missing}
        == {name.removeprefix(PREFIX) for name in EXPECTED_HEADER_MISSING},
        diff_detail(
            {name.removeprefix(PREFIX) for name in missing},
            {name.removeprefix(PREFIX) for name in EXPECTED_HEADER_MISSING},
        ),
    )
    gate.check(
        "abi: no new Windows-only header-missing helper appeared",
        {name.removeprefix(PREFIX) for name in (missing - set(cj_signatures_map))}
        == EXPECTED_MISSING_NO_CJ,
        diff_detail(
            {name.removeprefix(PREFIX)
             for name in (missing - set(cj_signatures_map))},
            EXPECTED_MISSING_NO_CJ,
        ),
    )

    signedness: set[tuple[str, int, str, str]] = set()
    for name in sorted(
        (set(head_signatures) | matched) & set(native_functions) & set(cj_signatures_map)
    ):
        signature = head_signatures.get(name) or native_functions[name]
        cj_signature = cj_signatures_map[name]
        for index, (c_param, cj_param) in enumerate(
            zip(signature.split(","), cj_signature.split(","))
        ):
            c_type = re.match(r"\s*(u?int(?:8|16|32|64)_t)\s+\w+\s*$", c_param)
            cj_type = re.search(r":\s*(U?Int(?:8|16|32|64))\s*$", cj_param)
            if c_type and cj_type:
                c_signed = not c_type.group(1).startswith("u")
                cj_signed = not cj_type.group(1).startswith("U")
                if c_signed != cj_signed:
                    signedness.add((
                        name.removeprefix(PREFIX),
                        index,
                        c_type.group(1),
                        cj_type.group(1),
                    ))
    gate.check(
        "abi: the 7 equal-width signedness differences are unchanged",
        signedness == EXPECTED_SIGNEDNESS,
        diff_detail(
            {f"{name}[{index}] {c_type}/{cj_type}"
             for name, index, c_type, cj_type in signedness},
            {f"{name}[{index}] {c_type}/{cj_type}"
             for name, index, c_type, cj_type in EXPECTED_SIGNEDNESS},
        ),
    )

    fallback = fallback_rows(all_cj)
    mac_native = mac_native_calls(all_cj)
    silent = {name: value for name, value in fallback.items() if name in mac_native}
    gate.check(
        "abi: the accepted 14 silent non-macOS OK/true wrappers are unchanged",
        silent == EXPECTED_SILENT_FALLBACKS,
        diff_detail(
            {f"{name}={value}" for name, value in silent.items()},
            {f"{name}={value}" for name, value in EXPECTED_SILENT_FALLBACKS.items()},
        ),
    )
    gate.check(
        "abi: no unregistered silent OK/true fallback was added",
        fallback == EXPECTED_ALL_FALLBACKS,
        diff_detail(
            {f"{name}={value}" for name, value in fallback.items()},
            {f"{name}={value}" for name, value in EXPECTED_ALL_FALLBACKS.items()},
        ),
    )


# ---------------------------------------------------------------------------
# Group 4: full SDK acceptance.
# ---------------------------------------------------------------------------

MANIFEST_FIELDS = (
    "format", "profile", "package", "package_version", "source_commit",
    "cangjie_sdk", "skill_version", "files",
)
MANIFEST_DIGESTS = ("exported_content_sha256", "source_content_sha256")
SHA256_HEX = re.compile(r"[0-9a-f]{64}")
TEMPLATE_IMAGE_NAME = re.compile(r'"([A-Za-z0-9_.-]+\.(?:png|jpe?g|gif))"')


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify_sdk_identity(sdk: Path, gate: Gate) -> dict | None:
    print("\n[group 4] full SDK acceptance: manifest/VERSION identity")
    manifest_path = sdk / "source-manifest.json"
    version_path = sdk / "VERSION.json"
    if not manifest_path.is_file() or not version_path.is_file():
        gate.check(
            "sdk: source-manifest.json and VERSION.json are present",
            False,
            f"manifest={manifest_path.is_file()} version={version_path.is_file()}",
        )
        return None
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        gate.check("sdk: source-manifest.json is valid JSON", False, str(error))
        return None
    gate.check("sdk: source-manifest.json is valid JSON", isinstance(manifest, dict))
    if not isinstance(manifest, dict):
        return None
    try:
        version = json.loads(version_path.read_text(encoding="utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        gate.check("sdk: VERSION.json is valid JSON", False, str(error))
        return manifest
    gate.check("sdk: VERSION.json is valid JSON", isinstance(version, dict))
    if not isinstance(version, dict):
        return manifest

    missing_fields = [field for field in (*MANIFEST_FIELDS, *MANIFEST_DIGESTS)
                      if field not in manifest]
    gate.check(
        "sdk: manifest carries every identity field",
        not missing_fields,
        f"missing {missing_fields}",
    )
    if manifest.get("format") != 1:
        gate.check("sdk: manifest format is 1", False, repr(manifest.get("format")))
    else:
        gate.check("sdk: manifest format is 1", True)
    gate.check(
        "sdk: manifest profile is windows-x64-dev-preview",
        manifest.get("profile") == "windows-x64-dev-preview",
        repr(manifest.get("profile")),
    )

    rows = manifest.get("files")
    if not isinstance(rows, list) or not rows:
        gate.check("sdk: manifest lists file rows", False, repr(type(rows)))
        return manifest
    gate.check("sdk: manifest lists file rows", True, f"{len(rows)} row(s)")

    row_errors: list[str] = []
    seen: set[str] = set()
    for row in rows:
        if not isinstance(row, dict):
            row_errors.append(f"non-object row {row!r}")
            continue
        missing = [field for field in ("path", "bytes", "sha256", "origin")
                   if field not in row]
        if missing:
            row_errors.append(f"row missing {missing}: {row!r}")
            continue
        path = row["path"]
        if not load_exporter()._valid_export_path(path):
            row_errors.append(f"invalid path {path!r}")
            continue
        if path == "source-manifest.json":
            row_errors.append("manifest lists itself")
        if path in seen:
            row_errors.append(f"duplicate path {path!r}")
        seen.add(path)
        if type(row["bytes"]) is not int or row["bytes"] < 0:
            row_errors.append(f"invalid size for {path!r}")
        if not isinstance(row["sha256"], str) or not SHA256_HEX.fullmatch(row["sha256"]):
            row_errors.append(f"invalid sha256 for {path!r}")
        if not isinstance(row["origin"], str) or not row["origin"]:
            row_errors.append(f"invalid origin for {path!r}")
    gate.check(
        "sdk: every manifest row is well formed",
        not row_errors,
        "; ".join(row_errors[:6]),
    )
    if row_errors:
        return manifest

    exported = sha256_bytes(
        "\n".join(f'{row["path"]} {row["sha256"]}' for row in rows).encode()
    )
    source = sha256_bytes(
        "\n".join(f'{row["origin"]} {row["sha256"]}' for row in rows).encode()
    )
    gate.check(
        "sdk: exported_content_sha256 matches the rows",
        manifest.get("exported_content_sha256") == exported,
        f"{manifest.get('exported_content_sha256')} != {exported}",
    )
    gate.check(
        "sdk: source_content_sha256 matches the rows",
        manifest.get("source_content_sha256") == source,
        f"{manifest.get('source_content_sha256')} != {source}",
    )

    actual_files: set[str] = set()
    symlinks: list[str] = []
    for entry in sdk.rglob("*"):
        if entry.is_symlink():
            symlinks.append(entry.relative_to(sdk).as_posix())
        elif entry.is_file():
            actual_files.add(entry.relative_to(sdk).as_posix())
    actual_files.discard("source-manifest.json")
    gate.check("sdk: package contains no symbolic links", not symlinks,
               ", ".join(symlinks[:8]))
    gate.check(
        "sdk: on-disk files are exactly the manifest rows",
        actual_files == seen,
        f"missing={sorted(seen - actual_files)[:8]} "
        f"extra={sorted(actual_files - seen)[:8]}",
    )

    content_errors: list[str] = []
    for row in rows:
        path = sdk / row["path"]
        if not path.is_file():
            content_errors.append(f"missing {row['path']}")
            continue
        if path.stat().st_size != row["bytes"]:
            content_errors.append(f"size {row['path']}")
        elif sha256_file(path) != row["sha256"]:
            content_errors.append(f"sha256 {row['path']}")
    gate.check(
        "sdk: every file matches its recorded size and sha256",
        not content_errors,
        "; ".join(content_errors[:6]),
    )

    gate.check(
        "sdk: VERSION.json is a manifest row",
        "VERSION.json" in seen,
        "VERSION.json is not listed",
    )
    shared_fields = ("profile", "package", "package_version", "source_commit",
                     "cangjie_sdk", "skill_version")
    mismatched = {
        field: (manifest.get(field), version.get(field))
        for field in shared_fields
        if version.get(field) != manifest.get(field)
    }
    gate.check(
        "sdk: manifest and VERSION.json agree on every shared identity field",
        not mismatched,
        str(mismatched),
    )
    gate.check(
        "sdk: source_commit is a full 40-hex revision",
        isinstance(version.get("source_commit"), str)
        and bool(re.fullmatch(r"[0-9a-f]{40}", version["source_commit"])),
        repr(version.get("source_commit")),
    )

    stale: list[str] = []
    for label, document in (("manifest", manifest), ("VERSION", version)):
        package_version = document.get("package_version")
        source_commit = document.get("source_commit")
        if isinstance(package_version, str) and OLD_PACKAGE_MARKER in package_version:
            stale.append(f"{label}.package_version={package_version!r}")
        if isinstance(source_commit, str) and OLD_COMMIT_MARKER in source_commit:
            stale.append(f"{label}.source_commit={source_commit!r}")
    gate.check(
        "sdk: package_version/source_commit do not cite the old r17 p36 snapshot",
        not stale,
        "; ".join(stale),
    )
    return manifest


def check_sdk_filenames(sdk: Path, gate: Gate) -> None:
    """Cangjie 1.1.5 on Windows rejects source file names over 206 characters."""
    try:
        rows = json.loads((sdk / "source-manifest.json").read_text(encoding="utf-8"))["files"]
        names = [(PurePosixPath(row["path"]).name, row["path"]) for row in rows]
    except (OSError, ValueError, KeyError, TypeError) as error:
        gate.check("sdk: manifest filename rows are checkable", False, str(error))
        return
    over = [path for name, path in names if len(name) > 180]
    gate.check("sdk: every exported file name is at most 180 characters",
               not over, str(over[:6]))
    over = [path for name, path in names if path.endswith(".cj") and len(name) > 140]
    gate.check("sdk: every exported .cj file name is at most 140 characters",
               not over, str(over[:6]))
    try:
        load_exporter()._verify_export_path_tree(
            ((row["path"], row.get("origin", "")) for row in rows), manifest_mode=True)
    except ValueError as error:
        tree_error = str(error)
    else:
        tree_error = ""
    gate.check("sdk: manifest paths obey the three-stage Windows path-tree rules",
               not tree_error, tree_error)
    sources = sdk / "framework/framework-sources.txt"
    listed = sources.read_text(encoding="utf-8").splitlines() if sources.is_file() else []
    root = sdk / "framework/src"
    actual = sorted(path.relative_to(root).as_posix()
                    for path in root.rglob("*") if path.is_file())
    gate.check("sdk: framework-sources.txt matches the exported framework sources",
               bool(listed) and listed == actual and len(listed) == len(set(listed)),
               f"listed={len(listed)} actual={len(actual)}")


def sdk_header_viewport_visible(sdk: Path) -> bool:
    header_path = sdk / "native/include/cjgui_internal_renderer.h"
    if not header_path.is_file():
        return False
    header = read_text(header_path)
    windows_text, _ = preprocess_c_view(
        header,
        {"__APPLE__": False, "_WIN32": True, "CJGUI_INTERNAL_TESTING": False},
    )
    apple_text, _ = preprocess_c_view(
        header,
        {"__APPLE__": True, "_WIN32": False, "CJGUI_INTERNAL_TESTING": False},
    )
    return (
        VIEWPORT in c_signatures(windows_text, ";")
        and VIEWPORT in c_signatures(apple_text, ";")
    )


def check_sdk_native(sdk: Path, gate: Gate) -> None:
    print("\n[group 4] full SDK acceptance: native closure")
    native_src = sdk / "native/src"
    native_include = sdk / "native/include"
    disk_units = {
        path.name for path in native_src.glob("*.c") if path.is_file()
    } if native_src.is_dir() else set()
    gate.check(
        "sdk: native/src is exactly the 19 certified C units",
        disk_units == set(SDK_NATIVE_UNITS),
        f"extra={sorted(disk_units - set(SDK_NATIVE_UNITS))} "
        f"missing={sorted(set(SDK_NATIVE_UNITS) - disk_units)}",
    )
    excluded_names = set(EXCLUDED_NATIVE_UNITS) | set(EXCLUDED_NATIVE_HEADERS)
    leaked = sorted(path.relative_to(sdk).as_posix()
                    for path in (sdk / "native").rglob("*")
                    if path.is_file() and path.name in excluded_names) \
        if (sdk / "native").is_dir() else []
    gate.check("sdk: POSIX shim, Pharos support and ABI header are never exported",
               not leaked, f"leaked {leaked}")
    missing_headers = [
        relative for relative in sorted(SDK_NATIVE_HEADERS)
        if not (sdk / relative).is_file()
    ]
    gate.check(
        "sdk: the three native headers travel with the package",
        not missing_headers,
        f"missing {missing_headers}",
    )
    gate.check(
        "sdk: viewport prototype is Windows- and macOS-visible in the SDK header",
        sdk_header_viewport_visible(sdk),
        "the exported public header lacks the Wave 3 prototype",
    )
    check_native_closure(
        gate,
        "sdk",
        native_src,
        [native_include, native_src],
        set(SDK_NATIVE_UNITS),
        expect_exact_units=True,
    )


def template_entries(root: Path) -> set[str]:
    return {
        path.relative_to(root).as_posix()
        for path in root.rglob("*")
        if path.is_file()
    }


def check_sdk_templates(sdk: Path, gate: Gate) -> None:
    print("\n[group 4] full SDK acceptance: six Windows templates")
    templates_root = sdk / "templates"
    for name, expected_kind in sorted(SDK_TEMPLATES.items()):
        root = templates_root / name
        gate.check(f"templates: {name} is present", root.is_dir(), str(root))
        if not root.is_dir():
            continue
        required = ("cjpm.toml.template", "cjgui-app.json.template", "README.md",
                    "src/main.cj")
        missing = [relative for relative in required if not (root / relative).is_file()]
        gate.check(
            f"templates: {name} has its manifest, sources and README",
            not missing,
            f"missing {missing}",
        )
        entries = template_entries(root)

        manifest_data: dict | None = None
        manifest_file = root / "cjgui-app.json.template"
        if manifest_file.is_file():
            try:
                manifest_data = json.loads(manifest_file.read_text(encoding="utf-8-sig"))
            except (UnicodeDecodeError, json.JSONDecodeError) as error:
                gate.check(f"templates: {name} app manifest is valid JSON", False,
                           str(error))
        if manifest_data is not None:
            gate.check(
                f"templates: {name} app manifest identity is complete",
                isinstance(manifest_data, dict)
                and manifest_data.get("format") == 1
                and manifest_data.get("kind") == expected_kind
                and manifest_data.get("sdk") == "__CJGUI_SDK_RELATIVE__"
                and manifest_data.get("sdkManifestSha256")
                == "__CJGUI_SDK_MANIFEST_SHA256__",
                f"manifest={manifest_data!r}",
            )
        else:
            gate.check(f"templates: {name} app manifest identity is complete", False,
                       "manifest is missing or invalid")

        cjpm_file = root / "cjpm.toml.template"
        cjpm_text = read_text(cjpm_file) if cjpm_file.is_file() else ""
        dependency_errors: list[str] = []
        for required_text in (
            "[package]",
            'src-dir = "src"',
            "[dependencies]",
            'cjgui = { path = "__CJGUI_SDK_RELATIVE__/framework" }',
            'cjgui_shared_operation_core = { path = '
            '"__CJGUI_SDK_RELATIVE__/framework/shared_operation_core" }',
            "[ffi.c]",
            'cjgui_internal_renderer = { path = "./.cjgui/native/lib" }',
        ):
            if required_text not in cjpm_text:
                dependency_errors.append(required_text)
        if name == "asset_library":
            rule_dependency = (
                'cjgui_rule_set_application = { path = '
                '"__CJGUI_SDK_RELATIVE__/framework/rule_set_application" }'
            )
            if rule_dependency not in cjpm_text:
                dependency_errors.append(rule_dependency)
        gate.check(
            f"templates: {name} dependency declaration is complete",
            not dependency_errors,
            f"missing {dependency_errors}",
        )

        resource_errors: list[str] = []
        working = ""
        if isinstance(manifest_data, dict):
            working = manifest_data.get("workingDirectory") or ""
        resource_root = working.rstrip("/") if working else ""
        if working != "app" and resource_root:
            if not any(entry.startswith(resource_root + "/") for entry in entries):
                resource_errors.append(f"workingDirectory={working!r} folder absent")
        for source in sorted((root / "src").glob("*.cj")):
            if source.name.endswith("_test.cj"):
                continue
            for image in TEMPLATE_IMAGE_NAME.findall(read_text(source)):
                resource = f"{resource_root}/{image}" if resource_root else image
                if resource not in entries:
                    resource_errors.append(f"{source.name} -> {resource}")
        gate.check(
            f"templates: {name} ships every referenced working-directory resource",
            not resource_errors,
            "; ".join(resource_errors[:6]),
        )

    extras = {
        "mixed_form": ("client.py",),
        "document_workbench": ("client.py", "workbench.example.cfg"),
        "workspace_workbench": ("client.py", "workspace.cfg",
                                "resources/workspace-beacon.png"),
        "prototype_host": ("workspace-project/prototype.json",
                           "assets-project/prototype.json",
                           "src/prototype_workspace_platform.cj"),
        "asset_library": ("resources/preview-swatch.png",
                          "resources/composable-beacon.png"),
    }
    for name, relatives in sorted(extras.items()):
        root = templates_root / name
        missing = [relative for relative in relatives if not (root / relative).is_file()]
        gate.check(
            f"templates: {name} ships its documented consumer entries",
            not missing,
            f"missing {missing}",
        )

    rule_root = sdk / "framework/rule_set_application"
    rule_sources = list((rule_root / "src").glob("*.cj")) if (rule_root / "src").is_dir() else []
    gate.check(
        "templates: asset_library dependency framework/rule_set_application is packaged",
        (rule_root / "cjpm.toml").is_file() and bool(rule_sources),
        f"cjpm={ (rule_root / 'cjpm.toml').is_file() } sources={len(rule_sources)}",
    )


def check_shared_operation_gates(sdk: Path, gate: Gate) -> None:
    print("\n[group 4] full SDK acceptance: targeted-only catalog / SUBMIT gate")
    shared_src = sdk / "framework/shared_operation_core/src"
    transport_path = shared_src / "shared_operation_transport.cj"
    generated_path = shared_src / "shared_operation_generated_ui_transport.cj"
    if not transport_path.is_file() or not generated_path.is_file():
        gate.check(
            "shared: transport and generated-UI transport sources are packaged",
            False,
            f"transport={transport_path.is_file()} generated={generated_path.is_file()}",
        )
        return
    gate.check(
        "shared: transport and generated-UI transport sources are packaged", True
    )
    transport = read_text(transport_path)
    gate_texts = {
        "GET_GENERATED_UI": (
            r'if\s*\(\s*authorization\.permitsAction\("GET_GENERATED_UI"\)\s*\)'
            r'\s*\{\s*if\s*\(\s*generatedUi\.isAvailable\(\)\s*\)'
        ),
        "SUBMIT_GENERATED_UI": (
            r'if\s*\(\s*authorization\.permitsAction\("SUBMIT_GENERATED_UI"\)\s*\)'
            r'\s*\{\s*if\s*\(\s*generatedUi\.isAvailable\(\)\s*\)'
        ),
    }
    located = {
        action: bool(re.search(pattern, transport))
        for action, pattern in gate_texts.items()
    }
    gate.check(
        "shared: catalog and SUBMIT actions are gated by generatedUi.isAvailable()",
        all(located.values()),
        f"located={located}",
    )
    gate.check(
        "shared: both generated-UI actions are present",
        '"GET_GENERATED_UI"' in transport and '"SUBMIT_GENERATED_UI"' in transport,
        "an action descriptor is missing",
    )
    generated = read_text(generated_path)
    targeted_tokens = (
        "targetedGeneratedUiProvider",
        "installTargeted",
        "dispatchTargetedGeneratedUiSubmit",
        "GET_GENERATED_UI_TARGET_STRUCTURE",
        "SUBMIT_GENERATED_UI_TARGET",
    )
    missing_tokens = [token for token in targeted_tokens if token not in generated]
    gate.check(
        "shared: targeted generated-UI provider and SUBMIT route are locatable",
        not missing_tokens,
        f"missing {missing_tokens}",
    )


def discover_cjc(repo: Path) -> tuple[Path | None, str, bool]:
    """Return (cjc, reason, explicitly_requested).

    A raw Cangjie toolchain is not enough: the Windows target needs a private
    view that maps the Windows standard-library modules.  Discovery therefore
    uses the staged W3_0B view (or an explicit CJGUI_W3_VIEW) and never guesses
    a raw ~/cangjie-toolchains path.
    """
    override = os.environ.get("CJGUI_W3_CJC")
    if override is not None:
        if override.strip().lower() in ("", "skip", "none", "off", "0"):
            return None, "disabled by CJGUI_W3_CJC", True
        candidate = Path(override).expanduser()
        return (
            candidate if candidate.is_file() else None,
            f"CJGUI_W3_CJC does not name a file: {candidate}",
            True,
        )
    view_override = os.environ.get("CJGUI_W3_VIEW")
    if view_override:
        candidate = Path(view_override).expanduser() / "bin" / "cjc"
        return (
            candidate if candidate.is_file() else None,
            f"CJGUI_W3_VIEW does not name a private view with bin/cjc: {candidate}",
            True,
        )
    stage_view = repo.parent / "stages" / "W3_0B" / "sdk-view" / "bin" / "cjc"
    if stage_view.is_file():
        return stage_view, "", False
    return None, "no local Cangjie private view was found", False


def cjc_compile(
    cjc: Path,
    source: Path,
    module: str,
    output: Path,
    imports: list[Path],
    workspace: Path,
    extra: list[str] | None = None,
) -> subprocess.CompletedProcess:
    output.mkdir(parents=True, exist_ok=True)
    tmp = workspace / "tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    command = [
        str(cjc), "-p", str(source), "--module-name", module,
        "--target", "x86_64-w64-mingw32", "--output-type=staticlib",
        "-j", "4", "--error-count-limit", "all",
    ]
    for path in imports:
        command += ["--import-path", str(path)]
    command += list(extra or [])
    command += ["-o", str(output)]
    environment = dict(os.environ, TMPDIR=str(tmp))
    return subprocess.run(
        command,
        text=True,
        capture_output=True,
        timeout=1800,
        cwd=str(workspace),
        env=environment,
        check=False,
    )


def check_sdk_cjc(sdk: Path, repo: Path, gate: Gate) -> None:
    print("\n[group 4] full SDK acceptance: optional cjc template compile")
    cjc, reason, explicit = discover_cjc(repo)
    if cjc is None:
        if explicit and reason.startswith(
            ("CJGUI_W3_CJC does not name a file", "CJGUI_W3_VIEW does not name")
        ):
            gate.check("cjc: requested compiler is usable", False, reason)
        else:
            gate.skip("cjc: six-template compile", reason)
        return
    framework = sdk / "framework"
    required = (
        framework / "shared_operation_core/src",
        framework / "src",
        framework / "rule_set_application/src",
    )
    if not all(path.is_dir() for path in required):
        gate.skip(
            "cjc: six-template compile",
            "SDK framework sources are absent (not a complete export)",
        )
        return

    with tempfile.TemporaryDirectory(prefix="cjgui-w3-cjc-") as temporary:
        workspace = Path(temporary)
        outputs = {
            "shared": workspace / "shared",
            "core": workspace / "core",
            "rules": workspace / "rules",
        }
        failures: list[str] = []
        result = cjc_compile(
            cjc, framework / "shared_operation_core/src",
            "cjgui_shared_operation_core", outputs["shared"], [], workspace,
        )
        failures.extend(
            f"shared: {line.strip()}"
            for line in cleaned_diagnostics(result.stderr)[0][:3]
        )
        if result.returncode != 0 and not cleaned_diagnostics(result.stderr)[0]:
            failures.append(f"shared: rc={result.returncode}")
        result = cjc_compile(
            cjc, framework / "src", "cjgui", outputs["core"],
            [outputs["shared"]], workspace,
            ["--cfg", "cjgui_ohos_slider_capture=off"],
        )
        failures.extend(
            f"core: {line.strip()}"
            for line in cleaned_diagnostics(result.stderr)[0][:3]
        )
        if result.returncode != 0 and not cleaned_diagnostics(result.stderr)[0]:
            failures.append(f"core: rc={result.returncode}")
        result = cjc_compile(
            cjc, framework / "rule_set_application/src",
            "cjgui_rule_set_application", outputs["rules"],
            [outputs["shared"]], workspace,
        )
        failures.extend(
            f"rules: {line.strip()}"
            for line in cleaned_diagnostics(result.stderr)[0][:3]
        )
        if result.returncode != 0 and not cleaned_diagnostics(result.stderr)[0]:
            failures.append(f"rules: rc={result.returncode}")
        gate.check(
            "cjc: shared core, framework and rule-set application compile for Windows",
            not failures,
            " | ".join(failures)[:1200],
        )
        if failures:
            return

        template_failures: list[str] = []
        for name in sorted(SDK_TEMPLATES):
            source_root = sdk / "templates" / name / "src"
            if not source_root.is_dir():
                template_failures.append(f"{name}: src directory is missing")
                continue
            app_src = workspace / "app" / name / "src"
            app_src.mkdir(parents=True, exist_ok=True)
            for source in sorted(source_root.glob("*.cj")):
                text = read_text(source).replace(
                    "__CJGUI_APP_NAME__", f"cjgui_app_{name}"
                )
                (app_src / source.name).write_text(text, encoding="utf-8")
            result = cjc_compile(
                cjc, app_src, f"cjgui_app_{name}",
                workspace / "app" / name,
                [outputs["shared"], outputs["core"], outputs["rules"]],
                workspace,
                ["--cfg", "cjgui_ohos_slider_capture=off"],
            )
            errors = cleaned_diagnostics(result.stderr)[0]
            if result.returncode != 0 or errors:
                detail = " | ".join(line.strip() for line in errors[:2])
                template_failures.append(f"{name}: rc={result.returncode} {detail}")
        gate.check(
            "cjc: all six Windows templates compile for x86_64-w64-mingw32",
            not template_failures,
            "; ".join(template_failures)[:1200],
        )


# ---------------------------------------------------------------------------
# Entry point.
# ---------------------------------------------------------------------------


def main() -> int:
    repo = locate_repo()
    print("CJGUI Wave 3 core-alignment gate")
    print(f"  repo: {repo}")
    sdk_override = os.environ.get("CJGUI_W3_SDK")
    if sdk_override:
        sdk = Path(sdk_override).expanduser().resolve()
        print(f"  sdk:  {sdk}")
    else:
        sdk = None
        print("  sdk:  <source/baseline checks only>")

    gate = Gate()
    check_r17_guard(repo, gate)
    check_native_contract(repo, gate)
    check_abi_snapshot(repo, gate)
    if sdk is not None:
        gate.check("sdk: CJGUI_W3_SDK exists", sdk.is_dir(), str(sdk))
        if sdk.is_dir():
            verify_sdk_identity(sdk, gate)
            check_sdk_filenames(sdk, gate)
            check_sdk_native(sdk, gate)
            check_sdk_templates(sdk, gate)
            check_shared_operation_gates(sdk, gate)
            check_sdk_cjc(sdk, repo, gate)
    else:
        print("\n[group 4] full SDK acceptance")
        gate.skip("sdk: full package acceptance", "CJGUI_W3_SDK is not set")
    return gate.summary()


if __name__ == "__main__":
    raise SystemExit(main())

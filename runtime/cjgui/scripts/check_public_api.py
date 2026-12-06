#!/usr/bin/env python3
"""Inventory, usage and contract checks for the CJGUI first-version public API.

Only the Python standard library is used.  ``inventory`` parses top-level
``public`` declarations from ``src`` and ``shared_operation_core/src``;
``usage`` counts ordinary consumers by directory; ``propose`` turns both into
a deterministic stability-list draft following the F2 rules; ``check`` guards
the ``supported`` declarations, usage attribution and the three section 3F
visual groups; ``write-doc`` renders ``PUBLIC_API.md`` from the stability
list; ``compare`` reports removed, added and changed declarations between two
inventories, distinguishing breaking changes from additive optional named
parameters.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from collections import Counter
from pathlib import Path


FORMAT = 1
SOURCE_ROOTS = ("src", "shared_operation_core/src")
SEVEN_KINDS = frozenset(("class", "struct", "interface", "enum", "func", "let", "var"))
DECLARATION_MODIFIERS = frozenset((
    "abstract", "open", "sealed", "static", "mut", "unsafe", "foreign",
    "override", "operator",
))
CONSUMER_IGNORED_DIRECTORIES = frozenset((
    ".cjgui", "target", "artifacts", "__pycache__", ".git", ".build",
    "build-script-cache", "tests", "test", "testing",
))
_CONSUMER_IGNORED_LOWER = frozenset(name.lower() for name in CONSUMER_IGNORED_DIRECTORIES)
IDENTIFIER = re.compile(r"[A-Za-z_]\w*")
OPERATOR_SYMBOL = re.compile(r"[-+*/%<>=!&|^~.?:]+")
CANDIDATE_AREAS = frozenset((
    "host", "layout", "fields", "commands", "identity", "business",
    "generated", "collection", "document",
))
PLATFORMS = ("linux", "macos", "shared", "windows")
OS_PLATFORMS = ("linux", "macos", "windows")
OTHER_PLATFORM = "other"

LEVELS = {
    "supported": "首版候选线内向后兼容：不改名、不删除、不改既有参数；只允许增量添加。",
    "experimental": "随时可能变化，没有兼容承诺。",
}


class CheckError(Exception):
    """A user-facing input or checkout error."""


# ---------------------------------------------------------------------------
# Source lexical handling
# ---------------------------------------------------------------------------

def _line_comment_end(text, index):
    end = text.find("\n", index)
    return len(text) if end < 0 else end


def _block_comment_end(text, index):
    depth = 1
    end = index + 2
    length = len(text)
    while end < length and depth:
        if text.startswith("/*", end):
            depth += 1
            end += 2
        elif text.startswith("*/", end):
            depth -= 1
            end += 2
        else:
            end += 1
    return end


def _raw_string_end(text, index):
    """End offset of a raw string starting at ``r``."""
    if text.startswith('r"""', index):
        close = text.find('"""', index + 4)
        return len(text) if close < 0 else close + 3
    close = text.find('"', index + 2)
    return len(text) if close < 0 else close + 1


def _hash_raw_string_end(text, index):
    """End offset of a ``#"..."#``/``##'...'##`` raw string, if one starts here."""
    position = index
    while position < len(text) and text[position] == "#":
        position += 1
    if position >= len(text) or text[position] not in '"\'':
        return None
    closing = text[position] + "#" * (position - index)
    end = text.find(closing, position + 1)
    return len(text) if end < 0 else end + len(closing)


def _interpolation_end(text, index):
    """Return the offset after the ``}`` closing ``${`` at ``index``."""
    depth = 1
    position = index
    length = len(text)
    while position < length:
        if text.startswith("//", position):
            position = _line_comment_end(text, position)
            continue
        if text.startswith("/*", position):
            position = _block_comment_end(text, position)
            continue
        char = text[position]
        if char == "#":
            raw_end = _hash_raw_string_end(text, position)
            if raw_end is not None:
                position = raw_end
                continue
        if (char == "r" and position + 1 < length and text[position + 1] == '"'
                and not (position and (text[position - 1].isalnum()
                                       or text[position - 1] == "_"))):
            position = _raw_string_end(text, position)
            continue
        if char in ('"', "'"):
            position, _literals, _interpolations = _parse_string_literal(text, position)
            continue
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return position + 1
        position += 1
    return length


def _parse_string_literal(text, index):
    """Parse a normal string; return end and literal/interpolation spans.

    Literal spans cover the quotes and every character outside ``${...}``.
    Interpolation spans cover the expression inside ``${`` and ``}`` so the
    caller can scan real API references without treating literal text as use.
    """
    quote = text[index]
    triple = text.startswith(quote * 3, index)
    opening = 3 if triple else 1
    length = len(text)
    position = index + opening
    literal_start = index
    literals = []
    interpolations = []
    while position < length:
        if text[position] == "\\":
            position += 2
            continue
        if not triple and text[position] == quote:
            literals.append((literal_start, position + 1))
            return position + 1, literals, interpolations
        if triple and text.startswith(quote * 3, position):
            literals.append((literal_start, position + 3))
            return position + 3, literals, interpolations
        if text[position] == "$" and position + 1 < length and text[position + 1] == "{":
            literals.append((literal_start, position))
            expression_start = position + 2
            expression_end = _interpolation_end(text, expression_start)
            interpolations.append((expression_start, max(expression_start, expression_end - 1)))
            literal_start = expression_end
            position = expression_end
            continue
        position += 1
    literals.append((literal_start, length))
    return length, literals, interpolations


def _literal_spans(text):
    """Yield ``(start, end, kind)`` for comments and string/char literals."""
    length = len(text)
    index = 0
    while index < length:
        char = text[index]
        if text.startswith("//", index):
            end = _line_comment_end(text, index)
            yield index, end, "comment"
            index = end
            continue
        if text.startswith("/*", index):
            end = _block_comment_end(text, index)
            yield index, end, "comment"
            index = end
            continue
        if char == "#":
            end = _hash_raw_string_end(text, index)
            if end is not None:
                yield index, end, "string"
                index = end
                continue
        if char == "r" and index + 1 < length and text[index + 1] == '"':
            if index and (text[index - 1].isalnum() or text[index - 1] == "_"):
                index += 1
                continue
            end = _raw_string_end(text, index)
            yield index, end, "string"
            index = end
            continue
        if char in ('"', "'"):
            end, _literals, _interpolations = _parse_string_literal(text, index)
            yield index, end, "string"
            index = end
            continue
        index += 1


def _blank_range(masked, start, end):
    for position in range(start, min(end, len(masked))):
        if masked[position] != "\n":
            masked[position] = " "


def _mask_code(text, start, end, masked, preserve_interpolations):
    index = start
    while index < end:
        if text.startswith("//", index):
            comment_end = _line_comment_end(text, index)
            _blank_range(masked, index, comment_end)
            index = comment_end
            continue
        if text.startswith("/*", index):
            comment_end = _block_comment_end(text, index)
            _blank_range(masked, index, comment_end)
            index = comment_end
            continue
        if text[index] == "#":
            string_end = _hash_raw_string_end(text, index)
            if string_end is not None:
                _blank_range(masked, index, string_end)
                index = string_end
                continue
        if text[index] == "r" and index + 1 < end and text[index + 1] == '"':
            if index and (text[index - 1].isalnum() or text[index - 1] == "_"):
                index += 1
                continue
            string_end = _raw_string_end(text, index)
            _blank_range(masked, index, string_end)
            index = string_end
            continue
        if text[index] in ('"', "'"):
            string_end, literals, interpolations = _parse_string_literal(text, index)
            for literal_start, literal_end in literals:
                _blank_range(masked, literal_start, literal_end)
            for expression_start, expression_end in interpolations:
                if preserve_interpolations:
                    _blank_range(masked, expression_start - 2, expression_start)
                    _blank_range(masked, expression_end, expression_end + 1)
                    _mask_code(text, expression_start, expression_end, masked, True)
                else:
                    _blank_range(masked, expression_start - 2, expression_end + 1)
            index = string_end
            continue
        index += 1


def mask_source(text, preserve_interpolations=False):
    """Return ``text`` with comments and literals blanked, keeping offsets.

    When ``preserve_interpolations`` is true, code inside ``${...}`` stays
    visible while the surrounding literal text is blanked.
    """
    masked = list(text)
    _mask_code(text, 0, len(text), masked, preserve_interpolations)
    return "".join(masked)


def code_tokens(text):
    """Identifier tokens in code and interpolation expressions.

    Comments and literal text are ignored; ``${...}`` expressions are real
    code and must still produce references.
    """
    return set(IDENTIFIER.findall(mask_source(text, preserve_interpolations=True)))


# ---------------------------------------------------------------------------
# Platform conditions (``@When``)
# ---------------------------------------------------------------------------

_CONDITION_TOKEN = re.compile(
    r'''\s*(?:(&&|\|\||==|!=|!|\(|\))|"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'|([A-Za-z_]\w*))''')


def _condition_tokens(text):
    tokens = []
    position = 0
    length = len(text)
    while position < length:
        match = _CONDITION_TOKEN.match(text, position)
        if not match:
            position += 1
            continue
        position = match.end()
        if match.group(1):
            tokens.append(("op", match.group(1)))
        elif match.group(2) is not None:
            tokens.append(("string", match.group(2)))
        elif match.group(3) is not None:
            tokens.append(("string", match.group(3)))
        else:
            tokens.append(("ident", match.group(4)))
    return tokens


def _parse_condition(text):
    tokens = _condition_tokens(text)
    position = 0

    def peek():
        return tokens[position] if position < len(tokens) else (None, None)

    def take():
        nonlocal position
        token = peek()
        position += 1
        return token

    def parse_or():
        node = parse_and()
        while peek() == ("op", "||"):
            take()
            node = ("or", node, parse_and())
        return node

    def parse_and():
        node = parse_not()
        while peek() == ("op", "&&"):
            take()
            node = ("and", node, parse_not())
        return node

    def parse_not():
        if peek() == ("op", "!"):
            take()
            return ("not", parse_not())
        return parse_atom()

    def parse_atom():
        token = peek()
        if token == ("op", "("):
            take()
            node = parse_or()
            if peek() == ("op", ")"):
                take()
            return node
        if token[0] in ("ident", "string"):
            take()
            operator = peek()
            if operator[0] == "op" and operator[1] in ("==", "!="):
                take()
                return ("cmp", token, operator[1], take())
            return ("unknown",)
        take()
        return ("unknown",)

    return parse_or()


def _evaluate_condition(node, platform):
    """Three-valued evaluation: True, False or None for non-platform flags."""
    kind = node[0]
    if kind == "cmp":
        _lhs_kind, lhs = node[1]
        operator = node[2]
        rhs_kind, rhs = node[3]
        if lhs != "os" or rhs_kind != "string":
            return None
        name = rhs.lower()
        equal = platform == name if name in OS_PLATFORMS else False
        return equal if operator == "==" else not equal
    if kind == "not":
        value = _evaluate_condition(node[1], platform)
        return None if value is None else not value
    if kind in ("and", "or"):
        left = _evaluate_condition(node[1], platform)
        right = _evaluate_condition(node[2], platform)
        if kind == "and":
            if left is False or right is False:
                return False
            if left is True and right is True:
                return True
            return None
        if left is True or right is True:
            return True
        if left is False and right is False:
            return False
        return None
    return None


def platforms_for_condition(condition):
    """Platforms where ``condition`` can be true; unknown flags stay possible."""
    if condition is None:
        return list(OS_PLATFORMS)
    try:
        tree = _parse_condition(condition)
    except (IndexError, TypeError):
        return list(OS_PLATFORMS)
    return [platform for platform in OS_PLATFORMS
            if _evaluate_condition(tree, platform) is not False]


def _platform_hint(symbol, relative_file):
    """Fallback platform for declarations without an explicit ``@When``.

    Platform-specific filenames and names only ever narrow availability; they
    must never promote a Windows/Linux symbol into the macOS first version.
    """
    filename = Path(relative_file).name.lower()
    if filename.startswith(("windows_", "win_")) or symbol.startswith(
            ("CjguiWindows", "CJGUI_WINDOWS")):
        return ["windows"]
    if filename.startswith("linux_") or symbol.startswith(
            ("CjguiLinux", "CJGUI_LINUX")):
        return ["linux"]
    if filename.startswith(("macos_", "mac_")) or symbol.startswith(
            ("CjguiMacos", "CJGUI_MACOS")):
        return ["macos"]
    return list(OS_PLATFORMS)


def _when_annotations(masked, text):
    """Return ``(start, end, condition)`` for each ``@When[...]`` annotation."""
    annotations = []
    for match in re.finditer(r"@When\b", masked):
        position = match.end()
        while position < len(masked) and masked[position].isspace():
            position += 1
        if position >= len(masked) or masked[position] != "[":
            continue
        close = masked.find("]", position + 1)
        if close < 0:
            continue
        annotations.append((match.start(), close + 1, text[position + 1:close]))
    return annotations


def _preceding_when_condition(text, masked, position):
    """Condition of the ``@When`` annotation directly above a declaration."""
    index = position - 1
    condition = None
    while index >= 0:
        while index >= 0 and masked[index].isspace():
            index -= 1
        if index < 0:
            break
        if masked[index] == "]":
            open_index = masked.rfind("[", 0, index)
            if open_index < 0:
                break
            name_end = open_index
            while name_end > 0 and masked[name_end - 1].isspace():
                name_end -= 1
            name_start = name_end
            while name_start > 0 and (masked[name_start - 1].isalnum()
                                      or masked[name_start - 1] in "_@"):
                name_start -= 1
            name = masked[name_start:name_end]
            if name == "@When" and condition is None:
                condition = text[open_index + 1:index]
                index = name_start - 1
                continue
            if name.startswith("@"):
                index = name_start - 1
                continue
            break
        if masked[index].isalnum() or masked[index] in "_@":
            token_end = index + 1
            token_start = index
            while token_start > 0 and (masked[token_start - 1].isalnum()
                                       or masked[token_start - 1] in "_@"):
                token_start -= 1
            token = masked[token_start:token_end]
            if token.startswith("@"):
                index = token_start - 1
                continue
            break
        break
    return condition


def _matching_brace_end(masked, position):
    depth = 1
    cursor = position + 1
    length = len(masked)
    while cursor < length:
        if masked[cursor] == "{":
            depth += 1
        elif masked[cursor] == "}":
            depth -= 1
            if depth == 0:
                return cursor + 1
        cursor += 1
    return length


def _statement_end(masked, start):
    parentheses = brackets = braces = 0
    position = start
    length = len(masked)
    while position < length:
        char = masked[position]
        if char == "(":
            parentheses += 1
        elif char == ")":
            parentheses = max(0, parentheses - 1)
        elif char == "[":
            brackets += 1
        elif char == "]":
            brackets = max(0, brackets - 1)
        elif char == "{":
            braces += 1
        elif char == "}":
            if braces:
                braces -= 1
            else:
                return position
        elif char == ";" and not parentheses and not brackets and not braces:
            return position + 1
        elif char == "\n" and not parentheses and not brackets and not braces:
            return position
        position += 1
    return length


def _gated_scope_end(masked, start):
    """End of the declaration or block decorated by an ``@When`` annotation."""
    parentheses = brackets = 0
    position = start
    length = len(masked)
    while position < length:
        char = masked[position]
        if char == "(":
            parentheses += 1
        elif char == ")":
            parentheses = max(0, parentheses - 1)
        elif char == "[":
            brackets += 1
        elif char == "]":
            brackets = max(0, brackets - 1)
        elif not parentheses and not brackets:
            if char == "{":
                return _matching_brace_end(masked, position)
            if char == ";":
                return position + 1
            if char == "=" and not masked.startswith("==", position):
                return _statement_end(masked, position)
        position += 1
    return length


def _when_regions(masked, text):
    regions = []
    for _start, end, condition in _when_annotations(masked, text):
        scope_end = _gated_scope_end(masked, end)
        if scope_end > end:
            regions.append((end, scope_end, condition))
    return regions


def normalize_head(text):
    """Collapse a declaration head to one line, dropping comments.

    Whitespace in code becomes one space.  String and character literal
    contents are preserved verbatim so a default value cannot change the
    fingerprint just because it contains repeated spaces.
    """
    pieces = []
    position = 0
    length = len(text)
    pending_space = False

    def emit_space():
        nonlocal pending_space
        if pending_space and pieces and pieces[-1] != " ":
            pieces.append(" ")
        pending_space = False

    while position < length:
        matched = None
        for start, end, kind in _literal_spans(text[position:]):
            if start:
                break
            matched = (start, end, kind)
            break
        if matched is not None:
            start, end, kind = matched
            if kind == "comment":
                position += end
                continue
            emit_space()
            pieces.append(text[position:position + end])
            position += end
            continue
        char = text[position]
        if char.isspace():
            pending_space = True
            position += 1
            continue
        emit_space()
        pieces.append(char)
        position += 1
    return "".join(pieces).strip()


def _skip_space(masked, position):
    length = len(masked)
    while position < length and masked[position].isspace():
        position += 1
    return position


def _signature_end(masked, start, kind):
    """Find where the declaration head ends (body brace, initializer or ';').

    A ``=`` only ends the head for value declarations or after a function's
    parameter list, so an operator name such as ``operator func ==`` is not
    mistaken for an initializer.  A value declaration without an initializer
    (a class or struct stored property) ends at the newline; angle brackets
    keep a wrapped generic type annotation together.
    """
    length = len(masked)
    parentheses = 0
    brackets = 0
    angles = 0
    seen_parameters = False
    position = start
    value_heads = {"let", "var", "const", "type"}
    value_head = kind in value_heads
    while position < length:
        char = masked[position]
        if char == "(":
            if parentheses == 0:
                seen_parameters = True
            parentheses += 1
        elif char == ")":
            parentheses = max(0, parentheses - 1)
        elif char == "[":
            brackets += 1
        elif char == "]":
            brackets = max(0, brackets - 1)
        elif value_head and char == "<":
            if position + 1 < length and (masked[position + 1].isalnum()
                                          or masked[position + 1] in "_?"):
                angles += 1
        elif value_head and char == ">" and angles:
            if not (position and masked[position - 1] == "-"):
                angles -= 1
        elif parentheses == 0 and brackets == 0 and angles == 0:
            if char in "{;":
                return position
            if char == "=" and (value_head or seen_parameters):
                return position
            if char == "\n" and value_head:
                return position
        position += 1
    return length


_ENUM_DECLARATION_KEYWORDS = frozenset((
    "public", "private", "protected", "internal", "static", "func", "init",
    "let", "var", "const", "operator", "where", "mut", "unsafe", "foreign",
))


def _enum_cases(masked, body_start):
    """Case names declared directly in an enum body starting at ``{``.

    Source order is retained because it is the declaration order shown to
    consumers.  The comparison only needs set membership, but a stable list
    keeps ``compare`` output readable.
    """
    if body_start < 0 or body_start >= len(masked) or masked[body_start] != "{":
        return []
    body_end = _matching_brace_end(masked, body_start)
    body = masked[body_start + 1:body_end]
    cases = []
    seen = set()
    for match in re.finditer(r"(?m)(?:^|[|{])\s*([A-Za-z_]\w*)", body):
        name = match.group(1)
        if name in _ENUM_DECLARATION_KEYWORDS or name in seen:
            continue
        seen.add(name)
        cases.append(name)
    return cases


def _declaration_records(text, relative_file, module, start=0, limit=None,
                         target_depth=0):
    masked = mask_source(text)
    length = len(masked) if limit is None else min(limit, len(masked))
    depth = 0
    position = start
    records = []
    while position < length:
        char = masked[position]
        if char == "{":
            depth += 1
            position += 1
            continue
        if char == "}":
            depth = max(0, depth - 1)
            position += 1
            continue
        if not (depth == target_depth and masked.startswith("public", position)):
            position += 1
            continue
        before = masked[position - 1] if position else " "
        after = masked[position + 6] if position + 6 < length else " "
        if (before.isalnum() or before == "_") or (after.isalnum() or after == "_"):
            position += 6
            continue

        cursor = _skip_space(masked, position + 6)
        match = IDENTIFIER.match(masked, cursor)
        if not match:
            position += 6
            continue
        kind = match.group(0)
        kind_start = cursor
        cursor = _skip_space(masked, match.end())
        while kind in DECLARATION_MODIFIERS:
            next_match = IDENTIFIER.match(masked, cursor)
            if not next_match:
                break
            kind = next_match.group(0)
            kind_start = cursor
            cursor = _skip_space(masked, next_match.end())

        if kind == "init" and masked.startswith("(", cursor):
            # A constructor is named by its keyword: ``public init(...)`` is
            # the member ``init`` of its owner, including every overload.
            name = kind
        else:
            name_match = IDENTIFIER.match(masked, cursor)
            if name_match:
                name = name_match.group(0)
            else:
                operator_match = OPERATOR_SYMBOL.match(masked, cursor)
                name = operator_match.group(0) if operator_match else "<unnamed>"

        end = _signature_end(masked, kind_start, kind)
        fingerprint = normalize_head(text[position:end])
        condition = _preceding_when_condition(text, masked, position)
        record = {
            "symbol": name,
            "kind": kind,
            "module": module,
            "file": relative_file,
            "line": text.count("\n", 0, position) + 1,
            "fingerprint": fingerprint,
            "fingerprint_sha256": hashlib.sha256(fingerprint.encode("utf-8")).hexdigest(),
            "when": condition,
            "platforms": (platforms_for_condition(condition) if condition is not None
                          else _platform_hint(name, relative_file)),
        }
        if kind == "enum":
            record["enum_cases"] = _enum_cases(masked, end)
        records.append(record)
        position += 6
    return records


def _package_name(cjgui_root, source_root):
    package_directory = source_root.split("/", 1)[0]
    manifest = cjgui_root / package_directory / "cjpm.toml"
    if manifest.is_file():
        match = re.search(r'(?m)^\s*name\s*=\s*"([^"]+)"', manifest.read_text(errors="replace"))
        if match:
            return match.group(1)
    return "cjgui_shared_operation_core" if package_directory == "shared_operation_core" else "cjgui"


def _iter_source_files(directory):
    """Yield the package-root sources, not nested subpackages.

    Cangjie treats ``src/demo_support`` as a separate package
    (``cjgui.demo_support``); the delivery source set and the public API both
    cover the two package roots only, matching ``cjgui_package_source_paths``.
    """
    for path in sorted(directory.glob("*.cj")):
        if path.name.endswith("_test.cj"):
            continue
        if path.is_file():
            yield path


def resolve_cjgui_root(value):
    """Accept a repository root, a ``runtime/cjgui`` root or a package root."""
    path = Path(value).expanduser()
    if not path.exists():
        raise CheckError(f"root does not exist: {path}")
    path = path.resolve()
    if (path / "src").is_dir() and (path / "shared_operation_core").is_dir():
        return path
    nested = path / "runtime/cjgui"
    if (nested / "src").is_dir() and (nested / "shared_operation_core").is_dir():
        return nested.resolve()
    raise CheckError(f"not a CJGUI repository or package root: {path}")


# ---------------------------------------------------------------------------
# inventory
# ---------------------------------------------------------------------------

def scan_inventory(root):
    cjgui_root = resolve_cjgui_root(root)
    symbols = []
    other = []
    by_directory = {}
    by_kind = Counter()
    total_files = 0
    total_files_with_declarations = 0

    for source_root in SOURCE_ROOTS:
        directory = cjgui_root / source_root
        module = _package_name(cjgui_root, source_root)
        directory_counts = Counter()
        files = 0
        files_with_declarations = 0
        if directory.is_dir():
            for path in _iter_source_files(directory):
                files += 1
                relative = path.relative_to(cjgui_root).as_posix()
                records = _declaration_records(path.read_text(errors="replace"), relative, module)
                if records:
                    files_with_declarations += 1
                for record in records:
                    if record["kind"] in SEVEN_KINDS:
                        symbols.append(record)
                    else:
                        other.append(record)
                    directory_counts[record["kind"]] += 1
                    by_kind[record["kind"]] += 1
        declarations = sum(directory_counts.values())
        by_directory[source_root] = {
            "module": module,
            "source_files": files,
            "files_with_declarations": files_with_declarations,
            "declarations": declarations,
            "by_kind": dict(sorted(directory_counts.items())),
        }
        total_files += files
        total_files_with_declarations += files_with_declarations

    sort_key = lambda entry: (entry["file"], entry["line"], entry["symbol"],
                              entry["kind"], entry["fingerprint"])
    symbols.sort(key=sort_key)
    other.sort(key=sort_key)
    seven_kind_declarations = sum(1 for entry in symbols if entry["kind"] in SEVEN_KINDS)
    return {
        "format": FORMAT,
        "command": "inventory",
        "root": str(cjgui_root),
        "source_roots": list(SOURCE_ROOTS),
        "summary": {
            "source_files": total_files,
            "files_with_declarations": total_files_with_declarations,
            "declarations": seven_kind_declarations + len(other),
            "seven_kind_declarations": seven_kind_declarations,
            "other_declarations": len(other),
            "by_kind": dict(sorted(by_kind.items())),
            "by_directory": by_directory,
        },
        "symbols": symbols,
        "other_declarations": other,
    }


# ---------------------------------------------------------------------------
# usage
# ---------------------------------------------------------------------------

def _resolve_consumer_path(cjgui_root, value):
    if isinstance(value, dict):
        raise CheckError("consumers must be paths, not objects")
    path = Path(value).expanduser()
    if not path.is_absolute():
        path = cjgui_root / path
    if not path.exists():
        raise CheckError(f"consumer root does not exist: {value}")
    if not path.is_dir():
        raise CheckError(f"consumer root is not a directory: {value}")
    resolved = path.resolve()
    if _is_excluded_path(resolved.parts):
        raise CheckError(
            f"consumer root is inside an excluded directory: {value}")
    return resolved


def _is_excluded_path(path, ignored=CONSUMER_IGNORED_DIRECTORIES):
    parts = path.parts if isinstance(path, Path) else path
    return any(part in ignored for part in parts)


def _find_consumer_directories(scan_root, explicit=False):
    scan_root = scan_root.resolve()
    if (scan_root / "src").is_dir():
        return [scan_root]
    consumers = []
    for source in sorted(scan_root.rglob("src")):
        if not source.is_dir():
            continue
        consumer = source.parent
        relative_parts = consumer.relative_to(scan_root).parts
        if _is_excluded_path(relative_parts):
            continue
        consumers.append(consumer.resolve())
    if explicit and not consumers and any(scan_root.rglob("*.cj")):
        return [scan_root]
    return sorted(set(consumers))


def _consumer_label(cjgui_root, consumer):
    try:
        return consumer.relative_to(cjgui_root).as_posix()
    except ValueError:
        return str(consumer)


def classify_platform(cjgui_root, consumer):
    parts = Path(_consumer_label(cjgui_root, consumer)).parts
    if "macos_application" in parts:
        return "macos"
    if "windows_application" in parts:
        return "windows"
    if len(parts) >= 2 and parts[0] == "templates" and parts[1] == "application":
        return "linux"
    name = consumer.name.lower()
    if name.startswith("linux"):
        return "linux"
    marker_names = []
    try:
        marker_names = [entry.name.lower() for entry in consumer.iterdir()]
    except OSError:
        pass
    joined = " ".join(marker_names)
    if "macos" in joined:
        return "macos"
    if "linux" in joined:
        return "linux"
    manifest = consumer / "cjpm.toml"
    if manifest.is_file():
        text = manifest.read_text(errors="replace").lower()
        if "macos" in text:
            return "macos"
        if "linux" in text:
            return "linux"
    return "shared"


def _iter_consumer_sources(consumer):
    for directory, subdirectories, filenames in os.walk(consumer, followlinks=False):
        subdirectories[:] = sorted(
            name for name in subdirectories if name.lower() not in _CONSUMER_IGNORED_LOWER)
        for name in sorted(filenames):
            if not name.endswith(".cj") or name.endswith("_test.cj"):
                continue
            path = Path(directory) / name
            if path.is_file() and not path.is_symlink():
                yield path


def _consumer_symbol_tokens(consumer, symbol_names):
    tokens = set()
    sources = 0
    for path in _iter_consumer_sources(consumer):
        sources += 1
        tokens.update(code_tokens(path.read_text(errors="replace")))
    return tokens & symbol_names, sources


def _consumer_symbol_references(cjgui_root, consumer, symbol_names):
    """Map referenced symbols to the platforms where the reference is active.

    A reference outside ``@When`` inherits the directory platform.  A reference
    inside a ``@When`` declaration body takes the platforms where that
    condition can hold, so a Windows branch inside a macOS consumer is Windows
    evidence rather than macOS evidence.
    """
    directory_platform = classify_platform(cjgui_root, consumer)
    references = {}
    sources = 0
    for path in _iter_consumer_sources(consumer):
        sources += 1
        text = path.read_text(errors="replace")
        masked = mask_source(text)
        code = mask_source(text, preserve_interpolations=True)
        annotations = _when_annotations(masked, text)
        annotation_spans = [(start, end) for start, end, _condition in annotations]
        regions = _when_regions(masked, text)
        for match in IDENTIFIER.finditer(code):
            name = match.group(0)
            if name not in symbol_names:
                continue
            position = match.start()
            if any(start <= position < end for start, end in annotation_spans):
                continue
            active = [condition for start, end, condition in regions
                      if start <= position < end]
            if active:
                platforms = set(OS_PLATFORMS)
                for condition in active:
                    platforms &= set(platforms_for_condition(condition))
                if not platforms:
                    platforms = {OTHER_PLATFORM}
            else:
                platforms = {directory_platform}
            references.setdefault(name, set()).update(platforms)
    return references, sources


def _is_prototype_host(cjgui_root, consumer):
    try:
        return "prototype_host_app" in consumer.relative_to(cjgui_root).parts
    except ValueError:
        return False


def _default_consumer_roots(cjgui_root):
    """Directories scanned when the caller does not name consumer roots.

    Besides the repository's ``templates``/``examples``, an exported SDK keeps
    its bundled examples at ``<package>/consumers`` while the framework root is
    ``<package>/framework/cjgui``.  Include that directory so the documented
    default ``check`` command sees the shipped examples too.
    """
    roots = [cjgui_root / "templates", cjgui_root / "examples"]
    if cjgui_root.parent.name == "framework":
        roots.append(cjgui_root.parent.parent / "consumers")
    roots.append(cjgui_root / "consumers")
    return [root.resolve() for root in roots if root.is_dir()]


def scan_usage(root, inventory=None, consumers=None, platform="all",
               expected_symbols=None):
    if platform not in ("all",) + PLATFORMS:
        raise CheckError(f"unknown platform filter: {platform}")
    cjgui_root = resolve_cjgui_root(root)
    if inventory is None:
        inventory = scan_inventory(cjgui_root)
    if consumers is not None and not isinstance(consumers, (list, tuple)):
        raise CheckError("consumers must be a list of paths")

    expected_names = set()
    for name in expected_symbols or ():
        if isinstance(name, str) and name:
            expected_names.add(name)

    if consumers is None:
        requested_roots = _default_consumer_roots(cjgui_root)
    else:
        requested_roots = [_resolve_consumer_path(cjgui_root, value) for value in consumers]
    requested_roots = [path for path in requested_roots if path.exists()]

    all_declarations = list(inventory.get("symbols", [])) + list(inventory.get("other_declarations", []))
    # Expected names that lost their source declaration stay in the scan set:
    # ordinary consumers may still reference them, and that reference is the
    # evidence check needs to report a deleted-but-consumed symbol.
    symbol_names = {entry["symbol"] for entry in all_declarations} | expected_names
    declarations = {}
    for entry in all_declarations:
        declarations.setdefault(entry["symbol"], []).append(entry)

    consumer_paths = []
    for scan_root in requested_roots:
        consumer_paths.extend(_find_consumer_directories(
            scan_root, explicit=consumers is not None))
    consumer_paths = sorted(set(consumer_paths))
    ordinary = []
    prototype = None
    prototype_root = cjgui_root / "examples/prototype_host_app"
    if prototype_root.is_dir():
        prototype = prototype_root.resolve()
    for consumer in consumer_paths:
        if _is_prototype_host(cjgui_root, consumer) or consumer == prototype:
            continue
        ordinary.append(consumer)

    consumer_records = []
    references = {}
    for consumer in ordinary:
        consumer_platform = classify_platform(cjgui_root, consumer)
        if platform != "all" and consumer_platform != platform:
            continue
        relative = _consumer_label(cjgui_root, consumer)
        consumer_references, source_count = _consumer_symbol_references(
            cjgui_root, consumer, symbol_names)
        consumer_records.append({
            "name": relative,
            "platform": consumer_platform,
            "source_files": source_count,
            "symbols_referenced": len(consumer_references),
        })
        for symbol, platforms in consumer_references.items():
            references.setdefault(symbol, []).append(
                (relative, tuple(sorted(platforms))))

    symbols = []
    for name in sorted(set(declarations) | set(references)):
        evidence = sorted(references.get(name, []))
        platform_counts = Counter(
            platform for _relative, platforms in evidence for platform in platforms)
        declaration_list = declarations.get(name, [])
        if declaration_list:
            canonical = sorted(
                declaration_list,
                key=lambda entry: (entry["file"], entry["line"], entry["kind"],
                                   entry["fingerprint"]),
            )[0]
            kinds = sorted({entry["kind"] for entry in declaration_list})
            modules = sorted({entry["module"] for entry in declaration_list})
        else:
            canonical = None
            kinds = []
            modules = []
        symbols.append({
            "symbol": name,
            "kind": (kinds[0] if len(kinds) == 1 else
                     "mixed" if kinds else "unknown"),
            "module": (modules[0] if len(modules) == 1 else
                       "mixed" if modules else "unknown"),
            "file": canonical["file"] if canonical else None,
            "line": canonical["line"] if canonical else None,
            "declared": canonical is not None,
            "declaration_count": len(declaration_list),
            "consumers": len(evidence),
            "consumer_platforms": dict(sorted(platform_counts.items())),
            "consumer_names": [item[0] for item in evidence],
        })
    symbols.sort(key=lambda entry: (-entry["consumers"], entry["symbol"]))

    prototype_record = {
        "path": "examples/prototype_host_app",
        "present": prototype is not None,
        "symbols": [],
    }
    if prototype is not None:
        tokens, _source_count = _consumer_symbol_tokens(prototype, symbol_names)
        prototype_record["symbols"] = sorted(tokens)

    platform_counts = Counter(record["platform"] for record in consumer_records)
    return {
        "format": FORMAT,
        "command": "usage",
        "root": str(cjgui_root),
        "platform": platform,
        "consumer_roots": [
            path.relative_to(cjgui_root).as_posix() if path.is_relative_to(cjgui_root)
            else str(path)
            for path in requested_roots
        ],
        "excluded": {
            "directories": sorted(CONSUMER_IGNORED_DIRECTORIES),
            "files": ["*_test.cj"],
            "examples": ["examples/prototype_host_app"],
        },
        "summary": {
            "consumers": len(consumer_records),
            "by_platform": {name: platform_counts.get(name, 0) for name in PLATFORMS},
            "source_files": sum(record["source_files"] for record in consumer_records),
            "symbols_with_usage": sum(1 for entry in symbols if entry["consumers"]),
            "references": sum(entry["consumers"] for entry in symbols),
        },
        "consumers": sorted(consumer_records, key=lambda entry: entry["name"]),
        "prototype_host": prototype_record,
        "symbols": symbols,
    }


# ---------------------------------------------------------------------------
# propose
# ---------------------------------------------------------------------------

_FILENAME_AREAS = (
    ("host", ("application_host", "macos_application", "windows_workspace_host")),
    ("document", ("ui_document", "text_document", "range_text", "text_selection")),
    ("collection", ("collection", "composition", "composite")),
    ("generated", ("generated",)),
    ("identity", ("identity",)),
    ("commands", ("command_toolbar", "context_command", "window_commands")),
    ("fields", ("field_controls", "common_controls", "editing_form",
                "form_contract", "field_write", "shared_editing_form")),
    ("transfer", ("transfer",)),
    ("diagnostics", ("diagnostic", "observation", "probe", "renderer",
                     "runtime_", "artifact")),
    ("layout", ("composable_ui", "layout", "style", "theme", "geometry",
                "grid", "table", "scroll", "virtual_list", "controls")),
)

_NAME_PREFIX_AREAS = (
    ("host", ("CjguiMacos", "CjguiApplicationHost", "CjguiWindowsApplicationHost",
              "CjguiLinuxApplicationHost", "cjguiCreatePlatformApplicationHost",
              "cjguiRunMacosApplication", "cjguiStopApplicationLoop")),
    ("document", ("CjguiGeneratedUiDocument", "CjguiUiDocument", "CjguiTextDocument",
                  "CJGUI_UI_DOCUMENT_", "CJGUI_TEXT_SESSION")),
    ("collection", ("CjguiComposableUiCollection", "CjguiGeneratedUiCollection",
                    "CjguiComposition", "CJGUI_COMPOSITION_", "CJGUI_COLLECTION_")),
    ("generated", ("CjguiGeneratedUi", "CJGUI_GENERATED_")),
    ("identity", ("CjguiComposableUiIdentity", "CjguiComposableUiNodeReference")),
    ("commands", ("CjguiCommand", "CjguiContextCommand", "CjguiSelect",
                  "CjguiNumericStepper", "CJGUI_COMMAND_", "CJGUI_CONTEXT_COMMAND_",
                  "CJGUI_SELECT_", "CJGUI_NUMERIC_")),
    ("fields", ("CjguiSharedForm", "CjguiSharedEditableForm", "CjguiSharedAvailability",
                "CjguiSharedField", "CJGUI_FORM_", "CJGUI_STATUS_")),
    ("layout", ("CjguiComposableUi", "cjguiComposable", "CJGUI_COMPOSABLE_UI_")),
    ("business", ("CjguiSharedOperation",)),
    ("transfer", ("CJGUI_LOCAL_IMAGE_",)),
)


def area_for_symbol(symbol, file, module):
    filename = Path(file).name.lower()
    for area, markers in _FILENAME_AREAS:
        if any(marker in filename for marker in markers):
            return area
    for area, prefixes in _NAME_PREFIX_AREAS:
        if symbol.startswith(prefixes):
            return area
    if module in ("cjgui_shared_operation_core", "shared_operation_core"):
        return "business"
    return "other"


def _split_owner_member(symbol):
    if "." in symbol:
        owner, member = symbol.rsplit(".", 1)
        if owner and member:
            return owner, member
    return "", ""


def _normalize_visual_entry(item, index):
    if isinstance(item, str):
        owner, member = _split_owner_member(item)
        return {"symbol": item, "owner": owner, "member": member,
                "area": "", "reason": ""}
    if not isinstance(item, dict):
        raise CheckError(f"visual entry {index} must be a string or object")
    symbol = item.get("symbol") or item.get("name")
    owner = str(item.get("owner") or "")
    member = str(item.get("member") or "")
    if not symbol:
        if owner and member:
            symbol = f"{owner}.{member}"
    if not symbol or not isinstance(symbol, str):
        raise CheckError(f"visual entry {index} has no symbol")
    parsed_owner, parsed_member = _split_owner_member(symbol)
    owner = owner or parsed_owner
    member = member or parsed_member
    if owner and member:
        symbol = f"{owner}.{member}"
    return {
        "symbol": symbol,
        "owner": owner,
        "member": member,
        "area": str(item.get("area") or item.get("group") or ""),
        "reason": str(item.get("reason") or ""),
    }


def _flatten_group_entries(mapping):
    flattened = []
    for group, values in sorted(mapping.items()):
        for value in values if isinstance(values, list) else [values]:
            if isinstance(value, str):
                value = {"symbol": value, "area": group}
            elif isinstance(value, dict):
                value = dict(value)
                value.setdefault("area", group)
            flattened.append(value)
    return flattened


def normalize_visual_entries(visual_entries):
    if visual_entries is None:
        return []
    if isinstance(visual_entries, dict):
        selected = None
        for key in ("entries", "symbols", "groups"):
            if key in visual_entries:
                selected = visual_entries[key]
                break
        if selected is None:
            selected = visual_entries
        if isinstance(selected, dict):
            selected = _flatten_group_entries(selected)
        visual_entries = selected
    if not isinstance(visual_entries, (list, tuple)):
        raise CheckError("visual entries must be a list or an object with entries")
    return [_normalize_visual_entry(item, index) for index, item in enumerate(visual_entries)]


def load_visual_entries(path):
    try:
        payload = json.loads(Path(path).read_text())
    except (OSError, json.JSONDecodeError) as error:
        raise CheckError(f"cannot read visual entries: {error}") from error
    return normalize_visual_entries(payload)


def _line_offset(text, line):
    offset = 0
    for _ in range(max(0, line - 1)):
        newline = text.find("\n", offset)
        if newline < 0:
            return len(text)
        offset = newline + 1
    return offset


def _body_open(masked, position):
    parentheses = brackets = 0
    length = len(masked)
    while position < length:
        char = masked[position]
        if char == "(":
            parentheses += 1
        elif char == ")":
            parentheses = max(0, parentheses - 1)
        elif char == "[":
            brackets += 1
        elif char == "]":
            brackets = max(0, brackets - 1)
        elif not parentheses and not brackets:
            if char == "{":
                return position
            if char in ";}":
                return -1
        position += 1
    return -1


def _find_member_declaration(root, owner_entries, member_name):
    """Find every public member record and its owner declaration entry.

    Overloads (notably several ``public init(...)`` constructors) are all
    returned so callers can retain every declaration instead of silently
    keeping only one.
    """
    if root is None or not owner_entries:
        return None
    for owner_entry in sorted(
            owner_entries, key=lambda item: (item["file"], item["line"])):
        path = Path(root) / owner_entry["file"]
        if not path.is_file():
            continue
        text = path.read_text(errors="replace")
        masked = mask_source(text)
        line_offset = _line_offset(text, owner_entry["line"])
        line_end = text.find("\n", line_offset)
        if line_end < 0:
            line_end = len(text)
        position = masked.find("public", line_offset, line_end)
        if position < 0:
            continue
        body_open = _body_open(masked, position)
        if body_open < 0:
            continue
        body_close = _matching_brace_end(masked, body_open)
        records = _declaration_records(
            text, owner_entry["file"], owner_entry["module"],
            start=body_open + 1, limit=body_close - 1, target_depth=0)
        matches = sorted(
            (record for record in records if record["symbol"] == member_name),
            key=lambda item: (item["file"], item["line"], item["kind"],
                              item["fingerprint"]))
        if matches:
            return owner_entry, matches
    return None


def build_proposal(inventory, usage, visual_entries=None, candidate_symbols=None,
                   root=None):
    if root is None:
        inventory_root = inventory.get("root")
        if inventory_root:
            candidate = Path(inventory_root)
            if candidate.is_dir():
                root = candidate
    declarations = {}
    for entry in list(inventory.get("symbols", [])) + list(inventory.get("other_declarations", [])):
        declarations.setdefault(entry["symbol"], []).append(entry)
    usage_by_symbol = {entry["symbol"]: entry for entry in usage.get("symbols", [])}
    prototype_symbols = set(usage.get("prototype_host", {}).get("symbols", []))
    visual = normalize_visual_entries(visual_entries)
    visual_by_symbol = {}
    for entry in visual:
        visual_by_symbol.setdefault(entry["symbol"], []).append(entry)
    candidate_set = set(candidate_symbols) if candidate_symbols is not None else None

    rows = []
    for name in sorted(declarations):
        declaration_list = sorted(
            declarations[name],
            key=lambda entry: (entry["file"], entry["line"], entry["kind"],
                               entry["fingerprint"]),
        )
        canonical = declaration_list[0]
        kinds = sorted({entry["kind"] for entry in declaration_list})
        modules = sorted({entry["module"] for entry in declaration_list})
        declaration_platforms = set()
        for declaration in declaration_list:
            declaration_platforms.update(
                declaration.get("platforms", OS_PLATFORMS))
        macos_available = "macos" in declaration_platforms
        usage_entry = usage_by_symbol.get(name, {})
        consumers = int(usage_entry.get("consumers", 0))
        consumer_names = list(usage_entry.get("consumer_names", []))
        consumer_platforms = dict(usage_entry.get("consumer_platforms", {}))
        internal = "internal" in name.lower()
        area = area_for_symbol(name, canonical["file"], canonical["module"])
        if candidate_set is None:
            candidate_scope = (area in CANDIDATE_AREAS and not internal
                               and macos_available)
        else:
            candidate_scope = (name in candidate_set and not internal
                               and macos_available)
        is_visual = name in visual_by_symbol
        visual_area = next((entry["area"] for entry in visual_by_symbol.get(name, [])
                            if entry["area"]), "")
        if visual_area:
            area = visual_area
        prototype_referenced = name in prototype_symbols

        if internal:
            level = "experimental"
            candidate_status = "internal"
            reason = "name contains Internal; never enters supported"
        elif not macos_available:
            level = "experimental"
            candidate_status = "platform-excluded"
            platforms = ", ".join(sorted(declaration_platforms)) or "none"
            reason = (f"symbol is not available on macOS (declared platforms: "
                      f"{platforms}); macOS first-version support requires "
                      f"macOS availability")
        elif is_visual:
            level = "supported"
            candidate_status = "visual-entry"
            base = "named section 3F visual entry"
            detail = next((entry["reason"] for entry in visual_by_symbol[name]
                           if entry["reason"]), "")
            reason = f"{base}: {detail}" if detail else base
        elif consumers >= 2 and candidate_scope:
            level = "supported"
            candidate_status = "supported-candidate"
            reason = "candidate subset and used by >=2 ordinary consumers"
        elif consumers >= 2:
            level = "experimental"
            candidate_status = "outside-scope-used"
            reason = ("used by >=2 ordinary consumers but outside the eight-row "
                      "candidate scope; F2 must classify")
        elif prototype_referenced and consumers == 0:
            level = "experimental"
            candidate_status = "prototype-only"
            reason = "used only by the prototype host; default experimental"
        else:
            level = "experimental"
            candidate_status = "insufficient-evidence"
            reason = "used by 0 or 1 ordinary consumers; default experimental"

        rows.append({
            "symbol": name,
            "kind": kinds[0] if len(kinds) == 1 else "mixed",
            "module": modules[0] if len(modules) == 1 else "mixed",
            "file": canonical["file"],
            "line": canonical["line"],
            "declaration_count": len(declaration_list),
            "level": level,
            "area": area,
            "candidate_scope": candidate_scope,
            "candidate_status": candidate_status,
            "consumers": consumers,
            "consumer_platforms": dict(sorted(consumer_platforms.items())),
            "consumer_evidence": sorted(consumer_names),
            "visual_entry": is_visual,
            "prototype_host_referenced": prototype_referenced,
            "reason": reason,
        })

    visual_rows = []
    matched_visual = 0
    for entry in sorted(visual, key=lambda item: (item["symbol"], item["area"],
                                                  item["reason"])):
        name = entry["symbol"]
        owner = entry.get("owner", "")
        member = entry.get("member", "")
        internal = "internal" in name.lower()
        member_records = []
        if owner and member:
            resolved = _find_member_declaration(root, declarations.get(owner, []), member)
            if resolved is not None:
                _owner_entry, member_records = resolved
            in_inventory = bool(member_records)
        else:
            in_inventory = name in declarations
        member_record = member_records[0] if member_records else None
        if in_inventory:
            matched_visual += 1

        platforms = set()
        if member_records:
            for owner_entry in declarations.get(owner, []):
                platforms.update(owner_entry.get("platforms", OS_PLATFORMS))
            narrowed = [set(record.get("platforms", OS_PLATFORMS))
                        for record in member_records
                        if record.get("when") is not None]
            if len(narrowed) == len(member_records):
                # Every overload is conditional, so the owner is available
                # wherever at least one of them is.
                platforms &= set().union(*narrowed)
        elif in_inventory:
            for declaration in declarations[name]:
                platforms.update(declaration.get("platforms", OS_PLATFORMS))
        macos_available = "macos" in platforms
        level = ("supported" if in_inventory and not internal and macos_available
                 else "experimental")
        row = {
            "symbol": name,
            "area": entry["area"],
            "reason": entry["reason"],
            "level": level,
            "in_inventory": in_inventory,
            "internal_excluded": internal,
        }
        if member:
            row.update({
                "owner": owner,
                "member": member,
                "owner_in_inventory": bool(declarations.get(owner)),
                "member_in_inventory": member_record is not None,
            })
            if member_records:
                row.update({
                    "kind": member_record["kind"],
                    "file": member_record["file"],
                    "line": member_record["line"],
                    "signature": member_record["fingerprint"],
                    "fingerprint": member_record["fingerprint"],
                    "fingerprint_sha256": member_record["fingerprint_sha256"],
                    # Overloads are retained individually; the first record
                    # above stays the canonical entry for compatibility.
                    "declarations": [
                        {
                            "kind": record["kind"],
                            "file": record["file"],
                            "line": record["line"],
                            "signature": record["fingerprint"],
                            "fingerprint": record["fingerprint"],
                            "fingerprint_sha256": record["fingerprint_sha256"],
                        }
                        for record in member_records
                    ],
                })
        visual_rows.append(row)

    status_counts = Counter(row["candidate_status"] for row in rows)
    unmatched_visual = len(visual) - matched_visual
    return {
        "format": FORMAT,
        "command": "propose",
        "compatibility": "additive_only",
        "abi_promise": "none",
        "levels": dict(LEVELS),
        "inputs": {"inventory": None, "usage": None, "visual_entries": None},
        "summary": {
            "symbols": len(rows),
            "supported": sum(1 for row in rows if row["level"] == "supported"),
            "experimental": sum(1 for row in rows if row["level"] == "experimental"),
            "internal_excluded": sum(1 for row in rows if "internal" in row["symbol"].lower()),
            "candidate_scope_symbols": sum(1 for row in rows if row["candidate_scope"]),
            "visual_entries": len(visual),
            "matched_visual_entries": matched_visual,
            "unmatched_visual_entries": unmatched_visual,
            "by_candidate_status": dict(sorted(status_counts.items())),
        },
        "symbols": rows,
        "visual_entries": visual_rows,
    }


# ---------------------------------------------------------------------------
# Signature compatibility (additive_only)
# ---------------------------------------------------------------------------

VISUAL_GROUPS = ("visual_effects", "visual_animation", "visual_vector")
VALID_LEVELS = ("supported", "experimental", "deprecated")
CONTRACT_LEVELS = ("supported", "deprecated")
SIGNATURE_KINDS = frozenset(("func", "init", "macro"))

# Visual-group status is derived from structured evidence.  A check is only
# complete when its recorded status is exactly ``complete``; anything else
# (including a deferred package example or an external ledger sign-off) keeps
# the group's release gate open.
VISUAL_GATE_CHECK_KINDS = ("automated", "independent", "human", "package", "ledger")
VISUAL_GATE_CHECK_STATUSES = ("complete", "pending", "deferred", "external")
VISUAL_CLASSIFICATION_STATUSES = ("accepted", "pending", "rejected")
VISUAL_GATE_STATUS_TEXT = {
    "pending": "待人工",
    "deferred": "延后",
    "external": "外部/延后",
}
VISUAL_GATE_KIND_TEXT = {
    "automated": "自动",
    "independent": "独立",
    "human": "人工",
    "package": "包内",
    "ledger": "台账",
}


def _split_top_level(text, delimiter=","):
    """Split on ``delimiter`` outside parentheses, brackets, braces and <>."""
    masked = mask_source(text)
    pieces = []
    start = 0
    parentheses = brackets = braces = angles = 0
    index = 0
    while index < len(masked):
        char = masked[index]
        if char == "(":
            parentheses += 1
        elif char == ")":
            parentheses = max(0, parentheses - 1)
        elif char == "[":
            brackets += 1
        elif char == "]":
            brackets = max(0, brackets - 1)
        elif char == "{":
            braces += 1
        elif char == "}":
            braces = max(0, braces - 1)
        elif char == "<":
            if (index + 1 < len(masked)
                    and (masked[index + 1].isalnum() or masked[index + 1] in "_?(")):
                angles += 1
        elif char == ">" and angles:
            if not (index and masked[index - 1] == "-"):
                angles -= 1
        elif (char == delimiter and not parentheses and not brackets
              and not braces and not angles):
            pieces.append(text[start:index])
            start = index + 1
        index += 1
    pieces.append(text[start:])
    return pieces


def split_signature_head(signature):
    """Return ``(prefix, parameters, suffix)`` for a callable signature.

    ``prefix`` includes the opening parenthesis (and therefore the declaring
    keywords and symbol name), ``parameters`` is the text between the matched
    parentheses, and ``suffix`` begins at the closing parenthesis (return type
    and ``where`` clause stay there).
    """
    text = signature.strip()
    masked = mask_source(text)
    open_index = masked.find("(")
    if open_index < 0:
        return None
    depth = 0
    close_index = None
    for index in range(open_index, len(masked)):
        char = masked[index]
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                close_index = index
                break
    if close_index is None:
        return None
    return text[:open_index + 1], text[open_index + 1:close_index], text[close_index:]


def _split_parameter_default(text):
    masked = mask_source(text)
    parentheses = brackets = braces = 0
    for index, char in enumerate(masked):
        if char in "([{":
            if char == "(":
                parentheses += 1
            elif char == "[":
                brackets += 1
            else:
                braces += 1
        elif char in ")]}":
            if char == ")":
                parentheses = max(0, parentheses - 1)
            elif char == "]":
                brackets = max(0, brackets - 1)
            else:
                braces = max(0, braces - 1)
        elif (char == "=" and not parentheses and not brackets and not braces):
            previous = masked[index - 1] if index else ""
            following = masked[index + 1] if index + 1 < len(masked) else ""
            if previous in "=!<>" or following == "=":
                continue
            return text[:index], text[index + 1:]
    return text, None


def parse_signature_parameter(text):
    """Parse one Cangjie parameter into a comparable tuple.

    Named parameters carry ``!`` after the name.  ``raw`` is set when the
    parameter cannot be parsed, which always counts as incompatible.
    """
    stripped = text.strip()
    if not stripped:
        return None
    match = re.match(r"([A-Za-z_]\w*)\s*(!?)\s*:\s*(.*)\Z", stripped, re.S)
    if not match:
        return {"name": None, "named": False, "type": None,
                "default": None, "raw": normalize_head(stripped)}
    name, mark, rest = match.group(1), match.group(2), match.group(3)
    type_text, default = _split_parameter_default(rest)
    return {
        "name": name,
        "named": mark == "!",
        "type": normalize_head(type_text),
        "default": None if default is None else normalize_head(default),
        "raw": None,
    }


def signature_change_kind(kind, old_signature, new_signature):
    """Classify a declaration change as ``exact``, ``additive`` or ``breaking``.

    The only allowed change inside an existing declaration is appending
    optional named parameters.  Renames, removals, reordering, type changes,
    required-ness changes and default-value changes all break consumers.
    """
    old_text = normalize_head(old_signature or "")
    new_text = normalize_head(new_signature or "")
    if old_text == new_text:
        return "exact"
    if kind not in SIGNATURE_KINDS:
        return "breaking"
    old_parts = split_signature_head(old_text)
    new_parts = split_signature_head(new_text)
    if old_parts is None or new_parts is None:
        return "breaking"
    old_prefix, old_parameters, old_suffix = old_parts
    new_prefix, new_parameters, new_suffix = new_parts
    if old_prefix != new_prefix or old_suffix != new_suffix:
        return "breaking"
    old_parsed = [parse_signature_parameter(piece)
                  for piece in _split_top_level(old_parameters)]
    new_parsed = [parse_signature_parameter(piece)
                  for piece in _split_top_level(new_parameters)]
    old_parsed = [item for item in old_parsed if item is not None]
    new_parsed = [item for item in new_parsed if item is not None]
    if len(new_parsed) < len(old_parsed):
        return "breaking"
    for old_parameter, new_parameter in zip(old_parsed, new_parsed):
        if old_parameter["raw"] is not None or new_parameter["raw"] is not None:
            return "breaking"
        if (old_parameter["name"], old_parameter["named"], old_parameter["type"],
                old_parameter["default"]) != (
                new_parameter["name"], new_parameter["named"], new_parameter["type"],
                new_parameter["default"]):
            return "breaking"
    for extra in new_parsed[len(old_parsed):]:
        if extra["raw"] is not None or not extra["named"] or extra["default"] is None:
            return "breaking"
    return "additive"


def _declaration_signature(declaration):
    return (declaration.get("signature") or declaration.get("fingerprint") or "")


def _declaration_hash(declaration):
    digest = declaration.get("fingerprint_sha256")
    if digest:
        return digest
    signature = _declaration_signature(declaration)
    if not signature:
        return ""
    return hashlib.sha256(normalize_head(signature).encode("utf-8")).hexdigest()


def compare_declaration_sets(expected, actual):
    """Match expected declarations against current source records.

    Exact matches are consumed first, then declarations whose only change is
    appended optional named parameters.  Unmatched expected declarations are
    breaking; unmatched actual declarations are additive overloads.
    """
    remaining = list(actual or [])
    matched = []
    unmatched_expected = []
    for declaration in expected or []:
        kind = declaration.get("kind")
        digest = _declaration_hash(declaration)
        signature = normalize_head(_declaration_signature(declaration))
        chosen = None
        for index, record in enumerate(remaining):
            if record.get("kind") != kind:
                continue
            if digest and record.get("fingerprint_sha256") == digest:
                chosen = index
                break
            if not digest and normalize_head(_declaration_signature(record)) == signature:
                chosen = index
                break
        if chosen is None:
            unmatched_expected.append(declaration)
            continue
        matched.append({"expected": declaration, "actual": remaining.pop(chosen),
                        "change": "exact"})
    problems = []
    additive = []
    for declaration in unmatched_expected:
        kind = declaration.get("kind")
        signature = _declaration_signature(declaration)
        chosen = None
        for index, record in enumerate(remaining):
            if record.get("kind") != kind:
                continue
            change = signature_change_kind(
                kind, signature, _declaration_signature(record))
            if change == "exact":
                chosen = (index, record, "exact")
                break
        if chosen is None:
            for index, record in enumerate(remaining):
                if record.get("kind") != kind:
                    continue
                if signature_change_kind(
                        kind, signature, _declaration_signature(record)) == "additive":
                    chosen = (index, record, "additive")
                    break
        if chosen is None:
            problems.append({
                "change": "breaking",
                "detail": "declaration is missing or its signature changed incompatibly",
                "old_signature": signature,
            })
            continue
        index, record, change = chosen
        remaining.pop(index)
        matched.append({"expected": declaration, "actual": record,
                        "change": change})
        if change == "additive":
            additive.append({"old_signature": signature,
                             "new_signature": _declaration_signature(record)})
    added = [_declaration_signature(record) for record in remaining]
    return {
        "matched": matched,
        "problems": problems,
        "additive": additive,
        "added_declarations": added,
    }


def compare_enum_cases(expected, actual):
    """Return breaking enum-case changes.

    Adding a case makes existing exhaustive matches fail, so the additive-only
    contract treats both added and removed cases as incompatible.
    """
    expected_cases = []
    for declaration in expected or []:
        expected_cases.extend(declaration.get("enum_cases") or [])
    actual_cases = []
    for record in actual or []:
        actual_cases.extend(record.get("enum_cases") or [])
    expected_set = set(expected_cases)
    actual_set = set(actual_cases)
    problems = []
    for case in actual_cases:
        if case not in expected_set:
            problems.append({
                "change": "breaking",
                "detail": f"enum case added: {case}",
                "old_signature": ", ".join(expected_cases),
                "new_signature": ", ".join(actual_cases),
            })
    for case in expected_cases:
        if case not in actual_set:
            problems.append({
                "change": "breaking",
                "detail": f"enum case removed: {case}",
                "old_signature": ", ".join(expected_cases),
                "new_signature": ", ".join(actual_cases),
            })
    return problems


# ---------------------------------------------------------------------------
# check
# ---------------------------------------------------------------------------

def _expected_declarations(row):
    declarations = row.get("declarations")
    if isinstance(declarations, list) and declarations:
        return declarations
    signature = row.get("signature") or row.get("fingerprint")
    if not signature:
        return []
    return [{
        "kind": row.get("kind"),
        "file": row.get("file"),
        "line": row.get("line"),
        "signature": signature,
        "fingerprint_sha256": row.get("fingerprint_sha256"),
        "platforms": row.get("platforms"),
        "enum_cases": row.get("enum_cases"),
    }]


def _declaration_platforms(declarations):
    platforms = set()
    for declaration in declarations or []:
        platforms.update(declaration.get("platforms") or [])
    return platforms


def _record_platforms(records):
    platforms = set()
    for record in records or []:
        platforms.update(record.get("platforms") or [])
    return platforms


def _check_error(kind, symbol, message):
    return {"kind": kind, "symbol": symbol, "message": message}


def _visual_check_label(check):
    label = check.get("label")
    if isinstance(label, str) and label.strip():
        return label.strip()
    return check.get("id", "unknown")


def derive_visual_gate(spec):
    """Derive one visual group's status from its structured evidence fields.

    The gate is ``complete`` only when every required check records
    ``status: complete``.  A pending human check, a deferred package example
    or an external ledger sign-off all keep the gate ``open``; the reason stays
    explicit in ``blocked`` so the rendered documentation cannot turn an
    unfinished check into a release claim.
    """
    spec = spec if isinstance(spec, dict) else {}
    gate = spec.get("release_gate")
    classification = spec.get("classification")
    derived = {
        "classification": None,
        "checks": [],
        "completed": [],
        "blocked": [],
        "status": "unrecorded",
    }
    if isinstance(classification, dict):
        derived["classification"] = {
            "status": classification.get("status"),
            "review": classification.get("review"),
            "evidence": classification.get("evidence"),
        }
    if not isinstance(gate, dict):
        return derived
    requires = gate.get("requires")
    checks = gate.get("checks")
    if not isinstance(requires, list) or not isinstance(checks, list):
        return derived
    by_id = {}
    for check in checks:
        if isinstance(check, dict) and isinstance(check.get("id"), str):
            by_id.setdefault(check["id"], check)
    ordered = []
    for check_id in requires:
        check = by_id.get(check_id)
        if check is None:
            continue
        ordered.append({
            "id": check_id,
            "kind": check.get("kind"),
            "label": _visual_check_label(check),
            "status": check.get("status"),
            "evidence": check.get("evidence"),
        })
    derived["checks"] = ordered
    derived["completed"] = [check["id"] for check in ordered
                            if check["status"] == "complete"]
    derived["blocked"] = [check["id"] for check in ordered
                          if check["status"] != "complete"]
    if ordered:
        derived["status"] = "complete" if not derived["blocked"] else "open"
    return derived


def _visual_evidence_summary(groups):
    """Count named visual entries whose check categories are not complete."""
    result = {
        "named_visual_entries_total": 0,
        "named_visual_entries_human_pending": 0,
        "named_visual_entries_package_example_pending": 0,
        "named_visual_entries_formal_signoff_external": 0,
    }
    for group in VISUAL_GROUPS:
        spec = groups.get(group)
        if not isinstance(spec, dict):
            continue
        entries = spec.get("entries")
        count = len(entries) if isinstance(entries, list) else 0
        result["named_visual_entries_total"] += count
        derived = derive_visual_gate(spec)
        by_kind = {}
        for check in derived["checks"]:
            by_kind.setdefault(check.get("kind"), check.get("status"))
        if by_kind.get("human") != "complete":
            result["named_visual_entries_human_pending"] += count
        if by_kind.get("package") != "complete":
            result["named_visual_entries_package_example_pending"] += count
        if by_kind.get("ledger") != "complete":
            result["named_visual_entries_formal_signoff_external"] += count
    return result


def visual_group_status_text(derived):
    """Render one derived visual-group status as a deterministic sentence."""
    pieces = []
    classification = derived.get("classification") or {}
    classification_status = classification.get("status")
    if classification_status == "accepted":
        review = classification.get("review")
        pieces.append("F2 分类已接受" + (f"（{review}）" if review else ""))
    elif classification_status:
        pieces.append(f"F2 分类状态为 `{classification_status}`")
    completed = []
    blocked = []
    for check in derived.get("checks", []):
        text = f"{check['label']}（`{check['id']}`）"
        if check.get("status") == "complete":
            completed.append(text)
            continue
        state = VISUAL_GATE_STATUS_TEXT.get(
            check.get("status"), check.get("status") or "未记录")
        blocked.append(f"{text}：{state}")
    if completed:
        pieces.append("已完成：" + "、".join(completed))
    if blocked:
        pieces.append("待办：" + "、".join(blocked))
    return "；".join(pieces) + "。" if pieces else "未记录。"


def _validate_visual_gate(group, spec, errors):
    if "status" in spec:
        errors.append(_check_error(
            "visual-group-status-hardcoded", group,
            f"visual group {group} stores a literal status; derive it from "
            f"classification and release_gate evidence instead"))
    classification = spec.get("classification")
    gate = spec.get("release_gate")
    if classification is None and gate is None:
        return
    if not isinstance(classification, dict):
        errors.append(_check_error(
            "visual-classification-missing", group,
            f"visual group {group} has a release gate but no structured "
            f"classification evidence"))
    else:
        status = classification.get("status")
        if status not in VISUAL_CLASSIFICATION_STATUSES:
            errors.append(_check_error(
                "visual-classification-invalid", group,
                f"visual group {group} has unknown classification status "
                f"{status!r}"))
        for key in ("review", "evidence"):
            value = classification.get(key)
            if not isinstance(value, str) or not value.strip():
                errors.append(_check_error(
                    "visual-classification-invalid", group,
                    f"visual group {group} classification has no {key}"))
    if gate is None:
        return
    if not isinstance(gate, dict):
        errors.append(_check_error(
            "visual-gate-invalid", group,
            f"visual group {group} release_gate must be an object"))
        return
    if "status" in gate:
        errors.append(_check_error(
            "visual-gate-status-hardcoded", group,
            f"visual group {group} stores a literal release_gate.status; "
            f"derive it from the required checks instead"))
    requires = gate.get("requires")
    if not isinstance(requires, list) or not requires:
        errors.append(_check_error(
            "visual-gate-requires-invalid", group,
            f"visual group {group} release_gate.requires must be a non-empty list"))
        required_ids = []
    else:
        required_ids = []
        for check_id in requires:
            if not isinstance(check_id, str) or not check_id:
                errors.append(_check_error(
                    "visual-gate-requires-invalid", group,
                    f"visual group {group} has an invalid required check id: "
                    f"{check_id!r}"))
            elif check_id in required_ids:
                errors.append(_check_error(
                    "visual-gate-requires-duplicate", group,
                    f"visual group {group} requires {check_id} more than once"))
            else:
                required_ids.append(check_id)
    checks = gate.get("checks")
    if not isinstance(checks, list) or not checks:
        errors.append(_check_error(
            "visual-gate-checks-invalid", group,
            f"visual group {group} release_gate.checks must be a non-empty list"))
        checks = []
    seen = set()
    for check in checks:
        if not isinstance(check, dict):
            errors.append(_check_error(
                "visual-gate-check-invalid", group,
                f"visual group {group} contains a non-object check"))
            continue
        check_id = check.get("id")
        if not isinstance(check_id, str) or not check_id:
            errors.append(_check_error(
                "visual-gate-check-invalid", group,
                f"visual group {group} contains a check without an id"))
            continue
        if check_id in seen:
            errors.append(_check_error(
                "visual-gate-check-duplicate", group,
                f"visual group {group} records check {check_id} more than once"))
            continue
        seen.add(check_id)
        label = check.get("label")
        if not isinstance(label, str) or not label.strip():
            errors.append(_check_error(
                "visual-gate-check-invalid", group,
                f"visual group {group} check {check_id} has no label"))
        if check.get("kind") not in VISUAL_GATE_CHECK_KINDS:
            errors.append(_check_error(
                "visual-gate-check-kind-invalid", group,
                f"visual group {group} check {check_id} has unknown kind "
                f"{check.get('kind')!r}"))
        if check.get("status") not in VISUAL_GATE_CHECK_STATUSES:
            errors.append(_check_error(
                "visual-gate-check-status-invalid", group,
                f"visual group {group} check {check_id} has unknown status "
                f"{check.get('status')!r}"))
        evidence = check.get("evidence")
        if not isinstance(evidence, str) or not evidence.strip():
            errors.append(_check_error(
                "visual-gate-check-invalid", group,
                f"visual group {group} check {check_id} has no evidence"))
    for check_id in required_ids:
        if check_id not in seen:
            errors.append(_check_error(
                "visual-gate-check-missing", group,
                f"visual group {group} requires check {check_id}, which has no "
                f"evidence record"))
    for check_id in sorted(seen - set(required_ids)):
        errors.append(_check_error(
            "visual-gate-check-unrequired", group,
            f"visual group {group} records check {check_id}, which is not in "
            f"release_gate.requires"))


def check_contract(root, stability, inventory=None, usage=None):
    """Check a stability list against the current source checkout.

    Returns a report dictionary; contract violations are collected rather than
    raised so the caller can print every missing item in one run.
    """
    if not isinstance(stability, dict):
        raise CheckError("stability list must be a JSON object")
    if stability.get("format") != FORMAT:
        raise CheckError(
            f"unsupported stability format: {stability.get('format')!r}")
    if stability.get("compatibility") != "additive_only":
        raise CheckError(
            f"unsupported compatibility rule: {stability.get('compatibility')!r}")
    rows = stability.get("symbols")
    if not isinstance(rows, list):
        raise CheckError("stability list must contain a symbols list")
    groups = stability.get("visual_groups")
    if not isinstance(groups, dict):
        raise CheckError("stability list must contain visual_groups")

    cjgui_root = resolve_cjgui_root(root)
    if inventory is None:
        inventory = scan_inventory(cjgui_root)

    declared = {}
    for entry in (list(inventory.get("symbols", []))
                  + list(inventory.get("other_declarations", []))):
        declared.setdefault(entry["symbol"], []).append(entry)

    errors = []
    warnings = []
    symbols_by_name = {}
    duplicate_symbols = set()
    for row in rows:
        name = row.get("symbol") if isinstance(row, dict) else None
        if not isinstance(name, str) or not name:
            errors.append(_check_error(
                "invalid-row", "<unnamed>", "stability row has no symbol name"))
            continue
        if row.get("level") not in VALID_LEVELS:
            errors.append(_check_error(
                "invalid-level", name,
                f"symbol {name} has unknown level {row.get('level')!r}"))
            continue
        if name in symbols_by_name:
            duplicate_symbols.add(name)
        symbols_by_name[name] = row

    for name in sorted(duplicate_symbols):
        errors.append(_check_error(
            "duplicate-symbol", name,
            f"symbol {name} appears more than once in public_api_stability.json"))

    if usage is None:
        # The stability list is the expected symbol universe.  Passing it to
        # the usage scan keeps references to symbols whose source declaration
        # was deleted, so the missing declaration is reported instead of the
        # reference being dropped with the declaration.
        usage = scan_usage(cjgui_root, inventory,
                           expected_symbols=symbols_by_name.keys())

    supported_symbols = 0
    supported_declarations = 0
    supported_members = 0
    contract_checked = 0

    for name in sorted(symbols_by_name):
        row = symbols_by_name[name]
        level = row.get("level")
        if level not in CONTRACT_LEVELS:
            continue
        contract_checked += 1
        expected = _expected_declarations(row)
        if not expected:
            errors.append(_check_error(
                "missing-declaration-baseline", name,
                f"contract symbol {name} has no declaration baseline"))
            continue
        for declaration in expected:
            signature = _declaration_signature(declaration)
            digest = declaration.get("fingerprint_sha256")
            if not signature or not digest:
                continue
            computed = hashlib.sha256(
                normalize_head(signature).encode("utf-8")).hexdigest()
            if computed != digest:
                errors.append(_check_error(
                    "baseline-fingerprint-mismatch", name,
                    f"contract symbol {name} stores fingerprint {digest} but its "
                    f"signature hashes to {computed}"))
        if "internal" in name.lower():
            errors.append(_check_error(
                "internal-symbol", name,
                f"Internal symbol {name} must not be {level}"))
        if level == "supported":
            platforms = _declaration_platforms(expected)
            if "macos" not in platforms:
                errors.append(_check_error(
                    "platform-excluded-symbol", name,
                    f"supported symbol {name} is not available on macOS "
                    f"(declared platforms: {', '.join(sorted(platforms)) or 'none'})"))
        is_member = bool(row.get("owner") and row.get("member"))
        if not is_member and "." in name:
            owner_name, member_name = _split_owner_member(name)
            is_member = bool(owner_name and member_name)
        else:
            owner_name, member_name = row.get("owner", ""), row.get("member", "")

        if is_member:
            owner_entries = declared.get(owner_name, [])
            if not owner_entries:
                errors.append(_check_error(
                    "owner-missing", name,
                    f"member {name} has no owner declaration {owner_name} in source"))
                continue
            resolved = _find_member_declaration(cjgui_root, owner_entries, member_name)
            if resolved is None:
                errors.append(_check_error(
                    "member-missing", name,
                    f"member {name} is missing from the source declaration of "
                    f"{owner_name}"))
                continue
            _owner_entry, actual_records = resolved
            actual_union = _record_platforms(actual_records)
        else:
            actual_records = declared.get(name)
            if not actual_records:
                errors.append(_check_error(
                    "symbol-missing", name,
                    f"contract symbol {name} is missing from the source"))
                continue
            actual_union = _record_platforms(actual_records)

        comparison = compare_declaration_sets(expected, actual_records)
        supported_declarations += len(comparison["matched"])
        if is_member and level == "supported":
            supported_members += 1
        for problem in comparison["problems"]:
            errors.append(_check_error(
                "signature-breaking", name,
                f"contract symbol {name}: {problem['detail']} "
                f"(baseline: {problem['old_signature']})"))
        if level == "supported":
            # The union of all overload platforms can still contain macOS while
            # an individual macOS-available overload was narrowed to Windows.
            # Check every matched baseline overload on its own.
            for match in comparison["matched"]:
                baseline = match["expected"]
                baseline_platforms = set(baseline.get("platforms") or ())
                if "macos" not in baseline_platforms:
                    continue
                current_platforms = set(match["actual"].get("platforms") or ())
                if "macos" in current_platforms:
                    continue
                errors.append(_check_error(
                    "platform-excluded-symbol", name,
                    f"supported symbol {name}: overload "
                    f"`{_declaration_signature(baseline)}` was available on macOS "
                    f"but is now limited to "
                    f"{', '.join(sorted(current_platforms)) or 'no platform'}"))
        if level == "supported" and expected and expected[0].get("kind") == "enum":
            baseline_cases = any(
                declaration.get("enum_cases") is not None
                for declaration in expected)
            if not baseline_cases:
                errors.append(_check_error(
                    "enum-baseline-missing", name,
                    f"supported enum {name} has no enum_cases baseline; "
                    f"added values cannot be checked"))
            for problem in compare_enum_cases(expected, actual_records):
                errors.append(_check_error(
                    "enum-incompatible", name,
                    f"contract symbol {name}: {problem['detail']}"))
        if level == "supported" and "macos" not in actual_union:
            errors.append(_check_error(
                "platform-excluded-symbol", name,
                f"supported symbol {name} is no longer available on macOS "
                f"(source platforms: {', '.join(sorted(actual_union)) or 'none'})"))
        if level == "supported":
            supported_symbols += 1

    # Every symbol used by at least two ordinary consumers, and available on
    # macOS, must have an attribution row in the stability list.
    attributed_usage = 0
    for usage_row in sorted(usage.get("symbols", []),
                            key=lambda entry: entry["symbol"]):
        name = usage_row["symbol"]
        consumers = int(usage_row.get("consumers", 0))
        if consumers < 2:
            continue
        if name not in declared:
            # Consumers still reference the symbol, but its source declaration
            # is gone.  That is a breaking deletion even when the stability row
            # is experimental, so do not let the usage scan's old name filter
            # hide it.
            errors.append(_check_error(
                "usage-declaration-missing", name,
                f"symbol {name} is referenced by {consumers} ordinary consumers "
                f"but has no source declaration"))
            continue
        platforms = _record_platforms(declared.get(name, []))
        if "macos" not in platforms:
            continue
        if name not in symbols_by_name:
            errors.append(_check_error(
                "usage-unattributed", name,
                f"symbol {name} is used by {consumers} ordinary consumers but "
                f"is absent from public_api_stability.json"))
        else:
            attributed_usage += 1

    # The three section 3F visual groups must all exist and every required
    # entry must remain supported.  Supported symbols whose area names a group
    # are required entries even if someone deletes the entry from the list.
    visual_counts = {}
    visual_gates = {}
    for group in VISUAL_GROUPS:
        spec = groups.get(group)
        if not isinstance(spec, dict):
            errors.append(_check_error(
                "visual-group-missing", group,
                f"visual group {group} is missing from public_api_stability.json"))
            visual_counts[group] = 0
            visual_gates[group] = "unrecorded"
            continue
        _validate_visual_gate(group, spec, errors)
        visual_gates[group] = derive_visual_gate(spec)["status"]
        entries = spec.get("entries")
        if not isinstance(entries, list) or not entries:
            errors.append(_check_error(
                "visual-group-empty", group,
                f"visual group {group} has no required entries"))
            entries = []
        visual_counts[group] = len(entries)
        seen = set()
        for entry in entries:
            if not isinstance(entry, str) or not entry:
                errors.append(_check_error(
                    "visual-entry-invalid", group,
                    f"visual group {group} contains an invalid entry: {entry!r}"))
                continue
            if entry in seen:
                errors.append(_check_error(
                    "visual-entry-duplicate", entry,
                    f"visual group {group} lists {entry} more than once"))
                continue
            seen.add(entry)
            row = symbols_by_name.get(entry)
            if row is None:
                errors.append(_check_error(
                    "visual-entry-missing", entry,
                    f"visual group {group} requires {entry}, which is missing "
                    f"from public_api_stability.json"))
            elif row.get("level") != "supported":
                errors.append(_check_error(
                    "visual-entry-downgraded", entry,
                    f"visual group {group} requires {entry} to be supported, "
                    f"but it is {row.get('level')!r}"))
        for name in sorted(symbols_by_name):
            row = symbols_by_name[name]
            if row.get("level") == "supported" and row.get("area") == group:
                if name not in seen:
                    errors.append(_check_error(
                        "visual-entry-missing", name,
                        f"visual group {group} is missing required supported "
                        f"entry {name}"))

    summary_visual = stability.get("summary", {}).get("visual_groups", {})
    if isinstance(summary_visual, dict):
        for group in VISUAL_GROUPS:
            declared_count = summary_visual.get(group)
            if isinstance(declared_count, int) and declared_count != visual_counts.get(group):
                errors.append(_check_error(
                    "visual-count-mismatch", group,
                    f"visual group {group} declares {declared_count} entries in "
                    f"summary but lists {visual_counts.get(group, 0)}"))

    summary_payload = stability.get("summary", {})
    if isinstance(summary_payload, dict):
        derived_summary = _visual_evidence_summary(groups)
        for key, derived_count in derived_summary.items():
            declared_count = summary_payload.get(key)
            if isinstance(declared_count, int) and declared_count != derived_count:
                errors.append(_check_error(
                    "visual-count-mismatch", key,
                    f"summary {key} declares {declared_count} but structured "
                    f"visual evidence derives {derived_count}"))

    errors.sort(key=lambda item: (item["kind"], item["symbol"], item["message"]))
    return {
        "ok": not errors,
        "root": str(cjgui_root),
        "summary": {
            "symbols": len(symbols_by_name),
            "supported_symbols": supported_symbols,
            "supported_declarations": supported_declarations,
            "supported_members": supported_members,
            "contract_checked_levels": list(CONTRACT_LEVELS),
            "attributed_usage_symbols": attributed_usage,
            "visual_groups": visual_counts,
            "visual_gate_status": visual_gates,
        },
        "errors": errors,
        "warnings": warnings,
    }


def format_check_report(report):
    lines = []
    summary = report["summary"]
    if report["ok"]:
        lines.append(
            f"check_public_api: OK root={report['root']} "
            f"supported={summary['supported_symbols']} "
            f"declarations={summary['supported_declarations']} "
            f"members={summary['supported_members']} "
            f"visual_effects={summary['visual_groups'].get('visual_effects', 0)} "
            f"visual_animation={summary['visual_groups'].get('visual_animation', 0)} "
            f"visual_vector={summary['visual_groups'].get('visual_vector', 0)} "
            f"visual_gates="
            + "/".join(summary.get("visual_gate_status", {}).get(group, "unrecorded")
                       for group in VISUAL_GROUPS)
            + f" usage_attributed={summary['attributed_usage_symbols']}")
    else:
        lines.append(
            f"check_public_api: FAILED ({len(report['errors'])} error(s)) "
            f"root={report['root']}")
        for error in report["errors"]:
            lines.append(f"- {error['message']}")
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# write-doc
# ---------------------------------------------------------------------------

DOC_GROUP_TITLES = {
    "visual_effects": "特效组",
    "visual_animation": "动画组",
    "visual_vector": "矢量图形组",
}


def _doc_signature_lines(declarations, indent="  "):
    lines = []
    ordered = sorted(
        declarations or [],
        key=lambda entry: (entry.get("file") or "", entry.get("line") or 0,
                           entry.get("kind") or "", entry.get("signature") or ""))
    for declaration in ordered:
        signature = _declaration_signature(declaration).strip()
        if signature:
            lines.append(f"{indent}- `{signature}`")
    return lines


def build_public_api_doc(stability):
    """Render ``PUBLIC_API.md`` deterministically from a stability list."""
    rows = stability.get("symbols", [])
    groups = stability.get("visual_groups", {})
    summary = stability.get("summary", {})
    provenance = stability.get("provenance", {})
    supported = [row for row in rows if row.get("level") == "supported"]
    top_level = [row for row in supported
                 if not (row.get("owner") and row.get("member"))
                 and "." not in row.get("symbol", "")]
    members = [row for row in supported
               if (row.get("owner") and row.get("member"))
               or "." in row.get("symbol", "")]
    experiments = [row for row in rows if row.get("level") == "experimental"]
    deprecated = [row for row in rows if row.get("level") == "deprecated"]

    lines = [
        "# CJGUI 公共 API（macOS 首版候选）",
        "",
        "> 本文件由 `runtime/cjgui/scripts/check_public_api.py write-doc` 从",
        "> `runtime/cjgui/public_api_stability.json` 确定性生成，请勿手改。",
        "> 包版本仍为 `0.0.0`；这是首版候选清单，不是正式版本号、stable 承诺或",
        "> 二进制 ABI 承诺。",
        "",
        "## 稳定性等级与兼容规则",
        "",
        f"- `supported`：{stability.get('levels', {}).get('supported', LEVELS['supported'])}",
        f"- `experimental`：{stability.get('levels', {}).get('experimental', LEVELS['experimental'])}",
        f"- 兼容规则：`{stability.get('compatibility')}`；"
        f"ABI 承诺（`abi_promise`）：`{stability.get('abi_promise')}`。",
        "- 同一首版候选线内，`supported` 入口不改名、不删除，不改既有参数的顺序、",
        "  类型、是否必填和默认值语义；允许新增符号、新增重载和新增可选命名参数。",
        "- 枚举新增或删除取值都会破坏使用方的穷举匹配，按不兼容变更处理。",
        "- 需要移除或破坏性变更时，先在清单把入口标为 `deprecated` 并写入",
        "  `preview/RELEASE-NOTES.md`，至少保留一个候选周期。",
        "- 清单未列出的公共符号一律按 `experimental`；`Internal` 符号和 macOS",
        "  不可用的平台专用符号不进入 `supported`。",
        "- SDK 仍按源码交付，native 归档是私有构建产物，不承诺二进制 ABI。",
        "",
        "## 清单来源与覆盖范围",
        "",
        f"- 清单格式：`{stability.get('format')}`",
        f"- 冻结源码：`{provenance.get('frozen_head', '未记录')}`",
        f"- 清单行：{len(rows)}；`supported` {len(supported)}"
        f"（顶层 {len(top_level)}、成员 {len(members)}）；"
        f"`experimental` {len(experiments)}"
        + (f"；`deprecated` {len(deprecated)}" if deprecated else "") + "。",
        "- 覆盖范围：下方逐项列出 `supported` 的顶层声明和成员声明；成员按",
        "  `owner.member` / `owner.init` 登记，`init` 保留全部公开重载。",
        "- 未列出的公共符号不在本候选的源码兼容承诺内。",
        "",
        "## supported 顶层声明",
        "",
    ]

    by_area = {}
    for row in top_level:
        by_area.setdefault(row.get("area") or "other", []).append(row)
    for area in sorted(by_area):
        area_rows = sorted(by_area[area], key=lambda row: row["symbol"])
        lines.append(f"### {area}（{len(area_rows)}）")
        lines.append("")
        for row in area_rows:
            declarations = _expected_declarations(row)
            lines.append(
                f"- `{row['symbol']}`（{row.get('kind', 'unknown')}；"
                f"普通消费者 {row.get('consumers', 0)}）")
            lines.extend(_doc_signature_lines(declarations))
        lines.append("")

    lines.extend([
        "## supported 成员声明",
        "",
    ])
    if not members:
        lines.append("- 无。")
        lines.append("")
    else:
        for row in sorted(members, key=lambda item: item["symbol"]):
            declarations = _expected_declarations(row)
            lines.append(
                f"- `{row['symbol']}`（{row.get('kind', 'unknown')}；"
                f"owner `{row.get('owner', '')}`）")
            lines.extend(_doc_signature_lines(declarations))
        lines.append("")

    derived_groups = {group: derive_visual_gate(groups.get(group) or {})
                      for group in VISUAL_GROUPS}
    gate_summary = "、".join(
        f"`{group}` `{derived_groups[group]['status']}`"
        for group in VISUAL_GROUPS)
    lines.extend([
        "## 三组视觉入口（§3F）",
        "",
        "三组入口均已列入 `supported` 供签名检查。下列状态由清单的",
        "`visual_groups.*.classification` 与 `release_gate.checks` 证据字段派生：",
        "只有全部必需检查为 `complete` 时才记为 `complete`；人工、包内示例或",
        "正式签核仍待办时保持 `open`，不因登记 `supported` 而写成已发布或已签核。",
        "",
        f"- 发布门汇总：{gate_summary}。",
        "",
    ])
    for group in VISUAL_GROUPS:
        spec = groups.get(group) or {}
        derived = derived_groups[group]
        entries = spec.get("entries") or []
        lines.append(
            f"### {DOC_GROUP_TITLES[group]}（`{group}`，{len(entries)} 个入口）")
        lines.append("")
        lines.append(f"- 状态：{visual_group_status_text(derived)}")
        classification = derived.get("classification") or {}
        if classification.get("evidence"):
            lines.append(f"- 分类证据：{classification['evidence']}")
        checks = derived["checks"]
        if checks:
            lines.append(
                f"- 发布门：`{derived['status']}`"
                f"（已完成 {len(derived['completed'])}/{len(checks)} 项）")
            lines.append("- 检查项：")
            for check in checks:
                kind = VISUAL_GATE_KIND_TEXT.get(
                    check.get("kind"), check.get("kind") or "未记录")
                status = check.get("status") or "未记录"
                evidence = check.get("evidence") or "未记录"
                lines.append(
                    f"  - `{check['id']}`（{kind}；{check['label']}）："
                    f"`{status}`。{evidence}")
        else:
            lines.append("- 发布门：`unrecorded`（未记录结构化检查证据）")
        shared = spec.get("shared_entries") or []
        if shared:
            lines.append("- 共享入口：" + "、".join(f"`{item}`" for item in shared))
        lines.append("- 必需入口：")
        for entry in entries:
            row = next((item for item in rows if item.get("symbol") == entry), None)
            signatures = (_doc_signature_lines(_expected_declarations(row))
                          if row else [])
            if signatures:
                lines.append(f"  - `{entry}`")
                lines.extend(signatures)
            else:
                lines.append(f"  - `{entry}`（清单缺失签名）")
        limits = spec.get("limits") or []
        if limits:
            lines.append("- 限制：")
            for index, limit in enumerate(limits, 1):
                lines.append(f"  {index}. {limit}")
        lines.append("")

    lines.extend([
        "## 清单外的公共符号",
        "",
        f"清单之外的公共符号默认 `experimental`（{len(experiments)} 个已登记），"
        "没有源码兼容承诺。",
        "`supported` 的范围是 macOS 首版候选；其他平台不因本清单自动获得同版支持。",
        "",
    ])
    return "\n".join(lines).rstrip() + "\n"


def write_doc(stability, output):
    text = build_public_api_doc(stability)
    if output in (None, "", "-"):
        sys.stdout.write(text)
        return
    path = Path(output)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.encode("utf-8"))


# ---------------------------------------------------------------------------
# compare
# ---------------------------------------------------------------------------

def _normalize_inventory_for_compare(payload):
    if isinstance(payload, list):
        rows = payload
    elif isinstance(payload, dict):
        rows = list(payload.get("symbols") or [])
        rows.extend(payload.get("other_declarations") or [])
    else:
        raise CheckError("inventory must be a JSON object or list")
    normalized = {}
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get("symbol"), str):
            raise CheckError("inventory row has no symbol name")
        name = row["symbol"]
        declarations = row.get("declarations")
        if not isinstance(declarations, list) or not declarations:
            signature = row.get("signature") or row.get("fingerprint")
            if not signature:
                continue
            declarations = [{
                "kind": row.get("kind"),
                "file": row.get("file"),
                "line": row.get("line"),
                "signature": signature,
                "fingerprint_sha256": row.get("fingerprint_sha256"),
                "enum_cases": row.get("enum_cases"),
            }]
        existing = normalized.get(name)
        if existing is None:
            normalized[name] = {
                "symbol": name,
                "kind": row.get("kind"),
                "file": row.get("file"),
                "line": row.get("line"),
                "level": row.get("level"),
                "declarations": list(declarations),
            }
            continue
        # An inventory emits one row per declaration, so same-name overloads
        # arrive as separate rows.  Merge every declaration; keying by symbol
        # alone would let the last row overwrite (and hide) the earlier ones.
        existing["declarations"].extend(declarations)
        for key in ("kind", "file", "line", "level"):
            if existing.get(key) is None and row.get(key) is not None:
                existing[key] = row.get(key)
    return normalized


def compare_inventories(old_payload, new_payload):
    """Compare two inventory-shaped payloads under additive_only rules."""
    old = _normalize_inventory_for_compare(old_payload)
    new = _normalize_inventory_for_compare(new_payload)

    removed = []
    added = []
    changes = []
    breaking_count = 0
    additive_count = 0
    for name in sorted(set(old) - set(new)):
        removed.append({
            "symbol": name,
            "kind": old[name].get("kind"),
            "file": old[name].get("file"),
            "line": old[name].get("line"),
        })
        breaking_count += 1
    for name in sorted(set(new) - set(old)):
        added.append({
            "symbol": name,
            "kind": new[name].get("kind"),
            "file": new[name].get("file"),
            "line": new[name].get("line"),
        })
        additive_count += 1

    for name in sorted(set(old) & set(new)):
        old_declarations = old[name]["declarations"]
        new_declarations = new[name]["declarations"]
        comparison = compare_declaration_sets(old_declarations, new_declarations)
        problems = list(comparison["problems"])
        if old[name].get("kind") == "enum" or new[name].get("kind") == "enum":
            problems.extend(compare_enum_cases(old_declarations, new_declarations))
        added_declarations = comparison["added_declarations"]
        if not problems and not comparison["additive"] and not added_declarations:
            continue
        symbol_changes = []
        for problem in problems:
            symbol_changes.append({
                "classification": "breaking",
                "detail": problem["detail"],
                "old_signature": problem.get("old_signature"),
                "new_signature": problem.get("new_signature"),
            })
        for item in comparison["additive"]:
            symbol_changes.append({
                "classification": "additive",
                "detail": "optional named parameter(s) added",
                "old_signature": item["old_signature"],
                "new_signature": item["new_signature"],
            })
        for signature in added_declarations:
            symbol_changes.append({
                "classification": "additive",
                "detail": "declaration added",
                "old_signature": None,
                "new_signature": signature,
            })
        has_breaking = any(item["classification"] == "breaking"
                           for item in symbol_changes)
        if has_breaking:
            breaking_count += 1
        else:
            additive_count += 1
        changes.append({
            "symbol": name,
            "kind": new[name].get("kind") or old[name].get("kind"),
            "classification": "breaking" if has_breaking else "additive",
            "declarations": symbol_changes,
        })

    return {
        "format": FORMAT,
        "command": "compare",
        "compatibility": "additive_only",
        "summary": {
            "old_symbols": len(old),
            "new_symbols": len(new),
            "removed": len(removed),
            "added": len(added),
            "changed": len(changes),
            "breaking": breaking_count,
            "additive": additive_count,
        },
        "removed": removed,
        "added": added,
        "changes": changes,
    }


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def _load_json(path):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, json.JSONDecodeError) as error:
        raise CheckError(f"cannot read {path}: {error}") from error


def _load_candidate_symbols(path):
    if path is None:
        return None
    payload = _load_json(path)
    entries = payload.get("symbols", payload) if isinstance(payload, dict) else payload
    names = []
    for entry in entries:
        if isinstance(entry, str):
            names.append(entry)
        elif isinstance(entry, dict) and entry.get("symbol"):
            names.append(entry["symbol"])
        else:
            raise CheckError("candidate symbols must be names or objects with symbol")
    return sorted(set(names))


def write_json(payload, output):
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    if output in (None, "", "-"):
        sys.stdout.write(text)
        return
    path = Path(output)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def _parser():
    parser = argparse.ArgumentParser(
        prog="check_public_api.py",
        description="CJGUI public API inventory, usage and stability draft.")
    subparsers = parser.add_subparsers(dest="command", required=True)

    inventory = subparsers.add_parser("inventory", help="list top-level public declarations")
    inventory.add_argument("--root", default=".", help="repository or runtime/cjgui root")
    inventory.add_argument("--output", help="JSON output path (default: stdout)")

    usage = subparsers.add_parser("usage", help="count ordinary consumer references")
    usage.add_argument("--root", default=".", help="repository or runtime/cjgui root")
    usage.add_argument("--inventory", help="inventory JSON (default: scan)")
    usage.add_argument("--consumer", action="append", dest="consumers",
                       help="consumer directory or parent to scan (repeatable)")
    usage.add_argument("--platform", default="all",
                       choices=("all",) + PLATFORMS,
                       help="filter consumers by recorded platform")
    usage.add_argument("--output", help="JSON output path (default: stdout)")

    propose = subparsers.add_parser("propose", help="draft stability levels")
    propose.add_argument("--root", default=".", help="repository or runtime/cjgui root")
    propose.add_argument("--inventory", help="inventory JSON (default: scan)")
    propose.add_argument("--usage", help="usage JSON (default: scan)")
    propose.add_argument(
        "--visual-entries",
        help="JSON list of section 3F visual entries: names or objects with "
             "symbol/area/reason; an object may hold entries, symbols or a "
             "group-to-list mapping")
    propose.add_argument("--candidate-symbols",
                         help="optional eight-row candidate symbol list JSON")
    propose.add_argument("--output", help="JSON output path (default: stdout)")

    check = subparsers.add_parser(
        "check", help="verify supported declarations, usage attribution and visual groups")
    check.add_argument("--root", default=".", help="repository or runtime/cjgui root")
    check.add_argument(
        "--stability",
        help="stability list JSON (default: ROOT/public_api_stability.json)")
    check.add_argument("--inventory", help="inventory JSON (default: scan)")
    check.add_argument("--usage", help="usage JSON (default: scan)")
    check.add_argument("--json", action="store_true",
                       help="print the full report as JSON")

    write_doc = subparsers.add_parser(
        "write-doc", help="generate PUBLIC_API.md from the stability list")
    write_doc.add_argument("--root", default=".", help="repository or runtime/cjgui root")
    write_doc.add_argument(
        "--stability",
        help="stability list JSON (default: ROOT/public_api_stability.json)")
    write_doc.add_argument(
        "--output", help="Markdown output path (default: ROOT/PUBLIC_API.md)")

    compare = subparsers.add_parser(
        "compare", help="compare two inventories under additive_only rules")
    compare.add_argument("old", help="older inventory or stability JSON")
    compare.add_argument("new", help="newer inventory or stability JSON")
    compare.add_argument("--output", help="JSON output path (default: stdout)")
    compare.add_argument("--fail-on-breaking", action="store_true",
                         help="exit 1 when a breaking change is reported")
    return parser


def _resolve_stability_path(arguments, cjgui_root):
    value = arguments.stability
    if value:
        return Path(value).expanduser()
    return Path(cjgui_root) / "public_api_stability.json"


def main(argv=None):
    parser = _parser()
    arguments = parser.parse_args(argv)
    try:
        if arguments.command == "inventory":
            payload = scan_inventory(arguments.root)
            write_json(payload, arguments.output)
        elif arguments.command == "usage":
            inventory = _load_json(arguments.inventory) if arguments.inventory else None
            payload = scan_usage(arguments.root, inventory, arguments.consumers,
                                 arguments.platform)
            write_json(payload, arguments.output)
        elif arguments.command == "propose":
            if arguments.inventory and arguments.usage:
                root = arguments.root
            else:
                root = resolve_cjgui_root(arguments.root)
            inventory = _load_json(arguments.inventory) if arguments.inventory else scan_inventory(root)
            usage = _load_json(arguments.usage) if arguments.usage else scan_usage(root, inventory)
            visual = (load_visual_entries(arguments.visual_entries)
                      if arguments.visual_entries else [])
            candidates = _load_candidate_symbols(arguments.candidate_symbols)
            payload = build_proposal(inventory, usage, visual_entries=visual,
                                     candidate_symbols=candidates)
            payload["inputs"] = {
                "inventory": arguments.inventory,
                "usage": arguments.usage,
                "visual_entries": arguments.visual_entries,
            }
            write_json(payload, arguments.output)
        elif arguments.command == "check":
            cjgui_root = resolve_cjgui_root(arguments.root)
            stability = _load_json(_resolve_stability_path(arguments, cjgui_root))
            inventory = (_load_json(arguments.inventory)
                         if arguments.inventory else None)
            usage = _load_json(arguments.usage) if arguments.usage else None
            report = check_contract(cjgui_root, stability, inventory, usage)
            if arguments.json:
                print(json.dumps(report, ensure_ascii=False, indent=2))
            else:
                print(format_check_report(report))
            return 0 if report["ok"] else 1
        elif arguments.command == "write-doc":
            cjgui_root = resolve_cjgui_root(arguments.root)
            stability = _load_json(_resolve_stability_path(arguments, cjgui_root))
            output = (Path(arguments.output).expanduser() if arguments.output
                      else Path(cjgui_root) / "PUBLIC_API.md")
            write_doc(stability, output)
            print(f"check_public_api: wrote {output}")
        elif arguments.command == "compare":
            payload = compare_inventories(
                _load_json(arguments.old), _load_json(arguments.new))
            write_json(payload, arguments.output)
            if arguments.fail_on_breaking and payload["summary"]["breaking"]:
                return 1
        else:  # pragma: no cover - argparse enforces the command set
            raise CheckError(f"unsupported command: {arguments.command}")
    except CheckError as error:
        print(f"check_public_api: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
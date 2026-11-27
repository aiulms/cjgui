#!/usr/bin/env python3
"""Generic CJGUI shared-operation v2 client.

It reads only the application-issued private descriptor.  It has no knowledge
of any consumer action or field: action names, parameter kinds, and resource
IDs all come from command-line input and the descriptor/snapshot protocol.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import json
import math
import os
import re
import socket
import stat
import sys
import time
from pathlib import Path
from typing import Mapping, Sequence


PROTOCOL = "CJGUI_SHARED_OPERATION/2"
# Matches transport `isSafeIdentifier`: semantic IDs and change streams may
# contain a hyphen after their first ASCII letter/underscore.
IDENTIFIER = re.compile(r"^[A-Za-z_][A-Za-z0-9_-]{0,63}$")
# Matches transport `isSafeOpaqueIdentity` for endpoint instances and resource
# instance ids.  Opaque identities are bounded ASCII compared only for
# equality; framework instance nonces are hexadecimal, so their first character
# may be a digit and IDENTIFIER would reject the value the endpoint published.
OPAQUE_IDENTITY = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
# Matches the target token accepted by the generated-UI transport.
GENERATED_TARGET_TOKEN = re.compile(r"[A-Za-z0-9_:-]{1,160}")
GENERATED_READ_HELP = {
    "capabilities": "query the runtime-generated-UI capability catalog",
    "structure": "read the accepted generated structure and its version",
    "instances": "read accepted generated instances by declared key",
    "snapshot": "read one atomic generated-UI snapshot",
    "candidate": "read the state of one submission attempt",
    "fields": "read field projections (draft/applied/validation/focus/selection)",
}
# Lease tokens use the same framing invariant with the transport's 256-byte
# bound, so a token is longer than an IDENTIFIER and may begin with a digit.
LEASE_TOKEN = re.compile(r"^[A-Za-z0-9_-]{1,256}$")
POSITION_CAS = re.compile(r"^[!-~]{1,256}$")
POSITION_MOTION_REFERENCE = re.compile(r"^[A-Za-z0-9_.-]{1,64}$")
MAX_FRAME_BYTES = 8 * 1024 * 1024
EXIT_CLIENT_ERROR = 2
EXIT_REMOTE_ERROR = 3
EXIT_VERSION_CONFLICT = 4
EXIT_PERMISSION_DENIED = 5
EXIT_CLOSED = 6
EXIT_TIMEOUT = 7


class ConnectionClosedError(ConnectionError):
    """A peer closed an otherwise valid local-socket exchange prematurely."""


@dataclass(frozen=True)
class TextReplacement:
    """One original-version UTF-8 byte range for `REPLACE_RANGES`."""

    start: int
    end: int
    text: str


def encode_text_replacements(replacements: Sequence[TextReplacement]) -> str:
    """Encode a bounded, unambiguous `TEXT_REPLACEMENTS` argument body."""

    if not replacements or len(replacements) > 64:
        fail("TEXT_REPLACEMENTS must contain between one and 64 replacements")
    previous_start = -1
    previous_end = -1
    lines = ["CJGUI_TEXT_REPLACEMENTS/1"]
    for replacement in replacements:
        if (
            not isinstance(replacement.start, int)
            or isinstance(replacement.start, bool)
            or not isinstance(replacement.end, int)
            or isinstance(replacement.end, bool)
            or replacement.start < 0
            or replacement.end < replacement.start
            or not isinstance(replacement.text, str)
        ):
            fail("TEXT_REPLACEMENTS has an invalid range or text")
        if previous_start >= 0 and (
            replacement.start < previous_end
            or (replacement.start == previous_start and replacement.end == previous_end)
        ):
            fail("TEXT_REPLACEMENTS ranges must be ordered and non-overlapping")
        encoded = replacement.text.encode("utf-8")
        if len(encoded) > 64 * 1024:
            fail("TEXT_REPLACEMENTS text is too large")
        lines.append(f"{replacement.start} {replacement.end} {len(encoded)} {encoded.hex().upper() or '-'}")
        previous_start = replacement.start
        previous_end = replacement.end
    payload = "\n".join(lines)
    if len(payload.encode("utf-8")) > 64 * 1024:
        fail("TEXT_REPLACEMENTS encoded payload is too large")
    return payload


def fail(message: str) -> "None":
    raise ValueError(message)


def require_private_file(path: Path) -> None:
    stat = path.stat()
    if not path.is_file():
        fail("descriptor is not a regular file")
    if stat.st_mode & 0o077:
        fail("descriptor is not private (expected mode 0600)")



def _windows_sid_is_trusted(sid, user_sid, trusted_sids, equal_sid) -> bool:
    return any(equal_sid(sid, allowed) for allowed in (user_sid, *trusted_sids))


def _require_private_windows_handle(file_descriptor: int) -> None:
    """Fail closed unless the open file has a trusted owner and a private DACL.

    Inspect the actual handle subsequently read, not POSIX mode bits. Conservative:
    unknown ACE forms and grants to other principals are rejected, even if an explicit deny might make a grant ineffective.
    """
    import ctypes
    from ctypes import wintypes
    import msvcrt

    adv = ctypes.WinDLL("advapi32", use_last_error=True)
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    ptr = ctypes.c_void_p
    adv.GetSecurityInfo.argtypes = [ptr, wintypes.DWORD, wintypes.DWORD,
                                   ctypes.POINTER(ptr), ptr, ctypes.POINTER(ptr), ptr,
                                   ctypes.POINTER(ptr)]
    adv.GetSecurityInfo.restype = wintypes.DWORD
    adv.OpenProcessToken.argtypes = [ptr, wintypes.DWORD, ctypes.POINTER(ptr)]
    adv.OpenProcessToken.restype = wintypes.BOOL
    adv.GetTokenInformation.argtypes = [ptr, wintypes.DWORD, ptr, wintypes.DWORD,
                                        ctypes.POINTER(wintypes.DWORD)]
    adv.GetTokenInformation.restype = wintypes.BOOL
    adv.EqualSid.argtypes = [ptr, ptr]
    adv.EqualSid.restype = wintypes.BOOL
    adv.ConvertStringSidToSidW.argtypes = [wintypes.LPCWSTR, ctypes.POINTER(ptr)]
    adv.ConvertStringSidToSidW.restype = wintypes.BOOL
    adv.GetAce.argtypes = [ptr, wintypes.DWORD, ctypes.POINTER(ptr)]
    adv.GetAce.restype = wintypes.BOOL
    kernel.GetCurrentProcess.restype = ptr
    kernel.CloseHandle.argtypes = [ptr]
    kernel.LocalFree.argtypes = [ptr]
    kernel.LocalFree.restype = ptr

    class ACL(ctypes.Structure):
        _fields_ = [("revision", ctypes.c_ubyte), ("sbz1", ctypes.c_ubyte),
                    ("size", wintypes.WORD), ("count", wintypes.WORD), ("sbz2", wintypes.WORD)]

    class ACE(ctypes.Structure):
        _fields_ = [("type", ctypes.c_ubyte), ("flags", ctypes.c_ubyte),
                    ("size", wintypes.WORD), ("mask", wintypes.DWORD), ("sid", wintypes.DWORD)]

    security, owner, dacl, token = ptr(), ptr(), ptr(), ptr()
    trusted = []
    try:
        # SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION
        error = adv.GetSecurityInfo(ptr(msvcrt.get_osfhandle(file_descriptor)), 1, 5,
                                    ctypes.byref(owner), None, ctypes.byref(dacl), None,
                                    ctypes.byref(security))
        if error or not owner.value or not dacl.value:
            fail("descriptor security information unavailable or DACL is null")
        if not adv.OpenProcessToken(kernel.GetCurrentProcess(), 0x0008, ctypes.byref(token)):
            fail("cannot inspect current Windows user")
        required = wintypes.DWORD()
        adv.GetTokenInformation(token, 1, None, 0, ctypes.byref(required))
        if not required.value:
            fail("cannot inspect current Windows user")
        user = ctypes.create_string_buffer(required.value)
        if not adv.GetTokenInformation(token, 1, user, required, ctypes.byref(required)):
            fail("cannot inspect current Windows user")
        user_sid = ctypes.cast(user, ctypes.POINTER(ptr))[0]
        for sid_text in ("S-1-5-18", "S-1-5-32-544"):
            sid = ptr()
            if not adv.ConvertStringSidToSidW(sid_text, ctypes.byref(sid)):
                fail("cannot construct trusted Windows SID")
            trusted.append(sid)
        if not _windows_sid_is_trusted(owner, user_sid, trusted, adv.EqualSid):
            fail("descriptor owner is not a trusted Windows principal")
        # OWNER RIGHTS represents this object's owner, already checked above;
        # it is valid for ACEs but must never establish owner trust itself.
        owner_rights = ptr()
        if not adv.ConvertStringSidToSidW("S-1-3-4", ctypes.byref(owner_rights)):
            fail("cannot construct Windows owner rights SID")
        trusted.append(owner_rights)
        for index in range(ctypes.cast(dacl, ctypes.POINTER(ACL)).contents.count):
            ace_ptr = ptr()
            if not adv.GetAce(dacl, index, ctypes.byref(ace_ptr)):
                fail("cannot inspect descriptor DACL")
            ace = ctypes.cast(ace_ptr, ctypes.POINTER(ACE)).contents
            if ace.flags & 0x08:  # INHERIT_ONLY_ACE does not apply to this file.
                continue
            if ace.type == 1:  # ACCESS_DENIED_ACE
                continue
            if ace.type != 0 or ace.size < 12:
                fail("descriptor DACL contains unsupported ACE")
            sid_address = ptr(ace_ptr.value + ACE.sid.offset)
            if not _windows_sid_is_trusted(sid_address, user_sid, trusted, adv.EqualSid):
                fail("descriptor DACL grants access to another principal")
    finally:
        for sid in trusted:
            kernel.LocalFree(sid)
        if token.value:
            kernel.CloseHandle(token)
        if security.value:
            kernel.LocalFree(security)

def decode_text_line(parts: list[str], label: str) -> str:
    if len(parts) != 3 or parts[0] != label:
        fail(f"invalid {label} descriptor line")
    try:
        expected_size = int(parts[1])
        decoded = bytes.fromhex(parts[2]).decode("utf-8")
    except (ValueError, UnicodeError) as exc:
        raise ValueError(f"invalid {label} value") from exc
    if expected_size != len(decoded.encode("utf-8")):
        fail(f"invalid {label} byte count")
    return decoded


def parse_descriptor(path: Path) -> dict[str, object]:
    if os.name == "nt":
        # Check and read the same open object, avoiding a path replacement between
        # ACL validation and credential read.
        with path.open("r", encoding="utf-8") as descriptor_file:
            if not stat.S_ISREG(os.fstat(descriptor_file.fileno()).st_mode):
                fail("descriptor is not a regular file")
            _require_private_windows_handle(descriptor_file.fileno())
            lines = descriptor_file.read().splitlines()
    else:
        require_private_file(path)
        lines = path.read_text(encoding="utf-8").splitlines()
    if len(lines) < 5 or lines[0] != f"PROTOCOL {PROTOCOL}" or lines[-1] != "END":
        fail("unsupported or malformed descriptor")
    socket_path = decode_text_line(lines[1].split(" "), "SOCKET_PATH_UTF8_HEX")
    capability = decode_text_line(lines[2].split(" "), "CAPABILITY_UTF8_HEX")
    caller = decode_text_line(lines[3].split(" "), "CALLER_UTF8_HEX")
    if not socket_path or not capability or not caller:
        fail("descriptor has an empty trusted ingress field")
    # Endpoint identity is optional so an older descriptor still parses; it is
    # what lets a ticket be attributed to ONE endpoint instead of to a version
    # number that any process could present.
    endpoint_epoch = None
    endpoint_instance = ""
    endpoint_bind_generation = None
    for line in lines[4:-1]:
        parts = line.split(" ")
        if not parts:
            continue
        if parts[0] == "ENDPOINT_EPOCH" and len(parts) == 2 and parts[1].isdigit():
            endpoint_epoch = int(parts[1])
        elif parts[0] == "ENDPOINT_INSTANCE" and len(parts) == 2:
            endpoint_instance = parts[1]
        elif parts[0] == "ENDPOINT_BIND_GENERATION" and len(parts) == 2 and parts[1].isdigit():
            endpoint_bind_generation = int(parts[1])
    return {"socket_path": socket_path, "capability": capability, "caller": caller,
            "endpoint_epoch": endpoint_epoch, "endpoint_instance": endpoint_instance,
            "endpoint_bind_generation": endpoint_bind_generation, "lines": lines}


def frame(payload: str) -> bytes:
    encoded = payload.encode("utf-8")
    if not encoded or len(encoded) > MAX_FRAME_BYTES:
        fail("request payload size is invalid")
    return str(len(encoded)).encode("ascii") + b"\n" + encoded


def _remaining_budget(deadline_monotonic: float) -> float:
    """The still-valid blocking budget, or `TimeoutError` before any I/O.

    One absolute monotonic deadline is shared by connect/send/recv; every
    blocking step re-derives its own socket timeout from it so no step can
    silently spend the whole budget again.
    """

    remaining = deadline_monotonic - time.monotonic()
    if remaining <= 0:
        raise TimeoutError("socket exchange deadline expired")
    return remaining


def _send_all(connection: socket.socket, data: bytes, deadline_monotonic: float) -> None:
    """Send `data` with a per-call budget instead of one `sendall` block."""

    offset = 0
    while offset < len(data):
        connection.settimeout(_remaining_budget(deadline_monotonic))
        sent = connection.send(data[offset:])
        if sent <= 0:
            raise ConnectionClosedError("connection closed before the request was sent")
        offset += sent


def read_frame(connection: socket.socket, deadline_monotonic: float | None = None) -> str:
    received = bytearray()
    header_end = -1
    expected_size: int | None = None
    while True:
        if deadline_monotonic is not None:
            # Re-arm the ONE remaining budget before every fragment read: a slow
            # trickle must not be able to reset the caller's total deadline.
            connection.settimeout(_remaining_budget(deadline_monotonic))
        chunk = connection.recv(4096)
        if not chunk:
            raise ConnectionClosedError("connection closed before a complete response frame")
        received.extend(chunk)
        if len(received) > MAX_FRAME_BYTES + 12:
            fail("response frame is too large")
        if header_end < 0:
            header_end = received.find(b"\n")
            if header_end < 0:
                continue
            try:
                expected_size = int(bytes(received[:header_end]).decode("ascii"))
            except ValueError as exc:
                raise ValueError("response frame header is invalid") from exc
            if expected_size is None or expected_size <= 0 or expected_size > MAX_FRAME_BYTES:
                fail("response frame size is invalid")
        assert expected_size is not None
        frame_end = header_end + 1 + expected_size
        if len(received) < frame_end:
            continue
        if len(received) != frame_end:
            fail("response frame has trailing bytes")
        try:
            return bytes(received[header_end + 1 :]).decode("utf-8")
        except UnicodeDecodeError as exc:
            raise ValueError("response frame is not UTF-8") from exc


def exchange(
    descriptor: dict[str, object],
    payload: str,
    fragment_bytes: int,
    *,
    timeout_seconds: float | None = None,
    deadline_monotonic: float | None = None,
) -> str:
    socket_path = str(descriptor["socket_path"])
    request = frame(payload)
    if deadline_monotonic is None:
        effective_timeout = 2.0 if timeout_seconds is None else timeout_seconds
        if effective_timeout <= 0:
            raise TimeoutError("socket exchange deadline expired")
        deadline_monotonic = time.monotonic() + effective_timeout
    if socket_path.startswith("tcp:"):
        match = re.fullmatch(r"tcp://127\.0\.0\.1:([1-9][0-9]{0,4})", socket_path)
        if not match or int(match.group(1)) > 65535:
            fail("invalid loopback TCP endpoint")
        family, address = socket.AF_INET, ("127.0.0.1", int(match.group(1)))
    else:
        family, address = socket.AF_UNIX, socket_path
    with socket.socket(family, socket.SOCK_STREAM) as connection:
        # A single settimeout would let connect, every send and every recv each
        # spend the full budget again. Instead the same absolute deadline is
        # re-armed before each blocking operation, and an expired budget raises
        # without starting I/O.
        connection.settimeout(_remaining_budget(deadline_monotonic))
        connection.connect(address)
        if fragment_bytes > 0:
            fragments = (
                request[start : start + fragment_bytes]
                for start in range(0, len(request), fragment_bytes)
            )
        else:
            fragments = (request,)
        for fragment in fragments:
            _send_all(connection, fragment, deadline_monotonic)
        return read_frame(connection, deadline_monotonic)


@dataclass(frozen=True)
class SharedOperationArgument:
    """One dynamically-described action argument.

    The public protocol supports only these three primitive kinds.  Text is
    encoded by this client, so callers never need to quote or hex-encode CJK
    or multiline input themselves.
    """

    name: str
    value_type: str
    value: bool | int | str

    @classmethod
    def boolean(cls, name: str, value: bool) -> "SharedOperationArgument":
        return cls(name, "BOOLEAN", value)

    @classmethod
    def integer(cls, name: str, value: int) -> "SharedOperationArgument":
        return cls(name, "INTEGER", value)

    @classmethod
    def string(cls, name: str, value: str) -> "SharedOperationArgument":
        return cls(name, "STRING", value)

    @classmethod
    def text_replacements(
        cls, name: str, replacements: Sequence[TextReplacement]
    ) -> "SharedOperationArgument":
        return cls(name, "TEXT_REPLACEMENTS", encode_text_replacements(replacements))

    def wire_line(self) -> str:
        if not IDENTIFIER.fullmatch(self.name):
            fail("argument name is not an identifier")
        if self.value_type == "BOOLEAN" and isinstance(self.value, bool):
            return f"ARG {self.name} BOOLEAN {1 if self.value else 0}"
        if self.value_type == "INTEGER" and isinstance(self.value, int) and not isinstance(self.value, bool):
            return f"ARG {self.name} INTEGER {self.value}"
        if self.value_type in ("STRING", "TEXT_REPLACEMENTS") and isinstance(self.value, str):
            data = self.value.encode("utf-8")
            if len(data) > 64 * 1024:
                fail(f"{self.value_type} argument is too large")
            return f"ARG {self.name} {self.value_type} {len(data)} {data.hex().upper() or '-'}"
        fail("argument value does not match BOOLEAN, INTEGER, STRING, or TEXT_REPLACEMENTS")


@dataclass(frozen=True)
class SharedOperationResponse:
    """A lossless, structured response from the shared-operation protocol."""

    protocol: str
    kind: str
    entries: tuple[tuple[str, tuple[str, ...]], ...]
    raw: str

    def values(self, name: str) -> tuple[tuple[str, ...], ...]:
        return tuple(values for label, values in self.entries if label == name)

    def value(self, name: str) -> tuple[str, ...]:
        values = self.values(name)
        if len(values) != 1:
            fail(f"response must contain exactly one {name} line")
        return values[0]

    def integer(self, name: str) -> int:
        values = self.value(name)
        if len(values) != 1:
            fail(f"response {name} is not one integer")
        try:
            return int(values[0])
        except ValueError as exc:
            raise ValueError(f"response {name} is not an integer") from exc

    def boolean(self, name: str) -> bool:
        values = self.value(name)
        if len(values) != 1 or values[0] not in ("0", "1", "true", "false", "TRUE", "FALSE"):
            fail(f"response {name} is not a boolean")
        return values[0].lower() in ("1", "true")

    def text(self, name: str) -> str:
        values = self.value(name)
        if len(values) != 2:
            fail(f"response {name} is not a UTF-8 hex value")
        try:
            expected_size = int(values[0])
            if expected_size == 0 and values[1] == "-":
                return ""
            value = bytes.fromhex(values[1]).decode("utf-8")
        except (ValueError, UnicodeError) as exc:
            raise ValueError(f"response {name} is not valid UTF-8 hex") from exc
        if expected_size != len(value.encode("utf-8")):
            fail(f"response {name} byte count is invalid")
        return value

    def as_json(self) -> dict[str, object]:
        entries: list[dict[str, object]] = []
        for name, values in self.entries:
            item: dict[str, object] = {"name": name, "values": list(values)}
            if name.endswith("_UTF8_HEX") and len(values) == 2:
                item["text"] = self.text(name)
            entries.append(item)
        return {"protocol": self.protocol, "kind": self.kind, "entries": entries}


UI_STRUCTURE_TEXT_FIELDS = (
    "semantic_id", "label", "value", "field_id", "action_name",
    "operation_action_name", "display_value_role",
)
UI_STRUCTURE_INT_FIELDS = (
    "node_id", "kind", "parent_index", "operation_resource_id", "resource_id",
    "gap", "padding", "x", "y", "width", "height", "enabled", "read_only",
)


@dataclass(frozen=True)
class UIStructureNode:
    node_id: int
    kind: int
    parent_index: int
    operation_resource_id: int
    resource_id: int
    gap: int
    padding: int
    x: int
    y: int
    width: int
    height: int
    enabled: bool
    read_only: bool
    semantic_id: str
    label: str
    value: str
    field_id: str
    action_name: str
    operation_action_name: str
    display_value_role: str

    def as_json(self) -> dict[str, object]:
        return {name: getattr(self, name) for name in (*UI_STRUCTURE_INT_FIELDS, *UI_STRUCTURE_TEXT_FIELDS)}


@dataclass(frozen=True)
class UIStructure:
    scene_version: int
    scene_valid: bool
    count: int
    total_count: int
    truncated: bool
    nodes: tuple[UIStructureNode, ...]
    kind: str = "UI_STRUCTURE"
    format: str = "1 UTF8_HEX"

    def as_json(self) -> dict[str, object]:
        return {
            "kind": self.kind, "format": self.format,
            "scene_version": self.scene_version, "scene_valid": self.scene_valid,
            "count": self.count, "total_count": self.total_count,
            "truncated": self.truncated, "nodes": [node.as_json() for node in self.nodes],
        }


@dataclass(frozen=True)
class LegacyUIStructure:
    count: int
    truncated: bool
    raw_rows: tuple[str, ...]
    kind: str = "UI_STRUCTURE"
    format: str = "legacy_pipe_rows"
    lossless: bool = False

    def as_json(self) -> dict[str, object]:
        return {
            "kind": self.kind, "format": self.format, "lossless": self.lossless,
            "count": self.count, "truncated": self.truncated,
            "raw_rows": list(self.raw_rows),
        }


def _ui_int(value: str, field: str) -> int:
    if len(value) > 20 or not re.fullmatch(r"-?(0|[1-9][0-9]*)", value):
        fail(f"UI_STRUCTURE {field} is not an Int64")
    number = int(value)
    if number < -(1 << 63) or number > (1 << 63) - 1:
        fail(f"UI_STRUCTURE {field} is outside Int64")
    return number


def _ui_text(byte_count: str, encoded: str, field: str) -> str:
    size = _ui_int(byte_count, field)
    if size < 0:
        fail(f"UI_STRUCTURE {field} byte count is invalid")
    if byte_count == "0" and encoded == "-":
        return ""
    if size == 0 or len(encoded) != size * 2 or not re.fullmatch(r"[0-9A-Fa-f]+", encoded):
        fail(f"UI_STRUCTURE {field} must use a non-empty UTF-8 hex value")
    # Reuse the established descriptor UTF-8 byte-count decoder after applying
    # the UI_STRUCTURE v1 spelling rules for empty and hex tokens.
    return decode_text_line([field, byte_count, encoded], field)


def parse_ui_structure_response(response: SharedOperationResponse) -> UIStructure | SharedOperationResponse:
    if response.kind == "ERROR":
        return response
    if response.kind != "UI_STRUCTURE":
        fail("response kind is not UI_STRUCTURE")

    def one(name: str, width: int = 1) -> tuple[str, ...]:
        values = response.values(name)
        if len(values) != 1 or len(values[0]) != width:
            fail(f"UI_STRUCTURE must contain exactly one {name} row")
        return values[0]

    if one("FORMAT", 2) != ("1", "UTF8_HEX"):
        fail("unsupported UI_STRUCTURE format")
    version = _ui_int(one("SCENE_VERSION")[0], "SCENE_VERSION")
    valid_token = one("SCENE_VALID")[0]
    if version < 0 or valid_token not in ("0", "1"):
        fail("invalid UI_STRUCTURE scene metadata")
    count = _ui_int(one("COUNT")[0], "COUNT")
    total = _ui_int(one("TOTAL_COUNT")[0], "TOTAL_COUNT")
    truncated_rows = response.values("TRUNCATED")
    if len(truncated_rows) > 1 or (truncated_rows and truncated_rows[0] != ("1",)):
        fail("invalid UI_STRUCTURE TRUNCATED row")
    truncated = bool(truncated_rows)
    if count < 0 or count > 4096 or total < count or truncated != (count < total):
        fail("invalid UI_STRUCTURE node counts")
    if count != len(response.values("NODE")):
        fail("UI_STRUCTURE COUNT does not match NODE rows")
    allowed = {"FORMAT", "SCENE_VERSION", "SCENE_VALID", "COUNT", "TOTAL_COUNT", "TRUNCATED", "NODE"}
    if any(name not in allowed for name, _ in response.entries):
        fail("UI_STRUCTURE contains an unknown row")

    nodes: list[UIStructureNode] = []
    for index, values in enumerate(response.values("NODE")):
        if len(values) != 27:  # 13 scalar fields + seven (byte count, hex) pairs.
            fail("UI_STRUCTURE NODE has an invalid field count")
        integers = [_ui_int(value, UI_STRUCTURE_INT_FIELDS[i]) for i, value in enumerate(values[:13])]
        if integers[12] not in (0, 1) or integers[11] not in (0, 1):
            fail("UI_STRUCTURE NODE flags must be 0 or 1")
        parent = integers[2]
        if parent != -1 and not (0 <= parent < index):
            fail("UI_STRUCTURE NODE parent is not an earlier preorder index")
        strings = [
            _ui_text(values[13 + 2 * field_index], values[14 + 2 * field_index],
                     f"NODE {index} {field_name}")
            for field_index, field_name in enumerate(UI_STRUCTURE_TEXT_FIELDS)
        ]
        nodes.append(UIStructureNode(*integers[:11], bool(integers[11]), bool(integers[12]), *strings))
    return UIStructure(version, valid_token == "1", count, total, truncated, tuple(nodes))


def parse_legacy_ui_structure(response: SharedOperationResponse) -> LegacyUIStructure | SharedOperationResponse:
    if response.kind == "ERROR":
        return response
    if response.kind != "UI_STRUCTURE":
        fail("response is not a legacy UI_STRUCTURE dump")
    counts = response.values("COUNT")
    truncated = response.values("TRUNCATED")
    if (len(counts) != 1 or len(counts[0]) != 1 or truncated not in ((), (("1",),))
            or any(name not in ("COUNT", "TRUNCATED", "NODE") for name, _ in response.entries)):
        fail("legacy UI_STRUCTURE metadata is malformed")
    count = _ui_int(counts[0][0], "COUNT")
    rows = tuple(" ".join(values) for values in response.values("NODE"))
    if count < 0 or count > 4096 or count != len(rows):
        fail("legacy UI_STRUCTURE COUNT does not match NODE rows")
    if any(len(row.split("|")) != 14 for row in rows):
        fail("legacy UI_STRUCTURE row has ambiguous field boundaries")
    return LegacyUIStructure(count, bool(truncated), tuple(f"NODE {row}" for row in rows))


@dataclass(frozen=True)
class WindowProgressWait:
    """One bounded public observation wait, with no hidden UI refresh."""

    outcome: str  # completed | pending_failure | closed | timeout | remote_error | protocol_error | transport_error
    response: SharedOperationResponse | None
    detail: str = ""


@dataclass(frozen=True)
class TransferReceipt:
    session_identity: str
    event_id: int
    event_kind: int
    node_id: int
    binding_epoch: int
    expected_owner_version: int
    owner_attempted: bool
    owner_version_before: int
    owner_version_after: int
    accepted_scene_version: int
    submitted_frame_index: int
    revision: int
    semantic_id: str
    source_kind: str
    format: str
    content_digest: str
    state: str
    reason: str


@dataclass(frozen=True)
class TransferReceiptPage:
    lookup: str
    revision: int
    retention_floor: int
    resync_required: bool
    receipts: tuple[TransferReceipt, ...]


def parse_transfer_receipt_page(response: SharedOperationResponse) -> TransferReceiptPage:
    if response.kind not in ("TRANSFER_RECEIPT", "TRANSFER_RECEIPT_CHANGES"):
        fail("response is not a transfer receipt page")
    lookup = response.value("LOOKUP")
    if len(lookup) != 1 or lookup[0] not in ("found", "expired", "unknown", "changes"):
        fail("transfer receipt lookup is invalid")
    receipts: list[TransferReceipt] = []

    def decode(value: str) -> str:
        if value == "-":
            return ""
        try:
            return bytes.fromhex(value).decode("utf-8")
        except (ValueError, UnicodeError) as exc:
            raise ValueError("transfer receipt has invalid UTF-8 hex") from exc

    for fields in response.values("RECEIPT"):
        if len(fields) != 18:
            fail("transfer receipt field count is invalid")
        try:
            receipt = TransferReceipt(
                fields[0], int(fields[1]), int(fields[2]), int(fields[3]),
                int(fields[4]), int(fields[5]), fields[6] == "true",
                int(fields[7]), int(fields[8]), int(fields[9]), int(fields[10]),
                int(fields[11]), decode(fields[12]), decode(fields[13]),
                decode(fields[14]), decode(fields[15]), decode(fields[16]),
                decode(fields[17]),
            )
        except ValueError as exc:
            raise ValueError("transfer receipt has invalid numeric or text fields") from exc
        if fields[6] not in ("true", "false") or receipt.event_id <= 0 or receipt.revision < 0:
            fail("transfer receipt identity is invalid")
        receipts.append(receipt)
    if len(receipts) != response.integer("COUNT") or len(receipts) > 64:
        fail("transfer receipt count is invalid")
    return TransferReceiptPage(lookup[0], response.integer("REVISION"),
                               response.integer("RETENTION_FLOOR"), response.boolean("RESYNC"),
                               tuple(receipts))


@dataclass(frozen=True)
class SnapshotLease:
    """One granted fixed-snapshot lease, decoded from `SNAPSHOT_ACQUIRE`."""

    token: str
    endpoint_instance: str
    bind_generation: int
    resource_id: int
    resource_instance_id: str
    version: int
    byte_length: int
    granted_ttl_ms: int
    remaining_ttl_ms: int
    max_read_bytes: int


@dataclass(frozen=True)
class SnapshotReleaseReceipt:
    """One lease's first terminal reason, decoded from `SNAPSHOT_RELEASE`."""

    token: str
    reason: str


@dataclass(frozen=True)
class SnapshotRangeRead:
    """One typed `SNAPSHOT_READ` result of the shared `RANGE` envelope.

    A terminated lease (released, expired, revoked, resource closed) is a
    normal outcome: ``available`` is false, ``reason`` names it and ``content``
    is None.  ``reason`` is present on an available read too.
    """

    available: bool
    reason: str
    content: str | None


def require_opaque_identity(value: object, label: str) -> str:
    """Accept one bounded ASCII identity exactly as the endpoint does."""

    if not isinstance(value, str) or not OPAQUE_IDENTITY.fullmatch(value):
        fail(f"{label} is not a bounded opaque identity")
    return value


def require_lease_token(value: object) -> str:
    """Accept one opaque lease token, which may begin with a digit."""

    if not isinstance(value, str) or not LEASE_TOKEN.fullmatch(value):
        fail("lease token is not a bounded opaque identity")
    return value


def _snapshot_endpoint_identity(
    descriptor: Mapping[str, object], endpoint_instance: str | None, bind_generation: int | None,
) -> tuple[str, int]:
    """Resolve the acquire identity, defaulting to this descriptor's own."""

    endpoint = require_opaque_identity(
        descriptor.get("endpoint_instance") if endpoint_instance is None else endpoint_instance,
        "snapshot endpoint instance")
    generation = descriptor.get("endpoint_bind_generation") if bind_generation is None else bind_generation
    if isinstance(generation, bool) or not isinstance(generation, int) or generation < 0:
        fail("snapshot bind generation is unavailable or invalid")
    return endpoint, generation


def snapshot_acquire_command(
    descriptor: Mapping[str, object],
    resource_id: int,
    *,
    request_id: str | None = None,
    resource_instance_id: str | None = None,
    expected_version: int | None = None,
    ttl_ms: int = 0,
    endpoint_instance: str | None = None,
    bind_generation: int | None = None,
) -> str:
    """Build the ONE `SNAPSHOT_ACQUIRE` command line used by method and CLI."""

    if not isinstance(resource_id, int) or isinstance(resource_id, bool) or resource_id < 0:
        fail("snapshot resource id must be a non-negative integer")
    if request_id is not None:
        require_opaque_identity(request_id, "snapshot request id")
    if resource_instance_id is not None:
        require_opaque_identity(resource_instance_id, "snapshot resource instance")
    if expected_version is not None and (
        not isinstance(expected_version, int)
        or isinstance(expected_version, bool)
        or expected_version < 0
    ):
        fail("snapshot expected version must be a non-negative integer")
    if not isinstance(ttl_ms, int) or isinstance(ttl_ms, bool) or ttl_ms < 0:
        fail("snapshot ttl must be a non-negative integer")
    endpoint, generation = _snapshot_endpoint_identity(descriptor, endpoint_instance, bind_generation)
    request_token = "-" if request_id is None else request_id
    instance_token = "-" if resource_instance_id is None else resource_instance_id
    version_token = "ANY" if expected_version is None else str(expected_version)
    return (f"SNAPSHOT_ACQUIRE {endpoint} {generation} {request_token} {resource_id} "
            f"{instance_token} {version_token} {ttl_ms}")


def snapshot_read_command(token: str, start: int, end: int) -> str:
    """Build the ONE `SNAPSHOT_READ` command line used by method and CLI."""

    require_lease_token(token)
    if (not isinstance(start, int) or isinstance(start, bool) or not isinstance(end, int)
            or isinstance(end, bool) or start < 0 or end < start):
        fail("snapshot range offsets must be non-negative integers with end >= start")
    if end - start > 64 * 1024:
        fail("snapshot range exceeds the 64 KiB protocol bound")
    return f"SNAPSHOT_READ {token} {start} {end}"


def snapshot_release_command(token: str) -> str:
    """Build the ONE `SNAPSHOT_RELEASE` command line used by method and CLI."""

    return f"SNAPSHOT_RELEASE {require_lease_token(token)}"


def parse_snapshot_lease(response: SharedOperationResponse) -> SnapshotLease:
    """Decode one granted lease; a refusal is an `ERROR` response instead."""

    if response.kind != "SNAPSHOT_LEASE":
        fail("response is not a snapshot lease")
    token = require_lease_token(response.value("TOKEN")[0])
    endpoint_instance = require_opaque_identity(response.value("ENDPOINT_INSTANCE")[0],
                                                "snapshot lease endpoint instance")
    resource_instance_id = require_opaque_identity(response.value("RESOURCE_INSTANCE")[0],
                                                   "snapshot lease resource instance")
    bind_generation = response.integer("ENDPOINT_BIND_GENERATION")
    resource_id = response.integer("RESOURCE")
    version = response.integer("VERSION")
    byte_length = response.integer("BYTE_LENGTH")
    granted_ttl_ms = response.integer("TTL_MS")
    remaining_ttl_ms = response.integer("REMAINING_MS")
    max_read_bytes = response.integer("MAX_READ_BYTES")
    if bind_generation < 0 or resource_id < 0 or version < 0 or byte_length < 0 or max_read_bytes < 0:
        fail("snapshot lease identity is invalid")
    if granted_ttl_ms < 0 or remaining_ttl_ms < 0 or remaining_ttl_ms > granted_ttl_ms:
        fail("snapshot lease ttl is invalid")
    return SnapshotLease(token, endpoint_instance, bind_generation, resource_id,
                         resource_instance_id, version, byte_length, granted_ttl_ms,
                         remaining_ttl_ms, max_read_bytes)


def parse_snapshot_release(response: SharedOperationResponse) -> SnapshotReleaseReceipt:
    """Decode one release receipt; releasing twice repeats the first reason."""

    if response.kind != "SNAPSHOT_RELEASE":
        fail("response is not a snapshot release receipt")
    token = require_lease_token(response.value("TOKEN")[0])
    reason = response.value("REASON")
    if len(reason) != 1 or not IDENTIFIER.fullmatch(reason[0]):
        fail("snapshot release reason is invalid")
    return SnapshotReleaseReceipt(token, reason[0])


def parse_snapshot_range(response: SharedOperationResponse) -> SnapshotRangeRead:
    """Decode one `SNAPSHOT_READ` reply without hand-parsing its hex content."""

    if response.kind != "RANGE":
        fail("response is not a range read")
    available = response.boolean("AVAILABLE")
    reason = response.value("REASON")
    if len(reason) != 1 or not IDENTIFIER.fullmatch(reason[0]):
        fail("range reason is invalid")
    if not available:
        if response.values("CONTENT_UTF8_HEX"):
            fail("an unavailable range must not carry content")
        return SnapshotRangeRead(False, reason[0], None)
    return SnapshotRangeRead(True, reason[0], response.text("CONTENT_UTF8_HEX"))


@dataclass(frozen=True)
class SharedOperationObservation:
    """One explicit result of an incremental public observation turn."""

    outcome: str  # initial | no_change | changed | resynced | timeout | remote_error | protocol_error | reconnect_required
    version: int | None
    stream_id: str
    changed_resource_ids: tuple[int, ...] = ()
    detail: str = ""
    wire_bytes: int = 0


def parse_response(payload: str) -> SharedOperationResponse:
    lines = payload.splitlines()
    if len(lines) < 3 or lines[0] != f"PROTOCOL {PROTOCOL}" or lines[-1] != "END":
        fail("unsupported or malformed response")
    kind_line = lines[1].split(" ")
    if len(kind_line) != 2 or kind_line[0] != "KIND" or not IDENTIFIER.fullmatch(kind_line[1]):
        fail("response kind is invalid")
    entries: list[tuple[str, tuple[str, ...]]] = []
    for line in lines[2:-1]:
        parts = line.split(" ")
        if not parts or not IDENTIFIER.fullmatch(parts[0]) or any(part == "" for part in parts):
            fail("response field is malformed")
        entries.append((parts[0], tuple(parts[1:])))
    return SharedOperationResponse(PROTOCOL, kind_line[1], tuple(entries), payload)


def _validate_resource_ids(targets: Sequence[int]) -> None:
    if any(not isinstance(resource_id, int) or isinstance(resource_id, bool) or resource_id < 0 for resource_id in targets):
        fail("resource ids must be non-negative integers")


@dataclass(frozen=True)
class SharedOperationClient:
    """Public, descriptor-gated client for one application-issued endpoint."""

    descriptor: Mapping[str, object]
    fragment_bytes: int = 0

    @classmethod
    def from_descriptor(cls, path: str | Path, *, fragment_bytes: int = 0) -> "SharedOperationClient":
        if fragment_bytes < 0:
            fail("fragment byte count cannot be negative")
        return cls(parse_descriptor(Path(path)), fragment_bytes)

    def request(
        self, payload: str, *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        return parse_response(
            exchange(
                dict(self.descriptor), payload, self.fragment_bytes,
                timeout_seconds=timeout_seconds,
                deadline_monotonic=deadline_monotonic,
            )
        )

    def get_ui_structure(
        self, *, legacy: bool = False, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> UIStructure | LegacyUIStructure | SharedOperationResponse:
        """Read the accepted hand-written UI scene in the lossless v1 format.

        ``legacy=True`` explicitly requests the old pipe-delimited dump and
        exposes its original rows as non-lossless raw text. There is no fallback.
        """
        command = "GET_UI_STRUCTURE" if legacy else "GET_UI_STRUCTURE 1"
        payload = "\n".join((f"PROTOCOL {PROTOCOL}", f"AUTH {self.descriptor['capability']}", command))
        response = self.request(
            payload,
            timeout_seconds=timeout_seconds, deadline_monotonic=deadline_monotonic,
        )
        return parse_legacy_ui_structure(response) if legacy else parse_ui_structure_response(response)

    def get_context(
        self, targets: Sequence[int] = (), *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        _validate_resource_ids(targets)
        header = [f"PROTOCOL {PROTOCOL}", f"AUTH {self.descriptor['capability']}", f"GET_CONTEXT {len(targets)}"]
        header.extend(f"ID {resource_id}" for resource_id in targets)
        return self.request("\n".join(header), timeout_seconds=timeout_seconds,
                            deadline_monotonic=deadline_monotonic)

    def get_window_progress(
        self, target: str | None = None, *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        """Read compact progress, optionally bound to one exact window target.

        Omitting ``target`` preserves the legacy single-window request.  A
        supplied target is sent on the wire verbatim only after identifier
        validation; callers must enumerate targets first for multi-window
        consumers.
        """
        if target is not None and not IDENTIFIER.fullmatch(target):
            fail("window target is not an identifier")
        command = "GET_WINDOW_PROGRESS" if target is None else f"GET_WINDOW_PROGRESS {target}"
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    command,
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def list_node_translations(self, *, timeout_seconds: float | None = None) -> SharedOperationResponse:
        """Discover the application's exact accepted motion targets."""
        return self.request("\n".join((f"PROTOCOL {PROTOCOL}",
            f"AUTH {self.descriptor['capability']}", "GET_NODE_TRANSLATION LIST")),
            timeout_seconds=timeout_seconds)

    def read_node_translation(self, node_id: int,
                              *, timeout_seconds: float | None = None) -> SharedOperationResponse:
        _validate_resource_ids((node_id,))
        return self.request("\n".join((f"PROTOCOL {PROTOCOL}",
            f"AUTH {self.descriptor['capability']}", f"GET_NODE_TRANSLATION READ {node_id}")),
            timeout_seconds=timeout_seconds)

    def set_node_translation(self, node_id: int, cas_token: str, x: float, y: float,
                             motion_reference: str = "generated.position",
                             *, timeout_seconds: float | None = None) -> SharedOperationResponse:
        _validate_resource_ids((node_id,))
        if (not POSITION_CAS.fullmatch(cas_token) or
                not POSITION_MOTION_REFERENCE.fullmatch(motion_reference) or
                not math.isfinite(x) or not math.isfinite(y) or
                abs(x) > 1024 or abs(y) > 1024):
            fail("invalid node translation request")
        return self.request("\n".join((f"PROTOCOL {PROTOCOL}",
            f"AUTH {self.descriptor['capability']}",
            f"SET_NODE_TRANSLATION {node_id} {cas_token} {x} {y} {motion_reference}")),
            timeout_seconds=timeout_seconds)

    def clear_node_translation(self, node_id: int, cas_token: str,
                               *, timeout_seconds: float | None = None) -> SharedOperationResponse:
        _validate_resource_ids((node_id,))
        if not POSITION_CAS.fullmatch(cas_token):
            fail("invalid node translation CAS token")
        return self.request("\n".join((f"PROTOCOL {PROTOCOL}",
            f"AUTH {self.descriptor['capability']}",
            f"CLEAR_NODE_TRANSLATION {node_id} {cas_token}")),
            timeout_seconds=timeout_seconds)

    def get_transfer_receipt(self, session_identity: str, event_id: int,
                             *, timeout_seconds: float | None = None) -> TransferReceiptPage:
        if not IDENTIFIER.fullmatch(session_identity) or event_id <= 0:
            fail("transfer receipt identity is invalid")
        response = self.request("\n".join((f"PROTOCOL {PROTOCOL}",
            f"AUTH {self.descriptor['capability']}",
            f"GET_TRANSFER_RECEIPT {session_identity} {event_id}")), timeout_seconds=timeout_seconds)
        return parse_transfer_receipt_page(response)

    def get_transfer_receipt_changes(self, session_identity: str, after_revision: int,
                                     maximum: int = 64, *, timeout_seconds: float | None = None) -> TransferReceiptPage:
        if (not IDENTIFIER.fullmatch(session_identity) or after_revision < 0 or
                maximum < 1 or maximum > 64):
            fail("transfer receipt cursor is invalid")
        response = self.request("\n".join((f"PROTOCOL {PROTOCOL}",
            f"AUTH {self.descriptor['capability']}",
            f"GET_TRANSFER_RECEIPT_CHANGES {session_identity} {after_revision} {maximum}")),
            timeout_seconds=timeout_seconds)
        return parse_transfer_receipt_page(response)

    def get_window_targets(
        self, *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        """Enumerate opaque, currently live window targets granted by the app."""
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    "GET_WINDOW_TARGETS",
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def get_generated_ui_targets(
        self, *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        """Enumerate targeted generated-UI region/binding tokens (GET_GENERATED_UI_TARGETS).

        The authorization follows GET_GENERATED_UI: a legacy-only connection
        answers ``targeted_generated_ui_unavailable`` by name instead of
        pretending there are no targets. These region/binding tokens are
        distinct from window tokens (window-targets) and business owner ids.
        """
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    "GET_GENERATED_UI_TARGETS",
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def get_window_context(
        self, target: str, *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        """Read one exact live window projection; never falls back to a sibling."""
        if not IDENTIFIER.fullmatch(target):
            fail("window target is not an identifier")
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    f"GET_WINDOW_CONTEXT {target}",
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def get_window_interaction(
        self, target: str | None = None, *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        """Read compact focus/selection/layer facts for one exact target.

        The omitted-target form remains available for the existing
        single-window consumer.  Multi-window callers should pass the target
        returned by :meth:`get_window_targets`; no sibling fallback is
        performed by this client.
        """
        if target is not None and not IDENTIFIER.fullmatch(target):
            fail("window target is not an identifier")
        command = "GET_WINDOW_INTERACTION" if target is None else f"GET_WINDOW_INTERACTION {target}"
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    command,
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def changes(
        self, since_version: int, targets: Sequence[int] = (), *, stream_id: str = "",
        timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        _validate_resource_ids(targets)
        if since_version < 0:
            fail("since version must be non-negative")
        if stream_id and not IDENTIFIER.fullmatch(stream_id):
            fail("stream id is not an identifier")
        header = [f"PROTOCOL {PROTOCOL}", f"AUTH {self.descriptor['capability']}"]
        if stream_id:
            header.append(f"GET_CHANGES {since_version} {stream_id} {len(targets)}")
        else:
            header.append(f"GET_CHANGES {since_version} {len(targets)}")
        header.extend(f"ID {resource_id}" for resource_id in targets)
        return self.request("\n".join(header), timeout_seconds=timeout_seconds,
                            deadline_monotonic=deadline_monotonic)

    def read_range(
        self, resource_id: int, start: int, end: int, expected_version: int,
        *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        _validate_resource_ids((resource_id,))
        if start < 0 or end < start or expected_version < 0:
            fail("range offsets and expected version must be non-negative with end >= start")
        if end - start > 64 * 1024:
            fail("range exceeds the 64 KiB protocol bound")
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    f"READ_RANGE {resource_id} {start} {end} {expected_version}",
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def snapshot_acquire(
        self,
        resource_id: int,
        *,
        request_id: str | None = None,
        resource_instance_id: str | None = None,
        expected_version: int | None = None,
        ttl_ms: int = 0,
        endpoint_instance: str | None = None,
        bind_generation: int | None = None,
        timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        """Acquire ONE fixed-snapshot lease of an authorized resource.

        The endpoint instance and bind generation default to this descriptor's
        own published values; overriding them only proves that a stale caller
        is refused `snapshot_endpoint_changed`.  `request_id` is the
        caller-chosen idempotent-replay identity: re-sending the same id with
        the same arguments returns the ORIGINAL lease, a different argument set
        is refused `snapshot_request_conflict`; `-` (the default) requests no
        replay identity.  `expected_version` None means `ANY`.  `ttl_ms` 0
        selects the endpoint default and a larger value is clamped, so the
        reply's `TTL_MS` is what was actually granted.

        A refusal is an ordinary `ERROR <reason>` response - including
        `unauthorized_caller` when the endpoint installed no snapshot provider
        - so the capability stays optional for the caller; decode a granted
        lease with :func:`parse_snapshot_lease`.
        """
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    snapshot_acquire_command(
                        self.descriptor, resource_id, request_id=request_id,
                        resource_instance_id=resource_instance_id,
                        expected_version=expected_version, ttl_ms=ttl_ms,
                        endpoint_instance=endpoint_instance,
                        bind_generation=bind_generation,
                    ),
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def snapshot_read(
        self, token: str, start: int, end: int, *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        """Read one bounded byte range of a lease, without naming endpoint or version.

        The token binds identity, version and resource, and the reply is the
        SAME `RANGE` envelope as :meth:`read_range`.  A terminated lease answers
        `AVAILABLE false` with a named reason - a normal lease outcome, not a
        transport failure; :func:`parse_snapshot_range` exposes both cases as
        (available, reason, content).
        """
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    snapshot_read_command(token, start, end),
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def snapshot_release(
        self, token: str, *, timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        """Release a lease explicitly; releasing twice repeats the first reason.

        `ERROR snapshot_unknown` names a token this endpoint never issued, and
        `ERROR snapshot_endpoint_changed` names a request that reached a
        different endpoint instance than the one the lease was taken on; decode
        the receipt with :func:`parse_snapshot_release`.
        """
        return self.request(
            "\n".join(
                [
                    f"PROTOCOL {PROTOCOL}",
                    f"AUTH {self.descriptor['capability']}",
                    snapshot_release_command(token),
                ]
            ),
            timeout_seconds=timeout_seconds,
            deadline_monotonic=deadline_monotonic,
        )

    def invoke(
        self,
        expected_version: int,
        action: str,
        targets: Sequence[int],
        arguments: Sequence[SharedOperationArgument] = (),
        *,
        timeout_seconds: float | None = None,
        deadline_monotonic: float | None = None,
    ) -> SharedOperationResponse:
        if expected_version < 0 or not IDENTIFIER.fullmatch(action):
            fail("action and expected version are invalid")
        _validate_resource_ids(targets)
        argument_lines = [argument.wire_line() for argument in arguments]
        header = [
            f"PROTOCOL {PROTOCOL}",
            f"AUTH {self.descriptor['capability']}",
            f"INVOKE {expected_version} {action} {len(targets)} {len(argument_lines)}",
        ]
        header.extend(f"ID {resource_id}" for resource_id in targets)
        header.extend(argument_lines)
        return self.request("\n".join(header), timeout_seconds=timeout_seconds,
                            deadline_monotonic=deadline_monotonic)

    def wait_for_window_progress(
        self,
        session_identity: str,
        scene_version: int,
        *,
        target: str | None = None,
        phase: str = "overlay",
        timeout_ms: int = 2_000,
        poll_ms: int = 100,
    ) -> WindowProgressWait:
        """Wait for a stated, observed window milestone without busy polling.

        This performs bounded `GET_WINDOW_PROGRESS` reads and never asks the
        window to rebuild, lay out, submit Metal work, or retry a refresh.
        """
        if not IDENTIFIER.fullmatch(session_identity):
            fail("window session identity is not an identifier")
        if target is not None and not IDENTIFIER.fullmatch(target):
            fail("window target is not an identifier")
        if scene_version <= 0 or timeout_ms < 0 or poll_ms <= 0:
            fail("window wait version, timeout, or poll interval is invalid")
        if phase not in {"accepted", "submitted", "overlay"}:
            fail("window wait phase must be accepted, submitted, or overlay")
        progress_field = {
            "accepted": "WINDOW_ACCEPTED_SCENE_VERSION",
            "submitted": "WINDOW_SUBMITTED_SCENE_VERSION",
            "overlay": "WINDOW_OVERLAY_DRAWN_SCENE_VERSION",
        }[phase]
        deadline = time.monotonic() + timeout_ms / 1_000
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return WindowProgressWait("timeout", None, "window_wait_deadline_expired")
            try:
                response = self.get_window_progress(target, timeout_seconds=remaining)
            except TimeoutError:
                return WindowProgressWait("timeout", None, "window_wait_deadline_expired")
            except OSError as exc:
                return WindowProgressWait("transport_error", None, str(exc))
            except ValueError as exc:
                return WindowProgressWait("protocol_error", None, str(exc))
            if response.kind == "ERROR":
                return WindowProgressWait("remote_error", response, "remote_error_response")
            if response.kind != "WINDOW_PROGRESS":
                return WindowProgressWait("protocol_error", response, "window_wait_expected_progress")
            projection = response.values("WINDOW_PROJECTION")
            if projection == (("NONE",),):
                return WindowProgressWait("closed", response, "window_projection_none")
            if projection != (("ACTIVE",),):
                return WindowProgressWait("protocol_error", response, "window_projection_invalid")
            try:
                observed_identity = response.value("WINDOW_SESSION")
                pending_reason = response.value("WINDOW_REFRESH_PENDING")
                observed_version = response.integer(progress_field)
            except ValueError as exc:
                return WindowProgressWait("protocol_error", response, str(exc))
            if observed_identity != (session_identity,):
                return WindowProgressWait("closed", response, "window_session_replaced")
            if pending_reason != ("none",):
                return WindowProgressWait("pending_failure", response, pending_reason[0])
            if observed_version >= scene_version:
                return WindowProgressWait("completed", response)
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return WindowProgressWait("timeout", response, "window_wait_deadline_expired")
            time.sleep(min(poll_ms / 1_000, remaining))


class SharedOperationObserver:
    """A discardable public projection built from changes plus target rereads.

    The domain stays authoritative.  This object stores only resource IDs and
    the most recent wire snapshot for its explicitly granted target scope; a
    stream replacement or endpoint loss clears that cache before a caller
    supplies a fresh descriptor and resumes observation.
    """

    def __init__(self, operation_client: SharedOperationClient, targets: Sequence[int] = ()) -> None:
        _validate_resource_ids(targets)
        self._client = operation_client
        self._targets = tuple(targets)
        self._version: int | None = None
        self._stream_id = ""
        self._resources: dict[int, SharedOperationResponse] = {}

    def resource_ids(self) -> tuple[int, ...]:
        return tuple(sorted(self._resources))

    def snapshots(self) -> dict[int, SharedOperationResponse]:
        """Return a copy of this turn's coherent, discardable target view.

        The returned responses expose the latest public resource content to a
        consumer.  Mutating the returned mapping cannot change the observer,
        and callers must discard it after any non-successful observation.
        """
        return dict(self._resources)

    def reconnect(self, operation_client: SharedOperationClient) -> None:
        """Adopt an application-issued replacement descriptor after restart."""
        self._client = operation_client
        self._clear_projection()

    def observe_once(self, *, timeout_seconds: float | None = None) -> SharedOperationObservation:
        deadline = self._deadline(timeout_seconds)
        if self._version is None:
            return self._resync("initial", deadline)
        if not self._stream_id:
            # A legacy provider has returned no snapshot identity.  Its
            # context version is useful as a standalone projection, but it
            # cannot safely anchor incremental GET_CHANGES cursors.
            return self._resync("resynced", deadline)
        try:
            changes = self._client.changes(
                self._version, self._targets, stream_id=self._stream_id,
                timeout_seconds=self._remaining(deadline),
            )
        except TimeoutError:
            self._clear_projection()
            return SharedOperationObservation("timeout", self._version, self._stream_id, detail="changes_deadline_expired")
        except (OSError, ConnectionClosedError) as exc:
            self._clear_projection()
            return SharedOperationObservation("reconnect_required", None, "", detail=str(exc))
        except ValueError as exc:
            self._clear_projection()
            return SharedOperationObservation("protocol_error", self._version, self._stream_id, detail=str(exc))
        wire_bytes = len(changes.raw.encode("utf-8"))
        if self._expired(deadline):
            self._clear_projection()
            return SharedOperationObservation("timeout", self._version, self._stream_id, detail="changes_deadline_expired", wire_bytes=wire_bytes)
        if changes.kind == "ERROR":
            self._clear_projection()
            return SharedOperationObservation(
                "remote_error", self._version, self._stream_id,
                detail="changes_error_response", wire_bytes=wire_bytes,
            )
        if changes.kind != "CHANGES":
            self._clear_projection()
            return SharedOperationObservation(
                "protocol_error", self._version, self._stream_id,
                detail="changes_expected_response", wire_bytes=wire_bytes,
            )
        try:
            stream_id = changes.value("STREAM_ID")[0]
            current_version = changes.integer("CURRENT_VERSION")
            requires_resync = changes.boolean("RESYNC_REQUIRED")
            if not IDENTIFIER.fullmatch(stream_id) or current_version < 0:
                fail("changes stream identity or version is invalid")
        except ValueError as exc:
            self._clear_projection()
            return SharedOperationObservation(
                "protocol_error", self._version, self._stream_id, detail=str(exc), wire_bytes=wire_bytes,
            )
        if requires_resync or (self._stream_id and stream_id != self._stream_id):
            # A cursor/stream mismatch invalidates every cached target before
            # any replacement read.  A failed replacement is never published
            # as an old-but-current projection.
            self._clear_projection()
            return self._resync("resynced", deadline, wire_bytes)
        if current_version < self._version:
            self._clear_projection()
            return SharedOperationObservation(
                "protocol_error", None, "",
                detail="changes version moved backwards within one stream", wire_bytes=wire_bytes,
            )
        changed_ids: list[int] = []
        try:
            for values in changes.values("CHANGE"):
                if len(values) != 3:
                    fail("change entry is malformed")
                change_version, resource_id = int(values[0]), int(values[1])
                if change_version <= self._version or change_version > current_version or resource_id < 0:
                    fail("change entry version or resource is invalid")
                if resource_id not in changed_ids:
                    changed_ids.append(resource_id)
        except ValueError as exc:
            self._clear_projection()
            return SharedOperationObservation(
                "protocol_error", self._version, self._stream_id, detail=str(exc), wire_bytes=wire_bytes,
            )
        next_resources = dict(self._resources)
        for resource_id in changed_ids:
            try:
                snapshot = self._client.get_context((resource_id,), timeout_seconds=self._remaining(deadline))
            except TimeoutError:
                self._clear_projection()
                return SharedOperationObservation("timeout", self._version, self._stream_id, detail="target_read_deadline_expired")
            except (OSError, ConnectionClosedError) as exc:
                self._clear_projection()
                return SharedOperationObservation("reconnect_required", None, "", detail=str(exc))
            except ValueError as exc:
                self._clear_projection()
                return SharedOperationObservation(
                    "protocol_error", self._version, self._stream_id, detail=str(exc), wire_bytes=wire_bytes,
                )
            wire_bytes += len(snapshot.raw.encode("utf-8"))
            if self._expired(deadline):
                self._clear_projection()
                return SharedOperationObservation("timeout", self._version, self._stream_id, detail="target_read_deadline_expired", wire_bytes=wire_bytes)
            if snapshot.kind == "SNAPSHOT":
                try:
                    snapshot_stream_id = self._snapshot_stream_id(snapshot)
                    if snapshot.integer("VERSION") != current_version or snapshot_stream_id != stream_id:
                        self._clear_projection()
                        return self._resync("resynced", deadline, wire_bytes)
                except ValueError as exc:
                    self._clear_projection()
                    return SharedOperationObservation(
                        "protocol_error", self._version, self._stream_id, detail=str(exc), wire_bytes=wire_bytes,
                    )
                next_resources[resource_id] = snapshot
                continue
            if snapshot.kind == "ERROR" and snapshot.values("ERROR") == (("unknown_resource",),):
                next_resources.pop(resource_id, None)
                continue
            self._clear_projection()
            return SharedOperationObservation(
                "remote_error", self._version, self._stream_id,
                detail="target_read_error_response", wire_bytes=wire_bytes,
            )
        # Publish every changed target and cursor together.  A timeout,
        # protocol error, authorization error, or later target failure above
        # publishes no mixed intermediate projection and clears the stale
        # cursor before the caller can consume it.
        self._resources = next_resources
        self._version = current_version
        self._stream_id = stream_id
        return SharedOperationObservation(
            "changed" if changed_ids else "no_change", self._version, self._stream_id,
            tuple(changed_ids), wire_bytes=wire_bytes,
        )

    def _resync(
        self, outcome: str, deadline: float | None, wire_bytes: int = 0,
    ) -> SharedOperationObservation:
        try:
            snapshot = self._client.get_context(self._targets, timeout_seconds=self._remaining(deadline))
        except TimeoutError:
            self._clear_projection()
            return SharedOperationObservation("timeout", self._version, self._stream_id, detail="snapshot_deadline_expired")
        except (OSError, ConnectionClosedError) as exc:
            self._clear_projection()
            return SharedOperationObservation("reconnect_required", None, "", detail=str(exc))
        except ValueError as exc:
            self._clear_projection()
            return SharedOperationObservation("protocol_error", self._version, self._stream_id, detail=str(exc))
        wire_bytes += len(snapshot.raw.encode("utf-8"))
        if self._expired(deadline):
            self._clear_projection()
            return SharedOperationObservation("timeout", self._version, self._stream_id, detail="snapshot_deadline_expired", wire_bytes=wire_bytes)
        if snapshot.kind == "ERROR":
            self._clear_projection()
            return SharedOperationObservation(
                "remote_error", self._version, self._stream_id,
                detail="snapshot_error_response", wire_bytes=wire_bytes,
            )
        if snapshot.kind != "SNAPSHOT":
            self._clear_projection()
            return SharedOperationObservation(
                "protocol_error", self._version, self._stream_id,
                detail="snapshot_expected_response", wire_bytes=wire_bytes,
            )
        try:
            version = snapshot.integer("VERSION")
            if version < 0:
                fail("snapshot version is invalid")
            stream_id = self._snapshot_stream_id(snapshot)
            next_resources: dict[int, SharedOperationResponse] = {}
            for values in snapshot.values("RESOURCE"):
                if len(values) != 4:
                    fail("snapshot resource entry is malformed")
                resource_id = int(values[0])
                if resource_id < 0:
                    fail("snapshot resource id is invalid")
                next_resources[resource_id] = snapshot
        except ValueError as exc:
            self._clear_projection()
            return SharedOperationObservation(
                "protocol_error", self._version, self._stream_id, detail=str(exc), wire_bytes=wire_bytes,
            )
        self._resources = next_resources
        self._version = version
        self._stream_id = stream_id
        return SharedOperationObservation(
            outcome, self._version, self._stream_id, tuple(sorted(next_resources)),
            detail="" if stream_id else "snapshot_identity_unavailable", wire_bytes=wire_bytes,
        )

    @staticmethod
    def _snapshot_stream_id(snapshot: SharedOperationResponse) -> str:
        """Return an optional owner-bound snapshot stream identity.

        Older providers did not emit this field.  Callers explicitly degrade
        those snapshots to full resyncs instead of treating them as a proven
        base for a later incremental cursor.
        """
        values = snapshot.values("STREAM_ID")
        if not values:
            return ""
        if len(values) != 1 or len(values[0]) != 1 or not IDENTIFIER.fullmatch(values[0][0]):
            fail("snapshot stream identity is invalid")
        return values[0][0]

    def _clear_projection(self) -> None:
        self._version = None
        self._stream_id = ""
        self._resources = {}

    @staticmethod
    def _deadline(timeout_seconds: float | None) -> float | None:
        if timeout_seconds is None:
            return None
        if timeout_seconds < 0:
            fail("observation timeout cannot be negative")
        return time.monotonic() + timeout_seconds

    @staticmethod
    def _remaining(deadline: float | None) -> float | None:
        if deadline is None:
            return None
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("observation_deadline_expired")
        return remaining

    @staticmethod
    def _expired(deadline: float | None) -> bool:
        return deadline is not None and time.monotonic() >= deadline

def typed_argument(value: str) -> str:
    if "=" not in value or ":" not in value:
        fail("argument must be name=BOOLEAN:0|1, name=INTEGER:number, or name=STRING:text")
    name, encoded = value.split("=", 1)
    value_type, raw = encoded.split(":", 1)
    if not IDENTIFIER.fullmatch(name):
        fail("argument name is not an identifier")
    if value_type == "BOOLEAN":
        if raw in ("1", "true", "TRUE"):
            return SharedOperationArgument.boolean(name, True).wire_line()
        if raw in ("0", "false", "FALSE"):
            return SharedOperationArgument.boolean(name, False).wire_line()
        fail("BOOLEAN argument must be 0, 1, true, or false")
    if value_type == "INTEGER":
        try:
            parsed = int(raw)
        except ValueError as exc:
            raise ValueError("INTEGER argument is invalid") from exc
        return SharedOperationArgument.integer(name, parsed).wire_line()
    if value_type == "STRING":
        return SharedOperationArgument.string(name, raw).wire_line()
    fail("argument type must be BOOLEAN, INTEGER, or STRING")


def body_argument_spec(value: str, source: str) -> tuple[str, str]:
    if "=" not in value:
        fail(f"{source} must be name=path")
    name, location = value.split("=", 1)
    if not IDENTIFIER.fullmatch(name) or not location:
        fail(f"{source} name or path is invalid")
    return name, location


def replacement_file_argument(value: str) -> tuple[str, SharedOperationArgument]:
    """Read one typed batch argument without exposing its wire encoding."""

    name, location = body_argument_spec(value, "--arg-replacements-file")
    path = Path(location)
    if not path.is_file():
        fail("--arg-replacements-file is not a regular file")
    try:
        records = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError("--arg-replacements-file must be valid UTF-8 JSON") from exc
    if not isinstance(records, list):
        fail("--arg-replacements-file JSON must be an array")
    replacements: list[TextReplacement] = []
    for record in records:
        if not isinstance(record, dict) or set(record) != {"start", "end", "text"}:
            fail("each replacement must contain exactly start, end, and text")
        start = record["start"]
        end = record["end"]
        text = record["text"]
        if (
            not isinstance(start, int)
            or isinstance(start, bool)
            or not isinstance(end, int)
            or isinstance(end, bool)
            or not isinstance(text, str)
        ):
            fail("replacement start/end/text types are invalid")
        replacements.append(TextReplacement(start, end, text))
    return name, SharedOperationArgument.text_replacements(name, replacements)


def cli_action_arguments(args: argparse.Namespace) -> list[str]:
    arguments = [typed_argument(item) for item in (args.arg or [])]
    names = {line.split(" ", 2)[1] for line in arguments}
    for value in (args.arg_file or []):
        name, location = body_argument_spec(value, "--arg-file")
        if name in names:
            fail("action argument is repeated")
        path = Path(location)
        if not path.is_file():
            fail("--arg-file is not a regular file")
        arguments.append(SharedOperationArgument.string(name, path.read_text(encoding="utf-8")).wire_line())
        names.add(name)
    for value in (args.arg_replacements_file or []):
        name, argument = replacement_file_argument(value)
        if name in names:
            fail("action argument is repeated")
        arguments.append(argument.wire_line())
        names.add(name)
    stdin_names = args.arg_stdin or []
    if len(stdin_names) > 1:
        fail("only one --arg-stdin is supported")
    if stdin_names:
        name = stdin_names[0]
        if not IDENTIFIER.fullmatch(name):
            fail("--arg-stdin name is not an identifier")
        if name in names:
            fail("action argument is repeated")
        arguments.append(SharedOperationArgument.string(name, sys.stdin.read()).wire_line())
    return arguments


def request_payload(args: argparse.Namespace, descriptor: dict[str, object]) -> str:
    header = [f"PROTOCOL {PROTOCOL}", f"AUTH {descriptor['capability']}"]
    if args.command == "get" or args.command == "context-summary":
        targets = args.target or []
        header.append(f"GET_CONTEXT {len(targets)}")
        header.extend(f"ID {resource_id}" for resource_id in targets)
        return "\n".join(header)
    generated_read = args.command.removeprefix("generated-")
    if generated_read in GENERATED_READ_HELP:
        operation = generated_read.upper()
        target = getattr(args, "target", None)
        command = f"GET_GENERATED_UI_{operation}"
        if target is not None:
            if not GENERATED_TARGET_TOKEN.fullmatch(target):
                fail("generated UI target must be a bounded ASCII token from generated-targets")
            command = f"GET_GENERATED_UI_TARGET_{operation} {target}"
        if generated_read == "fields":
            if args.instance:
                if not IDENTIFIER.fullmatch(args.instance):
                    fail("instance key is not a protocol identifier")
                command += f" INSTANCE {args.instance}"
            elif args.owner >= 0:
                command += f" OWNER {args.owner}"
        elif generated_read == "candidate":
            if args.token <= 0:
                fail("candidate token must be positive")
            command += f" {args.token}"
        header.append(command)
        return "\n".join(header)
    if args.command == "tree-selection":
        header.append("GET_TREE_SELECTION")
        return "\n".join(header)
    if args.command == "tree-select":
        if args.selection_version < 0:
            fail("selection version cannot be negative")
        key = args.key if args.key else "-"
        if key != "-":
            import re as _re
            if not _re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]{0,63}", key):
                fail("selection key is not a protocol identifier")
        header.append(f"UPDATE_TREE_SELECTION {args.selection_version} {args.selection_command} {key}")
        return "\n".join(header)
    if args.command == "generated-submit":
        if args.structure_version < 0:
            fail("structure version cannot be negative")
        try:
            with open(args.payload_file, "r", encoding="utf-8") as handle:
                candidate = handle.read()
        except OSError as exc:
            fail(f"cannot read candidate payload: {exc}")
        if not candidate:
            fail("candidate payload is empty")
        header.append(f"SUBMIT_GENERATED_UI {args.structure_version}")
        header.append(candidate)
        return "\n".join(header)
    if args.command == "changes":
        targets = args.target or []
        if args.stream_id:
            if not IDENTIFIER.fullmatch(args.stream_id):
                fail("stream id is not an identifier")
            header.append(f"GET_CHANGES {args.since_version} {args.stream_id} {len(targets)}")
        else:
            header.append(f"GET_CHANGES {args.since_version} {len(targets)}")
        header.extend(f"ID {resource_id}" for resource_id in targets)
        return "\n".join(header)
    if args.command == "window-interaction":
        command = "GET_WINDOW_INTERACTION"
        if args.target is not None:
            if not IDENTIFIER.fullmatch(args.target):
                fail("window target is not an identifier")
            command = f"GET_WINDOW_INTERACTION {args.target}"
        header.append(command)
        return "\n".join(header)
    if args.command == "window-progress":
        command = "GET_WINDOW_PROGRESS"
        if args.target is not None:
            if not IDENTIFIER.fullmatch(args.target):
                fail("window target is not an identifier")
            command = f"GET_WINDOW_PROGRESS {args.target}"
        header.append(command)
        return "\n".join(header)
    if args.command == "window-targets":
        header.append("GET_WINDOW_TARGETS")
        return "\n".join(header)
    if args.command == "generated-targets":
        header.append("GET_GENERATED_UI_TARGETS")
        return "\n".join(header)
    if args.command == "window-context":
        if not IDENTIFIER.fullmatch(args.target):
            fail("window target is not an identifier")
        header.append(f"GET_WINDOW_CONTEXT {args.target}")
        return "\n".join(header)
    if args.command == "read-range":
        if args.resource_id < 0 or args.start < 0 or args.end < args.start or args.expected_version < 0:
            fail("range resource, offsets, and expected version must be non-negative with end >= start")
        if args.end - args.start > 64 * 1024:
            fail("range exceeds the 64 KiB protocol bound")
        header.append(
            f"READ_RANGE {args.resource_id} {args.start} {args.end} {args.expected_version}"
        )
        return "\n".join(header)
    if args.command == "snapshot-acquire":
        header.append(
            snapshot_acquire_command(
                descriptor, args.resource_id, request_id=args.request_id,
                resource_instance_id=args.resource_instance,
                expected_version=args.expected_version, ttl_ms=args.ttl_ms,
                endpoint_instance=args.endpoint_instance,
                bind_generation=args.bind_generation,
            )
        )
        return "\n".join(header)
    if args.command == "snapshot-read":
        header.append(snapshot_read_command(args.token, args.start, args.end))
        return "\n".join(header)
    if args.command == "snapshot-release":
        header.append(snapshot_release_command(args.token))
        return "\n".join(header)
    if args.command == "invoke":
        if not IDENTIFIER.fullmatch(args.action):
            fail("action name is not an identifier")
        targets = args.target or []
        action_arguments = cli_action_arguments(args)
        header.append(f"INVOKE {args.expected_version} {args.action} {len(targets)} {len(action_arguments)}")
        header.extend(f"ID {resource_id}" for resource_id in targets)
        header.extend(action_arguments)
        return "\n".join(header)
    fail("unsupported command")


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description="generic CJGUI shared-operation v2 client")
    result.add_argument("descriptor", type=Path)
    result.add_argument("--fragment-bytes", type=int, default=0)
    result.add_argument("--json", action="store_true", help="emit a structured response without consumer-specific parsing")
    commands = result.add_subparsers(dest="command", required=True)
    commands.add_parser("describe", help="print the issued descriptor without interpreting consumer actions")
    summary = commands.add_parser(
        "context-summary",
        help="read a short page overview from GET_CONTEXT without dumping the full authorization scope list")
    summary.add_argument("--target", type=int, action="append")
    get = commands.add_parser("get", help="read all authorized resources or an explicit target set")
    get.add_argument("--target", type=int, action="append")
    changes = commands.add_parser("changes", help="read bounded authorized changes after a context version; reuse STREAM_ID from the prior response")
    changes.add_argument("since_version", type=int)
    changes.add_argument("--stream-id", default="")
    changes.add_argument("--target", type=int, action="append")
    commands.add_parser(
        "window-interaction",
        help="read separately authorized compact window focus, selection, and layer facts",
    ).add_argument("target", nargs="?", help="exact window target; omit for legacy single-window reads")
    window_progress = commands.add_parser(
        "window-progress",
        help="read compact lifecycle/frame progress, optionally for one exact window target",
    )
    window_progress.add_argument("target", nargs="?", help="exact window target; omit for legacy single-window reads")
    commands.add_parser("window-targets", help="enumerate currently live opaque window targets")
    ui_structure = commands.add_parser(
        "ui-structure", help="read the accepted window scene as lossless v1 JSON")
    ui_structure.add_argument(
        "--legacy", action="store_true",
        help="explicitly request the old ambiguous pipe-row dump; no automatic fallback")
    commands.add_parser(
        "generated-targets",
        help="enumerate targeted generated-UI region/binding tokens (GET_GENERATED_UI_TARGETS); "
             "distinct from window tokens and business owner ids - read each with explicit --target")
    window_context = commands.add_parser("window-context", help="read one exact live window projection")
    window_context.add_argument("target")
    read_range = commands.add_parser("read-range", help="read one authorized UTF-8 byte range at an exact document version")
    read_range.add_argument("resource_id", type=int)
    read_range.add_argument("start", type=int)
    read_range.add_argument("end", type=int)
    read_range.add_argument("expected_version", type=int)
    collection_index = commands.add_parser(
        "collection-index",
        help="page one declared collection catalog through READ_RANGE: stable keys, names, the acting "
             "owner of each row, and which rows have no materialized window node",
        description="Page one declared collection catalog through READ_RANGE without selecting, "
                    "editing or scrolling anything. context-summary collection_indexes supplies the "
                    "resource id, declared version and the read_catalog / read_first_segment hints. "
                    "For a virtualized list, WINDOW_COLLECTION links by matching the catalog's "
                    "COLLECTION name to the window collection semantic id. A separately published "
                    "windowTarget (with entity, region, or materialization when declared) appears as "
                    "collection_indexes[].window_location; when GET_WINDOW_CONTEXT is available, "
                    "the summary gives an exact window-context command without requiring "
                    "GET_WINDOW_TARGETS. Missing identity is never inferred from a name, and the "
                    "direct read still follows its own available/unknown/unavailable permission "
                    "state. Serving a catalog requires the "
                    "app to scope READ_RANGE to this resource AND call "
                    "connection.enableRangeReads(provider) before start/attach: with only one of the "
                    "two the whole authorization is judged unsafe and the app publishes no "
                    "descriptor at all. The --max-bytes budget counts catalog content bytes and is "
                    "enforced before each READ_RANGE is issued: served bytes never exceed it, and a "
                    "read that stops with content left is outcome limited with has_more and a "
                    "continuable next_read, never complete. The catalog version covers every "
                    "serialized fact (rows, names, order, materialized interval, selection, focus), "
                    "not just the business revision: scrolling or filtering that changes the bytes "
                    "issues a new catalog version, and continuing at an older version is a named "
                    "version_conflict with re-discovery from offset 0. The catalog version is not the "
                    "business expected_version used by invoke; actions keep the owner version from "
                    "the public context.")
    collection_index.add_argument("resource_id", type=int)
    collection_index.add_argument("--version", type=int, default=None,
                                  help="pin an exact declared version; omit to read the current one")
    collection_index.add_argument("--segment-bytes", type=int, default=4096)
    collection_index.add_argument("--max-bytes", type=int, default=262144)
    collection_index.add_argument("--raw-text", action="store_true",
                                  help="also include the reassembled catalog text")
    snapshot_acquire = commands.add_parser(
        "snapshot-acquire",
        help="acquire one fixed-snapshot lease at an exact frozen version",
    )
    snapshot_acquire.add_argument("resource_id", type=int)
    snapshot_acquire.add_argument("--request-id", help="replay identity; the same id and arguments return the SAME lease")
    snapshot_acquire.add_argument("--resource-instance", help="pin the instance id returned by an earlier acquire")
    snapshot_acquire.add_argument("--expected-version", type=int, help="expected version; omit for ANY")
    snapshot_acquire.add_argument("--ttl-ms", type=int, default=0, help="lease ttl in ms; 0 selects the endpoint default")
    snapshot_acquire.add_argument("--endpoint-instance", help="override the descriptor endpoint instance (stale-caller probe)")
    snapshot_acquire.add_argument("--bind-generation", type=int, help="override the descriptor bind generation (stale-caller probe)")
    snapshot_read = commands.add_parser("snapshot-read", help="read one bounded byte range of a fixed-snapshot lease")
    snapshot_read.add_argument("token")
    snapshot_read.add_argument("start", type=int)
    snapshot_read.add_argument("end", type=int)
    snapshot_release = commands.add_parser("snapshot-release", help="release one lease explicitly; releasing twice is idempotent")
    snapshot_release.add_argument("token")
    for operation, description in GENERATED_READ_HELP.items():
        read = commands.add_parser(f"generated-{operation}", help=description)
        read.add_argument("--target", help="exact region/binding token from generated-targets; "
                                          "omit for a legacy generated-UI connection")
        if operation == "candidate":
            read.add_argument("--token", type=int, required=True,
                              help="the attempt token reported by the submission")
        elif operation == "fields":
            read.add_argument("--instance", default="", help="read the form of one declared instance")
            read.add_argument("--owner", type=int, default=-1, help="read one numeric business owner")
    commands.add_parser("tree-selection",
                        help="read the shared tree/collection selection snapshot (keys/focus/anchor/versions)")
    tree_select = commands.add_parser("tree-select",
                                      help="update the shared selection through the same handler the window uses")
    tree_select.add_argument("--selection-version", type=int, required=True)
    tree_select.add_argument("--selection-command", dest="selection_command", required=True,
                             choices=["replace", "toggle", "range", "select-all", "clear", "expand", "collapse"])
    tree_select.add_argument("--key", default="-")
    generated_submit = commands.add_parser("generated-submit",
                                           help="submit a generated-UI structure candidate (structure CAS)")
    generated_submit.add_argument("--structure-version", type=int, required=True,
                                  help="structure version the candidate was built against")
    generated_submit.add_argument("--payload-file", required=True,
                                  help="file holding the candidate payload lines")
    invoke = commands.add_parser("invoke", help="invoke a dynamically named action")
    invoke.add_argument("expected_version", type=int)
    invoke.add_argument("action")
    # An action's declared target_count may be 0..0 (for example a collection
    # select keyed by an argument); requiring --target would make those publicly
    # declared actions unreachable.
    invoke.add_argument("--target", type=int, action="append", default=[])
    invoke.add_argument("--arg", action="append", metavar="NAME=TYPE:VALUE",
                        help="one named BOOLEAN, INTEGER, or STRING argument")
    invoke.add_argument("--arg-file", action="append", metavar="NAME=PATH", help="read one UTF-8 STRING argument from a file")
    invoke.add_argument("--arg-replacements-file", action="append", metavar="NAME=PATH", help="read one JSON TEXT_REPLACEMENTS argument from a UTF-8 file")
    invoke.add_argument("--arg-stdin", action="append", metavar="NAME", help="read one UTF-8 STRING argument from standard input")
    wait_window = commands.add_parser("wait-window", help="bounded, read-only wait for one observed window progress milestone")
    wait_window.add_argument("session_identity")
    wait_window.add_argument("scene_version", type=int)
    wait_window.add_argument("--target", help="exact window target for a multi-window progress read")
    wait_window.add_argument("--phase", choices=("accepted", "submitted", "overlay"), default="overlay")
    wait_window.add_argument("--timeout-ms", type=int, default=2_000)
    wait_window.add_argument("--poll-ms", type=int, default=100)
    observe = commands.add_parser("observe", help="run bounded changes plus targeted rereads; resync is explicit")
    observe.add_argument("--target", type=int, action="append")
    observe.add_argument("--turns", type=int, default=2, help="observation turns including initial snapshot")
    observe.add_argument("--interval-ms", type=int, default=100)
    observe.add_argument("--timeout-ms", type=int, default=2_000)
    return result


def _hex_text(raw: str) -> str | None:
    """Decode a protocol UTF-8 hex value; "-" is the reserved empty value."""
    if raw == "-":
        return ""
    try:
        return bytes.fromhex(raw).decode("utf-8")
    except (ValueError, UnicodeError):
        return None


def _refusal_class(reason: str | None) -> tuple[str, str, list[str]]:
    """Name what a refusal means and where the caller can read next."""
    if reason is None:
        return ("other", "the app refused without a named reason", ["get"])
    if reason.startswith("unauthorized_") or reason == "authorization_revoked":
        return ("unauthorized",
                "this caller is not granted the action or resource; the app may still implement it",
                ["get (AUTH_SCOPES / AUTH_SCOPE_RESOURCE_ID rows)", "generated-capabilities"])
    if reason.startswith("unknown_") or reason in ("ambiguous_target", "endpoint_replaced"):
        return ("unknown_or_retired",
                "the requested identity is not registered or no longer live; re-read current identities",
                ["get", "window-targets", "generated-capabilities"])
    if reason.endswith("_unavailable"):
        return ("capability_unavailable",
                "the app has not wired this capability for the current state; it is not an empty result",
                ["generated-capabilities", "get"])
    if reason.endswith("_too_large") or reason.endswith("_capacity") or reason == "snapshot_over_budget":
        return ("capacity",
                "the response exceeded a bounded frame; narrow the request instead of assuming no content",
                ["read-range", "window-context --target <id>", "get"])
    if reason.startswith("invalid_"):
        return ("invalid_request",
                "the request shape or argument was rejected; read the declared parameters",
                ["get (ACTION / PARAMETER rows)"])
    if reason in ("server_busy", "request_cancelled"):
        return ("transient", "the app was busy or the request was cancelled; retry after a fresh read",
                ["get"])
    return ("other", f"named refusal {reason}", ["get", "generated-capabilities"])


COLLECTION_INDEX_ENCODING = "CJGUI_COLLECTION_INDEX/1"


def _first_value(response: "SharedOperationResponse", name: str) -> str | None:
    """One scalar entry value; `values()` yields rows, not the value itself."""
    rows = response.values(name)
    return rows[0][0] if rows and rows[0] else None


def collection_index_unescape(value: str) -> str:
    """Reverse the catalog's per-byte percent escaping in one pass, never twice."""
    out = bytearray()
    index = 0
    while index < len(value):
        char = value[index]
        if char != "%":
            out.extend(char.encode("utf-8"))
            index += 1
            continue
        code = value[index + 1:index + 3]
        if len(code) != 2 or any(digit not in "0123456789ABCDEFabcdef" for digit in code):
            raise ValueError(f"unknown catalog escape %{code}")
        out.append(int(code, 16))
        index += 3
    try:
        return out.decode("utf-8")
    except UnicodeError as exc:
        raise ValueError("catalog escapes are not valid UTF-8") from exc


def parse_collection_index(text: str) -> dict[str, object]:
    """Decode one application-declared collection catalog page.

    The catalog is the logical collection the app publishes (whole or filtered),
    not the materialized screen interval: `rows` may name objects no window node
    exists for. A malformed page is named, never silently read as a shorter list.
    """
    result: dict[str, object] = {
        "encoding": None, "collection": None, "total_count": None, "visible_count": None,
        "materialized_start": None, "materialized_end": None, "selected_keys": [],
        "focused_key": None, "version": None, "row_count": None, "rows": [],
        "complete": False, "reason": "malformed_index_text",
    }
    lines = text.split("\n")
    if not lines or lines[0] != COLLECTION_INDEX_ENCODING:
        result["reason"] = "unknown_index_encoding"
        return result
    result["encoding"] = lines[0]
    if lines[-1] != "END":
        result["reason"] = "missing_index_end"
        return result
    integers = {"TOTAL": "total_count", "VISIBLE": "visible_count", "VERSION": "version",
                "ROWS": "row_count"}
    rows: list[dict[str, object]] = []
    selected: list[str] = []
    try:
        for line in lines[1:-1]:
            if line.startswith("ROW "):
                fields = line.split("\t")
                if len(fields) != 4 or not fields[0].startswith("ROW "):
                    raise ValueError("row does not carry exactly four fields")
                position = fields[0][4:]
                if not position.isdigit():
                    raise ValueError("row position is not an integer")
                rows.append({"index": int(position), "key": collection_index_unescape(fields[1]),
                             "association": collection_index_unescape(fields[2]),
                             "name": collection_index_unescape(fields[3])})
                continue
            head, _, tail = line.partition(" ")
            if head == "MATERIALIZED":
                parts = tail.split(" ")
                if len(parts) != 2 or not all(part.isdigit() for part in parts):
                    raise ValueError("materialized interval is not two integers")
                result["materialized_start"] = int(parts[0])
                result["materialized_end"] = int(parts[1])
            elif head == "SELECTED":
                selected.append(collection_index_unescape(tail))
            elif head == "FOCUS":
                result["focused_key"] = collection_index_unescape(tail)
            elif head == "COLLECTION":
                result["collection"] = collection_index_unescape(tail)
            elif head in integers:
                if not tail.isdigit():
                    raise ValueError(f"{head} is not an integer")
                result[integers[head]] = int(tail)
            else:
                raise ValueError(f"unknown catalog line {head}")
    except ValueError as exc:
        result["reason"] = "malformed_index_text"
        result["detail"] = str(exc)
        return result
    result["rows"] = rows
    result["selected_keys"] = selected
    if result["row_count"] != len(rows):
        result["reason"] = "index_row_count_mismatch"
        return result
    result["complete"] = True
    result["reason"] = "available"
    return result


def collection_index_offscreen(index: Mapping[str, object]) -> dict[str, object]:
    """Name which published rows have no materialized window node yet."""
    start = index.get("materialized_start")
    end = index.get("materialized_end")
    rows = index.get("rows") or []
    if not isinstance(start, int) or not isinstance(end, int):
        return {"known": False, "count": None, "keys": []}
    outside = [row for row in rows
               if isinstance(row, Mapping) and isinstance(row.get("index"), int)
               and (row["index"] < start or row["index"] >= end)]
    return {"known": True, "count": len(outside),
            "keys": [row["key"] for row in outside]}


def _resource_fields(entries: list) -> dict[str, dict[str, str]]:
    """Group declared FIELD rows by resource id, decoding STRING values."""
    fields: dict[str, dict[str, str]] = {}
    for entry in entries:
        if entry.get("name") != "FIELD":
            continue
        vals = entry.get("values") or []
        if len(vals) < 4:
            continue
        bucket = fields.setdefault(vals[0], {})
        if vals[2] == "STRING" and len(vals) >= 5:
            decoded = _hex_text(vals[4])
            if decoded is not None:
                bucket[vals[1]] = decoded
        elif vals[2] in ("INTEGER", "BOOLEAN"):
            bucket[vals[1]] = vals[3]
    return fields


def collection_index_declaration(client: "SharedOperationClient", resource_id: int, *,
                                 timeout_seconds: float | None = None) -> dict[str, object]:
    """Read one resource's declared fields through the ordinary GET_CONTEXT."""
    context = client.get_context(timeout_seconds=timeout_seconds)
    if context.kind == "ERROR":
        reason = _first_value(context, "ERROR")
        return {"available": False, "reason": reason or "context_refused",
                "refusal_class": _refusal_class(reason)[0]}
    entries = context.as_json().get("entries", [])
    declared_ids = set()
    for entry in entries:
        vals = entry.get("values") or []
        if entry.get("name") == "RESOURCE" and len(vals) >= 3:
            declared_ids.add(vals[0])
    fields = _resource_fields(entries).get(str(resource_id), {})
    if not fields:
        # A declared resource without catalog fields (the project owner RESOURCE)
        # is known but not a catalog; only an undeclared id is unknown.
        if str(resource_id) in declared_ids:
            return {"available": False, "reason": "not_a_collection_index",
                    "refusal_class": "unknown_or_retired", "fields": fields,
                    "next_read": "context-summary"}
        return {"available": False, "reason": "unknown_collection_resource",
                "refusal_class": "unknown_or_retired", "next_read": "context-summary"}
    if fields.get("encoding") != COLLECTION_INDEX_ENCODING:
        return {"available": False, "reason": "not_a_collection_index",
                "refusal_class": "unknown_or_retired", "fields": fields,
                "next_read": "context-summary"}
    return {"available": True, "reason": "available", "fields": fields}


def read_collection_index(
    client: "SharedOperationClient", resource_id: int, *, version: int | None = None,
    segment_bytes: int = 4096, max_bytes: int = 262144,
    timeout_seconds: float | None = None,
) -> dict[str, object]:
    """Page one catalog through the ordinary authorized READ_RANGE entry.

    Reads never select, edit or scroll: the only requests issued are GET_CONTEXT
    (the public declaration of version and byte length) and READ_RANGE. The byte
    budget is applied before each request is issued, so the served catalog bytes
    never exceed max_bytes; a read that stops with content left is outcome
    "limited" with has_more and a continuable next_read, never "complete". A
    version that moves mid-paging is a named invalidation with the partial text
    kept separate, not a silently stitched mixture of two versions.
    """
    if resource_id < 0:
        fail("catalog resource id must be non-negative")
    if segment_bytes <= 0 or segment_bytes > 64 * 1024:
        fail("segment bytes must be within 1..65536")
    if max_bytes <= 0:
        fail("max bytes must be positive")
    outcome: dict[str, object] = {
        "resource_id": resource_id, "version": version, "segments": 0, "bytes_read": 0,
        "byte_length": None, "has_more": False, "next_read": None, "outcome": "refused",
        "reason": "not_read", "text": "", "index": None, "offscreen": None,
    }
    declaration = collection_index_declaration(client, resource_id, timeout_seconds=timeout_seconds)
    if not declaration["available"]:
        outcome["reason"] = declaration["reason"]
        outcome["refusal_class"] = declaration.get("refusal_class")
        outcome["next_read"] = declaration.get("next_read")
        return outcome
    fields = declaration["fields"]
    outcome["declaration"] = fields
    try:
        byte_length = int(fields["indexBytes"])
        declared_version = int(fields["version"])
    except (KeyError, ValueError):
        outcome["reason"] = "index_declaration_incomplete"
        outcome["refusal_class"] = "other"
        return outcome
    if byte_length < 0:
        outcome["reason"] = "index_declaration_incomplete"
        outcome["refusal_class"] = "other"
        return outcome
    outcome["byte_length"] = byte_length
    outcome["declared_version"] = declared_version
    if version is None:
        version = declared_version
        outcome["version"] = version
        outcome["version_source"] = "get-context FIELD version"
    cursor = 0
    chunks: list[str] = []
    while cursor < byte_length:
        if cursor >= max_bytes:
            outcome["outcome"] = "limited"
            outcome["reason"] = "byte_budget_limited"
            outcome["has_more"] = True
            outcome["next_read"] = f"read-range {resource_id} {cursor} {min(cursor + segment_bytes, byte_length)} {version}"
            outcome["text"] = "".join(chunks)
            outcome["detail"] = ("the byte budget stopped this read before the next request was issued; "
                                 "the catalog is longer than the bytes served. Continue at next_read or "
                                 "raise --max-bytes.")
            return outcome
        end = min(cursor + segment_bytes, byte_length, max_bytes)
        response = client.request(
            "\n".join([f"PROTOCOL {PROTOCOL}", f"AUTH {client.descriptor['capability']}",
                       f"READ_RANGE {resource_id} {cursor} {end} {version}"]),
            timeout_seconds=timeout_seconds)
        if response.kind != "RANGE":
            reason = _first_value(response, "ERROR")
            outcome["reason"] = reason or "unexpected_response_kind"
            outcome["refusal_class"] = _refusal_class(reason)[0]
            outcome["text"] = "".join(chunks)
            return outcome
        if not response.boolean("AVAILABLE"):
            reason = _first_value(response, "REASON") or "unknown"
            outcome["reason"] = reason
            outcome["refusal_class"] = _refusal_class(reason)[0]
            outcome["conflict"] = response.boolean("CONFLICT")
            outcome["current_version"] = _first_value(response, "VERSION")
            outcome["text"] = "".join(chunks)
            outcome["next_read"] = f"collection-index {resource_id}"
            if response.boolean("CONFLICT"):
                outcome["outcome"] = "version_conflict"
                outcome["detail"] = ("the catalog version moved; the partial text is one older version "
                                     "and must not be mixed with a newer page. Re-read the catalog from "
                                     "offset 0 at the current version named in current_version.")
            return outcome
        echoed = response.values("RANGE")
        served_values = echoed[0] if echoed else ()
        if len(served_values) != 2 or not all(part.isdigit() for part in served_values):
            outcome["reason"] = "invalid_range_echo"
            outcome["refusal_class"] = "other"
            return outcome
        actual_start, actual_end = int(served_values[0]), int(served_values[1])
        if (actual_start, actual_end) != (cursor, end):
            outcome["reason"] = "range_interval_mismatch"
            outcome["refusal_class"] = "other"
            outcome["detail"] = f"requested [{cursor},{end}) but the app served [{actual_start},{actual_end})"
            return outcome
        if _first_value(response, "RESOURCE") != str(resource_id):
            outcome["reason"] = "range_resource_mismatch"
            outcome["refusal_class"] = "other"
            return outcome
        if _first_value(response, "VERSION") != str(version):
            outcome["reason"] = "version_changed_during_paging"
            outcome["outcome"] = "version_conflict"
            outcome["text"] = "".join(chunks)
            return outcome
        content = response.text("CONTENT_UTF8_HEX")
        if len(content.encode("utf-8")) != end - cursor:
            outcome["reason"] = "range_content_length_mismatch"
            outcome["refusal_class"] = "other"
            return outcome
        chunks.append(content)
        cursor = end
        outcome["segments"] = int(outcome["segments"]) + 1
        outcome["bytes_read"] = cursor
    text = "".join(chunks)
    outcome["text"] = text
    outcome["has_more"] = cursor < byte_length
    index = parse_collection_index(text)
    outcome["index"] = index
    outcome["offscreen"] = collection_index_offscreen(index)
    if not index["complete"]:
        outcome["outcome"] = "malformed"
        outcome["reason"] = str(index["reason"])
        return outcome
    if index["version"] != version:
        outcome["outcome"] = "version_conflict"
        outcome["reason"] = "index_version_mismatch"
        outcome["detail"] = (f"the catalog text declares version {index['version']} but the read was "
                             f"pinned to {version}; the pages do not describe one projection")
        return outcome
    outcome["outcome"] = "complete"
    outcome["reason"] = "available"
    return outcome


_SUMMARY_FIELD_VALUE_LIMIT = 32
_SUMMARY_VALUE_PREVIEW = 160


def parse_generated_ui_targets(response: SharedOperationResponse) -> dict[str, object]:
    """Structured view of a GENERATED_UI_TARGETS reply (or its named refusal).

    Each TARGET row is one targeted generated-UI entry: an opaque token plus
    window/region/version facts the endpoint actually published. Region and
    binding tokens are NOT window tokens and NOT business owner ids; explicit
    --target reads consume exactly one of them.
    """
    if response.kind == "ERROR":
        reason_values = list((response.value("ERROR") or (None,))[0:1])
        reason = reason_values[0] if reason_values and reason_values[0] else None
        refusal_class, meaning, next_reads = _refusal_class(reason)
        return {"kind": "ERROR", "reason": reason, "refusal_class": refusal_class,
                "refusal_meaning": meaning, "next_reads": next_reads, "targets": []}
    if response.kind != "GENERATED_UI_TARGETS":
        return {"kind": response.kind, "reason": "unexpected_response_kind",
                "targets": []}
    targets = []
    for entry in response.as_json().get("entries", []):
        if entry.get("name") != "TARGET":
            continue
        vals = entry.get("values") or []
        if not vals:
            continue
        item = {"target": vals[0], "label": vals[1] if len(vals) > 1 else None,
                "window": None, "region": None, "binding": None, "version": None}
        for part in vals[2:]:
            if part.startswith("window="):
                item["window"] = part[7:]
            elif part.startswith("region="):
                item["region"] = part[7:]
            elif part.startswith("binding="):
                item["binding"] = part[8:]
            elif part.startswith("version="):
                try:
                    item["version"] = int(part[8:])
                except ValueError:
                    pass
        targets.append(item)
    return {"kind": "GENERATED_UI_TARGETS", "targets": targets,
            "count": len(targets)}


def summarize_context(response: SharedOperationResponse) -> dict[str, object]:
    """A short, discovery-oriented digest of GET_CONTEXT.

    The full response repeats one authorized resource id per granted scope
    (thousands of rows on a 200-record list). The digest keeps the facts a
    consumer needs to start: version, resources, actions/arguments, selected
    collection and window identity; detail stays available through `get`.
    A refused request keeps its named reason instead of looking like an empty
    page, and every bounded or partial projection is labelled as such.
    """
    entries = response.as_json().get("entries", [])

    def first(name: str) -> dict[str, object] | None:
        for entry in entries:
            if entry.get("name") == name:
                return entry
        return None

    def values(name: str) -> list[str]:
        entry = first(name)
        return list(entry.get("values") or []) if entry else []

    def rows(name: str) -> list[list[str]]:
        return [list(entry.get("values") or []) for entry in entries if entry.get("name") == name]

    def text(name: str) -> str | None:
        entry = first(name)
        return entry.get("text") if entry and isinstance(entry.get("text"), str) else None

    if response.kind == "ERROR":
        reason_values = values("ERROR")
        reason = reason_values[0] if reason_values else None
        refusal_class, meaning, next_reads = _refusal_class(reason)
        return {
            "kind": "ERROR",
            "content_state": "refused",
            "error": {"name": reason, "values": reason_values},
            "refusal_class": refusal_class,
            "refusal_meaning": meaning,
            "next_reads": next_reads,
            "detail": ("request refused; no context content was returned. This is not an empty page: "
                       "read the named reason and the suggested entries before concluding anything "
                       "about resources, actions or window state"),
        }

    actions: list[dict[str, object]] = []
    parameters: dict[str, list[dict[str, object]]] = {}
    for vals in rows("PARAMETER"):
        if len(vals) >= 4:
            parameters.setdefault(vals[0], []).append(
                {"name": vals[1], "type": vals[2], "required": vals[3]})
    display = {}
    for entry in entries:
        if entry.get("name") == "ACTION_DISPLAY_NAME_UTF8_HEX":
            vals = entry.get("values") or []
            if vals:
                label = entry.get("text")
                if not isinstance(label, str) and len(vals) >= 3:
                    label = _hex_text(vals[2])
                display[vals[0]] = label
    for vals in rows("ACTION"):
        if len(vals) >= 6:
            name = vals[0]
            actions.append({"name": name, "display": display.get(name),
                            "parameters": parameters.get(name, []),
                            "target_count": {"min": vals[4], "max": vals[5]}})
    resources = []
    resource_type = text("RESOURCE_TYPE_UTF8_HEX")
    for vals in rows("RESOURCE"):
        if len(vals) >= 3:
            resources.append({"id": vals[0], "name": _hex_text(vals[2]), "type": resource_type})

    declared_fields = _resource_fields(entries)
    collection_indexes: list[dict[str, object]] = []
    for resource in resources:
        fields = declared_fields.get(str(resource["id"]), {})
        if fields.get("encoding") != COLLECTION_INDEX_ENCODING:
            continue
        resource["fields"] = fields

        def number(key: str) -> int | None:
            try:
                return int(fields[key])
            except (KeyError, ValueError):
                return None

        index_bytes = number("indexBytes")
        index_version = number("version")
        first_segment = min(index_bytes, 4096) if index_bytes is not None else None
        collection_indexes.append({
            "resource_id": resource["id"],
            "name": resource["name"],
            "collection": fields.get("collection"),
            "encoding": COLLECTION_INDEX_ENCODING,
            "total_count": number("total"),
            "visible_count": number("visible"),
            "materialized_start": number("materializedStart"),
            "materialized_end": number("materializedEnd"),
            "selected_key": fields.get("selectedKey"),
            "version": index_version,
            "index_bytes": index_bytes,
            "scope": ("the app's whole or filtered logical collection, not the current screen "
                      "interval; catalog rows alone do not prove window-node materialization"),
            "window_location": ({
                "target": fields.get("windowTarget"),
                "entity": fields.get("entity"),
                "region": fields.get("region"),
                "materialization": fields.get("materialization"),
                "window_context_state": None,
                "read_window_context": None,
            } if any(fields.get(key) for key in
                     ("windowTarget", "entity", "region", "materialization")) else None),
            "read_catalog": f"collection-index {resource['id']}",
            "read_first_segment": (f"read-range {resource['id']} 0 {first_segment} {index_version}"
                                   if first_segment is not None and index_version is not None else None),
        })
    catalogs_by_name: dict[str, list[dict[str, object]]] = {}
    for item in collection_indexes:
        catalogs_by_name.setdefault(str(item["collection"]), []).append(item)

    collections = []
    limited_return: list[str] = []
    for vals in rows("WINDOW_COLLECTION"):
        if len(vals) < 6:
            continue
        total, start, end = vals[1], vals[2], vals[3]
        partial = False
        try:
            partial = int(end) - int(start) < int(total)
        except ValueError:
            partial = True
        candidates = catalogs_by_name.get(vals[0], [])
        # Two catalogs may declare the same collection name (one per window or
        # per project). Picking the last declared one would silently answer for
        # the wrong collection, so an ambiguous name resolves to no catalog.
        catalog = candidates[0] if len(candidates) == 1 else None
        collections.append({"id": vals[0], "total_count": total,
                            "materialized_start": start, "materialized_end": end,
                            "selected_key": vals[4], "focused_key": vals[5],
                            "materialized_range_only": partial,
                            "catalog_resource_id": catalog["resource_id"] if catalog else None,
                            "catalog_resource_ids": [item["resource_id"] for item in candidates]})
        if len(candidates) > 1:
            ids = " ".join(str(item["resource_id"]) for item in candidates)
            limited_return.append(
                f"collection {vals[0]}: {len(candidates)} catalogs declare this same collection name "
                f"(resources {ids}); none is chosen for you, read the intended one by resource id")
        if partial:
            if catalog is not None:
                limited_return.append(
                    f"collection {vals[0]}: only rows {start}..{end} of {total} are materialized; "
                    f"the full logical catalog is readable through resource {catalog['resource_id']} "
                    f"({catalog['read_catalog']})")
            else:
                limited_return.append(f"collection {vals[0]}: only rows {start}..{end} of {total} are materialized")
    if len(collections) > 1:
        limited_return.append("multiple collections are listed; none is silently chosen as the current one")
    if len(collection_indexes) > 1:
        limited_return.append("multiple collection catalogs are declared; each names its own collection, "
                              "none is silently chosen as the current one")
    # WINDOW_COLLECTION links virtualized materialization by semantic id. A
    # declared collection windowTarget is a separate, explicit route and must
    # not be erased merely because that window publishes no virtual collection.
    window_collection_ids = {entry["id"] for entry in collections}
    for item in collection_indexes:
        if str(item["collection"]) not in window_collection_ids:
            location = item["window_location"]
            if location and location.get("target"):
                scope = ", ".join(
                    f"{label}={location[key]}" for key, label in
                    (("entity", "entity"), ("region", "region"),
                     ("materialization", "materialization")) if location.get(key))
                limited_return.append(
                    f"catalog {item['resource_id']} declares collection {item['collection']} with "
                    f"no matching WINDOW_COLLECTION (window collections: "
                    f"{' '.join(sorted(window_collection_ids)) or 'none'}); its explicitly published "
                    f"windowTarget is {location['target']}"
                    + (f" ({scope})" if scope else "")
                    + "; see this catalog's window_location for its permission-qualified exact-target "
                    "read instruction")
            else:
                limited_return.append(
                    f"catalog {item['resource_id']} declares collection {item['collection']} but no "
                    f"window collection semantic id matches it (window collections: "
                    f"{' '.join(sorted(window_collection_ids)) or 'none'}) and this response publishes "
                    f"no usable windowTarget for it; keep the catalog read at its resource id "
                    f"({item['read_catalog']}) and do not infer a window from the collection name")

    field_values = []
    all_field_rows = rows("WINDOW_FIELD_VALUE")
    for vals in all_field_rows[:_SUMMARY_FIELD_VALUE_LIMIT]:
        if len(vals) < 8:
            continue
        value = _hex_text(vals[7])
        preview = value if value is not None and len(value) <= _SUMMARY_VALUE_PREVIEW else (
            value[:_SUMMARY_VALUE_PREVIEW] if value is not None else None)
        field_values.append({"semantic_id": vals[0], "resource_id": vals[1], "field": vals[2],
                             "display_value_role": vals[3], "value_source": vals[4],
                             "value": preview,
                             "value_preview_only": value is not None and len(value) > _SUMMARY_VALUE_PREVIEW})
    if len(all_field_rows) > _SUMMARY_FIELD_VALUE_LIMIT:
        limited_return.append(f"window field values: {len(all_field_rows)} rows, "
                              f"{_SUMMARY_FIELD_VALUE_LIMIT} shown; use get for the rest")
    if any(item["value_preview_only"] for item in field_values):
        limited_return.append("window field values longer than "
                              f"{_SUMMARY_VALUE_PREVIEW} characters are previewed; use get for full text")
    node_rows = rows("WINDOW_NODE")
    projection_state = (values("WINDOW_PROJECTION") or [None])[0]
    window = {
        "projection_state": projection_state,
        "session": values("WINDOW_SESSION"),
        "scene_version": values("WINDOW_SCENE_VERSION"),
        "accepted_scene_version": values("WINDOW_ACCEPTED_SCENE_VERSION"),
        "target": values("WINDOW_TARGET"),
        "collections": collections,
        "node_count": len(node_rows),
        "field_values": field_values,
    }
    if projection_state == "NONE":
        limited_return.append("WINDOW_PROJECTION is NONE for this GET_CONTEXT projection target; "
                             "this response has no scene projection for that target and does not "
                             "negate separately declared collection windowTarget values")

    truncated = any((vals or ["0"])[0].lower() in ("1", "true") for vals in rows("TRUNCATED"))
    if truncated:
        limited_return.append("response carries TRUNCATED: the frame was bounded by the transport")
    if not resources and not actions:
        content_state = "empty"
    elif truncated:
        content_state = "truncated"
    elif limited_return:
        content_state = "limited"
    else:
        content_state = "ok"
    # 窗口/生成目标指路必须与连接的实际声明一致，且每个操作独立判断：
    # GET_WINDOW_TARGETS 与 GET_WINDOW_CONTEXT 在 transport 中分别授权，
    # 可枚举不代表可读详情；生成目标目录的授权随 GET_GENERATED_UI。
    # 否定前先核动作表完整性：TRUNCATED、ACTIONS 计数与实际行数不符、或
    # 完全没有 ACTION 行时，未见动作只能标 unknown 并给验证入口，不能
    # 判成“未声明不可用”；完整动作表中未出现才可作确定未声明。
    declared_action_names = {action["name"] for action in actions}
    declared_action_count = None
    count_row = values("ACTIONS")
    if count_row and count_row[0].isdigit():
        declared_action_count = int(count_row[0])
    actions_incomplete = bool(truncated) or (
        declared_action_count is not None and declared_action_count != len(actions))
    action_table_known = bool(actions) and not actions_incomplete
    projection_state = (values("WINDOW_PROJECTION") or [None])[0]
    projection_present = bool(window.get("target") or window.get("session")
                              or window.get("collections") or window.get("node_count")
                              or window.get("field_values"))

    def operation_state(op: str) -> str:
        """Permission fact only: declared → available; a proven complete table
        without the op → unavailable; anything else → unknown. Never derived
        from hint strings or whether a command entry exists."""
        if op in declared_action_names:
            return "available"
        if action_table_known:
            return "unavailable"
        return "unknown"

    def read_guidance(op: str, command_hint: str):
        """Per-operation guidance: (state, target_identity hint, next_reads entry).

        Each authorized read is judged independently: declared → the concrete
        entry; unknown (incomplete/truncated/legacy table) → a verification
        entry; a complete table without the op → a definite not-declared fact.
        """
        state = operation_state(op)
        if state == "available":
            return state, command_hint, command_hint
        if state == "unknown":
            reason = ("this response is truncated" if truncated else
                      "the declared ACTION count disagrees with the rows received"
                      if declared_action_count is not None and declared_action_count != len(actions)
                      else "this response declares no ACTION rows")
            head = command_hint.split(",")[0]
            return (state,
                    f"{op} availability is unknown from this response: {reason}. "
                    f"{head} is the verification entry - its named refusal is the answer, "
                    f"not a sure next step",
                    f"{head} (verification entry; availability unknown from this response)")
        return (state,
                f"{op} is not declared on this connection, so {command_hint.split(',')[0]} "
                f"is not an available next step", None)

    window_targets_state, window_targets_hint, window_targets_read = read_guidance(
        "GET_WINDOW_TARGETS", "window-targets")
    window_context_state = operation_state("GET_WINDOW_CONTEXT")
    collection_window_reads = []
    for item in collection_indexes:
        location = item["window_location"]
        if not location:
            continue
        location["window_context_state"] = window_context_state
        target = location.get("target")
        if not target or not IDENTIFIER.fullmatch(str(target)):
            continue
        if window_context_state == "available":
            command = f"window-context {target}"
        elif window_context_state == "unknown":
            command = (f"window-context {target} "
                       "(verification entry; availability unknown from this response)")
        else:
            command = None
        location["read_window_context"] = command
        if command:
            collection_window_reads.append(command)
    window_target_value = (window.get("target") or [None])[0]
    # 共用投影判断：当前响应是否实际提供投影（有投影行且非 NONE）。
    projection_published = projection_present and projection_state != "NONE"

    if window_context_state == "available":
        # 详情能力已声明：路径由（详情状态×公开 WINDOW_TARGET×枚举状态）独立
        # 计算。WINDOW_TARGET 是唯一合法的窗口身份；session/scene version/
        # owner id/region token 都不能替代。unknown 的目录验证入口不是确定
        # 可执行的详情计划。
        if window_target_value:
            window_context_hint = (f"window-context {window_target_value} reads one exact live "
                                   f"projection; the target comes from this response's WINDOW_TARGET, "
                                   f"no enumeration needed")
            window_context_read = f"window-context {window_target_value}"
        elif window_targets_state == "available":
            window_context_hint = ("window-context reads one exact live projection; enumerate a real "
                                   "token first, then read it: window-targets, then window-context "
                                   "<returned id>")
            window_context_read = "window-context <id from window-targets>"
        elif window_targets_state == "unknown":
            window_context_hint = ("GET_WINDOW_CONTEXT is declared on this connection, but its "
                                   "WINDOW_TARGET for the queried context is absent (no usable window "
                                   "target identity for this context) and "
                                   "GET_WINDOW_TARGETS availability is unknown from this response: "
                                   "window-targets is only a verification entry, and no detail-read "
                                   "command for this context is executable until a real public "
                                   "target identity is obtained; separately published collection "
                                   "windowTarget values are listed under collection_indexes")
            window_context_read = None
        else:
            window_context_hint = ("GET_WINDOW_CONTEXT is declared on this connection, but its "
                                   "WINDOW_TARGET for the queried context is absent (no usable window "
                                   "target identity for this context) and "
                                   "GET_WINDOW_TARGETS is not declared: the detail capability "
                                   "exists, yet there is no detail-read path for this context; "
                                   "separately published collection windowTarget values are listed "
                                   "under collection_indexes")
            window_context_read = None
    else:
        window_context_state, window_context_hint, window_context_read = read_guidance(
            "GET_WINDOW_CONTEXT", "window-context <target from window-targets>")
        if window_context_state == "unknown":
            # 验证也须具备公开目标身份：响应已有 WINDOW_TARGET 就用它；缺失时
            # 先说明身份缺口与发现路径取决于枚举状态，不虚报授权。
            if window_target_value:
                window_context_read = (f"window-context {window_target_value} "
                                       f"(verification entry; availability unknown from this response)")
                window_context_hint = (f"GET_WINDOW_CONTEXT availability is unknown from this response; "
                                       f"verify with window-context {window_target_value} using this "
                                       f"response's public WINDOW_TARGET - its named refusal is the "
                                       f"answer, not a sure next step")
            else:
                if window_targets_state == "available":
                    discovery = ("no WINDOW_TARGET identity for this queried context is in this "
                                 "response; obtain a real token via window-targets before any "
                                 "verification read")
                else:
                    discovery = ("no WINDOW_TARGET identity for this queried context is in this "
                                 "response, and target discovery via window-targets is itself "
                                 "unknown (verification entry only); separately published "
                                 "collection windowTarget values are listed under collection_indexes")
                window_context_hint += f" {discovery}; verification requires a public target identity"
        # 投影存在与能力存在分开：投影说明只补充在“不可用/未知”的指引上，帮助
        # 调用者理解哪些内容此刻可读；已声明的读取本身按授权独立成立。
        # 只有当前响应确实带投影行时才指向本摘要；WINDOW_PROJECTION NONE 如实
        # 表达；两者都不是时说明本响应无投影行。
        if not window_context_read:
            if projection_published:
                window_context_hint += (" The live window projection is already part of this digest - "
                                        "see the window section and get's WINDOW_NODE/"
                                        "WINDOW_FIELD_VALUE/WINDOW_COLLECTION rows")
            elif projection_state == "NONE":
                window_context_hint += (" WINDOW_PROJECTION is NONE for this GET_CONTEXT projection "
                                        "target: this response has no scene projection for that target; "
                                        "it does not negate separately published collection "
                                        "windowTarget values")
            else:
                window_context_hint += " This response carries no window projection rows."

    window_next_reads = [entry for entry in (window_targets_read, window_context_read) if entry]
    # limited_return 与指路消费同一权限事实：“两项均未声明”只在两个操作状态
    # 都为 unavailable 时成立；None 命令只说明此刻无可执行路径，不是未授权。
    if window_targets_state == "unavailable" and window_context_state == "unavailable":
        # 共用投影判断：NONE/无投影时不得声称窗口内容由 WINDOW_* 行提供。
        if projection_published:
            limited_return.append("window enumeration (GET_WINDOW_TARGETS) and window context read "
                                  "(GET_WINDOW_CONTEXT) are not declared on this connection; the "
                                  "window content is served through this context's WINDOW_* rows "
                                  "and no window token is needed for the declared actions")
        elif projection_state == "NONE":
            limited_return.append("window enumeration and window context read are not declared on "
                                  "this connection, and WINDOW_PROJECTION is NONE for this "
                                  "GET_CONTEXT projection target: this response carries no scene "
                                  "projection for that target")
        else:
            limited_return.append("window enumeration and window context read are not declared on "
                                  "this connection, and this response carries no window projection "
                                  "rows")
    elif window_context_state == "available" and window_context_read is None:
        if window_targets_state == "unknown":
            limited_return.append("window context read (GET_WINDOW_CONTEXT) is declared, but this "
                                  "response has no WINDOW_TARGET identity for the queried context and "
                                  "GET_WINDOW_TARGETS availability is unknown: no executable "
                                  "detail-read command for this context until a public target identity "
                                  "is obtained; separately published collection windowTarget values "
                                  "are listed under collection_indexes")
        else:
            limited_return.append("window context read (GET_WINDOW_CONTEXT) is declared, but this "
                                  "response has no WINDOW_TARGET identity (no usable window target "
                                  "identity) for the queried context and "
                                  "GET_WINDOW_TARGETS is not declared: the detail capability exists, "
                                  "but there is no detail-read path for this context; separately "
                                  "published collection windowTarget values are listed under "
                                  "collection_indexes")
    generated_targets_state, generated_targets_hint, generated_targets_read = read_guidance(
        "GET_GENERATED_UI", "generated-targets")
    if generated_targets_state == "available":
        generated_targets_hint = ("For a generated region, generated-targets probes for region/binding tokens "
                                  "(GET_GENERATED_UI_TARGETS); read each with an explicit --target. "
                                  "Region/binding tokens are distinct from window-targets tokens "
                                  "and from business owner ids. If discovery returns "
                                  "targeted_generated_ui_unavailable, try generated-capabilities "
                                  "and generated-fields without --target for the legacy provider.")
        generated_next_reads = [
            "generated-targets",
            "generated-fields --target <token from generated-targets> (when a target is returned)",
        ]
    else:
        generated_next_reads = list(x for x in (generated_targets_read,) if x)
        if generated_targets_state == "unavailable":
            generated_targets_hint = ("GET_GENERATED_UI is not declared on this connection, so "
                                      "generated target discovery is not an available next step")
    # This is an independent public read, authorized by its own ACTION row.
    # Do not suggest it as a verification probe when the app did not publish it.
    ui_structure_next_reads = ["ui-structure"] if "GET_UI_STRUCTURE" in declared_action_names else []
    ordinary_target_hint = (
        " For ordinary controls, match the current object to the relevant accepted ui-structure control "
        "and use its published operation_resource_id as the action target."
        if ui_structure_next_reads else ""
    )
    return {
        "kind": response.kind,
        "content_state": content_state,
        "context_name": text("CONTEXT_NAME_UTF8_HEX"),
        "resource_type": resource_type,
        "version": (values("VERSION") or [None])[0],
        "owner_state": text("OWNER_STATE_UTF8_HEX"),
        "resources": resources,
        "collection_indexes": collection_indexes,
        "actions": actions,
        "target_identity": {
            "note": ("ACTION.target_count is a minimum/maximum number of targets, never a target id. "
                     "Passing it to invoke --target is wrong."),
            "business_owner_ids": ("resources[].id identifies RESOURCE rows returned by get. Where "
                                   "GET_CONTEXT accepts targets, get --target <owner id> reads the "
                                   "live resource and its current values."),
            "row_acting_owners": ("collection-index rows[].association is the acting owner of that one "
                                  "object; the project RESOURCE id is not the target of row-level "
                                  "actions, and a form owner is not a window token"),
            "invoke_target_rule": ("use ACTION.target_count: max 0 means invoke without --target "
                                   "(the object is named by an argument, e.g. a collection key); "
                                   "for a single-target action use --target <owner id> from "
                                   "rows[].association or generated-fields TARGET."
                                   + ordinary_target_hint + " Verify the action's grant for the chosen target in get."),
            "window_targets": window_targets_hint,
            "window_context": window_context_hint,
            "generated_ui_targets": generated_targets_hint,
        },
        "window": window,
        "authorized_actions": (values("AUTH_SCOPES") or [None])[0],
        "authorized_resource_id_rows": sum(1 for entry in entries
                                           if entry.get("name") == "AUTH_SCOPE_RESOURCE_ID"),
        "scope_limited": True,
        "limited_return": limited_return,
        "next_reads": (["get"]
                       + ui_structure_next_reads
                       + window_next_reads
                       + collection_window_reads
                       + generated_next_reads
                       + [str(item["read_catalog"]) for item in collection_indexes]
                       + ([] if collection_indexes else
                          ["read-range <resource id> <start> <end> <version> "
                           "(only for a resource that declares a range-readable body)"])),
        "detail": ("only resources and actions granted to this caller are listed; the app may register "
                   "more. Use get for full authorization detail. AUTH_SCOPE_RESOURCE_ID rows describe "
                   "permissions and may include reserved IDs without a live resource."),
    }


def response_exit_code(response: SharedOperationResponse) -> int:
    if response.kind == "RESULT":
        if response.boolean("APPLIED"):
            return 0
        if response.boolean("CONFLICT"):
            return EXIT_VERSION_CONFLICT
        reason = response.value("REASON")
        return EXIT_CLOSED if reason == ("document_closed",) else EXIT_REMOTE_ERROR
    if response.kind == "RANGE":
        if response.boolean("CONFLICT"):
            return EXIT_VERSION_CONFLICT
        if response.boolean("AVAILABLE"):
            return 0
        reason = response.value("REASON")
        return EXIT_CLOSED if reason == ("document_closed",) else EXIT_REMOTE_ERROR
    if response.kind == "ERROR":
        reason = response.value("ERROR")
        if reason and reason[0].startswith("unauthorized_"):
            return EXIT_PERMISSION_DENIED
        return EXIT_REMOTE_ERROR
    return 0


def descriptor_json(descriptor: Mapping[str, object]) -> dict[str, object]:
    """A safe description: the capability stays confined to the private file."""

    return {
        "protocol": PROTOCOL,
        "socket_path": descriptor["socket_path"],
        "caller": descriptor["caller"],
        "private_descriptor_required": True,
    }


def main() -> int:
    try:
        args = parser().parse_args()
        if args.fragment_bytes < 0:
            fail("fragment byte count cannot be negative")
        descriptor = parse_descriptor(args.descriptor)
        if args.command == "describe":
            if args.json:
                print(json.dumps(descriptor_json(descriptor), ensure_ascii=False, sort_keys=True))
            else:
                print("\n".join(descriptor["lines"]))
            return 0
        if args.command == "wait-window":
            waiting = SharedOperationClient(descriptor, args.fragment_bytes).wait_for_window_progress(
                args.session_identity,
                args.scene_version,
                target=args.target,
                phase=args.phase,
                timeout_ms=args.timeout_ms,
                poll_ms=args.poll_ms,
            )
            if args.json:
                payload = waiting.response.as_json() if waiting.response is not None else {
                    "protocol": PROTOCOL, "kind": None, "entries": []
                }
                payload["window_wait_outcome"] = waiting.outcome
                if waiting.detail:
                    payload["window_wait_detail"] = waiting.detail
                print(json.dumps(payload, ensure_ascii=False, sort_keys=True))
            else:
                if waiting.response is not None:
                    print(waiting.response.raw)
                print(f"WINDOW_WAIT_OUTCOME {waiting.outcome}")
                if waiting.detail:
                    print(f"WINDOW_WAIT_DETAIL {waiting.detail}")
            if waiting.outcome == "completed":
                return 0
            if waiting.outcome == "closed":
                return EXIT_CLOSED
            if waiting.outcome == "timeout":
                return EXIT_TIMEOUT
            if waiting.outcome == "remote_error" and waiting.response is not None:
                return response_exit_code(waiting.response)
            if waiting.outcome in {"protocol_error", "transport_error"}:
                return EXIT_CLIENT_ERROR
            return EXIT_REMOTE_ERROR
        if args.command == "observe":
            if args.turns <= 0 or args.interval_ms < 0 or args.timeout_ms <= 0:
                fail("observe turns, interval, or timeout is invalid")
            observer = SharedOperationObserver(SharedOperationClient(descriptor, args.fragment_bytes), args.target or ())
            for turn in range(args.turns):
                observed = observer.observe_once(timeout_seconds=args.timeout_ms / 1_000)
                payload = {
                    "outcome": observed.outcome,
                    "version": observed.version,
                    "stream_id": observed.stream_id,
                    "changed_resource_ids": list(observed.changed_resource_ids),
                    "resource_ids": list(observer.resource_ids()),
                    "resources": [
                        {"resource_id": resource_id, "snapshot": snapshot.as_json()}
                        for resource_id, snapshot in sorted(observer.snapshots().items())
                    ],
                    "detail": observed.detail,
                    "wire_bytes": observed.wire_bytes,
                }
                if args.json:
                    print(json.dumps(payload, ensure_ascii=False, sort_keys=True))
                else:
                    print(f"OBSERVATION {payload['outcome']} VERSION {payload['version']} STREAM {payload['stream_id']} RESOURCES {payload['resource_ids']}")
                    if observed.detail:
                        print(f"OBSERVATION_DETAIL {observed.detail}")
                if observed.outcome == "reconnect_required":
                    return EXIT_CLOSED
                if observed.outcome == "timeout":
                    return EXIT_TIMEOUT
                if observed.outcome in {"remote_error", "protocol_error"}:
                    return EXIT_REMOTE_ERROR if observed.outcome == "remote_error" else EXIT_CLIENT_ERROR
                if turn + 1 < args.turns and args.interval_ms > 0:
                    time.sleep(args.interval_ms / 1_000)
            return 0
        if args.command == "collection-index":
            if args.version is not None and args.version < 0:
                fail("catalog version must be non-negative")
            catalog = read_collection_index(
                SharedOperationClient(descriptor, args.fragment_bytes), args.resource_id,
                version=args.version, segment_bytes=args.segment_bytes, max_bytes=args.max_bytes)
            if not args.raw_text:
                catalog.pop("text", None)
            print(json.dumps(catalog, ensure_ascii=False, sort_keys=True))
            if catalog["outcome"] in ("complete", "limited"):
                return 0
            return EXIT_REMOTE_ERROR
        if args.command == "ui-structure":
            structure = SharedOperationClient(descriptor, args.fragment_bytes).get_ui_structure(legacy=args.legacy)
            if isinstance(structure, SharedOperationResponse):
                if args.json:
                    print(json.dumps(structure.as_json(), ensure_ascii=False, sort_keys=True))
                else:
                    print(structure.raw)
                return response_exit_code(structure)
            if isinstance(structure, LegacyUIStructure) and not args.json:
                print("UI_STRUCTURE_FORMAT legacy_pipe_rows LOSSLESS 0")
                print("\n".join(structure.raw_rows))
            else:
                print(json.dumps(structure.as_json(), ensure_ascii=False, sort_keys=True))
            return 0
        response = parse_response(exchange(descriptor, request_payload(args, descriptor), args.fragment_bytes))
        if args.command == "context-summary":
            print(json.dumps(summarize_context(response), ensure_ascii=False, sort_keys=True))
            return response_exit_code(response)
        if args.json:
            print(json.dumps(response.as_json(), ensure_ascii=False, sort_keys=True))
        else:
            print(response.raw)
        return response_exit_code(response)
    except (OSError, ValueError) as exc:
        print(f"client error: {exc}", file=sys.stderr)
        return EXIT_CLIENT_ERROR


if __name__ == "__main__":
    raise SystemExit(main())

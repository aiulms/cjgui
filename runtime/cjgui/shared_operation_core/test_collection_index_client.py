#!/usr/bin/env python3
"""Public collection-catalog contract tests.

The peer here is a tiny wire-compatible responder, not an application object,
and the catalog text is encoded by this file's own encoder. A defect in the
framework encoder or in the client decoder therefore cannot hide behind the
other: both sides are checked against the published line format.
"""

from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path


CLIENT_PATH = Path(__file__).with_name("client.py")
SPEC = importlib.util.spec_from_file_location("cjgui_shared_operation_client", CLIENT_PATH)
assert SPEC and SPEC.loader
client = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = client
SPEC.loader.exec_module(client)

ENCODING = "CJGUI_COLLECTION_INDEX/1"


def escape(value: str) -> str:
    out = []
    for byte in value.encode("utf-8"):
        if 0x20 <= byte <= 0x7E and byte != 0x25:
            out.append(chr(byte))
        else:
            out.append("%%%02X" % byte)
    return "".join(out)


def hex_value(value: str) -> str:
    raw = value.encode("utf-8")
    return f"{len(raw)} {raw.hex() if raw else '-'}"


def catalog_text(rows, *, collection="prototype-record-list", total=None, visible=None,
                 start=0, end=0, selected=(), focus="", version=7) -> str:
    total = len(rows) if total is None else total
    visible = len(rows) if visible is None else visible
    lines = [ENCODING, f"COLLECTION {escape(collection)}", f"TOTAL {total}", f"VISIBLE {visible}",
             f"MATERIALIZED {start} {end}"]
    lines.extend(f"SELECTED {escape(key)}" for key in selected)
    if focus:
        lines.append(f"FOCUS {escape(focus)}")
    lines.append(f"VERSION {version}")
    lines.append(f"ROWS {len(rows)}")
    for index, (key, name, association) in enumerate(rows):
        lines.append(f"ROW {index}\t{escape(key)}\t{escape(association)}\t{escape(name)}")
    lines.append("END")
    return "\n".join(lines)


def sample_rows(count=30):
    return [(f"asset-{index:04d}", f"资产 {index} 100%\t名称", f"{3000 + index}")
            for index in range(count)]


class CatalogPeer:
    """Serves one declared catalog through GET_CONTEXT and READ_RANGE only."""

    def __init__(self, text, *, resource_id=2001, version=7, collection="prototype-record-list",
                 total=200, visible=30, materialized=(0, 15), selected_key="asset-0000",
                 encoding=ENCODING, conflict_after=None, new_version=9, shift_echo=False,
                 declare=True, window_collection_id=None, actions=(),
                 action_count=None, truncated=False, projection_state=None,
                 window_target=None, resource_fields=None,
                 include_window_collection=True):
        self.descriptor = {"capability": "cap"}
        self.requests: list[str] = []
        self.text = text
        self.resource_id = resource_id
        self.version = version
        self.collection = collection
        self.total = total
        self.visible = visible
        self.materialized = materialized
        self.selected_key = selected_key
        self.encoding = encoding
        self.conflict_after = conflict_after
        self.new_version = new_version
        self.shift_echo = shift_echo
        self.declare = declare
        self.window_collection_id = window_collection_id
        self.actions = tuple(actions)
        self.action_count = action_count
        self.truncated = truncated
        self.projection_state = projection_state
        self.window_target = window_target
        self.resource_fields = dict(resource_fields or {})
        self.include_window_collection = include_window_collection
        self.segments = 0

    def context_payload(self) -> str:
        name = f"{self.collection}-index"
        lines = [f"PROTOCOL {client.PROTOCOL}", "KIND SNAPSHOT", f"VERSION {self.version}",
                 f"RESOURCE_TYPE_UTF8_HEX {hex_value('project')}",
                 f"CONTEXT_NAME_UTF8_HEX {hex_value('prototype')}"]
        if self.declare:
            fields = [
                ("collection", "STRING", self.collection),
                ("encoding", "STRING", self.encoding),
                ("total", "INTEGER", str(self.total)),
                ("visible", "INTEGER", str(self.visible)),
                ("materializedStart", "INTEGER", str(self.materialized[0])),
                ("materializedEnd", "INTEGER", str(self.materialized[1])),
                ("selectedKey", "STRING", self.selected_key),
                ("indexBytes", "INTEGER", str(len(self.text.encode("utf-8")))),
                ("version", "INTEGER", str(self.version)),
            ]
            fields.extend((key, "STRING", value) for key, value in self.resource_fields.items())
            lines.append(f"RESOURCE {self.resource_id} {len(name.encode('utf-8'))} "
                         f"{name.encode('utf-8').hex()} {len(fields)}")
            for key, kind, value in fields:
                if kind == "STRING":
                    lines.append(f"FIELD {self.resource_id} {key} STRING {hex_value(value)}")
                else:
                    lines.append(f"FIELD {self.resource_id} {key} {kind} {value}")
        for action in self.actions:
            lines.append(f"ACTION {action} PARAMETERS 0 TARGETS 0 0")
        if self.action_count is not None:
            lines.append(f"ACTIONS {self.action_count}")
        if self.truncated:
            lines.append("TRUNCATED true")
        if self.projection_state:
            lines.append(f"WINDOW_PROJECTION {self.projection_state}")
        if self.window_target:
            lines.append(f"WINDOW_TARGET {self.window_target}")
        if self.include_window_collection:
            lines.append(f"WINDOW_COLLECTION {self.window_collection_id or self.collection} {self.total} "
                         f"{self.materialized[0]} "
                         f"{self.materialized[1]} {self.selected_key or 'none'} none")
        lines.append("END")
        return "\n".join(lines)

    def get_context(self, timeout_seconds=None):
        self.requests.append("GET_CONTEXT")
        return client.parse_response(self.context_payload())

    def range_payload(self, start: int, end: int, version: int) -> str:
        available = True
        conflict = False
        reason = "available"
        served_start, served_end = start, end
        content = ""
        current = self.version
        if self.conflict_after is not None and self.segments >= self.conflict_after:
            available, conflict, reason = False, True, "version_conflict"
            current = self.new_version
        elif version != self.version:
            available, conflict, reason = False, True, "version_conflict"
        elif end > len(self.text.encode("utf-8")):
            available, reason = False, "invalid_range"
        else:
            content = self.text.encode("utf-8")[start:end].decode("utf-8")
            if self.shift_echo:
                served_start, served_end = start + 1, end
        self.segments += 1
        lines = [f"PROTOCOL {client.PROTOCOL}", "KIND RANGE",
                 f"AVAILABLE {'true' if available else 'false'}",
                 f"CONFLICT {'true' if conflict else 'false'}",
                 f"RESOURCE {self.resource_id}", f"VERSION {current}",
                 f"RANGE {served_start} {served_end}", f"REASON {reason}"]
        if available:
            lines.append(f"CONTENT_UTF8_HEX {hex_value(content)}")
        lines.append("END")
        return "\n".join(lines)

    def request(self, payload: str, timeout_seconds=None):
        self.requests.append(payload)
        line = [item for item in payload.split("\n") if item.startswith("READ_RANGE ")][0]
        _, resource_id, start, end, version = line.split(" ")
        return client.parse_response(self.range_payload(int(start), int(end), int(version)))


class TwoCatalogPeer:
    """Two declared catalogs served by one connection, each with its own rows."""

    def __init__(self, first, second):
        self.peers = {first.resource_id: first, second.resource_id: second}
        self.descriptor = first.descriptor
        self.requests: list[str] = []

    def get_context(self, timeout_seconds=None):
        self.requests.append("GET_CONTEXT")
        resources: list[str] = []
        collections: list[str] = []
        for peer in self.peers.values():
            for line in peer.context_payload().split("\n"):
                if line.startswith("WINDOW_COLLECTION "):
                    collections.append(line)
                elif line.startswith(("RESOURCE ", "FIELD ")):
                    resources.append(line)
        head = [f"PROTOCOL {client.PROTOCOL}", "KIND SNAPSHOT", "VERSION 7",
                f"RESOURCE_TYPE_UTF8_HEX {hex_value('project')}",
                f"CONTEXT_NAME_UTF8_HEX {hex_value('prototype')}"]
        return client.parse_response("\n".join(head + resources + collections + ["END"]))

    def request(self, payload: str, timeout_seconds=None):
        self.requests.append(payload)
        line = [item for item in payload.split("\n") if item.startswith("READ_RANGE ")][0]
        _, resource_id, start, end, version = line.split(" ")
        peer = self.peers[int(resource_id)]
        return client.parse_response(peer.range_payload(int(start), int(end), int(version)))


class ProjectResourcePeer(CatalogPeer):
    """Also declares the project owner RESOURCE, which carries no catalog fields."""

    def context_payload(self) -> str:
        name = "assets".encode("utf-8")
        line = f"RESOURCE 2000 {len(name)} {name.hex()} 0"
        return super().context_payload().replace("WINDOW_COLLECTION ", line + "\nWINDOW_COLLECTION ", 1)


class CollectionIndexClientTest(unittest.TestCase):
    def test_catalog_pages_exactly_and_decodes_names_and_owners(self):
        rows = sample_rows()
        text = catalog_text(rows, total=200, visible=len(rows), end=15, selected=["asset-0000"],
                            focus="asset-0000")
        peer = CatalogPeer(text, visible=len(rows))
        result = client.read_collection_index(peer, 2001, segment_bytes=7)
        self.assertEqual(result["outcome"], "complete")
        self.assertEqual(result["reason"], "available")
        self.assertEqual(result["text"], text)
        self.assertEqual(result["bytes_read"], len(text.encode("utf-8")))
        self.assertEqual(result["byte_length"], len(text.encode("utf-8")))
        self.assertGreater(result["segments"], 1)
        self.assertFalse(result["has_more"])
        index = result["index"]
        self.assertTrue(index["complete"])
        self.assertEqual(index["collection"], "prototype-record-list")
        self.assertEqual(index["total_count"], 200)
        self.assertEqual(index["visible_count"], len(rows))
        self.assertEqual(index["selected_keys"], ["asset-0000"])
        self.assertEqual(index["focused_key"], "asset-0000")
        self.assertEqual(index["version"], 7)
        self.assertEqual(len(index["rows"]), len(rows))
        for position, (key, name, association) in enumerate(rows):
            self.assertEqual(index["rows"][position],
                             {"index": position, "key": key, "name": name, "association": association})
        # Rows outside the materialized interval are named, including the tail
        # the window has never rendered.
        self.assertEqual(result["offscreen"]["known"], True)
        self.assertEqual(result["offscreen"]["count"], len(rows) - 15)
        self.assertIn("asset-0029", result["offscreen"]["keys"])
        self.assertNotIn("asset-0000", result["offscreen"]["keys"])

    def test_read_issues_only_context_and_range_requests(self):
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=4))
        client.read_collection_index(peer, 2001, segment_bytes=16)
        commands = [item.split("\n")[2].split(" ")[0] if item != "GET_CONTEXT" else "GET_CONTEXT"
                    for item in peer.requests]
        self.assertEqual(commands[0], "GET_CONTEXT")
        self.assertTrue(all(command == "READ_RANGE" for command in commands[1:]))
        self.assertEqual(len(commands), 1 + peer.segments)

    def test_version_move_mid_paging_is_named_and_keeps_the_old_partial(self):
        text = catalog_text(sample_rows(20), visible=20, end=15)
        peer = CatalogPeer(text, visible=20, conflict_after=2)
        result = client.read_collection_index(peer, 2001, segment_bytes=64)
        self.assertEqual(result["outcome"], "version_conflict")
        self.assertEqual(result["reason"], "version_conflict")
        self.assertEqual(result["current_version"], "9")
        self.assertTrue(result["conflict"])
        self.assertEqual(result["segments"], 2)
        self.assertEqual(result["text"], text.encode("utf-8")[:128].decode("utf-8"))
        self.assertIsNone(result["index"])
        self.assertEqual(result["next_read"], "collection-index 2001")
        self.assertIn("must not be mixed", result["detail"])

    def test_pinned_old_version_is_refused_without_reading_a_newer_page(self):
        peer = CatalogPeer(catalog_text(sample_rows(3), visible=3, end=3), version=9)
        result = client.read_collection_index(peer, 2001, version=7, segment_bytes=64)
        self.assertEqual(result["outcome"], "version_conflict")
        self.assertEqual(result["version"], 7)
        self.assertEqual(result["declared_version"], 9)
        self.assertEqual(result["text"], "")
        self.assertIn("READ_RANGE 2001 0 64 7", peer.requests[1])

    def test_byte_budget_names_has_more_and_a_continuable_next_read(self):
        text = catalog_text(sample_rows(20), visible=20, end=15)
        peer = CatalogPeer(text, visible=20)
        result = client.read_collection_index(peer, 2001, segment_bytes=8, max_bytes=16)
        self.assertEqual(result["outcome"], "limited")
        self.assertEqual(result["reason"], "byte_budget_limited")
        self.assertTrue(result["has_more"])
        self.assertEqual(result["bytes_read"], 16)
        self.assertEqual(result["next_read"], "read-range 2001 16 24 7")
        self.assertEqual(result["text"], text.encode("utf-8")[:16].decode("utf-8"))
        self.assertIsNone(result["index"])

    def test_budget_smaller_than_one_segment_clamps_the_request_before_sending(self):
        text = catalog_text(sample_rows(20), visible=20, end=15)
        length = len(text.encode("utf-8"))
        peer = CatalogPeer(text, visible=20)
        result = client.read_collection_index(peer, 2001, segment_bytes=4096, max_bytes=8)
        self.assertEqual(result["outcome"], "limited")
        self.assertEqual(result["reason"], "byte_budget_limited")
        self.assertEqual(result["bytes_read"], 8)
        self.assertTrue(result["has_more"])
        self.assertIsNone(result["index"])
        self.assertEqual(result["text"], text.encode("utf-8")[:8].decode("utf-8"))
        ranges = [item.split("\n")[2] for item in peer.requests if item != "GET_CONTEXT"]
        self.assertEqual(ranges, ["READ_RANGE 2001 0 8 7"])
        self.assertEqual(result["next_read"], f"read-range 2001 8 {min(8 + 4096, length)} 7")

    def test_budget_not_a_multiple_of_segment_clamps_the_final_request(self):
        text = catalog_text(sample_rows(20), visible=20, end=15)
        peer = CatalogPeer(text, visible=20)
        result = client.read_collection_index(peer, 2001, segment_bytes=100, max_bytes=250)
        self.assertEqual(result["outcome"], "limited")
        self.assertEqual(result["bytes_read"], 250)
        self.assertTrue(result["has_more"])
        ranges = [item.split("\n")[2] for item in peer.requests if item != "GET_CONTEXT"]
        self.assertEqual(ranges, ["READ_RANGE 2001 0 100 7", "READ_RANGE 2001 100 200 7",
                                  "READ_RANGE 2001 200 250 7"])
        served = sum(int(r.split(" ")[3]) - int(r.split(" ")[2]) for r in ranges)
        self.assertLessEqual(served, 250)

    def test_budget_exactly_the_catalog_length_completes(self):
        text = catalog_text(sample_rows(20), visible=20, end=15)
        length = len(text.encode("utf-8"))
        peer = CatalogPeer(text, visible=20)
        result = client.read_collection_index(peer, 2001, segment_bytes=100, max_bytes=length)
        self.assertEqual(result["outcome"], "complete")
        self.assertFalse(result["has_more"])
        self.assertEqual(result["bytes_read"], length)
        self.assertIsNotNone(result["index"])
        self.assertTrue(result["index"]["complete"])

    def test_unknown_and_non_catalog_resources_are_named(self):
        text = catalog_text(sample_rows(2), visible=2, end=2)
        missing = CatalogPeer(text, declare=False)
        result = client.read_collection_index(missing, 2001)
        self.assertEqual(result["outcome"], "refused")
        self.assertEqual(result["reason"], "unknown_collection_resource")
        self.assertEqual(result["refusal_class"], "unknown_or_retired")
        other = CatalogPeer(text, encoding="SOMETHING_ELSE/1")
        result = client.read_collection_index(other, 2001)
        self.assertEqual(result["reason"], "not_a_collection_index")
        self.assertEqual(result["outcome"], "refused")

    def test_a_shifted_interval_is_refused_not_silently_accepted(self):
        peer = CatalogPeer(catalog_text(sample_rows(3), visible=3, end=3), shift_echo=True)
        result = client.read_collection_index(peer, 2001, segment_bytes=32)
        self.assertEqual(result["outcome"], "refused")
        self.assertEqual(result["reason"], "range_interval_mismatch")
        self.assertIn("requested [0,32)", result["detail"])

    def test_empty_catalog_is_a_normal_named_result(self):
        text = catalog_text([], total=0, visible=0)
        peer = CatalogPeer(text, total=0, visible=0, selected_key="")
        result = client.read_collection_index(peer, 2001, segment_bytes=16)
        self.assertEqual(result["outcome"], "complete")
        index = result["index"]
        self.assertEqual(index["total_count"], 0)
        self.assertEqual(index["rows"], [])
        self.assertEqual(index["selected_keys"], [])
        self.assertIsNone(index["focused_key"])
        self.assertEqual(result["offscreen"]["count"], 0)

    def test_malformed_catalog_is_named_not_read_as_a_shorter_list(self):
        rows = sample_rows(3)
        truncated = catalog_text(rows, visible=3, end=3).rsplit("\n", 1)[0]
        peer = CatalogPeer(truncated, visible=3)
        result = client.read_collection_index(peer, 2001, segment_bytes=64)
        self.assertEqual(result["outcome"], "malformed")
        self.assertEqual(result["reason"], "missing_index_end")
        wrong_count = catalog_text(rows, visible=3, end=3).replace("ROWS 3", "ROWS 2")
        peer = CatalogPeer(wrong_count, visible=3)
        result = client.read_collection_index(peer, 2001, segment_bytes=64)
        self.assertEqual(result["outcome"], "malformed")
        self.assertEqual(result["reason"], "index_row_count_mismatch")

    def test_summary_discovers_the_catalog_and_points_at_a_usable_read(self):
        rows = sample_rows(30)
        text = catalog_text(rows, visible=30, end=15, selected=["asset-0000"])
        peer = CatalogPeer(text, visible=30)
        summary = client.summarize_context(peer.get_context())
        indexes = summary["collection_indexes"]
        self.assertEqual(len(indexes), 1)
        entry = indexes[0]
        self.assertEqual(entry["resource_id"], "2001")
        self.assertEqual(entry["collection"], "prototype-record-list")
        self.assertEqual(entry["total_count"], 200)
        self.assertEqual(entry["visible_count"], 30)
        self.assertEqual(entry["materialized_start"], 0)
        self.assertEqual(entry["materialized_end"], 15)
        self.assertEqual(entry["selected_key"], "asset-0000")
        self.assertEqual(entry["version"], 7)
        self.assertEqual(entry["index_bytes"], len(text.encode("utf-8")))
        self.assertEqual(entry["read_catalog"], "collection-index 2001")
        self.assertEqual(entry["read_first_segment"],
                         f"read-range 2001 0 {min(entry['index_bytes'], 4096)} 7")
        collection = summary["window"]["collections"][0]
        self.assertEqual(collection["catalog_resource_id"], "2001")
        self.assertTrue(collection["materialized_range_only"])
        self.assertIn("collection-index 2001", summary["next_reads"])
        self.assertNotIn("read-range", summary["next_reads"])
        self.assertTrue(any("full logical catalog" in item for item in summary["limited_return"]))
        self.assertIn("row_acting_owners", summary["target_identity"])
        # The advertised first segment is a request the app actually accepts.
        parts = entry["read_first_segment"].split(" ")
        response = peer.request("\n".join([f"PROTOCOL {client.PROTOCOL}", "AUTH cap",
                                           f"READ_RANGE {parts[1]} {parts[2]} {parts[3]} {parts[4]}"]))
        self.assertTrue(response.boolean("AVAILABLE"))

    def test_summary_without_a_catalog_does_not_advertise_a_bare_range_read(self):
        peer = CatalogPeer(catalog_text(sample_rows(2), visible=2, end=2), declare=False)
        summary = client.summarize_context(peer.get_context())
        self.assertEqual(summary["collection_indexes"], [])
        self.assertIsNone(summary["window"]["collections"][0]["catalog_resource_id"])
        self.assertNotIn("read-range", summary["next_reads"])
        self.assertTrue(any(item.startswith("read-range <resource id>") for item in summary["next_reads"]))

    def test_unescape_is_single_pass_and_rejects_unknown_escapes(self):
        self.assertEqual(client.collection_index_unescape("a%2509b"), "a%09b")
        self.assertEqual(client.collection_index_unescape("%E5%90%8D"), "名")
        self.assertEqual(client.collection_index_unescape("100%25"), "100%")
        with self.assertRaises(ValueError):
            client.collection_index_unescape("%ZZ")

    def test_declared_zero_target_action_is_invokable_without_a_target(self):
        # SELECT_RECORD declares target_count 0..0 and names the object by key;
        # the transport rejects any target for it, so the CLI must not force one.
        descriptor = {"capability": "cap"}
        args = client.parser().parse_args(
            ["descriptor.json", "invoke", "7", "SELECT_RECORD", "--arg", "key=STRING:asset-0121"])
        lines = client.request_payload(args, descriptor).splitlines()
        self.assertEqual(lines[2], "INVOKE 7 SELECT_RECORD 0 1")
        self.assertFalse(any(line.startswith("ID ") for line in lines))
        self.assertIn("asset-0121".encode("utf-8").hex().upper(), lines[-1])

        args = client.parser().parse_args(
            ["descriptor.json", "invoke", "7", "APPLY_DRAFT", "--target", "3120"])
        lines = client.request_payload(args, descriptor).splitlines()
        self.assertEqual(lines[2], "INVOKE 7 APPLY_DRAFT 1 0")
        self.assertEqual(lines[3], "ID 3120")

    def test_summary_states_how_to_choose_invoke_targets(self):
        peer = CatalogPeer(catalog_text(sample_rows(3), visible=3, end=2))
        summary = client.summarize_context(peer.get_context())
        rule = summary["target_identity"]["invoke_target_rule"]
        self.assertIn("without --target", rule)
        self.assertIn("rows[].association", rule)

    def test_summary_guides_ordinary_controls_to_live_owners(self):
        reply = client.SharedOperationResponse(
            protocol=client.PROTOCOL,
            kind="SNAPSHOT",
            raw="",
            entries=(
                ("ACTIONS", ("3",)),
                ("ACTION", ("GET_CONTEXT", "PARAMETERS", "0", "TARGETS", "0", "8")),
                ("ACTION", ("GET_UI_STRUCTURE", "PARAMETERS", "0", "TARGETS", "0", "0")),
                ("ACTION", ("GET_GENERATED_UI", "PARAMETERS", "0", "TARGETS", "0", "0")),
                ("WINDOW_COLLECTION", ("records", "6", "0", "2", "data:first", "data:first")),
                ("AUTH_SCOPE_RESOURCE_ID", ("EDIT", "43")),
                ("AUTH_SCOPE_RESOURCE_ID", ("EDIT", "49")),
            ),
        )
        summary = client.summarize_context(reply)
        self.assertEqual(summary["window"]["collections"][0]["selected_key"], "data:first")
        self.assertIn("ui-structure", summary["next_reads"])
        identity = summary["target_identity"]
        self.assertIn("operation_resource_id", identity["invoke_target_rule"])
        self.assertIn("get --target", identity["business_owner_ids"])
        self.assertIn("For a generated region", identity["generated_ui_targets"])
        self.assertIn("reserved IDs", summary["detail"])

    def test_same_name_collections_are_not_silently_resolved_to_one_catalog(self):
        first = CatalogPeer(catalog_text([("a-1", "甲一", "3000"), ("a-2", "甲二", "3001")],
                                         visible=2, end=2),
                            resource_id=2001, total=2, visible=2, materialized=(0, 2),
                            selected_key="a-1")
        second = CatalogPeer(catalog_text([("b-1", "乙一", "4000"), ("b-2", "乙二", "4001")],
                                          visible=2, end=2),
                             resource_id=2002, total=2, visible=2, materialized=(0, 2),
                             selected_key="b-1")
        peer = TwoCatalogPeer(first, second)
        summary = client.summarize_context(peer.get_context())
        self.assertEqual(len(summary["collection_indexes"]), 2)
        # Neither window collection may be answered by whichever catalog was
        # declared last; the caller has to choose a resource id.
        for entry in summary["window"]["collections"]:
            self.assertIsNone(entry["catalog_resource_id"])
            self.assertEqual(entry["catalog_resource_ids"], ["2001", "2002"])
        self.assertTrue(any("same collection name" in item for item in summary["limited_return"]))
        one = client.read_collection_index(peer, 2001, segment_bytes=32)
        two = client.read_collection_index(peer, 2002, segment_bytes=32)
        self.assertEqual([row["key"] for row in one["index"]["rows"]], ["a-1", "a-2"])
        self.assertEqual([row["key"] for row in two["index"]["rows"]], ["b-1", "b-2"])

    def test_distinct_collections_keep_their_own_catalog(self):
        left = CatalogPeer(catalog_text([("l-1", "左一", "3000")], collection="left-list",
                                        visible=1, end=1),
                           resource_id=2001, collection="left-list", total=1, visible=1,
                           materialized=(0, 1), selected_key="l-1")
        right = CatalogPeer(catalog_text([("r-1", "右一", "4000")], collection="right-list",
                                         visible=1, end=1),
                            resource_id=2002, collection="right-list", total=1, visible=1,
                            materialized=(0, 1), selected_key="r-1")
        summary = client.summarize_context(TwoCatalogPeer(left, right).get_context())
        resolved = {entry["id"]: entry["catalog_resource_id"]
                    for entry in summary["window"]["collections"]}
        self.assertEqual(resolved, {"left-list": "2001", "right-list": "2002"})
        self.assertFalse(any("same collection name" in item for item in summary["limited_return"]))

    def test_known_project_resource_is_not_a_catalog_while_unknown_id_stays_unknown(self):
        peer = ProjectResourcePeer(catalog_text(sample_rows(3), visible=3, end=3), visible=3)
        project = client.read_collection_index(peer, 2000)
        self.assertEqual(project["outcome"], "refused")
        self.assertEqual(project["reason"], "not_a_collection_index")
        self.assertIsNone(project["index"])
        self.assertEqual(project["bytes_read"], 0)
        self.assertEqual(project["next_read"], "context-summary")
        unknown = client.read_collection_index(peer, 999999)
        self.assertEqual(unknown["outcome"], "refused")
        self.assertEqual(unknown["reason"], "unknown_collection_resource")
        catalog = client.read_collection_index(peer, 2001, segment_bytes=32)
        self.assertEqual(catalog["outcome"], "complete")
        self.assertEqual([row["key"] for row in catalog["index"]["rows"]],
                         ["asset-0000", "asset-0001", "asset-0002"])


    def test_catalog_name_matching_no_window_collection_is_named_not_silently_unlinked(self):
        # A real consumer declared its catalog "motion_lanes" while the window
        # collection semantic id stayed "motion-scroll". Both declarations are
        # well formed, so nothing may guess a link; the summary has to name the
        # mismatch and the invariant instead of leaving a bare null.
        rows = [("lane-00", "轨迹 0", "8401"), ("lane-01", "轨迹 1", "8401")]
        text = catalog_text(rows, collection="motion_lanes", visible=2, end=1,
                            selected=["lane-00"], version=0)
        peer = CatalogPeer(text, resource_id=8402, version=0, collection="motion_lanes",
                           total=2, visible=2, materialized=(0, 1), selected_key="lane-00",
                           window_collection_id="motion-scroll")
        summary = client.summarize_context(peer.get_context())
        collection = summary["window"]["collections"][0]
        self.assertEqual(collection["id"], "motion-scroll")
        self.assertIsNone(collection["catalog_resource_id"])
        self.assertEqual(collection["catalog_resource_ids"], [])
        named = [item for item in summary["limited_return"] if "motion_lanes" in item]
        self.assertTrue(named, summary["limited_return"])
        self.assertIn("8402", named[0])
        self.assertIn("motion-scroll", named[0])
        self.assertIn("semantic id", named[0])
        # The catalog itself stays readable by its own resource id.
        self.assertEqual(summary["collection_indexes"][0]["read_catalog"], "collection-index 8402")
        catalog = client.read_collection_index(peer, 8402, segment_bytes=32)
        self.assertEqual(catalog["outcome"], "complete")
        self.assertEqual([row["key"] for row in catalog["index"]["rows"]], ["lane-00", "lane-01"])

    def test_matching_catalog_and_window_names_produce_no_mismatch_hint(self):
        peer = CatalogPeer(catalog_text(sample_rows(3), visible=3, end=2), visible=3)
        summary = client.summarize_context(peer.get_context())
        self.assertEqual(summary["window"]["collections"][0]["catalog_resource_id"], "2001")
        self.assertFalse(any("semantic id" in item for item in summary["limited_return"]),
                         summary["limited_return"])

    def test_r25_nonvirtual_catalog_routes_by_its_published_window_identity(self):
        # Frozen r25 RED: RESOURCE 2001 explicitly publishes entity/region,
        # nonvirtual materialization, and a live windowTarget. Its target's
        # directed projection contains the same-name WINDOW_NODE (reviewed
        # r25 07-library-projection); there is no WINDOW_COLLECTION row.
        target = "cjgui_application_9409039289344801281_1_window_1"
        text = catalog_text([("note-a", "发布清单", "3001")],
                            collection="workspace-list-pane-catalog", total=32,
                            visible=32, start=0, end=32, selected=["note-a"])
        peer = CatalogPeer(
            text, collection="workspace-list-pane-catalog", total=32, visible=32,
            materialized=(0, 32), selected_key="note-a", include_window_collection=False,
            projection_state="NONE", actions=("GET_CONTEXT", "GET_WINDOW_CONTEXT"),
            resource_fields={"entity": "notes", "region": "catalog",
                             "materialization": "nonvirtual", "windowTarget": target})
        summary = client.summarize_context(peer.get_context())
        entry = summary["collection_indexes"][0]
        location = entry["window_location"]
        self.assertEqual(location["target"], target)
        self.assertEqual(location["entity"], "notes")
        self.assertEqual(location["region"], "catalog")
        self.assertEqual(location["materialization"], "nonvirtual")
        self.assertEqual(location["window_context_state"], "available")
        self.assertEqual(location["read_window_context"], f"window-context {target}")
        self.assertIn(f"window-context {target}", summary["next_reads"])
        self.assertNotIn("window-targets", summary["next_reads"])
        self.assertFalse(any("only addressable by its own resource id" in item
                             for item in summary["limited_return"]))
        self.assertFalse(any("no live scene is published for the app" in item
                             for item in summary["limited_return"]))

    def test_catalog_name_alone_does_not_invent_a_window_location(self):
        text = catalog_text(sample_rows(2), collection="notes", visible=2, end=2)
        peer = CatalogPeer(text, collection="notes", actions=("GET_CONTEXT", "GET_WINDOW_CONTEXT"),
                           include_window_collection=False)
        summary = client.summarize_context(peer.get_context())
        self.assertIsNone(summary["collection_indexes"][0].get("window_location"))
        self.assertNotIn("window-context notes", summary["next_reads"])

    def test_published_catalog_target_does_not_bypass_window_context_permission(self):
        target = "published-window-1"
        text = catalog_text(sample_rows(1), collection="notes", visible=1, end=1)
        peer = CatalogPeer(text, collection="notes", actions=("GET_CONTEXT",),
                           include_window_collection=False,
                           resource_fields={"entity": "notes", "region": "catalog",
                                            "materialization": "nonvirtual",
                                            "windowTarget": target})
        summary = client.summarize_context(peer.get_context())
        location = summary["collection_indexes"][0]["window_location"]
        self.assertEqual(location["target"], target)
        self.assertEqual(location["window_context_state"], "unavailable")
        self.assertIsNone(location["read_window_context"])
        self.assertNotIn(f"window-context {target}", summary["next_reads"])

    def test_published_catalog_target_uses_verification_entry_when_permission_is_unknown(self):
        target = "published-window-unknown"
        text = catalog_text(sample_rows(1), collection="notes", visible=1, end=1)
        peer = CatalogPeer(text, collection="notes",
                           resource_fields={"entity": "notes", "region": "catalog",
                                            "materialization": "nonvirtual",
                                            "windowTarget": target})
        summary = client.summarize_context(peer.get_context())
        location = summary["collection_indexes"][0]["window_location"]
        self.assertEqual(location["target"], target)
        self.assertEqual(location["window_context_state"], "unknown")
        self.assertIn("verification entry", location["read_window_context"])
        self.assertIn(location["read_window_context"], summary["next_reads"])

    def test_bundled_help_states_the_catalog_serving_preconditions(self):
        # The SDK export replaces this directory's README with a short stub, so the
        # bundled client help is the only distributed place where a consumer can
        # learn why a declared catalog leaves the app publishing no descriptor.
        choices = {}
        for action in client.parser()._actions:
            if isinstance(getattr(action, "choices", None), dict):
                choices.update(action.choices)
        help_text = choices["collection-index"].format_help()
        for fact in ("enableRangeReads", "READ_RANGE", "collection_indexes", "semantic id",
                     "windowTarget", "window_location", "GET_WINDOW_CONTEXT",
                     "GET_WINDOW_TARGETS", "max-bytes", "limited", "catalog version"):
            self.assertIn(fact, help_text)

    def test_summary_does_not_recommend_window_enumeration_when_not_declared(self):
        # 复核反例 69f381cf：单窗连接未声明 GET_WINDOW_TARGETS（实际 exit5/
        # unauthorized_action），概览不得把 window-targets/window-context 写成
        # 必走下一步；应指向本响应已包含的 WINDOW_* 投影。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_GENERATED_UI"))
        summary = client.summarize_context(peer.get_context())
        joined = " ".join(summary["next_reads"])
        self.assertNotIn("window-targets", joined)
        self.assertNotIn("window-context", joined)
        self.assertIn("not declared", summary["target_identity"]["window_targets"])
        # 投影存在的说明在详情读取（window_context）指引上：本响应带 WINDOW_* 行。
        self.assertIn("already part of this digest",
                      summary["target_identity"]["window_context"])

    def test_summary_recommends_window_enumeration_when_declared(self):
        # 声明了 GET_WINDOW_TARGETS 的多窗口连接：真实发现入口保持推荐。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_WINDOW_TARGETS"))
        summary = client.summarize_context(peer.get_context())
        self.assertIn("window-targets", summary["next_reads"])
        # 复核反例A：可枚举不代表可读详情——未声明 GET_WINDOW_CONTEXT 不推荐。
        self.assertNotIn("window-context", summary["next_reads"])
        self.assertIn("not declared", summary["target_identity"]["window_context"])

    def test_summary_marks_window_enumeration_unknown_without_action_rows(self):
        # 旧/有限响应没有任何 ACTION 行：不能虚报可用，标未知并给验证入口。
        peer = CatalogPeer(catalog_text(sample_rows(2), visible=2, end=2), declare=False)
        summary = client.summarize_context(peer.get_context())
        joined = " ".join(summary["next_reads"])
        # 无 ACTION 行：每个窗口操作独立标 unknown，各自给验证入口，不虚报可用。
        self.assertIn("window-targets (verification entry; availability unknown", joined)
        self.assertIn("window-context <target from window-targets> (verification entry", joined)
        self.assertIn("unknown", summary["target_identity"]["window_targets"])
        self.assertIn("unknown", summary["target_identity"]["window_context"])


    def test_summary_recommends_enumeration_but_not_context_read_when_only_enumeration_declared(self):
        # 复核反例A：GET_WINDOW_TARGETS 与 GET_WINDOW_CONTEXT 分别授权，
        # 只声明枚举时不得把详情读取写成可用。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_WINDOW_TARGETS", "GET_GENERATED_UI"),
                           action_count=3)
        summary = client.summarize_context(peer.get_context())
        self.assertIn("window-targets", summary["next_reads"])
        self.assertNotIn("window-context", summary["next_reads"])
        self.assertIn("not declared", summary["target_identity"]["window_context"])

    def test_summary_does_not_claim_live_projection_when_window_projection_is_none(self):
        # 复核反例B：WINDOW_PROJECTION NONE 不得说成摘要已含 live 投影。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT",), action_count=1,
                           projection_state="NONE")
        summary = client.summarize_context(peer.get_context())
        hint = summary["target_identity"]["window_context"]
        self.assertIn("WINDOW_PROJECTION is NONE", hint)
        self.assertNotIn("already part of this digest", hint)

    def test_summary_marks_window_ops_unknown_when_action_count_disagrees(self):
        # 复核反例C：ACTIONS 计数与实际行数不符 → 未见动作只能标 unknown。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT",), action_count=6)
        summary = client.summarize_context(peer.get_context())
        joined = " ".join(summary["next_reads"])
        self.assertIn("window-targets (verification entry; availability unknown", joined)
        self.assertIn("window-context", joined)
        self.assertIn("disagrees", summary["target_identity"]["window_targets"])

    def test_summary_marks_window_ops_unknown_when_truncated(self):
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT",), action_count=1, truncated=True)
        summary = client.summarize_context(peer.get_context())
        self.assertIn("unknown", summary["target_identity"]["window_targets"])
        self.assertIn("truncated", summary["target_identity"]["window_targets"])

    def test_generated_targets_entry_appears_when_generated_ui_declared(self):
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_GENERATED_UI"), action_count=2)
        summary = client.summarize_context(peer.get_context())
        self.assertIn("generated-targets", summary["next_reads"])
        hint = summary["target_identity"]["generated_ui_targets"]
        self.assertIn("distinct from window-targets", hint)
        self.assertIn("explicit --target", hint)
        self.assertNotIn("operation_resource_id", summary["target_identity"]["invoke_target_rule"])

    def test_generated_read_guidance_discovers_binding_before_details(self):
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_GENERATED_UI"), action_count=2)
        summary = client.summarize_context(peer.get_context())
        reads = summary["next_reads"]
        discovery = reads.index("generated-targets")
        self.assertIn("generated-fields --target", reads[discovery + 1])
        self.assertNotIn("generated-capabilities", reads)
        self.assertIn("targeted_generated_ui_unavailable", summary["target_identity"]["generated_ui_targets"])

    def test_generated_targets_entry_absent_when_not_declared(self):
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT",), action_count=1)
        summary = client.summarize_context(peer.get_context())
        joined = " ".join(summary["next_reads"])
        self.assertNotIn("generated-targets", joined)
        self.assertIn("not declared", summary["target_identity"]["generated_ui_targets"])

    def test_parse_generated_ui_targets_structures_target_rows(self):
        response = client.SharedOperationResponse(
            protocol=client.PROTOCOL, kind="GENERATED_UI_TARGETS",
            entries=(("TARGET", ("tok-a", "label-a", "window=1", "region=ra", "version=3")),
                     ("TARGET", ("tok-b", "", "window=1", "region=rb", "version=1"))),
            raw="")
        parsed = client.parse_generated_ui_targets(response)
        self.assertEqual(parsed["kind"], "GENERATED_UI_TARGETS")
        self.assertEqual(parsed["count"], 2)
        self.assertEqual(parsed["targets"][0]["target"], "tok-a")
        self.assertEqual(parsed["targets"][0]["region"], "ra")
        self.assertEqual(parsed["targets"][0]["version"], 3)
        self.assertEqual(parsed["targets"][1]["version"], 1)

    def test_parse_generated_ui_targets_keeps_named_refusal(self):
        response = client.SharedOperationResponse(
            protocol=client.PROTOCOL, kind="ERROR",
            entries=(("ERROR", ("targeted_generated_ui_unavailable",)),),
            raw="")
        parsed = client.parse_generated_ui_targets(response)
        self.assertEqual(parsed["kind"], "ERROR")
        self.assertEqual(parsed["reason"], "targeted_generated_ui_unavailable")
        self.assertEqual(parsed["targets"], [])


    def test_context_declared_with_returned_target_uses_that_identity(self):
        # §30.2：详情已声明且响应有合法 WINDOW_TARGET——直接用公开身份，
        # 不要求先枚举（RED：r21 实现固定指向 window-targets）。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_WINDOW_CONTEXT"), action_count=2,
                           window_target="win-token-7")
        summary = client.summarize_context(peer.get_context())
        self.assertIn("window-context win-token-7", summary["next_reads"])
        self.assertIn("win-token-7", summary["target_identity"]["window_context"])
        self.assertIn("WINDOW_TARGET", summary["target_identity"]["window_context"])
        self.assertNotIn("window-targets", summary["target_identity"]["window_context"])

    def test_context_declared_without_identity_points_at_available_enumeration(self):
        # 详情已声明、无身份、目录可用：先枚举取真实 token 再读详情。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_WINDOW_TARGETS", "GET_WINDOW_CONTEXT"),
                           action_count=3)
        summary = client.summarize_context(peer.get_context())
        self.assertIn("window-targets", summary["next_reads"])
        self.assertIn("enumerate a real token first",
                      summary["target_identity"]["window_context"])

    def test_context_declared_without_identity_or_enumeration_states_the_gap(self):
        # §30.2：详情能力存在，但本响应缺可用目标身份且枚举未声明——如实说明，
        # 不把未授权目录写成必经路径（RED：r21 实现仍指向 window-targets）。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_WINDOW_CONTEXT"), action_count=2)
        summary = client.summarize_context(peer.get_context())
        hint = summary["target_identity"]["window_context"]
        self.assertIn("declared on this connection", hint)
        self.assertIn("no usable window target identity", hint)
        joined = " ".join(summary["next_reads"])
        self.assertNotIn("window-context <target from window-targets>", joined)
        self.assertNotIn("window-targets", joined)

    def test_none_projection_never_claims_window_rows_are_served(self):
        # 复核反例②：NONE 与『窗口内容由 WINDOW_* 行提供』不得同段共存。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT",), action_count=1,
                           projection_state="NONE")
        summary = client.summarize_context(peer.get_context())
        limited = " ".join(summary.get("limited_return") or [])
        self.assertNotIn("WINDOW_* rows", limited)
        self.assertNotIn("served through", limited)
        self.assertIn("NONE", limited)

    def test_published_projection_still_claims_window_rows_are_served(self):
        # 共用判断的正控：确有投影行时保留原有指路。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT",), action_count=1,
                           projection_state="PUBLISHED")
        summary = client.summarize_context(peer.get_context())
        limited = " ".join(summary.get("limited_return") or [])
        self.assertIn("served through this context's WINDOW_* rows", limited)

    def test_missing_identity_is_not_reported_as_unauthorized(self):
        # §32 反例①：详情已声明、枚举未声明、无 WINDOW_TARGET。主提示说缺
        # 身份时，limited_return 不得因两条命令均无而改口“两项均未声明”。
        # 期望来自协议：完整动作表声明了 GET_WINDOW_CONTEXT 就是已授权事实。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_WINDOW_CONTEXT"), action_count=2,
                           projection_state="NONE")
        summary = client.summarize_context(peer.get_context())
        limited = " ".join(summary.get("limited_return") or [])
        self.assertNotIn("window context read are not declared", limited)
        self.assertNotIn("(GET_WINDOW_CONTEXT) are not declared", limited)
        self.assertIn("GET_WINDOW_CONTEXT) is declared", limited)
        self.assertIn("no usable window target identity", limited)
        self.assertNotIn("window-targets", " ".join(summary["next_reads"]))

    def test_both_unavailable_statement_only_when_both_states_unavailable(self):
        # “两项均未声明”的正控：完整表两个操作都缺席才允许该表述。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT",), action_count=1,
                           projection_state="NONE")
        summary = client.summarize_context(peer.get_context())
        limited = " ".join(summary.get("limited_return") or [])
        self.assertIn("window enumeration and window context read are not declared", limited)

    def test_unknown_enumeration_never_becomes_a_sure_detail_plan(self):
        # §32 反例②：详情已声明、动作表不完整（枚举 unknown）、无身份。
        # 带 unknown 标签的目录验证入口不得提升为确定的“先枚举再读”计划。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_WINDOW_CONTEXT"), action_count=3,
                           truncated=True, projection_state="NONE")
        summary = client.summarize_context(peer.get_context())
        detail_reads = [s for s in summary["next_reads"] if s.startswith("window-context ")]
        for entry in detail_reads:
            self.assertTrue("unknown" in entry.lower() or "conditional" in entry.lower(),
                            entry)
        self.assertNotIn("window-context <id from window-targets>", summary["next_reads"])
        hint = summary["target_identity"]["window_context"]
        self.assertIn("unknown", hint.lower())
        self.assertIn("declared", hint)
        limited = " ".join(summary.get("limited_return") or [])
        self.assertNotIn("window context read are not declared", limited)

    def test_unknown_detail_verification_uses_returned_public_identity(self):
        # §33.2 unknown 行：验证也须具备公开目标身份——响应已返回
        # WINDOW_TARGET 时，验证入口用该真实 token，不用占位符。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT",), action_count=2, truncated=True,
                           window_target="win-token-9")
        summary = client.summarize_context(peer.get_context())
        joined = " ".join(summary["next_reads"])
        self.assertIn("window-context win-token-9 (verification entry", joined)
        self.assertNotIn("<target from window-targets>", joined)
        self.assertIn("win-token-9", summary["target_identity"]["window_context"])
        self.assertIn("unknown", summary["target_identity"]["window_context"])

    def test_unknown_detail_without_identity_explains_discovery(self):
        # §33.2 unknown 行：缺身份时先说明/发现身份。枚举已声明→指向真实
        # token 的发现；枚举也 unknown→发现本身只是验证入口。
        peer = CatalogPeer(catalog_text(sample_rows(4), visible=4, end=2), visible=4,
                           actions=("GET_CONTEXT", "GET_WINDOW_TARGETS"), action_count=3,
                           truncated=True)
        summary = client.summarize_context(peer.get_context())
        hint = summary["target_identity"]["window_context"]
        self.assertIn("unknown", hint)
        self.assertIn("obtain a real", hint)
        self.assertIn("window-targets", hint)
        peer2 = CatalogPeer(catalog_text(sample_rows(2), visible=2, end=2), declare=False)
        summary2 = client.summarize_context(peer2.get_context())
        hint2 = summary2["target_identity"]["window_context"]
        self.assertIn("unknown", hint2)
        self.assertIn("verification entry", hint2)


if __name__ == "__main__":
    unittest.main()

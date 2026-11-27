#!/usr/bin/env python3
"""Contract tests for the additive UI-document readiness block of a snapshot.

The host publishes six optional lines BEFORE the region snapshot's own `END`.
These tests pin the typed projection (state/reason/presence/scene idleness/
session identity), the single `submittable` rule, the conservative defaults of a
partial block, and that an older host without the block still parses unchanged.
"""

from __future__ import annotations

import dataclasses
import sys
import unittest
from pathlib import Path

MODULE_DIR = Path(__file__).resolve().parent
if str(MODULE_DIR) not in sys.path:
    sys.path.insert(0, str(MODULE_DIR))

import client  # noqa: E402
import cjgui_generated_client as generated  # noqa: E402


def response(body: str) -> client.SharedOperationResponse:
    return client.parse_response(body)


def readiness_lines(*, state: str = "ready", reason: str = "startup_settled",
                    present: int = 1, idle: int = 1, project: str = "alpha",
                    generation: int = 3) -> list[str]:
    return [
        f"UI_DOCUMENT_STATE {state}",
        f"UI_DOCUMENT_REASON {reason}",
        f"UI_DOCUMENT_PRESENT {present}",
        f"REGION_SCENE_IDLE {idle}",
        f"SESSION_PROJECT_ID {project}",
        f"SESSION_GENERATION {generation}",
    ]


def snapshot_body(*, readiness: list[str] | None = None, kind: str = "GENERATED_UI_SNAPSHOT",
                  target: str | None = None, cursor: int = 9) -> str:
    lines = [
        f"PROTOCOL {client.PROTOCOL}",
        f"KIND {kind}",
        "ENDPOINT_EPOCH 7",
        "ENDPOINT_INSTANCE test-endpoint",
        "ENDPOINT_BIND_GENERATION 7",
        "PAYLOAD_LENGTH 400",
    ]
    if target is not None:
        lines.append(f"TARGET {target}")
    lines.extend([
        "STREAM_EPOCH 1",
        "STREAM_IDENTITY session-1",
        f"CURSOR {cursor}",
        "OWNER_FIELD_REVISION 12",
        "OWNER_DRAFT_REVISION 3",
        "BINDING_REVISION 21",
        "ACCEPTED_STRUCTURE_VERSION 4",
        "CANDIDATE_TOKEN 0",
        "CANDIDATE_STATE none",
        "WINDOW_ACCEPTED_SCENE_VERSION 44",
        "WINDOW_GEOMETRY_REVISION 55",
        "WINDOW_INTERACTION_REVISION 66",
        "INSTANCE_REVISION 77",
        "RESOURCE_REVISION 5",
        "STYLE_REVISION 2",
        "OWNER_PENDING_SCENE 0",
        "STRUCTURE_CANDIDATE_PENDING 0",
        "SNAPSHOT_EFFECT accepted=8 actual=unblurred reason=budget",
        "SNAPSHOT_PLATFORM accent=system source=system color=srgb8",
        "SNAPSHOT_FIELD FIELD label 81001 DRAFT_HEX 41 VERSION 3",
        "SNAPSHOT_FIELD END",
        "SNAPSHOT_STRUCTURE GENERATED_UI_STRUCTURE 1",
        "SNAPSHOT_STRUCTURE NODE 1 root vertical",
        "SNAPSHOT_STRUCTURE END",
        "SNAPSHOT_INSTANCE INSTANCE edit element=root role=field id=812001 kind=textInput "
        "semantic=edit field=label action=- visible=1 bounds=0,0,10,10 label_hex=41",
        "SNAPSHOT_STYLE STYLE panel_accent background=#e63333ff",
    ])
    if readiness:
        lines.extend(readiness)
    # The region payload ends with its own END; the transport appends the outer one.
    lines.extend(["END", "END"])
    return "\n".join(lines)


class ReadinessParsingTests(unittest.TestCase):
    def test_full_block_projects_every_host_fact(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(readiness=readiness_lines())))
        readiness = snapshot.document_readiness
        self.assertIsNotNone(readiness)
        self.assertEqual(readiness.state, "ready")
        self.assertEqual(readiness.reason, "startup_settled")
        self.assertTrue(readiness.present)
        self.assertTrue(readiness.region_scene_idle)
        self.assertEqual(readiness.project_id, "alpha")
        self.assertEqual(readiness.generation, 3)
        self.assertTrue(readiness.submittable)

    def test_absent_document_with_idle_region_accepts_the_first_structure(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(readiness=readiness_lines(
            state="absent", reason="no_ui_document", present=0))))
        readiness = snapshot.document_readiness
        self.assertEqual(readiness.state, "absent")
        self.assertEqual(readiness.reason, "no_ui_document")
        self.assertFalse(readiness.present)
        self.assertTrue(readiness.submittable)

    def test_loading_region_is_not_submittable_even_when_idle(self) -> None:
        for reason in ("host_startup_pending", "startup_in_flight"):
            with self.subTest(reason=reason):
                snapshot = generated.parse_generated_snapshot(response(snapshot_body(
                    readiness=readiness_lines(state="loading", reason=reason, present=0))))
                readiness = snapshot.document_readiness
                self.assertEqual(readiness.state, "loading")
                self.assertTrue(readiness.region_scene_idle)
                self.assertFalse(readiness.submittable)

    def test_failed_startup_keeps_its_named_reason_and_is_not_submittable(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(readiness=readiness_lines(
            state="failed", reason="ui_document_digest_mismatch"))))
        readiness = snapshot.document_readiness
        self.assertEqual(readiness.state, "failed")
        self.assertEqual(readiness.reason, "ui_document_digest_mismatch")
        self.assertFalse(readiness.submittable)

    def test_busy_region_scene_blocks_a_ready_document(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(
            readiness=readiness_lines(idle=0))))
        readiness = snapshot.document_readiness
        self.assertEqual(readiness.state, "ready")
        self.assertFalse(readiness.region_scene_idle)
        self.assertFalse(readiness.submittable)

    def test_absent_document_with_busy_scene_is_not_submittable(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(readiness=readiness_lines(
            state="absent", reason="no_ui_document", present=0, idle=0))))
        self.assertFalse(snapshot.document_readiness.submittable)

    def test_document_saved_reason_is_carried_verbatim(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(readiness=readiness_lines(
            reason="document_saved", generation=4))))
        self.assertEqual(snapshot.document_readiness.reason, "document_saved")
        self.assertEqual(snapshot.document_readiness.generation, 4)
        self.assertTrue(snapshot.document_readiness.submittable)

    def test_unpublished_state_is_carried_but_never_submittable(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(readiness=readiness_lines(
            state="saving"))))
        self.assertEqual(snapshot.document_readiness.state, "saving")
        self.assertFalse(snapshot.document_readiness.submittable)

    def test_legacy_host_without_the_block_reports_none(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body()))
        self.assertIsNone(snapshot.document_readiness)

    def test_state_line_alone_defaults_conservatively(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(
            readiness=["UI_DOCUMENT_STATE ready"])))
        readiness = snapshot.document_readiness
        self.assertEqual(readiness.state, "ready")
        self.assertEqual(readiness.reason, "none")
        self.assertFalse(readiness.present)
        self.assertFalse(readiness.region_scene_idle)
        self.assertEqual(readiness.project_id, "none")
        self.assertEqual(readiness.generation, 0)
        self.assertFalse(readiness.submittable)

    def test_idle_line_alone_never_widens_submission(self) -> None:
        snapshot = generated.parse_generated_snapshot(response(snapshot_body(
            readiness=["REGION_SCENE_IDLE 1", "SESSION_PROJECT_ID alpha", "SESSION_GENERATION 2"])))
        self.assertIsNone(snapshot.document_readiness)

    def test_malformed_readiness_tokens_are_protocol_errors(self) -> None:
        for line in ("REGION_SCENE_IDLE maybe", "UI_DOCUMENT_PRESENT 2", "SESSION_GENERATION abc"):
            with self.subTest(line=line):
                with self.assertRaises(generated.GeneratedUiError):
                    generated.parse_generated_snapshot(response(snapshot_body(
                        readiness=["UI_DOCUMENT_STATE ready", line])))

    def test_readiness_is_frozen(self) -> None:
        readiness = generated.parse_generated_snapshot(response(snapshot_body(
            readiness=readiness_lines()))).document_readiness
        with self.assertRaises(dataclasses.FrozenInstanceError):
            readiness.state = "absent"


class SnapshotCompatibilityTests(unittest.TestCase):
    def test_existing_snapshot_facts_and_sections_are_unchanged(self) -> None:
        legacy = generated.parse_generated_snapshot(response(snapshot_body()))
        current = generated.parse_generated_snapshot(response(snapshot_body(readiness=readiness_lines())))
        for name in ("stream_epoch", "stream_identity", "cursor", "endpoint", "owner_field_revision",
                     "owner_draft_revision", "binding_revision", "accepted_structure_version",
                     "candidate_token", "candidate_state", "window_accepted_scene_version",
                     "window_geometry_revision", "window_interaction_revision", "instance_revision",
                     "resource_revision", "style_revision", "owner_pending_scene",
                     "structure_candidate_pending", "fields_text", "structure_text", "instances_text",
                     "styles_text", "effects_text", "platform_text"):
            with self.subTest(field=name):
                self.assertEqual(getattr(legacy, name), getattr(current, name))
        self.assertEqual(current.cursor, 9)
        self.assertEqual(current.endpoint.describe(), "test-endpoint-7")
        self.assertEqual(current.accepted_structure_version, 4)
        self.assertIn("FIELD label 81001", current.fields_text)
        self.assertIn("NODE 1 root vertical", current.structure_text)
        self.assertIn("INSTANCE edit", current.instances_text)
        self.assertIn("STYLE panel_accent", current.styles_text)
        self.assertNotIn("UI_DOCUMENT_STATE", current.structure_text)
        self.assertEqual(legacy, dataclasses.replace(current, document_readiness=None))

    def test_new_field_is_last_and_positional_callers_keep_working(self) -> None:
        fields = dataclasses.fields(generated.GeneratedSnapshot)
        self.assertEqual(fields[-1].name, "document_readiness")
        self.assertIsNone(fields[-1].default)
        legacy = generated.parse_generated_snapshot(response(snapshot_body()))
        values = tuple(getattr(legacy, item.name) for item in fields)
        self.assertEqual(generated.GeneratedSnapshot(*values), legacy)
        self.assertEqual(generated.GeneratedSnapshot(*values[:-1]), legacy)
        self.assertIsNone(generated.GeneratedSnapshot(*values[:-1]).document_readiness)


class SessionReadinessTests(unittest.TestCase):
    def test_endpoint_and_target_snapshots_share_one_readiness_projection(self) -> None:
        class FakeClient:
            descriptor = {"capability": "cap"}

            def request(self, payload, **kwargs):
                command = payload.splitlines()[2]
                if command.startswith("GET_GENERATED_UI_TARGET_SNAPSHOT"):
                    return response(snapshot_body(readiness=readiness_lines(state="loading",
                                                                            reason="startup_in_flight"),
                                                  kind="GENERATED_UI_TARGET_SNAPSHOT",
                                                  target="region-a"))
                return response(snapshot_body(readiness=readiness_lines()))

        session = generated.GeneratedUiSession(FakeClient())
        endpoint_snapshot = session.snapshot()
        self.assertTrue(endpoint_snapshot.document_readiness.submittable)
        self.assertEqual(session.observation_anchor().cursor, 9)

        target_session = generated.GeneratedUiTargetSession(session, "region-a")
        target_snapshot = target_session.snapshot()
        self.assertEqual(target_snapshot.document_readiness.state, "loading")
        self.assertEqual(target_snapshot.document_readiness.reason, "startup_in_flight")
        self.assertFalse(target_snapshot.document_readiness.submittable)
        self.assertEqual(target_session.observation_anchor().cursor, 9)
        self.assertTrue(session.snapshot().document_readiness.submittable)

    def test_target_snapshot_without_the_block_stays_none(self) -> None:
        class LegacyClient:
            descriptor = {"capability": "cap"}

            def request(self, payload, **kwargs):
                return response(snapshot_body(kind="GENERATED_UI_TARGET_SNAPSHOT", target="region-a"))

        session = generated.GeneratedUiSession(LegacyClient())
        self.assertIsNone(session.target_snapshot("region-a").document_readiness)
        self.assertIsNone(generated.GeneratedUiTargetSession(session, "region-a")
                          .snapshot().document_readiness)


if __name__ == "__main__":
    unittest.main()
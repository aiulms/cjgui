#!/usr/bin/env python3
"""Ticket classification tests over a REAL AF_UNIX server.

The holder owns the attempt; these tests pin how the PUBLIC typed client reads
that ownership back and how it distinguishes the outcomes a model-driven bridge
must not conflate:

* PENDING until the endpoint settles the ticket, then ACCEPTED;
* SUPERSEDED for an attempt that was replaced before the scene accepted it;
* REJECTED keeps the attempt's own reason/path;
* UNKNOWN for a token outside the holder's bounded table;
* `accepted_then_replaced` for a ticket that WAS accepted and whose structure a
  later candidate replaced — the terminal state stays ACCEPTED;
* a response from ANOTHER endpoint epoch is `endpoint_replaced`, and a closed
  endpoint is `endpoint_unavailable`; neither is a business rejection.

Target-bound tickets (r12): a typed ticket keeps the runtime target it was
submitted against, together with the endpoint and the token. Sibling targets
hand out the SAME token number for the same endpoint (captured r11 production
receipts below), so a wrong-target sub-session must refuse the ticket BEFORE
any request instead of answering it with its own same-numbered candidate.

The peer is a real socket peer (no mocking of exchange/read_frame/socket), and it
records the exact bytes it read for each request.
"""

from __future__ import annotations

import os
import socket
import sys
import tempfile
import threading
import time
import unittest
from dataclasses import replace
from pathlib import Path

MODULE_DIR = Path(__file__).resolve().parent
if str(MODULE_DIR) not in sys.path:
    sys.path.insert(0, str(MODULE_DIR))

import client  # noqa: E402
import cjgui_generated_client as generated  # noqa: E402


def read_framed(connection: socket.socket) -> str:
    received = bytearray()
    while b"\n" not in received:
        chunk = connection.recv(4096)
        if not chunk:
            raise ConnectionError("peer closed before the request header")
        received.extend(chunk)
    header, payload = bytes(received).split(b"\n", 1)
    expected = int(header)
    while len(payload) < expected:
        chunk = connection.recv(4096)
        if not chunk:
            raise ConnectionError("peer closed before the request payload")
        payload += chunk
    return payload.decode("utf-8")


def write_descriptor(directory: Path, socket_path: Path, endpoint_epoch: int) -> Path:
    descriptor_path = directory / "connection.cjgui"
    descriptor = "\n".join(
        [
            f"PROTOCOL {client.PROTOCOL}",
            f"SOCKET_PATH_UTF8_HEX {len(os.fsencode(socket_path))} {os.fsencode(socket_path).hex().upper()}",
            "CAPABILITY_UTF8_HEX 5 746F6B656E",
            "CALLER_UTF8_HEX 6 7075626C6963",
            f"ENDPOINT_EPOCH {endpoint_epoch}",
            "ENDPOINT_INSTANCE test-endpoint",
            f"ENDPOINT_BIND_GENERATION {endpoint_epoch}",
            "END",
        ]
    )
    descriptor_path.write_text(descriptor, encoding="utf-8")
    descriptor_path.chmod(0o600)
    return descriptor_path


def candidate_reply(token: int, *, terminal: str, scene: str = "none", reason: str = "none",
                    path: str = "none", accepted_version: int = 0, current_accepted: int = 0,
                    pending: int = 0, endpoint_epoch: int = 7) -> str:
    return "\n".join(
        [
            f"PROTOCOL {client.PROTOCOL}",
            "KIND GENERATED_UI_CANDIDATE",
            f"ENDPOINT_EPOCH {endpoint_epoch}",
            "ENDPOINT_INSTANCE test-endpoint",
            f"ENDPOINT_BIND_GENERATION {endpoint_epoch}",
            f"CANDIDATE_TOKEN {token}",
            f"RECEIPT generated-ui-candidate-{token}",
            "BASE_VERSION 3",
            "CANDIDATE_VERSION 4",
            f"TERMINAL_STATE {terminal}",
            f"SCENE_STATE {scene}",
            f"REASON {reason}",
            f"PATH {path}",
            f"ACCEPTED_VERSION {accepted_version}",
            f"CURRENT_ACCEPTED_TOKEN {current_accepted}",
            f"PENDING_TOKEN {pending}",
            "END",
        ]
    )


class ScriptedTicketServer:
    """Wire-compatible peer that answers each candidate read from a script."""

    def __init__(self, replies: list[str]) -> None:
        self.replies = list(replies)
        self.requests: list[str] = []
        self._directory = tempfile.TemporaryDirectory()
        directory = Path(self._directory.name)
        self.socket_path = directory / "operation.sock"
        self.descriptor_path = write_descriptor(directory, self.socket_path, 7)
        self._ready = threading.Event()
        self._stop = threading.Event()
        self._failures: list[BaseException] = []
        self._thread = threading.Thread(target=self._serve)
        self._thread.start()
        self._ready.wait(2.0)

    def _serve(self) -> None:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
                listener.bind(os.fspath(self.socket_path))
                listener.listen(8)
                listener.settimeout(0.2)
                self._ready.set()
                while not self._stop.is_set():
                    try:
                        connection, _ = listener.accept()
                    except socket.timeout:
                        continue
                    with connection:
                        payload = read_framed(connection)
                        self.requests.append(payload)
                        reply = self.replies.pop(0) if self.replies else self.replies_last
                        body = reply.encode("utf-8")
                        connection.sendall(f"{len(body)}\n".encode("ascii") + body)
        except BaseException as exc:
            self._failures.append(exc)

    replies_last = candidate_reply(1, terminal="PENDING")

    def close(self) -> None:
        self._stop.set()
        self._thread.join(2.0)
        self._directory.cleanup()
        if self._failures:
            raise self._failures[0]


class TicketTests(unittest.TestCase):
    def test_pending_then_accepted_uses_one_deadline(self) -> None:
        server = ScriptedTicketServer([
            candidate_reply(4, terminal="PENDING", scene="candidate_received", pending=4),
            candidate_reply(4, terminal="ACCEPTED", scene="scene_accepted",
                            accepted_version=4, current_accepted=4),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            ticket = generated.GeneratedCandidateTicket(4, "generated-ui-candidate-4",
                                             generated.GeneratedEndpointIdentity("test-endpoint", 7), 3, 4)
            started = time.monotonic()
            state = session.wait_for_candidate(ticket, timeout_ms=2_000, poll_ms=10)
            elapsed = time.monotonic() - started
            self.assertEqual(state.terminal_state, "ACCEPTED")
            self.assertEqual(state.scene_state, "scene_accepted")
            self.assertEqual(state.accepted_version, 4)
            self.assertFalse(state.accepted_then_replaced)
            self.assertEqual(state.endpoint_epoch, 7)
            self.assertLess(elapsed, 2.0)
            # Both reads were real requests for the ticket, nothing was replayed.
            self.assertEqual(len(server.requests), 2)
            self.assertIn("GET_GENERATED_UI_CANDIDATE 4", server.requests[0])
        finally:
            server.close()

    def test_superseded_and_rejected_keep_their_own_state(self) -> None:
        server = ScriptedTicketServer([
            candidate_reply(4, terminal="SUPERSEDED", scene="superseded_by_newer_candidate",
                            current_accepted=5),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            state = session.wait_for_candidate(4, timeout_ms=500, poll_ms=10)
            self.assertEqual(state.terminal_state, "SUPERSEDED")
            self.assertEqual(state.scene_state, "superseded_by_newer_candidate")
            self.assertFalse(state.accepted_then_replaced)
        finally:
            server.close()

        server = ScriptedTicketServer([
            candidate_reply(9, terminal="REJECTED", scene="candidate_rejected",
                            reason="malformed_node", path="1"),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            state = session.wait_for_candidate(9, timeout_ms=500, poll_ms=10)
            self.assertEqual(state.terminal_state, "REJECTED")
            self.assertEqual(state.reason, "malformed_node")
            self.assertEqual(state.path, "1")
        finally:
            server.close()

    def test_unknown_token_and_accepted_then_replaced(self) -> None:
        server = ScriptedTicketServer([
            candidate_reply(12, terminal="UNKNOWN", scene="none", current_accepted=11),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            state = session.wait_for_candidate(12, timeout_ms=500, poll_ms=10)
            self.assertEqual(state.terminal_state, "UNKNOWN")
            self.assertTrue(state.settled())
        finally:
            server.close()

        # The ticket was accepted; a LATER candidate is the accepted one now.
        server = ScriptedTicketServer([
            candidate_reply(11, terminal="ACCEPTED", scene="scene_accepted",
                            accepted_version=4, current_accepted=13),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            state = session.wait_for_candidate(11, timeout_ms=500, poll_ms=10)
            self.assertEqual(state.terminal_state, "ACCEPTED")
            self.assertTrue(state.accepted_then_replaced)
        finally:
            server.close()

    def test_endpoint_replacement_and_closed_endpoint_are_endpoint_errors(self) -> None:
        # A ticket that belongs to epoch 7 answered by an endpoint at epoch 8:
        # the attempt cannot be attributed to this endpoint any more.
        server = ScriptedTicketServer([
            candidate_reply(4, terminal="ACCEPTED", scene="scene_accepted",
                            accepted_version=4, current_accepted=4, endpoint_epoch=8),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            ticket = generated.GeneratedCandidateTicket(4, "generated-ui-candidate-4",
                generated.GeneratedEndpointIdentity("test-endpoint", 7), 3, 4)
            with self.assertRaises(generated.GeneratedUiEndpointError) as raised:
                session.wait_for_candidate(ticket, timeout_ms=500, poll_ms=10)
            self.assertEqual(raised.exception.code, "endpoint_replaced")
        finally:
            server.close()

        # The descriptor exists but no endpoint listens: an endpoint failure,
        # NOT a rejected candidate.
        with tempfile.TemporaryDirectory() as temp_dir:
            directory = Path(temp_dir)
            socket_path = directory / "gone.sock"
            descriptor_path = write_descriptor(directory, socket_path, 7)
            session = generated.GeneratedUiSession.connect(str(descriptor_path))
            with self.assertRaises(generated.GeneratedUiEndpointError) as raised:
                session.wait_for_candidate(4, timeout_ms=200, poll_ms=10)
            self.assertEqual(raised.exception.code, "endpoint_unavailable")

    def test_submit_result_exposes_the_attempt_ticket(self) -> None:
        payload = "\n".join(
            [
                "GENERATED_UI_STRUCTURE 1",
                "NODE 0 root vertical",
                "NODE 1 edit textInput field=label",
                "END",
            ]
        )
        body = "\n".join(
            [
                f"PROTOCOL {client.PROTOCOL}",
                "KIND GENERATED_UI_SUBMIT",
                "APPLIED true",
                "REASON none",
                "PATH none",
                "VERSION_BEFORE 3",
                "VERSION_AFTER 3",
                "CANDIDATE_ACCEPTED true",
                "SCENE_ACCEPTED false",
                "CANDIDATE_VERSION 4",
                "ENDPOINT_EPOCH 7",
                "ENDPOINT_INSTANCE test-endpoint",
                "ENDPOINT_BIND_GENERATION 7",
                "CANDIDATE_TOKEN 21",
                "RECEIPT generated-ui-candidate-21",
                "END",
            ]
        )
        server = ScriptedTicketServer([body])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            result = session.submit_text(payload, 3)
            self.assertEqual(result.candidate_token, 21)
            self.assertEqual(result.receipt, "generated-ui-candidate-21")
            self.assertEqual(result.endpoint_epoch, 7)
            ticket = result.ticket()
            self.assertEqual(ticket.token, 21)
            self.assertEqual(ticket.base_version, 3)
            self.assertEqual(ticket.candidate_version, 4)
            self.assertEqual(server.requests[0].split("\n")[2], "SUBMIT_GENERATED_UI 3")
            self.assertIn("NODE 1 edit textInput field=label", server.requests[0])
            self.assertEqual(len(server.requests), 1)
        finally:
            server.close()


TARGET_A = "cjgui_application_17228153035722039843_1_window_1:ext-region-a:1"
TARGET_B = "cjgui_application_17228153035722039843_1_window_1:ext-region-b:1"
TARGET_A_REOPENED = "cjgui_application_17228153035722039843_1_window_1:ext-region-a:2"


def target_candidate_reply(token: int, *, terminal: str, scene: str = "none",
                           reason: str = "none", path: str = "none",
                           accepted_version: int = 0, current_accepted: int = 0,
                           pending: int = 0) -> str:
    """Wire shape of GET_GENERATED_UI_TARGET_CANDIDATE, as captured in r11.

    Values mirror the real r11 receipts where noted; terminal states that DIFFER
    between A and B are an explicit test fixture (both real receipts were
    ACCEPTED) so the test can prove each session reads its own terminal state.
    """
    return "\n".join(
        [
            f"PROTOCOL {client.PROTOCOL}",
            "KIND GENERATED_UI_TARGET_CANDIDATE",
            "ENDPOINT_EPOCH 1",
            "ENDPOINT_INSTANCE 3c83d08a8ef18e2b0000000000000001",
            "ENDPOINT_BIND_GENERATION 1",
            f"CANDIDATE_TOKEN {token}",
            f"RECEIPT generated-ui-candidate-{token}",
            "BASE_VERSION 1",
            "CANDIDATE_VERSION 2",
            f"TERMINAL_STATE {terminal}",
            f"SCENE_STATE {scene}",
            f"REASON {reason}",
            f"PATH {path}",
            f"ACCEPTED_VERSION {accepted_version}",
            f"CURRENT_ACCEPTED_TOKEN {current_accepted}",
            f"PENDING_TOKEN {pending}",
            "END",
        ]
    )


def target_submit_reply(token: int) -> str:
    """Wire shape of SUBMIT_GENERATED_UI_TARGET, as captured in r11 (r5 evidence)."""
    return "\n".join(
        [
            f"PROTOCOL {client.PROTOCOL}",
            "KIND GENERATED_UI_SUBMIT",
            "APPLIED true",
            "REASON none",
            "PATH none",
            "VERSION_BEFORE 1",
            "VERSION_AFTER 1",
            "CANDIDATE_ACCEPTED true",
            "SCENE_ACCEPTED false",
            "CANDIDATE_VERSION 2",
            "ENDPOINT_EPOCH 1",
            "ENDPOINT_INSTANCE 3c83d08a8ef18e2b0000000000000001",
            "ENDPOINT_BIND_GENERATION 1",
            f"CANDIDATE_TOKEN {token}",
            f"RECEIPT generated-ui-candidate-{token}",
            "END",
        ]
    )


def r11_ticket(target: str, token: int = 2) -> generated.GeneratedCandidateTicket:
    """The captured r11 identity: A and B both got token 2 on the same endpoint.

    Reproduced from work/.../r11-review/cross-target-ticket-red.json, which the
    guidance replay built from the r5 production receipts.
    """
    return generated.GeneratedCandidateTicket(
        token, f"generated-ui-candidate-{token}",
        generated.GeneratedEndpointIdentity("3c83d08a8ef18e2b0000000000000001", 1),
        1, 2, target)


class TargetTicketTests(unittest.TestCase):
    def test_target_submit_result_and_ticket_keep_the_target(self) -> None:
        server = ScriptedTicketServer([target_submit_reply(2)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            bound = generated.GeneratedUiTargetSession(session, TARGET_A)
            result = bound.submit_text(
                "GENERATED_UI_STRUCTURE 1\nNODE 0 root vertical\nEND", 1)
            self.assertEqual(result.target, TARGET_A)
            self.assertEqual(result.candidate_token, 2)
            self.assertEqual(result.endpoint_epoch, 1)
            ticket = result.ticket()
            self.assertEqual(ticket.target, TARGET_A)
            self.assertEqual(ticket.token, 2)
            self.assertEqual(ticket.endpoint.instance,
                             "3c83d08a8ef18e2b0000000000000001")
            self.assertEqual(server.requests[0].split("\n")[2],
                             f"SUBMIT_GENERATED_UI_TARGET {TARGET_A} 1")
        finally:
            server.close()

    def test_wrong_target_subsession_refuses_same_numbered_ticket_before_any_request(
            self) -> None:
        # The guide's r11 offline RED, pinned as the fixed behaviour: B's real
        # captured answer sits on the server, but the client must refuse the
        # A-owned ticket before any request instead of reading B's token 2.
        server = ScriptedTicketServer([
            target_candidate_reply(2, terminal="ACCEPTED", scene="scene_accepted",
                                   accepted_version=2, current_accepted=2)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            bound_b = generated.GeneratedUiTargetSession(session, TARGET_B)
            ticket_a = r11_ticket(TARGET_A)
            with self.assertRaises(generated.GeneratedUiTicketTargetMismatch) as raised:
                bound_b.wait_for_candidate_result(ticket_a, timeout_ms=200, poll_ms=10)
            self.assertEqual(raised.exception.ticket_target, TARGET_A)
            self.assertEqual(raised.exception.session_target, TARGET_B)
            self.assertEqual(raised.exception.code, "ticket_target_mismatch")
            with self.assertRaises(generated.GeneratedUiTicketTargetMismatch):
                bound_b.wait_for_candidate(ticket_a, timeout_ms=200, poll_ms=10)
            # Nothing was sent: B's same-numbered ACCEPTED was never read.
            self.assertEqual(server.requests, [])
        finally:
            server.close()

    def test_each_target_reads_its_own_terminal_state_for_the_same_token(self) -> None:
        # Explicit fixture: the same endpoint, token and version settle
        # DIFFERENTLY on A and B (both real r11 receipts were ACCEPTED) so the
        # test proves attribution, not coincidence of equal answers.
        server = ScriptedTicketServer([
            target_candidate_reply(2, terminal="REJECTED", scene="candidate_rejected",
                                   reason="malformed_node", path="1"),
            target_candidate_reply(2, terminal="ACCEPTED", scene="scene_accepted",
                                   accepted_version=2, current_accepted=2),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            bound_a = generated.GeneratedUiTargetSession(session, TARGET_A)
            bound_b = generated.GeneratedUiTargetSession(session, TARGET_B)
            state_a = bound_a.wait_for_candidate(r11_ticket(TARGET_A),
                                                 timeout_ms=500, poll_ms=10)
            self.assertEqual(state_a.terminal_state, "REJECTED")
            self.assertEqual(state_a.reason, "malformed_node")
            state_b = bound_b.wait_for_candidate(r11_ticket(TARGET_B),
                                                 timeout_ms=500, poll_ms=10)
            self.assertEqual(state_b.terminal_state, "ACCEPTED")
            self.assertEqual(state_b.accepted_version, 2)
            self.assertEqual(len(server.requests), 2)
            self.assertIn(f"GET_GENERATED_UI_TARGET_CANDIDATE {TARGET_A} 2",
                          server.requests[0])
            self.assertIn(f"GET_GENERATED_UI_TARGET_CANDIDATE {TARGET_B} 2",
                          server.requests[1])
        finally:
            server.close()

    def test_endpoint_session_refuses_a_target_ticket_without_a_request(self) -> None:
        server = ScriptedTicketServer([
            candidate_reply(2, terminal="ACCEPTED", scene="scene_accepted",
                            accepted_version=2, current_accepted=2)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            with self.assertRaises(generated.GeneratedUiTicketTargetMismatch) as raised:
                session.wait_for_candidate(r11_ticket(TARGET_A), timeout_ms=200, poll_ms=10)
            self.assertEqual(raised.exception.session_target, "")
            self.assertEqual(server.requests, [])
        finally:
            server.close()

    def test_targetless_ticket_keeps_its_local_meaning_in_a_bound_session(self) -> None:
        # Compat read: a legacy endpoint-level ticket has only LOCAL meaning in
        # the explicitly bound session it is handed to.
        server = ScriptedTicketServer([
            target_candidate_reply(4, terminal="ACCEPTED", scene="scene_accepted",
                                   accepted_version=2, current_accepted=4)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            bound = generated.GeneratedUiTargetSession(session, TARGET_B)
            state = bound.wait_for_candidate(r11_ticket("", token=4),
                                             timeout_ms=500, poll_ms=10)
            self.assertEqual(state.terminal_state, "ACCEPTED")
            self.assertEqual(len(server.requests), 1)
            self.assertIn(f"GET_GENERATED_UI_TARGET_CANDIDATE {TARGET_B} 4",
                          server.requests[0])
        finally:
            server.close()

    def test_retired_target_ticket_never_revives_in_the_reopened_generation(self) -> None:
        # The window was closed and reopened under the same region name: the
        # old generation's ticket must not land on the new generation's
        # same-numbered candidate.
        server = ScriptedTicketServer([
            target_candidate_reply(2, terminal="ACCEPTED", scene="scene_accepted",
                                   accepted_version=2, current_accepted=2)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            reopened = generated.GeneratedUiTargetSession(session, TARGET_A_REOPENED)
            with self.assertRaises(generated.GeneratedUiTicketTargetMismatch) as raised:
                reopened.wait_for_candidate(r11_ticket(TARGET_A), timeout_ms=200, poll_ms=10)
            self.assertEqual(raised.exception.ticket_target, TARGET_A)
            self.assertEqual(raised.exception.session_target, TARGET_A_REOPENED)
            self.assertEqual(server.requests, [])
        finally:
            server.close()

        # A session still bound to the retired target asks the endpoint, which
        # answers the named unknown_target refusal (real wire shape: the reason
        # sits on the ERROR line) - never a terminal state.
        server = ScriptedTicketServer([
            "\n".join([
                f"PROTOCOL {client.PROTOCOL}",
                "KIND ERROR",
                "ERROR unknown_target",
                "END",
            ]),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            retired = generated.GeneratedUiTargetSession(session, TARGET_A)
            with self.assertRaises(generated.GeneratedUiRemoteError) as raised:
                retired.wait_for_candidate(r11_ticket(TARGET_A), timeout_ms=500, poll_ms=10)
            self.assertEqual(raised.exception.code, "unknown_target")
        finally:
            server.close()


def history_baseline() -> generated.GeneratedUiHistoryState:
    return generated.GeneratedUiHistoryState(
        format_version=1, supported=True, enabled=True, surface_identity=9,
        accepted_version=1, accepted_digest="a" * 64, history_epoch=4,
        can_undo=True, can_redo=True)


def target_history_reply(target: str) -> str:
    return "\n".join(
        [
            f"PROTOCOL {client.PROTOCOL}",
            "KIND GENERATED_UI_TARGET_HISTORY",
            f"TARGET {target}",
            "ENDPOINT_EPOCH 1",
            "ENDPOINT_INSTANCE 3c83d08a8ef18e2b0000000000000001",
            "ENDPOINT_BIND_GENERATION 1",
            "UI_DOCUMENT_HISTORY 1",
            "SUPPORTED true",
            "ENABLED true",
            "SURFACE_ID 9",
            "ACCEPTED_VERSION 1",
            "ACCEPTED_DIGEST " + "a" * 64,
            "HISTORY_EPOCH 4",
            "CAN_UNDO true",
            "CAN_REDO true",
            "UNDO_DEPTH 1",
            "REDO_DEPTH 0",
            "END",
        ]
    )


def legacy_history_submit_reply(token: int) -> str:
    """Endpoint-level history reply on the descriptor's own endpoint identity."""
    return "\n".join(
        [
            f"PROTOCOL {client.PROTOCOL}",
            "KIND GENERATED_UI_SUBMIT",
            "APPLIED true",
            "REASON none",
            "PATH none",
            "VERSION_BEFORE 1",
            "VERSION_AFTER 1",
            "CANDIDATE_ACCEPTED true",
            "SCENE_ACCEPTED false",
            "CANDIDATE_VERSION 2",
            "ENDPOINT_EPOCH 7",
            "ENDPOINT_INSTANCE test-endpoint",
            "ENDPOINT_BIND_GENERATION 7",
            f"CANDIDATE_TOKEN {token}",
            f"RECEIPT generated-ui-candidate-{token}",
            "END",
        ]
    )


class TargetHistoryTicketTests(unittest.TestCase):
    """Undo/redo are targeted submit producers too (r13).

    The r12 guidance RED showed `target_history_action` returning a targetless
    result, so B's sub-session answered A's history ticket with its own
    same-numbered ACCEPTED candidate. Every targeted producer must stamp the
    same endpoint + target + token identity.
    """

    def test_target_history_undo_and_redo_keep_the_target(self) -> None:
        for action, wire in (("undo", "UI_DOC_UNDO"), ("redo", "UI_DOC_REDO")):
            server = ScriptedTicketServer([target_submit_reply(4)])
            try:
                session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
                result = session.target_history_action(TARGET_A, action, history_baseline())
                self.assertEqual(result.target, TARGET_A)
                ticket = result.ticket()
                self.assertEqual(ticket.target, TARGET_A)
                self.assertEqual(ticket.token, 4)
                self.assertEqual(ticket.endpoint.instance,
                                 "3c83d08a8ef18e2b0000000000000001")
                self.assertEqual(server.requests[0].split("\n")[2],
                                 f"SUBMIT_GENERATED_UI_TARGET_HISTORY {TARGET_A} {wire} "
                                 f"1 {'a' * 64} 9 4")
            finally:
                server.close()

    def test_bound_session_history_producers_keep_the_target(self) -> None:
        # The public edit CLI binds --target to a sub-session and then calls
        # history_state/history_action on it; both must stay on that target.
        server = ScriptedTicketServer([target_history_reply(TARGET_A), target_submit_reply(4)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            bound = generated.GeneratedUiTargetSession(session, TARGET_A)
            state = bound.history_state()
            self.assertEqual(state.accepted_version, 1)
            self.assertTrue(state.can_undo)
            result = bound.history_action("redo", history_baseline())
            self.assertEqual(result.target, TARGET_A)
            self.assertEqual(result.ticket().target, TARGET_A)
            self.assertIn(f"GET_GENERATED_UI_TARGET_HISTORY {TARGET_A}", server.requests[0])
            self.assertTrue(server.requests[1].split("\n")[2].startswith(
                f"SUBMIT_GENERATED_UI_TARGET_HISTORY {TARGET_A} UI_DOC_REDO "))
        finally:
            server.close()

    def test_history_ticket_from_a_is_refused_by_b_before_any_request(self) -> None:
        server = ScriptedTicketServer([
            target_submit_reply(4),
            target_candidate_reply(4, terminal="ACCEPTED", scene="scene_accepted",
                                   accepted_version=2, current_accepted=4)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            ticket = session.target_history_action(
                TARGET_A, "undo", history_baseline()).ticket()
            bound_b = generated.GeneratedUiTargetSession(session, TARGET_B)
            with self.assertRaises(generated.GeneratedUiTicketTargetMismatch) as raised:
                bound_b.wait_for_candidate_result(ticket, timeout_ms=200, poll_ms=10)
            self.assertEqual(raised.exception.code, "ticket_target_mismatch")
            self.assertEqual(raised.exception.ticket_target, TARGET_A)
            self.assertEqual(raised.exception.session_target, TARGET_B)
            # Only the submit was sent; B's same-numbered ACCEPTED was never read.
            self.assertEqual(len(server.requests), 1)
        finally:
            server.close()

    def test_each_target_settles_its_own_history_ticket(self) -> None:
        # Explicit fixture: same endpoint/token/version, DIFFERENT terminal states
        # (A rejected, B accepted) so attribution is observable, not coincidence.
        server = ScriptedTicketServer([
            target_submit_reply(4),
            target_candidate_reply(4, terminal="REJECTED", scene="candidate_rejected",
                                   reason="fixture_a_rejected"),
            target_submit_reply(4),
            target_candidate_reply(4, terminal="ACCEPTED", scene="scene_accepted",
                                   accepted_version=2, current_accepted=4),
        ])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            bound_a = generated.GeneratedUiTargetSession(session, TARGET_A)
            bound_b = generated.GeneratedUiTargetSession(session, TARGET_B)
            ticket_a = bound_a.history_action("undo", history_baseline()).ticket()
            state_a = bound_a.wait_for_candidate(ticket_a, timeout_ms=500, poll_ms=10)
            self.assertEqual(state_a.terminal_state, "REJECTED")
            self.assertEqual(state_a.reason, "fixture_a_rejected")
            ticket_b = bound_b.history_action("redo", history_baseline()).ticket()
            state_b = bound_b.wait_for_candidate(ticket_b, timeout_ms=500, poll_ms=10)
            self.assertEqual(state_b.terminal_state, "ACCEPTED")
            self.assertIn(f"GET_GENERATED_UI_TARGET_CANDIDATE {TARGET_A} 4", server.requests[1])
            self.assertIn(f"GET_GENERATED_UI_TARGET_CANDIDATE {TARGET_B} 4", server.requests[3])
        finally:
            server.close()

    def test_history_ticket_never_revives_in_the_reopened_generation(self) -> None:
        server = ScriptedTicketServer([
            target_submit_reply(4),
            target_candidate_reply(4, terminal="ACCEPTED", scene="scene_accepted",
                                   accepted_version=2, current_accepted=4)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            ticket = session.target_history_action(
                TARGET_A, "undo", history_baseline()).ticket()
            reopened = generated.GeneratedUiTargetSession(session, TARGET_A_REOPENED)
            with self.assertRaises(generated.GeneratedUiTicketTargetMismatch) as raised:
                reopened.wait_for_candidate(ticket, timeout_ms=200, poll_ms=10)
            self.assertEqual(raised.exception.session_target, TARGET_A_REOPENED)
            self.assertEqual(len(server.requests), 1)
        finally:
            server.close()

    def test_endpoint_session_refuses_a_target_history_ticket(self) -> None:
        server = ScriptedTicketServer([
            target_submit_reply(4),
            candidate_reply(4, terminal="ACCEPTED", scene="scene_accepted",
                            accepted_version=2, current_accepted=4)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            ticket = session.target_history_action(
                TARGET_A, "redo", history_baseline()).ticket()
            with self.assertRaises(generated.GeneratedUiTicketTargetMismatch) as raised:
                session.wait_for_candidate(ticket, timeout_ms=200, poll_ms=10)
            self.assertEqual(raised.exception.session_target, "")
            self.assertEqual(len(server.requests), 1)
        finally:
            server.close()

    def test_legacy_endpoint_history_keeps_its_limited_targetless_compat(self) -> None:
        server = ScriptedTicketServer([legacy_history_submit_reply(4)])
        try:
            session = generated.GeneratedUiSession.connect(str(server.descriptor_path))
            baseline = replace(history_baseline(),
                               endpoint_identity=generated.GeneratedEndpointIdentity("test-endpoint", 7))
            result = session.history_action("undo", baseline)
            self.assertEqual(result.target, "")
            self.assertEqual(result.ticket().target, "")
            self.assertIn("APPLY_GENERATED_UI_HISTORY UI_DOC_UNDO", server.requests[0])
        finally:
            server.close()


if __name__ == "__main__":
    unittest.main()

"""Public-API inventory/usage/propose/check/write-doc/compare tests.

These tests never build Cangjie, use a real SDK or open a desktop session.
Each fixture is a throwaway directory that looks like ``runtime/cjgui``.
"""
from pathlib import Path
import hashlib
import importlib.util
import json
import re
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "check_public_api.py"


def load_checker():
    spec = importlib.util.spec_from_file_location("check_public_api", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def source_cjgui(root):
    """A small cjgui checkout with ordinary consumers and one prototype host."""
    root = Path(root)
    write(root / "src/composable_ui.cj", """package cjgui

// public class CommentOnly {}
/* public class BlockCommentOnly {} */
public class CjguiComposableUiWidget <: CjguiBase {
    public func member(): Unit {}
}

public func cjguiComposableMultiLine(
    first: Int64,
    second: String = "literal { not a brace",
    third!: Bool = false
): Int64 {
    let noise = "public class StringFake"
    return first
}

public let CJGUI_COMPOSABLE_UI_ANSWER: Int64 = 42
public var CJGUI_COMPOSABLE_UI_COUNTER = 0
public struct CjguiComposableUiPoint { }
public interface CjguiComposableUiFace { }
public enum CjguiComposableUiColor { | Red | Blue }

public func cjguiComposableAfterComments(): Unit {}
""")
    write(root / "src/misc.cj", """package cjgui

public type WidgetAlias = CjguiComposableUiWidget
public macro widgetMacro(input: Int64): Int64 { input }
public prop widgetCount: Int64 {
    get() { 0 }
}
public abstract class CjguiAbstractBase { }
public extend CjguiExtendTarget { }
public func publicLikeString(): Unit {
    let value = "public func NotADeclaration()"
}
""")
    write(root / "src/extra.cj", """package cjgui

public class CjguiInternalThing { }
public func SingleUse(): Unit {}
public func SdkCopyOnlySymbol(): Unit {}
public func TestFileOnlySymbol(): Unit {}
public func TestDirOnlySymbol(): Unit {}
public func PrototypeOnly(): Unit {}
public func cjguiLinuxOnly(): Unit {}
public func CjguiVisualEffectEntry(): Unit {}
public func CjguiInternalVisual(): Unit {}
public func CjguiGeneratedUiFormBindingEntry(): Unit {}
public operator func ==(other: CjguiComposableUiWidget): Bool { true }
public func cjguiComposableGeneric<T>(
    value: T
): T where T <: ToString {
    value
}
""")
    write(root / "src/fake_test.cj", "package cjgui\n\npublic class TestOnlyDeclaration { }\n")
    write(root / "src/demo_support/helper.cj", "package cjgui\n\npublic func cjguiComposableDemoHelper(): Unit {}\n")
    write(root / "shared_operation_core/src/shared.cj", """package cjgui_shared_operation_core

public class CjguiSharedThing { }
public const CJGUI_SHARED_FORMAT: String = "shared"
public func cjguiSharedHelper(): Unit { }
""")
    write(root / "shared_operation_core/src/shared_test.cj",
          "package cjgui_shared_operation_core\n\npublic class SharedTestOnly { }\n")

    # macOS templates
    write(root / "templates/macos_application/mixed_form/src/main.cj", """package mixed_form

func use() {
    CjguiComposableUiWidget()
    cjguiComposableMultiLine(1, "x", false)
    CjguiSharedThing()
    CjguiInternalThing()
}
""")
    write(root / "templates/macos_application/ui_only/src/main.cj", """package ui_only

func use() {
    CjguiComposableUiWidget()
    CjguiSharedThing()
    CjguiInternalThing()
}
""")
    # Linux template
    write(root / "templates/application/ui_only/src/main.cj", """package linux_ui_only

func use() {
    CjguiComposableUiWidget()
    cjguiLinuxOnly()
}
""")
    # Ordinary examples, including stale .cjgui SDK copies and test-only files.
    write(root / "examples/consumer_a/src/main.cj", """package consumer_a

func use() {
    CjguiComposableUiWidget()
    cjguiComposableMultiLine(1, "x", false)
    SingleUse()
    CjguiGeneratedUiFormBindingEntry()
}
""")
    write(root / "examples/consumer_a/src/ignored_test.cj", """package consumer_a

func testUse() {
    TestFileOnlySymbol()
}
""")
    write(root / "examples/consumer_a/tests/test_dir.cj", """package consumer_a

func testUse() {
    TestDirOnlySymbol()
}
""")
    write(root / "examples/consumer_a/.cjgui/macos-build/framework/src/stale.cj", """package cjgui

public func SdkCopyOnlySymbol(): Unit { }
""")
    write(root / "examples/consumer_b/src/main.cj", """package consumer_b

func use() {
    CjguiComposableUiWidget()
    cjguiComposableMultiLine(1, "x", false)
    CjguiInternalThing()
}
""")
    write(root / "examples/linux_probe/src/main.cj", """package linux_probe

func use() {
    cjguiLinuxOnly()
}
""")
    # The prototype host is excluded from ordinary consumer counts.
    write(root / "examples/prototype_host_app/src/main.cj", """package prototype_host_app

func use() {
    PrototypeOnly()
}
""")
    # A Windows template is ordinary but labelled by platform.
    write(root / "templates/windows_application/ui_only/src/main.cj", """package windows_ui_only

func use() {
    SingleUse()
}
""")
    return root


def declaration_baseline(records):
    baseline = []
    for record in records:
        declaration = {
            "kind": record["kind"],
            "file": record["file"],
            "line": record["line"],
            "signature": record["fingerprint"],
            "fingerprint_sha256": record["fingerprint_sha256"],
            "when": record["when"],
            "platforms": record["platforms"],
        }
        if "enum_cases" in record:
            declaration["enum_cases"] = record["enum_cases"]
        baseline.append(declaration)
    return baseline


def symbol_row(records, level, area, symbol, consumers=0, **extra):
    row = {
        "symbol": symbol,
        "kind": records[0]["kind"],
        "module": records[0]["module"],
        "file": records[0]["file"],
        "line": records[0]["line"],
        "level": level,
        "area": area,
        "consumers": consumers,
        "platforms": sorted({platform for record in records
                             for platform in record["platforms"]}),
        "declarations": declaration_baseline(records),
        "signature": records[0]["fingerprint"],
        "fingerprint_sha256": records[0]["fingerprint_sha256"],
    }
    row.update(extra)
    return row


def member_row(api, root, records_by_name, owner, member, level, area):
    resolved = api._find_member_declaration(
        api.resolve_cjgui_root(root), records_by_name[owner], member)
    assert resolved is not None, f"fixture member {owner}.{member} not found"
    records = resolved[1]
    return {
        "symbol": f"{owner}.{member}",
        "owner": owner,
        "member": member,
        "kind": records[0]["kind"],
        "module": records[0]["module"],
        "file": records[0]["file"],
        "line": records[0]["line"],
        "level": level,
        "area": area,
        "consumers": 0,
        "platforms": sorted({platform for record in records
                             for platform in record["platforms"]}),
        "declarations": declaration_baseline(records),
    }


def visual_check(check_id, kind, label, status, evidence="fixture evidence"):
    return {
        "id": check_id,
        "kind": kind,
        "label": label,
        "status": status,
        "evidence": evidence,
    }


def visual_group(title, entries, limits, package_status="complete",
                 human_status="pending", signoff_status="external"):
    checks = [
        visual_check("signature_check", "automated", "签名检查", "complete"),
        visual_check("out_of_repo_window", "automated", "包外实窗", "complete"),
        visual_check("independent_review", "independent", "独立复核", "complete"),
        visual_check("human_observation", "human", "人工观察", human_status),
        visual_check("packaged_visual_example", "package", "包内示例",
                     package_status),
        visual_check("formal_sign_off", "ledger", "正式签核", signoff_status),
    ]
    return {
        "title": title,
        "classification": {
            "status": "accepted",
            "review": "fixture review",
            "evidence": "fixture classification evidence",
        },
        "entries": entries,
        "shared_entries": [],
        "limits": limits,
        "release_gate": {
            "requires": [check["id"] for check in checks],
            "checks": checks,
        },
    }


def stability_fixture(api, root):
    """A small stability list that matches ``source_cjgui``."""
    inventory = api.scan_inventory(root)
    by_name = {}
    for entry in inventory["symbols"] + inventory["other_declarations"]:
        by_name.setdefault(entry["symbol"], []).append(entry)
    rows = [
        symbol_row(by_name["CjguiComposableUiWidget"], "supported", "layout",
                   "CjguiComposableUiWidget", consumers=5),
        symbol_row(by_name["cjguiComposableMultiLine"], "supported", "layout",
                   "cjguiComposableMultiLine", consumers=3),
        symbol_row(by_name["CjguiSharedThing"], "supported", "business",
                   "CjguiSharedThing", consumers=2),
        symbol_row(by_name["CjguiVisualEffectEntry"], "supported",
                   "visual_effects", "CjguiVisualEffectEntry"),
        symbol_row(by_name["CjguiGeneratedUiFormBindingEntry"], "supported",
                   "visual_animation", "CjguiGeneratedUiFormBindingEntry"),
        symbol_row(by_name["CjguiComposableUiColor"], "supported",
                   "visual_vector", "CjguiComposableUiColor"),
        symbol_row(by_name["CjguiInternalThing"], "experimental", "other",
                   "CjguiInternalThing", consumers=3),
        symbol_row(by_name["SingleUse"], "experimental", "other", "SingleUse",
                   consumers=2),
        symbol_row(by_name["cjguiLinuxOnly"], "experimental", "other",
                   "cjguiLinuxOnly", consumers=2),
        member_row(api, root, by_name, "CjguiComposableUiWidget", "member",
                   "supported", "layout"),
    ]
    groups = {
        "visual_effects": visual_group(
            "特效组", ["CjguiVisualEffectEntry"],
            ["线性渐变与裁剪内阴影；裁剪容器内子节点外投影只参与绘制。"]),
        "visual_animation": visual_group(
            "动画组", ["CjguiGeneratedUiFormBindingEntry"],
            ["位置过渡与减少动态效果。"]),
        "visual_vector": visual_group(
            "矢量图形组", ["CjguiComposableUiColor"],
            ["折线、简单多边形与几何命中。"]),
    }
    return {
        "format": api.FORMAT,
        "compatibility": "additive_only",
        "abi_promise": "none",
        "levels": dict(api.LEVELS),
        "candidate": "test fixture",
        "provenance": {"frozen_head": "fixture"},
        "summary": {
            "visual_groups": {group: len(spec["entries"])
                              for group, spec in groups.items()},
        },
        "symbols": rows,
        "visual_groups": groups,
    }


def errors_by_kind(report, kind):
    return [error for error in report["errors"] if error["kind"] == kind]


class CheckPublicApiTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.api = load_checker()

    def setUp(self):
        self._temporary = tempfile.TemporaryDirectory(prefix="cjgui-check-public-api-")
        self.root = source_cjgui(Path(self._temporary.name))

    def tearDown(self):
        self._temporary.cleanup()

    def test_candidate_registers_core_lifecycle_members_without_enlarging_visual_groups(self):
        runtime = SCRIPT.parent.parent
        manifest_text = (runtime / "public_api_stability.json").read_text()
        manifest = json.loads(manifest_text)
        core_members = {
            "CjguiMacosApplicationHost.close",
            "CjguiMacosApplicationHost.isOpen",
            "CjguiMacosApplicationHost.pumpOneTurn",
            "CjguiMacosApplicationHost.requestClose",
            "CjguiMacosApplicationHost.start",
            "CjguiMacosApplicationHost.window",
            "CjguiComposableUiEvent.eventKind",
            "CjguiComposableUiNode.add",
            "CjguiComposableUiWindow.consumeApplicationExitRequest",
        }
        members = {row["symbol"]: row for row in manifest["symbols"]
                   if "member" in row and row["level"] == "supported"}
        visual = {entry for group in manifest["visual_groups"].values()
                  for entry in group["entries"]}
        self.assertEqual(core_members, set(members) - visual)
        self.assertTrue(all(members[name]["level"] == "supported" for name in core_members))
        lifecycle = {row["symbol"] for row in manifest["symbols"]
                     if row.get("basis") == "f6_core_lifecycle"}
        self.assertEqual(lifecycle, core_members)
        self.assertTrue(all(members[name]["level"] == "supported" for name in lifecycle))
        self.assertEqual(len(visual), 42)
        self.assertEqual(len(members), 32)
        self.assertEqual(len(manifest["symbols"]), 632)
        self.assertEqual(sum(row["level"] == "supported" for row in manifest["symbols"]), 383)
        self.assertEqual(sum(row["level"] == "experimental" for row in manifest["symbols"]), 249)
        self.assertEqual(sum(
            1 for row in manifest["symbols"]
            if row["level"] == "supported"
            and not (row.get("owner") and row.get("member"))
            and "." not in row["symbol"]), 351)
        self.assertEqual(manifest["compatibility"], "additive_only")
        self.assertEqual(manifest["abi_promise"], "none")
        self.assertNotIn("pending_f6", manifest_text)
        self.assertEqual(
            {group: len(spec["entries"])
             for group, spec in manifest["visual_groups"].items()},
            {"visual_effects": 8, "visual_animation": 18, "visual_vector": 16})

        for group in ("visual_effects", "visual_animation", "visual_vector"):
            with self.subTest(group=group):
                spec = manifest["visual_groups"][group]
                self.assertNotIn("status", spec)
                self.assertNotIn("status", spec["release_gate"])
                self.assertEqual(spec["classification"]["status"], "accepted")
                derived = self.api.derive_visual_gate(spec)
                self.assertEqual(derived["status"], "open")
                statuses = {check["id"]: check["status"]
                            for check in derived["checks"]}
                self.assertEqual(statuses["signature_check"], "complete")
                self.assertEqual(statuses["out_of_repo_window"], "complete")
                self.assertEqual(statuses["independent_review"], "complete")
                self.assertEqual(statuses["human_observation"], "pending")
                self.assertEqual(statuses["packaged_visual_example"], "complete")
                self.assertEqual(statuses["formal_sign_off"], "external")
        self.assertEqual(manifest["summary"]["named_visual_entries_total"], 42)
        self.assertEqual(
            manifest["summary"]["named_visual_entries_human_pending"], 42)
        self.assertEqual(
            manifest["summary"]["named_visual_entries_package_example_pending"], 0)
        self.assertEqual(
            manifest["summary"]["named_visual_entries_formal_signoff_external"], 42)

    def test_inventory_extracts_top_level_public_declarations(self):
        inventory = self.api.scan_inventory(self.root)
        names = {entry["symbol"] for entry in inventory["symbols"]}
        other = {entry["symbol"]: entry["kind"] for entry in inventory["other_declarations"]}

        self.assertIn("CjguiComposableUiWidget", names)
        self.assertIn("CjguiAbstractBase", names)
        self.assertIn("CjguiSharedThing", names)
        self.assertIn("CJGUI_SHARED_FORMAT", other)
        # src/demo_support is a nested subpackage, not part of the cjgui
        # package root the delivery source set and the public API cover.
        self.assertNotIn("cjguiComposableDemoHelper", names)
        self.assertEqual(other["WidgetAlias"], "type")
        self.assertEqual(other["widgetMacro"], "macro")
        self.assertEqual(other["widgetCount"], "prop")
        self.assertEqual(other["CjguiExtendTarget"], "extend")
        self.assertEqual(len(other), 5)

        # Test sources, comments, strings and member declarations are not entries.
        for absent in ["TestOnlyDeclaration", "SharedTestOnly", "CommentOnly",
                       "BlockCommentOnly", "StringFake", "NotADeclaration", "member"]:
            self.assertNotIn(absent, names)
            self.assertNotIn(absent, other)

        self.assertEqual(inventory["summary"]["declarations"], 29)
        self.assertEqual(inventory["summary"]["seven_kind_declarations"], 24)
        self.assertEqual(inventory["summary"]["other_declarations"], 5)
        self.assertEqual(inventory["summary"]["source_files"], 4)
        self.assertEqual(inventory["summary"]["by_directory"]["src"]["declarations"], 26)
        self.assertEqual(
            inventory["summary"]["by_directory"]["shared_operation_core/src"]["declarations"], 3)
        self.assertEqual(inventory["summary"]["by_kind"]["class"], 4)
        self.assertEqual(inventory["summary"]["by_kind"]["func"], 15)

    def test_inventory_fingerprint_normalizes_multiline_signatures(self):
        inventory = self.api.scan_inventory(self.root)
        by_name = {entry["symbol"]: entry for entry in inventory["symbols"]}

        expected = ('public func cjguiComposableMultiLine( first: Int64, '
                    'second: String = "literal { not a brace", third!: Bool = false ): Int64')
        self.assertEqual(by_name["cjguiComposableMultiLine"]["fingerprint"], expected)
        self.assertNotIn("\n", by_name["cjguiComposableMultiLine"]["fingerprint"])
        self.assertEqual(by_name["CJGUI_COMPOSABLE_UI_ANSWER"]["line"], 18)
        self.assertEqual(by_name["CJGUI_COMPOSABLE_UI_ANSWER"]["fingerprint"],
                         "public let CJGUI_COMPOSABLE_UI_ANSWER: Int64")
        entry = by_name["cjguiComposableMultiLine"]
        self.assertEqual(entry["fingerprint_sha256"],
                         hashlib.sha256(entry["fingerprint"].encode()).hexdigest())
        self.assertEqual(by_name["=="]["kind"], "func")
        self.assertEqual(by_name["=="]["fingerprint"],
                         "public operator func ==(other: CjguiComposableUiWidget): Bool")
        self.assertIn("where T <: ToString",
                      by_name["cjguiComposableGeneric"]["fingerprint"])

    def test_usage_counts_consumer_directories_and_excludes_copies_and_tests(self):
        inventory = self.api.scan_inventory(self.root)
        usage = self.api.scan_usage(self.root, inventory, platform="all")
        by_name = {entry["symbol"]: entry for entry in usage["symbols"]}

        self.assertEqual(by_name["CjguiComposableUiWidget"]["consumers"], 5)
        self.assertEqual(by_name["cjguiComposableMultiLine"]["consumers"], 3)
        self.assertEqual(by_name["CjguiSharedThing"]["consumers"], 2)
        self.assertEqual(by_name["CjguiInternalThing"]["consumers"], 3)
        self.assertEqual(by_name["SingleUse"]["consumers"], 2)  # consumer_a + windows template
        self.assertEqual(by_name["cjguiLinuxOnly"]["consumers"], 2)
        self.assertEqual(by_name["SdkCopyOnlySymbol"]["consumers"], 0)
        self.assertEqual(by_name["TestFileOnlySymbol"]["consumers"], 0)
        self.assertEqual(by_name["TestDirOnlySymbol"]["consumers"], 0)
        self.assertEqual(by_name["PrototypeOnly"]["consumers"], 0)
        self.assertEqual(by_name["PrototypeOnly"]["consumer_names"], [])

        self.assertEqual(usage["summary"]["consumers"], 7)
        self.assertEqual(usage["summary"]["by_platform"]["macos"], 2)
        self.assertEqual(usage["summary"]["by_platform"]["linux"], 2)
        self.assertEqual(usage["summary"]["by_platform"]["windows"], 1)
        self.assertEqual(usage["summary"]["by_platform"]["shared"], 2)
        self.assertIn("PrototypeOnly", usage["prototype_host"]["symbols"])

    def test_usage_platform_filter_and_explicit_consumer_root(self):
        inventory = self.api.scan_inventory(self.root)
        macos = self.api.scan_usage(self.root, inventory, platform="macos")
        mac = {entry["symbol"]: entry for entry in macos["symbols"]}
        self.assertEqual(macos["summary"]["consumers"], 2)
        self.assertEqual(mac["CjguiComposableUiWidget"]["consumers"], 2)
        self.assertEqual(mac["cjguiLinuxOnly"]["consumers"], 0)

        only_a = self.api.scan_usage(self.root, inventory,
                                    consumers=[self.root / "examples/consumer_a"])
        one = {entry["symbol"]: entry for entry in only_a["symbols"]}
        self.assertEqual(only_a["summary"]["consumers"], 1)
        self.assertEqual(one["CjguiComposableUiWidget"]["consumers"], 1)
        self.assertEqual(one["cjguiComposableMultiLine"]["consumers"], 1)
        self.assertEqual(one["SingleUse"]["consumers"], 1)

    def test_usage_rejects_tests_and_cjgui_copies_even_when_explicit(self):
        inventory = self.api.scan_inventory(self.root)
        usage = self.api.scan_usage(self.root, inventory,
                                    consumers=[self.root / "examples/consumer_a"])
        by_name = {entry["symbol"]: entry for entry in usage["symbols"]}
        self.assertEqual(by_name["SdkCopyOnlySymbol"]["consumers"], 0)
        self.assertEqual(by_name["TestFileOnlySymbol"]["consumers"], 0)
        self.assertEqual(by_name["TestDirOnlySymbol"]["consumers"], 0)

    def test_propose_applies_candidate_scope_usage_internal_and_visual_rules(self):
        inventory = self.api.scan_inventory(self.root)
        usage = self.api.scan_usage(self.root, inventory, platform="all")
        visual = [
            {"symbol": "CjguiVisualEffectEntry", "area": "visual_effects",
             "reason": "section 3F effect entry"},
            {"symbol": "CjguiGeneratedUiFormBindingEntry", "area": "visual_animation",
             "reason": "section 3F animation entry"},
            {"symbol": "CjguiInternalVisual", "area": "visual_vector",
             "reason": "internal probe must not be supported"},
            {"symbol": "CjguiMissingVisual", "area": "visual_vector",
             "reason": "not declared by this checkout"},
        ]
        proposal = self.api.build_proposal(inventory, usage, visual_entries=visual)
        by_name = {entry["symbol"]: entry for entry in proposal["symbols"]}

        self.assertEqual(by_name["CjguiComposableUiWidget"]["level"], "supported")
        self.assertTrue(by_name["CjguiComposableUiWidget"]["candidate_scope"])
        self.assertEqual(by_name["CjguiComposableUiWidget"]["consumers"], 5)
        self.assertEqual(by_name["CjguiComposableUiWidget"]["consumer_evidence"],
                         ["examples/consumer_a", "examples/consumer_b",
                          "templates/application/ui_only",
                          "templates/macos_application/mixed_form",
                          "templates/macos_application/ui_only"])
        self.assertEqual(by_name["cjguiComposableMultiLine"]["level"], "supported")
        self.assertEqual(by_name["CjguiSharedThing"]["level"], "supported")

        # >=2 consumers but outside the eight-row candidate scope: not auto-supported.
        self.assertEqual(by_name["SingleUse"]["level"], "experimental")
        self.assertFalse(by_name["SingleUse"]["candidate_scope"])
        self.assertIn("outside", by_name["SingleUse"]["reason"])
        self.assertEqual(by_name["SingleUse"]["consumers"], 2)

        # Insufficient evidence and prototype-only use stay experimental.
        self.assertEqual(by_name["SdkCopyOnlySymbol"]["level"], "experimental")
        self.assertEqual(by_name["PrototypeOnly"]["level"], "experimental")
        self.assertTrue(by_name["PrototypeOnly"]["prototype_host_referenced"])
        self.assertIn("prototype", by_name["PrototypeOnly"]["reason"])

        # Internal names never become supported, even as named visual entries.
        self.assertEqual(by_name["CjguiInternalThing"]["level"], "experimental")
        self.assertIn("Internal", by_name["CjguiInternalThing"]["reason"])
        self.assertEqual(by_name["CjguiInternalVisual"]["level"], "experimental")

        # Named visual entries are supported even with one (or zero) consumer.
        self.assertEqual(by_name["CjguiVisualEffectEntry"]["level"], "supported")
        self.assertEqual(by_name["CjguiVisualEffectEntry"]["consumers"], 0)
        self.assertTrue(by_name["CjguiVisualEffectEntry"]["visual_entry"])
        self.assertEqual(by_name["CjguiGeneratedUiFormBindingEntry"]["level"], "supported")

        self.assertEqual(proposal["summary"]["unmatched_visual_entries"], 1)
        unmatched = [entry for entry in proposal["visual_entries"]
                     if entry["symbol"] == "CjguiMissingVisual"]
        self.assertEqual(len(unmatched), 1)
        self.assertFalse(unmatched[0]["in_inventory"])
        self.assertEqual(unmatched[0]["level"], "experimental")

    def test_visual_entries_accept_group_mapping(self):
        inventory = self.api.scan_inventory(self.root)
        usage = self.api.scan_usage(self.root, inventory)
        proposal = self.api.build_proposal(inventory, usage, visual_entries={
            "groups": {
                "visual_effects": ["CjguiVisualEffectEntry"],
                "visual_animation": [
                    {"symbol": "CjguiGeneratedUiFormBindingEntry", "reason": "3F"},
                ],
            },
        })
        by_name = {entry["symbol"]: entry for entry in proposal["symbols"]}
        self.assertEqual(by_name["CjguiVisualEffectEntry"]["level"], "supported")
        self.assertEqual(by_name["CjguiVisualEffectEntry"]["area"], "visual_effects")
        self.assertEqual(by_name["CjguiGeneratedUiFormBindingEntry"]["level"], "supported")
        self.assertEqual(proposal["summary"]["visual_entries"], 2)
        self.assertEqual(proposal["summary"]["unmatched_visual_entries"], 0)

    def test_usage_accepts_explicit_consumer_without_src_directory(self):
        custom = self.root / "custom_consumer"
        write(custom / "main.cj", """package custom_consumer

func use() {
    CjguiComposableUiWidget()
}
""")
        usage = self.api.scan_usage(
            self.root, self.api.scan_inventory(self.root), consumers=[custom])
        by_name = {entry["symbol"]: entry for entry in usage["symbols"]}
        self.assertEqual(usage["summary"]["consumers"], 1)
        self.assertEqual(by_name["CjguiComposableUiWidget"]["consumers"], 1)
        self.assertEqual(usage["consumers"][0]["source_files"], 1)

    def test_json_output_is_byte_identical_across_runs(self):
        with tempfile.TemporaryDirectory(prefix="cjgui-check-public-api-out-") as temporary:
            out = Path(temporary)
            visual_file = out / "visual.json"
            visual_file.write_text(json.dumps([
                {"symbol": "CjguiVisualEffectEntry", "area": "visual_effects"},
            ]))
            commands = {
                "inventory.json": ["inventory", "--root", str(self.root)],
                "usage.json": ["usage", "--root", str(self.root)],
                "propose.json": ["propose", "--root", str(self.root),
                                 "--visual-entries", str(visual_file)],
            }
            for filename, arguments in commands.items():
                first = out / ("first-" + filename)
                second = out / ("second-" + filename)
                for destination in [first, second]:
                    completed = subprocess.run(
                        [sys.executable, str(SCRIPT), *arguments, "--output", str(destination)],
                        capture_output=True, text=True)
                    self.assertEqual(completed.returncode, 0, completed.stderr)
                self.assertEqual(first.read_bytes(), second.read_bytes(), filename)
                payload = json.loads(first.read_text())
                self.assertEqual(payload["format"], 1)

    def test_cli_chains_inventory_usage_and_propose_files(self):
        with tempfile.TemporaryDirectory(prefix="cjgui-check-public-api-chain-") as temporary:
            out = Path(temporary)
            inventory = out / "inventory.json"
            usage = out / "usage.json"
            proposal = out / "propose.json"
            for arguments in [
                ["inventory", "--root", str(self.root), "--output", str(inventory)],
                ["usage", "--root", str(self.root), "--inventory", str(inventory),
                 "--output", str(usage)],
                ["propose", "--root", str(self.root), "--inventory", str(inventory),
                 "--usage", str(usage), "--output", str(proposal)],
            ]:
                completed = subprocess.run([sys.executable, str(SCRIPT), *arguments],
                                           capture_output=True, text=True)
                self.assertEqual(completed.returncode, 0, completed.stderr)
            payload = json.loads(proposal.read_text())
            self.assertEqual(payload["inputs"]["inventory"], str(inventory))
            self.assertEqual(payload["inputs"]["usage"], str(usage))
            by_name = {entry["symbol"]: entry for entry in payload["symbols"]}
            self.assertEqual(by_name["CjguiComposableUiWidget"]["level"], "supported")
            self.assertEqual(by_name["SingleUse"]["level"], "experimental")

    def test_resolve_cjgui_root_accepts_repository_or_package_root(self):
        repo = self.root / "repo"
        package = repo / "runtime/cjgui"
        write(package / "src/one.cj", "package cjgui\npublic func one(): Unit {}\n")
        write(package / "shared_operation_core/src/two.cj",
              "package cjgui_shared_operation_core\npublic func two(): Unit {}\n")
        self.assertEqual(self.api.resolve_cjgui_root(repo), package.resolve())
        self.assertEqual(self.api.resolve_cjgui_root(package), package.resolve())

    def test_usage_rejects_object_consumer_input(self):
        with self.assertRaises(self.api.CheckError):
            self.api.scan_usage(self.root, self.api.scan_inventory(self.root),
                                consumers=[{"path": "not-a-path"}])

    def test_platform_when_branches_do_not_promote_windows_only_symbols(self):
        write(self.root / "src/platform_hosts.cj", """package cjgui

@When[os == "macOS"]
public class CjguiMacosApplicationHost { }

@When[os == "Windows"]
public class CjguiWindowsApplicationHost { }

@When[os == "Linux"]
public class CjguiLinuxApplicationHost { }
""")
        write(self.root / "src/windows_workspace_host.cj", """package cjgui

public class CjguiWindowsWorkspaceReopenOutcome { }

@When[os == "Windows"]
public class CjguiWindowsWorkspaceHost { }
""")
        write(self.root / "examples/macos_platform_branch/cjpm.toml",
              'name = "platform_branch"\n[target.macos]\n')
        write(self.root / "examples/macos_platform_branch/src/main.cj", """package platform_branch

@When[os == "macOS"]
private func makeMacHost(): Unit {
    CjguiMacosApplicationHost()
}

@When[os == "Windows"]
private func makeWindowsHost(): Unit {
    CjguiWindowsApplicationHost()
    CjguiWindowsWorkspaceHost()
}

@When[os == "Linux"]
private func makeLinuxHost(): Unit {
    CjguiLinuxApplicationHost()
}

func sharedUse() {
    CjguiComposableUiWidget()
}
""")
        for name in ("workspace_workbench", "asset_library"):
            write(self.root / f"templates/windows_application/{name}/src/main.cj",
                  f"""package {name}

func use() {{
    CjguiWindowsApplicationHost()
    CjguiWindowsWorkspaceHost()
    CjguiWindowsWorkspaceReopenOutcome()
}}
""")

        self.assertEqual(self.api.platforms_for_condition('os == "Windows"'), ["windows"])
        self.assertEqual(self.api.platforms_for_condition("os == 'Windows'"), ["windows"])
        self.assertEqual(self.api.platforms_for_condition('os != "macOS"'),
                         ["linux", "windows"])

        inventory = self.api.scan_inventory(self.root)
        declared = {entry["symbol"]: entry for entry in inventory["symbols"]}
        self.assertEqual(declared["CjguiWindowsWorkspaceHost"]["platforms"], ["windows"])
        self.assertEqual(declared["CjguiWindowsApplicationHost"]["platforms"], ["windows"])
        self.assertEqual(declared["CjguiWindowsWorkspaceReopenOutcome"]["platforms"], ["windows"])
        self.assertEqual(declared["CjguiMacosApplicationHost"]["platforms"], ["macos"])
        self.assertEqual(declared["CjguiLinuxApplicationHost"]["platforms"], ["linux"])

        usage = self.api.scan_usage(self.root, inventory)
        by_name = {entry["symbol"]: entry for entry in usage["symbols"]}
        # The Windows-only branch inside a macOS consumer is Windows evidence,
        # not macOS evidence.
        self.assertEqual(by_name["CjguiWindowsApplicationHost"]["consumer_platforms"],
                         {"windows": 3})
        self.assertEqual(by_name["CjguiWindowsWorkspaceHost"]["consumer_platforms"],
                         {"windows": 3})
        self.assertEqual(by_name["CjguiMacosApplicationHost"]["consumer_platforms"],
                         {"macos": 1})
        self.assertEqual(by_name["CjguiLinuxApplicationHost"]["consumer_platforms"],
                         {"linux": 1})

        proposal = self.api.build_proposal(inventory, usage)
        rows = {entry["symbol"]: entry for entry in proposal["symbols"]}
        for symbol in ("CjguiWindowsApplicationHost", "CjguiWindowsWorkspaceHost",
                       "CjguiWindowsWorkspaceReopenOutcome"):
            self.assertEqual(rows[symbol]["level"], "experimental")
            self.assertFalse(rows[symbol]["candidate_scope"])
            self.assertIn("macOS", rows[symbol]["reason"])

    def test_usage_scans_interpolation_expressions_but_ignores_literal_text(self):
        write(self.root / "src/interpolation_symbols.cj", """package cjgui

public class CjguiInterpolatedOnly { }
public class CjguiLiteralOnly { }
""")
        write(self.root / "examples/interpolation_consumer/src/main.cj", '''package interpolation_consumer

func use() {
    let literal = "CjguiLiteralOnly CjguiComposableUiWidget"
    // CjguiLiteralOnly in a comment is not use evidence.
    let frame = "value ${CjguiInterpolatedOnly()} inside ${"literal CjguiLiteralOnly"} text"
}
''')

        self.assertEqual(
            self.api.code_tokens('let text = "prefix ${CjguiInterpolatedOnly} suffix"'),
            {"let", "text", "CjguiInterpolatedOnly"})
        self.assertEqual(
            self.api.code_tokens("let one = 'prefix ${CjguiInterpolatedOnly} suffix'"),
            {"let", "one", "CjguiInterpolatedOnly"})
        self.assertEqual(
            self.api.code_tokens("let many = '''prefix ${CjguiInterpolatedOnly} suffix'''"),
            {"let", "many", "CjguiInterpolatedOnly"})
        self.assertEqual(
            self.api.code_tokens('let raw = #"prefix ${CjguiInterpolatedOnly} suffix"#'),
            {"let", "raw"})
        usage = self.api.scan_usage(self.root, self.api.scan_inventory(self.root))
        by_name = {entry["symbol"]: entry for entry in usage["symbols"]}
        self.assertEqual(by_name["CjguiInterpolatedOnly"]["consumers"], 1)
        self.assertEqual(by_name["CjguiInterpolatedOnly"]["consumer_names"],
                         ["examples/interpolation_consumer"])
        self.assertEqual(by_name["CjguiLiteralOnly"]["consumers"], 0)
        self.assertEqual(by_name["CjguiComposableUiWidget"]["consumers"], 5)

    def test_usage_rejects_explicit_consumer_root_inside_cjgui_copy(self):
        inventory = self.api.scan_inventory(self.root)
        copy_root = self.root / "examples/consumer_a/.cjgui/macos-build/framework"
        for path in (copy_root, copy_root / "src"):
            with self.assertRaises(self.api.CheckError):
                self.api.scan_usage(self.root, inventory, consumers=[path])
        default = self.api.scan_usage(self.root, inventory)
        by_name = {entry["symbol"]: entry for entry in default["symbols"]}
        self.assertEqual(by_name["SdkCopyOnlySymbol"]["consumers"], 0)

    def test_visual_entry_owner_member_keeps_owner_member_and_signature(self):
        write(self.root / "src/vector_graphics.cj", """package cjgui

public struct CjguiComposableUiVectorGeometry {
    public static func polyline(
        viewBoxWidth: Float64,
        viewBoxHeight: Float64,
        points: Array<CjguiComposableUiVectorPoint>
    ): Int64 {
        return 0
    }
}

public class CjguiInternalVectorGeometry {
    public static func polyline(): Unit {}
}
""")
        inventory = self.api.scan_inventory(self.root)
        usage = self.api.scan_usage(self.root, inventory)
        proposal = self.api.build_proposal(inventory, usage, visual_entries=[
            "CjguiComposableUiVectorGeometry.polyline",
            {"owner": "CjguiInternalVectorGeometry", "member": "polyline",
             "area": "visual_vector", "reason": "internal owner"},
            "CjguiComposableUiVectorGeometry.missing",
        ])
        rows = {entry["symbol"]: entry for entry in proposal["visual_entries"]}

        polyline = rows["CjguiComposableUiVectorGeometry.polyline"]
        self.assertEqual(polyline["level"], "supported")
        self.assertTrue(polyline["in_inventory"])
        self.assertEqual(polyline["owner"], "CjguiComposableUiVectorGeometry")
        self.assertEqual(polyline["member"], "polyline")
        self.assertEqual(polyline["kind"], "func")
        self.assertEqual(polyline["file"], "src/vector_graphics.cj")
        self.assertIn("public static func polyline(", polyline["signature"])
        self.assertIn("viewBoxWidth: Float64", polyline["signature"])

        internal = rows["CjguiInternalVectorGeometry.polyline"]
        self.assertEqual(internal["level"], "experimental")
        self.assertTrue(internal["internal_excluded"])

        missing = rows["CjguiComposableUiVectorGeometry.missing"]
        self.assertFalse(missing["in_inventory"])
        self.assertEqual(missing["level"], "experimental")
        self.assertEqual(proposal["summary"]["matched_visual_entries"], 2)
        self.assertEqual(proposal["summary"]["unmatched_visual_entries"], 1)

    def test_visual_entry_owner_init_keeps_every_public_constructor_overload(self):
        write(self.root / "src/vector_constructors.cj", """package cjgui

public struct CjguiComposableUiConstructorPoint {
    public let x: Float64
    public let y: Float64

    public init(x: Float64, y: Float64) {
        this.x = x
        this.y = y
    }
}

public class CjguiComposableUiConstructorPaint {
    public init(fill: String) {
    }

    public init(fill: String, strokeWidth: Float64) {
    }
}
""")
        inventory = self.api.scan_inventory(self.root)
        usage = self.api.scan_usage(self.root, inventory)
        proposal = self.api.build_proposal(inventory, usage, visual_entries=[
            "CjguiComposableUiConstructorPoint.init",
            "CjguiComposableUiConstructorPaint.init",
        ])
        rows = {entry["symbol"]: entry for entry in proposal["visual_entries"]}

        point = rows["CjguiComposableUiConstructorPoint.init"]
        self.assertEqual(point["level"], "supported")
        self.assertTrue(point["in_inventory"])
        self.assertEqual(point["owner"], "CjguiComposableUiConstructorPoint")
        self.assertEqual(point["member"], "init")
        self.assertEqual(point["kind"], "init")
        self.assertEqual(point["file"], "src/vector_constructors.cj")
        self.assertEqual(point["line"], 7)
        self.assertIn("public init(x: Float64, y: Float64)", point["signature"])
        self.assertEqual(len(point["declarations"]), 1)
        self.assertEqual(point["declarations"][0]["line"], 7)

        paint = rows["CjguiComposableUiConstructorPaint.init"]
        self.assertEqual(paint["level"], "supported")
        self.assertEqual(paint["kind"], "init")
        self.assertEqual(paint["file"], "src/vector_constructors.cj")
        self.assertEqual(paint["line"], 14)
        self.assertIn("public init(fill: String)", paint["signature"])
        # Both overloads stay in the record list; neither is silently dropped.
        self.assertEqual(
            [(entry["line"], entry["signature"])
             for entry in paint["declarations"]],
            [(14, "public init(fill: String)"),
             (17, "public init(fill: String, strokeWidth: Float64)")])

        self.assertEqual(proposal["summary"]["matched_visual_entries"], 2)
        self.assertEqual(proposal["summary"]["unmatched_visual_entries"], 0)


# ------------------------------------------------------------------
    # F3: signature compatibility, check, write-doc, compare
    # ------------------------------------------------------------------

    def test_signature_change_kind_is_additive_only(self):
        self.assertEqual(
            self.api.signature_change_kind(
                "func", "public func f(a: Int64): Unit",
                "public func f(a: Int64, b!: Int64 = 1): Unit"),
            "additive")
        self.assertEqual(
            self.api.signature_change_kind(
                "func", "public func f(a: Int64): Unit",
                "public func f(a: Int64, b: Int64 = 1): Unit"),
            "breaking")  # positional parameter is not a named parameter
        self.assertEqual(
            self.api.signature_change_kind(
                "func", "public func f(a: Int64): Unit",
                "public func f(a: Int64, b!: Int64): Unit"),
            "breaking")  # required parameter is not optional
        self.assertEqual(
            self.api.signature_change_kind(
                "func", "public func f(a: Int64): Unit",
                "public func f(renamed: Int64): Unit"),
            "breaking")
        self.assertEqual(
            self.api.signature_change_kind(
                "func", "public func f(a: Int64 = 1): Unit",
                "public func f(a: Int64 = 2): Unit"),
            "breaking")
        self.assertEqual(
            self.api.signature_change_kind(
                "func", "public func f(a: Int64): Unit",
                "public func f(a: Int64): Bool"),
            "breaking")
        self.assertEqual(
            self.api.signature_change_kind(
                "init", "public init(a: Int64)",
                "public init(a: Int64, b!: Bool = false)"),
            "additive")

    def test_inventory_extracts_enum_cases_for_additive_check(self):
        inventory = self.api.scan_inventory(self.root)
        rows = {entry["symbol"]: entry for entry in inventory["symbols"]}
        self.assertEqual(rows["CjguiComposableUiColor"]["enum_cases"],
                         ["Red", "Blue"])
        self.assertNotIn("enum_cases", rows["CjguiComposableUiWidget"])

    def test_check_contract_accepts_supported_declarations_members_and_visual_groups(self):
        stability = stability_fixture(self.api, self.root)
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(report["ok"], report["errors"])
        self.assertEqual(report["summary"]["supported_symbols"], 7)
        self.assertEqual(report["summary"]["supported_members"], 1)
        self.assertEqual(report["summary"]["supported_declarations"], 7)
        self.assertEqual(report["summary"]["visual_groups"],
                         {"visual_effects": 1, "visual_animation": 1,
                          "visual_vector": 1})
        self.assertEqual(report["summary"]["attributed_usage_symbols"], 6)
        rendered = self.api.format_check_report(report)
        self.assertIn("check_public_api: OK", rendered)
        self.assertIn("supported=7", rendered)

    def test_check_contract_allows_appended_optional_named_parameter(self):
        stability = stability_fixture(self.api, self.root)
        path = self.root / "src/composable_ui.cj"
        text = path.read_text()
        path.write_text(text.replace(
            "third!: Bool = false\n",
            "third!: Bool = false,\n    fourth!: Int64 = 0\n"))
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(report["ok"], report["errors"])

    def test_check_contract_reports_breaking_signature_changes(self):
        stability = stability_fixture(self.api, self.root)
        path = self.root / "src/composable_ui.cj"
        original = path.read_text()
        path.write_text(original.replace("second: String", "second: Int64"))
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        messages = [error["message"] for error in errors_by_kind(
            report, "signature-breaking")]
        self.assertTrue(any("cjguiComposableMultiLine" in message
                            for message in messages), messages)

        path.write_text(original.replace(
            "public func member(): Unit {}",
            "public func member(value: Int64): Unit {}"))
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        messages = [error["message"] for error in report["errors"]]
        self.assertTrue(any("CjguiComposableUiWidget.member" in message
                            for message in messages), messages)
        path.write_text(original)

    def test_check_contract_rejects_inconsistent_baseline_fingerprint(self):
        stability = stability_fixture(self.api, self.root)
        row = next(row for row in stability["symbols"]
                   if row["symbol"] == "CjguiComposableUiWidget")
        row["declarations"][0]["fingerprint_sha256"] = "0" * 64
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        errors = errors_by_kind(report, "baseline-fingerprint-mismatch")
        self.assertEqual([error["symbol"] for error in errors],
                         ["CjguiComposableUiWidget"])
        self.assertIn("signature hashes to", errors[0]["message"])

    def test_check_contract_reports_missing_supported_symbol(self):
        stability = stability_fixture(self.api, self.root)
        path = self.root / "shared_operation_core/src/shared.cj"
        path.write_text(path.read_text().replace(
            "public class CjguiSharedThing { }", ""))
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        missing = errors_by_kind(report, "symbol-missing")
        self.assertTrue(any(error["symbol"] == "CjguiSharedThing"
                            for error in missing), report["errors"])
        self.assertIn("CjguiSharedThing",
                      self.api.format_check_report(report))

    def test_check_contract_rejects_added_enum_case(self):
        stability = stability_fixture(self.api, self.root)
        path = self.root / "src/composable_ui.cj"
        path.write_text(path.read_text().replace(
            "| Red | Blue }", "| Red | Blue | Green }"))
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        messages = [error["message"] for error in errors_by_kind(
            report, "enum-incompatible")]
        self.assertTrue(any("Green" in message for message in messages),
                        report["errors"])

    def test_check_contract_requires_usage_attribution(self):
        stability = stability_fixture(self.api, self.root)
        stability["symbols"] = [
            row for row in stability["symbols"] if row["symbol"] != "SingleUse"]
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        unattributed = errors_by_kind(report, "usage-unattributed")
        self.assertEqual([error["symbol"] for error in unattributed], ["SingleUse"])
        self.assertIn("2 ordinary consumers", unattributed[0]["message"])

    def test_check_contract_requires_visual_groups_and_supported_entries(self):
        stability = stability_fixture(self.api, self.root)
        missing_group = json.loads(json.dumps(stability))
        del missing_group["visual_groups"]["visual_effects"]
        report = self.api.check_contract(self.root, missing_group)
        self.assertIn("visual-group-missing",
                      [error["kind"] for error in report["errors"]])

        downgraded = json.loads(json.dumps(stability))
        for row in downgraded["symbols"]:
            if row["symbol"] == "CjguiVisualEffectEntry":
                row["level"] = "experimental"
        report = self.api.check_contract(self.root, downgraded)
        self.assertFalse(report["ok"])
        self.assertTrue(errors_by_kind(report, "visual-entry-downgraded"))
        self.assertTrue(any(error["symbol"] == "CjguiVisualEffectEntry"
                            for error in report["errors"]))

        deleted_entry = json.loads(json.dumps(stability))
        deleted_entry["visual_groups"]["visual_effects"]["entries"] = []
        deleted_entry["summary"]["visual_groups"]["visual_effects"] = 0
        report = self.api.check_contract(self.root, deleted_entry)
        self.assertFalse(report["ok"])
        self.assertTrue(errors_by_kind(report, "visual-group-empty"))
        self.assertTrue(any(
            error["kind"] == "visual-entry-missing"
            and error["symbol"] == "CjguiVisualEffectEntry"
            for error in report["errors"]), report["errors"])

    def test_visual_gate_status_is_derived_from_structured_checks(self):
        stability = stability_fixture(self.api, self.root)
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(report["ok"], report["errors"])
        self.assertEqual(
            report["summary"]["visual_gate_status"],
            {"visual_effects": "open", "visual_animation": "open",
             "visual_vector": "open"})

        effects = stability["visual_groups"]["visual_effects"]
        for check in effects["release_gate"]["checks"]:
            check["status"] = "complete"
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(report["ok"], report["errors"])
        self.assertEqual(
            report["summary"]["visual_gate_status"]["visual_effects"], "complete")
        self.assertEqual(
            report["summary"]["visual_gate_status"]["visual_animation"], "open")

        doc = self.api.build_public_api_doc(stability)
        self.assertIn("`visual_effects` `complete`", doc)
        self.assertIn("`visual_animation` `open`", doc)
        self.assertIn("已完成：签名检查（`signature_check`）", doc)
        self.assertIn("待办：人工观察（`human_observation`）：待人工", doc)
        self.assertNotIn("pending_f6", doc)

        # One non-complete check reopens the gate even when everything else passed.
        effects["release_gate"]["checks"][-1]["status"] = "external"
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(report["ok"], report["errors"])
        self.assertEqual(
            report["summary"]["visual_gate_status"]["visual_effects"], "open")

    def test_visual_gate_schema_rejects_hardcoded_and_invalid_evidence(self):
        stability = stability_fixture(self.api, self.root)
        effects = stability["visual_groups"]["visual_effects"]

        effects["status"] = "pending_f6"
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(errors_by_kind(report, "visual-group-status-hardcoded"),
                        report["errors"])
        del effects["status"]

        effects["release_gate"]["status"] = "pending_f6"
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(errors_by_kind(report, "visual-gate-status-hardcoded"),
                        report["errors"])
        del effects["release_gate"]["status"]

        effects["release_gate"]["checks"][0]["status"] = "done"
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(errors_by_kind(report, "visual-gate-check-status-invalid"),
                        report["errors"])
        effects["release_gate"]["checks"][0]["status"] = "complete"

        effects["release_gate"]["checks"][0]["evidence"] = ""
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(errors_by_kind(report, "visual-gate-check-invalid"),
                        report["errors"])
        effects["release_gate"]["checks"][0]["evidence"] = "fixture evidence"

        effects["release_gate"]["checks"][0]["kind"] = "manual"
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(errors_by_kind(report, "visual-gate-check-kind-invalid"),
                        report["errors"])
        effects["release_gate"]["checks"][0]["kind"] = "automated"

        missing = effects["release_gate"]["checks"].pop()
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(any(
            error["kind"] == "visual-gate-check-missing"
            and error["symbol"] == "visual_effects"
            and missing["id"] in error["message"]
            for error in report["errors"]), report["errors"])
        effects["release_gate"]["checks"].append(missing)

        effects["classification"]["status"] = "draft"
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(errors_by_kind(report, "visual-classification-invalid"),
                        report["errors"])

        del effects["classification"]
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(errors_by_kind(report, "visual-classification-missing"),
                        report["errors"])

    def test_visual_evidence_summary_counts_must_match_checks(self):
        stability = stability_fixture(self.api, self.root)
        stability["summary"].update(
            self.api._visual_evidence_summary(stability["visual_groups"]))
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(report["ok"], report["errors"])
        self.assertEqual(
            stability["summary"]["named_visual_entries_total"], 3)
        self.assertEqual(
            stability["summary"]["named_visual_entries_human_pending"], 3)
        self.assertEqual(
            stability["summary"]["named_visual_entries_package_example_pending"], 0)

        stability["summary"]["named_visual_entries_human_pending"] = 0
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        self.assertTrue(any(
            error["kind"] == "visual-count-mismatch"
            and error["symbol"] == "named_visual_entries_human_pending"
            for error in report["errors"]), report["errors"])

    def test_check_contract_rejects_internal_and_platform_excluded_supported(self):
        write(self.root / "src/platform_exclusive.cj", """package cjgui

@When[os == "Linux"]
public func CjguiLinuxExclusive(): Unit {}
""")
        stability = stability_fixture(self.api, self.root)
        by_name = {}
        for entry in self.api.scan_inventory(self.root)["symbols"]:
            by_name.setdefault(entry["symbol"], []).append(entry)
        stability["symbols"].append(
            symbol_row(by_name["CjguiLinuxExclusive"], "supported", "other",
                       "CjguiLinuxExclusive"))
        for row in stability["symbols"]:
            if row["symbol"] == "CjguiInternalThing":
                row["level"] = "supported"
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        self.assertTrue(any(error["kind"] == "internal-symbol"
                            and error["symbol"] == "CjguiInternalThing"
                            for error in report["errors"]), report["errors"])
        self.assertTrue(any(error["kind"] == "platform-excluded-symbol"
                            and error["symbol"] == "CjguiLinuxExclusive"
                            for error in report["errors"]), report["errors"])

    def test_check_contract_checks_every_constructor_overload(self):
        stability = stability_fixture(self.api, self.root)
        write(self.root / "src/vector_constructors.cj", """package cjgui

public class CjguiComposableUiConstructorPaint {
    public init(fill: String) {
    }

    public init(fill: String, strokeWidth: Float64) {
    }
}
""")
        by_name = {}
        for entry in self.api.scan_inventory(self.root)["symbols"]:
            by_name.setdefault(entry["symbol"], []).append(entry)
        row = member_row(self.api, self.root, by_name,
                         "CjguiComposableUiConstructorPaint", "init",
                         "supported", "visual_vector")
        self.assertEqual(len(row["declarations"]), 2)
        stability["symbols"].append(row)
        stability["visual_groups"]["visual_vector"]["entries"].append(row["symbol"])
        stability["summary"]["visual_groups"]["visual_vector"] += 1
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(report["ok"], report["errors"])

        path = self.root / "src/vector_constructors.cj"
        path.write_text(path.read_text().replace(
            "    public init(fill: String, strokeWidth: Float64) {\n    }\n", ""))
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        messages = [error["message"] for error in report["errors"]]
        self.assertTrue(any("CjguiComposableUiConstructorPaint.init" in message
                            for message in messages), messages)

    def test_write_doc_is_deterministic_and_documents_scope(self):
        stability = stability_fixture(self.api, self.root)
        first = self.api.build_public_api_doc(stability)
        second = self.api.build_public_api_doc(stability)
        self.assertEqual(first, second)
        for expected in [
            "0.0.0", "additive_only", "abi_promise", "supported 顶层声明",
            "supported 成员声明", "CjguiComposableUiWidget.member",
            "public func member(): Unit", "特效组", "动画组", "矢量图形组",
            "裁剪容器内子节点外投影", "deprecated", "发布门汇总",
            "`open`", "已完成：", "待办：", "human_observation",
            "formal_sign_off", "`pending`", "`external`",
        ]:
            self.assertIn(expected, first)
        self.assertNotIn("pending_f6", first)
        with tempfile.TemporaryDirectory(prefix="cjgui-public-api-doc-") as temporary:
            out = Path(temporary)
            stability_file = out / "stability.json"
            stability_file.write_text(json.dumps(stability, ensure_ascii=False))
            first_file = out / "first.md"
            second_file = out / "second.md"
            for destination in (first_file, second_file):
                completed = subprocess.run(
                    [sys.executable, str(SCRIPT), "write-doc",
                     "--root", str(self.root),
                     "--stability", str(stability_file),
                     "--output", str(destination)],
                    capture_output=True, text=True)
                self.assertEqual(completed.returncode, 0, completed.stderr)
            self.assertEqual(first_file.read_bytes(), second_file.read_bytes())

    def test_compare_reports_added_removed_and_signature_changes(self):
        old = self.api.scan_inventory(self.root)
        path = self.root / "src/composable_ui.cj"
        text = path.read_text()
        path.write_text(text.replace(
            "third!: Bool = false\n",
            "third!: Bool = false,\n    fourth!: Int64 = 0\n").replace(
            "| Red | Blue }", "| Red | Blue | Green }"))
        extra = self.root / "src/extra.cj"
        extra.write_text(extra.read_text()
                         + "\npublic func CjguiBrandNew(): Unit {}\n")
        extra.write_text(extra.read_text().replace(
            "public func SingleUse(): Unit {}\n", ""))
        new = self.api.scan_inventory(self.root)
        result = self.api.compare_inventories(old, new)

        self.assertEqual(result["summary"]["removed"], 1)
        self.assertIn("SingleUse", [entry["symbol"] for entry in result["removed"]])
        self.assertIn("CjguiBrandNew", [entry["symbol"] for entry in result["added"]])
        changes = {entry["symbol"]: entry for entry in result["changes"]}
        self.assertEqual(changes["cjguiComposableMultiLine"]["classification"],
                         "additive")
        self.assertTrue(any(
            detail["classification"] == "additive"
            and "optional named parameter" in detail["detail"]
            for detail in changes["cjguiComposableMultiLine"]["declarations"]))
        self.assertEqual(changes["CjguiComposableUiColor"]["classification"],
                         "breaking")
        self.assertTrue(any("enum case added: Green" in detail["detail"]
                            for detail in changes["CjguiComposableUiColor"]["declarations"]))
        self.assertGreaterEqual(result["summary"]["breaking"], 2)

        with tempfile.TemporaryDirectory(prefix="cjgui-compare-") as temporary:
            out = Path(temporary)
            old_file = out / "old.json"
            new_file = out / "new.json"
            result_file = out / "compare.json"
            old_file.write_text(json.dumps(old))
            new_file.write_text(json.dumps(new))
            completed = subprocess.run(
                [sys.executable, str(SCRIPT), "compare", str(old_file),
                 str(new_file), "--output", str(result_file),
                 "--fail-on-breaking"],
                capture_output=True, text=True)
            self.assertEqual(completed.returncode, 1, completed.stderr)
            payload = json.loads(result_file.read_text())
            self.assertEqual(payload["command"], "compare")
            self.assertGreater(payload["summary"]["breaking"], 0)
            completed = subprocess.run(
                [sys.executable, str(SCRIPT), "compare", str(old_file),
                 str(new_file), "--output", str(result_file)],
                capture_output=True, text=True)
            self.assertEqual(completed.returncode, 0, completed.stderr)

    def test_check_cli_returns_nonzero_and_names_missing_item(self):
        stability = stability_fixture(self.api, self.root)
        with tempfile.TemporaryDirectory(prefix="cjgui-check-cli-") as temporary:
            out = Path(temporary)
            stability_file = out / "stability.json"
            stability_file.write_text(json.dumps(stability, ensure_ascii=False))
            completed = subprocess.run(
                [sys.executable, str(SCRIPT), "check", "--root", str(self.root),
                 "--stability", str(stability_file)],
                capture_output=True, text=True)
            self.assertEqual(completed.returncode, 0, completed.stdout
                             + completed.stderr)
            self.assertIn("check_public_api: OK", completed.stdout)

            stability["symbols"] = [
                row for row in stability["symbols"]
                if row["symbol"] != "SingleUse"]
            stability_file.write_text(json.dumps(stability, ensure_ascii=False))
            completed = subprocess.run(
                [sys.executable, str(SCRIPT), "check", "--root", str(self.root),
                 "--stability", str(stability_file)],
                capture_output=True, text=True)
            self.assertEqual(completed.returncode, 1, completed.stderr)
            self.assertIn("SingleUse", completed.stdout)
            self.assertIn("ordinary consumers", completed.stdout)

            completed = subprocess.run(
                [sys.executable, str(SCRIPT), "check", "--root", str(self.root),
                 "--stability", str(stability_file), "--json"],
                capture_output=True, text=True)
            payload = json.loads(completed.stdout)
            self.assertTrue(payload["errors"])
            self.assertFalse(payload["ok"])

            missing = out / "missing.json"
            completed = subprocess.run(
                [sys.executable, str(SCRIPT), "check", "--root", str(self.root),
                 "--stability", str(missing)],
                capture_output=True, text=True)
            self.assertEqual(completed.returncode, 2, completed.stderr)
            self.assertIn("cannot read", completed.stderr)

    # ------------------------------------------------------------------
    # Wave 7C F3 rework regressions
    # ------------------------------------------------------------------

    def test_compare_retains_every_overload_of_one_symbol(self):
        write(self.root / "src/text_overloads.cj", """package cjgui

public func cjguiComposableText(nodeId: Int64, style: CjguiComposableUiStyle): Unit {}

public func cjguiComposableText(nodeId: Int64, boundStyle: CjguiComposableUiBoundStyle): Unit {}
""")
        old = self.api.scan_inventory(self.root)
        overloads = [entry for entry in old["symbols"]
                     if entry["symbol"] == "cjguiComposableText"]
        self.assertEqual(len(overloads), 2)

        # Cancel only the public declaration of the FIRST overload ("style").
        # A name-keyed normalizer keeps the last row and silently misses this.
        path = self.root / "src/text_overloads.cj"
        path.write_text(path.read_text().replace(
            "public func cjguiComposableText(nodeId: Int64, style:",
            "func cjguiComposableText(nodeId: Int64, style:"))
        new = self.api.scan_inventory(self.root)
        overloads = [entry for entry in new["symbols"]
                     if entry["symbol"] == "cjguiComposableText"]
        self.assertEqual(len(overloads), 1)

        result = self.api.compare_inventories(old, new)
        change = next(entry for entry in result["changes"]
                      if entry["symbol"] == "cjguiComposableText")
        self.assertEqual(change["classification"], "breaking")
        self.assertTrue(any(
            detail["old_signature"]
            and "style: CjguiComposableUiStyle" in detail["old_signature"]
            for detail in change["declarations"]), change)
        self.assertGreaterEqual(result["summary"]["breaking"], 1)

        with tempfile.TemporaryDirectory(prefix="cjgui-compare-overload-") as temporary:
            out = Path(temporary)
            old_file = out / "old.json"
            new_file = out / "new.json"
            result_file = out / "compare.json"
            old_file.write_text(json.dumps(old))
            new_file.write_text(json.dumps(new))
            completed = subprocess.run(
                [sys.executable, str(SCRIPT), "compare", str(old_file),
                 str(new_file), "--output", str(result_file),
                 "--fail-on-breaking"],
                capture_output=True, text=True)
            self.assertEqual(completed.returncode, 1, completed.stderr)
            payload = json.loads(result_file.read_text())
            signatures = [
                detail["old_signature"]
                for entry in payload["changes"]
                for detail in entry["declarations"]]
            self.assertTrue(any(signature and "style: CjguiComposableUiStyle" in signature
                                for signature in signatures), payload)

    def test_check_contract_checks_each_overload_macos_availability(self):
        write(self.root / "src/text_overloads.cj", """package cjgui

public func cjguiComposableText(nodeId: Int64, style: CjguiComposableUiStyle): Unit {}

public func cjguiComposableText(nodeId: Int64, boundStyle: CjguiComposableUiBoundStyle): Unit {}
""")
        stability = stability_fixture(self.api, self.root)
        by_name = {}
        for entry in self.api.scan_inventory(self.root)["symbols"]:
            by_name.setdefault(entry["symbol"], []).append(entry)
        stability["symbols"].append(symbol_row(
            by_name["cjguiComposableText"], "supported", "layout",
            "cjguiComposableText"))
        report = self.api.check_contract(self.root, stability)
        self.assertTrue(report["ok"], report["errors"])

        # Keep the provider available on macOS only through the OTHER overload;
        # the platform union still contains macOS, but this overload no longer does.
        path = self.root / "src/text_overloads.cj"
        path.write_text(path.read_text().replace(
            "public func cjguiComposableText(nodeId: Int64, style:",
            '@When[os == "Windows"]\npublic func cjguiComposableText(nodeId: Int64, style:'))
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        errors = errors_by_kind(report, "platform-excluded-symbol")
        self.assertTrue(any(
            "cjguiComposableText" in error["symbol"]
            and "style: CjguiComposableUiStyle" in error["message"]
            for error in errors), report["errors"])

        with tempfile.TemporaryDirectory(prefix="cjgui-check-overload-") as temporary:
            stability_file = Path(temporary) / "stability.json"
            stability_file.write_text(json.dumps(stability, ensure_ascii=False))
            completed = subprocess.run(
                [sys.executable, str(SCRIPT), "check", "--root", str(self.root),
                 "--stability", str(stability_file)],
                capture_output=True, text=True)
            self.assertEqual(completed.returncode, 1, completed.stdout
                             + completed.stderr)
            self.assertIn("style: CjguiComposableUiStyle", completed.stdout)

    def test_check_reports_consumed_symbol_missing_from_source(self):
        stability = stability_fixture(self.api, self.root)
        path = self.root / "src/extra.cj"
        path.write_text(path.read_text().replace(
            "public class CjguiInternalThing { }\n", ""))
        report = self.api.check_contract(self.root, stability)
        self.assertFalse(report["ok"])
        errors = errors_by_kind(report, "usage-declaration-missing")
        target = [error for error in errors
                  if error["symbol"] == "CjguiInternalThing"]
        self.assertTrue(target, report["errors"])
        self.assertIn("3 ordinary consumers", target[0]["message"])
        self.assertIn("no source declaration", target[0]["message"])

    def test_check_default_consumers_include_packaged_examples(self):
        with tempfile.TemporaryDirectory(prefix="cjgui-exported-sdk-") as temporary:
            package = Path(temporary) / "sdk"
            cjgui = package / "framework/cjgui"
            write(cjgui / "src/api.cj", """package cjgui

public class CjguiExportedSurface { }
public class CjguiVisualEffectEntry { }
public class CjguiVisualAnimationEntry { }
public class CjguiVisualVectorEntry { }
""")
            write(cjgui / "shared_operation_core/src/shared.cj",
                  "package cjgui_shared_operation_core\n\npublic class CjguiExportedShared { }\n")
            write(cjgui / "templates/macos_application/ui_only/src/main.cj", """package ui_only

func use() {
    CjguiExportedSurface()
}
""")
            for name in ("generated_panel_consumer", "rule_set_window_app"):
                write(package / f"consumers/{name}/src/main.cj", f"""package {name}

func use() {{
    CjguiExportedSurface()
}}
""")
            inventory = self.api.scan_inventory(cjgui)
            usage = self.api.scan_usage(cjgui, inventory)
            self.assertEqual(usage["summary"]["consumers"], 3, usage["consumers"])

            by_name = {}
            for entry in inventory["symbols"]:
                by_name.setdefault(entry["symbol"], []).append(entry)
            stability = {
                "format": self.api.FORMAT,
                "compatibility": "additive_only",
                "levels": dict(self.api.LEVELS),
                "symbols": [
                    symbol_row(by_name["CjguiExportedSurface"], "experimental",
                               "other", "CjguiExportedSurface", consumers=3),
                    symbol_row(by_name["CjguiVisualEffectEntry"], "supported",
                               "visual_effects", "CjguiVisualEffectEntry"),
                    symbol_row(by_name["CjguiVisualAnimationEntry"], "supported",
                               "visual_animation", "CjguiVisualAnimationEntry"),
                    symbol_row(by_name["CjguiVisualVectorEntry"], "supported",
                               "visual_vector", "CjguiVisualVectorEntry"),
                ],
                "visual_groups": {
                    "visual_effects": {"entries": ["CjguiVisualEffectEntry"]},
                    "visual_animation": {"entries": ["CjguiVisualAnimationEntry"]},
                    "visual_vector": {"entries": ["CjguiVisualVectorEntry"]},
                },
            }
            stability_file = package / "PUBLIC-API.json"
            stability_file.write_text(json.dumps(stability, ensure_ascii=False))

            command = [sys.executable, str(SCRIPT), "check",
                       "--root", str(cjgui), "--stability", str(stability_file)]
            completed = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(completed.returncode, 0,
                             completed.stdout + completed.stderr)

            stability["symbols"] = [
                row for row in stability["symbols"]
                if row["symbol"] != "CjguiExportedSurface"]
            stability_file.write_text(json.dumps(stability, ensure_ascii=False))
            completed = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(completed.returncode, 1,
                             completed.stdout + completed.stderr)
            self.assertIn("CjguiExportedSurface", completed.stdout)
            self.assertIn("3 ordinary consumers", completed.stdout)

    def test_readme_distinguishes_supported_from_experimental(self):
        runtime = Path(__file__).resolve().parents[2]
        readme = (runtime / "README.md").read_text(encoding="utf-8")
        levels = {
            row["symbol"]: row["level"]
            for row in json.loads(
                (runtime / "public_api_stability.json").read_text(encoding="utf-8")
            )["symbols"]
        }
        # Titles can change independently of line numbers. Each of these sections
        # discusses supported declarations, sometimes alongside experimental members.
        mixed_sections = (
            "从 SDK 开始", "定义可组合窗口", "macOS 系统全屏与窗口事实",
            "accepted 文字位置、选择恢复与上下文菜单", "树形数据与多选",
            "虚拟卡片网格", "公共布局原语", "字段控件与状态反馈", "运行时生成式接入",
            "应用复合组件", "公共整数滑块", "交互状态与主题", "效果组与 alpha 遮罩",
            "表单与选择列表组合", "普通多行文本范围定位", "只读文本溢出",
            "标准草稿表单的混合接入", "可搜索选择面板", "重复组件实例与命令生命周期",
            "可组合矢量图形", "应用命令、菜单与快捷键", "开发者诊断",
        )
        sections = dict(re.findall(
            r"^#{2,3} ([^\n]+)\n(.*?)(?=^#{2,3} |\Z)", readme, re.M | re.S))
        for title in mixed_sections:
            with self.subTest(section=title):
                headings = [heading for heading in sections if title in heading]
                self.assertTrue(headings, f"Missing README section: {title}")
                for heading in headings:
                    self.assertNotRegex(heading, r"(?i)experimental|实验性")

        documented_levels = {
            "从 SDK 开始": ("CjguiGeneratedUiDocumentSession", "CjguiUiDocumentHistoryPolicy"),
            "运行时生成式接入": ("CjguiGeneratedUiCapabilityCatalog", "CjguiGeneratedUiBindingProvider"),
            "效果组与 alpha 遮罩": ("CjguiComposableUiEffectGroup", "CjguiComposableUiLinearAlphaMask"),
            "可组合矢量图形": ("cjguiComposableVectorGraphic", "CjguiComposableUiVectorGeometry.ellipse"),
            "应用命令、菜单与快捷键": ("CjguiComposableUiCommand", "CjguiCommandToolbarPlacement"),
        }
        for title, symbols in documented_levels.items():
            body = next(body for heading, body in sections.items() if heading.startswith(title))
            for symbol in symbols:
                with self.subTest(section=title, symbol=symbol):
                    level = levels.get(symbol, "experimental")
                    self.assertRegex(body, rf"`{re.escape(symbol)}`[^。；]*`{level}`")

        self.assertNotRegex(
            readme,
            r"(?:所有上述|上述|以上|这些|这组)\s*(?:API|入口)\s*(?:目前|当前)?\s*"
            r"(?:仍)?(?:为|是)\s*`?experimental"
            r"|实例/命令 API 是仓颉公共实验接口|共同操作为 experimental"
            r"|背景模糊在同一实验声明上设置",
        )
        self.assertIn("未列入清单的入口仍为 `experimental`", readme)
        self.assertIn("包版本仍为 `0.0.0`", readme)
        self.assertIn("当前是首版候选而非稳定控件库", readme)
        self.assertIn("不宣布稳定版本或 ABI", readme)
        self.assertIn("SURFACE version=1.0 stability=experimental", readme)

    def test_preview_documents_distinguish_symbol_levels_from_protocol_metadata(self):
        preview = Path(__file__).resolve().parents[2] / "preview"
        subset = (preview / "MACOS_CANDIDATE_SUBSET.md").read_text(encoding="utf-8")
        manifest = (preview / "FRAMEWORK_PREVIEW_MANIFEST.md").read_text(encoding="utf-8")
        for name, document, policy in (
            ("candidate subset", subset, "清单外公共符号默认 `experimental`"),
            ("preview manifest", manifest, "Unlisted public symbols default to `experimental`"),
        ):
            with self.subTest(document=name):
                text = " ".join(document.split())
                for phrase in (policy, "`supported`", "`additive_only`",
                               "`stability=experimental`", "`0.0.0`"):
                    self.assertIn(phrase, text)
        self.assertIn("不宣布 stable 或二进制 ABI", subset)
        self.assertIn("no stable version or binary ABI is announced", manifest)
        for group in ("visual_effects", "visual_animation", "visual_vector"):
            with self.subTest(group=group):
                self.assertRegex(subset, rf"#### [^\n]+`{group}`")
        self.assertNotIn("part of that experimental surface", manifest)


if __name__ == "__main__":
    unittest.main()

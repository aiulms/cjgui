"""Exercise the portable visual-review CLI through its public commands."""
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPTS = Path(__file__).resolve().parents[2] / "skills/cjgui-app-dev/scripts"
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aH1sAAAAASUVORK5CYII="
)


class VisualReview(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory(prefix="CJGUI Visual Review ")
        self.addCleanup(workspace.cleanup)
        self.base = Path(workspace.name).resolve()
        self.env = {
            **os.environ,
            "CJGUI_FEEDBACK_HOME": str(self.base / "Feedback Hub"),
            "CJGUI_VISUAL_REFERENCE_ROOT": str(self.base / "Design Reference 参考"),
        }
        self.root = Path(self.env["CJGUI_VISUAL_REFERENCE_ROOT"])
        self.root.mkdir()
        self.image = self.base / "Candidate Screenshot.png"
        self.image.write_bytes(PNG)
        self.diagnostic = self.base / "Layout Export.json"
        self.diagnostic.write_text('{"version":7}')
        (self.root / "Buttons.md").write_text("# Buttons", encoding="utf-8")
        (self.root / "Gallery.md").write_text("# Gallery", encoding="utf-8")
        for name in ("Mac.png", "Phone.png"):
            (self.root / name).write_bytes(PNG)
        self.index = {
            "schema": 1,
            "entries": [{
                "id": "buttons",
                "title": "Buttons",
                "components": ["button"],
                "platforms": ["macos", "ios"],
                "document": "Buttons.md",
                "gallery": "Gallery.md",
                "source_url": "https://example.test/buttons",
                "snapshot_at": "2026-11-12",
                "images": [
                    {"path": filename, "sha256": hashlib.sha256(PNG).hexdigest(), "platform": platform}
                    for filename, platform in (("Mac.png", "macos"), ("Phone.png", "ios"))
                ],
            }],
        }
        self.write_index()
        self.call(SCRIPTS / "feedback.py", "register", "--project", "app-a", "--app", self.base)

    def write_index(self):
        (self.root / "reference-index.json").write_text(json.dumps(self.index), encoding="utf-8")

    def call(self, script, *args, ok=True):
        result = subprocess.run(
            [sys.executable, "-B", str(script), *map(str, args)],
            cwd=self.base, env=self.env, capture_output=True, text=True,
        )
        if ok:
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(result.stdout)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        return result.stderr

    def visual(self, *args, **kwargs):
        return self.call(SCRIPTS / "visual_review.py", *args, **kwargs)

    def prepare(self, *extra, include_image=True, include_state=True, ok=True):
        args = ("prepare", "--project", "app-a", "--platform", "macos", "--component", "button",
                "--actor", "developer:fixture")
        if include_image:
            args += ("--image", self.image, "--diagnostic", self.diagnostic)
        if include_state:
            args += ("--state", "Normal toolbar",)
        return self.visual(*args, *extra, ok=ok)

    def result(self, prepared):
        path = Path(prepared["template"])
        return path, json.loads(path.read_text(encoding="utf-8"))

    def finish(self, prepared, *, value=None, ok=True):
        path = Path(prepared["template"])
        if value is not None:
            path = self.base / "Filled Review.json"
            path.write_text(json.dumps(value), encoding="utf-8")
        return self.visual("finish", "--project", "app-a", "--run", prepared["run"], "--input", path, ok=ok)

    def passing_review(self, prepared):
        _, value = self.result(prepared)
        for row in value["checks"]:
            row.update(
                result="pass", viewed=[{"input": "image-1", "region": "Toolbar, center button"}],
                basis="The entire label is visible with balanced insets in the inspected state.",
            )
        return value

    def test_unexamined_remaining_space_prevents_layout_pass(self):
        prepared = self.prepare('--candidate', 'build:space', '--component', 'scroll-layout')
        _, template = self.result(prepared)
        rows = {r['id']: r for r in template['checks']}
        self.assertIn('scroll-layout.space', rows)
        self.assertEqual(rows['scroll-layout.space']['result'], 'unknown')
        value = self.passing_review(prepared)
        row = next(r for r in value['checks'] if r['id'] == 'scroll-layout.space')
        row.update(result='unknown', viewed=[], basis='Missing resized window and intended space allocation.')
        self.assertEqual(self.finish(prepared, value=value)['verdict'], 'inconclusive')

    def test_explained_short_form_whitespace_can_pass(self):
        prepared = self.prepare('--candidate', 'build:short-form', '--component', 'scroll-layout')
        value = self.passing_review(prepared)
        rows = {r['id']: r for r in value['checks']}
        self.assertIn('scroll-layout.space', rows)
        rows['scroll-layout.space'].update(
            viewed=[{'input': 'image-1', 'region': 'Full client area and short form'}],
            basis='Fixture judgment: a short form deliberately keeps natural height; '
                  'no expandable editor competes for the remaining space. No blank-area threshold applies.')
        self.assertEqual(self.finish(prepared, value=value)['verdict'], 'pass')

    def test_selected_platform_zero_findings_and_terminal_receipt(self):
        prepared = self.prepare("--candidate", "build:123")
        self.assertEqual(prepared["status"], "started")
        self.assertEqual(prepared["inputs"][0]["sha256"], hashlib.sha256(PNG).hexdigest())
        self.assertEqual(Path(prepared["references"][0]["images"][0]["path"]).name, "Mac.png")
        self.assertEqual(len(prepared["references"][0]["images"]), 1)
        receipt = self.finish(prepared, value=self.passing_review(prepared))
        self.assertEqual((receipt["status"], receipt["verdict"], receipt["finding_count"]), ("completed", "pass", 0))
        original = Path(receipt["receipt"]).read_bytes()
        self.assertIn("already finished", self.finish(prepared, ok=False))
        self.assertEqual(Path(receipt["receipt"]).read_bytes(), original)
        listing = self.visual("list", "--project", "app-a")
        self.assertEqual(listing["runs"][0]["verdict"], "pass")
        record = self.visual("show", "--project", "app-a", "--run", prepared["run"])
        self.assertEqual(record["finish"]["verdict"], "pass")

    def test_drift_and_disappearance_prevent_completion(self):
        prepared = self.prepare("--candidate", "build:123")
        value = self.passing_review(prepared)
        self.diagnostic.write_text('{"version":8}')
        self.assertIn("changed", self.finish(prepared, value=value, ok=False))
        self.diagnostic.write_text('{"version":7}')
        self.image.unlink()
        self.assertIn("missing", self.finish(prepared, value=value, ok=False))
        value.update(status="interrupted", reason="The screenshot was removed during review.")
        self.assertEqual(self.finish(prepared, value=value)["verdict"], "not-reviewed")

    def test_missing_images_and_unknown_cannot_be_pass(self):
        self.image.unlink()
        self.assertIn("missing", self.prepare(ok=False))
        self.image.write_text("This is not an image.")
        self.assertIn("image format", self.prepare(ok=False))
        prepared = self.prepare(include_image=False)
        self.assertIn("viewed", self.finish(prepared, value=self.passing_review(prepared), ok=False))
        _, value = self.result(prepared)
        for row in value["checks"]:
            row["basis"] = "There was no capture for this state."
        receipt = self.finish(prepared, value=value)
        self.assertEqual((receipt["status"], receipt["verdict"]), ("completed", "inconclusive"))
        self.image.write_bytes(PNG)
        prepared = self.prepare()
        receipt = self.finish(prepared, value=self.passing_review(prepared))
        self.assertEqual(receipt["verdict"], "inconclusive")

    def test_harmonyos_images_match_device_and_cited_reference_cannot_drift(self):
        entry = self.index["entries"][0]
        entry["platforms"] = ["harmonyos"]
        entry["images"][0].update(platform="harmonyos", device="desktop")
        entry["images"][1].update(platform="harmonyos", device="phone")
        self.write_index()
        prepared = self.prepare("--platform", "harmonyos")
        self.assertEqual(prepared["references"][0]["images"], [])
        prepared = self.prepare("--platform", "harmonyos", "--device", "desktop", "--candidate", "build:123")
        self.assertEqual(len(prepared["references"][0]["images"]), 1)
        image = prepared["references"][0]["images"][0]
        self.assertEqual(Path(image["path"]).name, "Mac.png")
        value = self.passing_review(prepared)
        value["checks"][0]["references"].append(image["id"])
        Path(image["path"]).write_bytes(PNG + b"changed")
        self.assertIn("changed", self.finish(prepared, value=value, ok=False))

    def test_finding_can_record_user_origin_and_link_existing_issue(self):
        prepared = self.prepare("--candidate", "build:123")
        payload = self.base / "Issue.json"
        payload.write_text('{"goal":"review","expected":"legible","actual":"missing"}')
        issue = self.call(
            SCRIPTS / "feedback.py", "create", "--project", "app-a", "--app", self.base, "--input", payload,
        )["issue"]
        value = self.passing_review(prepared)
        value["issues"].append(issue)
        value["checks"][0].update(result="finding", findings=[{
            "observation": "Bottom of the label appears cropped.",
            "impact": "The action text is hard to read.",
            "certainty": "suspected",
            "source": "user-reminder",
        }])
        self.assertIn("missing_evidence", self.finish(prepared, value=value, ok=False))
        value["checks"][0]["findings"][0]["missing_evidence"] = "Same-state text row bounds."
        receipt = self.finish(prepared, value=value)
        self.assertEqual((receipt["verdict"], receipt["finding_count"], receipt["issues"]), ("findings", 1, [issue]))
        after = self.call(SCRIPTS / "feedback.py", "show", "--issue", issue)
        self.assertEqual((after["workflow"]["state"], len(after["events"])), ("unclaimed", 1))

    def test_skip_records_reason_without_fabricating_observations(self):
        prepared = self.prepare(include_image=False)
        self.assertIn("basis", self.finish(prepared, ok=False))
        _, value = self.result(prepared)
        value.update(status="skipped", reason="The affected state could not be opened.")
        self.assertEqual(self.finish(prepared, value=value)["status"], "skipped")

    def test_absent_state_cannot_pass_and_state_names_are_normalized(self):
        prepared = self.prepare("--candidate", "build:123", include_state=False)
        receipt = self.finish(prepared, value=self.passing_review(prepared))
        self.assertEqual(receipt["verdict"], "inconclusive")
        self.assertIn("affected state", self.prepare("--state", "  ", ok=False))
        prepared = self.prepare("--state", " Normal toolbar ", "--state", "Narrow toolbar")
        self.assertEqual(prepared["affected_states"], ["Normal toolbar", "Narrow toolbar"])

    def test_cross_project_run_issue_and_unsafe_reference_are_refused(self):
        prepared = self.prepare()
        app_b = self.base / "App B"
        app_b.mkdir()
        self.call(SCRIPTS / "feedback.py", "register", "--project", "app-b", "--app", app_b)
        self.assertIn("unknown visual review", self.visual(
            "show", "--project", "app-b", "--run", prepared["run"], ok=False,
        ))
        self.assertIn("project ID", self.visual("list", "--project", "../app-a", ok=False))
        payload = self.base / "Issue.json"
        payload.write_text('{"goal":"review","expected":"legible","actual":"missing"}')
        issue = self.call(
            SCRIPTS / "feedback.py", "create", "--project", "app-b", "--app", app_b, "--input", payload,
        )["issue"]
        self.assertIn("another project", self.prepare("--issue", issue, ok=False))
        self.index["entries"][0]["images"][0]["path"] = "../Candidate Screenshot.png"
        self.write_index()
        self.assertIn("unsafe reference path", self.prepare(ok=False))
        (self.root / "Outside.png").symlink_to(self.image)
        self.index["entries"][0]["images"][0]["path"] = "Outside.png"
        self.write_index()
        self.assertIn("unsafe reference path", self.prepare(ok=False))

    def test_copy_install_consumes_reference_and_receipt_outside_repo(self):
        install = self.call(
            SCRIPTS / "install.py", "--skills-dir", self.base / "Installed Skills", "--mode", "copy",
        )
        installed = Path(install["destination"]) / "scripts/visual_review.py"
        prepared = self.call(
            installed, "prepare", "--project", "app-a", "--platform", "macos", "--component", "button",
            "--actor", "reviewer:copy", "--source", "independent-review", "--image", self.image,
            "--reference-root", self.root, "--candidate", "build:copy", "--state", "Normal toolbar",
        )
        self.assertEqual(prepared["skill"]["version"], "9")
        path = self.base / "Independent Result.json"
        path.write_text(json.dumps(self.passing_review(prepared)), encoding="utf-8")
        receipt = self.call(
            installed, "finish", "--project", "app-a", "--run", prepared["run"], "--input", path,
        )
        self.assertEqual(receipt["verdict"], "pass")
        self.assertEqual(self.call(installed, "list", "--project", "app-a")["runs"][0]["source"], "independent-review")

    def test_local_reference_default_with_explicit_and_environment_precedence(self):
        hub = Path(self.env["CJGUI_FEEDBACK_HOME"])
        config = hub / "visual-reference.json"
        config.write_text(json.dumps({"schema": 1, "reference_root": str(self.root)}), encoding="utf-8")
        self.env.pop("CJGUI_VISUAL_REFERENCE_ROOT")
        configured = self.prepare()
        self.assertIsNotNone(configured["reference_index"], "the existing hub default should be discovered")
        self.assertEqual(Path(configured["reference_index"]["path"]).parent, self.root)
        self.env["CJGUI_VISUAL_REFERENCE_ROOT"] = str(self.base / "Missing Environment Reference")
        self.assertIsNone(self.prepare()["reference_index"])
        explicit = self.prepare("--reference-root", self.root)
        self.assertEqual(Path(explicit["reference_index"]["path"]).parent, self.root)


if __name__ == "__main__":
    unittest.main()

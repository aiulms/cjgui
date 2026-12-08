"""The Linux creator transports paths as data and copies no build products."""
from pathlib import Path
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import tomllib
import unittest


class CreateLinuxApplicationTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="CJGUI Linux create with spaces ")
        self.root = Path(self.temp.name)
        self.runtime = Path(__file__).resolve().parents[4]
        self.framework = self.root / 'Framework $literal " quoted'
        self.framework.mkdir()
        (self.framework / "cjpm.toml").write_text('[package]\nname="cjgui"\nversion="0.0.0"\n'
                                                   'output-type="static"\nsrc-dir="src"\n')
        (self.framework / "src").mkdir()
        (self.framework / "src/core.cj").write_text("package cjgui\n")
        runner = self.framework / "platforms/linux/scripts/run_linux_application.sh"
        runner.parent.mkdir(parents=True)
        shutil.copy2(self.runtime / "platforms/linux/scripts/run_linux_application.sh", runner)
        runner.chmod(0o755)
        shutil.copytree(self.runtime / "templates/application/ui_only",
                        self.framework / "templates/application/ui_only")
        shutil.copytree(self.runtime / "templates/macos_application/mixed_form",
                        self.framework / "templates/macos_application/mixed_form",
                        ignore=shutil.ignore_patterns("target", "__pycache__", ".cjgui"))
        (self.framework / "templates/macos_application/mixed_form/README.md").unlink()
        resources = self.framework / "resources"
        resources.mkdir()
        for name in ("composable-beacon.png", "composable-beacon-coral.png", "preview-swatch.png",
                     "preview-swatch.jpg", "preview-swatch-v2.jpg", "preview-corrupt.jpg"):
            shutil.copy2(self.runtime / "resources" / name, resources / name)
        self.script = self.runtime / "platforms/linux/scripts/create_linux_application.sh"

    def tearDown(self):
        self.temp.cleanup()

    def create(self, destination, *extra):
        return subprocess.run(["bash", str(self.script), "ui-only", str(destination),
                               "--framework", str(self.framework), *extra],
                              capture_output=True, text=True)

    def test_creates_portable_ui_only_in_literal_path(self):
        destination = self.root / 'new app $literal " quoted'
        result = self.create(destination)
        self.assertEqual(result.returncode, 0, result.stderr)
        manifest = tomllib.loads((destination / "cjpm.toml").read_text())
        self.assertEqual((destination / manifest["dependencies"]["cjgui"]["path"]).resolve(),
                         self.framework.resolve())
        self.assertTrue(os.access(destination / "run.sh", os.X_OK))
        source = (destination / "src/main.cj").read_text()
        entry = source.split("main(args: Array<String>)", 1)[1]
        self.assertIn("cjguiCreatePlatformApplicationHost", entry)
        self.assertNotIn("CjguiMacosApplicationHost", entry)
        self.assertNotIn("CjguiLinuxApplicationHost", entry)
        self.assertIn('args[0] == "--two-windows"', entry)
        self.assertIn('@When[os == "Linux"]\nclass UiOnlyTwoWindowApp', source)
        self.assertTrue((destination / "composable-beacon.png").is_file())
        self.assertFalse((destination / ".cjgui").exists())
        self.assertFalse((destination / "target").exists())

        environment = dict(os.environ)
        environment.pop("CJGUI_CANGJIE_TOOLCHAIN", None)
        run = subprocess.run(["bash", str(destination / "run.sh")], env=environment,
                             capture_output=True, text=True)
        self.assertEqual(run.returncode, 2)
        self.assertIn("CJGUI_CANGJIE_TOOLCHAIN", run.stderr)

        self.framework.joinpath("platforms/linux/scripts/run_linux_application.sh").write_text(
            '#!/usr/bin/env python3\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n')
        environment["CJGUI_CANGJIE_TOOLCHAIN"] = str(self.root / "toolchain")
        forwarded = subprocess.run(["bash", str(destination / "run.sh"), "build"], env=environment,
                                   capture_output=True, text=True, check=True)
        self.assertNotIn("--framework-sources", json.loads(forwarded.stdout))
        run = subprocess.run(["bash", str(destination / "run.sh"), "run", "--", "--two-windows"],
                             env=environment, capture_output=True, text=True, check=True)
        self.assertEqual(json.loads(run.stdout)[-2:], ["--", "--two-windows"])

        marker = destination / "keep-user-file"
        marker.write_text("unchanged")
        again = self.create(destination)
        self.assertEqual(again.returncode, 2)
        self.assertEqual(marker.read_text(), "unchanged")

    def test_creates_shared_mixed_workspace_with_public_client(self):
        destination = self.root / "mixed form app"
        result = subprocess.run(["bash", str(self.script), "mixed-form", str(destination),
                                 "--framework", str(self.framework)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        manifest = tomllib.loads((destination / "cjpm.toml").read_text())
        self.assertEqual((destination / manifest["dependencies"]["cjgui"]["path"]).resolve(),
                         self.framework.resolve())
        self.assertIn("cjgui_shared_operation_core", manifest["dependencies"])
        template = self.framework / "templates/macos_application/mixed_form"
        for name in ("main.cj", "domain.cj", "linux_main.cj", "preset_cards.cj"):
            self.assertEqual((destination / "src" / name).read_bytes(), (template / "src" / name).read_bytes())
        self.assertFalse(list((destination / "src").glob("*_test.cj")))
        self.assertTrue((destination / "client.py").is_file())
        self.assertNotIn("__CJGUI_FRAMEWORK_RELATIVE_PATH__", (destination / "client.py").read_text())
        compile((destination / "client.py").read_text(), str(destination / "client.py"), "exec")
        self.assertTrue(os.access(destination / "run.sh", os.X_OK))
        self.assertTrue((destination / "composable-beacon.png").exists())
        self.assertFalse((destination / ".cjgui").exists())
        self.assertFalse((destination / "target").exists())
        self.assertEqual(
            subprocess.run(["bash", str(self.script), "mixed-form", str(destination),
                            "--framework", str(self.framework)], capture_output=True).returncode, 2)

    def test_creates_document_workbench_with_public_client(self):
        # Reproduce the exported SDK layout (<sdk>/framework/cjgui) so the
        # creator can record the manifest pin two levels above the framework.
        sdk = self.root / "sdk layout"
        framework = sdk / "framework/cjgui"
        framework.mkdir(parents=True)
        (framework / "cjpm.toml").write_text('[package]\nname="cjgui"\nversion="0.0.0"\n'
                                             'output-type="static"\nsrc-dir="src"\n')
        (framework / "src").mkdir()
        (framework / "src/core.cj").write_text("package cjgui\n")
        runner = framework / "platforms/linux/scripts/run_linux_application.sh"
        runner.parent.mkdir(parents=True)
        shutil.copy2(self.runtime / "platforms/linux/scripts/run_linux_application.sh", runner)
        runner.chmod(0o755)
        template = framework / "templates/application/document_workbench"
        shutil.copytree(self.runtime / "templates/application/document_workbench", template)
        sdk_manifest = sdk / "source-manifest.json"
        sdk_manifest.write_text('{"format": 2, "profile": "linux-dev"}\n')
        pin = hashlib.sha256(sdk_manifest.read_bytes()).hexdigest()

        destination = self.root / "Doc Workbench"
        result = subprocess.run(["bash", str(self.script), "document-workbench",
                                 str(destination), "--framework", str(framework)],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        manifest = tomllib.loads((destination / "cjpm.toml").read_text())
        self.assertEqual(manifest["package"]["name"], "cjgui_linux_document_workbench")
        self.assertEqual((destination / manifest["dependencies"]["cjgui"]["path"]).resolve(),
                         framework.resolve())
        self.assertIn("cjgui_shared_operation_core", manifest["dependencies"])
        source = (destination / "src/main.cj").read_text()
        self.assertEqual(source, (template / "src/main.cj").read_text())
        self.assertIn("CjguiTextDocumentWorkspace", source)
        self.assertIn("cjguiComposableMultilineTextInput", source)
        self.assertTrue(os.access(destination / "run.sh", os.X_OK))
        client_text = (destination / "client.py").read_text()
        self.assertNotIn("__CJGUI_", client_text)
        self.assertIn(pin, client_text)
        compile(client_text, str(destination / "client.py"), "exec")
        declared = json.loads('"' + client_text.split('FRAMEWORK_RELATIVE = "', 1)[1].split('"\n', 1)[0] + '"')
        self.assertEqual((destination / declared).resolve(), framework.resolve())
        self.assertTrue((destination / "workbench.example.cfg").is_file())
        self.assertFalse((destination / ".cjgui").exists())
        self.assertFalse((destination / "target").exists())
        self.assertEqual(
            subprocess.run(["bash", str(self.script), "document-workbench", str(destination),
                            "--framework", str(framework)], capture_output=True).returncode, 2)

    def test_creates_visual_card_consumer(self):
        # The F6 visual status card is platform-neutral apart from the host
        # wrapper; the Linux starter keeps the same asserts and phase/ack flow.
        sdk = self.root / "sdk layout visual"
        framework = sdk / "framework/cjgui"
        framework.mkdir(parents=True)
        (framework / "cjpm.toml").write_text('[package]\nname="cjgui"\nversion="0.0.0"\n'
                                             'output-type="static"\nsrc-dir="src"\n')
        (framework / "src").mkdir()
        (framework / "src/core.cj").write_text("package cjgui\n")
        runner = framework / "platforms/linux/scripts/run_linux_application.sh"
        runner.parent.mkdir(parents=True)
        shutil.copy2(self.runtime / "platforms/linux/scripts/run_linux_application.sh", runner)
        runner.chmod(0o755)
        template = framework / "templates/application/visual_card"
        shutil.copytree(self.runtime / "templates/application/visual_card", template)

        destination = self.root / "Visual Card"
        result = subprocess.run(["bash", str(self.script), "visual-card",
                                 str(destination), "--framework", str(framework)],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        manifest = tomllib.loads((destination / "cjpm.toml").read_text())
        self.assertEqual(manifest["package"]["name"], "cjgui_linux_visual_card")
        source = (destination / "src/main.cj").read_text()
        self.assertIn("CjguiLinuxApplicationHost", source)
        self.assertIn("F6_VISUAL_RESULT", source)
        self.assertTrue((destination / "README.md").exists())

    def test_creates_rule_set_editor(self):
        # The rule-set starter ships the shared CjguiRuleSetEditingDomain source
        # so the Linux consumer keeps the same records/drafts/undo/save truth.
        sdk = self.root / "sdk layout rule"
        framework = sdk / "framework/cjgui"
        framework.mkdir(parents=True)
        (framework / "cjpm.toml").write_text('[package]\nname="cjgui"\nversion="0.0.0"\n'
                                             'output-type="static"\nsrc-dir="src"\n')
        (framework / "src").mkdir()
        (framework / "src/core.cj").write_text("package cjgui\n")
        runner = framework / "platforms/linux/scripts/run_linux_application.sh"
        runner.parent.mkdir(parents=True)
        shutil.copy2(self.runtime / "platforms/linux/scripts/run_linux_application.sh", runner)
        runner.chmod(0o755)
        template = framework / "templates/application/rule_set"
        shutil.copytree(self.runtime / "templates/application/rule_set", template)

        destination = self.root / "Rule Set"
        result = subprocess.run(["bash", str(self.script), "rule-set",
                                 str(destination), "--framework", str(framework)],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        manifest = tomllib.loads((destination / "cjpm.toml").read_text())
        self.assertEqual(manifest["package"]["name"], "cjgui_linux_rule_set")
        self.assertEqual((destination / manifest["dependencies"]["cjgui"]["path"]).resolve(),
                         framework.resolve())
        self.assertIn("cjgui_shared_operation_core", manifest["dependencies"])
        source = (destination / "src/main.cj").read_text()
        self.assertIn("CjguiRuleSetEditingDomain", source)
        self.assertIn("saveAsFromHuman", source)
        self.assertIn("createRecordFromHuman", source)
        self.assertIn("CjguiRuleSetEditingDomain", (destination / "src/rule_set_editing.cj").read_text())
        self.assertTrue((destination / "README.md").exists())

    def test_rejects_other_kinds_and_missing_runner(self):
        destination = self.root / "other kind"
        result = subprocess.run(["bash", str(self.script), "collaboration", str(destination),
                                 "--framework", str(self.framework)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertIn("ui-only", result.stderr)
        self.assertFalse(destination.exists())

        runner = self.framework / "platforms/linux/scripts/run_linux_application.sh"
        runner.chmod(0o644)
        result = self.create(destination)
        self.assertEqual(result.returncode, 2)
        self.assertIn("runner missing", result.stderr)
        self.assertFalse(destination.exists())

    def test_creates_shared_prototype_host_and_external_project_template(self):
        template = self.framework / "examples/prototype_host_app"
        source = self.runtime / "examples/prototype_host_app"
        for folder in ("src", "linux", "templates", "projects"):
            shutil.copytree(source / folder, template / folder)
        (template / "target").mkdir()
        (template / "projects/materials/session-example.json").write_text("private session")
        core = self.framework / "shared_operation_core"
        core.mkdir()
        for name in ("client.py", "cjgui_generated_client.py", "cjgui_generated_edit.py", "cjgui_ui_document.py"):
            shutil.copy2(self.runtime / "shared_operation_core" / name, core / name)
        destination = self.root / "Prototype Host"
        result = subprocess.run([str(self.script), "prototype-host", str(destination),
                                 "--framework", str(self.framework)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        manifest = tomllib.loads((destination / "cjpm.toml").read_text())
        self.assertEqual((destination / manifest["dependencies"]["cjgui"]["path"]).resolve(),
                         self.framework.resolve())
        for name in ("prototype_workspace_multiwindow.cj", "prototype_workspace_targets.cj"):
            self.assertEqual((destination / "src" / name).read_bytes(), (source / "src" / name).read_bytes())
        self.assertFalse(list(destination.rglob("*_test.cj")))
        self.assertFalse(list(destination.rglob("session-example.json")))
        self.assertFalse((destination / "target").exists())
        project = destination / "prototype-templates/workspace"
        declaration = json.loads((project / "prototype.json").read_text())
        self.assertEqual(declaration["schema"], "cjgui.prototype-workspace.v2")
        for region in declaration["regions"]:
            self.assertTrue((project / region["ui"]).is_file())
        self.assertTrue((destination / "model-tools/client.py").is_file())

    def test_windows_compatible_explicit_source_list_names_existing_files(self):
        lines = (self.runtime / "platforms/linux/framework-sources.txt").read_text().splitlines()
        self.assertTrue({"composable_ui_window.cj", "application_host.cj", "linux_application_host.cj"} <= set(lines))
        self.assertEqual(len(set(lines)), len(lines))
        for line in lines:
            self.assertTrue(line.endswith(".cj"), line)
            self.assertFalse(Path(line).is_absolute(), line)
            self.assertNotIn("..", Path(line).parts, line)
            self.assertTrue((self.runtime / "src" / line).is_file(), line)


if __name__ == "__main__":
    unittest.main()

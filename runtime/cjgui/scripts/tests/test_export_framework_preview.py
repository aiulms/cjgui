"""Small source-transport checks; no SDK, compiler, UI or author checkout dependency."""
from pathlib import Path
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest


RUNTIME = Path(__file__).resolve().parents[2]
IGNORED = shutil.ignore_patterns("target", ".cjgui", "artifacts", "__pycache__", ".DS_Store")
DRIVER_SPEC = importlib.util.spec_from_file_location(
    "cjgui_testing_driver", RUNTIME / "native/scripts/verify_cjpm_mac_testing_link.py")
DRIVER = importlib.util.module_from_spec(DRIVER_SPEC)
DRIVER_SPEC.loader.exec_module(DRIVER)


class ExportPreviewTest(unittest.TestCase):
    def test_injected_fixture_preserves_source_bytes_for_graph_reuse(self):
        with tempfile.TemporaryDirectory(prefix="cjgui-fixture-reuse-") as temporary:
            root = Path(temporary)
            runtime = root / "runtime"
            consumer = root / "consumer/src"
            package = root / "package"
            (runtime / "src").mkdir(parents=True)
            consumer.mkdir(parents=True)
            fixture = runtime / "src/macos_owner_fixture_test.cj"
            original = "package cjgui\n\nimport std.unittest.*\n\nfunc cjguiMacosOwnerTest(): Unit {}\n"
            fixture.write_text(original)
            (consumer / "case.cj").write_text("package consumer\nfunc test(): Unit { cjguiMacosOwnerTest() }\n")
            DRIVER.ensure_consumer_owner_fixture(consumer, runtime, package, {}, "consumer",
                lambda path: hashlib.sha256(path.read_bytes()).hexdigest())
            expected = re.sub(r"^package cjgui$", "package consumer", original, count=1, flags=re.M)
            self.assertEqual((package / "src/cjgui_macos_owner_fixture_test.cj").read_text(), expected)

    def test_consumer_fixture_is_optional_and_reuses_sdk_template_source_when_needed(self):
        with tempfile.TemporaryDirectory(prefix="cjgui-consumer-fixture-") as temporary:
            root = Path(temporary)
            runtime = root / "framework/cjgui"
            consumer = root / "consumers/rule_set_window_app"
            package = root / "testing/application"
            (runtime / "src").mkdir(parents=True)
            template = runtime / "templates/macos_application/mixed_form/src"
            template.mkdir(parents=True)
            raw = (RUNTIME / "src/macos_owner_fixture_test.cj").read_text()
            template_fixture = template / "cjgui_macos_owner_fixture_test.cj"
            template_fixture.write_text(raw.replace("package cjgui", "package cjgui_mixed_form_starter", 1))
            (consumer / "src").mkdir(parents=True)
            (consumer / "src/startup_document_test.cj").write_text(
                "package cjgui_rule_set_window_app\n"
                "func testHost(): Unit { cjguiMacosOwnerTest({ => }) }\n")
            package.mkdir(parents=True)
            sources = {}
            DRIVER.ensure_consumer_owner_fixture(
                consumer / "src", runtime, package, sources, "cjgui_rule_set_window_app",
                lambda path: hashlib.sha256(path.read_bytes()).hexdigest())
            installed = package / "src/cjgui_macos_owner_fixture_test.cj"
            self.assertIn("package cjgui_rule_set_window_app", installed.read_text())
            self.assertIn(str(template_fixture), sources)

            ordinary = root / "consumers/ordinary"
            (ordinary / "src").mkdir(parents=True)
            (ordinary / "src/test.cj").write_text("package ordinary\nfunc test(): Unit {}\n")
            ordinary_package = root / "testing/ordinary"
            ordinary_package.mkdir(parents=True)
            DRIVER.ensure_consumer_owner_fixture(
                ordinary / "src", runtime, ordinary_package, {}, "ordinary",
                lambda path: hashlib.sha256(path.read_bytes()).hexdigest())
            self.assertFalse((ordinary_package / "src/cjgui_macos_owner_fixture_test.cj").exists())

    def test_consumer_fixture_existing_file_is_reused_without_rewrite(self):
        with tempfile.TemporaryDirectory(prefix="cjgui-existing-fixture-") as temporary:
            root = Path(temporary)
            consumer = root / "consumer"
            (consumer / "src").mkdir(parents=True)
            (consumer / "src/test.cj").write_text(
                "package consumer\nfunc test(): Unit { cjguiMacosOwnerTest({ => }) }\n")
            runtime = root / "runtime"
            package = root / "package"
            destination = package / "src/cjgui_macos_owner_fixture_test.cj"
            destination.parent.mkdir(parents=True)
            destination.write_text("preserve existing source\n")
            DRIVER.ensure_consumer_owner_fixture(
                consumer / "src", runtime, package, {}, "consumer",
                lambda path: hashlib.sha256(path.read_bytes()).hexdigest())
            self.assertEqual(destination.read_text(), "preserve existing source\n")

    def test_package_sources_follow_new_modules_without_changing_probe_profile(self):
        library = RUNTIME / "native/scripts/lib_cjgui_source_set.sh"
        with tempfile.TemporaryDirectory(prefix="cjgui-source-set-") as temporary:
            package = Path(temporary)
            (package / "src").mkdir()
            (package / "cjpm.toml").write_text('[package]\nsrc-dir = "src"\n')
            for name in ["present.cj", "future_public.cj", "present_test.cj"]:
                (package / "src" / name).write_text("package fixture\n")
            result = subprocess.run(["zsh", "-c",
                                     'source "$1"; cjgui_package_source_paths "$2"',
                                     "--", str(library), str(package)],
                                    check=True, capture_output=True, text=True)
            self.assertEqual({Path(p).name for p in result.stdout.splitlines()},
                             {"present.cj", "future_public.cj"})

    def test_scaffold_can_consume_read_only_templates(self):
        with tempfile.TemporaryDirectory(prefix="cjgui-read-only-template-") as temporary:
            root = Path(temporary)
            framework = root / "sdk/framework/cjgui"
            template = framework / "templates/macos_application/ui_only"
            shutil.copytree(RUNTIME / "templates/macos_application/ui_only",
                            template, ignore=IGNORED)
            shutil.copy2(RUNTIME / "cjpm.toml", framework / "cjpm.toml")
            for path in [template, *template.rglob("*")]:
                path.chmod(path.stat().st_mode & ~0o222)
            app = root / "external-consumer"
            env = dict(os.environ)
            env.pop("PYTHONPATH", None)
            result = subprocess.run(
                ["zsh", str(RUNTIME / "scripts/create_macos_application.sh"),
                 "ui-only", str(app), "--framework", str(framework)],
                env=env, capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual((template / "cjpm.toml").stat().st_mode & 0o222, 0)
            self.assertIn("../sdk/framework/cjgui", (app / "cjpm.toml").read_text())
            self.assertTrue((app / "src").stat().st_mode & 0o200)
            self.assertTrue((app / "src/main.cj").stat().st_mode & 0o200)

    def test_export_profiles_keep_sources_and_leave_outputs_behind(self):
        with tempfile.TemporaryDirectory(prefix="cjgui-export-contract-") as temporary:
            root = Path(temporary).resolve()
            runtime = root / "author/runtime/cjgui"
            runtime.mkdir(parents=True)
            repository = runtime.parents[1]
            for name in ["LICENSE", "NOTICE"]:
                (repository / name).write_text("fixture " + name + "\n")
            for folder in ["scripts", "native/scripts", "src", "shared_operation_core/src", "resources", "preview"]:
                (runtime / folder).mkdir(parents=True, exist_ok=True)
            for name in ["export_framework_preview.sh", "create_macos_application.sh", "run_macos_application.sh", "macos_build_config.py", "check_public_api.py"]:
                shutil.copy2(RUNTIME / "scripts" / name, runtime / "scripts" / name)
            (runtime / "public_api_stability.json").write_text(
                '{"format": 1, "compatibility": "additive_only", '
                '"abi_promise": "none", "symbols": [], "visual_groups": {}}\n')
            (runtime / "PUBLIC_API.md").write_text("# Public API fixture\n")
            shutil.copy2(RUNTIME / "native/scripts/lib_cjgui_source_set.sh", runtime / "native/scripts/lib_cjgui_source_set.sh")
            shutil.copy2(RUNTIME / "build.cj", runtime / "build.cj")
            shutil.copy2(RUNTIME / "native/scripts/build_cjgui_internal_renderer_sidecar.sh",
                         runtime / "native/scripts/build_cjgui_internal_renderer_sidecar.sh")
            shutil.copy2(RUNTIME / "native/scripts/verify_cjpm_mac_testing_link.py",
                         runtime / "native/scripts/verify_cjpm_mac_testing_link.py")
            shutil.copytree(RUNTIME / "templates/macos_application", runtime / "templates/macos_application", ignore=IGNORED)
            shutil.copytree(RUNTIME / "skills/cjgui-app-dev", runtime / "skills/cjgui-app-dev", ignore=IGNORED)
            for package in [runtime, runtime / "shared_operation_core"]:
                shutil.copy2(RUNTIME / ("shared_operation_core/cjpm.toml" if package.name == "shared_operation_core" else "cjpm.toml"), package / "cjpm.toml")
                (package / "src/current.cj").write_text("package fixture\n")
                (package / "src/future_public.cj").write_text("package fixture\n")
                (package / "src/current_test.cj").write_text("not production\n")
            (runtime / "src/macos_owner_fixture_test.cj").write_text(
                "package cjgui\n\nfunc macosOwnerFixtureAvailable(): Bool { true }\n")
            for p in (RUNTIME / "native").iterdir():
                if p.suffix in [".m", ".h"]:
                    (runtime / "native" / p.name).write_text("// fixture\n")
            for p in (RUNTIME / "shared_operation_core").glob("*.py"):
                shutil.copy2(p, runtime / "shared_operation_core" / p.name)
            shutil.copy2(RUNTIME / "shared_operation_core/GENERATED_EDITING.md",
                         runtime / "shared_operation_core/GENERATED_EDITING.md")
            shutil.copy2(RUNTIME / "shared_operation_core/DOCUMENT_CLIENT.md",
                         runtime / "shared_operation_core/DOCUMENT_CLIENT.md")
            (runtime / "shared_operation_core/DOCUMENT_CLIENT.md").write_text(
                "# Public document client\n\n"
                "[consumer](../examples/shared_document_window_app/README.md)\n")
            for p in (RUNTIME / "preview").glob("*.md"):
                shutil.copy2(p, runtime / "preview" / p.name)
            for name in ["README.md", "MACOS_APPLICATION_HOST.md", "LAYOUT_PRIMITIVES.md", "FIELD_CONTROLS.md", "CARD_GRID.md", "ACCESSIBILITY.md", "FONT_RESOURCES.md", "STYLED_TEXT.md", "STYLE_ROLES.md"]:
                (runtime / name).write_text("# Fixture\n")
            (runtime / "FIELD_CONTROLS.md").write_text(
                '[consumer](examples/generated_collection/README.md)\n'
                '[historical proof](artifacts/unshipped.txt)\n')
            for name in ["composable-beacon.png", "composable-beacon-coral.png"]:
                (runtime / "resources" / name).write_bytes(b"fixture")
            for name in ["rule_set_application", "tree_outline_consumer", "generated_panel_consumer",
                         "adaptive_layout_public_consumer", "rule_set_window_app", "generated_collection",
                         "shared_document_window_app"]:
                example = runtime / "examples" / name
                (example / "src").mkdir(parents=True)
                (example / "src/main.cj").write_text("package fixture\n")
                (example / "src/main.cj.orig").write_text("preserve local editor backup\n")
                (example / "cjpm.toml").write_text('[dependencies]\ncjgui = { path = "../.." }\n')
                for script in ["run.sh", "cjgui_macos_app.sh"]:
                    (example / script).write_text("#!/usr/bin/env zsh\n")
                for p in (RUNTIME / "examples" / name).glob("*.py"):
                    if name == "shared_document_window_app" and p.name == "client.py":
                        shutil.copy2(p, example / p.name)
                    else:
                        (example / p.name).write_text("# fixture\n")
                (example / "README.md").write_text("# Consumer fixture\n")
            document_consumer = runtime / "examples/shared_document_window_app"
            (document_consumer / "cjpm.toml").write_text(
                '[dependencies]\ncjgui = { path = "../.." }\n'
                'cjgui_shared_operation_core = { path = "../../shared_operation_core" }\n')
            (document_consumer / "README.md").write_text(
                '[Public document client](../../shared_operation_core/DOCUMENT_CLIENT.md)\n')
            (runtime / "templates/macos_application/mixed_form/target").mkdir()
            (runtime / "templates/macos_application/mixed_form/target/must-not-copy").write_text("output")
            for profile in ["full", "macos-dev"]:
                destination = root / ("Preview " + profile)
                args = ["zsh", str(runtime / "scripts/export_framework_preview.sh"), str(destination)]
                closure_lock = root / (profile + "-source-lock.json")
                args += ["--write-source-lock", str(closure_lock)]
                if profile != "full":
                    args += ["--profile", profile]
                exported = subprocess.run(args, capture_output=True, text=True)
                self.assertEqual(exported.returncode, 0, exported.stderr)
                framework = destination / "framework/cjgui"
                self.assertTrue((destination / "MACOS-CANDIDATE-SUBSET.md").is_file())
                self.assertTrue((framework / "preview/MACOS_CANDIDATE_SUBSET.md").is_file())
                for name in ["PUBLIC-API.json", "PUBLIC-API.md", "RELEASE-NOTES.md",
                             "MACOS-PERFORMANCE-BASELINE.md"]:
                    self.assertTrue((destination / name).is_file(), name)
                readme = (destination / "README.md").read_text(encoding="utf-8")
                self.assertIn("包版本为 `0.0.0`", readme)
                self.assertIn("公共 API 清单共 632 项", readme)
                self.assertIn("`supported` 383 项（顶层 351 项、成员 32 项）", readme)
                self.assertIn("`experimental` 249 项", readme)
                self.assertNotIn("所有新增API为experimental", readme)
                performance_baseline = (destination / "MACOS-PERFORMANCE-BASELINE.md").read_text(
                    encoding="utf-8")
                self.assertIn("包版本为 `0.0.0`", performance_baseline)
                self.assertEqual((destination / "PUBLIC-API.json").read_bytes(),
                                 (runtime / "public_api_stability.json").read_bytes())
                self.assertEqual((destination / "PUBLIC-API.md").read_bytes(),
                                 (runtime / "PUBLIC_API.md").read_bytes())
                self.assertTrue((framework / "scripts/check_public_api.py").is_file())
                self.assertTrue((framework / "src/future_public.cj").is_file())
                self.assertFalse((framework / "src/current_test.cj").exists())
                self.assertTrue((framework / "native/cjgui_async_multiline_bridge.m").is_file())
                self.assertTrue((framework / "templates/macos_application/mixed_form/client.py").is_file())
                fixture = framework / "templates/macos_application/mixed_form/src/cjgui_macos_owner_fixture_test.cj"
                self.assertTrue(fixture.is_file(), "mixed template SDK must close over the native-backed fixture helper")
                self.assertIn("package cjgui_mixed_form_starter", fixture.read_text())
                self.assertNotIn("package cjgui\n", fixture.read_text())
                self.assertTrue((framework / "scripts/macos_build_config.py").is_file())
                skill = framework / "skills/cjgui-app-dev"
                self.assertEqual((skill / "SKILL.md").read_bytes(), (runtime / "skills/cjgui-app-dev/SKILL.md").read_bytes())
                installed_root = root / ("Installed " + profile)
                installed = subprocess.run(["python3", "-B", str(skill / "scripts/install.py"),
                                            "--skills-dir", str(installed_root), "--mode", "copy"],
                                           capture_output=True, text=True)
                self.assertEqual(installed.returncode, 0, installed.stderr)
                portable = installed_root / "cjgui-app-dev"
                identified = subprocess.run(["python3", "-B", str(portable / "scripts/identify.py"),
                                             "--app", str(framework / "templates/macos_application/mixed_form")],
                                            capture_output=True, text=True)
                self.assertEqual(identified.returncode, 0, identified.stderr)
                template = subprocess.run(["python3", "-B", str(portable / "scripts/feedback.py"), "template"],
                                          capture_output=True, text=True)
                self.assertEqual(template.returncode, 0, template.stderr)
                self.assertEqual(json.loads(template.stdout)["source_fix"], "unknown")
                self.assertTrue((framework / "native/scripts/verify_cjpm_mac_testing_link.py").is_file(),
                                "SDK must carry its consumer test entry point")
                self.assertTrue((framework / "LAYOUT_PRIMITIVES.md").is_file())
                self.assertTrue((framework / "ACCESSIBILITY.md").is_file())
                self.assertTrue((framework / "FIELD_CONTROLS.md").is_file())
                documentation = (framework / "FIELD_CONTROLS.md").read_text()
                self.assertIn('../../consumers/generated_collection/README.md', documentation)
                self.assertIn('historical proof（仓库参考，未随包）', documentation)
                self.assertTrue((destination / "consumers/generated_collection/client.py").is_file())
                self.assertTrue((destination / "consumers/generated_collection/README.md").is_file())
                document_app = destination / "consumers/shared_document_window_app"
                self.assertTrue((document_app / "src/main.cj").is_file())
                self.assertTrue((document_app / "client.py").is_file())
                document_client = (document_app / "client.py").read_text()
                self.assertIn('parents[2] / "framework/cjgui/shared_operation_core"', document_client)
                self.assertNotIn('parents[2] / "shared_operation_core"', document_client)
                self.assertIn('"--sdk-root"', document_client)
                self.assertIn('api.replace(target, start, end, text)', document_client)
                public_readme = (RUNTIME / "examples/shared_document_window_app/README.md").read_text()
                self.assertIn("DOCUMENT_CLIENT.md", public_readme)
                self.assertIn("RESOURCE_ID", public_readme)
                self.assertNotIn("7101", public_readme)
                self.assertIn('../../framework/cjgui/shared_operation_core/DOCUMENT_CLIENT.md',
                              (document_app / "README.md").read_text())
                document_toml = (document_app / "cjpm.toml").read_text()
                self.assertIn('../../framework/cjgui/shared_operation_core', document_toml)
                self.assertNotIn(str(RUNTIME), document_toml)
                self.assertTrue((framework / "shared_operation_core/cjgui_document_client.py").is_file())
                self.assertTrue((framework / "shared_operation_core/DOCUMENT_CLIENT.md").is_file())
                self.assertIn('../../../consumers/shared_document_window_app/README.md',
                              (framework / "shared_operation_core/DOCUMENT_CLIENT.md").read_text())
                self.assertTrue((destination / "framework/rule_set_application/src/main.cj").is_file())
                self.assertFalse(any(p.name.endswith('.cj.orig') for p in destination.rglob('*')),
                                 "source editor backups must stay in the checkout")
                # Transported example must resolve against this package, not
                # the author's original runtime tree.
                collection_toml = (destination / "consumers/generated_collection/cjpm.toml").read_text()
                self.assertIn('../../framework/cjgui', collection_toml)
                self.assertNotIn(str(RUNTIME), collection_toml)
                self.assertFalse(any(p.name in ["target", ".cjgui", "artifacts", "__pycache__"] for p in destination.rglob("*")))
                manifest = json.loads((destination / "source-manifest.json").read_text())
                self.assertGreater(manifest["delivery_closure"]["inputs"], 0)
                lock_payload = json.loads(closure_lock.read_text())
                locked_inputs = lock_payload["inputs"]
                self.assertIn("shared_operation_core/DOCUMENT_CLIENT.md", locked_inputs)
                self.assertIn("shared_operation_core/cjgui_document_client.py", locked_inputs)
                for key in ["public_api_stability.json", "PUBLIC_API.md",
                            "preview/RELEASE-NOTES.md",
                            "preview/MACOS_PERFORMANCE_BASELINE.md",
                            "scripts/check_public_api.py"]:
                    self.assertIn(key, locked_inputs)
                for key in ["public_api_stability.json", "PUBLIC_API.md",
                            "preview/RELEASE-NOTES.md",
                            "preview/MACOS_PERFORMANCE_BASELINE.md"]:
                    self.assertEqual(lock_payload["categories"][key], "public-api")
                self.assertEqual(lock_payload["categories"]["scripts/check_public_api.py"],
                                 "script")
                manifest_paths = {entry["path"] for entry in manifest["files"]}
                for path in ["PUBLIC-API.json", "PUBLIC-API.md", "RELEASE-NOTES.md",
                             "MACOS-PERFORMANCE-BASELINE.md",
                             "framework/cjgui/scripts/check_public_api.py"]:
                    self.assertIn(path, manifest_paths)
                if profile == "macos-dev":
                    caller = root / "Ordinary Caller With Spaces"
                    caller.mkdir()
                    shutil.copy2(RUNTIME / "examples/shared_document_window_app/client.py",
                                 caller / "client.py")
                    descriptor = root / "invalid descriptor.json"
                    descriptor.write_text("not json")
                    descriptor.chmod(0o600)
                    environment = os.environ.copy()
                    environment.pop("PYTHONPATH", None)
                    imported = subprocess.run(
                        ["python3", "-B", str(caller / "client.py"), "--sdk-root", str(destination),
                         "--descriptor", str(descriptor), "--resource-id", "42"],
                        capture_output=True, text=True, env=environment)
                    self.assertEqual(imported.returncode, 2, imported.stderr)
                    self.assertIn("unsupported or malformed descriptor", imported.stderr)
                    self.assertNotIn("Traceback", imported.stderr)
                files = {p.relative_to(destination).as_posix() for p in destination.rglob("*") if p.is_file()}
                self.assertEqual({entry["path"] for entry in manifest["files"]} | {"source-manifest.json"}, files)
                for entry in manifest["files"]:
                    self.assertEqual(hashlib.sha256((destination / entry["path"]).read_bytes()).hexdigest(), entry["sha256"])
                self.assertTrue((destination / "consumers").exists())
                again = subprocess.run(args, capture_output=True, text=True)
                self.assertEqual(again.returncode, 2)

            # Release integration pins its accepted source set while another
            # task may add leaf modules. New files must not enter that package.
            locked = {p.relative_to(runtime).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                      for p in runtime.rglob('*.cj') if 'target' not in p.parts}
            lock = root / 'accepted-sources.json'
            lock.write_text(json.dumps(locked))
            (runtime / 'src/parallel_next.cj').write_text('package future_phase\n')
            destination = root / 'Locked Preview'
            args = ['zsh', str(runtime / 'scripts/export_framework_preview.sh'), str(destination),
                    '--profile', 'macos-dev', '--source-lock', str(lock)]
            result = subprocess.run(args, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse((destination / 'framework/cjgui/src/parallel_next.cj').exists())
            self.assertTrue((destination / 'source-lock.json').is_file())
            incomplete = dict(locked)
            incomplete.pop('templates/macos_application/mixed_form/src/main.cj')
            incomplete_lock = root / 'incomplete-sources.json'
            incomplete_lock.write_text(json.dumps(incomplete))
            missing_args = list(args)
            missing_args[2] = str(root / 'Incomplete Template Preview')
            missing_args[-1] = str(incomplete_lock)
            refused = subprocess.run(missing_args, capture_output=True, text=True)
            self.assertNotEqual(refused.returncode, 0)
            self.assertIn('source lock omitted required template/application source', refused.stderr)
            self.assertFalse(Path(missing_args[2]).exists())
            (runtime / 'src/current.cj').write_text('package changed_accepted_source\n')
            args[2] = str(root / 'Changed Locked Preview')
            result = subprocess.run(args, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('source lock changed', result.stderr)
            self.assertFalse(Path(args[2]).exists())

    def test_delivery_closure_lock_freezes_every_shipped_input(self):
        """The release lock covers the DELIVERY CLOSURE, not a .cj scan.

        A second export driven by the written lock must reproduce the identical
        package; a native or script digest that moved is refused BY NAME (so a
        native/ABI drift cannot pass while only .cj files match), and an added or
        dropped input is refused instead of silently entering or leaving the
        package.
        """
        with tempfile.TemporaryDirectory(prefix="cjgui-closure-lock-") as temporary:
            root = Path(temporary).resolve()
            runtime = root / "author/runtime/cjgui"
            runtime.mkdir(parents=True)
            repository = runtime.parents[1]
            for name in ["LICENSE", "NOTICE"]:
                (repository / name).write_text("fixture " + name + "\n")
            for folder in ["scripts", "native/scripts", "src", "shared_operation_core/src", "resources", "preview"]:
                (runtime / folder).mkdir(parents=True, exist_ok=True)
            for name in ["export_framework_preview.sh", "create_macos_application.sh", "run_macos_application.sh",
                         "macos_build_config.py", "check_public_api.py"]:
                shutil.copy2(RUNTIME / "scripts" / name, runtime / "scripts" / name)
            (runtime / "public_api_stability.json").write_text(
                '{"format": 1, "compatibility": "additive_only", '
                '"abi_promise": "none", "symbols": [], "visual_groups": {}}\n')
            (runtime / "PUBLIC_API.md").write_text("# Public API fixture\n")
            for name in ["lib_cjgui_source_set.sh", "build_cjgui_internal_renderer_sidecar.sh"]:
                shutil.copy2(RUNTIME / "native/scripts" / name, runtime / "native/scripts" / name)
            shutil.copy2(RUNTIME / "native/scripts/verify_cjpm_mac_testing_link.py",
                         runtime / "native/scripts/verify_cjpm_mac_testing_link.py")
            shutil.copy2(RUNTIME / "build.cj", runtime / "build.cj")
            shutil.copytree(RUNTIME / "templates/macos_application", runtime / "templates/macos_application",
                            ignore=IGNORED)
            shutil.copytree(RUNTIME / "skills/cjgui-app-dev", runtime / "skills/cjgui-app-dev", ignore=IGNORED)
            for package in [runtime, runtime / "shared_operation_core"]:
                shutil.copy2(RUNTIME / ("shared_operation_core/cjpm.toml" if package.name == "shared_operation_core"
                                        else "cjpm.toml"), package / "cjpm.toml")
                (package / "src/source.cj").write_text("package fixture\n")
            (runtime / "src/macos_owner_fixture_test.cj").write_text(
                "package cjgui\n\nfunc macosOwnerFixtureAvailable(): Bool { true }\n")
            # One native translation unit and one script are the two inputs a
            # .cj-only lock could never pin.
            (runtime / "native/renderer.m").write_text("// native fixture v1\n")
            (runtime / "native/scripts/build_cjgui_internal_renderer_sidecar.sh").write_text(
                "#!/usr/bin/env zsh\necho script v1\n")
            for p in (RUNTIME / "shared_operation_core").glob("*.py"):
                shutil.copy2(p, runtime / "shared_operation_core" / p.name)
            shutil.copy2(RUNTIME / "shared_operation_core/GENERATED_EDITING.md",
                         runtime / "shared_operation_core/GENERATED_EDITING.md")
            shutil.copy2(RUNTIME / "shared_operation_core/DOCUMENT_CLIENT.md",
                         runtime / "shared_operation_core/DOCUMENT_CLIENT.md")
            for p in (RUNTIME / "preview").glob("*.md"):
                shutil.copy2(p, runtime / "preview" / p.name)
            for name in ["README.md", "MACOS_APPLICATION_HOST.md", "LAYOUT_PRIMITIVES.md", "FIELD_CONTROLS.md",
                         "CARD_GRID.md", "ACCESSIBILITY.md", "FONT_RESOURCES.md", "STYLED_TEXT.md", "STYLE_ROLES.md"]:
                (runtime / name).write_text("# Fixture\n")
            for name in ["composable-beacon.png"]:
                (runtime / "resources" / name).write_bytes(b"fixture")
            for name in ["rule_set_application", "tree_outline_consumer", "generated_collection",
                         "rule_set_window_app", "shared_document_window_app"]:
                example = runtime / "examples" / name
                (example / "src").mkdir(parents=True)
                (example / "src/main.cj").write_text("package fixture\n")
                (example / "cjpm.toml").write_text('[dependencies]\ncjgui = { path = "../.." }\n')
                for script in ["run.sh", "cjgui_macos_app.sh"]:
                    (example / script).write_text("#!/usr/bin/env zsh\n")
                (example / "README.md").write_text("# Consumer fixture\n")

            def export(destination, lock_args=()):
                return subprocess.run(["zsh", str(runtime / "scripts/export_framework_preview.sh"), str(destination),
                                       "--profile", "macos-dev", *lock_args], capture_output=True, text=True)

            lock = root / "accepted-closure.json"
            first = export(root / "SDK A", ["--write-source-lock", str(lock)])
            self.assertEqual(first.returncode, 0, first.stderr)
            payload = json.loads(lock.read_text())
            self.assertEqual(payload["format"], 2)
            inputs = payload["inputs"]
            # The closure really carries the native unit, the script, the build
            # script, the template source and the assets.
            self.assertIn("native/renderer.m", inputs)
            self.assertIn("native/scripts/build_cjgui_internal_renderer_sidecar.sh", inputs)
            self.assertIn("native/scripts/verify_cjpm_mac_testing_link.py", inputs)
            self.assertEqual(payload["categories"]["native/scripts/verify_cjpm_mac_testing_link.py"], "script")
            self.assertIn("build.cj", inputs)
            self.assertIn("templates/macos_application/mixed_form/src/main.cj", inputs)
            self.assertIn("src/macos_owner_fixture_test.cj", inputs)
            self.assertEqual(payload["categories"]["src/macos_owner_fixture_test.cj"], "test-fixture")
            for key in ["public_api_stability.json", "PUBLIC_API.md",
                        "preview/RELEASE-NOTES.md",
                        "preview/MACOS_PERFORMANCE_BASELINE.md"]:
                self.assertIn(key, inputs)
                self.assertEqual(payload["categories"][key], "public-api")
            self.assertIn("scripts/check_public_api.py", inputs)
            self.assertEqual(payload["categories"]["scripts/check_public_api.py"], "script")
            for path in ["PUBLIC-API.json", "PUBLIC-API.md", "RELEASE-NOTES.md",
                         "MACOS-PERFORMANCE-BASELINE.md",
                         "framework/cjgui/scripts/check_public_api.py"]:
                self.assertTrue((root / "SDK A" / path).is_file(), path)
            self.assertIn("resources/composable-beacon.png", inputs)
            self.assertIn("skills/cjgui-app-dev/SKILL.md", inputs)
            self.assertIn("skills/cjgui-app-dev/references/development.md", inputs)
            self.assertEqual(payload["categories"]["skills/cjgui-app-dev/SKILL.md"], "skill")
            self.assertNotIn("README.md", inputs)
            manifest_a = json.loads((root / "SDK A" / "source-manifest.json").read_text())
            # A lock-driven export also SHIPS the lock, so two lock-driven exports
            # are the reproducible pair (the freeze export has no lock inside).
            self.assertFalse((root / "SDK A" / "source-lock.json").exists())
            second = export(root / "SDK B", ["--source-lock", str(lock)])
            self.assertEqual(second.returncode, 0, second.stderr)
            third = export(root / "SDK C", ["--source-lock", str(lock)])
            self.assertEqual(third.returncode, 0, third.stderr)
            manifest_b = json.loads((root / "SDK B" / "source-manifest.json").read_text())
            manifest_c = json.loads((root / "SDK C" / "source-manifest.json").read_text())
            self.assertEqual(manifest_b["exported_content_sha256"], manifest_c["exported_content_sha256"])
            self.assertEqual(manifest_b["delivery_closure"]["inputs"], len(inputs))
            self.assertEqual(manifest_b["delivery_closure"], manifest_c["delivery_closure"])
            self.assertEqual(manifest_b["source_lock"]["mode"], "closure")
            self.assertTrue((root / "SDK B" / "source-lock.json").is_file())
            # The freeze export was produced from the same frozen inputs.
            self.assertEqual(manifest_a["delivery_closure"]["closure_sha256"],
                             manifest_b["delivery_closure"]["closure_sha256"])

            def mutated(name, mutate):
                value = json.loads(json.dumps(payload))
                mutate(value)
                target = root / name
                target.write_text(json.dumps(value))
                destination = root / ("Refused " + name)
                return export(destination, ["--source-lock", str(target)]), destination

            def break_native(value):
                value["inputs"]["native/renderer.m"] = "0" * 64

            result, destination = mutated("native-drift.json", break_native)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("source lock changed: native/renderer.m (native)", result.stderr)
            self.assertFalse(destination.exists())

            def break_script(value):
                value["inputs"]["native/scripts/build_cjgui_internal_renderer_sidecar.sh"] = "0" * 64

            result, destination = mutated("script-drift.json", break_script)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("(script)", result.stderr)
            self.assertFalse(destination.exists())

            result, destination = mutated("skill-drift.json", lambda value:
                value["inputs"].__setitem__("skills/cjgui-app-dev/SKILL.md", "0" * 64))
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("source lock changed: skills/cjgui-app-dev/SKILL.md (skill)", result.stderr)
            self.assertFalse(destination.exists())

            def drop_template(value):
                value["inputs"].pop("templates/macos_application/mixed_form/src/main.cj")

            result, destination = mutated("omitted.json", drop_template)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("source lock omitted a delivered input: "
                          "templates/macos_application/mixed_form/src/main.cj (template)", result.stderr)
            self.assertFalse(destination.exists())

            def add_unknown(value):
                value["inputs"]["native/not-shipped.m"] = "0" * 64

            result, destination = mutated("unknown.json", add_unknown)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("source lock names an input this export does not deliver", result.stderr)
            self.assertFalse(destination.exists())


if __name__ == "__main__":
    unittest.main()

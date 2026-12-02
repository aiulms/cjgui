"""Public CLI acceptance for the SDK delivery check of feedback submit (no GUI needed).

Each test builds small OHOS SDK exports with the layout and manifest format of
platforms/ohos/scripts/export_ohos_sdk.sh, then drives the installed CLI against an
isolated ledger. The one test on a real exported package skips when that package
is not on this machine.
"""
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[2] / 'skills/cjgui-app-dev/scripts'
CLI = SCRIPTS / 'feedback.py'
REAL = Path('/Users/jiangxuanyang/Desktop/cangjie/work/harmonyos-port-20261109/sdk')
CORE = 'runtime/cjgui/platforms/ohos/main_core'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def file_sha(path):
    return sha(Path(path).read_bytes())


class FeedbackDelivery(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='cjgui delivery ')
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name).resolve()
        self.hub = self.base / 'hub'
        self.app = self.base / '应用'; self.app.mkdir()
        self.env = {**os.environ, 'CJGUI_FEEDBACK_HOME': str(self.hub), 'PYTHONDONTWRITEBYTECODE': '1'}
        self.evidence = self.base / 'proof.txt'; self.evidence.write_text('RED and GREEN of the consumer')
        self.source = self.base / 'renderer.c'; self.source.write_text('fixed source')
        self.counter = 0

    # --- the installed CLI on an isolated ledger ---
    def call(self, *args, ok=True):
        p = subprocess.run([sys.executable, '-B', str(CLI), *map(str, args)], capture_output=True, text=True, env=self.env)
        if ok:
            self.assertEqual(p.returncode, 0, p.stderr)
            return json.loads(p.stdout)
        self.assertEqual(p.returncode, 2, p.stdout)
        return p.stderr

    def payload(self, value):
        self.counter += 1
        p = self.base / f'input-{self.counter}.json'
        p.write_text(json.dumps(value, ensure_ascii=False))
        return p

    def ticket(self):
        self.call('register', '--project', 'ohos', '--app', self.app)
        issue = self.call('create', '--app', self.app, '--input', self.payload({
            'goal': '窗口输入', 'expected': '首笔落笔', 'actual': '首笔丢失',
            'evidence': [str(self.evidence)]}))['issue']
        claim = self.call('claim', '--issue', issue, '--actor', 'dev:a', '--input', self.payload({
            'scope': [str(self.source)], 'acceptance': 'original RED fixed in the consumer built from the SDK'}))
        return issue, claim['token']

    def submit(self, issue, token, delivery=None, refused=False, **fields):
        """One passed attempt and a submit; `delivery` is the declaration under test.

        A Refused declaration, or refused=True, expects exit 2 and returns stderr.
        """
        refused = refused or isinstance(delivery, Refused)
        if isinstance(delivery, Refused): delivery = delivery.delivery
        attempt = self.call('attempt', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
            'hypothesis': 'stale core snapshot', 'change': 're-exported the SDK and rebuilt the consumer',
            'result': 'passed', 'kind': 'repair', 'identity': {'source': 'sdk-source-1'},
            'evidence': [str(self.evidence)]}))['attempt']
        data = {'attempt': attempt, 'summary': 'consumer reads the delivered core', 'identity': {'source': 'sdk-source-1'},
                'evidence': [str(self.evidence)], 'source_fix': 'fixed: core snapshot',
                'sdk_inclusion': 'included: the SDK named in delivery' if delivery is not None else 'not_applicable: fixture',
                'consumer_verification': 'consumer built from the declared SDK', 'remaining': [], **fields}
        if delivery is not None: data['delivery'] = delivery
        return self.call('submit', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload(data),
                         ok=not refused)

    def state(self, issue):
        with closing(sqlite3.connect(self.hub / 'hub.sqlite3')) as connection:
            return json.loads(connection.execute('SELECT data FROM workflows WHERE issue=?', (issue,)).fetchone()[0])

    # --- an OHOS SDK export and the receipts of a consumer build ---
    def sdk(self, name, tag):
        """Write an export the way export_ohos_sdk.sh does; return what a submit declares."""
        root = self.base / name; root.mkdir()
        main = root / CORE
        sources = {'src/window.cj': f'window {tag}\n', 'src/session.cj': f'session {tag}\n', 'cjpm.toml': 'package\n'}
        for rel, text in {**sources, 'README.md': 'core\n'}.items():
            (main / rel).parent.mkdir(parents=True, exist_ok=True); (main / rel).write_text(text)
        (root / 'runtime/cjgui/platforms/ohos/host_main').mkdir()
        (root / 'runtime/cjgui/platforms/ohos/host_main/host.cpp').write_text(f'host {tag}\n')
        (root / 'README.md').write_text('sdk\n')
        core = main / 'MANIFEST.sha256'
        core.write_text(''.join(f'{file_sha(main / rel)}  {rel}\n' for rel in sorted(sources)))
        (root / 'VERSION').write_text(f'sdk_name={name}\nplatform_fingerprint={"ab" * 32}\n'
                                      f'core_manifest_sha256={file_sha(core)}\ncore_manifest_entries={len(sources)}\n'
                                      f'exported_at=2026-11-30T00:00:00Z\nsource_revision={"cd" * 20}\n')
        self.export_manifest(root)
        return {'root': str(root), 'manifest_sha256': file_sha(root / 'MANIFEST.sha256'),
                'core_manifest_sha256': file_sha(core)}

    def export_manifest(self, root):
        """MANIFEST.sha256 over every file but itself, as `find | LC_ALL=C sort | shasum` writes it."""
        files = sorted(os.path.relpath(Path(directory) / f, root) for directory, _, names in os.walk(root)
                       for f in names if Path(directory) / f != root / 'MANIFEST.sha256')
        (root / 'MANIFEST.sha256').write_text(''.join(f'{file_sha(root / rel)}  ./{rel}\n' for rel in files))

    def build(self, folder, sdk, tag):
        """A built package and the run receipts build_and_run.sh writes next to it."""
        run = self.base / folder; run.mkdir()
        hap = run / 'entry-default-unsigned.hap'; hap.write_bytes(f'HAP built from {tag}'.encode())
        (run / 'consumer_identity_run_1.txt').write_text(
            f'core_profile=main\ncore_manifest={sdk["root"]}/{CORE}/MANIFEST.sha256\ncore_manifest_sha256={sdk["core_manifest_sha256"]}\n')
        (run / 'hap_sha256.txt').write_text(f'{file_sha(hap)}\nrenderer_lib={"ef" * 32}\n')
        return hap, [run / 'consumer_identity_run_1.txt', run / 'hap_sha256.txt',
                     self.build_identity(folder, sdk, hap)]

    def build_identity(self, folder, sdk, hap):
        """The original build receipt ties the tested HAP to the whole SDK export."""
        run = self.base / folder
        root = Path(sdk['root'])
        targets = [hap, root / 'MANIFEST.sha256', root / CORE / 'MANIFEST.sha256']
        receipt = run / 'build-identity.sha256'
        receipt.write_text(''.join(f'{file_sha(path)}  {path}\n' for path in targets))
        return receipt

    def delivery(self, sdk, hap=None, receipts=()):
        return {'sdk': dict(sdk), 'artifacts': [{'path': str(hap), 'sha256': file_sha(hap), 'role': 'package'}] if hap else [],
                'receipts': [{'path': str(p)} for p in receipts]}

    # --- tests ---
    def test_correct_package_submits_and_keeps_the_check_with_the_submission(self):
        issue, token = self.ticket()
        sdk = self.sdk('cjgui-ohos-sdk-ok', 'ok')
        hap, receipts = self.build('run-ok', sdk, 'ok')
        self.assertEqual(self.submit(issue, token, self.delivery(sdk, hap, receipts))['state'], 'pending_review')
        check = self.call('show', '--issue', issue)['workflow']['submission']['delivery_check']
        self.assertEqual(check['status'], 'verified')
        self.assertEqual(check['manifest_sha256'], sdk['manifest_sha256'])
        self.assertEqual(check['core_manifest_sha256'], sdk['core_manifest_sha256'])
        self.assertEqual(check['version']['sdk_name'], 'cjgui-ohos-sdk-ok')
        # Eight files besides the package manifest, three core sources.
        self.assertEqual((check['package_entries'], check['core_entries'], check['unlisted_files']), (8, 3, 0))
        self.assertEqual([r['linked'] for r in check['receipts']],
                         [['core_manifest_sha256'], ['hap_sha256'], ['build_identity']])
        self.assertEqual(check['artifacts'][0]['sha256'], file_sha(hap))
        self.assertEqual(check['artifacts'][0]['identity_status'], 'verified')
        self.assertEqual(check['artifacts'][0]['build_identity_receipts'], [str(receipts[-1])])

    def test_file_replaced_after_export_is_named_before_submit_and_the_claim_survives(self):
        issue, token = self.ticket()
        sdk = self.sdk('cjgui-ohos-sdk-fixed', 'old')
        hap, receipts = self.build('run-fixed', sdk, 'old')
        declared = self.delivery(sdk, hap, receipts)
        target = Path(sdk['root']) / CORE / 'src/window.cj'
        original = target.read_bytes()
        # The package on disk no longer is the exported one: one listed file was replaced in place.
        target.write_text('window patched in place\n')
        refused = self.submit(issue, token, Refused(declared))
        self.assertIn('main_core/MANIFEST.sha256 entry differs from its file: src/window.cj', refused)
        self.assertIn(sha(original), refused); self.assertIn(file_sha(target), refused)
        self.assertIn('the claim is unchanged', refused)
        state = self.state(issue)
        self.assertEqual((state['state'], state['token']), ('claimed', token))
        self.assertIsNone(state['submission'])
        checked = self.call('check', '--issue', issue, '--actor', 'dev:a', '--token', token)
        self.assertEqual((checked['writable'], checked['generation']), (True, 1))
        # Restored to the exported bytes: the same claim and token submit.
        target.write_bytes(original)
        self.assertEqual(self.submit(issue, token, declared)['state'], 'pending_review')

    def test_another_packages_build_is_refused_by_the_artifact_and_receipt_cross_check(self):
        issue, token = self.ticket()
        declared = self.sdk('cjgui-ohos-sdk-declared', 'declared')
        other = self.sdk('cjgui-ohos-sdk-other', 'other')
        hap, receipts = self.build('run-other', other, 'other')
        third = self.sdk('cjgui-ohos-sdk-third', 'third')
        (self.base / 'run-third').mkdir()
        foreign = self.base / 'run-third' / 'hap_sha256.txt'
        foreign.write_text(f'{sha(b"HAP built from third")}\n')
        for name, delivery, expected in (
            # The artifact is declared as the other package's hash: its file says so too.
            ('declared hash of another package', {
                'sdk': dict(declared), 'receipts': [{'path': str(p)} for p in receipts],
                'artifacts': [{'path': str(hap), 'sha256': sha(b'HAP built from declared'), 'role': 'package'}]},
             [f'artifact hash differs: {hap} is declared {sha(b"HAP built from declared")}, file is {file_sha(hap)}',
              f'receipt consumer_identity_run_1.txt records core_manifest_sha256={other["core_manifest_sha256"]}, the declared '
              f'SDK core manifest is {declared["core_manifest_sha256"]}: that build did not use the declared SDK']),
            # Everything about the build is self-consistent; only the SDK named in the submission is another one.
            ('SDK named is not the SDK built', {
                'sdk': dict(declared), 'receipts': [{'path': str(p)} for p in receipts],
                'artifacts': [{'path': str(hap), 'sha256': file_sha(hap), 'role': 'package'}]},
             [f'receipt consumer_identity_run_1.txt records core_manifest_sha256={other["core_manifest_sha256"]}, the declared '
              f'SDK core manifest is {declared["core_manifest_sha256"]}: that build did not use the declared SDK']),
            # A receipt of a third build: its package is none of the declared artifacts.
            ('receipt of a build that was not declared', self.delivery(third, hap, [foreign]),
             [f'receipt hap_sha256.txt records hap_sha256={sha(b"HAP built from third")}; no declared artifact has that hash '
              f'(declared: {file_sha(hap)})'])):
            with self.subTest(name):
                refused = self.submit(issue, token, Refused(delivery))
                for text in expected: self.assertIn(text, refused)
            self.assertEqual(self.state(issue)['state'], 'claimed')
        # Naming the SDK that was really built lets the same claim submit.
        own_hap, own_receipts = self.build('run-declared', declared, 'declared')
        self.assertEqual(self.submit(issue, token, self.delivery(declared, own_hap, own_receipts))['state'], 'pending_review')

    def test_declared_hashes_and_version_identity_must_match_the_files(self):
        issue, token = self.ticket()
        sdk = self.sdk('cjgui-ohos-sdk-hash', 'hash')
        for field in ('manifest_sha256', 'core_manifest_sha256'):
            with self.subTest(field=field):
                refused = self.submit(issue, token, Refused({'sdk': dict(sdk, **{field: '00' * 32})}))
                self.assertIn(f'sdk.{field} declares {"00" * 32}', refused)
                self.assertIn(f'is {sdk[field]}', refused)
        # A VERSION left from the previous export: its name is not this package.
        version = Path(sdk['root']) / 'VERSION'
        version.write_text(version.read_text().replace('sdk_name=cjgui-ohos-sdk-hash', 'sdk_name=cjgui-ohos-sdk-old'))
        self.export_manifest(Path(sdk['root']))
        sdk['manifest_sha256'] = file_sha(Path(sdk['root']) / 'MANIFEST.sha256')
        refused = self.submit(issue, token, Refused({'sdk': sdk}))
        self.assertIn('VERSION sdk_name is cjgui-ohos-sdk-old, the package directory is cjgui-ohos-sdk-hash', refused)
        # A VERSION that miscounts or misnames its own core manifest is refused the same way.
        version.write_text(version.read_text().replace(f'core_manifest_entries={3}', 'core_manifest_entries=4'))
        self.export_manifest(Path(sdk['root']))
        sdk['manifest_sha256'] = file_sha(Path(sdk['root']) / 'MANIFEST.sha256')
        refused = self.submit(issue, token, Refused({'sdk': sdk}))
        self.assertIn('VERSION core_manifest_entries is 4, the core manifest lists 3', refused)
        self.assertEqual(self.state(issue)['state'], 'claimed')

    def test_malformed_declarations_are_refused_with_the_expected_shape(self):
        issue, token = self.ticket()
        sdk = self.sdk('cjgui-ohos-sdk-shape', 'shape')
        for delivery, text in (
                ({'sdk': dict(sdk), 'extra': 1}, 'delivery must be an object with sdk'),
                ({'sdk': dict(sdk, note='x')}, 'delivery sdk may contain only core_manifest_sha256, manifest_sha256, root'),
                ({'sdk': dict(sdk, root='relative/export')}, 'delivery sdk.root must be an absolute path'),
                ({'sdk': dict(sdk, manifest_sha256='abc')}, 'delivery sdk.manifest_sha256 must be a 64-hex sha256'),
                ({'sdk': dict(sdk), 'artifacts': [{'path': str(self.evidence), 'sha256': '00' * 32, 'role': 'plugin'}]},
                 'delivery artifacts[0].role must be one of executable, package'),
                ({'sdk': dict(sdk), 'receipts': 'run.txt'}, 'delivery receipts must be a list')):
            with self.subTest(text=text):
                self.assertIn(text, self.submit(issue, token, Refused(delivery)))
        self.assertEqual(self.state(issue)['state'], 'claimed')

    def test_unsafe_manifest_paths_and_symlinked_artifacts_are_not_read(self):
        sdk = self.sdk('cjgui-ohos-sdk-unsafe', 'unsafe')
        root = Path(sdk['root'])
        (root / 'MANIFEST.sha256').write_text((root / 'MANIFEST.sha256').read_text() +
                                              f'{sha(b"outside")}  ../outside.cj\n{sha(b"absolute")}  /etc/hosts\n')
        with self.assertRaises(ValueError) as refused:
            check_delivery({'sdk': {'root': str(root), 'manifest_sha256': file_sha(root / 'MANIFEST.sha256')}})
        self.assertEqual(str(refused.exception).count('lists a file that is missing or unsafe'), 2)
        link = self.base / 'linked.hap'; link.symlink_to(self.evidence)
        with self.assertRaisesRegex(ValueError, r'delivery artifacts\[0\]\.path is not an existing file'):
            check_delivery({'sdk': {'root': str(root), 'manifest_sha256': file_sha(root / 'MANIFEST.sha256')},
                            'artifacts': [{'path': str(link), 'sha256': '00' * 32, 'role': 'package'}]})

    def test_a_package_with_another_manifest_layout_is_refused_not_passed(self):
        root = self.base / 'json-export'; root.mkdir()
        (root / 'source-manifest.json').write_text(json.dumps({'format': 2, 'files': []}))
        declaration = {'sdk': {'root': str(root), 'manifest_sha256': '00' * 32}}
        refused = self.call('check-delivery', '--input', self.payload({'delivery': declaration}), ok=False)
        self.assertIn('wired only for the OHOS SDK export', refused)
        self.assertIn('has source-manifest.json, so its identity was not verified', refused)
        self.assertFalse(self.hub.exists())
        issue, token = self.ticket()
        self.assertIn('so its identity was not verified', self.submit(issue, token, Refused(declaration)))

    def test_undeclared_delivery_keeps_the_original_flow_and_forged_checks_are_refused(self):
        issue, token = self.ticket()
        self.assertEqual(self.submit(issue, token)['state'], 'pending_review')
        submission = self.call('show', '--issue', issue)['workflow']['submission']
        self.assertNotIn('delivery', submission); self.assertNotIn('delivery_check', submission)
        other, token = self.ticket()
        refused = self.submit(other, token, sdk_inclusion='not_applicable: fixture', delivery_check={'status': 'verified'}, refused=True)
        self.assertIn('delivery_check is generated from delivery, not input', refused)
        self.assertEqual(self.state(other)['state'], 'claimed')

    def test_check_delivery_reads_files_only_and_needs_no_ledger(self):
        sdk = self.sdk('cjgui-ohos-sdk-pure', 'pure')
        hap, receipts = self.build('run-pure', sdk, 'pure')
        report = self.call('check-delivery', '--input', self.payload(self.delivery(sdk, hap, receipts)))['delivery']
        self.assertEqual(report['status'], 'verified')
        self.assertEqual(report['artifacts'][0]['sha256'], file_sha(hap))
        self.assertEqual(report['receipts'][1]['facts'], ['hap_sha256', 'renderer_lib'])
        # The same declaration inside a submit input, and a receipt that is not the declared one.
        report = self.call('check-delivery', '--input', self.payload({'summary': 'x', 'delivery': self.delivery(sdk, hap, receipts)}))
        self.assertEqual(report['delivery']['status'], 'verified')
        refused = self.call('check-delivery', '--input', self.payload({'delivery': {
            'sdk': dict(sdk), 'receipts': [{'path': str(receipts[0]), 'sha256': '00' * 32}]}}), ok=False)
        self.assertIn(f'receipt hash differs: {receipts[0]} is declared {"00" * 32}, file is {file_sha(receipts[0])}', refused)
        self.assertFalse(self.hub.exists())

    def test_unlisted_files_and_a_json_receipt_are_reported_without_blocking_a_consistent_package(self):
        sdk = self.sdk('cjgui-ohos-sdk-note', 'note')
        root = Path(sdk['root'])
        (root / 'DELTA.md').write_text('added after export\n')
        hap, receipts = self.build('run-note', sdk, 'note')
        receipt = self.base / 'run-note' / 'provenance.json'
        receipt.write_text(json.dumps({'executable_sha256': file_sha(hap), 'core_manifest_sha256': sdk['core_manifest_sha256'],
                                       'previous': {'executable_sha256': '00' * 32}}))
        report = check_delivery(self.delivery(sdk, hap, [*receipts, receipt]))
        self.assertEqual(report['status'], 'verified')
        self.assertEqual((report['unlisted_files'], report['notes']), (1, ['files present but not listed in MANIFEST.sha256: DELTA.md']))
        self.assertEqual(report['receipts'][-1]['facts'], ['core_manifest_sha256', 'executable_sha256'])
        self.assertEqual(sorted(report['receipts'][-1]['linked']), ['core_manifest_sha256', 'executable_sha256'])
        # The same kind of receipt from another build names that build's core and package.
        other = self.sdk('cjgui-ohos-sdk-other-note', 'other')
        other_hap, other_receipts = self.build('run-other-note', other, 'other')
        receipt.write_text(json.dumps({'executable_sha256': file_sha(other_hap), 'core_manifest_sha256': other['core_manifest_sha256']}))
        with self.assertRaises(ValueError) as refused:
            check_delivery(self.delivery(sdk, hap, [*other_receipts, receipt]))
        self.assertIn(f'records core_manifest_sha256={other["core_manifest_sha256"]}, the declared SDK core manifest is '
                      f'{sdk["core_manifest_sha256"]}: that build did not use the declared SDK', str(refused.exception))
        self.assertIn(f'no declared artifact has that hash (declared: {file_sha(hap)})', str(refused.exception))

    def test_archived_build_identity_has_the_same_artifact_coverage_as_the_original(self):
        sdk = self.sdk('cjgui-ohos-sdk-archive-source', 'shared-core')
        other = self.sdk('cjgui-ohos-sdk-archive-other', 'shared-core')
        hap, receipts = self.build('run-archive-source', sdk, 'shared-core')
        original = receipts[-1]
        archived = self.base / file_sha(original)
        archived.write_bytes(original.read_bytes())
        reports = [check_delivery(self.delivery(sdk, hap, [receipt])) for receipt in (original, archived)]
        for report in reports:
            self.assertEqual(report['status'], 'verified')
            self.assertEqual(report['receipts'][0]['linked'], ['build_identity'])
            self.assertEqual(report['artifacts'][0].get('identity_status'), 'verified')
        self.assertEqual(reports[0]['artifacts'][0]['sha256'], reports[1]['artifacts'][0]['sha256'])
        other_hap, other_receipts = self.build('run-archive-other', other, 'shared-core')
        other_original = other_receipts[-1]
        other_archived = self.base / file_sha(other_original)
        other_archived.write_bytes(other_original.read_bytes())
        for receipt in (other_original, other_archived):
            with self.subTest(crossed_receipt=receipt.name):
                with self.assertRaises(ValueError) as refused:
                    check_delivery(self.delivery(sdk, other_hap, [receipt]))
                self.assertIn('build identity package manifest differs', str(refused.exception))
                self.assertIn(other['manifest_sha256'], str(refused.exception))
                self.assertIn(sdk['manifest_sha256'], str(refused.exception))

    def test_every_hap_needs_its_own_whole_sdk_build_identity_coverage(self):
        sdk = self.sdk('cjgui-ohos-sdk-covered', 'shared-core')
        other = self.sdk('cjgui-ohos-sdk-not-covered', 'shared-core')
        covered, receipts = self.build('run-covered', sdk, 'shared-core')
        uncovered, _ = self.build('run-uncovered', other, 'other-hap')
        delivery = self.delivery(sdk, covered, [receipts[-1]])
        delivery['artifacts'].append({'path': str(uncovered), 'sha256': file_sha(uncovered), 'role': 'package'})
        with self.assertRaises(ValueError) as refused:
            check_delivery(delivery)
        message = str(refused.exception)
        self.assertIn('artifact has no verified SDK build identity', message)
        self.assertIn(str(uncovered), message)
        self.assertIn(file_sha(uncovered), message)
        self.assertNotIn(str(covered), message)
        with self.assertRaises(ValueError) as no_receipt:
            check_delivery(self.delivery(sdk, covered))
        self.assertIn(str(covered), str(no_receipt.exception))
        pure = check_delivery({'sdk': dict(sdk)})
        self.assertEqual((pure['status'], pure['artifacts']), ('verified', []))

    def test_build_identity_links_the_hap_to_the_whole_sdk_not_only_the_shared_core(self):
        declared = self.sdk('cjgui-ohos-sdk-declared-package', 'shared-core')
        other = self.sdk('cjgui-ohos-sdk-other-package', 'shared-core')
        self.assertEqual(declared['core_manifest_sha256'], other['core_manifest_sha256'])
        self.assertNotEqual(declared['manifest_sha256'], other['manifest_sha256'])
        for name, sdk in (('declared', declared), ('other', other)):
            with self.subTest(correct_pair=name):
                issue, token = self.ticket()
                hap, receipts = self.build(f'run-{name}-correct', sdk, 'shared-core')
                identity = self.build_identity(f'run-{name}-correct', sdk, hap)
                result = self.submit(issue, token, self.delivery(sdk, hap, [*receipts, identity]))
                self.assertEqual(result['state'], 'pending_review')
                check = self.call('show', '--issue', issue)['workflow']['submission']['delivery_check']
                self.assertIn('build_identity', check['receipts'][-1]['linked'])
        issue, token = self.ticket()
        hap, receipts = self.build('run-other-mismatch', other, 'shared-core')
        identity = self.build_identity('run-other-mismatch', other, hap)
        refused = self.submit(issue, token, Refused(self.delivery(declared, hap, [*receipts, identity])))
        self.assertIn('package manifest', refused)
        self.assertIn(other['manifest_sha256'], refused)
        self.assertIn(declared['manifest_sha256'], refused)
        state = self.state(issue)
        self.assertEqual((state['state'], state['token'], state['submission']), ('claimed', token, None))
        self.assertTrue(self.call('check', '--issue', issue, '--actor', 'dev:a', '--token', token)['writable'])

    @unittest.skipUnless((REAL / 'au8-export/cjgui-ohos-sdk-au8/VERSION').is_file(), 'the real au8 export is not on this machine')
    def test_the_real_au8_export_is_refused_with_the_recorded_differences(self):
        root = REAL / 'au8-export/cjgui-ohos-sdk-au8'
        refused = self.call('check-delivery', '--input', self.payload({'delivery': {'sdk': {
            'root': str(root), 'manifest_sha256': file_sha(root / 'MANIFEST.sha256')}}}), ok=False)
        for text in ('main_core/MANIFEST.sha256 entry differs from its file: src/composable_ui_window.cj lists '
                     'd3252f217a9536b71f7c3042d24b3c7284c437f1654018eb31a41a7ce5ea28f9, file is '
                     '5d0044ad4220490858aec77198432dda65a6f45ec0b897d77f6e764a9306f939',
                     'main_core/MANIFEST.sha256 entry differs from its file: src/runtime_renderer_session.cj lists '
                     'bbc3f398ebdd9352ef8abec3302d896ef8bd7f0e8273cc971d478d093fa21aba, file is '
                     '6bec1024750408fa455f3febf154cfd8fdda820aa0e1354df5275bdb264c2f4c',
                     'VERSION sdk_name is cjgui-ohos-sdk-au-final, the package directory is cjgui-ohos-sdk-au8'):
            self.assertIn(text, refused)
        self.assertFalse(self.hub.exists())


class Refused:
    """Marks the declaration of a submit that must be refused."""
    def __init__(self, delivery): self.delivery = delivery


sys.path.insert(0, str(SCRIPTS))
from feedback_delivery import check_delivery  # noqa: E402

if __name__ == '__main__':
    unittest.main()

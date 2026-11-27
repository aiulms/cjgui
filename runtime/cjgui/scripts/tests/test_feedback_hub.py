"""Public CLI acceptance for the local feedback/repair workflow (no GUI needed)."""
import datetime as dt
import importlib.util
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


class FeedbackHub(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='cjgui feedback ')
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name).resolve()
        self.hub = self.base / 'hub'
        self.app = self.base / '小说应用'; self.app.mkdir()
        self.env = {**os.environ, 'CJGUI_FEEDBACK_HOME': str(self.hub), 'PYTHONDONTWRITEBYTECODE': '1'}
        self.evidence = self.base / 'proof.txt'; self.evidence.write_text('original RED and independent GREEN')
        self.counter = 0

    def payload(self, value):
        self.counter += 1
        p = self.base / f'input-{self.counter}.json'
        p.write_text(json.dumps(value, ensure_ascii=False))
        return p

    def call(self, *args, ok=True):
        p = subprocess.run([sys.executable, '-B', str(CLI), *map(str,args)],
                           capture_output=True, text=True, env=self.env)
        if ok:
            self.assertEqual(p.returncode, 0, p.stderr)
            return json.loads(p.stdout)
        self.assertNotEqual(p.returncode, 0, p.stdout)
        return p.stderr

    def create(self, project='novel'):
        self.call('register', '--project', project, '--app', self.app)
        return self.call('create', '--app', self.app, '--input', self.payload({
            'goal':'阅读位置', 'expected':'保持段落', 'actual':'返回开头',
            'evidence':[str(self.evidence)]}))

    def claim(self, issue, actor='dev:a', scope=None):
        return self.call('claim', '--issue', issue, '--actor', actor, '--input', self.payload({
            'scope':scope or [str(self.base / 'renderer.c')],
            'acceptance':'original RED fixed; consumer readback matches'}))

    def attempt(self, issue, token, actor='dev:a', result='passed', kind='repair'):
        return self.call('attempt', '--issue', issue, '--actor', actor, '--token', token,
                         '--input', self.payload({'hypothesis':'stale layout', 'change':'invalidate layout',
                         'result':result, 'kind':kind, 'identity':{'source':'test-source-1'},
                         'evidence':[str(self.evidence)]}))

    def submit(self, issue, token, actor='dev:a'):
        attempt = self.attempt(issue, token, actor)
        return self.call('submit', '--issue', issue, '--actor', actor, '--token', token,
                         '--input', self.payload({'attempt':attempt['attempt'], 'summary':'layout corrected',
                         'identity':{'source':'test-source-1'}, 'evidence':[str(self.evidence)],
                         'source_fix':'fixed: fixture source', 'sdk_inclusion':'not_applicable: fixture',
                         'consumer_verification':'passed: fixture', 'remaining':[]}))

    def review(self, issue, submission, actor='review:b', decision='approve', ok=True):
        return self.call('review', '--issue', issue, '--actor', actor, '--input', self.payload({
            'submission':submission, 'decision':decision, 'reason':'checked original counterexample',
            'evidence':[str(self.evidence)]}), ok=ok)

    def show(self, issue):
        return self.call('show', '--issue', issue)

    def test_project_default_stable_and_global_query(self):
        a = self.create()
        b = self.call('create', '--app', self.app, '--input', self.payload({
            'goal':'caret', 'expected':'query only', 'actual':'scrolls'}))
        self.assertEqual(a['project'], b['project'])
        self.assertEqual(Path(a['root']), self.hub/'projects/novel')
        self.assertFalse((self.app/'.cjgui/feedback').exists())
        self.assertEqual(len(self.call('list')['issues']), 2)
        self.assertEqual([x['issue'] for x in self.call('list','--query','caret')['issues']], [b['issue']])
        moved = self.base/'moved'; moved.mkdir()
        self.call('register','--project','novel','--app',moved)
        c = self.call('create','--app',moved,'--input',self.payload({'goal':'moved','expected':'same project','actual':'new observation'}))
        self.assertEqual(c['project'],'novel')

    def test_concurrent_claim_one_winner_and_review_separation(self):
        issue = self.create()['issue']
        inp = self.payload({'scope':[str(self.base/'renderer.c')], 'acceptance':'verified repair'})
        processes = [subprocess.Popen([sys.executable,'-B',str(CLI),'claim','--issue',issue,
            '--actor',f'dev:{i}','--input',str(inp)],env=self.env,stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,text=True) for i in range(6)]
        results = [(p, p.communicate()) for p in processes]
        winners = [json.loads(out) for p,(out,err) in results if p.returncode == 0]
        self.assertEqual(len(winners),1,results)
        winner = winners[0]; token = winner['token']; actor = winner['actor']
        self.assertEqual(self.show(issue)['workflow']['state'],'claimed')
        sub = self.submit(issue,token,actor)
        self.review(issue,sub['submission'],actor,ok=False)
        self.assertEqual(self.show(issue)['workflow']['state'],'pending_review')
        self.review(issue,sub['submission'])
        self.assertEqual(self.show(issue)['workflow']['state'],'completed')
        self.call('claim','--issue',issue,'--actor','dev:c','--input',inp,ok=False)

    def test_stale_flag_never_steals_and_handoff_fences_old_token(self):
        issue = self.create()['issue']; claim = self.claim(issue)
        # Move the persisted clock only in this isolated fixture; no production test clock API.
        with sqlite3.connect(self.hub/'hub.sqlite3') as db:
            row = db.execute('SELECT data FROM workflows WHERE issue=?',(issue,)).fetchone()
            state = json.loads(row[0]); state['last_activity'] -= 1900
            db.execute('UPDATE workflows SET data=? WHERE issue=?',(json.dumps(state),issue))
        item = self.call('list','--attention')['issues'][0]
        self.assertIn('check_activity',item['alerts'])
        self.assertEqual(item['workflow']['state'],'claimed')
        self.call('claim','--issue',issue,'--actor','dev:b','--input',self.payload({
            'scope':[str(self.base/'renderer.c')],'acceptance':'same'}),ok=False)
        facts = {'reason':'old chat closed; no owned jobs',
                 'checked_at':dt.datetime.now(dt.timezone.utc).isoformat(),
                 'thread_state':'closed','tasks_state':'none','evidence':[str(self.evidence)]}
        transfer = self.call('handoff','--issue',issue,'--actor','dev:b','--token',claim['token'],
                             '--input',self.payload(facts))
        self.assertNotEqual(transfer['token'],claim['token'])
        self.call('check','--issue',issue,'--actor','dev:a','--token',claim['token'],ok=False)
        self.call('check','--issue',issue,'--actor','dev:b','--token',transfer['token'])
        self.call('handoff','--issue',issue,'--actor','dev:c','--token',claim['token'],
                  '--input',self.payload(facts),ok=False)

    def test_active_unknown_and_paused_cannot_be_taken_over(self):
        issue = self.create()['issue']; token = self.claim(issue)['token']
        for thread,tasks in [('active','none'),('unknown','none'),('closed','running')]:
            self.call('handoff','--issue',issue,'--actor','dev:b','--token',token,
                '--input',self.payload({'reason':'check','checked_at':dt.datetime.now(dt.timezone.utc).isoformat(),
                'thread_state':thread,'tasks_state':tasks,'evidence':[str(self.evidence)]}),ok=False)
        self.call('hold','--issue',issue,'--actor','dev:a','--token',token,
                  '--input',self.payload({'kind':'paused','reason':'user paused this issue'}))
        self.assertNotIn('check_activity',self.show(issue)['alerts'])
        self.call('handoff','--issue',issue,'--actor','dev:b','--token',token,
                  '--input',self.payload({'reason':'closed','checked_at':dt.datetime.now(dt.timezone.utc).isoformat(),
                  'thread_state':'closed','tasks_state':'none','evidence':[str(self.evidence)]}),ok=False)
        self.call('guide','--issue',issue,'--actor','review:b','--input',self.payload({
            'decision':'resume','reason':'my own decision','plan':'try again','evidence':[str(self.evidence)]}),ok=False)

    def test_review_reject_preserves_history_and_failures_across_owners(self):
        issue = self.create()['issue']; token = self.claim(issue)['token']
        sub = self.submit(issue,token)
        self.review(issue,sub['submission'],decision='reject')
        self.assertEqual(self.show(issue)['workflow']['state'],'rework')
        token = self.claim(issue,'dev:c')['token']
        self.attempt(issue,token,'dev:c','failed')
        self.assertIn('rethink_method',self.show(issue)['alerts'])
        self.attempt(issue,token,'dev:c','inconclusive','environment')
        self.assertEqual(self.show(issue)['failure_count'],2)
        self.attempt(issue,token,'dev:c','failed')
        shown = self.show(issue)
        self.assertEqual(shown['failure_count'],3)
        self.assertEqual(shown['workflow']['state'],'needs_guidance')
        self.call('check','--issue',issue,'--actor','dev:c','--token',token,ok=False)
        self.call('guide','--issue',issue,'--actor','review:b','--input',self.payload({
            'decision':'resume','reason':'new discriminator','plan':'compare accepted layout to paint input',
            'evidence':[str(self.evidence)]}))
        self.assertEqual(self.show(issue)['failure_count'],3)
        self.claim(issue,'dev:d')

    def test_submission_version_and_evidence_must_match(self):
        issue = self.create()['issue']; token = self.claim(issue)['token']
        sub = self.submit(issue,token)
        self.evidence.write_text('source changed after submission')
        self.review(issue,sub['submission'],ok=False)
        self.assertEqual(self.show(issue)['workflow']['state'],'pending_review')

    def test_new_observation_invalidates_pending_review(self):
        created = self.create(); issue = created['issue']; token = self.claim(issue)['token']
        sub = self.submit(issue,token)
        self.call('append','--issue',issue,'--input',self.payload({
            'goal':'new failure','expected':'same','actual':'still broken'}))
        self.review(issue,sub['submission'],ok=False)

    def test_scope_conflict_and_same_fix_share_claim(self):
        a=self.create()['issue']; b=self.create()['issue']
        self.call('link','--issue',b,'--actor','review:b','--input',self.payload({
            'target':a,'relation':'same_fix','reason':'same reproducer and responsibility'}))
        token=self.claim(a)['token']
        self.assertEqual(self.show(b)['canonical_issue'],a)
        self.call('claim','--issue',b,'--actor','dev:b','--input',self.payload({
            'scope':[str(self.base/'renderer.c')],'acceptance':'same'}),ok=False)
        c=self.create()['issue']
        self.call('claim','--issue',c,'--actor','dev:b','--input',self.payload({
            'scope':[str(self.base/'renderer.c')],'acceptance':'different issue same file'}),ok=False)

    def legacy(self):
        spec=importlib.util.spec_from_file_location('feedback_fixture',CLI)
        backend=importlib.util.module_from_spec(spec); spec.loader.exec_module(backend)
        root=self.base/'old-task/feedback'; issue='a'*32
        p=root/'issues'/issue; (p/'events').mkdir(parents=True); (p/'evidence').mkdir()
        eid=backend.write_event(p,{'goal':'legacy','expected':'same evidence','actual':'RED',
            'evidence':[str(self.evidence)],'supersedes':None})
        return root,issue,eid,backend

    def test_import_preserves_bytes_ids_syncs_legacy_and_routes_old_root(self):
        root,issue,eid,backend=self.legacy()
        self.call('register','--project','novel','--app',self.app)
        before={str(p.relative_to(root)):p.read_bytes() for p in root.rglob('*') if p.is_file()}
        dry=self.call('import','--root',root,'--project','novel','--dry-run')
        self.assertEqual(len(self.call('list')['issues']),0)
        self.call('import','--root',root,'--project','novel')
        central=self.hub/'projects/novel/issues'/issue
        self.assertEqual((central/'events'/f'{eid}.json').read_bytes(), before[f'issues/{issue}/events/{eid}.json'])
        newer=backend.write_event(root/'issues'/issue,{'goal':'legacy late write','expected':'visible centrally',
            'actual':'old SDK appended','evidence':[],'supersedes':None})
        shown=self.show(issue)
        self.assertEqual({e['id'] for e in shown['events']},{eid,newer})
        self.assertEqual(shown['origins'][0]['path'],str(root))
        added=self.call('append','--root',root,'--issue',issue,'--input',self.payload({
            'goal':'v8 write','expected':'central only','actual':'routed'}))
        self.assertTrue((central/'events'/f"{added['event']}.json").exists())
        self.assertFalse((root/'issues'/issue/'events'/f"{added['event']}.json").exists())
        self.call('import','--root',root,'--project','novel')
        self.assertEqual(len(self.show(issue)['events']),3)
        for relative,value in before.items(): self.assertEqual((root/relative).read_bytes(),value)

    def test_import_tamper_reports_partial_and_never_overwrites(self):
        root,issue,eid,backend=self.legacy()
        self.call('register','--project','novel','--app',self.app)
        self.call('import','--root',root,'--project','novel')
        central=self.hub/'projects/novel/issues'/issue/'events'/f'{eid}.json'
        original=central.read_bytes()
        (root/'issues'/issue/'events'/f'{eid}.json').write_text('{}')
        listing=self.call('list')
        self.assertEqual(listing['status'],'partial')
        self.assertTrue(listing['errors'])
        self.assertEqual(central.read_bytes(),original)

    def test_handoff_check_is_invalidated_by_owner_progress(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        checked=dt.datetime.now(dt.timezone.utc).isoformat()
        self.call('progress','--issue',issue,'--actor','dev:a','--token',token,'--input',self.payload({
            'summary':'new experiment finished','evidence':[str(self.evidence)]}))
        self.call('handoff','--issue',issue,'--actor','dev:b','--token',token,'--input',self.payload({
            'reason':'earlier inspection','checked_at':checked,'thread_state':'closed','tasks_state':'none',
            'evidence':[str(self.evidence)]}),ok=False)
        self.call('check','--issue',issue,'--actor','dev:a','--token',token)

    def test_failure_history_is_immutable_even_when_source_evidence_changes(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        event=self.attempt(issue,token,result='failed')['attempt']
        self.evidence.write_text('new round overwrote the working log')
        shown=self.show(issue)
        record=next(e for e in shown['workflow_events'] if e['id']==event)
        archive=Path(record['payload']['evidence_snapshot'][0]['archive'])
        self.assertEqual(archive.read_text(),'original RED and independent GREEN')
        with sqlite3.connect(self.hub/'hub.sqlite3') as db:
            db.execute('UPDATE workflow_events SET actor=? WHERE id=?',('forged',event))
        self.call('show','--issue',issue,ok=False)

    def test_concurrent_reviews_have_only_one_terminal_transition(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        submission=self.submit(issue,token)['submission']
        inp=self.payload({'submission':submission,'decision':'approve','reason':'independent check',
                          'evidence':[str(self.evidence)]})
        procs=[subprocess.Popen([sys.executable,'-B',str(CLI),'review','--issue',issue,'--actor',f'review:{i}',
            '--input',str(inp)],env=self.env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True) for i in range(3)]
        for p in procs: p.communicate()
        self.assertEqual(sum(p.returncode==0 for p in procs),1)
        self.assertEqual(sum(e['action']=='review' for e in self.show(issue)['workflow_events']),1)

    def test_wrong_root_cannot_select_another_project_issue(self):
        a=self.create()
        other=self.base/'other'; other.mkdir()
        self.call('register','--project','other','--app',other)
        self.call('append','--project','other','--issue',a['issue'],'--input',self.payload({
            'goal':'wrong project','expected':'reject','actual':'attempt'}),ok=False)
        self.call('register','--project','../escape','--app',other,ok=False)
        self.assertEqual(len(self.show(a['issue'])['events']),1)

    def test_old_claim_cannot_submit_and_scope_conflicts_with_pending_review(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        sub=self.submit(issue,token)
        self.call('check','--issue',issue,'--actor','dev:a','--token',token,ok=False)
        another=self.create()['issue']
        self.call('claim','--issue',another,'--actor','dev:b','--input',self.payload({
            'scope':[str(self.base/'renderer.c')],'acceptance':'must wait for review'}),ok=False)
        self.review(issue,sub['submission'])
        self.claim(another,'dev:b')

    def test_source_scope_snapshot_rejects_source_changes_after_submit(self):
        source=self.base/'renderer.c'; source.write_text('fixed source v1')
        issue=self.create()['issue']; token=self.claim(issue)['token']
        sub=self.submit(issue,token)
        source.write_text('changed source v2')
        self.review(issue,sub['submission'],ok=False)

    def test_recover_published_observation_after_registry_interruption(self):
        created=self.create()
        with sqlite3.connect(self.hub/'hub.sqlite3') as db:
            db.execute('DELETE FROM workflows WHERE issue=?',(created['issue'],))
            db.execute('DELETE FROM issues WHERE id=?',(created['issue'],))
        listing=self.call('list')
        self.assertEqual([i['issue'] for i in listing['issues']],[created['issue']])
        self.assertIn('legacy_status_unreviewed',listing['issues'][0]['alerts'])

    def test_incomplete_other_project_does_not_block_repair(self):
        root,iid,eid,backend=self.legacy()
        self.call('register','--project','old')
        self.call('import','--root',root,'--project','old')
        (root/'issues'/iid/'events'/f'{eid}.json').write_text('{}')
        issue=self.create()['issue']; token=self.claim(issue)['token']
        sub=self.submit(issue,token)
        self.review(issue,sub['submission'])
        self.assertEqual(self.show(issue)['workflow']['state'],'completed')

    def test_waiting_user_requires_recorded_user_resume(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        self.call('hold','--issue',issue,'--actor','dev:a','--token',token,'--input',self.payload({
            'kind':'waiting_user','reason':'scope decision required'}))
        self.call('guide','--issue',issue,'--actor','review:b','--input',self.payload({
            'decision':'resume','reason':'user approved scoped fix','plan':'bounded repair',
            'user_authorization':True,'evidence':[str(self.evidence)]}))
        fresh=self.claim(issue,'dev:b')['token']
        self.assertNotEqual(fresh,token)
        self.call('check','--issue',issue,'--actor','dev:a','--token',token,ok=False)

    def test_guidance_cannot_be_self_approved_after_third_review_rejection(self):
        issue=self.create()['issue']
        for n in range(3):
            actor=f'dev:{n}'; token=self.claim(issue,actor)['token']
            submission=self.submit(issue,token,actor)['submission']
            self.review(issue,submission,decision='reject')
        self.assertEqual(self.show(issue)['workflow']['state'],'needs_guidance')
        self.call('guide','--issue',issue,'--actor','dev:0','--input',self.payload({
            'decision':'resume','reason':'try same fix again','plan':'retry','evidence':[str(self.evidence)]}),ok=False)

    def test_partial_import_does_not_allow_completion_for_affected_project(self):
        root,legacy,eid,backend=self.legacy()
        self.call('register','--project','novel','--app',self.app)
        self.call('import','--root',root,'--project','novel')
        issue=self.create()['issue']; token=self.claim(issue)['token']
        submission=self.submit(issue,token)['submission']
        (root/'issues'/legacy/'events'/f'{eid}.json').write_text('{}')
        self.review(issue,submission,ok=False)
        self.review(issue,submission,decision='reject')

    def test_project_compact_queue_and_completed_regression_reopen(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        sub=self.submit(issue,token); self.review(issue,sub['submission'])
        listing=self.call('list','--app',self.app,'--compact')
        self.assertEqual(listing['issues'][0]['state'],'completed')
        self.assertNotIn('observations',listing['issues'][0])
        self.call('append','--issue',issue,'--input',self.payload({
            'goal':'new platform regression','expected':'works','actual':'RED'}))
        self.assertIn('new_observations_since_submission',self.show(issue)['alerts'])
        self.call('reopen','--issue',issue,'--actor','review:b','--input',self.payload({
            'reason':'new version reproduced regression','identity':{'source':'new-platform-version'},
            'evidence':[str(self.evidence)]}))
        self.assertEqual(self.show(issue)['workflow']['state'],'rework')

    def test_no_progress_clock_survives_handoff_and_activity_only_update(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        with sqlite3.connect(self.hub/'hub.sqlite3') as db:
            state=json.loads(db.execute('SELECT data FROM workflows WHERE issue=?',(issue,)).fetchone()[0])
            state['last_progress']-=7300
            db.execute('UPDATE workflows SET data=? WHERE issue=?',(json.dumps(state),issue))
        self.call('progress','--issue',issue,'--actor','dev:a','--token',token,'--input',self.payload({
            'summary':'compiler still running','substantive':False,'evidence':[str(self.evidence)]}))
        self.assertIn('review_method',self.show(issue)['alerts'])
        transfer=self.call('handoff','--issue',issue,'--actor','dev:b','--token',token,'--input',self.payload({
            'reason':'compiler and chat stopped','checked_at':dt.datetime.now(dt.timezone.utc).isoformat(),
            'thread_state':'closed','tasks_state':'stopped','evidence':[str(self.evidence)]}))
        self.assertIn('review_method',self.show(issue)['alerts'])

    def test_failed_import_does_not_follow_destination_symlink(self):
        root,issue,eid,backend=self.legacy()
        self.call('register','--project','novel','--app',self.app)
        destination=self.hub/'projects/novel/issues'/issue
        destination.mkdir(); (destination/'events').mkdir()
        outside=self.base/'outside'; outside.mkdir()
        (destination/'evidence').symlink_to(outside,target_is_directory=True)
        self.call('import','--root',root,'--project','novel',ok=False)
        self.assertEqual(list(outside.iterdir()),[])

    def test_inactive_handoff_cannot_reuse_retired_attempt(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        attempt=self.attempt(issue,token)['attempt']
        transfer=self.call('handoff','--issue',issue,'--actor','dev:b','--token',token,'--input',self.payload({
            'reason':'old owner stopped','checked_at':dt.datetime.now(dt.timezone.utc).isoformat(),
            'thread_state':'stopped','tasks_state':'none','evidence':[str(self.evidence)]}))
        self.call('submit','--issue',issue,'--actor','dev:b','--token',transfer['token'],'--input',self.payload({
            'attempt':attempt,'summary':'reuse old claim without checking','identity':{'source':'test-source-1'},
            'evidence':[str(self.evidence)],'source_fix':'fixed','sdk_inclusion':'not_applicable',
            'consumer_verification':'passed','remaining':[]}),ok=False)

    def test_tool_provenance_cannot_be_supplied_by_payload(self):
        issue=self.create()['issue']; token=self.claim(issue)['token']
        self.call('progress','--issue',issue,'--actor','dev:a','--token',token,'--input',self.payload({
            'summary':'forged provenance','evidence':[str(self.evidence)],'generation':999}),ok=False)
        self.assertEqual(self.show(issue)['workflow']['generation'],1)

    def test_empty_bootstrap_schema_upgrades_without_losing_registry_or_observations(self):
        issue=self.create()['issue']
        with sqlite3.connect(self.hub/'hub.sqlite3') as db:
            db.execute('DROP TABLE workflow_events')
            db.execute('CREATE TABLE workflow_events(seq INTEGER PRIMARY KEY AUTOINCREMENT,id TEXT UNIQUE NOT NULL,issue TEXT NOT NULL,actor TEXT NOT NULL,action TEXT NOT NULL,at REAL NOT NULL,payload TEXT NOT NULL)')
            db.execute("UPDATE settings SET value='1' WHERE key='schema'")
        token=self.claim(issue)['token']
        self.call('check','--issue',issue,'--actor','dev:a','--token',token)
        self.assertEqual(len(self.show(issue)['events']),1)


    def batch_facts(self, **overrides):
        facts = {'reason':'original owner thread stopped; no owned jobs',
                 'checked_at':dt.datetime.now(dt.timezone.utc).isoformat(),
                 'thread_state':'stopped','tasks_state':'none','evidence':[str(self.evidence)]}
        facts.update(overrides)
        return facts

    def overlapping_claims(self):
        first = self.create()['issue']; second = self.create()['issue']
        scope_a = [str(self.base/'renderer.c'), str(self.base/'window.c')]
        scope_b = [str(self.base/'window.c')]
        ta = self.claim(first, 'dev:a', scope_a)['token']
        tb = self.claim(second, 'dev:a', scope_b)['token']
        return first, second, ta, tb

    def test_overlapping_group_requires_and_succeeds_with_batch_handoff(self):
        first, second, ta, tb = self.overlapping_claims()
        facts = self.batch_facts()
        # RED for the per-issue path: each handoff is refused by the other
        # member's still-claimed overlapping scope.
        self.call('handoff','--issue',first,'--actor','dev:b','--token',ta,'--input',self.payload(facts),ok=False)
        self.call('handoff','--issue',second,'--actor','dev:b','--token',tb,'--input',self.payload(facts),ok=False)
        out = self.call('handoff-batch','--actor','dev:b','--input',self.payload({
            **facts,'issues':[{'issue':first,'token':ta},{'issue':second,'token':tb}]}))
        self.assertEqual(out['batch_size'], 2)
        moved = {row['issue']:row for row in out['issues']}
        self.assertNotEqual(moved[first]['token'], ta)
        self.assertNotEqual(moved[second]['token'], tb)
        for issue, old in ((first, ta), (second, tb)):
            self.call('check','--issue',issue,'--actor','dev:b','--token',moved[issue]['token'])
            self.call('check','--issue',issue,'--actor','dev:a','--token',old,ok=False)
        self.assertEqual(self.attempt(first, moved[first]['token'], 'dev:b')['state'], 'claimed')

    def test_batch_handoff_rejects_all_on_stale_or_expired_member(self):
        first, second, ta, tb = self.overlapping_claims()
        stale = self.payload({'reason':'x','checked_at':(dt.datetime.now(dt.timezone.utc)-dt.timedelta(minutes=10)).isoformat(),
                              'thread_state':'stopped','tasks_state':'none','evidence':[str(self.evidence)]})
        self.call('handoff-batch','--actor','dev:b','--input',self.payload({
            'reason':'stale','checked_at':(dt.datetime.now(dt.timezone.utc)-dt.timedelta(minutes=10)).isoformat(),
            'thread_state':'stopped','tasks_state':'none','evidence':[str(self.evidence)],
            'issues':[{'issue':first,'token':ta},{'issue':second,'token':tb}]}),ok=False)
        self.call('handoff-batch','--actor','dev:b','--input',self.payload({
            **self.batch_facts(),'issues':[{'issue':first,'token':ta},{'issue':second,'token':'0'*32}]}),ok=False)
        self.call('check','--issue',first,'--actor','dev:a','--token',ta)
        self.call('check','--issue',second,'--actor','dev:a','--token',tb)

    def test_batch_handoff_rejects_active_member_or_outside_conflict(self):
        first, second, ta, tb = self.overlapping_claims()
        self.call('hold','--issue',second,'--actor','dev:a','--token',tb,'--input',self.payload({
            'kind':'needs_guidance','reason':'blocked'}))
        self.call('handoff-batch','--actor','dev:b','--input',self.payload({
            **self.batch_facts(),'issues':[{'issue':first,'token':ta},{'issue':second,'token':tb}]}),ok=False)
        self.call('guide','--issue',second,'--actor','review:b','--input',self.payload({
            'decision':'resume','reason':'continue','plan':'retry','evidence':[str(self.evidence)]}))
        tb = self.claim(second, 'dev:a', [str(self.base/'window.c')])['token']
        outsider = self.create()['issue']
        tc = self.claim(outsider, 'dev:c', [str(self.base/'outside.c')])['token']
        # Simulate a group whose scope later grew onto an outside claim; claim-time
        # checks normally prevent this, so extend the stored scope in the fixture.
        with sqlite3.connect(self.hub/'hub.sqlite3') as db:
            row = db.execute('SELECT data FROM workflows WHERE issue=?',(first,)).fetchone()
            state = json.loads(row[0]); state['scope'].append(str(self.base/'outside.c'))
            db.execute('UPDATE workflows SET data=? WHERE issue=?',(json.dumps(state),first))
        self.call('handoff-batch','--actor','dev:b','--input',self.payload({
            **self.batch_facts(),'issues':[{'issue':first,'token':ta},{'issue':second,'token':tb}]}),ok=False)
        self.call('check','--issue',first,'--actor','dev:a','--token',ta)
        self.call('check','--issue',second,'--actor','dev:a','--token',tb)
        self.call('check','--issue',outsider,'--actor','dev:c','--token',tc)

    def test_batch_handoff_rolls_back_mid_transaction(self):
        sys.path.insert(0, str(SCRIPTS))
        import feedback as backend
        import feedback_hub
        import feedback_workflow as workflow
        first, second, ta, tb = self.overlapping_claims()
        hub = feedback_hub.Hub(backend, self.hub)
        real = workflow.new_claim
        calls = {'n': 0}
        def flaky(*args, **kwargs):
            calls['n'] += 1
            if calls['n'] == 2:
                raise RuntimeError('injected mid-transaction failure')
            return real(*args, **kwargs)
        workflow.new_claim = flaky
        try:
            with self.assertRaises(RuntimeError):
                with hub.transaction():
                    workflow.handoff_batch(hub, 'dev:b', self.batch_facts() | {
                        'issues':[{'issue':first,'token':ta},{'issue':second,'token':tb}]})
        finally:
            workflow.new_claim = real
            hub.close()
        self.call('check','--issue',first,'--actor','dev:a','--token',ta)
        self.call('check','--issue',second,'--actor','dev:a','--token',tb)
        self.assertEqual([e for e in self.show(first)['workflow_events'] if e['action']=='handoff'], [])

    def test_resume_script_runs_after_batch_handoff_and_fails_by_name(self):
        first, second, ta, tb = self.overlapping_claims()
        self.call('handoff-batch','--actor','dev:b','--input',self.payload({
            **self.batch_facts(),'issues':[{'issue':first,'token':ta},{'issue':second,'token':tb}]}))
        payloads = self.base/'payloads'; payloads.mkdir()
        for issue in (first, second):
            short = issue[:8]
            (payloads/f'attempt-{short}.json').write_text(json.dumps({
                'hypothesis':'fixture','change':'fixture','kind':'verification','result':'passed',
                'identity':{'source':'test-source-1'},'evidence':[str(self.evidence)]}))
            (payloads/f'submit-{short}.json').write_text(json.dumps({
                'attempt':'pending','summary':'fixture','identity':{'source':'test-source-1'},
                'evidence':[str(self.evidence)],'source_fix':'fixed','sdk_inclusion':'not_applicable',
                'consumer_verification':'passed','remaining':[]}))
        issues_file = self.base/'issues.json'; issues_file.write_text(json.dumps([first, second]))
        repo = Path(__file__).resolve().parents[4]
        script = repo/'work/prototype-host-workspace-20261110/section12-20261113/handover/resume_after_release.py'
        run = lambda *extra: subprocess.run([sys.executable,'-B',str(script),'--hub',str(self.hub),
            '--issues',str(issues_file),'--payloads',str(payloads),*extra],
            capture_output=True,text=True,cwd=self.base)
        denied = run('--actor','dev:c')
        self.assertEqual(denied.returncode,2,denied.stdout)
        self.assertIn(first[:8],denied.stdout+denied.stderr)
        dry = run('--actor','dev:b','--dry-run')
        self.assertEqual(dry.returncode,0,dry.stderr)
        self.assertEqual(json.loads(dry.stdout)['plan'],[first,second])
        done = run('--actor','dev:b')
        self.assertEqual(done.returncode,0,done.stdout+done.stderr)
        result = json.loads(done.stdout)
        self.assertEqual([row['issue'] for row in result['results']],[first,second])
        for row in result['results']:
            self.assertEqual(row['state'],'pending_review')
        self.assertEqual(self.show(first)['workflow']['state'],'pending_review')


if __name__ == '__main__': unittest.main()

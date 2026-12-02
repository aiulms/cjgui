"""Public CLI acceptance for the local feedback/repair workflow (no GUI needed)."""
from contextlib import closing, contextmanager
import datetime as dt
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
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

    @contextmanager
    def database(self):
        with closing(sqlite3.connect(self.hub/'hub.sqlite3')) as connection:
            with connection:
                yield connection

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

    def amend(self, issue, token, scope, generation, reason='write set adjusted', actor='dev:a', ok=True):
        return self.call('amend-scope', '--issue', issue, '--actor', actor, '--token', token,
                         '--input', self.payload({'scope':scope, 'reason':reason,
                                                  'expected_generation':generation}), ok=ok)

    def who(self, path, *extra):
        return self.call('who-owns', '--path', path, *extra)

    def submit_attempt(self, issue, token, attempt, actor='dev:a', ok=True):
        return self.call('submit', '--issue', issue, '--actor', actor, '--token', token,
                         '--input', self.payload({
                             'attempt':attempt, 'summary':'layout corrected',
                             'identity':{'source':'test-source-1'}, 'evidence':[str(self.evidence)],
                             'source_fix':'fixed: fixture source', 'sdk_inclusion':'not_applicable: fixture',
                             'consumer_verification':'passed: fixture', 'remaining':[]}), ok=ok)

    def show(self, issue):
        return self.call('show', '--issue', issue)

    def test_indexed_queue_and_report_share_current_family_state(self):
        first, second = self.create()['issue'], self.create()['issue']
        self.call('link', '--issue', second, '--actor', 'dev:a', '--input', self.payload({
            'target':first, 'relation':'same_fix', 'reason':'shared repair'}))
        token = self.claim(first)['token']
        submission = self.submit(first, token)['submission']
        self.review(first, submission)
        self.call('append', '--issue', second, '--input', self.payload({
            'goal':'post-review note', 'expected':'same', 'actual':'new detail'}))
        listing = self.call('list', '--compact', '--query', 'new DETAIL', '--status', 'completed')
        self.assertEqual([row['issue'] for row in listing['issues']], [second])
        self.assertIn('new_observations_since_submission', listing['issues'][0]['alerts'])
        report = self.call('report', '--json')
        self.assertEqual((report['issues'], report['repairs'], report['observations']), (2, 1, 3))
        self.assertEqual(report['states'], {'completed':1})
        self.assertEqual(report['completed_with_new_observations'], 1)
        self.assertEqual(report['reviews'], {'approve':1, 'reject':0})
        # A warm queue must not open any evidence or rebuild every issue description.
        script = ("import sys; sys.path.insert(0,sys.argv.pop(1)); import feedback,feedback_hub;"
                  "fail=lambda *a: sys.exit('archive read on hot path'); "
                  "feedback.file_digest=fail; feedback.verify=fail; feedback_hub.Hub.describe=fail;"
                  "feedback.main()")
        for args in (['list'], ['list','--compact'], ['report','--json']):
            result = subprocess.run([sys.executable,'-B','-c',script,str(SCRIPTS),*args],
                                    env=self.env,text=True,capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_report_uses_last_intake_result_and_only_reads_sqlite(self):
        created=self.create()
        self.call('list','--compact')
        script=("import sys; sys.path.insert(0,sys.argv.pop(1)); import feedback,feedback_hub;"
                "feedback_hub.Hub.sync=lambda *a,**kw: sys.exit('unexpected archive scan'); feedback.main()")
        out=subprocess.run([sys.executable,'-B','-c',script,str(SCRIPTS),'report','--json'],
                           env=self.env,text=True,capture_output=True)
        self.assertEqual(out.returncode,0,out.stderr)
        self.assertEqual(json.loads(out.stdout)['issues'],1)

    def test_warm_readers_work_during_an_uncommitted_repair(self):
        self.create()
        self.call('list')
        with closing(sqlite3.connect(self.hub/'hub.sqlite3')) as writer:
            writer.execute('BEGIN IMMEDIATE')
            for args in (['list','--app',str(self.app),'--compact'], ['report','--json']):
                try:
                    p=subprocess.run([sys.executable,'-B',str(CLI),*args],env=self.env,
                                     capture_output=True,text=True,timeout=2)
                except subprocess.TimeoutExpired:
                    self.fail('a warm query waited for the active writer')
                self.assertEqual(p.returncode,0,p.stderr)
            writer.rollback()

    def test_missing_indexed_event_stays_partial_until_original_is_restored(self):
        first, other=self.create(),self.create()
        path=Path(first['root'])/'issues'/first['issue']/'events'/(first['event']+'.json')
        original=path.read_bytes()
        path.unlink()
        for args in (['list'],['list','--compact']):
            queue=self.call(*args)
            self.assertEqual(queue['status'],'partial')
            self.assertEqual([r['issue'] for r in queue['issues']],[other['issue']])
        self.assertEqual(self.call('audit')['status'],'partial')
        path.write_bytes(original)
        self.assertEqual(self.call('list','--compact')['status'],'complete')

    def test_index_recovers_a_published_append_from_an_older_writer(self):
        created=self.create()
        root=Path(created['root'])
        _,_,_,backend=self.legacy()
        backend.write_event(root/'issues'/created['issue'],{
            'goal':'old writer followup','expected':'visible','actual':'recovered','evidence':[]})
        queue=self.call('list','--compact','--query','old writer followup')
        self.assertEqual([(r['issue'],r['events']) for r in queue['issues']],[(created['issue'],2)])
        self.assertEqual(self.call('report','--json')['observations'],2)

    def test_shared_attachments_preserve_old_paths_and_audit(self):
        import hashlib
        a, b = self.create(), self.create()
        def stored(created):
            event = Path(created['root'])/'issues'/created['issue']/'events'/(created['event']+'.json')
            name = json.loads(event.read_bytes())['data']['evidence'][0]['file']
            return event, event.parent.parent/'evidence'/name
        event, one = stored(a)
        _, two = stored(b)
        obj = self.hub/'workflow-evidence'/hashlib.sha256(self.evidence.read_bytes()).hexdigest()
        self.assertTrue(obj.exists() and one.samefile(obj) and two.samefile(obj))
        self.assertFalse(one.samefile(self.evidence))
        self.attempt(a['issue'], self.claim(a['issue'])['token'])
        original = event.read_bytes()
        # Recreate the independently copied attachment used by previous releases.
        detached = two.with_suffix('.copy')
        detached.write_bytes(two.read_bytes())
        os.replace(detached,two)
        self.assertEqual(self.call('dedupe')['relinked'], 1)
        self.assertEqual(self.call('dedupe')['relinked'], 0)
        self.assertTrue(two.samefile(obj))
        self.assertEqual(event.read_bytes(), original)
        self.assertEqual(self.call('audit')['status'], 'complete')
        self.evidence.write_bytes(b'changed working log')
        self.assertEqual(one.read_bytes(), b'original RED and independent GREEN')
        damaged = two.with_suffix('.bad')
        damaged.write_bytes(b'damaged')
        os.replace(damaged,two)
        self.assertEqual(self.call('audit')['status'], 'partial')
        self.assertEqual(two.read_bytes(), b'damaged')

    def test_worktrees_share_one_member_and_preserve_old_project_ids(self):
        import hashlib
        repo = self.base/'source'
        repo.mkdir()
        def git(*args):
            subprocess.run(['git','-C',str(repo),*args],check=True,capture_output=True)
        git('init','-q')
        for name in ('app','another'):
            path = repo/name
            path.mkdir()
            (path/'member.txt').write_text(name)
        git('add','.')
        git('-c','user.name=Fixture','-c','user.email=fixture@example.invalid','commit','-qm','members')
        other = self.base/'work tree'
        git('worktree','add','-q','--detach',str(other))
        def create(app):
            return self.call('create','--app',app,'--input',self.payload({
                'goal':'a member','expected':'stable project','actual':'record'}))
        root_project=create(repo)['project']
        a=create(repo/'app')
        self.assertNotEqual(a['project'],root_project)
        self.assertEqual(create(other/'app')['project'],a['project'])
        self.assertNotEqual(create(other/'another')['project'],a['project'])
        parallel=self.base/'separate ledger'
        first_from_worktree=self.call('create','--hub',parallel,'--app',other/'app','--input',self.payload({
            'goal':'same identity','expected':'same id','actual':'first seen through worktree'}))
        self.assertEqual(first_from_worktree['project'],a['project'])
        # Simulate an existing v2 auto-ID, including a saved issue in its old archive.
        old='app-'+hashlib.sha256(str(other/'app').encode()).hexdigest()[:12]
        oldroot=self.hub/'projects'/old
        issue='b'*32
        import shutil
        shutil.copytree(Path(a['root'])/'issues'/a['issue'],oldroot/'issues'/issue)
        with self.database() as db:
            db.execute('INSERT INTO projects VALUES(?,?)',(old,'app'))
            db.execute('INSERT OR REPLACE INTO app_paths VALUES(?,?)',(str(other/'app'),old))
            db.execute('INSERT INTO issues VALUES(?,?)',(issue,old))
            db.execute('INSERT INTO workflows SELECT ?,data FROM workflows WHERE issue=?',(issue,a['issue']))
        result=self.call('list','--project',old,'--compact')
        self.assertEqual(len(result['issues']),3)
        self.assertEqual({r['project'] for r in result['issues']},{a['project']})
        self.assertEqual(self.show(issue)['root'],str(oldroot))
        self.assertTrue((oldroot/'issues'/issue/'events'/(a['event']+'.json')).is_file())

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
        with self.database() as db:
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

    def test_amend_scope_is_transactional_and_a_to_b_to_a_invalidates_old_pass(self):
        src=self.base/'src'; editor=src/'editor'; editor.mkdir(parents=True)
        input_file=editor/'input.cj'; input_file.write_text('editor v1')
        window=src/'window.cj'; window.write_text('window v1')
        blocked=src/'blocked.cj'; blocked.write_text('blocked v1')
        issue=self.create()['issue']; token=self.claim(issue,'dev:a',[str(editor)])['token']
        owned=self.who(input_file)
        self.assertEqual([(o['issue'],o['actor'],o['state'],o['matched_paths']) for o in owned['owners']],
                         [(issue,'dev:a','claimed',[str(editor)])])
        self.assertNotIn('token',json.dumps(owned))
        old=self.attempt(issue,token)['attempt']
        blocker=self.create()['issue']; self.claim(blocker,'dev:b',[str(blocked)])
        denied=self.amend(issue,token,[str(blocked)],1,ok=False)
        self.assertIn('write_scope_conflict',denied)
        kept=self.show(issue)['workflow']
        self.assertEqual((kept['scope'],kept['generation']),([str(editor)],1))
        self.call('check','--issue',issue,'--actor','dev:a','--token',token)
        moved=self.amend(issue,token,[str(window)],1,reason='move to paint path')
        self.assertEqual((moved['changed'],moved['generation']), (True,2))
        self.assertEqual(self.who(input_file)['owners'],[])
        owner=self.who(window)['owners'][0]
        self.assertEqual((owner['issue'],owner['actor'],owner['generation']),(issue,'dev:a',2))
        self.call('submit','--issue',issue,'--actor','dev:a','--token',token,'--input',self.payload({
            'attempt':old,'summary':'stale attempt','identity':{'source':'test-source-1'},
            'evidence':[str(self.evidence)],'source_fix':'fixed','sdk_inclusion':'not_applicable',
            'consumer_verification':'passed','remaining':[]}),ok=False)
        back=self.amend(issue,token,[str(editor)],2,reason='restore editor set')
        self.assertEqual((back['changed'],back['generation']), (True,3))
        # A -> B -> A must still invalidate the attempt that passed on A.
        self.submit_attempt(issue,token,old,ok=False)
        same=self.amend(issue,token,[str(editor)],3,reason='idempotent repeat')
        self.assertEqual((same['changed'],same['generation'],same['scope']), (False,3,[str(editor)]))
        self.amend(issue,'0'*32,[str(editor)],3,ok=False)
        fresh=self.attempt(issue,token)['attempt']
        submission=self.submit_attempt(issue,token,fresh)
        self.review(issue,submission['submission'])
        self.assertEqual(self.show(issue)['workflow']['state'],'completed')
        amendments=[e for e in self.show(issue)['workflow_events'] if e['action']=='amend-scope']
        self.assertEqual(len(amendments),3)
        first=amendments[0]['payload']
        self.assertEqual((first['previous_scope'],first['scope'],first['reason'],first['changed']),
                         ([str(editor)],[str(window)],'move to paint path',True))
        self.assertEqual(amendments[-1]['payload']['changed'],False)

    def test_concurrent_same_token_amendments_reject_stale_generation(self):
        src=self.base/'race'; src.mkdir()
        scopes=[]
        for name in ('a.cj','b.cj','c.cj'):
            p=src/name; p.write_text(name); scopes.append(p)
        issue=self.create()['issue']; token=self.claim(issue,'dev:a',[str(scopes[0])])['token']
        payloads=[self.payload({'scope':[str(p)],'reason':f'move to {p.name}','expected_generation':1})
                  for p in scopes[1:]]
        procs=[subprocess.Popen([sys.executable,'-B',str(CLI),'amend-scope','--issue',issue,
            '--actor','dev:a','--token',token,'--input',str(inp)],env=self.env,
            stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True) for inp in payloads]
        results=[(p,*p.communicate()) for p in procs]
        winners=[json.loads(out) for p,out,err in results if p.returncode==0]
        losers=[err for p,out,err in results if p.returncode!=0]
        self.assertEqual((len(winners),len(losers)),(1,1),results)
        self.assertIn('stale_amendment',losers[0])
        shown=self.show(issue)['workflow']
        self.assertEqual((shown['generation'],shown['scope']),(2,winners[0]['scope']))
        self.call('check','--issue',issue,'--actor','dev:a','--token',token)
        amendments=[e for e in self.show(issue)['workflow_events'] if e['action']=='amend-scope']
        self.assertEqual(len(amendments),1)

    def test_retire_missing_root_keeps_history_and_restores_incremental_import(self):
        root,issue,eid,backend=self.legacy()
        self.call('register','--project','novel','--app',self.app)
        imported=self.call('import','--root',root,'--project','novel')
        self.assertEqual(imported['issues'],1)
        central_event=Path(imported['root'])/'issues'/issue/'events'/(eid+'.json')
        attachment=json.loads(central_event.read_text())['data']['evidence'][0]['file']
        central_attachment=central_event.parent.parent/'evidence'/attachment
        shutil.rmtree(root)
        before=self.call('list','--compact')
        self.assertEqual(before['status'],'partial')
        self.assertEqual([e['source_root'] for e in before['errors']],[str(root)])
        retired=self.call('retire-root','--path',root,'--actor','dev:a','--input',self.payload({
            'reason':'task-scoped acceptance source fully imported and verified; directory no longer exists'}))
        self.assertEqual((retired['state'],retired['changed'],retired['project']),('retired',True,'novel'))
        roots={r['path']:r for r in self.call('projects')['legacy_roots']}
        self.assertEqual(roots[str(root)]['state'],'retired')
        self.assertEqual(roots[str(root)]['last_change']['actor'],'dev:a')
        after=self.call('list','--compact')
        self.assertEqual((after['status'],after['errors']),('complete',[]))
        shown=self.show(issue)
        self.assertEqual(shown['origins'][0]['path'],str(root))
        self.assertEqual(len(shown['events']),1)
        self.assertTrue(central_event.is_file() and central_attachment.is_file())
        self.assertEqual(self.call('audit')['status'],'complete')
        token=self.call('claim','--issue',issue,'--actor','dev:a','--input',self.payload({
            'scope':[str(self.base/'renderer.c')],'acceptance':'legacy repair after source retirement',
            'history_review':'checked imported originals and verified attachment'}))['token']
        submission=self.submit(issue,token)
        self.review(issue,submission['submission'])
        repeat=self.call('retire-root','--path',root,'--actor','dev:a','--input',self.payload({'reason':'repeat'}))
        self.assertEqual((repeat['changed'],repeat['state']),(False,'retired'))
        denied=self.call('import','--root',root,'--project','novel',ok=False)
        self.assertIn('source_retired',denied)
        restored=self.call('restore-root','--path',root,'--actor','dev:a','--input',self.payload({
            'reason':'a new observation must be imported incrementally'}))
        self.assertEqual((restored['state'],restored['changed']),('active',True))
        roots={r['path']:r for r in self.call('projects')['legacy_roots']}
        self.assertEqual(roots[str(root)]['state'],'active')
        (root/'issues'/issue/'events').mkdir(parents=True)
        (root/'issues'/issue/'evidence').mkdir()
        backend.write_event(root/'issues'/issue,{
            'goal':'restored source followup','expected':'visible centrally','actual':'new observation',
            'evidence':[str(self.evidence)]})
        listed=self.call('list','--compact','--query','restored source followup')
        self.assertEqual([(r['issue'],r['events']) for r in listed['issues']],[(issue,2)])
        again=self.call('import','--root',root,'--project','novel')
        self.assertEqual(again['copied_files'],0)
        self.assertEqual(len(self.show(issue)['events']),2)

    def test_retiring_one_root_keeps_other_active_source_errors_visible(self):
        retired_root,retired_issue,eid,backend=self.legacy()
        active_root=self.base/'active-task/feedback'; active_issue='b'*32
        p=active_root/'issues'/active_issue; (p/'events').mkdir(parents=True); (p/'evidence').mkdir()
        active_event=backend.write_event(p,{'goal':'active source','expected':'stays visible',
            'actual':'corrupt me','evidence':[]})
        self.call('register','--project','novel','--app',self.app)
        self.call('import','--root',retired_root,'--project','novel')
        self.call('import','--root',active_root,'--project','novel')
        shutil.rmtree(retired_root)
        (p/'events'/(active_event+'.json')).write_text('{}')
        self.call('retire-root','--path',retired_root,'--actor','dev:a','--input',self.payload({
            'reason':'fully imported task-scoped acceptance source'}))
        listing=self.call('list','--compact')
        self.assertEqual(listing['status'],'partial')
        self.assertEqual([e['source_root'] for e in listing['errors']],[str(active_root)])
        report=self.call('report','--json')
        self.assertEqual(report['status'],'partial')
        self.assertEqual([e['source_root'] for e in report['errors']],[str(active_root)])

    def test_todo_compact_uses_ledger_state_not_titles(self):
        done=self.create()['issue']; token=self.claim(done)['token']
        self.review(done,self.submit(done,token)['submission'])
        root,legacy_issue,eid,backend=self.legacy()
        self.call('register','--project','novel','--app',self.app)
        self.call('import','--root',root,'--project','novel')
        normal=self.create()['issue']
        self.call('append','--issue',normal,'--input',self.payload({
            'goal':'已解决：历史标题','expected':'ledger decides','actual':'still unclaimed'}))
        todo=self.call('list','--todo','--compact')
        ids=[r['issue'] for r in todo['issues']]
        self.assertIn(normal,ids); self.assertNotIn(done,ids); self.assertNotIn(legacy_issue,ids)
        self.assertEqual(todo['todo'],{'completed':1,'legacy_unreviewed':1})
        full=[r['issue'] for r in self.call('list','--compact')['issues']]
        self.assertEqual(set(full),{done,legacy_issue,normal})
        self.show(legacy_issue)
        self.call('append','--issue',done,'--input',self.payload({
            'goal':'new regression','expected':'x','actual':'y'}))
        ids=[r['issue'] for r in self.call('list','--todo','--compact')['issues']]
        self.assertIn(done,ids)

    def legacy(self, tag='old-task'):
        """An old-format root with one observation; each tag is a separate root, issue and project member."""
        spec=importlib.util.spec_from_file_location('feedback_fixture',CLI)
        backend=importlib.util.module_from_spec(spec); spec.loader.exec_module(backend)
        root=self.base/tag/'feedback'; issue=hashlib.sha256(tag.encode()).hexdigest()[:32]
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
        with self.database() as db:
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
        with self.database() as db:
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
        with self.database() as db:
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
        with self.database() as db:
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
        with self.database() as db:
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

    # ---- A registered source retired/restored while another CLI was closing an issue ----

    # Two real CLIs interleave. One is only held at a named point of the shipped code;
    # the other changes a registered source meanwhile.
    PAUSED_CLI = """
import runpy, sys, time
from pathlib import Path
cli, ready, resume = map(Path, (sys.argv[1], sys.argv[3], sys.argv[4]))
point = sys.argv[2]
sys.argv = [str(cli), *sys.argv[5:]]
sys.path.insert(0, str(cli.parent))
import feedback_hub, feedback_index
def release():
    ready.touch()
    limit = time.monotonic() + 30
    while not resume.exists():
        if time.monotonic() >= limit: raise TimeoutError('the other CLI did not resume this one')
        time.sleep(0.01)
real_scan, real_intake = feedback_hub.Hub.scan, feedback_hub.Hub.intake
def scan(self, *args, **kwargs):
    # Registered legacy roots are scanned; no result is published yet.
    if ready.exists(): return real_scan(self, *args, **kwargs)
    real_sync = feedback_index.sync_central
    def pausing(*a, **k):
        feedback_index.sync_central = real_sync
        release()
        return real_sync(*a, **k)
    feedback_index.sync_central = pausing
    return real_scan(self, *args, **kwargs)
def intake(self, *args, **kwargs):
    # The scan is published; the workflow transaction has not begun.
    result = real_intake(self, *args, **kwargs)
    feedback_hub.Hub.intake = real_intake
    release()
    return result
feedback_hub.Hub.scan = scan if point == 'scan' else real_scan
feedback_hub.Hub.intake = intake if point == 'intake' else real_intake
runpy.run_path(str(cli), run_name='__main__')
"""
    FLIPPING_CLI = """
import runpy, sys
from pathlib import Path
cli, root = sys.argv[1], sys.argv[2]
sys.argv = [cli, *sys.argv[3:]]
sys.path.insert(0, str(Path(cli).parent))
import feedback_hub
real = feedback_hub.Hub.scan
def flipping(self, *args, **kwargs):
    # Another CLI appends a source event before every pass, through the shipped methods.
    current = self.root_states().get(root, {}).get('action')
    action = 'restore' if current == 'retire' else 'retire'
    with self.transaction():
        getattr(self, action + '_root')(root, 'test:source-operator', 'a change before every scan')
    return real(self, *args, **kwargs)
feedback_hub.Hub.scan = flipping
runpy.run_path(cli, run_name='__main__')
"""

    @contextmanager
    def paused_cli(self, point, *args):
        self.pauses = getattr(self, 'pauses', 0) + 1
        ready, resume = self.base/f'paused-{self.pauses}', self.base/f'resume-{self.pauses}'
        proc = subprocess.Popen([sys.executable,'-B','-c',self.PAUSED_CLI,str(CLI),point,str(ready),str(resume),
                                 *map(str,args)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=self.env)
        try:
            limit = time.monotonic()+30
            while not ready.exists():
                if proc.poll() is not None or time.monotonic()>limit:
                    out, err = proc.communicate()
                    self.fail(f'the CLI did not reach its pause point: {out}{err}')
                time.sleep(0.01)
            yield proc
        finally:
            resume.touch()
            proc.out, proc.err = proc.communicate(timeout=30)

    def closing_action(self, action, broken=False, tag='closing'):
        """A submit or approve for a project that also owns a legacy source."""
        root, legacy, eid, backend = self.legacy(tag)
        project = 'p-'+hashlib.sha256(tag.encode()).hexdigest()[:8]
        app = self.base/('app '+project); app.mkdir()
        self.call('register', '--project', project, '--app', app)
        self.call('import', '--root', root, '--project', project)
        source = self.base/'changes.cj'; source.write_text('independent review fixture')
        issue = self.call('create', '--app', app, '--input', self.payload({
            'goal': 'completion under a changing source', 'expected': 'decide on current sources',
            'actual': 'fixture', 'evidence': [str(self.evidence)]}))['issue']
        token = self.claim(issue, scope=[str(source)])['token']
        attempt = self.attempt(issue, token)['attempt']
        submit = ['submit', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
            'attempt': attempt, 'summary': 'verified fixture', 'identity': {'source': 'fixture'},
            'source_fix': 'fixed fixture', 'consumer_verification': 'normal test CLI',
            'sdk_inclusion': 'fixture', 'remaining': [], 'evidence': [str(self.evidence)]})]
        roots = ['--path', root, '--actor', 'test:source-operator', '--input',
                 self.payload({'reason': 'isolated retirement / restoration'})]
        if broken: (root/'issues'/legacy/'events'/f'{eid}.json').write_text('{}')
        else: shutil.rmtree(root)
        # Sequential control: an active source that cannot be read blocks the completion.
        denied = self.call(*submit, ok=False)
        self.assertIn('related legacy intake incomplete', denied)
        if not broken: self.call('retire-root', *roots)
        if action == 'submit': return issue, submit, roots
        submission = self.call(*submit)['submission']
        review = ['review', '--issue', issue, '--actor', 'review:b', '--input', self.payload({
            'submission': submission, 'decision': 'approve', 'reason': 'independent isolated check',
            'evidence': [str(self.evidence)]})]
        return issue, review, roots

    def test_completion_rejects_a_related_source_restored_while_in_flight(self):
        for action in ('submit', 'review'):
            for point in ('scan', 'intake'):
                with self.subTest(action=action, point=point):
                    issue, args, roots = self.closing_action(action, tag=f'root-{action}-{point}')
                    before = self.show(issue)['workflow']['state']
                    with self.paused_cli(point, *args) as writer:
                        self.assertEqual(self.call('restore-root', *roots)['state'], 'active')
                    self.assertEqual(writer.returncode, 2, writer.out+writer.err)
                    self.assertIn('related legacy intake incomplete', writer.err)
                    self.assertEqual(self.show(issue)['workflow']['state'], before)
                    self.assertEqual(self.call('report', '--json')['status'], 'partial')
                    self.assertEqual(self.call('list', '--compact')['status'], 'partial')
                    # Once the source is settled again the ordinary sequential path is unchanged.
                    self.assertEqual(self.call('retire-root', *roots)['state'], 'retired')
                    self.call(*args)
                    self.assertEqual(self.show(issue)['workflow']['state'],
                                     'completed' if action == 'review' else 'pending_review')

    def test_unrelated_source_restored_during_submit_is_reported_without_blocking(self):
        other, _, _, _ = self.legacy('other-project')
        self.call('register', '--project', 'old')
        self.call('import', '--root', other, '--project', 'old')
        shutil.rmtree(other)
        roots = ['--path', other, '--actor', 'test:source-operator', '--input',
                 self.payload({'reason': "another project's source"})]
        self.call('retire-root', *roots)
        issue = self.create()['issue']; token = self.claim(issue)['token']
        submit = ['submit', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
            'attempt': self.attempt(issue, token)['attempt'], 'summary': 'verified fixture',
            'identity': {'source': 'fixture'}, 'source_fix': 'fixed fixture',
            'consumer_verification': 'normal test CLI', 'sdk_inclusion': 'fixture', 'remaining': [],
            'evidence': [str(self.evidence)]})]
        with self.paused_cli('intake', *submit) as writer:
            self.call('restore-root', *roots)
        self.assertEqual(writer.returncode, 0, writer.err)
        delivered = json.loads(writer.out)
        self.assertEqual(delivered['state'], 'pending_review')
        self.assertEqual([e['source_root'] for e in delivered['intake_errors']], [str(other)])
        self.assertEqual([e['source_root'] for e in self.call('report', '--json')['errors']], [str(other)])
        self.review(issue, delivered['submission'])
        self.assertEqual(self.show(issue)['workflow']['state'], 'completed')

    def test_source_retired_during_a_scan_is_reflected_in_list_and_report(self):
        root, _, _, _ = self.legacy()
        self.call('register', '--project', 'novel', '--app', self.app)
        self.call('import', '--root', root, '--project', 'novel')
        shutil.rmtree(root)
        roots = ['--path', root, '--actor', 'test:source-operator', '--input',
                 self.payload({'reason': 'retired while another CLI was scanning'})]
        self.assertEqual(self.call('report', '--json')['status'], 'partial')
        with self.paused_cli('scan', 'list', '--compact') as reader:
            self.assertEqual(self.call('retire-root', *roots)['state'], 'retired')
        self.assertEqual(reader.returncode, 0, reader.err)
        listing = json.loads(reader.out)
        self.assertEqual((listing['status'], listing['errors']), ('complete', []))
        # The next report reads the refreshed result instead of repeating a retired source.
        self.assertEqual(self.call('report', '--json')['status'], 'complete')

    def test_source_retired_during_a_scan_no_longer_blocks_completion(self):
        issue, submit, roots = self.closing_action('submit', broken=True)
        with self.paused_cli('scan', *submit) as writer:
            self.call('retire-root', *roots)
        self.assertEqual(writer.returncode, 0, writer.err)
        self.assertEqual(json.loads(writer.out)['state'], 'pending_review')
        self.assertEqual(self.call('report', '--json')['status'], 'complete')

    def test_completion_requires_a_retry_when_sources_keep_changing(self):
        root, _, _, _ = self.legacy()
        self.call('register', '--project', 'novel', '--app', self.app)
        self.call('import', '--root', root, '--project', 'novel')
        shutil.rmtree(root)
        self.call('retire-root', '--path', root, '--actor', 'test:source-operator', '--input',
                  self.payload({'reason': 'retired before the simulated changes'}))
        issue = self.create()['issue']; token = self.claim(issue)['token']
        submit = ['submit', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
            'attempt': self.attempt(issue, token)['attempt'], 'summary': 'verified fixture',
            'identity': {'source': 'fixture'}, 'source_fix': 'fixed fixture',
            'consumer_verification': 'normal test CLI', 'sdk_inclusion': 'fixture', 'remaining': [],
            'evidence': [str(self.evidence)]})]
        def flipping(*args):
            return subprocess.run([sys.executable,'-B','-c',self.FLIPPING_CLI,str(CLI),str(root),*map(str,args)],
                                  capture_output=True, text=True, env=self.env)
        refused = flipping(*submit)
        self.assertEqual(refused.returncode, 2, refused.stdout)
        self.assertIn('legacy sources kept changing during this operation; run it again', refused.stderr)
        self.assertEqual(self.show(issue)['workflow']['state'], 'claimed')
        self.assertEqual([e for e in self.show(issue)['workflow_events'] if e['action'] == 'submit'], [])
        listing = flipping('list', '--compact')
        self.assertEqual(listing.returncode, 0, listing.stderr)
        shown = json.loads(listing.stdout)
        self.assertEqual(shown['status'], 'partial')
        self.assertIn('run again for a current result', listing.stdout)
        # Neither unstable pass replaced the cached intake result.
        with self.database() as db:
            self.assertIsNone(db.execute("SELECT value FROM settings WHERE key='indexed_intake_errors'").fetchone())

    # ---- who-owns must leave the ledger exactly as it found it ----

    def ledger_tree(self, path):
        """All a read-only query must leave untouched: entries, modes, sizes, times and bytes."""
        if not path.exists(): return None
        tree = {'': ('dir', path.stat().st_mode & 0o777, path.stat().st_mtime_ns)}
        for p in sorted(path.rglob('*')):
            stat = p.stat()
            tree[str(p.relative_to(path))] = (('dir', stat.st_mode & 0o777, stat.st_mtime_ns) if p.is_dir() else
                ('file', stat.st_mode & 0o777, stat.st_size, stat.st_mtime_ns,
                 hashlib.sha256(p.read_bytes()).hexdigest()))
        return tree

    def test_who_owns_is_read_only_for_absent_old_and_normal_ledgers(self):
        absent = self.base/'no ledger yet'
        query = str(self.base/'scope-a')
        empty = self.call('who-owns', '--hub', absent, '--path', query)
        self.assertEqual((empty['path'], empty['owners']), (query, []))
        self.assertFalse(absent.exists())
        self.assertNotIn('token', json.dumps(empty))
        folder = self.base/'owned'; folder.mkdir()
        issue = self.create()['issue']
        claimed = self.claim(issue, 'dev:a', [query, str(folder)])
        # An initialized ledger from before root_events existed: queried, never migrated.
        with self.database() as db: db.execute('DROP TABLE root_events')
        (self.hub/'hub.sqlite3').chmod(0o644)
        before = self.ledger_tree(self.hub)
        old = self.call('who-owns', '--path', query)
        self.assertEqual(self.ledger_tree(self.hub), before)
        with self.database() as db:
            self.assertIsNone(db.execute("SELECT 1 FROM sqlite_master WHERE name='root_events'").fetchone())
        self.assertEqual([(o['issue'], o['actor'], o['state'], o['generation'], o['matched_paths'])
                          for o in old['owners']], [(issue, 'dev:a', 'claimed', 1, [query])])
        self.assertNotIn('token', json.dumps(old))
        inside = self.call('who-owns', '--path', str(folder/'nested'/'file.cj'))
        self.assertEqual([o['matched_paths'] for o in inside['owners']], [[str(folder)]])
        self.assertEqual(self.ledger_tree(self.hub), before)
        self.assertNotIn('token', json.dumps(inside))
        # A current ledger, after any ordinary command has brought its tables up to date.
        self.call('check', '--issue', issue, '--actor', 'dev:a', '--token', claimed['token'])
        current = self.ledger_tree(self.hub)
        normal = self.call('who-owns', '--path', str(folder/'nested'/'file.cj'), '--project', 'novel')
        self.assertEqual([(o['issue'], o['state'], o['generation']) for o in normal['owners']], [(issue, 'claimed', 1)])
        self.assertEqual(self.ledger_tree(self.hub), current)
        self.assertEqual(self.call('who-owns', '--path', query, '--project', 'unknown-project', ok=False).strip(),
                         'feedback: unknown project')
        self.assertEqual(self.ledger_tree(self.hub), current)
        # Ledgers this query cannot read are explained; nothing is created for them either.
        for name, content, message in (('empty', b'', 'lacks table(s)'), ('text', b'not a database',
                                                                                    'not a usable SQLite ledger'),
                                       ('foreign', None, 'lacks table(s)')):
            with self.subTest(ledger=name):
                bad = self.base/('ledger '+name); bad.mkdir(); file = bad/'hub.sqlite3'
                if content is None:
                    with closing(sqlite3.connect(file)) as c: c.execute('CREATE TABLE unrelated(x)')
                else: file.write_bytes(content)
                before = self.ledger_tree(bad)
                denied = self.call('who-owns', '--hub', bad, '--path', query, ok=False)
                self.assertIn(message, denied)
                if name == 'foreign':
                    self.assertIn('workflows', denied); self.assertIn('who-owns never creates, upgrades or changes permissions', denied)
                self.assertEqual(self.ledger_tree(bad), before)
        linked = self.base/'ledger linked'; linked.mkdir()
        (linked/'hub.sqlite3').symlink_to(self.hub/'hub.sqlite3')
        self.assertIn('unsafe hub path', self.call('who-owns', '--hub', linked, '--path', query, ok=False))
        self.assertIn('absolute file/directory path', self.call('who-owns', '--path', 'relative/path', ok=False))

    # ---- claim generation and an amendment whose response was lost ----

    def amend_request(self, issue, token, request, actor='dev:a', ok=True):
        return self.call('amend-scope', '--issue', issue, '--actor', actor, '--token', token,
                         '--input', self.payload(request), ok=ok)

    def test_claim_returns_generation_and_an_identical_amendment_retry_replays(self):
        a, b, c = (self.base/n for n in ('a.cj', 'b.cj', 'c.cj'))
        for p in (a, b, c): p.write_text(p.name)
        issue = self.create()['issue']
        claimed = self.claim(issue, 'dev:a', [str(a)])
        self.assertEqual((claimed['generation'], claimed['scope']), (1, [str(a)]))
        token = claimed['token']
        old = self.attempt(issue, token)['attempt']
        request = {'scope': [str(b)], 'reason': 'first adjustment', 'expected_generation': 1}
        first = self.amend_request(issue, token, request)
        self.assertEqual((first['changed'], first['generation'], first['scope']), (True, 2, [str(b)]))
        # The response was lost: the same actor/token sends the identical request again.
        again = self.amend_request(issue, token, request)
        self.assertEqual((again['changed'], again['replayed'], again['generation'], again['scope'], again['event']),
                         (False, True, 2, [str(b)], first['event']))
        shown = self.show(issue)
        self.assertEqual((shown['workflow']['generation'], shown['workflow']['scope'], shown['workflow']['token']),
                         (2, [str(b)], token))
        self.assertEqual(len([e for e in shown['workflow_events'] if e['action'] == 'amend-scope']), 1)
        # Another adjustment from the same old generation is stale, and so is the
        # attempt that passed before the write set really changed.
        self.assertIn('stale_amendment', self.amend_request(issue, token, {
            'scope': [str(c)], 'reason': 'first adjustment', 'expected_generation': 1}, ok=False))
        self.assertIn("this claim generation's repair/verification attempt",
                      self.submit_attempt(issue, token, old, ok=False))
        back = {'scope': [str(a)], 'reason': 'restore a', 'expected_generation': 2}
        third = self.amend_request(issue, token, back)
        self.assertEqual((third['changed'], third['generation']), (True, 3))
        replay = self.amend_request(issue, token, back)
        self.assertEqual((replay['changed'], replay['replayed'], replay['generation'], replay['event']),
                         (False, True, 3, third['event']))
        # A -> B -> A: the request that started from generation 1 is old, not a retry.
        self.assertIn('stale_amendment', self.amend_request(issue, token, request, ok=False))
        self.assertIn('stale_amendment', self.amend_request(issue, token, {
            'scope': [str(a)], 'reason': 'another wording', 'expected_generation': 2}, ok=False))
        # A conflicting adjustment rolls back whole, and the successful request still replays after it.
        blocker = self.create()['issue']; self.claim(blocker, 'dev:b', [str(c)])
        self.assertIn('write_scope_conflict', self.amend_request(issue, token, {
            'scope': [str(c)], 'reason': 'blocked', 'expected_generation': 3}, ok=False))
        kept = self.show(issue)['workflow']
        self.assertEqual((kept['scope'], kept['generation'], kept['token']), ([str(a)], 3, token))
        self.assertEqual(len([e for e in self.show(issue)['workflow_events'] if e['action'] == 'amend-scope']), 2)
        self.assertEqual(self.amend_request(issue, token, back)['event'], third['event'])
        fresh = self.attempt(issue, token)['attempt']
        # A handoff ends the old token: it can neither adjust nor replay, and the new
        # owner cannot submit the attempt that passed under the old claim.
        transfer = self.call('handoff', '--issue', issue, '--actor', 'dev:c', '--token', token, '--input', self.payload({
            'reason': 'old owner closed', 'checked_at': dt.datetime.now(dt.timezone.utc).isoformat(),
            'thread_state': 'closed', 'tasks_state': 'none', 'evidence': [str(self.evidence)]}))
        self.assertEqual((transfer['generation'], transfer['scope']), (4, [str(a)]))
        self.assertIn('stale_claim', self.amend_request(issue, token, back, ok=False))
        self.assertIn("this claim generation's repair/verification attempt",
                      self.submit_attempt(issue, transfer['token'], fresh, actor='dev:c', ok=False))
        submission = self.submit_attempt(issue, transfer['token'], self.attempt(
            issue, transfer['token'], 'dev:c')['attempt'], actor='dev:c')
        self.review(issue, submission['submission'])
        self.assertEqual(self.show(issue)['workflow']['state'], 'completed')

    # ---- A shared state document frozen by one explicitly declared section ----

    STATE_DOC = ('# CJGUI 当前方向与实施状态\n\n'
                 '## 执行主线\n\n总述。\n\n'
                 '## 当前阶段与执行状态\n\n'
                 '### E · macOS\n\nE 段原文第一行。\nE 段原文第二行。\n\n'
                 '### H · HarmonyOS\n\nH 段。\n\n'
                 '<a id="linux-current"></a>\n### L · Linux\n\nL 段。\n\n'
                 '## 保留边界与下一步\n\n结尾。\n')
    E_SECTION = '### E · macOS\n\nE 段原文第一行。\nE 段原文第二行。'
    E_SELECTOR = {'headings': ['当前阶段与执行状态', 'E · macOS']}

    def shared_document(self):
        doc = self.base/'ACTIVE_DIRECTION.md'
        doc.write_text(self.STATE_DOC)
        return doc

    def move_others_forward(self, doc, stage):
        """Other execution lines edit their own sections and add lines above E; E stays as declared."""
        doc.write_text(self.STATE_DOC.replace(
            '## 执行主线\n\n总述。\n\n',
            f'> 第 {stage} 轮在前面新加的引言。\n\n## 执行主线\n\n总述第 {stage} 版。\n\n### 新增小节\n\n别人加的小节。\n\n'
        ).replace('H 段。', f'H 段被别人改为第 {stage} 版。').replace('L 段。', f'L 段被别人改为第 {stage} 版。'))

    def section_attempt(self, issue, token, doc, evidence=True, selector=None, ok=True):
        """A passed attempt declaring one section of `doc` for the write set and/or the evidence."""
        data = {'hypothesis': 'shared state paragraph', 'change': 'only the declared paragraph',
                'kind': 'repair', 'result': 'passed', 'identity': {'source': 'test-source-1'},
                'sections': {str(doc): selector or self.E_SELECTOR},
                'evidence': [str(self.evidence), str(doc)] if evidence else [str(self.evidence)]}
        return self.call('attempt', '--issue', issue, '--actor', 'dev:a', '--token', token,
                         '--input', self.payload(data), ok=ok)

    def section_submit(self, issue, token, attempt, doc, with_doc):
        data = {'attempt': attempt, 'summary': 'the declared paragraph', 'identity': {'source': 'test-source-1'},
                'evidence': [str(self.evidence), str(doc)] if with_doc else [str(self.evidence)],
                'source_fix': 'fixed: declared paragraph', 'sdk_inclusion': 'not_applicable: fixture',
                'consumer_verification': 'passed: fixture', 'remaining': []}
        if with_doc: data['sections'] = {str(doc): self.E_SELECTOR}
        return self.call('submit', '--issue', issue, '--actor', 'dev:a', '--token', token,
                         '--input', self.payload(data))

    def frozen_section(self, doc, content):
        return {'selector': self.E_SELECTOR, 'sha256': hashlib.sha256(content.encode()).hexdigest(), 'content': content}

    def test_declared_section_passes_when_other_sections_change(self):
        for in_scope, in_evidence in ((True, False), (False, True), (True, True)):
            with self.subTest(in_scope=in_scope, in_evidence=in_evidence):
                doc = self.shared_document()
                issue = self.create()['issue']
                token = self.claim(issue, 'dev:a', [str(doc)] if in_scope else [str(self.base/'renderer.c')])['token']
                passed = self.section_attempt(issue, token, doc, evidence=in_evidence)
                frozen = self.show(issue)['workflow_events'][-1]['payload']
                sources = {e['path']: e for e in frozen['source_snapshot']}
                proofs = {e['path']: e for e in frozen['evidence_snapshot']}
                self.assertEqual(str(doc) in sources, in_scope)
                if in_scope:
                    self.assertEqual(sources[str(doc)]['section'], self.frozen_section(doc, self.E_SECTION))
                    self.assertNotIn('sha256', sources[str(doc)])
                self.assertEqual(str(doc) in proofs, in_evidence)
                if in_evidence:
                    self.assertEqual(proofs[str(doc)]['section'], self.frozen_section(doc, self.E_SECTION))
                    self.assertEqual(proofs[str(doc)]['sha256'], hashlib.sha256(doc.read_bytes()).hexdigest())
                    self.assertEqual(proofs[str(doc)]['archive'], str(self.hub/'workflow-evidence'/hashlib.sha256(doc.read_bytes()).hexdigest()))
                self.move_others_forward(doc, 1)
                submission = self.section_submit(issue, token, passed['attempt'], doc, with_doc=in_evidence)
                self.move_others_forward(doc, 2)
                self.review(issue, submission['submission'])
                self.assertEqual(self.show(issue)['workflow']['state'], 'completed')
                # The paragraph as it was when the attempt passed stays readable.
                shown = self.show(issue)
                recorded = [e for e in shown['workflow_events'] if e['action'] == 'attempt'][-1]['payload']
                self.assertEqual(recorded['source_snapshot'][0].get('section', {}).get('content') if in_scope
                                 else recorded['evidence_snapshot'][1]['section']['content'], self.E_SECTION)

    def test_declared_section_rejects_its_own_edit_removal_and_ambiguity(self):
        doc = self.shared_document()
        issue = self.create()['issue']
        token = self.claim(issue, 'dev:a', [str(doc)])['token']
        first = self.section_attempt(issue, token, doc, evidence=False)
        # Editing the declared paragraph itself invalidates the passed attempt.
        doc.write_text(doc.read_text().replace('E 段原文第二行。', 'E 段被本线改了。'))
        self.assertIn('source changed since successful attempt',
                      self.submit_attempt(issue, token, first['attempt'], ok=False))
        self.assertEqual(self.show(issue)['workflow']['state'], 'claimed')
        # Restored and passed again, it can be submitted; the same edit afterwards stops the review.
        self.move_others_forward(doc, 1)
        second = self.section_attempt(issue, token, doc, evidence=False)
        submission = self.section_submit(issue, token, second['attempt'], doc, with_doc=False)
        doc.write_text(doc.read_text().replace('E 段原文第二行。', 'E 段在提交后被改。'))
        self.assertIn('source changed since submission', self.review(issue, submission['submission'], ok=False))
        self.assertEqual(self.show(issue)['workflow']['state'], 'pending_review')
        # Removing the paragraph is a change, not a pass.
        self.move_others_forward(doc, 2)
        self.review(issue, submission['submission'])
        self.call('reopen', '--issue', issue, '--actor', 'review:b', '--input', self.payload({
            'reason': 'check a removed paragraph', 'identity': {'source': 'test-source-1'},
            'evidence': [str(self.evidence)]}))
        token = self.claim(issue, 'dev:a', [str(doc)])['token']
        third = self.section_attempt(issue, token, doc, evidence=False)
        doc.write_text(doc.read_text().replace(self.E_SECTION+'\n\n', ''))
        self.assertIn('section not found', self.submit_attempt(issue, token, third['attempt'], ok=False))
        self.assertEqual(self.show(issue)['workflow']['state'], 'claimed')
        # A selector naming two headings is refused when declared, and again when it
        # becomes ambiguous after a unique declaration already passed.
        self.move_others_forward(doc, 3)
        duplicate = doc.read_text().replace('### H · HarmonyOS', '### E · macOS\n\n重复的 E 标题。\n\n### H · HarmonyOS')
        doc.write_text(duplicate)
        self.assertIn('ambiguous section', self.section_attempt(issue, token, doc, evidence=False, ok=False))
        self.move_others_forward(doc, 4)
        fourth = self.section_attempt(issue, token, doc, evidence=False)
        doc.write_text(doc.read_text().replace('### H · HarmonyOS', '### E · macOS\n\n重复的 E 标题。\n\n### H · HarmonyOS'))
        self.assertIn('ambiguous section', self.submit_attempt(issue, token, fourth['attempt'], ok=False))

    def test_section_declarations_are_explicit_anchor_or_heading_selectors(self):
        doc=self.shared_document()
        issue=self.create()['issue']
        token=self.claim(issue,'dev:a',[str(doc)])['token']
        # Malformed selectors and a path nothing would verify are refused.
        for bad in ({'headings': []}, {'anchor': ''}, {'anchor': 3}, {'title': 'E · macOS'}, 'E · macOS',
                    {**self.E_SELECTOR, 'anchor': 'linux-current'}):
            with self.subTest(selector=bad):
                self.assertIn('sections must map an absolute file path to',
                              self.section_attempt(issue, token, doc, evidence=False, selector=bad, ok=False))
        elsewhere = self.base/'elsewhere.md'; elsewhere.write_text(self.STATE_DOC)
        stray = self.call('attempt', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
            'hypothesis': 'stray', 'change': 'none', 'kind': 'verification', 'result': 'passed',
            'identity': {'source': 'test-source-1'}, 'evidence': [str(self.evidence)],
            'sections': {str(elsewhere): self.E_SELECTOR}}), ok=False)
        self.assertIn('sections may only declare files listed as evidence or inside the claimed write set', stray)
        # An anchor covers the heading that directly follows it.
        anchored = self.section_attempt(issue, token, doc, evidence=False, selector={'anchor': 'linux-current'})
        frozen = self.show(issue)['workflow_events'][-1]['payload']['source_snapshot'][0]['section']
        self.assertEqual((frozen['selector'], frozen['content']),
                         ({'anchor': 'linux-current'}, '<a id="linux-current"></a>\n### L · Linux\n\nL 段。'))
        # A submission declares sections for its own evidence only; the write set keeps
        # the selectors the passed attempt froze.
        delivery = {'attempt': anchored['attempt'], 'summary': 'the declared paragraph', 'identity': {'source': 'test-source-1'},
                    'evidence': [str(self.evidence)], 'source_fix': 'fixed: declared paragraph',
                    'sdk_inclusion': 'not_applicable: fixture', 'consumer_verification': 'passed: fixture', 'remaining': []}
        misplaced = self.call('submit', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input',
                              self.payload({**delivery, 'sections': {str(doc): self.E_SELECTOR}}), ok=False)
        self.assertIn('sections may only declare files listed as evidence', misplaced)
        doc.write_text('> 别的执行线在前面加的一行。\n\n' + doc.read_text().replace(
            'E 段原文第二行。', 'E 段被别人改了。').replace('H 段。', 'H 段被别人改了。'))
        self.section_submit(issue, token, anchored['attempt'], doc, with_doc=False)
        self.assertEqual(self.show(issue)['workflow']['state'], 'pending_review')
        # Evidence only: a section declared there is re-read by the same rule before a
        # submission and again before an approval.
        third = self.create()['issue']; third_token = self.claim(third, 'dev:a')['token']
        anchored_evidence = {'anchor': 'linux-current'}
        proof = self.call('attempt', '--issue', third, '--actor', 'dev:a', '--token', third_token, '--input', self.payload({
            'hypothesis': 'evidence section', 'change': 'none', 'kind': 'verification', 'result': 'passed',
            'identity': {'source': 'test-source-1'}, 'evidence': [str(self.evidence), str(doc)],
            'sections': {str(doc): anchored_evidence}}))
        delivery = {'attempt': proof['attempt'], 'summary': 'evidence section', 'identity': {'source': 'test-source-1'},
                    'evidence': [str(self.evidence), str(doc)], 'sections': {str(doc): anchored_evidence},
                    'source_fix': 'fixed: declared paragraph', 'sdk_inclusion': 'not_applicable: fixture',
                    'consumer_verification': 'passed: fixture', 'remaining': []}
        doc.write_text(doc.read_text().replace('L 段。', 'L 段在提交前被改。'))
        refused = self.call('submit', '--issue', third, '--actor', 'dev:a', '--token', third_token,
                            '--input', self.payload(delivery), ok=False)
        self.assertIn('declared section of the submission evidence changed', refused)
        self.assertEqual(self.show(third)['workflow']['state'], 'claimed')
        doc.write_text(doc.read_text().replace('L 段在提交前被改。', 'L 段。'))
        submission = self.call('submit', '--issue', third, '--actor', 'dev:a', '--token', third_token,
                               '--input', self.payload(delivery))
        doc.write_text(doc.read_text().replace('L 段。', 'L 段在复核前被改。'))
        self.assertIn('declared section of the submission evidence changed',
                      self.review(third, submission['submission'], ok=False))
        doc.write_text(doc.read_text().replace('L 段在复核前被改。', 'L 段。'))
        self.review(third, submission['submission'])
        self.assertEqual(self.show(third)['workflow']['state'], 'completed')
        # No declaration, no relaxation: a Markdown file in evidence is still frozen whole.
        other = self.create()['issue']
        other_token = self.claim(other, 'dev:a')['token']
        whole = self.call('attempt', '--issue', other, '--actor', 'dev:a', '--token', other_token, '--input', self.payload({
            'hypothesis': 'whole file', 'change': 'none', 'kind': 'verification', 'result': 'passed',
            'identity': {'source': 'test-source-1'}, 'evidence': [str(self.evidence), str(doc)]}))
        self.move_others_forward(doc, 2)
        self.assertIn('submission evidence changed or missing',
                      self.submit_attempt(other, other_token, whole['attempt'], ok=False))

    # ---- A source retired after its scan was published ----

    def test_completion_lands_after_a_related_source_is_retired_once_its_scan_was_published(self):
        for action in ('submit', 'review'):
            with self.subTest(action=action):
                issue, command, roots = self.closing_action(action, tag=f'published-{action}')
                # Active and missing again: a fresh process still refuses to complete.
                self.assertEqual(self.call('restore-root', *roots)['state'], 'active')
                self.assertIn('related legacy intake incomplete', self.call(*command, ok=False))
                settled = 'pending_review' if action == 'review' else 'claimed'
                with self.paused_cli('intake', *command) as writer:
                    self.assertEqual(self.call('retire-root', *roots)['state'], 'retired')
                    between = self.call('report', '--json')
                    seen = self.show(issue)['workflow']['state']
                self.assertEqual((between['status'], between['errors'], seen), ('complete', [], settled))
                # The first command decides on the sources as they are now; no retry is needed.
                self.assertEqual(writer.returncode, 0, writer.out+writer.err)
                final = 'completed' if action == 'review' else 'pending_review'
                self.assertEqual(json.loads(writer.out)['state'], final)
                self.assertEqual(self.show(issue)['workflow']['state'], final)

    # ---- Section snapshots keep the real body, the real bytes, and stay where they belong ----

    STATUS_SECTION = {'headings': ['Status', 'macOS']}

    def status_attempt(self, issue, token, doc, selector=None, ok=True):
        """A passed attempt whose write set is `doc` and which also lists it as evidence."""
        return self.call('attempt', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
            'kind': 'verification', 'result': 'passed', 'hypothesis': 'verify the macOS status text',
            'change': 'acceptance fixture', 'identity': {'build': 'same'},
            'evidence': [str(self.evidence), str(doc)], 'sections': {str(doc): selector or self.STATUS_SECTION}}), ok=ok)

    def status_submit(self, issue, token, attempt, doc, ok=True):
        return self.call('submit', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
            'attempt': attempt['attempt'], 'summary': 'verify the macOS status text', 'identity': {'build': 'same'},
            'evidence': [str(self.evidence), str(doc)], 'sections': {str(doc): self.STATUS_SECTION},
            'source_fix': 'fixture', 'sdk_inclusion': 'fixture', 'consumer_verification': 'fixture', 'remaining': []}), ok=ok)

    def section_ticket(self, doc):
        issue = self.create()['issue']
        token = self.claim(issue, 'dev:a', [str(doc)])['token']
        return issue, token, self.status_attempt(issue, token, doc)

    def frozen_sections(self, issue, attempt):
        """The write-set entry and the evidence entry of one passed attempt."""
        event = next(e for e in self.show(issue)['workflow_events'] if e['id'] == attempt['attempt'])
        return event['payload']['source_snapshot'][0], event['payload']['evidence_snapshot'][1]

    def fenced_document(self, indent, fence=b'`'*3, info=b'text'):
        pad = b' '*indent
        return (b'# Status\n\n## macOS\nNotes\n\n'+pad+fence+info+b'\n'+pad+b'## literal example heading\n'
                +pad+b'# another example\n'+pad+b'<a id="not-an-anchor"></a>\n'+pad+fence+b'\n\nstatus: VERIFIED\n\n## Windows\nOther team\n')

    def assert_status_edit_rejected_after_block(self, name, original):
        expected = original[original.index(b'## macOS'):original.index(b'## Windows')].rstrip(b'\r\n').decode()
        for phase in ('submit', 'review'):
            with self.subTest(case=name, phase=phase):
                doc = self.base/f'STATUS-{name}-{phase}.md'; doc.write_bytes(original)
                issue, token, attempt = self.section_ticket(doc)
                source, proof = self.frozen_sections(issue, attempt)
                self.assertEqual(source['section']['content'], expected)
                self.assertIn('status: VERIFIED', source['section']['content'])
                self.assertEqual(proof['section'], source['section'])
                self.assertEqual(Path(proof['archive']).read_bytes(), original)
                edited = original.replace(b'status: VERIFIED', b'status: PENDING')
                if phase == 'submit':
                    doc.write_bytes(edited)
                    self.assertIn('source changed since successful attempt',
                                  self.status_submit(issue, token, attempt, doc, ok=False))
                    self.assertEqual(self.show(issue)['workflow']['state'], 'claimed')
                else:
                    submission = self.status_submit(issue, token, attempt, doc)
                    doc.write_bytes(edited)
                    self.assertIn('declared section of the submission evidence changed',
                                  self.review(issue, submission['submission'], ok=False))
                    self.assertEqual(self.show(issue)['workflow']['state'], 'pending_review')
        doc = self.base/f'STATUS-{name}-neighbour.md'; doc.write_bytes(original)
        issue, token, attempt = self.section_ticket(doc)
        doc.write_bytes(original.replace(b'Other team', b'affirmed by other team'))
        submission = self.status_submit(issue, token, attempt, doc)
        self.review(issue, submission['submission'])
        self.assertEqual(self.show(issue)['workflow']['state'], 'completed')

    def test_section_keeps_status_after_a_list_item_fence(self):
        original = (b'# Status\n\n## macOS\nVerification notes\n\n- ```text\n  ## literal example heading\n  ```\n\n'
                    b'status: VERIFIED\n\n## Windows\nOther team\n')
        self.assert_status_edit_rejected_after_block('list-item-fence', original)

    def test_list_fence_closer_separates_two_reviewable_sections(self):
        doc = self.base/'STATUS.md'
        mac = '## macOS\n\n- ```text\n  ## example heading\n    ```\n\nstatus: VERIFIED'
        windows = '## Windows\nfirst check'
        page = '# Status\n\n' + mac + '\n\n' + windows + '\n'
        doc.write_text(page)
        issue, token, attempt = self.section_ticket(doc)
        source, proof = self.frozen_sections(issue, attempt)
        self.assertEqual(source['section']['content'], mac)
        self.assertEqual(source['section'], proof['section'])

        win_attempt = self.status_attempt(issue, token, doc, selector={'headings': ['Status', 'Windows']})
        win_source, win_proof = self.frozen_sections(issue, win_attempt)
        self.assertEqual(win_source['section']['content'], windows)
        self.assertEqual(win_source['section'], win_proof['section'])

        doc.write_text(page.replace('VERIFIED', 'PENDING'))
        self.assertIn('source changed', self.status_submit(issue, token, attempt, doc, ok=False))
        doc.write_text(page.replace('first check', 'second check'))
        submission = self.status_submit(issue, token, attempt, doc)['submission']
        doc.write_text(page.replace('VERIFIED', 'PENDING'))
        self.assertIn('evidence changed', self.review(issue, submission, ok=False))
        doc.write_text(page.replace('first check', 'third check'))
        self.assertEqual(self.review(issue, submission)['state'], 'completed')

    def test_fence_end_uses_its_containers_columns(self):
        blocks = {
            'ordered-marker': '10. ~~~text\n    # example\n       ~~~~',
            'tab-padded-marker': '-\t~~~text\n\t## example\n\t  ~~~',
            'end-of-item': '- ~~~text\n  example without an explicit closer',
            'overindented-inside-item': '- ```text\n      ```\n  ## example\n  ```',
            'overindented-at-top-level': '```text\n    ```\n## example\n```',
        }
        for name, block in blocks.items():
            with self.subTest(name=name):
                mac = '## macOS\n\n' + block
                doc = self.base/f'STATUS-{name}.md'
                doc.write_text('# Status\n\n' + mac + '\n\n## Windows\nnext section\n')
                issue, _, attempt = self.section_ticket(doc)
                source, proof = self.frozen_sections(issue, attempt)
                self.assertEqual(source['section']['content'], mac)
                self.assertEqual(proof['section'], source['section'])

    def test_section_keeps_status_after_html_with_gt_in_a_quoted_attribute(self):
        original = (b'# Status\n\n## macOS\nVerification notes\n\n<status-note title="duration > threshold">\n'
                    b'## literal example heading\n</status-note>\n\nstatus: VERIFIED\n\n## Windows\nOther team\n')
        self.assert_status_edit_rejected_after_block('html-quoted-attribute', original)

    def test_section_keeps_the_text_after_an_indented_code_fence(self):
        for indent in range(4):
            with self.subTest(indent=indent):
                doc = self.base/f'STATUS-{indent}.md'; original = self.fenced_document(indent)
                doc.write_bytes(original)
                issue, token, attempt = self.section_ticket(doc)
                source, proof = self.frozen_sections(issue, attempt)
                pad = ' '*indent
                body = ('## macOS\nNotes\n\n'+pad+'```text\n'+pad+'## literal example heading\n'+pad+'# another example\n'
                        +pad+'<a id="not-an-anchor"></a>\n'+pad+'```\n\nstatus: VERIFIED')
                self.assertEqual((source['section']['selector'], source['section']['content']),
                                 (self.STATUS_SECTION, body))
                self.assertEqual(source['section']['sha256'], hashlib.sha256(body.encode()).hexdigest())
                self.assertEqual(proof['section'], source['section'])
                self.assertEqual(proof['sha256'], hashlib.sha256(original).hexdigest())
                # An anchor inside the example is not structure either.
                self.assertIn('section not found', self.status_attempt(issue, token, doc, {'anchor': 'not-an-anchor'}, ok=False))
                edited = original.replace(b'status: VERIFIED', b'status: PENDING')
                doc.write_bytes(edited)
                self.assertIn('source changed since successful attempt', self.status_submit(issue, token, attempt, doc, ok=False))
                self.assertEqual(self.show(issue)['workflow']['state'], 'claimed')
                # The example itself belongs to the section as much as the status line does.
                doc.write_bytes(original)
                attempt = self.status_attempt(issue, token, doc)
                doc.write_bytes(original.replace(b'## literal example heading', b'## edited example heading'))
                self.assertIn('source changed since successful attempt', self.status_submit(issue, token, attempt, doc, ok=False))
                doc.write_bytes(original)
                attempt = self.status_attempt(issue, token, doc)
                submission = self.status_submit(issue, token, attempt, doc)
                doc.write_bytes(edited)
                # The document is evidence too, and the evidence is re-read before the write set.
                self.assertIn('declared section of the submission evidence changed',
                              self.review(issue, submission['submission'], ok=False))
                self.assertEqual(self.show(issue)['workflow']['state'], 'pending_review')
                doc.write_bytes(original)
                self.review(issue, submission['submission'])
                self.assertEqual(self.show(issue)['workflow']['state'], 'completed')
        # Another team's section and lines added above leave the declared section alone.
        doc = self.base/'STATUS-neighbour.md'; original = self.fenced_document(2)
        doc.write_bytes(original)
        issue, token, attempt = self.section_ticket(doc)
        doc.write_bytes(b'> Added by another team.\n\n'+original.replace(b'Other team', b'affirmed by other team'))
        submission = self.status_submit(issue, token, attempt, doc)
        doc.write_bytes(doc.read_bytes().replace(b'affirmed by other team', b'affirmed twice'))
        self.review(issue, submission['submission'])
        self.assertEqual(self.show(issue)['workflow']['state'], 'completed')

    def test_section_keeps_the_text_after_an_html_block(self):
        doc = self.base/'STATUS-html.md'
        original = (b'# Status\n\n## macOS\nNotes\n\n<div class="note">\n## literal example heading\n</div>\nstatus: VERIFIED\n\n'
                    b'## Windows\nOther team\n')
        doc.write_bytes(original)
        issue, token, attempt = self.section_ticket(doc)
        source, proof = self.frozen_sections(issue, attempt)
        body = '## macOS\nNotes\n\n<div class="note">\n## literal example heading\n</div>\nstatus: VERIFIED'
        self.assertEqual((source['section']['content'], proof['section']['content']), (body, body))
        self.assertIn('status: VERIFIED', self.show(issue)['workflow_events'][-1]['payload']['source_snapshot'][0]['section']['content'])
        submission = self.status_submit(issue, token, attempt, doc)
        doc.write_bytes(original.replace(b'status: VERIFIED', b'status: PENDING'))
        self.assertIn('declared section of the submission evidence changed', self.review(issue, submission['submission'], ok=False))
        self.assertEqual(self.show(issue)['workflow']['state'], 'pending_review')
        # The other team's part of the file is outside the declared section.
        doc.write_bytes(original.replace(b'Other team', b'affirmed by other team'))
        self.review(issue, submission['submission'])
        self.assertEqual(self.show(issue)['workflow']['state'], 'completed')

    def test_declared_section_keeps_the_bytes_on_disk_for_lf_crlf_and_mixed_files(self):
        # (file, bytes on disk, line break inside the section, its replacement, line break of the other team, its replacement)
        documents = (
            ('LF', b'# Status\n\n## macOS\nstatus: VERIFIED\nsecond line\n\n## Windows\nOther team\n',
             b'VERIFIED\nsecond', b'VERIFIED\r\nsecond', b'Other team\n', b'Other team\r\n'),
            ('CRLF', b'# Status\r\n\r\n## macOS\r\nstatus: VERIFIED\r\nsecond line\r\n\r\n## Windows\r\nOther team\r\n',
             b'VERIFIED\r\nsecond', b'VERIFIED\nsecond', b'Other team\r\n', b'Other team\n'),
            ('mixed', b'# Status\r\n\n## macOS\r\nstatus: VERIFIED\nsecond line\r\n\n## Windows\nOther team\r\n',
             b'VERIFIED\nsecond', b'VERIFIED\r\nsecond', b'Other team\r\n', b'Other team\n'),
            ('BOM+CRLF', b'\xef\xbb\xbf# Status\r\n\r\n## macOS\r\nstatus: VERIFIED\r\nsecond line\r\n\r\n## Windows\r\nOther team\r\n',
             b'VERIFIED\r\nsecond', b'VERIFIED\nsecond', b'Other team\r\n', b'Other team\n'))
        for name, original, inside, other_inside, neighbour, other_neighbour in documents:
            with self.subTest(file=name):
                doc = self.base/f'status-{name}.md'; doc.write_bytes(original)
                # The section as it lies on the disk: from its heading to the last text line before the next one.
                raw = original[original.index(b'## macOS'):original.index(b'## Windows')].rstrip(b'\r\n')
                issue, token, attempt = self.section_ticket(doc)
                source, proof = self.frozen_sections(issue, attempt)
                self.assertEqual(source['section']['content'].encode('utf-8'), raw)
                self.assertEqual(b'\r\n' in raw, name != 'LF')
                self.assertEqual(source['section']['sha256'], hashlib.sha256(raw).hexdigest())
                self.assertEqual(proof['section'], source['section'])
                self.assertEqual(proof['sha256'], hashlib.sha256(original).hexdigest())
                self.assertEqual(Path(proof['archive']).read_bytes(), original)   # the whole original stays readable
                submission = self.status_submit(issue, token, attempt, doc)
                # One line break inside the section: not the bytes that passed.
                doc.write_bytes(original.replace(inside, other_inside))
                self.assertNotEqual(doc.read_bytes(), original)
                # The evidence copy is re-read first; either way the change is refused.
                self.assertIn('declared section of the submission evidence changed',
                              self.review(issue, submission['submission'], ok=False))
                self.assertEqual(self.show(issue)['workflow']['state'], 'pending_review')
                # A line break in another team's section is their business.
                doc.write_bytes(original.replace(neighbour, other_neighbour))
                self.assertNotEqual(doc.read_bytes(), original)
                self.review(issue, submission['submission'])
                self.assertEqual(self.show(issue)['workflow']['state'], 'completed')
        # The same single line break between attempt and submission is refused as well.
        doc = self.base/'status-submit-phase.md'; original = documents[0][1]
        doc.write_bytes(original)
        issue, token, attempt = self.section_ticket(doc)
        doc.write_bytes(original.replace(b'VERIFIED\nsecond', b'VERIFIED\r\nsecond'))
        self.assertIn('source changed since successful attempt', self.status_submit(issue, token, attempt, doc, ok=False))

    def test_sections_are_refused_for_files_that_are_not_markdown_documents(self):
        log = b'# Status\n## macOS\nstatus: VERIFIED\n## Tests\ncounts: 13 passed\n'
        updated = log.replace(b'counts: 13 passed', b'counts: 12 passed')
        for name in ('build.log', 'notes.txt', 'renderer.cj', 'capture.png'):
            with self.subTest(file=name):
                path = self.base/name; path.write_bytes(log)
                issue = self.create()['issue']; token = self.claim(issue, 'dev:a', [str(path)])['token']
                denied = self.call('attempt', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
                    'kind': 'verification', 'result': 'passed', 'hypothesis': 'verify the macOS status text',
                    'change': 'acceptance fixture', 'identity': {'build': 'same'},
                    'evidence': [str(self.evidence), str(path)], 'sections': {str(path): self.STATUS_SECTION}}), ok=False)
                self.assertIn('sections apply only to shared Markdown state documents', denied)
                self.assertIn('whole-file', denied)
                self.assertEqual([e['action'] for e in self.show(issue)['workflow_events']], ['claim'])
        # Without a declaration the same log keeps its whole-file guarantee.
        path = self.base/'build-undeclared.log'; path.write_bytes(log)
        issue = self.create()['issue']; token = self.claim(issue, 'dev:a', [str(path)])['token']
        attempt = self.call('attempt', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
            'kind': 'verification', 'result': 'passed', 'hypothesis': 'verify the whole log', 'change': 'acceptance fixture',
            'identity': {'build': 'same'}, 'evidence': [str(self.evidence), str(path)]}))
        submission = self.call(
            'submit', '--issue', issue, '--actor', 'dev:a', '--token', token, '--input', self.payload({
                'attempt': attempt['attempt'], 'summary': 'verify the whole log', 'identity': {'build': 'same'},
                'evidence': [str(self.evidence), str(path)], 'source_fix': 'fixture', 'sdk_inclusion': 'fixture',
                'consumer_verification': 'fixture', 'remaining': []}))
        path.write_bytes(updated)
        self.assertIn('submission evidence changed or missing', self.review(issue, submission['submission'], ok=False))
        # Markdown documents, by either spelling, keep headings and anchors.
        for name in ('STATUS.markdown', 'NOTES.MD'):
            with self.subTest(file=name):
                doc = self.base/name
                doc.write_bytes(b'# Status\n<a id="current"></a>\n## macOS\nstatus: VERIFIED\n')
                issue = self.create()['issue']; token = self.claim(issue, 'dev:a', [str(doc)])['token']
                anchored = self.status_attempt(issue, token, doc, {'anchor': 'current'})
                frozen = self.frozen_sections(issue, anchored)[0]['section']
                self.assertEqual((frozen['selector'], frozen['content']), ({'anchor': 'current'}, '<a id="current"></a>\n## macOS\nstatus: VERIFIED'))

    # ---- Executable input templates against the real parsers ----

    def test_workflow_templates_run_one_isolated_ticket_from_the_installed_entry(self):
        installed = Path.home()/'.agents/skills/cjgui-app-dev/scripts/feedback.py'
        entry = installed if installed.is_file() and installed.resolve() == CLI.resolve() else CLI
        def run(*args, ok=True):
            p = subprocess.run([sys.executable, '-B', str(entry), *map(str, args)],
                               capture_output=True, text=True, env=self.env)
            if ok:
                self.assertEqual(p.returncode, 0, p.stderr); return json.loads(p.stdout)
            self.assertNotEqual(p.returncode, 0, p.stdout); return p.stderr
        self.assertEqual(run('template'), self.call('template'))   # the observation template is unchanged
        expected = {'claim': {'scope', 'acceptance'}, 'amend-scope': {'scope', 'reason', 'expected_generation'},
                    'attempt': {'hypothesis', 'change', 'kind', 'result', 'identity', 'evidence'},
                    'submit': {'attempt', 'summary', 'identity', 'evidence', 'source_fix', 'sdk_inclusion',
                               'consumer_verification', 'remaining'},
                    'review': {'submission', 'decision', 'reason', 'evidence'},
                    'progress': {'summary', 'evidence', 'substantive'}, 'hold': {'kind', 'reason'},
                    'guide': {'decision', 'reason', 'plan', 'evidence'}}
        for kind, fields in expected.items(): self.assertEqual(set(run('template', kind)), fields)
        self.assertIn('unknown template', run('template', 'nope', ok=False))
        observation = run('template')
        observation.update(goal='速查卡模板走通', expected='模板与解析器一致', actual='隔离工单完成',
                           evidence=[str(self.evidence)])
        issue = run('create', '--app', self.app, '--input', self.payload(observation))['issue']
        actor = 'dev:templates'
        scope = [str(self.base/'renderer.c')]
        # A template whose placeholders were not replaced is refused by the real parser.
        self.assertIn('absolute file/directory paths',
                      run('claim', '--issue', issue, '--actor', actor, '--input', self.payload(run('template', 'claim')), ok=False))
        claim = run('template', 'claim'); claim['scope'] = scope
        owned = run('claim', '--issue', issue, '--actor', actor, '--input', self.payload(claim))
        token = owned['token']
        progress = run('template', 'progress'); progress['evidence'] = [str(self.evidence)]
        run('progress', '--issue', issue, '--actor', actor, '--token', token, '--input', self.payload(progress))
        run('hold', '--issue', issue, '--actor', actor, '--token', token, '--input', self.payload(run('template', 'hold')))
        self.assertEqual(self.show(issue)['workflow']['state'], 'needs_guidance')
        guide = run('template', 'guide'); guide['evidence'] = [str(self.evidence)]
        self.assertIn('independent thread/user identity',
                      run('guide', '--issue', issue, '--actor', actor, '--input', self.payload(guide), ok=False))
        run('guide', '--issue', issue, '--actor', 'review:templates', '--input', self.payload(guide))
        claim['scope'] = scope
        owned = run('claim', '--issue', issue, '--actor', actor, '--input', self.payload(claim))
        token, generation = owned['token'], owned['generation']
        self.assertEqual(generation, 2)
        self.assertIn('absolute file/directory paths', run(
            'amend-scope', '--issue', issue, '--actor', actor, '--token', token,
            '--input', self.payload(run('template', 'amend-scope')), ok=False))
        amend = run('template', 'amend-scope'); amend.update(scope=[str(self.base/'window.c')], expected_generation=generation)
        moved = run('amend-scope', '--issue', issue, '--actor', actor, '--token', token, '--input', self.payload(amend))
        self.assertEqual((moved['generation'], moved['scope']), (generation+1, [str(self.base/'window.c')]))
        self.assertIn('evidence missing', run(
            'attempt', '--issue', issue, '--actor', actor, '--token', token,
            '--input', self.payload(run('template', 'attempt')), ok=False))
        attempt = run('template', 'attempt'); attempt['evidence'] = [str(self.evidence)]
        passed = run('attempt', '--issue', issue, '--actor', actor, '--token', token, '--input', self.payload(attempt))
        delivery = run('template', 'submit'); delivery['evidence'] = [str(self.evidence)]
        self.assertIn("this claim generation's repair/verification attempt", run(
            'submit', '--issue', issue, '--actor', actor, '--token', token, '--input', self.payload(delivery), ok=False))
        delivery['attempt'] = passed['attempt']
        submitted = run('submit', '--issue', issue, '--actor', actor, '--token', token, '--input', self.payload(delivery))
        self.assertIn('stale_submission', run(
            'review', '--issue', issue, '--actor', 'review:templates', '--input', self.payload(run('template', 'review')), ok=False))
        verdict = run('template', 'review'); verdict.update(submission=submitted['submission'], evidence=[str(self.evidence)])
        self.assertIn('independent_review_required', run(
            'review', '--issue', issue, '--actor', actor, '--input', self.payload(verdict), ok=False))
        self.assertEqual(self.show(issue)['workflow']['state'], 'pending_review')
        run('review', '--issue', issue, '--actor', 'review:templates', '--input', self.payload(verdict))
        self.assertEqual(self.show(issue)['workflow']['state'], 'completed')


if __name__ == '__main__': unittest.main()

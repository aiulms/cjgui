"""Local-only project registry, immutable observations, and transactional workflow.

SQLite owns coordination state; UUID observation files remain the evidence truth.
No daemon, network, process termination, or execution of recorded instructions.
"""
import argparse
from contextlib import contextmanager
import datetime as dt
import json
import math
import os
from pathlib import Path
import re
import shutil
import sqlite3
import sys
import time
import uuid

PROJECT = re.compile(r'^[a-z0-9][a-z0-9_-]{0,63}$')
SCHEMA = '''
CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS projects(id TEXT PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS app_paths(path TEXT PRIMARY KEY, project TEXT NOT NULL REFERENCES projects(id));
CREATE TABLE IF NOT EXISTS roots(path TEXT PRIMARY KEY, project TEXT NOT NULL REFERENCES projects(id));
CREATE TABLE IF NOT EXISTS issues(id TEXT PRIMARY KEY, project TEXT NOT NULL REFERENCES projects(id));
CREATE TABLE IF NOT EXISTS origins(issue TEXT NOT NULL REFERENCES issues(id), kind TEXT NOT NULL,
  path TEXT NOT NULL, first_seen REAL NOT NULL, PRIMARY KEY(issue,kind,path));
CREATE TABLE IF NOT EXISTS workflows(issue TEXT PRIMARY KEY REFERENCES issues(id), data TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS workflow_events(seq INTEGER PRIMARY KEY AUTOINCREMENT,
  id TEXT UNIQUE NOT NULL, issue TEXT NOT NULL REFERENCES issues(id), actor TEXT NOT NULL,
  action TEXT NOT NULL, at REAL NOT NULL, payload TEXT NOT NULL, checksum TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS links(source TEXT NOT NULL REFERENCES issues(id),
  target TEXT NOT NULL REFERENCES issues(id), relation TEXT NOT NULL, reason TEXT NOT NULL,
  actor TEXT NOT NULL, at REAL NOT NULL, PRIMARY KEY(source,target,relation));
CREATE UNIQUE INDEX IF NOT EXISTS one_fix_owner ON links(source) WHERE relation='same_fix';
'''


def required(data, name, kind=str):
    value = data.get(name)
    if not isinstance(value, kind) or not value:
        raise ValueError(f'{name} must be a nonempty {kind.__name__}')
    if kind is str and not value.strip(): raise ValueError(f'{name} must not be blank')
    return value


class Hub:
    def __init__(self, backend, path=None):
        self.b = backend
        requested = Path(path or os.environ.get('CJGUI_FEEDBACK_HOME', Path.home()/'.cjgui/feedback')).expanduser()
        if requested.is_symlink(): raise ValueError('hub root must not be a symlink')
        self.path = requested.resolve()
        self.path.mkdir(parents=True, exist_ok=True, mode=0o700)
        for name in ('projects', 'workflow-evidence', 'hub.sqlite3'):
            if (self.path/name).is_symlink(): raise ValueError(f'unsafe hub path: {name}')
        (self.path/'projects').mkdir(exist_ok=True, mode=0o700)
        (self.path/'workflow-evidence').mkdir(exist_ok=True, mode=0o700)
        self.db = sqlite3.connect(self.path/'hub.sqlite3', timeout=15, isolation_level=None)
        self.db.row_factory = sqlite3.Row
        self.db.execute('PRAGMA foreign_keys=ON')
        self.db.execute('PRAGMA synchronous=FULL')
        self.db.executescript(SCHEMA)
        self.db.execute("INSERT OR IGNORE INTO settings VALUES('schema','2')")
        if self.setting('schema') not in (1,2): raise ValueError('unsupported hub schema; use matching skill')
        # Bootstrap/upgrade may have created an empty v1 coordinator before the
        # audit checksums existed. Preserve observation files and registry rows.
        with self.transaction():
            columns={r['name'] for r in self.db.execute('PRAGMA table_info(workflow_events)')}
            if 'checksum' not in columns:
                if self.db.execute('SELECT COUNT(*) FROM workflow_events').fetchone()[0]:
                    raise ValueError('unchecksummed legacy workflow history requires explicit review; not silently certified')
                self.db.execute("ALTER TABLE workflow_events ADD COLUMN checksum TEXT NOT NULL DEFAULT ''")
            self.db.execute("UPDATE settings SET value='2' WHERE key='schema'")
        os.chmod(self.path/'hub.sqlite3',0o600)

    def close(self): self.db.close()

    @contextmanager
    def transaction(self):
        self.db.execute('BEGIN IMMEDIATE')
        try:
            yield
            self.db.execute('COMMIT')
        except BaseException:
            self.db.execute('ROLLBACK')
            raise

    def setting(self,key,default=None):
        row=self.db.execute('SELECT value FROM settings WHERE key=?',(key,)).fetchone()
        return json.loads(row[0]) if row else default

    def project_root(self,project):
        if not isinstance(project,str) or not PROJECT.fullmatch(project):
            raise ValueError('project ID must be 1-64 lowercase ASCII letters/digits/_/-')
        p=self.path/'projects'/project
        for q in (p,p/'issues'):
            if q.is_symlink(): raise ValueError('unsafe project directory')
        return p

    def register(self, project, app=None, name=None):
        root=self.project_root(project)
        if app is not None:
            app=Path(app).expanduser().resolve()
            if not app.is_dir(): raise ValueError('app must be an existing directory')
            prior=self.db.execute('SELECT project FROM app_paths WHERE path=?',(str(app),)).fetchone()
            if prior and prior[0]!=project: raise ValueError('app path already belongs to another project')
        self.db.execute('INSERT OR IGNORE INTO projects VALUES(?,?)',(project,name or project))
        if name: self.db.execute('UPDATE projects SET name=? WHERE id=?',(name,project))
        if app is not None: self.db.execute('INSERT OR IGNORE INTO app_paths VALUES(?,?)',(str(app),project))
        (root/'issues').mkdir(parents=True,exist_ok=True,mode=0o700)
        return {'project':project,'root':str(root),'app':str(app) if app else None}

    def project_for_app(self,app,explicit=None):
        if app is None: raise ValueError('--app is required for create')
        app=Path(app).expanduser().resolve()
        if not app.is_dir(): raise ValueError('app must be an existing directory')
        # Do not follow an old application feedback redirect; import it explicitly.
        if (app/'.cjgui').is_symlink() or (app/'.cjgui/feedback').is_symlink():
            raise ValueError('application feedback path is a symlink; resolve its provenance first')
        if explicit:
            self.register(explicit,app)
            return explicit
        candidates=[(len(r['path']),r['project']) for r in self.db.execute('SELECT * FROM app_paths')
                    if app.is_relative_to(Path(r['path']))]
        if candidates: return max(candidates)[1]
        slug=re.sub('[^a-z0-9]+','-',app.name.lower()).strip('-')[:35] or 'app'
        project=slug+'-'+self.b.digest(str(app).encode())[:12]
        self.register(project,app,app.name)
        return project

    def project_for_root(self,root):
        raw=Path(root).expanduser()
        if raw.is_symlink(): raise ValueError('feedback root must not be a symlink')
        root=raw.resolve()
        for row in self.db.execute('SELECT id FROM projects'):
            if root==self.project_root(row['id']): return row['id']
        row=self.db.execute('SELECT project FROM roots WHERE path=?',(str(root),)).fetchone()
        return row[0] if row else None

    def issue(self,issue):
        self.b.valid_id(issue)
        row=self.db.execute('SELECT project FROM issues WHERE id=?',(issue,)).fetchone()
        if not row: raise ValueError('unknown_issue; import its old root or check --hub')
        root=self.project_root(row[0])
        return row[0], self.b.issue_dir(root,issue)

    def add_issue(self,project,issue,legacy=False):
        prior=self.db.execute('SELECT project FROM issues WHERE id=?',(issue,)).fetchone()
        if prior and prior[0]!=project: raise ValueError('issue ID already belongs to another project')
        self.db.execute('INSERT OR IGNORE INTO issues VALUES(?,?)',(issue,project))
        state={'state':'unclaimed','generation':0,'owner':None,'token':None,
               'last_activity':None,'last_progress':None,'scope':[],'acceptance':None,
               'submission':None,'failure_reviewed_through':0,'legacy_status_unreviewed':legacy}
        self.db.execute('INSERT OR IGNORE INTO workflows VALUES(?,?)',(issue,json.dumps(state)))

    def canonical(self,issue):
        self.issue(issue)
        seen=set()
        while True:
            if issue in seen: raise ValueError('same_fix link cycle')
            seen.add(issue)
            row=self.db.execute("SELECT target FROM links WHERE source=? AND relation='same_fix'",(issue,)).fetchone()
            if not row: return issue
            issue=row[0]

    def family(self,issue):
        owner=self.canonical(issue)
        return sorted(r[0] for r in self.db.execute('SELECT id FROM issues') if self.canonical(r[0])==owner)

    def state(self,issue):
        return json.loads(self.db.execute('SELECT data FROM workflows WHERE issue=?',(issue,)).fetchone()[0])

    def save_state(self,issue,state):
        self.db.execute('UPDATE workflows SET data=? WHERE issue=?',(json.dumps(state,ensure_ascii=False),issue))

    def record(self,issue,actor,action,data):
        eid=uuid.uuid4().hex
        now=time.time()
        body={'id':eid,'issue':issue,'actor':actor,'action':action,'at':now,'payload':data}
        self.db.execute('INSERT INTO workflow_events(id,issue,actor,action,at,payload,checksum) VALUES(?,?,?,?,?,?,?)',
                        (eid,issue,actor,action,now,json.dumps(data,ensure_ascii=False),self.b.digest(self.b.canonical(body))))
        return eid

    def history(self,issue):
        family=self.family(issue)
        rows=self.db.execute('SELECT * FROM workflow_events WHERE issue IN ('+','.join('?'*len(family))+') ORDER BY seq',family)
        out=[]
        for r in rows:
            event={**dict(r),'payload':json.loads(r['payload'])}
            body={k:v for k,v in event.items() if k not in ('seq','checksum')}
            if self.b.digest(self.b.canonical(body))!=event['checksum']:
                raise ValueError('workflow event integrity check failed')
            for e in event['payload'].get('evidence_snapshot',[]):
                if not isinstance(e.get('sha256'),str) or not re.fullmatch('[0-9a-f]{64}',e['sha256']):
                    raise ValueError('invalid workflow evidence identity')
                p=self.path/'workflow-evidence'/e['sha256']
                if p.is_symlink() or not p.is_file() or self.b.file_digest(p)!=e['sha256']:
                    raise ValueError('workflow evidence integrity check failed')
            out.append(event)
        return out

    def observation_basis(self,issue):
        result=[]
        for iid in self.family(issue):
            _,p=self.issue(iid)
            result.extend((iid,e['id'],e['record_sha256']) for e in self.b.verify(p))
        return self.b.digest(self.b.canonical(sorted(result)))

    def import_root(self, root, project, dry=False):
        raw=Path(root).expanduser()
        if raw.is_symlink() or not raw.is_dir(): raise ValueError('import root must be a real directory')
        root=raw.resolve()
        if root.is_relative_to(self.path): raise ValueError('cannot import from inside the hub')
        self.project_root(project)
        if not self.db.execute('SELECT 1 FROM projects WHERE id=?',(project,)).fetchone():
            raise ValueError('register the project before importing')
        old=self.db.execute('SELECT project FROM roots WHERE path=?',(str(root),)).fetchone()
        if old and old[0]!=project: raise ValueError('legacy root already registered to another project')
        if (root/'issues').is_symlink(): raise ValueError('unsafe legacy issues directory')
        entries=[]
        if (root/'issues').exists():
            for p in sorted((root/'issues').iterdir()):
                if not self.b.ID.fullmatch(p.name): continue
                p=self.b.issue_dir(root,p.name)
                events=self.b.verify(p)
                existing=self.db.execute('SELECT project FROM issues WHERE id=?',(p.name,)).fetchone()
                if existing and existing[0]!=project: raise ValueError('issue project conflict')
                dest=self.project_root(project)/'issues'/p.name
                files={}
                for e in events:
                    files[Path('events')/(e['id']+'.json')]=p/'events'/(e['id']+'.json')
                    for f in e['data']['evidence']:
                        files[Path('evidence')/f['file']]=p/'evidence'/f['file']
                # Preflight conflicts before copying anything from this root.
                for relative,source in files.items():
                    target=dest/relative
                    if target.is_symlink() or (target.exists() and self.b.file_digest(target)!=self.b.file_digest(source)):
                        raise ValueError(f'legacy content conflict: {p.name}/{relative}')
                entries.append((p.name,files,events))
        if dry:
            return {'source_root':str(root),'project':project,'issues':len(entries),
                    'events':sum(len(e) for _,_,e in entries),'dry_run':True}
        copied=0
        for iid,files,events in entries:
            dest=self.project_root(project)/'issues'/iid
            if any(p.is_symlink() for p in (dest,dest/'events',dest/'evidence')):
                raise ValueError('unsafe import destination')
            (dest/'events').mkdir(parents=True,exist_ok=True,mode=0o700)
            (dest/'evidence').mkdir(exist_ok=True,mode=0o700)
            # Evidence first; publish original event bytes only once their files exist.
            for relative,source in sorted(files.items(),key=lambda x: (x[0].parts[0]=='events',str(x[0]))):
                target=dest/relative
                if target.exists(): continue
                tmp=target.with_name('.'+uuid.uuid4().hex+'.tmp')
                try:
                    with source.open('rb') as inp,tmp.open('xb') as out:
                        shutil.copyfileobj(inp,out,1024*1024); out.flush(); os.fsync(out.fileno())
                    if self.b.file_digest(tmp)!=self.b.file_digest(source): raise ValueError('legacy input changed during copy')
                    os.link(tmp,target); copied+=1
                finally:
                    tmp.unlink(missing_ok=True)
            self.b.verify(dest)
            self.add_issue(project,iid,legacy=True)
            self.db.execute('INSERT OR IGNORE INTO origins VALUES(?,?,?,?)',(iid,'legacy_root',str(root),time.time()))
        self.db.execute('INSERT OR IGNORE INTO roots VALUES(?,?)',(str(root),project))
        return {'source_root':str(root),'root':str(self.project_root(project)),'project':project,
                'issues':len(entries),'events':sum(len(e) for _,_,e in entries),'copied_files':copied}

    def sync(self):
        errors=[]
        # Recover files published just before an interrupted registry transaction.
        for project in list(self.db.execute('SELECT id FROM projects')):
            root=self.project_root(project[0])
            for p in sorted((root/'issues').iterdir()):
                if not self.b.ID.fullmatch(p.name): continue
                if self.db.execute('SELECT 1 FROM issues WHERE id=?',(p.name,)).fetchone(): continue
                try:
                    with self.transaction():
                        events=self.b.verify(self.b.issue_dir(root,p.name))
                        if not events: raise ValueError('unpublished empty issue after interruption; inspect before cleanup')
                        self.add_issue(project[0],p.name,legacy=True)
                except (OSError,ValueError,TypeError,KeyError) as e:
                    errors.append({'project':project[0],'issue':p.name,'error':str(e)})
        for row in list(self.db.execute('SELECT * FROM roots')):
            try:
                with self.transaction(): self.import_root(row['path'],row['project'])
            except (OSError,ValueError,TypeError,KeyError) as e:
                errors.append({'source_root':row['path'],'project':row['project'],'error':str(e)})
        return errors

    def create(self,app,data,project=None,root=None):
        with self.transaction():
            project=self.project_for_app(app,project)
            if root is not None:
                mapped=self.project_for_root(root)
                if mapped and mapped!=project: raise ValueError('--root and --app select different projects')
                if not mapped: self.import_root(root,project)
            root=self.project_root(project); issue=uuid.uuid4().hex; p=root/'issues'/issue
            p.mkdir(); (p/'events').mkdir(); (p/'evidence').mkdir()
            try:
                eid=self.b.write_event(p,data)
                self.add_issue(project,issue)
                self.db.execute('INSERT INTO origins VALUES(?,?,?,?)',(issue,'application',str(Path(app).expanduser().resolve()),time.time()))
            except BaseException:
                shutil.rmtree(p)
                raise
        return {'root':str(root),'project':project,'issue':issue,'event':eid,'hub':str(self.path)}

    def append(self,issue,data):
        # Keep observation intake open even while another actor repairs/reviews.
        with self.transaction():
            project,p=self.issue(issue)
            eid=self.b.write_event(p,data)
        return {'root':str(p.parent.parent),'project':project,'issue':issue,'event':eid}

    def describe(self,issue,full=False):
        from feedback_workflow import metrics
        project,p=self.issue(issue); events=self.b.verify(p)
        owner=self.canonical(issue); state=self.state(owner); history=self.history(owner)
        count,consecutive=metrics(history)
        now=time.time(); alerts=[]
        if state['state']=='claimed':
            if now-(state.get('last_activity') or now)>=self.setting('stale_minutes',30)*60: alerts.append('check_activity')
            if now-(state.get('last_progress') or now)>=self.setting('no_progress_minutes',120)*60: alerts.append('review_method')
        if consecutive>=2: alerts.append('rethink_method')
        if count>=3 and count>state.get('failure_reviewed_through',0): alerts.append('needs_guidance')
        if state['state'] in ('needs_guidance','waiting_user','paused'): alerts.append(state['state'])
        if state.get('legacy_status_unreviewed'): alerts.append('legacy_status_unreviewed')
        sub=state.get('submission')
        if sub and sub.get('basis')!=self.observation_basis(owner): alerts.append('new_observations_since_submission')
        superseded={e['data'].get('supersedes') for e in events}
        last=events[-1]['data'] if events else {}
        out={'issue':issue,'project':project,'root':str(p.parent.parent),'canonical_issue':owner,
             'events':len(events),'goal':last.get('goal'),'latest_classification':last.get('classification'),
             'summary_scope':'latest_observation_only','workflow':state,'failure_count':count,
             'consecutive_failures':consecutive,'alerts':sorted(set(alerts)),
             'observations':[{'event':e['id'],'identity':e['data'].get('identity',{}),
                 'classification':e['data'].get('classification'),'usability':e['data'].get('usability',[]),
                 'triage':e['data'].get('triage',self.b.TRIAGE),
                 **{k:e['data'].get(k,'unknown') for k in ('source_fix','sdk_inclusion','consumer_verification')}}
                 for e in events if e['id'] not in superseded]}
        if full:
            out['events']=events; out['workflow_events']=history
            out['related_issues']=self.family(issue)
            out['origins']=[dict(r) for r in self.db.execute('SELECT kind,path,first_seen FROM origins WHERE issue=?',(issue,))]
            out['links']=[dict(r) for r in self.db.execute('SELECT * FROM links WHERE source=? OR target=?',(issue,issue))]
        return out

    def listing(self,project=None,query=None,status=None,attention=False,errors=None):
        result={'schema_version':2,'workflow_schema':1,'hub':str(self.path),'root':str(self.path),
                'status':'complete','issues':[],'errors':list(errors or []),'observed_at':dt.datetime.now(dt.timezone.utc).isoformat()}
        rows=self.db.execute('SELECT id,project FROM issues ORDER BY project,id').fetchall()
        for row in rows:
            if project and row['project']!=project: continue
            try:
                item=self.describe(row['id'])
                if status and item['workflow']['state']!=status: continue
                if attention and not item['alerts'] and item['workflow']['state']!='pending_review': continue
                if query:
                    _,p=self.issue(row['id'])
                    haystack=json.dumps(self.b.verify(p),ensure_ascii=False).casefold()
                    if not all(term in haystack for term in query.casefold().split()): continue
                result['issues'].append(item)
            except (ValueError,OSError,TypeError,KeyError) as e:
                result['errors'].append({'issue':row['id'],'error':str(e)})
        if result['errors']: result['status']='partial'
        return result


def discover(path):
    path=Path(path).expanduser().resolve()
    if not path.is_dir(): raise ValueError('--path must be a directory')
    skip={'.git','node_modules','__pycache__','deps','sdk','build','dist','target','.codegraph'}
    found=[]
    for base,dirs,files in os.walk(path,followlinks=False):
        p=Path(base)
        if 'issues' in dirs and (p.name=='feedback' or any((p/'issues').glob('*/events'))):
            found.append(str(p)); dirs[:]=[]; continue
        dirs[:]=[d for d in dirs if d not in skip and not d.startswith(('target.','target-')) and not (p/d).is_symlink()]
    return {'search_root':str(path),'roots':sorted(found),'scope':'bounded local discovery; not imported'}


def main(backend):
    parser=argparse.ArgumentParser(description=__doc__)
    sub=parser.add_subparsers(dest='action',required=True)
    actions=('template','register','projects','config','discover','import','create','append','list','show',
             'claim','check','progress','attempt','submit','review','release','handoff','handoff-batch','hold','guide','link','reopen')
    for name in actions:
        p=sub.add_parser(name)
        p.add_argument('--hub',type=Path,help='default CJGUI_FEEDBACK_HOME or ~/.cjgui/feedback')
        if name=='template': continue
        p.add_argument('--project'); p.add_argument('--root',type=Path)
        p.add_argument('--app',type=Path); p.add_argument('--input',type=Path)
        p.add_argument('--issue'); p.add_argument('--actor'); p.add_argument('--token')
        if name=='register': p.add_argument('--name')
        if name=='discover': p.add_argument('--path',type=Path,required=True)
        if name=='import': p.add_argument('--dry-run',action='store_true')
        if name=='list':
            p.add_argument('--query'); p.add_argument('--status'); p.add_argument('--attention',action='store_true')
            p.add_argument('--compact',action='store_true',help='small queue view; show retains full original observations')
    args=parser.parse_args()
    if args.action=='template': print(json.dumps(backend.FIELDS,ensure_ascii=False,indent=2)); return
    if args.action=='discover': print(json.dumps(discover(args.path),ensure_ascii=False,indent=2)); return
    hub=None
    try:
        hub=Hub(backend,args.hub)
        if args.action=='register':
            with hub.transaction(): out=hub.register(args.project,args.app,args.name)
        elif args.action=='projects':
            out={'hub':str(hub.path),'projects':[dict(r) for r in hub.db.execute('SELECT * FROM projects')],
                 'app_paths':[dict(r) for r in hub.db.execute('SELECT * FROM app_paths')],
                 'legacy_roots':[dict(r) for r in hub.db.execute('SELECT * FROM roots')]}
        elif args.action=='config':
            if args.input:
                data=backend.load(args.input)
                if not isinstance(data,dict) or set(data)-{'stale_minutes','no_progress_minutes'}: raise ValueError('unknown config field')
                with hub.transaction():
                    for k,v in data.items():
                        if isinstance(v,bool) or not isinstance(v,(int,float)) or not math.isfinite(v) or v<=0: raise ValueError('time limits must be finite positive minutes')
                        hub.db.execute('INSERT OR REPLACE INTO settings VALUES(?,?)',(k,json.dumps(v)))
            out={'stale_minutes':hub.setting('stale_minutes',30),'no_progress_minutes':hub.setting('no_progress_minutes',120)}
        elif args.action=='import':
            if not args.root or not args.project: raise ValueError('import requires --root and --project')
            with hub.transaction(): out=hub.import_root(args.root,args.project,args.dry_run)
        else:
            errors=hub.sync()
            project=args.project
            if args.action=='list' and args.app:
                with hub.transaction(): project=hub.project_for_app(args.app,project)
            if args.root:
                mapped=hub.project_for_root(args.root)
                if not mapped and args.action!='create': raise ValueError('unregistered legacy root; register project then import --root OLD --project ID')
                if project and mapped and project!=mapped: raise ValueError('--root and --project disagree')
                project=mapped or project
            if project and args.action!='create' and not hub.db.execute('SELECT 1 FROM projects WHERE id=?',(project,)).fetchone():
                raise ValueError('unknown project')
            if args.action=='create':
                if not args.input: raise ValueError('create requires --input')
                out=hub.create(args.app,backend.input_data(args.input),project,args.root)
            elif args.action=='list':
                out=hub.listing(project,args.query,args.status,args.attention,errors)
                if args.compact:
                    out['issues']=[{k:item[k] for k in ('issue','project','canonical_issue','events','goal',
                        'failure_count','alerts')} | {'state':item['workflow']['state'],'owner':item['workflow']['owner']}
                        for item in out['issues']]
            elif args.action=='handoff-batch':
                if not args.input: raise ValueError('handoff-batch requires --input')
                from feedback_workflow import handoff_batch
                data=backend.load(args.input)
                if not isinstance(data,dict): raise ValueError('--input must contain an object')
                with hub.transaction(): out=handoff_batch(hub,args.actor,data)
            else:
                if not args.issue: raise ValueError('--issue is required')
                selected,_=hub.issue(args.issue)
                if project and selected!=project: raise ValueError('issue does not belong to selected project/root')
                if args.action=='show':
                    out=hub.describe(args.issue,True)
                elif args.action=='append':
                    if not args.input: raise ValueError('append requires --input')
                    out=hub.append(args.issue,backend.input_data(args.input))
                else:
                    from feedback_workflow import operate
                    data=backend.load(args.input) if args.input else {}
                    if not isinstance(data,dict): raise ValueError('--input must contain an object')
                    projects={hub.issue(i)[0] for i in hub.family(args.issue)}
                    relevant=[e for e in errors if e.get('project') in projects]
                    if relevant and (args.action=='submit' or (args.action=='review' and data.get('decision')=='approve')):
                        raise ValueError('related legacy intake incomplete; cannot claim reviewed completion: '+json.dumps(relevant,ensure_ascii=False))
                    with hub.transaction(): out=operate(hub,args.action,args.issue,args.actor,args.token,data)
            if errors and isinstance(out,dict) and 'errors' not in out: out['intake_errors']=errors
        print(json.dumps(out,ensure_ascii=False,indent=2))
    except (sqlite3.Error,OSError,ValueError,TypeError,KeyError) as error:
        parser.exit(2,f'feedback: {error}\n')
    finally:
        if hub: hub.close()

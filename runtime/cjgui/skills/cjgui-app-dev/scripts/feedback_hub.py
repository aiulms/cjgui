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

import feedback_index as index
import feedback_projects as projects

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
CREATE TABLE IF NOT EXISTS root_events(seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT UNIQUE NOT NULL,
  path TEXT NOT NULL REFERENCES roots(path), project TEXT NOT NULL REFERENCES projects(id),
  action TEXT NOT NULL CHECK(action IN ('retire','restore')), actor TEXT NOT NULL,
  at REAL NOT NULL, reason TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS root_event_path ON root_events(path,seq);
'''


def required(data, name, kind=str):
    value = data.get(name)
    if not isinstance(value, kind) or not value:
        raise ValueError(f'{name} must be a nonempty {kind.__name__}')
    if kind is str and not value.strip(): raise ValueError(f'{name} must not be blank')
    return value


def hub_root(path=None):
    """Resolve the requested ledger root without creating it; refuse redirected entries."""
    requested = Path(path or os.environ.get('CJGUI_FEEDBACK_HOME', Path.home()/'.cjgui/feedback')).expanduser()
    if requested.is_symlink(): raise ValueError('hub root must not be a symlink')
    root = requested.resolve()
    for name in ('projects', 'workflow-evidence', 'hub.sqlite3'):
        if (root/name).is_symlink(): raise ValueError(f'unsafe hub path: {name}')
    return root


class _Rescan(Exception):
    """A registered source changed between a scan and the decision built on it."""


class Hub:
    # The only tables who-owns reads; an older ledger that lacks anything else is still queryable.
    READONLY_TABLES = ('projects', 'project_aliases', 'issues', 'workflows', 'links')

    def __init__(self, backend, path=None):
        self.b = backend
        self.path = hub_root(path)
        self.path.mkdir(parents=True, exist_ok=True, mode=0o700)
        (self.path/'projects').mkdir(exist_ok=True, mode=0o700)
        (self.path/'workflow-evidence').mkdir(exist_ok=True, mode=0o700)
        self.db = sqlite3.connect(self.path/'hub.sqlite3', timeout=15, isolation_level=None)
        self.db.row_factory = sqlite3.Row
        self.db.execute('PRAGMA foreign_keys=ON')
        self.db.execute('PRAGMA synchronous=FULL')
        self.db.executescript(SCHEMA + index.SCHEMA + projects.SCHEMA)
        if self.setting('schema') is None:
            self.db.execute("INSERT OR IGNORE INTO settings VALUES('schema','2')")
        if self.setting('schema') not in (1,2): raise ValueError('unsupported hub schema; use matching skill')
        # Bootstrap/upgrade may have created an empty v1 coordinator before the
        # audit checksums existed. Preserve observation files and registry rows.
        columns={r['name'] for r in self.db.execute('PRAGMA table_info(workflow_events)')}
        if 'checksum' not in columns or self.setting('schema') != 2:
            with self.transaction():
                columns={r['name'] for r in self.db.execute('PRAGMA table_info(workflow_events)')}
                if 'checksum' not in columns:
                    if self.db.execute('SELECT COUNT(*) FROM workflow_events').fetchone()[0]:
                        raise ValueError('unchecksummed legacy workflow history requires explicit review')
                    self.db.execute("ALTER TABLE workflow_events ADD COLUMN checksum TEXT NOT NULL DEFAULT ''")
                self.db.execute("UPDATE settings SET value='2' WHERE key='schema'")
        if self.db.execute('SELECT 1 FROM app_paths a LEFT JOIN git_members g ON g.path=a.path AND g.project=a.project WHERE g.path IS NULL LIMIT 1').fetchone():
            with self.transaction(): projects.refresh(self.db)
        if (self.path/'hub.sqlite3').stat().st_mode & 0o077:
            os.chmod(self.path/'hub.sqlite3',0o600)

    def close(self): self.db.close()

    @classmethod
    def readonly(cls, backend, path=None):
        """Open an existing ledger for a query that must not create, upgrade or chmod anything.

        Returns None when no ledger exists at the requested root. Only READONLY_TABLES have
        to be present; a ledger this query cannot read is reported, never migrated.
        """
        root = hub_root(path)
        file = root/'hub.sqlite3'
        if not file.exists(): return None
        hub = cls.__new__(cls)
        hub.b = backend; hub.path = root
        try:
            hub.db = sqlite3.connect(file.as_uri()+'?mode=ro', uri=True, timeout=15, isolation_level=None)
            hub.db.row_factory = sqlite3.Row
            hub.db.execute('PRAGMA query_only=ON')
            present = {r[0] for r in hub.db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            missing = [name for name in cls.READONLY_TABLES if name not in present]
            if missing:
                raise ValueError(f'ledger {file} lacks table(s) {", ".join(missing)} and cannot be queried as it is; '
                                 'run a normal read such as "list" once with the current skill. '
                                 'who-owns never creates, upgrades or changes permissions of a ledger')
            return hub
        except sqlite3.DatabaseError as error:
            hub.close()
            raise ValueError(f'{file} is not a usable SQLite ledger ({error}); '
                             'who-owns never creates, upgrades or changes permissions of a ledger') from error
        except BaseException:
            hub.close()
            raise

    @contextmanager
    def transaction(self, write=True):
        self.db.execute('BEGIN IMMEDIATE' if write else 'BEGIN')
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
        project=projects.logical(self.db,project)
        root=self.project_root(project)
        if app is not None:
            app=Path(app).expanduser().resolve()
            if not app.is_dir(): raise ValueError('app must be an existing directory')
            prior=self.db.execute('SELECT project FROM app_paths WHERE path=?',(str(app),)).fetchone()
            if prior and projects.logical(self.db,prior[0])!=project: raise ValueError('app path already belongs to another project')
        self.db.execute('INSERT OR IGNORE INTO projects VALUES(?,?)',(project,name or project))
        if name: self.db.execute('UPDATE projects SET name=? WHERE id=?',(name,project))
        if app is not None:
            self.db.execute('INSERT OR IGNORE INTO app_paths VALUES(?,?)',(str(app),project))
            projects.refresh(self.db)
        (root/'issues').mkdir(parents=True,exist_ok=True,mode=0o700)
        return {'project':project,'root':str(root),'app':str(app) if app else None}

    def project_for_app(self,app,explicit=None,query=False):
        if app is None: raise ValueError('--app is required for create')
        app=Path(app).expanduser().resolve()
        if not app.is_dir(): raise ValueError('app must be an existing directory')
        # Do not follow an old application feedback redirect; import it explicitly.
        if (app/'.cjgui').is_symlink() or (app/'.cjgui/feedback').is_symlink():
            raise ValueError('application feedback path is a symlink; resolve its provenance first')
        if query:
            if explicit:
                existing=self.db.execute('SELECT project FROM app_paths WHERE path=?',(str(app),)).fetchone()
                if existing and projects.logical(self.db,existing[0])==projects.logical(self.db,explicit):
                    return projects.logical(self.db,explicit)
            else:
                known=projects.lookup(self.db,app)
                if known: return known
            # Preserve registration on the first lookup; later readers take no write lock.
            with self.transaction():
                return self.project_for_app(app,explicit)
        if explicit:
            self.register(explicit,app)
            return projects.logical(self.db,explicit)
        known=projects.lookup(self.db,app)
        if known: return known
        project=projects.stable_id(app,projects.git_member(app))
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

    def root_states(self):
        """Latest explicit retire/restore action per registered legacy root."""
        rows=self.db.execute('''SELECT path,project,action,actor,at,reason FROM (
            SELECT *,ROW_NUMBER() OVER (PARTITION BY path ORDER BY seq DESC) AS rank
            FROM root_events) WHERE rank=1''').fetchall()
        return {r['path']:dict(r) for r in rows}

    def _root_path(self,path):
        raw=Path(path).expanduser()
        if not raw.is_absolute(): raise ValueError('--path must be an absolute imported root path')
        # resolve(strict=False) keeps a vanished registered root addressable.
        return str(raw.resolve())

    def _operator(self,actor,reason):
        if not isinstance(actor,str) or not actor.strip():
            raise ValueError('--actor must be the actual host/thread identity')
        if not isinstance(reason,str) or not reason.strip():
            raise ValueError('reason must be a nonempty string')

    def _root_row(self,path,project):
        root=self._root_path(path)
        row=self.db.execute('SELECT project FROM roots WHERE path=?',(root,)).fetchone()
        if not row: raise ValueError('unregistered import root; import it once or register its project first')
        owner=row[0]
        selected=projects.logical(self.db,project) if project else projects.logical(self.db,owner)
        if selected!=projects.logical(self.db,owner):
            raise ValueError('import root belongs to another project')
        return root,owner

    def retire_root(self,path,actor,reason,project=None):
        self._operator(actor,reason)
        root,owner=self._root_row(path,project)
        state=self.root_states().get(root)
        if state and state['action']=='retire':
            return {'path':root,'project':projects.logical(self.db,owner),'state':'retired','changed':False,
                    'at':state['at'],'actor':state['actor'],'reason':state['reason']}
        eid=uuid.uuid4().hex; now=time.time()
        self.db.execute('INSERT INTO root_events(id,path,project,action,actor,at,reason) VALUES(?,?,?,?,?,?,?)',
                        (eid,root,owner,'retire',actor,now,reason))
        # Drop a cached retired-root failure so the next query recomputes from active roots only.
        self.db.execute("DELETE FROM settings WHERE key='indexed_intake_errors'")
        return {'path':root,'project':projects.logical(self.db,owner),'state':'retired','changed':True,
                'event':eid,'at':now,'actor':actor,'reason':reason}

    def restore_root(self,path,actor,reason,project=None):
        self._operator(actor,reason)
        root,owner=self._root_row(path,project)
        state=self.root_states().get(root)
        if not state or state['action']=='restore':
            return {'path':root,'project':projects.logical(self.db,owner),'state':'active','changed':False}
        eid=uuid.uuid4().hex; now=time.time()
        self.db.execute('INSERT INTO root_events(id,path,project,action,actor,at,reason) VALUES(?,?,?,?,?,?,?)',
                        (eid,root,owner,'restore',actor,now,reason))
        self.db.execute("DELETE FROM settings WHERE key='indexed_intake_errors'")
        return {'path':root,'project':projects.logical(self.db,owner),'state':'active','changed':True,
                'event':eid,'at':now,'actor':actor,'reason':reason}

    def issue(self,issue):
        self.b.valid_id(issue)
        row=self.db.execute('SELECT project FROM issues WHERE id=?',(issue,)).fetchone()
        if not row: raise ValueError('unknown_issue; import its old root or check --hub')
        root=self.project_root(row[0])
        return row[0], self.b.issue_dir(root,issue)

    def add_issue(self,project,issue,legacy=False):
        prior=self.db.execute('SELECT project FROM issues WHERE id=?',(issue,)).fetchone()
        if prior and projects.logical(self.db,prior[0])!=project: raise ValueError('issue ID already belongs to another project')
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
        return [r[0] for r in self.db.execute("""WITH RECURSIVE members(id) AS (
            VALUES(?) UNION SELECT l.source FROM members m JOIN links l ON l.target=m.id
            WHERE l.relation='same_fix') SELECT id FROM members ORDER BY id""",(owner,))]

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
            result.extend(index.checked_basis(self,iid,self.b.verify(p)))
        return self.b.digest(self.b.canonical(sorted(result)))

    def import_root(self, root, project, dry=False):
        raw=Path(root).expanduser()
        if raw.is_symlink(): raise ValueError('import root must be a real directory')
        root=raw.resolve()
        if root.is_relative_to(self.path): raise ValueError('cannot import from inside the hub')
        retired=self.root_states().get(str(root))
        if retired and retired['action']=='retire':
            raise ValueError('source_retired: restore this import root explicitly before importing')
        if not root.is_dir(): raise ValueError('import root must be a real directory')
        self.project_root(project)
        if not self.db.execute('SELECT 1 FROM projects WHERE id=?',(project,)).fetchone():
            raise ValueError('register the project before importing')
        old=self.db.execute('SELECT project FROM roots WHERE path=?',(str(root),)).fetchone()
        if old:
            if projects.logical(self.db,old[0])!=projects.logical(self.db,project):
                raise ValueError('legacy root already registered to another project')
            project=old[0]
        if (root/'issues').is_symlink(): raise ValueError('unsafe legacy issues directory')
        entries=[]
        if (root/'issues').exists():
            for p in sorted((root/'issues').iterdir()):
                if not self.b.ID.fullmatch(p.name): continue
                p=self.b.issue_dir(root,p.name)
                events=self.b.verify(p)
                existing=self.db.execute('SELECT project FROM issues WHERE id=?',(p.name,)).fetchone()
                storage_project=existing[0] if existing else project
                if projects.logical(self.db,storage_project)!=projects.logical(self.db,project):
                    raise ValueError('issue project conflict')
                dest=self.project_root(storage_project)/'issues'/p.name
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
                entries.append((p.name,storage_project,files,events))
        if dry:
            return {'source_root':str(root),'project':project,'issues':len(entries),
                    'events':sum(len(e) for _,_,_,e in entries),'dry_run':True}
        copied=0
        for iid,storage_project,files,events in entries:
            new_files=set()
            dest=self.project_root(storage_project)/'issues'/iid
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
                    if relative.parts[0]=='evidence': new_files.add(relative.name)
                finally:
                    tmp.unlink(missing_ok=True)
            central_events=self.b.verify(dest)
            for event in central_events:
                for item in event['data']['evidence']:
                    if item['file'] in new_files:
                        self.b.share_attachment(dest/'evidence'/item['file'],self.path/'workflow-evidence',item['sha256'])
            self.add_issue(storage_project,iid,legacy=True)
            index.index_issue(self,iid,dest,central_events)
            self.db.execute('INSERT OR IGNORE INTO origins VALUES(?,?,?,?)',(iid,'legacy_root',str(root),time.time()))
        self.db.execute('INSERT OR IGNORE INTO roots VALUES(?,?)',(str(root),project))
        return {'source_root':str(root),'root':str(self.project_root(project)),'project':project,
                'issues':len(entries),'events':sum(len(e) for _,_,_,e in entries),'copied_files':copied}

    def source_version(self):
        """retire-root/restore-root only append to root_events, so its size and last
        sequence version the retire/restore state of every registered source."""
        row = self.db.execute('SELECT COUNT(*),COALESCE(MAX(seq),0) FROM root_events').fetchone()
        return row[0], row[1]

    def source_changes(self, version):
        """Source events appended since `version`, or an unknown change if the
        append-only history no longer continues that version."""
        if self.source_version()==version: return []
        rows = self.db.execute('SELECT seq,path,project,action FROM root_events WHERE seq>? ORDER BY seq',
                               (version[1],)).fetchall()
        if self.source_version()!=(version[0]+len(rows), rows[-1]['seq'] if rows else version[1]):
            return [{'path':None,'action':'unknown','reason':'root_events no longer continues the scanned version'}]
        return [dict(r) for r in rows]

    def scan(self, check_event_files=False, full_intake=False):
        """One intake pass over the registered legacy sources and the central issue directories."""
        errors=[]
        retired={p for p,s in self.root_states().items() if s['action']=='retire'}
        for row in self.db.execute('SELECT r.*,m.mark FROM roots r LEFT JOIN legacy_marks m USING(path)').fetchall():
            if row['path'] in retired: continue
            try:
                root=Path(row['path'])
                stamp=index.legacy_mark(root)
                if not full_intake and stamp==row['mark']: continue
                with self.transaction():
                    self.import_root(root,row['project'])
                    if index.legacy_mark(root)!=stamp: raise ValueError('legacy source changed during import; retry')
                    self.db.execute('INSERT OR REPLACE INTO legacy_marks VALUES(?,?)',(str(root),stamp))
            except (OSError,ValueError,TypeError,KeyError) as e:
                errors.append({'source_root':row['path'],'project':row['project'],'error':str(e)})
        errors.extend(index.sync_central(self,check_event_files))
        return errors

    def intake(self, check_event_files=False, full_intake=False):
        """Scan intake and cache the result only while no source changed during the pass.

        A retire/restore that lands mid-scan makes that pass stale. root_events versions
        the source state, so a stale pass is repeated and never published over a fresher
        one. Returns (errors, scanned source version); the version is None when sources
        kept changing and the result must not be relied upon.
        """
        for _ in range(3):
            version=self.source_version()
            errors=self.scan(check_event_files,full_intake)
            with self.transaction(write=False):
                current=self.source_version()==version
                cached=self.setting('indexed_intake_errors')
            if not current: continue
            if errors!=cached:
                # A warm reader takes no write lock: only a changed result is published.
                with self.transaction():
                    if self.source_version()!=version: continue
                    self.db.execute('INSERT OR REPLACE INTO settings VALUES(?,?)',
                                    ('indexed_intake_errors',index.encode(errors)))
            return errors,version
        return errors+[{'error':'legacy sources changed during every scan; run again for a current result'}],None

    def sync(self, check_event_files=False, full_intake=False):
        return self.intake(check_event_files,full_intake)[0]

    def settle(self, affected, scanned, decide):
        """Land a completion decision on intake that still describes the current sources.

        `scanned` is the (errors, version) an intake pass returned. The decision, a
        refusal included, is taken in one transaction that first proves no source was
        retired or restored since that pass; otherwise the pass is repeated. Only intake
        errors of the affected projects can stop a completion.
        """
        for attempt in range(3):
            errors,version=scanned
            if version is None:
                raise ValueError('legacy sources kept changing during this operation; run it again')
            try:
                with self.transaction():
                    # A source retired or restored since the pass made its errors stale
                    # in both directions: a missing one may be settled, a settled one missing.
                    if self.source_changes(version): raise _Rescan
                    relevant=[e for e in errors if projects.logical(self.db,e.get('project')) in affected]
                    if relevant:
                        raise ValueError('related legacy intake incomplete; cannot claim reviewed completion: '+json.dumps(relevant,ensure_ascii=False))
                    return errors,decide()
            except _Rescan:
                if attempt == 2: break
                scanned=self.intake(full_intake=True)
        raise ValueError('legacy sources kept changing during this operation; run it again')

    def report_errors(self):
        cached=self.setting('indexed_intake_errors')
        incomplete=self.db.execute("""SELECT 1 FROM issues i LEFT JOIN observation_index s
            ON s.issue=i.id WHERE s.issue IS NULL LIMIT 1""").fetchone()
        if cached is None or incomplete:
            return self.intake()[0]
        return cached

    def create(self,app,data,project=None,root=None):
        with self.transaction():
            project=self.project_for_app(app,project)
            if root is not None:
                mapped=self.project_for_root(root)
                if mapped and projects.logical(self.db,mapped)!=project: raise ValueError('--root and --app select different projects')
                if not mapped: self.import_root(root,project)
            root=self.project_root(project); issue=uuid.uuid4().hex; p=root/'issues'/issue
            p.mkdir(); (p/'events').mkdir(); (p/'evidence').mkdir()
            try:
                eid=self.b.write_event(p,data,self.path/'workflow-evidence')
                self.add_issue(project,issue)
                index.index_issue(self,issue,p)
                self.db.execute('INSERT INTO origins VALUES(?,?,?,?)',(issue,'application',str(Path(app).expanduser().resolve()),time.time()))
            except BaseException:
                shutil.rmtree(p)
                raise
        return {'root':str(root),'project':project,'issue':issue,'event':eid,'hub':str(self.path)}

    def append(self,issue,data):
        # Keep observation intake open even while another actor repairs/reviews.
        with self.transaction():
            project,p=self.issue(issue)
            eid=self.b.write_event(p,data,self.path/'workflow-evidence')
            index.index_issue(self,issue,p)
        return {'root':str(p.parent.parent),'project':projects.logical(self.db,project),'issue':issue,'event':eid}

    def describe(self,issue,full=False):
        from feedback_workflow import metrics
        project,p=self.issue(issue); events=self.b.verify(p)
        index.checked_basis(self,issue,events)
        owner=self.canonical(issue); state=self.state(owner); history=self.history(owner)
        count,consecutive=metrics(history)
        sub=state.get('submission')
        flags=index.alerts(state,count,consecutive,bool(sub and sub.get('basis')!=self.observation_basis(owner)),
                          time.time(),self.setting('stale_minutes',30),self.setting('no_progress_minutes',120))
        out={'issue':issue,'project':projects.logical(self.db,project),'root':str(p.parent.parent),'canonical_issue':owner,
             **index.observation_summary(events,self.b.TRIAGE),'workflow':state,'failure_count':count,
             'consecutive_failures':consecutive,'alerts':flags}
        if full:
            out['events']=events; out['workflow_events']=history
            out['related_issues']=self.family(issue)
            out['origins']=[dict(r) for r in self.db.execute('SELECT kind,path,first_seen FROM origins WHERE issue=?',(issue,))]
            out['links']=[dict(r) for r in self.db.execute('SELECT * FROM links WHERE source=? OR target=?',(issue,issue))]
        return out

    def listing(self,project=None,query=None,status=None,attention=False,errors=None,compact=False,report=False,todo=False):
        with self.transaction(write=False):
            return index.queue(self,project,query,status,attention,errors or [],compact,report,todo)

    def maintain(self, action, project):
        errors=[]; checked=0; relinked=0; checked_families=set()
        for issue,physical in self.db.execute('SELECT id,project FROM issues ORDER BY id').fetchall():
            if project and projects.logical(self.db,physical)!=project: continue
            try:
                with self.transaction(write=(action=='dedupe')):
                    _,path=self.issue(issue)
                    events=self.b.verify(path)
                    index.checked_basis(self,issue,events)
                    if action=='audit':
                        family=self.canonical(issue)
                        if family not in checked_families:
                            self.history(family)
                            checked_families.add(family)
                    else:
                        for event in events:
                            for item in event['data']['evidence']:
                                changed,_=self.b.share_attachment(path/'evidence'/item['file'],
                                                                  self.path/'workflow-evidence',item['sha256'])
                                relinked+=int(changed)
                    checked+=1
            except (OSError,ValueError,TypeError,KeyError) as e:
                errors.append({'issue':issue,'error':str(e)})
        return {'status':'partial' if errors else 'complete','checked_issues':checked,
                'relinked':relinked,'errors':errors}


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
    actions=('template','register','projects','config','discover','import','create','append','list','report','audit','dedupe','show',
             'claim','amend-scope','check','progress','attempt','submit','review','release','handoff','handoff-batch','hold','guide','link','reopen',
             'who-owns','retire-root','restore-root','check-delivery')
    for name in actions:
        p=sub.add_parser(name)
        p.add_argument('--hub',type=Path,help='default CJGUI_FEEDBACK_HOME or ~/.cjgui/feedback')
        if name=='template':
            p.add_argument('kind',nargs='?',help='workflow input to print; omit for an observation')
            continue
        p.add_argument('--project'); p.add_argument('--root',type=Path)
        p.add_argument('--app',type=Path); p.add_argument('--input',type=Path)
        p.add_argument('--issue'); p.add_argument('--actor'); p.add_argument('--token')
        if name=='register': p.add_argument('--name')
        if name=='discover': p.add_argument('--path',type=Path,required=True)
        if name in ('who-owns','retire-root','restore-root'):
            p.add_argument('--path',type=Path,required=True,help='absolute file/directory path')
        if name=='import': p.add_argument('--dry-run',action='store_true')
        if name=='report': p.add_argument('--json',action='store_true',help='emit machine-readable counts')
        if name=='list':
            p.add_argument('--query'); p.add_argument('--status'); p.add_argument('--attention',action='store_true')
            p.add_argument('--todo',action='store_true',help='daily view: hide normally completed and unclaimed historical-status legacy items')
            p.add_argument('--compact',action='store_true',help='small queue view; show retains full original observations')
    args=parser.parse_args()
    if args.action=='template':
        from feedback_workflow import TEMPLATES
        if args.kind is None: print(json.dumps(backend.FIELDS,ensure_ascii=False,indent=2)); return
        if args.kind not in TEMPLATES:
            parser.exit(2,'feedback: unknown template; choose from: '+', '.join(TEMPLATES)+'\n')
        print(json.dumps(TEMPLATES[args.kind],ensure_ascii=False,indent=2)); return
    if args.action=='discover': print(json.dumps(discover(args.path),ensure_ascii=False,indent=2)); return
    hub=None
    try:
        if args.action=='who-owns':
            # A pure query: it reports an absent or unreadable ledger instead of creating one.
            from feedback_workflow import who_owns
            out=who_owns(backend,args.path,args.project,args.hub)
            print(json.dumps(out,ensure_ascii=False,indent=2)); return
        if args.action=='check-delivery':
            # A pure local check of a delivery declaration: it reads no ledger and creates none.
            from feedback_delivery import check_delivery
            data=backend.load(args.input) if args.input else {}
            if not isinstance(data,dict): raise ValueError('--input must contain an object')
            out={'delivery':check_delivery(data['delivery'] if 'delivery' in data else data)}
            print(json.dumps(out,ensure_ascii=False,indent=2)); return
        hub=Hub(backend,args.hub)
        if args.action=='register':
            with hub.transaction(): out=hub.register(args.project,args.app,args.name)
        elif args.action=='projects':
            states=hub.root_states()
            roots=[]
            for row in hub.db.execute('SELECT * FROM roots ORDER BY project,path'):
                item=dict(row); last=states.get(row['path'])
                item['state']='retired' if last and last['action']=='retire' else 'active'
                if last: item['last_change']=last
                roots.append(item)
            out={'hub':str(hub.path),'projects':[dict(r) for r in hub.db.execute('SELECT * FROM projects WHERE id NOT IN (SELECT alias FROM project_aliases)')],
                 'aliases':[dict(r) for r in hub.db.execute('SELECT alias,project FROM project_aliases ORDER BY alias')],
                 'app_paths':[dict(r) for r in hub.db.execute('SELECT * FROM app_paths')],
                 'legacy_roots':roots}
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
        elif args.action in ('retire-root','restore-root'):
            if not args.actor: raise ValueError('--actor is required')
            data=backend.load(args.input) if args.input else {}
            if not isinstance(data,dict) or set(data)-{'reason'}: raise ValueError('input may contain only reason')
            reason=required(data,'reason')
            action=hub.retire_root if args.action=='retire-root' else hub.restore_root
            with hub.transaction(): out=action(args.path,args.actor,reason,args.project)
            print(json.dumps(out,ensure_ascii=False,indent=2)); return
        else:
            version=None
            if args.action=='report':
                errors=hub.report_errors()
            else:
                errors,version=hub.intake(check_event_files=args.action=='list' and not args.compact,
                                          full_intake=args.action in ('submit','review'))
            project=projects.logical(hub.db,args.project) if args.project else None
            if args.action in ('list','report') and args.app:
                project=hub.project_for_app(args.app,project,query=True)
            if args.root:
                mapped=hub.project_for_root(args.root)
                if mapped: mapped=projects.logical(hub.db,mapped)
                if not mapped and args.action!='create': raise ValueError('unregistered legacy root; register project then import --root OLD --project ID')
                if project and mapped and project!=mapped: raise ValueError('--root and --project disagree')
                project=mapped or project
            if project and args.action!='create' and not hub.db.execute('SELECT 1 FROM projects WHERE id=?',(project,)).fetchone():
                raise ValueError('unknown project')
            if args.action=='create':
                if not args.input: raise ValueError('create requires --input')
                out=hub.create(args.app,backend.input_data(args.input),project,args.root)
            elif args.action=='list':
                out=hub.listing(project,args.query,args.status,args.attention,errors,compact=args.compact,todo=args.todo)
            elif args.action=='report':
                out=hub.listing(project,errors=errors,report=True)
                if not args.json:
                    print(index.human_report(out))
                    return
            elif args.action in ('dedupe','audit'):
                out=hub.maintain(args.action,project)
                if errors: out['intake_errors']=errors
            elif args.action=='handoff-batch':
                if not args.input: raise ValueError('handoff-batch requires --input')
                from feedback_workflow import handoff_batch
                data=backend.load(args.input)
                if not isinstance(data,dict): raise ValueError('--input must contain an object')
                with hub.transaction(): out=handoff_batch(hub,args.actor,data)
            else:
                if not args.issue: raise ValueError('--issue is required')
                selected,_=hub.issue(args.issue)
                if project and projects.logical(hub.db,selected)!=project: raise ValueError('issue does not belong to selected project/root')
                if args.action=='show':
                    out=hub.describe(args.issue,True)
                elif args.action=='append':
                    if not args.input: raise ValueError('append requires --input')
                    out=hub.append(args.issue,backend.input_data(args.input))
                else:
                    from feedback_workflow import operate
                    data=backend.load(args.input) if args.input else {}
                    if not isinstance(data,dict): raise ValueError('--input must contain an object')
                    if args.action=='submit' and ('delivery' in data or 'delivery_check' in data):
                        # delivery_check is this tool's own finding, never input. A declared
                        # SDK package must match the files on disk before anything is frozen;
                        # a refusal leaves the claim as it is, so it can be fixed and resubmitted.
                        if 'delivery_check' in data: raise ValueError('delivery_check is generated from delivery, not input')
                        from feedback_delivery import check_delivery
                        data['delivery_check']=check_delivery(data['delivery'])
                    if args.action=='submit' or (args.action=='review' and data.get('decision')=='approve'):
                        # A completion must not land on intake that a concurrent
                        # retire/restore has made stale since it was scanned.
                        affected={projects.logical(hub.db,hub.issue(i)[0]) for i in hub.family(args.issue)}
                        errors,out=hub.settle(affected,(errors,version),
                                              lambda:operate(hub,args.action,args.issue,args.actor,args.token,data))
                    else:
                        with hub.transaction(): out=operate(hub,args.action,args.issue,args.actor,args.token,data)
            if errors and isinstance(out,dict) and 'errors' not in out: out['intake_errors']=errors
        print(json.dumps(out,ensure_ascii=False,indent=2))
    except (sqlite3.Error,OSError,ValueError,TypeError,KeyError) as error:
        parser.exit(2,f'feedback: {error}\n')
    finally:
        if hub: hub.close()

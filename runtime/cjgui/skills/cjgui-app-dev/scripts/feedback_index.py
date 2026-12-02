"""Rebuildable observation summaries. Workflow state and review history stay in the hub."""
from collections import Counter, defaultdict
import datetime as dt
import json
import os
from pathlib import Path
import time
import hashlib

SCHEMA = '''
CREATE TABLE IF NOT EXISTS observation_index(issue TEXT PRIMARY KEY, summary TEXT NOT NULL,
  search TEXT NOT NULL, basis TEXT NOT NULL, first_at TEXT, dir_mark TEXT NOT NULL, event_mark TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS legacy_marks(path TEXT PRIMARY KEY, mark TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS fix_children ON links(target) WHERE relation='same_fix';
CREATE INDEX IF NOT EXISTS issue_history ON workflow_events(issue,seq);
'''

FAMILIES = """WITH RECURSIVE family(issue,owner) AS (
  SELECT i.id,i.id FROM issues i WHERE NOT EXISTS
    (SELECT 1 FROM links l WHERE l.source=i.id AND l.relation='same_fix')
  UNION ALL SELECT l.source,f.owner FROM family f JOIN links l ON l.target=f.issue AND l.relation='same_fix'
) """


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(',',':'))


def mark(stat):
    return (stat.st_dev,stat.st_ino,stat.st_mode,stat.st_size,stat.st_mtime_ns,stat.st_ctime_ns)


def directory_mark(path):
    return encode(mark(os.stat(path,follow_symlinks=False)))


def event_mark(directory):
    with os.scandir(directory) as entries:
        return encode(sorted((e.name,mark(e.stat(follow_symlinks=False))) for e in entries if e.name.endswith('.json')))


def legacy_mark(root):
    if root.is_symlink() or not root.is_dir():
        raise ValueError('import root must be a real directory')
    if (root/'issues').is_symlink():
        raise ValueError('unsafe legacy issues directory')
    records = []
    # Legacy writers do not participate in SQLite. Check only their file metadata.
    # A content change, removed file or replaced directory forces a verified import.
    def failed(error):
        raise error
    for base, dirs, files in os.walk(root/'issues', onerror=failed) if (root/'issues').exists() else ():
        for name in sorted(dirs + files):
            path = os.path.join(base,name)
            records.append((path,mark(os.stat(path,follow_symlinks=False))))
    return hashlib.sha256(encode(sorted(records)).encode()).hexdigest()


def observation_summary(events, triage):
    superseded = {e['data'].get('supersedes') for e in events}
    last = events[-1]['data'] if events else {}
    observations = []
    for event in events:
        if event['id'] in superseded:
            continue
        data = event['data']
        observations.append({'event':event['id'],'identity':data.get('identity',{}),
            'classification':data.get('classification'),'usability':data.get('usability',[]),
            'triage':data.get('triage',triage),
            **{k:data.get(k,'unknown') for k in ('source_fix','sdk_inclusion','consumer_verification')}})
    return {'events':len(events),'goal':last.get('goal'),'latest_classification':last.get('classification'),
            'summary_scope':'latest_observation_only','observations':observations}


def checked_basis(hub, issue, events):
    current = [(issue,e['id'],e['record_sha256']) for e in events]
    if not current:
        raise ValueError(f'no published observations for {issue}')
    saved = hub.db.execute('SELECT basis FROM observation_index WHERE issue=?',(issue,)).fetchone()
    if saved:
        lost = set(map(tuple,json.loads(saved[0]))).difference(current)
        if lost:
            raise ValueError(f'previously indexed observation missing or changed: {min(lost)[1]}')
    return current


def index_issue(hub, issue, path, events=None):
    directory = path/'events'
    stamp = directory_mark(directory)
    file_stamp = event_mark(directory)
    if events is None:
        events = hub.b.verify(path)
    summary = observation_summary(events,hub.b.TRIAGE)
    basis = checked_basis(hub,issue,events)
    if stamp != directory_mark(directory) or file_stamp != event_mark(directory):
        raise ValueError('observation changed while indexing; retry')
    hub.db.execute('INSERT OR REPLACE INTO observation_index VALUES(?,?,?,?,?,?,?)',(
        issue,encode(summary),json.dumps(events,ensure_ascii=False).casefold(),encode(basis),
        events[0]['timestamp'] if events else None,stamp,file_stamp))


def sync_central(hub, check_event_files=False):
    errors = []
    db = hub.db
    known = {r[0]:(r[1],r[2],r[3]) for r in db.execute(
        'SELECT i.id,i.project,o.dir_mark,o.event_mark FROM issues i LEFT JOIN observation_index o ON i.id=o.issue')}
    for project, in db.execute('SELECT id FROM projects').fetchall():
        root = hub.project_root(project)
        try:
            with os.scandir(root/'issues') as entries:
                unseen = [e.name for e in entries if e.name not in known and hub.b.ID.fullmatch(e.name)]
            for issue in unseen:
                try:
                    with hub.transaction():
                        path = hub.b.issue_dir(root,issue)
                        events = hub.b.verify(path)
                        if not events: raise ValueError('unpublished empty issue after interruption; inspect before cleanup')
                        hub.add_issue(project,issue,legacy=True)
                        index_issue(hub,issue,path,events)
                except (OSError,ValueError,TypeError,KeyError) as e:
                    errors.append({'project':project,'issue':issue,'error':str(e)})
        except OSError as e:
            errors.append({'project':project,'error':str(e)})
    for issue,(project,dir_stamp,file_stamp) in known.items():
        path = hub.path/'projects'/project/'issues'/issue
        try:
            unchanged = dir_stamp == directory_mark(path/'events')
            if unchanged and (not check_event_files or file_stamp == event_mark(path/'events')):
                continue
            with hub.transaction():
                _,safe_path = hub.issue(issue)
                index_issue(hub,issue,safe_path)
        except (OSError,ValueError,TypeError,KeyError) as e:
            # A later compact query must never serve a summary known to be corrupt.
            if dir_stamp:
                with hub.transaction():
                    # A concurrent writer may already have repaired and reindexed it.
                    db.execute("UPDATE observation_index SET dir_mark='' WHERE issue=? AND dir_mark=? AND event_mark=?",
                               (issue,dir_stamp,file_stamp))
            errors.append({'project':project,'issue':issue,'error':str(e)})
    return errors


def alerts(state,count,consecutive,changed,now,stale,no_progress):
    flags = []
    if state['state'] == 'claimed':
        if now-(state.get('last_activity') or now) >= stale*60: flags.append('check_activity')
        if now-(state.get('last_progress') or now) >= no_progress*60: flags.append('review_method')
    if consecutive >= 2: flags.append('rethink_method')
    if count >= 3 and count > state.get('failure_reviewed_through',0): flags.append('needs_guidance')
    if state['state'] in ('needs_guidance','waiting_user','paused'): flags.append(state['state'])
    if state.get('legacy_status_unreviewed'): flags.append('legacy_status_unreviewed')
    if changed: flags.append('new_observations_since_submission')
    return sorted(set(flags))


def queue(hub, project=None, query=None, status=None, attention=False, errors=(), compact=False, report=False, todo=False):
    from feedback_workflow import metrics
    db = hub.db
    # Only the fields used by metrics() are read from the append-only workflow log.
    history = defaultdict(list)
    reviews = defaultdict(Counter)
    for row in db.execute(FAMILIES + """SELECT f.owner,e.id,e.action,
        json_extract(e.payload,'$.kind'),json_extract(e.payload,'$.result'),json_extract(e.payload,'$.attempt'),
        json_extract(e.payload,'$.decision'),coalesce(json_extract(e.payload,'$.repair_failed'),1)
        FROM workflow_events e JOIN family f ON f.issue=e.issue WHERE e.action IN ('attempt','review') ORDER BY e.seq"""):
        owner,eid,action,kind,result,attempt,decision,failed = row
        history[owner].append({'id':eid,'action':action,'payload':{
            'kind':kind,'result':result,'attempt':attempt,'decision':decision,'repair_failed':bool(failed)}})
        if action == 'review':
            reviews[owner][decision] += 1
    failures = {owner:metrics(events) for owner,events in history.items()}
    bases = defaultdict(list)
    for owner,basis in db.execute(FAMILIES+'SELECT f.owner,o.basis FROM family f JOIN observation_index o ON o.issue=f.issue'):
        bases[owner].extend(json.loads(basis))
    now = time.time()
    stale, no_progress = hub.setting('stale_minutes',30),hub.setting('no_progress_minutes',120)
    bad = {e['issue'] for e in errors if 'issue' in e}
    result = {'schema_version':2,'workflow_schema':1,'hub':str(hub.path),'root':str(hub.path),
              'status':'partial' if errors else 'complete','issues':[],'errors':list(errors),
              'observed_at':dt.datetime.now(dt.timezone.utc).isoformat()}
    suppressed = {'completed':0,'legacy_unreviewed':0}
    where, params = [], []
    if project:
        where.append('coalesce(a.project,i.project)=?')
        params.append(project)
    if status:
        where.append("json_extract(w.data,'$.state')=?")
        params.append(status)
    for term in (query or '').casefold().split():
        where.append('instr(o.search,?)>0')
        params.append(term)
    small = compact or report
    summary_expr = "json_array(json_extract(o.summary,'$.events'),json_extract(o.summary,'$.goal'))" if small else 'o.summary'
    state_expr = """json_object('state',json_extract(w.data,'$.state'),'owner',json_extract(w.data,'$.owner'),
        'last_activity',json_extract(w.data,'$.last_activity'),'last_progress',json_extract(w.data,'$.last_progress'),
        'failure_reviewed_through',json_extract(w.data,'$.failure_reviewed_through'),
        'legacy_status_unreviewed',json_extract(w.data,'$.legacy_status_unreviewed'))""" if small else 'w.data'
    sql = FAMILIES + f"""SELECT i.id,i.project,coalesce(a.project,i.project) AS logical,f.owner,{summary_expr},{state_expr},
        json_extract(w.data,'$.submission.basis'),o.first_at FROM issues i JOIN family f ON f.issue=i.id
        JOIN workflows w ON w.issue=f.owner JOIN observation_index o ON o.issue=i.id
        LEFT JOIN project_aliases a ON a.alias=i.project"""
    if where: sql += ' WHERE ' + ' AND '.join(where)
    sql += ' ORDER BY logical,i.id'
    current_bases = {}
    owners, states = set(),Counter()
    today = dt.date.today()
    observations = added = legacy = changed_done = 0
    for issue,physical,logical,owner,summary_raw,state_raw,submitted,first in db.execute(sql,params):
        if issue in bad: continue
        state = json.loads(state_raw)
        summary = json.loads(summary_raw)
        count, consecutive = failures.get(owner,(0,0))
        if submitted and owner not in current_bases:
            current_bases[owner] = hub.b.digest(hub.b.canonical(sorted(bases[owner])))
        flags = alerts(state,count,consecutive,bool(submitted and submitted!=current_bases[owner]),now,stale,no_progress)
        if todo:
            # Daily view only. Full list/search/show keep the complete history.
            if state['state']=='completed' and 'new_observations_since_submission' not in flags:
                suppressed['completed'] += 1; continue
            if state['state']=='unclaimed' and bool(state.get('legacy_status_unreviewed')):
                suppressed['legacy_unreviewed'] += 1; continue
        if attention and not flags and state['state'] != 'pending_review': continue
        if report:
            observations += summary[0]
            if first and dt.datetime.fromisoformat(first.replace('Z','+00:00')).astimezone().date() == today: added += 1
            if owner not in owners:
                owners.add(owner)
                states[state['state']] += 1
                legacy += int(state['state']=='unclaimed' and 'legacy_status_unreviewed' in flags)
                changed_done += int(state['state']=='completed' and 'new_observations_since_submission' in flags)
            result['issues'].append(issue)
            continue
        row = {'issue':issue,'project':logical,'canonical_issue':owner,'failure_count':count,'alerts':flags}
        if compact:
            row.update(events=summary[0],goal=summary[1],state=state['state'],owner=state['owner'])
        else:
            row.update(summary,root=str(hub.path/'projects'/physical),workflow=state,consecutive_failures=consecutive)
        result['issues'].append(row)
    if report:
        decisions = Counter({'approve':0,'reject':0})
        for owner in owners: decisions.update(reviews[owner])
        result.update(issues=len(result['issues']),repairs=len(owners),observations=observations,
                      added_today=added,states=dict(states),unclaimed_legacy=legacy,
                      unclaimed_current=states['unclaimed']-legacy,completed_with_new_observations=changed_done,
                      reviews=dict(decisions))
    elif todo:
        result['todo'] = suppressed
    return result


def human_report(data):
    states = data['states']
    lines = [f"反馈战报　{data['issues']} 条问题记录 · {data['repairs']} 个独立维修事项 · {data['observations']} 条观察",
             f"今日新增 {data['added_today']} 条问题记录",
             f"复核通过 {states.get('completed',0)} 个 · 待复核 {states.get('pending_review',0)} 个 · 返工 {states.get('rework',0)} 个 · 认领中 {states.get('claimed',0)} 个",
             f"待认领 {data['unclaimed_current']} 个，另有历史待核 {data['unclaimed_legacy']} 个",
             f"复核操作　通过 {data['reviews']['approve']} 次 · 打回 {data['reviews']['reject']} 次",
             f"已完成后收到新观察 {data['completed_with_new_observations']} 个"]
    for key,label in [('needs_guidance','待指导'),('waiting_user','等用户'),('paused','已暂停')]:
        if states.get(key): lines.append(f"{label} {states[key]} 个")
    if data['errors']: lines.append(f"当前统计覆盖已入账记录，另有 {len(data['errors'])} 条读取或同步异常。report --json 可查看详情。")
    return '\n'.join(lines)

"""Cooperative repair ownership and review, committed in one hub transaction.

Actor IDs identify real host/thread identities by convention. This is not an
authentication service or a filesystem write sandbox. Never kill an old owner.
"""
import datetime as dt
import os
from pathlib import Path
import shutil
import time
import uuid

from feedback_hub import required


def metrics(history):
    rejected={e['payload'].get('attempt') for e in history if e['action']=='review'
              and e['payload'].get('decision')=='reject' and e['payload'].get('repair_failed',True)}
    count=0; consecutive=0
    for event in history:
        d=event['payload']
        if event['action']!='attempt' or d.get('kind')!='repair': continue
        outcome='failed' if event['id'] in rejected else d.get('result')
        if outcome=='failed': count+=1; consecutive+=1
        elif outcome=='passed': consecutive=0
    return count,consecutive


def evidence(hub, data, required_files=True):
    paths=data.get('evidence',[])
    if not isinstance(paths,list) or (required_files and not paths):
        raise ValueError('evidence must contain existing local files (or a saved host-status observation)')
    result=[]; total=0
    for value in paths:
        if not isinstance(value,str): raise ValueError('evidence entries must be paths')
        p=Path(value).expanduser().resolve()
        if not p.is_file(): raise ValueError(f'evidence missing: {p}')
        if p.stat().st_size>hub.b.MAX_FILE: raise ValueError('workflow evidence exceeds 64 MiB; retain a bounded manifest with original links')
        total+=p.stat().st_size
        if total>hub.b.MAX_EVENT: raise ValueError('workflow evidence exceeds 512 MiB total')
        checksum=hub.b.file_digest(p); dest=hub.path/'workflow-evidence'/checksum
        if dest.is_symlink(): raise ValueError('unsafe workflow evidence path')
        if dest.exists():
            if hub.b.file_digest(dest)!=checksum: raise ValueError('workflow evidence integrity check failed')
        else:
            tmp=dest.with_name('.'+uuid.uuid4().hex+'.tmp')
            try:
                with p.open('rb') as inp,tmp.open('xb') as out:
                    shutil.copyfileobj(inp,out,1024*1024); out.flush(); os.fsync(out.fileno())
                if hub.b.file_digest(tmp)!=checksum: raise ValueError('evidence changed during capture')
                os.link(tmp,dest)
            finally: tmp.unlink(missing_ok=True)
        result.append({'path':str(p),'sha256':checksum,'archive':str(dest)})
    return result


def evidence_unchanged(hub, entries):
    for entry in entries:
        p=Path(entry['path'])
        if not p.is_file() or hub.b.file_digest(p)!=entry['sha256']:
            raise ValueError('submission evidence changed or missing; developer must withdraw and resubmit')


def owner(state,actor,token,states=('claimed',)):
    if state['state'] not in states: raise ValueError(f"issue state is {state['state']}, not writable")
    if not token or token!=state['token'] or actor!=state['owner']:
        raise ValueError('stale_claim: actor/token no longer owns this repair')


def scopes(data):
    values=required(data,'scope',list); result=[]
    for value in values:
        if not isinstance(value,str) or not Path(value).expanduser().is_absolute():
            raise ValueError('scope must contain absolute file/directory paths')
        result.append(str(Path(value).expanduser().resolve()))
    return sorted(set(result))


def scope_snapshot(hub,scope):
    """Freeze only the declared write set, never scan unrelated repository files."""
    result=[]; total=0; count=0
    for name in scope:
        p=Path(name)
        if p.is_symlink(): raise ValueError('write scope changed to a symlink')
        if not p.exists():
            result.append({'path':name,'kind':'absent'}); continue
        if p.is_file(): paths=[p]
        elif p.is_dir():
            paths=[]
            for base,dirs,files in os.walk(p,followlinks=False):
                for child in dirs+files:
                    if (Path(base)/child).is_symlink(): raise ValueError('scope contains symlinks; declare exact source files')
                paths.extend(Path(base)/f for f in files)
                if len(paths)>4096: raise ValueError('write scope too broad; declare affected files instead of repository/build trees')
            result.append({'path':name,'kind':'directory'})
        else: raise ValueError('write scope must be regular files/directories')
        for file in sorted(paths):
            count+=1; total+=file.stat().st_size
            if count>4096 or total>256*1024*1024: raise ValueError('write scope exceeds snapshot budget; narrow it to actual source files')
            result.append({'path':str(file),'kind':'file','sha256':hub.b.file_digest(file)})
    return result


def conflict_check(hub,issue,actor,scope,ignore=()):
    for row in hub.db.execute('SELECT issue,data FROM workflows'):
        if row['issue'] in ignore: continue
        if row['issue']==issue or hub.canonical(row['issue'])!=row['issue']: continue
        other=hub.state(row['issue'])
        if other['state'] not in ('claimed','pending_review') or other['owner']==actor: continue
        overlaps=[a for a in scope for b in other.get('scope',[])
                  if Path(a).is_relative_to(Path(b)) or Path(b).is_relative_to(Path(a))]
        if overlaps:
            raise ValueError(f"write_scope_conflict: issue={row['issue']} actor={other['owner']} paths={sorted(set(overlaps))}")


def new_claim(state,actor,scope,acceptance):
    state.update(state='claimed',owner=actor,token=uuid.uuid4().hex,
                 generation=state['generation']+1,last_activity=time.time(),last_progress=state.get('last_progress') or time.time(),
                 scope=scope,acceptance=acceptance,submission=None)


def operate(hub,action,requested,actor,token,data):
    if not isinstance(actor,str) or not actor.strip():
        raise ValueError('--actor must be the actual host/thread identity; do not invent a second reviewer identity')
    reserved={'evidence_snapshot','source_snapshot','claim_token','generation','basis','previous_owner',
              'previous_generation','previous_submission','reviewed_identity','at','id','checksum'}
    if reserved.intersection(data): raise ValueError('workflow provenance fields are generated by the tool, not input')
    issue=hub.canonical(requested); state=hub.state(issue); history=hub.history(issue)
    now=time.time(); extra={}; audit=dict(data)

    if action=='claim':
        if state['state'] not in ('unclaimed','rework'):
            raise ValueError(f"already_owned_or_held: state={state['state']} owner={state['owner']}; inspect, do not steal")
        scope=scopes(data); acceptance=required(data,'acceptance')
        if state.get('legacy_status_unreviewed'):
            required(data,'history_review')
            state['legacy_status_unreviewed']=False
        conflict_check(hub,issue,actor,scope)
        new_claim(state,actor,scope,acceptance)
        audit.update(scope=scope,acceptance=acceptance,generation=state['generation'])
        extra.update(actor=actor,token=state['token'])

    elif action=='check':
        owner(state,actor,token)
        return {'issue':requested,'canonical_issue':issue,'writable':True,'actor':actor,
                'generation':state['generation'],'scope':state['scope'],
                'note':'check before edits; this token does not lock source files'}

    elif action=='progress':
        owner(state,actor,token); required(data,'summary')
        audit['evidence_snapshot']=evidence(hub,data)
        substantive=data.get('substantive',True)
        if not isinstance(substantive,bool): raise ValueError('substantive must be a boolean')
        state['last_activity']=now
        if substantive: state['last_progress']=now

    elif action=='attempt':
        owner(state,actor,token)
        for key in ('hypothesis','change'): required(data,key)
        required(data,'identity',dict)
        if data.get('kind') not in ('repair','environment','verification'): raise ValueError('kind must be repair/environment/verification')
        if data.get('result') not in ('passed','failed','inconclusive'): raise ValueError('result must be passed/failed/inconclusive')
        audit['evidence_snapshot']=evidence(hub,data)
        audit['generation']=state['generation']
        audit['claim_token']=token
        if data['result']=='passed': audit['source_snapshot']=scope_snapshot(hub,state['scope'])
        eid=hub.record(issue,actor,action,audit); extra['attempt']=eid
        state['last_activity']=now
        if data['kind']=='repair' and data['result']=='passed': state['last_progress']=now
        failures,_=metrics(hub.history(issue))
        if failures>=3 and failures>state.get('failure_reviewed_through',0):
            state.update(state='needs_guidance',hold_reason='Repeated substantive failures; review method before another repair')
        hub.save_state(issue,state)
        return {'issue':requested,'canonical_issue':issue,'state':state['state'],'event':eid,
                'attempt':eid,'failure_count':failures}

    elif action=='submit':
        owner(state,actor,token)
        attempt=required(data,'attempt'); required(data,'summary'); required(data,'identity',dict)
        for key in ('source_fix','sdk_inclusion','consumer_verification'): required(data,key)
        if not isinstance(data.get('remaining'),list): raise ValueError('remaining must be an explicit list')
        match=next((e for e in history if e['id']==attempt and e['action']=='attempt'),None)
        if (not match or match['actor']!=actor or match['payload'].get('generation')!=state['generation']
                or match['payload'].get('claim_token')!=token):
            raise ValueError('submission must reference this claim generation\'s repair/verification attempt')
        if match['payload'].get('result')!='passed': raise ValueError('failed/inconclusive attempts cannot be submitted as repaired')
        snapshot=scope_snapshot(hub,state['scope'])
        if snapshot!=match['payload'].get('source_snapshot'): raise ValueError('source changed since successful attempt; verify the changed boundary first')
        evidence_unchanged(hub,match['payload']['evidence_snapshot'])
        proof=evidence(hub,data)
        submission=uuid.uuid4().hex
        state['submission']={**data,'id':submission,'actor':actor,'generation':state['generation'],
                             'evidence_snapshot':proof,'basis':hub.observation_basis(issue),'at':now}
        state['submission']['source_snapshot']=snapshot
        state.update(state='pending_review',last_activity=now,last_progress=now)
        audit=dict(state['submission']); extra['submission']=submission

    elif action=='review':
        if state['state']!='pending_review': raise ValueError('issue is not pending review')
        submitted=state['submission']
        if data.get('submission')!=submitted['id']: raise ValueError('stale_submission')
        implementers={e['actor'] for e in history if e['action'] in ('claim','handoff','attempt')}
        if actor in implementers: raise ValueError('independent_review_required: repair actors cannot approve or reject their own delivery')
        if data.get('decision') not in ('approve','reject'): raise ValueError('review decision must be approve/reject')
        required(data,'reason'); audit['evidence_snapshot']=evidence(hub,data)
        if data['decision']=='approve':
            evidence_unchanged(hub,submitted['evidence_snapshot'])
            if submitted['source_snapshot']!=scope_snapshot(hub,state['scope']):
                raise ValueError('source changed since submission; review the actual updated delivery')
            if submitted['basis']!=hub.observation_basis(issue): raise ValueError('observations changed since submission; review updated delivery')
            state['state']='completed'
        else:
            state.update(state='rework',owner=None,token=None)
        audit['attempt']=submitted['attempt']
        audit['repair_failed']=data.get('repair_failed',True)
        if not isinstance(audit['repair_failed'],bool): raise ValueError('repair_failed must be a boolean')
        audit['reviewed_identity']=submitted['identity']; audit['acceptance']=state['acceptance']
        state['last_activity']=now

    elif action=='release':
        owner(state,actor,token,('claimed','pending_review'))
        required(data,'reason')
        state.update(state='unclaimed',owner=None,token=None,submission=None,last_activity=now)

    elif action=='reopen':
        if state['state']!='completed': raise ValueError('only a completed issue can be reopened; use the current repair/review flow')
        required(data,'reason'); required(data,'identity',dict)
        audit['evidence_snapshot']=evidence(hub,data)
        audit['previous_submission']=state['submission']['id']
        state.update(state='rework',owner=None,token=None,submission=None,last_activity=now)

    elif action=='hold':
        owner(state,actor,token,('claimed','pending_review'))
        if data.get('kind') not in ('needs_guidance','waiting_user','paused'): raise ValueError('unknown hold kind')
        required(data,'reason')
        state.update(state=data['kind'],hold_reason=data['reason'],last_activity=now)

    elif action=='guide':
        if state['state'] not in ('needs_guidance','waiting_user','paused'): raise ValueError('issue is not awaiting guidance')
        implementers={e['actor'] for e in history if e['action'] in ('claim','handoff','attempt')}
        if actor in implementers: raise ValueError('guidance must come from an independent thread/user identity')
        if data.get('decision') not in ('resume','keep_waiting'): raise ValueError('guidance decision must be resume/keep_waiting')
        required(data,'reason'); required(data,'plan'); audit['evidence_snapshot']=evidence(hub,data)
        if data['decision']=='resume':
            if state['state'] in ('paused','waiting_user') and data.get('user_authorization') is not True:
                raise ValueError('explicit user decision required; attach its evidence and user_authorization=true')
            state.update(state='unclaimed',owner=None,token=None,submission=None,
                         failure_reviewed_through=metrics(history)[0],last_activity=now)

    elif action=='handoff':
        if state['state']!='claimed' or not token or token!=state['token']: raise ValueError('stale_claim_or_held')
        if actor==state['owner']: raise ValueError('use progress to renew your own claim')
        required(data,'reason')
        if data.get('thread_state') not in ('closed','stopped','completed') or data.get('tasks_state') not in ('none','stopped'):
            raise ValueError('inactivity_unconfirmed: inspect actual thread and owned jobs; timeout alone is insufficient')
        checked=dt.datetime.fromisoformat(required(data,'checked_at').replace('Z','+00:00'))
        if checked.tzinfo is None: raise ValueError('checked_at must include timezone')
        when=checked.timestamp()
        if when<state['last_activity'] or when>now+5 or now-when>300:
            raise ValueError('stale_activity_check: recheck the old owner after its last activity, within five minutes')
        audit['evidence_snapshot']=evidence(hub,data)
        conflict_check(hub,issue,actor,state['scope'])
        audit['previous_owner']=state['owner']; audit['previous_generation']=state['generation']
        new_claim(state,actor,state['scope'],state['acceptance'])
        audit['generation']=state['generation']; extra.update(actor=actor,token=state['token'])

    elif action=='handoff-batch':
        raise ValueError('handoff-batch is invoked through handoff_batch, not operate')
    elif action=='link':
        target=hub.canonical(required(data,'target')); relation=required(data,'relation'); required(data,'reason')
        if relation not in ('same_fix','related','affected'): raise ValueError('relation must be same_fix/related/affected')
        if target==issue: raise ValueError('self link or cycle')
        if relation=='same_fix':
            if requested!=issue: raise ValueError('source is already linked to a repair owner')
            if state['state'] not in ('unclaimed','rework') or hub.state(target)['state'] not in ('unclaimed','rework'):
                raise ValueError('release/resolve active deliveries before grouping same_fix; use related meanwhile')
        hub.db.execute('INSERT INTO links VALUES(?,?,?,?,?,?)',(requested,target,relation,data['reason'],actor,now))
        audit['target']=target
        eid=hub.record(requested,actor,action,audit)
        return {'issue':requested,'canonical_issue':hub.canonical(requested),'event':eid,'relation':relation}

    else: raise ValueError('unsupported workflow action')

    eid=hub.record(issue,actor,action,audit)
    if action=='review' and data['decision']=='reject':
        failures,_=metrics(hub.history(issue))
        if failures>=3 and failures>state.get('failure_reviewed_through',0):
            state.update(state='needs_guidance',hold_reason='Repeated repair failures found in independent review')
    hub.save_state(issue,state)
    return {'issue':requested,'canonical_issue':issue,'state':state['state'],'event':eid,**extra}


def handoff_batch(hub, actor, data):
    """Atomically transfer one stopped owner's overlapping claim group.

    Only conflicts between members validated in this batch are ignored; any
    claimed/pending_review issue outside the batch still blocks the transfer.
    """
    if not isinstance(actor, str) or not actor.strip():
        raise ValueError('--actor must be the actual host/thread identity; do not invent a second reviewer identity')
    reserved = {'evidence_snapshot', 'source_snapshot', 'claim_token', 'generation', 'basis',
                'previous_owner', 'previous_generation', 'previous_submission',
                'reviewed_identity', 'at', 'id', 'checksum'}
    if reserved.intersection(data):
        raise ValueError('workflow provenance fields are generated by the tool, not input')
    items = required(data, 'issues', list)
    if not items or len(items) > 64:
        raise ValueError('issues must list 1..64 members')
    required(data, 'reason')
    if data.get('thread_state') not in ('closed', 'stopped', 'completed') or \
            data.get('tasks_state') not in ('none', 'stopped'):
        raise ValueError('inactivity_unconfirmed: inspect actual thread and owned jobs; timeout alone is insufficient')
    checked = dt.datetime.fromisoformat(required(data, 'checked_at').replace('Z', '+00:00'))
    if checked.tzinfo is None:
        raise ValueError('checked_at must include timezone')
    when = checked.timestamp(); now = time.time()
    if when > now + 5 or now - when > 300:
        raise ValueError('stale_activity_check: recheck the old owner after its last activity, within five minutes')
    members = []; seen = set()
    for item in items:
        if not isinstance(item, dict) or set(item) - {'issue', 'token'}:
            raise ValueError('issues entries must provide exactly issue and token')
        issue = hub.canonical(required(item, 'issue'))
        token = required(item, 'token')
        if issue in seen:
            raise ValueError(f'duplicate issue in batch: {issue}')
        seen.add(issue); members.append((issue, token))
    states = {}; owners = set()
    for issue, token in members:
        state = hub.state(issue)
        if state['state'] != 'claimed':
            raise ValueError(f'issue {issue} is {state["state"]}, not claimed')
        if not token or token != state.get('token'):
            raise ValueError(f'stale_claim: token does not match for {issue}')
        if actor == state['owner']:
            raise ValueError('use progress to renew your own claim')
        if when < (state.get('last_activity') or 0):
            raise ValueError(f'stale_activity_check: recheck owner activity for {issue}')
        owners.add(state['owner']); states[issue] = state
    if len(owners) != 1:
        raise ValueError('handoff-batch requires a single previous owner')
    proof = evidence(hub, data)
    for issue, _token in members:
        conflict_check(hub, issue, actor, states[issue]['scope'], ignore=seen)
    results = []
    for issue, _token in members:
        state = hub.state(issue)
        audit = dict(data)
        audit['previous_owner'] = state['owner']
        audit['previous_generation'] = state['generation']
        audit['evidence_snapshot'] = proof
        audit['batch'] = [member for member, _ in members]
        new_claim(state, actor, state['scope'], state['acceptance'])
        audit['generation'] = state['generation']
        audit['scope'] = state['scope']
        audit['acceptance'] = state['acceptance']
        eid = hub.record(issue, actor, 'handoff', audit)
        hub.save_state(issue, state)
        results.append({'issue': issue, 'state': state['state'], 'token': state['token'],
                        'generation': state['generation'], 'event': eid})
    return {'actor': actor, 'previous_owner': next(iter(owners)), 'batch_size': len(results), 'issues': results}

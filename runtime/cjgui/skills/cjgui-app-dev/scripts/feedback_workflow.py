"""Cooperative repair ownership and review, committed in one hub transaction.

Actor IDs identify real host/thread identities by convention. This is not an
authentication service or a filesystem write sandbox. Never kill an old owner.
"""
import datetime as dt
import json
import os
from pathlib import Path
import re
import shutil
import time
import uuid

import feedback_projects as projects
from feedback_hub import Hub, hub_root, required

# Executable input skeletons for `feedback.py template NAME`. Every field is read by
# operate() below. Values in <...> are placeholders, 0 is never a valid generation, and
# the token travels as --token: the parser refuses anything that was not replaced.
TEMPLATES = {
    'claim': {
        'scope': ['<写集内文件或目录的绝对路径>'],
        'acceptance': '原反例不再失败；正常消费正文/版本读回相等；本轮SDK与平台范围明确'},
    'amend-scope': {
        'scope': ['<新的写集文件或目录的绝对路径>'],
        'reason': '实验后确认问题位于新的责任入口',
        'expected_generation': 0},
    'attempt': {
        'hypothesis': '本轮根因假设及依据',
        'change': '实际修改或区分实验，原反例与修后表现',
        'kind': 'repair',
        'result': 'passed',
        'identity': {'source': '实际源码/产物身份'},
        'evidence': ['<证据文件的绝对路径>']},
    'submit': {
        'attempt': '<passed attempt 返回的 ID>',
        'summary': '实际解决的问题',
        'identity': {'source': '源码身份', 'build': '产物身份'},
        'evidence': ['<受影响回归原件的绝对路径>', '<本轮交付说明的绝对路径>'],
        'source_fix': 'fixed：责任位置和版本',
        'sdk_inclusion': 'included：具体包；或明确 pending / not_applicable 及原因',
        'consumer_verification': '具体场景、版本、实际结果与未验范围',
        'remaining': []},
    'review': {
        'submission': '<submit 返回的 submission ID>',
        'decision': 'approve',
        'reason': '核对了哪些原件与适用条件，是否满足认领时的验收范围',
        'evidence': ['<独立复核结果的绝对路径>']},
    'progress': {
        'summary': '可区分实验排除了缓存假设，下一步检查投影',
        'evidence': ['<实验结果的绝对路径>'],
        'substantive': True},
    'hold': {
        'kind': 'needs_guidance',
        'reason': '具体阻塞：已排除的假设、待决定的取舍与所需证据'},
    'guide': {
        'decision': 'resume',
        'reason': '新依据',
        'plan': '完整接续思路',
        'evidence': ['<指导原件的绝对路径>']},
}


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


def evidence(hub, data, sections=None, required_files=True):
    sections=sections or {}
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
        entry={'path':str(p),'sha256':checksum,'archive':str(dest)}
        # The section is read from the archived bytes, so the frozen text always
        # belongs to the whole file that was captured with it.
        if str(p) in sections: entry['section']=read_section(hub,dest,sections[str(p)],p)
        result.append(entry)
    return result


def evidence_unchanged(hub, entries):
    for entry in entries:
        p=Path(entry['path'])
        if not p.is_file():
            raise ValueError('submission evidence changed or missing; developer must withdraw and resubmit')
        if entry.get('section'):
            # Only the declared section must still match; the rest of a shared document may move on.
            if section_digest(hub,p,entry['section']['selector'])!=entry['section']['sha256']:
                raise ValueError('declared section of the submission evidence changed; developer must withdraw and resubmit')
            continue
        if hub.b.file_digest(p)!=entry['sha256']:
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


MAX_SECTION=256*1024
SECTION_FORM='sections must map an absolute file path to {"headings":[outer headings..., target]} or {"anchor":"id"}'
HEADING=re.compile(r'^ {0,3}(#{1,6})(?:[ \t]+(.*?))?[ \t]*$')
CLOSING=re.compile(r'[ \t]+#+[ \t]*$')
ANCHOR=re.compile(r'^<a\s+(?:id|name)=["\']([^"\']+)["\']\s*(?:>\s*</a>|/>)$',re.I)
FENCE_START=re.compile(r'^ {0,3}(?:(?P<marker>[-+*]|[0-9]{1,9}[.)]) {1,4})?(?P<delimiter>`{3,}|~{3,})')
FENCE_END=re.compile(r'^ {0,3}(`{3,}|~{3,})[ \t]*$')
HTML_RAW=re.compile(r'^ {0,3}<(script|pre|style|textarea)(?=[ \t>]|$)',re.I)
HTML_BLOCK=re.compile(r'^ {0,3}</?(?:address|article|aside|base|basefont|blockquote|body|caption|center|col|colgroup|dd|details|dialog'
                      r'|dir|div|dl|dt|fieldset|figcaption|figure|footer|form|frame|frameset|h[1-6]|head|header|hr|html|iframe|legend'
                      r'|li|link|main|menu|menuitem|nav|noframes|ol|optgroup|option|p|param|search|section|summary|table|tbody|td|tfoot'
                      r'|th|thead|title|tr|track|ul)(?=[ \t/>]|$)',re.I)
HTML_LONE=re.compile(
    r'^ {0,3}(?:<[A-Za-z][A-Za-z0-9-]*'
    r'(?:[ \t]+[A-Za-z_:][A-Za-z0-9_.:-]*(?:[ \t]*=[ \t]*'
    r'(?:[^ \t\r\n"\'=<>`]+|"[^"]*"|\'[^\']*\'))?)*[ \t]*/?>'
    r'|</[A-Za-z][A-Za-z0-9-]*[ \t]*>)[ \t]*$')
RULE=re.compile(r'^ {0,3}([-*_])([ \t]*\1){2,}[ \t]*$')
MARKDOWN=('.md', '.markdown')


def html_block(line, prose):
    """How an HTML block opening on this line ends (CommonMark 0.31 §4.6), or None.

    'blank' is returned for the kinds a blank line closes; the others close on a line
    holding the returned text. A lone tag (the last kind) cannot interrupt a paragraph.
    """
    bare=line.lstrip()
    raw=HTML_RAW.match(line)
    if raw: return ('</'+raw[1].lower()+'>')
    if bare.startswith('<!--'): return '-->'
    if bare.startswith('<?'): return '?>'
    if bare.startswith('<![CDATA['): return ']]>'
    if re.match(r'^ {0,3}<![A-Za-z]', line): return '>'
    if HTML_BLOCK.match(line): return 'blank'
    if not prose and HTML_LONE.match(line): return 'blank'
    return None


def outline(text):
    """The lines plus every heading (line, level, title, direct parent titles) and
    anchor id of a document read as stored.

    Only Markdown structure counts. Fenced code and HTML blocks, comments included,
    hold no headings or anchors however they are indented (up to three spaces), so a
    `#` or an <a id> inside an example never ends a section. Each line keeps its own
    ending; nothing here rewrites the bytes of the file.
    """
    lines=text.split('\n'); marks=[]; parents=[]; fence=None; html=None; prose=False
    for number,line in enumerate(lines):
        bare=line.rstrip('\r'); stripped=bare.strip()
        # Measure indentation in columns. The original lines remain the snapshot bytes.
        block_line = bare.expandtabs(4)
        if fence:
            delimiter, margin = fence
            if not stripped or block_line.startswith(margin):
                closed = FENCE_END.match(block_line[len(margin):])
                if closed and closed[1].startswith(delimiter):
                    fence = None
                continue
            # A nonblank line outside the list item also ends its fence. Parse that line normally.
            fence = None
        if html is not None:
            if html=='blank':
                if not stripped: html=None
            elif html in bare.lower(): html=None
            continue
        opened = FENCE_START.match(block_line)
        # The info string of a backtick fence may not contain a backtick; a tilde fence's may.
        if opened and not (opened['delimiter'][0]=='`' and '`' in block_line[opened.end():]):
            margin = ' ' * opened.start('delimiter') if opened['marker'] else ''
            fence = (opened['delimiter'], margin)
            prose = False
            continue
        block=html_block(bare, prose)
        if block:
            # A block may already close on the line that opens it.
            if block!='blank' and block in bare.lower(): continue
            html=block; prose=False; continue
        if not stripped:
            prose=False; continue
        if RULE.match(bare):
            prose=False; continue
        match=HEADING.match(bare)
        if match:
            level=len(match[1]); title=CLOSING.sub('',(match[2] or '').rstrip())
            while parents and parents[-1][0]>=level: parents.pop()
            marks.append(('heading',number,level,title,tuple(parent[1] for parent in parents)))
            parents.append((level,title)); prose=False; continue
        anchor=ANCHOR.match(stripped)
        if anchor: marks.append(('anchor',number,anchor[1]))
        # An indented line is code or a lazy continuation; either way no new paragraph opens.
        if not bare.startswith(('    ','\t')): prose=True
    return lines,marks


def extract_section(text, selector, name):
    """The text of the one section `selector` names, or a ValueError saying why it cannot.

    A heading path names a heading below its direct parent headings; that section runs
    to the next heading of equal or higher level. An anchor names one <a id> line and
    covers the heading directly after it, or runs to the next heading of any level.
    Line numbers take no part, so lines added elsewhere leave the section unchanged.
    Trailing blank lines before the next heading are not part of the section.
    """
    lines,marks=outline(text)
    if 'headings' in selector:
        path=tuple(selector['headings'])
        # The path lists the target and, optionally, its direct parents from any level up.
        found=[(m[1],m[2]) for m in marks if m[0]=='heading' and m[3]==path[-1] and m[4][len(m[4])-len(path)+1:]==path[:-1]]
        if not found: raise ValueError(f'section not found in {name}: no heading has the path {list(path)}')
        if len(found)>1:
            raise ValueError(f'ambiguous section in {name}: {len(found)} headings have the path {list(path)}; declare a longer path or an anchor')
        start,level=found[0]; body=start+1
    else:
        anchor=selector['anchor']
        found=[m[1] for m in marks if m[0]=='anchor' and m[2]==anchor]
        if not found: raise ValueError(f'section not found in {name}: anchor {anchor!r} does not exist')
        if len(found)>1: raise ValueError(f'ambiguous section in {name}: anchor {anchor!r} appears {len(found)} times')
        start=found[0]
        following=next((m for m in marks if m[0]=='heading' and m[1]>start),None)
        led=following and not any(line.strip() for line in lines[start+1:following[1]])
        body,level=(following[1]+1,following[2]) if led else (start+1,7)
    end=next((m[1] for m in marks if m[0]=='heading' and m[1]>=body and m[2]<=level),len(lines))
    while end>start and not lines[end-1].strip(): end-=1
    content='\n'.join(lines[start:end])
    # The endings between the section's lines are its bytes; the last line's own is not.
    return content[:-1] if content.endswith('\r') else content


def stored_text(file):
    """The file as stored, without newline translation: read as text, CRLF would turn
    into LF and the snapshot would no longer be the bytes that passed. A UTF-8 byte
    order mark is dropped; it is the encoding's signature, not the first heading's text."""
    return file.read_bytes().decode('utf-8-sig')


def read_section(hub, file, selector, name=None):
    """Selector, digest and original text of one section, as it is on the disk now."""
    name=name or file
    content=extract_section(stored_text(file),selector,name)
    if len(content.encode('utf-8'))>MAX_SECTION:
        raise ValueError(f'declared section of {name} exceeds {MAX_SECTION//1024} KiB; declare a smaller heading or freeze the whole file')
    return {'selector':selector,'sha256':hub.b.digest(content.encode('utf-8')),'content':content}


def section_digest(hub, file, selector):
    return hub.b.digest(extract_section(stored_text(file),selector,file).encode('utf-8'))


def declared_sections(data):
    """Explicit per-file section selectors from the input.

    Sections carve up shared Markdown state documents and nothing else: headings and
    anchors only mean something there. A selector on any other file could only weaken
    its whole-file check, so it is refused outright instead of being honoured or ignored.
    Without a declaration every file, Markdown included, keeps its whole-file check.
    """
    value=data.get('sections')
    if value is None: return {}
    if not isinstance(value,dict) or not value: raise ValueError(SECTION_FORM)
    result={}
    for name,selector in value.items():
        if not isinstance(name,str) or not Path(name).expanduser().is_absolute(): raise ValueError(SECTION_FORM)
        file=str(Path(name).expanduser().resolve())
        if Path(file).suffix.lower() not in MARKDOWN:
            raise ValueError('sections apply only to shared Markdown state documents (.md/.markdown): '
                             f'{file} keeps whole-file verification')
        if isinstance(selector,dict) and set(selector)=={'headings'} and isinstance(selector['headings'],list) \
                and selector['headings'] and all(isinstance(t,str) and t.strip() for t in selector['headings']):
            result[file]={'headings':list(selector['headings'])}
        elif isinstance(selector,dict) and set(selector)=={'anchor'} and isinstance(selector['anchor'],str) \
                and selector['anchor'].strip():
            result[file]={'anchor':selector['anchor']}
        else: raise ValueError(SECTION_FORM)
    return result


def in_write_set(path, scope):
    return any(Path(path)==Path(entry) or Path(path).is_relative_to(Path(entry)) for entry in scope)


def check_sections(sections, data, scope):
    """Every declared section must be verified by this operation: listed as evidence,
    or (for an attempt) a regular file inside the claimed write set."""
    listed=data.get('evidence')
    evidence_paths={str(Path(v).expanduser().resolve()) for v in listed if isinstance(v,str)} if isinstance(listed,list) else set()
    stray=[path for path in sections if path not in evidence_paths and not in_write_set(path,scope)]
    if stray:
        raise ValueError('sections may only declare files listed as evidence or inside the claimed write set: '
                         +', '.join(sorted(stray)))


def snapshot_sections(snapshot):
    """The explicit selectors a frozen write-set snapshot was taken with."""
    return {entry['path']:entry['section']['selector'] for entry in snapshot or [] if 'section' in entry}


def scope_snapshot(hub,scope,sections=None):
    """Freeze only the declared write set, never scan unrelated repository files.

    A file with an explicit section selector freezes that section's selector, original
    text and digest instead of the whole file, so other sections of a shared document
    may change while this one is verified.
    """
    sections=sections or {}
    result=[]; total=0; count=0; frozen=set()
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
            if str(file) in sections:
                frozen.add(str(file))
                result.append({'path':str(file),'kind':'file','section':read_section(hub,file,sections[str(file)])})
            else:
                result.append({'path':str(file),'kind':'file','sha256':hub.b.file_digest(file)})
    stray=sorted(path for path in sections if path not in frozen and in_write_set(path,scope))
    if stray: raise ValueError('sections names files that are not regular files of the write set: '+', '.join(stray))
    return result


def paths_overlap(left,right):
    """The one matcher used by claim-time conflicts and read-only who-owns."""
    a,b=Path(left),Path(right)
    return a.is_relative_to(b) or b.is_relative_to(a)


def conflict_check(hub,issue,actor,scope,ignore=()):
    for row in hub.db.execute('SELECT issue,data FROM workflows'):
        if row['issue'] in ignore: continue
        if row['issue']==issue or hub.canonical(row['issue'])!=row['issue']: continue
        other=hub.state(row['issue'])
        if other['state'] not in ('claimed','pending_review') or other['owner']==actor: continue
        overlaps=[a for a in scope for b in other.get('scope',[]) if paths_overlap(a,b)]
        if overlaps:
            raise ValueError(f"write_scope_conflict: issue={row['issue']} actor={other['owner']} paths={sorted(set(overlaps))}")


def who_owns(backend,path,project=None,hub_path=None):
    """Read-only: which effective claims conflict with this file or directory.

    Never returns claim tokens; the result is safe to paste into a task update.
    An existing ledger is opened read-only. When there is none, or one this query
    cannot read, that is reported: nothing is created, upgraded or chmod'ed.
    """
    raw=Path(path).expanduser()
    if not raw.is_absolute(): raise ValueError('--path must be an absolute file/directory path')
    query=raw.resolve()
    hub=Hub.readonly(backend,hub_path)
    if hub is None:
        return {'path':str(query),'owners':[],
                'note':f'no feedback ledger exists at {hub_root(hub_path)}; this query created nothing'}
    try:
        return {'path':str(query),'owners':owners_of(hub,query,project)}
    finally: hub.close()


def owners_of(hub, query, project=None):
    selected=projects.logical(hub.db,project) if project else None
    if selected and not hub.db.execute('SELECT 1 FROM projects WHERE id=?',(selected,)).fetchone():
        raise ValueError('unknown project')
    owners=[]
    for row in hub.db.execute('SELECT w.issue,w.data,i.project FROM workflows w JOIN issues i ON i.id=w.issue'):
        state=json.loads(row['data'])
        if state['state'] not in ('claimed','pending_review'): continue
        if hub.canonical(row['issue'])!=row['issue']: continue
        logical=projects.logical(hub.db,row['project'])
        if selected and logical!=selected: continue
        matched=sorted({scope for scope in state.get('scope',[]) if paths_overlap(query,scope)})
        if matched:
            owners.append({'issue':row['issue'],'project':logical,'actor':state.get('owner'),
                           'state':state['state'],'generation':state.get('generation'),
                           'matched_paths':matched})
    return sorted(owners,key=lambda item:item['issue'])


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
    sections=declared_sections(data)
    if sections:
        # Only an operation that verifies those files may declare sections of them.
        if action=='attempt': check_sections(sections,data,state.get('scope',[]))
        elif action in ('progress','submit','review','reopen','guide','handoff'): check_sections(sections,data,[])
        else: raise ValueError('sections are declared with evidence-bearing actions such as attempt, submit or review')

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
        extra.update(actor=actor,token=state['token'],generation=state['generation'],scope=state['scope'])

    elif action=='amend-scope':
        owner(state,actor,token,('claimed',))
        new_scope=scopes(data); reason=required(data,'reason')
        expected=data.get('expected_generation')
        if isinstance(expected,bool) or not isinstance(expected,int) or expected<1:
            raise ValueError('expected_generation must be the integer returned by claim/check')
        if expected!=state['generation']:
            # The amendment that produced the current generation may have lost its
            # response. The identical request is reported, not applied a second time;
            # any other request from an old generation is stale.
            replayed=next((e for e in history if e['action']=='amend-scope' and e['actor']==actor
                           and e['payload'].get('changed') is True
                           and e['payload'].get('generation')==state['generation']
                           and e['payload'].get('previous_generation')==expected
                           and e['payload'].get('scope')==new_scope
                           and e['payload'].get('reason')==reason),None)
            if not replayed:
                raise ValueError(f"stale_amendment: expected generation {expected}, current {state['generation']}")
            return {'issue':requested,'canonical_issue':issue,'state':state['state'],'event':replayed['id'],
                    'changed':False,'replayed':True,'generation':state['generation'],'scope':state['scope']}
        previous=list(state.get('scope',[]))
        changed=new_scope!=previous
        if changed: conflict_check(hub,issue,actor,new_scope)
        audit.update(scope=new_scope,previous_scope=previous,reason=reason,changed=changed)
        if changed:
            state['scope']=new_scope
            # A real write-set change starts a new claim generation so an earlier
            # passed verification (including A -> B -> A) cannot be submitted.
            state['generation']=state['generation']+1
        state['last_activity']=now
        audit['generation']=state['generation']; audit['previous_generation']=expected
        extra.update(changed=changed,generation=state['generation'],scope=state['scope'])

    elif action=='check':
        owner(state,actor,token)
        return {'issue':requested,'canonical_issue':issue,'writable':True,'actor':actor,
                'generation':state['generation'],'scope':state['scope'],
                'note':'check before edits; this token does not lock source files'}

    elif action=='progress':
        owner(state,actor,token); required(data,'summary')
        audit['evidence_snapshot']=evidence(hub,data,sections)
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
        audit['evidence_snapshot']=evidence(hub,data,sections)
        audit['generation']=state['generation']
        audit['claim_token']=token
        if data['result']=='passed': audit['source_snapshot']=scope_snapshot(hub,state['scope'],sections)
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
        # The write set is re-read by the selectors the passed attempt froze.
        frozen=match['payload'].get('source_snapshot')
        snapshot=scope_snapshot(hub,state['scope'],snapshot_sections(frozen))
        if snapshot!=frozen: raise ValueError('source changed since successful attempt; verify the changed boundary first')
        evidence_unchanged(hub,match['payload']['evidence_snapshot'])
        proof=evidence(hub,data,sections)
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
        required(data,'reason'); audit['evidence_snapshot']=evidence(hub,data,sections)
        if data['decision']=='approve':
            evidence_unchanged(hub,submitted['evidence_snapshot'])
            if submitted['source_snapshot']!=scope_snapshot(hub,state['scope'],snapshot_sections(submitted['source_snapshot'])):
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
        audit['evidence_snapshot']=evidence(hub,data,sections)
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
        required(data,'reason'); required(data,'plan'); audit['evidence_snapshot']=evidence(hub,data,sections)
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
        audit['evidence_snapshot']=evidence(hub,data,sections)
        conflict_check(hub,issue,actor,state['scope'])
        audit['previous_owner']=state['owner']; audit['previous_generation']=state['generation']
        new_claim(state,actor,state['scope'],state['acceptance'])
        audit['generation']=state['generation']; extra.update(actor=actor,token=state['token'],
                                                                 generation=state['generation'],scope=state['scope'])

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
    sections = declared_sections(data)
    check_sections(sections, data, [])
    proof = evidence(hub, data, sections)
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

"""Resolve linked worktrees without moving historical issue directories."""
import hashlib
import os
from pathlib import Path
import re
import subprocess

SCHEMA = '''
CREATE TABLE IF NOT EXISTS git_members(path TEXT PRIMARY KEY, project TEXT NOT NULL,
  common_dir TEXT, member TEXT, main_tree INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS git_member_identity ON git_members(common_dir, member);
CREATE TABLE IF NOT EXISTS project_aliases(alias TEXT PRIMARY KEY REFERENCES projects(id),
  project TEXT NOT NULL REFERENCES projects(id));
'''


def path_id(app):
    slug = re.sub('[^a-z0-9]+', '-', app.name.lower()).strip('-')[:35] or 'app'
    return slug + '-' + hashlib.sha256(str(app).encode()).hexdigest()[:12]


def stable_id(app, identity):
    common, member, _ = identity
    if not common:
        return path_id(app)
    # Linked worktrees share this directory even when the first report is made
    # in a detached worktree. Preserve the historical main-checkout ID for .git.
    key = Path(common)
    if key.name == '.git':
        return path_id(key.parent/member)
    return path_id(key/member)


def git_member(app):
    env = {k:v for k,v in os.environ.items() if k not in ('GIT_DIR','GIT_WORK_TREE','GIT_COMMON_DIR')}
    try:
        proc = subprocess.run(['git','--no-optional-locks','-C',str(app),'rev-parse',
                               '--path-format=absolute','--git-common-dir','--show-toplevel','--absolute-git-dir'],
                              capture_output=True, text=True, env=env, timeout=3)
        if proc.returncode == 0:
            common, top, private = map(Path, proc.stdout.rstrip('\n').split('\n'))
            return str(common.resolve()), app.relative_to(top.resolve()).as_posix(), common.resolve() == private.resolve()
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return None, None, False


def logical(db, project):
    row = db.execute('SELECT project FROM project_aliases WHERE alias=?',(project,)).fetchone()
    return row[0] if row else project


def refresh(db):
    """Old tools may register another absolute path between invocations."""
    missing = db.execute('''SELECT a.path,a.project FROM app_paths a LEFT JOIN git_members g
        ON g.path=a.path AND g.project=a.project WHERE g.path IS NULL ORDER BY a.path''').fetchall()
    if not missing:
        return
    for path, project in missing:
        common, member, main = git_member(Path(path))
        db.execute('INSERT OR REPLACE INTO git_members VALUES(?,?,?,?,?)',(path,project,common,member,main))
    groups = {}
    auto = set()
    for path, project, common, member, main in db.execute('SELECT * FROM git_members ORDER BY path'):
        if project in (path_id(Path(path)),stable_id(Path(path),(common,member,main))):
            auto.add(project)
        if common:
            group = groups.setdefault((common,member), {})
            group[project] = max(group.get(project,False), main)
    # A manually grouped project can contain several members. Only retire an
    # automatic ID if every one of its registered identities agrees on the owner.
    choices = {}
    for members in groups.values():
        explicit = set(members) - auto
        if len(explicit) > 1:
            for project in members:
                choices.setdefault(project,set()).add(project)
            continue
        chosen = next(iter(explicit)) if explicit else min(members,key=lambda p:(not members[p],p))
        for project in members:
            choices.setdefault(project,set()).add(chosen)
    aliases = []
    for alias, candidates in choices.items():
        if alias not in auto or len(candidates) != 1:
            continue
        chosen = next(iter(candidates))
        if chosen != alias and choices.get(chosen) == {chosen}:
            aliases.append((alias,chosen))
    db.execute('DELETE FROM project_aliases')
    db.executemany('INSERT INTO project_aliases VALUES(?,?)',aliases)


def lookup(db, app):
    exact = db.execute('SELECT project FROM app_paths WHERE path=?',(str(app),)).fetchone()
    if exact:
        return logical(db, exact[0])
    common, member, _ = git_member(app)
    candidates = []
    if common:
        rel = Path(member)
        for path, saved_member, project in db.execute(
                'SELECT path,member,project FROM git_members WHERE common_dir=?',(common,)):
            base = Path(saved_member)
            automatic = project in (path_id(Path(path)),stable_id(Path(path),(common,saved_member,False)))
            if rel==base or (not automatic and rel.is_relative_to(base)):
                candidates.append((len(base.parts),logical(db,project)))
    if candidates:
        depth = max(n for n,_ in candidates)
        owners = {p for n,p in candidates if n == depth}
        if len(owners) == 1:
            return owners.pop()
        raise ValueError('ambiguous registered Git member; specify --project')
    ancestors = [(len(Path(path).parts),p) for path,p,repo in db.execute(
        'SELECT a.path,a.project,g.common_dir FROM app_paths a LEFT JOIN git_members g USING(path)')
        if (not common or not repo) and app.is_relative_to(Path(path))]
    return logical(db, max(ancestors)[1]) if ancestors else None

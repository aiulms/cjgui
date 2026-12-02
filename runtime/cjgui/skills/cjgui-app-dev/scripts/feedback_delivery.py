"""Deterministic identity check of the SDK package a submission says it delivered.

Only files are read: the package's own manifests and version file, the artifacts
a submission names as built from it, and their build/run receipts. Nothing is
rebuilt, executed or scored here; whether the behaviour is right stays with the
independent review. One package layout is wired, the OHOS SDK export: VERSION and
MANIFEST.sha256 at its root, the core manifest under
runtime/cjgui/platforms/ohos/main_core. Another layout is refused by name, never
passed silently.
"""
import hashlib
import json
import os
from pathlib import Path
import re

HASH = re.compile(r'^[0-9a-f]{64}$')
ENTRY = re.compile(r'^([0-9a-f]{64}) [ *](.+)$')
KEY_VALUE = re.compile(r'^([A-Za-z_][A-Za-z0-9_.-]*)=(.*)$')
DELIVERY_KEYS = {'sdk', 'artifacts', 'receipts'}
SDK_KEYS = {'root', 'manifest_sha256', 'core_manifest_sha256'}
ROLES = {'package', 'executable'}
CORE_MANIFEST = 'runtime/cjgui/platforms/ohos/main_core/MANIFEST.sha256'
PACKAGE_MANIFEST = 'MANIFEST.sha256'
VERSION_KEYS = ('sdk_name', 'platform_fingerprint', 'core_manifest_sha256', 'core_manifest_entries',
                'exported_at', 'source_revision')
# A receipt fact is only compared when its key names one of these real objects.
LINKS = {'core_manifest_sha256': 'core_manifest_sha256', 'hap_sha256': 'artifact', 'executable_sha256': 'artifact'}
LISTED = 20


def digest(path, cache=None):
    key = str(path)
    if cache is not None and key in cache: return cache[key]
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            h.update(chunk)
    if cache is not None: cache[key] = h.hexdigest()
    return h.hexdigest()


def existing(value, name, kind):
    """A file or directory the submission names by absolute path; never a symlink."""
    if not isinstance(value, str) or not value.strip() or not Path(value).expanduser().is_absolute():
        raise ValueError(f'delivery {name} must be an absolute path')
    p = Path(value).expanduser()
    if p.is_symlink() or not (p.is_dir() if kind == 'dir' else p.is_file()):
        raise ValueError(f'delivery {name} is not an existing {kind}: {p}')
    return p.resolve()


def declared_hash(value, name):
    if not isinstance(value, str) or not HASH.fullmatch(value):
        raise ValueError(f'delivery {name} must be a 64-hex sha256')
    return value


def entries(delivery, key, allowed):
    value = delivery.get(key, [])
    if not isinstance(value, list): raise ValueError(f'delivery {key} must be a list')
    for item in value:
        if not isinstance(item, dict) or not item or set(item) - allowed:
            raise ValueError(f'delivery {key} entries may contain only {", ".join(sorted(allowed))}')
    return value


def inside(base, relative):
    """The regular file a manifest entry names below `base`, or None when absent or unsafe."""
    name = relative[2:] if relative.startswith('./') else relative
    parts = Path(name).parts
    if not name or Path(name).is_absolute() or '..' in parts: return None
    current = base
    for part in parts:
        current = current / part
        if current.is_symlink(): return None
    return current if current.is_file() else None


def verify_manifest(path, base, label, cache, problems):
    """Check every `<sha256>  <path>` entry against its file; return the listed paths."""
    listed = set()
    for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        if not line.strip(): continue
        match = ENTRY.match(line)
        if not match:
            problems.append(f'{label} line {number} is not a sha256 entry')
            continue
        expected, name = match[1], match[2]
        listed.add(name[2:] if name.startswith('./') else name)
        target = inside(base, name)
        if target is None:
            problems.append(f'{label} lists a file that is missing or unsafe: {name}')
            continue
        actual = digest(target, cache)
        if actual != expected:
            problems.append(f'{label} entry differs from its file: {name} lists {expected}, file is {actual}')
    return listed


def files_below(base):
    found = []
    for directory, names, files in os.walk(base, followlinks=False):
        names[:] = sorted(n for n in names if not (Path(directory) / n).is_symlink())
        found += [os.path.relpath(Path(directory) / f, base) for f in sorted(files)]
    return found


def read_version(path):
    version = {}
    for line in path.read_text(encoding='utf-8').splitlines():
        match = KEY_VALUE.match(line.strip())
        if match: version[match[1]] = match[2].strip()
    return version


def check_ohos(root, sdk, cache, problems, notes):
    manifest, core = root / PACKAGE_MANIFEST, root / CORE_MANIFEST
    report = {'root': str(root), 'format': 'ohos'}
    actual = digest(manifest)
    report['manifest_sha256'] = actual
    if sdk['manifest_sha256'] != actual:
        problems.append(f'package manifest hash differs: sdk.manifest_sha256 declares {sdk["manifest_sha256"]}, '
                        f'{PACKAGE_MANIFEST} is {actual}')
    listed = verify_manifest(manifest, root, PACKAGE_MANIFEST, cache, problems)
    report['package_entries'] = len(listed)
    unlisted = sorted(f for f in files_below(root) if f != PACKAGE_MANIFEST and f not in listed)
    if unlisted:
        notes.append(f'files present but not listed in {PACKAGE_MANIFEST}: ' + ', '.join(unlisted[:LISTED]) +
                     (f' and {len(unlisted) - LISTED} more' if len(unlisted) > LISTED else ''))
    report['unlisted_files'] = len(unlisted)
    if not core.is_file() or core.is_symlink():
        problems.append(f'core manifest missing: {CORE_MANIFEST}')
        return report
    core_hash = digest(core)
    report['core_manifest_sha256'] = core_hash
    if 'core_manifest_sha256' in sdk and sdk['core_manifest_sha256'] != core_hash:
        problems.append(f'core manifest hash differs: sdk.core_manifest_sha256 declares {sdk["core_manifest_sha256"]}, '
                        f'{CORE_MANIFEST} is {core_hash}')
    core_listed = verify_manifest(core, core.parent, 'main_core/MANIFEST.sha256', cache, problems)
    report['core_entries'] = len(core_listed)
    version = read_version(root / 'VERSION')
    report['version'] = {k: version[k] for k in VERSION_KEYS if k in version}
    # The exporter writes the version from what it actually packaged. A replaced
    # file or an old VERSION leaves these three disagreeing with the package.
    if version.get('sdk_name') != root.name:
        problems.append(f'VERSION sdk_name is {version.get("sdk_name")}, the package directory is {root.name}')
    if version.get('core_manifest_sha256') != core_hash:
        problems.append(f'VERSION core_manifest_sha256 is {version.get("core_manifest_sha256")}, '
                        f'the core manifest file is {core_hash}')
    if version.get('core_manifest_entries') != str(len(core_listed)):
        problems.append(f'VERSION core_manifest_entries is {version.get("core_manifest_entries")}, '
                        f'the core manifest lists {len(core_listed)}')
    return report


def facts(path):
    """sha256-valued facts of a receipt: `key=value` lines, a bare hash keyed by the file's own name."""
    found = {}
    for line in path.read_text(encoding='utf-8', errors='replace').splitlines():
        line = line.strip()
        match = KEY_VALUE.match(line)
        if match and HASH.fullmatch(match[2].strip()):
            found.setdefault(match[1], match[2].strip())
        elif HASH.fullmatch(line):
            found.setdefault(path.stem, line)
    return found


def check_build_identity(path, root, report, built, cache, problems):
    """Cross-check the whole SDK package and tested artifacts in build-identity.sha256."""
    entries = []
    for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        if not line.strip(): continue
        match = ENTRY.match(line)
        if not match:
            problems.append(f'{path.name} line {number} is not a sha256 entry')
            continue
        expected, name = match[1], match[2]
        try:
            target = existing(name, f'{path.name} line {number}', 'file')
        except ValueError as error:
            problems.append(str(error))
            continue
        actual = digest(target, cache)
        if actual != expected:
            problems.append(f'{path.name} entry differs from its file: {target} lists {expected}, file is {actual}')
        entries.append((target, actual))
    packages = [(target, actual) for target, actual in entries
                if target.name == PACKAGE_MANIFEST and (target.parent / 'VERSION').is_file()]
    package_match = any(actual == report['manifest_sha256'] for _, actual in packages)
    if not package_match:
        if packages:
            observed = ', '.join(f'{target}={actual}' for target, actual in packages)
            problems.append(f'build identity package manifest differs: {path.name} records {observed}; '
                            f'the declared SDK {root} manifest is {report["manifest_sha256"]}')
        else:
            problems.append(f'build identity {path.name} does not name an SDK package manifest')
    if not package_match: return set()
    return {actual for _, actual in entries if any(artifact['sha256'] == actual for artifact in built)}


def check_delivery(delivery):
    """Verify one declared SDK delivery against the real files.

    Returns the report to keep with the submission, or raises ValueError naming
    every difference. The caller's claim is not touched either way.
    """
    if not isinstance(delivery, dict) or set(delivery) - DELIVERY_KEYS or not isinstance(delivery.get('sdk'), dict):
        raise ValueError('delivery must be an object with sdk {root, manifest_sha256[, core_manifest_sha256]}, '
                         'optional artifacts [{path, sha256, role}] and receipts [{path[, sha256]}]')
    sdk = delivery['sdk']
    if set(sdk) - SDK_KEYS: raise ValueError(f'delivery sdk may contain only {", ".join(sorted(SDK_KEYS))}')
    root = existing(sdk.get('root'), 'sdk.root', 'dir')
    declared_hash(sdk.get('manifest_sha256'), 'sdk.manifest_sha256')
    if 'core_manifest_sha256' in sdk: declared_hash(sdk['core_manifest_sha256'], 'sdk.core_manifest_sha256')
    if not ((root / 'VERSION').is_file() and (root / PACKAGE_MANIFEST).is_file()):
        found = sorted(p.name for p in root.iterdir() if p.is_file() and
                       p.name in ('source-manifest.json', 'VERSION', 'MANIFEST.sha256', 'MANIFEST.sha512', 'SHA256SUMS'))
        raise ValueError(f'delivery check is wired only for the OHOS SDK export (VERSION and {PACKAGE_MANIFEST} at the root); '
                         f'{root} has {", ".join(found) or "no known manifest"}, so its identity was not verified')
    problems, notes, cache = [], [], {}
    report = check_ohos(root, sdk, cache, problems, notes)
    # Built artifacts: each declared hash against the file now at that path.
    artifacts = entries(delivery, 'artifacts', {'path', 'sha256', 'role'})
    built = []
    for index, item in enumerate(artifacts):
        path = existing(item.get('path'), f'artifacts[{index}].path', 'file')
        declared = declared_hash(item.get('sha256'), f'artifacts[{index}].sha256')
        if item.get('role') not in ROLES:
            raise ValueError(f'delivery artifacts[{index}].role must be one of {", ".join(sorted(ROLES))}')
        actual = digest(path, cache)
        if actual != declared:
            problems.append(f'artifact hash differs: {path} is declared {declared}, file is {actual}')
        built.append({'path': str(path), 'role': item['role'], 'sha256': actual})
    report['artifacts'] = built
    # Build/run receipts: the declared hash against the file, then the facts
    # that tie what was tested to the SDK declared above.
    receipts = []
    coverage = {}
    for index, item in enumerate(entries(delivery, 'receipts', {'path', 'sha256'})):
        path = existing(item.get('path'), f'receipts[{index}].path', 'file')
        actual = digest(path, cache)
        if 'sha256' in item and declared_hash(item['sha256'], f'receipts[{index}].sha256') != actual:
            problems.append(f'receipt hash differs: {path} is declared {item["sha256"]}, file is {actual}')
        found = facts(path) if path.suffix != '.json' else json_facts(path)
        linked = []
        is_build_identity = path.name == 'build-identity.sha256' or (path.suffix != '.json' and any(
            ENTRY.match(line) for line in path.read_text(encoding='utf-8', errors='replace').splitlines() if line.strip()))
        if is_build_identity:
            covered = check_build_identity(path, root, report, built, cache, problems)
            if covered: linked.append('build_identity')
            for value in covered: coverage.setdefault(value, []).append(str(path))
        for key, value in found.items():
            if key not in LINKS: continue
            if LINKS[key] == 'core_manifest_sha256':
                if 'core_manifest_sha256' not in report: continue
                linked.append(key)
                if value != report['core_manifest_sha256']:
                    problems.append(f'receipt {path.name} records {key}={value}, the declared SDK core manifest is '
                                    f'{report["core_manifest_sha256"]}: that build did not use the declared SDK')
                continue
            linked.append(key)
            if not any(artifact['sha256'] == value for artifact in built):
                problems.append(f'receipt {path.name} records {key}={value}; no declared artifact has that hash '
                                f'(declared: {", ".join(a["sha256"] for a in built) or "none"})')
        receipts.append({'path': str(path), 'sha256': actual, 'facts': sorted(found), 'linked': linked})
    report['receipts'] = receipts
    for artifact in built:
        proven = coverage.get(artifact['sha256'], [])
        artifact.update(identity_status='verified' if proven else 'unverified', build_identity_receipts=proven)
        if not proven:
            problems.append(f'artifact has no verified SDK build identity: {artifact["path"]} sha256={artifact["sha256"]}')
    if problems:
        raise ValueError('SDK delivery does not match the files on disk; the claim is unchanged, fix and resubmit:\n  - ' +
                         '\n  - '.join(problems[:LISTED]) + (f'\n  - and {len(problems) - LISTED} more' if len(problems) > LISTED else ''))
    report.update(status='verified', notes=notes)
    return report


def json_facts(path):
    """sha256-valued members at the top level of a JSON receipt object.

    Nested values keep their owner's meaning (a previous build, a base SDK), so
    only a top-level fact speaks for the receipt itself.
    """
    value = json.loads(path.read_text(encoding='utf-8'))
    if not isinstance(value, dict): raise ValueError(f'delivery receipt is not a JSON object: {path}')
    return {key: item for key, item in value.items() if isinstance(item, str) and HASH.fullmatch(item)}

#!/usr/bin/env python3
"""Prepare and record a human or model's local CJGUI visual review."""
import argparse
from contextlib import closing
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import sqlite3
from tempfile import NamedTemporaryFile, TemporaryDirectory
import uuid

import feedback
from feedback_hub import Hub


SKILL = Path(__file__).resolve().parents[1]
RECIPES = SKILL / "assets/visual-checks.json"
PLATFORM_DEVICES = {
    "macos": "desktop", "windows": "desktop", "linux": "desktop",
    "ios": "phone", "ipados": "tablet", "harmonyos": "unknown",
}
DEVICES = ("desktop", "phone", "tablet", "unknown")
SOURCES = ("developer", "user-reminder", "independent-review")
STATES = ("completed", "skipped", "interrupted")
CHECK_RESULTS = ("pass", "finding", "unknown", "skipped")
NOTICE = "Records reviewer observations. No automated image inspection or HIG/HDS certification."


def now():
    return datetime.now(timezone.utc).isoformat()


def text(value, name):
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{name} must be nonempty text")
    return value.strip()


def record(value, name, required, optional=()):
    if not isinstance(value, dict) or set(required) - value.keys() or value.keys() - set(required) - set(optional):
        raise ValueError(f"{name} must contain {', '.join(required)}"
                         + (f" (optional: {', '.join(optional)})" if optional else ""))
    return value


def array(value, name):
    if not isinstance(value, list):
        raise ValueError(f"{name} must be a list")
    return value


def file_snapshot(path, image=False):
    if not path.is_file():
        raise ValueError(f"missing file: {path}")
    if image:
        with path.open("rb") as file:
            head = file.read(16)
        signatures = (b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff", b"GIF87a", b"GIF89a", b"II*\x00", b"MM\x00*")
        if not head.startswith(signatures) and not (head.startswith(b"RIFF") and head[8:12] == b"WEBP"):
            raise ValueError(f"unsupported image format: {path} (use PNG, JPEG, GIF, TIFF or WebP)")
    return {"path": str(path), "sha256": feedback.file_digest(path)}


def reference_path(root, value):
    relative = Path(text(value, "reference path"))
    if relative.is_absolute() or ".." in relative.parts or "\\" in value:
        raise ValueError(f"unsafe reference path: {value}")
    path = root
    for part in relative.parts:
        path /= part
        if path.is_symlink():
            raise ValueError(f"unsafe reference path: {value}")
    return path


def reference_root(args, hub):
    override = args.reference_root or os.environ.get("CJGUI_VISUAL_REFERENCE_ROOT")
    if override:
        return override
    config = reference_path(hub.path, "visual-reference.json")
    if not config.exists():
        return None
    data = record(feedback.load(config), "visual-reference.json", ("schema", "reference_root"))
    if data["schema"] != 1:
        raise ValueError("unsupported visual-reference.json schema")
    return hub.path / Path(text(data["reference_root"], "reference_root")).expanduser()


def reference_material(root, platform, device, components):
    gaps = []
    if not root:
        return None, [], ["No reference root configured (--reference-root, CJGUI_VISUAL_REFERENCE_ROOT or hub visual-reference.json)."]
    root = Path(root).expanduser().resolve()
    index = reference_path(root, "reference-index.json")
    if not index.is_file():
        return None, [], [f"Missing reference index: {index}"]
    raw_index = index.read_bytes()
    index_data = json.loads(raw_index)
    if not isinstance(index_data, dict) or index_data.get("schema") != 1:
        raise ValueError("unsupported reference-index schema")
    snapshot = {"path": str(index), "sha256": feedback.digest(raw_index), "schema": 1}

    selected = []
    covered = set()
    seen = set()
    for entry in array(index_data.get("entries"), "reference entries"):
        if platform not in entry["platforms"]:
            continue
        matched = [component for component in components if component in entry["components"]]
        if not matched:
            continue
        key = text(entry["id"], "reference id")
        if key in seen:
            raise ValueError(f"duplicate reference ID: {key}")
        seen.add(key)
        item = {k: entry[k] for k in ("id", "title", "source_url", "snapshot_at")}
        item.update(components=matched, images=[])
        for kind in ("document", "gallery"):
            relative = entry.get(kind)
            if not relative:
                if kind == "document":
                    gaps.append(f"{key}: no local source document")
                continue
            path = reference_path(root, relative)
            if path.is_file():
                item[kind] = file_snapshot(path) | {"id": f"{key}/{kind}"}
                if kind == "document":
                    covered.update(matched)
            else:
                gaps.append(f"{key}: missing {kind}: {path}")
        for number, image in enumerate(array(entry.get("images", []), "reference images"), 1):
            if image.get("platform") != platform:
                continue
            image_device = image.get("device", PLATFORM_DEVICES[platform])
            if device == "unknown" or image_device != device:
                continue
            path = reference_path(root, image["path"])
            if not path.is_file():
                gaps.append(f"{key}: missing reference image: {path}")
                continue
            snap = file_snapshot(path)
            if snap["sha256"] != image.get("sha256"):
                gaps.append(f"{key}: reference image changed from index: {path}")
                continue
            item["images"].append(snap | {
                "id": f"{key}/image-{number}", "platform": platform, "device": device,
                "theme": image.get("theme"), "title": image.get("title"),
            })
        if not item["images"]:
            gaps.append(f"{key}: no verified image for {platform}/{device}")
        selected.append(item)
    for component in components:
        if component not in covered:
            gaps.append(f"No local source document for {platform}/{component}")
    return snapshot, selected, gaps


def publish(path, payload):
    # The destination is created atomically and exclusively, even across processes.
    with NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as output:
        temporary = Path(output.name)
        try:
            json.dump(payload, output, ensure_ascii=False, indent=2)
            output.write("\n")
            output.flush()
            os.fsync(output.fileno())
            output.close()
            os.link(temporary, path)
        finally:
            temporary.unlink()


def seal(receipt):
    return receipt | {"record_sha256": feedback.digest(feedback.canonical(receipt))}


def issue_ids(hub, project, values):
    issues = []
    for value in array(values, "issues"):
        issue = feedback.valid_id(text(value, "issue ID"))
        owner, _ = hub.issue(issue)
        if owner != project:
            raise ValueError(f"issue {issue} belongs to another project: {owner}")
        issues.append(issue)
    return list(dict.fromkeys(issues))


def prepare(args, hub, directory):
    recipes = feedback.load(RECIPES)["checks"]
    components = list(dict.fromkeys(args.component))
    states = list(dict.fromkeys(text(value, "affected state") for value in args.state))
    checks = [check for component in components for check in recipes[component]]
    issues = issue_ids(hub, args.project, args.issue)
    candidate = args.candidate.strip() if args.candidate else "unknown"
    if not candidate or candidate.casefold() == "unknown":
        candidate = "unknown"
    inputs = []
    for kind in ("image", "diagnostic"):
        for number, path in enumerate(getattr(args, kind), 1):
            snap = file_snapshot(path.expanduser().resolve(), image=kind == "image")
            inputs.append(snap | {"id": f"{kind}-{number}", "kind": kind})
    device = args.device or PLATFORM_DEVICES[args.platform]
    if args.platform != "harmonyos" and device != PLATFORM_DEVICES[args.platform]:
        raise ValueError(f"{args.platform} references require device={PLATFORM_DEVICES[args.platform]}")
    index, refs, gaps = reference_material(reference_root(args, hub), args.platform, device, components)
    if not args.image:
        gaps.append("No candidate image supplied. Screenshot observations cannot be passed.")
    if not states:
        gaps.append("No affected state declared. A zero-finding review remains inconclusive.")
    version = re.search(r'^  skill-version: "([^"]+)"$', (SKILL / "SKILL.md").read_text(encoding="utf-8"), re.M)
    if not version:
        raise ValueError("skill metadata version is unavailable")
    run = uuid.uuid4().hex
    folder = directory / run
    template = folder / "result-template.json"
    started = seal({
        "schema": 1, "run": run, "project": args.project, "started_at": now(),
        "status": "started", "platform": args.platform, "device": device,
        "actor": text(args.actor, "actor"), "source": args.source,
        "components": components, "affected_states": states, "candidate": candidate,
        "inputs": inputs, "issues": issues, "reference_index": index, "references": refs,
        "gaps": gaps, "checks": checks, "template": str(template), "notice": NOTICE,
        "skill": {"version": version[1], "entry_sha256": feedback.file_digest(SKILL / "SKILL.md"),
                  "recipe_sha256": feedback.file_digest(RECIPES),
                  "script_sha256": feedback.file_digest(Path(__file__))},
    })
    directory.mkdir(exist_ok=True, mode=0o700)
    with TemporaryDirectory(dir=directory, prefix=".prepare-") as temporary:
        staging = Path(temporary)
        publish(staging / template.name, {
            "run": run, "status": "completed", "reason": "", "issues": [],
            "checks": [
                {"id": check["id"], "result": "unknown", "viewed": [], "basis": "",
                 "references": [], "findings": []}
                for check in checks
            ],
        })
        publish(staging / "start.json", started)
        staging.rename(folder)
    return started


def evidence_status(files):
    problems = []
    for item in files:
        path = Path(item["path"])
        if not path.is_file():
            problems.append({"path": str(path), "status": "missing"})
        elif path.resolve() != path or feedback.file_digest(path) != item["sha256"]:
            problems.append({"path": str(path), "status": "changed"})
    return problems


def check_results(payload, start):
    expected = {check["id"] for check in start["checks"]}
    inputs = {item["id"]: item for item in start["inputs"]}
    references = {}
    for entry in start["references"]:
        for item in [entry.get("document"), entry.get("gallery"), *entry["images"]]:
            if item:
                references[item["id"]] = item
    complete = payload["status"] == "completed"
    results = {}
    used_references = set()
    finding_count = 0
    for row in array(payload["checks"], "checks"):
        record(row, "check", ("id", "result", "viewed", "basis", "references", "findings"))
        key = text(row["id"], "check id")
        outcome = row["result"]
        if key not in expected or key in results or outcome not in CHECK_RESULTS:
            raise ValueError(f"unexpected or duplicate check or invalid result: {key}")
        results[key] = outcome
        viewed = set()
        for observation in array(row["viewed"], f"{key} viewed"):
            record(observation, "viewed observation", ("input", "region"))
            item = text(observation["input"], "viewed input")
            if item not in inputs:
                raise ValueError(f"{key}: unknown viewed input {item}")
            text(observation["region"], "viewed region")
            viewed.add(item)
        if outcome in ("pass", "finding") and not any(inputs[item]["kind"] == "image" for item in viewed):
            raise ValueError(f"{key}: pass or finding requires a viewed candidate image and region")
        if complete or outcome in ("pass", "finding"):
            text(row["basis"], f"{key} basis")
        for value in array(row["references"], f"{key} references"):
            reference = text(value, "reference ID")
            if reference not in references:
                raise ValueError(f"{key}: unknown reference {reference}")
            used_references.add(reference)
        findings = array(row["findings"], f"{key} findings")
        if (outcome == "finding") != bool(findings):
            raise ValueError(f"{key}: findings require result=finding and at least one finding")
        for finding in findings:
            record(finding, "finding", ("observation", "impact", "certainty", "source"), ("missing_evidence",))
            text(finding["observation"], "finding observation")
            text(finding["impact"], "finding impact")
            if finding["source"] not in SOURCES or finding["certainty"] not in ("confirmed", "suspected"):
                raise ValueError(f"{key}: finding needs a valid source and certainty")
            if finding["certainty"] == "suspected":
                text(finding.get("missing_evidence"), "suspected finding missing_evidence")
        finding_count += len(findings)
    if complete and results.keys() != expected:
        raise ValueError("completed review requires one result for each prepared check")
    if not complete:
        verdict = "not-reviewed"
    elif finding_count:
        verdict = "findings"
    elif (start["candidate"] == "unknown" or not start["affected_states"]
          or any(outcome != "pass" for outcome in results.values())):
        verdict = "inconclusive"
    else:
        verdict = "pass"
    return verdict, finding_count, [references[key] for key in sorted(used_references)]


def read_receipt(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"missing or unsafe visual review receipt: {path}")
    receipt = feedback.load(path)
    if not isinstance(receipt, dict) or seal({k: v for k, v in receipt.items() if k != "record_sha256"}) != receipt:
        raise ValueError(f"visual review receipt integrity check failed: {path}")
    return receipt


def read_run(directory, project, run):
    feedback.valid_id(run)
    folder = directory / run
    if folder.is_symlink() or not folder.is_dir():
        raise ValueError(f"unknown visual review or unsafe run path: {run}")
    start = read_receipt(folder / "start.json")
    terminal = folder / "finish.json"
    finish = read_receipt(terminal) if terminal.exists() or terminal.is_symlink() else None
    for entry in (start, finish):
        if entry is not None and (entry.get("project") != project or entry.get("run") != run):
            raise ValueError(f"visual review receipt belongs to another project or run: {folder}")
    return start, finish


def finish_run(args, hub, directory, start):
    payload = record(feedback.load(args.input.expanduser()), "result",
                     ("run", "status", "reason", "issues", "checks"))
    if payload["run"] != args.run or payload["status"] not in STATES:
        raise ValueError("result must name this run and a valid terminal status")
    if payload["status"] != "completed":
        text(payload["reason"], "skipped/interrupted reason")
    verdict, count, references = check_results(payload, start)
    issues = issue_ids(hub, args.project, payload["issues"])
    problems = evidence_status([*start["inputs"], *references])
    if problems and payload["status"] == "completed":
        raise ValueError(f"review evidence missing or changed; record interrupted or prepare a new run: {problems}")
    path = directory / args.run / "finish.json"
    result = seal(payload | {
        "schema": 1, "project": args.project, "finished_at": now(), "verdict": verdict,
        "finding_count": count, "issues": list(dict.fromkeys(start["issues"] + issues)),
        "evidence_problems": problems, "receipt": str(path), "notice": NOTICE,
    })
    try:
        publish(path, result)
    except FileExistsError as error:
        raise ValueError("visual review already finished") from error
    return result


def operate(args, hub):
    root = hub.project_root(args.project)
    if not hub.db.execute("SELECT 1 FROM projects WHERE id=?", (args.project,)).fetchone():
        raise ValueError("unknown project; use feedback.py projects or register first")
    directory = root / "visual-reviews"
    if directory.is_symlink() or (directory.exists() and not directory.is_dir()):
        raise ValueError("unsafe visual-reviews directory")
    if args.action == "prepare":
        return prepare(args, hub, directory)
    if args.action == "list":
        rows = []
        for path in directory.glob("*"):
            if not feedback.ID.fullmatch(path.name):
                continue
            start, finish = read_run(directory, args.project, path.name)
            row = {key: start[key] for key in ("run", "started_at", "platform", "components", "candidate", "source")}
            row["status"] = "started"
            row["verdict"] = "not-reviewed"
            if finish:
                row.update({key: finish[key] for key in ("finished_at", "status", "verdict", "finding_count")})
            rows.append(row)
        return {"project": args.project, "runs": sorted(rows, key=lambda row: row["started_at"], reverse=True)}
    start, finish = read_run(directory, args.project, args.run)
    if args.action == "show":
        return {"start": start, "finish": finish}
    if finish:
        raise ValueError("visual review already finished")
    return finish_run(args, hub, directory, start)


def main():
    parser = argparse.ArgumentParser(description=__doc__, epilog=NOTICE)
    commands = parser.add_subparsers(dest="action", required=True)
    for name in ("prepare", "finish", "list", "show"):
        command = commands.add_parser(name)
        command.add_argument("--project", required=True, help="stable ID from feedback.py projects")
        command.add_argument("--hub", type=Path, help="default CJGUI_FEEDBACK_HOME or ~/.cjgui/feedback")
        if name == "prepare":
            command.add_argument("--platform", choices=PLATFORM_DEVICES, required=True)
            command.add_argument("--device", choices=DEVICES, help="set for platforms with several device families")
            command.add_argument("--component", action="append", required=True,
                                 choices=tuple(feedback.load(RECIPES)["checks"]))
            command.add_argument("--state", action="append", default=[], help="affected state or contrast to inspect")
            command.add_argument("--candidate", help="identified running candidate; default unknown")
            command.add_argument("--actor", required=True, help="actual reviewer identity")
            command.add_argument("--source", choices=SOURCES, default="developer")
            command.add_argument("--image", type=Path, action="append", default=[])
            command.add_argument("--diagnostic", type=Path, action="append", default=[])
            command.add_argument("--reference-root", type=Path,
                                 help="default CJGUI_VISUAL_REFERENCE_ROOT or hub visual-reference.json")
            command.add_argument("--issue", action="append", default=[])
        if name in ("finish", "show"):
            command.add_argument("--run", required=True)
        if name == "finish":
            command.add_argument("--input", type=Path, required=True)
    args = parser.parse_args()
    try:
        with closing(Hub(feedback, args.hub)) as hub:
            result = operate(args, hub)
        print(json.dumps(result, ensure_ascii=False, indent=2))
    except (OSError, sqlite3.Error, TypeError, ValueError, KeyError) as error:
        parser.exit(2, f"visual review: {error}\n")


if __name__ == "__main__":
    main()

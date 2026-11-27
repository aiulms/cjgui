"""Prepare a normal Linux consumer of the frozen shared motion program."""
from argparse import ArgumentParser
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil


REVIEWED_MOTION = "583b36af4ab01f2abcca1f8f1eb159b1c35dbe12f12a8142947760e08d801bfd"


def sha(path):
    return sha256(path.read_bytes()).hexdigest()


def prepare(source, framework, app, diagnostics=False, baseline=False):
    scaffold = Path(__file__).parent
    source = source.resolve()
    framework = framework.resolve()
    app = app.resolve()
    if sha(source) != REVIEWED_MOTION:
        raise ValueError("shared motion source differs from the independently identified input")
    original = source.read_text(encoding="utf-8")
    shared, boundary, _ = original.partition("\nfunc runMotion(args: Array<String>): Int64 {\n")
    if not boundary or original.count(boundary) != 1:
        raise ValueError("the reviewed AppKit entry boundary is missing")
    tick = "        tickCount += 1\n"
    if shared.count(tick) != 1:
        raise ValueError("the reviewed motion sampling boundary is missing")
    trace = (
        '        if (lastTickMs < 0.0 || linuxSawMotionResume) {\n'
        '            getStdOut().writeln("LINUX_MOTION_FIRST_TICK now_ms=${nowMs}")\n'
        '            getStdOut().flush()\n'
        '            linuxSawMotionResume = false\n'
        '        }\n'
    )
    shared = shared.replace(tick, trace + tick)
    resume = "            if (reduceNow != lastReduceMotion) {\n"
    state = "    private var lastReduceMotion: Bool = false\n"
    if shared.count(resume) != 1 or shared.count(state) != 1:
        raise ValueError("the reviewed policy transition boundary is missing")
    shared = shared.replace(state, state + "    private var linuxSawMotionResume = false\n")
    shared = shared.replace(resume, resume + "                linuxSawMotionResume = !reduceNow\n")
    stop = """        let _ = value.cancelNodeOpacityAnimation("semantic:motion-glow")
        var index: Int64 = 0
        while (index < 256) {
            let key = "semantic:motion-particle-${index}"
            let _ = value.cancelNodeOpacityAnimation(key)
            let _ = value.cancelNodeTranslationAnimation(key)
            index += 1
        }
"""
    if shared.count(stop) != 1:
        raise ValueError("the reviewed motion stop boundary is missing")
    replacement = stop if baseline else """        if (!value.isOpen()) { return }
        let keys = ArrayList<String>(["semantic:motion-glow"])
        for (index in 0..256) { keys.add("semantic:motion-particle-${index}") }
        let _ = value.cancelNodeMotion(keys.toArray())
"""
    if diagnostics:
        replacement = """        let cancelBefore = value.windowProgress().submittedFrameIndex
        let cancelStart = MonoTime.now()
""" + replacement + """        let cancelElapsed = (MonoTime.now() - cancelStart).toMicroseconds()
        let cancelAfter = value.windowProgress().submittedFrameIndex
        getStdOut().writeln("LINUX_MOTION_CANCEL_WORK us=${cancelElapsed} submissions=${cancelAfter - cancelBefore}")
        getStdOut().flush()
"""
    shared = shared.replace(stop, replacement, 1)
    if diagnostics:
        batch = "            let applied = value.animateNodeTranslations(requests.toArray(), spec: spec, atTime: MonoTime.now())\n"
        opacity = "                    let _ = value.animateNodeOpacity(key, opacities[opacityIndex], spec: spec, atTime: MonoTime.now())\n"
        if shared.count(batch) != 1 or shared.count(opacity) != 1:
            raise ValueError("the reviewed batch diagnostic boundaries are missing")
        shared = shared.replace(batch, """            let sample = tickCount >= 4 && tickCount <= 6
            let batchBefore = if (sample) { value.windowProgress().submittedFrameIndex } else { 0 }
            let batchStart = MonoTime.now()
""" + batch + """            let batchUs = (MonoTime.now() - batchStart).toMicroseconds()
            let batchAfter = if (sample) { value.windowProgress().submittedFrameIndex } else { 0 }
            var settledUs: Int64 = 0
            var movedUs: Int64 = 0
            var settledCalls: Int64 = 0
            var movedCalls: Int64 = 0
            var settledSubmissions: Int64 = 0
            var movedSubmissions: Int64 = 0
            var opacityBefore = batchAfter
""", 1)
        shared = shared.replace(opacity, """                    if (sample) {
                        let target = opacities[opacityIndex]
                        let settled = (value.animatedNodeOpacity(key) ?? 1.0) == target &&
                            (value.animatedNodeOpacityTarget(key) ?? 1.0) == target
                        let started = MonoTime.now()
                        let _ = value.animateNodeOpacity(key, target, spec: spec, atTime: MonoTime.now())
                        let waited = (MonoTime.now() - started).toMicroseconds()
                        let opacityAfter = value.windowProgress().submittedFrameIndex
                        let submissions = opacityAfter - opacityBefore
                        opacityBefore = opacityAfter
                        if (settled) {
                            settledUs += waited
                            settledCalls += 1
                            settledSubmissions += submissions
                        } else {
                            movedUs += waited
                            movedCalls += 1
                            movedSubmissions += submissions
                        }
                    } else {
""" + "    " + opacity + """                    }
""", 1)
        shared = shared.replace('            } else if (tickCount <= 3 || tickCount % 300 == 0) {\n',
            """                if (sample) {
                    getStdOut().writeln("LINUX_MOTION_CALLBACK_WORK tick=${tickCount} translate_us=${batchUs} " +
                        "translate_submits=${batchAfter - batchBefore} same_n=${settledCalls} same_us=${settledUs} " +
                        "same_submits=${settledSubmissions} changed_n=${movedCalls} changed_us=${movedUs} changed_submits=${movedSubmissions}")
                    getStdOut().flush()
                }
            } else if (tickCount <= 3 || tickCount % 300 == 0) {
""", 1)
    app.mkdir()
    (app / "src").mkdir()
    (app / "src/motion.cj").write_text(shared + "\n", encoding="utf-8")
    shutil.copyfile(scaffold / "main.cj", app / "src/main.cj")
    shutil.copy2(framework / "templates/application/ui_only/linux/run.sh", app / "run.sh")
    data = (scaffold / "cjpm.toml").read_text()
    manifest = data.replace('"__FRAMEWORK__"', json.dumps(os.path.relpath(framework, app))).replace(
        '"__FRAMEWORK__/shared_operation_core"',
        json.dumps(os.path.relpath(framework / "shared_operation_core", app)))
    (app / "cjpm.toml").write_text(manifest)
    shutil.copytree(framework / "shared_operation_core", app / "model-tools",
                    ignore=shutil.ignore_patterns("src", "cjpm.toml"))
    receipt = {"source": str(source), "source_sha256": sha(source),
               "projection": [
                   "Replace the AppKit-only runMotion entry with the Linux host group.",
                   "Record first callbacks at startup and after the shared reduce policy resumes.",
                   "Retain the original particle positions, alpha curve and glow. Stop " +
                   ("uses the original per-node cancel calls for the diagnostic baseline." if baseline else
                    "resets the same channels once using the common batch cancel."),
                   "Adds optional local diagnostic timing." if diagnostics else "Uses the shared continuous sampling at the original boundary.",
               ],
               "files": {p.relative_to(app).as_posix(): sha(p)
                         for p in (app / "src/motion.cj", app / "src/main.cj", app / "cjpm.toml", app / "run.sh")}}
    (app / "motion-source.json").write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    for parameter in ("source", "framework", "app"):
        parser.add_argument(parameter, type=Path)
    parser.add_argument("--diagnostics", action="store_true")
    parser.add_argument("--baseline", action="store_true")
    args = parser.parse_args()
    prepare(args.source, args.framework, args.app, args.diagnostics, args.baseline)

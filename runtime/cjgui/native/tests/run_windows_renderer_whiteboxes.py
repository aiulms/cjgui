#!/usr/bin/env python3
"""Build and (on Windows) run the six CJGUI Windows renderer whitebox tests.

The six test translation units include the private header
``cjgui_windows_renderer_internal.h`` and link one static archive built from the
16 split renderer units plus the three sibling units.  Three archives are
produced, each from its own object directory:

* ``whitebox``  -- every unit compiled with ``CJGUI_WIN_WHITEBOX``.
* ``restore``   -- every renderer unit additionally compiled with
                   ``CJGUI_WIN_RESTORE_FIXTURE_HOOKS`` (the fixture hooks turn
                   calloc/free/CreateEventW/CloseHandle/WaitForSingleObject/
                   GetCurrentThreadId into observations implemented by the
                   restore test object).
* ``prep``      -- only the scene unit additionally compiled with
                   ``CJGUI_WIN_PREP_CLOSE_FIXTURE_HOOKS`` (fprintf ->
                   observe_fprintf); every other member is the standard object.

Each executable links exactly ``test.o -> its archive -> Windows system
libraries``.  Production objects and the two hook archives are never mixed.

Usage (offline build gate, Linux/macOS MinGW cross compiler)::

    python3 -B run_windows_renderer_whiteboxes.py --build-only \
        --native-include <sdk>/native/include \
        --native-src <sdk>/native/src \
        --tests-dir <repo>/runtime/cjgui/native/tests \
        --gcc x86_64-w64-mingw32-gcc --ar x86_64-w64-mingw32-ar \
        --out-dir /tmp/cjgui-whitebox-build

Remove ``--build-only`` on a Windows x64 host to build and execute all six
tests, each in its own working directory with separate stdout/stderr logs.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import time
from collections import Counter
from pathlib import Path

# The renderer closure is a frozen whitelist.  Never glob native_src: the SDK
# package must contain exactly these units, and unrelated files (tests, config
# support, posix compat) must not leak into the archive.
RENDERER_UNITS = (
    'cjgui_windows_renderer_kernel.c',
    'cjgui_windows_renderer_app.c',
    'cjgui_windows_renderer_gfx.c',
    'cjgui_windows_renderer_textraster.c',
    'cjgui_windows_renderer_geometry.c',
    'cjgui_windows_renderer_scene.c',
    'cjgui_windows_renderer_scroll_bands.c',
    'cjgui_windows_renderer_present.c',
    'cjgui_windows_renderer_pointer_input.c',
    'cjgui_windows_renderer_plain_engine.c',
    'cjgui_windows_renderer_ownedtext_gate.c',
    'cjgui_windows_renderer_installed_range.c',
    'cjgui_windows_renderer_api_window_selection.c',
    'cjgui_windows_renderer_api_scene_diagnostics.c',
    'cjgui_windows_renderer_api_services.c',
    'cjgui_windows_renderer_probes_and_answers.c',
)

SIBLING_UNITS = (
    'cjgui_windows_wic.c',
    'cjgui_windows_platform_answers.c',
    'cjgui_windows_system_services.c',
)

# test -> archive mode.  Only these two tests use a hook archive.
TESTS = {
    'windows_display_transport_test': 'whitebox',
    'windows_focus_selection_test': 'whitebox',
    'windows_frame_evidence_readback_test': 'whitebox',
    'windows_ordinary_restore_paint_test': 'restore',
    'windows_preparation_close_test': 'prep',
    'windows_ui_execution_timing_test': 'whitebox',
}

REQUIRED_TEST_INPUTS = tuple(f'{name}.c' for name in TESTS) + (
    'windows_ordinary_restore_dispatch_fixture.h',
    'windows_ordinary_restore_fixture_hooks.h',
    'windows_preparation_close_fixture_hooks.h',
)

# System libraries from the Windows application template link-option.
LINK_FLAGS = ('-Wl,--gc-sections',)
SYSTEM_LIBS = (
    '-ld3d11', '-ld3dcompiler', '-ldxgi', '-ldxguid', '-ldwrite', '-limm32',
    '-luuid', '-luser32', '-lgdi32', '-ladvapi32', '-lole32',
    '-lwindowscodecs', '-lws2_32',
)

CFLAGS = ('-std=c11', '-O2', '-D_WIN32_WINNT=0x0A00', '-Wall', '-Wextra')
WARNING_RE = re.compile(r'\[(-W[^\]]+)\]')
MARKER = '.cjgui-whitebox-build'


class BuildError(RuntimeError):
    pass


def configure_utf8_stdio() -> None:
    """Force UTF-8 for our own output when the host default is not UTF-8.

    Simplified-Chinese Windows defaults stdio to GBK/CP936, where printing
    non-ASCII text can raise ``UnicodeEncodeError``.  ``reconfigure`` exists
    on Python 3.7+; if a wrapped stream refuses it, keep the default.
    """
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, 'reconfigure', None)
        if reconfigure is None:
            continue
        try:
            reconfigure(encoding='utf-8', errors='replace')
        except (AttributeError, OSError, ValueError):
            pass


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open('rb') as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b''):
            digest.update(chunk)
    return digest.hexdigest()


def run(cmd, cwd, log_path: Path):
    result = subprocess.run(
        cmd, cwd=str(cwd), capture_output=True, text=True,
        encoding='utf-8', errors='replace')
    log_path.write_text(
        '$ ' + ' '.join(str(part) for part in cmd) + '\n'
        + result.stdout + result.stderr, encoding='utf-8')
    if result.returncode != 0:
        raise BuildError(
            f'command failed ({result.returncode}): {" ".join(map(str, cmd))}\n'
            + '\n'.join((result.stdout + result.stderr).splitlines()[-25:]))
    return result


def is_pe_x64(path: Path) -> bool:
    with path.open('rb') as handle:
        head = handle.read(0x200)
    if len(head) < 0x40 or head[:2] != b'MZ':
        return False
    offset = struct.unpack_from('<I', head, 0x3c)[0]
    with path.open('rb') as handle:
        handle.seek(offset)
        header = handle.read(26)
    if len(header) < 26 or header[:4] != b'PE\0\0':
        return False
    machine, = struct.unpack_from('<H', header, 4)
    optional_magic, = struct.unpack_from('<H', header, 24)
    return machine == 0x8664 and optional_magic == 0x20b


def prepare_out_dir(out_dir: Path) -> None:
    if out_dir.exists():
        if not out_dir.is_dir():
            raise BuildError(f'--out-dir is not a directory: {out_dir}')
        entries = [entry.name for entry in out_dir.iterdir()]
        if entries and MARKER not in entries:
            raise BuildError(
                f'refusing to clean non-empty directory without {MARKER}: {out_dir}')
        for entry in out_dir.iterdir():
            if entry.is_dir():
                shutil.rmtree(entry)
            else:
                entry.unlink()
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / MARKER).write_text(
        'generated by run_windows_renderer_whiteboxes.py\n', encoding='utf-8')


class Builder:
    def __init__(self, args):
        self.args = args
        self.native_include = Path(args.native_include).resolve()
        self.native_src = Path(args.native_src).resolve()
        self.tests_dir = Path(args.tests_dir).resolve()
        self.out_dir = Path(args.out_dir).resolve()
        self.gcc = args.gcc
        self.ar = args.ar
        self.extra_defines = (
            ('-DCJGUI_WINDOWS_SCENE_CONTRACT_TEST',) if args.contract_test else ())
        self.standard_defines = ('-DCJGUI_WIN_WHITEBOX',) + self.extra_defines
        self.warnings = Counter()
        self.sources = {}
        self.archives = {}
        self.tests = {}
        self.selected = self.select_tests(args.filter)

    # ------------------------------------------------------------------ setup
    def validate(self):
        for label, path in (
                ('--native-include', self.native_include),
                ('--native-src', self.native_src),
                ('--tests-dir', self.tests_dir)):
            if not path.is_dir():
                raise BuildError(f'{label} is not a directory: {path}')
        if not (self.native_include / 'cjgui_internal_renderer.h').is_file():
            raise BuildError(
                f'missing cjgui_internal_renderer.h in {self.native_include}')
        if not (self.native_src / 'cjgui_windows_renderer_internal.h').is_file():
            raise BuildError(
                f'missing cjgui_windows_renderer_internal.h in {self.native_src}')
        for unit in RENDERER_UNITS:
            if not (self.native_src / unit).is_file():
                raise BuildError(f'missing renderer unit: {self.native_src / unit}')
        self.siblings = [
            self.native_src / unit for unit in SIBLING_UNITS
            if (self.native_src / unit).is_file()]
        missing_siblings = [
            unit for unit in SIBLING_UNITS
            if not (self.native_src / unit).is_file()]
        if missing_siblings:
            print('note: sibling units not found, continuing without: '
                  + ', '.join(missing_siblings))
        for name in REQUIRED_TEST_INPUTS:
            if not (self.tests_dir / name).is_file():
                raise BuildError(f'missing test input: {self.tests_dir / name}')
        for name in TESTS:
            text = (self.tests_dir / f'{name}.c').read_text(encoding='utf-8')
            if re.search(r'#include\s+"[^"\n]*cjgui_windows_renderer[.]c"', text):
                raise BuildError(
                    f'{name}.c still directly includes the monolithic renderer source')
            if '"cjgui_windows_renderer_internal.h"' not in text:
                raise BuildError(
                    f'{name}.c does not include cjgui_windows_renderer_internal.h')
        machine = subprocess.check_output(
            [self.gcc, '-dumpmachine'], text=True,
            encoding='utf-8', errors='replace').strip()
        if not re.match(r'^x86_64.*(mingw|windows)', machine):
            raise BuildError(f'{self.gcc} does not target x86_64 Windows: {machine}')
        self.toolchain = {
            'gcc': self.gcc,
            'gcc_dumpmachine': machine,
            'gcc_version': subprocess.check_output(
                [self.gcc, '--version'], text=True,
                encoding='utf-8', errors='replace').splitlines()[0],
            'ar': self.ar,
            'ar_version': subprocess.check_output(
                [self.ar, '--version'], text=True,
                encoding='utf-8', errors='replace').splitlines()[0],
        }

    def select_tests(self, filters):
        names = list(TESTS)
        if filters:
            names = [name for name in names
                     if any(needle in name for needle in filters)]
            if not names:
                raise BuildError('--filter matched no whitebox test')
        return names

    # --------------------------------------------------------------- compile
    @property
    def include_flags(self):
        return ('-I', str(self.native_include),
                '-I', str(self.native_src),
                '-I', str(self.tests_dir))

    def compile(self, source: Path, obj: Path, log: Path, defines):
        cmd = [self.gcc, *CFLAGS, *defines, *self.include_flags,
               '-c', str(source), '-o', str(obj)]
        result = run(cmd, self.native_src, log)
        groups = Counter(WARNING_RE.findall(result.stderr))
        self.warnings[obj.stem] += sum(groups.values())
        self.sources[str(source)] = sha256(source)
        return groups

    def compile_set(self, units, obj_dir: Path, defines, suffix) -> list[Path]:
        obj_dir.mkdir(parents=True, exist_ok=True)
        objects = []
        for source in units:
            obj = obj_dir / (source.stem + '.o')
            self.compile(source, obj, obj_dir / (source.stem + f'.{suffix}.cc.log'),
                         defines)
            objects.append(obj)
        return objects

    def archive(self, objects, archive_path: Path, log: Path):
        archive_path.parent.mkdir(parents=True, exist_ok=True)
        archive_path.unlink(missing_ok=True)
        run([self.ar, 'rcs', str(archive_path), *map(str, objects)], self.native_src, log)
        members = subprocess.check_output(
            [self.ar, 't', str(archive_path)], text=True,
            encoding='utf-8', errors='replace').splitlines()
        wanted = [obj.name for obj in objects]
        if members != wanted:
            raise BuildError(
                f'archive member mismatch for {archive_path}: {members} != {wanted}')
        self.archives[archive_path.stem] = {
            'path': str(archive_path),
            'sha256': sha256(archive_path),
            'members': members,
        }

    # ------------------------------------------------------------------ build
    def build(self):
        self.validate()
        prepare_out_dir(self.out_dir)
        build_dir = self.out_dir / 'build'
        lib_dir = self.out_dir / 'lib'
        bin_dir = self.out_dir / 'bin'

        print('toolchain:', self.toolchain['gcc_version'], '/', self.toolchain['ar_version'])
        print('target:', self.toolchain['gcc_dumpmachine'])

        renderer_sources = [self.native_src / unit for unit in RENDERER_UNITS]
        sibling_sources = self.siblings

        standard_objs = self.compile_set(
            renderer_sources, build_dir / 'whitebox', self.standard_defines, 'whitebox')
        sibling_objs = self.compile_set(
            sibling_sources, build_dir / 'whitebox', self.standard_defines, 'whitebox')
        standard_archive = lib_dir / 'libcjgui_internal_renderer_whitebox.a'
        self.archive(standard_objs + sibling_objs, standard_archive,
                     lib_dir / 'whitebox.ar.log')
        print(f'archive whitebox: {len(standard_objs + sibling_objs)} members')

        restore_defines = self.standard_defines + ('-DCJGUI_WIN_RESTORE_FIXTURE_HOOKS',)
        restore_objs = self.compile_set(
            renderer_sources, build_dir / 'restore', restore_defines, 'restore')
        restore_archive = lib_dir / 'libcjgui_internal_renderer_restore.a'
        self.archive(restore_objs + sibling_objs, restore_archive,
                     lib_dir / 'restore.ar.log')
        print(f'archive restore: {len(restore_objs + sibling_objs)} members '
              '(all renderer units hooked)')

        prep_defines = self.standard_defines + ('-DCJGUI_WIN_PREP_CLOSE_FIXTURE_HOOKS',)
        prep_dir = build_dir / 'prep'
        prep_dir.mkdir(parents=True, exist_ok=True)
        scene_name = 'cjgui_windows_renderer_scene.c'
        prep_scene = prep_dir / 'cjgui_windows_renderer_scene.o'
        self.compile(self.native_src / scene_name, prep_scene,
                     prep_dir / 'cjgui_windows_renderer_scene.prep.cc.log',
                     prep_defines)
        prep_objs = [
            prep_scene if obj.stem == 'cjgui_windows_renderer_scene' else obj
            for obj in standard_objs]
        prep_archive = lib_dir / 'libcjgui_internal_renderer_prep.a'
        self.archive(prep_objs + sibling_objs, prep_archive,
                     lib_dir / 'prep.ar.log')
        print(f'archive prep: {len(prep_objs + sibling_objs)} members '
              '(scene unit hooked)')

        archive_for = {
            'whitebox': standard_archive,
            'restore': restore_archive,
            'prep': prep_archive,
        }
        test_obj_dir = build_dir / 'tests'
        test_obj_dir.mkdir(parents=True, exist_ok=True)
        for name in self.selected:
            test_source = self.tests_dir / f'{name}.c'
            test_obj = test_obj_dir / f'{name}.o'
            # Test translation units are deliberately NOT compiled with either
            # hooks macro: they provide the observation functions and must call
            # the real system APIs themselves.
            self.compile(test_source, test_obj,
                         test_obj_dir / f'{name}.whitebox.cc.log',
                         self.standard_defines)
            archive = archive_for[TESTS[name]]
            exe = bin_dir / f'{name}.exe'
            exe.parent.mkdir(parents=True, exist_ok=True)
            link_log = bin_dir / f'{name}.link.log'
            run([self.gcc, '-o', str(exe), str(test_obj), str(archive),
                 *LINK_FLAGS, *SYSTEM_LIBS], self.native_src, link_log)
            if not is_pe_x64(exe):
                raise BuildError(f'linked output is not PE x64: {exe}')
            self.tests[name] = {
                'exe': str(exe),
                'sha256': sha256(exe),
                'size': exe.stat().st_size,
                'pe_machine': 'x86_64',
                'archive': archive.name,
                'warnings': self.warnings[test_obj.stem],
            }
            print(f'linked {name}.exe [{archive.name}] '
                  f'{exe.stat().st_size} bytes')

        summary = {
            'format': 1,
            'generated_at': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
            'host': sys.platform,
            'toolchain': self.toolchain,
            'defines': {
                'standard': list(self.standard_defines),
                'restore': list(restore_defines),
                'prep': list(prep_defines),
            },
            'sources': self.sources,
            'archives': self.archives,
            'tests': self.tests,
            'warnings': dict(sorted(self.warnings.items())),
        }
        (self.out_dir / 'build-summary.json').write_text(
            json.dumps(summary, indent=2, sort_keys=True) + '\n',
            encoding='utf-8')
        return summary

    # -------------------------------------------------------------------- run
    def run_tests(self):
        if sys.platform != 'win32':
            raise BuildError(
                'PE execution requires a Windows x64 host; use --build-only on '
                f'{sys.platform}')
        run_root = self.out_dir / 'run'
        failures = []
        for name in self.selected:
            work = run_root / name
            work.mkdir(parents=True, exist_ok=True)
            exe = Path(self.tests[name]['exe'])
            print(f'run {name} (cwd={work})', flush=True)
            try:
                result = subprocess.run(
                    [str(exe)], cwd=str(work), capture_output=True, text=True,
                    encoding='utf-8', errors='replace',
                    timeout=self.args.timeout)
                code = result.returncode
                stdout, stderr = result.stdout, result.stderr
            except subprocess.TimeoutExpired as exc:
                code = 'timeout'
                stdout = (exc.stdout or b'').decode('utf-8', 'replace') \
                    if isinstance(exc.stdout, bytes) else (exc.stdout or '')
                stderr = (exc.stderr or b'').decode('utf-8', 'replace') \
                    if isinstance(exc.stderr, bytes) else (exc.stderr or '')
            (work / 'stdout.log').write_text(stdout, encoding='utf-8')
            (work / 'stderr.log').write_text(stderr, encoding='utf-8')
            self.tests[name]['run_exit'] = code
            status = 'ok' if code == 0 else 'FAILED'
            print(f'  {name}: {status} exit={code}')
            if code != 0:
                failures.append(name)
        return failures


def main(argv=None):
    configure_utf8_stdio()
    parser = argparse.ArgumentParser(
        description='Build and run the six Windows renderer whitebox tests.')
    parser.add_argument('--native-include', required=True,
                        help='directory containing cjgui_internal_renderer.h')
    parser.add_argument('--native-src', required=True,
                        help='directory containing the 16 renderer .c units')
    parser.add_argument('--tests-dir', required=True,
                        help='runtime/cjgui/native/tests')
    parser.add_argument('--gcc', required=True, help='x86_64 Windows GCC')
    parser.add_argument('--ar', required=True, help='x86_64 Windows ar')
    parser.add_argument('--out-dir', required=True,
                        help='build/run output directory (owned by this script)')
    parser.add_argument('--build-only', action='store_true',
                        help='compile and link only; never execute the PE files')
    parser.add_argument('--contract-test', action='store_true',
                        help='add -DCJGUI_WINDOWS_SCENE_CONTRACT_TEST to the '
                             'whole whitebox set')
    parser.add_argument('--filter', action='append', default=[],
                        help='only build/run tests whose name contains this text '
                             '(repeatable)')
    parser.add_argument('--timeout', type=int, default=180,
                        help='per-test execution timeout in seconds (default 180)')
    args = parser.parse_args(argv)

    try:
        builder = Builder(args)
        summary = builder.build()
        if not args.build_only:
            failures = builder.run_tests()
            summary['run'] = {
                name: builder.tests[name].get('run_exit', 'not-run')
                for name in builder.selected
            }
            (builder.out_dir / 'build-summary.json').write_text(
                json.dumps(summary, indent=2, sort_keys=True) + '\n',
                encoding='utf-8')
            if failures:
                print('FAILED: ' + ', '.join(failures))
                return 1
        print(f'whitebox build complete: {len(builder.selected)}/6 tests, '
              f'output {builder.out_dir}')
        return 0
    except BuildError as exc:
        print(f'error: {exc}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())

# CJGUI Windows x64 source exporters

Two independent source freezers live in this directory.

## SDK exporter

`export_windows_sdk.py` builds the controlled-source development-preview SDK.
It exports one Git revision: the repository `HEAD` by default, or a full commit
SHA passed to `--source-revision` for a release. `--source-tree` exports the
current working tree for local experiments only (the release export uses a
fixed commit).

- The common framework is selected recursively from `runtime/cjgui/src`: every
  production `.cj` (all `*_test.cj` excluded), with subdirectories such as
  `demo_support/` preserved. `framework/framework-sources.txt` is generated
  from the files actually exported. The historical 138-name Linux list is no
  longer read by this exporter, and both Windows extra-list files
  (`framework-sources-extra.txt`, `shared-sources-r17-extra.txt`) are retired
  empty placeholders.
- Windows Cangjie 1.1.5 (`cjc.exe` / `cjc-frontend.exe`) requires a single
  `.cj` file name of at most 206 characters; 207 fails with `No such file or
  directory` regardless of the total path length. The exporter therefore emits
  every `.cj` name at most 140 characters: a longer name becomes
  `<first 123 stem characters>__<12 hex sha256>.cj` (subdirectories such as
  `demo_support/` preserved), deterministically derived from the repository
  origin. `source-manifest.json` keeps the original repository path in
  `origin`; `VERSION.json` records `framework_filename_max_chars` and
  `framework_shortened_source_count`.
- Export paths (original, shortened, parent directories) are unique ignoring
  case: `lower()` and Unicode `casefold()` are compared independently, and each
  segment is also compared after Windows-style trailing `.`/space trimming, so
  `sol_ς.cj`/`sol_σ.cj` and `sol_alias.md`/`sol_alias.md.` are refused with both
  origins named. Every path must match `[A-Za-z0-9_./-]+`, end no segment in
  `.`/space and use no DOS reserved device name, matching the receiver's
  `Assert-Sdk` and Win32 path semantics; `--replace` verifies the staged tree
  with `verify_export` before switching. The write precheck, `verify_export` and
  the Wave 3 alignment gate share one three-stage path-tree verifier, which also
  refuses parent directories that differ only by case (`SolCase/` vs `solcase/`)
  and file/parent/`source-manifest.json` cross-conflicts (`docs/SolNode` vs
  `docs/solnode/nested.md`).
- The shared-operation core (production sources, the same-revision Python
  clients `client.py`, `cjgui_document_client.py`, `cjgui_generated_client.py`,
  `cjgui_generated_edit.py`, `cjgui_ui_document.py`, `example_generated_edit.py`
  and its guides), `examples/rule_set_application` and the complete 21-file
  `split_v1` native closure are read from that same revision. The rule-set
  manifest is rewritten to the SDK sibling layout (`../shared_operation_core`)
  and every manifest is aligned to the selected Cangjie SDK version.
- `APPROVED_SHARED_SOURCE` and the `--shared-source` mixed-source route,
  `COMMON_OVERLAYS`, the inline r17 window guard, and the
  `framework-backports.json` / `native-backports.json` /
  `shared-core-backports.json` application logic are retired from this
  exporter. The two JSON backport files are empty lists; the exporter does not
  read them.
- The live native tree remains the `split_v1` whitelist authority: the legacy
  monolith, a missing renderer unit/private header and any unregistered
  `cjgui_windows_renderer_*` file refuse the export. When exporting from a
  commit, every selected live native byte must equal the commit's byte, so a
  dirty native tree cannot be exported under a commit identity.

The physical diagnostic exporter keeps its own historical inputs; it is not a
consumer of the SDK exporter's revision policy.

## Physical diagnostic exporter

`export_physical_source.py` freezes the November 9 main-tree commit
`2258623f6c77b77717afd0ae678cf54b12bc87ff`. The source package uses the
[Linux platform source list](../../linux/framework-sources.txt), the
[physical additional dependency list](physical-framework-sources-extra.txt)
(the first 15 entries of the SDK list; the pinned commit does not contain the
later workspace overlays), the same-version shared-operation core and
notification-threshold application. The legacy single-file mode also takes the
Windows renderer, WIC decoder, platform answers and renderer header from the
pinned commit. The split mode takes the complete 21-file native closure (15
renderer units, three sibling C files and three headers) from a verified
Windows SDK package. The Windows configuration uses GCC/AR and an explicitly
selected Windows SDK. The physical
2026-11-11 delivery uses official 1.1.5 with user approval: official 1.1.3
crashed before main on this machine. The Mac/shared source baseline stays 1.1.3. It contains no macOS link flags,
legacy build products or Pharos application dependencies.

The app is derived from the [mixed-form template](../../../templates/application/mixed_form/).
The transform changes the package and platform labels and wraps the existing
form in the shared scroll area. The footer reads the applied configuration
version from the shared draft snapshot. A local action message applies to the
snapshot that produced it. Field bindings, business state, validation, actions,
and the generated region keep their existing owner. The app applies
drafts in memory and has no project file to save.

## Freeze and sync

The split physical package takes its native closure from the same verified SDK
package that feeds Windows consumers. From the Mac checkout root, pass the SDK
directory and the SHA-256 of its `source-manifest.json`:

```sh
python3 -B runtime/cjgui/platforms/windows/scripts/export_physical_source.py \
  --sdk-version 1.1.5 --replace \
  --output work/windows-physical-split/source \
  --windows-client "$PWD/runtime/cjgui/shared_operation_core/client.py" \
  --windows-native-sdk /absolute/path/to/cjgui-windows-dev-preview \
  --expected-native-sdk-manifest-sha256 <source-manifest.json sha256>
python3 -B runtime/cjgui/platforms/windows/scripts/sync_physical.py work/windows-physical-split/source
```

The exporter verifies the SDK manifest pin and `VERSION.json` (profile, SDK
version, `windows_renderer_source.layout == "split_v1"` and 15 unique renderer
basenames), every indexed size and SHA-256, the exact 21-file native closure and
the absence of symlinks, unindexed native files and the legacy monolith. Only
those verified bytes are written to `native/src` and `native/include`; each
physical manifest row records its SDK package path and SHA-256, and the metadata
records the SDK manifest SHA-256. The SDK native closure is never combined with
the pinned WIC, renderer header or monolith.

For a historical single-file package, use the mutually exclusive
`--windows-renderer` overlay instead:

```sh
python3 -B runtime/cjgui/platforms/windows/scripts/export_physical_source.py \
  --sdk-version 1.1.5 --replace \
  --windows-client "$PWD/runtime/cjgui/shared_operation_core/client.py" \
  --windows-renderer "$PWD/runtime/cjgui/platforms/windows/native/cjgui_windows_renderer.c"
```

`--working-tree` on a checkout that already contains the split renderer requires
`--windows-native-sdk` and its manifest pin. The legacy command above remains
for historical inputs and the frozen 2026-11-11 delivery.

The JSON output includes the source directory and SHA-256 of its manifest.
Use `--windows-client /absolute/path/to/client.py` for an explicitly selected
same-version client that understands the Windows loopback descriptor. Without
that override, the bundle carries the pinned checkout's original Python
client. An earlier intact export can be updated with `--replace`. If it has
been edited, choose a different output path and preserve the modified files.

The sync command uses existing `winbox push` and SSH, verifies an existing owned
source snapshot before replacing it, and serializes replacement with a remote lock.
It removes its unique transfer archive on success or failure while the channel is
reachable. On a lost connection, inspect the exact token reported by the command;
do not clear unrelated temporary directories. The destination is `D:\cjgui\src\mixed-form`.
Keep the manifest SHA-256 from the Mac output to pass independently to the
build. The Windows script checks the transferred files and rejects
unindexed files.

## Build and run on Windows

```powershell
$source = 'D:\cjgui\src\mixed-form'
$pin = '<manifest_sha256 from Mac>'
$bin = 'D:\cjgui\tools\mingw64-15.2.0\mingw64\bin'
pwsh -NoProfile -File "$source\build_physical.ps1" -ExpectedManifestSha256 $pin -Gcc "$bin\gcc.exe" -Ar "$bin\ar.exe" -StagedCodegen -TimeoutSeconds 1200
```

Add `-NativeOnly` to compile the C translation units indexed as top-level
`native/src/*.c` in the certified source manifest (18 units for a split package,
three for the historical packages), verify the archive members and record the
archive SHA-256 without starting the Cangjie tools. The builder compares that
indexed unit list with the actual `native/src` directory and rejects empty,
nested, unindexed or duplicate entries. For the full build, `cjc.exe` and
`cjpm.exe` must resolve to the SDK
in the ordinary process environment. The default SDK root is
`D:\cangjie\<manifest.sdk>\cangjie` (1.1.5 for this delivery). Use `-SdkRoot` and `-WorkRoot` if the
installation or owned build directory uses another verified location.

Build logs and raw process results are in the owned work directory under
`logs`. A successful application build publishes `build-receipt.json` with
the executable's x64 identity and hash. The current verified executable,
receipt, and launcher are in `D:\cjgui\delivery\mixed-form-11cc83b8`. Previous
candidate directories are retained for rollback and their corresponding
failure evidence. For subsequent builds, run the same launcher from the
synced source with `-WorkRoot D:\cjgui\work\mixed-form`
to select that build's receipt. In the interactive session, the launcher verifies
the receipt, inherits the SDK environment, and creates and retires a private
TEMP directory for the running instance.

```powershell
pwsh -NoProfile -File D:\cjgui\delivery\mixed-form-11cc83b8\run_physical.ps1 -WorkRoot D:\cjgui\delivery\mixed-form-11cc83b8 -RunName local-unique-name
```

From Mac, the same normal launch enters the current interactive Windows desktop:

```sh
winbox spawn pwsh.exe --cwd 'D:\cjgui\delivery\mixed-form-11cc83b8' --args '-NoProfile -WindowStyle Hidden -File D:\cjgui\delivery\mixed-form-11cc83b8\run_physical.ps1 -WorkRoot D:\cjgui\delivery\mixed-form-11cc83b8 -RunName desktop-unique-name'
```

Use a fresh run name to preserve each required session's evidence. Add `-TraceTiming`
only for device/timing diagnostics. The runner samples local QPC elapsed time and
CPU/memory/resources every 250 ms, records normal or forced exit, and bounds each
session to 30 minutes by default. These samples are not pixel presentation latency.
The descriptor contains a credential: keep it in its private directory and pass
its path to the client; do not paste its contents into a report. The app emits
`CJGUI_MIXED_DESCRIPTOR` for the existing mixed-form client. Start the client
with the descriptor from that running instance:

```powershell
python -X utf8 -B "$source\app\client.py" "$descriptor" inspect
```

The precise shared-core changes are in [framework-backports.json](framework-backports.json).
They remove a duplicate Windows-only declaration and route Home and End in
single-line fields to the existing document boundary intents. Both changes
are applied in the main tree and the file is retained only because this
historical physical exporter still reads it; the SDK exporter no longer
applies it or either of the other two backport JSON files, which are now empty
lists.
The manifest records original and derived file hashes, the backport hash, selected
SDK, explicit Python/native overlays, and commit. Frozen exports are consumption
boundaries; they do not replace the main tree or E/H changes.

Close the app normally before reusing its build target. The builder retains
the owned target, staged inputs, native archive and raw logs. It retires
temporary C objects, temporary compiler files and replaced staging copies
after the build attempt. For display validation, use a smaller window size
to exercise the form's scroll area after populating the generated region.

Changes to Cangjie inputs, package configuration, or SDK tools retire the owned
target. For Python, launcher, and native changes, the script retains the target
directory and asks cjpm for a fresh EXE. Retaining the directory can still lead
to a full Cangjie compile. Keep a verified delivery outside the build target.

The tested `-StagedCodegen` route is specific to the 1.1.5 SDK and the frozen
framework's optimization level 0. It compiles the framework on Windows with the
SDK frontend, `opt` at O0, and `llc` at O1 with the Cangjie pipeline enabled.
The resulting typed archive and the manifest-derived native archive (18 units
for the split package) feed the consumer's ordinary `cjpm build --skip-script`.
The measured frontend, opt, llc, and consumer
steps took 92, 23, 280, and 36 seconds respectively. The regular cold cjpm path
also produced an executable in 28 minutes on this node. Later cold attempts
reached 30- and 60-minute limits. The builder retains the logs and exits for each
attempt. A failed restore retains the previous inputs for recovery.

To retrieve a run without exposing descriptor contents, use the existing channel:

```sh
winbox pull D:/cjgui/evidence/physical-20261111/desktop-unique-name/run-result.json ./run-result.json
winbox pull D:/cjgui/evidence/physical-20261111/desktop-unique-name/stdout.log ./stdout.log
```

Global environment installation, official package hashes, rollback and physical
acceptance evidence are in [the phase report](../../../../../work/windows-physical-20261111/REPORT.md).

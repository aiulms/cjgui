# CJGUI framework source preview

macOS source preview for the first-version candidate, supplied for local builds.
Start with [the quick start](README.md). The exact payload is recorded by the exporter
in `source-manifest.json`; it contains export-relative names, source/content SHA-256,
origin (`identical` or `rewritten`) and file sizes. It contains no author checkout path
or endpoint capability. The manifest itself is excluded from its own content digest.

The author-side command remains valid from the original framework repository
(the exporter itself is not part of this source SDK; package users start with
the included create/run entry points in README.md):

```sh
zsh scripts/export_framework_preview.sh DESTINATION
# Default: --profile full, retaining the existing optional consumers.
zsh scripts/export_framework_preview.sh DESTINATION --profile macos-dev
```

Both profiles contain:

- `framework/cjgui/src/` and `shared_operation_core/src/`: every production source in
  the current packages' `src` directories, excluding `*_test.cj`. This is derived by
  `cjgui_package_source_paths`, rather than a list of public module names. New form,
  collection or other production modules therefore accompany their callers.
- Both `cjpm.toml` manifests, top-level macOS native `.m`/`.h` inputs, resources,
  normal `run_macos_application.sh`, `create_macos_application.sh`, and all four
  source templates (`ui-only`, `collaboration`, `mixed-form`, `command-surface`). Template domain/window
  test sources remain available to application developers; no test binary ships.
- The generic `client.py`, typed `cjgui_generated_client.py` and existing public
  Python consumption examples, all over the same application-issued descriptor.
- The first-version public contract at the package root: `PUBLIC-API.json` (the
  machine-readable stability list), `PUBLIC-API.md` (generated from it),
  `RELEASE-NOTES.md` and `MACOS-PERFORMANCE-BASELINE.md`. The same scanner ships as
  `framework/cjgui/scripts/check_public_api.py`.
- This explanation, a quick start, MACOS-CANDIDATE.md, the accessibility, layout and command guides,
  the host guide, and repository `LICENSE`/`NOTICE`
  beside the preview and each common package. Source terms remain Apache-2.0.

`macos-dev` is the bounded developer handoff: it includes the existing generated collection and rule-set window consumers, their rule-set domain dependency, and current layout/field/card usage. It excludes framework-history documents.
The optional `mixed-form --commands` entry composes the existing print-preset owner,
toolbar/palette/native menu, field feedback, slider, boolean and registered image.
Its context menu retains the clicked command button's live target; it does not
retarget a field request to another control. Default `mixed-form` and `ui-only`
remain offline. `command-surface` remains an independent small entry.
Its framework/client README pointers are local to the package. The default `full`
profile additionally retains the tree, generated-panel and adaptive-layout consumers
(the worked `polyline`/`simplePolygon` example is at
`consumers/adaptive_layout_public_consumer/README.md`). Their relative dependencies and
launchers are rewritten for the export tree; their whole source trees, including
consumer tests, remain included. They are not newly runtime-accepted by a source export.

Excluded in both profiles: target, `.cjgui`, native/lib, CJO/BC/object/archive caches,
framework `*_test.cj`, probes, native verification programs, artifacts, evidence,
fixtures, user data and the compiler/system SDK. Copies filter producer directories
before traversal. Existing selective standalone-cjc source profiles remain unchanged;
they are specialized probe/Linux inputs, not the cjpm export's source manifest.

The exporter hashes original inputs before copying, checks their bytes and production
membership again before publication, and removes its own staging directory on failure.
Changed sources make the export fail without publishing a mixed snapshot. This is not
a repository lock or a release signature. The normal runner materializes native caches
from these sources and records actual `source_origin` / `resource_origin`; successful
independent compilation and normal consumption are separate evidence.
Two source-lock formats drive the same exit. **Closure lock (format 2)** covers the
whole delivery closure — common sources, top-level native `.m/.h` ABI inputs,
`build.cj`, runner/build scripts, `cjpm.toml` configuration, templates, assets and the
first-version public contract (`public_api_stability.json`, `PUBLIC_API.md`,
`preview/RELEASE-NOTES.md`, `preview/MACOS_PERFORMANCE_BASELINE.md`,
`scripts/check_public_api.py`) — by raw source SHA-256, and requires the lock set to
equal the export set exactly:
an added or dropped input is refused by name, and a moved native or script digest
is refused with its category (`native`, `script`, `template`, `asset`, `source`,
`build`, `config`). Write one with `--write-source-lock PATH` during a successful
export, then drive later exports with `--source-lock PATH`; two lock-driven exports
of the same inputs produce the identical `exported_content_sha256`. The older
**flat `.cj` map** remains supported unchanged: omitting a required non-test
template source is an error there, and optional `*_test.cj` files may sit outside
it. In both modes the manifest covers the actual exported native headers and
public Python clients as well as Cangjie sources, and each entry records its
delivery `category`, its raw `source_sha256` and its exported `sha256`
(`origin` distinguishes byte-identical copies from export-time rewrites).

**Verifying a delivered package — two hash layers, do not mix them.** The
source-lock records *author-side input* hashes; the manifest's `files[]`
records the *unpacked output*: `path` is export-relative, `sha256`/`size` are
the exported bytes, `source_sha256` is the corresponding input hash. A
`rewritten` entry with `source_sha256 != sha256` is expected (intentional
export-time rewrite, e.g. link relocation), not lock corruption; comparing
lock input hashes directly against unpacked files misreports those documents
as tampered. Real tampering is any unpacked file deviating from its recorded
output `sha256`/`size`, or a missing file, and must fail verification. Do not
regenerate the input lock to silence rewritten entries, and do not modify
already-delivered packages. The quick start includes a stdlib-only
`verify_sdk_hashes.py` example that checks every unpacked file against the
manifest, pins the lock file itself via `source_lock.sha256`, cross-checks
each `source_sha256` against the lock inputs, and optionally verifies the
author checkout input-by-input with `--source-root`; any mismatch exits
non-zero and names the file.

**First-version support subset.** The exported `PUBLIC-API.json`
(`public_api_stability.json`, format 1) contains 632 rows, including 383 `supported` entries
(351 top-level, 32 members) and 249 `experimental` entries. Unlisted public symbols default to
`experimental`; `Internal` symbols and symbols unavailable on macOS are excluded from
`supported`. `PUBLIC-API.md` is generated from the same list by
`framework/cjgui/scripts/check_public_api.py write-doc`; in the unpacked package run
`python3 framework/cjgui/scripts/check_public_api.py check --root framework/cjgui
--stability PUBLIC-API.json` to repeat the signature, usage-attribution and
visual-group checks. This remains a first-version candidate: the package version stays
`0.0.0`, no stable version or binary ABI is announced, and only source compatibility
is described.

Within one candidate line, `supported` entries keep their names, declarations, existing
parameter order/types/required-ness and default-value semantics; only new symbols, new
overloads and new optional named parameters are additive (`additive_only`). Adding or
removing an enum value breaks exhaustive consumer matches and is therefore incompatible.
Removing or breaking a supported entry requires marking it `deprecated` in the list and in
`RELEASE-NOTES.md` for at least one candidate cycle. The public surface remains macOS
Apple Silicon (arm64), Cangjie 1.1.3 cjnative, the generated/composite interface protocol
2 surface the catalog publishes (`SURFACE`/`COMPONENT`/`COMPOSITE`/`ELEMENT`/`FIELD`/
`ACTION`/`SUPPORT`/`EVIDENCE` lines), the four source templates and the included
consumers. The `SURFACE` field `stability=experimental` describes the generated UI
protocol. Cangjie declarations and members have individual `supported` or
`experimental` levels in the API manifest. The internal native archive
(`libcjgui_internal_renderer.a`) and the application launcher archive are private build
products with no ABI promise. Rebuild a prebuilt App from the same source package.
The generated UI protocol also describes the composite element role `projection`
and its `source` token (`field_error`, `field_reason`, `action_reason`, `owner_status`).
A projection is read-only owner text resolved from the instance's frozen
snapshot on every build, and may be omitted by a factory when it has nothing to show;
a mounted projection must carry the owner's exact text.

**Three section 3F visual groups.** Effects (8 entries), animation (18 entries) and
vector graphics (16 entries) are listed as `supported` for signature checking. The F6
out-of-repository automated window evidence records 19/19 assertions passed, covering
gradient and clipped inner shadow, polyline and filled/stroked polygons, scaled hits,
in-flight animation retargeting and reduce-motion. Human observation remains pending.
Formal sign-off is recorded in an external verification ledger bound to the final export. The 7
host/event/node lifecycle members used by the status card are also `supported` member
rows, within the 32 supported members. Wave 14 adds two supported close lifecycle members,
`CjguiMacosApplicationHost.requestClose` and `CjguiComposableUiWindow.consumeApplicationExitRequest`.
The effects group includes gradient and
clipped inner shadow; a clipping container keeps the shadow of child nodes inside its
bounds and clips the child's outward projection at the container boundary
（裁剪容器内子节点外投影）. The animation group covers in-flight retargeting,
end-frame hold and reduce-motion. The vector group covers polyline and simple
filled/stroked polygons, scaling and the declared geometric hit test; the worked
`polyline`/`simplePolygon` example ships at
`consumers/adaptive_layout_public_consumer/README.md` in the full profile. Limits and
source locations are listed in `PUBLIC-API.md` and the candidate subset document.

**Performance and capacity.** Historical r32/r43/r55/r70/r72 numbers are recorded with
their original SDK identities in `MACOS-PERFORMANCE-BASELINE.md`. Home-scroll graphics
residency passed on v1 in two processes covering all 19 documents each. Affected Home
resource behavior, first narrow resize and the 16/32 ms targets remain pending on the
integrated candidate. Real 1 GiB document editing is complete for the recorded v1 PharosMarkR73 identity: original 1,073,741,824 B,
SHA-256 `5a12178877d7fd4f8335e873b582075b6ab8b4810a66b91fd1224463c7905283`; executable
SHA-256 `e84fff6cb0d3c17f737ae6110a4e575509d34c89d6baeabbf143c6a1ab5af47e`; head,
middle and tail edits, undo/redo, save, exit and a fresh-process reopen/continuation
completed; saves were 1,073,741,333 B and 1,073,741,336 B, with open/reopen to
writable at 1,287.665/1,779.987 ms and peak RSS 448.344 MiB. Whole-document
cross-document copy/paste is verified through 128 MiB (32 MiB and 128 MiB clean
roundtrips); 1 GiB whole-document cross-paste is untested and not claimed. This
package does not announce the remaining items as passed. VoiceOver navigation, the
full IME matrix, other platforms and strict performance/GPU-presentation limits remain
unverified for the current candidate.

The completed App embeds Cangjie runtime libraries plus its declared resources, while
the source preview requires the developer's Cangjie 1.1.3 and macOS SDK to rebuild.
UI-only starts without an endpoint; optional collaboration uses the existing permission
and descriptor contract. Neither the package nor a scripted client is a model runtime.


Source-document links are relocated to shipped files. Historical evidence and unshipped
source references remain labelled text rather than links to the author's checkout.
The source manifest records these documentation rewrites; it is not runtime acceptance.

DS52 新增 `framework/cjgui/src/composable_ui_collection_workspace.cj`（生产源，随 source set 自动入包）。holder 视图状态事务、集合挂载的发布/回滚/释放责任、公共集合工作区的最小用法与视图偏好范围见 README.md 的 DS52 段；它只描述当前包能力，不是运行时验收。

公共字体资源文档 `framework/cjgui/FONT_RESOURCES.md`、Lilex Regular / OFL.txt 和 mixed-form 的可选 `--fonts` 随同一 macos-dev 出口交付；生成方只引用公开 key/version，不包含作者字体路径或预注册系统字体依赖。

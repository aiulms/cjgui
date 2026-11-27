# CJGUI Shared Operation Client

`client.py` is the public Python entry for an application-issued CJGUI shared
operation descriptor. It is deliberately generic: resources, actions and
parameter shapes come from the running application, not from this repository
or a hard-coded consumer list.

This directory holds three public client layers over the same descriptor and
permission system:

| Client | What it is for |
| --- | --- |
| `client.py` | The generic CLI/importable API: read resources and live content, invoke dynamically named actions, observe changes. See [CLI workflow](#cli-workflow). |
| `cjgui_generated_client.py` | The typed client for **runtime-generated UI**: discover published capabilities, read the accepted structure, submit a candidate structure and observe acceptance. See [Runtime-generated UI](#runtime-generated-ui-experimental). |
| `cjgui_document_client.py` | The typed explicit-version layer for fixed-binding `text_document` workspaces. See [Typed document client](DOCUMENT_CLIENT.md). |

Neither adds a business owner, a model runtime or a second permission gateway;
a caller may use one or more against a single running application.

## Start a shared-document window

The normal document window starts **without** an external endpoint:

```sh
cd runtime/cjgui/examples/shared_document_window_app
zsh ./run.sh
```

For an explicitly authorized developer session, add `--with-connection` (and
optionally `--file PATH`). The running app prints one `DESCRIPTOR_PATH` line
to its standard output after its private endpoint is ready. It is the only
path a client needs; never guess a socket path or copy a descriptor out of its
private directory.

```sh
zsh ./run.sh --with-connection
# CJGUI_SHARED_DOCUMENT_READY DESCRIPTOR_PATH /private/.../connection.cjgui
```

The descriptor contains a capability. Keep its mode `0600`, do not commit it,
and do not paste it into bug reports. `describe --json` deliberately omits the
capability from its output; the legacy plain `describe` form is only for
private local inspection.

## CLI workflow

Run from this directory, substituting the emitted descriptor path. `--json`
keeps response fields ordered and machine-readable while decoding every
`*_UTF8_HEX` field to an additional `text` value.

```sh
python3 client.py "$DESCRIPTOR" --json describe
python3 client.py "$DESCRIPTOR" --json get
python3 client.py "$DESCRIPTOR" --json get --target RESOURCE_ID
python3 client.py "$DESCRIPTOR" --json window-interaction
python3 client.py "$DESCRIPTOR" --json read-range RESOURCE_ID START END DOCUMENT_VERSION
```

`GET_CONTEXT` includes an optional `WINDOW_*` block when the application has a
live composable window. `WINDOW_ACCEPTED_SCENE_VERSION` is the Cangjie scene
the native side accepted; `WINDOW_SUBMITTED_*` identifies a Metal submission;
`WINDOW_METAL_COMPLETED_FRAME_INDEX` advances only for a real completed
readback; and `WINDOW_OVERLAY_DRAWN_SCENE_VERSION` comes from the AppKit
overlay's `drawRect`. None means a person has necessarily seen the pixels:
`WINDOW_PRESENTATION_STATE unavailable` retains that honest platform limit.
`WINDOW_REFRESH_PENDING` and `WINDOW_LAST_NATIVE_FAILURE` describe a retained
temporary failure without converting a read into an implicit retry.

`WINDOW_COLLECTION` preserves the collection's selected/focused logical item
keys, including table keys such as `data:rule_80`. Nonempty keys use the existing
opaque-token bound (1..256 visible ASCII bytes, no whitespace or controls);
an empty key retains the `none` projection. Semantic, node, relation and action
identifiers retain their own validation. Collection metadata still requires
full-context authorization and is omitted from target-filtered reads.

`GET_WINDOW_PROGRESS` is the separately authorized, scalar-only read for a
live window's session/scene/frame progress. It intentionally contains no
resource list, field value, draft, component tree, focus, selection or layer.
After reading
the `WINDOW_SESSION` and the desired scene version, a caller can use the
client’s bounded, read-only wait entrance. It polls `GET_WINDOW_PROGRESS` at a
fixed interval; polling does not trigger build/layout/Metal work in the app.

`GET_WINDOW_INTERACTION` is a second, explicitly granted read for
`WINDOW_INTERACTION_VERSION`, `WINDOW_FOCUS`, optional UTF-16
`WINDOW_SELECTION`, `WINDOW_ACTIVE_LAYER`, and at most four `WINDOW_VIEWPORT`
facts. A viewport fact identifies its semantic scroll area and reports requested
`offset`, accepted offset, content/viewport extents, pending state, and solve
count; it does not identify a target row or prove visibility. These are
interaction/view facts, never text or domain content. Because a current window focus
or layer cannot be truthfully assigned to an arbitrary narrow resource scope,
the transport emits no interaction facts for an `IDS`-only grant and returns
`unauthorized_resource`; the action needs an `ALL` resource scope. Read
`ACTION` and `AUTH_SCOPE` dynamically rather than assuming either endpoint was
granted by an application.

```sh
python3 client.py "$DESCRIPTOR" wait-window cjgui_window_1 12 \
  --phase overlay --timeout-ms 2000 --poll-ms 100
```

The result line is `WINDOW_WAIT_OUTCOME completed|pending_failure|closed|timeout`.
The CLI returns `7` for timeout, `6` for a closed/replaced session, and `3`
for an outstanding refresh failure. Do not reuse a prior session identity after
a window has closed or reopened.

For an incremental, discardable public projection, use `observe` with an
explicit target scope. The first turn reads a target snapshot. Later turns
read `GET_CHANGES` and re-read only the changed targets; an expired cursor or
changed stream identity performs an explicit target resync. A timeout never
updates the cached projection, and an endpoint loss clears it and returns
`reconnect_required`: supply a fresh app-issued descriptor before resuming.

```sh
python3 client.py "$DESCRIPTOR" --json observe --target RESOURCE_ID \
  --turns 2 --interval-ms 100 --timeout-ms 2000
```

The observer cache is only a local view of resource IDs and wire snapshots;
use `observer.snapshots()` or CLI JSON `resources` to consume its latest
public content. One `observe_once` call has one monotonic timeout budget across
changes, every target reread and an explicit resync. Any timeout, protocol,
authorization or endpoint failure clears its cached view; multiple changed
targets are published together only after all rereads validate. The
application domain remains the source of truth. `GET_CONTEXT` without
`--target` retains its compatible full-context behavior. Explicit unknown
targets return `unknown_resource`; they are not silently replaced with a full
snapshot.

`GET_CONTEXT` may include an optional `STREAM_ID`. Current rule-set and
document owners emit it under the same owner lock/read boundary as `VERSION`
and the resources, so an `initial` or `resynced` observer result is already
bound to its cursor. A stream replacement—including one that resets to a lower
version—causes a resync before version comparison; a target reread must match
both its changes version and stream identity before publication. An older
provider without snapshot `STREAM_ID` remains compatible, but the observer
explicitly reports `snapshot_identity_unavailable` and uses a full resync on
each later turn instead of claiming reliable incremental observation.

Read the dynamic `ACTION`, `PARAMETER`, resource `documentVersion`, and
`positionUnit` fields before invoking an action. Current document positions
are `UTF8_BYTE`: offsets are byte positions and must not cut an accepted text
boundary. The current owner rejects UTF-8 scalar interiors plus CRLF, common
combining-mark/variation-selector/skin-tone and ZWJ adjacency, and pairs
regional indicators from the start of a consecutive run. This is a
conservative profile, not a claim of complete UAX #29 extended-grapheme
segmentation for every Unicode script; clients that need full grapheme-aware
editing must retain their platform segmenter and retry rejected offsets rather
than silently rounding a public replacement range. The normal document app
currently publishes `REPLACE_RANGE` and `REPLACE_RANGES` only for its editable
documents; discovery remains the source of truth for any particular app and
descriptor.

For an ordinary replacement, place multiline input in a file or standard
input rather than putting CJK or shell-newline escaping on the command line:

```sh
python3 client.py "$DESCRIPTOR" --json invoke DOCUMENT_VERSION REPLACE_RANGE \
  --target RESOURCE_ID --arg start=INTEGER:START --arg end=INTEGER:END \
  --arg-file text=/absolute/path/to/replacement.txt

printf '第一行\n第二行🙂' | python3 client.py "$DESCRIPTOR" --json invoke \
  DOCUMENT_VERSION REPLACE_RANGE --target RESOURCE_ID \
  --arg start=INTEGER:START --arg end=INTEGER:END --arg-stdin text
```

For `REPLACE_RANGES`, give the CLI an UTF-8 JSON array rather than encoding a
protocol body yourself. Every item has exactly `start`, `end`, and `text`; its
ranges are sorted original-version `UTF8_BYTE` offsets.

```json
[
  {"start": 3, "end": 6, "text": "A"},
  {"start": 9, "end": 12, "text": "第二处"}
]
```

```sh
python3 client.py "$DESCRIPTOR" --json invoke DOCUMENT_VERSION REPLACE_RANGES \
  --target RESOURCE_ID --arg-replacements-file replacements=/absolute/path/to/replacements.json
```

The client preserves raw protocol text by default for existing scripts. Its
recognizable exit statuses are:

| Status | Meaning |
| --- | --- |
| `0` | operation applied, or range was available |
| `2` | local client/descriptor/input/connection failure |
| `3` | remote protocol or rejected action result |
| `4` | exact-version conflict; re-read before retrying |
| `5` | denied action or resource scope |
| `6` | document was closed |
| `7` | bounded window-progress wait timed out |

An app can revoke a descriptor or close a document while a client is running.
Do not retry a `4`, `5`, or `6` result blindly: rediscover or re-read first;
only an application-issued fresh descriptor can restore a revoked capability.

## Importable API and atomic multi-range replacement

The same framing, descriptor privacy checks, UTF-8 byte accounting, response
parsing and exit-result vocabulary are available to Python callers. One
`REPLACE_RANGES` call uses ranges from one original document version; the
document accepts no overlapping/duplicate ranges, commits all valid ranges
once, and creates one human undo entry.

```python
from client import SharedOperationArgument, SharedOperationClient, TextReplacement

operation = SharedOperationClient.from_descriptor(descriptor_path)
snapshot = operation.get_context()             # discover resource/version first
result = operation.invoke(
    expected_version=document_version,
    action="REPLACE_RANGES",
    targets=[resource_id],
    arguments=[
        SharedOperationArgument.text_replacements("replacements", [
            TextReplacement(start=0, end=3, text="外部"),
            TextReplacement(start=9, end=12, text="第二处"),
        ])
    ],
)
assert result.kind == "RESULT"
```

`TextReplacement` text may contain newlines, Chinese and emoji; the client
encodes the bounded typed argument. Its byte offsets are still the original
document's coordinates, not offsets shifted by earlier entries. Inspect
`APPLIED`, `CONFLICT`, `VERSION_BEFORE`, `VERSION_AFTER`, and `REASON` on the
structured response. A conflict leaves the document and its undo history
unchanged.

The batch wire type is named `TEXT_REPLACEMENTS` in action discovery. It is a
document-specific parameter type, not a general-purpose command channel; use
`TextReplacement` or `--arg-replacements-file` rather than constructing its
encoded body by hand.

## Controlled saves

Saving a bound document uses an adjacent, process-visible `*.cjgui-save-lock`
directory as an exclusive claim. CJGUI instances targeting the same path will
return `save_in_progress` while another save holds that claim; a newly-created
target is never overwritten, and a stale existing-file baseline returns
`external_file_conflict` while keeping the in-memory draft intact.

The external-file check is a conservative comparison, not an operating-system
compare-and-swap primitive. A non-CJGUI process that changes the file after the
last comparison and does not honor the lock can still race the final rename.
For shared ownership, have every writer use the CJGUI binding/lock or a
separate application-level coordinator.

## Owner-ready notification (experimental)

`CjguiSharedOperationExternalConnection.ensureOwnerWorkNotifier(notify: () -> Unit)`
installs one wake hint for the existing owner queue. The callback runs outside
transport and I/O-state locks, may be coalesced until a drain, and is also issued
when installation finds already-pending work. It must only wake the owner;
business handlers still execute through the normal owner turn. Use a static,
window-independent callback: an invocation already copied by a worker can race
with detachment. Closing detaches future notifications and wakes the original
condition predicates for accepted clients, claimed replies and worker exit.
Request deadlines and exactly-once owner claims remain unchanged.

The macOS application host connects this automatically for `pumpUntilWork`.
Other platform hosts must connect their own cancellable wait. This is a source
contract; transporting this file alone does not provide a compatible native
wait ABI or platform implementation.

## Runtime-generated UI (experimental)

An application may register the components, fields and actions it is willing to
publish, and let an external caller build **and later modify** interface structure at
runtime. The generated structure enters the same accepted component/layout/scene
chain as a hand-written one, and the fields, drafts and actions still belong to the
original business owner: a generated control and a hand-written control share one
state, not two.

An application opts in by registering a capability catalog and a structure holder
(`CjguiGeneratedUiCapabilityCatalog` / `CjguiGeneratedUiStructureHolder`) and
implementing `CjguiGeneratedUiBindingProvider` for live draft/applied values and
action executability. The registration side and the candidate text grammar are
described in the main [runtime README](../README.md#运行时生成式接入experimental已接通公开闭环).

### CLI

An application can opt in to reading its accepted window scene with
`enableUiStructureRead(window)` before publishing the connection. The caller
needs the application's `GET_UI_STRUCTURE` authorization. The Experimental
client reports the accepted scene version, validity and preorder nodes as JSON.
Hand-written and generated nodes use the same read.

```sh
python3 client.py "$DESCRIPTOR" --json ui-structure
```

The request is `GET_UI_STRUCTURE 1`. The reply identifies `FORMAT 1 UTF8_HEX`
and gives each textual field its own UTF-8 byte count and hex token. The empty
field is `0 -`. Node parent indices refer to earlier rows in the accepted
preorder, with `-1` for roots. `COUNT` covers the rows sent and `TOTAL_COUNT`
covers the scene. A prefix limited by the 4096-row or frame budget carries
`TRUNCATED 1` and ends at a complete node. Legacy providers can implement
`uiStructureDump()` alone and return `ui_structure_format_unavailable` for v1.

Use `--legacy` to send the bare request explicitly. Decodable pipe rows are
returned as raw rows marked `lossless: false`. The server can return
`legacy_ui_structure_requires_format` for content that breaks the old row
layout. Ambiguity already present in a historical dump cannot be recovered.

```sh
python3 client.py "$DESCRIPTOR" --json ui-structure --legacy
```

The same `client.py` exposes the generated-UI reads and the structure compare-and-swap.

```sh
python3 client.py "$DESCRIPTOR" --json generated-capabilities   # kinds, properties, fields, actions, bounds
python3 client.py "$DESCRIPTOR" --json generated-structure      # accepted structure + structure version
python3 client.py "$DESCRIPTOR" --json generated-fields         # live draft/applied/error/focus/selection projection
python3 client.py "$DESCRIPTOR" --json generated-instances      # accepted instances addressed by declared key
python3 client.py "$DESCRIPTOR" --json generated-snapshot       # ONE atomic snapshot: cursor, owner/scene facts, sections
python3 client.py "$DESCRIPTOR" --json generated-submit \
  --structure-version N --payload-file candidate.txt            # SUBMIT_GENERATED_UI, structure CAS
python3 client.py "$DESCRIPTOR" --json generated-candidate --token T   # the outcome of one submit attempt
```

`generated-capabilities` publishes, per field, the contract the caller needs — type,
shared resource, owner write operation, declared constraints and current
executability — so a caller never has to guess which operation a field belongs to:

```
FIELD <fieldId> <editorKind> resource=<shared-resource-id> writer=<owner-operation|none> required=<0|1> min=<n> max=<n> callable=<0|1>
```

`generated-fields` names exactly one target. The bare form keeps the original
single-owner contract; the two targeted forms read ONE accepted composite
instance's owner snapshot:

```
GET_GENERATED_UI_FIELDS
GET_GENERATED_UI_FIELDS INSTANCE <declared-instance-key>
GET_GENERATED_UI_FIELDS OWNER <owner-resource-id>

session.form_state()                                  # legacy single owner
session.form_state(instance_key="cardB")              # that card's own snapshot
session.fields(owner_resource_id=6300)                 # the same projection by owner
```

A host that publishes more than one live generated-UI region can additionally
expose target-bound reads. The target is an opaque application token; the
transport resolves it to the same provider that renders that region, and never
substitutes the foreground or last-selected one:

```
GET_GENERATED_UI_TARGET_FIELDS <target> [INSTANCE <key> | OWNER <resource-id>]
GET_GENERATED_UI_TARGET_INSTANCES <target>

session.target_fields(target)                         # that target's whole projection
session.target_fields(target, instance_key="cardB")   # one accepted instance
session.target_fields(target, owner_resource_id=6300)  # the same owner by id
session.target_form_state(target)                     # FORM_STATE of that target
session.target_instances(target)                      # accepted instances + versions
```

Every targeted reply names the requested target. An unknown or retired target is
`unknown_target`; it is never answered with the current region. A key that is
not accepted by that target is `unknown_instance`; an unbound owner is
`unknown_owner`. These reads only project owner state: they do not clear drafts,
move focus or write business content.

**Declared instance keys vs expanded node keys.** `target_instances` returns the
accepted expanded tree (root and descendant element keys). The `INSTANCE`
selector accepts only a **declared composition instance key** — the node key
that names a runtime composition, e.g. `NODE 1 noteA noteCard`. A descendant
key returned in the instance list is not a composition key and is refused as
`unknown_instance`. The declaration is durable: a project region may carry
`"instances":[{"key":"noteA","record":"note-a"}]`, the UI document's composition
node uses the same key, and the application maps that key to one object
binding. The example `composite-notes` project in the prototype host shows the
same-form/two-instances recipe; it is not a second protocol.

Draft and applied values, validation messages/versions, `FORM_STATE`'s
`CAN_APPLY`/message and every `ACTION_STATE` availability/reason come from the
same owner snapshot; no cross-owner join is attempted. `unknown_instance`,
`unknown_owner` and `unauthorized_resource` are named refusals. An instance key
that is no longer accepted, or whose accepted owner target moved, is unknown —
never silently redirected to the object the key denotes now. An action press
carries the accepted instance key, owner target and generation into the owner
transaction; a multi-object provider must refuse a key that no longer resolves
that target (`owner_target_retired`). A pure reorder keeps the identity; a real
rebind retires it, including `A→B→A`.

**`DRAFT_VERSION`/`APPLIED_VERSION` are provider revision numbers, not flags.**
Neither returns to `0` on `CANCEL_DRAFT` or `APPLY_DRAFT`: a provider that counts
every draft change also counts the restore Cancel performs, so a non-zero
`DRAFT_VERSION` right after Cancel is normal and does not mean a draft is still
pending. To decide whether an owner holds unapplied content, compare each field's
`DRAFT_HEX` with its `APPLIED_HEX` in the same `generated-fields` reply.
`CAN_APPLY` is the provider's own gate on Apply, not a "draft is pending" flag:
a provider that gates on validation stays `1` when nothing is pending, and the
window's Apply control stays enabled to match. `-1` means the form is not known
for that target.

### Collection catalog: reaching objects that are not on screen

`WINDOW_COLLECTION <id> <total> <start> <end> <selectedKey> <focusedKey>` reports
the materialized interval for a virtualized window collection. To reach the rest
of the logical collection an application declares a **catalog text resource**:
an ordinary `RESOURCE` whose `FIELD` rows carry `encoding CJGUI_COLLECTION_INDEX/1` plus `collection`, `total`,
`visible`, `materializedStart`, `materializedEnd`, `selectedKey`, `version` and
`indexBytes`. `context-summary` lists these under `collection_indexes` with a
ready `read_catalog` command, so the entry point is discovered, not guessed.
For virtualized lists, `WINDOW_COLLECTION` associates by matching its semantic id
to the catalog's `collection`. A nonvirtual catalog may instead publish an
explicit `windowTarget` along with `entity`, `region`, and `materialization`;
the summary preserves those fields under `window_location`. If
`GET_WINDOW_CONTEXT` is available, it provides a direct `read_window_context`
command for that exact target, even when `GET_WINDOW_TARGETS` is not declared.
The target's own directed response is where `WINDOW_NODE` facts can be checked.
Names alone never establish a window identity, and the direct read remains
subject to its separate available/unknown/unavailable permission state.

```sh
python3 client.py context-summary
python3 client.py collection-index 2001 --segment-bytes 4096
python3 client.py collection-index 2001 --max-bytes 1024   # bounded prefix, enforced per request
python3 client.py collection-index 2001 --version 7        # pin one catalog version
```

The body is served through the same authorized `READ_RANGE` entry, one exact
interval per request. Each `ROW <i>\t<key>\t<association>\t<name>` carries the
stable record key (the `SELECT_RECORD` argument), the **acting owner target** for
that object's form actions, and a readable name; values are percent-escaped
UTF-8. `total` is the whole collection, `visible` the filtered one, and
`MATERIALIZED` only the current screen interval — rows outside it are still
readable and selectable. `has_more`, `next_read` and `version` are the paging
basis: continuing on an old basis after the version moved is `version_conflict`
with `current_version` named, never a stitched mixture of two versions. Reading
a catalog selects nothing, clears no draft, moves no focus and scrolls no
window, and it materializes no node.

The `version` field is a **catalog version**, issued by the shared
`CjguiComposableUiCollectionIndexProjection` tracker: it covers every serialized
fact (rows, names, order, materialized interval, selection, focus), so one
version names one immutable byte projection. A scroll or filter that changes the
bytes issues a new catalog version and old-version continuations are refused by
name with a re-discovery path; scrolling never bumps the business owner/draft/
applied revisions. The catalog version is **not** the business
`expected_version` for `invoke` — actions keep the owner version from the public
context. The `--max-bytes` budget counts catalog content bytes and is enforced
before each `READ_RANGE` is issued: served bytes never exceed it, and a read
that stops with content left is outcome `limited` with `has_more` and a
continuable `next_read`, never `complete`.

Named refusals: `unknown_collection_resource` (id not declared at all),
`not_a_collection_index` (a declared resource without catalog fields, e.g. the
project owner `RESOURCE`), `collection_unavailable` (no collection wired),
`stale_session_generation`, `version_conflict`. A filter with no match is a
normal empty catalog (`VISIBLE 0`, `ROWS 0`), not a missing capability. When two
catalogs declare the same collection name, `window.collections[]` leaves
`catalog_resource_id` null and lists both in `catalog_resource_ids`: read the
intended one by resource id instead of accepting a silent choice.

The virtualized-list link is by name: the catalog's `collection` value must equal
the `WINDOW_COLLECTION` semantic id (the list's `semanticId`). Two well-formed
declarations that disagree are not guessed at — `catalog_resource_id` stays null
and `limited_return` names both ids and the invariant. A separately published
`windowTarget` is reported through `window_location` and can be read directly
only when its `GET_WINDOW_CONTEXT` permission is available. Without either
published association, the summary does not infer a window from the catalog
name; the catalog itself remains readable by its own resource id.

Applications build the text with `cjguiComposableUiCollectionIndexText` and serve
each request with `cjguiComposableUiCollectionIndexRange`, which answers
`invalid_range` / `invalid_text_boundary` rather than shifting the interval.
Serving it needs two declarations, not one: a `READ_RANGE` action scope naming the
catalog resource **and** `connection.enableRangeReads(provider)` before
`start()`/`attachExternalConnection`. A `READ_RANGE` scope without the enabled
provider is not a partially working read — the whole authorization is judged
unsafe and the connection refuses to start, so the application sees
`attached=false` and no descriptor.

### Candidate format

The candidate encoding is replaceable; the value model, not the byte layout, is the
contract (`CjguiGeneratedUiEncoding` is the thin adapter). A text candidate looks like:

```
GENERATED_UI_STRUCTURE 1
NODE 0 panel vertical
NODE 1 nameField textInput field=label
PROPERTY 1 nameField label 生成输入框
NODE 1 applyBtn action action=APPLY_DRAFT
PROPERTY 1 applyBtn label 应用草稿
END
```

Every rejection carries a concrete position and reason **and keeps the previous
accepted structure and its routing** — a failed candidate never partially replaces a
working interface: `unknown_component` / `unknown_property` / `duplicate_key` /
`unknown_action` / `unknown_field` / `max_depth_exceeded` / `max_nodes_exceeded` /
`property_too_long` / `structure_version_conflict` / `malformed_node`.

### Typed client

`cjgui_generated_client.py` turns the same line protocols into typed objects, so a
Python consumer (or a model-driven bridge) does not re-implement a parser or hard-code
an action name, a field id or a resource id:

```python
from cjgui_generated_client import GeneratedNode, GeneratedUiSession

session = GeneratedUiSession.connect(descriptor_path)
capabilities = session.capabilities()            # discover what the app will present
before = session.structure()                     # accepted version to CAS against
result = session.submit(nodes, before.version)   # returns an attempt ticket
state = session.wait_for_candidate(result.ticket())
```

A token is allocated per attempt, so two submitters sharing a base version stay
distinguishable. The module re-exports the fixed-snapshot lease helpers from
`client.py` rather than re-implementing them, so both clients keep one wire line and
one parser.

### What is deliberately not here

- **No UI-presentation claim.** Reading the accepted structure or geometry says what
  the window accepted, not what a GPU displayed. `WINDOW_PRESENTATION_STATE
  unavailable` retains that honest platform limit for both clients.
- **No automatic merge and no automatic replay.** A stale version, a rejected
  candidate, a superseded candidate, a closed endpoint and a timeout are **different**
  results and are reported separately; retrying a `4`/`5`/`6` blindly is wrong here too.

### Examples and tests

- `example_generated_consumption.py` — discover → build → submit → wait → read back, with no hard-coded action, field or resource name.
- `example_generated_observation.py`, `example_generated_candidate_race.py` — incremental observation and concurrent submitters.
- `test_generated_client*.py` — typed-client, deadline, observation, TCP-forward and ticket coverage.
- [`examples/generated_panel_consumer/`](../examples/generated_panel_consumer/) — a normal consumer in the framework tree.

Contract, acceptance and phase plan:
[generation contract](../../../docs/core/AI_NATIVE_UI_SEMANTICS.md#运行时生成与修改界面) ·
[runtime-generated-UI acceptance](../../../docs/core/CJGUI_UI_FRAMEWORK_COMPLETENESS_CRITERIA.md#运行时生成式界面验收) ·
[phase plan](../../../docs/plans/2026-09-19-runtime-generated-ui-milestone.md).
Whether a given capability is implemented is stated in
[ACTIVE_DIRECTION.md](../ACTIVE_DIRECTION.md), not here.

## Fair-scheduling performance baseline

The ordinary headless second consumer also has a **bounded diagnostics mode**
for transport measurements. It keeps the same domain, descriptor and owner
`pump` path as the consumer; queue counters are process-local diagnostics only
and are neither serialized into a descriptor nor exposed to an external
client. Build it once, then run the reusable ten-minute workload plus its
post-close recovery pass:

```sh
cd runtime/cjgui/examples/shared_operation_second_consumer
zsh ./build.sh
python3 ./transport_perf_baseline.py \
  --duration-seconds 600 --sample-seconds 5 --recovery-seconds 15 --idle-seconds 5 \
  --output /tmp/cjgui-transport-perf-600s.json
```

The V2 JSON report records sampled CPU, RSS, process threads and **numeric**
FDs (`lsof -Ff`, excluding entries such as `cwd` and `txt`), request
latency/outcome counts, owner-side accepted/ready queue high-water marks, a
no-peer idle context, and one connected-but-no-frame read-deadline context.
It reports retained task handles separately from loops that have actually
entered I/O; neither number is an operating-system thread count. Its
assertions prove only that this real headless consumer completed public
descriptor exchanges, observed its fixed local loops, and removed its owned
endpoint after each run. They do not prove GUI input, IME, GPU presentation, a
real model, packaging, or release behavior.

## Normal window cost baseline

The packaged rule-set and shared-document applications accept finite
`--measurement-warmup-ms 0..60000` and `--measurement-duration-ms 1..900000`
bounds. They keep the ordinary `CjguiComposableUiWindowTurnScheduler` loops
and close through the normal window/endpoint cleanup path; they do not add a
benchmark state owner. Each normal app reports `WINDOW_READY` only after its
initial native frame was submitted, then emits `MEASUREMENT_START` after the
same explicit warmup. Neither marker claims human-visible presentation.

After building both normal bundles with their respective `run.sh`, a two-round
idle comparison is:

```sh
cd runtime/cjgui
python3 ./examples/window_perf_baseline.py \
  --duration-seconds 60 --warmup-seconds 5 --sample-seconds 1 --rounds 2 \
  --cycles document_no_connection_idle,document_connection_idle,rule_set_connection_idle \
  --output /tmp/cjgui-normal-window-idle-60s-rounds2.json
```

An authorized, disposable mixed-load run is:

```sh
cd runtime/cjgui
python3 ./examples/window_perf_baseline.py \
  --duration-seconds 180 --warmup-seconds 5 --sample-seconds 1 \
  --fixture-record-count 1001 --public-get-interval-ms 100 \
  --cycles rule_set_fixture_full_context,rule_set_fixture_targeted_context,rule_set_fixture_observation \
  --output /tmp/cjgui-rule-read-comparison-180s.json
```

`rule_set_fixture_batch` creates process-local rules, applies an authorized
100-target batch, verifies an intentionally stale version conflict, reads the
targets back, and waits for a later completed Metal frame. `document_edit`
does an in-memory document replacement, verifies the stale conflict and an
exact range readback, then waits for a later completed frame. Neither cycle
opens or modifies a user-owned file. `rule_set_fixture_batch_idle_recovery`
performs the same fixture without the continuous reader when a same-process
quiet-recovery control is needed.

The comparison cycles use the same process-local 1,001-record/100-target
fixture and 100-ms pacing: `full_context` reads a compatible full snapshot,
`targeted_context` asks only for rule `1`, and `observation` uses changes plus
target rereads and the narrow window-progress endpoint. The report records
executable/source hashes, readiness and warmup timing, process CPU/RSS/thread
samples, public-read outcomes/latency and response bytes, business facts, and
the sampled interval after the business action finishes in the same process.
An infinite request loop is a separate high-pressure experiment, not a normal
recovery baseline. Full snapshots include shared build/layout/submission
counters; narrow progress contains only scalar session/scene/frame facts. GPU
completion is not human presentation.

Current machine evidence: two 60-second idle rounds produced six exit-0 cycles
with 60–61 samples each. The paced 180-second mixed run exited 0 for both
windows: the 1,001-record rule fixture completed its batch/conflict/readback
and later frame; it served 1,081 full snapshots at p95 145.653 ms and used
26.3–91.3% CPU after the business action. The same fixture without the reader
used 0.9–30.6% CPU in its recovery interval. The paced document cycle served
1,479 snapshots at p95 24.643 ms with 1.0–3.9% CPU. These are current-machine
measurements, not a portability, release, or human-presentation claim.

The runner drains both child output streams while it runs and retains only the
last 64 KiB of stderr. This prevents native diagnostic output from blocking a
normal child process through a full pipe; it does not suppress or reinterpret
the child's diagnostic stream.

公共只读 label 使用 `GeneratedTextStyleRun` 与 `styled_text_runs_property` 声明 UTF-8 字节范围及注册字体 key/version，见 [STYLED_TEXT.md](../STYLED_TEXT.md)。

### Windows loopback client

On Windows the shared-operation transport publishes `tcp://127.0.0.1:<port>`;
`client.py` connects only to that exact IPv4 loopback address and a valid port.
Framing, authentication and deadlines are the same as for the Unix socket. The
client checks the opened descriptor's Windows owner and DACL before reading its
capability: the owner and applicable allow entries must be limited to the
current user, SYSTEM or Administrators. Elevated Windows processes may create
files owned by Administrators, so that owner is accepted. An OWNER RIGHTS ACE
is accepted only after the actual owner is validated. Null DACLs,
unsupported ACE forms and other grants are rejected conservatively. This is
stricter than some effective-access configurations and requires a private ACL;
POSIX file mode bits are not used on Windows. The Windows framework currently
creates the descriptor under a temporary directory and inherits its ACL: set
`TEMP` to an appropriately private directory before starting the application,
and verify its inherited ACL. This does not establish protection against a
privileged administrator or a process running as the same user.

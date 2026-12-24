# Author Tinycast Dynamic Tools · Protocol v3

A Dynamic Tool is one local executable and a native interface described by JSON Lines. The backend owns its layout, actions, state machine, and business logic. Tinycast owns native controls, windows, drafts, and input mechanics. Tools run as your user, not in a sandbox. Install only tools you trust.

## Package a tool

Create a `Name.tinycast-tool` directory with `tool.json` and a regular, executable entry file, for example:

```json
{"version":3,"id":"example.echo","name":"Echo","keyword":"echo","entry":"echo.py"}
```

Install it in **Settings → Dynamic Tools → Open Folder**, then **Reload**. The package directory can be a symlink to another `.tinycast-tool` directory; its manifest and entry cannot be symlinks. Debug and production have separate Tools directories. See the offline [`Echo.tinycast-tool`](Echo.tinycast-tool) example. `tool-manifest.gbnf`, `backend-line.gbnf`, and `host-event.gbnf` define canonical field order for constrained generation; decode actual messages as JSON objects, not ordered strings.

## Initialize and commit

Only protocol v3 is supported. There is no capability negotiation, old-version parser, or fallback. Read `hello` from stdin and require `version:3`. It may carry an `argument` (one string, at most 8 KiB), and an `imageMaskSourceDirectory` if private staging is available. Without that directory, do not use path-backed images or an `imageMask`; inline `image` still works. Each direction uses UTF-8 JSONL, with a hard **64 KiB per line** (excluding newline). Flush each line and use stderr for diagnostics.

Send exactly one `snapshot` within five seconds. Canonical envelope order: `type, version, presentation?, components`. Optional `presentation` is `followBottom?, footer?, bodyAlignment?, dialog?, initialFocus?`. The initial committed `revision` and `structureRevision` are both 1. For example:

```jsonl
{"type":"snapshot","version":3,"presentation":{"initialFocus":"prompt"},"components":[{"id":"refs","type":"flow","label":"References (0)","children":["empty","clear"],"dropTarget":"imagesAndItems"},{"id":"empty","type":"label","label":"No images"},{"id":"clear","type":"button","label":"Clear","disabled":true},{"id":"prompt","type":"multiline","label":"Prompt","editorHeight":140},{"id":"tasks","type":"flow","children":["card"]},{"id":"card","type":"stack","width":144,"height":96,"layers":[{"id":"busy"}]},{"id":"busy","type":"progress","label":"Working"}]}
```

`initialFocus` names one enabled `text`, `multiline`, `search`, or `password` input in the main window (body or footer). It is snapshot-only and cannot be combined with an initial dialog. The host applies it once when the input appears; transactions do not request focus again.

After initialization, send only `transaction`. Canonical order: `type, id, baseRevision, operations?, presentation?`. `id` is a correlation ID with the same syntax as component IDs; use a new ID for each attempt. Provide 1–96 operations, an optional replacement `presentation`, or presentation alone. Omitted `presentation` leaves it untouched; when supplied it is a full descriptor, so `{}` restores defaults and closes a dialog.

| Canonical operation | Effect |
| --- | --- |
| `{"op":"put","node":{…}}` | Add a complete component or replace the complete declaration at its ID. Existing entries keep array position; new entries append. |
| `{"op":"set","id":"x","fields":{…}}` | Replace only named component fields (including `children` or `layers`). `null` clears an optional field. No nested merge; `layout` and lists are whole values. Cannot change `id` or `type`. |
| `{"op":"remove","id":"x"}` | Remove this node, not its descendants. Reparent or remove descendants and repair references in the same transaction. A removed ID cannot be re-added in that transaction. |
| `{"op":"append","id":"x","text":"…"}` | Append text to Markdown; alternatively use `rows` to append collection rows. |

Operations apply in order to a private candidate. Temporary missing graph references are allowed until the end. The final graph must have valid field types, bounds, authorized sources, and legal references. No part is published on failure. The same ID/type retains its draft if valid; an explicit `value` write uses the final declared value (`set` with `value:null` resets to the default). `filePicker` and `imageMask` are host-owned and cannot take a backend `value`. Omit `value` from a `put` to preserve an existing draft. Keep mounted controls in the same parent and order where possible to retain native focus, selection, scroll position, and decoding state; relocating or removing a view can unmount it.

### Replace an empty area and finish a card

These two transactions apply to the snapshot above. The inline image is a one-pixel PNG for illustration; use your own PNG/JPEG or an authorized `imageSource`.

```jsonl
{"type":"transaction","id":"ref-1","baseRevision":1,"operations":[{"op":"remove","id":"empty"},{"op":"put","node":{"id":"ref-1","type":"image","image":"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOwWLMHAALAAaHAdHx6AAAAAElFTkSuQmCC","imageHeight":52,"layout":{"minWidth":52,"maxWidth":52,"minHeight":52}}},{"op":"put","node":{"id":"pick","type":"filePicker","label":"+","selection":"image","filePickerStyle":"compact","layout":{"minWidth":52,"maxWidth":52,"minHeight":52,"surface":"dashed"}}},{"op":"set","id":"refs","fields":{"label":"References (1)","children":["ref-1","pick","clear"]}},{"op":"set","id":"clear","fields":{"disabled":false}}]}
{"type":"transaction","id":"task-1","baseRevision":2,"operations":[{"op":"remove","id":"busy"},{"op":"put","node":{"id":"result","type":"image","image":"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOwWLMHAALAAaHAdHx6AAAAAElFTkSuQmCC","imageHeight":96,"activateOnClick":true,"draggable":true,"hoverLabel":"Open original"}},{"op":"set","id":"card","fields":{"layers":[{"id":"result","anchor":"fill"}]}}]}
```

Neither transaction resends the prompt or an unrelated dialog. A `set` for one property does not change other properties, even if they were populated when the node was first declared.

### Revisions and concurrent writers

`baseRevision` must exactly equal the host's last committed revision. With independent async jobs, serialize mutations through one writer; do not build multiple transactions against the same base expecting a merge. Prefer waiting for the previous acknowledgement and recomputing operations from current backend state. Explicitly ordered optimistic pipelining is possible with successive bases, but rejection invalidates its assumptions. Treat IDs as correlation only; do not retry the same transaction blindly (an old base rejects even if the ID matches).

```jsonl
{"type":"committed","revision":1,"structureRevision":1}
{"type":"committed","revision":2,"structureRevision":2,"transaction":"ref-1"}
{"type":"rejected","revision":2,"structureRevision":2,"transaction":"outdated","reason":"Transaction baseRevision does not match the current revision."}
```

A commit advances `revision` even for property-only changes. `structureRevision` advances only when node membership/types, ordered graph edges, accessory IDs, main roots/footer, or dialog identity, roots/footer, or Apply owner change. A rejection returns current versions and changes neither. Invalid initial snapshots and unrecognizable/unframed messages terminate the protocol; recognizable transaction envelopes with an identifiable ID can be rejected without ending the session. If rejected before initialization, both counters are 0.

User events carry `revision`, `structureRevision`, `source`, and a `values` snapshot, with optional event-specific fields: `row` for `select`, `paths` or `dragSource` for `drop`. Passwords are included only in `activate`. `dismissDialog` has no snapshot. `close` has no revisions or values; stop work and exit when received. Debounced input notifications survive unrelated transactions and use the current revision if the field still has the same identity/type and draft. Ignore outdated events in backend workflows as appropriate; never use one as permission to overwrite a newer graph.

## Graph and native layout

The `components` array is flat; IDs are 1–96 characters from `[A-Za-z0-9._-]`, unique across components, dialog and accessory actions. Graph edges have exactly one parent, no cycles, and depth at most four (root depth 1). Unreferenced nodes are roots in array order. The main footer and dialog roots are separate roots, not shared with the main body. Limits: **96 components**, 13 `image`, 4 `filePicker`, 1 `imageMask`, and 8 MiB of accumulated encoded node declarations. Additional per-type bounds remain in the grammar and host validation.

- `section`, `row`, and `flow` declare `children`: 1–4 for `row`, 1–16 for `section` and `flow`. `flow` wraps in order at available width. Set a width cap to define predictable wrapping. Section/flow accept `label` and `dropTarget`.
- `stack` declares `width` (1–1600), `height` (1–800), and 1–16 `layers`, back to front. Each is `{id, anchor?, reveal?}`. Anchors: `center` (default), `topLeading`, `bottomLeading`, `bottomTrailing`, `fill`. `reveal:"hover"` also reveals on focus or accessibility focus. Decoration doesn't block click or drag. Bordered/dashed stacks clip to rounded corners.
- `layout` supports widths, alignment, padding, spacing, minimum size, and `surface:"flat"|"bordered"|"dashed"`. `row` additionally supports `verticalAlignment` and `distribution`. `section`/`flow` can have a fixed scrolling `layout.height` (64–800 points; mutually exclusive with `minHeight`). Widths are bounded by 1600 and minimum height by 800. Group labels are outside the framed viewport.
- `presentation.footer` pins a main root below the main scroll area. `bodyAlignment:"center"` centers the main body in the available viewport while keeping overflow scrollable; dialogs are unaffected. `followBottom:true` follows streaming text when the user is at the bottom.
- `text`, `multiline`, `search`, `password`, `date`, `toggle`, `picker`, and `stepper` use native inputs. Drafts use `value`, not `text`. `date` uses `YYYY-MM-DD`; picker values are option IDs. `pickerStyle:"menu"` and stepper both support `labelPlacement:"above"`. For text/multiline, `showLabel:false` hides the heading, not its placeholder/accessibility label. `multiline.editorHeight` is 64–320 points, including the native editor's internal padding. `search` and opted-in `multiline` (`notifyOnChange:true`) debounce 200 ms; discrete controls that opt in send a normal `change`.
- `multiline` with `submitOnEnter:true` sends `activate` with the input ID as `source` and includes the current draft in `values`. Shift+Enter inserts a newline. Return used to confirm marked text (such as an IME candidate) does not activate; held Return does not repeat the action. Omit the flag or set it to `false` to keep the native editing behavior.
- User-edited `multiline` drafts are not truncated or replaced to fit an event. If the full JSON-encoded event (all included values and metadata) exceeds 64 KiB, Tinycast shows an error, keeps the draft editable, and sends no event. Declared text values and launch arguments retain their 8 KiB limit.
- `button` activates; `buttonStyle:"prominent"` highlights it. `list`, `grid`, and `table` use `rows`, send `select` with a row ID, and support `hasMore` (`loadMore`). `metadata` displays key/value rows. `label` supports `badge:"neutral"|"accent"|"success"|"destructive"`; `markdown` supports append up to 256 KiB per node. `progress` without a number is a spinner; with a number it is a bar (`0...1`).

## Images and drag/drop

Inline `image` is Base64 PNG/JPEG, at most 40 KiB decoded and 4096 pixels per axis. Alternatively use `imageSource:{id,path}`. The original stays off the wire, must be a single PNG/JPEG/HEIC/WebP up to 64 MiB, 8192 pixels per axis, and 48 megapixels. File-backed display respects EXIF and decodes up to `2 × max(layout.maxWidth, imageHeight)` on the longest edge, capped at 2560 pixels (the cap is used if width is unspecified). Keep the source immutable and give changed bytes a new source ID/path.

`imageHeight` is 16–640 points (default 320). Matching `layout.minWidth`/`maxWidth` and matching `imageHeight`/`layout.minHeight` reserve an exact viewport while loading, showing the bitmap, or showing an error. The bitmap fits without cropping, even for a smaller source. `hoverLabel` has a bottom-leading caption over a black scrim with no separate input target. `activateOnClick:true` uses the image ID; `accessoryAction:{id,label,symbol}` adds an independent native button that activates with its own ID. Canonical image order is `id,type,label?,(image|imageSource)?,imageHeight?,activateOnClick?,draggable?,accessoryAction?,hoverLabel?,disabled?,layout?`.

`dropTarget:"images"` receives 1–8 validated local files (`paths`). `"imagesAndItems"` additionally receives native `draggable:true` images from the same active surface and tool session (`dragSource`). Component drags use a private copy-only payload with source ID, session identity and both revisions. They contain no path. Both revisions, the current enabled source, and the target must still match at drop time; any intervening commit invalidates a drag already underway. The backend maps the source ID to its own data. OS-file drops remain subject to path and image checks and current revision at completion.

## Files, masks, and modal dialogs

`filePicker` takes `selection:"image"|"images"|"folder"`; one selection is a path string (empty `""`), multiple images are an array (empty `[]`). A compact picker (`filePickerStyle:"compact"`) uses its label alone; fixed layout bounds apply to the visible button. Explicit flat/dashed non-prominent actions are unfilled at rest. Approved images are scoped to this session. A path-backed source must be an approved file identity or staged directly in the directory named by `hello.imageMaskSourceDirectory`. No nested paths, symlinks, or staged hard links; the host rechecks regular files and identity at read time.

`presentation.dialog` opens a native titled child window owned by the main tool window. Both use the same session and graph. Canonical order: `id,title,width,height,roots,footer?,apply?,resizable?,fillRoot?` (320–1200 × 240–900 initial content points, 1–16 dialog roots). The system close button, Esc, and ⌘W dismiss it and emit `dismissDialog`; omit it in the next `presentation`. The owner stays mounted, receives backend transactions, and cannot take user input while the dialog is open. Closing the owner closes the session and its dialog.

- `resizable:true` enables native edge and corner resizing. `width` and `height` set the initial size; updates with the same dialog ID don't reset its frame while it remains resizable. Omit `resizable` or set it to `false` for fixed sizing. Resizing emits no tool event.
- `fillRoot` names one ID in `roots`, not the `footer` or a descendant. It reserves the remaining non-scrolling body space in root order, after the other roots, footer, and standard insets. Put captions and actions outside this root and keep them bounded at small sizes. An `image` in this slot ignores `imageHeight` and layout width/height bounds, keeps its label and padding, and fits the bitmap centered without cropping. File-backed images can upgrade asynchronously for the fitted size and screen scale in 256 px steps, capped at 2560 px; the existing bitmap stays visible. Inline images also fit, without another decode on resize. No source limits or permissions change.
- `apply` identifies a normal dialog button; when there is a mask, it exports the draft before sending its usual `activate`. An in-flight export survives newer commits only with the same dialog/apply button/editor/source; activation then uses the current revision and values. Dismissal or ownership/source changes discard uncommitted mask edits.

For an image preview with a pinned footer, use a top-level `image` named `preview` and a separate top-level footer named `details`:

```json
{"id":"preview-dialog","title":"Image Preview","width":880,"height":640,"roots":["preview"],"footer":"details","resizable":true,"fillRoot":"preview"}
```

`imageMask` uses `maskSource:{id,path}` or `{id,image}`. Sources are up to 4096 pixels per axis and at most 64 MiB on disk or 40 KiB inline. `canvasHeight` is 120–640 points. Brush/Eraser/Lasso, Undo/Redo, Clear, zoom and pan are native. With canvas focus: `B`/`E`, `[`/`]` (±5 source pixels), ⌘Z/⇧⌘Z, and arrows in Pan mode. Scroll zooms toward the pointer; middle-button drag or the Pan tool pans. Zoom and pan don't alter exported pixels. Mask export uses EXIF-oriented full resolution and binary alpha (0 selected, 255 elsewhere), not stroke color or opacity. Its value is a host-owned PNG path or `""` for an empty selection. Inline masks publish on edit; modal masks publish only on Apply. The last applied modal history for up to 16 component/source pairs is retained in this session. Published files survive until session end; copy them if needed longer.

If the DSL cannot express something, request a reusable host primitive. Don't encode a fake widget or assume Tinycast will implement a particular provider's workflow.

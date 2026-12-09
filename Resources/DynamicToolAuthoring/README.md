# Author Tinycast Dynamic Tools · Protocol v2

Tinycast is the native **view**. Your executable owns the model and controller. Use any language
that can read stdin and write stdout. Tinycast does not install interpreters, run a shell, embed a
script engine, fetch URLs, or provide an AI API. This folder is documentation and inert sample
source. Nothing here is installed as a tool or run automatically.

## Read these files

| File | Use |
| --- | --- |
| [`tool-manifest.gbnf`](tool-manifest.gbnf) | Constrain generation of one `tool.json` manifest. |
| [`backend-line.gbnf`](backend-line.gbnf) | Constrain one JSON object your program sends to Tinycast: `view`, `update`, or `batch`. |
| [`host-event.gbnf`](host-event.gbnf) | Reference for `hello`, `activate`, `select`, `change`, and `loadMore` from Tinycast. |
| [`Echo.tinycast-tool/`](Echo.tinycast-tool) | Runnable, offline Python example with a form, Markdown output, and an atomic update. |

The grammars use llama.cpp GBNF, with `root` as the entry rule. Each protocol grammar represents **one
physical JSON line**, with an optional ending LF or CRLF. They produce a canonical key order; JSON
key order is not significant on the real wire. Decode incoming events with a JSON parser, not a
regex or the canonical event grammar. Neither grammar substitutes for Tinycast's validation of
cross-references, layout cycles, types of patch targets, date validity, or byte limits.

## Package and run a tool

1. Create a directory named `Something.tinycast-tool` containing `tool.json` and an executable entry
   such as `echo.py`. A script needs a valid shebang and execute permission (`chmod +x echo.py`).
2. Set `version` to `2`, choose a unique `id` and `keyword`, and put the **basename** of the executable
   in `entry`. Do not use an absolute path, an argument string, or a symbolic link. IDs and the
   keyword are 1–96 ASCII letters, digits, `-`, `_` or `.`; `entry` cannot start with a dot.
3. Copy the directory to **Settings → Dynamic Tools → Open Folder**, then click **Reload**. Find the
   tool by keyword in the launcher, or click **Open** in Settings.

Tinycast executes the entry directly with the tool directory as its working directory. Only a limited
`PATH` and `LANG` are supplied; for Python, `#!/usr/bin/env python3` works if Python is available on
that path. Ship your dependencies separately. The protocol is **not a sandbox**: inspect the code
before placing a package in Tools, and do not put credentials in `tool.json` or in an example file.

## Initialize, receive events, update the view

1. **Read stdin** as UTF-8 JSON Lines. Wait for `{"type":"hello","version":2}`. Do not emit status logs
   to stdout; diagnostics belong on stderr. Tinycast does not retain stderr.
2. **Send the first view** promptly (within five seconds). It contains `type: "view"`, `version: 2`, a
   positive `revision` (start with `1`), and the flat `components` array. Write one line and flush.
3. **Handle user events**. Each event has the current `revision`, the component ID in `source`, and a
   `values` snapshot. A row event also carries `row`. IDs are stable across ordinary updates.
4. **Emit display updates**. `update` has the active `revision`, `target`, `op` and changed fields.
   `batch` groups up to 32 patch bodies atomically: it has `revision` once, and each entry has
   `target` and `op` without a message `type` or `revision`. A failing patch rejects the batch.
5. **Change the structure** with a new `view` and a higher revision. Input drafts with the same ID
   and type are retained if still valid and you omit `value`; explicit `value` overrides the draft.
   Updates to an old revision are ignored. The backend should also discard delayed responses from
   earlier searches *within* the same revision.

`replace` changes only supplied properties. Use `append` with `text` for Markdown streaming or
with `rows` for pagination. For layout changes, new column definitions, or removing an optional
property, send a new view. `⌘W` closes the view, not your process; a tool can be reopened from Tool
Sessions. Backend cancellation is an ordinary button event, not a reserved `stop` message.

## Components and events

- **Layout:** `section`, `row`, `divider`. Containers reference IDs from the same flat array with
  `children`; no cycles or shared children. Unreferenced nodes are roots in declaration order.
  A `section` can have a label, a `row` cannot. Keep depth at most four and total components at most 48.
- **Text and forms:** `text`, `multiline`, `search`, `password`, `date`, `toggle`, `picker`, `stepper`.
  Form values are strings, booleans, or integers. Date values have the form `YYYY-MM-DD` and the
  initial date is required. `picker` values are IDs in `options`. `stepper` needs integer `min` and
  `max` and stays between them. Text inputs use `value`, not `text`, to set initial content.
- **Display:** `label` (title and optional text), `markdown`, `progress`, `metadata`, `image`. Progress
  is `0...1`, or omit it for indeterminate. Metadata items have `id`, `label`, and `value`.
  `image` is Base64-encoded PNG/JPEG, not a URL or path. Keep it within 40 KiB decoded and 4096 pixels
  per axis; at most four image components per view. No remote Markdown images, embedded WebKit,
  Quick Look, audio/video, or arbitrary styling in this protocol.
- **Collections:** `list`, `grid`, `table`. Supply `rows` with stable `id` and `title`. List/Grid can
  show `subtitle` and `symbol`; List can also show `accessory`. Table declares `tableHeaders`, uses
  `title` in the first column, and takes `cells` for the remaining columns. `emptyText` overrides the
  empty message. `hasMore: true` requests a Load More button. At most 256 rows per collection.
- **Events:** use a `button` for `activate`, a collection row for `select`, and `hasMore` for
  `loadMore`. A `search` emits debounced `change` events; `date`, `toggle`, `picker`, and `stepper`
  can opt in via `notifyOnChange: true`. Ordinary text edits are sent with the next user action.
  Passwords are masked in the UI, excluded from non-button snapshots, and sent in plaintext with an
  `activate` event. Use only trusted programs for sensitive input.

The manifest is limited to 16 KiB; each protocol line to 64 KiB; a text input to 8 KiB; accumulated
Markdown to 256 KiB per component. The host rejects invalid combinations and does not execute
text returned by the backend. See the bundled grammar for the permitted canonical fields.

## Prompt for a coding AI

> Read README.md, the three .gbnf files, and Echo.tinycast-tool in this folder. Make a runnable
> Tinycast v2 .tinycast-tool package for the task I describe. Use the grammar for the manifest and
> backend messages, and a JSON parser for stdin events. Wait for `hello`, send the initial view under
> revision 1, flush every line, and keep all business logic in the backend. Test an input event
> locally by piping JSON Lines to the entry. Do not embed credentials or invent additional components.

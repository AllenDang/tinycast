# Author Tinycast Dynamic Tools · Protocol v2

Tinycast is the native **view**. Your executable owns the model and controller. Use any language
that can read stdin and write stdout. Tinycast does not install interpreters, run a shell, embed a
script engine, fetch URLs, or provide an AI API. This folder is documentation and inert sample
source. Nothing here is installed as a tool or run automatically.

## Read these files

Use this folder from the **installed Tinycast app you are targeting** (`Contents/Resources/DynamicToolAuthoring/`)
as the only reference for Tinycast's UI DSL and protocol. Use the path from **Copy Dynamic Tool
Authoring Path** if you don't have it. If you cannot read the folder, ask for the path or a copy of
its contents. Do not read or search Tinycast's source code, repository, unpackaged examples, or
docs from another version; undocumented behavior is not part of the tool contract.

| File | Use |
| --- | --- |
| [`tool-manifest.gbnf`](tool-manifest.gbnf) | Constrain generation of one `tool.json` manifest. |
| [`backend-line.gbnf`](backend-line.gbnf) | Constrain one JSON object your program sends to Tinycast: `view`, `update`, or `batch`. |
| [`host-event.gbnf`](host-event.gbnf) | Reference for `hello`, `activate`, `select`, `change`, `loadMore`, and `close` from Tinycast. |
| [`Echo.tinycast-tool/`](Echo.tinycast-tool) | Runnable, offline Python example with a form, Markdown output, and an atomic update. |

The grammars use llama.cpp GBNF, with `root` as the entry rule. Each protocol grammar represents **one
physical JSON line**, with an optional ending LF or CRLF. They produce a canonical key order; JSON
key order is not significant on the real wire. Decode incoming events with a JSON parser, not a
regex or the canonical event grammar. Neither grammar substitutes for Tinycast's validation of
cross-references, layout cycles, types of patch targets, date validity, or byte limits.

## If the UI DSL cannot express the request

Use documented components and layout together where they fit. If the requested UI still needs a
missing capability, stop on that part and return a short **Tinycast feature request**: describe the
desired user-visible behavior, what the bundled DSL cannot express, and the smallest host-side
capability that would unblock it. Don't invent fields or components, fake native controls with
text or images, or drive animations with repeated updates. Don't silently substitute a different UI.

## Package and run a tool

1. Create a directory named `Something.tinycast-tool` containing `tool.json` and an executable entry
   such as `echo.py`. A script needs a valid shebang and execute permission (`chmod +x echo.py`).
2. Set `version` to `2`, choose a unique `id` and `keyword`, and put the **basename** of the executable
   in `entry`. Do not use an absolute path, an argument string, or a symbolic link. IDs and the
   keyword are 1–96 ASCII letters, digits, `-`, `_` or `.`; `entry` cannot start with a dot.
3. Copy the directory to **Settings → Dynamic Tools → Open Folder**, then click **Reload**. Find the
   tool by keyword in the launcher, or click **Open** in Settings. Type the exact keyword followed by
   a space and text (e.g. `echo-demo Hello world`) to open a new session with a launch argument.

Tinycast executes the entry directly with the tool directory as its working directory. Only a limited
`PATH` and `LANG` are supplied; for Python, `#!/usr/bin/env python3` works if Python is available on
that path. Ship your dependencies separately. The protocol is **not a sandbox**: inspect the code
before placing a package in Tools, and do not put credentials in `tool.json` or in an example file.

## Initialize, receive events, update the view

1. **Read stdin** as UTF-8 JSON Lines. Check `type == "hello"` and `version == 2`; read the optional
   `argument` string (up to 8 KiB in UTF-8), e.g. `{"type":"hello","version":2,"argument":"Hello world"}`.
   It is one string, not shell arguments. Decide in the backend whether to start work or prefill a field.
   Without launcher input, `argument` is omitted. Do not emit status logs to stdout; diagnostics belong
   on stderr. Tinycast does not retain stderr.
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
property, send a new view. A tool's own Stop button is an ordinary `activate` event, not a reserved
`stop` message.

## Arrange components

A component can end in an optional `layout` object. Keep these fields in the order shown when using
`backend-line.gbnf`. Omit fields to keep the host defaults. Change a layout by sending a new `view`.

| Field | Options |
| --- | --- |
| `alignment` | `leading`, `center`, `trailing`: position the component in its slot; a section also uses it as the default alignment for its children. |
| `textAlignment` | `leading`, `center`, `trailing`: align text separately from its component. Native controls retain their own layout where applicable. |
| `verticalAlignment` | Rows only: `top` (default), `center`, `bottom`, `firstTextBaseline`, `lastTextBaseline`. |
| `distribution` | Rows only: `equal` (default flexible slots), `leading`, `center`, `trailing` (group children), `spaceBetween` (spread children across the row). |
| `spacing` | Rows and sections only: `none`, `xs`, `sm`, `md`, `lg`, `xl`, `xxl`. |
| `padding`, `paddingHorizontal`, `paddingVertical` | Same tokens as `spacing`. Axis-specific values override uniform padding. |
| `width` | `fit` for natural size; `fill` for available width. An explicit maximum can constrain either. |
| `minWidth`, `maxWidth`, `minHeight` | Integer macOS points: width 0–1600 (`maxWidth` at least 1) and minimum height 0–800. |

Use a `spacer` between row children for flexible empty space. For a right-positioned chat message
with left-aligned text in a left-to-right interface, make it its own Markdown component:

```json
{"id":"user-turn","type":"markdown","text":"Hello!","layout":{"alignment":"trailing","textAlignment":"leading","padding":"sm","width":"fit","maxWidth":380}}
```

## Stream Markdown

Use a `markdown` component and append **only the new text** in each `update`. Tinycast renders the
accumulated Markdown after each update, so chunks can split a Markdown construct. Flush each line:

```jsonl
{"type":"view","version":2,"revision":1,"components":[{"id":"reply","type":"markdown","label":"Reply"}]}
{"type":"update","revision":1,"target":"reply","op":"append","text":"**First"}
{"type":"update","revision":1,"target":"reply","op":"append","text":" result**\n\n- Next item"}
```

For a chat window, set `"followBottom":true` and `"footer":"composer"` on the **view**, before
`components` in the grammar. `footer` points to a root component that is placed below the scrolling
area. Use a `section` for the composer to group a multiline input and Send/Stop buttons. Leave the
Markdown transcript outside that section. Following is off by default; when enabled, Tinycast
starts at the bottom, pauses while the user reads above it, and resumes on returning to the bottom.

```jsonl
{"type":"view","version":2,"revision":1,"followBottom":true,"footer":"composer","components":[{"id":"chat","type":"markdown"},{"id":"composer","type":"section","children":["prompt","send"]},{"id":"prompt","type":"multiline","label":"Message"},{"id":"send","type":"button","label":"Send"}]}
```

The tool owns the conversation. On `activate` from `send`, read `values.prompt`, add the user turn
and pass the relevant turns to your model. Stream only new reply text via `append` and keep saved
history in the backend if it should survive closing the window. Tinycast does not call a model.

Keep the component ID and revision stable for the stream. Use `replace` with `"text":""` to clear
it before a new response. See the 256 KiB accumulated limit below.

## Close the session

`⌘W` or the red close button closes the window and ends the session. **End Session** does the same
after confirmation. Tinycast sends a final `{"type":"close"}` (no revision or input values) and closes
stdin. Handle it even if you have not sent a view yet. Save what you need, stop work, and exit;
Tinycast asks the direct child to terminate if it has not exited after two seconds. Opening the
tool again starts a fresh session with a new `hello`.

## Components and events

- **Layout:** `section`, `row`, `divider`, `spacer`. Containers reference IDs from the same flat array with
  `children`; no cycles or shared children. Unreferenced nodes are roots in declaration order.
  A `section` can have a label, a `row` cannot. Keep depth at most four and total components at most 48.
- **Text and forms:** `text`, `multiline`, `search`, `password`, `date`, `toggle`, `picker`, `stepper`.
  Form values are strings, booleans, or integers. Date values have the form `YYYY-MM-DD` and the
  initial date is required. `picker` values are IDs in `options`. `stepper` needs integer `min` and
  `max` and stays between them. Text inputs use `value`, not `text`, to set initial content.
  For `text` and `multiline`, set `"showLabel":false` in the `view` to hide the heading above
  the input. The required `label` still provides the placeholder and accessibility name.
- **Display:** `label` (title and optional text), `markdown`, `progress`, `metadata`, `image`. A
  `progress` component shows a progress bar when its `progress` field is a number from `0` to `1`.
  Omit that field for a native spinner animated by Tinycast; don't send animation frames.
  `progress` also accepts optional `controlSize` (`mini`, `small`, `regular`, `large`, `extraLarge`;
  omit to inherit the system size) and `showLabel` (default `true`; `false` hides only the visual
  label). For example, `{"id":"busy","type":"progress","label":"Waiting for a reply","controlSize":"small","showLabel":false}`
  can sit before a separate status `label` in a `row` with `verticalAlignment: "center"` and
  `distribution: "trailing"`. These appearance fields are set in `view`, not `replace` updates.
  Use `replace` to set a numeric `progress` once known; send a new `view` without that number to
  return to a spinner. Metadata items have `id`, `label`, and `value`.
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

> Use only the authoring folder from my installed Tinycast app as the reference for Tinycast's UI
> DSL and protocol. Read its README, three GBNF files, and bundled Echo example. If you don't have
> that folder, ask me for it. Don't inspect Tinycast's source code, repository, or external docs.
> If the documented DSL can't express the requested UI, stop on that part and return a brief
> Tinycast feature request: the desired behavior, the DSL gap, and the smallest host capability
> needed. Don't force a workaround or invent fields or components.
> For supported behavior, make a runnable Tinycast v2 `.tinycast-tool` package. Use the grammars
> for the manifest and backend messages, and parse stdin events as JSON. Read the optional `hello`
> `argument`, send the initial view at revision 1, and flush every line. Keep business logic in the
> backend, test with JSON Lines piped to the entry, and don't embed credentials.

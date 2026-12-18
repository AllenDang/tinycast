# Dynamic Tool open performance

Dynamic Tool startup signposts are available in Debug and `UITesting`, not Release. A trace is
created only when signposting is enabled, and it does not change the launch sequence.

For an offline comparison, build the isolated `UITesting` channel (`com.tinycast.app.uitesting`).
In a dedicated GUI session, launch it with `TINYCAST_UI_TOOLS_PATH` pointing to a trusted fixture
directory (for example `Tools/Fixtures`) and `TINYCAST_UI_MODE=tool-launcher`. Set `test_pid` to
the test process PID. Attach Instruments' `os_signpost` instrument and enable dynamic tracing for
`com.tinycast.perf`. Wait until recording is active before opening the tool. With Xcode's `Logging` template:

```sh
work=$(mktemp -d "${TMPDIR:-/tmp}/tinycast-open.XXXXXX")
cat > "$work/recording-options.json" <<'JSON'
{
  "os_log": {"recordAllProcessesInSingleProcessMode": false},
  "os_signpost": {
    "dynamicTracingEnabledSubsystems": ["com.tinycast.perf"],
    "recordAllProcessesInSingleProcessMode": false
  }
}
JSON
xcrun xctrace record --template Logging --recording-options "$work/recording-options.json" \
    --output "$work/open.trace" --attach "$test_pid"
```

Close the tool window before each new-session trial. Keep first opens and repeat opens separate.

Filter by subsystem `com.tinycast.perf` and category `DynamicToolOpen`. Join `Open.*` events by the
opaque signpost ID within the process, not by nearest timestamp. These events carry static phase
names, not tool identifiers, arguments, paths or protocol payloads.

| Event | Boundary |
| --- | --- |
| `Open.Dispatch` | Dynamic-tool coordinator accepts a known tool; after launcher ranking work |
| `Open.Verified` | Package verification has returned to the main actor |
| `Open.WindowOrdered` | Native window `show` has returned after requesting order/front |
| `Open.Spawned` | `Process.run()` has returned |
| `Open.HelloWritten` | Asynchronous stdin write returned successfully |
| `Open.SnapshotDecoded` | Stdout parser decoded a complete v3 snapshot line |
| `Open.SnapshotPublished` | Main actor validated and published the initial native view state |

A re-raised session ends at `Open.Reused`; `Open.Rejected` marks a failure before a new session.
Keep attempts without `Open.SnapshotPublished` separate from successful launches. `Open.HelloWritten`
and `Open.SnapshotDecoded` are on different queues; a very fast reply can race the write marker.

Dispatch → window ordered and window ordered → snapshot published are attribution intervals, not
on-screen latency. For a visual measurement, use one recording with a click marker and compare
the first visible window and form frames using their frame timestamps. Verify controls separately
with an interaction in the offline fixture. Ordering can precede presentation, publication can
precede layout and paint, and accessibility polling is not a physical display timestamp.

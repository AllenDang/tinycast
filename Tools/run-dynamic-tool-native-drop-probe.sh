#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "Usage: $0 /path/to/Build/Products/Debug [baseline-git-ref]" >&2
    exit 2
fi
products=$1
fixture=${FIXTURE:-Tools/Fixtures/DragLatency.tinycast-tool}
output=$(mktemp -d /tmp/tinycast-native-drop.XXXXXX)
echo "Logs and binary: $output"
case ${SCENARIO:-external} in
    all) scenarios=(external internal invalid focus) ;;
    external|internal|invalid|focus) scenarios=("${SCENARIO:-external}") ;;
    *) echo "SCENARIO must be external, internal, invalid, focus, or all" >&2; exit 2 ;;
esac
src=Tinycast/Features/DynamicTools
for file in DynamicToolDropTarget.swift DynamicToolDrag.swift; do
    if [[ $# == 2 ]]; then
        git show "$2:$src/UI/$file" > "$output/$file"
    else
        cp "$src/UI/$file" "$output/$file"
    fi
done
# Timestamp the accepting branch in a build-only copy, not in the app.
python3 - "$output/DynamicToolDropTarget.swift" <<'PY'
from pathlib import Path
import sys
import os
path = Path(sys.argv[1])
text = path.read_text()
needle = '        receiving = true\n'
assert text.count(needle) == 1
trace = '        print(String(format: "%.6f\\thost.accepted", Date().timeIntervalSince1970))\n        fflush(nil)\n'
if os.environ.get('ANIMATE') == '1':
    animation = 'sender.animatesToDestination = '
    assert animation + 'false' in text
    text = text.replace(animation + 'false', animation + 'true', 1)
rejection = '            } catch {\n'
assert text.count(rejection) == 1
error_trace = ''.join('        ' + line for line in trace.replace('host.accepted', 'host.validationError').splitlines(True))
text = text.replace(rejection, rejection + error_trace)
path.write_text(text.replace(needle, trace + needle))
PY
uis=()
while IFS= read -r path; do uis+=("$path"); done < <(
    find "$src/UI" -name '*.swift' ! -name DynamicToolCoordinator.swift ! -name DynamicToolDropTarget.swift ! -name DynamicToolDrag.swift
)
xcrun swiftc -swift-version 6 -I "$products" "$products"/{MarkdownUI,NetworkImage,cmark-gfm,cmark-gfm-extensions}.o \
    "$src"/Model/*.swift "$src"/Service/*.swift "${uis[@]}" "$output"/DynamicTool{DropTarget,Drag}.swift \
    Tinycast/DesignSystem/{Theme,SymbolImage,VisualEffectView}.swift Tinycast/Platform/{NotificationToken,CursorScreen}.swift \
    Tinycast/Windows/{AuxWindowController,AuxWindowPlacement}.swift Tools/dynamic-tool-native-drop-probe.swift -o "$output/probe"

pids=()
cleanup() {
    [[ -n ${pids[0]-} ]] || return 0
    local pid
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; done
    pids=()
}
trap cleanup EXIT
run_trial() {
    local scenario=$1 run="$output/$1-$2" ext=jpg role=measure i
    mkdir "$run"
    cp -R "$fixture" "$run/Offline.tinycast-tool"
    "$output/probe" host "$run/Offline.tinycast-tool" "$scenario" > "$run/host.tsv" 2>&1 &
    pids+=("$!")
    if [[ $scenario == external || $scenario == invalid ]]; then
        if [[ $scenario == invalid ]]; then ext=txt; fi
        "$output/probe" source "$run/probe.$ext" > "$run/source.tsv" 2>&1 &
        pids+=("$!")
    fi
    for ((i=0; i<120; i++)); do
        if grep -q host.ready "$run/host.tsv" && { [[ ${#pids[@]} == 1 ]] || grep -q source.ready "$run/source.tsv"; }; then break; fi
        sleep 0.05
    done
    grep -q host.ready "$run/host.tsv"
    if [[ ${#pids[@]} == 2 ]]; then grep -q source.ready "$run/source.tsv"; fi
    if [[ $scenario == focus ]]; then role=focus; fi
    "$output/probe" "$role" "$scenario" > "$run/pixels.tsv" 2> "$run/measure.stderr"
    cleanup
    sort -n "$run"/*.tsv
    python3 - "$run" "$scenario" <<'PY'
from pathlib import Path
import os
import sys
run, scenario = Path(sys.argv[1]), sys.argv[2]
events = {}
for log in run.glob('*.tsv'):
    for line in log.read_text().splitlines():
        time, sep, label = line.partition('\t')
        if sep:
            if label != 'pixels.ghostVisible' or label not in events:
                events[label] = float(time)
if scenario == 'focus':
    assert 'change:x' in events, events
    print('An input inside the drop target received native mouse focus and typed text.')
    sys.exit(0)
assert 'pixels.ghostVisible' in events, f'No visible drag reached the target: {run}'
up = events['mouse.up']
gone = events['pixels.ghostAbsent']
assert events['pixels.ghostVisible'] < up < gone, events
if scenario == 'invalid':
    assert 'host.validationError' in events and 'drop' not in events and 'publish' not in events, events
elif scenario == 'internal':
    assert up <= events['drop:component'] < events['publish'] and gone < events['publish'], events
else:
    accepted, dispatched, publish = (events[key] for key in ('host.accepted', 'drop', 'publish'))
    assert up <= accepted <= dispatched < publish and gone < publish, events
    print(f'mouse-up → accept: {(accepted-up)*1000:.1f} ms; backend drop → publish: {(publish-dispatched)*1000:.1f} ms')
if scenario != 'invalid':
    assert events['commit:2'] >= events['publish'], events
    if not os.environ.get('FIXTURE'):
        assert 'pixels.previewVisible' in events, events
print(f'mouse-up → settled ghost-free frame: {(gone-up)*1000:.1f} ms')
if 'pixels.previewVisible' in events:
    assert gone < events['pixels.previewVisible'], events
    print(f'mouse-up → visible preview: {(events["pixels.previewVisible"]-up)*1000:.1f} ms')
PY
}

for scenario in "${scenarios[@]}"; do
    trials=1; if [[ $scenario == external ]]; then trials=${TRIALS:-1}; fi
    for ((trial=1; trial<=trials; trial++)); do run_trial "$scenario" "$trial"; done
done

#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
uid=$(id -u)
domain="gui/$uid"
if [[ "$(stat -f %u /dev/console)" != "$uid" ]] || ! launchctl print "$domain" >/dev/null 2>&1; then
    echo 'XCUITest needs an unlocked macOS desktop logged in as the current user.' >&2
    exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/tinycast-ui.XXXXXX")
label="com.tinycast.xcuitest.${work##*.}"
log="$work/xcodebuild.log"
cleanup() { launchctl bootout "$domain/$label" >/dev/null 2>&1 || true; }
trap cleanup EXIT
trap 'exit 130' INT TERM

python3 - "$work" "$label" "$PWD" "$@" <<'PY'
import os
import plistlib
import sys
from pathlib import Path

work, label, cwd, *extra = sys.argv[1:]
command = ["/usr/bin/xcodebuild", "-project", "Tinycast.xcodeproj", "-scheme", "TinycastUITests",
           "-configuration", "UITesting", "-destination", "platform=macOS,arch=arm64",
           "-parallel-testing-enabled", "NO", "-derivedDataPath",
           os.environ.get("TINYCAST_UI_DERIVED_DATA", "build/UITestDerivedData"),
           "-resultBundlePath", work + "/Results.xcresult", "CODE_SIGN_IDENTITY=-", *extra, "test"]
with (Path(work) / "runner.plist").open("wb") as file:
    plistlib.dump(dict(
        Label=label, WorkingDirectory=cwd, RunAtLoad=True, LimitLoadToSessionType="Aqua",
        StandardOutPath=work + "/xcodebuild.log", StandardErrorPath=work + "/xcodebuild.log",
        EnvironmentVariables={key: os.environ[key] for key in ("DEVELOPER_DIR",) if key in os.environ},
        ProgramArguments=["/bin/bash", "-c", '"$@"; rc=$?; printf "%s\\n" "$rc" > "$0/done"; mv "$0/done" "$0/exit"',
                          work, *command],
    ), file)
PY

printf 'Aqua XCUITest log: %s\nResult bundle: %s/Results.xcresult\n' "$log" "$work"
launchctl bootstrap "$domain" "$work/runner.plist"
while [[ ! -f "$work/exit" ]]; do
    if (( SECONDS >= 1200 )); then
        echo "XCUITest did not finish in 20 minutes; see $log" >&2
        exit 1
    fi
    sleep 1
done
cat "$log"
exit "$(cat "$work/exit")"

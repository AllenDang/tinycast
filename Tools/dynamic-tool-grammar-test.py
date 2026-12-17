#!/usr/bin/env python3
"""Validate canonical v3 wire examples without executing a tool."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VALID = "Input string is valid according to the grammar."


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("validator", type=lambda path: Path(path).resolve())
    parser.add_argument("--resources", type=Path, default=ROOT / "Resources/DynamicToolAuthoring")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        candidate = Path(tmp) / "input.txt"

        def check(grammar, obj, expected=True):
            text = json.dumps(obj, ensure_ascii=False, separators=(",", ":"))
            candidate.write_text(text, encoding="utf-8")
            result = subprocess.run([args.validator, args.resources / (grammar + ".gbnf"), candidate],
                                    capture_output=True, text=True, timeout=20)
            if result.returncode or (VALID in result.stdout) != expected:
                raise AssertionError(f"{grammar}: {text[:450]}\n{result.stdout}\n{result.stderr}")

        manifest = json.loads((args.resources / "Echo.tinycast-tool/tool.json").read_text())
        check("tool-manifest", manifest)
        check("tool-manifest", dict(manifest, version=2), False)
        guide = (args.resources / "README.md").read_text()
        for line in guide.splitlines():
            if line.startswith('{"type":'):
                message = json.loads(line)
                check("backend-line" if message["type"] in ("snapshot", "transaction") else "host-event", message)
        for count in (96, 97):
            components = [dict(id=f"n{i}", type="spacer") for i in range(count)]
            check("backend-line", dict(type="snapshot", version=3, components=components), count == 96)
        check("backend-line", dict(type="view", version=2, revision=1, components=[dict(id="a", type="spacer")]), False)
        check("backend-line", dict(type="update", revision=1, target="a", op="replace", text="old"), False)
        check("backend-line", dict(type="batch", revision=1, updates=[]), False)
        check("host-event", dict(type="hello", version=3, imageMaskSourceDirectory="/tmp/source"))
        check("host-event", dict(type="hello", version=3, capabilities=[]), False)
        check("host-event", dict(type="drop", revision=8, structureRevision=2, source="refs", dragSource="result", values={}))
        check("host-event", dict(type="drop", revision=8, structureRevision=2, source="refs", paths=["/sample.png"], values={}))
        check("host-event", dict(type="drop", revision=8, source="refs", dragSource="result", values={}), False)
    print("Canonical v3 GBNF cases passed (no backend).")


if __name__ == "__main__":
    main()

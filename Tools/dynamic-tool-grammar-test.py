#!/usr/bin/env python3
"""Validate shipped grammars with llama.cpp's model-free test-gbnf-validator."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
VALID = "Input string is valid according to the grammar."


def line(message):
    return json.dumps(message, ensure_ascii=False, separators=(",", ":")) + "\n"


def check(validator, grammar, candidate, text, expected=True):
    candidate.write_text(text, encoding="utf-8")
    result = subprocess.run([validator, grammar, candidate], capture_output=True, text=True, timeout=20)
    if result.returncode or (VALID in result.stdout) != expected:
        raise AssertionError(f"{grammar.name}: expected {'valid' if expected else 'invalid'} input\n"
                             f"{text[:400]}\n{result.stdout}\n{result.stderr}")


def check_casebook(validate):
    tile = {"id": "tile", "title": "波浪", "subtitle": "Sea", "symbol": "water.waves"}
    metadata = {"id": "m", "label": "Hex", "value": "#010203"}
    components = [
        {"id": "section", "type": "section", "label": "Group", "children": ["row", "step"]},
        {"id": "row", "type": "row", "children": ["one-line", "multi-line"]},
        {"id": "one-line", "type": "text", "label": "Text", "value": '你好\n"quote"'},
        {"id": "multi-line", "type": "multiline", "label": "Textarea"},
        {"id": "q", "type": "search", "label": "Query", "disabled": False},
        {"id": "secret", "type": "password", "label": "Password"},
        {"id": "day", "type": "date", "label": "Day", "value": "2028-02-29"},
        {"id": "flag", "type": "toggle", "label": "Enabled", "value": True, "notifyOnChange": True},
        {"id": "pick", "type": "picker", "label": "Choose", "options": [{"id": "one", "label": "One"}]},
        {"id": "step", "type": "stepper", "label": "Count", "min": -1, "max": 10, "value": 2},
        {"id": "send", "type": "button", "label": "Send"},
        {"id": "text", "type": "label", "label": "Status", "text": "Ready"},
        {"id": "md", "type": "markdown", "text": "# Answer"},
        {"id": "p", "type": "progress", "progress": 0.25},
        {"id": "divider", "type": "divider"},
        {"id": "list", "type": "list", "emptyText": "Empty", "hasMore": True,
         "rows": [dict(tile, accessory="New")]},
        {"id": "grid", "type": "grid", "gridColumns": 2, "rows": [tile]},
        {"id": "table", "type": "table", "tableHeaders": ["Item", "Count"],
         "rows": [{"id": "item", "title": "Items", "cells": ["10"]}]},
        {"id": "meta", "type": "metadata", "metadata": [metadata]},
        {"id": "pic", "type": "image", "image": "AA=="},
    ]
    validate("backend-line", line({"type": "view", "version": 2, "revision": 1, "components": components}))
    validate("backend-line", line({"type": "batch", "revision": 1, "updates": [
        {"target": "list", "op": "append", "rows": [tile]},
        {"target": "list", "op": "replace", "emptyText": "Done", "hasMore": False},
        {"target": "pick", "op": "replace", "value": "one", "options": [{"id": "one", "label": "One"}]},
        {"target": "meta", "op": "replace", "metadata": [metadata]},
        {"target": "pic", "op": "replace", "label": "Preview", "image": "AAA="},
    ]}))
    validate("backend-line", line({"type": "update", "revision": 1, "target": "md", "op": "append",
                                   "text": "Next"}).replace("\n", "\r\n"))
    for kind in ("activate", "select", "change", "loadMore"):
        event = {"type": kind, "revision": 1, "source": "source"}
        if kind == "select":
            event["row"] = "tile"
        event["values"] = {"q": "波", "flag": True, "step": 2}
        validate("host-event", line(event))

    validate("backend-line", '{"type":"view","version":1,"revision":1,"components":[]}', False)
    validate("backend-line", '{"type":"update","target":"md","op":"append","text":"x"}', False)
    validate("backend-line", '{"type":"update","revision":1,"target":"x","op":"replace"}', False)
    validate("backend-line", '{"type":"batch","revision":1,"updates":[]}', False)
    validate("backend-line", '{"type":"update","revision":1,"target":"md","op":"append",\n"text":"x"}', False)
    validate("backend-line", line({"type": "view", "version": 2, "revision": 1, "components": [
        {"id": "x", "type": "password", "label": "Password", "text": "Wrong field"}
    ]}), False)
    validate("host-event", '{"type":"select","revision":1,"source":"list","values":{}}', False)
    validate("tool-manifest", '{"version":2,"id":"t","name":"T","keyword":"t","entry":"../unsafe"}', False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("validator", type=lambda path: Path(path).resolve())
    parser.add_argument("--resources", type=Path, default=ROOT / "Resources/DynamicToolAuthoring")
    args = parser.parse_args()
    example = args.resources / "Echo.tinycast-tool"
    manifest = (example / "tool.json").read_text(encoding="utf-8")
    assert (args.resources / "README.md").is_file()
    with tempfile.TemporaryDirectory() as tmp:
        candidate = Path(tmp) / "input.txt"

        def validate(name, text, expected=True):
            check(args.validator, args.resources / (name + ".gbnf"), candidate, text, expected)

        validate("tool-manifest", manifest)
        hello = line({"type": "hello", "version": 2})
        activate = line({"type": "activate", "revision": 1, "source": "send", "values": {"message": "你好"}})
        validate("host-event", hello)
        validate("host-event", activate)
        example_run = subprocess.run([example / "echo.py"], input=hello + activate, capture_output=True,
                                     text=True, check=True, timeout=5)
        messages = example_run.stdout.splitlines()
        assert len(messages) == 2
        for message in messages:
            validate("backend-line", message + "\n")
        assert json.loads(messages[1])["updates"][1]["text"] == "你好"
        check_casebook(validate)
    print("All authoring grammars and the executable Echo example passed.")


if __name__ == "__main__":
    main()

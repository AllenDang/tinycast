#!/usr/bin/env python3
import json
import sys

REVISION = 1


def send(message):
    print(json.dumps(message, ensure_ascii=False, separators=(",", ":")), flush=True)


def main():
    first = sys.stdin.readline()
    if not first or json.loads(first) != {"type": "hello", "version": 2}:
        return
    send({"type": "view", "version": 2, "revision": REVISION, "components": [
        {"id": "form", "type": "section", "label": "Echo", "children": ["message", "send"]},
        {"id": "message", "type": "text", "label": "Message"},
        {"id": "send", "type": "button", "label": "Echo Message"},
        {"id": "status", "type": "label", "label": "Status", "text": "Ready"},
        {"id": "output", "type": "markdown"},
    ]})
    for line in sys.stdin:
        event = json.loads(line)
        if (event.get("revision"), event.get("type"), event.get("source")) != (REVISION, "activate", "send"):
            continue
        text = event.get("values", {}).get("message", "").strip()
        send({"type": "batch", "revision": REVISION, "updates": [
            {"target": "status", "op": "replace", "text": "Echoed" if text else "Enter a message"},
            {"target": "output", "op": "replace", "text": text},
        ]})


if __name__ == "__main__":
    main()

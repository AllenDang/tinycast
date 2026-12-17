#!/usr/bin/env python3
import json
import sys

def send(message):
    print(json.dumps(message, ensure_ascii=False, separators=(",", ":")), flush=True)


def main():
    first = sys.stdin.readline()
    if not first:
        return
    hello = json.loads(first)
    if hello.get("type") != "hello" or hello.get("version") != 3:
        return
    argument = hello.get("argument", "")
    send({"type": "snapshot", "version": 3, "components": [
        {"id": "form", "type": "section", "label": "Echo", "children": ["message", "send"]},
        {"id": "message", "type": "text", "label": "Message", "value": argument},
        {"id": "send", "type": "button", "label": "Echo Message"},
        {"id": "status", "type": "label", "label": "Status", "text": "Echoed" if argument else "Ready"},
        {"id": "output", "type": "markdown", "text": argument},
    ]})
    revision = None
    pending = False
    for line in sys.stdin:
        event = json.loads(line)
        if event["type"] == "close":
            break
        if event["type"] in ("committed", "rejected"):
            revision = event["revision"]
            pending = False
            continue
        if pending or (event.get("revision"), event["type"], event.get("source")) != (revision, "activate", "send"):
            continue
        text = event.get("values", {}).get("message", "").strip()
        send({"type": "transaction", "id": f"echo-{revision}", "baseRevision": revision, "operations": [
            {"op": "set", "id": "status", "fields": {"text": "Echoed" if text else "Enter a message"}},
            {"op": "set", "id": "output", "fields": {"text": text}},
        ]})
        pending = True


if __name__ == "__main__":
    main()

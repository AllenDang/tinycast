#!/usr/bin/env python3
import json
import sys


def send(message):
    print(json.dumps(message), flush=True)


if sys.stdin.readline():
    send({"type": "view", "version": 2, "revision": 1, "followBottom": True, "footer": "next", "components": [
        {"type": "button", "id": "top", "label": "Start of history"},
        {"type": "markdown", "id": "chat", "text": "Old paragraph.\n\n" * 35},
        {"type": "button", "id": "tail", "label": "End of history"},
        {"type": "button", "id": "next", "label": "Append reply"},
    ]})
    number = 0
    for line in sys.stdin:
        event = json.loads(line)
        if event["type"] == "close":
            break
        if event.get("source") == "next":
            number += 1
            chunk = "New paragraph.\n\n" * 35 + f"Reply {number} complete\n\n"
            send({"type": "update", "revision": 1, "target": "chat", "op": "append", "text": chunk})

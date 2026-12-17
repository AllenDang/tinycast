#!/usr/bin/env python3
import json
import sys


def send(message):
    print(json.dumps(message), flush=True)


if sys.stdin.readline():
    send({"type": "snapshot", "version": 3, "presentation": {"followBottom": True, "footer": "next"}, "components": [
        {"type": "button", "id": "top", "label": "Start of history"},
        {"type": "markdown", "id": "chat", "text": "Old paragraph.\n\n" * 35},
        {"type": "button", "id": "tail", "label": "End of history"},
        {"type": "button", "id": "next", "label": "Append reply"},
    ]})
    number = 0
    revision = 1
    for line in sys.stdin:
        event = json.loads(line)
        if event["type"] in ("close", "rejected"):
            break
        if event.get("source") == "next":
            number += 1
            chunk = "New paragraph.\n\n" * 35 + f"Reply {number} complete\n\n"
            send({"type": "transaction", "id": f"chat-{revision}", "baseRevision": revision,
                  "operations": [{"op": "append", "id": "chat", "text": chunk}]})
            revision += 1

#!/usr/bin/env python3
import json
import sys

if sys.stdin.readline():
    print(json.dumps({"type": "view", "version": 2, "revision": 1, "components": [
        {"id": "left", "type": "button", "label": "Same width", "layout": {"alignment": "leading"}},
        {"id": "center", "type": "button", "label": "Same width", "layout": {"alignment": "center"}},
        {"id": "right", "type": "button", "label": "Same width", "layout": {"alignment": "trailing"}},
        {"id": "row", "type": "row", "children": ["first", "blank", "last"], "layout": {
            "verticalAlignment": "bottom", "distribution": "leading", "spacing": "none",
        }},
        {"id": "first", "type": "button", "label": "Start"},
        {"id": "blank", "type": "spacer"},
        {"id": "last", "type": "multiline", "label": "End", "layout": {"maxWidth": 180}},
    ]}), flush=True)
    for line in sys.stdin:
        if json.loads(line)["type"] == "close":
            break

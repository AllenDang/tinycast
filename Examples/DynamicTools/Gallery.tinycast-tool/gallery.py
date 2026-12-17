#!/usr/bin/env python3
import base64
import json
import struct
import sys
import zlib

ITEMS = [
    ("ocean", "Ocean", "Cool", "drop.fill", (35, 118, 184)),
    ("moss", "Moss", "Cool", "leaf.fill", (95, 142, 73)),
    ("sunset", "Sunset", "Warm", "sun.max.fill", (235, 105, 64)),
    ("sand", "Sand", "Warm", "sun.horizon.fill", (221, 174, 112)),
    ("berry", "Berry", "Warm", "circle.fill", (156, 73, 116)),
    ("fog", "Fog", "Cool", "cloud.fill", (149, 162, 173)),
]
PAGE = 3


revision = 1


def send(message):
    print(json.dumps(message), flush=True)


def commit(*operations):
    global revision
    send(dict(type="transaction", id=f"gallery-{revision}", baseRevision=revision, operations=operations))
    revision += 1


def set_node(id, **fields):
    return dict(op="set", id=id, fields=fields)


def swatch(rgb):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    width, height = 192, 96
    pixels = (b"\0" + bytes(rgb) * width) * height
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b"")
    return base64.b64encode(png).decode()


def grid(items):
    return [dict(id=key, title=name, subtitle=group, symbol=icon) for key, name, group, icon, _ in items]


def table(items):
    return [dict(id=key, title=name, cells=[group, "#%02X%02X%02X" % rgb]) for key, name, group, _, rgb in items]


def show(item):
    _, name, group, _, rgb = item
    commit(
        set_node("preview", label=f"{name} preview", image=swatch(rgb)),
        set_node("details", metadata=[
            dict(id="name", label="Name", value=name),
            dict(id="group", label="Group", value=group),
            dict(id="hex", label="Hex", value="#%02X%02X%02X" % rgb),
        ]),
    )


def main():
    hello = json.loads(sys.stdin.readline())
    if hello.get("type") != "hello" or hello.get("version") != 3:
        return
    matching, visible = ITEMS, PAGE
    send(dict(type="snapshot", version=3, components=[
        dict(id="query", type="search", label="Filter swatches"),
        dict(id="gallery", type="grid", label="Swatches", gridColumns=3, hasMore=True, rows=grid(ITEMS[:PAGE])),
        dict(id="preview-row", type="row", children=["preview", "details"]),
        dict(id="preview", type="image", label="Ocean preview", image=swatch(ITEMS[0][-1])),
        dict(id="details", type="metadata", label="Details", metadata=[dict(id="name", label="Name", value="Ocean")]),
        dict(id="all", type="table", label="Reference", tableHeaders=["Name", "Group", "Hex"], rows=table(ITEMS)),
    ]))
    for line in sys.stdin:
        event = json.loads(line)
        if event["type"] in ("close", "rejected"):
            break
        if event.get("revision") != revision:
            continue
        if event["type"] == "change" and event["source"] == "query":
            query = event["values"]["query"].casefold()
            matching = [item for item in ITEMS if query in item[1].casefold() or query in item[2].casefold()]
            visible = PAGE
            commit(
                set_node("gallery", rows=grid(matching[:visible]), hasMore=len(matching) > visible),
                set_node("all", rows=table(matching)),
            )
        elif event["type"] == "loadMore" and event["source"] == "gallery" and visible < len(matching):
            page = matching[visible:visible + PAGE]
            visible += len(page)
            commit(
                dict(op="append", id="gallery", rows=grid(page)),
                set_node("gallery", hasMore=visible < len(matching)),
            )
        elif event["type"] == "select" and event["source"] in ("gallery", "all"):
            selected = next((item for item in matching if item[0] == event.get("row")), None)
            if selected:
                show(selected)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
import json
import sys
import threading

lock = threading.Lock()
active = None


def send(message):
    print(json.dumps(message, ensure_ascii=False), flush=True)


def update(target, op="replace", **values):
    send(dict(type="update", revision=1, target=target, op=op, **values))


def complete():
    update("send", disabled=False)
    update("stop", disabled=True)


def answer(job):
    global active
    for part in ("**Offline demo.** ", "This answer arrives ", "in several updates."):
        if job.wait(0.65):
            return
        with lock:
            if active is not job:
                return
            update("answer", "append", text=part)
    with lock:
        if active is job:
            active = None
            complete()


def main():
    global active
    hello = json.loads(sys.stdin.readline())
    if hello != {"type": "hello", "version": 2}:
        return
    send({"type": "view", "version": 2, "revision": 1, "components": [
        {"id": "question", "type": "multiline", "label": "Question"},
        {"id": "send", "type": "button", "label": "Send"},
        {"id": "stop", "type": "button", "label": "Stop", "disabled": True},
        {"id": "answer", "type": "markdown", "label": "Answer"},
    ]})
    for line in sys.stdin:
        event = json.loads(line)
        if event.get("type") != "activate" or event.get("revision") != 1:
            continue
        with lock:
            if event.get("source") == "stop" and active is not None:
                active.set()
                active = None
                update("answer", "append", text="\n\n*Stopped by the tool.*")
                complete()
            elif event.get("source") == "send" and active is None:
                if not event.get("values", {}).get("question", "").strip():
                    update("answer", text="Enter a question first.")
                    continue
                update("answer", text="")
                update("send", disabled=True)
                update("stop", disabled=False)
                active = threading.Event()
                threading.Thread(target=answer, args=(active,), daemon=True).start()


if __name__ == "__main__":
    main()

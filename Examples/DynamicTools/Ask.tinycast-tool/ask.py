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


def start_answer(question):
    global active
    quote = "\n".join("> " + line for line in question.splitlines())
    update("answer", "append", text=f"\n\n### You\n\n{quote}\n\n### Assistant\n\n")
    update("question", value="")
    update("send", disabled=True)
    update("stop", disabled=False)
    active = threading.Event()
    threading.Thread(target=answer, args=(active,), daemon=True).start()


def main():
    global active
    hello = json.loads(sys.stdin.readline())
    if hello.get("type") != "hello" or hello.get("version") != 2:
        return
    question = hello.get("argument", "")
    send({"type": "view", "version": 2, "revision": 1, "followBottom": True,
          "footer": "composer", "components": [
        {"id": "answer", "type": "markdown", "label": "Conversation"},
        {"id": "composer", "type": "section", "children": ["question", "actions"]},
        {"id": "question", "type": "multiline", "label": "Question"},
        {"id": "actions", "type": "row", "children": ["send", "stop"],
         "layout": {"verticalAlignment": "center", "distribution": "trailing", "spacing": "sm"}},
        {"id": "send", "type": "button", "label": "Send"},
        {"id": "stop", "type": "button", "label": "Stop", "disabled": True},
    ]})
    if question.strip():
        with lock:
            start_answer(question.strip())
    for line in sys.stdin:
        event = json.loads(line)
        if event.get("type") == "close":
            with lock:
                if active is not None:
                    active.set()
            break
        if event.get("type") != "activate" or event.get("revision") != 1:
            continue
        with lock:
            if event.get("source") == "stop" and active is not None:
                active.set()
                active = None
                update("answer", "append", text="\n\n*Stopped by the tool.*")
                complete()
            elif event.get("source") == "send" and active is None:
                question = event.get("values", {}).get("question", "").strip()
                if question:
                    start_answer(question)


if __name__ == "__main__":
    main()

#!/usr/bin/env node
"use strict";

const { createInterface } = require("node:readline");
const lines = createInterface({ input: process.stdin });
let revision = 0;
let details = false;

function send(message) {
    process.stdout.write(JSON.stringify(message) + "\n");
}

function showView() {
    revision += 1;
    send({ type: "view", version: 2, revision, components: [
        { id: "compose", type: "section", label: "Compose a report", children: ["title", "settings", "details", "run"] },
        { id: "title", type: "text", label: "Report title" },
        { id: "settings", type: "row", children: ["format", "copies"] },
        { id: "format", type: "picker", label: "Format", options: [
            { id: "plain", label: "Plain" }, { id: "numbered", label: "Numbered" },
        ] },
        { id: "copies", type: "stepper", label: "Copies", min: 1, max: 5 },
        { id: "details", type: "toggle", label: "Show details", notifyOnChange: true },
        { id: "run", type: "button", label: "Build Report" },
        { id: "separator", type: "divider" },
        { id: "report", type: "markdown", label: "Report" },
        ...(details ? [{ id: "summary", type: "label", label: "Details", text: "No report built yet." }] : []),
    ] });
}

lines.on("line", (line) => {
    const event = JSON.parse(line);
    if (event.type === "hello" && event.version === 2 && revision === 0) {
        showView();
    } else if (event.revision === revision && event.type === "change" && event.source === "details") {
        details = event.values.details;
        showView();
    } else if (event.revision === revision && event.type === "activate" && event.source === "run") {
        const { title, format, copies } = event.values;
        const content = Array.from({ length: copies }, (_, index) =>
            format === "numbered" ? `${index + 1}. ${title || "Untitled"}` : title || "Untitled");
        const updates = [{ target: "report", op: "replace", text: content.join("\n\n") }];
        if (details) updates.push({ target: "summary", op: "replace", text: `Built ${copies} ${format} ${copies === 1 ? "copy" : "copies"}.` });
        send({ type: "batch", revision, updates });
    }
});

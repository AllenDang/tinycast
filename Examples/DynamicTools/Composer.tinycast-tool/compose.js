#!/usr/bin/env node
"use strict";

const { createInterface } = require("node:readline");
const lines = createInterface({ input: process.stdin });
let revision = 0;
let details = false;

function send(message) {
    process.stdout.write(JSON.stringify(message) + "\n");
}

function snapshot() {
    revision = 1;
    send({ type: "snapshot", version: 3, components: [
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
    ] });
}

function commit(operations) {
    send({ type: "transaction", id: `report-${revision}`, baseRevision: revision, operations });
    revision += 1;
}

lines.on("line", (line) => {
    const event = JSON.parse(line);
    if (event.type === "close" || event.type === "rejected") {
        lines.close();
    } else if (event.type === "hello" && event.version === 3 && revision === 0) {
        snapshot();
    } else if (event.revision === revision && event.type === "change" && event.source === "details") {
        if (details === event.values.details) return;
        details = event.values.details;
        commit(details ? [{ op: "put", node: { id: "summary", type: "label", label: "Details", text: "No report built yet." } }]
            : [{ op: "remove", id: "summary" }]);
    } else if (event.revision === revision && event.type === "activate" && event.source === "run") {
        const { title, format, copies } = event.values;
        const content = Array.from({ length: copies }, (_, index) =>
            format === "numbered" ? `${index + 1}. ${title || "Untitled"}` : title || "Untitled");
        const operations = [{ op: "set", id: "report", fields: { text: content.join("\n\n") } }];
        if (details) operations.push({ op: "set", id: "summary", fields: {
            text: `Built ${copies} ${format} ${copies === 1 ? "copy" : "copies"}.`,
        } });
        commit(operations);
    }
});

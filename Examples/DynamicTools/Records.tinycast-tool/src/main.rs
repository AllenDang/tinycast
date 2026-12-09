use serde_json::{json, Value};
use std::io::{self, BufRead, Write};

fn send(message: Value) -> io::Result<()> {
    let mut out = io::stdout().lock();
    writeln!(out, "{message}")?;
    out.flush()
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let stdin = io::stdin();
    let mut lines = stdin.lock().lines();
    let Some(line) = lines.next() else {
        return Ok(());
    };
    let hello: Value = serde_json::from_str(&line?)?;
    if hello["type"] != "hello" || hello["version"] != 2 {
        return Ok(());
    }
    let records = [
        ("mbp", "MacBook Pro", "Laptop"),
        ("mini", "Mac mini", "Desktop"),
    ];
    let rows: Vec<_> = records
        .iter()
        .map(|(id, title, subtitle)| json!({"id":id, "title":title, "subtitle":subtitle}))
        .collect();
    send(json!({"type":"view","version":2,"revision":1,"components":[
        {"id":"records","type":"list","label":"Records","rows":rows},
        {"id":"detail","type":"markdown","label":"Details"}
    ]}))?;
    for line in lines {
        let event: Value = serde_json::from_str(&line?)?;
        if event["type"] == "select" && event["revision"] == 1 && event["source"] == "records" {
            if let Some((_, title, detail)) = records.iter().find(|(id, _, _)| event["row"] == *id)
            {
                send(json!({"type":"update","revision":1,"target":"detail","op":"replace",
                    "text":format!("**{title}**\n\nCategory: {detail}")}))?;
            }
        }
    }
    Ok(())
}

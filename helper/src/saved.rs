//! AI replies the user chose to keep. They stay on the tablet.

use serde_json::{json, Value};

const MAX_ITEMS: usize = 100;
const MAX_ASKED_CHARS: usize = 300;
const MAX_REPLY_CHARS: usize = 20_000;

/// The saved replies, or none if nothing usable has been saved.
pub fn parse(saved: &str) -> Vec<Value> {
    serde_json::from_str::<Value>(saved)
        .ok()
        .and_then(|value| value["items"].as_array().cloned())
        .unwrap_or_default()
        .into_iter()
        .filter(|item| item["id"].is_u64() && item["asked"].is_string() && item["reply"].is_string())
        .collect()
}

/// Keep line breaks, drop other control characters, and cut what is too long.
fn clean(text: &str, limit: usize) -> String {
    text.trim().chars().filter(|&c| c == '\n' || !c.is_control()).take(limit).collect()
}

/// Make one change: {"add": {"asked": text, "reply": text}} or {"remove": id}.
pub fn apply(items: &mut Vec<Value>, change: &Value, date: &str) -> Result<(), &'static str> {
    if change["add"].is_object() {
        let asked = clean(change["add"]["asked"].as_str().unwrap_or_default(), MAX_ASKED_CHARS);
        let reply = clean(change["add"]["reply"].as_str().unwrap_or_default(), MAX_REPLY_CHARS);
        if reply.is_empty() {
            return Err("There is nothing to save.");
        }
        // Saving the same reply twice keeps one copy
        if items.iter().any(|item| item["asked"] == asked.as_str() && item["reply"] == reply.as_str()) {
            return Ok(());
        }
        if items.len() >= MAX_ITEMS {
            return Err("The saved list is full. Delete some replies first.");
        }
        let id = items.iter().filter_map(|item| item["id"].as_u64()).max().unwrap_or(0) + 1;
        items.push(json!({ "id": id, "asked": asked, "reply": reply, "date": date }));
    } else if let Some(id) = change["remove"].as_u64() {
        items.retain(|item| item["id"].as_u64() != Some(id));
    } else {
        return Err("Unknown change.");
    }
    Ok(())
}

/// What the home screen shows: newest first.
pub fn view(items: &[Value]) -> Value {
    json!({ "items": items.iter().rev().collect::<Vec<_>>() })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn add(items: &mut Vec<Value>, asked: &str, reply: &str) -> Result<(), &'static str> {
        apply(items, &json!({"add": {"asked": asked, "reply": reply}}), "Thu 26 Nov 2026")
    }

    #[test]
    fn saves_once_and_removes() {
        let mut items = Vec::new();
        add(&mut items, "Summarize", "line one\nline\u{7} two").unwrap();
        add(&mut items, "Summarize", "line one\nline\u{7} two").unwrap();
        add(&mut items, "Translate", "hei").unwrap();
        assert_eq!(items.len(), 2);
        assert_eq!(items[0]["reply"], "line one\nline two");
        assert_eq!(view(&items)["items"][0]["asked"], "Translate");
        apply(&mut items, &json!({"remove": 1}), "").unwrap();
        assert_eq!(items.len(), 1);
    }

    #[test]
    fn refuses_empty_unknown_and_too_many() {
        let mut items = Vec::new();
        assert!(add(&mut items, "q", "  ").is_err());
        assert!(apply(&mut items, &json!({}), "").is_err());
        for i in 0..MAX_ITEMS {
            add(&mut items, "q", &format!("r{i}")).unwrap();
        }
        assert!(add(&mut items, "q", "one more").is_err());
    }

    #[test]
    fn damaged_file_gives_nothing() {
        assert!(parse("not json").is_empty());
        assert_eq!(parse(r#"{"items":[{"id":1,"asked":"a","reply":"b"},{"id":2}]}"#).len(), 1);
    }
}

//! The to-do list behind the home widget. It stays on the tablet.

use serde_json::{json, Value};

const MAX_ITEMS: usize = 200;
const MAX_TEXT_CHARS: usize = 200;

/// The saved list, or an empty one if nothing usable has been saved.
pub fn parse(saved: &str) -> Vec<Value> {
    serde_json::from_str::<Value>(saved)
        .ok()
        .and_then(|value| value["items"].as_array().cloned())
        .unwrap_or_default()
        .into_iter()
        .filter(|item| item["id"].is_u64() && item["text"].is_string() && item["done"].is_boolean())
        .collect()
}

/// Make one change: {"add": text}, {"addMany": [text]}, {"toggle": id},
/// {"remove": id} or {"clearDone": true}.
pub fn apply(items: &mut Vec<Value>, change: &Value) -> Result<(), &'static str> {
    if let Some(many) = change["addMany"].as_array() {
        if many.is_empty() || many.len() > 20 {
            return Err("Choose between 1 and 20 items.");
        }
        // All of them or none of them
        let mut updated = items.clone();
        for text in many {
            apply(&mut updated, &json!({ "add": text }))?;
        }
        *items = updated;
    } else if let Some(text) = change["add"].as_str() {
        // One line, without control characters
        let text: String = text.split_whitespace().collect::<Vec<_>>().join(" ").chars().filter(|c| !c.is_control()).collect();
        if text.is_empty() {
            return Err("Type something to add.");
        }
        if text.chars().count() > MAX_TEXT_CHARS {
            return Err("That item is too long.");
        }
        if items.len() >= MAX_ITEMS {
            return Err("The list is full. Clear completed items first.");
        }
        let id = items.iter().filter_map(|item| item["id"].as_u64()).max().unwrap_or(0) + 1;
        items.push(json!({ "id": id, "text": text, "done": false }));
    } else if let Some(id) = change["toggle"].as_u64() {
        let item = items.iter_mut().find(|item| item["id"].as_u64() == Some(id)).ok_or("That item no longer exists.")?;
        let done = item["done"].as_bool() == Some(true);
        item["done"] = json!(!done);
    } else if let Some(id) = change["remove"].as_u64() {
        items.retain(|item| item["id"].as_u64() != Some(id));
    } else if change["clearDone"].as_bool() == Some(true) {
        items.retain(|item| item["done"].as_bool() != Some(true));
    } else {
        return Err("Unknown change.");
    }
    Ok(())
}

/// After a change, note when an item was ticked, for the weekly review.
pub fn stamp(items: &mut [Value], change: &Value, now: i64) {
    let Some(id) = change["toggle"].as_u64() else { return };
    if let Some(item) = items.iter_mut().find(|item| item["id"].as_u64() == Some(id)) {
        if item["done"].as_bool() == Some(true) {
            item["doneAt"] = json!(now);
        } else if let Some(fields) = item.as_object_mut() {
            fields.remove("doneAt");
        }
    }
}

/// What the widget shows: open items first, each group in the order added.
pub fn view(items: &[Value]) -> Value {
    let done = |item: &&Value| item["done"].as_bool() == Some(true);
    let open: Vec<&Value> = items.iter().filter(|item| !done(item)).collect();
    let count = open.len();
    let ordered: Vec<&Value> = open.into_iter().chain(items.iter().filter(done)).collect();
    json!({ "items": ordered, "open": count })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn add_toggle_and_clear() {
        let mut items = Vec::new();
        apply(&mut items, &json!({"add": "  buy \n milk "})).unwrap();
        apply(&mut items, &json!({"add": "call"})).unwrap();
        assert_eq!(items[0]["text"], "buy milk");
        apply(&mut items, &json!({"toggle": 1})).unwrap();
        let shown = view(&items);
        assert_eq!(shown["open"], 1);
        assert_eq!(shown["items"][0]["text"], "call");
        apply(&mut items, &json!({"clearDone": true})).unwrap();
        assert_eq!(items.len(), 1);
        apply(&mut items, &json!({"remove": 2})).unwrap();
        assert!(items.is_empty());
    }

    #[test]
    fn notes_when_an_item_was_ticked() {
        let mut items = Vec::new();
        apply(&mut items, &json!({"add": "a"})).unwrap();
        let toggle = json!({"toggle": 1});
        apply(&mut items, &toggle).unwrap();
        stamp(&mut items, &toggle, 100);
        assert_eq!(items[0]["doneAt"], 100);
        apply(&mut items, &toggle).unwrap();
        stamp(&mut items, &toggle, 200);
        assert!(items[0].get("doneAt").is_none());
    }

    #[test]
    fn adds_several_or_none() {
        let mut items = Vec::new();
        apply(&mut items, &json!({"addMany": ["a", "b"]})).unwrap();
        assert_eq!(items.len(), 2);
        assert!(apply(&mut items, &json!({"addMany": ["c", "  "]})).is_err());
        assert_eq!(items.len(), 2);
    }

    #[test]
    fn rejects_empty_and_unknown() {
        let mut items = Vec::new();
        assert!(apply(&mut items, &json!({"add": "   "})).is_err());
        assert!(apply(&mut items, &json!({"toggle": 9})).is_err());
        assert!(apply(&mut items, &json!({})).is_err());
    }

    #[test]
    fn damaged_file_gives_an_empty_list() {
        assert!(parse("not json").is_empty());
        assert_eq!(parse(r#"{"items":[{"id":1,"text":"a","done":false},{"id":"x"}]}"#).len(), 1);
    }
}

//! The conversation in the AI Chat popup: memory, one-tap actions and task lists.

use serde_json::{json, Value};

/// Answered questions sent along with a follow-up.
const CONTEXT_TURNS: usize = 6;
/// Exchanges shown again when the popup is reopened.
const KEPT_TURNS: usize = 12;
const MAX_TASKS: usize = 20;
const MAX_TASK_CHARS: usize = 200;

struct Turn {
    asked: String,
    reply: String,
    /// False when no reply came: shown, but not sent with follow-ups
    answered: bool,
}

/// The conversation since "New chat". It stays while the popup is closed and
/// ends when the helper stops. Page images are never kept here.
#[derive(Default)]
pub struct History {
    /// Changes whenever the chat is cleared, so a late reply is not remembered
    pub epoch: u64,
    turns: Vec<Turn>,
}

impl History {
    pub fn clear(&mut self) {
        self.epoch += 1;
        self.turns.clear();
    }

    pub fn remember(&mut self, epoch: u64, question: &str, reply: &str) {
        self.add(epoch, question, reply, true);
    }

    /// Keep a question that got no reply, with the reason, so it can be shown.
    pub fn failed(&mut self, epoch: u64, question: &str, problem: &str) {
        self.add(epoch, question, problem, false);
    }

    fn add(&mut self, epoch: u64, asked: &str, reply: &str, answered: bool) {
        if epoch != self.epoch {
            return;
        }
        self.turns.push(Turn { asked: asked.to_string(), reply: reply.to_string(), answered });
        let extra = self.turns.len().saturating_sub(KEPT_TURNS);
        self.turns.drain(..extra);
    }

    /// The conversation as the popup shows it.
    pub fn shown(&self) -> Vec<Value> {
        self.turns
            .iter()
            .map(|turn| json!({ "asked": turn.asked, "reply": turn.reply, "answered": turn.answered }))
            .collect()
    }

    /// The latest answered exchanges followed by the new message.
    pub fn contents(&self, new_parts: Vec<Value>) -> Vec<Value> {
        let mut recent: Vec<&Turn> = self.turns.iter().rev().filter(|turn| turn.answered).take(CONTEXT_TURNS).collect();
        recent.reverse();
        let mut contents = Vec::with_capacity(recent.len() * 2 + 1);
        for turn in recent {
            contents.push(json!({ "role": "user", "parts": [{ "text": turn.asked }] }));
            contents.push(json!({ "role": "model", "parts": [{ "text": turn.reply }] }));
        }
        contents.push(json!({ "role": "user", "parts": new_parts }));
        contents
    }
}

pub struct Action {
    /// Shown in the conversation and remembered for follow-ups
    pub label: String,
    /// Sent to the model
    pub prompt: String,
    /// The reply must be a JSON list of strings
    pub wants_list: bool,
}

/// The one-tap buttons. All of them work on the page.
pub fn action(name: &str, language: &str) -> Option<Action> {
    let (label, prompt, wants_list) = match name {
        "summarize" => (
            "Summarize this page".to_string(),
            format!("Summarise what is written on this page in a few short lines, each starting with a hyphen. Write in {language}."),
            false,
        ),
        "translate" => (
            format!("Translate this page into {language}"),
            format!("Translate the handwritten and typed text on this page into {language}. Keep the line breaks. Give only the translation, however long it is."),
            false,
        ),
        "transcribe" => (
            "Transcribe this page".to_string(),
            "Transcribe the handwritten and typed text on this page exactly, keeping its language and line breaks. Mark any word you cannot read with [?]. Give only the transcription, however long it is.".to_string(),
            false,
        ),
        "tasks" => (
            "Find the tasks on this page".to_string(),
            "List the tasks, action items and follow-ups written on this page, each as one short instruction of at most 100 characters, in the language of the page. Do not invent any. Return an empty list if there are none.".to_string(),
            true,
        ),
        _ => return None,
    };
    Some(Action { label, prompt, wants_list })
}

/// The tasks in a model reply that should be a JSON list of strings.
pub fn tasks_from(reply: &str) -> Option<Vec<String>> {
    let start = reply.find('[')?;
    let end = reply.rfind(']')?;
    let list: Vec<Value> = serde_json::from_str(reply.get(start..=end)?).ok()?;
    Some(
        list.iter()
            .filter_map(Value::as_str)
            .map(|task| task.split_whitespace().collect::<Vec<_>>().join(" ").chars().take(MAX_TASK_CHARS).collect::<String>())
            .filter(|task| !task.is_empty())
            .take(MAX_TASKS)
            .collect(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn remembers_pairs_and_forgets_the_oldest() {
        let mut history = History::default();
        for i in 0..10 {
            history.remember(0, &format!("q{i}"), "r");
        }
        let contents = history.contents(vec![json!({"text": "new"})]);
        assert_eq!(contents.len(), CONTEXT_TURNS * 2 + 1);
        assert_eq!(contents[0]["parts"][0]["text"], "q4");
        assert_eq!(contents[0]["role"], "user");
        assert_eq!(history.shown().len(), 10);
        for i in 10..20 {
            history.remember(0, &format!("q{i}"), "r");
        }
        assert_eq!(history.shown().len(), KEPT_TURNS);
        assert_eq!(history.shown()[0]["asked"], "q8");
    }

    #[test]
    fn failed_questions_are_shown_but_not_sent_again() {
        let mut history = History::default();
        history.remember(0, "first", "answer");
        history.failed(0, "second", "No network.");
        assert_eq!(history.shown()[1]["reply"], "No network.");
        assert_eq!((&history.shown()[0]["answered"], &history.shown()[1]["answered"]), (&json!(true), &json!(false)));
        let contents = history.contents(vec![json!({"text": "new"})]);
        assert_eq!(contents.len(), 3);
        assert_eq!(contents[1]["parts"][0]["text"], "answer");
    }

    #[test]
    fn late_replies_are_dropped_after_clearing() {
        let mut history = History::default();
        let epoch = history.epoch;
        history.clear();
        history.remember(epoch, "old", "reply");
        assert_eq!(history.contents(Vec::new()).len(), 1);
    }

    #[test]
    fn reads_task_lists() {
        assert_eq!(tasks_from("```json\n[\"Call  Ola\", \"\", 3]\n```").unwrap(), vec!["Call Ola"]);
        assert!(tasks_from("[]").unwrap().is_empty());
        assert!(tasks_from("no list").is_none());
    }

    #[test]
    fn knows_its_actions() {
        assert!(action("translate", "Norwegian").unwrap().prompt.contains("Norwegian"));
        assert!(action("tasks", "English").unwrap().wants_list);
        assert!(action("erase", "English").is_none());
    }
}

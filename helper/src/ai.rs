//! The AI services the helper can talk to: what to send each one and how to
//! read its answer. Keys are never logged.

use serde_json::{json, Value};

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Api {
    Google,
    OpenAi,
    OpenRouter,
}

pub struct Provider {
    /// The name used in settings
    pub id: &'static str,
    /// The name shown to people
    pub name: &'static str,
    pub api: Api,
    /// The line in the key file
    pub key_name: &'static str,
    /// The models offered; the first is the default
    pub models: &'static [&'static str],
    /// What a person should know before using it, shown in Settings
    pub note: &'static str,
}

pub const PROVIDERS: [Provider; 3] = [
    Provider {
        id: "google",
        name: "Google",
        api: Api::Google,
        key_name: "GOOGLE_API_KEY=",
        // Models with a free tier only
        models: &["gemini-3.5-flash-lite", "gemini-3.8-flash", "gemini-3.6-flash", "gemini-3.1-flash-lite"],
        note: "These models have a free tier. In the EEA, Switzerland and the UK, Google requires a project with billing.",
    },
    Provider {
        id: "openai",
        name: "OpenAI",
        api: Api::OpenAi,
        key_name: "OPENAI_API_KEY=",
        models: &["gpt-6-luna", "gpt-6.1-terra", "gpt-6.2-sol"],
        note: "Paid: every question is charged to your OpenAI account.",
    },
    Provider {
        id: "openrouter",
        name: "OpenRouter",
        api: Api::OpenRouter,
        key_name: "OPENROUTER_API_KEY=",
        // Picks one of the free models for each request
        models: &["openrouter/free"],
        note: "Free models may log what you send and train on it, and have daily limits.",
    },
];

/// The provider with this id.
pub fn provider(id: &str) -> Option<&'static Provider> {
    PROVIDERS.iter().find(|p| p.id == id)
}

/// Whether a model may be chosen. OpenRouter has hundreds, named "maker/model".
pub fn model_allowed(provider: &Provider, model: &str) -> bool {
    if provider.models.contains(&model) {
        return true;
    }
    provider.api == Api::OpenRouter
        && (3..=100).contains(&model.len())
        && model.matches('/').count() == 1
        && !model.starts_with('/')
        && !model.ends_with('/')
        && model.bytes().all(|b| b.is_ascii_alphanumeric() || b"/._-:".contains(&b))
}

/// One question with what goes along with it.
pub struct Question {
    pub system: String,
    /// Earlier questions and replies, oldest first
    pub earlier: Vec<(String, String)>,
    pub prompt: String,
    /// A PNG, base64 encoded
    pub image: Option<String>,
    /// The reply must be a list of strings in JSON
    pub wants_list: bool,
}

const LIST_NOTE: &str = "Reply with only a JSON array of strings, nothing else.";

pub fn url(provider: &Provider, model: &str) -> String {
    match provider.api {
        Api::Google => format!("https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"),
        Api::OpenAi => "https://api.openai.com/v1/responses".to_string(),
        Api::OpenRouter => "https://openrouter.ai/api/v1/chat/completions".to_string(),
    }
}

/// The header that carries the key.
pub fn key_header(provider: &Provider, key: &str) -> (&'static str, String) {
    match provider.api {
        Api::Google => ("x-goog-api-key", key.to_string()),
        Api::OpenAi | Api::OpenRouter => ("authorization", format!("Bearer {key}")),
    }
}

pub fn body(provider: &Provider, model: &str, question: &Question) -> Value {
    match provider.api {
        Api::Google => google_body(question),
        Api::OpenAi => openai_body(model, question),
        Api::OpenRouter => openrouter_body(model, question),
    }
}

fn google_body(question: &Question) -> Value {
    let mut contents = Vec::new();
    for (asked, reply) in &question.earlier {
        contents.push(json!({ "role": "user", "parts": [{ "text": asked }] }));
        contents.push(json!({ "role": "model", "parts": [{ "text": reply }] }));
    }
    let mut parts = vec![json!({ "text": question.prompt })];
    if let Some(image) = &question.image {
        parts.push(json!({ "inline_data": { "mime_type": "image/png", "data": image } }));
    }
    contents.push(json!({ "role": "user", "parts": parts }));
    let mut body = json!({
        "system_instruction": { "parts": [{ "text": question.system }] },
        "contents": contents
    });
    if question.wants_list {
        body["generationConfig"] = json!({
            "responseMimeType": "application/json",
            "responseSchema": { "type": "ARRAY", "items": { "type": "STRING" } }
        });
    }
    body
}

/// Earlier exchanges in the form OpenAI and OpenRouter share.
fn earlier_messages(question: &Question) -> impl Iterator<Item = Value> + '_ {
    question.earlier.iter().flat_map(|(asked, reply)| {
        [json!({ "role": "user", "content": asked }), json!({ "role": "assistant", "content": reply })]
    })
}

fn prompt_text(question: &Question) -> String {
    if question.wants_list {
        format!("{}\n{LIST_NOTE}", question.prompt)
    } else {
        question.prompt.clone()
    }
}

fn data_url(image: &str) -> String {
    format!("data:image/png;base64,{image}")
}

fn openai_body(model: &str, question: &Question) -> Value {
    let mut content = vec![json!({ "type": "input_text", "text": prompt_text(question) })];
    if let Some(image) = &question.image {
        content.push(json!({ "type": "input_image", "image_url": data_url(image) }));
    }
    let mut input: Vec<Value> = earlier_messages(question).collect();
    input.push(json!({ "role": "user", "content": content }));
    json!({
        "model": model,
        "instructions": question.system,
        "input": input,
        // Ask OpenAI not to keep the exchange for later retrieval
        "store": false,
        // Short answers on a small screen need little deliberation
        "reasoning": { "effort": "low" }
    })
}

fn openrouter_body(model: &str, question: &Question) -> Value {
    let mut content = vec![json!({ "type": "text", "text": prompt_text(question) })];
    if let Some(image) = &question.image {
        content.push(json!({ "type": "image_url", "image_url": { "url": data_url(image) } }));
    }
    let mut messages = vec![json!({ "role": "system", "content": question.system })];
    messages.extend(earlier_messages(question));
    messages.push(json!({ "role": "user", "content": content }));
    json!({ "model": model, "messages": messages })
}

/// The visible text of the answer, leaving out any reasoning.
pub fn reply_text(provider: &Provider, response: &Value) -> Option<String> {
    let text: String = match provider.api {
        Api::Google => response["candidates"][0]["content"]["parts"]
            .as_array()?
            .iter()
            .filter(|part| part["thought"].as_bool() != Some(true))
            .filter_map(|part| part["text"].as_str())
            .collect(),
        Api::OpenAi => response["output"]
            .as_array()?
            .iter()
            .filter(|item| item["type"] == "message")
            .filter_map(|item| item["content"].as_array())
            .flatten()
            .filter(|part| part["type"] == "output_text")
            .filter_map(|part| part["text"].as_str())
            .collect(),
        Api::OpenRouter => response["choices"][0]["message"]["content"].as_str()?.to_string(),
    };
    let text = text.trim();
    (!text.is_empty()).then(|| text.to_string())
}

/// What to tell the person about an HTTP error, and whether another try may help.
pub fn problem(provider: &Provider, status: u16) -> (String, bool) {
    let name = provider.name;
    match status {
        401 | 403 => (format!("{name} rejected the request (HTTP {status}). Check the API key in Settings > AI Chat."), false),
        400 if provider.api == Api::Google => {
            (format!("{name} rejected the request (HTTP {status}). Check the API key in Settings > AI Chat."), false)
        }
        400 => (format!("{name} rejected the request (HTTP {status}). Try another model in Settings > AI Chat."), false),
        402 => (format!("Your {name} account has no credit for this model."), false),
        404 if provider.api == Api::OpenRouter => (
            "No model is open to you. Check the privacy settings of your OpenRouter account, or the model name.".to_string(),
            true,
        ),
        429 if provider.api == Api::OpenAi => {
            (format!("{name} reports a rate or spending limit. Check your account, or try later."), true)
        }
        429 => ("The free limit has been reached. Try again later.".to_string(), true),
        500 | 502 | 503 | 504 | 529 => (format!("{name}'s models are busy. Try again shortly."), true),
        _ => (format!("{name} returned HTTP {status}."), true),
    }
}

/// The models to try, in order. Only free ones are ever swapped in for the
/// chosen model, so a failure never leads to a charge.
pub fn attempts(provider: &'static Provider, chosen: &str) -> Vec<String> {
    match provider.api {
        Api::Google => std::iter::once(chosen)
            .chain(provider.models.iter().copied().filter(|&m| m != chosen))
            .take(3)
            .map(str::to_string)
            .collect(),
        // The free router picks another model each time
        Api::OpenRouter if chosen == "openrouter/free" => vec![chosen.to_string(); 3],
        Api::OpenAi | Api::OpenRouter => vec![chosen.to_string()],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn question() -> Question {
        Question {
            system: "rules".into(),
            earlier: vec![("first".into(), "answer".into())],
            prompt: "now".into(),
            image: Some("QUJD".into()),
            wants_list: false,
        }
    }

    fn get(id: &str) -> &'static Provider {
        provider(id).unwrap()
    }

    #[test]
    fn google_gets_history_image_and_key_header() {
        let body = body(get("google"), "gemini-3.8-flash", &question());
        assert_eq!(body["contents"].as_array().unwrap().len(), 3);
        assert_eq!(body["contents"][1]["role"], "model");
        assert_eq!(body["contents"][2]["parts"][1]["inline_data"]["data"], "QUJD");
        assert!(body.get("generationConfig").is_none());
        assert_eq!(key_header(get("google"), "k"), ("x-goog-api-key", "k".to_string()));
        assert!(url(get("google"), "m").ends_with("/models/m:generateContent"));
    }

    #[test]
    fn openai_gets_a_response_request_that_is_not_stored() {
        let body = body(get("openai"), "gpt-6-luna", &question());
        assert_eq!(body["model"], "gpt-6-luna");
        assert_eq!(body["store"], false);
        assert_eq!(body["instructions"], "rules");
        assert_eq!(body["input"][1], json!({ "role": "assistant", "content": "answer" }));
        assert_eq!(body["input"][2]["content"][0]["type"], "input_text");
        assert_eq!(body["input"][2]["content"][1]["image_url"], "data:image/png;base64,QUJD");
        assert_eq!(key_header(get("openai"), "k"), ("authorization", "Bearer k".to_string()));
    }

    #[test]
    fn openrouter_gets_chat_messages() {
        let mut asked = question();
        asked.wants_list = true;
        let body = body(get("openrouter"), "openrouter/free", &asked);
        assert_eq!(body["messages"][0], json!({ "role": "system", "content": "rules" }));
        assert_eq!(body["messages"][3]["content"][1]["image_url"]["url"], "data:image/png;base64,QUJD");
        assert!(body["messages"][3]["content"][0]["text"].as_str().unwrap().contains("JSON array"));
    }

    #[test]
    fn replies_are_read_without_reasoning() {
        let google = json!({"candidates": [{"content": {"parts": [
            {"text": "hidden", "thought": true}, {"text": "168"}, {"text": " exactly "}]}}]});
        assert_eq!(reply_text(get("google"), &google).unwrap(), "168 exactly");
        let openai = json!({"output": [
            {"type": "reasoning", "summary": [{"type": "summary_text", "text": "hidden"}]},
            {"type": "message", "content": [{"type": "output_text", "text": " Hello "}]}]});
        assert_eq!(reply_text(get("openai"), &openai).unwrap(), "Hello");
        let router = json!({"choices": [{"message": {"content": "Hi", "reasoning": "hidden"}}]});
        assert_eq!(reply_text(get("openrouter"), &router).unwrap(), "Hi");
        for p in &PROVIDERS {
            assert!(reply_text(p, &json!({"error": {"message": "no"}})).is_none());
        }
    }

    #[test]
    fn a_paid_model_is_never_swapped_or_repeated() {
        assert_eq!(attempts(get("openai"), "gpt-6-luna"), ["gpt-6-luna"]);
        assert_eq!(attempts(get("openrouter"), "maker/paid"), ["maker/paid"]);
        assert_eq!(attempts(get("openrouter"), "openrouter/free").len(), 3);
        let google = attempts(get("google"), "gemini-3.6-flash");
        assert_eq!(google[0], "gemini-3.6-flash");
        assert_eq!(google.len(), 3);
    }

    #[test]
    fn only_sensible_models_are_allowed() {
        assert!(model_allowed(get("openrouter"), "meta-llama/llama-4:free"));
        assert!(!model_allowed(get("openrouter"), "a b/c"));
        assert!(!model_allowed(get("openrouter"), "../x/y"));
        assert!(!model_allowed(get("openai"), "something-else"));
        assert!(model_allowed(get("openai"), "gpt-6-luna"));
    }

    #[test]
    fn problems_name_the_service_and_say_whether_to_retry() {
        assert!(!problem(get("openai"), 401).1);
        assert!(problem(get("openai"), 429).0.contains("spending"));
        assert!(problem(get("openrouter"), 402).0.contains("OpenRouter"));
        assert!(problem(get("google"), 503).1);
    }
}

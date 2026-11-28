//! The daily dashboard shown while the tablet sleeps, drawn as a PNG.

use resvg::{tiny_skia, usvg};
use std::sync::{Arc, OnceLock};

const WIDTH: u32 = 1404;
const HEIGHT: u32 = 1872;
const MARGIN: u32 = 100;

pub struct Weather {
    pub city: String,
    pub temperature: i64,
    pub text: String,
    pub high: i64,
    pub low: i64,
}

pub struct Dashboard {
    pub weekday: String,
    pub date: String,
    pub week: u32,
    pub weather: Option<Weather>,
    /// None when no calendar is set up; otherwise (when, title)
    pub events: Option<Vec<(String, String)>>,
    pub todos: Vec<String>,
    pub updated: String,
}

fn escape(text: &str) -> String {
    text.chars()
        .filter(|c| !c.is_control())
        .map(|c| match c {
            '&' => "&amp;".to_string(),
            '<' => "&lt;".to_string(),
            '>' => "&gt;".to_string(),
            '"' => "&quot;".to_string(),
            other => other.to_string(),
        })
        .collect()
}

/// Shorten to roughly what fits on one line.
fn fit(text: &str, characters: usize) -> String {
    if text.chars().count() <= characters {
        text.to_string()
    } else {
        format!("{}...", text.chars().take(characters.saturating_sub(3)).collect::<String>().trim_end())
    }
}

fn svg(d: &Dashboard) -> String {
    let mut s = format!(
        r##"<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{HEIGHT}"><rect width="100%" height="100%" fill="#ffffff"/><g font-family="Noto Sans" fill="#000000">"##
    );
    let mut text = |x: u32, y: u32, size: u32, weight: &str, anchor: &str, content: &str| {
        s.push_str(&format!(
            r#"<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" text-anchor="{anchor}">{}</text>"#,
            escape(content)
        ));
    };
    let right = WIDTH - MARGIN;
    let mut rules = Vec::new();
    let mut boxes = Vec::new();

    text(MARGIN, 200, 104, "bold", "start", &d.weekday);
    text(MARGIN, 290, 64, "normal", "start", &d.date);
    text(right, 290, 44, "normal", "end", &format!("Week {}", d.week));
    rules.push(340);
    let mut y = 340;

    if let Some(w) = &d.weather {
        text(MARGIN, y + 150, 130, "normal", "start", &format!("{}\u{b0}", w.temperature));
        text(MARGIN + 340, y + 85, 52, "bold", "start", &fit(&w.text, 28));
        text(MARGIN + 340, y + 150, 40, "normal", "start", &format!("{}   High {}\u{b0}  Low {}\u{b0}", fit(&w.city, 24), w.high, w.low));
        y += 210;
        rules.push(y);
    }

    if let Some(events) = &d.events {
        y += 90;
        text(MARGIN, y, 52, "bold", "start", "Coming up");
        if events.is_empty() {
            y += 70;
            text(MARGIN, y, 40, "normal", "start", "No appointments in the next days.");
        }
        for (when, title) in events.iter().take(6) {
            y += 70;
            text(MARGIN, y, 38, "bold", "start", when);
            text(MARGIN + 420, y, 40, "normal", "start", &fit(title, 36));
        }
        y += 50;
        rules.push(y);
    }

    y += 90;
    let heading = if d.todos.is_empty() { "To do".to_string() } else { format!("To do ({})", d.todos.len()) };
    text(MARGIN, y, 52, "bold", "start", &heading);
    if d.todos.is_empty() {
        y += 70;
        text(MARGIN, y, 40, "normal", "start", "Nothing to do.");
    }
    // As many items as fit above the footer
    let room = ((HEIGHT - 170).saturating_sub(y) / 72) as usize;
    let shown = if d.todos.len() > room { room.saturating_sub(1) } else { d.todos.len() };
    for item in d.todos.iter().take(shown) {
        y += 72;
        boxes.push(y - 34);
        text(MARGIN + 70, y, 40, "normal", "start", &fit(item, 52));
    }
    if d.todos.len() > shown {
        y += 72;
        text(MARGIN + 70, y, 36, "normal", "start", &format!("and {} more", d.todos.len() - shown));
    }

    text(MARGIN, HEIGHT - 70, 30, "normal", "start", &format!("Sleeping. Updated {}.", d.updated));
    text(right, HEIGHT - 70, 22, "normal", "end", "Weather: Open-Meteo.com");

    for y in rules {
        s.push_str(&format!(r##"<rect x="{MARGIN}" y="{y}" width="{}" height="3" fill="#000000"/>"##, WIDTH - 2 * MARGIN));
    }
    for y in boxes {
        s.push_str(&format!(r##"<rect x="{MARGIN}" y="{y}" width="38" height="38" rx="6" fill="none" stroke="#000000" stroke-width="3"/>"##));
    }
    s.push_str("</g></svg>");
    s
}

fn fonts() -> Arc<usvg::fontdb::Database> {
    static FONTS: OnceLock<Arc<usvg::fontdb::Database>> = OnceLock::new();
    FONTS
        .get_or_init(|| {
            let mut db = usvg::fontdb::Database::new();
            db.load_fonts_dir("/usr/share/fonts");
            db.set_sans_serif_family("Noto Sans");
            Arc::new(db)
        })
        .clone()
}

pub fn render(dashboard: &Dashboard) -> Result<Vec<u8>, String> {
    let options = usvg::Options { fontdb: fonts(), font_family: "Noto Sans".into(), ..usvg::Options::default() };
    let tree = usvg::Tree::from_str(&svg(dashboard), &options).map_err(|e| format!("drawing: {e}"))?;
    let mut pixmap = tiny_skia::Pixmap::new(WIDTH, HEIGHT).ok_or("no memory for the image")?;
    resvg::render(&tree, tiny_skia::Transform::identity(), &mut pixmap.as_mut());
    pixmap.encode_png().map_err(|e| format!("encoding: {e}"))
}

/// Made-up content, used to check the drawing without showing anything private.
pub fn sample() -> Dashboard {
    Dashboard {
        weekday: "Thursday".into(),
        date: "26 November 2026".into(),
        week: 48,
        weather: Some(Weather { city: "Sampletown, NO".into(), temperature: -3, text: "Partly cloudy".into(), high: 1, low: -6 }),
        events: Some(vec![
            ("Today 14:00".into(), "Sample meeting <with> & symbols".into()),
            ("Tomorrow 09:00".into(), "A very long sample appointment title that has to be shortened".into()),
            ("Mon 30 Nov".into(), "\u{645}\u{648}\u{639}\u{62f} \u{62a}\u{62c}\u{631}\u{64a}\u{628}\u{64a} - Norsk: \u{e6}\u{f8}\u{e5}".into()),
        ]),
        todos: vec!["Sample task one".into(), "Sample task two".into(), "\u{645}\u{647}\u{645}\u{629} \u{62a}\u{62c}\u{631}\u{64a}\u{628}\u{64a}\u{629}".into()],
        updated: "13:05".into(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn drawing_escapes_text() {
        let drawn = svg(&sample());
        assert!(drawn.contains("&lt;with&gt; &amp; symbols"));
        assert!(!drawn.contains("<with>"));
    }

    #[test]
    fn long_text_is_shortened() {
        assert_eq!(fit("abcdefghij", 8), "abcde...");
        assert_eq!(fit("abc", 8), "abc");
    }

    #[test]
    fn renders_a_png() {
        let png = render(&sample()).unwrap();
        assert_eq!(&png[1..4], b"PNG");
    }
}

//! Read-only calendars from private iCalendar (.ics) links, such as those
//! offered by Google Calendar and Outlook. The links are secrets: never logged.

use chrono::{DateTime, Duration, NaiveDate, NaiveDateTime, TimeZone, Utc};
use chrono_tz::Tz;
use std::collections::HashSet;

const MAX_BYTES: usize = 8 * 1024 * 1024;
const MAX_URL: usize = 800;
const MAX_TEXT: usize = 120;
/// Upper limit of repeats expanded for one event
const MAX_REPEATS: u16 = 800;

#[derive(Clone, Debug)]
pub struct Event {
    /// In the user's time zone
    pub start: DateTime<Tz>,
    pub end: DateTime<Tz>,
    pub all_day: bool,
    pub title: String,
    pub location: String,
}

#[derive(Clone, Copy)]
enum Stamp {
    Date(NaiveDate),
    Time(NaiveDateTime, Tz),
}

impl Stamp {
    fn instant(self, local: Tz) -> DateTime<Tz> {
        let (naive, zone) = match self {
            Stamp::Date(date) => (date.and_hms_opt(0, 0, 0).unwrap_or_default(), local),
            Stamp::Time(naive, zone) => (naive, zone),
        };
        // A time skipped by summer time is moved on by the hour that is missing
        zone.from_local_datetime(&naive)
            .earliest()
            .or_else(|| zone.from_local_datetime(&(naive + Duration::hours(1))).earliest())
            .unwrap_or_else(|| zone.from_utc_datetime(&naive))
            .with_timezone(&local)
    }
}

#[derive(Default)]
struct Raw {
    uid: String,
    title: String,
    location: String,
    start: Option<Stamp>,
    end: Option<Stamp>,
    duration: Option<Duration>,
    rule: Option<String>,
    skipped: Vec<Stamp>,
    replaces: Option<Stamp>,
    cancelled: bool,
}

/// Accept https and webcal links only.
pub fn normalise_url(url: &str) -> Option<String> {
    let url = url.trim();
    let url = match url.strip_prefix("webcal://") {
        Some(rest) => format!("https://{rest}"),
        None => url.to_string(),
    };
    let host = url.strip_prefix("https://")?.split('/').next()?;
    let ok = url.len() <= MAX_URL && host.contains('.') && !url.chars().any(|c| c.is_whitespace() || c.is_control() || c == '"');
    ok.then_some(url)
}

/// The part of a link that is safe to show: the host, without any user name,
/// password, path or query.
pub fn host_of(url: &str) -> &str {
    let authority = url.trim_start_matches("https://").split(['/', '?', '#']).next().unwrap_or_default();
    match authority.rsplit('@').next() {
        Some(host) if !host.is_empty() => host,
        _ => "calendar",
    }
}

pub async fn download(client: &reqwest::Client, url: &str) -> Result<String, String> {
    // Errors from the HTTP library can contain the link, so they are not passed on
    let mut response = client.get(url).send().await.map_err(|_| "Couldn't reach the calendar. Check Wi-Fi and the link.")?;
    if !response.status().is_success() {
        return Err(format!("The calendar link returned HTTP {}.", response.status().as_u16()));
    }
    let mut data = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(|_| "The calendar download was interrupted.")? {
        if data.len() + chunk.len() > MAX_BYTES {
            return Err("That calendar is too large.".into());
        }
        data.extend_from_slice(&chunk);
    }
    let text = String::from_utf8_lossy(&data).into_owned();
    if !text.contains("BEGIN:VCALENDAR") {
        return Err("That link isn't an iCalendar (.ics) feed.".into());
    }
    Ok(text)
}

/// Lines that start with a space or tab continue the one before.
fn unfold(text: &str) -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    for line in text.lines() {
        match (line.strip_prefix([' ', '\t']), lines.last_mut()) {
            (Some(rest), Some(last)) => last.push_str(rest),
            _ => lines.push(line.to_string()),
        }
    }
    lines
}

/// Split "NAME;PARAM=x:value" without being misled by colons inside quotes.
fn property(line: &str) -> Option<(String, Vec<(String, String)>, &str)> {
    let mut quoted = false;
    let colon = line.char_indices().find_map(|(i, c)| {
        if c == '"' {
            quoted = !quoted;
        }
        (c == ':' && !quoted).then_some(i)
    })?;
    let mut head = line[..colon].split(';');
    let name = head.next()?.to_ascii_uppercase();
    let params = head
        .filter_map(|p| p.split_once('='))
        .map(|(k, v)| (k.to_ascii_uppercase(), v.trim_matches('"').to_string()))
        .collect();
    Some((name, params, &line[colon + 1..]))
}

fn unescape(value: &str) -> String {
    let mut out = String::new();
    let mut chars = value.chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.next() {
                Some('n' | 'N') => out.push(' '),
                Some(other) => out.push(other),
                None => break,
            }
        } else if !c.is_control() {
            out.push(c);
        }
    }
    out.trim().chars().take(MAX_TEXT).collect()
}

/// Outlook names time zones the Windows way.
fn windows_zone(name: &str) -> Option<Tz> {
    use chrono_tz as z;
    Some(match name {
        "UTC" | "Coordinated Universal Time" => z::UTC,
        "GMT Standard Time" => z::Europe::London,
        "Greenwich Standard Time" => z::Atlantic::Reykjavik,
        "W. Europe Standard Time" => z::Europe::Oslo,
        "Central Europe Standard Time" => z::Europe::Budapest,
        "Central European Standard Time" => z::Europe::Warsaw,
        "Romance Standard Time" => z::Europe::Paris,
        "FLE Standard Time" => z::Europe::Helsinki,
        "GTB Standard Time" => z::Europe::Athens,
        "E. Europe Standard Time" => z::Europe::Chisinau,
        "Russian Standard Time" => z::Europe::Moscow,
        "Turkey Standard Time" => z::Europe::Istanbul,
        "Egypt Standard Time" => z::Africa::Cairo,
        "South Africa Standard Time" => z::Africa::Johannesburg,
        "Israel Standard Time" => z::Asia::Jerusalem,
        "Jordan Standard Time" => z::Asia::Amman,
        "Arab Standard Time" => z::Asia::Riyadh,
        "Arabian Standard Time" => z::Asia::Dubai,
        "Arabic Standard Time" => z::Asia::Baghdad,
        "Pakistan Standard Time" => z::Asia::Karachi,
        "India Standard Time" => z::Asia::Kolkata,
        "SE Asia Standard Time" => z::Asia::Bangkok,
        "China Standard Time" => z::Asia::Shanghai,
        "Singapore Standard Time" => z::Asia::Singapore,
        "Tokyo Standard Time" => z::Asia::Tokyo,
        "AUS Eastern Standard Time" => z::Australia::Sydney,
        "New Zealand Standard Time" => z::Pacific::Auckland,
        "Eastern Standard Time" => z::America::New_York,
        "Central Standard Time" => z::America::Chicago,
        "Mountain Standard Time" => z::America::Denver,
        "Pacific Standard Time" => z::America::Los_Angeles,
        "Atlantic Standard Time" => z::America::Halifax,
        "E. South America Standard Time" => z::America::Sao_Paulo,
        _ => return None,
    })
}

fn zone_named(name: &str) -> Option<Tz> {
    if let Ok(zone) = name.parse() {
        return Some(zone);
    }
    // Some programs prefix a path, for example "/example.org/Europe/Oslo"
    let parts: Vec<&str> = name.split('/').collect();
    (2..=3)
        .filter(|&n| parts.len() > n)
        .find_map(|n| parts[parts.len() - n..].join("/").parse().ok())
        .or_else(|| windows_zone(name))
}

fn stamp(value: &str, params: &[(String, String)], local: Tz) -> Option<Stamp> {
    let value = value.trim();
    if value.len() == 8 {
        return NaiveDate::parse_from_str(value, "%Y%m%d").ok().map(Stamp::Date);
    }
    let (value, utc) = match value.strip_suffix('Z') {
        Some(v) => (v, true),
        None => (value, false),
    };
    let naive = NaiveDateTime::parse_from_str(value, "%Y%m%dT%H%M%S").ok()?;
    let zone = if utc {
        chrono_tz::UTC
    } else {
        params.iter().find(|(k, _)| k == "TZID").and_then(|(_, v)| zone_named(v)).unwrap_or(local)
    };
    Some(Stamp::Time(naive, zone))
}

/// A duration such as P1D, PT1H30M or P2W.
fn duration(value: &str) -> Option<Duration> {
    let mut total = Duration::zero();
    let mut number = 0i64;
    for c in value.trim().trim_start_matches(['+', 'P']).chars() {
        match c {
            '0'..='9' => number = number.saturating_mul(10).saturating_add(i64::from(c as u8 - b'0')).min(100_000),
            'W' => total += Duration::weeks(std::mem::take(&mut number)),
            'D' => total += Duration::days(std::mem::take(&mut number)),
            'H' => total += Duration::hours(std::mem::take(&mut number)),
            'M' => total += Duration::minutes(std::mem::take(&mut number)),
            'S' => total += Duration::seconds(std::mem::take(&mut number)),
            'T' => {}
            _ => return None,
        }
    }
    Some(total)
}

fn parse(text: &str, local: Tz) -> Vec<Raw> {
    let mut events = Vec::new();
    let mut event: Option<Raw> = None;
    // Depth of blocks inside an event, such as reminders
    let mut inner = 0;
    for line in unfold(text) {
        let Some((name, params, value)) = property(&line) else {
            continue;
        };
        match (name.as_str(), value.trim()) {
            ("BEGIN", "VEVENT") => {
                event = Some(Raw::default());
                inner = 0;
            }
            ("BEGIN", _) if event.is_some() => inner += 1,
            ("END", "VEVENT") => events.extend(event.take()),
            ("END", _) if event.is_some() => inner -= 1,
            _ => {
                let Some(e) = event.as_mut().filter(|_| inner == 0) else {
                    continue;
                };
                match name.as_str() {
                    "UID" => e.uid = value.trim().to_string(),
                    "SUMMARY" => e.title = unescape(value),
                    "LOCATION" => e.location = unescape(value),
                    "DTSTART" => e.start = stamp(value, &params, local),
                    "DTEND" => e.end = stamp(value, &params, local),
                    "DURATION" => e.duration = duration(value),
                    "RRULE" => e.rule = Some(value.trim().to_string()),
                    "EXDATE" => e.skipped.extend(value.split(',').filter_map(|v| stamp(v, &params, local))),
                    "RECURRENCE-ID" => e.replaces = stamp(value, &params, local),
                    "STATUS" => e.cancelled = value.trim().eq_ignore_ascii_case("CANCELLED"),
                    _ => {}
                }
            }
        }
    }
    events
}

/// Every start of a repeating event between two moments.
fn repeats(start: Stamp, rule: &str, from: DateTime<Tz>, to: DateTime<Tz>, local: Tz) -> Option<Vec<DateTime<Tz>>> {
    let (header, zone) = match start {
        Stamp::Date(date) => (format!("DTSTART:{}T000000Z", date.format("%Y%m%d")), None),
        Stamp::Time(naive, zone) if zone == chrono_tz::UTC => (format!("DTSTART:{}Z", naive.format("%Y%m%dT%H%M%S")), Some(zone)),
        Stamp::Time(naive, zone) => (format!("DTSTART;TZID={}:{}", zone.name(), naive.format("%Y%m%dT%H%M%S")), Some(zone)),
    };
    // The end of a rule must be given in UTC for the library
    let rule: Vec<String> = rule
        .split(';')
        .map(|part| match part.strip_prefix("UNTIL=") {
            Some(until) if until.len() == 8 => format!("UNTIL={until}T{}Z", if zone.is_none() { "000000" } else { "235959" }),
            Some(until) if !until.ends_with('Z') => match (NaiveDateTime::parse_from_str(until, "%Y%m%dT%H%M%S"), zone) {
                (Ok(naive), Some(zone)) => {
                    let utc = Stamp::Time(naive, zone).instant(chrono_tz::UTC);
                    format!("UNTIL={}Z", utc.format("%Y%m%dT%H%M%S"))
                }
                _ => format!("UNTIL={until}Z"),
            },
            _ => part.to_string(),
        })
        .collect();

    let set: rrule::RRuleSet = format!("{header}\nRRULE:{}", rule.join(";")).parse().ok()?;
    // Whole days are compared in UTC, so look a day either side
    let after = (from - Duration::days(1)).with_timezone(&rrule::Tz::UTC);
    let before = (to + Duration::days(1)).with_timezone(&rrule::Tz::UTC);
    let found = set.after(after).before(before).all(MAX_REPEATS);
    Some(
        found
            .dates
            .into_iter()
            .map(|date| {
                let utc = date.with_timezone(&Utc);
                match start {
                    Stamp::Date(_) => Stamp::Date(utc.date_naive()).instant(local),
                    Stamp::Time(..) => utc.with_timezone(&local),
                }
            })
            .collect(),
    )
}

/// The events that overlap the period, in time order.
pub fn events(text: &str, local: Tz, from: DateTime<Tz>, to: DateTime<Tz>) -> Vec<Event> {
    let raw = parse(text, local);
    // Single occurrences that were moved, edited or cancelled
    let replaced: HashSet<(&str, i64)> = raw
        .iter()
        .filter_map(|e| e.replaces.map(|at| (e.uid.as_str(), at.instant(local).timestamp())))
        .collect();

    let mut found = Vec::new();
    for e in &raw {
        let Some(start) = e.start else { continue };
        if e.cancelled {
            continue;
        }
        let first = start.instant(local);
        let all_day = matches!(start, Stamp::Date(_));
        let length = e
            .end
            .map(|end| end.instant(local) - first)
            .or(e.duration)
            .unwrap_or_else(|| if all_day { Duration::days(1) } else { Duration::zero() })
            .max(Duration::zero());

        let starts = match (&e.rule, e.replaces) {
            (Some(rule), None) => {
                let skipped: HashSet<i64> = e.skipped.iter().map(|s| s.instant(local).timestamp()).collect();
                repeats(start, rule, from - length, to, local)
                    .unwrap_or_else(|| vec![first])
                    .into_iter()
                    .filter(|s| !skipped.contains(&s.timestamp()) && !replaced.contains(&(e.uid.as_str(), s.timestamp())))
                    .collect()
            }
            _ => vec![first],
        };

        for begin in starts {
            let end = begin + length;
            if begin < to && (end > from || begin >= from) {
                found.push(Event {
                    start: begin,
                    end,
                    all_day,
                    title: if e.title.is_empty() { "(No title)".to_string() } else { e.title.clone() },
                    location: e.location.clone(),
                });
            }
        }
    }
    sort(&mut found);
    found
}

pub fn sort(events: &mut [Event]) {
    events.sort_by(|a, b| (a.start, !a.all_day, &a.title).cmp(&(b.start, !b.all_day, &b.title)));
}

impl Event {
    /// The days the event covers, first to last (at most two months).
    pub fn days(&self) -> Vec<NaiveDate> {
        let first = self.start.date_naive();
        let last = if self.end > self.start { (self.end - Duration::seconds(1)).date_naive() } else { first };
        first.iter_days().take_while(|day| *day <= last).take(62).collect()
    }

    pub fn time(&self) -> String {
        if self.all_day {
            "All day".to_string()
        } else if self.end > self.start && self.end.date_naive() == self.start.date_naive() {
            format!("{}-{}", self.start.format("%H:%M"), self.end.format("%H:%M"))
        } else {
            self.start.format("%H:%M").to_string()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono_tz::Europe::Oslo;

    fn at(y: i32, m: u32, d: u32, h: u32, min: u32) -> DateTime<Tz> {
        Oslo.with_ymd_and_hms(y, m, d, h, min, 0).unwrap()
    }

    fn wrap(body: &str) -> String {
        format!("BEGIN:VCALENDAR\r\n{body}END:VCALENDAR\r\n")
    }

    #[test]
    fn single_event_in_utc_is_shown_locally() {
        let ics = wrap("BEGIN:VEVENT\r\nUID:a\r\nSUMMARY:Plan\\, review\r\n  meeting\r\nDTSTART:20261126T130000Z\r\nDTEND:20261126T140000Z\r\nBEGIN:VALARM\r\nSUMMARY:no\r\nEND:VALARM\r\nEND:VEVENT\r\n");
        let found = events(&ics, Oslo, at(2026, 11, 1, 0, 0), at(2026, 12, 1, 0, 0));
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].title, "Plan, review meeting");
        assert_eq!(found[0].time(), "14:00-15:00");
    }

    #[test]
    fn weekly_event_with_a_skip_and_a_move_keeps_local_time() {
        let ics = wrap(
            "BEGIN:VEVENT\r\nUID:w\r\nSUMMARY:Weekly\r\nDTSTART;TZID=W. Europe Standard Time:20261005T090000\r\nDTEND;TZID=W. Europe Standard Time:20261005T093000\r\nRRULE:FREQ=WEEKLY;BYDAY=MO;UNTIL=20261123T235959\r\nEXDATE;TZID=W. Europe Standard Time:20261102T090000\r\nEND:VEVENT\r\n\
             BEGIN:VEVENT\r\nUID:w\r\nSUMMARY:Moved\r\nRECURRENCE-ID;TZID=W. Europe Standard Time:20261109T090000\r\nDTSTART;TZID=W. Europe Standard Time:20261110T100000\r\nDTEND;TZID=W. Europe Standard Time:20261110T103000\r\nEND:VEVENT\r\n",
        );
        let found = events(&ics, Oslo, at(2026, 10, 19, 0, 0), at(2026, 12, 31, 0, 0));
        let shown: Vec<String> = found.iter().map(|e| format!("{} {} {}", e.start.format("%d.%m"), e.start.format("%H:%M"), e.title)).collect();
        // 25 October ends summer time; the meeting stays at 09:00
        assert_eq!(shown, ["19.10 09:00 Weekly", "26.10 09:00 Weekly", "10.11 10:00 Moved", "16.11 09:00 Weekly", "23.11 09:00 Weekly"]);
    }

    #[test]
    fn all_day_events_cover_their_days() {
        let ics = wrap("BEGIN:VEVENT\r\nUID:d\r\nSUMMARY:Trip\r\nDTSTART;VALUE=DATE:20261126\r\nDTEND;VALUE=DATE:20261129\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nUID:y\r\nSUMMARY:Birthday\r\nDTSTART;VALUE=DATE:20200301\r\nRRULE:FREQ=YEARLY\r\nEND:VEVENT\r\n");
        let found = events(&ics, Oslo, at(2026, 11, 1, 0, 0), at(2027, 4, 1, 0, 0));
        assert_eq!(found.len(), 2);
        assert_eq!(found[0].days().len(), 3);
        assert_eq!(found[0].time(), "All day");
        assert_eq!(found[1].start.format("%Y-%m-%d").to_string(), "2027-03-01");
    }

    #[test]
    fn cancelled_events_and_bad_links_are_ignored() {
        let ics = wrap("BEGIN:VEVENT\r\nUID:c\r\nSTATUS:CANCELLED\r\nDTSTART:20261126T130000Z\r\nEND:VEVENT\r\n");
        assert!(events(&ics, Oslo, at(2026, 11, 1, 0, 0), at(2026, 12, 1, 0, 0)).is_empty());
        assert_eq!(normalise_url("webcal://example.com/a.ics").unwrap(), "https://example.com/a.ics");
        assert!(normalise_url("http://example.com/a.ics").is_none());
        assert!(normalise_url("https://example.com/a b").is_none());
        assert_eq!(host_of("https://calendar.google.com/calendar/ical/secret/basic.ics"), "calendar.google.com");
        // A user name and password in a link are never shown
        assert_eq!(host_of("https://someone:secret@example.com/a.ics"), "example.com");
        assert_eq!(host_of("https://example.com#secret"), "example.com");
    }
}

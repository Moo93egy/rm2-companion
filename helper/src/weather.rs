//! Weather from Open-Meteo (https://open-meteo.com/, CC BY 4.0).

use chrono::{NaiveDate, Utc};
use serde_json::{json, Value};

#[derive(Clone)]
pub struct Place {
    pub name: String,
    pub latitude: f64,
    pub longitude: f64,
    pub timezone: String,
}

/// Look a city name up. The name is sent to Open-Meteo.
pub async fn find_place(client: &reqwest::Client, city: &str) -> Result<Place, String> {
    let value = get(
        client,
        "https://geocoding-api.open-meteo.com/v1/search",
        &[("name", city), ("count", "1"), ("language", "en")],
    )
    .await?;
    let first = &value["results"][0];
    let (Some(name), Some(latitude), Some(longitude)) =
        (first["name"].as_str(), first["latitude"].as_f64(), first["longitude"].as_f64())
    else {
        return Err(format!("No place called \"{city}\" was found."));
    };
    let name = match first["country_code"].as_str() {
        Some(country) => format!("{name}, {country}"),
        None => name.to_string(),
    };
    Ok(Place { name, latitude, longitude, timezone: first["timezone"].as_str().unwrap_or_default().to_string() })
}

/// Current conditions and a three day outlook, in the shape the widget shows.
pub async fn forecast(client: &reqwest::Client, place: &Place) -> Result<Value, String> {
    let latitude = place.latitude.to_string();
    let longitude = place.longitude.to_string();
    let value = get(
        client,
        "https://api.open-meteo.com/v1/forecast",
        &[
            ("latitude", latitude.as_str()),
            ("longitude", longitude.as_str()),
            ("current", "temperature_2m,weather_code,wind_speed_10m"),
            ("daily", "weather_code,temperature_2m_max,temperature_2m_min"),
            ("forecast_days", "3"),
            ("timezone", "auto"),
        ],
    )
    .await?;
    summarise(&place.name, &value).ok_or_else(|| "The weather service sent an unexpected reply.".into())
}

fn summarise(city: &str, value: &Value) -> Option<Value> {
    let current = &value["current"];
    let daily = &value["daily"];
    let offset = value["utc_offset_seconds"].as_i64()?;
    let round = |v: &Value| v.as_f64().map(|n| n.round() as i64);
    let mut days = Vec::new();
    for i in 0..3 {
        let date = NaiveDate::parse_from_str(daily["time"][i].as_str()?, "%Y-%m-%d").ok()?;
        days.push(json!({
            "day": if i == 0 { "Today".to_string() } else { date.format("%A").to_string() },
            "text": describe(daily["weather_code"][i].as_i64()?),
            "high": round(&daily["temperature_2m_max"][i])?,
            "low": round(&daily["temperature_2m_min"][i])?,
        }));
    }
    let local = Utc::now() + chrono::Duration::seconds(offset);
    Some(json!({
        "city": city,
        "temperature": round(&current["temperature_2m"])?,
        "text": describe(current["weather_code"].as_i64()?),
        "wind": round(&current["wind_speed_10m"])?,
        "days": days,
        "utcOffset": offset,
        "timezone": value["timezone"].as_str().unwrap_or_default(),
        "updated": local.format("%H:%M").to_string(),
    }))
}

async fn get(client: &reqwest::Client, url: &str, query: &[(&str, &str)]) -> Result<Value, String> {
    let response = client
        .get(url)
        .query(query)
        .send()
        .await
        .map_err(|_| "Couldn't reach the weather service. Check Wi-Fi.")?;
    if !response.status().is_success() {
        return Err(format!("The weather service returned HTTP {}.", response.status().as_u16()));
    }
    response.json().await.map_err(|_| "The weather service sent an unreadable reply.".into())
}

/// WMO weather interpretation codes.
fn describe(code: i64) -> &'static str {
    match code {
        0 => "Clear",
        1 => "Mostly clear",
        2 => "Partly cloudy",
        3 => "Overcast",
        45 | 48 => "Fog",
        51..=57 => "Drizzle",
        61..=67 => "Rain",
        71..=77 => "Snow",
        80..=82 => "Rain showers",
        85 | 86 => "Snow showers",
        95..=99 => "Thunderstorm",
        _ => "Unknown",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn summarises_a_forecast() {
        let value = json!({
            "utc_offset_seconds": 3600, "timezone": "Europe/Oslo",
            "current": {"temperature_2m": 4.6, "weather_code": 61, "wind_speed_10m": 12.2},
            "daily": {"time": ["2026-11-26", "2026-11-27", "2026-11-28"], "weather_code": [61, 3, 0],
                      "temperature_2m_max": [6.0, 7.4, 8.0], "temperature_2m_min": [1.0, 2.0, -0.6]}
        });
        let summary = summarise("Oslo, NO", &value).unwrap();
        assert_eq!(summary["temperature"], 5);
        assert_eq!(summary["text"], "Rain");
        assert_eq!(summary["days"][1]["day"], "Friday");
        assert_eq!(summary["days"][2]["low"], -1);
        assert_eq!(summary["timezone"], "Europe/Oslo");
    }
}

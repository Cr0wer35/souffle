//! What a batch may hold, checked before anything is written. Pure: today is given.
//! A badge or a kind of app the server does not know yet is accepted, within the bounds of a key.

use std::collections::HashMap;

use serde::Deserialize;
use time::format_description::BorrowedFormatItem;
use time::format_description::well_known::Rfc3339;
use time::macros::{date, format_description};
use time::{Date, Duration, OffsetDateTime, UtcOffset};
use uuid::Uuid;

pub const DAY_FORMAT: &[BorrowedFormatItem<'_>] = format_description!("[year]-[month]-[day]");
/// No number of a batch goes beyond: years of dictation every day, far from what a bigint can add.
pub const MOST_COUNT: i64 = 100_000_000;
pub const MOST_DAYS: usize = 400;
/// Also what an account holds at most (`record`).
pub const MOST_APPS: usize = 1_000;
pub const MOST_BADGES: usize = 100;
pub const MOST_STYLES: usize = 50;
const FIRST_DAY: Date = date!(2020 - 01 - 01);
/// A Mac whose clock is a little ahead, or far east of UTC.
const DAYS_AHEAD: Duration = Duration::days(2);

/// A batch as the app sends it.
#[derive(Deserialize)]
pub struct BatchBody {
    pub id: Uuid,
    pub epoch: i32,
    pub words: i64,
    pub dictations: i64,
    #[serde(default)]
    pub days: HashMap<String, [i64; 2]>,
    #[serde(default)]
    pub styles: HashMap<String, [i64; 2]>,
    #[serde(default)]
    pub apps: Vec<String>,
    #[serde(default)]
    pub badges: HashMap<String, String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Counts {
    pub words: i64,
    pub dictations: i64,
}

/// A batch whose every number, day and key holds.
#[derive(Debug)]
pub struct Batch {
    pub id: Uuid,
    pub epoch: i32,
    pub counts: Counts,
    pub days: Vec<(Date, Counts)>,
    pub styles: Vec<(String, Counts)>,
    /// Lowercase hex, each once.
    pub apps: Vec<String>,
    pub badges: Vec<(String, OffsetDateTime)>,
}

/// The reason is for developers: an app that sends it has a bug.
pub fn check(body: BatchBody, today: Date) -> Result<Batch, String> {
    let span = Span {
        first: FIRST_DAY,
        last: today + DAYS_AHEAD,
    };
    at_most(body.days.len(), MOST_DAYS, "days")?;
    at_most(body.styles.len(), MOST_STYLES, "styles")?;
    at_most(body.badges.len(), MOST_BADGES, "badges")?;
    at_most(body.apps.len(), MOST_APPS, "apps")?;
    let days = body
        .days
        .into_iter()
        .map(|(day, pair)| Ok((span.day(&day)?, counts(pair, "days")?)))
        .collect::<Result<_, String>>()?;
    let styles = body
        .styles
        .into_iter()
        .map(|(style, pair)| Ok((key(style, "styles")?, counts(pair, "styles")?)))
        .collect::<Result<_, String>>()?;
    let badges = body
        .badges
        .into_iter()
        .map(|(badge, earned)| Ok((key(badge, "badges")?, span.time(&earned)?)))
        .collect::<Result<_, String>>()?;
    Ok(Batch {
        id: body.id,
        epoch: body.epoch,
        counts: counts([body.words, body.dictations], "words and dictations")?,
        days,
        styles,
        apps: apps(body.apps)?,
        badges,
    })
}

/// The UTC days a day or a badge may fall on, both included.
struct Span {
    first: Date,
    last: Date,
}

impl Span {
    fn day(&self, raw: &str) -> Result<Date, String> {
        let day = Date::parse(raw, DAY_FORMAT).map_err(|_| format!("days: {raw:?} is not a YYYY-MM-DD day"))?;
        self.holds(day, "days")?;
        Ok(day)
    }

    fn time(&self, raw: &str) -> Result<OffsetDateTime, String> {
        let time =
            OffsetDateTime::parse(raw, &Rfc3339).map_err(|_| format!("badges: {raw:?} is not an RFC 3339 time"))?;
        self.holds(time.to_offset(UtcOffset::UTC).date(), "badges")?;
        Ok(time)
    }

    fn holds(&self, day: Date, field: &str) -> Result<(), String> {
        if day < self.first || day > self.last {
            return Err(format!(
                "{field}: {day} is before {} or after {}",
                self.first, self.last
            ));
        }
        Ok(())
    }
}

fn at_most(count: usize, most: usize, field: &str) -> Result<(), String> {
    if count > most {
        return Err(format!("{field}: more than {most}"));
    }
    Ok(())
}

fn counts([words, dictations]: [i64; 2], field: &str) -> Result<Counts, String> {
    let fits = |count: i64| (0..=MOST_COUNT).contains(&count);
    if !fits(words) || !fits(dictations) {
        return Err(format!("{field}: a count is negative or above {MOST_COUNT}"));
    }
    Ok(Counts { words, dictations })
}

fn key(key: String, field: &str) -> Result<String, String> {
    let fits = |byte: u8| byte.is_ascii_lowercase() || byte.is_ascii_digit() || byte == b'-';
    if key.is_empty() || key.len() > 40 || !key.bytes().all(fits) {
        return Err(format!("{field}: {key:?} is not 1 to 40 of a-z, 0-9 and -"));
    }
    Ok(key)
}

fn apps(mut hashes: Vec<String>) -> Result<Vec<String>, String> {
    if let Some(wrong) = hashes
        .iter()
        .find(|hash| hash.len() != 64 || !hash.bytes().all(|byte| byte.is_ascii_hexdigit()))
    {
        return Err(format!("apps: {wrong:?} is not 64 hex characters"));
    }
    for hash in &mut hashes {
        hash.make_ascii_lowercase();
    }
    hashes.sort_unstable();
    hashes.dedup();
    Ok(hashes)
}

#[cfg(test)]
mod tests {
    use serde_json::{Value, json};

    use super::*;

    const TODAY: Date = date!(2026 - 12 - 18);
    const APP: &str = "a3f1c0de9b8e7d6c5b4a39281706f5e4d3c2b1a09f8e7d6c5b4a392817065f4e";

    fn batch() -> Value {
        json!({
            "id": Uuid::new_v4(),
            "epoch": 0,
            "words": 120,
            "dictations": 4,
            "days": { "2026-12-17": [100, 3], "2026-12-18": [20, 1] },
            "styles": { "mail": [120, 4] },
            "apps": [APP],
            "badges": { "first-breath": "2026-12-17T09:30:00Z" },
        })
    }

    fn checked(body: Value) -> Result<Batch, String> {
        check(serde_json::from_value(body).unwrap(), TODAY)
    }

    fn with(field: &str, value: Value) -> Value {
        let mut body = batch();
        body[field] = value;
        body
    }

    #[test]
    fn a_batch_the_app_sends_holds() {
        let batch = checked(batch()).unwrap();
        assert_eq!(
            batch.counts,
            Counts {
                words: 120,
                dictations: 4
            }
        );
        assert_eq!(batch.days.len(), 2);
        assert_eq!(
            batch.styles,
            [(
                "mail".to_owned(),
                Counts {
                    words: 120,
                    dictations: 4
                }
            )]
        );
        assert_eq!(batch.apps, [APP]);
        assert_eq!(batch.badges[0].0, "first-breath");
    }

    #[test]
    fn a_count_negative_or_too_large_is_refused() {
        for (field, value) in [
            ("words", json!(-1)),
            ("dictations", json!(MOST_COUNT + 1)),
            ("days", json!({ "2026-12-17": [-5, 1] })),
            ("days", json!({ "2026-12-17": [5, MOST_COUNT + 1] })),
            ("styles", json!({ "mail": [1, -1] })),
        ] {
            assert!(checked(with(field, value.clone())).is_err(), "{field}: {value}");
        }
        assert!(checked(with("words", json!(MOST_COUNT))).is_ok());
    }

    #[test]
    fn a_day_before_2020_or_after_today_and_two_is_refused() {
        for day in ["2019-12-31", "2026-12-21", "2026-13-01", "17/12/2026", "today"] {
            assert!(checked(with("days", json!({ day: [1, 1] }))).is_err(), "{day}");
        }
        for day in ["2020-01-01", "2026-12-20"] {
            assert!(checked(with("days", json!({ day: [1, 1] }))).is_ok(), "{day}");
        }
        assert!(checked(with("badges", json!({ "first-breath": "2026-12-21T00:00:00Z" }))).is_err());
        assert!(checked(with("badges", json!({ "first-breath": "2019-12-31T23:59:59Z" }))).is_err());
        assert!(checked(with("badges", json!({ "first-breath": "2026-12-17" }))).is_err());
    }

    #[test]
    fn more_than_400_days_is_refused() {
        let days = |count: i64| {
            let days = (0..count).map(|ago| ((TODAY - Duration::days(ago)).format(DAY_FORMAT).unwrap(), json!([1, 1])));
            Value::Object(days.collect())
        };
        assert!(checked(with("days", days(400))).is_ok());
        assert!(checked(with("days", days(401))).is_err());
    }

    #[test]
    fn an_app_hash_is_64_hex_characters() {
        for wrong in [&APP[1..], &format!("{APP}0"), &APP.replace('a', "g"), "Mail", ""] {
            assert!(checked(with("apps", json!([wrong]))).is_err(), "{wrong}");
        }
        let shouted = checked(with("apps", json!([APP.to_uppercase(), APP]))).unwrap();
        assert_eq!(shouted.apps, [APP], "one app, written in lowercase");
    }

    #[test]
    fn a_key_is_1_to_40_of_lowercase_digits_and_dashes() {
        for wrong in ["", "Mail", "e-mail ", "courriel_pro", "é", &"a".repeat(41)] {
            assert!(checked(with("styles", json!({ wrong: [1, 1] }))).is_err(), "{wrong:?}");
            let badge = json!({ wrong: "2026-12-17T09:30:00Z" });
            assert!(checked(with("badges", badge)).is_err(), "{wrong:?}");
        }
        let unknown = json!({ "a-badge-of-2027": "2026-12-17T09:30:00Z" });
        assert!(checked(with("badges", unknown)).is_ok(), "unknown, but a key");
        assert!(checked(with("styles", json!({ &"a".repeat(40): [1, 1] }))).is_ok());
    }

    #[test]
    fn more_styles_badges_or_apps_than_an_account_holds_is_refused() {
        let keys = |count: usize, value: Value| {
            Value::Object((0..count).map(|index| (format!("k{index}"), value.clone())).collect())
        };
        assert!(checked(with("styles", keys(MOST_STYLES, json!([1, 1])))).is_ok());
        assert!(checked(with("styles", keys(MOST_STYLES + 1, json!([1, 1])))).is_err());
        assert!(checked(with("badges", keys(MOST_BADGES + 1, json!("2026-12-17T09:30:00Z")))).is_err());
        let hashes: Vec<String> = (0..=MOST_APPS).map(|index| format!("{index:064x}")).collect();
        assert!(checked(with("apps", json!(hashes))).is_err());
    }
}

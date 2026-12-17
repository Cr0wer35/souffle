//! Until when somebody may change their mind: 14 days, counted as the code de la consommation does (art. L. 221-19). The day
//! of the purchase does not count, the last day counts until its end, and a last day that is a Saturday, a Sunday or a
//! holiday gives way to the next working day. Always the later reading when two are possible. Pure, but for Paris's clock.

use sqlx::PgPool;
use time::{Date, Duration, Month, OffsetDateTime, Weekday};

const DAYS: i64 = 14;
/// A purchase made before this long ago cannot be open any more, whatever the holidays: no need to look at it.
pub const LONGEST: Duration = Duration::days(21);

/// The first instant that is too late: midnight in Paris after the last day. Postgres knows Paris's clock, winter and summer.
pub async fn closes_at(pool: &PgPool, bought_at: OffsetDateTime) -> Result<OffsetDateTime, sqlx::Error> {
    let bought_on = day_in_paris(pool, bought_at).await?;
    sqlx::query_scalar!(
        r#"SELECT ($1::date + 1)::timestamp AT TIME ZONE 'Europe/Paris' AS "midnight!""#,
        last_day(bought_on)
    )
    .fetch_one(pool)
    .await
}

/// The day it is in Paris at that instant.
pub async fn day_in_paris(pool: &PgPool, at: OffsetDateTime) -> Result<Date, sqlx::Error> {
    sqlx::query_scalar!(
        r#"SELECT ($1::timestamptz AT TIME ZONE 'Europe/Paris')::date AS "day!""#,
        at
    )
    .fetch_one(pool)
    .await
}

fn last_day(bought_on: Date) -> Date {
    let mut day = bought_on + Duration::days(DAYS);
    while matches!(day.weekday(), Weekday::Saturday | Weekday::Sunday) || is_holiday(day) {
        day += Duration::DAY;
    }
    day
}

/// Those of the whole country, and the two of Alsace and Moselle (Good Friday, 26 December): nobody is asked where they live.
fn is_holiday(day: Date) -> bool {
    let fixed = matches!(
        (day.month(), day.day()),
        (Month::January, 1)
            | (Month::May, 1 | 8)
            | (Month::July, 14)
            | (Month::August, 15)
            | (Month::November, 1 | 11)
            | (Month::December, 25 | 26)
    );
    // Vendredi saint, lundi de Pâques, Ascension, lundi de Pentecôte.
    fixed || matches!((day - easter(day.year())).whole_days(), -2 | 1 | 39 | 50)
}

/// Easter Sunday, by the method of Meeus, Jones and Butcher.
fn easter(year: i32) -> Date {
    let golden = year % 19;
    let (century, rest) = (year / 100, year % 100);
    let correction = (century - (century + 8) / 25 + 1) / 3;
    let epact = (19 * golden + century - century / 4 - correction + 15) % 30;
    let weekday = (32 + 2 * (century % 4) + 2 * (rest / 4) - epact - rest % 4) % 7;
    let late = (golden + 11 * epact + 22 * weekday) / 451;
    let days = epact + weekday - 7 * late + 114;
    let month = if days / 31 == 3 { Month::March } else { Month::April };
    let first = Date::from_calendar_date(year, month, 1).expect("the first of a month exists");
    first + Duration::days(i64::from(days % 31))
}

#[cfg(test)]
mod tests {
    use time::macros::{date, datetime};

    use super::*;

    #[test]
    fn the_last_day_is_the_fourteenth_or_the_next_working_one() {
        for (bought_on, last, why) in [
            (date!(2026 - 12 - 15), date!(2026 - 12 - 29), "a Tuesday"),
            (date!(2027 - 01 - 02), date!(2027 - 01 - 18), "a Saturday: the Monday"),
            (date!(2027 - 01 - 03), date!(2027 - 01 - 18), "a Sunday: the Monday"),
            (
                date!(2026 - 12 - 11),
                date!(2026 - 12 - 28),
                "Christmas, the 26th, then a Sunday",
            ),
            (date!(2026 - 12 - 18), date!(2027 - 01 - 04), "New Year's Day, a Friday"),
            (
                date!(2027 - 03 - 12),
                date!(2027 - 03 - 30),
                "Good Friday to Easter Monday",
            ),
            (date!(2027 - 04 - 22), date!(2027 - 05 - 07), "Ascension"),
            (date!(2027 - 05 - 03), date!(2027 - 05 - 18), "Whit Monday"),
            (date!(2027 - 06 - 30), date!(2027 - 07 - 15), "14 July"),
        ] {
            assert_eq!(last_day(bought_on), last, "{why}");
            assert!(last - bought_on < LONGEST - Duration::DAY, "{why}");
        }
    }

    /// No purchase of the next twenty years outlives what is looked at, nor gets less than its 14 days.
    #[test]
    fn it_is_never_shorter_than_the_law_nor_longer_than_what_is_read() {
        let mut bought_on = date!(2026 - 12 - 01);
        while bought_on < date!(2047 - 01 - 01) {
            let days = (last_day(bought_on) - bought_on).whole_days();
            assert!((DAYS..LONGEST.whole_days() - 1).contains(&days), "{bought_on}: {days}");
            bought_on += Duration::DAY;
        }
    }

    #[test]
    fn easter_falls_where_the_calendar_says() {
        for day in [date!(2026 - 04 - 05), date!(2027 - 03 - 28), date!(2038 - 04 - 25)] {
            assert_eq!(easter(day.year()), day);
        }
    }

    #[sqlx::test]
    async fn the_days_are_those_of_paris(pool: PgPool) {
        for (bought_at, closes, why) in [
            (
                datetime!(2026-12-15 17:42 UTC),
                datetime!(2026-12-29 23:00 UTC),
                "midnight in winter",
            ),
            (
                datetime!(2026-12-15 23:30 UTC),
                datetime!(2026-12-30 23:00 UTC),
                "already the 16th in Paris",
            ),
            (
                datetime!(2027-03-17 09:00 UTC),
                datetime!(2027-03-31 22:00 UTC),
                "bought in winter, over in summer",
            ),
        ] {
            assert_eq!(closes_at(&pool, bought_at).await.unwrap(), closes, "{why}");
        }
    }
}

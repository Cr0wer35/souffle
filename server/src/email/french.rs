//! Dates and amounts as French writes them. Local times of Paris come from Postgres, which knows its summers.

use time::{Date, PrimitiveDateTime};

const MONTHS: [&str; 12] = [
    "janvier",
    "février",
    "mars",
    "avril",
    "mai",
    "juin",
    "juillet",
    "août",
    "septembre",
    "octobre",
    "novembre",
    "décembre",
];

/// « 15 décembre 2026 », « 1er janvier 2027 ».
pub fn day(date: Date) -> String {
    let number = match date.day() {
        1 => "1er".to_owned(),
        number => number.to_string(),
    };
    let month = MONTHS[usize::from(u8::from(date.month())) - 1];
    format!("{number} {month} {}", date.year())
}

/// « 15 décembre 2026 à 18:42 ».
pub fn moment(at: PrimitiveDateTime) -> String {
    format!("{} à {:02}:{:02}", day(at.date()), at.hour(), at.minute())
}

/// « 8,99 € », « 199 € ».
pub fn euros(cents: i64) -> String {
    match cents % 100 {
        0 => format!("{}\u{a0}€", cents / 100),
        rest => format!("{},{rest:02}\u{a0}€", cents / 100),
    }
}

/// « 80 », « 1 000 ».
pub fn count(number: u32) -> String {
    match number / 1_000 {
        0 => number.to_string(),
        thousands => format!("{thousands}\u{a0}{:03}", number % 1_000),
    }
}

/// An ordinary space where French wants one that does not break.
#[cfg(test)]
pub fn assert_unbroken(text: &str) {
    for wrong in [" ?", " !", " :", " ;", " €", " »", "« ", "'"] {
        assert!(!text.contains(wrong), "{wrong:?} in:\n{text}");
    }
}

#[cfg(test)]
mod tests {
    use time::macros::{date, datetime};

    use super::*;

    #[test]
    fn dates_and_amounts_read_as_in_french() {
        assert_eq!(moment(datetime!(2026-12-15 18:42:59)), "15 décembre 2026 à 18:42");
        assert_eq!(moment(datetime!(2027-08-01 9:05)), "1er août 2027 à 09:05");
        assert_eq!(day(date!(2027 - 02 - 28)), "28 février 2027");
        for (cents, written) in [(899, "8,99\u{a0}€"), (19_900, "199\u{a0}€"), (20_005, "200,05\u{a0}€")] {
            assert_eq!(euros(cents), written);
        }
        assert_eq!(
            [count(80), count(1_000), count(12_050)],
            ["80", "1\u{a0}000", "12\u{a0}050"]
        );
    }
}

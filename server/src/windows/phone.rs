//! A phone number as people type it: digits, spaces, « . », « - », « ( ) », and one « + » in front.

const MIN_DIGITS: usize = 6;
const MAX_DIGITS: usize = 20;
/// Separators included: a typed number longer than this is not a number.
const MAX_TYPED: usize = 40;

#[derive(Debug, PartialEq, Eq)]
pub struct NotAPhone;

/// Kept as « + » (if typed) then digits only. `Ok(None)` when left blank.
pub fn parse(typed: &str) -> Result<Option<String>, NotAPhone> {
    let typed = typed.trim();
    if typed.is_empty() {
        return Ok(None);
    }
    let (plus, rest) = match typed.strip_prefix('+') {
        Some(rest) => ("+", rest),
        None => ("", typed),
    };
    let allowed = |c: char| c.is_ascii_digit() || matches!(c, ' ' | '.' | '-' | '(' | ')');
    if typed.chars().count() > MAX_TYPED || !rest.chars().all(allowed) {
        return Err(NotAPhone);
    }
    let digits: String = rest.chars().filter(char::is_ascii_digit).collect();
    if !(MIN_DIGITS..=MAX_DIGITS).contains(&digits.len()) {
        return Err(NotAPhone);
    }
    Ok(Some(format!("{plus}{digits}")))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_way_of_writing_it_keeps_its_digits() {
        for (typed, kept) in [
            ("06 12 34 56 78", "0612345678"),
            ("06.12.34.56.78", "0612345678"),
            ("06-12-34-56-78", "0612345678"),
            (" +33 6 12 34 56 78 ", "+33612345678"),
            ("+33 (0)6 12 34 56 78", "+330612345678"),
            ("123456", "123456"),
            ("12345678901234567890", "12345678901234567890"),
        ] {
            assert_eq!(parse(typed), Ok(Some(kept.to_owned())), "{typed:?}");
        }
    }

    #[test]
    fn blank_is_no_phone() {
        assert_eq!(parse(""), Ok(None));
        assert_eq!(parse("  "), Ok(None));
    }

    #[test]
    fn what_cannot_be_a_phone_is_refused() {
        for typed in [
            "12345",
            "123456789012345678901",
            "06 12 34 56 7x",
            "06/12/34/56/78",
            "6+12345678",
            "++33612345678",
            "+",
            "appelez-moi",
            "٠٦١٢٣٤٥٦٧٨",
            "0612345678\u{0}",
            &format!("06{}12345678", " ".repeat(40)),
        ] {
            assert_eq!(parse(typed), Err(NotAPhone), "{typed:?}");
        }
    }
}

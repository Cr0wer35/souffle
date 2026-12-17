//! « Comment avez-vous connu Souffle ? »: one of six answers, and words of its own for « Autre ». Optional, kept on the
//! account (`accounts.source`, `accounts.source_detail`) and deleted with it. The words are never logged, nor sent back
//! in a refusal.

use sqlx::PgExecutor;
use uuid::Uuid;

use super::error::AuthError;

/// The answers the app offers, in its order. `association`: an association or a health professional.
pub const CODES: [&str; 6] = ["google", "word_of_mouth", "linkedin", "article", "association", "other"];
const OTHER: &str = "other";
/// As typed in the app, counted in characters (Unicode scalar values).
pub const DETAIL_MAX_CHARS: usize = 80;

#[derive(Debug, PartialEq, Eq)]
pub struct Source {
    code: &'static str,
    /// Only with `other`, trimmed, never blank.
    detail: Option<String>,
}

impl Source {
    /// The refusals say what is wrong, never what was sent.
    pub fn parse(code: &str, detail: Option<&str>) -> Result<Self, AuthError> {
        let code = CODES
            .into_iter()
            .find(|known| *known == code)
            .ok_or_else(|| AuthError::InvalidRequest(format!("source must be one of {}", CODES.join(", "))))?;
        let detail = detail.map(str::trim).filter(|detail| !detail.is_empty());
        let Some(detail) = detail else {
            return Ok(Self { code, detail: None });
        };
        if code != OTHER {
            return Err(AuthError::InvalidRequest("detail goes with other only".to_owned()));
        }
        if detail.contains('\0') || detail.chars().count() > DETAIL_MAX_CHARS {
            return Err(AuthError::InvalidRequest(format!(
                "detail must be at most {DETAIL_MAX_CHARS} characters"
            )));
        }
        Ok(Self {
            code,
            detail: Some(detail.to_owned()),
        })
    }
}

/// Replaces the last answer, if any.
pub async fn keep(executor: impl PgExecutor<'_>, account_id: Uuid, source: &Source) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE accounts SET source = $2, source_detail = $3 WHERE id = $1",
        account_id,
        source.code,
        source.detail
    )
    .execute(executor)
    .await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn blank_words_are_no_words_even_with_another_answer() {
        assert_eq!(
            Source::parse("google", Some("  ")).unwrap(),
            Source {
                code: "google",
                detail: None
            }
        );
    }

    #[test]
    fn eighty_characters_are_counted_as_people_see_them() {
        let accented = "é".repeat(DETAIL_MAX_CHARS);
        assert!(
            Source::parse("other", Some(&accented)).is_ok(),
            "160 bytes, 80 characters"
        );
        assert!(Source::parse("other", Some(&format!("{accented}é"))).is_err());
    }
}

//! Why people leave: optional, one of five, never their words. Counted by day, never tied to an account, a customer or a
//! time: nothing here says who answered.

use std::collections::BTreeMap;

use serde::Deserialize;
use sqlx::{PgExecutor, PgPool};
use time::Date;

/// What somebody leaves by.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Departure {
    /// At the end of what is paid.
    Stop,
    /// Within the 14 days, money back.
    Withdraw,
}

impl Departure {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Stop => "stop",
            Self::Withdraw => "withdraw",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Reason {
    /// « Trop cher ».
    TooExpensive,
    /// « Je dicte peu ».
    LittleUse,
    /// « Il manque quelque chose ».
    MissingFeature,
    /// « Ça ne marche pas bien ».
    WorksBadly,
    /// « Autre ».
    Other,
}

/// How no answer is counted.
const UNSAID: &str = "unsaid";

impl Reason {
    fn as_str(self) -> &'static str {
        match self {
            Self::TooExpensive => "too_expensive",
            Self::LittleUse => "little_use",
            Self::MissingFeature => "missing_feature",
            Self::WorksBadly => "works_badly",
            Self::Other => "other",
        }
    }
}

/// Once per departure done. A failure here undoes nothing: the count is ours, the departure is theirs.
pub async fn count(executor: impl PgExecutor<'_>, departure: Departure, reason: Option<Reason>) {
    let counted = sqlx::query!(
        "INSERT INTO leaving_reasons (day, action, reason, times)
         VALUES ((now() AT TIME ZONE 'Europe/Paris')::date, $1, $2, 1)
         ON CONFLICT (day, action, reason) DO UPDATE SET times = leaving_reasons.times + 1",
        departure.as_str(),
        reason.map_or(UNSAID, Reason::as_str)
    )
    .execute(executor)
    .await;
    if let Err(error) = counted {
        tracing::error!(%error, "a reason for leaving was not counted");
    }
}

/// For the back office, over Europe/Paris days, both included: by departure, then by reason (`unsaid`: none given).
pub async fn counted(
    pool: &PgPool,
    from: Date,
    to: Date,
) -> Result<BTreeMap<String, BTreeMap<String, i64>>, sqlx::Error> {
    let rows = sqlx::query!(
        r#"SELECT action, reason, sum(times) AS "times!" FROM leaving_reasons
           WHERE day BETWEEN $1 AND $2 GROUP BY action, reason"#,
        from,
        to
    )
    .fetch_all(pool)
    .await?;
    let mut counted: BTreeMap<String, BTreeMap<String, i64>> = [Departure::Stop, Departure::Withdraw]
        .map(|departure| (departure.as_str().to_owned(), BTreeMap::new()))
        .into();
    for row in rows {
        counted.entry(row.action).or_default().insert(row.reason, row.times);
    }
    Ok(counted)
}

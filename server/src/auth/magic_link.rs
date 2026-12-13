//! Sign-in by e-mail (OWASP): 256-bit link tokens and 6-digit codes, stored only as SHA-256,
//! single use, valid 15 minutes; five wrong codes lock the token.

use sqlx::PgPool;

use super::error::AuthError;
use super::secret;

pub const MAX_CODE_ATTEMPTS: i32 = 5;

/// What the person brings back from the e-mail.
#[derive(Debug)]
pub enum Proof {
    /// The link, opened on the Mac.
    Link { token: String },
    /// The code, typed when the e-mail was read on another device.
    Code { email: String, code: String },
}

/// The secrets for the e-mail. Only their hashes are stored.
pub struct IssuedLink {
    pub token: String,
    pub code: String,
}

pub async fn issue(pool: &PgPool, email: &str) -> Result<IssuedLink, sqlx::Error> {
    let issued = IssuedLink {
        token: secret::random_token(),
        code: secret::random_code(),
    };
    sqlx::query!(
        "INSERT INTO login_tokens (email, token_hash, code_hash, expires_at)
         VALUES ($1, $2, $3, now() + interval '15 minutes')",
        email,
        secret::digest(&issued.token),
        secret::digest(&issued.code)
    )
    .execute(pool)
    .await?;
    Ok(issued)
}

/// Consumes the token the proof designates and returns its e-mail.
/// Each step is one atomic statement: two concurrent attempts can neither both succeed nor exceed
/// the attempts allowed.
pub async fn redeem(pool: &PgPool, proof: &Proof) -> Result<String, AuthError> {
    match proof {
        Proof::Link { token } => redeem_link(pool, token).await,
        Proof::Code { email, code } => redeem_code(pool, email, code).await,
    }
}

async fn redeem_link(pool: &PgPool, token: &str) -> Result<String, AuthError> {
    let token_hash = secret::digest(token);
    let email = sqlx::query_scalar!(
        "UPDATE login_tokens SET used_at = now()
         WHERE token_hash = $1 AND used_at IS NULL AND failed_attempts < $2 AND expires_at > now()
         RETURNING email",
        token_hash,
        MAX_CODE_ATTEMPTS
    )
    .fetch_optional(pool)
    .await?;
    if let Some(email) = email {
        return Ok(email);
    }
    let state = sqlx::query_as!(
        TokenState,
        r#"SELECT id, used_at IS NOT NULL AS "used!", failed_attempts, expires_at <= now() AS "expired!"
           FROM login_tokens WHERE token_hash = $1"#,
        token_hash
    )
    .fetch_optional(pool)
    .await?;
    Err(state
        .as_ref()
        .and_then(TokenState::refusal)
        .unwrap_or(AuthError::InvalidLink))
}

/// Only the latest token sent to this address accepts its code.
async fn redeem_code(pool: &PgPool, email: &str, code: &str) -> Result<String, AuthError> {
    let latest = sqlx::query_as!(
        TokenState,
        r#"SELECT id, used_at IS NOT NULL AS "used!", failed_attempts, expires_at <= now() AS "expired!"
           FROM login_tokens WHERE email = $1 ORDER BY created_at DESC, id DESC LIMIT 1"#,
        email
    )
    .fetch_optional(pool)
    .await?
    .ok_or(AuthError::InvalidCode)?;
    if let Some(refusal) = latest.refusal() {
        return Err(refusal);
    }
    let consumed = sqlx::query_scalar!(
        "UPDATE login_tokens SET used_at = now()
         WHERE id = $1 AND code_hash = $2 AND used_at IS NULL AND failed_attempts < $3 AND expires_at > now()
         RETURNING email",
        latest.id,
        secret::digest(code),
        MAX_CODE_ATTEMPTS
    )
    .fetch_optional(pool)
    .await?;
    match consumed {
        Some(email) => Ok(email),
        None => Err(count_wrong_code(pool, latest.id).await?),
    }
}

/// The fifth wrong code locks the token: the answer becomes `invalid_link`, ask for a new one.
async fn count_wrong_code(pool: &PgPool, id: i64) -> Result<AuthError, sqlx::Error> {
    let attempts = sqlx::query_scalar!(
        "UPDATE login_tokens SET failed_attempts = failed_attempts + 1
         WHERE id = $1 AND used_at IS NULL AND failed_attempts < $2
         RETURNING failed_attempts",
        id,
        MAX_CODE_ATTEMPTS
    )
    .fetch_optional(pool)
    .await?;
    Ok(match attempts {
        Some(attempts) if attempts < MAX_CODE_ATTEMPTS => AuthError::InvalidCode,
        _ => AuthError::InvalidLink,
    })
}

struct TokenState {
    id: i64,
    used: bool,
    failed_attempts: i32,
    expired: bool,
}

impl TokenState {
    /// Why this token can no longer sign in, if it cannot.
    fn refusal(&self) -> Option<AuthError> {
        if self.used || self.failed_attempts >= MAX_CODE_ATTEMPTS {
            Some(AuthError::InvalidLink)
        } else if self.expired {
            Some(AuthError::ExpiredLink)
        } else {
            None
        }
    }
}

/// Daily: deletes the tokens expired for more than a day. A link clicked a few hours late still finds its token
/// and answers `expired_link`. Returns how many went.
pub async fn purge_expired(pool: &PgPool) -> Result<u64, sqlx::Error> {
    let purged = sqlx::query!("DELETE FROM login_tokens WHERE expires_at < now() - interval '1 day'")
        .execute(pool)
        .await?;
    Ok(purged.rows_affected())
}

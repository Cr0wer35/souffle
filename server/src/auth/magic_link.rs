//! Sign-in by e-mail (OWASP): 256-bit link tokens and 6-digit codes, stored only as SHA-256, single use, valid
//! 15 minutes. A code is typed for one request, whose id only the app that made it holds: guessing needs that id, so
//! nobody can use up the tries of someone else. Five wrong codes lock the code, never the link.

use sqlx::PgPool;
use uuid::Uuid;

use super::address::Address;
use super::error::AuthError;
use super::secret;

pub const MAX_WRONG_CODES: i32 = 5;

/// What the person brings back from the e-mail.
#[derive(Debug)]
pub enum Proof {
    /// The link, opened on the Mac.
    Link { token: String },
    /// The code, typed when the e-mail was read on another device, in the app that asked for it.
    Code { request_id: Uuid, code: String },
}

/// The secrets for the e-mail, of which only the hashes are stored, and the id for the app.
pub struct IssuedLink {
    pub token: String,
    pub code: String,
    pub request_id: Uuid,
}

/// `request_id` is drawn by the caller, which may answer before this is written.
pub async fn issue(pool: &PgPool, address: &Address, request_id: Uuid) -> Result<IssuedLink, sqlx::Error> {
    let issued = IssuedLink {
        token: secret::random_token(),
        code: secret::random_code(),
        request_id,
    };
    sqlx::query!(
        "INSERT INTO login_tokens (email, mailbox, request_id, token_hash, code_hash, expires_at)
         VALUES ($1, $2, $3, $4, $5, now() + interval '15 minutes')",
        address.email,
        address.mailbox,
        issued.request_id,
        secret::digest(&issued.token),
        secret::digest(&issued.code)
    )
    .execute(pool)
    .await?;
    Ok(issued)
}

/// Consumes the request the proof designates and returns its address.
/// Each step is one atomic statement: two concurrent attempts can neither both succeed nor exceed
/// the attempts allowed.
pub async fn redeem(pool: &PgPool, proof: &Proof) -> Result<Address, AuthError> {
    match proof {
        Proof::Link { token } => redeem_link(pool, token).await,
        Proof::Code { request_id, code } => redeem_code(pool, *request_id, code).await,
    }
}

async fn redeem_link(pool: &PgPool, token: &str) -> Result<Address, AuthError> {
    let token_hash = secret::digest(token);
    let address = sqlx::query_as!(
        Address,
        "UPDATE login_tokens SET used_at = now()
         WHERE token_hash = $1 AND used_at IS NULL AND expires_at > now()
         RETURNING email, mailbox",
        token_hash
    )
    .fetch_optional(pool)
    .await?;
    if let Some(address) = address {
        return Ok(address);
    }
    let unused = sqlx::query_scalar!(
        r#"SELECT used_at IS NULL AS "unused!" FROM login_tokens WHERE token_hash = $1"#,
        token_hash
    )
    .fetch_optional(pool)
    .await?;
    Err(refusal(unused == Some(true)))
}

async fn redeem_code(pool: &PgPool, request_id: Uuid, code: &str) -> Result<Address, AuthError> {
    let address = sqlx::query_as!(
        Address,
        "UPDATE login_tokens SET used_at = now()
         WHERE request_id = $1 AND code_hash = $2 AND used_at IS NULL AND wrong_codes < $3 AND expires_at > now()
         RETURNING email, mailbox",
        request_id,
        secret::digest(code),
        MAX_WRONG_CODES
    )
    .fetch_optional(pool)
    .await?;
    match address {
        Some(address) => Ok(address),
        None => Err(count_wrong_code(pool, request_id).await?),
    }
}

/// The fifth wrong code locks this request's code: the answer becomes `invalid_link`, ask for a new one.
async fn count_wrong_code(pool: &PgPool, request_id: Uuid) -> Result<AuthError, sqlx::Error> {
    let counted = sqlx::query_scalar!(
        "UPDATE login_tokens SET wrong_codes = wrong_codes + 1
         WHERE request_id = $1 AND used_at IS NULL AND wrong_codes < $2 AND expires_at > now()
         RETURNING wrong_codes",
        request_id,
        MAX_WRONG_CODES
    )
    .fetch_optional(pool)
    .await?;
    if let Some(wrong_codes) = counted {
        return Ok(if wrong_codes < MAX_WRONG_CODES {
            AuthError::InvalidCode
        } else {
            AuthError::InvalidLink
        });
    }
    let usable = sqlx::query_scalar!(
        r#"SELECT used_at IS NULL AND wrong_codes < $2 AS "usable!" FROM login_tokens WHERE request_id = $1"#,
        request_id,
        MAX_WRONG_CODES
    )
    .fetch_optional(pool)
    .await?;
    Ok(refusal(usable == Some(true)))
}

/// Why a request that signed nobody in did not: only its age is wrong, or it can never serve.
fn refusal(only_expired: bool) -> AuthError {
    if only_expired {
        AuthError::ExpiredLink
    } else {
        AuthError::InvalidLink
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

//! The sign-in rules, against a real Postgres (`#[sqlx::test]` gives each test its own database).

use sqlx::PgPool;
use uuid::Uuid;

use crate::auth::address::Address;
use crate::auth::error::AuthError;
use crate::auth::magic_link::{self, IssuedLink, MAX_WRONG_CODES, Proof};
use crate::auth::secret;

fn camille() -> Address {
    Address::parse("camille+souffle@example.fr").unwrap()
}

async fn issue(pool: &PgPool) -> IssuedLink {
    magic_link::issue(pool, &camille(), uuid::Uuid::new_v4()).await.unwrap()
}

fn link(issued: &IssuedLink) -> Proof {
    Proof::Link {
        token: issued.token.clone(),
    }
}

fn code(issued: &IssuedLink) -> Proof {
    Proof::Code {
        request_id: issued.request_id,
        code: issued.code.clone(),
    }
}

fn wrong_code(issued: &IssuedLink) -> Proof {
    let wrong = (issued.code.parse::<u32>().unwrap() + 1) % 1_000_000;
    Proof::Code {
        request_id: issued.request_id,
        code: format!("{wrong:06}"),
    }
}

async fn expire_all(pool: &PgPool) {
    sqlx::query("UPDATE login_tokens SET expires_at = now() - interval '1 second'")
        .execute(pool)
        .await
        .unwrap();
}

#[sqlx::test]
async fn a_link_signs_in_once(pool: PgPool) {
    let issued = issue(&pool).await;

    assert_eq!(magic_link::redeem(&pool, &link(&issued)).await.unwrap(), camille());
    assert!(matches!(
        magic_link::redeem(&pool, &link(&issued)).await,
        Err(AuthError::InvalidLink)
    ));
}

#[sqlx::test]
async fn the_code_signs_in_once_and_burns_the_link(pool: PgPool) {
    let issued = issue(&pool).await;

    assert_eq!(magic_link::redeem(&pool, &code(&issued)).await.unwrap(), camille());
    for proof in [code(&issued), link(&issued)] {
        assert!(matches!(
            magic_link::redeem(&pool, &proof).await,
            Err(AuthError::InvalidLink)
        ));
    }
}

#[sqlx::test]
async fn an_unknown_link_or_request_is_refused(pool: PgPool) {
    let forged = [
        Proof::Link {
            token: secret::random_token(),
        },
        Proof::Code {
            request_id: Uuid::new_v4(),
            code: "123456".to_owned(),
        },
    ];

    for proof in forged {
        assert!(matches!(
            magic_link::redeem(&pool, &proof).await,
            Err(AuthError::InvalidLink)
        ));
    }
}

#[sqlx::test]
async fn an_expired_link_or_code_is_refused(pool: PgPool) {
    let issued = issue(&pool).await;
    expire_all(&pool).await;

    for proof in [link(&issued), code(&issued)] {
        assert!(matches!(
            magic_link::redeem(&pool, &proof).await,
            Err(AuthError::ExpiredLink)
        ));
    }
}

#[sqlx::test]
async fn a_link_lives_fifteen_minutes(pool: PgPool) {
    issue(&pool).await;

    let lifetime: f64 =
        sqlx::query_scalar("SELECT EXTRACT(EPOCH FROM expires_at - created_at)::float8 FROM login_tokens")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert!((lifetime - 15.0 * 60.0).abs() < 1.0, "lifetime was {lifetime} s");
}

#[sqlx::test]
async fn a_wrong_code_is_refused_and_the_right_one_still_works(pool: PgPool) {
    let issued = issue(&pool).await;

    assert!(matches!(
        magic_link::redeem(&pool, &wrong_code(&issued)).await,
        Err(AuthError::InvalidCode)
    ));
    assert_eq!(magic_link::redeem(&pool, &code(&issued)).await.unwrap(), camille());
}

#[sqlx::test]
async fn five_wrong_codes_lock_the_code_and_never_the_link(pool: PgPool) {
    let issued = issue(&pool).await;

    for _ in 1..MAX_WRONG_CODES {
        assert!(matches!(
            magic_link::redeem(&pool, &wrong_code(&issued)).await,
            Err(AuthError::InvalidCode)
        ));
    }
    for proof in [wrong_code(&issued), code(&issued)] {
        assert!(matches!(
            magic_link::redeem(&pool, &proof).await,
            Err(AuthError::InvalidLink)
        ));
    }
    assert_eq!(magic_link::redeem(&pool, &link(&issued)).await.unwrap(), camille());
}

#[sqlx::test]
async fn a_code_works_only_with_its_own_request(pool: PgPool) {
    let asked = issue(&pool).await;
    let other = issue(&pool).await;
    let mixed = Proof::Code {
        request_id: other.request_id,
        code: asked.code.clone(),
    };

    // Une chance sur un million que les deux codes soient les mêmes.
    assert!(asked.code == other.code || magic_link::redeem(&pool, &mixed).await.is_err());
    assert_eq!(magic_link::redeem(&pool, &code(&asked)).await.unwrap(), camille());
}

#[sqlx::test]
async fn only_hashes_are_stored(pool: PgPool) {
    let issued = issue(&pool).await;

    let (token_hash, code_hash): (Vec<u8>, Vec<u8>) = sqlx::query_as("SELECT token_hash, code_hash FROM login_tokens")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(token_hash, secret::digest(&issued.token));
    assert_eq!(code_hash, secret::digest(&issued.code));
    assert_eq!(issued.token.len(), 64, "256 bits, hex-encoded");
}

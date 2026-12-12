//! The sign-in rules, against a real Postgres (`#[sqlx::test]` gives each test its own database).

use sqlx::PgPool;

use crate::auth::error::AuthError;
use crate::auth::magic_link::{self, IssuedLink, MAX_CODE_ATTEMPTS, Proof};
use crate::auth::secret;

const EMAIL: &str = "camille@example.fr";

fn link(issued: &IssuedLink) -> Proof {
    Proof::Link {
        token: issued.token.clone(),
    }
}

fn code(code: &str) -> Proof {
    Proof::Code {
        email: EMAIL.to_owned(),
        code: code.to_owned(),
    }
}

fn wrong_code(issued: &IssuedLink) -> String {
    let wrong = (issued.code.parse::<u32>().unwrap() + 1) % 1_000_000;
    format!("{wrong:06}")
}

async fn expire_all(pool: &PgPool) {
    sqlx::query("UPDATE login_tokens SET expires_at = now() - interval '1 second'")
        .execute(pool)
        .await
        .unwrap();
}

#[sqlx::test]
async fn a_link_signs_in_once(pool: PgPool) {
    let issued = magic_link::issue(&pool, EMAIL).await.unwrap();

    assert_eq!(magic_link::redeem(&pool, &link(&issued)).await.unwrap(), EMAIL);
    assert!(matches!(
        magic_link::redeem(&pool, &link(&issued)).await,
        Err(AuthError::InvalidLink)
    ));
}

#[sqlx::test]
async fn the_code_signs_in_once_and_burns_the_link(pool: PgPool) {
    let issued = magic_link::issue(&pool, EMAIL).await.unwrap();

    assert_eq!(magic_link::redeem(&pool, &code(&issued.code)).await.unwrap(), EMAIL);
    assert!(matches!(
        magic_link::redeem(&pool, &code(&issued.code)).await,
        Err(AuthError::InvalidLink)
    ));
    assert!(matches!(
        magic_link::redeem(&pool, &link(&issued)).await,
        Err(AuthError::InvalidLink)
    ));
}

#[sqlx::test]
async fn an_unknown_link_is_refused(pool: PgPool) {
    let forged = Proof::Link {
        token: secret::random_token(),
    };

    assert!(matches!(
        magic_link::redeem(&pool, &forged).await,
        Err(AuthError::InvalidLink)
    ));
}

#[sqlx::test]
async fn an_expired_link_or_code_is_refused(pool: PgPool) {
    let issued = magic_link::issue(&pool, EMAIL).await.unwrap();
    expire_all(&pool).await;

    assert!(matches!(
        magic_link::redeem(&pool, &link(&issued)).await,
        Err(AuthError::ExpiredLink)
    ));
    assert!(matches!(
        magic_link::redeem(&pool, &code(&issued.code)).await,
        Err(AuthError::ExpiredLink)
    ));
}

#[sqlx::test]
async fn a_link_lives_fifteen_minutes(pool: PgPool) {
    magic_link::issue(&pool, EMAIL).await.unwrap();

    let lifetime: f64 =
        sqlx::query_scalar("SELECT EXTRACT(EPOCH FROM expires_at - created_at)::float8 FROM login_tokens")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert!((lifetime - 15.0 * 60.0).abs() < 1.0, "lifetime was {lifetime} s");
}

#[sqlx::test]
async fn a_wrong_code_is_refused_and_the_right_one_still_works(pool: PgPool) {
    let issued = magic_link::issue(&pool, EMAIL).await.unwrap();

    assert!(matches!(
        magic_link::redeem(&pool, &code(&wrong_code(&issued))).await,
        Err(AuthError::InvalidCode)
    ));
    assert_eq!(magic_link::redeem(&pool, &code(&issued.code)).await.unwrap(), EMAIL);
}

#[sqlx::test]
async fn five_wrong_codes_lock_the_token(pool: PgPool) {
    let issued = magic_link::issue(&pool, EMAIL).await.unwrap();
    let wrong = wrong_code(&issued);

    for _ in 1..MAX_CODE_ATTEMPTS {
        assert!(matches!(
            magic_link::redeem(&pool, &code(&wrong)).await,
            Err(AuthError::InvalidCode)
        ));
    }
    // La cinquième erreur verrouille : le lien et le bon code ne servent plus.
    assert!(matches!(
        magic_link::redeem(&pool, &code(&wrong)).await,
        Err(AuthError::InvalidLink)
    ));
    assert!(matches!(
        magic_link::redeem(&pool, &code(&issued.code)).await,
        Err(AuthError::InvalidLink)
    ));
    assert!(matches!(
        magic_link::redeem(&pool, &link(&issued)).await,
        Err(AuthError::InvalidLink)
    ));
}

#[sqlx::test]
async fn a_code_for_an_address_without_request_is_refused(pool: PgPool) {
    assert!(matches!(
        magic_link::redeem(&pool, &code("123456")).await,
        Err(AuthError::InvalidCode)
    ));
}

#[sqlx::test]
async fn only_hashes_are_stored(pool: PgPool) {
    let issued = magic_link::issue(&pool, EMAIL).await.unwrap();

    let (token_hash, code_hash): (Vec<u8>, Vec<u8>) = sqlx::query_as("SELECT token_hash, code_hash FROM login_tokens")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(token_hash, secret::digest(&issued.token));
    assert_eq!(code_hash, secret::digest(&issued.code));
    assert_eq!(issued.token.len(), 64, "256 bits, hex-encoded");
}

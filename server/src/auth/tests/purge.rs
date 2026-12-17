//! The daily purge of sign-in tokens: only those expired for more than a day go.

use sqlx::PgPool;

use crate::auth::address::Address;
use crate::auth::magic_link;

async fn expire_by_email(pool: &PgPool, email: &str, ago: &str) {
    sqlx::query("UPDATE login_tokens SET expires_at = now() - $2::text::interval WHERE email = $1")
        .bind(email)
        .bind(ago)
        .execute(pool)
        .await
        .unwrap();
}

async fn remaining(pool: &PgPool) -> Vec<String> {
    sqlx::query_scalar("SELECT email FROM login_tokens ORDER BY email")
        .fetch_all(pool)
        .await
        .unwrap()
}

#[sqlx::test]
async fn only_tokens_expired_for_more_than_a_day_are_purged(pool: PgPool) {
    for email in ["ancien@example.fr", "recent@example.fr", "vivant@example.fr"] {
        magic_link::issue(&pool, &Address::parse(email).unwrap(), uuid::Uuid::new_v4())
            .await
            .unwrap();
    }
    expire_by_email(&pool, "ancien@example.fr", "25 hours").await;
    expire_by_email(&pool, "recent@example.fr", "1 hour").await;

    let purged = magic_link::purge_expired(&pool).await.unwrap();

    assert_eq!(purged, 1);
    assert_eq!(remaining(&pool).await, ["recent@example.fr", "vivant@example.fr"]);
}

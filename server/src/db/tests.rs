//! Fix-forward rollback: the previous image must start on a schema migrated by a newer one.

use sqlx::PgPool;

use super::migrate;
use crate::auth::account;
use crate::auth::address::Address;
use crate::auth::trial_history::HistoryKey;

/// What a newer release leaves behind: a migration this binary does not know, and its column.
async fn apply_a_future_migration(pool: &PgPool) {
    sqlx::query("ALTER TABLE accounts ADD COLUMN added_by_a_newer_release text")
        .execute(pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO _sqlx_migrations (version, description, success, checksum, execution_time)
         VALUES (99991231000000, 'added by a newer release', true, '\\x00', 0)",
    )
    .execute(pool)
    .await
    .unwrap();
}

#[sqlx::test(migrations = false)]
async fn an_older_binary_starts_on_a_newer_schema(pool: PgPool) {
    migrate(&pool).await.unwrap();
    apply_a_future_migration(&pool).await;

    migrate(&pool).await.expect("unknown migrations are ignored");

    // Et ses requêtes marchent encore sur ce schéma.
    let mut conn = pool.acquire().await.unwrap();
    let key = HistoryKey::new("a-key-for-the-tests-of-32-characters").unwrap();
    let address = Address::parse("camille@example.fr").unwrap();
    let account = account::create(&mut conn, &key, &address).await.unwrap();
    assert!(account::find(&pool, account.id).await.unwrap().is_some());
}

#[sqlx::test(migrations = false)]
async fn sqlx_refuses_unknown_migrations_by_default(pool: PgPool) {
    migrate(&pool).await.unwrap();
    apply_a_future_migration(&pool).await;

    // Le réglage testé ci-dessus est bien ce qui fait la différence.
    assert!(sqlx::migrate!().run(&pool).await.is_err());
}

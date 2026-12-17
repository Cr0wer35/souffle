//! Fix-forward rollback: the previous image must start on a schema migrated by a newer one.

use sqlx::PgPool;

use super::migrate;
use crate::admin::reply;
use crate::auth::account;
use crate::auth::address::Address;
use crate::auth::source::DETAIL_MAX_CHARS;
use crate::auth::trial_history::HistoryKey;
use crate::feedback::record::DICTATION_MAX;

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

/// The columns of any length that nothing bounds. The api's role writes in every table but sqlx's own
/// (`deploy/postgres-init.sh`), and `pg_dump` holds a value whole in memory: one that is too long ends every dump.
/// For a list, how many it holds too: empty ones weigh nothing once joined.
async fn unbounded_columns(pool: &PgPool) -> Vec<String> {
    sqlx::query_scalar(
        r"SELECT c.relname || '.' || a.attname
          FROM pg_class c JOIN pg_attribute a ON a.attrelid = c.oid JOIN pg_type t ON t.oid = a.atttypid
          WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') AND c.relname <> '_sqlx_migrations'
              AND a.attnum > 0 AND NOT a.attisdropped AND t.typlen < 0
              AND NOT EXISTS (
                  SELECT FROM pg_constraint k, pg_get_constraintdef(k.oid) AS said
                  WHERE k.conrelid = c.oid AND k.contype = 'c' AND k.convalidated AND CASE t.typcategory
                      WHEN 'A' THEN said ~ format('cardinality\(%s\) <= \d', a.attname)
                          AND said ~ format('octet_length\(array_to_string\(%s, [^)]*\)\) <= \d', a.attname)
                      ELSE said ~ format('(octet|char)_length\(\(*%s\)+(::text\))? <= \d', a.attname) END)
          ORDER BY 1",
    )
    .fetch_all(pool)
    .await
    .unwrap()
}

#[sqlx::test]
async fn every_column_the_api_writes_has_a_limit(pool: PgPool) {
    assert_eq!(unbounded_columns(&pool).await, Vec::<String>::new());

    // Et une colonne ajoutée sans limite est bien vue.
    sqlx::raw_sql("ALTER TABLE accounts ADD COLUMN anything text, ADD COLUMN list text[], ADD COLUMN free jsonb")
        .execute(&pool)
        .await
        .unwrap();
    assert_eq!(
        unbounded_columns(&pool).await,
        ["accounts.anything", "accounts.free", "accounts.list"]
    );
}

/// The migration that set the limits (`no_text_without_a_limit`).
const LIMITS: i64 = 20261217090000;

/// The longest texts the api accepts, in the characters that weigh the most, written before there was any limit.
#[sqlx::test(migrations = false)]
async fn the_limits_hold_over_all_the_api_accepts(pool: PgPool) {
    let mut before = sqlx::migrate!();
    before.migrations = before.iter().filter(|one| one.version < LIMITS).cloned().collect();
    before.run(&pool).await.unwrap();
    let heaviest = |chars: usize| "🎙".repeat(chars);
    let feedback: uuid::Uuid = sqlx::query_scalar(
        "INSERT INTO feedback (kind, message, heard, written, app_version, os_version)
         VALUES ('dictation', $1, $2, $2, $3, $3) RETURNING id",
    )
    .bind(heaviest(2000))
    .bind(heaviest(DICTATION_MAX))
    .bind(heaviest(32))
    .fetch_one(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO feedback_replies (feedback_id, body, sent_by) VALUES ($1, $2, $3)")
        .bind(feedback)
        .bind(heaviest(reply::MAX_CHARS))
        .bind("a".repeat(254))
        .execute(&pool)
        .await
        .unwrap();
    let account: uuid::Uuid = sqlx::query_scalar(
        "INSERT INTO accounts (email, mailbox, trial_ends_at, source, source_detail)
         VALUES ($1, $1, now(), 'other', $2) RETURNING id",
    )
    .bind("a".repeat(254))
    .bind(heaviest(DETAIL_MAX_CHARS))
    .fetch_one(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO sessions (account_id, token_hash, device_name, app_version) VALUES ($1, $2, $3, $4)")
        .bind(account)
        .bind(vec![0_u8; 32])
        .bind(heaviest(100))
        .bind(heaviest(32))
        .execute(&pool)
        .await
        .unwrap();

    migrate(&pool).await.expect("rows already there are within the limits");

    let refused = sqlx::query("UPDATE feedback SET message = repeat('x', 16001)")
        .execute(&pool)
        .await
        .unwrap_err();
    assert!(refused.as_database_error().unwrap().is_check_violation());
}

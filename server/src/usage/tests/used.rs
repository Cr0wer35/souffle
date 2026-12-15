//! What an account used, from `usage_events`: the Europe/Paris day or a week, what counts and what does not.

use sqlx::PgPool;
use time::OffsetDateTime;
use time::macros::datetime;
use uuid::Uuid;

use crate::usage::quota::Span;
use crate::usage::used;

async fn account(pool: &PgPool) -> Uuid {
    sqlx::query_scalar(
        "INSERT INTO accounts (email, mailbox, trial_ends_at) VALUES ('c@example.fr', 'c@example.fr', now()) RETURNING id",
    )
        .fetch_one(pool)
        .await
        .unwrap()
}

struct Row<'a> {
    kind: &'a str,
    at: OffsetDateTime,
    allowed: Option<i32>,
    reported: Option<i32>,
    status: &'a str,
}

async fn insert(pool: &PgPool, account_id: Uuid, row: Row<'_>) {
    sqlx::query(
        "INSERT INTO usage_events (account_id, kind, seconds_allowed, seconds_reported, status, at)
         VALUES ($1, $2, $3, $4, $5, $6)",
    )
    .bind(account_id)
    .bind(row.kind)
    .bind(row.allowed)
    .bind(row.reported)
    .bind(row.status)
    .bind(row.at)
    .execute(pool)
    .await
    .unwrap();
}

fn dictation(at: OffsetDateTime, reported: Option<i32>) -> Row<'static> {
    Row {
        kind: "dictation",
        at,
        allowed: Some(600),
        reported,
        status: "ok",
    }
}

#[sqlx::test]
async fn the_day_starts_at_midnight_in_paris_in_winter(pool: PgPool) {
    let id = account(&pool).await;
    // 23:59 à Paris le 15 janvier (UTC+1), puis 00:30 le 16.
    insert(&pool, id, dictation(datetime!(2026-01-15 22:59 UTC), Some(100))).await;
    insert(&pool, id, dictation(datetime!(2026-01-15 23:30 UTC), Some(40))).await;

    let today = used::read(
        &mut pool.acquire().await.unwrap(),
        id,
        Span::Day,
        datetime!(2026-01-16 08:00 UTC),
    )
    .await
    .unwrap();

    assert_eq!(today.dictation.seconds, 40);
    assert_eq!(today.resets_at, datetime!(2026-01-16 23:00 UTC));
}

#[sqlx::test]
async fn the_day_starts_at_midnight_in_paris_in_summer(pool: PgPool) {
    let id = account(&pool).await;
    // 23:30 à Paris le 30 juin (UTC+2), puis 00:30 le 1er juillet.
    insert(&pool, id, dictation(datetime!(2026-06-30 21:30 UTC), Some(100))).await;
    insert(&pool, id, dictation(datetime!(2026-06-30 22:30 UTC), Some(40))).await;

    let today = used::read(
        &mut pool.acquire().await.unwrap(),
        id,
        Span::Day,
        datetime!(2026-07-01 21:30 UTC),
    )
    .await
    .unwrap();

    assert_eq!(today.dictation.seconds, 40);
    assert_eq!(today.resets_at, datetime!(2026-07-01 22:00 UTC));
}

#[sqlx::test]
async fn an_unreported_token_counts_in_full(pool: PgPool) {
    let id = account(&pool).await;
    let now = datetime!(2026-12-12 10:00 UTC);
    insert(&pool, id, dictation(datetime!(2026-12-12 09:40 UTC), None)).await;
    insert(&pool, id, dictation(datetime!(2026-12-12 09:59 UTC), None)).await;
    insert(&pool, id, dictation(datetime!(2026-12-12 09:00 UTC), Some(30))).await;

    let today = used::read(&mut pool.acquire().await.unwrap(), id, Span::Day, now)
        .await
        .unwrap();

    assert_eq!(today.dictation.seconds, 600 + 600 + 30);
    assert_eq!(today.dictation.tokens, 3);
}

#[sqlx::test]
async fn refusals_and_failures_are_not_counted(pool: PgPool) {
    let id = account(&pool).await;
    let now = datetime!(2026-12-12 10:00 UTC);
    for status in [
        "upstream_unavailable",
        "weekly_limit_reached",
        "daily_limit_reached",
        "rate_limited",
    ] {
        insert(
            &pool,
            id,
            Row {
                status,
                ..dictation(datetime!(2026-12-12 09:00 UTC), None)
            },
        )
        .await;
    }

    let today = used::read(&mut pool.acquire().await.unwrap(), id, Span::Day, now)
        .await
        .unwrap();

    assert_eq!(today.dictation.seconds, 0);
    assert_eq!(today.dictation.tokens, 0);
}

#[sqlx::test]
async fn meeting_streams_and_active_meeting_tokens(pool: PgPool) {
    let id = account(&pool).await;
    // 02:00 à Paris le 12 décembre.
    let now = datetime!(2026-12-12 01:00 UTC);
    let meeting = |kind, at, reported| Row {
        kind,
        at,
        allowed: Some(4 * 3600),
        reported,
        status: "ok",
    };
    insert(
        &pool,
        id,
        meeting("meeting_mic", datetime!(2026-12-12 00:00 UTC), Some(1800)),
    )
    .await;
    insert(&pool, id, meeting("meeting_mic", datetime!(2026-12-12 00:30 UTC), None)).await;
    insert(
        &pool,
        id,
        meeting("meeting_system", datetime!(2026-12-12 00:30 UTC), None),
    )
    .await;
    // 23:50 à Paris la veille : la socket peut encore être ouverte, active, mais comptée sur la veille.
    insert(
        &pool,
        id,
        meeting("meeting_system", datetime!(2026-12-11 22:50 UTC), None),
    )
    .await;
    // Une réunion de la veille terminée depuis longtemps : plus active.
    insert(&pool, id, meeting("meeting_mic", datetime!(2026-12-11 12:00 UTC), None)).await;

    let today = used::read(&mut pool.acquire().await.unwrap(), id, Span::Day, now)
        .await
        .unwrap();

    assert_eq!(today.meeting_mic.seconds, 1800 + 4 * 3600);
    assert_eq!(today.meeting_mic.tokens, 2);
    assert_eq!(today.meeting_system.seconds, 4 * 3600);
    assert_eq!(today.active_meeting_tokens, 3);
}

#[sqlx::test]
async fn text_counts_what_it_cost_even_when_the_answer_failed(pool: PgPool) {
    let id = account(&pool).await;
    sqlx::query(
        "INSERT INTO usage_events (account_id, kind, cost_microdollars, status, at) VALUES
         ($1, 'messages', 600, 'ok', '2026-12-12 09:00Z'),
         ($1, 'messages', 24000, 'upstream_unavailable', '2026-12-12 09:20Z'),
         ($1, 'messages', 5000, 'ok', '2026-12-11 09:20Z')",
    )
    .bind(id)
    .execute(&pool)
    .await
    .unwrap();

    let today = used::read(
        &mut pool.acquire().await.unwrap(),
        id,
        Span::Day,
        datetime!(2026-12-12 10:00 UTC),
    )
    .await
    .unwrap();

    assert_eq!(today.text_microdollars, 600 + 24_000);
    assert_eq!(today.dictation.tokens, 0, "messages are not transcription tokens");
}

#[sqlx::test]
async fn a_week_runs_from_one_instant_to_another(pool: PgPool) {
    let id = account(&pool).await;
    let starts_at = datetime!(2026-12-09 14:32 UTC);
    let resets_at = datetime!(2026-12-16 14:32 UTC);
    insert(&pool, id, dictation(starts_at - time::Duration::seconds(1), Some(100))).await;
    insert(&pool, id, dictation(starts_at, Some(40))).await;
    insert(&pool, id, dictation(datetime!(2026-12-13 09:00 UTC), Some(50))).await;
    insert(&pool, id, dictation(resets_at, Some(200))).await;

    let week = Span::Week { starts_at, resets_at };
    let used = used::read(&mut pool.acquire().await.unwrap(), id, week, resets_at)
        .await
        .unwrap();

    assert_eq!(used.dictation.seconds, 90);
    assert_eq!(used.resets_at, resets_at);
    assert!(used.by_the_week);
}

/// Two calls at once: the one that starts the week is served first, although the other one arrived before it.
#[sqlx::test]
async fn a_call_that_waited_for_the_start_of_the_week_counts_in_it(pool: PgPool) {
    let id = account(&pool).await;
    let mut waiting = pool.begin().await.unwrap();
    sqlx::query("SELECT now()").execute(&mut *waiting).await.unwrap();
    let starts_at: OffsetDateTime = sqlx::query_scalar("SELECT now()").fetch_one(&pool).await.unwrap();

    sqlx::query(
        "INSERT INTO usage_events (account_id, kind, seconds_allowed, status) VALUES ($1, 'dictation', 60, 'ok')",
    )
    .bind(id)
    .execute(&mut *waiting)
    .await
    .unwrap();
    waiting.commit().await.unwrap();

    let resets_at = starts_at + time::Duration::days(7);
    let week = Span::Week { starts_at, resets_at };
    let used = used::read(&mut pool.acquire().await.unwrap(), id, week, starts_at)
        .await
        .unwrap();
    assert_eq!(used.dictation.seconds, 60);
}

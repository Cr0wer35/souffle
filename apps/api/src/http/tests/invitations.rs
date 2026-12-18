//! Invitations: an admin makes a personal link, the friend gives his address on the site's page, and his first sign-in
//! with it brings three months.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

use super::back_office::{FROM_US, browse, cookie, json_of, read};
use super::windows::{FORM, form, landed};
use super::{Answer, Api, SITE_URL, count, session_body, sql, until};
use crate::auth::site_form::{MAILS_PER_MAILBOX_PER_DAY, POSTS_PER_NETWORK_PER_HOUR};
use crate::auth::trial_history::HistoryKey;
use crate::auth::{invitation, secret};
use crate::email::Email;

const INVITATIONS: &str = "/v1/admin/invitations";
const INVITED: &str = "Vos trois mois de Souffle";

impl Api {
    /// The site's form, as its page posts it.
    async fn give(&self, code: &str, email: &str) -> Answer {
        let body = form(&[("code", code), ("email", email), ("website", "")]);
        self.post_raw("/v1/invitations", Some(FORM), body).await
    }

    fn invitations_sent(&self) -> Vec<Email> {
        let sent = self.mailer.sent.lock().unwrap();
        sent.iter().filter(|email| email.subject == INVITED).cloned().collect()
    }
}

async fn make(api: &Api, cookie: &str, for_whom: &str) -> Value {
    let headers = [FROM_US, ("cookie", cookie)];
    let body = Some(json!({ "for_whom": for_whom }));
    let answer = browse(api, Method::POST, INVITATIONS, &headers, body).await;
    assert_eq!(answer.status(), StatusCode::CREATED);
    json_of(answer).await
}

fn code_of(made: &Value) -> String {
    let link = made["link"].as_str().unwrap();
    let prefix = format!("{SITE_URL}/invitation#");
    link.strip_prefix(&prefix)
        .unwrap_or_else(|| panic!("{link}"))
        .to_owned()
}

/// A server, and the code of an invitation made for Camille.
async fn invited(pool: &PgPool) -> (Api, String) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    let code = code_of(&make(&api, &cookie, "Camille").await);
    (api, code)
}

fn hash_of(mailbox: &str) -> Vec<u8> {
    let key = HistoryKey::new("a-key-for-the-tests-of-32-characters").unwrap();
    key.mac(format!("invitation:{mailbox}").as_bytes()).to_vec()
}

async fn kept(pool: &PgPool) -> String {
    sqlx::query_scalar("SELECT to_jsonb(i)::text FROM invitations i")
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn is_true(pool: &PgPool, query: &'static str) -> bool {
    sqlx::query_scalar(query).fetch_one(pool).await.unwrap()
}

async fn plan(api: &Api, session: &str) -> Value {
    api.call(Method::GET, "/v1/me", Some(session), None).await.body["plan"].clone()
}

/// The account's `free_until` is three months from the use of its invitation, and that use was just now.
async fn has_three_months(pool: &PgPool, email: &str) -> bool {
    sqlx::query_scalar(
        "SELECT a.free_until = i.used_at + interval '3 months' AND i.used_at > now() - interval '1 minute'
         FROM accounts a JOIN invitations i ON i.account_id = a.id WHERE a.email = $1",
    )
    .bind(email)
    .fetch_optional(pool)
    .await
    .unwrap()
    .unwrap_or(false)
}

/// `(action, reason, done_by)` of the support's lines on that account.
async fn actions_on(pool: &PgPool, email: &str) -> Vec<(String, String, String)> {
    sqlx::query_as(
        "SELECT l.action, l.reason, l.done_by FROM admin_actions l JOIN accounts a ON a.id = l.account_id
         WHERE a.email = $1",
    )
    .bind(email)
    .fetch_all(pool)
    .await
    .unwrap()
}

/// What `POST /v1/auth/session` answers for the last link sent.
async fn open_session(api: &Api) -> Answer {
    let (token, _) = api.last_secrets();
    let body = session_body(json!({ "token": token }));
    api.call(Method::POST, "/v1/auth/session", None, Some(body)).await
}

#[sqlx::test]
async fn an_admin_makes_a_link_whose_code_is_kept_only_as_a_digest(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;

    let made = make(&api, &cookie, " Camille ").await;

    let code = code_of(&made);
    assert!(secret::is_token(&code), "{code}");
    let expires_at = OffsetDateTime::parse(made["expires_at"].as_str().unwrap(), &Rfc3339).unwrap();
    let in_thirty_days = OffsetDateTime::now_utc() + time::Duration::days(30);
    assert!(
        (expires_at - in_thirty_days).abs() < time::Duration::minutes(1),
        "{expires_at}"
    );
    assert!(!kept(&pool).await.contains(&code));
    let by_digest: i64 = sqlx::query_scalar("SELECT count(*) FROM invitations WHERE code_hash = $1 AND made_by = $2")
        .bind(secret::digest(&code))
        .bind("mathis@example.fr")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(by_digest, 1);
    let list = read(&api, INVITATIONS, &cookie).await;
    let shown = list.as_array().unwrap();
    assert_eq!(shown.len(), 1);
    let mut fields: Vec<&str> = shown[0].as_object().unwrap().keys().map(String::as_str).collect();
    fields.sort_unstable();
    assert_eq!(
        fields,
        ["accepted_at", "created_at", "expires_at", "for_whom", "id", "used_at"]
    );
    assert_eq!(shown[0]["for_whom"], "Camille");
    assert_eq!(shown[0]["accepted_at"], Value::Null);
    assert_eq!(shown[0]["used_at"], Value::Null);
}

#[sqlx::test]
async fn only_an_admin_in_the_back_office_makes_or_sees_them(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    let body = || Some(json!({ "for_whom": "Camille" }));
    let with_cookie = [FROM_US, ("cookie", cookie.as_str())];

    for (headers, body, status) in [
        (&[FROM_US][..], body(), StatusCode::UNAUTHORIZED),
        (&[("cookie", cookie.as_str())][..], body(), StatusCode::FORBIDDEN),
        (
            &with_cookie[..],
            Some(json!({ "for_whom": " " })),
            StatusCode::BAD_REQUEST,
        ),
        (
            &with_cookie[..],
            Some(json!({ "for_whom": "a".repeat(101) })),
            StatusCode::BAD_REQUEST,
        ),
    ] {
        let answer = browse(&api, Method::POST, INVITATIONS, headers, body).await;
        assert_eq!(answer.status(), status, "{headers:?}");
    }
    let listed = browse(&api, Method::GET, INVITATIONS, &[], None).await;
    assert_eq!(listed.status(), StatusCode::UNAUTHORIZED);
    assert_eq!(count(&pool, "SELECT count(*) FROM invitations").await, 0);
}

#[sqlx::test]
async fn the_friend_gives_his_address_and_the_e_mail_goes_there(pool: PgPool) {
    let (api, code) = invited(&pool).await;

    let answer = api.give(&code, " Camille.M+souffle@Gmail.com ").await;

    assert_eq!(landed(&answer), "/invitation#merci");
    let sent = api.invitations_sent();
    assert_eq!(sent.len(), 1);
    assert_eq!(sent[0].to, "camille.m+souffle@gmail.com");
    assert!(
        sent[0].text.contains("curl -fsSL https://site.test/install.sh | bash"),
        "{}",
        sent[0].text
    );
    let hash: Option<Vec<u8>> = sqlx::query_scalar("SELECT mailbox_hash FROM invitations")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(hash, Some(hash_of("camillem@gmail.com")));
    assert!(!kept(&pool).await.contains("camille"));
    assert!(
        is_true(
            &pool,
            "SELECT accepted_at IS NOT NULL AND used_at IS NULL FROM invitations"
        )
        .await
    );
}

#[sqlx::test]
async fn an_unknown_used_or_expired_code_says_the_link_is_dead(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    for (code, why) in [
        ("".to_owned(), "none"),
        ("not-a-code".to_owned(), "not a code"),
        (secret::random_token(), "unknown"),
        (code.to_uppercase(), "another code"),
    ] {
        // Une adresse par essai : celles d'une même boîte sont comptées.
        let answer = api.give(&code, &format!("{}@example.fr", why.replace(' ', "."))).await;
        assert_eq!(landed(&answer), "/invitation#lien", "{why}");
    }

    sql(&pool, "UPDATE invitations SET expires_at = now() - interval '1 second'").await;
    assert_eq!(
        landed(&api.give(&code, "expired@example.fr").await),
        "/invitation#lien",
        "expired"
    );

    sql(
        &pool,
        "UPDATE invitations SET expires_at = now() + interval '1 day', used_at = now()",
    )
    .await;
    assert_eq!(
        landed(&api.give(&code, "used@example.fr").await),
        "/invitation#lien",
        "used"
    );

    assert!(api.invitations_sent().is_empty());
    assert!(
        is_true(
            &pool,
            "SELECT accepted_at IS NULL AND mailbox_hash IS NULL FROM invitations"
        )
        .await
    );
}

#[sqlx::test]
async fn thirty_days_to_accept_then_thirty_more_to_sign_in(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    sql(
        &pool,
        "UPDATE invitations SET created_at = now() - interval '29 days', expires_at = now() + interval '1 day'",
    )
    .await;

    assert_eq!(
        landed(&api.give(&code, "camille@example.fr").await),
        "/invitation#merci"
    );
    assert!(
        is_true(
            &pool,
            "SELECT expires_at > now() + interval '29 days 23 hours' FROM invitations"
        )
        .await
    );

    // Une autre adresse, plus tard : le délai pour se connecter ne bouge pas.
    sql(&pool, "UPDATE invitations SET expires_at = now() + interval '1 day'").await;
    assert_eq!(
        landed(&api.give(&code, "dominique@example.fr").await),
        "/invitation#merci"
    );
    assert!(is_true(&pool, "SELECT expires_at < now() + interval '2 days' FROM invitations").await);

    sql(&pool, "UPDATE invitations SET expires_at = now() - interval '1 second'").await;
    assert_eq!(landed(&api.give(&code, "camille@example.fr").await), "/invitation#lien");
}

#[sqlx::test]
async fn another_address_replaces_the_first_until_it_is_used(pool: PgPool) {
    let (api, code) = invited(&pool).await;

    assert_eq!(landed(&api.give(&code, "camile@example.fr").await), "/invitation#merci");
    assert_eq!(
        landed(&api.give(&code, "camille@example.fr").await),
        "/invitation#merci"
    );

    let hash: Option<Vec<u8>> = sqlx::query_scalar("SELECT mailbox_hash FROM invitations")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(hash, Some(hash_of("camille@example.fr")));
    let to: Vec<String> = api.invitations_sent().into_iter().map(|email| email.to).collect();
    assert_eq!(to, ["camile@example.fr", "camille@example.fr"]);
}

#[sqlx::test]
async fn the_form_counts_its_e_mails_and_ignores_robots(pool: PgPool) {
    let (api, code) = invited(&pool).await;

    let robot = form(&[
        ("code", &code),
        ("email", "camille@example.fr"),
        ("website", "http://spam.test"),
    ]);
    let answer = api.post_raw("/v1/invitations", Some(FORM), robot).await;
    assert_eq!(landed(&answer), "/invitation#merci");
    assert!(is_true(&pool, "SELECT accepted_at IS NULL FROM invitations").await);
    assert_eq!(landed(&api.give(&code, "camille").await), "/invitation#adresse");

    for _ in 0..MAILS_PER_MAILBOX_PER_DAY {
        assert_eq!(
            landed(&api.give(&code, "camille@example.fr").await),
            "/invitation#merci"
        );
    }
    assert_eq!(
        landed(&api.give(&code, "camille+x@example.fr").await),
        "/invitation#plus-tard"
    );
    assert_eq!(api.invitations_sent().len(), MAILS_PER_MAILBOX_PER_DAY as usize);

    let posted = MAILS_PER_MAILBOX_PER_DAY + 1;
    for n in posted..POSTS_PER_NETWORK_PER_HOUR {
        let answer = api.give(&code, &format!("ami{n}@example.fr")).await;
        assert_eq!(landed(&answer), "/invitation#merci");
    }
    assert_eq!(
        landed(&api.give(&code, "dernier@example.fr").await),
        "/invitation#plus-tard"
    );
}

#[sqlx::test]
async fn what_is_not_a_small_form_gets_the_api_error(pool: PgPool) {
    let (api, _) = invited(&pool).await;

    let answer = api
        .post_raw("/v1/invitations", Some("application/json"), "{}".to_owned())
        .await;

    assert_eq!(answer.status, StatusCode::BAD_REQUEST);
    let big = api.post_raw("/v1/invitations", Some(FORM), "a".repeat(5000)).await;
    assert_eq!(big.status, StatusCode::PAYLOAD_TOO_LARGE);
}

#[sqlx::test]
async fn a_new_account_gets_three_months_from_its_first_sign_in(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    api.give(&code, "camille@example.fr").await;
    assert_eq!(
        count(&pool, "SELECT count(*) FROM invitations WHERE used_at IS NOT NULL").await,
        0
    );

    api.request_link("Camille+mac@example.fr").await;
    let answer = open_session(&api).await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(answer.body["account"]["plan"], "friend");
    assert!(has_three_months(&pool, "camille+mac@example.fr").await);
    assert!(is_true(&pool, "SELECT mailbox_hash IS NULL FROM invitations").await);
    let line = (
        "invitation".to_owned(),
        "trois mois offerts".to_owned(),
        "mathis@example.fr".to_owned(),
    );
    assert_eq!(actions_on(&pool, "camille+mac@example.fr").await, [line]);
}

#[sqlx::test]
async fn an_existing_account_gets_them_as_soon_as_its_address_is_given(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    let session = api.sign_in("camille@example.fr").await;
    assert_eq!(plan(&api, &session).await, "trial");

    assert_eq!(
        landed(&api.give(&code, "camille@example.fr").await),
        "/invitation#merci"
    );

    assert_eq!(plan(&api, &session).await, "friend");
    assert!(has_three_months(&pool, "camille@example.fr").await);
    assert_eq!(actions_on(&pool, "camille@example.fr").await.len(), 1);
}

#[sqlx::test]
async fn a_longer_free_until_a_subscription_or_a_lifetime_offer_are_kept(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    let mut sessions = Vec::new();
    for email in ["ami@example.fr", "abonne@example.fr", "avie@example.fr"] {
        sessions.push(api.sign_in(email).await);
    }
    sql(
        &pool,
        "UPDATE accounts SET free_until = now() + interval '1 year' WHERE email = 'ami@example.fr'",
    )
    .await;
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, account_id, offer, state, ends_at, paid_until, lifetime_at)
         SELECT stripe_id, a.id, offer, state, ends_at, paid_until, lifetime_at FROM accounts a JOIN (VALUES
             ('abonne@example.fr', 'cus_1', 'month', 'active', now() + interval '9 days', now() + interval '9 days', NULL),
             ('avie@example.fr', 'cus_2', NULL, NULL, NULL, NULL, now())
         ) AS c (email, stripe_id, offer, state, ends_at, paid_until, lifetime_at) ON c.email = a.email",
    )
    .await;

    for email in ["ami@example.fr", "abonne@example.fr", "avie@example.fr"] {
        let code = code_of(&make(&api, &cookie, "Ami").await);
        assert_eq!(landed(&api.give(&code, email).await), "/invitation#merci");
    }

    assert!(
        is_true(
            &pool,
            "SELECT free_until > now() + interval '364 days' FROM accounts WHERE email = 'ami@example.fr'"
        )
        .await
    );
    let plans = [
        plan(&api, &sessions[0]).await,
        plan(&api, &sessions[1]).await,
        plan(&api, &sessions[2]).await,
    ];
    assert_eq!(plans, ["friend", "subscriber", "lifetime"]);
    assert_eq!(
        count(&pool, "SELECT count(*) FROM invitations WHERE used_at IS NOT NULL").await,
        3
    );
}

#[sqlx::test]
async fn another_address_gets_nothing(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    api.give(&code, "camille@example.fr").await;

    let session = api.sign_in("dominique@example.fr").await;

    assert_eq!(plan(&api, &session).await, "trial");
    assert!(
        is_true(
            &pool,
            "SELECT used_at IS NULL AND mailbox_hash IS NOT NULL FROM invitations"
        )
        .await
    );
    assert!(actions_on(&pool, "dominique@example.fr").await.is_empty());
}

#[sqlx::test]
async fn it_is_used_once(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    api.give(&code, "camille@example.fr").await;
    api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE accounts SET free_until = now() + interval '1 day'").await;

    api.sign_in("camille@example.fr").await;
    assert_eq!(landed(&api.give(&code, "camille@example.fr").await), "/invitation#lien");
    assert_eq!(
        landed(&api.give(&code, "dominique@example.fr").await),
        "/invitation#lien"
    );
    api.sign_in("dominique@example.fr").await;

    assert!(
        is_true(
            &pool,
            "SELECT free_until < now() + interval '2 days' FROM accounts WHERE email = 'camille@example.fr'"
        )
        .await
    );
    assert_eq!(
        count(&pool, "SELECT count(*) FROM accounts WHERE free_until IS NOT NULL").await,
        1
    );
    assert_eq!(count(&pool, "SELECT count(*) FROM admin_actions").await, 1);
}

#[sqlx::test]
async fn two_sign_ins_at_once_apply_it_once(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    api.give(&code, "camille@example.fr").await;
    let mut tokens = Vec::new();
    for _ in 0..2 {
        api.request_link("camille@example.fr").await;
        tokens.push(api.last_secrets().0);
    }

    let mut opening = tokio::task::JoinSet::new();
    for token in tokens {
        let body = session_body(json!({ "token": token }));
        opening.spawn(api.send_owned(api.request(Method::POST, "/v1/auth/session", None, Some(body))));
    }

    for status in opening.join_all().await {
        assert_eq!(status, StatusCode::OK);
    }
    assert!(has_three_months(&pool, "camille@example.fr").await);
    assert_eq!(actions_on(&pool, "camille@example.fr").await.len(), 1);
}

/// The address is given while the account is being made: the sign-in found nothing waiting, the form cannot see the
/// account yet. The sign-in looks again once it is recorded.
#[sqlx::test]
async fn the_account_made_while_its_address_is_given_gets_them(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    api.request_link("camille@example.fr").await;
    let (token, _) = api.last_secrets();
    // La connexion s'arrête juste avant d'ouvrir sa session : compte fait, rien d'enregistré.
    let mut holding = pool.begin().await.unwrap();
    sqlx::query("LOCK TABLE sessions IN SHARE MODE")
        .execute(&mut *holding)
        .await
        .unwrap();
    let body = session_body(json!({ "token": token }));
    let signing_in = tokio::spawn(api.send_owned(api.request(Method::POST, "/v1/auth/session", None, Some(body))));
    until("the sign-in waits on its session", async || {
        count(
            &pool,
            "SELECT count(*) FROM pg_locks WHERE NOT granted AND relation = 'sessions'::regclass
             AND database = (SELECT oid FROM pg_database WHERE datname = current_database())",
        )
        .await
            > 0
    })
    .await;

    assert_eq!(
        landed(&api.give(&code, "camille@example.fr").await),
        "/invitation#merci"
    );
    holding.commit().await.unwrap();

    assert_eq!(signing_in.await.unwrap(), StatusCode::OK);
    assert!(has_three_months(&pool, "camille@example.fr").await);
    assert_eq!(actions_on(&pool, "camille@example.fr").await.len(), 1);
}

fn end_notices(api: &Api) -> Vec<Email> {
    let sent = api.mailer.sent.lock().unwrap();
    let notices = sent
        .iter()
        .filter(|email| email.subject.starts_with("Vos trois mois de Souffle finissent"));
    notices.cloned().collect()
}

/// Camille signed in with the address she gave; her three months end in `days`.
async fn ending_in(pool: &PgPool, days: i32) -> Api {
    let (api, code) = invited(pool).await;
    api.give(&code, "camille@example.fr").await;
    api.sign_in("camille@example.fr").await;
    end_in(pool, days).await;
    api
}

/// As if the invitation had been used three months before that end.
async fn end_in(pool: &PgPool, days: i32) {
    sqlx::query(
        "WITH moved AS (
             UPDATE invitations SET used_at = now() - interval '3 months' + make_interval(days => $1)
             RETURNING account_id, used_at
         )
         UPDATE accounts a SET free_until = moved.used_at + interval '3 months' FROM moved WHERE a.id = moved.account_id",
    )
    .bind(days)
    .execute(pool)
    .await
    .unwrap();
}

#[sqlx::test]
async fn a_week_before_the_end_the_friend_is_told_once_per_end(pool: PgPool) {
    let api = ending_in(&pool, 8).await;
    invitation::every_night(&api.auth).await;
    assert!(end_notices(&api).is_empty(), "too early");

    end_in(&pool, 6).await;
    invitation::every_night(&api.auth).await;
    invitation::every_night(&api.auth).await;

    let notices = end_notices(&api);
    assert_eq!(notices.len(), 1);
    assert_eq!(notices[0].to, "camille@example.fr");
    let ends_on: String =
        sqlx::query_scalar("SELECT to_char((free_until AT TIME ZONE 'Europe/Paris')::date, 'FMDD') FROM accounts")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert!(
        notices[0].subject.contains(&format!("le {ends_on}")),
        "{}",
        notices[0].subject
    );
    assert!(
        notices[0].text.contains("https://site.test/tarifs"),
        "{}",
        notices[0].text
    );

    end_in(&pool, 5).await;
    invitation::every_night(&api.auth).await;
    assert_eq!(end_notices(&api).len(), 2, "another end");
}

#[sqlx::test]
async fn only_an_end_given_by_an_invitation_is_told(pool: PgPool) {
    let api = ending_in(&pool, 6).await;
    for (change, why) in [
        (
            "UPDATE accounts SET free_until = free_until + interval '1 day'",
            "moved by the support since",
        ),
        ("UPDATE accounts SET blocked_at = now()", "blocked"),
    ] {
        sql(&pool, "UPDATE accounts SET blocked_at = NULL").await;
        end_in(&pool, 6).await;
        sqlx::query(change).execute(&pool).await.unwrap();
        invitation::every_night(&api.auth).await;
        assert!(end_notices(&api).is_empty(), "{why}");
    }
    sql(&pool, "UPDATE accounts SET blocked_at = NULL").await;
    end_in(&pool, 6).await;
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, account_id, offer, state, ends_at, paid_until)
         SELECT 'cus_1', id, 'month', 'active', now() + interval '20 days', now() + interval '20 days' FROM accounts",
    )
    .await;
    invitation::every_night(&api.auth).await;
    assert!(end_notices(&api).is_empty(), "a subscriber");

    api.sign_in("testeur@example.fr").await;
    sql(
        &pool,
        "UPDATE accounts SET free_until = now() + interval '5 days' WHERE email = 'testeur@example.fr'",
    )
    .await;
    invitation::every_night(&api.auth).await;
    assert!(end_notices(&api).is_empty(), "free_until given by the support");
}

#[sqlx::test]
async fn an_end_notice_that_did_not_leave_is_sent_the_next_night(pool: PgPool) {
    let api = ending_in(&pool, 6).await;
    api.mailer.down.store(true, std::sync::atomic::Ordering::Relaxed);
    invitation::every_night(&api.auth).await;
    assert!(is_true(&pool, "SELECT end_warned_for IS NULL FROM invitations").await);

    api.mailer.down.store(false, std::sync::atomic::Ordering::Relaxed);
    invitation::every_night(&api.auth).await;

    assert_eq!(end_notices(&api).len(), 1);
    assert!(
        is_true(
            &pool,
            "SELECT i.end_warned_for = a.free_until FROM invitations i JOIN accounts a ON a.id = i.account_id"
        )
        .await
    );
}

#[sqlx::test]
async fn the_night_forgets_addresses_then_rows(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    let mut codes = Vec::new();
    for for_whom in ["waiting", "expired", "used long ago", "used", "never accepted"] {
        codes.push(code_of(&make(&api, &cookie, for_whom).await));
    }
    for (n, code) in codes.iter().enumerate() {
        api.give(code, &format!("ami{n}@example.fr")).await;
    }
    sqlx::raw_sql(
        "UPDATE invitations SET expires_at = now() - interval '1 hour' WHERE for_whom = 'expired';
         UPDATE invitations SET used_at = now() - interval '12 months' - interval '1 day', mailbox_hash = NULL
             WHERE for_whom = 'used long ago';
         UPDATE invitations SET used_at = now() - interval '11 months', mailbox_hash = NULL WHERE for_whom = 'used';
         UPDATE invitations SET expires_at = now() - interval '13 months', accepted_at = NULL, mailbox_hash = NULL
             WHERE for_whom = 'never accepted'",
    )
    .execute(&pool)
    .await
    .unwrap();

    invitation::every_night(&api.auth).await;

    let left: Vec<(String, bool)> =
        sqlx::query_as("SELECT for_whom, mailbox_hash IS NOT NULL FROM invitations ORDER BY for_whom")
            .fetch_all(&pool)
            .await
            .unwrap();
    let left: Vec<(&str, bool)> = left.iter().map(|(name, hash)| (name.as_str(), *hash)).collect();
    assert_eq!(left, [("expired", false), ("used", false), ("waiting", true)]);
}

#[sqlx::test]
async fn two_links_for_one_address_give_one_line_and_one_end_notice(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    let first = code_of(&make(&api, &cookie, "Camille").await);
    let second = code_of(&make(&api, &cookie, "Camille, encore").await);
    api.give(&first, "camille@example.fr").await;
    assert_eq!(
        landed(&api.give(&second, "camille@example.fr").await),
        "/invitation#merci"
    );

    api.sign_in("camille@example.fr").await;

    assert_eq!(actions_on(&pool, "camille@example.fr").await.len(), 1);
    assert_eq!(
        count(&pool, "SELECT count(*) FROM invitations WHERE used_at IS NOT NULL").await,
        1
    );
    assert_eq!(
        count(&pool, "SELECT count(*) FROM invitations WHERE mailbox_hash IS NOT NULL").await,
        0,
        "the first link gave its place to the second"
    );
    assert_eq!(
        landed(&api.give(&first, "camille@example.fr").await),
        "/invitation#lien"
    );

    end_in(&pool, 6).await;
    invitation::every_night(&api.auth).await;
    invitation::every_night(&api.auth).await;
    assert_eq!(end_notices(&api).len(), 1);
}

#[sqlx::test]
async fn codes_that_lead_nowhere_do_not_use_up_the_friends_e_mails(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    for _ in 0..MAILS_PER_MAILBOX_PER_DAY {
        let junk = secret::random_token();
        assert_eq!(landed(&api.give(&junk, "camille@example.fr").await), "/invitation#lien");
    }

    assert_eq!(
        landed(&api.give(&code, "camille@example.fr").await),
        "/invitation#merci"
    );
}

#[sqlx::test]
async fn an_account_that_used_an_invitation_can_still_be_deleted(pool: PgPool) {
    let (api, code) = invited(&pool).await;
    api.give(&code, "camille@example.fr").await;
    let session = api.sign_in("camille@example.fr").await;

    let deleted = api.call(Method::DELETE, "/v1/me", Some(&session), None).await;

    assert_eq!(deleted.status, StatusCode::NO_CONTENT);
    assert!(
        is_true(
            &pool,
            "SELECT account_id IS NULL AND used_at IS NOT NULL FROM invitations"
        )
        .await
    );
}

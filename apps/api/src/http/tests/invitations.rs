//! Invitations: an admin makes a personal link, the friend gives his address on the site's page, and his first sign-in
//! with it brings three months.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

use super::back_office::{FROM_US, browse, cookie, json_of, read};
use super::windows::{FORM, form, landed};
use super::{Answer, Api, SITE_URL, count, sql};
use crate::auth::secret;
use crate::auth::site_form::{MAILS_PER_MAILBOX_PER_DAY, POSTS_PER_NETWORK_PER_HOUR};
use crate::auth::trial_history::HistoryKey;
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
    key.keyed("invitation:", mailbox.as_bytes())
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

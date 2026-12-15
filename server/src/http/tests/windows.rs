//! « Souffle sur Windows »: the site's form, posted by a browser (no app version), and the links of its e-mail.

use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use sqlx::PgPool;

use super::{Answer, Api, SITE_URL, Setup, count, sql, test_caps};
use crate::auth::site_form::{MAILS_PER_MAILBOX_PER_DAY, POSTS_PER_NETWORK_PER_HOUR};
use crate::windows::waitlist;

pub const FORM: &str = "application/x-www-form-urlencoded";

/// `application/x-www-form-urlencoded`, as a browser writes it.
pub fn form(fields: &[(&str, &str)]) -> String {
    let encode = |value: &str| {
        value
            .bytes()
            .map(|byte| match byte {
                b'a'..=b'z' | b'A'..=b'Z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'*' => (byte as char).to_string(),
                b' ' => "+".to_owned(),
                _ => format!("%{byte:02X}"),
            })
            .collect::<String>()
    };
    fields
        .iter()
        .map(|(name, value)| format!("{name}={}", encode(value)))
        .collect::<Vec<_>>()
        .join("&")
}

impl Api {
    /// A browser's post: no `X-Souffle-Version`, no session.
    pub async fn post_raw(&self, path: &str, content_type: Option<&str>, body: String) -> Answer {
        let mut request = Request::builder().method(Method::POST).uri(path);
        if let Some(content_type) = content_type {
            request = request.header("content-type", content_type);
        }
        self.send(request.body(Body::from(body)).unwrap()).await
    }

    async fn join(&self, email: &str, phone: &str) -> Answer {
        let body = form(&[("email", email), ("phone", phone), ("website", "")]);
        self.post_raw("/v1/windows", Some(FORM), body).await
    }

    pub async fn open(&self, path: &str) -> Answer {
        self.send(Request::builder().uri(path).body(Body::empty()).unwrap())
            .await
    }

    /// The button of the page the link opens.
    async fn press(&self, what: &str, token: &str) -> Answer {
        let body = form(&[("token", token)]);
        self.post_raw(&format!("/v1/windows/{what}"), Some(FORM), body).await
    }

    fn mails_sent(&self) -> usize {
        self.mailer.sent.lock().unwrap().len()
    }

    /// The tokens of the confirmation and leave links of the last e-mail.
    fn windows_links(&self) -> (String, String) {
        let sent = self.mailer.sent.lock().unwrap();
        let text = &sent.last().expect("an e-mail was sent").text;
        let token = |route: &str| {
            let at = text
                .find(&format!("https://api.test/v1/windows/{route}?token="))
                .unwrap_or_else(|| panic!("no {route} link in:\n{text}"));
            let start = at + format!("https://api.test/v1/windows/{route}?token=").len();
            text[start..start + 64].to_owned()
        };
        (token("confirm"), token("leave"))
    }
}

pub fn landed(answer: &Answer) -> String {
    assert_eq!(
        answer.status,
        StatusCode::SEE_OTHER,
        "{}",
        String::from_utf8_lossy(&answer.raw)
    );
    let location = answer.location.clone().expect("a Location header");
    location
        .strip_prefix(SITE_URL)
        .unwrap_or_else(|| panic!("{location} is not on the site"))
        .to_owned()
}

async fn entries(pool: &PgPool) -> i64 {
    count(pool, "SELECT count(*) FROM windows_waitlist").await
}

async fn phone_of(pool: &PgPool, mailbox: &str) -> Option<String> {
    sqlx::query_scalar("SELECT phone FROM windows_waitlist WHERE mailbox = $1")
        .bind(mailbox)
        .fetch_one(pool)
        .await
        .unwrap()
}

#[sqlx::test]
async fn a_filled_form_keeps_a_pending_entry_and_sends_one_confirmation(pool: PgPool) {
    let api = Api::new(pool.clone()).await;

    let answer = api.join(" Camille@Example.fr ", "+33 6 12 34 56 78").await;

    assert_eq!(landed(&answer), "/windows/merci");
    let row: (String, String, Option<String>, bool) =
        sqlx::query_as("SELECT email, mailbox, phone, confirmed_at IS NULL FROM windows_waitlist")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(
        row,
        (
            "camille@example.fr".to_owned(),
            "camille@example.fr".to_owned(),
            Some("+33612345678".to_owned()),
            true
        )
    );
    let sent = api.mailer.sent.lock().unwrap().clone();
    assert_eq!(sent.len(), 1);
    assert_eq!(sent[0].to, "camille@example.fr");
    assert_eq!(sent[0].subject, "Confirmez pour être prévenu de Souffle sur Windows");
    assert!(sent[0].html.contains("https://api.test/v1/windows/confirm?token="));
    assert!(sent[0].html.contains("https://api.test/v1/windows/leave?token="));
    let (confirm, leave) = api.windows_links();
    assert_ne!(confirm, leave);
    for (column, query, token) in [
        (
            "confirm",
            "SELECT count(*) FROM windows_waitlist WHERE confirm_hash = sha256(convert_to($1, 'UTF8'))",
            &confirm,
        ),
        (
            "leave",
            "SELECT count(*) FROM windows_waitlist WHERE leave_hash = sha256(convert_to($1, 'UTF8'))",
            &leave,
        ),
    ] {
        let hashed: i64 = sqlx::query_scalar(query).bind(token).fetch_one(&pool).await.unwrap();
        assert_eq!(hashed, 1, "only the hash of the {column} token is stored");
    }
}

#[sqlx::test]
async fn the_phone_is_optional(pool: PgPool) {
    let api = Api::new(pool.clone()).await;

    for blank in ["", "   "] {
        assert_eq!(landed(&api.join("camille@example.fr", blank).await), "/windows/merci");
    }
    let without_field = form(&[("email", "dominique@example.fr")]);
    assert_eq!(
        landed(&api.post_raw("/v1/windows", Some(FORM), without_field).await),
        "/windows/merci"
    );

    assert_eq!(phone_of(&pool, "camille@example.fr").await, None);
    assert_eq!(phone_of(&pool, "dominique@example.fr").await, None);
}

#[sqlx::test]
async fn a_wrong_address_goes_back_to_the_form(pool: PgPool) {
    let api = Api::new(pool.clone()).await;

    for wrong in ["", "camille", "camille@example", "a b@example.fr"] {
        assert_eq!(landed(&api.join(wrong, "").await), "/windows#adresse", "{wrong:?}");
    }
    let no_field = form(&[("phone", "0612345678")]);
    assert_eq!(
        landed(&api.post_raw("/v1/windows", Some(FORM), no_field).await),
        "/windows#adresse"
    );

    assert_eq!(entries(&pool).await, 0);
    assert_eq!(api.mails_sent(), 0);
}

#[sqlx::test]
async fn a_wrong_phone_goes_back_to_the_form(pool: PgPool) {
    let api = Api::new(pool.clone()).await;

    for wrong in [
        "12345",
        "123456789012345678901",
        "06 12 34 56 7x",
        "06/12/34/56/78",
        "6+12345678",
        "++33612345678",
        "appelez-moi",
    ] {
        assert_eq!(
            landed(&api.join("camille@example.fr", wrong).await),
            "/windows#telephone",
            "{wrong:?}"
        );
    }

    assert_eq!(entries(&pool).await, 0);
    assert_eq!(api.mails_sent(), 0);
}

#[sqlx::test]
async fn a_filled_honeypot_is_thanked_and_forgotten(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let body = form(&[
        ("email", "robot@example.fr"),
        ("phone", ""),
        ("website", "https://spam.example"),
    ]);

    let answer = api.post_raw("/v1/windows", Some(FORM), body).await;

    assert_eq!(landed(&answer), "/windows/merci");
    assert_eq!(entries(&pool).await, 0);
    assert_eq!(api.mails_sent(), 0);
}

#[sqlx::test]
async fn only_a_small_form_is_read(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let json = r#"{"email":"camille@example.fr"}"#.to_owned();

    for content_type in [Some("application/json"), Some("text/plain"), None] {
        let answer = api.post_raw("/v1/windows", content_type, json.clone()).await;
        assert_eq!(answer.status, StatusCode::BAD_REQUEST, "{content_type:?}");
        assert_eq!(answer.body["code"], "invalid_request");
    }
    let padded = form(&[
        ("email", "camille@example.fr"),
        ("phone", ""),
        ("website", &"x".repeat(8_000)),
    ]);
    let answer = api.post_raw("/v1/windows", Some(FORM), padded).await;
    assert_eq!(answer.status, StatusCode::PAYLOAD_TOO_LARGE);

    assert_eq!(entries(&pool).await, 0);
    assert_eq!(api.mails_sent(), 0);
}

#[sqlx::test]
async fn the_same_mailbox_again_makes_no_second_entry_and_the_same_answer(pool: PgPool) {
    let api = Api::new(pool.clone()).await;

    assert_eq!(
        landed(&api.join("camille@example.fr", "0612345678").await),
        "/windows/merci"
    );
    let (first_confirm, _) = api.windows_links();
    // Pending: a new e-mail, new links, the latest phone.
    assert_eq!(
        landed(&api.join("Camille+w@example.fr", "0700000000").await),
        "/windows/merci"
    );
    assert_eq!(entries(&pool).await, 1);
    assert_eq!(api.mails_sent(), 2);
    assert_eq!(
        phone_of(&pool, "camille@example.fr").await.as_deref(),
        Some("0700000000")
    );
    assert_eq!(landed(&api.press("confirm", &first_confirm).await), "/windows#lien");
    let (confirm, _) = api.windows_links();
    assert_eq!(landed(&api.press("confirm", &confirm).await), "/windows/confirme");

    // Confirmed: the same answer, nothing changes, nothing is sent.
    assert_eq!(
        landed(&api.join("camille@example.fr", "0811111111").await),
        "/windows/merci"
    );
    assert_eq!(entries(&pool).await, 1);
    assert_eq!(api.mails_sent(), 2);
    assert_eq!(
        phone_of(&pool, "camille@example.fr").await.as_deref(),
        Some("0700000000")
    );
    assert_eq!(
        count(
            &pool,
            "SELECT count(*) FROM windows_waitlist WHERE confirmed_at IS NOT NULL"
        )
        .await,
        1
    );
}

#[sqlx::test]
async fn the_link_opens_a_page_and_only_its_button_confirms(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    api.join("camille@example.fr", "").await;
    let (confirm, _) = api.windows_links();

    // A mail scanner opening the link confirms nothing.
    let page = api.open(&format!("/v1/windows/confirm?token={confirm}")).await;
    assert_eq!(page.status, StatusCode::OK);
    let html = String::from_utf8(page.raw).unwrap();
    assert!(html.contains("method=\"post\""), "{html}");
    assert!(html.contains(&confirm));
    let confirmed = "SELECT count(*) FROM windows_waitlist WHERE confirmed_at IS NOT NULL";
    assert_eq!(count(&pool, confirmed).await, 0);

    assert_eq!(landed(&api.press("confirm", &confirm).await), "/windows/confirme");
    assert_eq!(count(&pool, confirmed).await, 1);
    let first: time::OffsetDateTime = sqlx::query_scalar("SELECT confirmed_at FROM windows_waitlist")
        .fetch_one(&pool)
        .await
        .unwrap();

    // Pressed again: the same page, the first date kept.
    assert_eq!(landed(&api.press("confirm", &confirm).await), "/windows/confirme");
    let again: time::OffsetDateTime = sqlx::query_scalar("SELECT confirmed_at FROM windows_waitlist")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(first, again);
}

#[sqlx::test]
async fn an_expired_or_unknown_link_confirms_nothing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    api.join("camille@example.fr", "").await;
    let (confirm, _) = api.windows_links();
    sql(
        &pool,
        "UPDATE windows_waitlist SET created_at = now() - interval '25 hours'",
    )
    .await;

    assert_eq!(landed(&api.press("confirm", &confirm).await), "/windows#lien");
    assert_eq!(
        count(
            &pool,
            "SELECT count(*) FROM windows_waitlist WHERE confirmed_at IS NOT NULL"
        )
        .await,
        0
    );
    let unknown = "ab".repeat(32);
    assert_eq!(landed(&api.press("confirm", &unknown).await), "/windows#lien");
    for path in [
        "/v1/windows/confirm?token=nope",
        "/v1/windows/confirm",
        "/v1/windows/leave?token=nope",
    ] {
        assert_eq!(landed(&api.open(path).await), "/windows#lien", "{path}");
    }
    assert_eq!(landed(&api.press("confirm", "nope").await), "/windows#lien");
}

#[sqlx::test]
async fn the_leave_link_deletes_the_entry(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    api.join("camille@example.fr", "0612345678").await;
    let (confirm, leave) = api.windows_links();
    api.press("confirm", &confirm).await;

    let page = api.open(&format!("/v1/windows/leave?token={leave}")).await;
    assert_eq!(page.status, StatusCode::OK);
    assert_eq!(entries(&pool).await, 1, "opening the page deletes nothing");

    assert_eq!(landed(&api.press("leave", &leave).await), "/windows#efface");
    assert_eq!(entries(&pool).await, 0);
    assert_eq!(landed(&api.press("leave", &leave).await), "/windows#lien");
    assert_eq!(landed(&api.press("confirm", &confirm).await), "/windows#lien");
}

#[sqlx::test]
async fn unconfirmed_entries_go_within_48_hours_and_confirmed_ones_after_24_months(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    for email in [
        "vieux@example.fr",
        "recent@example.fr",
        "confirme@example.fr",
        "ancien@example.fr",
    ] {
        api.join(email, "").await;
    }
    sql(
        &pool,
        "UPDATE windows_waitlist SET confirmed_at = now() - interval '2 days'
         WHERE mailbox IN ('confirme@example.fr', 'ancien@example.fr')",
    )
    .await;
    sql(
        &pool,
        "UPDATE windows_waitlist SET created_at = now() - interval '25 hours'
         WHERE mailbox IN ('vieux@example.fr', 'confirme@example.fr')",
    )
    .await;
    sql(
        &pool,
        "UPDATE windows_waitlist SET confirmed_at = now() - interval '24 months' WHERE mailbox = 'ancien@example.fr'",
    )
    .await;

    let deleted = waitlist::forget(&pool).await.unwrap();

    assert_eq!(deleted, 2);
    let left: Vec<String> = sqlx::query_scalar("SELECT mailbox FROM windows_waitlist ORDER BY mailbox")
        .fetch_all(&pool)
        .await
        .unwrap();
    assert_eq!(left, ["confirme@example.fr", "recent@example.fr"]);
}

#[sqlx::test]
async fn one_network_and_one_mailbox_are_limited(pool: PgPool) {
    let api = Api::new(pool.clone()).await;

    // One mailbox: the e-mails stop, the answer does not change.
    for _ in 0..MAILS_PER_MAILBOX_PER_DAY + 2 {
        assert_eq!(landed(&api.join("camille@example.fr", "").await), "/windows/merci");
    }
    assert_eq!(api.mails_sent(), MAILS_PER_MAILBOX_PER_DAY as usize);

    // One network: after its posts of the hour, the form says to come back later.
    let already = MAILS_PER_MAILBOX_PER_DAY + 2;
    let mut answers = Vec::new();
    for index in 0..POSTS_PER_NETWORK_PER_HOUR {
        answers.push(landed(&api.join(&format!("personne{index}@example.fr"), "").await));
    }
    let later = answers
        .iter()
        .filter(|landing| *landing == "/windows#plus-tard")
        .count();
    assert_eq!(later, already as usize);
    assert!(
        answers[..answers.len() - later]
            .iter()
            .all(|landing| landing == "/windows/merci")
    );
    assert_eq!(landed(&api.join("encore@example.fr", "").await), "/windows#plus-tard");
}

#[sqlx::test]
async fn the_mails_of_the_day_are_shared_with_sign_in(pool: PgPool) {
    let mut caps = test_caps();
    caps.mails_per_day = 1;
    let api = Api::with(
        pool.clone(),
        Setup {
            caps,
            ..Setup::default()
        },
    )
    .await;

    assert_eq!(landed(&api.join("camille@example.fr", "").await), "/windows/merci");
    assert_eq!(
        landed(&api.join("dominique@example.fr", "").await),
        "/windows#plus-tard"
    );
    assert_eq!(
        api.request_link("lou@example.fr").await.status,
        StatusCode::TOO_MANY_REQUESTS
    );
    // The admins' alert about it may go too: only the e-mails asked for are counted.
    let asked = api
        .mailer
        .sent
        .lock()
        .unwrap()
        .iter()
        .filter(|email| email.subject.contains("Windows"))
        .count();
    assert_eq!(asked, 1);
}

#[sqlx::test]
async fn the_back_office_counts_the_confirmed_entries_only(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    for email in ["camille@example.fr", "dominique@example.fr"] {
        api.join(email, "").await;
    }
    let (confirm, _) = api.windows_links();
    api.press("confirm", &confirm).await;
    let cookie = super::back_office::cookie(&api).await;

    let stats = api
        .call_with_headers(
            Method::GET,
            "/v1/admin/stats?from=2026-12-01&to=2026-12-15",
            None,
            &[("cookie", &cookie)],
            None,
        )
        .await;

    assert_eq!(stats.status, StatusCode::OK, "{}", stats.body);
    assert_eq!(stats.body["windows_waiting"], 1);
}

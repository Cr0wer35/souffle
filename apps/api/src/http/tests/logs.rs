//! Log policy: method, route, status, duration and account id; never a body, a token or a query string.

use std::io;
use std::sync::{Arc, Mutex, OnceLock};

use axum::http::{Method, StatusCode};
use serde_json::json;
use sqlx::PgPool;
use tracing_subscriber::fmt::MakeWriter;

use super::proxy::SECRET as PROXY_SECRET;
use super::upstream::{ANTHROPIC_KEY, ELEVENLABS_KEY, MINTED_TOKEN, messages_answer};
use super::{Api, Setup, token_request};

#[derive(Clone, Default)]
struct Captured(Arc<Mutex<Vec<u8>>>);

impl io::Write for Captured {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        self.0.lock().unwrap().extend_from_slice(bytes);
        Ok(bytes.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

impl<'a> MakeWriter<'a> for Captured {
    type Writer = Self;

    fn make_writer(&'a self) -> Self::Writer {
        self.clone()
    }
}

/// One global subscriber for the whole test binary: a scoped one (`set_default`) misses events when parallel
/// tests race on tracing's callsite cache. Other tests' lines land here too: none may write
/// `camille@example.fr` inside its SQL, sqlx says each statement.
fn captured() -> &'static Captured {
    static CAPTURED: OnceLock<Captured> = OnceLock::new();
    CAPTURED.get_or_init(|| {
        let captured = Captured::default();
        tracing_subscriber::fmt()
            .with_writer(captured.clone())
            .with_ansi(false)
            .with_max_level(tracing::Level::TRACE)
            .init();
        captured
    })
}

impl Captured {
    fn text(&self) -> String {
        String::from_utf8(self.0.lock().unwrap().clone()).unwrap()
    }
}

#[sqlx::test]
async fn requests_are_logged_without_bodies_tokens_or_queries(pool: PgPool) {
    let captured = captured();
    let setup = Setup {
        proxy_secret: Some(PROXY_SECRET),
        ..Setup::default()
    };
    let api = Api::with(pool.clone(), setup).await;

    let session = api.sign_in("camille@example.fr").await;
    let (link_token, code) = api.last_secrets();
    // As our proxy brings a request: its secret stops at the door.
    let brought = [("x-souffle-proxy", PROXY_SECRET), ("x-forwarded-for", "203.0.113.7")];
    api.call_with_headers(Method::GET, "/v1/me", Some(&session), &brought, None)
        .await;
    api.send(
        axum::http::Request::builder()
            .uri(format!("/auth/open?token={link_token}"))
            .body(axum::body::Body::empty())
            .unwrap(),
    )
    .await;
    api.upstream.reply_with(
        StatusCode::OK,
        messages_answer("claude-haiku-5-5", "Réponse du docteur Lemoine"),
    );
    let body = json!({
        "model": "claude-haiku-5-5",
        "max_tokens": 512,
        "system": "Consigne secrète de mise en forme",
        "messages": [{ "role": "user", "content": "rendez-vous chez le docteur Lemoine" }]
    });
    let answer = api.call(Method::POST, "/v1/messages", Some(&session), Some(body)).await;
    assert_eq!(answer.status, StatusCode::OK);
    api.upstream.reply_with(
        StatusCode::BAD_REQUEST,
        json!({ "error": { "message": "docteur Lemoine refusé" } }),
    );
    api.call(
        Method::POST,
        "/v1/messages",
        Some(&session),
        Some(json!({ "model": "claude-haiku-5-5" })),
    )
    .await;

    let token = token_request("dictation");
    api.call(Method::POST, "/v1/transcription/token", Some(&session), Some(token))
        .await;

    let feedback =
        json!({ "kind": "bug", "message": "Le docteur Lemoine", "app_version": "0.2.0", "os_version": "27.0" });
    let answer = api
        .call(Method::POST, "/v1/feedback", Some(&session), Some(feedback))
        .await;
    assert_eq!(answer.status, StatusCode::CREATED);
    // The one text dictated that is kept: accepted, then refused as too long.
    for (words, status) in [(1, StatusCode::CREATED), (3_000, StatusCode::BAD_REQUEST)] {
        let dictated = "chez Lemoine ".repeat(words);
        let report = json!({ "kind": "dictation", "heard": dictated, "written": dictated, "expected": "Lemoine",
                             "app_version": "0.2.0", "os_version": "27.0" });
        let answer = api
            .call(Method::POST, "/v1/feedback", Some(&session), Some(report))
            .await;
        assert_eq!(answer.status, status);
    }
    // « Comment avez-vous connu Souffle ? »: the words of « Autre », kept, then refused as too long, and an unknown code.
    for (answer, status) in [
        (
            json!({ "source": "other", "detail": "Le docteur Lemoine" }),
            StatusCode::NO_CONTENT,
        ),
        (
            json!({ "source": "other", "detail": "Lemoine ".repeat(11) }),
            StatusCode::BAD_REQUEST,
        ),
        (json!({ "source": "Lemoine" }), StatusCode::BAD_REQUEST),
    ] {
        let told = api
            .call(Method::PUT, "/v1/me/source", Some(&session), Some(answer))
            .await;
        assert_eq!(told.status, status);
    }
    let cookie = super::back_office::cookie(&api).await;
    let read = api
        .call_with_headers(Method::GET, "/v1/admin/feedback", None, &[("cookie", &cookie)], None)
        .await;
    assert_eq!(read.body["feedback"][1]["message"], "Le docteur Lemoine");
    let answered = format!(
        "/v1/admin/feedback/{}/reply",
        read.body["feedback"][1]["id"].as_str().unwrap()
    );
    let reply = json!({ "body": "Réponse pour le docteur Lemoine" });
    let headers = [("cookie", cookie.as_str()), ("origin", super::ADMIN_URL)];
    let answer = api
        .call_with_headers(Method::POST, &answered, None, &headers, Some(reply))
        .await;
    assert_eq!(answer.status, StatusCode::CREATED);

    // An invitation: made in the back office, its code given back by the site's form with the friend's address.
    let made = api
        .call_with_headers(
            Method::POST,
            "/v1/admin/invitations",
            None,
            &headers,
            Some(json!({ "for_whom": "Lemoine" })),
        )
        .await;
    assert_eq!(made.status, StatusCode::CREATED);
    let invitation_code = made.body["link"]
        .as_str()
        .unwrap()
        .rsplit_once('#')
        .unwrap()
        .1
        .to_owned();
    let given = axum::http::Request::builder()
        .method(Method::POST)
        .uri("/v1/invitations")
        .header("content-type", "application/x-www-form-urlencoded")
        .body(axum::body::Body::from(format!(
            "code={invitation_code}&email=Lemoine.Invite%40example.fr&website="
        )))
        .unwrap();
    assert_eq!(api.send(given).await.status, StatusCode::SEE_OTHER);

    // « Souffle sur Windows »: the address and the phone as typed, then refused, then the links of its e-mail.
    let windows = |fields: &str| {
        axum::http::Request::builder()
            .method(Method::POST)
            .uri("/v1/windows")
            .header("content-type", "application/x-www-form-urlencoded")
            .body(axum::body::Body::from(fields.to_owned()))
            .unwrap()
    };
    let windows_form = "email=Lemoine.Windows%40example.fr&phone=%2B33+6+98+76+54+32&website=";
    assert_eq!(api.send(windows(windows_form)).await.status, StatusCode::SEE_OTHER);
    for refused in [
        "email=Lemoine.Refuse%40example&phone=",
        "email=lemoine.tel%40example.fr&phone=06+98+76+54+3x",
    ] {
        assert_eq!(api.send(windows(refused)).await.status, StatusCode::SEE_OTHER);
    }
    let windows_mail = api.mailer.sent.lock().unwrap().last().unwrap().text.clone();
    let windows_token = |route: &str| {
        let start = windows_mail.find(&format!("/v1/windows/{route}?token=")).unwrap() + route.len() + 19;
        windows_mail[start..start + 64].to_owned()
    };
    let (windows_confirm, windows_leave) = (windows_token("confirm"), windows_token("leave"));
    for (path, button) in [("confirm", &windows_confirm), ("leave", &windows_leave)] {
        let page = format!("/v1/windows/{path}?token={button}");
        api.send(
            axum::http::Request::builder()
                .uri(page)
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await;
        let pressed = axum::http::Request::builder()
            .method(Method::POST)
            .uri(format!("/v1/windows/{path}"))
            .header("content-type", "application/x-www-form-urlencoded")
            .body(axum::body::Body::from(format!("token={button}")))
            .unwrap();
        assert_eq!(api.send(pressed).await.status, StatusCode::SEE_OTHER);
    }

    // « Résilier » from the site: the address as typed, the link, what it does.
    super::billing::after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![super::stripe::subscription("cus_1", "active", "month")]);
    super::billing::tell(&api, "cus_1").await;
    let leaving = |path: &str, fields: String| {
        axum::http::Request::builder()
            .method(Method::POST)
            .uri(format!("/v1/leaving{path}"))
            .header("content-type", "application/x-www-form-urlencoded")
            .body(axum::body::Body::from(fields))
            .unwrap()
    };
    for asked in ["Camille%2BLemoine%40example.fr", "lemoine.inconnu%40example.fr"] {
        let sent = api.send(leaving("", format!("email={asked}&website="))).await;
        assert_eq!(sent.status, StatusCode::SEE_OTHER);
    }
    let link = || {
        let sent = api.mailer.sent.lock().unwrap();
        sent.iter().find_map(|email| {
            email
                .text
                .split_once("/v1/leaving/open?token=")
                .map(|(_, rest)| rest[..64].to_owned())
        })
    };
    super::until("the link leaves", async || link().is_some()).await;
    let leaving_token = link().unwrap();
    let page = axum::http::Request::builder()
        .uri(format!("/v1/leaving/open?token={leaving_token}"))
        .body(axum::body::Body::empty())
        .unwrap();
    assert_eq!(api.send(page).await.status, StatusCode::OK);
    api.mailer.down.store(true, std::sync::atomic::Ordering::Relaxed);
    for fields in [
        format!("token={leaving_token}&reason=Lemoine"),
        format!("token={leaving_token}"),
    ] {
        api.send(leaving("/withdraw", fields)).await;
    }
    super::until("the acknowledgement fails", async || {
        captured.text().contains("an acknowledgement was not sent")
    })
    .await;

    let logs = captured.text();
    assert!(logs.contains("route=/v1/windows"), "{logs}");
    assert!(logs.contains("route=/v1/leaving/withdraw"), "{logs}");
    assert!(logs.contains("route=/v1/invitations"), "{logs}");
    assert!(logs.contains("route=/v1/admin/invitations"), "{logs}");
    let account_id: uuid::Uuid = sqlx::query_scalar("SELECT id FROM accounts ORDER BY created_at LIMIT 1")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert!(logs.contains("method=POST"), "{logs}");
    assert!(logs.contains("route=/v1/messages"), "{logs}");
    assert!(logs.contains("status=200"), "{logs}");
    assert!(logs.contains("duration_ms="), "{logs}");
    assert!(logs.contains(&format!("account_id={account_id}")), "{logs}");
    let secrets = [
        "Lemoine",
        "Consigne secrète",
        &session,
        &link_token,
        &code,
        "camille@example.fr",
        "mathis@example.fr",
        cookie.split('=').nth(1).unwrap(),
        "token=",
        "lemoine.windows",
        "lemoine.refuse",
        "lemoine.tel",
        "98 76 54",
        "98+76+54",
        "33698765432",
        "6 98 76 54 3x",
        &windows_confirm,
        &windows_leave,
        "lemoine.inconnu",
        "Camille+",
        "camille%",
        &leaving_token,
        &invitation_code,
        "lemoine.invite",
        MINTED_TOKEN,
        ELEVENLABS_KEY,
        ANTHROPIC_KEY,
        PROXY_SECRET,
    ];
    for secret in secrets {
        assert!(!logs.contains(secret), "{secret:?} leaked into the logs:\n{logs}");
    }
}

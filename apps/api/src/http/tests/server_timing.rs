//! `Server-Timing`: what the provider took and what we added, numbers only.

use std::time::{Duration, Instant};

use axum::http::{Method, StatusCode};
use axum::response::Response;
use http_body_util::BodyExt;
use serde_json::{Value, json};
use sqlx::PgPool;
use tower::ServiceExt;

use super::messages::haiku_body;
use super::{Api, token_request};

const PROVIDER_TAKES: Duration = Duration::from_millis(200);

/// An answer, its times in milliseconds (`server`, and `provider` when it was called), and how long it was waited for.
struct Timed {
    response: Response,
    server: f64,
    provider: Option<f64>,
    waited: f64,
}

async fn ask(api: &Api, path: &str, session: Option<&str>, body: Value) -> Timed {
    let request = api.request(Method::POST, path, session, Some(body));
    let asked = Instant::now();
    let response = api.router.clone().oneshot(request).await.unwrap();
    let waited = asked.elapsed().as_secs_f64() * 1000.0;
    let said = response.headers()["server-timing"].to_str().unwrap().to_owned();
    let mut times = said.split(", ");
    let server = milliseconds(times.next().unwrap(), "server");
    let provider = times.next().map(|time| milliseconds(time, "provider"));
    assert_eq!(times.next(), None, "{said}");
    // Chacun est arrondi au dixième.
    assert!(server + provider.unwrap_or(0.0) <= waited + 0.2, "{said}, {waited} ms");
    Timed {
        response,
        server,
        provider,
        waited,
    }
}

/// A name and a number with one decimal, nothing else.
fn milliseconds(time: &str, name: &str) -> f64 {
    let number = time.strip_prefix(&format!("{name};dur=")).expect(time);
    let (whole, tenth) = number.split_once('.').expect(time);
    assert!(
        tenth.len() == 1 && (whole.to_owned() + tenth).bytes().all(|b| b.is_ascii_digit()),
        "{time}"
    );
    number.parse().unwrap()
}

#[sqlx::test]
async fn a_transcription_token_and_a_text_say_the_provider_s_time_apart_from_ours(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(PROVIDER_TAKES);

    for (path, body) in [
        ("/v1/transcription/token", token_request("dictation")),
        ("/v1/messages", haiku_body()),
    ] {
        let answer = ask(&api, path, Some(&session), body).await;

        assert_eq!(answer.response.status(), StatusCode::OK);
        assert!(answer.provider.unwrap() >= 200.0, "{path}");
        assert!(answer.server > 0.0, "{path}");
        assert!(
            answer.server <= answer.waited - 199.0,
            "{path}: ours, without the provider's"
        );
    }
}

#[sqlx::test]
async fn a_streamed_answer_says_what_is_known_before_its_first_byte(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(PROVIDER_TAKES);
    let mut body = haiku_body();
    body["stream"] = json!(true);

    let begun = Instant::now();
    let answer = ask(&api, "/v1/messages", Some(&session), body).await;

    let until_accepted = answer.server + answer.provider.unwrap();
    answer.response.into_body().collect().await.unwrap();
    // Sept événements, 200 ms après chacun : leur temps n'est pas dans l'en-tête, déjà parti.
    assert!(begun.elapsed().as_secs_f64() * 1000.0 >= until_accepted + 1000.0);
}

#[sqlx::test]
async fn a_provider_s_refusal_is_timed_too(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(PROVIDER_TAKES);
    api.upstream.reply_with(StatusCode::BAD_GATEWAY, json!({}));

    for (path, body) in [
        ("/v1/transcription/token", token_request("dictation")),
        ("/v1/messages", haiku_body()),
    ] {
        let answer = ask(&api, path, Some(&session), body).await;

        assert_eq!(answer.response.status(), StatusCode::SERVICE_UNAVAILABLE);
        assert!(answer.provider.unwrap() >= 200.0, "{path}");
    }
}

#[sqlx::test]
async fn a_call_that_never_left_has_no_provider_s_time(pool: PgPool) {
    let api = Api::new(pool).await;

    for path in ["/v1/transcription/token", "/v1/messages"] {
        let answer = ask(&api, path, None, json!({})).await;

        assert_eq!(answer.response.status(), StatusCode::UNAUTHORIZED);
        assert_eq!(answer.provider, None, "{path}");
    }
}

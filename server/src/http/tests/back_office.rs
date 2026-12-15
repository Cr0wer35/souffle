//! The back office: its sign-in by code, its cookie, and the feedback it reads.

use axum::body::Body;
use axum::http::header::SET_COOKIE;
use axum::http::{Method, Request, Response, StatusCode};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use sqlx::PgPool;
use tower::ServiceExt;

use super::{ADMIN_URL, Api, Setup, count, sql, until};
use crate::admin::web_session;

const ADMIN: &str = "mathis@example.fr";
pub const FEEDBACK: &str = "/v1/admin/feedback";

/// As the browser sends it: no version, no `Authorization`.
async fn browse(
    api: &Api,
    method: Method,
    path: &str,
    headers: &[(&str, &str)],
    body: Option<Value>,
) -> Response<Body> {
    let mut request = Request::builder().method(method).uri(path);
    for (name, value) in headers {
        request = request.header(*name, *value);
    }
    let body = match body {
        Some(body) => {
            request = request.header("content-type", "application/json");
            Body::from(body.to_string())
        }
        None => Body::empty(),
    };
    api.router.clone().oneshot(request.body(body).unwrap()).await.unwrap()
}

async fn json_of(response: Response<Body>) -> Value {
    let raw = response.into_body().collect().await.unwrap().to_bytes();
    serde_json::from_slice(&raw).unwrap_or(Value::Null)
}

const FROM_US: (&str, &str) = ("origin", ADMIN_URL);

async fn ask_for_a_code(api: &Api, email: &str) -> Value {
    let body = Some(json!({ "email": email }));
    let answer = browse(api, Method::POST, "/v1/admin/link", &[FROM_US], body).await;
    assert_eq!(answer.status(), StatusCode::ACCEPTED);
    json_of(answer).await["request_id"].clone()
}

async fn open(api: &Api, request_id: &Value, code: &str) -> Response<Body> {
    let body = Some(json!({ "request_id": request_id, "code": code }));
    browse(api, Method::POST, "/v1/admin/session", &[FROM_US], body).await
}

/// The codes of the back office sent so far: the admins also get the alerts.
fn codes(api: &Api) -> Vec<String> {
    let sent = api.mailer.sent.lock().unwrap();
    let codes = sent
        .iter()
        .filter(|email| email.to == ADMIN && email.subject.contains("back-office"));
    codes
        .map(|email| {
            assert!(
                !email.text.contains("token="),
                "only the code: the link would open the Mac app"
            );
            let is_code = |line: &&str| line.len() == 6 && line.bytes().all(|byte| byte.is_ascii_digit());
            email.text.lines().find(is_code).unwrap().to_owned()
        })
        .collect()
}

/// `name=value`, as the browser sends it back.
pub async fn cookie(api: &Api) -> String {
    let before = codes(api).len();
    let request_id = ask_for_a_code(api, ADMIN).await;
    until("the code", async || codes(api).len() > before).await;
    let code = codes(api).pop().unwrap();
    let answer = open(api, &request_id, &code).await;
    assert_eq!(answer.status(), StatusCode::NO_CONTENT);
    let set = answer.headers()[SET_COOKIE].to_str().unwrap();
    set.split(';').next().unwrap().to_owned()
}

pub async fn read(api: &Api, path: &str, cookie: &str) -> Value {
    let answer = browse(api, Method::GET, path, &[("cookie", cookie)], None).await;
    assert_eq!(answer.status(), StatusCode::OK, "{path}");
    assert_eq!(answer.headers()["cache-control"], "no-store", "{path}");
    json_of(answer).await
}

pub async fn post(api: &Api, path: &str, cookie: &str) -> StatusCode {
    status(api, Method::POST, path, &[FROM_US, ("cookie", cookie)]).await
}

async fn status(api: &Api, method: Method, path: &str, headers: &[(&str, &str)]) -> StatusCode {
    browse(api, method, path, headers, None).await.status()
}

#[sqlx::test]
async fn the_cookie_stays_on_its_site_and_out_of_reach_of_scripts(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let request_id = ask_for_a_code(&api, ADMIN).await;
    until("the code", async || codes(&api).len() == 1).await;

    let answer = open(&api, &request_id, &codes(&api)[0]).await;

    let set = answer.headers()[SET_COOKIE].to_str().unwrap().to_owned();
    assert!(set.starts_with("__Host-souffle_admin="), "{set}");
    for attribute in ["Path=/", "HttpOnly", "Secure", "SameSite=Strict", "Max-Age=43200"] {
        assert!(set.split("; ").any(|part| part == attribute), "{attribute} in {set}");
    }
    assert!(!set.contains("Domain"), "{set}");
    let token = set.split(['=', ';']).nth(1).unwrap();
    let kept: String = sqlx::query_scalar("SELECT to_jsonb(s)::text FROM admin_sessions s")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert!(!kept.contains(token), "only its hash is kept");
    assert_eq!(
        count(&pool, "SELECT count(*) FROM accounts").await,
        0,
        "signing in here opens no account"
    );
}

#[sqlx::test]
async fn an_unknown_address_gets_the_same_answer_and_no_e_mail(pool: PgPool) {
    let api = Api::new(pool.clone()).await;

    let request_id = ask_for_a_code(&api, "camille@example.fr").await;
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;

    assert!(request_id.is_string());
    assert!(api.mailer.sent.lock().unwrap().is_empty());
    assert_eq!(count(&pool, "SELECT count(*) FROM login_tokens").await, 0);
    let answer = open(&api, &request_id, "123456").await;
    assert_eq!(answer.status(), StatusCode::BAD_REQUEST);
}

#[sqlx::test]
async fn the_code_of_an_ordinary_account_opens_nothing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let asked = api.request_link("camille@example.fr").await;
    let (_, code) = api.last_secrets();

    let answer = open(&api, &asked.body["request_id"], &code).await;

    assert_eq!(answer.status(), StatusCode::BAD_REQUEST);
    assert!(!answer.headers().contains_key(SET_COOKIE));
    assert_eq!(count(&pool, "SELECT count(*) FROM admin_sessions").await, 0);
}

#[sqlx::test]
async fn codes_cannot_be_tried_for_ever(pool: PgPool) {
    let mut setup = Setup::default();
    setup.caps.sign_ins_per_ip_per_hour = 3;
    let api = Api::with(pool, setup).await;
    let request_id = ask_for_a_code(&api, ADMIN).await;
    for _ in 0..3 {
        assert_eq!(
            open(&api, &request_id, "000000").await.status(),
            StatusCode::BAD_REQUEST
        );
    }
    assert_eq!(
        open(&api, &request_id, "000000").await.status(),
        StatusCode::TOO_MANY_REQUESTS
    );
}

#[sqlx::test]
async fn nothing_is_read_without_a_live_cookie(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    let app_session = api.sign_in(ADMIN).await;
    let stranger = format!("__Host-souffle_admin={}", "0".repeat(64));
    let app_as_cookie = format!("__Host-souffle_admin={app_session}");
    let bearer = format!("Bearer {app_session}");

    assert_eq!(
        status(&api, Method::GET, FEEDBACK, &[("cookie", &cookie)]).await,
        StatusCode::OK
    );
    let refused: [&[(&str, &str)]; 4] = [
        &[],
        &[("cookie", &stranger)],
        &[("cookie", &app_as_cookie)],
        // What people write is read in the back office only, not with the session of a Mac.
        &[("authorization", &bearer)],
    ];
    for path in [FEEDBACK, "/v1/admin/people", "/v1/admin/performance"] {
        for headers in refused {
            let answer = status(&api, Method::GET, path, headers).await;
            assert_eq!(answer, StatusCode::UNAUTHORIZED, "{path} {headers:?}");
        }
    }

    sql(&pool, "UPDATE admin_sessions SET expires_at = now()").await;
    assert_eq!(
        status(&api, Method::GET, FEEDBACK, &[("cookie", &cookie)]).await,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(web_session::forget_expired(&pool).await.unwrap(), 1);
}

#[sqlx::test]
async fn the_cookie_opens_the_back_office_and_nothing_else(pool: PgPool) {
    let api = Api::new(pool).await;
    api.sign_in(ADMIN).await;
    let cookie = cookie(&api).await;
    let token = cookie.split('=').nth(1).unwrap();

    let as_bearer = api.call(Method::GET, "/v1/me", Some(token), None).await;
    let as_cookie = api
        .call_with_headers(Method::GET, "/v1/me", None, &[("cookie", &cookie)], None)
        .await;

    assert_eq!(as_bearer.status, StatusCode::UNAUTHORIZED);
    assert_eq!(as_cookie.status, StatusCode::UNAUTHORIZED);
}

#[sqlx::test]
async fn whoever_leaves_the_list_is_out_at_once(pool: PgPool) {
    let cookie = cookie(&Api::new(pool.clone()).await).await;
    let without = Setup {
        admins: "nadia@example.fr",
        ..Setup::default()
    };
    let api = Api::with(pool, without).await;
    assert_eq!(
        status(&api, Method::GET, FEEDBACK, &[("cookie", &cookie)]).await,
        StatusCode::FORBIDDEN
    );
}

async fn one_feedback(api: &Api, email: &str, message: &str) {
    let session = api.sign_in(email).await;
    let body = json!({ "kind": "bug", "message": message, "app_version": "0.3.0", "os_version": "27.0" });
    let answer = api.call(Method::POST, "/v1/feedback", Some(&session), Some(body)).await;
    assert_eq!(answer.status, StatusCode::CREATED);
}

#[sqlx::test]
async fn a_write_from_another_site_is_refused(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    one_feedback(&api, "camille@example.fr", "Bonjour").await;
    let cookie = cookie(&api).await;
    let id: uuid::Uuid = sqlx::query_scalar("SELECT id FROM feedback")
        .fetch_one(&pool)
        .await
        .unwrap();
    let settle = format!("{FEEDBACK}/{id}/settle");
    let ours = ("cookie", cookie.as_str());

    for headers in [
        &[ours][..],
        &[ours, ("origin", "https://evil.test")],
        &[ours, ("origin", "null")],
    ] {
        for (method, path) in [(Method::POST, settle.as_str()), (Method::DELETE, "/v1/admin/session")] {
            assert_eq!(
                status(&api, method, path, headers).await,
                StatusCode::FORBIDDEN,
                "{path} {headers:?}"
            );
        }
    }
    assert_eq!(count(&pool, "SELECT count(settled_at) FROM feedback").await, 0);

    assert_eq!(
        status(&api, Method::POST, &settle, &[FROM_US]).await,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        status(&api, Method::POST, &settle, &[FROM_US, ours]).await,
        StatusCode::NO_CONTENT
    );
    assert_eq!(count(&pool, "SELECT count(settled_at) FROM feedback").await, 1);
}

/// No address configured: there is no back office, so nobody can sign in to it.
#[sqlx::test]
async fn without_its_address_the_back_office_is_closed(pool: PgPool) {
    let closed = Setup {
        admin_url: None,
        ..Setup::default()
    };
    let api = Api::with(pool, closed).await;
    let body = Some(json!({ "email": ADMIN }));
    let answer = browse(&api, Method::POST, "/v1/admin/link", &[FROM_US], body).await;
    assert_eq!(answer.status(), StatusCode::FORBIDDEN);
}

#[sqlx::test]
async fn the_feedback_is_read_then_settled(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    one_feedback(&api, "camille@example.fr", "<script>alert(1)</script>").await;
    one_feedback(&api, "dominique@example.fr", "Plus récent").await;
    let cookie = cookie(&api).await;
    let ours = ("cookie", cookie.as_str());

    let answer = browse(&api, Method::GET, FEEDBACK, &[ours], None).await;
    assert_eq!(answer.headers()["cache-control"], "no-store");
    let list = json_of(answer).await;

    assert_eq!(list["waiting"], 2);
    assert_eq!(list["feedback"][0]["message"], "Plus récent");
    let old = &list["feedback"][1];
    assert_eq!(
        old["message"], "<script>alert(1)</script>",
        "as written: the page shows it as text"
    );
    assert_eq!(old["email"], "camille@example.fr");
    assert_eq!(old["kind"], "bug");
    assert_eq!(old["plan"], "trial");
    assert_eq!(old["app_version"], "0.3.0");
    assert_eq!(old["os_version"], "27.0");
    assert_eq!(old["settled_at"], Value::Null);

    let settle = format!("{FEEDBACK}/{}/settle", old["id"].as_str().unwrap());
    for _ in 0..2 {
        assert_eq!(
            status(&api, Method::POST, &settle, &[FROM_US, ours]).await,
            StatusCode::NO_CONTENT
        );
    }
    let list = json_of(browse(&api, Method::GET, FEEDBACK, &[ours], None).await).await;
    assert_eq!(list["waiting"], 1);
    assert_eq!(
        list["feedback"].as_array().unwrap().len(),
        2,
        "a settled one is still there to read"
    );

    let mut anonymous = json!({ "kind": "idea", "message": "Sans compte", "app_version": "0.3.0", "os_version": "27.0" });
    anonymous["reply_to"] = json!("nadia@exemple.fr");
    let sent = api.call(Method::POST, "/v1/feedback", None, Some(anonymous)).await;
    assert_eq!(sent.status, StatusCode::CREATED);
    let list = json_of(browse(&api, Method::GET, FEEDBACK, &[ours], None).await).await;
    let newest = &list["feedback"][0];
    assert_eq!(newest["message"], "Sans compte");
    assert_eq!(newest["email"], "nadia@exemple.fr", "the address to answer");
    assert_eq!(newest["plan"], Value::Null, "nobody's account");
    assert_eq!(newest["trial_ends_at"], Value::Null);

    let unknown = format!("{FEEDBACK}/{}/settle", uuid::Uuid::new_v4());
    assert_eq!(
        status(&api, Method::POST, &unknown, &[FROM_US, ours]).await,
        StatusCode::NOT_FOUND
    );
}

#[sqlx::test]
async fn the_numbers_say_how_many_people_and_what_is_left_today(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    for email in ["camille@example.fr", "dominique@example.fr"] {
        api.sign_in(email).await;
    }
    sql(
        &pool,
        "INSERT INTO usage_events (account_id, kind, status, budget, unpaid_microdollars, at)
         SELECT id, 'dictation', 'ok', 'trials', 1500000, at FROM accounts, unnest(ARRAY[now(), now() - interval '1 day']) AS at",
    )
    .await;
    let cookie = cookie(&api).await;

    let path = super::admin::stats_path();
    let stats = json_of(browse(&api, Method::GET, &path, &[("cookie", &cookie)], None).await).await;

    assert_eq!(
        stats["active_accounts"], 2,
        "each person once, whatever the number of days"
    );
    assert_eq!(
        stats["budget_today"],
        json!({ "spent_microdollars": 3_000_000, "limit_microdollars": 30_000_000 })
    );
}

#[sqlx::test]
async fn signing_out_ends_the_session(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    let headers = [FROM_US, ("cookie", cookie.as_str())];

    let answer = browse(&api, Method::DELETE, "/v1/admin/session", &headers, None).await;

    assert_eq!(answer.status(), StatusCode::NO_CONTENT);
    assert!(answer.headers()[SET_COOKIE].to_str().unwrap().contains("Max-Age=0"));
    assert_eq!(count(&pool, "SELECT count(*) FROM admin_sessions").await, 0);
    assert_eq!(
        status(&api, Method::GET, FEEDBACK, &headers).await,
        StatusCode::UNAUTHORIZED
    );
}

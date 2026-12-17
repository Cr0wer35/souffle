//! `/auth/open?token=…`: the link in the e-mail lands here and hands the token to the app
//! (`souffle://signin?token=…`). The page consumes nothing: a mail scanner opening it burns no token.

use axum::extract::Query;
use axum::http::{StatusCode, header};
use axum::response::{Html, IntoResponse, Response};
use serde::Deserialize;

use super::secret;

const OPEN: &str = include_str!("templates/open.html");
const INVALID: &str = include_str!("templates/open_invalid.html");

#[derive(Deserialize)]
pub struct OpenQuery {
    token: Option<String>,
}

pub async fn show(Query(query): Query<OpenQuery>) -> Response {
    match query.token.filter(|token| secret::is_token(token)) {
        // Le jeton n'a que des chiffres hexadécimaux : rien à échapper.
        Some(token) => page(StatusCode::OK, OPEN.replace("{{token}}", &token)),
        None => page(StatusCode::BAD_REQUEST, INVALID.to_owned()),
    }
}

/// A small page of ours that opens the app: nothing cached, nothing loaded, no address passed on.
pub fn page(status: StatusCode, html: String) -> Response {
    let headers = [
        (header::CACHE_CONTROL, "no-store"),
        (header::REFERRER_POLICY, "no-referrer"),
        (
            header::CONTENT_SECURITY_POLICY,
            "default-src 'none'; style-src 'unsafe-inline'",
        ),
    ];
    (status, headers, Html(html)).into_response()
}

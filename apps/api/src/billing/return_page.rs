//! `/billing/done` and `/billing/cancelled`: where Stripe sends people back. They open Souffle and grant nothing: the app
//! reads the account again.

use axum::http::StatusCode;
use axum::response::Response;

use crate::auth::open_page::page;

pub async fn done() -> Response {
    page(StatusCode::OK, include_str!("templates/done.html").to_owned())
}

pub async fn cancelled() -> Response {
    page(StatusCode::OK, include_str!("templates/cancelled.html").to_owned())
}

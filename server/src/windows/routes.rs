//! `POST /v1/windows`, the site's form, and the two links of its e-mail: `GET /v1/windows/confirm|leave?token=…` opens a
//! page whose one button posts, so that a mail scanner opening a link changes nothing. A browser always gets a 303 to a
//! page of the site, the same whether the address was already there or not; only a body that is not a small form gets
//! the API's error. Outside the app's version gate: a browser sends no version.

use axum::extract::rejection::{FormRejection, QueryRejection};
use axum::extract::{DefaultBodyLimit, Query, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Redirect, Response};
use axum::routing::{get, post};
use axum::{Extension, Form, Router};
use serde::Deserialize;

use super::{WindowsState, phone, waitlist};
use crate::alert::Alert;
use crate::auth::address::Address;
use crate::auth::error::AuthError;
use crate::auth::limits::{ClientIp, network};
use crate::auth::open_page::page;
use crate::auth::secret;
use crate::email::windows::confirm_email;

/// Three short fields: anything bigger is not the site's form.
const BODY_MAX: usize = 4096;
const BUTTON: &str = include_str!("templates/button.html");

/// The pages of the site a visitor lands on. The form shows the message its fragment names (`:target`, no script).
mod landing {
    pub const THANKS: &str = "/windows/merci";
    pub const CONFIRMED: &str = "/windows/confirme";
    pub const WRONG_ADDRESS: &str = "/windows#adresse";
    pub const WRONG_PHONE: &str = "/windows#telephone";
    pub const LATER: &str = "/windows#plus-tard";
    pub const DEAD_LINK: &str = "/windows#lien";
    pub const LEFT: &str = "/windows#efface";
}

pub fn api(state: WindowsState) -> Router {
    Router::new()
        .route("/windows", post(join))
        .route("/windows/confirm", get(confirm_page).post(confirm))
        .route("/windows/leave", get(leave_page).post(leave))
        .layer(DefaultBodyLimit::max(BODY_MAX))
        .with_state(state)
}

impl WindowsState {
    fn land(&self, path: &str) -> Response {
        Redirect::to(&format!("{}{path}", self.site_url)).into_response()
    }
}

#[derive(Deserialize)]
struct JoinForm {
    email: Option<String>,
    phone: Option<String>,
    /// Hidden from people, filled by robots.
    website: Option<String>,
}

async fn join(
    State(state): State<WindowsState>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    form: Result<Form<JoinForm>, FormRejection>,
) -> Result<Response, AuthError> {
    let form = match form {
        Ok(Form(form)) => form,
        Err(rejection) => return Ok(not_a_form(&rejection)),
    };
    if form.website.is_some_and(|website| !website.trim().is_empty()) {
        return Ok(state.land(landing::THANKS));
    }
    let Some(address) = form.email.as_deref().and_then(Address::parse) else {
        return Ok(state.land(landing::WRONG_ADDRESS));
    };
    let Ok(phone) = phone::parse(form.phone.as_deref().unwrap_or_default()) else {
        return Ok(state.land(landing::WRONG_PHONE));
    };
    if !state.networks.allow(network(ip)) {
        return Ok(state.land(landing::LATER));
    }
    // Trop d'e-mails pour cette boîte : la même réponse, sans rien envoyer.
    if !state.mailboxes.allow(address.mailbox.clone()) {
        return Ok(state.land(landing::THANKS));
    }
    if state.limits.mail().is_err() {
        state.alerts.raise(Alert::NoMailLeft);
        return Ok(state.land(landing::LATER));
    }
    let Some(links) = waitlist::join(&state.pool, &address, phone.as_deref()).await? else {
        return Ok(state.land(landing::THANKS));
    };
    let link = |route: &str, token: &str| format!("{}/v1/windows/{route}?token={token}", state.public_url);
    let email = confirm_email(
        &address.email,
        &link("confirm", &links.confirm),
        &link("leave", &links.leave),
    );
    if let Err(error) = state.mailer.send(&email).await {
        tracing::warn!(error = %error, "Windows confirmation e-mail not sent");
        return Ok(state.land(landing::LATER));
    }
    Ok(state.land(landing::THANKS))
}

/// The API's own answer: this was no browser filling the site's form.
fn not_a_form(rejection: &FormRejection) -> Response {
    if rejection.status() == StatusCode::PAYLOAD_TOO_LARGE {
        return StatusCode::PAYLOAD_TOO_LARGE.into_response();
    }
    // Pas le texte de serde : il pourrait citer ce qui a été envoyé.
    AuthError::InvalidRequest("expected the form of the site".to_owned()).into_response()
}

#[derive(Deserialize)]
struct TokenField {
    token: Option<String>,
}

impl TokenField {
    fn valid(self) -> Option<String> {
        self.token.filter(|token| secret::is_token(token))
    }
}

/// What the page of each link says, and its button.
struct Button {
    action: &'static str,
    title: &'static str,
    text: &'static str,
    button: &'static str,
}

const CONFIRM: Button = Button {
    action: "confirm",
    title: "Plus qu’un clic",
    text: "Confirmez votre adresse pour être prévenu le jour où Souffle arrive sur Windows.",
    button: "Confirmer",
};

const LEAVE: Button = Button {
    action: "leave",
    title: "Ne plus être prévenu",
    text: "Votre adresse sera effacée de la liste des personnes à prévenir pour Windows.",
    button: "Effacer mon adresse",
};

/// The token has only hexadecimal digits, the rest is ours: nothing to escape.
fn show(state: &WindowsState, query: Result<Query<TokenField>, QueryRejection>, button: &Button) -> Response {
    match query.ok().and_then(|Query(query)| query.valid()) {
        Some(token) => page(
            StatusCode::OK,
            BUTTON
                .replace("{{title}}", button.title)
                .replace("{{text}}", button.text)
                .replace("{{action}}", button.action)
                .replace("{{button}}", button.button)
                .replace("{{token}}", &token),
        ),
        None => state.land(landing::DEAD_LINK),
    }
}

async fn confirm_page(State(state): State<WindowsState>, query: Result<Query<TokenField>, QueryRejection>) -> Response {
    show(&state, query, &CONFIRM)
}

async fn leave_page(State(state): State<WindowsState>, query: Result<Query<TokenField>, QueryRejection>) -> Response {
    show(&state, query, &LEAVE)
}

async fn confirm(
    State(state): State<WindowsState>,
    form: Result<Form<TokenField>, FormRejection>,
) -> Result<Response, AuthError> {
    let token = match form {
        Ok(Form(field)) => field.valid(),
        Err(rejection) => return Ok(not_a_form(&rejection)),
    };
    let confirmed = match token {
        Some(token) => waitlist::confirm(&state.pool, &token).await?,
        None => false,
    };
    Ok(state.land(if confirmed {
        landing::CONFIRMED
    } else {
        landing::DEAD_LINK
    }))
}

async fn leave(
    State(state): State<WindowsState>,
    form: Result<Form<TokenField>, FormRejection>,
) -> Result<Response, AuthError> {
    let token = match form {
        Ok(Form(field)) => field.valid(),
        Err(rejection) => return Ok(not_a_form(&rejection)),
    };
    let left = match token {
        Some(token) => waitlist::leave(&state.pool, &token).await?,
        None => false,
    };
    Ok(state.land(if left { landing::LEFT } else { landing::DEAD_LINK }))
}

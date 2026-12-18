//! `POST /v1/invitations`, the form of the site's page `/invitation`: the code its script copied from the link, and the
//! address the friend will sign in with. Every answer a 303 to that page; only a body that is not a small form gets the
//! API's error. Outside the app's version gate: a browser sends no version.

use axum::extract::rejection::FormRejection;
use axum::extract::{DefaultBodyLimit, State};
use axum::response::Response;
use axum::routing::post;
use axum::{Extension, Form, Router};
use serde::Deserialize;

use super::address::Address;
use super::error::AuthError;
use super::limits::ClientIp;
use super::site_form::{BODY_MAX, is_robot, land, not_a_form};
use super::{AuthState, invitation, secret};
use crate::alert::Alert;
use crate::email::invitation::invitation_email;

/// The messages of the page, each named by its fragment.
mod landing {
    pub const THANKS: &str = "/invitation#merci";
    pub const WRONG_ADDRESS: &str = "/invitation#adresse";
    pub const LATER: &str = "/invitation#plus-tard";
    /// Unknown, used or expired: the page says so kindly, and points to the trial.
    pub const DEAD_LINK: &str = "/invitation#lien";
}

pub fn api(state: AuthState) -> Router {
    Router::new()
        .route("/invitations", post(accept))
        .layer(DefaultBodyLimit::max(BODY_MAX))
        .with_state(state)
}

#[derive(Deserialize)]
struct AcceptForm {
    code: Option<String>,
    email: Option<String>,
    website: Option<String>,
}

async fn accept(
    State(state): State<AuthState>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    form: Result<Form<AcceptForm>, FormRejection>,
) -> Result<Response, AuthError> {
    let land = |path: &str| Ok(land(&state.site_url, path));
    let form = match form {
        Ok(Form(form)) => form,
        Err(rejection) => return Ok(not_a_form(&rejection)),
    };
    if is_robot(form.website.as_deref()) {
        return land(landing::THANKS);
    }
    let Some(address) = form.email.as_deref().and_then(Address::parse) else {
        return land(landing::WRONG_ADDRESS);
    };
    if !state.invitation_form.post(ip) {
        return land(landing::LATER);
    }
    let Some(code) = form.code.filter(|code| secret::is_token(code)) else {
        return land(landing::DEAD_LINK);
    };
    if !invitation::accept(&state.pool, &state.history_key, &code, &address).await? {
        return land(landing::DEAD_LINK);
    }
    // Compté après un vrai code : qui connaît l'adresse d'un ami ne peut pas user ses e-mails du jour avec des codes faux.
    if !state.invitation_form.mail_to(&address) {
        return land(landing::LATER);
    }
    if state.limits.mail().is_err() {
        state.alerts.raise(Alert::NoMailLeft);
        return land(landing::LATER);
    }
    if let Err(error) = state
        .mailer
        .send(&invitation_email(&address.email, &state.site_url))
        .await
    {
        tracing::warn!(%error, "invitation e-mail not sent");
        return land(landing::LATER);
    }
    land(landing::THANKS)
}

//! `/v1/admin/invitations`: make a personal link for a friend, and see where each one stands. From the back office only:
//! a first name is no number.

use axum::Json;
use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::StatusCode;
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;

use super::AdminState;
use super::error::AdminError;
use super::web_session::WebAdmin;
use crate::auth::error::AuthError;
use crate::auth::invitation::{self, FOR_WHOM_MAX_CHARS, Invitation};
use crate::auth::routes::bounded;

#[derive(Deserialize)]
pub struct MakeRequest {
    for_whom: String,
}

/// The link is shown this once: only its digest is kept.
#[derive(Serialize)]
pub struct MadeLink {
    link: String,
    #[serde(with = "time::serde::rfc3339")]
    expires_at: OffsetDateTime,
}

pub async fn make(
    admin: WebAdmin,
    State(state): State<AdminState>,
    payload: Result<Json<MakeRequest>, JsonRejection>,
) -> Result<(StatusCode, Json<MadeLink>), AdminError> {
    let Json(request) = payload.map_err(AuthError::from)?;
    let for_whom = bounded(&request.for_whom, "for_whom", FOR_WHOM_MAX_CHARS)?;
    let made = invitation::make(&state.pool, for_whom, &admin.mailbox).await?;
    let answer = MadeLink {
        link: invitation::link(&state.site_url, &made.code),
        expires_at: made.expires_at,
    };
    Ok((StatusCode::CREATED, Json(answer)))
}

pub async fn list(_: WebAdmin, State(state): State<AdminState>) -> Result<Json<Vec<Invitation>>, AdminError> {
    Ok(Json(invitation::list(&state.pool).await?))
}

//! `/v1/admin/*`: for a signed-in admin only (`access::Admin`).

use axum::extract::rejection::QueryRejection;
use axum::extract::{Query, State};
use axum::routing::get;
use axum::{Json, Router};
use serde::Deserialize;

use super::AdminState;
use super::access::Admin;
use super::error::AdminError;
use super::stats::{self, Period, Stats};

pub fn api(state: AdminState) -> Router {
    Router::new().route("/admin/stats", get(stats)).with_state(state)
}

#[derive(Deserialize)]
struct StatsQuery {
    from: String,
    to: String,
}

async fn stats(
    _: Admin,
    State(state): State<AdminState>,
    query: Result<Query<StatsQuery>, QueryRejection>,
) -> Result<Json<Stats>, AdminError> {
    let Query(query) = query.map_err(|rejection| AdminError::InvalidRequest(rejection.body_text()))?;
    let period = Period::parse(&query.from, &query.to).map_err(AdminError::InvalidRequest)?;
    Ok(Json(stats::read(&state.pool, &period, state.eur_per_usd).await?))
}

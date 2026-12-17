//! `X-Souffle-Version`: every `/v1` request names its app version; below the minimum the answer is
//! `upgrade_required`. No auto-update exists, so old builds must get a readable answer, not a crash.

use std::sync::Arc;

use axum::extract::{Request, State};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};

use super::error::{ApiError, ErrorCode};
use crate::auth::session::VERSION_HEADER;

/// `major.minor.patch`, compared number by number (`0.10.0` is newer than `0.9.0`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct AppVersion(Vec<u64>);

impl AppVersion {
    pub fn parse(raw: &str) -> Option<Self> {
        let parts: Option<Vec<u64>> = raw.trim().split('.').map(|part| part.parse().ok()).collect();
        parts.filter(|parts| !parts.is_empty() && parts.len() <= 4).map(Self)
    }
}

/// A missing or unreadable header counts as too old: every build that talks to this server sends it.
pub async fn require_minimum(State(minimum): State<Arc<AppVersion>>, request: Request, next: Next) -> Response {
    let version = request
        .headers()
        .get(VERSION_HEADER)
        .and_then(|value| value.to_str().ok())
        .and_then(AppVersion::parse);
    match version {
        Some(version) if version >= *minimum => next.run(request).await,
        _ => ApiError::new(ErrorCode::UpgradeRequired, "this app version is no longer supported").into_response(),
    }
}

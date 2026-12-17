//! Calls to ElevenLabs and Anthropic paid with Souffle's keys, for signed-in accounts.
//! Audio never comes through here: the app gets a single-use ElevenLabs token and streams directly.
//! Text for Anthropic transits and is never stored nor logged.

pub mod allowlist;
pub mod answer_usage;
pub mod anthropic;
pub mod caller;
pub mod elevenlabs;
pub mod error;
pub mod in_flight;
pub mod messages;
pub mod routes;
pub mod scribe_session;
pub mod server_timing;
pub mod standing;
pub mod text_call;
pub mod transcription;

#[cfg(test)]
mod tests;

use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;
use uuid::Uuid;

use crate::alert::Alerts;
use crate::rate_limit::RateLimiter;
use crate::usage::access::Allowances;
use anthropic::Anthropic;
use elevenlabs::ElevenLabs;
use in_flight::InFlight;

#[derive(Clone)]
pub struct RelayState {
    pub pool: PgPool,
    pub elevenlabs: Arc<ElevenLabs>,
    pub anthropic: Arc<Anthropic>,
    pub allowances: Arc<Allowances>,
    pub alerts: Alerts,
    /// `caller::CALLS_PER_MINUTE` for each account.
    pub calls: Arc<RateLimiter<Uuid>>,
    pub text_calls: Arc<InFlight>,
}

impl FromRef<RelayState> for PgPool {
    fn from_ref(state: &RelayState) -> Self {
        state.pool.clone()
    }
}

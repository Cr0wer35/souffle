//! Calls to ElevenLabs and Anthropic paid with Souffle's keys, for signed-in accounts.
//! Audio never comes through here: the app gets a single-use ElevenLabs token and streams directly.
//! Text for Anthropic transits and is never stored nor logged.

pub mod allowlist;
pub mod anthropic;
pub mod elevenlabs;
pub mod error;
pub mod routes;

#[cfg(test)]
mod tests;

use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;

use crate::usage::quota::Limits;
use anthropic::Anthropic;
use elevenlabs::ElevenLabs;

#[derive(Clone)]
pub struct RelayState {
    pub pool: PgPool,
    pub elevenlabs: Arc<ElevenLabs>,
    pub anthropic: Arc<Anthropic>,
    pub quotas: Arc<Limits>,
}

impl FromRef<RelayState> for PgPool {
    fn from_ref(state: &RelayState) -> Self {
        state.pool.clone()
    }
}

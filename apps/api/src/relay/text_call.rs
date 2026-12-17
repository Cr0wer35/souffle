//! One text call, from the provider's first byte to its usage row. It runs in its own task and goes to its end even when
//! the app has left: the provider bills it either way, and its slot must stay taken until then.

use std::sync::Arc;
use std::time::Duration;

use axum::body::{Body, Bytes};
use axum::http::header;
use axum::response::{IntoResponse, Response};
use sqlx::PgPool;
use tokio::sync::{mpsc, oneshot};
use tokio_stream::wrappers::ReceiverStream;
use tracing::Instrument;
use uuid::Uuid;

use super::allowlist::AllowedRequest;
use super::answer_usage::{AnswerUsage, StreamMeter};
use super::anthropic::{Anthropic, StreamedAnswer};
use super::error::{RelayError, UpstreamFailure};
use super::in_flight::Slot;
use super::server_timing::ProviderTime;
use crate::usage::record::{self, Status, TextUsage};

/// Pieces waiting for a slow app before the provider is made to wait too.
const PIECES_AHEAD: usize = 32;
/// A Mac asleep in the middle of an answer reads nothing more and closes nothing either.
const APP_PATIENCE: Duration = Duration::from_secs(60);

pub struct TextCall {
    /// Its usage row, already written at the most it can cost.
    pub id: Uuid,
    pub pool: PgPool,
    pub anthropic: Arc<Anthropic>,
    pub provider: ProviderTime,
    pub request: AllowedRequest,
    /// Given back when the call is over and counted.
    pub slot: Slot,
}

/// Nobody may be listening any more: the app has left.
type Reply = oneshot::Sender<Result<Response, RelayError>>;

impl TextCall {
    pub async fn run(self) -> Result<Response, RelayError> {
        let (reply, answer) = oneshot::channel();
        let to_its_end = async move {
            if self.request.streams {
                self.stream(reply).await;
            } else {
                self.whole(reply).await;
            }
            drop(self.slot);
        };
        tokio::spawn(to_its_end.in_current_span());
        answer.await.unwrap_or(Err(RelayError::Interrupted))
    }

    async fn whole(&self, reply: Reply) {
        let answer = match self.provider.of(self.anthropic.forward(&self.request)).await {
            Ok(answer) => {
                self.count(AnswerUsage::of(&answer), Status::Ok).await;
                Ok(([(header::CONTENT_TYPE, "application/json")], answer).into_response())
            }
            Err(failure) => Err(self.failed(failure).await),
        };
        let _ = reply.send(answer);
    }

    async fn stream(&self, reply: Reply) {
        let upstream = match self.provider.of(self.anthropic.open(&self.request)).await {
            Ok(upstream) => upstream,
            Err(failure) => {
                let _ = reply.send(Err(self.failed(failure).await));
                return;
            }
        };
        let (pieces, received) = mpsc::channel(PIECES_AHEAD);
        let headers = [
            (header::CONTENT_TYPE, "text/event-stream; charset=utf-8"),
            // Caddy laisse alors passer tel quel : compresser des morceaux de vingt octets les alourdit.
            (header::CACHE_CONTROL, "no-cache, no-transform"),
        ];
        let body = Body::from_stream(ReceiverStream::new(received));
        let _ = reply.send(Ok((headers, body).into_response()));
        self.count(copy(upstream, pieces).await, Status::Ok).await;
    }

    /// Records the failure and gives back what the app is told. An answer that did not come to its end may be billed.
    async fn failed(&self, failure: UpstreamFailure) -> RelayError {
        let status = if failure.is_bad_request() {
            Status::InvalidRequest
        } else {
            Status::UpstreamUnavailable
        };
        match failure {
            UpstreamFailure::Unfinished(_) => self.count(AnswerUsage::default(), status).await,
            UpstreamFailure::MissingKey(_) | UpstreamFailure::Unreachable(_) | UpstreamFailure::Refused(..) => {
                let free = TextUsage {
                    model: Some(self.request.model.clone()),
                    ..TextUsage::default()
                };
                self.write(&free, status).await;
            }
        }
        failure.into()
    }

    async fn count(&self, usage: AnswerUsage, status: Status) {
        self.write(&usage.charge(&self.request), status).await;
    }

    /// An answer already paid for goes out even if its row cannot be corrected.
    async fn write(&self, usage: &TextUsage, status: Status) {
        if let Err(error) = record::text_ended(&self.pool, self.id, usage, status).await {
            tracing::error!(error = %error, "a text call keeps its estimated cost");
        }
    }
}

/// Passes the answer on as it arrives, and reads it to its end even when nobody listens any more: its tokens come last.
async fn copy(mut upstream: StreamedAnswer, pieces: mpsc::Sender<Result<Bytes, UpstreamFailure>>) -> AnswerUsage {
    // Plus personne n'écoute, ou l'app dort : on continue seulement pour compter.
    let mut listener = Some(pieces);
    let mut meter = StreamMeter::default();
    loop {
        match upstream.piece().await {
            Ok(Some(piece)) => {
                meter.read(&piece);
                if let Some(pieces) = &listener
                    && pieces.send_timeout(Ok(piece), APP_PATIENCE).await.is_err()
                {
                    listener = None;
                }
            }
            Ok(None) => break,
            // La connexion de l'app casse aussi : une réponse coupée ne doit pas passer pour finie.
            Err(failure) => {
                if let Some(pieces) = &listener {
                    let _ = pieces.send_timeout(Err(failure), APP_PATIENCE).await;
                }
                break;
            }
        }
    }
    meter.usage()
}

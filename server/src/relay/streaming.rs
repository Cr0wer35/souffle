//! Passes a streamed answer on to the app as it arrives, and reads it to its end even when the app has left: it is
//! paid for either way, and its tokens come last.

use axum::body::{Body, Bytes};
use tokio::sync::mpsc;
use tokio_stream::wrappers::ReceiverStream;

use super::answer_usage::{AnswerUsage, StreamMeter};

/// Pieces waiting for a slow app before the provider is made to wait too.
const PIECES_AHEAD: usize = 32;

/// `at_end` runs once the provider is done, cut short or not.
pub fn pass_on<F, Fut>(upstream: reqwest::Response, at_end: F) -> Body
where
    F: FnOnce(AnswerUsage) -> Fut + Send + 'static,
    Fut: Future<Output = ()> + Send,
{
    let (pieces, received) = mpsc::channel(PIECES_AHEAD);
    tokio::spawn(async move {
        let usage = copy(upstream, pieces).await;
        at_end(usage).await;
    });
    Body::from_stream(ReceiverStream::new(received))
}

async fn copy(mut upstream: reqwest::Response, pieces: mpsc::Sender<Result<Bytes, reqwest::Error>>) -> AnswerUsage {
    let mut meter = StreamMeter::default();
    loop {
        match upstream.chunk().await {
            Ok(Some(piece)) => {
                meter.read(&piece);
                // Plus personne n'écoute : on continue seulement pour compter.
                let _ = pieces.send(Ok(piece)).await;
            }
            Ok(None) => break,
            // La connexion de l'app casse aussi : une réponse coupée ne doit pas passer pour finie.
            Err(error) => {
                let _ = pieces.send(Err(error)).await;
                break;
            }
        }
    }
    meter.usage()
}

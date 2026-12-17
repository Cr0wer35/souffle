//! `Server-Timing` on the relay's answers: what the provider took and what we added, in milliseconds. Numbers only: no
//! text, no identifier. Nothing of it is kept.

use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use axum::extract::Request;
use axum::http::HeaderValue;
use axum::middleware::Next;
use axum::response::Response;

/// How long the provider of one request took. Absent when the request was refused before it was called.
#[derive(Clone, Default)]
pub struct ProviderTime(Arc<OnceLock<Duration>>);

impl ProviderTime {
    /// Waits for the one call a request makes, and keeps how long it took, whatever it answers.
    pub async fn of<T>(&self, call: impl Future<Output = T>) -> T {
        let left = Instant::now();
        let answer = call.await;
        let _ = self.0.set(left.elapsed());
        answer
    }
}

/// Layer of a relay route. `server`: from the request's headers to the answer's, without `provider`; it holds the session,
/// the database, and the wait for a body that comes slowly.
///
/// A streamed answer leaves with what is known before its first byte: `provider` is then until it accepted the request.
/// How long all of it took is in `usage_events.duration_ms`, as for every text.
pub async fn say(mut request: Request, next: Next) -> Response {
    let arrived = Instant::now();
    let provider = ProviderTime::default();
    request.extensions_mut().insert(provider.clone());
    let mut response = next.run(request).await;
    let whole = arrived.elapsed();
    let said = match provider.0.get() {
        Some(provider) => {
            let server = whole.saturating_sub(*provider);
            format!("server;dur={:.1}, provider;dur={:.1}", ms(server), ms(*provider))
        }
        None => format!("server;dur={:.1}", ms(whole)),
    };
    let said = HeaderValue::try_from(said).expect("names and numbers make a header");
    response.headers_mut().insert("server-timing", said);
    response
}

fn ms(time: Duration) -> f64 {
    time.as_secs_f64() * 1000.0
}

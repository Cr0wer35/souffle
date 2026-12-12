//! Souffle's API: wiring only.

mod auth;
mod config;
mod db;
mod email;
mod http;
mod relay;
mod usage;

use std::net::SocketAddr;
use std::sync::Arc;

use auth::AuthState;
use auth::rate_limit::SignInLimits;
use config::{Config, MailerConfig};
use email::Mailer;
use email::brevo::BrevoMailer;
use email::console::ConsoleMailer;
use http::version::AppVersion;
use relay::RelayState;
use relay::anthropic::Anthropic;
use relay::elevenlabs::ElevenLabs;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();

    let config = Config::from_env()?;
    let minimum_version = AppVersion::parse(&config.min_app_version)
        .ok_or_else(|| format!("SOUFFLE_MIN_APP_VERSION is not a version: {}", config.min_app_version))?;
    let pool = db::connect(&config.database_url).await?;
    db::migrate(&pool).await?;

    let quotas = Arc::new(config.quotas);
    let relay = RelayState {
        pool: pool.clone(),
        quotas: quotas.clone(),
        text_calls: Default::default(),
        elevenlabs: Arc::new(ElevenLabs::new(
            config.elevenlabs.base_url,
            upstream_key("ElevenLabs", config.elevenlabs.api_key),
        )?),
        anthropic: Arc::new(Anthropic::new(
            config.anthropic.base_url,
            upstream_key("Anthropic", config.anthropic.api_key),
        )?),
    };
    let auth = AuthState {
        pool,
        mailer: mailer(config.mailer)?,
        public_url: config.public_url.into(),
        quotas,
        limits: Arc::new(SignInLimits::new(
            config.links_per_email_per_hour,
            config.links_per_ip_per_hour,
        )),
    };
    let app = http::router(auth, relay, minimum_version, config.trust_forwarded_for);

    let listener = tokio::net::TcpListener::bind(config.bind_addr).await?;
    tracing::info!(address = %config.bind_addr, "listening");
    axum::serve(listener, app.into_make_service_with_connect_info::<SocketAddr>())
        .with_graceful_shutdown(shutdown_signal())
        .await?;
    Ok(())
}

fn mailer(config: MailerConfig) -> Result<Arc<dyn Mailer>, reqwest::Error> {
    match config {
        MailerConfig::Console => {
            tracing::warn!("console mailer: sign-in e-mails are printed on stdout, not sent");
            Ok(Arc::new(ConsoleMailer))
        }
        MailerConfig::Brevo {
            api_key,
            sender_email,
            sender_name,
        } => Ok(Arc::new(BrevoMailer::new(api_key, sender_email, sender_name)?)),
    }
}

/// A missing key does not stop the server: its routes answer `upstream_unavailable`.
fn upstream_key(provider: &str, key: Option<String>) -> Option<String> {
    if key.is_none() {
        tracing::warn!(provider, "no API key: its relay routes answer upstream_unavailable");
    }
    key
}

async fn shutdown_signal() {
    let interrupt = tokio::signal::ctrl_c();
    let mut terminate =
        tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()).expect("SIGTERM handler installs");
    tokio::select! {
        _ = interrupt => {}
        _ = terminate.recv() => {}
    }
}

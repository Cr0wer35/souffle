//! Souffle's API: wiring only.

mod admin;
mod auth;
mod config;
mod db;
mod email;
mod http;
mod relay;
mod usage;

use std::net::SocketAddr;
use std::sync::Arc;

use admin::AdminState;
use admin::access::Admins;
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

    let admins = Admins::parse(&config.admin_emails)
        .map_err(|entry| format!("SOUFFLE_ADMIN_EMAILS: not an address: {entry}"))?;
    let admin = AdminState {
        pool: pool.clone(),
        admins: Arc::new(admins),
        eur_per_usd: config.eur_per_usd,
    };
    tokio::spawn(purge_sign_in_tokens_daily(pool.clone()));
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
    let app = http::router(auth, relay, admin, minimum_version, config.trust_forwarded_for);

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

/// Once at start, then every 24 hours; a failure is logged and retried the next day.
async fn purge_sign_in_tokens_daily(pool: sqlx::PgPool) {
    let mut every_day = tokio::time::interval(std::time::Duration::from_secs(24 * 3600));
    loop {
        every_day.tick().await;
        match auth::magic_link::purge_expired(&pool).await {
            Ok(purged) => tracing::info!(purged, "expired sign-in tokens purged"),
            Err(error) => tracing::error!(error = %error, "purge of expired sign-in tokens failed"),
        }
    }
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

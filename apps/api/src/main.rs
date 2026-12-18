//! Souffle's API: wiring only.

mod admin;
mod alert;
mod auth;
mod billing;
mod config;
mod db;
mod email;
mod feedback;
mod http;
mod progress;
mod rate_limit;
mod relay;
mod usage;
mod windows;

use std::net::SocketAddr;
use std::sync::Arc;

use admin::AdminState;
use admin::access::Admins;
use alert::Alerts;
use auth::AuthState;
use auth::address::Address;
use auth::limits::SignInLimits;
use billing::stripe::Stripe;
use billing::{BillingState, PAGES_PER_HOUR};
use config::{Config, MailerConfig};
use email::Mailer;
use email::brevo::BrevoMailer;
use email::console::ConsoleMailer;
use feedback::FeedbackState;
use http::version::AppVersion;
use progress::ProgressState;
use rate_limit::RateLimiter;
use relay::RelayState;
use relay::anthropic::{Anthropic, Patience};
use relay::caller::CALLS_PER_MINUTE;
use relay::elevenlabs::ElevenLabs;
use relay::in_flight::InFlight;
use windows::WindowsState;

/// `souffle-api` serves; `souffle-api migrate` applies the migrations and ends, for local runs and tests. The server
/// never migrates, and in production neither does this binary: deploy/migrate.sh applies git's SQL files with psql, as
/// the role that owns the schema, which the server's role is not (deploy/compose.yaml).
#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();

    match std::env::args().nth(1).as_deref() {
        None => serve().await,
        Some("migrate") => migrate().await,
        Some(other) => {
            Err(format!("unknown command {other:?}: none to serve, `migrate` to apply the migrations").into())
        }
    }
}

async fn migrate() -> Result<(), Box<dyn std::error::Error>> {
    let pool = db::connect(&config::database_url()?).await?;
    db::migrate(&pool).await?;
    tracing::info!("migrations applied");
    Ok(())
}

async fn serve() -> Result<(), Box<dyn std::error::Error>> {
    let config = Config::from_env()?;
    let minimum_version = AppVersion::parse(&config.min_app_version)
        .ok_or_else(|| format!("SOUFFLE_MIN_APP_VERSION is not a version: {}", config.min_app_version))?;
    let pool = db::connect(&config.database_url).await?;

    let admins = Admins::parse(&config.admin_emails)
        .map_err(|entry| format!("SOUFFLE_ADMIN_EMAILS: not an address: {entry}"))?;
    let reply_to = match config.reply_to {
        Some(entry) => {
            Some(Address::parse(&entry).ok_or_else(|| format!("SOUFFLE_REPLY_TO: not an address: {entry}"))?)
        }
        None => None,
    };
    let mailer = mailer(config.mailer)?;
    let admin_emails = admins.emails();
    let stripe_key = upstream_key("Stripe", config.stripe.api_key);
    let (stripe_key, webhook_secret) =
        billing::secrets(stripe_key, config.stripe_webhook_secret, &admin_emails)?.unzip();
    let alerts = Alerts::new(pool.clone(), mailer.clone(), admin_emails);
    let allowances = Arc::new(config.allowances);
    let limits = Arc::new(SignInLimits::new(&config.sign_in_caps));
    let admin = AdminState {
        pool: pool.clone(),
        admins: Arc::new(admins),
        url: config.admin_url.map(Into::into),
        mailer: mailer.clone(),
        reply_to: reply_to.map(|address| address.email.into()),
        limits: limits.clone(),
        allowances: allowances.clone(),
        eur_per_usd: config.eur_per_usd,
        site_url: config.site_url.as_str().into(),
    };
    let feedback = FeedbackState {
        pool: pool.clone(),
        alerts: alerts.clone(),
        anonymous: Arc::new(RateLimiter::per_hour(feedback::record::ANONYMOUS_PER_HOUR)),
    };
    let progress = ProgressState {
        pool: pool.clone(),
        history_key: config.history_key.clone(),
    };
    let text_calls = Arc::new(InFlight::default());
    let relay = RelayState {
        pool: pool.clone(),
        allowances: allowances.clone(),
        alerts: alerts.clone(),
        calls: Arc::new(RateLimiter::per_minute(CALLS_PER_MINUTE)),
        text_calls: text_calls.clone(),
        elevenlabs: Arc::new(ElevenLabs::new(
            config.elevenlabs.base_url,
            upstream_key("ElevenLabs", config.elevenlabs.api_key),
        )?),
        anthropic: Arc::new(Anthropic::new(
            config.anthropic.base_url,
            upstream_key("Anthropic", config.anthropic.api_key),
            Patience::default(),
        )?),
    };
    let billing = BillingState {
        pool: pool.clone(),
        stripe: Arc::new(Stripe::new(config.stripe.base_url, stripe_key)?),
        webhook_secret,
        alerts: alerts.clone(),
        history_key: config.history_key.clone(),
        public_url: config.public_url.as_str().into(),
        site_url: config.site_url.as_str().into(),
        mailer: mailer.clone(),
        limits: limits.clone(),
        pages: Arc::new(RateLimiter::per_hour(PAGES_PER_HOUR)),
        leaving_form: Default::default(),
        turns: Default::default(),
    };
    let windows = WindowsState::new(
        pool.clone(),
        mailer.clone(),
        alerts.clone(),
        limits.clone(),
        config.public_url.as_str().into(),
        config.site_url.as_str().into(),
    );
    let auth = AuthState {
        pool,
        mailer,
        alerts,
        public_url: config.public_url.into(),
        limits,
        history_key: config.history_key,
        allowances,
        site_url: config.site_url.as_str().into(),
        invitation_form: Default::default(),
    };
    tokio::spawn(every_day(billing.clone(), auth.clone()));
    let services = http::Services {
        auth,
        relay,
        billing,
        feedback,
        progress,
        admin,
        windows,
    };
    let app = http::router(services, minimum_version, config.proxy_secret);

    let listener = tokio::net::TcpListener::bind(config.bind_addr).await?;
    tracing::info!(address = %config.bind_addr, "listening");
    axum::serve(listener, app.into_make_service_with_connect_info::<SocketAddr>())
        .with_graceful_shutdown(shutdown_signal())
        .await?;
    // Les appels dont l'app est partie n'ont plus de connexion, mais ils coûtent : on les compte avant de s'arrêter.
    text_calls.finished().await;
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
        tracing::warn!(provider, "no API key: its routes answer upstream_unavailable");
    }
    key
}

/// What must not be kept, and what Stripe says of everybody: once at start, then every 24 hours. A failure is logged and
/// retried the next day.
async fn every_day(billing: BillingState, auth: AuthState) {
    let pool = auth.pool.clone();
    let mut every_day = tokio::time::interval(std::time::Duration::from_secs(24 * 3600));
    loop {
        every_day.tick().await;
        match auth::magic_link::purge_expired(&pool).await {
            Ok(purged) => tracing::info!(purged, "expired sign-in tokens purged"),
            Err(error) => tracing::error!(error = %error, "purge of expired sign-in tokens failed"),
        }
        match usage::record::forget_deleted_accounts(&pool).await {
            Ok(forgotten) => tracing::info!(forgotten, "calls of deleted accounts made anonymous"),
            Err(error) => tracing::error!(error = %error, "calls of deleted accounts still carry an id"),
        }
        match admin::web_session::forget_expired(&pool).await {
            Ok(deleted) => tracing::info!(deleted, "ended back office sessions deleted"),
            Err(error) => tracing::error!(error = %error, "ended back office sessions not deleted"),
        }
        match feedback::record::forget_dictations(&pool).await {
            Ok(erased) => tracing::info!(erased, "texts of reported dictations erased"),
            Err(error) => tracing::error!(error = %error, "texts of reported dictations not erased"),
        }
        match auth::trial_history::forget_old(&pool).await {
            Ok(deleted) => tracing::info!(deleted, "traces of accounts deleted long ago forgotten"),
            Err(error) => tracing::error!(error = %error, "traces of accounts deleted long ago not forgotten"),
        }
        match windows::waitlist::forget(&pool).await {
            Ok(deleted) => tracing::info!(deleted, "unconfirmed or old Windows entries deleted"),
            Err(error) => tracing::error!(error = %error, "Windows entries not deleted"),
        }
        match feedback::record::forget_old(&pool).await {
            Ok(deleted) => tracing::info!(deleted, "old feedback deleted"),
            Err(error) => tracing::error!(error = %error, "old feedback not deleted"),
        }
        match progress::record::forget_old_batches(&pool).await {
            Ok(deleted) => tracing::info!(deleted, "ids of progress batches of over 90 days deleted"),
            Err(error) => tracing::error!(error = %error, "ids of old progress batches not deleted"),
        }
        auth::invitation::every_night(&auth).await;
        billing::every_night(&billing).await;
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

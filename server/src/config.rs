//! Configuration read once at startup from the environment.
//! Secrets come from `NAME` or from the file named by `NAME_FILE` (Docker secrets).
//! No `Debug` on these types: a stray `{:?}` would print the keys.

use std::env;
use std::net::SocketAddr;

use crate::auth::limits::SignInCaps;
use crate::auth::trial_history::HistoryKey;
use crate::http::client_ip::ProxySecret;
use crate::usage::access::{self, Allowances};
use crate::usage::quota::Limits;

pub struct Config {
    pub bind_addr: SocketAddr,
    pub database_url: String,
    /// Base URL written in the sign-in e-mail, e.g. `https://api.souffle.app`.
    pub public_url: String,
    /// The public site, where the Windows form sends people back, e.g. `https://trysouffle.com`.
    pub site_url: String,
    /// Oldest app version still served, e.g. `0.1.0`.
    pub min_app_version: String,
    /// What our proxy (Traefik, Caddy) says on each request it passes on: with it, the client IP is the last
    /// `X-Forwarded-For` entry. None for a local run, where the peer is the client.
    pub proxy_secret: Option<ProxySecret>,
    pub mailer: MailerConfig,
    pub sign_in_caps: SignInCaps,
    /// Lost, and every deleted account gets a new trial: kept outside the server too (`deploy/README.md`).
    pub history_key: HistoryKey,
    pub elevenlabs: UpstreamConfig,
    pub anthropic: UpstreamConfig,
    /// Payments, in test mode only (`billing::stripe`).
    pub stripe: UpstreamConfig,
    pub stripe_webhook_secret: Option<String>,
    pub allowances: Allowances,
    /// Comma-separated e-mails of the accounts that may read `/v1/admin/stats`, and that get the alerts.
    pub admin_emails: String,
    /// Where the back office is, e.g. `https://admin.souffle.app`. Without it, nobody signs in to it.
    pub admin_url: Option<String>,
    /// Where people's answers to our replies to their feedback go, e.g. `bonjour@souffle.app`. None: to the sender.
    pub reply_to: Option<String>,
    /// Euros for one dollar, for the admin's estimated cost.
    pub eur_per_usd: f64,
}

/// A provider the server calls. Without a key the server still starts; its routes answer
/// `upstream_unavailable`.
pub struct UpstreamConfig {
    pub base_url: String,
    pub api_key: Option<String>,
}

pub enum MailerConfig {
    /// Local runs: the e-mail is printed on stdout, never sent.
    Console,
    Brevo {
        api_key: String,
        sender_email: String,
        sender_name: String,
    },
}

#[derive(Debug, thiserror::Error)]
pub enum ConfigError {
    #[error("{0} is missing")]
    Missing(&'static str),
    #[error("{0} is invalid: {1}")]
    Invalid(&'static str, String),
    #[error("cannot read {0}: {1}")]
    Unreadable(String, std::io::Error),
    #[error("{0} is empty")]
    EmptyFile(String),
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        Ok(Self {
            bind_addr: parsed("SOUFFLE_BIND", "0.0.0.0:8080")?,
            database_url: database_url()?,
            public_url: optional("SOUFFLE_PUBLIC_URL")
                .unwrap_or_else(|| "http://localhost:8080".to_owned())
                .trim_end_matches('/')
                .to_owned(),
            site_url: optional("SOUFFLE_SITE_URL")
                .unwrap_or_else(|| "https://trysouffle.com".to_owned())
                .trim_end_matches('/')
                .to_owned(),
            min_app_version: optional("SOUFFLE_MIN_APP_VERSION").unwrap_or_else(|| "0.1.0".to_owned()),
            proxy_secret: proxy_secret()?,
            mailer: mailer()?,
            sign_in_caps: sign_in_caps()?,
            history_key: history_key()?,
            elevenlabs: upstream("ELEVENLABS", "https://api.elevenlabs.io")?,
            anthropic: upstream("ANTHROPIC", "https://api.anthropic.com")?,
            stripe: upstream("STRIPE", "https://api.stripe.com")?,
            stripe_webhook_secret: optional_secret("STRIPE_WEBHOOK_SECRET")?,
            allowances: allowances()?,
            admin_emails: optional("SOUFFLE_ADMIN_EMAILS").unwrap_or_default(),
            admin_url: optional("SOUFFLE_ADMIN_URL").map(|url| url.trim_end_matches('/').to_owned()),
            reply_to: optional("SOUFFLE_REPLY_TO"),
            eur_per_usd: parsed("SOUFFLE_EUR_PER_USD", "0.86")?,
        })
    }
}

fn mailer() -> Result<MailerConfig, ConfigError> {
    match optional("SOUFFLE_MAILER").as_deref() {
        Some("console") => Ok(MailerConfig::Console),
        Some("brevo") => Ok(MailerConfig::Brevo {
            api_key: secret("BREVO_API_KEY")?,
            sender_email: optional("SOUFFLE_MAIL_FROM").ok_or(ConfigError::Missing("SOUFFLE_MAIL_FROM"))?,
            sender_name: optional("SOUFFLE_MAIL_FROM_NAME").unwrap_or_else(|| "Souffle".to_owned()),
        }),
        Some(other) => Err(ConfigError::Invalid(
            "SOUFFLE_MAILER",
            format!("{other} (console or brevo)"),
        )),
        None => Err(ConfigError::Missing("SOUFFLE_MAILER")),
    }
}

fn sign_in_caps() -> Result<SignInCaps, ConfigError> {
    Ok(SignInCaps {
        links_per_email_per_hour: parsed("SOUFFLE_LINKS_PER_EMAIL_PER_HOUR", "5")?,
        links_per_ip_per_hour: parsed("SOUFFLE_LINKS_PER_IP_PER_HOUR", "20")?,
        links_per_ip_per_day: parsed("SOUFFLE_LINKS_PER_IP_PER_DAY", "40")?,
        // Un peu sous les 300 de l'offre gratuite de Brevo : l'alerte part par le même compte.
        mails_per_day: parsed("SOUFFLE_MAILS_PER_DAY", "280")?,
        sign_ins_per_ip_per_hour: parsed("SOUFFLE_SIGN_INS_PER_IP_PER_HOUR", "60")?,
        new_accounts_per_ip_per_day: parsed("SOUFFLE_NEW_ACCOUNTS_PER_IP_PER_DAY", "10")?,
    })
}

fn history_key() -> Result<HistoryKey, ConfigError> {
    const NAME: &str = "SOUFFLE_TRIAL_HISTORY_KEY";
    HistoryKey::new(&secret(NAME)?)
        .ok_or_else(|| ConfigError::Invalid(NAME, format!("at least {} characters", HistoryKey::MIN_CHARS)))
}

fn proxy_secret() -> Result<Option<ProxySecret>, ConfigError> {
    const NAME: &str = "SOUFFLE_PROXY_SECRET";
    let too_short = || ConfigError::Invalid(NAME, format!("at least {} characters", ProxySecret::MIN_CHARS));
    optional_secret(NAME)?
        .map(|secret| ProxySecret::new(&secret).ok_or_else(too_short))
        .transpose()
}

fn allowances() -> Result<Allowances, ConfigError> {
    let dictation_minutes: u32 = parsed("SOUFFLE_DAILY_DICTATION_MINUTES", "60")?;
    let meeting_minutes: u32 = parsed("SOUFFLE_DAILY_MEETING_MINUTES", "180")?;
    let trials_daily_dollars: u64 = parsed("SOUFFLE_TRIALS_DAILY_BUDGET_DOLLARS", "10")?;
    let testers_daily_dollars: u64 = parsed("SOUFFLE_TESTERS_DAILY_BUDGET_DOLLARS", "10")?;
    let free_daily_dollars: u64 = parsed("SOUFFLE_FREE_DAILY_BUDGET_DOLLARS", "10")?;
    Ok(Allowances {
        trial: Limits {
            dictation_seconds: dictation_minutes.saturating_mul(60),
            meeting_seconds: meeting_minutes.saturating_mul(60),
            text_microdollars: parsed("SOUFFLE_DAILY_TEXT_MICRODOLLARS", "500000")?,
            transcription_tokens: parsed("SOUFFLE_DAILY_TRANSCRIPTION_TOKENS", "300")?,
            meeting_tokens: parsed("SOUFFLE_DAILY_MEETING_TOKENS", "30")?,
            active_meeting_tokens: parsed("SOUFFLE_ACTIVE_MEETING_TOKENS", "3")?,
        },
        friend: access::FRIEND,
        subscriber: access::SUBSCRIBER,
        free: access::FREE,
        trials_daily_microdollars: trials_daily_dollars.saturating_mul(1_000_000),
        testers_daily_microdollars: testers_daily_dollars.saturating_mul(1_000_000),
        free_daily_microdollars: free_daily_dollars.saturating_mul(1_000_000),
    })
}

/// `<PREFIX>_BASE_URL` (tests point it at a local fake) and `<PREFIX>_API_KEY` or `_FILE`.
fn upstream(prefix: &'static str, default_base_url: &str) -> Result<UpstreamConfig, ConfigError> {
    let base_url = optional(&format!("{prefix}_BASE_URL")).unwrap_or_else(|| default_base_url.to_owned());
    Ok(UpstreamConfig {
        base_url: base_url.trim_end_matches('/').to_owned(),
        api_key: optional_secret(&format!("{prefix}_API_KEY"))?,
    })
}

/// `DATABASE_URL` or `DATABASE_URL_FILE`: all `souffle-api migrate` reads, and the first thing the server does.
pub fn database_url() -> Result<String, ConfigError> {
    secret("DATABASE_URL")
}

fn secret(name: &'static str) -> Result<String, ConfigError> {
    optional_secret(name)?.ok_or(ConfigError::Missing(name))
}

/// `NAME` if set, otherwise the trimmed content of the file named by `NAME_FILE`.
fn optional_secret(name: &str) -> Result<Option<String>, ConfigError> {
    if let Some(value) = optional(name) {
        return Ok(Some(value));
    }
    let Some(path) = optional(&format!("{name}_FILE")) else {
        return Ok(None);
    };
    read_secret_file(path).map(Some)
}

fn read_secret_file(path: String) -> Result<String, ConfigError> {
    let content = std::fs::read_to_string(&path).map_err(|err| ConfigError::Unreadable(path.clone(), err))?;
    match content.trim() {
        "" => Err(ConfigError::EmptyFile(path)),
        secret => Ok(secret.to_owned()),
    }
}

fn parsed<T: std::str::FromStr>(name: &'static str, default: &str) -> Result<T, ConfigError>
where
    T::Err: std::fmt::Display,
{
    let raw = optional(name).unwrap_or_else(|| default.to_owned());
    raw.parse()
        .map_err(|err: T::Err| ConfigError::Invalid(name, err.to_string()))
}

fn optional(name: &str) -> Option<String> {
    env::var(name).ok().filter(|value| !value.is_empty())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn secret_file(content: &str) -> String {
        let path = env::temp_dir().join(format!("souffle-secret-{}", uuid::Uuid::new_v4()));
        std::fs::write(&path, content).expect("write the secret file");
        path.to_string_lossy().into_owned()
    }

    #[test]
    fn a_secret_file_is_read_without_its_line_break() {
        let path = secret_file("key-123\n");
        assert_eq!(read_secret_file(path.clone()).ok().as_deref(), Some("key-123"));
        std::fs::remove_file(path).expect("remove the secret file");
    }

    /// An empty key would leave the api healthy, and every dictation refused.
    #[test]
    fn an_empty_secret_file_stops_the_start() {
        let path = secret_file("\n");
        assert!(matches!(read_secret_file(path.clone()), Err(ConfigError::EmptyFile(named)) if named == path));
        std::fs::remove_file(path).expect("remove the secret file");
    }
}

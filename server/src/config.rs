//! Configuration read once at startup from the environment.
//! Secrets come from `NAME` or from the file named by `NAME_FILE` (Docker secrets).

use std::env;
use std::net::SocketAddr;

#[derive(Debug)]
pub struct Config {
    pub bind_addr: SocketAddr,
    pub database_url: String,
    /// Base URL written in the sign-in e-mail, e.g. `https://api.souffle.app`.
    pub public_url: String,
    /// Oldest app version still served, e.g. `0.1.0`.
    pub min_app_version: String,
    /// Only behind Caddy: the client IP is the last `X-Forwarded-For` entry, the one Caddy appended.
    pub trust_forwarded_for: bool,
    pub mailer: MailerConfig,
    pub links_per_email_per_hour: u32,
    pub links_per_ip_per_hour: u32,
}

#[derive(Debug)]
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
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        Ok(Self {
            bind_addr: parsed("SOUFFLE_BIND", "0.0.0.0:8080")?,
            database_url: secret("DATABASE_URL")?,
            public_url: optional("SOUFFLE_PUBLIC_URL")
                .unwrap_or_else(|| "http://localhost:8080".to_owned())
                .trim_end_matches('/')
                .to_owned(),
            min_app_version: optional("SOUFFLE_MIN_APP_VERSION").unwrap_or_else(|| "0.1.0".to_owned()),
            trust_forwarded_for: parsed("SOUFFLE_TRUST_FORWARDED_FOR", "false")?,
            mailer: mailer()?,
            links_per_email_per_hour: parsed("SOUFFLE_LINKS_PER_EMAIL_PER_HOUR", "5")?,
            links_per_ip_per_hour: parsed("SOUFFLE_LINKS_PER_IP_PER_HOUR", "20")?,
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

/// `NAME` if set, otherwise the trimmed content of the file named by `NAME_FILE`.
fn secret(name: &'static str) -> Result<String, ConfigError> {
    if let Some(value) = optional(name) {
        return Ok(value);
    }
    let path = optional(&format!("{name}_FILE")).ok_or(ConfigError::Missing(name))?;
    let content = std::fs::read_to_string(&path).map_err(|err| ConfigError::Unreadable(path, err))?;
    Ok(content.trim().to_owned())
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

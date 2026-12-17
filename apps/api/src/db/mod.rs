//! The Postgres pool and the embedded migrations.

use sqlx::PgPool;
use sqlx::postgres::PgPoolOptions;

#[cfg(test)]
mod tests;

pub async fn connect(database_url: &str) -> Result<PgPool, sqlx::Error> {
    PgPoolOptions::new().max_connections(10).connect(database_url).await
}

/// Applies the migrations this binary knows and ignores newer ones: rolling back is starting the
/// previous image on the newer schema (migrations are additive, fixed forward).
pub async fn migrate(pool: &PgPool) -> Result<(), sqlx::migrate::MigrateError> {
    let mut migrator = sqlx::migrate!();
    migrator.set_ignore_missing(true);
    migrator.run(pool).await
}

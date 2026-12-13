# souffle-api image. Build context: server/ (compose.yaml sets it).
# cargo-chef builds the dependencies in their own layer: a code change rebuilds only the crate.

FROM lukemathwalker/cargo-chef:0.1.78-rust-1.100.1-slim-trixie AS chef
WORKDIR /app

FROM chef AS planner
COPY . .
RUN cargo chef prepare --recipe-path recipe.json

FROM chef AS builder
COPY --from=planner /app/recipe.json recipe.json
RUN cargo chef cook --release --recipe-path recipe.json
COPY . .
# Queries are checked against the committed .sqlx/, without a database at build time.
ENV SQLX_OFFLINE=true
RUN cargo build --release --locked --bin souffle-api

FROM debian:trixie-slim AS runtime
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 souffle
COPY --from=builder /app/target/release/souffle-api /usr/local/bin/souffle-api
USER souffle
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=30s --start-interval=2s \
    CMD ["curl", "-fsS", "http://127.0.0.1:8080/health"]
ENTRYPOINT ["/usr/local/bin/souffle-api"]

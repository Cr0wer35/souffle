//! Leaving without the app: the site's form (`POST /v1/leaving`) sends a link to who has something to leave, the link opens a
//! page (`leaving_page`), and only its buttons act, as the app does (`request`). A browser always gets a 303 to the site, and
//! nothing in it says whether an address is known. Outside the app's version gate.

use axum::extract::rejection::{FormRejection, QueryRejection};
use axum::extract::{DefaultBodyLimit, Query, State};
use axum::http::StatusCode;
use axum::response::Response;
use axum::routing::{get, post};
use axum::{Extension, Form, Router};
use serde::Deserialize;
use tracing::Instrument;
use uuid::Uuid;

use super::error::BillingError;
use super::reason::Reason;
use super::request::{self, Request};
use super::shown::Billing;
use super::{BillingState, leaving_link, leaving_page};
use crate::auth::address::Address;
use crate::auth::limits::ClientIp;
use crate::auth::open_page::page;
use crate::auth::site_form::{self, BODY_MAX, TokenField, not_a_form};
use crate::auth::{account, secret};
use crate::email::billing::leaving_link_email;

/// The messages of the site's page `/resilier`.
mod landing {
    pub const SENT: &str = "/resilier#envoye";
    pub const WRONG_ADDRESS: &str = "/resilier#adresse";
    pub const LATER: &str = "/resilier#plus-tard";
    pub const DEAD_LINK: &str = "/resilier#lien";
    pub const NOTHING_LEFT: &str = "/resilier#plus-rien";
    pub const FAILED: &str = "/resilier#echec";
    pub const STOPPED: &str = "/resilier#resilie";
    pub const WITHDRAWN: &str = "/resilier#renonce";
    /// Written, its money not left yet: Stripe away, or our balance short. The night finishes it.
    pub const WITHDRAWN_PENDING: &str = "/resilier#renonce-en-cours";
    pub const STAYED: &str = "/resilier#reste";
}

pub fn api(state: BillingState) -> Router {
    Router::new()
        .route("/leaving", post(ask))
        .route("/leaving/open", get(open))
        .route("/leaving/stop", post(stop))
        .route("/leaving/withdraw", post(withdraw))
        .route("/leaving/stay", post(stay))
        .layer(DefaultBodyLimit::max(BODY_MAX))
        .with_state(state)
}

impl BillingState {
    fn land(&self, path: &str) -> Response {
        site_form::land(&self.site_url, path)
    }
}

#[derive(Deserialize)]
struct AskForm {
    email: Option<String>,
    website: Option<String>,
}

async fn ask(
    State(state): State<BillingState>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    form: Result<Form<AskForm>, FormRejection>,
) -> Response {
    let form = match form {
        Ok(Form(form)) => form,
        Err(rejection) => return not_a_form(&rejection),
    };
    if site_form::is_robot(form.website.as_deref()) {
        return state.land(landing::SENT);
    }
    let Some(address) = form.email.as_deref().and_then(Address::parse) else {
        return state.land(landing::WRONG_ADDRESS);
    };
    // Compté pour toute adresse, connue ou non : la réponse ne dit rien d'un compte, seulement « plus tard ».
    if !state.leaving_form.post(ip) || !state.leaving_form.mail_from(&address, ip) {
        return state.land(landing::LATER);
    }
    let sent = state.land(landing::SENT);
    // À part : le temps de réponse ne dit pas si l'adresse a un compte.
    tokio::spawn(
        async move {
            if let Err(error) = send_link(&state, &address).await {
                tracing::error!(%error, "a link to leave was not sent");
            }
        }
        .in_current_span(),
    );
    sent
}

/// To the address of the account, whatever alias was typed.
async fn send_link(state: &BillingState, address: &Address) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let Some(account) = account::find_by_mailbox(&state.pool, &address.mailbox).await? else {
        return Ok(());
    };
    if !Billing::of(state, account.id).await?.has_something_to_leave() {
        return Ok(());
    }
    // Compté parmi ceux du jour, jamais refusé : résilier ne doit pas dépendre des connexions des autres.
    let _ = state.limits.mail();
    let token = leaving_link::make(&state.pool, account.id).await?;
    let link = format!("{}/v1/leaving/open?token={token}", state.public_url);
    state.mailer.send(&leaving_link_email(&account.email, &link)).await?;
    Ok(())
}

/// Does nothing: a mail scanner opens links too.
async fn open(
    State(state): State<BillingState>,
    query: Result<Query<TokenField>, QueryRejection>,
) -> Result<Response, BillingError> {
    let Some(token) = query.ok().and_then(|Query(query)| query.valid()) else {
        return Ok(state.land(landing::DEAD_LINK));
    };
    let Some(account_id) = leaving_link::read(&state.pool, &token).await? else {
        return Ok(state.land(landing::DEAD_LINK));
    };
    let billing = Billing::of(&state, account_id).await?;
    if !billing.has_something_to_leave() {
        return Ok(state.land(landing::NOTHING_LEFT));
    }
    let html = leaving_page::html(&state, &billing, &token).await?;
    Ok(page(StatusCode::OK, html))
}

#[derive(Deserialize)]
struct ActForm {
    token: Option<String>,
    reason: Option<Reason>,
}

type Act = Result<Form<ActForm>, FormRejection>;

async fn stop(State(state): State<BillingState>, form: Act) -> Response {
    act(&state, form, "stop", landing::STOPPED, Request::Stop).await
}

async fn withdraw(State(state): State<BillingState>, form: Act) -> Response {
    act(&state, form, "withdraw", landing::WITHDRAWN, Request::Withdraw).await
}

async fn stay(State(state): State<BillingState>, form: Act) -> Response {
    act(&state, form, "stay", landing::STAYED, |_| Request::Stay).await
}

async fn act(
    state: &BillingState,
    form: Act,
    action: &str,
    done: &'static str,
    request: impl Fn(Option<Reason>) -> Request,
) -> Response {
    let form = match form {
        Ok(Form(form)) => form,
        Err(rejection) => return not_a_form(&rejection),
    };
    let Some(token) = form.token.filter(|token| secret::is_token(token)) else {
        return state.land(landing::DEAD_LINK);
    };
    let account_id = match leaving_link::take(&state.pool, &token, action).await {
        Ok(Some(account_id)) => account_id,
        Ok(None) => return state.land(landing::DEAD_LINK),
        Err(error) => return failed(state, &error.into()),
    };
    let Err(failure) = request::carry_out(state, account_id, request(form.reason)).await else {
        return state.land(landed(state, account_id, done).await);
    };
    if let Err(error) = leaving_link::give_back(&state.pool, &token).await {
        tracing::error!(%error, "a link to leave cannot be tried again");
    }
    match failure {
        BillingError::NoSubscription | BillingError::WithdrawClosed | BillingError::OfferUnavailable => {
            state.land(landing::NOTHING_LEFT)
        }
        failure => failed(state, &failure),
    }
}

/// A withdrawal whose money did not leave yet is said under way.
async fn landed(state: &BillingState, account_id: Uuid, done: &'static str) -> &'static str {
    if done != landing::WITHDRAWN {
        return done;
    }
    match Billing::of(state, account_id).await {
        Ok(billing) if billing.pending_withdrawal().is_some() => landing::WITHDRAWN_PENDING,
        Ok(_) => done,
        Err(error) => {
            tracing::error!(%error, "a withdrawal was asked from the site, and its state not read");
            landing::WITHDRAWN_PENDING
        }
    }
}

fn failed(state: &BillingState, failure: &BillingError) -> Response {
    tracing::error!(%failure, "what was asked from the site was not done");
    state.land(landing::FAILED)
}

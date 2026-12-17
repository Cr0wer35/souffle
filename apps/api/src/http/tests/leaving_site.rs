//! « Résilier ou renoncer » from the site, without the app: a link by e-mail, then a page of ours whose buttons act.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::billing::{after_the_trial, plan, tell};
use super::billing_trouble::refunds;
use super::stopping::subscriber;
use super::stripe::{self, lifetime, subscription};
use super::windows::{FORM, form, landed};
use super::withdrawal::days_ago;
use super::{Api, count, sql, until};
use crate::auth::site_form::{MAILS_PER_MAILBOX_PER_DAY, POSTS_PER_NETWORK_PER_HOUR};
use crate::billing::every_night;
use crate::email::french::assert_unbroken;

const ASKED: &str = "/resilier#envoye";

/// Bought forty days ago, its last period paid ten days ago: past the days to change one's mind.
fn renewed(interval: &str) -> Value {
    stripe::renewed(subscription("cus_1", "active", interval), days_ago(40))
}

impl Api {
    async fn ask_link(&self, email: &str) -> String {
        let body = form(&[("email", email), ("website", "")]);
        landed(&self.post_raw("/v1/leaving", Some(FORM), body).await)
    }

    fn links_sent(&self) -> Vec<(String, String)> {
        let sent = self.mailer.sent.lock().unwrap();
        sent.iter()
            .filter_map(|email| {
                let (_, token) = email.text.split_once("https://api.test/v1/leaving/open?token=")?;
                Some((email.to.clone(), token[..64].to_owned()))
            })
            .collect()
    }

    async fn leaving_token(&self) -> String {
        let before = self.links_sent().len();
        assert_eq!(self.ask_link("camille@example.fr").await, ASKED);
        until("the link leaves", async || self.links_sent().len() > before).await;
        self.links_sent().last().unwrap().1.clone()
    }

    async fn leaving_page(&self, token: &str) -> String {
        let page = self.open(&format!("/v1/leaving/open?token={token}")).await;
        assert_eq!(page.status, StatusCode::OK, "{:?}", page.location);
        String::from_utf8(page.raw).unwrap()
    }

    async fn leave_by(&self, what: &str, token: &str, reason: &str) -> String {
        let mut fields = vec![("token", token)];
        if !reason.is_empty() {
            fields.push(("reason", reason));
        }
        landed(
            &self
                .post_raw(&format!("/v1/leaving/{what}"), Some(FORM), form(&fields))
                .await,
        )
    }
}

#[sqlx::test]
async fn the_link_opens_a_page_and_only_its_button_stops(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;

    // L'adresse telle qu'elle a été tapée ; le lien part à celle du compte.
    assert_eq!(api.ask_link(" Camille+souffle@Example.fr ").await, ASKED);
    until("the link leaves", async || !api.links_sent().is_empty()).await;
    let (to, token) = api.links_sent()[0].clone();
    assert_eq!(to, "camille@example.fr");
    let hashed = "SELECT count(*) FROM leaving_links WHERE token_hash = sha256(convert_to($1, 'UTF8'))";
    let hashed: i64 = sqlx::query_scalar(hashed).bind(&token).fetch_one(&pool).await.unwrap();
    assert_eq!(hashed, 1, "only its hash is kept");

    let page = api.leaving_page(&token).await;
    for said in [
        "Résilier votre contrat",
        "environ 1\u{a0}000\u{a0}mots par semaine",
        "30\u{a0}minutes de réunion par semaine",
        "Les deux prochains mois à 4,49\u{a0}€",
        "Acheté il y a moins de 14\u{a0}jours\u{a0}?",
        "8,99\u{a0}€ remboursés",
        "Confirmer la résiliation",
        "Confirmer la rétractation",
        "value=\"too_expensive\"",
    ] {
        assert!(page.contains(said), "{said:?} not in\n{page}");
    }
    assert_unbroken(&page);
    assert!(!page.contains("{{"), "{page}");
    assert_eq!(plan(&api, &session).await, "subscriber");
    assert_eq!(
        api.stripe.subscription("sub_month")["cancel_at_period_end"],
        false,
        "opening does nothing"
    );

    assert_eq!(api.leave_by("stop", &token, "little_use").await, "/resilier#resilie");
    assert_eq!(api.stripe.subscription("sub_month")["cancel_at_period_end"], true);
    let counted = "SELECT count(*) FROM leaving_reasons WHERE action = 'stop' AND reason = 'little_use'";
    assert_eq!(count(&pool, counted).await, 1);

    // Une seule fois : le même bouton redit la même chose, rien d'autre ne se fait avec ce lien.
    assert_eq!(api.leave_by("stop", &token, "").await, "/resilier#resilie");
    assert_eq!(api.leave_by("withdraw", &token, "").await, "/resilier#lien");
    let again = api.open(&format!("/v1/leaving/open?token={token}")).await;
    assert_eq!(landed(&again), "/resilier#lien");
    assert!(refunds(&api).is_empty());
}

#[sqlx::test]
async fn it_also_gives_back_and_halves(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;

    let token = api.leaving_token().await;
    assert_eq!(api.leave_by("stay", &token, "").await, "/resilier#reste");
    assert_eq!(api.stripe.subscription("sub_month")["status"], "active");

    let token = api.leaving_token().await;
    assert!(!api.leaving_page(&token).await.contains("4,49"), "taken already");
    assert_eq!(api.leave_by("withdraw", &token, "").await, "/resilier#renonce");
    assert_eq!(refunds(&api), ["pi_month"]);
    assert_eq!(plan(&api, &session).await, "free");
}

#[sqlx::test]
async fn the_answer_is_the_same_whoever_asks(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    for address in ["personne@example.fr", "camille@example.fr"] {
        assert_eq!(api.ask_link(address).await, ASKED, "no account, or nothing bought");
    }
    let mut stopped = renewed("month");
    stopped["cancel_at"] = json!(4_000_000_000_i64);
    api.stripe.has_subscriptions(vec![stopped]);
    tell(&api, "cus_1").await;
    assert_eq!(api.ask_link("camille@example.fr").await, ASKED, "stopped already");
    let robot = form(&[("email", "camille@example.fr"), ("website", "https://spam.example")]);
    assert_eq!(landed(&api.post_raw("/v1/leaving", Some(FORM), robot).await), ASKED);

    tokio::time::sleep(std::time::Duration::from_millis(200)).await;
    assert!(api.links_sent().is_empty());
    assert_eq!(count(&pool, "SELECT count(*) FROM leaving_links").await, 0);

    for wrong in ["", "camille", "a b@example.fr"] {
        assert_eq!(api.ask_link(wrong).await, "/resilier#adresse");
    }
    let json = api
        .post_raw(
            "/v1/leaving",
            Some("application/json"),
            "{\"email\":\"a@b.fr\"}".to_owned(),
        )
        .await;
    assert_eq!(json.status, StatusCode::BAD_REQUEST);
    let big = form(&[("email", &"x".repeat(8_000))]);
    let big = api.post_raw("/v1/leaving", Some(FORM), big).await;
    assert_eq!(big.status, StatusCode::PAYLOAD_TOO_LARGE);
}

#[sqlx::test]
async fn one_mailbox_and_one_network_are_limited(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    subscriber(&pool, &api).await;
    for _ in 0..MAILS_PER_MAILBOX_PER_DAY {
        assert_eq!(api.ask_link("camille@example.fr").await, ASKED);
    }
    // Dit « plus tard » plutôt que « envoyé » sans rien envoyer : compté pour toute adresse, cela ne dit rien d'un compte.
    assert_eq!(
        api.ask_link("camille@example.fr").await,
        "/resilier#plus-tard",
        "the mailbox, from this network"
    );
    for other in 0..POSTS_PER_NETWORK_PER_HOUR - MAILS_PER_MAILBOX_PER_DAY - 1 {
        assert_eq!(api.ask_link(&format!("visitor-{other}@example.fr")).await, ASKED);
    }
    assert_eq!(api.ask_link("x@example.fr").await, "/resilier#plus-tard", "the network");
    let most = MAILS_PER_MAILBOX_PER_DAY as usize;
    until("the links leave", async || api.links_sent().len() >= most).await;
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    assert_eq!(api.links_sent().len(), most);
}

#[sqlx::test]
async fn an_old_or_unknown_link_does_nothing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let token = api.leaving_token().await;
    sql(
        &pool,
        "UPDATE leaving_links SET expires_at = now() - interval '1 second'",
    )
    .await;

    for token in [token.as_str(), &"ab".repeat(32), "nope", ""] {
        let opened = api.open(&format!("/v1/leaving/open?token={token}")).await;
        assert_eq!(landed(&opened), "/resilier#lien", "{token}");
        for what in ["stop", "withdraw", "stay"] {
            assert_eq!(api.leave_by(what, token, "").await, "/resilier#lien", "{what} {token}");
        }
    }
    assert_eq!(landed(&api.open("/v1/leaving/open").await), "/resilier#lien");
    // Le lien n'ouvre rien d'autre : ni session, ni paiement.
    let me = api.call(Method::GET, "/v1/me", Some(&token), None).await;
    assert_eq!(me.status, StatusCode::UNAUTHORIZED);
    assert_eq!(plan(&api, &session).await, "subscriber");

    every_night(&api.billing).await;
    assert_eq!(count(&pool, "SELECT count(*) FROM leaving_links").await, 0);
}

#[sqlx::test]
async fn what_fails_can_be_tried_again_with_the_same_link(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let token = api.leaving_token().await;
    api.stripe.goes_down(true);
    assert_eq!(api.leave_by("stop", &token, "").await, "/resilier#echec");
    api.stripe.goes_down(false);
    api.leaving_page(&token).await;
    assert_eq!(
        api.post_raw(
            "/v1/leaving/stop",
            Some(FORM),
            form(&[("token", &token), ("reason", "Lemoine")])
        )
        .await
        .status,
        StatusCode::BAD_REQUEST
    );

    let both = tokio::join!(
        api.leave_by("withdraw", &token, ""),
        api.leave_by("withdraw", &token, "")
    );

    assert_eq!(
        (both.0.as_str(), both.1.as_str()),
        ("/resilier#renonce", "/resilier#renonce")
    );
    assert_eq!(refunds(&api).len(), 1);
    assert_eq!(plan(&api, &session).await, "free");
}

/// Ce que chacun voit : ce qu'il a, et rien qu'il ne puisse faire.
#[sqlx::test]
async fn the_page_shows_what_can_be_done(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    subscriber(&pool, &api).await;
    let token = api.leaving_token().await;
    let mut ending = subscription("cus_1", "active", "month");
    ending["cancel_at"] = json!(4_000_000_000_i64);
    for (why, subscriptions, pages, stops, withdraws, stays) in [
        (
            "by the year, long ago",
            vec![renewed("year")],
            Vec::new(),
            true,
            false,
            false,
        ),
        (
            "by the month, long ago",
            vec![renewed("month")],
            Vec::new(),
            true,
            false,
            true,
        ),
        (
            "stopped already, in its days",
            vec![ending],
            Vec::new(),
            false,
            true,
            false,
        ),
        (
            "for life",
            Vec::new(),
            vec![lifetime("cus_1", "paid", false)],
            false,
            true,
            false,
        ),
    ] {
        api.stripe.has_subscriptions(subscriptions);
        api.stripe.has_pages(pages);
        tell(&api, "cus_1").await;
        let page = api.leaving_page(&token).await;
        for (action, expected) in [("stop", stops), ("withdraw", withdraws), ("stay", stays)] {
            let is_there = page.contains(&format!("action=\"/v1/leaving/{action}\""));
            assert_eq!(is_there, expected, "{why}: {action}\n{page}");
        }
        assert_unbroken(&page);
    }
    api.stripe.has_pages(Vec::new());
    tell(&api, "cus_1").await;
    let nothing = api.open(&format!("/v1/leaving/open?token={token}")).await;
    assert_eq!(landed(&nothing), "/resilier#plus-rien");
    assert_eq!(api.leave_by("withdraw", &token, "").await, "/resilier#plus-rien");
}

/// Quelqu'un a pris, d'un autre réseau, les liens du jour d'une adresse : la personne reçoit le sien quand même.
#[sqlx::test]
async fn links_asked_from_elsewhere_do_not_use_up_the_owner_s(pool: PgPool) {
    let setup = super::Setup {
        proxy_secret: Some(super::proxy::SECRET),
        ..super::Setup::default()
    };
    let api = Api::with(pool.clone(), setup).await;
    subscriber(&pool, &api).await;
    let from = async |visitor: &str| {
        let request = axum::http::Request::post("/v1/leaving")
            .header("content-type", FORM)
            .header("x-forwarded-for", visitor)
            .header("x-souffle-proxy", super::proxy::SECRET)
            .body(axum::body::Body::from(form(&[
                ("email", "camille@example.fr"),
                ("website", ""),
            ])))
            .unwrap();
        landed(&api.send(request).await)
    };
    for _ in 0..MAILS_PER_MAILBOX_PER_DAY {
        assert_eq!(from("198.51.100.7").await, ASKED);
    }

    assert_eq!(from("203.0.113.5").await, ASKED);

    let most = MAILS_PER_MAILBOX_PER_DAY as usize + 1;
    until("the owner's link leaves", async || api.links_sent().len() >= most).await;
}

/// Renoncé depuis le site pendant que Stripe est absent : la demande est écrite, le site le dit en cours.
#[sqlx::test]
async fn a_withdrawal_asked_from_the_site_while_stripe_is_away_is_under_way(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    subscriber(&pool, &api).await;
    let token = api.leaving_token().await;
    api.stripe.goes_down(true);

    assert_eq!(api.leave_by("withdraw", &token, "").await, "/resilier#renonce-en-cours");
    api.stripe.goes_down(false);
    let token = api.leaving_token().await;
    assert!(api.leaving_page(&token).await.contains("Rétractation en cours"));
}

//! Tells the admins by e-mail that something stopped for everyone or that payments were not read, at most once a day for
//! each reason; that someone wrote, each time, up to `FEEDBACK_MAILS_PER_DAY`; and that a refund owed did not leave, once
//! a day for each withdrawal or payment given back for nothing.

use std::sync::Arc;

use sqlx::PgPool;

use crate::email::alert::alert_email;
use crate::email::{MailError, Mailer};
use crate::rate_limit::RateLimiter;
use crate::usage::budget::Budget;

const SUBJECT_REFUND_OWED: &str = "Souffle\u{a0}: un remboursement demandé n’est pas parti";
const SUBJECT_INVOICE_LEFT_OPEN: &str = "Souffle\u{a0}: une facture impayée n’a pas pu être annulée";

/// A subscription stopped after a refused card, whose unpaid invoice Stripe did not void (`billing::stopping`).
const INVOICE_LEFT_OPEN: &str = "invoice_left_open";

fn invoice_left_open_text(stop: &str) -> String {
    format!(
        "Quelqu’un a résilié après un paiement refusé\u{a0}: l’abonnement est arrêté, mais Stripe n’a pas annulé sa facture \
         impayée (résiliation {stop}). Tant qu’elle reste ouverte, l’accusé de résiliation, qui dit «\u{a0}vous ne devez \
         rien\u{a0}», ne part pas. Souffle réessaie chaque nuit. À la main\u{a0}: tableau de bord de Stripe, Factures, la \
         facture ouverte de ce client, Changer le statut › Annuler (void)\u{a0}; la nuit suivante, ou au redémarrage de l’api, \
         l’accusé part. L’adresse du client est chez Stripe, jamais ici."
    )
}

/// One e-mail for each feedback, up to this many a day: Brevo's 300 are shared with the sign-in e-mails.
pub const FEEDBACK_MAILS_PER_DAY: u32 = 20;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Alert {
    /// The accounts that share it have used the day's budget (`usage::budget`).
    BudgetReached(Budget),
    /// Every sign-in e-mail of the day has been sent.
    NoMailLeft,
    /// Each feedback, up to `FEEDBACK_MAILS_PER_DAY`. What it says stays in the database.
    FeedbackArrived,
    /// Customers of Stripe whose nightly reading failed (`billing::sync`).
    PaymentsNotRead,
    /// An e-mail the law wants did not leave: the acknowledgement of a stop or of a withdrawal, the notice of a yearly
    /// renewal (`billing::acknowledgement`, `billing::renewal`).
    LawMailNotSent,
}

/// Somebody changed their mind in time, or paid for nothing, and the money did not leave (`billing::refund`,
/// `billing::withdrawal`).
const REFUND_OWED: &str = "refund_owed";

/// Why money owed back is not on its way, as the alert says it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RefundTrouble {
    /// A refund that had left came back: card closed or expired, or 45 days without enough on our balance.
    CameBack,
    /// Stripe answers that it will not do it.
    Refused,
    /// Failed twice, or Stripe has nothing left on the payment while some is still owed.
    Stuck,
    /// Stripe did not answer tonight.
    Unanswered,
    /// Stripe refuses for good to show the payment (400, 402 or 404): nothing is known of it, nothing is asked.
    Hidden,
    /// The customer's bank disputes the payment.
    Disputed,
    /// Stripe did not stop a withdrawn subscription: it could renew.
    NotEnded,
    /// A refund has waited for more than three days.
    Waits,
    /// Asked more than ten days ago and not finished.
    Late,
}

impl RefundTrouble {
    fn text(self) -> &'static str {
        match self {
            Self::CameBack => {
                "un remboursement parti est revenu (carte fermée ou expirée, ou 45\u{a0}jours sans assez sur le solde Stripe)"
            }
            Self::Refused => "Stripe refuse le remboursement",
            Self::Stuck => {
                "ce paiement est bloqué\u{a0}: le remboursement a échoué deux fois, Stripe l’a refusé, Stripe n’a plus rien à \
                 rembourser dessus alors qu’une part reste due, ou une part a été réglée à la main. Souffle ne le redemande \
                 plus à Stripe de lui-même\u{a0}: c’est à nous de régler ce qui reste"
            }
            Self::Unanswered => "Stripe n’a pas répondu cette nuit",
            Self::Hidden => {
                "Stripe refuse de montrer ce paiement (il ne le trouve plus, ou refuse la demande)\u{a0}: tant qu’il n’est \
                 pas relu, Souffle ne sait ni ce qui en est parti ni si la banque le tient, et ne demande rien. Relu, il \
                 repart tout seul. D’ici là, regardez ce paiement dans le tableau de bord de Stripe avant tout \
                 virement\u{a0}: «\u{a0}support.sh settle\u{a0}» accepte encore un paiement bloqué avant, d’après ce que \
                 Souffle en savait alors"
            }
            Self::Disputed => {
                "la banque du client conteste le paiement\u{a0}: Stripe conseille d’accepter le litige plutôt que de rembourser, \
                 pour ne pas rembourser deux fois. Rien n’est remboursé tant que le litige est ouvert"
            }
            Self::Waits => {
                "un remboursement attend depuis plus de 3\u{a0}jours, sans doute parce que le solde Stripe ne suffit pas\u{a0}: \
                 Stripe le garde en attente jusqu’à 45\u{a0}jours, puis il échoue. Recharger le solde le fait partir"
            }
            Self::NotEnded => {
                "Stripe n’a pas arrêté l’abonnement auquel la personne a renoncé (ou n’a pas dit ce qu’il a facturé)\u{a0}: il \
                 pourrait se renouveler, et ce qu’il prélèverait serait à rendre. L’accès, lui, est déjà coupé"
            }
            Self::Late => "la demande a plus de 10\u{a0}jours et n’est pas terminée",
        }
    }
}

fn refund_owed_text(about: &str, troubles: &[RefundTrouble]) -> String {
    let why: Vec<&str> = troubles.iter().map(|trouble| trouble.text()).collect();
    format!(
        "Un remboursement que Souffle doit n’est pas parti\u{a0}: {about}. Pourquoi\u{a0}: {}. La loi donne 14\u{a0}jours à \
         partir de la demande de rétractation pour rembourser. Souffle reprend la demande chaque nuit et à chaque nouvelle de \
         Stripe, et vous prévient chaque jour tant qu’elle n’est pas réglée. Ce qui est dû, demande par demande\u{a0}: \
         «\u{a0}support.sh refunds\u{a0}» sur le VPS. {} L’adresse du client est chez Stripe, jamais ici.",
        why.join("\u{a0}; "),
        by_hand(about, troubles)
    )
}

/// What may be done by hand, and what may not: never a payment by hand while the bank holds the money, it could give it
/// back itself.
fn by_hand(about: &str, troubles: &[RefundTrouble]) -> String {
    if troubles.contains(&RefundTrouble::Disputed) {
        return "Ne payez rien à la main tant que le litige est ouvert\u{a0}: si la banque le rend ensuite, l’argent partirait \
                deux fois, et le support le refuse. Acceptez le litige chez Stripe\u{a0}; une fois perdu, Souffle compte ce que \
                la banque a rendu et termine la demande."
            .to_owned();
    }
    let is_blocked = |trouble: &RefundTrouble| matches!(trouble, RefundTrouble::Stuck | RefundTrouble::Refused);
    if !troubles.iter().any(is_blocked) {
        return "Ce qui peut se faire à la main dépend de l’état de chaque paiement, que «\u{a0}support.sh refunds\u{a0}» \
                affiche, avec ce que Souffle compte comme déjà rendu par Stripe\u{a0}: «\u{a0}support.sh settle\u{a0}» \
                n’accepte qu’un paiement bloqué chez Stripe (deux échecs, ou un refus), jamais un paiement contesté ni un \
                remboursement qui peut encore partir. Ne faites aucun virement avant que «\u{a0}settle\u{a0}» l’ait accepté."
            .to_owned();
    }
    format!(
        "Souffle ne redemandera plus rien à Stripe pour ce paiement sans vous. Avant tout virement, regardez dans le \
         tableau de bord de Stripe ce qui a déjà été rendu sur ce paiement, en tout, remboursements faits à la main \
         compris, sans compter ceux qui ont échoué\u{a0}: si cela atteint ce qui avait été payé, ne virez rien, la \
         personne a tout reçu. «\u{a0}support.sh refunds\u{a0}» montre ce que Souffle en compte\u{a0}: ce qui a été \
         payé, ce que Stripe en avait rendu avant la demande, ce qu’il a rendu depuis et ce qui reste\u{a0}; si Stripe en \
         montre plus, attendez que Souffle l’ait relu (à la nouvelle de Stripe, ou la nuit) avant «\u{a0}settle\u{a0}». \
         Sinon, pour payer autrement, dans cet ordre\u{a0}: d’abord «\u{a0}support.sh settle {about} \"<raison>\"\u{a0}», \
         qui affiche ce qui reste et le compte comme rendu\u{a0}; ensuite seulement le virement, de ce montant. L’e-mail \
         «\u{a0}parti\u{a0}» part la nuit suivante, ou au redémarrage de l’api. Si Stripe peut de nouveau rembourser (la \
         cause du refus a disparu)\u{a0}: «\u{a0}support.sh retry {about}\u{a0}» lui redemande une fois ce qui reste, \
         tant que rien n’a été réglé à la main."
    )
}

impl Alert {
    fn kind(self) -> &'static str {
        match self {
            Self::BudgetReached(Budget::Trials) => "trials_budget_reached",
            Self::BudgetReached(Budget::Testers) => "testers_budget_reached",
            Self::BudgetReached(Budget::Free) => "free_budget_reached",
            Self::NoMailLeft => "no_mail_left",
            Self::FeedbackArrived => "feedback_arrived",
            Self::PaymentsNotRead => "payments_not_read",
            Self::LawMailNotSent => "law_mail_not_sent",
        }
    }

    fn subject(self) -> &'static str {
        match self {
            Self::BudgetReached(Budget::Trials) => "Souffle\u{a0}: budget des essais atteint aujourd’hui",
            Self::BudgetReached(Budget::Testers) => "Souffle\u{a0}: budget des testeurs atteint aujourd’hui",
            Self::BudgetReached(Budget::Free) => "Souffle\u{a0}: budget de la part gratuite atteint aujourd’hui",
            Self::NoMailLeft => "Souffle\u{a0}: plus d’e-mail de connexion aujourd’hui",
            Self::FeedbackArrived => "Souffle\u{a0}: un nouvel avis",
            Self::PaymentsNotRead => "Souffle\u{a0}: des paiements n’ont pas été relus",
            Self::LawMailNotSent => "Souffle\u{a0}: un e-mail obligatoire n’est pas parti",
        }
    }

    fn text(self) -> &'static str {
        match self {
            Self::BudgetReached(Budget::Trials) => {
                "Les comptes en essai ont consommé leur budget du jour. Ils sont refusés jusqu’à minuit, heure de Paris\u{a0}; \
                 les autres ne sont pas touchés. Les comptes les plus chers\u{a0}: «\u{a0}support.sh costs\u{a0}» sur le VPS. \
                 Le budget\u{a0}: SOUFFLE_TRIALS_DAILY_BUDGET_DOLLARS."
            }
            Self::BudgetReached(Budget::Testers) => {
                "Les comptes offerts ont consommé leur budget du jour. Ils sont refusés jusqu’à minuit, heure de Paris. Les \
                 comptes les plus chers\u{a0}: «\u{a0}support.sh costs\u{a0}» sur le VPS. Le budget\u{a0}: \
                 SOUFFLE_TESTERS_DAILY_BUDGET_DOLLARS."
            }
            Self::BudgetReached(Budget::Free) => {
                "Les comptes restés en gratuit après leur essai ont consommé leur budget du jour. Ils sont refusés jusqu’à \
                 minuit, heure de Paris\u{a0}; les autres ne sont pas touchés. Les comptes les plus chers\u{a0}: «\u{a0}support.sh \
                 costs\u{a0}» sur le VPS. Le budget\u{a0}: SOUFFLE_FREE_DAILY_BUDGET_DOLLARS."
            }
            Self::NoMailLeft => {
                "Tous les e-mails de connexion prévus pour 24 heures sont partis. Plus personne ne peut se connecter à un \
                 nouveau Mac en attendant\u{a0}; les sessions ouvertes continuent. La limite\u{a0}: SOUFFLE_MAILS_PER_DAY, à garder \
                 sous celle de Brevo."
            }
            Self::FeedbackArrived => {
                "Quelqu’un vient d’écrire depuis Souffle. Pour le lire et lui répondre\u{a0}: le back-office, page «\u{a0}Retours\u{a0}». \
                 Au-delà de 20\u{a0}avis dans la journée, plus aucun e-mail ne part avant demain\u{a0}; les avis, eux, arrivent tous."
            }
            Self::PaymentsNotRead => {
                "La relecture de la nuit chez Stripe a échoué pour au moins un client\u{a0}: son accès peut s’arrêter alors qu’il \
                 paie. Lesquels\u{a0}: «\u{a0}customer not read again\u{a0}» dans les journaux de l’api. Redémarrer l’api relit \
                 tout le monde."
            }
            Self::LawMailNotSent => {
                "Un e-mail que la loi demande n’est pas parti\u{a0}: l’accusé d’une résiliation ou d’une rétractation, ou \
                 l’annonce d’un renouvellement annuel. Brevo l’a refusé, ou ne répond pas. Rien n’est perdu\u{a0}: Souffle le \
                 renvoie chaque nuit et à chaque redémarrage de l’api, jusqu’à ce qu’il parte, et vous prévient une fois par jour \
                 tant que cela dure. À regarder\u{a0}: l’état de Brevo et son quota du jour, puis «\u{a0}was not sent\u{a0}» et \
                 «\u{a0}was not announced\u{a0}» dans les journaux de l’api, qui donnent le numéro de la demande, jamais une adresse."
            }
        }
    }
}

#[derive(Clone)]
pub struct Alerts {
    pool: PgPool,
    mailer: Arc<dyn Mailer>,
    to: Arc<[String]>,
    feedback_mails: Arc<RateLimiter<()>>,
}

#[derive(Debug, thiserror::Error)]
enum AlertError {
    #[error("{0}")]
    Mail(#[from] MailError),
    #[error("{0}")]
    Database(#[from] sqlx::Error),
}

impl Alerts {
    pub fn new(pool: PgPool, mailer: Arc<dyn Mailer>, to: Vec<String>) -> Self {
        Self {
            pool,
            mailer,
            to: to.into(),
            feedback_mails: Arc::new(RateLimiter::per_day(FEEDBACK_MAILS_PER_DAY)),
        }
    }

    /// One e-mail for each feedback, up to the day's number. Returns at once.
    pub fn feedback_arrived(&self) {
        if !self.feedback_mails.allow(()) {
            return;
        }
        let alerts = self.clone();
        tokio::spawn(async move {
            tracing::info!("feedback arrived");
            if let Err(error) = alerts.send_to_all(Alert::FeedbackArrived).await {
                tracing::error!(alert = Alert::FeedbackArrived.kind(), error = %error, "alert not sent");
            }
        });
    }

    /// Once a day for each withdrawal (its id) or payment given back for nothing (`pi_…`) whose money is owed and did not
    /// leave, with what we know of why. Returns at once.
    pub fn refund_owed(&self, about: &str, troubles: &[RefundTrouble]) {
        let alerts = self.clone();
        let text = refund_owed_text(about, troubles);
        let kind = format!("{REFUND_OWED}:{about}");
        tokio::spawn(async move {
            if let Err(error) = alerts.tell_refund_owed(&kind, &text).await {
                tracing::error!(alert = REFUND_OWED, error = %error, "alert not sent");
            }
        });
    }

    async fn tell_refund_owed(&self, kind: &str, text: &str) -> Result<(), AlertError> {
        self.tell_once_a_day(kind, SUBJECT_REFUND_OWED, text).await
    }

    /// Once a day for each stop (its id) after a refused card whose unpaid invoice Stripe did not void. Returns at once.
    pub fn invoice_left_open(&self, stop: &str) {
        let alerts = self.clone();
        let kind = format!("{INVOICE_LEFT_OPEN}:{stop}");
        let text = invoice_left_open_text(stop);
        tokio::spawn(async move {
            if let Err(error) = alerts.tell_once_a_day(&kind, SUBJECT_INVOICE_LEFT_OPEN, &text).await {
                tracing::error!(alert = INVOICE_LEFT_OPEN, error = %error, "alert not sent");
            }
        });
    }

    async fn tell_once_a_day(&self, kind: &str, subject: &str, text: &str) -> Result<(), AlertError> {
        if !self.first_today(kind).await? {
            return Ok(());
        }
        tracing::error!(kind, "alert");
        self.deliver(kind, subject, text).await
    }

    /// Returns at once: the request that found the limit does not wait for the e-mail.
    pub fn raise(&self, alert: Alert) {
        let alerts = self.clone();
        tokio::spawn(async move {
            if let Err(error) = alerts.send_once_a_day(alert).await {
                tracing::error!(alert = alert.kind(), error = %error, "alert not sent");
            }
        });
    }

    async fn send_once_a_day(&self, alert: Alert) -> Result<(), AlertError> {
        if !self.first_today(alert.kind()).await? {
            return Ok(());
        }
        match alert {
            Alert::PaymentsNotRead => tracing::error!("payments not read again"),
            Alert::LawMailNotSent => tracing::error!("an e-mail the law wants did not leave"),
            _ => tracing::error!(alert = alert.kind(), "limit reached for everyone"),
        }
        self.send_to_all(alert).await
    }

    async fn send_to_all(&self, alert: Alert) -> Result<(), AlertError> {
        self.deliver(alert.kind(), alert.subject(), alert.text()).await
    }

    /// Enough when one admin got it; when none did, the next one of that kind tries again.
    async fn deliver(&self, kind: &str, subject: &str, text: &str) -> Result<(), AlertError> {
        let mut failure = None;
        let mut delivered = 0;
        for to in self.to.iter() {
            match self.mailer.send(&alert_email(to, subject, text)).await {
                Ok(()) => delivered += 1,
                Err(error) => failure = Some(error),
            }
        }
        let Some(failure) = failure.filter(|_| delivered == 0) else {
            return Ok(());
        };
        self.forget_today(kind).await?;
        Err(failure.into())
    }

    async fn first_today(&self, kind: &str) -> Result<bool, sqlx::Error> {
        let written = sqlx::query!(
            "INSERT INTO alerts (day, kind) VALUES ((now() AT TIME ZONE 'Europe/Paris')::date, $1) ON CONFLICT DO NOTHING",
            kind
        )
        .execute(&self.pool)
        .await?;
        Ok(written.rows_affected() == 1)
    }

    /// None of us got it: the next one tries again.
    async fn forget_today(&self, kind: &str) -> Result<(), sqlx::Error> {
        sqlx::query!(
            "DELETE FROM alerts WHERE day = (now() AT TIME ZONE 'Europe/Paris')::date AND kind = $1",
            kind
        )
        .execute(&self.pool)
        .await?;
        Ok(())
    }
}

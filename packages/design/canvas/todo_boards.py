"""« À construire »: sketches of what is not built yet, from the real screens they start from.

Today: leaving a subscription (« Résilier votre contrat ») and the 14 days to change one's mind (« Renoncer au contrat
ici »), in the app, by e-mail and from the site. Low fidelity on purpose: grey blocks, real words. Once built, the real
screens join « 12 · Compte et essai » and these boards move to « Archives ».
"""

from boards import Board, document

W, H = 900, 600
LIME, LIME_SOFT, LINE, SOFT, MUTED = (
    "#A3E635",
    "#F4FCE3",
    "#E4E4DE",
    "#F5F5F2",
    "#6B6B66",
)

CSS = f"""
.win{{position:absolute;inset:24px 24px 40px;border:1px solid {LINE};border-radius:14px;overflow:hidden;background:#fff}}
.side{{position:absolute;left:0;top:0;bottom:0;width:150px;background:{SOFT};padding:22px 16px;box-sizing:border-box}}
.side i{{display:block;height:10px;border-radius:5px;background:{LINE};margin:0 0 18px}}
.main{{position:absolute;left:150px;right:0;top:0;bottom:0;padding:26px 30px;box-sizing:border-box}}
h1{{font:700 26px/1.1 'Bricolage Grotesque',Inter,sans-serif;margin:0 0 4px}}
h2{{font:700 20px/1.2 'Bricolage Grotesque',Inter,sans-serif;margin:0 0 6px}}
.sub{{color:{MUTED};margin:0 0 16px}}
.tabs{{display:flex;gap:6px;background:{SOFT};border-radius:10px;padding:4px;margin:0 0 16px;width:max-content}}
.tabs span{{padding:4px 12px;border-radius:7px;color:{MUTED};font-size:12px}}
.tabs .on{{background:#fff;color:#111;font-weight:600}}
.card{{border:1px solid {LINE};border-radius:12px;margin:0 0 12px}}
.row{{display:flex;align-items:center;gap:16px;padding:12px 16px;border-top:1px solid {LINE}}}
.row:first-child{{border-top:0}}
.row div{{flex:1}}
.row b{{display:block;font-weight:600}}
.row small{{color:{MUTED};font-size:12px}}
.btn{{border:1px solid {LINE};border-radius:8px;padding:6px 12px;font-weight:600;font-size:13px;white-space:nowrap;background:#fff}}
.go{{background:{LIME};border-color:{LIME};color:#1a2e05}}
.quiet{{border:0;background:none;color:{MUTED};text-decoration:underline;padding:6px 0}}
.new{{background:{LIME_SOFT}}}
.tag{{display:inline-block;font-size:11px;font-weight:700;color:#3f6212;background:{LIME_SOFT};border-radius:6px;padding:2px 6px;margin:0 0 6px}}
.veil{{position:absolute;inset:0;background:rgba(245,245,242,.75)}}
.sheet{{position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);width:520px;background:#fff;border-radius:16px;box-shadow:0 18px 50px rgba(0,0,0,.14);padding:24px 26px;box-sizing:border-box}}
.sheet ul{{margin:6px 0 14px;padding:0 0 0 18px;color:#333}}
.sheet li{{margin:2px 0}}
.offer{{background:{LIME_SOFT};border-radius:12px;padding:12px 14px;display:flex;align-items:center;gap:12px;margin:0 0 14px}}
.offer div{{flex:1}}
.chips{{display:flex;flex-wrap:wrap;gap:6px;margin:4px 0 16px}}
.chips span{{border:1px solid {LINE};border-radius:20px;padding:3px 10px;font-size:12px;color:{MUTED}}}
.end{{display:flex;justify-content:flex-end;gap:10px;align-items:center}}
.mascot{{width:34px;height:46px;border-radius:17px;background:{LIME};margin:0 0 12px}}
.mail{{position:absolute;inset:24px 24px 40px;border:1px solid {LINE};border-radius:14px;background:#fff;padding:26px 34px;box-sizing:border-box}}
.mail .head{{color:{MUTED};font-size:12px;border-bottom:1px solid {LINE};padding:0 0 10px;margin:0 0 18px}}
.field{{border:1px solid {LINE};border-radius:8px;padding:8px 12px;color:{MUTED};flex:1}}
.note{{position:absolute;left:24px;right:24px;bottom:12px;margin:0;color:{MUTED};font-size:12px}}
"""


def board(file: str, title: str, body: str, note: str) -> Board:
    markup = document(W, H, body + f'<p class="note">{note}</p>', CSS, "#FAFAF7")
    return Board(f"18-{file}.dc.html", title, W, H, markup)


def settings(rows: str) -> str:
    return f"""<div class="win"><div class="side"><i></i><i></i><i></i><i></i><i></i></div><div class="main">
<h1>Réglages</h1><p class="sub">Souffle, à votre façon.</p>
<div class="tabs"><span>Dictée</span><span>Correction</span><span>Réunions</span><span class="on">Compte</span><span>Avancé</span></div>
{rows}
<div class="card"><div class="row"><div><b>claire@exemple.fr</b></div><span class="btn">Se déconnecter</span></div></div>
</div></div>"""


def sheet(inner: str) -> str:
    return (
        settings(SUBSCRIBED)
        + f'<div class="veil"></div><div class="sheet">{inner}</div>'
    )


SUBSCRIBED = """<div class="card">
<div class="row"><div><b>Abonnement par mois, 8,99 €</b><small>Prochain paiement le 12 janvier 2027.</small></div><span class="btn">Carte et factures</span></div>
<div class="row"><div><b>Renoncer au contrat ici</b><small>Vous avez 14 jours pour changer d’avis : 8,99 € remboursés, jusqu’au 29 décembre.</small></div><span class="btn">Renoncer…</span></div>
<div class="row"><div><b>Résilier votre contrat</b><small>Souffle reste à vous jusqu’au 12 janvier, puis la formule gratuite.</small></div><span class="btn">Résilier…</span></div>
</div>"""

LATER = """<div class="card">
<div class="row"><div><b>Abonnement par an, 84,99 €</b><small>Prochain paiement le 11 octobre 2027.</small></div><span class="btn">Carte et factures</span></div>
<div class="row"><div><b>Résilier votre contrat</b><small>Souffle reste à vous jusqu’au 11 octobre 2027, puis la formule gratuite.</small></div><span class="btn">Résilier…</span></div>
</div>"""

LEAVE = """<div class="mascot"></div><h2>Résilier votre contrat</h2>
<p class="sub" style="margin:0 0 6px">Souffle reste à vous jusqu’au 12 janvier 2027. Ensuite :</p>
<ul><li>8 minutes de dictée par semaine, au lieu de sans compter ;</li><li>30 minutes de réunion par semaine ;</li><li>vos dictées et votre Plume restent sur ce Mac.</li></ul>
<div class="offer"><div><span class="tag">Avant de partir</span><br><b>Les deux prochains mois à 4,49 €</b><br><small>Moitié prix, puis 8,99 € comme avant.</small></div><span class="btn go">Rester à moitié prix</span></div>
<small style="color:#6B6B66">Pourquoi partez-vous ? (facultatif)</small>
<div class="chips"><span>Trop cher</span><span>Je dicte peu</span><span>Il manque quelque chose</span><span>Ça ne marche pas bien</span><span>Autre</span></div>
<div class="end"><span class="btn quiet">Garder mon abonnement</span><span class="btn">Confirmer la résiliation</span></div>"""

LEFT = """<div class="mascot"></div><h2>C’est résilié</h2>
<p class="sub">Vous parlez sans compter jusqu’au 12 janvier 2027, puis Souffle passe en formule gratuite. Un e-mail le confirme.</p>
<div class="end"><span class="btn quiet">Reprendre mon abonnement</span><span class="btn go">Fermer</span></div>"""

RENOUNCE = """<div class="mascot"></div><h2>Renoncer au contrat</h2>
<p class="sub" style="margin:0 0 6px">Vous changez d’avis dans les 14 jours : c’est votre droit, sans raison à donner.</p>
<ul><li>8,99 € remboursés sur votre carte, sous 5 à 10 jours ;</li><li>Souffle passe en formule gratuite aujourd’hui ;</li><li>un e-mail confirme votre demande.</li></ul>
<small style="color:#6B6B66">Pourquoi ? (facultatif)</small>
<div class="chips"><span>Trop cher</span><span>Je dicte peu</span><span>Il manque quelque chose</span><span>Ça ne marche pas bien</span><span>Autre</span></div>
<div class="end"><span class="btn quiet">Garder Souffle</span><span class="btn">Confirmer la rétractation</span></div>"""

MAIL = """<div class="mail"><p class="head">De : Souffle &lt;bonjour@trysouffle.com&gt; · À : claire@exemple.fr<br>Objet : Votre résiliation est enregistrée</p>
<p>Bonjour,</p><p>Nous avons bien reçu votre résiliation le 15 décembre 2026 à 18:42.</p>
<p>Votre abonnement mensuel (8,99 €) s’arrête le <b>12 janvier 2027</b> : aucun paiement ne sera plus prélevé. Jusque-là, vous parlez sans compter ; ensuite, Souffle passe en formule gratuite.</p>
<p>Vous changez d’avis ? Réglages › Compte › Reprendre mon abonnement, jusqu’au 12 janvier.</p>
<p>Merci d’avoir dicté avec Souffle.</p></div>"""

SITE = """<div class="win" style="padding:34px 60px;box-sizing:border-box">
<h1>Résilier ou renoncer</h1><p class="sub">Votre abonnement s’arrête en deux clics, depuis l’app ou d’ici.</p>
<div style="display:flex;gap:16px">
<div class="card" style="flex:1;padding:16px"><b>Avec l’app</b><p class="sub" style="margin:6px 0 0">Réglages › Compte › Résilier votre contrat, ou Renoncer au contrat ici pendant les 14 jours qui suivent un paiement.</p></div>
<div class="card new" style="flex:1;padding:16px"><b>Sans l’app</b><p class="sub" style="margin:6px 0 10px">Recevez un lien sur l’adresse de votre compte : il ouvre la même page, sans mot de passe.</p>
<div style="display:flex;gap:8px"><span class="field">claire@exemple.fr</span><span class="btn go">Recevoir le lien</span></div></div>
</div>
<p class="sub" style="margin:18px 0 0">Vos factures et votre carte : le lien « Carte et factures » de l’app, ou le même e-mail.</p></div>"""


def boards() -> list[list[Board]]:
    return [
        [
            board(
                "Compte-14-jours",
                "1 · Compte, dans les 14 jours",
                settings(SUBSCRIBED),
                "Trois lignes, une action chacune. « Renoncer » ne paraît que pendant les 14 jours qui suivent un paiement, sans couleur : la loi l’exige, on ne le met pas en avant.",
            ),
            board(
                "Compte-apres",
                "1 bis · Compte, après les 14 jours",
                settings(LATER),
                "« Gérer mon abonnement » devient « Carte et factures » : le portail Stripe, sans son bouton d’arrêt.",
            ),
            board(
                "Resilier",
                "2 · Résilier : ce qui change, une offre, la confirmation",
                sheet(LEAVE),
                "Deux clics : « Résilier… » puis « Confirmer ». L’offre et la question sont sur la même feuille, jamais une étape de plus.",
            ),
        ],
        [
            board(
                "Resilie",
                "3 · C’est résilié",
                sheet(LEFT),
                "Le serveur arrête l’abonnement à la fin de la période (Stripe), note la raison pour le back-office, envoie l’accusé.",
            ),
            board(
                "Renoncer",
                "4 · Renoncer : remboursement complet",
                sheet(RENOUNCE),
                "Le serveur vérifie les 14 jours, rembourse par Stripe, arrête l’abonnement tout de suite, envoie l’accusé.",
            ),
            board(
                "E-mail",
                "5 · L’accusé de réception",
                MAIL,
                "Exigé par la loi, sur un support durable : l’e-mail. Le même modèle pour la rétractation, avec le montant remboursé.",
            ),
        ],
        [
            board(
                "Site",
                "6 · trysouffle.com/resilier, sans l’app",
                SITE,
                "Lien « Résilier votre contrat » dans le pied de page. Le lien reçu ouvre les feuilles 2 et 4 dans le navigateur.",
            )
        ],
    ]

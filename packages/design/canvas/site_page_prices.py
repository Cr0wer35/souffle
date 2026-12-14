"""The prices page: three offers, the time they give back, and the questions about money."""
from boards import Board
from site_closing import entries
from site_page import product_page
from site_pieces import GREEN, LIME, downloads, mascot, menu, styled

CHECK = f'<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="{GREEN}" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 13l4.5 4.5L19 7"/></svg>'


def ticks(*lines: str) -> str:
    return "<ul>" + "".join(f"<li>{CHECK}{line}</li>" for line in lines) + "</ul>"


def offers() -> str:
    return f"""<header class="top tariff">{menu()}<div class="lead"><h1>Parlez<br>sans compter.</h1><p>Écrire, corriger, suivre vos réunions : tout est compris.</p></div>
<fieldset class="rhythm"><legend>Payer</legend><input type="radio" name="rhythm" id="month" checked><label for="month">par mois</label><input type="radio" name="rhythm" id="year"><label for="year">par an, 22 € de moins</label></fieldset>
<div class="cards"><article><h3>Gratuit</h3><b class="price">0 €</b><p>Pour les petits messages, aussi longtemps que vous voulez.</p>{ticks("Environ 1 000 mots par semaine", "30 minutes de réunion par semaine", "Toutes les apps de votre Mac")}</article>
<article class="best"><div class="peek">{mascot(150, feet=False)}</div><h3>Souffle</h3><b class="price"><span class="by-month">8,99 €<small> par mois</small></span><span class="by-year">84,99 €<small> par an</small></span></b><p>Pour parler sans compter, tous les jours.</p>{ticks("Dictée sans compter les mots", "Correction pendant que vous tapez", "Toutes vos réunions, notées", "Arrêt en deux clics")}{downloads()}</article>
<article class="rare"><span class="play sticker">Offre limitée<b>100 places</b></span><h3>À vie</h3><b class="price">199 €</b><p>Payez une fois, n’y pensez plus jamais.</p>{ticks("Tout ce qu’il y a dans Souffle", "Aucun abonnement", "Toutes les nouveautés à venir")}</article></div><p class="first">Les 15 premiers jours sont offerts, sans carte bancaire.</p></header>"""


def dial(turn: float, order: int) -> str:
    """An hour on a clock face: the lime fills what is won back."""
    marks = "".join(f'<path d="M50 9v7" transform="rotate({30 * i} 50 50)"/>' for i in range(12))
    return (f'<svg class="dial" viewBox="0 0 100 100" style="--t:{order};--full:{turn}" aria-hidden="true"><circle cx="50" cy="50" r="50" fill="#2C4A0D"/>'
            f'<circle class="play won" cx="50" cy="50" r="24" fill="none" stroke="{LIME}" stroke-width="48" pathLength="1" stroke-dasharray="{turn} 1" transform="rotate(-90 50 50)"/>'
            f'<g stroke="{GREEN}" stroke-width="3" stroke-linecap="round">{marks}</g><g class="play hand"><path d="M50 50V22" stroke="{GREEN}" stroke-width="6" stroke-linecap="round"/></g><circle cx="50" cy="50" r="5" fill="{GREEN}"/></svg>')


def worth() -> str:
    """33 hours a year, told per month: two dials full, the third at three quarters."""
    return f"""<section class="sec panel worth"><div class="dials" role="img" aria-label="Deux heures quarante-cinq">{dial(1, 0)}{dial(1, 1)}{dial(.75, 2)}</div><div><h2>Presque 3 heures gagnées chaque mois.</h2>
<p>En dictant dix messages par jour au lieu de les taper. De quoi finir plus tôt, voir un film, ou ne rien faire du tout.</p></div></section>"""


# 54 s gagnées par message de 45 mots (68 s tapé, 14 s dicté), 10 messages par jour, 220 jours : 33 h par an, 2 h 45 par mois.
ABOUT_MONEY = [("Et après les 15 jours offerts ?", "C’est vous qui choisissez. Si vous ne faites rien, vous passez à la formule gratuite, et vos textes restent à vous."),
               ("Je peux arrêter quand je veux ?", "Oui, depuis l’app, en deux clics. Vous gardez Souffle jusqu’à la date déjà payée, puis vous repassez à la formule gratuite."),
               ("Et si ça ne me plaît pas ?", "Vous avez 14 jours après le paiement pour changer d’avis. On vous rembourse, formule à vie comprise."),
               ("« Sans compter », vraiment ?", "Pour une personne, oui. Il existe un garde-fou contre les robots et les comptes partagés, bien au-dessus de ce qu’on peut dire dans une journée."),
               ("Pourquoi ce n’est pas entièrement gratuit ?", "Chaque phrase que vous dictez nous coûte un peu. Vous payez pour ce service, et c’est tout : ni publicité, ni revente de vos données."),
               ("Il reste des places à vie ?", "Il y en a 100 en tout. Quand elles sont prises, l’offre s’arrête, et elle ne reviendra pas."),
               ("Je change de Mac, je repaie ?", "Non. Votre formule suit votre adresse e-mail. Connectez-vous, elle est là.")]


def prices_page() -> Board:
    money = f'<section class="questions about-money"><h2>Parlons argent</h2><div>{entries(ABOUT_MONEY)}</div></section>'
    return product_page("Site-Tarifs.dc.html", "Les tarifs", [offers(), worth(), money], "À vous de parler.", CSS, height=4398)


CSS = styled("""
.tariff .lead{text-align:center;padding:72px 72px 0}.tariff .lead h1{font-size:160px}.tariff .lead p{max-width:700px;margin:34px auto 0}
.rhythm{border:0;margin:44px auto 0;padding:7px;width:max-content;display:flex;border-radius:999px;background:#F4F5F1;font-size:19px;font-weight:600}.rhythm legend{position:absolute;clip-path:inset(50%)}.rhythm input{position:absolute;opacity:0}
.rhythm label{padding:15px 28px;border-radius:999px;cursor:pointer;transition:background .25s $out,color .25s $out}.rhythm input:checked+label{background:$ink;color:#fff}.rhythm input:focus-visible+label{outline:3px solid #64AB0C;outline-offset:2px}
.cards{display:grid;grid-template-columns:1fr 1.24fr 1fr;gap:22px;align-items:stretch;padding:120px 48px 0}.cards article{position:relative;border-radius:44px;padding:44px 42px 46px;background:#F4F5F1}.cards h3{font-size:34px;margin:0}
.price{display:block;$display;font-weight:800;font-size:92px;line-height:1.05;letter-spacing:-.04em;margin:14px 0 10px;white-space:nowrap}.price small{font-size:26px;font-weight:600;letter-spacing:-.01em;margin-left:8px}.cards p{margin:0;font-size:20px;line-height:1.45}
.cards ul{list-style:none;margin:30px 0 0;padding:0;font-size:19px}.cards li{display:flex;gap:13px;align-items:center;padding:8px 0}.cards svg{flex:none}
.cards article:not(.best){margin-top:96px}.cards .best{background:$lime;padding:60px 48px 54px}.best .price{font-size:128px}.best .downloads{margin-top:34px;justify-content:flex-start}.best .get.later{display:none}.peek{position:absolute;right:54px;bottom:100%;height:104px;overflow:hidden}
.by-year,.tariff:has(#year:checked) .by-month{display:none}.tariff:has(#year:checked) .by-year{display:inline}
.rare{overflow:visible}.sticker{position:absolute;right:-18px;top:-34px;padding:15px 24px 17px;border-radius:24px;background:$green;color:#DCEBC8;font-size:17px;line-height:1.25;rotate:6deg;box-shadow:0 18px 36px -14px rgba(25,46,5,.55);animation:sticker 6s ease-in-out infinite}
.sticker b{display:block;$display;font-size:29px;font-weight:750;letter-spacing:-.024em;color:$lime}@keyframes sticker{0%,70%,100%{transform:none}76%{transform:rotate(-7deg) scale(1.06)}84%{transform:rotate(4deg)}91%{transform:rotate(-2deg)}}
.first{margin:44px 0 0;text-align:center;font-size:20px}
.worth{background:$green;color:#fff;display:grid;grid-template-columns:1.1fr 1fr;gap:80px;align-items:center}.worth p{font-size:23px;line-height:1.5;color:#DCEBC8;margin:28px 0 0;max-width:520px}.worth h2{font-size:78px}
.dials{display:grid;grid-template-columns:repeat(3,1fr);gap:20px}.dial{width:100%;display:block}
.won{animation:won 9s infinite both;animation-delay:calc(var(--t)*.8s - 2s)}@keyframes won{0%,3%{stroke-dashoffset:var(--full);animation-timing-function:cubic-bezier(.5,0,.2,1)}16%,92%{stroke-dashoffset:0;opacity:1}97%,100%{stroke-dashoffset:0;opacity:0}}
.hand{transform-origin:50px 50px;transform:rotate(calc(var(--full)*360deg));animation:hand 9s infinite both;animation-delay:calc(var(--t)*.8s - 2s)}@keyframes hand{0%,3%{transform:rotate(0);animation-timing-function:cubic-bezier(.5,0,.2,1)}16%,100%{transform:rotate(calc(var(--full)*360deg))}}
.about-money{padding-top:140px;padding-bottom:0}.about-money+.end{margin-top:150px}
""")

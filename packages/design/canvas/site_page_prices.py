"""The prices page: what the time is worth, what happens on the sixteenth day, and no fear of being trapped."""
from boards import Board
from site_closing import entries
from site_page import product_page, said
from site_pieces import GREEN, downloads, mascot, menu, styled

CHECK = f'<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="{GREEN}" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 13l4.5 4.5L19 7"/></svg>'


def ticks(*lines: str) -> str:
    return "<ul>" + "".join(f"<li>{CHECK}{line}</li>" for line in lines) + "</ul>"


def offers() -> str:
    return f"""<header class="top tariff">{menu()}<div class="lead"><h1>Essayez tout.<br>Décidez après.</h1><p>15 jours complets, sans carte bancaire. Si vous oubliez, il ne se passe rien : on n’a pas votre carte.</p></div>
<fieldset class="rhythm"><legend>Payer</legend><input type="radio" name="rhythm" id="month" checked><label for="month">par mois</label><input type="radio" name="rhythm" id="year"><label for="year">par an, 22 € de moins</label></fieldset>
<div class="cards"><article><h3>Gratuit</h3><b class="price">0 €</b><p>Pour les petits messages, aussi longtemps que vous voulez.</p>{ticks("Environ 1 000 mots par semaine", "30 minutes de réunion par semaine", "Toutes les apps de votre Mac")}</article>
<article class="best"><div class="peek">{mascot(150, feet=False)}</div><h3>Souffle</h3><b class="price"><span class="by-month">8,99 €<small> par mois</small></span><span class="by-year">84,99 €<small> par an</small></span></b><p>Pour parler sans compter, tous les jours.</p>{ticks("Dictée sans compter les mots", "Correction pendant que vous tapez", "Toutes vos réunions, notées", "Arrêt en deux clics")}{downloads()}</article>
<article><h3>À vie</h3><b class="price">199 €</b><p>Payez une fois, n’y pensez plus jamais.</p>{ticks("Tout ce qu’il y a dans Souffle", "Aucun abonnement", "100 places, pas une de plus")}</article></div></header>"""


def worth() -> str:
    hours = "".join(f'<i class="play" style="--t:{i}"></i>' for i in range(33))
    return f"""<section class="sec panel worth"><div class="hours" role="img" aria-label="33 heures">{hours}</div><div><h2>33 heures de temps libre, à 2,58 € l’heure.</h2>
<p>Dix messages par jour, dits au lieu d’être tapés : c’est ce que vous récupérez en un an. Un dîner qui commence à l’heure, un livre, une sieste. À vous de voir.</p><small>54 secondes gagnées par message de 45 mots, 220 jours par an, pour 84,99 €.</small></div></section>"""


DAYS = [("Jour 1", "Vous dictez un premier message. Vous souriez, ça surprend toujours."), ("Jour 4", "Vous répondez à vos mails en marchant dans le salon."),
        ("Jour 15", "L’essai se termine. On vous prévient, sans vous courir après."), ("Jour 16", "Rien ne s’éteint. Vous continuez gratuitement, ou vous passez à Souffle.")]


def days() -> str:
    steps = "".join(f'<li><i class="play" style="--t:{i}"></i><b>{day}</b><p>{text}</p></li>' for i, (day, text) in enumerate(DAYS))
    return f"""<section class="sec days">{said("Le 16<sup>e</sup> jour, rien ne s’éteint.", "Pas de compte bloqué, pas de textes pris en otage. Ce que vous avez écrit est à vous, et reste sur votre Mac.")}<ol>{steps}</ol></section>"""


def lifetime() -> str:
    places = "".join(f'<i class="play" style="animation-delay:-{(i * 47) % 100 / 25:.2f}s"></i>' for i in range(100))
    return f"""<section class="sec panel forever"><div><h2>100 places à vie.</h2><p>C’est notre façon de remercier les premiers. 199 € une fois, et Souffle est à vous, avec toutes ses nouveautés. Quand les 100 sont parties, on ferme.</p></div><div class="crowd" role="img" aria-label="100 places">{places}</div></section>"""


ABOUT_MONEY = [("Je peux arrêter quand je veux ?", "Oui, depuis l’app, en deux clics. Vous gardez Souffle jusqu’à la date déjà payée, puis vous repassez à la formule gratuite."),
               ("Et si ça ne me plaît pas ?", "Vous avez 14 jours après le paiement pour changer d’avis. On vous rembourse, formule à vie comprise."),
               ("« Sans compter », vraiment ?", "Pour une personne, oui. Il existe un garde-fou contre les robots et les comptes partagés, bien au-dessus de ce qu’on peut dire dans une journée."),
               ("Pourquoi ce n’est pas entièrement gratuit ?", "Chaque phrase que vous dictez nous coûte un peu. Vous payez pour ce service, et c’est tout : ni publicité, ni revente de vos données."),
               ("Je change de Mac, je repaie ?", "Non. Votre formule suit votre adresse e-mail. Connectez-vous, elle est là.")]


def prices_page() -> Board:
    money = f'<section class="questions about-money"><h2>Parlons argent</h2><div>{entries(ABOUT_MONEY)}</div></section>'
    return product_page("Site-Tarifs.dc.html", "Les tarifs", [offers(), worth(), days(), lifetime(), money], "À vous de parler.", CSS, height=5414)


CSS = styled("""
.tariff .lead{text-align:center;padding:72px 72px 0}.tariff .lead h1{font-size:160px}.tariff .lead p{max-width:700px;margin:34px auto 0}
.rhythm{border:0;margin:44px auto 0;padding:7px;width:max-content;display:flex;border-radius:999px;background:#F4F5F1;font-size:19px;font-weight:600}.rhythm legend{position:absolute;clip-path:inset(50%)}.rhythm input{position:absolute;opacity:0}
.rhythm label{padding:15px 28px;border-radius:999px;cursor:pointer;transition:background .25s $out,color .25s $out}.rhythm input:checked+label{background:$ink;color:#fff}.rhythm input:focus-visible+label{outline:3px solid #64AB0C;outline-offset:2px}
.cards{display:grid;grid-template-columns:1fr 1.24fr 1fr;gap:22px;align-items:stretch;padding:120px 48px 0}.cards article{position:relative;border-radius:44px;padding:44px 42px 46px;background:#F4F5F1}.cards h3{font-size:34px;margin:0}
.price{display:block;$display;font-weight:800;font-size:92px;line-height:1.05;letter-spacing:-.04em;margin:14px 0 10px;white-space:nowrap}.price small{font-size:26px;font-weight:600;letter-spacing:-.01em;margin-left:8px}.cards p{margin:0;font-size:20px;line-height:1.45}
.cards ul{list-style:none;margin:30px 0 0;padding:0;font-size:19px}.cards li{display:flex;gap:13px;align-items:center;padding:8px 0}.cards svg{flex:none}
.cards article:not(.best){margin-top:96px}.cards .best{background:$lime;padding:60px 48px 54px}.best .price{font-size:128px}.best .downloads{margin-top:34px;justify-content:flex-start}.best .get.later{display:none}.peek{position:absolute;right:54px;bottom:100%;height:104px;overflow:hidden}
.by-year,.tariff:has(#year:checked) .by-month{display:none}.tariff:has(#year:checked) .by-year{display:inline}
.worth{background:$green;color:#fff;display:grid;grid-template-columns:1fr 1.5fr;gap:80px;align-items:center}.worth p{font-size:22px;line-height:1.5;color:#DCEBC8;margin:28px 0 22px;max-width:620px}.worth small{font-size:16px;color:#A9BC90}
.hours{display:grid;grid-template-columns:repeat(6,1fr);gap:13px}.hours i{aspect-ratio:1;border-radius:50%;background:conic-gradient($lime 0 100%);animation:hour 8s infinite both;animation-delay:calc(var(--t)*.09s - 1s)}
@keyframes hour{0%,4%{transform:scale(0);animation-timing-function:cubic-bezier(.3,1.6,.5,1)}12%,90%{transform:none}97%,100%{transform:scale(0)}}
.days sup{font-size:.46em;line-height:0;vertical-align:.72em}.days ol{list-style:none;margin:0;padding:0;display:grid;grid-template-columns:repeat(4,1fr);gap:0 30px}.days li{position:relative}.days i{display:block;height:20px;border-radius:10px;background:$lime;margin-bottom:30px;transform-origin:0 50%;animation:day 9s infinite both;animation-delay:calc(var(--t)*.7s - 1s)}
.days li:last-child i{background:$green}.days b{$display;font-weight:750;font-size:44px;letter-spacing:-.03em}.days p{margin:10px 0 0;font-size:20px;line-height:1.5;text-wrap:pretty}
@keyframes day{0%,4%{transform:scaleX(0);animation-timing-function:$out}16%,92%{transform:none;opacity:1}98%,100%{transform:none;opacity:0}}
.forever{background:$lime2;display:grid;grid-template-columns:1.1fr 1fr;gap:80px;align-items:center}.forever p{font-size:22px;line-height:1.5;margin:28px 0 0}.crowd{display:grid;grid-template-columns:repeat(20,1fr);gap:16px 9px}.crowd i{height:66px;border-radius:12px;background:$green;transform-origin:50% 100%;animation:place 4s infinite}
.about-money{padding-top:140px;padding-bottom:0}.about-money+.end{margin-top:150px}
""")

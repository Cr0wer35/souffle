"""The page of the dictation: what changes when you no longer have to write."""
from boards import Board
from site_demo import desk
from site_page import product_page, said, top
from site_pieces import icon, styled
from site_sections import swap


def sorted_out() -> str:
    """A hesitant sentence that tidies itself."""
    lines = [swap("euh ", "", 0) + swap("bonjour madame", "Bonjour Madame,", 1) + " je voudrais " + swap("en fait ", "", 2) + "décaler",
             "mon rendez-vous " + swap("à mardi non ", "", 3) + "à jeudi",
             "si c’est possible pour vous" + swap("", ".", 5)]
    return f"""<section class="sec">{said("Hésitez. Il trie.", "Les « euh » s’en vont, les virgules arrivent. Vous changez d’avis au milieu de la phrase ? C’est la dernière version qui compte.")}
<p class="mess">{" <br>".join(lines)}</p></section>"""


TONES = [("mail", "À la mairie", "Bonjour,<br>Je souhaite inscrire ma fille à la cantine à partir de lundi. Comment dois-je procéder ?"),
         ("slack", "À l’équipe", "Je peux inscrire ma fille à la cantine dès lundi ? Vous savez comment on fait ?"),
         ("whatsapp", "Aux parents de la classe", "hello ! je veux inscrire la petite à la cantine lundi, vous avez fait comment ?")]


def tones() -> str:
    windows = "".join(f'<article class="play tone" style="--t:{i}">{icon(app, 72)}<h4>{who}</h4><p>{text}</p></article>' for i, (app, who, text) in enumerate(TONES))
    return f"""<section class="sec panel tones-panel">{said("Un mail n’est pas un texto.", "Vous dites la même chose, il l’écrit comme il faut : posé pour la mairie, détendu avec les copains. Il regarde où vous êtes, vous n’avez rien à régler.")}<div class="tones">{windows}</div></section>"""


NAMES = ["Maëlle", "Loïc", "Saint-Brieuc", "Gaëtan", "Mme Kerouédan", "Zélie", "docteur Nguyen", "Anaïs", "Plougastel", "Joël"]


def names() -> str:
    row = "".join(f"<span>{name}</span>" for name in NAMES)
    return f"""<section class="sec names"><div class="centre"><h2>Il sait écrire Maëlle.</h2><p>Et le nom de votre médecin, de votre rue, de votre plus gros client. Vous l’ajoutez une fois, c’est fini, vous ne le corrigez plus.</p></div>
<div class="rail"><div class="play track slow">{row}{row}</div></div></section>"""


ORDERS = [("plus court", "Je ne pourrai pas venir samedi, la voiture est au garage."),
          ("plus gentil", "Quel dommage, je ne pourrai pas venir samedi : la voiture est au garage. On se rattrape très vite ?"),
          ("en anglais", "I can’t make it on Saturday, the car is in the garage.")]


def orders() -> str:
    turns = "".join(f'<div class="play order" style="--t:{i}"><em>« {order} »</em><p>{text}</p></div>' for i, (order, text) in enumerate(ORDERS))
    return f"""<section class="sec panel orders">{said("Trop long ? Trop sec ? Dites-le.", "Plus besoin de tourner la phrase dix fois. Sélectionnez votre texte, demandez, il se réécrit sous vos yeux.")}
<div class="rewrite"><p class="first">Alors je ne pourrai pas venir samedi parce que la voiture est au garage jusqu’à lundi et que du coup je n’ai aucun moyen de venir.</p><div class="results">{turns}</div></div></section>"""


SHORT = [("mon adresse", "12, rue des Lilas, 44000 Nantes"), ("mes horaires", "Ouvert du mardi au samedi, de 9 h à 19 h."), ("ma signature", "Bien à vous, Claire Morel, atelier de reliure")]


def shortcuts() -> str:
    rows = "".join(f'<li><em>« {name} »</em><span class="play" style="--t:{i}">{text}</span></li>' for i, (name, text) in enumerate(SHORT))
    return f"""<section class="sec">{said("Deux mots, et tout s’écrit.", "Ce que vous retapez dix fois par semaine, vous ne le taperez plus. Donnez-lui un petit nom, dites-le, c’est là.")}<ul class="shorts">{rows}</ul></section>"""


def comfort() -> str:
    bars = "".join(f'<i class="play" style="--h:{24 + (i * 37) % 60}%;--t:{i}"></i>' for i in range(26))
    return f"""<section class="sec comfort"><article><div class="twice"><kbd class="play">fn</kbd><span class="play one"></span><span class="play two"></span></div><h3>Les mains dans la farine ?</h3><p>Deux appuis, et il vous écoute sans que vous teniez la touche. Un autre appui, et c’est écrit.</p></article>
<article><div class="music">{bars}<kbd class="play">fn</kbd></div><h3>La musique attend son tour.</h3><p>Elle se coupe quand vous parlez et reprend quand vous avez fini. Vous ne touchez à rien.</p></article></section>"""


def dictation_page() -> Board:
    opening = top("Vous l’avez dit.<br>C’est écrit.", "Pas besoin de bien écrire, ni de taper vite. Vous parlez comme d’habitude, le texte arrive propre, là où vous en avez besoin.", desk(), "centred")
    sections = [opening, sorted_out(), tones(), names(), orders(), shortcuts(), comfort()]
    return product_page("Site-Dictee.dc.html", "La dictée", sections, "Allez-y, parlez.", CSS, height=7267)


CSS = styled("""
.centred .lead{text-align:center;padding:72px 72px 64px}.centred .lead p{max-width:760px;margin:34px auto}.centred .desk{margin:0 24px}
.mess{margin:0;padding:64px 60px 70px;border-radius:44px;background:#F4F5F1;$display;font-weight:650;font-size:72px;line-height:1.3;letter-spacing:-.034em;white-space:nowrap}
.mess .wrong{color:#8B9083}
.tones-panel{background:$lime2}.tones{display:grid;grid-template-columns:repeat(3,1fr);margin:0 -22px}
.tone{padding:40px 38px;border-radius:34px;min-height:340px;box-sizing:border-box;animation:tone 9s infinite both;animation-delay:calc(var(--t)*3s - 9s)}
.tone h4{margin:20px 0 10px;color:#4A5540;font-size:18px}.tone p{margin:0;font-size:25px;line-height:1.4;letter-spacing:-.014em}
@keyframes tone{0%,36%,100%{background:rgba(255,255,255,0);transform:scale(.95);box-shadow:0 30px 60px -24px rgba(25,46,5,0);animation-timing-function:$out}6%,31%{background:#fff;transform:scale(1.03);box-shadow:0 30px 60px -24px rgba(25,46,5,.4)}}
.names{padding-left:0;padding-right:0}.centre{text-align:center;padding:0 72px}.centre h2{font-size:150px}.centre p{margin:28px auto 0;max-width:720px;font-size:22px;line-height:1.5}
.names .rail{margin-top:48px}.track.slow{animation-duration:60s}.names .track span{$display;font-weight:700;font-size:64px;letter-spacing:-.03em;padding:14px 38px 18px;margin:0 9px;border-radius:999px;background:#F0FBDD;white-space:nowrap}.names .track span:nth-child(3n+1){background:$lime}.names .track span:nth-child(3n+2){background:$green;color:$lime2}
.orders{background:$green;color:#fff}.orders .said-why p{color:#DCEBC8}
.rewrite{display:grid;grid-template-columns:1fr 1.5fr;gap:24px}.rewrite>*{border-radius:36px;box-sizing:border-box;height:390px}
.first{margin:0;padding:44px;background:rgba(255,255,255,.09);color:#DCEBC8;font-size:25px;line-height:1.5;letter-spacing:-.014em}
.results{position:relative;background:#fff;color:$ink;overflow:hidden}.order{position:absolute;inset:0;padding:44px 48px;animation:order-turn 12s infinite both;animation-delay:calc(var(--t)*4s - 12s)}
.order em,.shorts em{font-style:normal;display:inline-block;font-weight:650;font-size:21px;background:$lime;color:$green;border-radius:999px;padding:11px 22px}.order p{margin:34px 0 0;$display;font-weight:650;font-size:43px;line-height:1.2;letter-spacing:-.028em;text-wrap:balance}
@keyframes order-turn{0%{opacity:0;clip-path:inset(0 100% 0 0);animation-timing-function:$out}.5%{opacity:1}9%,31%{opacity:1;clip-path:inset(0 0 0 0)}33.4%,100%{opacity:0;clip-path:inset(0 0 0 0)}}
.shorts{list-style:none;margin:0;padding:0}.shorts li{display:grid;grid-template-columns:330px 1fr;align-items:center;padding:30px 0;border-top:1.5px solid #E2E5DD}.shorts li:last-child{border-bottom:1.5px solid #E2E5DD}.shorts em{justify-self:start}
.shorts span{$display;font-weight:650;font-size:43px;letter-spacing:-.028em;animation:short-row 9s infinite both;animation-delay:calc(var(--t)*.9s - 1s)}
@keyframes short-row{0%,6%{clip-path:inset(0 100% 0 0);opacity:1;animation-timing-function:$out}20%,86%{clip-path:inset(-10% 0 -20% 0);opacity:1}92%,100%{clip-path:inset(-10% 0 -20% 0);opacity:0}}
.comfort{display:grid;grid-template-columns:1fr 1fr;gap:24px}.comfort article{border-radius:44px;background:#F0FBDD;padding:48px 48px 52px}.comfort h3{font-size:50px;margin:40px 0 14px}.comfort p{margin:0;font-size:21px;line-height:1.5;max-width:500px}
.comfort article>div{position:relative;height:230px}.comfort .music{padding:0 130px 0 0}.comfort .music kbd{right:0;top:80px}.comfort kbd{width:96px;height:88px;border-radius:24px;font-size:30px;box-shadow:0 8px 0 #64AB0C}
.twice{display:grid;place-items:center}.twice>*{grid-area:1/1}.twice kbd{z-index:1;animation:twice 5s infinite}.twice span{width:96px;height:88px;border-radius:24px;border:3px solid $lime;opacity:0;animation:ring 5s infinite both}.twice .two{animation-delay:.42s}
@keyframes twice{0%,6%,10%,14.4%,19%,100%{transform:none;box-shadow:0 8px 0 #64AB0C}8%,16.6%{transform:translateY(7px);box-shadow:0 1px 0 #64AB0C}}
@keyframes ring{0%,8%{opacity:0;transform:none}9%{opacity:1;transform:none;animation-timing-function:$out}40%{opacity:0;transform:scale(2.7,2.3)}100%{opacity:0;transform:scale(2.7,2.3)}}
@media (prefers-reduced-motion:reduce){.order~.order{display:none}}
""")

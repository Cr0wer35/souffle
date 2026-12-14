"""The page of the meetings: being with people, and leaving with everything written down."""
from boards import Board
from site_demo import moves
from site_page import product_page, said, top
from site_pieces import GREEN, LIME, mascot, styled

CALL = 15
LINES = [("Claire", "Le 15, ça va être juste. Et si on décalait d’une semaine ?", .4, 3.2), ("Vous", "D’accord. On vise le 22.", 3.4, 5.6),
         ("Karim", "Alors j’écris aux invités demain matin.", 5.8, 8.4), ("Claire", "Et pour la salle, on fait comment ?", 8.6, 10.8)]
NOTES = [("Décidé", "La fête passe au 22.", 5.2), ("À faire", "Écrire aux invités. <em>Karim, demain</em>", 8.2), ("À trancher", "Qui réserve la salle ?", 10.6)]


def call() -> str:
    """A call being lived on the left, its notes writing themselves on the right."""
    people = [("Claire", "#D6FA9C"), ("Karim", "#F4F5F1"), ("Vous", "#9BE931")]
    css, faces, words, notes = "", "", "", ""
    for i, (name, colour) in enumerate(people):
        ring = [(0, "box-shadow:inset 0 0 0 0 #64AB0C")]
        for who, _line, start, end in LINES:
            if who == name:
                ring += [(start, "box-shadow:inset 0 0 0 0 #64AB0C"), (start + .2, "box-shadow:inset 0 0 0 7px #64AB0C"), (end - .2, "box-shadow:inset 0 0 0 7px #64AB0C"), (end, "box-shadow:inset 0 0 0 0 #64AB0C")]
        css += moves(f"speaks{i}", CALL, ring + [(CALL, "box-shadow:inset 0 0 0 0 #64AB0C")])
        faces += f'<div class="play face" style="background:{colour};animation:speaks{i} {CALL}s linear infinite both"><span>{name[0]}</span><b>{name}</b></div>'
    for i, (who, line, start, end) in enumerate(LINES):
        css += moves(f"line{i}", CALL, [(0, "opacity:0;transform:translateY(14px)"), (start, "opacity:0;transform:translateY(14px);animation-timing-function:cubic-bezier(.16,1,.3,1)"), (start + .4, "opacity:1;transform:none"), (end - .2, "opacity:1;transform:none"), (end, "opacity:0;transform:translateY(-10px)"), (CALL, "opacity:0;transform:none")])
        words += f'<p class="play" style="animation:line{i} {CALL}s infinite both"><b>{who}</b> {line}</p>'
    for i, (head, text, at) in enumerate(NOTES):
        css += moves(f"note{i}", CALL, [(0, "opacity:0;clip-path:inset(0 100% 0 0)"), (at, "opacity:0;clip-path:inset(0 100% 0 0)"), (at + .05, "opacity:1;clip-path:inset(0 100% 0 0);animation-timing-function:cubic-bezier(.3,0,.2,1)"), (at + 1, "opacity:1;clip-path:inset(0 0 0 0)"), (14.3, "opacity:1;clip-path:inset(0 0 0 0)"), (14.8, "opacity:0;clip-path:inset(0 0 0 0)"), (CALL, "opacity:0;clip-path:inset(0 100% 0 0)")])
        notes += f'<li class="play" style="animation:note{i} {CALL}s infinite both"><b>{head}</b>{text}</li>'
    return f"""<div class="live-call" role="img" aria-label="Trois personnes en appel parlent. À côté, les notes s’écrivent toutes seules."><div class="room"><div class="faces">{faces}</div><div class="words">{words}</div></div>
<div class="sheet"><div class="sheet-top">{mascot(58, feet=False)}<b>La fête de juin</b></div><ul>{notes}</ul></div><style>{css}</style></div>"""


SCRIBBLES = [("22 ok", "La fête est décalée au 22 juin."), ("karim invit", "Karim écrit aux invités demain matin."), ("salle ??", "Reste à savoir qui réserve la salle.")]


def scribbles() -> str:
    rows = "".join(f'<li><span>{short}</span><i class="play" style="--t:{i}"></i><b class="play" style="--t:{i}">{full}</b></li>' for i, (short, full) in enumerate(SCRIBBLES))
    return f"""<section class="sec scribbles">{said("Trois mots suffisent.", "Griffonnez ce qui vous semble important, même en abrégé. Il a entendu le reste et complète pour vous.")}<ul>{rows}</ul></section>"""


def report() -> str:
    return f"""<section class="sec panel report">{said("Qui fait quoi, et pour quand.", "Quand vous raccrochez, c’est prêt. Vous copiez, vous envoyez, et plus personne ne dit « ah, je croyais que c’était toi ».")}
<img src="img/home-meeting-detail-large.png" width="1264" alt="Le compte rendu d’une réunion dans Souffle : les décisions, les tâches de chacun, les questions restées ouvertes."></section>"""


ASKED = [("Qu’est-ce que j’ai raté ?", "La date a bougé : c’est le 22. Karim prévient les invités demain."), ("Elle a dit quoi, pour la salle ?", "Claire a posé la question, personne n’a répondu. À vous de jouer."), ("J’ai promis quelque chose, moi ?", "Non, rien cette fois. Profitez-en.")]


def ask() -> str:
    turns = "".join(f'<div class="play asked" style="--t:{i}"><p class="q">{question}</p><p class="a">{answer}</p></div>' for i, (question, answer) in enumerate(ASKED))
    return f"""<section class="sec asking"><div><h2>« On avait dit quoi, déjà ? »</h2><p>On a sonné à la porte, le chien a aboyé, vous avez pensé au dîner. Ça arrive. Posez la question : lui n’a pas décroché.</p></div><div class="asks">{turns}</div></section>"""


def polite() -> str:
    return f"""<section class="sec panel polite"><div><h2>Personne de plus dans l’appel.</h2><p>Aucun robot ne s’invite parmi les participants. Souffle vous propose de prendre des notes, vous dites oui ou non.</p>
<p>Et pour jouer franc jeu, un message tout prêt prévient les autres :</p><blockquote>« Je prends des notes de cet appel avec Souffle : le son est transcrit et résumé par des services en ligne, sans enregistrement audio gardé. Dites-moi si vous préférez que je m’en abstienne. »</blockquote></div>
<div class="edge"><img src="img/recording-tab-offer.png" height="620" alt="La carte de Souffle au début d’un appel : Prendre des notes ? Enregistrer, ou Pas cette fois."></div></section>"""


def evening() -> str:
    check = f'<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="{GREEN}" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5 13l4.5 4.5L19 7"/></svg>'
    rows = "".join(f'<li><i class="play" style="--t:{i};background:{LIME}">{check}</i>{text}</li>' for i, text in enumerate(("Le compte rendu est écrit", "Chacun sait ce qu’il a à faire", "Vous n’avez rien à remettre au propre")))
    return f'<section class="sec evening"><h2>18 h 02.<br>Vous fermez l’ordinateur.</h2><ul>{rows}</ul></section>'


def meetings_page() -> Board:
    opening = top("Soyez là.<br>Il prend les notes.", "Regardez les gens, rebondissez, riez. Pendant ce temps, Souffle écoute et retient tout ce qu’il faudra faire après.", call(), "pale")
    return product_page("Site-Reunions.dc.html", "Les réunions", [opening, scribbles(), report(), ask(), polite(), evening()], "Levez les yeux.", CSS, height=6349, images={"home-meeting-detail-large", "recording-tab-offer"})


CSS = styled("""
.pale:before{content:"";position:absolute;left:24px;right:24px;top:96px;bottom:0;border-radius:56px;background:$lime2}
.pale .lead{position:relative;padding:84px 88px 56px}.pale .lead h1{font-size:148px;white-space:nowrap}.pale .lead>div{display:grid;grid-template-columns:1fr auto;gap:60px;align-items:end;margin-top:40px}.pale .lead p{margin:0;max-width:660px}
.live-call{position:relative;display:grid;grid-template-columns:1.5fr 1fr;gap:24px;padding:0 88px 88px}
.room{border-radius:40px;background:#fff;padding:28px;box-shadow:0 40px 80px -40px rgba(25,46,5,.45)}.faces{display:grid;grid-template-columns:repeat(3,1fr);gap:16px}
.face{position:relative;height:290px;border-radius:28px;display:grid;place-items:center}.face span{width:112px;height:112px;border-radius:56px;background:#fff;display:grid;place-items:center;$display;font-size:54px;font-weight:750}.face b{position:absolute;left:20px;bottom:16px;font-size:17px;font-weight:600}
.words{display:grid;height:104px;align-items:center}.words p{grid-area:1/1;margin:0;padding:18px 8px 0;font-size:26px;letter-spacing:-.016em;white-space:nowrap;opacity:0}.words b{color:#4E8A08;margin-right:8px}
.sheet{border-radius:40px;background:$green;color:#fff;padding:34px 38px}.sheet-top{display:flex;align-items:center;gap:16px;$display;font-size:27px;letter-spacing:-.02em}
.sheet ul{list-style:none;margin:26px 0 0;padding:0}.sheet li{font-size:22px;line-height:1.35;margin-bottom:22px}.sheet li b{display:block;font-size:16px;color:$lime;margin-bottom:3px}.sheet em{display:block;font-style:normal;font-size:17px;color:#DCEBC8}
.scribbles ul{list-style:none;margin:0;padding:0}.scribbles li{display:grid;grid-template-columns:290px 130px 1fr;align-items:center;padding:32px 0;border-top:1.5px solid #E2E5DD;font-size:34px;color:$grey;letter-spacing:-.02em}.scribbles li b{$display;font-weight:700;font-size:50px;line-height:1.1;letter-spacing:-.032em;color:$ink;animation:fill 9s infinite both;animation-delay:calc(var(--t)*.9s - 1s)}
.scribbles li i{width:86px;height:12px;border-radius:6px;background:$lime;transform-origin:0 50%;animation:pull 9s infinite both;animation-delay:calc(var(--t)*.9s - 1.3s)}
@keyframes fill{0%,5%{clip-path:inset(0 100% 0 0);opacity:1;animation-timing-function:$out}20%,88%{clip-path:inset(-5% 0 -20% 0);opacity:1}94%,100%{clip-path:inset(-5% 0 -20% 0);opacity:0}}@keyframes pull{0%,3%{transform:scaleX(0);animation-timing-function:$out}12%,90%{transform:none;opacity:1}95%,100%{transform:none;opacity:0}}
.report{background:#F0FBDD}.report img{display:block;width:100%;height:auto;border-radius:28px;box-shadow:0 50px 100px -36px rgba(25,46,5,.5)}
.asking{display:grid;grid-template-columns:1.1fr 1fr;gap:80px;align-items:center}.asking h2{font-size:92px}.asking p{font-size:22px;line-height:1.5}.asks{position:relative;height:420px}
.asked{position:absolute;inset:0;display:flex;flex-direction:column;justify-content:center;gap:18px;animation:asked 13.5s infinite both;animation-delay:calc(var(--t)*4.5s - 13.5s)}.asked p{margin:0;font-size:27px;line-height:1.35;letter-spacing:-.016em;padding:26px 34px;max-width:480px;box-sizing:border-box}
.asked .q{align-self:flex-end;background:$green;color:#fff;border-radius:34px 34px 10px 34px}.asked .a{background:$lime2;border-radius:34px 34px 34px 10px}
@keyframes asked{0%{opacity:0;transform:translateY(40px);animation-timing-function:$out}4%,30%{opacity:1;transform:none}33%,100%{opacity:0;transform:translateY(-24px)}}
.polite{background:$green;color:#fff;display:grid;grid-template-columns:1.25fr 1fr;gap:64px;align-items:center}.polite h2{font-size:88px}.polite p{font-size:22px;line-height:1.5;color:#DCEBC8;margin:28px 0 0}.polite blockquote{margin:22px 0 0;padding:26px 32px;border-radius:30px 30px 30px 10px;background:#fff;color:$ink;font-size:22px;line-height:1.45}
.edge{height:620px;border-radius:36px;overflow:hidden;background:#DDDDDD;display:flex;justify-content:flex-end}
.evening{display:grid;grid-template-columns:1.4fr 1fr;gap:60px;align-items:center}.evening h2{font-size:100px}.evening ul{list-style:none;margin:0;padding:0}.evening li{display:flex;align-items:center;gap:20px;font-size:25px;letter-spacing:-.016em;padding:16px 0}.evening i{flex:none;width:52px;height:52px;border-radius:17px;display:grid;place-items:center;animation:tick 6s infinite both;animation-delay:calc(var(--t)*.5s - 1.5s)}
@keyframes tick{0%{transform:scale(0) rotate(-40deg);animation-timing-function:cubic-bezier(.3,1.7,.5,1)}10%,90%{transform:none}100%{transform:scale(0)}}
@media (prefers-reduced-motion:reduce){.asked~.asked,.words p~p{display:none}.words p{opacity:1}}
""")

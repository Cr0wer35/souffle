"""The three products, one large panel each: what it changes for you, the product at work, then what else it does."""
from site_pieces import GREEN, LIME, PRODUCTS, icon, styled, tile
from site_sections import swap


def points(items: list[tuple[str, str]]) -> str:
    return '<ul class="points">' + "".join(f"<li><b>{title}</b>{text}</li>" for title, text in items) + "</ul>"


def opening(product: int, title: str, text: str, link: str) -> str:
    name, _, drawing = PRODUCTS[product]
    return f"""<header><div><span class="name">{tile(drawing)}{name}</span><h3>{title}</h3></div><div class="say"><p>{text}</p><a href="#" class="more">{link} <i>→</i></a></div></header>"""


def promise() -> str:
    return '<section class="promise"><h2><span class="play" style="--t:0">Il écrit.</span> <span class="play" style="--t:1">Il relit.</span><br><span class="play" style="--t:2">Il prend les notes.</span></h2></section>'


# MARK: - Dictée

TONES = [("mail", "Mail", "soigné", "Bonjour Claire,<br>J’arrive dans dix minutes. Vous pouvez commencer sans moi."),
         ("slack", "Slack", "naturel", "J’arrive dans 10 min, commencez sans moi !"),
         ("whatsapp", "WhatsApp", "décontracté", "j’arrive dans 10 min commencez sans moi")]


def extras() -> str:
    """Four things people ask for once they have dictated for a day, each shown rather than told."""
    lines = "".join(f'<i class="play" style="--w:{w}%;--t:{i}"></i>' for i, w in enumerate((100, 92, 97, 58)))
    words = "".join(f'<span class="play" style="--t:{i}">{word}</span>' for i, word in enumerate(("Maëlle", "kiné", "Saint-Roch")))
    bars = "".join(f'<i class="play" style="--h:{24 + (i * 37) % 46}%;--t:{i}"></i>' for i in range(13))
    shows = [(f'<div class="shorter">{lines}<em class="play">« plus court »</em></div>', "Demandez-lui", "Sélectionnez un texte, dites « plus court », « plus poli » ou « en anglais ». C’est refait."),
             (f'<div class="own">{words}</div>', "Vos mots à vous", "Les prénoms, les clients, le jargon du métier. Ajoutés une fois, toujours bien écrits."),
             ('<div class="short"><em>« mon adresse »</em><span class="play">12, rue des Lilas<br>44000 Nantes</span></div>', "Un mot, dix lignes", "L’adresse, la signature, la phrase que vous tapez dix fois par jour."),
             (f'<div class="music">{bars}<kbd class="play">fn</kbd></div>', "Chut, vous parlez", "La musique se coupe dès que vous parlez, et reprend quand vous avez fini.")]
    return '<div class="extras">' + "".join(f"<article>{show}<b>{title}</b><p>{text}</p></article>" for show, title, text in shows) + "</div>"


def dictation() -> str:
    windows = "".join(f'<article class="play tone" style="--t:{i}">{icon(app, 64)}<h4>{label}, {tone}</h4><p>{text}</p></article>' for i, (app, label, tone, text) in enumerate(TONES))
    wave = "".join(f'<i class="play" style="height:{12 + (i * 23) % 36}px;animation-delay:-{(i * 37) % 90 / 100:.2f}s"></i>' for i in range(14))
    return f"""<section class="panel dictation">{opening(0, "Dites-le comme ça vient.", "Maintenez <kbd class='play'>fn</kbd>, parlez, relâchez. Pas besoin d’articuler ni de dicter les virgules : hésitez, revenez en arrière, changez d’avis. Souffle garde ce que vous vouliez dire.", "Tout sur la dictée")}
<div class="said"><span class="voice">{wave}</span>« euh dis-leur que j’arrive dans dix minutes, qu’ils commencent sans moi »</div>
<div class="tones">{windows}</div>{extras()}</section>"""


# MARK: - Correction en direct

def correction() -> str:
    line = " ".join(["Je vous confirme que la réunion", swap("et", "est", 0) + " bien", swap("maintenu", "maintenue", 0) + ".", swap("Sa", "Ça", 0) + " commence", swap("a", "à", 0), swap("9h", "9 h", 0) + ",",
                     "comme", swap("prevu", "prévu", 0) + "."])
    return f"""<section class="panel correction">{opening(1, "Tapez vite. Il relit derrière vous.", "Un accord oublié, un accent resté en route ? La faute se souligne. Vous appuyez sur Tab, c’est réglé, et vos mains n’ont pas quitté le clavier.", "Tout sur la correction")}
<div class="paper"><div class="to">{icon("mail", 44)}<span><b>Réunion de jeudi</b>à Claire</span><strong class="count"><span class="play before">6 fautes</span><span class="play after">0 faute</span></strong></div><p class="typing">{line}</p><span class="play tab">⇥ Tab</span></div>
{points([("C’est vous qui décidez", "Tant que vous n’appuyez pas, rien ne change. Vous continuez à taper, la proposition s’en va."),
         ("Votre style reste le vôtre", "Il corrige l’orthographe, les accords, les accents. Il ne réécrit pas vos phrases à votre place."),
         ("Il retient vos exceptions", "Un surnom, un mot inventé ? Dites-lui une fois de le laisser. Il ne le soulignera plus.")])}</section>"""


# MARK: - Réunions

def meetings() -> str:
    talk = [("Claire", "Et si on décalait d’une semaine ?", 0), ("Vous", "D’accord pour le 22.", 1), ("Karim", "J’écris aux testeurs demain.", 0)]
    bubbles = "".join(f'<div class="play talk {"me" if me else ""}" style="--t:{i}"><b>{who}</b>{text}</div>' for i, (who, text, me) in enumerate(talk))
    return f"""<section class="panel meetings">{opening(2, "Écoutez vraiment.<br>Les notes s’écrivent.", "Fini de taper pendant que les autres parlent. Quand vous raccrochez, tout est là : ce qui a été décidé, qui fait quoi, et pour quand.", "Tout sur les réunions")}
<div class="stage"><img class="screen" src="img/home-meeting-detail-large.png" width="1180" alt="Le compte rendu d’une réunion dans Souffle : les décisions, les tâches de chacun, les questions restées ouvertes."><div class="call">{bubbles}</div>
<div class="ask"><p class="play q">Qui prépare l’annonce ?</p><p class="play a">Claire, pour jeudi. C’est dit à la cinquième minute.</p></div></div>
{points([("Aucun robot invité", "Souffle écoute depuis votre Mac. Rien ne s’ajoute à la liste des participants."),
         ("Trois mots suffisent", "Notez l’essentiel, même en abrégé. Le compte rendu part de vos notes, et complète le reste."),
         ("Vous avez décroché ?", "Demandez « qu’est-ce que j’ai raté ? ». Il a suivi, il vous répond."),
         ("Chacun est prévenu", "Un message prêt à coller pour dire que vous prenez des notes.")])}</section>"""


PRODUCTS_CSS = styled("""
.promise{padding:60px 72px 110px;text-align:center}.promise h2{font-size:150px;line-height:.98}
.promise span{display:inline-block;animation:promise 6s infinite both;animation-delay:calc(var(--t)*2s - 6s)}
@keyframes promise{0%,36%,100%{color:$ink;transform:none;animation-timing-function:$out}6%,30%{color:#4E8A08;transform:translateY(-8px)}}
.panel{position:relative;margin:0 24px 24px;padding:80px 64px 84px;border-radius:56px}
.panel header{display:grid;grid-template-columns:1.62fr 1fr;gap:56px;align-items:end}
.name{display:inline-flex;align-items:center;gap:16px;font-size:24px;font-weight:650;letter-spacing:-.015em;margin-bottom:30px}
.panel h3{margin:0;font-size:86px;font-weight:800;line-height:.98;letter-spacing:-.036em;text-wrap:balance}
.say p{margin:0;font-size:22px;line-height:1.5;letter-spacing:-.012em;text-wrap:pretty}
.more{display:inline-block;margin-top:24px;font-size:19px;font-weight:650;border-bottom:2.5px solid currentColor;padding-bottom:3px}.more i{display:inline-block;font-style:normal;transition:transform .3s $out}.more:hover i{transform:translateX(7px)}
.points{list-style:none;margin:60px 0 0;padding:0;display:grid;grid-auto-flow:column;grid-auto-columns:minmax(0,1fr);gap:40px;font-size:18px;line-height:1.5;text-wrap:pretty}
.points b{display:block;$display;font-size:27px;font-weight:700;line-height:1.15;letter-spacing:-.022em;margin-bottom:10px}
kbd{margin:0 0 0 2px;display:inline-grid;place-items:center;min-width:44px;height:38px;border-radius:11px;font:650 18px Inter,sans-serif;background:$lime;color:$green;box-shadow:0 4px 0 #64AB0C;animation:press 9s infinite}
@keyframes press{0%,3%,30%,36%,63%,69%,96%,100%{transform:none;box-shadow:0 4px 0 #64AB0C}6%,27%,39%,60%,72%,93%{transform:translateY(4px);box-shadow:0 0 0 #64AB0C}}
.dictation{background:#F0FBDD}
.said{margin:64px auto 0;width:max-content;display:flex;align-items:center;gap:26px;background:$green;color:#fff;border-radius:999px;padding:16px 44px 16px 34px;font-size:24px;letter-spacing:-.012em}
.said .voice{display:flex;align-items:center;gap:5px;height:56px}.said .voice i{width:5px;border-radius:3px;background:$lime;animation:voice .9s ease-in-out infinite alternate}
.tones{display:grid;grid-template-columns:repeat(3,1fr);margin:10px -20px 0}
.tone{padding:34px 36px;border-radius:32px;min-height:224px;box-sizing:border-box;animation:tone 9s infinite both;animation-delay:calc(var(--t)*3s - 9s)}
.tone h4{margin:18px 0 8px;color:$grey}.tone p{margin:0;font-size:23px;line-height:1.42;letter-spacing:-.012em}
@keyframes tone{0%,36%,100%{background:rgba(255,255,255,0);transform:scale(.95);box-shadow:0 30px 60px -24px rgba(25,46,5,0);animation-timing-function:$out}6%,31%{background:#fff;transform:scale(1.03);box-shadow:0 30px 60px -24px rgba(25,46,5,.35)}}
.extras{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:36px;margin-top:72px}
.extras article>div{position:relative;height:190px;border-radius:30px;background:#fff;margin-bottom:24px;overflow:hidden}
.extras b{$display;font-size:27px;font-weight:700;letter-spacing:-.022em}.extras p{margin:8px 0 0;font-size:18px;line-height:1.5;text-wrap:pretty}
.extras em{font-style:normal;font-weight:600;font-size:17px;background:$green;color:#fff;border-radius:999px;padding:9px 17px}
.shorter{padding:34px 30px;box-sizing:border-box}.shorter i{display:block;height:13px;border-radius:7px;margin-bottom:11px;width:var(--w);background:$lime3;transform-origin:0 50%;animation:shorter 7s infinite both}
.shorter i:nth-child(n+3){--end:0}.shorter em{position:absolute;right:22px;bottom:20px;animation:order 7s infinite both}
@keyframes shorter{0%,8%{background:#DCE0D5;transform:none}14%,38%{background:$lime3;transform:none;animation-timing-function:$out}48%,92%{background:$ink;transform:scaleX(var(--end,.86))}100%{background:#DCE0D5;transform:none}}
@keyframes order{0%,16%{opacity:0;transform:translateY(20px) scale(.8);animation-timing-function:$out}22%,88%{opacity:1;transform:none}94%,100%{opacity:0}}
.own{display:flex;flex-wrap:wrap;gap:10px;align-content:center;padding:0 26px}.own span{$display;font-weight:650;font-size:25px;letter-spacing:-.02em;padding:9px 18px;border-radius:999px;background:$lime2;animation:pop 7s infinite both;animation-delay:calc(var(--t)*.35s - 6s)}
@keyframes pop{0%{opacity:0;transform:scale(.4) rotate(-14deg);animation-timing-function:cubic-bezier(.3,1.6,.5,1)}7%,86%{opacity:1;transform:none}92%,100%{opacity:0;transform:scale(.9)}}
.short{padding:30px;box-sizing:border-box}.short span{display:block;margin-top:20px;$display;font-weight:650;font-size:27px;line-height:1.2;letter-spacing:-.02em;animation:unroll 7s infinite both;animation-delay:-3s}
@keyframes unroll{0%,12%{clip-path:inset(0 0 100% 0);transform:translateY(-12px);animation-timing-function:$out}24%,92%{clip-path:inset(0 0 -10% 0);transform:none;opacity:1}98%,100%{clip-path:inset(0 0 -10% 0);opacity:0}}
.music{display:flex;align-items:flex-end;gap:7px;padding:0 30px 34px;box-sizing:border-box}.music i{flex:1;height:var(--h);border-radius:6px;background:$lime;transform-origin:50% 100%;animation:hush 7s infinite both;animation-delay:calc(var(--t)*-.02s)}
.music kbd{position:absolute;right:24px;top:22px;animation:hold 7s infinite}
@keyframes hush{0%,58%,74%,90%{transform:none}8%,66%,82%{transform:scaleY(.6)}4%,62%,78%,96%{transform:scaleY(1.12)}14%,52%{transform:scaleY(.06);background:#CFD6C4}56%{background:$lime}}
@keyframes hold{0%,10%,54%,100%{transform:none;box-shadow:0 4px 0 #64AB0C}14%,50%{transform:translateY(4px);box-shadow:0 0 0 #64AB0C}}
.correction{background:$green;color:#fff}.correction .points,.correction .say p{color:#DCEBC8}.correction .points b{color:#fff}
.paper{position:relative;margin-top:64px;border-radius:40px;padding:34px 52px 118px;background:#fff;color:$ink}
.to{display:flex;align-items:center;gap:16px;padding-bottom:26px;border-bottom:1.5px solid #E2E5DD;font-size:17px;color:$grey}.to b{display:block;font-size:19px;color:$ink}
.count{margin-left:auto;display:grid;$display;font-size:27px;letter-spacing:-.02em}.count span{grid-area:1/1;text-align:right;animation:before 10s infinite both}
.count .before{color:#D5382F;opacity:0}.count .after{color:#4E8A08;animation-name:after}
@keyframes before{0%,21%{opacity:1;transform:none}24%,97%{opacity:0;transform:translateY(-14px)}100%{opacity:1;transform:none}}
@keyframes after{0%,21%{opacity:0;transform:translateY(14px);animation-timing-function:$out}25%,95%{opacity:1;transform:none}98%,100%{opacity:0;transform:none}}
.typing{margin:34px 0 0;font-size:50px;line-height:1.45;letter-spacing:-.026em}
.typing .wrong{animation-name:wrong-typed;text-decoration:underline wavy #E4483F 3px;text-underline-offset:9px;color:inherit}
@keyframes wrong-typed{0%,20%{opacity:1;max-width:12em}21%,97%{opacity:0;max-width:0}97.1%,100%{opacity:1;max-width:12em}}
.tab{position:absolute;right:52px;bottom:42px;padding:17px 30px;border-radius:17px;font-weight:650;font-size:22px;background:$lime;color:$green;box-shadow:0 6px 0 #64AB0C;animation:tab 10s infinite}
@keyframes tab{0%,17%,30%,100%{transform:none;box-shadow:0 6px 0 #64AB0C}21%,24%{transform:translateY(6px);box-shadow:0 0 0 #64AB0C}}
.meetings{background:$lime2}.meetings .tile{background:#fff}
.stage{position:relative;height:737px;margin:72px 0 0}.screen{position:absolute;right:0;top:0;height:auto;border-radius:28px;box-shadow:0 50px 100px -36px rgba(25,46,5,.5)}
.call{position:absolute;left:-28px;top:150px;width:350px;display:flex;flex-direction:column;gap:14px}
.talk{align-self:flex-start;max-width:330px;box-sizing:border-box;padding:18px 24px;border-radius:28px 28px 28px 8px;background:#fff;font-size:21px;line-height:1.35;box-shadow:0 20px 44px -16px rgba(25,46,5,.4);transform-origin:0 100%;animation:talk 12s infinite both;animation-delay:calc(var(--t)*1.1s - 1s)}
.talk b{display:block;font-size:15px;color:$grey;font-weight:600}
.me{align-self:flex-end;border-radius:28px 28px 8px 28px;background:$green;color:#fff;transform-origin:100% 100%}.me b{color:$lime3}
@keyframes talk{0%{opacity:0;transform:translateY(26px) scale(.8);animation-timing-function:$out}6%,84%{opacity:1;transform:none}88%,100%{opacity:0}}
.ask{position:absolute;right:-28px;bottom:62px;width:430px;font-size:21px;line-height:1.4}.ask p{margin:0;padding:18px 26px;border-radius:28px;box-shadow:0 20px 44px -16px rgba(25,46,5,.4);animation:talk 12s infinite both}
.ask .q{background:$green;color:#fff;border-bottom-right-radius:8px;animation-delay:-7.4s}.ask .a{margin-top:14px;background:#fff;border-bottom-left-radius:8px;animation-delay:-6s}
""")

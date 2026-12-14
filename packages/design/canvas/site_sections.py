"""The middle of the home page: where it writes, how much faster it is, why it is French, and what each product does."""
from site_pieces import GREEN, LIME, LIME_300, icon, styled

APPS = ["mail", "slack", "notion", "whatsapp", "chrome", "notes", "vscode", "messages", "chatgpt", "calendar", "safari", "telegram", "reminders", "freeform", "textedit"]


# MARK: - Partout où il y a un curseur

def apps() -> str:
    row = "".join(f"<span>{icon(name, 84)}</span>" for name in APPS)
    return f"""<section class="apps"><h2>Partout où votre curseur clignote.</h2>
<div class="rail"><div class="play track">{row}{row}</div></div></section>"""


# MARK: - La course : le même message, tapé puis dicté

MESSAGE = ["Bonjour à tous, merci pour la réunion de ce matin.", "On garde la date du 12, Karim prépare la liste", "des invités et je m’occupe de la salle. Si quelqu’un",
           "a une idée pour le traiteur, répondez ici avant", "mercredi. Bonne journée et à demain !"]
TYPED, SPOKEN, LOOP = 68, 18, 14  # 45 mots à 40 puis 150 mots par minute, joués en accéléré


def race() -> str:
    letters, speed, css = sum(map(len, MESSAGE)), 78 / TYPED, ""
    lanes = {"typed": TYPED * speed, "spoken": SPOKEN * speed}
    for lane, length in lanes.items():
        done = 0
        for i, line in enumerate(MESSAGE):
            start, done = 4 + done / letters * length, done + len(line)
            end = 4 + done / letters * length
            css += (f".{lane} p:nth-child({i + 1}){{animation:{lane}{i} {LOOP}s linear infinite both}}"
                    f"@keyframes {lane}{i}{{0%,{start:.2f}%{{clip-path:inset(-5% 100% -5% 0)}}{end:.2f}%,94%{{clip-path:inset(-5% -2% -5% 0);opacity:1}}98%,100%{{clip-path:inset(-5% -2% -5% 0);opacity:0}}}}")
        css += f"@keyframes clock-{lane}{{0%,4%{{--s:0}}{4 + length:.2f}%,100%{{--s:{TYPED if lane == 'typed' else SPOKEN}}}}}.{lane}+footer .clock{{animation:clock-{lane} {LOOP}s linear infinite both}}"
    keys = "".join(f'<i class="play" style="animation-delay:-{(i * 29) % 70 / 100:.2f}s"></i>' for i in range(24))
    wave = "".join(f'<i class="play" style="height:{14 + (i * 23) % 44}px;animation-delay:-{(i * 37) % 90 / 100:.2f}s"></i>' for i in range(28))
    text = "".join(f'<p class="play">{line}</p>' for line in MESSAGE)
    return f"""<section class="race"><h2>Le même message.<br>50 secondes de moins.</h2>
<div class="lanes"><article><div class="typed">{text}</div><footer><span class="keys">{keys}</span><b class="play clock"></b><span>au clavier</span></footer></article>
<article class="fast"><div class="spoken">{text}</div><footer><span class="voice">{wave}</span><b class="play clock"></b><span>avec Souffle</span></footer></article></div>
<small>45 mots, à 40 mots par minute au clavier et 150 à voix haute. Animation accélérée.</small><style>{css}</style></section>"""


# MARK: - Le français : la phrase se corrige sous les yeux

def swap(wrong: str, right: str, order: int) -> str:
    """One piece of text that turns from wrong to right, in its place."""
    return f'<span class="swap" style="--o:{order}"><span class="play wrong" aria-hidden="true">{wrong}</span><span class="play right">{right}</span></span>'


def sailor(height: int) -> str:
    stripes = "".join(f'<rect x="-40" y="{y}" width="80" height="6" fill="#23407C"/>' for y in (98, 110, 122, 134))
    return (f'<svg viewBox="-60 -20 120 180" height="{height}" style="overflow:visible;display:block" aria-hidden="true"><defs><clipPath id="body"><rect x="-32" y="0" width="64" height="150" rx="32"/></clipPath></defs>'
            f'<g class="play nod"><rect x="-32" y="0" width="64" height="150" rx="32" fill="#fff"/><g clip-path="url(#body)"><rect x="-40" y="90" width="80" height="62" fill="#fff"/>{stripes}<rect x="-40" y="82" width="80" height="11" fill="#E4483F"/></g>'
            f'<path d="M14 90l17 15-21 2z" fill="#E4483F" stroke="#E4483F" stroke-width="4" stroke-linejoin="round"/>'
            f'<g class="play blink"><ellipse cx="-12" cy="44" rx="6.5" ry="9" fill="#141414"/><ellipse cx="12" cy="44" rx="6.5" ry="9" fill="#141414"/><circle cx="-10" cy="40" r="2.3" fill="#fff"/><circle cx="14" cy="40" r="2.3" fill="#fff"/></g>'
            f'<path d="M-7 63q7 6 14 0" fill="none" stroke="#141414" stroke-width="4" stroke-linecap="round"/></g></svg>')


def french() -> str:
    sentence = " ".join([swap("euh ", "", 0) + swap("tu", "Tu", 1) + " peux dire", swap("a", "à", 2), swap("Elodie", "Élodie", 3), swap("\"a", "« à", 4) + " demain",
                         swap("a", "à", 5), swap("14h\"?", "14 h » ?", 6) + "<br>" + swap("ca", "Ça", 8) + " fait", swap("1500 euros pour les deux", "1 500 € pour les deux", 9) + swap("", ".", 10)])
    facts = [("« »", "Les vrais guillemets, et les espaces là où l’imprimeur les mettrait."), ("É", "Les accents, même sur les majuscules."),
             ("Maëlle", "Les prénoms et les mots de votre métier, appris une fois pour toutes."), ("euh", "Les hésitations disparaissent. « Mardi, non, jeudi » devient jeudi.")]
    rows = "".join(f'<li><b{" class=struck" if mark == "euh" else ""}>{mark}</b><span>{text}</span></li>' for mark, text in facts)
    return f"""<section class="french"><div class="french-top"><h2>Conçu en France.<br>Pensé en français.</h2>{sailor(420)}</div>
<p class="sentence">{sentence}</p><ul>{rows}</ul></section>"""


# MARK: - Les trois produits

def dictation() -> str:
    tones = [("mail", "Mail", "soigné", "Bonjour Claire,<br>j’arrive dans dix minutes. Vous pouvez commencer sans moi."), ("slack", "Slack", "naturel", "J’arrive dans 10 min, vous pouvez commencer sans moi"),
             ("whatsapp", "WhatsApp", "décontracté", "j’arrive dans 10 min commencez sans moi")]
    windows = "".join(f'<article class="play tone" style="--t:{i}">{icon(app, 72)}<h4>{label}, {tone}</h4><p>{text}</p></article>' for i, (app, label, tone, text) in enumerate(tones))
    return f"""<section class="product-a"><div class="words"><h3>Dictée</h3><p>Maintenez <kbd class="play">fn</kbd>, parlez, relâchez. Souffle regarde où vous écrivez, et prend le bon ton.</p></div>
<div class="tones">{windows}</div></section>"""


def correction() -> str:
    line = " ".join(["Je vous confirme que la réunion", swap("et", "est", 0) + " bien", swap("maintenu", "maintenue", 0) + ".", swap("Sa", "Ça", 0) + " commence", swap("a", "à", 0), swap("9h", "9 h", 0) + ",",
                     "comme", swap("prevu", "prévu", 0) + "."])
    return f"""<section class="product-b"><div class="paper"><p class="typing">{line}</p><span class="play tab">⇥ Tab</span></div>
<div class="words"><h3>Correction en direct</h3><p>Vous préférez taper ? Souffle relit derrière vous. Une touche, et la phrase est juste.</p></div></section>"""


def meetings() -> str:
    talk = [("Nadia", "On lance le 12, c’est bon pour tout le monde ?", 0), ("Vous", "Oui. Je m’occupe de la salle.", 1), ("Karim", "Je t’envoie la liste des invités demain.", 0)]
    bubbles = "".join(f'<div class="play talk {"me" if me else ""}" style="--t:{i}"><b>{who}</b>{text}</div>' for i, (who, text, me) in enumerate(talk))
    tasks = "".join(f'<li class="play" style="--t:{i}"><svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="{GREEN}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="6"/></svg>{text}</li>'
                    for i, text in enumerate(("Réserver la salle <i>vous</i>", "Envoyer la liste des invités <i>Karim, demain</i>")))
    return f"""<section class="product-c"><div class="words"><h3>Réunions</h3><p>Aucun robot n’entre dans l’appel. Souffle écoute depuis votre Mac, et le compte rendu est prêt quand vous raccrochez.</p></div>
<div class="call">{bubbles}</div><div class="report"><h4>Lancement</h4><p class="play decided">Date retenue : le 12.</p><ul>{tasks}</ul></div></section>"""


SECTIONS_CSS = styled("""
@property --s{syntax:"<integer>";inherits:false;initial-value:0}
h2{margin:0;$display;font-weight:800;font-size:88px;line-height:1;letter-spacing:-.034em;text-wrap:balance}
h3{margin:0 0 18px;$display;font-weight:750;font-size:60px;line-height:1.02;letter-spacing:-.03em}
h4{margin:0;font-size:17px;font-weight:600}
.apps{padding:72px 0 120px;text-align:center}.apps h2{font-size:56px}
.rail{margin-top:44px;overflow:hidden;padding:14px 0}
.track{display:flex;width:max-content;animation:track 48s linear infinite}
.track span{padding:0 26px}.track img{transition:transform .35s $out}.track img:hover{transform:translateY(-10px) scale(1.1)}
@keyframes track{to{transform:translateX(-50%)}}
.race{padding:0 72px 140px}
.lanes{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:24px;margin:56px 0 20px}
.lanes article{border-radius:36px;background:#F4F5F1;padding:44px 44px 36px}
.lanes .fast{background:$lime2}
.lanes p{margin:0;font-size:23px;line-height:1.62;letter-spacing:-.012em;white-space:nowrap}
.lanes footer{display:grid;grid-template-columns:1fr auto;align-items:end;margin-top:40px;font-size:18px}
.lanes footer span:last-child{grid-column:2;text-align:right}
.clock{white-space:nowrap;$display;font-weight:800;font-size:92px;line-height:.9;letter-spacing:-.03em;font-variant-numeric:tabular-nums;counter-reset:s var(--s)}
.typed+footer .clock{--s:68}.spoken+footer .clock{--s:18}
.clock:after{content:counter(s) " s"}
.keys{grid-row:1/3;display:grid;grid-template-columns:repeat(8,28px);gap:6px}
.keys i{height:28px;border-radius:8px;background:#fff;box-shadow:0 2px 0 #D5D8CF;animation:tap .7s infinite}
@keyframes tap{0%,78%,100%{transform:none;background:#fff}86%{transform:translateY(2px);background:#D5D8CF}}
.voice{grid-row:1/3;display:flex;align-items:center;gap:6px;height:96px}
.voice i{width:6px;border-radius:3px;background:$green;animation:voice .9s ease-in-out infinite alternate}
@keyframes voice{to{transform:scaleY(.25)}}
.race small{font-size:15px;color:$grey}
.french{background:$lime;padding:112px 72px 104px}
.french-top{display:flex;justify-content:space-between;align-items:flex-end;height:300px}.french-top h2{font-size:112px;align-self:flex-start}
.french-top svg{margin:0 40px -54px 0}
.nod{transform-box:fill-box;transform-origin:50% 100%;animation:nod 5s ease-in-out infinite}
@keyframes nod{0%,100%{transform:rotate(-5deg)}50%{transform:rotate(6deg) scale(1.02,.98)}}
.sentence{position:relative;margin:0;background:#fff;border-radius:40px;padding:52px 56px 56px;$display;font-weight:600;font-size:62px;line-height:1.32;letter-spacing:-.028em;white-space:nowrap}
.swap{display:inline-flex;align-items:baseline;white-space:pre}.swap>span{display:block;overflow:clip;overflow-clip-margin:.3em}
.wrong{color:#D5382F;opacity:0;max-width:0;animation:wrong 10s infinite both;animation-delay:calc(var(--o)*.28s)}
.right{animation:right 10s infinite both;animation-delay:calc(var(--o)*.28s)}
@keyframes wrong{0%,20%{opacity:1;max-width:12em;transform:none;animation-timing-function:cubic-bezier(0,.9,.1,1)}23%,97%{opacity:0;max-width:0;transform:translateY(-.4em)}97.1%{max-width:12em}100%{opacity:1;max-width:12em;transform:none}}
@keyframes right{0%,20%{opacity:0;max-width:0;transform:translateY(.4em);animation-timing-function:cubic-bezier(.9,0,1,.1)}23%{opacity:1;max-width:12em;transform:none;background:$lime2;animation-timing-function:ease}44%,94%{opacity:1;max-width:12em;transform:none;background:transparent}96.9%{opacity:0;max-width:12em}97%,100%{opacity:0;max-width:0}}
.right{border-radius:.16em}
.french ul{list-style:none;margin:56px 0 0;padding:0;display:grid;grid-template-columns:1fr .8fr 1.25fr 1.2fr;gap:44px}
.french li b{display:block;$display;font-weight:800;font-size:68px;line-height:1.1;letter-spacing:-.03em}
.french li span{display:block;margin-top:10px;font-size:18px;line-height:1.45;max-width:280px}
.struck{text-decoration:line-through;text-decoration-thickness:7px;text-decoration-color:$green}
.words p{margin:0;font-size:23px;line-height:1.5;letter-spacing:-.012em;max-width:500px;color:#33362F}
kbd{margin:0 3px;display:inline-grid;place-items:center;min-width:44px;height:40px;border-radius:11px;font:650 18px Inter,sans-serif;background:$lime;color:$green;box-shadow:0 4px 0 #64AB0C;animation:press 9s infinite}
@keyframes press{0%,3%,30%,36%,63%,69%,96%,100%{transform:none;box-shadow:0 4px 0 #64AB0C}6%,27%,39%,60%,72%,93%{transform:translateY(4px);box-shadow:0 0 0 #64AB0C}}
.product-a{padding:150px 72px 60px}.product-a .words{display:grid;grid-template-columns:1fr 1fr;align-items:end}.product-a h3{font-size:88px;margin:0}
.tones{display:grid;grid-template-columns:repeat(3,1fr);margin-top:60px;background:#F6FEE7;border-radius:44px;padding:56px 30px}
.tone{padding:36px 34px;border-radius:32px;min-height:236px;box-sizing:border-box;animation:tone 9s infinite both;animation-delay:calc(var(--t)*3s - 9s)}
.tone h4{margin:20px 0 10px;color:$grey}.tone p{margin:0;font-size:23px;line-height:1.42;letter-spacing:-.012em}
@keyframes tone{0%,36%,100%{background:rgba(255,255,255,0);transform:scale(.95);opacity:.72;box-shadow:0 30px 60px -24px rgba(25,46,5,0);animation-timing-function:$out}6%,31%{background:#fff;transform:scale(1.05);opacity:1;box-shadow:0 30px 60px -24px rgba(25,46,5,.35)}}
.product-b{padding:110px 72px;display:grid;grid-template-columns:1.5fr 1fr;gap:72px;align-items:center}
.paper{position:relative;border-radius:40px;padding:60px 56px 120px;background:#fff;box-shadow:0 40px 90px -30px rgba(25,46,5,.3),0 2px 6px rgba(25,46,5,.08)}
.typing{margin:0;font-size:38px;line-height:1.55;letter-spacing:-.02em}
.typing .wrong{animation-name:wrong-typed;text-decoration:underline wavy #E4483F 3px;text-underline-offset:7px;color:inherit}
@keyframes wrong-typed{0%,20%{opacity:1;max-width:12em}21%,97%{opacity:0;max-width:0}97.1%,100%{opacity:1;max-width:12em}}
.tab{position:absolute;right:48px;bottom:40px;padding:16px 26px;border-radius:16px;font-weight:650;font-size:20px;background:$lime;color:$green;box-shadow:0 6px 0 #64AB0C;animation:tab 10s infinite}
@keyframes tab{0%,17%,30%,100%{transform:none;box-shadow:0 6px 0 #64AB0C}21%,24%{transform:translateY(6px);box-shadow:0 0 0 #64AB0C}}
.product-c{position:relative;margin:60px 72px 150px;padding:72px 64px;border-radius:48px;background:$lime2;display:grid;grid-template-columns:1fr 1.02fr;column-gap:64px;row-gap:44px}
.call{display:flex;flex-direction:column;gap:14px}
.talk{align-self:flex-start;max-width:420px;padding:18px 24px;border-radius:26px 26px 26px 8px;background:#fff;font-size:20px;line-height:1.4;transform-origin:0 100%;animation:talk 12s infinite both;animation-delay:calc(var(--t)*1.1s)}
.talk b{display:block;font-size:15px;color:$grey;font-weight:600}
.me{align-self:flex-end;border-radius:26px 26px 8px 26px;background:$green;color:#fff;transform-origin:100% 100%}.me b{color:$lime3}
@keyframes talk{0%{opacity:0;transform:translateY(26px) scale(.8);animation-timing-function:$out}6%,84%{opacity:1;transform:none}88%,100%{opacity:0}}
.report{grid-column:2;grid-row:1/3;background:#fff;border-radius:32px;padding:44px 44px 48px;align-self:center;box-shadow:0 34px 70px -30px rgba(25,46,5,.4);transform:rotate(1.4deg)}
.report h4{$display;font-size:46px;font-weight:750;letter-spacing:-.03em;line-height:1.1}
.decided{margin:16px 0 28px;font-size:22px}.report ul{list-style:none;margin:0;padding:0}
.report li{display:flex;gap:14px;align-items:center;padding:14px 0;font-size:21px}.report i{font-style:normal;color:$grey;margin-left:8px}
.decided,.report li{animation:write 12s infinite both;animation-delay:calc(4.4s + var(--t,-1)*.7s)}
@keyframes write{0%{clip-path:inset(0 100% 0 0);animation-timing-function:$out}9%,58%{clip-path:inset(0 -2% 0 0);opacity:1}62%,100%{clip-path:inset(0 -2% 0 0);opacity:0}}
""")

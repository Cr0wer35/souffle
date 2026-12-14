"""Under the opening: where Souffle writes, how much faster it is, and why it is French."""
from site_pieces import icon, mascot, styled

APPS = ["mail", "slack", "notion", "whatsapp", "chrome", "notes", "vscode", "messages", "chatgpt", "calendar", "safari", "telegram", "reminders", "freeform", "textedit"]


# MARK: - Partout où il y a un curseur

def apps() -> str:
    row = "".join(f"<span>{icon(name, 84)}</span>" for name in APPS)
    return f"""<section class="apps"><h2>Partout où votre curseur clignote.</h2>
<div class="rail"><div class="play track">{row}{row}</div></div></section>"""


# MARK: - La course : le même message, tapé puis dicté

MESSAGE = ["Bonjour à tous, merci pour la réunion de ce matin.", "On garde la date du 12, Karim prépare la liste", "des invités et je m’occupe de la salle. Si quelqu’un",
           "a une idée pour le traiteur, répondez ici avant", "mercredi. Bonne journée et à demain !"]
PHONE_MESSAGE = ["Bonjour à tous, merci pour", "la réunion de ce matin. On garde", "la date du 12, Karim prépare", "la liste des invités et je", "m’occupe de la salle. Si", "quelqu’un a une idée pour", "le traiteur, répondez ici avant", "mercredi. Bonne journée", "et à demain !"]
SIZES = {"wide": MESSAGE, "phone": PHONE_MESSAGE}
# 45 mots : 40 par minute au clavier ; 14 s à voix haute, mesurées sur quatre voix françaises (13,6 à 16,3 s).
TYPED, SPOKEN, LOOP = 68, 14, 14


def race() -> str:
    speed, css = 78 / TYPED, ""
    lanes = {"typed": TYPED * speed, "spoken": SPOKEN * speed}
    for lane, length in lanes.items():
        for size, lines in SIZES.items():
            done, letters = 0, sum(map(len, lines))
            for i, line in enumerate(lines):
                start, done = 4 + done / letters * length, done + len(line)
                end = 4 + done / letters * length
                css += (f".{lane} .{size} p:nth-child({i + 1}){{animation:{lane}-{size}{i} {LOOP}s linear infinite both}}"
                        f"@keyframes {lane}-{size}{i}{{0%,{start:.2f}%{{clip-path:inset(-5% 100% -5% 0)}}{end:.2f}%,94%{{clip-path:inset(-5% -2% -5% 0);opacity:1}}98%,100%{{clip-path:inset(-5% -2% -5% 0);opacity:0}}}}")
        css += f"@keyframes clock-{lane}{{0%,4%{{--s:0}}{4 + length:.2f}%,100%{{--s:{TYPED if lane == 'typed' else SPOKEN}}}}}.{lane}+footer .clock{{animation:clock-{lane} {LOOP}s linear infinite both}}"
    keys = "".join(f'<i class="play" style="animation-delay:-{(i * 29) % 70 / 100:.2f}s">{letter}</i>' for i, letter in enumerate("AZERTYUIQSDFGHJKWXCVBN,;"))
    wave = "".join(f'<i class="play" style="height:{14 + (i * 23) % 44}px;animation-delay:-{(i * 37) % 90 / 100:.2f}s"></i>' for i in range(20))
    text = "".join(f'<div class="{size}">' + "".join(f'<p class="play">{line}</p>' for line in lines) + "</div>" for size, lines in SIZES.items())
    return f"""<section class="race"><h2>Le même message.<br>Presque une minute de moins.</h2>
<div class="lanes"><article><h3>Au clavier,<br>vous tapez.</h3><div class="typed">{text}</div><footer><span class="keys" aria-hidden="true">{keys}</span><b class="play clock"></b></footer></article>
<article class="fast"><span class="speaker">{mascot(118, mouth="blow", feet=False)}</span><h3>Avec Souffle,<br>vous parlez.</h3><div class="spoken">{text}</div><footer><span class="voice" aria-hidden="true"><kbd>fn</kbd>{wave}</span><b class="play clock"></b></footer></article></div>
<p class="year-won">Dix messages par jour, et c’est <b>33 heures</b> de gagnées sur une année. Presque une semaine de travail.</p><small>Message de 45 mots, tapé à 40 mots par minute ou lu à voix haute. 220 jours par an. Animation accélérée.</small><style>{css}</style></section>"""


# MARK: - Le français : la phrase se corrige sous les yeux

def swap(wrong: str, right: str, order: int) -> str:
    """One piece of text that turns from wrong to right, in its place."""
    return f'<span class="swap" style="--o:{order}"><span class="play wrong" aria-hidden="true">{wrong}</span><span class="play right">{right}</span></span>'


def sailor(height: int) -> str:
    stripes = "".join(f'<rect x="-40" y="{y}" width="80" height="6" fill="#23407C"/>' for y in (98, 110, 122, 134))
    return (f'<svg viewBox="-60 -20 120 180" height="{height}" style="overflow:visible;display:block" aria-hidden="true"><defs><clipPath id="body"><rect x="-32" y="0" width="64" height="150" rx="32"/></clipPath></defs>'
            f'<g class="play nod"><rect x="-32" y="0" width="64" height="150" rx="32" fill="#fff"/><g clip-path="url(#body)"><rect x="-40" y="90" width="80" height="62" fill="#fff"/>{stripes}<path d="M-40 84q40 12 80 0" fill="none" stroke="#E4483F" stroke-width="12"/></g>'
            f'<g class="play blink"><ellipse cx="-12" cy="44" rx="6.5" ry="9" fill="#141414"/><ellipse cx="12" cy="44" rx="6.5" ry="9" fill="#141414"/><circle cx="-10" cy="40" r="2.3" fill="#fff"/><circle cx="14" cy="40" r="2.3" fill="#fff"/></g>'
            f'<path d="M-7 63q7 6 14 0" fill="none" stroke="#141414" stroke-width="4" stroke-linecap="round"/></g></svg>')


def french() -> str:
    sentence = " ".join([swap("euh ", "", 0) + swap("tu", "Tu", 1) + " peux dire", swap("a", "à", 2), swap("Elodie", "Élodie", 3), swap("\"a", "« à", 4) + " demain",
                         swap("a", "à", 5), swap("14h\"?", "14 h » ?", 6) + "<br>" + swap("ca", "Ça", 8) + " fait", swap("1500 euros", "1 500 €", 9) + " pour les deux" + swap("", ".", 10)])
    facts = [("« »", "Les vrais guillemets, et les espaces là où l’imprimeur les mettrait."), ("É", "Les accents, même sur les majuscules."),
             ("Maëlle", "Les prénoms et les mots de votre métier, appris une fois pour toutes."), ("euh", "Les hésitations disparaissent. « Mardi, non, jeudi » devient jeudi.")]
    rows = "".join(f'<li><b{" class=struck" if mark == "euh" else ""}>{mark}</b><span>{text}</span></li>' for mark, text in facts)
    return f"""<section class="french"><div class="french-top"><h2>Conçu en France.<br>Pensé en français.</h2>{sailor(420)}</div>
<p class="sentence">{sentence}</p><ul>{rows}</ul></section>"""


SECTIONS_CSS = styled("""
@property --s{syntax:"<integer>";inherits:false;initial-value:0}
h2{margin:0;$display;font-weight:800;font-size:88px;line-height:1;letter-spacing:-.034em;text-wrap:balance}
h3{margin:0 0 18px;$display;font-weight:750;font-size:60px;line-height:1.02;letter-spacing:-.03em}
h4{margin:0;font-size:17px;font-weight:600}
.apps{padding:72px 0 120px;text-align:center}.apps h2{font-size:56px}
.rail{margin:44px calc(50% - 50vw) 0;overflow:hidden;padding:14px 0}
.track{display:flex;width:max-content;animation:track 48s linear infinite}
.track span{padding:0 26px}.track img{transition:transform .35s $out}.track img:hover{transform:translateY(-10px) scale(1.1)}
@keyframes track{to{transform:translateX(-50%)}}
.race{padding:0 72px 140px}
.lanes{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:24px;margin:56px 0 20px}
.lanes article{position:relative;border-radius:36px;background:#F4F5F1;padding:40px 44px 44px}
.lanes h3{$display;font-weight:700;font-size:40px;line-height:1.08;letter-spacing:-.03em;margin:0 0 30px}.speaker{position:absolute;right:56px;top:34px}
.lanes .fast{background:$lime2}
.lanes p{margin:0;font-size:23px;line-height:1.62;letter-spacing:-.012em;white-space:nowrap}
.lanes footer{display:flex;justify-content:space-between;align-items:center;margin-top:40px}
.clock{white-space:nowrap;$display;font-weight:800;font-size:92px;line-height:.9;letter-spacing:-.03em;font-variant-numeric:tabular-nums;counter-reset:s var(--s)}
.typed+footer .clock{--s:68}.spoken+footer .clock{--s:14}
.clock:after{content:counter(s) " s"}
.keys{display:grid;grid-template-columns:repeat(8,28px);gap:6px}
.keys i{display:grid;place-items:center;font:600 12px Inter,sans-serif;color:$grey;height:28px;border-radius:8px;background:#fff;box-shadow:0 2px 0 #D5D8CF;animation:tap .7s infinite}
@keyframes tap{0%,78%,100%{transform:none;background:#fff}86%{transform:translateY(2px);background:#D5D8CF}}
.voice kbd{display:grid;place-items:center;width:58px;height:52px;margin-right:12px;border-radius:14px;margin-left:0;background:#fff;font:700 19px Inter,sans-serif}
.voice{display:flex;align-items:center;gap:6px;height:96px}
.voice i{width:6px;border-radius:3px;background:$green;animation:voice .9s ease-in-out infinite alternate}
@keyframes voice{to{transform:scaleY(.25)}}
.year-won{margin:44px 0 18px;$display;font-weight:650;font-size:40px;line-height:1.2;letter-spacing:-.026em;max-width:1080px;text-wrap:balance}.year-won b{background:$lime;border-radius:.2em;padding:0 .16em}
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
""")

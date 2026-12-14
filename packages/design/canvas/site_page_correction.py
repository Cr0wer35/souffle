"""The page of live correction: the peace of mind of someone who no longer fears the mistake."""
from boards import Board
from site_demo import moves
from site_page import product_page, said, top
from site_pieces import LIME, icon, styled
from site_sections import swap

TURN = 12


def mend(wrong: str, right: str) -> str:
    return f'<span class="mend"><span class="play bad" aria-hidden="true">{wrong}</span><span class="play good">{right}</span></span>'


def typed() -> str:
    """Someone types, the mistakes get underlined, the real card of the app offers the fix, one key and it is done."""
    shut, there, come = mend("fermes", "ferme"), mend("la", "là"), mend("passé", "passer")
    sizes = {"wide": [("Bonjour, j’ai bien reçu les clés, merci !", 1.3), (f"Par contre, la porte de la cave ne {shut} plus.", 1.6), (f"Je suis {there} tous les soirs si vous voulez {come}.", 1.7)],
             "phone": [("Bonjour, j’ai bien reçu", .8), ("les clés, merci ! Par contre,", 1), (f"la porte de la cave ne {shut}", 1), (f"plus. Je suis {there} tous les soirs", 1), (f"si vous voulez {come}.", .8)]}
    css = ""
    for size, lines in sizes.items():
        at = .3
        for i, (_line, length) in enumerate(lines):
            css += moves(f"{size}{i}", TURN, [(0, "clip-path:inset(-10% 100% -20% 0);opacity:1"), (at, "clip-path:inset(-10% 100% -20% 0);opacity:1"), (at + length, "clip-path:inset(-10% -2% -20% 0);opacity:1"), (11.4, "clip-path:inset(-10% -2% -20% 0);opacity:1"), (11.8, "clip-path:inset(-10% -2% -20% 0);opacity:0"), (TURN, "clip-path:inset(-10% 100% -20% 0);opacity:0")])
            at += length
    css += (moves("bad", TURN, [(0, "opacity:1;max-width:5em;text-decoration-color:transparent"), (5.2, "opacity:1;max-width:5em;text-decoration-color:transparent"), (5.5, "opacity:1;max-width:5em;text-decoration-color:#E4483F"), (7.9, "opacity:1;max-width:5em;text-decoration-color:#E4483F"), (7.95, "opacity:0;max-width:0"), (11.9, "opacity:0;max-width:0"), (TURN, "opacity:1;max-width:5em;text-decoration-color:transparent")])
            + moves("good", TURN, [(0, "opacity:0;max-width:0;background:#D6FA9C"), (7.9, "opacity:0;max-width:0;background:#D6FA9C"), (7.95, "opacity:1;max-width:5em;background:#B9F363"), (9.6, "opacity:1;max-width:5em;background:transparent"), (11.9, "opacity:1;max-width:5em;background:transparent"), (TURN, "opacity:0;max-width:0;background:transparent")])
            + moves("offer", TURN, [(0, "opacity:0;transform:translateY(16px) scale(.95)"), (5.6, "opacity:0;transform:translateY(16px) scale(.95);animation-timing-function:cubic-bezier(.16,1,.3,1)"), (6.1, "opacity:1;transform:none"), (8.1, "opacity:1;transform:none"), (8.4, "opacity:0;transform:translateY(-8px)"), (TURN, "opacity:0;transform:none")])
            + moves("accept", TURN, [(0, "transform:none;box-shadow:0 5px 0 #64AB0C"), (7.6, "transform:none;box-shadow:0 5px 0 #64AB0C"), (7.8, "transform:translateY(5px);box-shadow:0 0 0 #64AB0C"), (8.1, "transform:none;box-shadow:0 5px 0 #64AB0C"), (TURN, "transform:none;box-shadow:0 5px 0 #64AB0C")]))
    text = "".join(f'<div class="typed-in {size}">' + "".join(f'<p class="play" style="animation:{size}{i} {TURN}s linear infinite both">{line}</p>' for i, (line, _length) in enumerate(lines)) + "</div>" for size, lines in sizes.items())
    return f"""<div class="letter" role="img" aria-label="Un mail tapé trop vite. Les fautes se soulignent, une touche, elles disparaissent."><div class="to">{icon("mail", 44)}<span><b>Porte de la cave</b>au propriétaire</span></div>{text}
<div class="play offer"><span>ne <s>fermes</s> <u>ferme</u> plus</span><span>je suis <s>la</s> <u>là</u></span><span>si vous voulez <s>passé</s> <u>passer</u></span><b class="play">⇥ Tab</b></div><style>{css}</style></div>"""


TRAPS = [("sa va", "ça va"), ("j’ai manger", "j’ai mangé"), ("si j’aurais su", "si j’avais su"), ("ils on dit", "ils ont dit"), ("comme même", "quand même"), ("je vous direz", "je vous dirai")]


def traps() -> str:
    rows = "".join(f'<li>{swap(wrong, right, i * 2)}</li>' for i, (wrong, right) in enumerate(TRAPS))
    return f"""<section class="sec traps">{said("Tout le monde les fait.", "Le français est plein de pièges, et l’école est loin. Vous n’avez plus à vous méfier : il les guette à votre place.")}<ul>{rows}</ul></section>"""


def yourself() -> str:
    return f"""<section class="sec panel yourself">{said("On vous reconnaît toujours.", "Il ne vous fait pas parler comme un notaire. Les fautes s’en vont, vos mots restent, même ceux du dictionnaire des copains.")}
<div class="chat">{icon("whatsapp", 72)}<p><mark>Grave content</mark> de te voir samedi, {swap("sa", "ça", 0)} fait une éternité ! <mark>Ramène</mark> ta guitare, on va {swap("rigolé", "rigoler", 0)}.</p></div></section>"""


def last_word() -> str:
    choices = [('<kbd class="play">⇥ Tab</kbd>', "Oui", "Une touche, c’est corrigé. Vos mains n’ont pas bougé du clavier."),
               ('<span class="keeps"><i class="play"></i><i class="play"></i><i class="play"></i></span>', "Non merci", "Continuez à taper. La proposition s’efface toute seule, sans un mot."),
               ('<span class="never"><u class="play">Titou</u></span>', "Plus jamais celui-là", "Un surnom, un mot à vous ? Dites-le-lui une fois, il n’y touchera plus.")]
    return f"""<section class="sec">{said("Vous avez le dernier mot.", "Il propose, vous disposez. Rien ne change dans votre texte sans que vous l’ayez voulu.")}<div class="choices">{"".join(f"<article><div>{show}</div><h3>{title}</h3><p>{text}</p></article>" for show, title, text in choices)}</div></section>"""


def where() -> str:
    places = [("mail", "Mail", "le client, l’école, la banque", 1), ("notion", "Notion", "le rapport que tout le monde lira", 1), ("slack", "Slack", "l’équipe", 1), ("whatsapp", "WhatsApp", "la famille s’en remettra", 0)]
    rows = "".join(f'<li>{icon(app, 64)}<b>{name}</b><span>{who}</span><i class="switch {"on" if on else ""}" role="img" aria-label="{"allumé" if on else "éteint"}"></i></li>' for app, name, who, on in places)
    return f"""<section class="sec where"><div><h2>Impeccable où ça compte.</h2><p>Tranquille ailleurs. Vous l’allumez pour vos mails, vous l’éteignez avec vos amis, et vous n’y pensez plus.</p></div><ul>{rows}</ul></section>"""


def correction_page() -> Board:
    opening = top("Une faute ?<br>Quelle faute ?", "Il relit pendant que vous tapez. Une touche, et elle n’a jamais existé. Personne ne l’aura vue, sauf vous.", typed(), "night")
    return product_page("Site-Correction.dc.html", "La correction en direct", [opening, traps(), yourself(), last_word(), where()], "Envoyez, respirez.", CSS, height=5479)


CSS = styled(f"""
.night:before{{content:"";position:absolute;left:24px;right:24px;top:96px;bottom:0;border-radius:56px;background:$green}}
.night .lead{{position:relative;color:#fff;display:grid;grid-template-columns:1.5fr 1fr;gap:56px;align-items:end;padding:84px 88px 64px}}.night .lead p{{color:#DCEBC8}}.night h1{{font-size:128px;white-space:nowrap}}
.night .downloads{{flex-direction:column;align-items:flex-start}}.night .get{{background:$lime;color:$green}}.night .get.later{{background:transparent;color:#fff;box-shadow:inset 0 0 0 2px #fff}}
.letter{{position:relative;margin:0 88px;padding:34px 56px 250px;border-radius:40px 40px 0 0;background:#fff}}.letter .typed-in p{{margin:0;font-size:46px;line-height:1.56;letter-spacing:-.026em;white-space:nowrap}}.letter .to{{margin-bottom:28px}}
.mend{{display:inline-flex;align-items:baseline;white-space:pre}}.mend>span{{display:block;overflow:clip;overflow-clip-margin:.35em}}.bad{{text-decoration:underline wavy #E4483F 3px;text-underline-offset:9px;opacity:0;max-width:0;animation:bad {TURN}s linear infinite both}}.good{{border-radius:.16em;animation:good {TURN}s linear infinite both}}
.offer{{position:absolute;left:56px;bottom:56px;display:flex;align-items:center;gap:30px;padding:22px 26px 24px 30px;border-radius:26px;background:#fff;border:1.5px solid #DDE8CB;box-shadow:0 30px 60px -22px rgba(25,46,5,.45);font-size:25px;white-space:nowrap;animation:offer {TURN}s infinite both}}
.offer s{{background:#FBDEDC;color:#8E5B57;border-radius:5px;padding:1px 4px}}.offer u{{text-decoration:none;font-weight:700;background:{LIME};border-radius:5px;padding:1px 5px}}.offer b{{padding:13px 22px;border-radius:15px;background:$lime;color:$green;font-size:20px;box-shadow:0 5px 0 #64AB0C;animation:accept {TURN}s infinite}}
.traps ul{{list-style:none;margin:0;padding:0;display:grid;grid-template-columns:1fr 1fr;column-gap:64px}}.traps li{{border-top:1.5px solid #E2E5DD;padding:26px 0 30px;$display;font-weight:750;font-size:76px;line-height:1.1;letter-spacing:-.036em;white-space:nowrap}}
.yourself{{background:$lime2}}.chat{{display:flex;gap:34px;align-items:flex-start}}.chat p{{margin:0;padding:44px 52px 50px;border-radius:44px 44px 44px 12px;background:#fff;$display;font-weight:650;font-size:62px;line-height:1.26;letter-spacing:-.032em}}.chat img{{flex:none}}.chat mark{{background:none;color:inherit;border-bottom:7px solid $lime}}
.choices{{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:24px}}.choices article>div{{height:230px;border-radius:40px;background:#F4F5F1;display:grid;place-items:center;margin-bottom:30px}}.choices h3{{font-size:42px;margin:0 0 12px;white-space:nowrap}}.choices p{{margin:0;font-size:20px;line-height:1.5;text-wrap:pretty}}
.choices kbd{{width:168px;height:80px;border-radius:22px;font-size:27px;box-shadow:0 7px 0 #64AB0C;animation:hold 4s infinite}}
.keeps{{display:flex;gap:12px}}.keeps i{{width:62px;height:62px;border-radius:17px;background:#fff;box-shadow:0 5px 0 #D5D8CF;animation:tap 1s infinite}}.keeps i:nth-child(2){{animation-delay:-.65s}}.keeps i:nth-child(3){{animation-delay:-.3s}}
.never u{{$display;font-weight:750;font-size:62px;letter-spacing:-.03em;text-decoration:underline wavy #E4483F 4px;text-underline-offset:11px;animation:never 5s infinite both}}@keyframes never{{0%,40%{{text-decoration-color:#E4483F}}50%,94%{{text-decoration-color:transparent}}100%{{text-decoration-color:#E4483F}}}}
.where{{display:grid;grid-template-columns:1fr 1.1fr;gap:80px;align-items:center}}.where h2{{font-size:84px}}.where p{{margin:26px 0 0;font-size:22px;line-height:1.5}}.where ul{{list-style:none;margin:0;padding:14px 40px;border-radius:44px;background:#F4F5F1}}
.where li{{display:grid;grid-template-columns:64px auto 1fr auto;gap:22px;align-items:center;padding:24px 0}}.where li+li{{border-top:1.5px solid #E2E5DD}}.where b{{$display;font-size:30px;font-weight:700;letter-spacing:-.024em}}.where span{{font-size:18px;color:$grey}}
.switch{{width:76px;height:44px;border-radius:22px;background:#CDD2C5;position:relative}}.switch:after{{content:"";position:absolute;left:5px;top:5px;width:34px;height:34px;border-radius:17px;background:#fff;box-shadow:0 2px 5px rgba(20,20,20,.2)}}.switch.on{{background:$lime}}.switch.on:after{{left:37px}}
@media (prefers-reduced-motion:reduce){{.offer{{opacity:0}}}}
""")

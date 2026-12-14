"""Mock-ups of what is not built yet: opening with the Mac, paying after the trial, giving feedback, the back office.

Every name and number here is invented. Once built, the real screens replace these boards."""
import math

from boards import BORDER, INK, MUTED, SECONDARY, SURFACE, Board, Pictures, document, picture
from site_pieces import DISPLAY, GREEN, LIME, LIME_200, mascot

FOREST, WIDTH, HEIGHT = "#64AB0C", 1280, 760
ROWS = [("Aujourd-hui", "Aujourd’hui", "grid"), ("Retours", "Retours", "bubble"), ("Personnes", "Personnes", "people"), ("Performance", "Performance", "clock")]

CSS = f"""
h1{{{DISPLAY};font-weight:700;font-size:30px;letter-spacing:-.02em;margin:0}}h2{{font-size:15px;font-weight:600;margin:0}}p{{margin:0}}
a{{text-decoration:none}}.num{{{DISPLAY};font-weight:700;letter-spacing:-.02em;font-size:42px;line-height:1.1}}.quiet{{color:{SECONDARY}}}
.btn{{display:inline-flex;align-items:center;justify-content:center;height:40px;padding:0 20px;border-radius:12px;font-weight:600;background:{INK};color:#fff}}.btn.soft{{background:{SURFACE};color:{INK}}}
.tag{{display:inline-block;padding:3px 10px;border-radius:99px;font-size:12px;font-weight:600;background:{SURFACE};color:{SECONDARY};white-space:nowrap}}.tag.red{{background:#FDE7E4;color:#A3261A}}.tag.lime{{background:#EAFCCB;color:#3C6311}}.tag.sun{{background:#FFF0D6;color:#7A4B00}}
.dim{{position:absolute;inset:0;background:rgba(20,20,20,.34)}}.modal{{position:absolute;left:260px;top:76px;width:480px;box-sizing:border-box;padding:30px 32px 28px;border-radius:26px;background:#fff;box-shadow:0 30px 80px rgba(0,0,0,.28)}}
.modal h1{{font-size:27px}}.kinds{{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin:20px 0 14px}}.kinds>span{{display:flex;flex-direction:column;gap:8px;padding:13px 14px;border-radius:14px;background:{SURFACE};font-weight:600;font-size:13px;line-height:1.25}}.kinds .on{{background:{LIME_200};color:{GREEN}}}
.text{{height:132px;box-sizing:border-box;padding:14px 16px;border-radius:14px;border:1px solid {BORDER};font-size:15px;line-height:1.5}}.foot{{display:flex;align-items:center;justify-content:space-between;gap:20px;margin-top:20px}}.foot .quiet{{font-size:12px;line-height:1.45}}
.side{{position:absolute;inset:0 auto 0 0;width:232px;box-sizing:border-box;padding:28px 16px;background:{SURFACE}}}.side a{{display:flex;align-items:center;gap:11px;height:42px;padding:0 12px;border-radius:12px;font-weight:500;color:{SECONDARY}}}.side .on{{background:#fff;color:{INK};font-weight:600}}.side b{{margin-left:auto;min-width:20px;padding:2px 0;border-radius:99px;background:{LIME};color:{GREEN};font-size:12px;text-align:center}}
.logo{{display:flex;align-items:center;gap:10px;margin:0 0 26px 8px;{DISPLAY};font-weight:700;font-size:22px;letter-spacing:-.02em}}
.main{{position:absolute;inset:0 0 0 232px;padding:38px 44px;box-sizing:border-box}}.top{{display:flex;align-items:center;justify-content:space-between;margin-bottom:26px}}
.choice{{display:flex;padding:4px;border-radius:12px;background:{SURFACE};font-size:13px;font-weight:600;color:{SECONDARY}}}.choice span{{padding:7px 14px;border-radius:9px}}.choice .on{{background:#fff;color:{INK};box-shadow:0 1px 3px rgba(0,0,0,.1)}}
.tiles{{display:grid;grid-template-columns:repeat(4,1fr);gap:16px}}.tile{{padding:20px 22px;border-radius:22px;border:1px solid {BORDER}}}.tile.lime{{background:{LIME_200};border-color:{LIME_200};color:{GREEN}}}.tile.lime .quiet{{color:#3C6311}}.tile .num{{margin:12px 0 4px}}.tile .num small{{font-size:22px}}
.two{{display:grid;grid-template-columns:1.55fr 1fr;gap:16px;margin-top:16px}}.card{{padding:22px 24px;border-radius:22px;border:1px solid {BORDER};min-width:0}}.card header{{display:flex;justify-content:space-between;align-items:baseline;margin-bottom:18px}}
.columns{{display:flex;align-items:flex-end;gap:5px;height:262px;border-bottom:1px solid {BORDER}}}.columns i{{position:relative;flex:1;max-width:20px;border-radius:4px 4px 0 0;background:{LIME_200}}}.columns i.last{{background:{FOREST}}}.columns i:hover{{background:{LIME}}}.days{{display:flex;justify-content:space-between;margin-top:8px;font-size:12px;color:{SECONDARY}}}
[data-v]:hover:after{{content:attr(data-v);position:absolute;z-index:3;left:50%;bottom:calc(100% + 6px);transform:translateX(-50%);padding:6px 10px;border-radius:9px;background:{INK};color:#fff;font:600 12px Inter,sans-serif;white-space:nowrap}}
.line{{display:flex;align-items:center;gap:12px;padding:13px 0;border-top:1px solid {BORDER}}}.line:first-of-type{{border-top:0;padding-top:0}}.line p{{overflow:hidden;text-overflow:ellipsis;white-space:nowrap;min-width:0;flex:1}}.line time{{font-size:12px;color:{SECONDARY};white-space:nowrap}}
.meter{{height:10px;border-radius:9px;background:#EAFCCB;overflow:hidden;margin:12px 0 8px}}.meter i{{display:block;height:100%;border-radius:9px;background:{FOREST}}}
.inbox{{position:absolute;inset:104px 0 0 0;display:grid;grid-template-columns:392px 1fr;border-top:1px solid {BORDER}}}.inbox ul{{list-style:none;margin:0;padding:10px 10px 10px 34px;border-right:1px solid {BORDER}}}.inbox li{{padding:14px 16px;border-radius:16px}}.inbox li.on{{background:{SURFACE}}}.inbox li div{{display:flex;justify-content:space-between;align-items:center;margin-bottom:7px}}.inbox li p{{display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}}.inbox time{{font-size:12px;color:{SECONDARY}}}
.read{{padding:34px 44px}}.said{{{DISPLAY};font-weight:600;font-size:25px;line-height:1.35;letter-spacing:-.015em;margin:18px 0 26px}}.pair{{display:grid;grid-template-columns:1fr 1fr;gap:12px}}.pair div{{padding:16px 18px;border-radius:16px;background:{SURFACE};line-height:1.5}}.pair b,.modal .pair b{{display:block;font-size:12px;color:{SECONDARY};margin-bottom:5px}}.facts{{display:flex;gap:34px;margin:24px 0 30px;font-size:13px}}.facts b{{display:block;font-weight:500;color:{SECONDARY};margin-bottom:3px}}
table{{width:100%;border-collapse:collapse;font-size:14px}}th{{text-align:left;font-weight:500;font-size:13px;color:{SECONDARY};padding:0 12px 12px 0}}td{{padding:14px 12px 14px 0;border-top:1px solid {BORDER}}}td:last-child,th:last-child{{text-align:right;padding-right:0}}.right{{text-align:right!important;font-variant-numeric:tabular-nums}}
.find{{display:flex;align-items:center;gap:9px;width:270px;height:38px;box-sizing:border-box;padding:0 14px;border-radius:12px;background:{SURFACE};color:{SECONDARY}}}
.bars div{{display:grid;grid-template-columns:120px 1fr 44px;align-items:center;gap:12px;height:34px}}.bars i{{display:block;height:12px;border-radius:0 4px 4px 0;background:{FOREST}}}.bars span:last-child{{text-align:right;font-variant-numeric:tabular-nums}}
"""


def icon(pictures: Pictures, name: str, scale: float = 1) -> str:
    """The picture has air around its drawing: taken back, so that icons line up with text."""
    air = -(pictures.size(f"line-icon-{name}")[0] * scale - 22) / 2
    return f'<span style="flex:none;display:block;margin:{air:g}px">{picture(pictures, f"line-icon-{name}", scale)}</span>'


# ---- Dans l'app ----

KINDS = [("exclamation", "Ça ne marche pas"), ("pen", "J’ai une idée"), ("check", "J’aime bien")]


def in_app(pictures: Pictures, file: str, title: str, modal: str, icons: set[str]) -> Board:
    """Over the real home window: one more line above « Réglages », and the sheet."""
    entry = (f'<div style="position:absolute;left:16px;top:512px;width:208px;height:40px;box-sizing:border-box;padding:0 12px;border-radius:12px;background:#fff;display:flex;align-items:center;gap:10px;font-weight:600">'
             f'{icon(pictures, "bubble", .9)}Votre avis</div>')
    body = f'{picture(pictures, "home-home")}{entry}<div class="dim"></div><div class="modal">{modal}</div>'
    return Board(file, title, 1000, 660, document(1000, 660, body, CSS), {"home-home", "line-icon-bubble"} | {f"line-icon-{i}" for i in icons})


def kinds(pictures: Pictures, chosen: int) -> str:
    return '<div class="kinds">' + "".join(f'<span class="{"on" if i == chosen else ""}">{icon(pictures, name)}{label}</span>' for i, (name, label) in enumerate(KINDS)) + "</div>"


def app_boards(pictures: Pictures) -> list[Board]:
    icons = {name for name, _ in KINDS}
    close = '<a href="{}" class="btn">Envoyer</a>'.format("16-App-Merci.dc.html")
    write = (f'<h1>Dites-nous tout.</h1>{kinds(pictures, 0)}<div class="text">Quand je dicte dans Notes, la première phrase perd sa majuscule.</div>'
             f'<div class="foot"><p class="quiet">Écrivez, ou maintenez fn et dites-le.<br>Partent aussi : votre adresse, les versions de Souffle et de macOS.</p>{close}</div>')
    wrong = (f'<h1>Cette dictée est fausse&nbsp;?</h1><div class="pair" style="margin:20px 0 12px"><div><b>Vous avez dit</b>on se voit chez Maëlle à 14 heures</div><div><b>Souffle a écrit</b>On se voit chez ma elle à 14&nbsp;h.</div></div>'
             f'<div class="text" style="height:78px;color:{MUTED}">Qu’est-ce qui aurait dû être écrit&nbsp;?</div>'
             f'<div class="foot"><p class="quiet">Partent ces deux textes, votre adresse et vos versions.<br>Les textes sont effacés dès que c’est réglé.</p>{close}</div>')
    thanks = (f'<div style="display:flex;flex-direction:column;align-items:center;text-align:center;padding:26px 0 10px">{mascot(130)}<h1 style="margin:22px 0 8px">Merci, c’est noté.</h1>'
              f'<p class="quiet" style="font-size:15px;max-width:300px">Si on a une question, on vous écrit.</p><span class="btn soft" style="margin-top:24px">Fermer</span></div>')
    return [in_app(pictures, "16-App-Retour.dc.html", "Donner son avis", write, icons), in_app(pictures, "16-App-Dictee-fausse.dc.html", "Signaler une dictée, depuis l’historique", wrong, set()),
            in_app(pictures, "16-App-Merci.dc.html", "C’est envoyé", thanks, set())]


# ---- La dernière étape de la configuration ----

def opening_board(pictures: Pictures) -> Board:
    """Already on, in plain sight: pressing « Commencer » is what accepts it."""
    toggle = '<span style="width:42px;height:24px;border-radius:99px;background:#64AB0C;position:relative;flex:none"><i style="position:absolute;right:2px;top:2px;width:20px;height:20px;border-radius:99px;background:#fff"></i></span>'
    row = f'<div style="position:absolute;left:452px;top:522px;height:44px;display:flex;align-items:center;gap:12px;font-size:14px;font-weight:600">{toggle}Ouvrir Souffle au démarrage du Mac</div>'
    return Board("16-Demarrage.dc.html", "À la fin de la configuration : ouvrir avec le Mac", 960, 620, document(960, 620, picture(pictures, "onboarding-6") + row, CSS), {"onboarding-6"})


# ---- Après l'essai ----

PAY_CSS = f"""
.veil{{position:absolute;inset:0;background:rgba(255,255,255,.82)}}.sheet{{position:absolute;left:170px;top:34px;width:660px;box-sizing:border-box;padding:30px 34px 24px;border-radius:28px;background:#fff;border:1px solid {BORDER};box-shadow:0 14px 60px rgba(25,46,5,.16);text-align:center}}.sheet h1{{font-size:31px;line-height:1.1;margin:10px 0 8px}}.sheet>p{{font-size:15px;color:{SECONDARY}}}
.offers{{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;margin:24px 0 18px;text-align:left}}.offer{{position:relative;padding:18px 18px 16px;border-radius:20px;background:{SURFACE}}}.offer.on{{background:{LIME_200};color:{GREEN}}}.offer b{{display:block;font-size:14px}}.offer .num{{font-size:33px;margin:10px 0 2px}}.offer small{{font-size:13px;line-height:1.4;display:block;min-height:36px}}.offer .tag{{position:absolute;right:12px;top:-11px;background:{GREEN};color:{LIME}}}
.go{{display:flex;align-items:center;justify-content:center;height:50px;border-radius:15px;background:{LIME};color:{GREEN};font-weight:700;font-size:16px}}.later{{display:block;margin-top:14px;font-size:13px;font-weight:500;color:{SECONDARY}}}
.upsell{{position:absolute;left:16px;top:392px;width:208px;box-sizing:border-box;padding:16px;border-radius:18px;background:{LIME_200};color:{GREEN}}}.upsell b{{display:block;font-size:14px}}.upsell .meter{{background:#fff;margin:10px 0 7px}}.upsell small{{display:block;font-size:12px}}.upsell a{{display:block;margin-top:12px;padding:8px 0;border-radius:10px;background:{GREEN};color:#fff;font-weight:600;font-size:13px;text-align:center}}
"""
OFFERS = [("Par an", "84,99 €", "7,08 € par mois, 22 € de moins", ""), ("Par mois", "8,99 €", "Arrêt en deux clics", ""), ("À vie", "199 €", "Une seule fois, pour toujours", "Plus que 63 places")]


def offers(title: str, why: str, later: str, face: str) -> str:
    cards = "".join(f'<div class="offer {"on" if i == 0 else ""}">{f"<span class=tag>{tag}</span>" if tag else ""}<b>{name}</b><div class="num">{price}</div><small>{note}</small></div>' for i, (name, price, note, tag) in enumerate(OFFERS))
    return (f'<div class="veil"></div><div class="sheet"><div style="display:flex;justify-content:center">{face}</div><h1>{title}</h1><p>{why}</p><div class="offers">{cards}</div>'
            f'<span class="go">Continuer avec Souffle</span><a class="later" href="16-Payer-Gratuit.dc.html">{later}</a></div>')


def pay_boards(pictures: Pictures) -> list[Board]:
    home = picture(pictures, "home-home")
    board = lambda name, title, over: Board(f"16-Payer-{name}.dc.html", title, 1000, 660, document(1000, 660, home + over, CSS + PAY_CSS), {"home-home"})
    card = ('<div class="upsell"><b>Formule gratuite</b><div class="meter"><i style="width:62%"></i></div><small>620 mots sur 1 000 cette semaine</small><a href="16-Payer-Fin.dc.html">Parler sans compter</a></div>')
    return [board("Fin", "L’essai est fini : on choisit et on paie", offers("Vous avez gagné 2 h 40.", "9 300 mots dictés au lieu d’être tapés, en 15 jours.<br>Votre essai est fini. On continue&nbsp;?", "Rester en gratuit, 1 000 mots par semaine", mascot(92, feet=False))),
            board("Gratuit", "En gratuit : toujours visible, jamais bloquant", card),
            board("Limite", "Les 1 000 mots de la semaine sont passés", offers("1 000 mots, déjà&nbsp;!", "Votre semaine gratuite est utilisée. Elle repart jeudi.<br>Ou tout de suite, sans compter&nbsp;:", "Attendre jeudi", mascot(92, feet=False)))]


# ---- Le back-office ----

def office(pictures: Pictures, key: str, title: str, main: str, icons: set[str] = frozenset()) -> Board:
    links = "".join(f'<a href="16-Admin-{k}.dc.html" class="{"on" if k == key else ""}">{icon(pictures, i)}{label}{"<b>5</b>" if k == "Retours" else ""}</a>' for k, label, i in ROWS)
    side = f'<nav class="side"><div class="logo">{mascot(34, feet=False)}souffle</div>{links}</nav>'
    return Board(f"16-Admin-{key}.dc.html", title, WIDTH, HEIGHT, document(WIDTH, HEIGHT, f'{side}<main class="main">{main}</main>', CSS), {f"line-icon-{i}" for _, _, i in ROWS} | {f"line-icon-{i}" for i in icons})


def period(chosen: str = "30 jours") -> str:
    return '<div class="choice">' + "".join(f'<span class="{"on" if p == chosen else ""}">{p}</span>' for p in ("7 jours", "30 jours", "90 jours")) + "</div>"


def tile(label: str, value: str, note: str, lime: bool = False) -> str:
    return f'<div class="tile {"lime" if lime else ""}"><div class="quiet">{label}</div><div class="num">{value}</div><div class="quiet" style="font-size:13px">{note}</div></div>'


TAGS = {"bug": '<span class="tag red">Ne marche pas</span>', "idea": '<span class="tag sun">Idée</span>', "love": '<span class="tag lime">Aime bien</span>'}


def today(pictures: Pictures) -> Board:
    people = [round(9 + i * .95 + 4.5 * math.sin(i * 1.7) - (6 if i % 7 in (4, 5) else 0)) for i in range(30)]
    people[-1], top = 34, 40
    columns = "".join(f'<i class="{"last" if i == 29 else ""}" style="height:{max(v, 3) / top * 100:.0f}%" data-v="{max(v, 3)} personnes"></i>' for i, v in enumerate(people))
    recent = [("bug", "La première phrase perd sa majuscule dans Notes.", "9:42"), ("idea", "Pouvoir dicter en espagnol.", "hier"), ("bug", "Plus de son après une réunion.", "hier")]
    return office(pictures, "Aujourd-hui", "Back-office : aujourd’hui (chiffres d’exemple)", f"""<div class="top"><h1>Aujourd’hui</h1>{period()}</div>
<div class="tiles">{tile("Ont dicté aujourd’hui", "34", "6 de plus que lundi dernier", True)}{tile("Nouveaux comptes", "18", "sur 30 jours")}{tile("Temps dicté", "31 <small>h</small>", "sur 30 jours")}{tile("Ça nous coûte", "14,20 <small>€</small>", "0,21 € par personne")}</div>
<div class="two"><section class="card"><header><h2>Personnes qui dictent, par jour</h2><span class="quiet">aujourd’hui : 34</span></header><div class="columns">{columns}</div><div class="days"><span>15 nov.</span><span>22</span><span>29</span><span>6 déc.</span><span>14 déc.</span></div></section>
<section class="card"><header><h2>Retours à lire</h2><a href="16-Admin-Retours.dc.html" style="color:#497D0E;font-weight:600">Tout voir</a></header>{"".join(f'<div class="line">{TAGS[k]}<p>{t}</p><time>{w}</time></div>' for k, t, w in recent)}
<h2 style="margin-top:26px">Budget du jour</h2><div class="meter"><i style="width:16%"></i></div><p class="quiet">3,10 $ sur 20 $. Au-delà, Souffle s’arrête pour les comptes gratuits.</p></section></div>""")


def inbox(pictures: Pictures) -> Board:
    items = [("bug", "On se voit chez Maëlle, pas chez « ma elle ».", "9:42", "claire@exemple.fr"), ("idea", "Pouvoir dicter en espagnol avec ma belle-famille.", "hier", "karim@exemple.fr"), ("bug", "Après une réunion, la musique ne revient pas toujours.", "hier", "nadia@exemple.fr"),
             ("love", "J’ai répondu à tous mes mails dans le train. Merci !", "samedi", "leo@exemple.fr"), ("idea", "Un raccourci pour ma signature selon l’app.", "vendredi", "ines@exemple.fr")]
    rows = "".join(f'<li class="{"on" if i == 0 else ""}"><div>{TAGS[k]}<time>{w}</time></div><p>{t}</p></li>' for i, (k, t, w, _) in enumerate(items))
    return office(pictures, "Retours", "Back-office : les retours (exemples)", f"""<div class="top"><h1>Retours</h1><div class="choice"><span class="on">À lire, 5</span><span>Réglés</span><span>Tout</span></div></div>
<div class="inbox"><ul>{rows}</ul><section class="read">{TAGS["bug"]}<p class="said">On se voit chez Maëlle, pas chez « ma elle ».</p><div class="pair"><div><b>Dit</b>on se voit chez Maëlle à 14 heures</div><div><b>Écrit</b>On se voit chez ma elle à 14&nbsp;h.</div></div>
<div class="facts"><span><b>De</b>claire@exemple.fr</span><span><b>Souffle</b>1.0.2</span><span><b>macOS</b>15.2</span><span><b>Compte</b>essai, 9 jours</span></div><div style="display:flex;gap:10px"><span class="btn">C’est réglé</span><span class="btn soft">Répondre par e-mail</span></div></section></div>""")


def people(pictures: Pictures) -> Board:
    rows = [("claire@exemple.fr", "lime", "Essai, 9 jours", "il y a 5 min", "212", "0,31 €"), ("karim@exemple.fr", "lime", "Essai, 2 jours", "ce matin", "148", "0,24 €"), ("nadia@exemple.fr", "sun", "Offert, jusqu’en mars", "ce matin", "390", "1,02 €"),
            ("leo@exemple.fr", "", "Gratuit", "hier", "61", "0,08 €"), ("ines@exemple.fr", "", "Gratuit", "samedi", "34", "0,05 €"), ("paul@exemple.fr", "", "Essai fini", "il y a 12 jours", "0", "0,00 €"), ("sarah@exemple.fr", "red", "Bloqué", "il y a 3 semaines", "0", "0,00 €")]
    body = "".join(f'<tr><td style="font-weight:600">{a}</td><td><span class="tag {c}">{p}</span></td><td>{last}</td><td class="right">{n}</td><td class="right">{cost}</td><td><span style="display:inline-block">{icon(pictures, "more")}</span></td></tr>' for a, c, p, last, n, cost in rows)
    return office(pictures, "Personnes", "Back-office : les personnes (exemples)", f"""<div class="top"><h1>Personnes</h1><div class="find">{icon(pictures, "search", .8)}Chercher une adresse</div></div>
<section class="card"><table><tr><th>Adresse</th><th>Compte</th><th>Dernière dictée</th><th class="right">Dictées, 30 jours</th><th class="right">Coût, 30 jours</th><th></th></tr>{body}</table></section>
<p class="quiet" style="margin-top:18px">Jamais ce que les gens dictent : seulement quand, et combien.</p>""", {"search", "more"})


def speed(pictures: Pictures) -> Board:
    values = [.71, .69, .73, .70, .66, .68, .67, .72, .95, .78, .69, .66, .64, .65, .63, .66, .62, .64, .61, .63, .60, .62, .61, .59, .62, .60, .58, .61, .59, .58]
    at = lambda i, v: (i * 560 / 29, 240 - (v - .4) / .6 * 240)
    path = " ".join(f"{'M' if i == 0 else 'L'}{x:.1f} {y:.1f}" for i, (x, y) in ((i, at(i, v)) for i, v in enumerate(values)))
    grid = "".join(f'<line x1="0" x2="560" y1="{at(0, v)[1]:.0f}" y2="{at(0, v)[1]:.0f}" stroke="{BORDER}"/><text x="-12" y="{at(0, v)[1] + 4:.0f}" text-anchor="end" font-size="12" fill="{SECONDARY}">{label}</text>' for v, label in ((.4, "0,4 s"), (.6, "0,6 s"), (.8, "0,8 s"), (1, "1 s")))
    spots = "".join(f'<circle cx="{at(i, v)[0]:.1f}" cy="{at(i, v)[1]:.1f}" r="9" fill="transparent"><title>{str(v).replace(".", ",")} s</title></circle>' for i, v in enumerate(values))
    x, y = at(29, values[-1])
    chart = f'<svg viewBox="-50 -10 630 268" width="100%" style="display:block;overflow:visible">{grid}<path d="{path}" fill="none" stroke="{FOREST}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/><circle cx="{x}" cy="{y:.1f}" r="5" fill="{FOREST}" stroke="#fff" stroke-width="2"/>{spots}</svg>'
    failures = [("Service de texte indisponible", "11"), ("Limite du jour atteinte", "7"), ("Transcription coupée", "4"), ("Connexion refusée", "2")]
    versions = [("1.0.2", 31), ("1.0.1", 9), ("1.0.0", 2)]
    return office(pictures, "Performance", "Back-office : la performance (chiffres d’exemple)", f"""<div class="top"><h1>Performance</h1>{period()}</div>
<div class="tiles" style="grid-template-columns:repeat(3,1fr)">{tile("Mise au propre", "0,58 <small>s</small>", "une dictée sur deux va plus vite", True)}{tile("Les plus lentes", "1,4 <small>s</small>", "5 dictées sur 100 dépassent ce temps")}{tile("Échecs", "0,6 <small>%</small>", "24 sur 4 120 demandes")}</div>
<div class="two"><section class="card"><header><h2>Temps de mise au propre, par jour</h2><span class="quiet">aujourd’hui : 0,58 s</span></header>{chart}<div class="days" style="margin-left:44px"><span>15 nov.</span><span>22</span><span>29</span><span>6 déc.</span><span>14 déc.</span></div></section>
<section class="card"><h2 style="margin-bottom:16px">Ce qui a échoué</h2>{"".join(f'<div class="line" style="padding:9px 0"><p>{a}</p><b>{n}</b></div>' for a, n in failures)}<h2 style="margin:22px 0 8px">Versions installées</h2><div class="bars">{"".join(f'<div><span>Souffle {v}</span><i style="width:{n / 31 * 100:.0f}%"></i><span>{n}</span></div>' for v, n in versions)}</div></section></div>""")


def boards(pictures: Pictures) -> list[list[Board]]:
    return [[opening_board(pictures)], pay_boards(pictures), app_boards(pictures), [today(pictures), inbox(pictures)], [people(pictures), speed(pictures)]]

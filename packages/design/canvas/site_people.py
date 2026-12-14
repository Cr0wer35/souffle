"""Who the page talks to, why they can trust it, and why they stay."""
from site_pieces import GREEN, LIME, icon, mascot, styled

# La gêne, telle qu’on se la raconte ; ce que Souffle y change ; ce qui s’écrit.
PAINS = [("vous êtes à l’aise à l’oral, jamais à l’écrit", "Restez à l’oral. L’écrit se débrouille tout seul.", "mail", "Bonjour, je vous appelle au sujet de ma demande du 3 mars."),
         ("vous tapez avec deux doigts", "Ils ont bien travaillé. Laissez-les se reposer.", "messages", "On arrive dans un quart d’heure, gardez-nous une place !"),
         ("vous répondez à vos mails le soir, sur le canapé", "Dites la réponse entre deux <nobr>rendez-vous.</nobr> Ce soir, vous serez tranquille.", "mail", "Bonjour, je peux passer mardi à 9 h. Est-ce que cela vous convient ?"),
         ("vous relisez trois fois, par peur d’une faute", "Il a déjà relu. Envoyez, et pensez à autre chose.", "whatsapp", "Je suis sûre qu’ils seraient ravis de venir !"),
         ("vous écrivez « je t’appelle, ce sera plus simple »", "Racontez-le comme au téléphone. Ce sera lu au bon moment.", "slack", "Hier : la maquette. Aujourd’hui : les retours de Nadia. Rien ne bloque."),
         ("vous sortez de réunion sans savoir qui fait quoi", "Tout est noté, avec les noms et les dates.", "notes", "Karim envoie la liste demain. Vous réservez la salle.")]


def audience() -> str:
    pains = "".join(f'<li class="play" style="--t:{i}">{pain}</li>' for i, (pain, *_rest) in enumerate(PAINS))
    scenes = "".join(f'<article class="play" style="--t:{i}"><p>{answer}</p><div>{icon(app, 60)}<span>{text}</span></div></article>' for i, (_pain, answer, app, text) in enumerate(PAINS))
    return f"""<section class="audience"><h2>C’est pour vous si…</h2><ul>{pains}</ul><div class="scenes"><div class="peek">{mascot(250, feet=False)}</div>{scenes}</div></section>"""


# MARK: - La confiance

def shy_mascot(height: int) -> str:
    """It shuts its eyes as long as a password is being typed."""
    open_eyes = '<g class="play eyes-open"><ellipse cx="-12" cy="50" rx="6.5" ry="9" fill="#141414"/><ellipse cx="12" cy="50" rx="6.5" ry="9" fill="#141414"/><circle cx="-10" cy="46" r="2.3" fill="#fff"/><circle cx="14" cy="46" r="2.3" fill="#fff"/></g>'
    shut_eyes = '<g class="play eyes-shut" fill="none" stroke="#141414" stroke-width="4" stroke-linecap="round"><path d="M-19 47l13 5-13 5M19 47l-13 5 13 5"/></g>'
    return (f'<svg viewBox="-60 -20 120 180" height="{height}" style="overflow:visible;display:block" aria-hidden="true"><g class="play shy"><rect x="-32" y="0" width="64" height="150" rx="32" fill="{LIME}"/>'
            f'<ellipse cx="-16" cy="26" rx="6" ry="13" fill="#fff" opacity=".45"/>{open_eyes}{shut_eyes}<path d="M-6 72h12" fill="none" stroke="#141414" stroke-width="4" stroke-linecap="round"/></g></svg>')


def trust() -> str:
    dots = "".join(f'<i class="play" style="--t:{i}"></i>' for i in range(9))
    facts = [("Il ferme les yeux", "Dans un champ de mot de passe, il ne lit rien et n’écrit rien."),
             ("Il n’enregistre pas", "Votre voix et vos textes passent par des services en ligne, le temps d’écrire. Nous n’en gardons aucune copie."),
             ("Il range chez vous", "L’historique et les réunions sont sur votre Mac, pas chez nous. Vous effacez tout quand vous voulez."),
             ("Il n’a rien à cacher", "Son code est ouvert. Ne nous croyez pas sur parole, allez voir.")]
    rows = "".join(f"<li><b>{title}</b>{text}</li>" for title, text in facts)
    return f"""<section class="trust"><div class="secret">{shy_mascot(430)}<div class="field"><small>Mot de passe</small><span>{dots}</span></div></div>
<div><h2>Il sait se taire.</h2><ul>{rows}</ul></div></section>"""


# MARK: - L’habitude

BADGES = [("Premier souffle", "votre première dictée", -5), ("Lève-tôt", "une dictée avant 8 h", 4), ("Moulin à paroles", "10 000 mots dictés", -3), ("Cent fois sur le métier", "100 dictées", 3), ("Plume d’or", "30 jours d’affilée", -4)]
WEEKS = 34


def habit() -> str:
    shades = ("#EEF1E8", "#EEF1E8", "#D6FA9C", "#B9F363", "#9DE833", "#64AB0C")
    cells = "".join(f'<i class="play" style="--c:{shades[0] if i < WEEKS * 7 - 30 and (i * 7919 + 31) % 97 > 22 + i / 2.4 else shades[2 + (i * 31) % 4]};--t:{i // 7}"></i>' for i in range(WEEKS * 7))
    badges = "".join(f'<li class="play" style="--r:{turn}deg;--t:{i}"><b>{name}</b>{why}</li>' for i, (name, why, turn) in enumerate(BADGES))
    flame = '<svg class="play flame" viewBox="0 0 48 60" height="124" aria-hidden="true"><path d="M25 1c3 11 18 18 18 35a19 19 0 0 1-38 0c0-9 5-13 7-20 3 3 5 5 6 8 4-6 7-13 7-23z" fill="#FF9F1C"/><path d="M25 27c2 6 9 9 9 17a10 10 0 0 1-20 0c0-5 3-7 4-11 2 1 3 3 3 4 2-3 4-6 4-10z" fill="#FFD166"/></svg>'
    return f"""<section class="habit"><div class="streak">{flame}<b class="play days"></b><span>jours<br>d’affilée</span></div>
<div class="why"><h2>On y prend goût.</h2><p>Un jour, deux jours, et la série est lancée. Des badges tombent, la mascotte fait la fête, et vous voyez le temps gagné grimper.</p></div>
<div class="year">{cells}</div><ul>{badges}</ul></section>"""


PEOPLE_CSS = styled("""
.audience{padding:140px 72px 130px;display:grid;grid-template-columns:1.18fr 1fr;column-gap:80px}
.audience h2{grid-column:1/3;font-size:112px;margin-bottom:60px}
.audience ul{list-style:none;margin:0;padding:0}
.audience li{$display;font-weight:700;font-size:38px;line-height:1.14;letter-spacing:-.026em;padding:17px 0;text-wrap:balance;transform-origin:0 50%;animation:who 24s infinite both;animation-delay:calc(var(--t)*4s - 24s)}
@keyframes who{0%,17.5%,100%{color:#767A70;transform:none;animation-timing-function:$out}2.5%,15%{color:$ink;transform:translateX(20px)}}
.scenes{position:relative;margin-top:120px}.peek{position:absolute;right:56px;top:-150px}
.scenes article{position:absolute;inset:0;padding:44px;border-radius:40px;background:$lime2;display:flex;flex-direction:column;justify-content:space-between;animation:scene 24s infinite both;animation-delay:calc(var(--t)*4s - 24s)}
.scenes p{margin:0;font-size:25px;line-height:1.35;letter-spacing:-.015em;text-wrap:balance}.scenes article div{display:flex;gap:20px;align-items:flex-start;background:#fff;border-radius:28px;padding:26px 28px}.scenes img{flex:none}
.scenes span{$display;font-weight:600;font-size:28px;line-height:1.24;letter-spacing:-.02em}
@keyframes scene{0%{opacity:0;transform:translateY(50px) rotate(2deg);animation-timing-function:$out}2.5%,15.5%{opacity:1;transform:none;animation-timing-function:ease-in}16.6%,100%{opacity:0;transform:translateY(-30px)}}
.trust{padding:150px 72px 130px;display:grid;grid-template-columns:1fr 1.25fr;gap:88px;align-items:center}
.trust h2{font-size:112px;margin-bottom:56px}.trust ul{list-style:none;margin:0;padding:0;display:grid;grid-template-columns:1fr 1fr;gap:44px 48px;font-size:19px;line-height:1.5;text-wrap:pretty}
.trust li b{display:block;$display;font-size:30px;font-weight:700;letter-spacing:-.024em;margin-bottom:8px}
.secret{position:relative;height:560px;border-radius:48px;background:#F0FBDD;overflow:hidden;display:flex;justify-content:center;align-items:flex-start;padding-top:56px;box-sizing:border-box}
.field{position:absolute;left:40px;right:40px;bottom:44px;background:#fff;border-radius:26px;padding:22px 28px 26px;box-shadow:0 26px 56px -22px rgba(25,46,5,.4)}.field small{font-size:16px;color:$grey}
.field span{display:flex;gap:13px;margin-top:14px;height:18px}.field i{width:18px;height:18px;border-radius:9px;background:$ink;animation:dot 8s infinite both;animation-delay:calc(var(--t)*.16s)}
@keyframes dot{0%,18%{opacity:0;transform:scale(0);animation-timing-function:cubic-bezier(.3,1.8,.5,1)}21%,80%{opacity:1;transform:none}83%,100%{opacity:0;transform:scale(.5)}}
.shy{transform-box:fill-box;transform-origin:50% 100%;animation:shy 8s infinite both}.eyes-open{opacity:0;animation:open 8s infinite both}.eyes-shut{animation:shut 8s infinite both}
@keyframes shy{0%,16%,86%,100%{transform:none;animation-timing-function:$out}21%,80%{transform:rotate(-7deg) scale(1.03,.96)}}
@keyframes open{0%,17%,84%,100%{opacity:1}18%,83%{opacity:0}}@keyframes shut{0%,17%,84%,100%{opacity:0}18%,83%{opacity:1}}
.habit{margin:0 24px;border-radius:56px;background:#F4F5F1;padding:84px 64px 88px;display:grid;grid-template-columns:auto 1fr;column-gap:88px;align-items:center}
.streak{display:flex;align-items:center;gap:20px;$display;font-weight:700;font-size:30px;line-height:1.05;letter-spacing:-.02em}
.streak b{font-size:210px;font-weight:800;line-height:.8;letter-spacing:-.05em;min-width:256px;text-align:right;--s:30;counter-reset:s var(--s);animation:days 14s infinite both}.streak b:after{content:counter(s)}
@keyframes days{0%{--s:1}70%,100%{--s:30}}
.flame{overflow:visible;transform-box:fill-box;transform-origin:50% 100%;animation:flame 1.1s ease-in-out infinite alternate}@keyframes flame{0%{transform:scale(1,.94) rotate(-3deg)}100%{transform:scale(.95,1.08) rotate(3deg)}}
.habit h2{font-size:86px;white-space:nowrap}.why p{margin:22px 0 0;font-size:22px;line-height:1.5;max-width:580px}
.year{grid-column:1/3;display:grid;grid-auto-flow:column;grid-template-rows:repeat(7,1fr);grid-auto-columns:1fr;gap:7px;margin:64px 0 0}
.year i{aspect-ratio:1;border-radius:8px;background:var(--c);animation:day 14s infinite both;animation-delay:calc(var(--t)*.28s)}
@keyframes day{0%{background:#E6E9E0;transform:scale(.7);animation-timing-function:cubic-bezier(.3,1.8,.5,1)}4%,66%{background:var(--c);transform:none}72%,100%{background:#E6E9E0;transform:scale(.7)}}
.habit ul{grid-column:1/3;list-style:none;margin:-34px 0 0;padding:0;display:flex;justify-content:space-between}
.habit li{background:$green;color:#DCEBC8;border-radius:24px;padding:18px 24px 20px;font-size:16px;rotate:var(--r);box-shadow:0 18px 36px -14px rgba(25,46,5,.55);animation:badge 14s infinite both;animation-delay:calc(var(--t)*1.5s - 1s)}
.habit li b{display:block;$display;color:$lime;font-size:23px;font-weight:700;letter-spacing:-.02em;white-space:nowrap}
@keyframes badge{0%{opacity:0;transform:translateY(-90px) scale(1.5) rotate(18deg);animation-timing-function:cubic-bezier(.3,1.5,.5,1)}4%,50%{opacity:1;transform:none}54%,100%{opacity:0;transform:none}}
@media (prefers-reduced-motion:reduce){.scenes article~article{display:none}}
""")

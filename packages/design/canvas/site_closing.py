"""The end of the home page: who it is for, how it compares, what it costs, the last questions, the way out."""
from site_hero import resting_mascot
from site_pieces import GREEN, LIME, downloads, icon, mascot, styled

SCENES = [("Les indépendants", "mail", "Entre deux clients, la réponse est partie.", "Bonjour, je peux passer mardi à 9 h. Est-ce que cela vous convient ?"),
          ("Les équipes", "slack", "Le point du matin, sans s’arrêter de marcher.", "Hier : la maquette. Aujourd’hui : les retours de Nadia. Rien ne bloque."),
          ("Les développeurs", "vscode", "Expliquez le problème à voix haute, en entier.", "Ajoute un test pour la liste vide, puis simplifie la fonction."),
          ("Les étudiants", "notion", "L’idée est notée avant de s’envoler.", "À revoir : la révolution de 1848, puis la Commune."),
          ("Les fâchés avec l’orthographe", "whatsapp", "Vous le dites. C’est écrit sans faute.", "Je suis sûre qu’ils seraient ravis de venir !")]


def audience() -> str:
    names = "".join(f'<li class="play" style="--t:{i}">{who}</li>' for i, (who, *_rest) in enumerate(SCENES))
    scenes = "".join(f'<article class="play" style="--t:{i}"><p>{why}</p><div>{icon(app, 64)}<span>{text}</span></div></article>' for i, (_who, app, why, text) in enumerate(SCENES))
    return f"""<section class="audience"><h2>Pour ceux qui écrivent toute la journée.</h2><ul>{names}</ul><div class="scenes">{scenes}</div></section>"""


# Lu le 14 décembre 2026 sur wisprflow.ai/pricing, docs.wisprflow.ai, superwhisper.com/docs et support.apple.com. À relire avant de publier.
ROWS = [("Par mois", "8,99 €", "inclus", "15 $", "8,49 $"), ("Par an", "84,99 €", "inclus", "144 $", "84,99 $"),
        ("Corrige aussi ce que vous tapez", "oui", "non", "non annoncé", "non annoncé"), ("Compte rendu de réunion", "oui", "non", "oui", "oui"),
        ("Essai complet", "15 jours", "", "14 jours", "3 000 mots")]


def comparison() -> str:
    check = f'<svg viewBox="0 0 24 24" width="38" height="38" fill="none" stroke="{GREEN}" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round" role="img" aria-label="oui"><path class="play tick" pathLength="1" d="M4 13l5.5 5.5L20 6.5"/></svg>'
    rows = "".join("<tr><th scope=row>" + name + "</th>" + "".join(f'<td>{check if cell == "oui" else cell}</td>' for cell in cells) + "</tr>" for name, *cells in ROWS)
    return f"""<section class="compare"><h2>Et à côté des autres ?</h2><table><thead><tr><td></td><th scope=col><span>{mascot(54, feet=False)}Souffle</span></th><th scope=col>Dictée du Mac</th><th scope=col>Wispr Flow</th><th scope=col>Superwhisper</th></tr></thead><tbody>{rows}</tbody></table>
<small>D’après leurs sites, le 14 décembre 2026. Prix d’une personne, hors promotions.</small></section>"""


def prices() -> str:
    places = "".join(f'<i class="play" style="animation-delay:-{(i * 47) % 100 / 25:.2f}s"></i>' for i in range(100))
    return f"""<section class="prices"><div class="trial"><h2>15 jours pour tout essayer.</h2><p>Sans carte bancaire. Ensuite, vous choisissez.</p>{downloads()}</div>
<div class="offers"><article><h4>Gratuit</h4><b>0 €</b><p>Environ 1 000 mots et 30 minutes de réunion par semaine.</p></article>
<article class="main"><h4>Souffle</h4><b>8,99 €<small> par mois</small></b><p>Dictée, correction et réunions. Ou 84,99 € par an.</p></article>
<article class="life"><div><h4>À vie</h4><b>199 €</b><p>Une seule fois. 100 places, puis c’est fini.</p></div><div class="places">{places}</div></article></div></section>"""


QUESTIONS = [("Où vont mes textes ?", "Vos textes et vos réunions sont rangés sur votre Mac. Votre voix passe par un service de transcription, le temps de l’écrire ; nous ne la gardons pas."),
             ("Et mes mots de passe ?", "Souffle ne lit rien, et n’écrit rien, dans un champ de mot de passe."),
             ("Et si je ne paie pas ?", "Après 15 jours, vous gardez environ 1 000 mots et 30 minutes de réunion par semaine, gratuitement."),
             ("Et sur Windows ?", "Le Mac d’abord. Laissez-nous votre adresse, on vous écrit le jour où c’est prêt.")]


def closing() -> str:
    items = "".join(f'<details{" open" if i == 0 else ""}><summary>{q}<svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="{GREEN}" stroke-width="2.6" stroke-linecap="round"><path d="M4 12h16"/><path class="plus" d="M12 4v16"/></svg></summary><p>{a}</p></details>' for i, (q, a) in enumerate(QUESTIONS))
    links = [("Produits", "Dictée", "Correction en direct", "Réunions"), ("Souffle", "Tarifs", "Nouveautés", "Code source"), ("Légal", "Confidentialité", "Conditions", "Mentions légales")]
    columns = "".join(f'<div><b>{title}</b>{"".join(f"<a href=#>{name}</a>" for name in names)}</div>' for title, *names in links)
    return f"""<section class="questions"><h2>Vous vous demandez sûrement</h2><div>{items}</div></section>
<section class="end"><h2>Reposez vos doigts.</h2>{downloads()}<div class="end-mascot">{resting_mascot(520)}</div></section>
<footer class="foot"><div><span class="brand">{mascot(44, feet=False, skin=LIME)}souffle</span><p>Conçu en France.</p></div>{columns}</footer>"""


CLOSING_CSS = styled("""
.audience{position:relative;background:$lime2;padding:120px 72px 130px;display:grid;grid-template-columns:1.12fr 1fr;column-gap:56px}
.audience h2{grid-column:1/3;max-width:1000px;margin-bottom:64px}
.audience ul{list-style:none;margin:0;padding:0}
.audience li{$display;font-weight:700;font-size:46px;line-height:1.42;letter-spacing:-.028em;white-space:nowrap;transform-origin:0 50%;animation:who 17.5s infinite both;animation-delay:calc(var(--t)*3.5s - 17.5s)}
@keyframes who{0%,21%,100%{color:rgba(25,46,5,.55);transform:none;animation-timing-function:$out}4%,18%{color:$green;transform:translateX(18px) scale(1.06)}}
.scenes{position:relative;height:340px}
.scenes article{position:absolute;inset:0;padding:40px;border-radius:36px;background:#fff;display:flex;flex-direction:column;justify-content:space-between;animation:scene 17.5s infinite both;animation-delay:calc(var(--t)*3.5s - 17.5s);box-shadow:0 34px 70px -30px rgba(25,46,5,.4)}
.scenes p{margin:0;font-size:20px;color:$grey}.scenes div{display:flex;gap:22px;align-items:flex-start}.scenes img{flex:none}
.scenes span{$display;font-weight:600;font-size:34px;line-height:1.24;letter-spacing:-.022em}
@keyframes scene{0%{opacity:0;transform:translateY(70px) rotate(3deg);animation-timing-function:$out}4%,18.5%{opacity:1;transform:none;animation-timing-function:ease-in}21%,100%{opacity:0;transform:translateY(-50px) rotate(-2deg)}}
.compare{padding:140px 72px 120px}
table{width:100%;border-collapse:separate;border-spacing:0;margin:56px 0 24px;font-size:20px;font-variant-numeric:tabular-nums}
thead th{$display;font-size:25px;font-weight:700;letter-spacing:-.02em;padding:22px 16px 26px;vertical-align:bottom}thead span{display:flex;flex-direction:column;align-items:center;gap:10px}
tbody th{text-align:left;font-weight:500;padding:0;width:31%}
tbody td{text-align:center;height:86px;width:17%;color:$grey}tbody tr>*{border-top:1.5px solid #E2E5DD}
td:nth-child(2),thead th:nth-child(2){background:$lime2;color:$ink;border-color:#C2EA8B}
tbody td:nth-child(2){$display;font-weight:750;font-size:30px;letter-spacing:-.02em}
thead th:nth-child(2){border-radius:32px 32px 0 0}tbody tr:last-child td:nth-child(2){border-radius:0 0 32px 32px}
td svg{display:block;margin:auto}.tick{stroke-dasharray:1;animation:tick 6s infinite both}
@keyframes tick{0%{stroke-dashoffset:1;animation-timing-function:$out}12%,100%{stroke-dashoffset:0}}
.compare small{font-size:15px;color:$grey}
.prices{padding:40px 72px 150px;display:grid;grid-template-columns:1fr 1.22fr;gap:72px;align-items:center}
.trial p{font-size:23px;margin:26px 0 36px;color:#33362F}.trial .downloads{flex-direction:column;align-items:flex-start}
.offers{display:grid;gap:18px}
.offers article{border-radius:34px;padding:32px 38px;background:#F4F5F1}
.offers b{display:block;margin:4px 0 8px;$display;font-weight:800;font-size:60px;line-height:1.05;letter-spacing:-.034em}.offers b small{margin-left:8px;font-size:24px;font-weight:600;letter-spacing:-.01em}
.offers p{margin:0;font-size:18px}.offers .main{background:$lime;padding:44px 38px}.offers .main b{font-size:92px}
.offers .life{display:flex;justify-content:space-between;align-items:center;gap:30px;background:#fff;box-shadow:inset 0 0 0 2px $ink}
.places{display:grid;grid-template-columns:repeat(20,9px);gap:6px 5px}
.places i{width:9px;height:21px;border-radius:5px;background:$lime;transform-origin:50% 100%;animation:place 4s infinite}
@keyframes place{0%,84%,100%{transform:none}90%{transform:translateY(-7px) scaleY(1.1)}95%{transform:scale(1.15,.82)}}
.questions{padding:0 72px 150px;display:grid;grid-template-columns:1fr 1.22fr;gap:72px}.questions h2{font-size:68px}
details{border-top:1.5px solid #E2E5DD}details:last-child{border-bottom:1.5px solid #E2E5DD}
summary{display:flex;justify-content:space-between;align-items:center;gap:20px;padding:26px 0;cursor:pointer;list-style:none;$display;font-weight:650;font-size:28px;letter-spacing:-.02em}
summary::-webkit-details-marker{display:none}summary:focus-visible{outline:3px solid $green;outline-offset:3px;border-radius:8px}
details p{margin:0 0 30px;font-size:20px;line-height:1.55;max-width:600px;color:#33362F}
.plus{transform-box:fill-box;transform-origin:50% 50%;transition:transform .3s $out}details[open] .plus{transform:scaleY(0)}
.end{position:relative;height:760px;overflow:hidden;background:$lime2;text-align:center;padding-top:110px;box-sizing:border-box}
.end h2{font-size:150px;margin-bottom:40px}.end-mascot{position:absolute;left:0;right:0;bottom:-150px;display:flex;justify-content:center}
.foot{display:grid;grid-template-columns:2.2fr 1fr 1fr 1fr;gap:40px;padding:72px 72px 80px;font-size:17px}
.brand{display:flex;align-items:center;gap:12px;$display;font-weight:700;font-size:34px;letter-spacing:-.02em}
.foot p{color:$grey;margin:14px 0 0}.foot b{display:block;margin-bottom:12px}.foot div>a{display:block;padding:6px 0;color:$grey}.foot a:hover{color:$ink;text-decoration:underline;text-underline-offset:4px}
@media (prefers-reduced-motion:reduce){.scenes article+article{display:none}}
""")

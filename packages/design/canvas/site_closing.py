"""The end of the home page: what it costs, the last questions, the way out."""
from site_hero import resting_mascot
from site_pieces import GREEN, LIME, PRODUCTS, downloads, mascot, styled

def prices() -> str:
    places = "".join(f'<i class="play" style="animation-delay:-{(i * 47) % 100 / 25:.2f}s"></i>' for i in range(100))
    return f"""<section class="prices"><div class="trial"><h2>Commencez gratuitement.</h2><p>Passez à Souffle le jour où vous ne pouvez plus vous en passer.</p>{downloads()}</div>
<div class="offers"><article><h4>Gratuit</h4><b>0 €</b><p>Environ 1 000 mots et 30 minutes de réunion par semaine.</p></article>
<article class="main"><h4>Souffle</h4><b>8,99 €<small> par mois</small></b><p>Dictée, correction et réunions. Ou 84,99 € par an.</p></article>
<article class="life"><div><h4>À vie <em>Offre limitée</em></h4><b>199 €</b><p>Une seule fois. 100 places, pas une de plus.</p></div><div class="places">{places}</div></article></div></section>"""


QUESTIONS = [("Il faut parler comme un robot ?", "Surtout pas. Parlez comme à quelqu’un : hésitez, reprenez-vous, changez d’avis. Les virgules et les « euh », c’est son affaire."),
             ("Ça marche dans quelles apps ?", "Là où vous pouvez taper : vos mails, vos messages, vos documents, votre navigateur. Rien à brancher, le texte arrive à votre curseur."),
             ("Et si je parle anglais dans une phrase ?", "Dites « meeting », « deadline » ou « brief », il suit. Vous pouvez aussi dicter en anglais, ou lui demander de traduire."),
             ("Il me faut Internet ?", "Oui. Votre voix est transcrite en ligne, c’est ce qui rend Souffle rapide et précis."),
             ("Et si je ne paie pas ?", "Vous gardez environ 1 000 mots et 30 minutes de réunion par semaine, gratuitement."),
             ("Quel Mac faut-il ? Et Windows ?", "Un Mac avec macOS 14 ou plus récent. Pour Windows, laissez-nous votre adresse : on vous écrit le jour où c’est prêt.")]


def entries(questions: list[tuple[str, str]]) -> str:
    return "".join(f'<details{" open" if i == 0 else ""}><summary>{q}<svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="{GREEN}" stroke-width="2.6" stroke-linecap="round"><path d="M4 12h16"/><path class="plus" d="M12 4v16"/></svg></summary><p>{a}</p></details>' for i, (q, a) in enumerate(questions))


def questions() -> str:
    return f"""<section class="questions"><h2>Vous vous demandez sûrement</h2><div>{entries(QUESTIONS)}</div></section>"""


PAGES = {"Tarifs": "Site-Tarifs.dc.html", "Blog": "Site-Blog.dc.html", "Pourquoi Souffle ?": "Site-Pourquoi.dc.html"}


def link(name: str) -> str:
    return f'<a href="{PAGES[name]}">{name}</a>' if name in PAGES else f"<a href=#>{name}</a>"


def farewell(title: str = "Reposez vos doigts.") -> str:
    """The way out, the same on every page: one sentence, the buttons, the mascot asleep, the footer."""
    products = "".join(f'<a href="{file}">{name}</a>' for name, _text, _drawing, file in PRODUCTS)
    others = "".join(f'<div><b>{head}</b>{"".join(link(name) for name in names)}</div>' for head, *names in (("Souffle", "Pourquoi Souffle ?", "Tarifs", "Blog", "Nouveautés", "Code source"), ("Légal", "Confidentialité", "Conditions", "Mentions légales")))
    return f"""<section class="end"><h2>{title}</h2>{downloads()}<div class="end-mascot">{resting_mascot(520)}</div></section>
<footer class="foot"><div><span class="brand">{mascot(44, feet=False, skin=LIME)}souffle</span><p>Conçu en France.</p></div><div><b>Produits</b>{products}</div>{others}</footer>"""


CLOSING_CSS = styled("""
.prices{padding:150px 72px 150px;display:grid;grid-template-columns:1fr 1.22fr;gap:72px;align-items:center}
.trial p{font-size:23px;margin:26px 0 36px;color:#33362F}.trial .downloads{flex-direction:column;align-items:flex-start}
.offers{display:grid;gap:18px}
.offers article{border-radius:34px;padding:32px 38px;background:#F4F5F1}
.offers b{display:block;margin:4px 0 8px;$display;font-weight:800;font-size:60px;line-height:1.05;letter-spacing:-.034em}.offers b small{margin-left:8px;font-size:24px;font-weight:600;letter-spacing:-.01em}
.offers p{margin:0;font-size:18px}.offers .main{background:$lime;padding:44px 38px}.offers .main b{font-size:92px}
.offers .life{display:flex;justify-content:space-between;align-items:center;gap:30px;background:#fff;box-shadow:inset 0 0 0 2px $ink}
.offers em{margin-left:10px;padding:5px 13px;border-radius:999px;background:$green;color:$lime;font-style:normal;font-size:15px}
.places{display:grid;grid-template-columns:repeat(20,9px);gap:6px 5px}
.places i{width:9px;height:21px;border-radius:5px;background:$lime;transform-origin:50% 100%;animation:place 4s infinite}
@keyframes place{0%,84%,100%{transform:none}90%{transform:translateY(-7px) scaleY(1.1)}95%{transform:scale(1.15,.82)}}
.questions{padding:0 72px 150px;display:grid;grid-template-columns:1fr 1.22fr;gap:72px}.questions h2{font-size:68px}
details{border-top:1.5px solid #E2E5DD}details:last-child{border-bottom:1.5px solid #E2E5DD}
summary{display:flex;justify-content:space-between;align-items:center;gap:20px;padding:26px 0;cursor:pointer;list-style:none;$display;font-weight:650;font-size:28px;letter-spacing:-.02em}
summary::-webkit-details-marker{display:none}summary:focus-visible{outline:3px solid $green;outline-offset:3px;border-radius:8px}
details p{margin:0 0 30px;font-size:20px;line-height:1.55;max-width:600px;color:#33362F}
.plus{transform-box:fill-box;transform-origin:50% 50%;transition:transform .3s $out}details[open] .plus{transform:scaleY(0)}
.end{position:relative;height:760px;overflow:hidden;background:$lime2;box-shadow:0 0 0 100vmax $lime2;clip-path:inset(0 -100vmax);text-align:center;padding-top:110px;box-sizing:border-box}
.end h2{font-size:150px;margin-bottom:40px}.end-mascot{position:absolute;left:0;right:0;bottom:-150px;display:flex;justify-content:center}
.foot{display:grid;grid-template-columns:2.2fr 1fr 1fr 1fr;gap:40px;padding:72px 72px 80px;font-size:17px}
.brand{display:flex;align-items:center;gap:12px;$display;font-weight:700;font-size:34px;letter-spacing:-.02em}
.foot p{color:$grey;margin:14px 0 0}.foot b{display:block;margin-bottom:12px}.foot div>a{display:block;padding:6px 0;color:$grey}.foot a:hover{color:$ink;text-decoration:underline;text-underline-offset:4px}
""")

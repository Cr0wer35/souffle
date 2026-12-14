"""The blog: short answers to what people type in a search engine when writing annoys them, and one article in full."""
from boards import Board
from site_page import product_page
from site_pieces import menu, styled

ARTICLE = "Site-Article.dc.html"
ACCENT = '<b class="accent"><i>E</i><i class="play drop-accent">´</i></b>'
# Sujet, titre, ce que le lecteur saura faire, la couverture.
POSTS = [("Sans fautes", "« a » ou « à » : la règle en dix secondes", "Remplacez par « avait ». Si la phrase tient debout, pas d’accent.", '<span class="play flip">a</span><span class="play flip late">à</span>', "lime"),
         ("Mails", "Le mot d’absence pour l’école, en trois phrases", "Qui, quand, pourquoi. Un modèle à recopier, un autre à dire tout haut.", '<span class="note">Léo sera<br>absent demain.</span>', "pale"),
         ("Réunions", "Un compte rendu que les gens lisent vraiment", "Trois titres, dix lignes. Le reste, personne ne le lira, et c’est normal.", '<span class="lines"><i class="play"></i><i class="play"></i><i class="play"></i></span>', "dark"),
         ("Dicter", "Dicter un mail sans qu’il ait l’air dicté", "Commencez par la fin : ce que vous attendez de l’autre.", '<span class="wave">' + "".join(f'<i class="play" style="--h:{18 + (i * 37) % 80}%;--t:{i}"></i>' for i in range(15)) + "</span>", "dark"),
         ("Sur Mac", "Où se cachent les guillemets « français » ?", "Sous la touche è. On vous montre, et on explique les espaces.", '<span class="quotes"><i class="play">«</i><i class="play">»</i></span>', "lime"),
         ("Sans fautes", "« Comme même » n’existe pas. Quand même !", "Pourquoi on l’entend partout, et l’astuce pour ne plus hésiter.", '<span class="struck-out">comme</span>', "pale")]


def post(subject: str, title: str, text: str, cover: str, look: str) -> str:
    return f'<a class="post" href="#"><div class="cover {look}" aria-hidden="true">{cover}</div><small>{subject}</small><h3>{title}</h3><p>{text}</p></a>'


def front() -> str:
    return f"""<header class="top blog-top">{menu()}<h1>Mieux écrire,<br>sans y passer la soirée.</h1>
<a class="lead-post" href="{ARTICLE}"><div class="cover lime" aria-hidden="true">{ACCENT}</div><div><small>Sur Mac</small><h2>É, À, Ç : les majuscules accentuées sur Mac</h2><p>Une touche, une lettre, et c’est réglé pour la vie.</p><span class="more">Lire l’article <i>→</i></span></div></a></header>"""


def blog_page() -> Board:
    posts = f'<section class="posts">{"".join(post(*p) for p in POSTS)}</section>'
    return product_page("Site-Blog.dc.html", "Le blog", [front(), posts], "Et si vous le disiez ?", CSS, height=3586)


# MARK: - Un article entier

def key(name: str) -> str:
    return f"<kbd>{name}</kbd>"


# Vérifié sur la disposition « Français » de macOS.
TABLE = [("É", ("⇪", "é")), ("È", ("⇪", "è")), ("À", ("⇪", "à")), ("Ç", ("⇪", "ç")), ("Ù", ("⇪", "ù")), ("«", ("⌥", "è")), ("»", ("⌥", "⇧", "è")), ("œ", ("⌥", "o")), ("Œ", ("⌥", "⇧", "o")), ("…", ("⌥", ";"))]


def article() -> str:
    rows = "".join(f'<li><b>{sign}</b><span>{"".join(key(k) for k in keys)}</span></li>' for sign, keys in TABLE)
    return f"""<header class="top article-top">{menu()}<a class="back" href="Site-Blog.dc.html">← Le blog</a><h1>É, À, Ç : les majuscules accentuées sur Mac</h1><small>Mis à jour le 14 décembre 2026. Deux minutes de lecture.</small></header>
<article class="story"><p class="answer">Verrouillez les majuscules avec la touche ⇪, puis tapez votre lettre accentuée comme d’habitude. <b>⇪ puis é donne É.</b></p>
<div class="press" role="img" aria-label="La touche verrouillage majuscules, puis la touche é, donnent É"><kbd class="play lock">⇪</kbd><kbd class="play letter">é</kbd><span class="play result">É</span></div>
<p>La touche Majuscule ⇧ ne suffit pas : sur un clavier français, ⇧ et é donnent un 2. C’est pour ça que tant de gens abandonnent et écrivent « Ecole » ou « A bientôt ».</p>
<h2>Toutes les touches utiles</h2><ul class="signs">{rows}</ul>
<p>Une lettre manque ? Gardez la touche <b>e</b> enfoncée une seconde : dans beaucoup d’apps, le Mac affiche tous ses accents, il reste à choisir.</p>
<h2>Faut-il vraiment les mettre ?</h2><p>Oui. L’Académie française les recommande, et parfois l’accent change tout :</p>
<div class="headline"><span>UN POLICIER TUE</span><span>UN POLICIER TU<b class="play">É</b></span></div>
<h2>Ou ne plus y penser du tout</h2><p>Avec Souffle, vous dites « à bientôt à l’école » et il écrit « À bientôt à l’école », accents compris. Vous tapez plutôt au clavier ? La correction en direct les remet pour vous.</p>
<p><a class="more" href="Site-Dictee.dc.html">Voir la dictée <i>→</i></a></p></article>
<section class="next"><h2>À lire ensuite</h2><div>{post(*POSTS[4])}{post(*POSTS[0])}</div></section>"""


def article_page() -> Board:
    return product_page(ARTICLE, "Un article du blog", [article()], "Et si vous le disiez ?", CSS, height=4842)


CSS = styled("""
.blog-top h1{margin:0;padding:76px 72px 64px;$display;font-weight:800;font-size:132px;line-height:.95;letter-spacing:-.042em}
.lead-post{display:grid;grid-template-columns:1.35fr 1fr;gap:64px;align-items:center;margin:0 24px;padding-right:48px}.lead-post .cover{height:600px;border-radius:56px}.lead-post h2{font-size:64px;margin:14px 0 22px}.lead-post p{margin:0;font-size:23px;line-height:1.45}
.cover{position:relative;height:320px;border-radius:40px;overflow:hidden;display:grid;place-items:center;$display;font-weight:800;letter-spacing:-.04em;line-height:1;transition:transform .45s $out}.post:hover .cover,.lead-post:hover .cover{transform:scale(.982)}
.cover.lime{background:$lime}.cover.pale{background:#F0FBDD}.cover.dark{background:$green;color:$lime}
.accent{position:relative;top:.07em;font-size:500px}.accent i{font-style:normal}.drop-accent{position:absolute;left:.1em;top:-.12em;color:#fff;animation:drop 6s infinite both}
@keyframes drop{0%,10%{transform:translateY(-1.1em) rotate(-30deg);animation-timing-function:cubic-bezier(.5,0,.9,.5)}18%{transform:translateY(.05em) rotate(4deg);animation-timing-function:ease-out}23%{transform:translateY(-.07em) rotate(-4deg);animation-timing-function:ease-in}28%,90%{transform:none;animation-timing-function:cubic-bezier(.6,0,.9,.4)}100%{transform:translateY(-1.1em) rotate(-30deg)}}
.posts{display:grid;grid-template-columns:repeat(3,1fr);gap:84px 28px;padding:120px 48px 0}.post{display:block}.posts+.end,.next+.end{margin-top:150px}
.post small,.lead-post small{display:block;margin-top:24px;font-size:16px;font-weight:600;color:#4E7A14}.post h3{font-size:34px;line-height:1.08;margin:8px 0 10px;text-wrap:balance}.post p{margin:0;font-size:18px;line-height:1.5;color:#33362F}
.flip{grid-area:1/1;font-size:280px;margin-top:-.16em;animation:flip 6s infinite both}.flip.late{animation-delay:-3s}@keyframes flip{0%{opacity:0;transform:translateY(60%) rotate(12deg);animation-timing-function:$out}9%,46%{opacity:1;transform:none;animation-timing-function:ease-in}52%,100%{opacity:0;transform:translateY(-50%) rotate(-10deg)}}
.note{background:#fff;padding:30px 38px 34px;border-radius:26px;font-size:40px;line-height:1.12;rotate:-4deg;box-shadow:0 26px 50px -22px rgba(25,46,5,.45)}
.lines{display:grid;gap:20px;width:62%}.lines i{height:30px;border-radius:15px;background:$lime;transform-origin:0 50%;animation:line 6s infinite both}.lines i:nth-child(2){width:78%;animation-delay:.25s;background:$lime2}.lines i:nth-child(3){width:46%;animation-delay:.5s}@keyframes line{0%{transform:scaleX(0);animation-timing-function:$out}14%,88%{transform:none;opacity:1}96%,100%{transform:none;opacity:0}}
.wave{display:flex;align-items:center;gap:11px;height:190px}.wave i{width:14px;height:var(--h);border-radius:7px;background:$lime;animation:voice .9s ease-in-out infinite alternate;animation-delay:calc(var(--t)*-.23s)}
.quotes{display:flex;gap:70px;font-size:230px;margin-top:-.2em}.quotes i{font-style:normal;animation:open-quotes 5s ease-in-out infinite}.quotes i+i{animation-name:close-quotes}@keyframes open-quotes{50%{transform:translateX(-34px)}}@keyframes close-quotes{50%{transform:translateX(34px)}}
.struck-out{font-size:108px;text-decoration:line-through;text-decoration-thickness:14px;text-decoration-color:$lime}
.article-top{max-width:980px;margin:0 auto;padding-top:150px}.article-top .nav{left:50%;right:auto;width:1440px;margin-left:-720px;box-sizing:border-box}.article-top h1{margin:26px 0 24px;$display;font-weight:800;font-size:104px;line-height:.98;letter-spacing:-.04em;text-wrap:balance}.article-top small{font-size:17px;color:$grey}.back{font-size:18px;font-weight:600}
.story{max-width:980px;margin:64px auto 0;font-size:22px;line-height:1.6}.story>p{max-width:720px;margin:0 0 26px}.story h2{font-size:52px;margin:84px 0 26px}.story .answer{max-width:none;$display;font-weight:600;font-size:40px;line-height:1.25;letter-spacing:-.024em}.answer b{display:inline-block;background:$lime;border-radius:.2em;padding:0 .16em;font-weight:750}
.press{display:flex;justify-content:center;align-items:center;gap:28px;height:420px;margin:52px 0 56px;border-radius:48px;background:#F0FBDD}.press kbd{width:150px;height:140px;border-radius:34px;font-size:60px;background:#fff;box-shadow:0 12px 0 #C9D6B4;animation:lock 6s infinite}.press .letter{animation-name:letter}
.press .result{$display;font-weight:800;font-size:250px;line-height:1;margin-left:44px;margin-top:-.12em;animation:result 6s infinite both}
@keyframes lock{0%,8%{transform:none;box-shadow:0 12px 0 #C9D6B4;background:#fff}12%,88%{transform:translateY(9px);box-shadow:0 3px 0 #64AB0C;background:$lime}94%,100%{transform:none;background:#fff}}
@keyframes letter{0%,22%,32%,100%{transform:none;box-shadow:0 12px 0 #C9D6B4}26%{transform:translateY(11px);box-shadow:0 1px 0 #C9D6B4}}
@keyframes result{0%,25%{opacity:0;transform:scale(.3) rotate(-20deg);animation-timing-function:cubic-bezier(.3,1.6,.5,1)}33%,88%{opacity:1;transform:none}94%,100%{opacity:0;transform:scale(.9)}}
.signs{list-style:none;margin:0 0 34px;padding:0;display:grid;grid-template-columns:repeat(2,1fr);column-gap:56px}.signs li{display:flex;justify-content:space-between;align-items:center;padding:18px 0;border-top:1.5px solid #E2E5DD}.signs b{$display;font-weight:750;font-size:52px;line-height:1}.signs kbd{animation:none;min-width:58px;height:52px;border-radius:15px;font-size:23px;margin-left:9px;background:#F4F5F1;box-shadow:0 4px 0 #D5D8CF}
.headline{display:grid;gap:14px;margin:36px 0 0;$display;font-weight:800;font-size:88px;line-height:1.1;letter-spacing:-.035em}.headline b{display:inline-block;font-weight:800;background:$lime;border-radius:.16em;padding:0 .08em;animation:hint 4s infinite}@keyframes hint{0%,60%,100%{transform:none}70%{transform:translateY(-12px) rotate(6deg)}82%{transform:none}}
.next{padding:130px 48px 0}.next h2{font-size:68px;margin:0 0 44px}.next>div{display:grid;grid-template-columns:1fr 1fr;gap:28px}
""")

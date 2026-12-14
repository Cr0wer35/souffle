"""« Pourquoi Souffle ? », reached from the footer only: a letter from the person who made it, and what the name says."""
from boards import Board
from site_hero import resting_mascot
from site_page import product_page
from site_pieces import mascot, menu, styled
from site_sections import swap


def letter() -> str:
    """Only what Mathis said of himself (14/12/2026); anything added to it waits for his answer."""
    return f"""<header class="top why-top">{menu()}<h1>Je suis dyslexique.<br>J’écris toute la journée.</h1></header>
<section class="letter"><div class="writer">{mascot(400)}</div><div><p class="big">Des fautes d’orthographe, j’en fais beaucoup. Et mon métier me demande d’écrire et de parler du matin au soir.</p>
<p>Parler ne m’a jamais posé de problème. C’est entre la tête et le clavier que ça coince : on cherche un mot, on doute d’un accord, on relit, on efface. Et à la fin, on écrit moins bien que ce qu’on pense.</p>
<p>Alors j’ai fabriqué l’outil qui me manquait. Je parle, il écrit, et les fautes ne sont plus mon affaire.</p>
<p>Je l’ai fait pour moi. Mais il n’y a pas besoin d’être dyslexique pour en avoir assez de se battre avec un clavier.</p><p class="signed">Mathis</p></div></section>"""


def meanings() -> str:
    """« Souffler » says three things in French, and the product does the three."""
    return f"""<section class="sec panel senses"><h2>Souffler, en français, ça veut dire trois choses.</h2><div>
<article><div class="scene-of"><span class="play breath">pssst</span><span class="play breath">pssst</span></div><h3>Parler tout bas.</h3><p>Pas besoin de déclamer. Parlez comme à quelqu’un assis à côté de vous.</p></article>
<article><div class="scene-of hint-of">{swap("sa va", "ça va", 0)}</div><h3>Donner la réponse.</h3><p>Comme le copain du rang d’à côté, celui qui savait comment ça s’écrit.</p></article>
<article><div class="scene-of">{resting_mascot(250)}</div><h3>Faire une pause.</h3><p>Le temps que vous ne passez plus à taper et à relire. Il est à vous.</p></article></div></section>"""


VOWS = [("Rester simple.", "Une touche, on parle, c’est écrit. Si un jour il faut un mode d’emploi, c’est que je me suis trompé."),
        ("Penser en français.", "Nos accents, nos guillemets, nos tournures. Pas une traduction d’un outil fait pour l’anglais."),
        ("Ne rien cacher.", "Le code est ouvert à tous. Pas de publicité, et vos données ne sont pas à vendre.")]


def vows() -> str:
    rows = "".join(f"<li><h3>{title}</h3><p>{text}</p></li>" for title, text in VOWS)
    return f'<section class="sec vows"><h2>Ce que je me suis promis</h2><ul>{rows}</ul></section>'


def why_page() -> Board:
    return product_page("Site-Pourquoi.dc.html", "Pourquoi Souffle ?", [letter(), meanings(), vows()], "À vous de souffler.", CSS, height=4263)


CSS = styled("""
.why-top h1{margin:0;padding:96px 72px 0;$display;font-weight:800;font-size:128px;line-height:.97;letter-spacing:-.042em}
.letter{display:grid;grid-template-columns:1fr 1.9fr;gap:72px;padding:88px 72px 0;align-items:end}.writer{display:flex;justify-content:center;padding-bottom:20px}
.letter p{margin:0 0 26px;max-width:720px;font-size:24px;line-height:1.6;letter-spacing:-.012em;text-wrap:pretty}.letter .big{max-width:none;margin-bottom:44px;$display;font-weight:650;font-size:48px;line-height:1.18;letter-spacing:-.028em;text-wrap:balance}
.letter .signed{margin:40px 0 0;$display;font-weight:750;font-size:34px;letter-spacing:-.025em}
.senses{background:$lime}.senses h2{max-width:1000px;margin-bottom:60px}.senses>div{display:grid;grid-template-columns:repeat(3,1fr);gap:24px}.senses h3{font-size:42px;margin:30px 0 10px}.senses p{margin:0;font-size:20px;line-height:1.5;max-width:340px}
.scene-of{position:relative;height:300px;border-radius:36px;background:#fff;overflow:hidden;display:flex;align-items:center;justify-content:center}.scene-of svg{position:absolute;bottom:-74px}
.breath{position:absolute;left:36px;top:150px;$display;font-weight:650;font-size:52px;letter-spacing:-.02em;color:$green;animation:breath 5s infinite both}.breath+.breath{animation-delay:-2.5s}
@keyframes breath{0%{opacity:0;transform:translate(-30px,30px) scale(.4);animation-timing-function:ease-out}25%{opacity:1}100%{opacity:0;transform:translate(190px,-90px) scale(1.5) rotate(-8deg)}}
.hint-of{$display;font-weight:750;font-size:84px;letter-spacing:-.035em}
.vows h2{margin-bottom:56px}.vows ul{list-style:none;margin:0;padding:0}.vows li{display:grid;grid-template-columns:1fr 1.2fr;gap:56px;align-items:baseline;padding:38px 0;border-top:1.5px solid #E2E5DD}.vows h3{margin:0;font-size:52px}.vows p{margin:0;font-size:23px;line-height:1.5}
""")

"""« Pourquoi Souffle ? », reached from the footer only: a letter from the person who made it, and what the name says."""
from boards import Board
from site_hero import resting_mascot
from site_page import product_page
from site_pieces import mascot, menu, styled
from site_sections import swap


def letter() -> str:
    """Mathis's own answers (14/12/2026), tidied up. Nothing about him is added that he did not say."""
    return f"""<header class="top why-top">{menu()}<h1>Je suis dyslexique.<br>J’écris toute la journée.</h1></header>
<section class="letter"><div class="writer">{mascot(400)}</div><div><p class="big">À l’école, je faisais beaucoup de fautes et je n’aimais pas du tout écrire. Des fautes, j’en fais encore aujourd’hui.</p>
<p>Ce que je pense, je sais le dire. Le plus long, c’est de le faire comprendre au clavier : je ne trouve pas les bons mots.</p>
<p>J’ai essayé ce qui existait. Je pouvais dicter, mais dès que je reprenais le clavier, plus personne ne corrigeait mes fautes. Et les correcteurs du Mac ne me suffisaient pas.</p>
<p>J’en avais marre. Je me répétais qu’il fallait que je construise cet outil, alors je l’ai construit. Avant tout pour moi. Aujourd’hui, je gagne un temps fou.</p>
<p>Et je me suis dit que je n’étais sûrement pas le seul. Il y a les dyslexiques, ceux qui n’aiment pas le clavier, ceux qui veulent gagner du temps, ceux qui veulent corriger leurs fautes. Un peu tout le monde, en fait.</p><p class="signed">Mathis</p></div></section>"""


def meanings() -> str:
    """« Souffler » says three things in French, and the product does the three."""
    return f"""<section class="sec panel senses"><h2>Souffler, en français, ça veut dire trois choses.</h2><div>
<article><div class="scene-of"><span class="play breath">pssst</span><span class="play breath">pssst</span></div><h3>Parler tout bas.</h3><p>Pas besoin de déclamer. Parlez comme à quelqu’un assis à côté de vous.</p></article>
<article><div class="scene-of hint-of">{swap("sa va", "ça va", 0)}</div><h3>Donner la réponse.</h3><p>Comme le copain du rang d’à côté, celui qui savait comment ça s’écrit.</p></article>
<article><div class="scene-of">{resting_mascot(250)}</div><h3>Faire une pause.</h3><p>Le temps que vous ne passez plus à taper et à relire. Il est à vous.</p></article></div></section>"""


VOWS = [("Qu’il ne fasse jamais de fautes.", "C’est ma mission. Il en reste encore, alors je l’améliore sans arrêt."),
        ("Qu’il pense en français.", "Notre grammaire, nos accents, nos pièges. Je veux en faire l’outil le plus complet pour notre langue."),
        ("Qu’il soit ouvert à tous.", "Le code est public. Si vous voulez l’utiliser ou l’améliorer de votre côté, vous pouvez.")]


def vows() -> str:
    rows = "".join(f"<li><h3>{title}</h3><p>{text}</p></li>" for title, text in VOWS)
    return f'<section class="sec vows"><h2>Ce que je me suis promis</h2><ul>{rows}</ul></section>'


def why_page() -> Board:
    return product_page("Site-Pourquoi.dc.html", "Pourquoi Souffle ?", [letter(), meanings(), vows()], "À vous de souffler.", CSS, height=4444)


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
.vows h2{margin-bottom:56px}.vows ul{list-style:none;margin:0;padding:0}.vows li{display:grid;grid-template-columns:1.2fr 1fr;gap:56px;align-items:baseline;padding:38px 0;border-top:1.5px solid #E2E5DD}.vows h3{margin:0;font-size:52px}.vows p{margin:0;font-size:23px;line-height:1.5}
""")

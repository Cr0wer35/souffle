"""The top of the home page: the mascot breathes in loose words, and blows out messages ready to send."""
from site_pieces import DISPLAY, GREEN, LIME, LIME_200, SECONDARY, downloads, icon, menu, styled

BEAT = 4  # seconds: one phrase in, one message out
TURN = 12  # the three phrases; the page opens in the middle of the loop, never empty
MOUTH = (706, 596)
# What is said, word by word (text, x, y, tilt, size), then what is written. A word marked « - » is dropped, never swallowed.
PHRASES = [
    ([("-euh", 96, 372, -10, 46), ("bonjour Claire", 190, 424, 4, 54), ("on se voit", 60, 520, -5, 58), ("-mardi", 392, 520, 7, 46),
      ("-non", 70, 640, 9, 44), ("jeudi", 226, 620, -4, 66), ("à quatorze heures", 120, 738, 3, 44)],
     ("mail", "Mail", "Bonjour Claire,<br>On se voit jeudi à 14 h ?", 930, 372, 2)),
    ([("-du coup", 70, 400, 6, 48), ("j’ai dix minutes", 150, 470, -4, 52), ("de retard", 80, 560, 4, 60), ("-enfin", 420, 590, -9, 42),
      ("commencez", 150, 668, -5, 58), ("sans moi", 330, 742, 5, 48)],
     ("slack", "Slack", "J’ai 10 minutes de retard,<br>commencez sans moi", 980, 512, -2)),
    ([("-alors", 110, 384, 8, 44), ("acheter du pain", 150, 440, -3, 54), ("rappeler Léa", 70, 556, 5, 58), ("-et puis", 410, 556, -8, 44),
      ("réserver", 150, 664, -6, 62), ("le train", 360, 730, 4, 52)],
     ("notes", "Notes", "• Acheter du pain<br>• Rappeler Léa<br>• Réserver le train", 1010, 668, 1.5)),
]

PHONE_MOUTH = (195, 646)
PHONE_PHRASES = [
    ([("-euh", 24, 424, -8, 26), ("bonjour Claire", 112, 440, 3, 31), ("on se voit", 18, 494, -4, 31), ("-mardi", 262, 500, 7, 26), ("jeudi", 22, 572, -6, 36), ("14 heures", 262, 580, 5, 27)],
     ("mail", "Mail", "Bonjour Claire,<br>On se voit jeudi à 14 h ?", 62, 738, 2)),
    ([("-du coup", 28, 420, 5, 27), ("j’ai dix minutes", 118, 452, -3, 30), ("de retard", 22, 520, 4, 32), ("-enfin", 286, 520, -8, 26), ("commencez", 8, 600, -5, 27), ("sans moi", 272, 596, 5, 28)],
     ("slack", "Slack", "J’ai 10 minutes de retard,<br>commencez sans moi", 44, 742, -2)),
    ([("-alors", 24, 424, 7, 26), ("acheter du pain", 116, 440, -3, 30), ("rappeler Léa", 14, 506, 4, 30), ("-et puis", 276, 504, -8, 25), ("réserver", 12, 588, -6, 31), ("le train", 278, 586, 5, 30)],
     ("notes", "Notes", "• Acheter du pain<br>• Rappeler Léa<br>• Réserver le train", 84, 728, 1.5)),
]


def breathing_mascot(height: int) -> str:
    """It leans to the words, swells, then blows. One turn lasts one beat."""
    return (f'<svg viewBox="-60 -20 120 180" height="{height}" style="overflow:visible;display:block" aria-hidden="true">'
            f'<ellipse class="play shade" cx="0" cy="154" rx="36" ry="5" fill="{GREEN}" opacity=".14"/>'
            f'<g class="play gulp"><rect x="-32" y="0" width="64" height="150" rx="32" fill="{LIME}"/>'
            f'<ellipse class="play cheeks" cx="0" cy="84" rx="31" ry="54" fill="{LIME}"/><ellipse cx="-16" cy="26" rx="6" ry="13" fill="#fff" opacity=".45"/>'
            f'<g class="play look"><g class="play blink"><ellipse cx="-12" cy="50" rx="6.5" ry="9" fill="#141414"/><ellipse cx="12" cy="50" rx="6.5" ry="9" fill="#141414"/>'
            f'<circle cx="-10" cy="46" r="2.3" fill="#fff"/><circle cx="14" cy="46" r="2.3" fill="#fff"/></g><ellipse class="play mouth" cx="0" cy="73" rx="8" ry="9" fill="#141414"/></g></g></svg>')


def resting_mascot(height: int) -> str:
    """Eyes closed, breathing slowly."""
    return (f'<svg viewBox="-60 -20 120 180" height="{height}" style="overflow:visible;display:block" aria-hidden="true"><g class="play rest"><rect x="-32" y="0" width="64" height="150" rx="32" fill="{LIME}"/>'
            f'<ellipse cx="-16" cy="26" rx="6" ry="13" fill="#fff" opacity=".45"/><g fill="none" stroke="#141414" stroke-width="4" stroke-linecap="round"><path d="M-19 50q7 6 14 0M5 50q7 6 14 0"/><path d="M-6 68q6 5 12 0"/></g></g></svg>')


def loose_words(phrases: list, mouth: tuple[int, int], size_of_icon: int) -> str:
    """The words fly to the mouth; the message comes out of it."""
    words, cards = "", ""
    for beat, (said, (app, label, text, x, y, tilt)) in enumerate(phrases):
        for i, (word, left, top, turn, size) in enumerate(said):
            lost = word.startswith("-")
            words += (f'<span class="play {"lost" if lost else "word"} b{beat}" style="left:{left}px;top:{top}px;font-size:{size}px;--r:{turn}deg;--x:{mouth[0] - left - size * len(word) * .25:.0f}px;'
                      f'--y:{mouth[1] - top - size * .6:.0f}px;animation-delay:{beat * BEAT + i * .05 - TURN:.2f}s">{word.lstrip("-")}</span>')
        cards += (f'<div class="play card" style="left:{x}px;top:{y}px;--r:{tilt}deg;--x:{mouth[0] - x - 2 * size_of_icon}px;--y:{mouth[1] - y - size_of_icon}px;animation-delay:{beat * BEAT - TURN}s">{icon(app, size_of_icon)}'
                  f'<div><b>{label}</b><p>{text}</p></div></div>')
    return words + cards


def stream(paths: tuple, wind: str, width: int, height: int) -> str:
    ribbons = "".join(f'<path d="{d}" stroke="{colour}" stroke-width="{thick}"/>' for d, colour, thick in paths)
    return f'<svg viewBox="0 0 {width} {height}" width="{width}" height="{height}" fill="none" stroke-linecap="round" class="layer">{ribbons}<g stroke="{LIME}" stroke-width="9">{wind}</g></svg>'


def hero() -> str:
    wind = "".join(f'<path class="play wind" d="M{x} {y}C{x + 90} {y - bend} {x + 190} {y + bend} {x + 300} {y - bend * 2}" style="animation-delay:{d}s"/>'
                   for x, y, bend, d in ((800, 560, 22, 0), (810, 596, -14, .08), (800, 636, -30, .14)))
    ribbons = (("M-1300 560C-800 600 -380 480 -60 420C260 360 420 620 706 596C1000 570 1120 430 1500 410C1880 390 2200 500 2800 470", "#F1FDDC", 96), ("M-1300 640C-800 640 -360 780 -60 800C240 820 460 640 706 596C980 552 1180 760 1500 770C1820 780 2200 640 2800 660", "#F1FDDC", 78),
               ("M-1300 600C-800 560 -320 640 -60 600C200 560 420 606 706 596C1000 586 1180 600 1500 560C1820 520 2200 620 2800 580", LIME_200, 40))
    phone_ribbons = (("M-40 430C60 420 110 560 195 640C270 710 330 700 430 690", "#F1FDDC", 64), ("M430 420C330 440 250 540 195 640C150 730 60 800 -40 800", "#F1FDDC", 52))
    return f"""<header class="hero">{menu()}
<div class="wide">{stream(ribbons, wind, 1440, 900)}{loose_words(PHRASES, MOUTH, 60)}</div>
<div class="phone">{stream(phone_ribbons, "", 390, 880)}{loose_words(PHONE_PHRASES, PHONE_MOUTH, 40)}</div>
<div class="hero-mascot">{breathing_mascot(430)}</div>
<h1>Parlez en vrac.<br>Souffle met au propre.</h1>
<div class="hero-get">{downloads()}<span>Gratuit pour commencer, sans carte bancaire.</span></div></header>"""


HERO_CSS = styled("""
.hero{position:relative;height:940px;overflow:visible clip}
.hero:has(.products:hover),.hero:has(.products:focus-within){z-index:2}
.layer{position:absolute;left:0;top:0;overflow:visible}
.hero h1{position:absolute;left:0;right:0;top:112px;margin:0;text-align:center;$display;font-weight:800;font-size:104px;line-height:1;letter-spacing:-.034em}
.hero-mascot{position:absolute;left:563px;top:386px}
.hero-get{position:absolute;left:0;right:0;bottom:32px;display:flex;flex-direction:column;align-items:center;gap:12px;font-size:16px;color:$grey}
.word,.lost{position:absolute;white-space:nowrap;$display;font-weight:650;letter-spacing:-.02em;line-height:1.2;color:$green;transform:rotate(var(--r));animation:12s infinite both}
.lost{color:#7E9A5F;font-weight:500}
.word{animation-name:word}.lost{animation-name:lost}
@keyframes word{0%{opacity:0;transform:translate(-40px,20px) rotate(var(--r)) scale(.7);animation-timing-function:$out}5%{opacity:1;transform:rotate(var(--r))}11%{opacity:1;transform:translate(8px,-5px) rotate(calc(var(--r)*.4));animation-timing-function:cubic-bezier(.7,0,.9,.5)}17%{opacity:1;transform:translate(var(--x),var(--y)) rotate(0) scale(.12)}17.2%,100%{opacity:0;transform:translate(var(--x),var(--y)) scale(.1)}}
@keyframes lost{0%{opacity:0;transform:translate(-40px,20px) rotate(var(--r)) scale(.7);animation-timing-function:$out}5%{opacity:1;transform:rotate(var(--r))}11%{opacity:1;transform:rotate(var(--r));animation-timing-function:cubic-bezier(.5,0,.9,.6)}20%{opacity:0;transform:translate(-14px,240px) rotate(calc(var(--r)*5))}100%{opacity:0;transform:translate(-14px,240px)}}
.card{position:absolute;display:flex;gap:18px;align-items:flex-start;padding:20px 30px 22px 20px;border-radius:26px;background:#fff;box-shadow:0 26px 60px -18px rgba(25,46,5,.32),0 2px 5px rgba(25,46,5,.08);transform:rotate(var(--r));animation:card 12s infinite both}
.card b{font-size:15px;color:$grey;font-weight:550}.card p{margin:0;font-size:22px;line-height:1.4;letter-spacing:-.01em;white-space:nowrap}.card img{flex:none}
@keyframes card{0%,20.5%{opacity:0;transform:translate(var(--x),var(--y)) scale(.06) rotate(-30deg);animation-timing-function:$out}21%{opacity:1}29%,94%{opacity:1;transform:rotate(var(--r));animation-timing-function:ease-in}99%,100%{opacity:0;transform:translate(60px,-10px) rotate(var(--r))}}
.gulp,.cheeks,.shade,.mouth{transform-box:fill-box}
.gulp{transform-origin:50% 100%;animation:gulp 4s infinite}
@keyframes gulp{0%{transform:none;animation-timing-function:ease-in-out}24%{transform:rotate(-9deg) scale(.95,1.05);animation-timing-function:ease-in-out}50%{transform:rotate(-12deg) scale(.96,1.05);animation-timing-function:cubic-bezier(.3,0,.2,1)}59%{transform:rotate(-3deg) scale(1.16,.9);animation-timing-function:cubic-bezier(.6,0,.2,1)}66%{transform:rotate(12deg) scale(.93,1.07);animation-timing-function:ease-out}80%{transform:rotate(7deg) scale(.98,1.02);animation-timing-function:ease-in-out}100%{transform:none}}
.cheeks{transform-origin:50% 50%;animation:cheeks 4s cubic-bezier(.4,0,.2,1) infinite}
@keyframes cheeks{0%,49%{transform:none}59%{transform:scaleX(1.36)}66%,100%{transform:none}}
.look{animation:look 4s cubic-bezier(.5,0,.2,1) infinite}
@keyframes look{0%{transform:none}10%,52%{transform:translate(-9px,-1px)}64%,84%{transform:translate(10px,-2px)}100%{transform:none}}
.mouth{transform-origin:50% 50%;animation:mouth 4s cubic-bezier(.5,0,.2,1) infinite}
@keyframes mouth{0%{transform:scale(.8,.45)}14%{transform:scale(.9,.8)}34%,51%{transform:scale(1.4,1.45)}56%,60%{transform:scale(.45,.14)}65%,74%{transform:scale(.8,.95)}88%,100%{transform:scale(.8,.45)}}
.rest{transform-box:fill-box;transform-origin:50% 100%;animation:rest 5s ease-in-out infinite}
@keyframes rest{50%{transform:rotate(3deg) scale(1.05,.955)}}
.shade{transform-origin:50% 50%;animation:shade 4s infinite}
@keyframes shade{0%,50%,100%{transform:none}59%{transform:scaleX(1.18)}66%{transform:scaleX(.92)}}
.wind{stroke-dasharray:150 500;stroke-dashoffset:160;animation:wind 4s infinite both}
@keyframes wind{0%,61%{stroke-dashoffset:160;animation-timing-function:$out}82%,100%{stroke-dashoffset:-330}}
@media (prefers-reduced-motion:reduce){.lost,.wind,.b1,.b2{display:none}}
""")

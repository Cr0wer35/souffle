"""Three ways to open the home page, to choose one before the site is drawn. Each is one idea, at full size, in a loop."""
import random

from boards import Board, INK, SECONDARY
from site_pieces import DISPLAY, GREEN, LIME, LIME_200, LIME_300, icon, mascot, menu, page

DOWNLOAD = '<a href="#" class="get">Télécharger pour Mac</a>'


def note(colour: str) -> str:
    return f'<span style="color:{colour};font-size:16px;line-height:1.4">15 jours complets, sans carte.<br>Puis gratuit, ou 8,99 € par mois.</span>'


# MARK: - A. Le curseur : la page entière est un champ où la phrase s'écrit

def cursor() -> Board:
    wave = "".join(f'<i class="play" style="animation-delay:-{(i * 37) % 90 / 100:.2f}s;height:{8 + (i * 13) % 24}px"></i>' for i in range(17))
    said = ["euh", "on se voit", "jeudi", "non", "vendredi", "à quatorze heures", "et tu préviens Claire"]
    spoken = "".join(f'<span class="play say{" gone" if w in ("euh", "jeudi", "non") else ""}" style="--i:{i}">{w}</span> ' for i, w in enumerate(said))
    body = f"""{menu(mark="#fff")}
<h1 style="position:absolute;left:48px;top:150px;margin:0;{DISPLAY};font-weight:800;font-size:216px;line-height:.86;letter-spacing:-.035em;color:{INK}">Parlez,<br><span class="line"><span class="play type"><span>c’est écrit</span></span><span class="play cursor">{mascot(206, "blow", feet=False, skin="#fff")}<i class="play air a1"></i><i class="play air a2"></i><i class="play air a3"></i></span></span></h1>
<div style="position:absolute;left:48px;right:48px;bottom:48px;height:268px;display:grid;grid-template-columns:1fr 1.08fr;gap:0">
<div style="padding:36px 40px;background:{GREEN};color:#fff;border-radius:34px 0 0 34px;display:flex;flex-direction:column;justify-content:space-between">
<div style="font-size:31px;line-height:1.32;font-weight:450;letter-spacing:-.015em;max-width:560px">{spoken}</div>
<div style="display:flex;align-items:center;gap:18px"><span class="play key">fn</span><span class="wave">{wave}</span></div></div>
<div style="padding:36px 40px;background:#fff;border-radius:0 34px 34px 0;display:flex;flex-direction:column;justify-content:space-between">
<div class="play out" style="{DISPLAY};font-weight:600;font-size:38px;line-height:1.18;letter-spacing:-.025em">On se voit vendredi à 14 h.<br>Tu préviens Claire ?</div>
<div style="display:flex;align-items:center;gap:22px">{DOWNLOAD}{note(SECONDARY)}</div></div></div>"""
    css = f"""
.line{{display:flex;align-items:flex-end;height:216px}}
.type{{overflow:hidden;white-space:nowrap;max-width:900px;padding:0 .02em .2em 0;margin-bottom:-.2em;animation:type 9s cubic-bezier(.3,0,.3,1) infinite}}
@keyframes type{{0%{{max-width:0}}24%,94%{{max-width:900px}}100%{{max-width:0}}}}
.cursor{{position:relative;margin:0 0 4px 18px;flex:none}}
.blow{{transform-box:fill-box;transform-origin:50% 50%;animation:blow 2.4s ease-in-out infinite}}
@keyframes blow{{50%{{transform:scale(1.25,.8)}}}}
.air{{position:absolute;left:92px;top:78px;width:26px;height:26px;border-radius:50%;background:#fff;animation:air 2.4s cubic-bezier(.16,1,.3,1) infinite}}
.a2{{animation-delay:.5s;width:38px;height:38px}}.a3{{animation-delay:1s;width:20px;height:20px}}
@keyframes air{{0%{{transform:scale(.3);opacity:0}}15%{{opacity:.95}}100%{{transform:translate(170px,-46px) scale(1.5);opacity:0}}}}
.say{{display:inline-block;animation:say 9s cubic-bezier(.16,1,.3,1) infinite;animation-delay:calc(var(--i)*.34s)}}
@keyframes say{{0%{{opacity:0;transform:translateY(16px);filter:blur(6px)}}7%,84%{{opacity:1;transform:none;filter:none}}90%,100%{{opacity:0}}}}
.gone{{color:{LIME_300};position:relative}}
.gone:after{{content:"";position:absolute;left:-2px;right:-2px;top:54%;height:3px;border-radius:2px;background:{LIME};transform-origin:0 50%;animation:strike 9s cubic-bezier(.16,1,.3,1) infinite}}
@keyframes strike{{0%,34%{{transform:scaleX(0)}}40%,100%{{transform:scaleX(1)}}}}
.key{{width:62px;height:56px;border-radius:14px;display:grid;place-items:center;font-weight:650;font-size:20px;color:{INK};background:{LIME_200};animation:key 9s infinite}}
@keyframes key{{0%,40%{{background:{LIME_300};transform:translateY(4px);box-shadow:0 0 0 #0b1602}}43%,97%{{background:#fff;transform:none;box-shadow:0 5px 0 #0b1602}}}}
.wave{{display:flex;align-items:center;gap:5px;height:40px}}
.wave i{{width:5px;border-radius:3px;background:{LIME};animation:wave .9s ease-in-out infinite alternate}}
@keyframes wave{{to{{transform:scaleY(.3)}}}}
.out{{animation:out 9s cubic-bezier(.16,1,.3,1) infinite}}
@keyframes out{{0%,41%{{clip-path:inset(0 100% 0 0)}}56%,93%{{clip-path:inset(0 -2% 0 0);opacity:1}}97%,100%{{clip-path:inset(0 -2% 0 0);opacity:0}}}}
@media (prefers-reduced-motion:reduce){{.air{{display:none}}}}"""
    return page("Site-A-Curseur.dc.html", "A · Le curseur : la page s’écrit", body, css, LIME)


# MARK: - B. Le courant : les mots entrent en vrac, ressortent rangés dans les apps

def stream() -> Board:
    words = [("euh", 190, 440, -9, 40), ("du coup", 70, 330, 6, 46), ("le devis", 60, 560, 4, 58), ("signé", 290, 470, -7, 64), ("jeudi", 120, 690, 8, 50),
             ("non pardon", 250, 610, -5, 38), ("demain matin", 60, 800, -3, 54), ("voilà", 380, 770, 10, 40), ("je te", 480, 660, -12, 44), ("renvoie", 300, 345, 5, 50)]
    loose = "".join(f'<span class="play word" style="left:{x}px;top:{y}px;font-size:{size}px;--r:{r}deg;--x:{620 - x}px;--y:{560 - y}px;animation-delay:{-i * .8:.1f}s">{w}</span>' for i, (w, x, y, r, size) in enumerate(words))
    cards = [("mail", "Mail", "Bonjour Claire,<br>je vous renvoie le devis signé<br>demain matin.<br>Bonne journée,", 920, 318, 2),
             ("slack", "Slack", "Je te renvoie le devis<br>signé demain matin", 985, 540, -2),
             ("notes", "Notes", "• Devis : à renvoyer signé<br>• Demain matin", 900, 706, 1.5)]
    windows = "".join(f'<div class="play card" style="left:{x}px;top:{y}px;--r:{r}deg;animation-delay:{i * .55:.2f}s">{icon(name, 64)}<div><b style="font-size:15px;color:{SECONDARY};font-weight:550">{label}</b><div style="font-size:21px;line-height:1.4;letter-spacing:-.01em">{text}</div></div></div>' for i, (name, label, text, x, y, r) in enumerate(cards))
    ribbons = "".join(f'<path d="{d}" stroke="{c}" stroke-width="{w}"/><path class="play ribbon" d="{d}" stroke="{LIME}" stroke-width="{max(5, w / 7):.0f}" style="animation-delay:{-i * .9}s"/>'
                      for i, (c, w) in enumerate((("#EAFCCB", 92), (LIME_200, 54), ("#EAFCCB", 70), (LIME_200, 30)))
                      for d in (f"M-60 {390 + i * 132}C240 {330 + i * 120} 400 {600 - i * 6} 705 {588 + i * 6}C980 {560 + i * 14} 1120 {410 + i * 90} 1500 {360 + i * 140}",))
    body = f"""{menu()}
<svg viewBox="0 0 1440 900" width="1440" height="900" fill="none" stroke-linecap="round" style="position:absolute;inset:0">{ribbons}</svg>
{loose}
<div style="position:absolute;left:624px;top:402px">{mascot(360, "blow")}</div>
{windows}
<h1 style="position:absolute;left:0;right:0;top:108px;margin:0;text-align:center;{DISPLAY};font-weight:800;font-size:104px;line-height:1;letter-spacing:-.032em">Des paroles en l’air.<br>Un texte au net.</h1>
<div style="position:absolute;left:0;right:0;bottom:36px;display:flex;justify-content:center">{DOWNLOAD}</div>"""
    css = f"""
.ribbon{{stroke-dasharray:150 530;animation:flow 3.4s linear infinite}}
@keyframes flow{{from{{stroke-dashoffset:680}}to{{stroke-dashoffset:0}}}}
.blow{{transform-box:fill-box;transform-origin:50% 50%;animation:blow 2.4s ease-in-out infinite}}
@keyframes blow{{50%{{transform:scale(1.3,.85)}}}}
.word{{position:absolute;white-space:nowrap;{DISPLAY};font-weight:600;letter-spacing:-.02em;color:{GREEN};transform:rotate(var(--r));animation:word 8s cubic-bezier(.6,0,.8,.4) infinite}}
@keyframes word{{0%{{opacity:0;transform:translate(-50px,14px) rotate(var(--r))}}14%{{opacity:1}}58%{{opacity:1;transform:translate(18px,-8px) rotate(calc(var(--r)*-.6))}}92%,100%{{opacity:0;transform:translate(var(--x),var(--y)) scale(.12) rotate(0)}}}}
.card{{position:absolute;display:flex;gap:18px;align-items:flex-start;width:auto;max-width:430px;padding:20px 28px 22px 20px;border-radius:26px;background:#fff;box-shadow:0 26px 60px -18px rgba(25,46,5,.32),0 2px 5px rgba(25,46,5,.08);animation:card 8s cubic-bezier(.16,1,.3,1) infinite both}}
.card img{{flex:none}}
@keyframes card{{0%{{opacity:0;transform:translate(-330px,60px) scale(.2) rotate(-14deg)}}13%,90%{{opacity:1;transform:rotate(var(--r))}}97%,100%{{opacity:0;transform:translateX(70px) rotate(var(--r))}}}}"""
    return page("Site-B-Courant.dc.html", "B · Le courant : en vrac, puis rangé", body, css)


# MARK: - C. Le clavier : une touche reste, les autres s'envolent

ROWS = [["@", "&amp;", "é", "”", "’", "(", "§", "è", "!", "ç", "à", ")", "-", "⌫"],
        ["⇥", "A", "Z", "E", "R", "T", "Y", "U", "I", "O", "P", "^", "$", "⏎"],
        ["⇪", "Q", "S", "D", "F", "G", "H", "J", "K", "L", "M", "ù", "`", "⏎"],
        ["⇧", "&lt;", "W", "X", "C", "V", "B", "N", ",", ";", ":", "=", "⇧"],
        ["fn", "⌃", "⌥", "⌘", " ", "⌘", "⌥", "◀", "▶"]]
WIDE = {(0, 13): 1.5, (1, 0): 1.5, (2, 0): 1.75, (2, 13): .75, (3, 0): 1.25, (3, 12): 2.25, (4, 4): 6, (4, 3): 1.25, (4, 5): 1.25}


def keyboard() -> Board:
    chance, unit, gap, left, top = random.Random(7), 84, 10.5, 40, 418
    keys = ""
    for r, row in enumerate(ROWS):
        x = left
        for c, label in enumerate(row):
            width = unit * WIDE.get((r, c), 1) + gap * (WIDE.get((r, c), 1) - 1)
            if (r, c) != (4, 0):
                fly = f"--x:{chance.randint(420, 1100)}px;--y:{chance.randint(-620, -120)}px;--r:{chance.randint(-260, 320)}deg;--d:{(x / 1440 * .9 + (4 - r) * .07):.2f}s"
                keys += f'<span class="play cap" style="left:{x:.0f}px;top:{top + r * (unit + gap):.0f}px;width:{width:.0f}px;{fly}">{label}</span>'
            x += width + gap
    gusts = "".join(f'<path class="play gust" d="{d}" stroke-width="{w}" style="animation-delay:{delay}s"/>' for d, w, delay in
                    (("M190 640C420 590 640 690 900 620S1300 560 1480 590", 9, 0), ("M180 690C460 700 700 610 980 700S1320 720 1480 680", 14, .12), ("M200 600C400 520 620 560 820 500S1200 400 1480 430", 6, .22), ("M190 730C420 790 760 760 1000 800S1300 820 1480 790", 8, .3)))
    body = f"""{menu()}
<h1 style="position:absolute;left:48px;top:118px;margin:0;{DISPLAY};font-weight:800;font-size:112px;line-height:.94;letter-spacing:-.035em">Gardez une touche.<br>Soufflez les autres.</h1>
<div style="position:absolute;right:48px;top:150px;width:290px;display:flex;flex-direction:column;gap:20px;align-items:flex-start">{DOWNLOAD}{note(SECONDARY)}</div>
<div class="play sentence" style="position:absolute;left:190px;top:470px;{DISPLAY};font-weight:700;font-size:100px;line-height:1.04;letter-spacing:-.032em;color:{GREEN}">Bonjour Claire,<br>je vous renvoie le devis<br>signé demain matin.</div>
<svg viewBox="0 0 1440 900" width="1440" height="900" fill="none" stroke="#fff" stroke-linecap="round" style="position:absolute;inset:0">{gusts}</svg>
{keys}
<div style="position:absolute;left:{left}px;top:{top + 4 * (unit + gap):.0f}px"><span class="play fn">fn</span><div class="play stand">{mascot(236, "blow", feet=False)}</div></div>"""
    css = f"""
.cap,.fn{{box-sizing:border-box;height:{unit}px;border-radius:18px;display:grid;place-items:center;font-weight:550;font-size:25px;color:{INK};background:#fff;box-shadow:0 6px 0 {LIME_300},0 12px 22px -6px rgba(25,46,5,.22)}}
.cap{{position:absolute;animation:fly 9s infinite;animation-delay:var(--d)}}
@keyframes fly{{0%,12%{{transform:none;opacity:1;animation-timing-function:cubic-bezier(.5,0,.9,.5)}}15%{{transform:translate(6px,-12px) rotate(calc(var(--r)*.04));animation-timing-function:cubic-bezier(.4,.1,.9,.6)}}29%{{transform:translate(var(--x),var(--y)) rotate(var(--r)) scale(.8);opacity:1}}30%,78%{{transform:translate(var(--x),var(--y)) scale(.8);opacity:0}}78.1%{{transform:translateY(-560px);opacity:0;animation-timing-function:cubic-bezier(.3,0,.6,1)}}85%{{transform:none;opacity:1}}87%{{transform:translateY(-10px)}}89%,100%{{transform:none;opacity:1}}}}
.fn{{position:relative;width:{unit}px;font-weight:700;background:{LIME};color:{GREEN};animation:press 9s infinite}}
@keyframes press{{0%,9%{{transform:none;box-shadow:0 6px 0 #64AB0C,0 12px 22px -6px rgba(25,46,5,.3)}}12%,66%{{transform:translateY(6px);box-shadow:0 0 0 #64AB0C,0 2px 4px rgba(25,46,5,.3)}}70%,100%{{transform:none;box-shadow:0 6px 0 #64AB0C,0 12px 22px -6px rgba(25,46,5,.3)}}}}
.stand{{position:absolute;left:-13px;bottom:76px;transform-origin:50% 100%;animation:stand 9s cubic-bezier(.3,0,.2,1) infinite}}
@keyframes stand{{0%{{transform:none}}8%{{transform:scale(1.1,.94) rotate(-8deg)}}12%{{transform:translateY(6px) scale(.95,1.05) rotate(9deg)}}28%{{transform:translateY(6px) rotate(5deg)}}40%,66%{{transform:translateY(6px)}}70%,100%{{transform:none}}}}
.blow{{transform-box:fill-box;transform-origin:50% 50%;animation:puff 9s infinite}}
@keyframes puff{{0%,9%{{transform:scale(.7,.6)}}12%,26%{{transform:scale(1.4,1.2)}}34%,100%{{transform:scale(.8,.55)}}}}
.gust{{stroke-dasharray:380 2400;stroke-dashoffset:380;animation:gust 9s cubic-bezier(.3,0,.5,1) infinite}}
@keyframes gust{{0%,10%{{stroke-dashoffset:380}}30%,100%{{stroke-dashoffset:-1700}}}}
.sentence{{animation:sentence 9s cubic-bezier(.16,1,.3,1) infinite}}
@keyframes sentence{{0%,24%{{clip-path:inset(-10% 100% -10% 0)}}42%,74%{{clip-path:inset(-10% -2% -10% 0);opacity:1}}79%,100%{{clip-path:inset(-10% -2% -10% 0);opacity:0}}}}"""
    return page("Site-C-Clavier.dc.html", "C · Le clavier : une touche reste", body, css, LIME_200)


def heroes() -> list[list[Board]]:
    return [[cursor(), stream(), keyboard()]]

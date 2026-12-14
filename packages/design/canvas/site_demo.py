"""Souffle at work on a Mac, replayed: the key goes down, someone speaks, the key comes up, the text is there."""
from site_pieces import GREEN, LIME, icon, mascot, styled

SCENE = 9  # seconds for one message, from the key going down to the text being read


def moves(name: str, total: float, steps: list[tuple[float, str]]) -> str:
    """Keyframes written in seconds: easier to keep in step with each other than percentages."""
    return f"@keyframes {name}{{" + "".join(f"{second / total * 100:.2f}%{{{css}}}" for second, css in steps) + "}"


def pill() -> str:
    """The real pill of the app: ink, lime bars that follow the voice, a check once the text is in place."""
    bars = "".join(f'<i class="play" style="--h:{h}px;animation-delay:-{(i * 37) % 80 / 100:.2f}s"></i>' for i, h in enumerate((7, 11, 17, 24, 31, 36, 30, 38, 34, 38, 28, 36, 31, 24, 18, 13, 9, 6)))
    check = f'<svg class="play done" viewBox="0 0 24 24" width="36" height="36" fill="none" stroke="{LIME}" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 13l5.5 5.5L20 6.5"/></svg>'
    return f'<div class="play pill">{mascot(44, feet=False)}<span class="play bars">{bars}</span>{check}</div>'


# App, à qui, ce qui précède, ce qui est dit, ce qui s’écrit.
EVERYDAY = [("mail", "L’école de Léo", "Nouveau message", "euh bonjour Léo sera pas là demain il a de la fièvre je vous redis pour jeudi", "Bonjour,<br>Léo sera absent demain, il a de la fièvre.<br>Je vous redis pour jeudi.<br>Bonne journée !"),
            ("whatsapp", "Les copains", "Vous venez samedi ?", "ouais carrément j’apporte le dessert par contre je serai là vers euh vingt heures", "ouais carrément, j’apporte le dessert ! par contre je serai là vers 20 h"),
            ("slack", "Nadia", "Alors, ce rendez-vous ?", "du coup il est d’accord il veut juste voir la version bleue avant mardi non avant vendredi", "Il est d’accord ! Il veut juste voir la version bleue avant vendredi.")]


def desk(scenes: list[tuple[str, str, str, str, str]] = EVERYDAY) -> str:
    total = SCENE * len(scenes)
    windows = ""
    for i, (app, who, before, said, written) in enumerate(scenes):
        late = f"animation-duration:{total}s;animation-delay:{i * SCENE - total}s"
        windows += (f'<div class="play turn" style="{late}"><div class="window"><div class="bar"><i></i><i></i><i></i>{icon(app, 40)}<b>{who}</b></div><p class="before {app}">{before}</p>'
                    f'<p class="entry {app}"><span class="play caret" style="{late}"></span><span class="play written" style="{late}">{written}</span></p></div>'
                    f'<p class="heard"><span class="play" style="{late}">« {said} »</span></p></div>')
    css = (moves("turn", total, [(0, "opacity:0;transform:translateY(26px);animation-timing-function:cubic-bezier(.16,1,.3,1)"), (.5, "opacity:1;transform:none"), (8.6, "opacity:1;transform:none"), (9, "opacity:0;transform:translateY(-14px)"), (total, "opacity:0")])
           + moves("heard", total, [(0, "clip-path:inset(0 100% 0 0)"), (1, "clip-path:inset(0 100% 0 0);opacity:1"), (4.7, "clip-path:inset(0 0 0 0);opacity:1"), (5.3, "clip-path:inset(0 0 0 0);opacity:1"), (5.7, "clip-path:inset(0 0 0 0);opacity:0"), (total, "opacity:0")])
           + moves("written", total, [(0, "opacity:0;background:#B9F363"), (5.55, "opacity:0;background:#B9F363"), (5.6, "opacity:1;background:#D6FA9C"), (6.8, "opacity:1;background:transparent"), (total, "opacity:1;background:transparent")])
           + moves("caret", total, [(0, "opacity:1"), (5.55, "opacity:1"), (5.6, "opacity:0"), (total, "opacity:0")]))
    return f'<div class="desk" role="img" aria-label="Une personne parle, et son message s’écrit tout seul, sans fautes.">{windows}<div class="hold"><kbd class="play">fn</kbd>{pill()}</div><style>{css}</style></div>'


DEMO_CSS = styled("""
.desk{position:relative;height:660px;border-radius:40px;background:$lime;overflow:hidden;color:$ink}
.turn{position:absolute;inset:0;animation:turn 27s infinite both}
.window{position:absolute;left:50%;top:52px;width:820px;margin-left:-410px;height:364px;border-radius:26px;background:#fff;box-shadow:0 40px 80px -30px rgba(25,46,5,.55);overflow:hidden}
.bar{display:flex;align-items:center;gap:9px;padding:16px 22px;border-bottom:1.5px solid #E9ECE4;font-size:18px}.bar i{width:13px;height:13px;border-radius:7px;background:#DDE1D6}.bar img{margin-left:14px}.bar b{font-weight:650}
.before{margin:24px 32px 0;width:max-content;font-size:19px;color:$grey}.before.whatsapp,.before.slack{background:#F1F3ED;color:$ink;padding:12px 20px;border-radius:22px 22px 22px 7px}
.entry{position:relative;margin:20px 32px 0;font-size:25px;line-height:1.42;letter-spacing:-.014em}.written{border-radius:8px;box-decoration-break:clone;-webkit-box-decoration-break:clone;animation:written 27s infinite both}
.caret{position:absolute;left:0;top:4px;width:3px;height:30px;border-radius:2px;background:#64AB0C;opacity:0;animation:caret 27s infinite both}
.heard{position:absolute;left:0;right:0;top:450px;margin:0;text-align:center;$display;font-weight:650;font-size:29px;letter-spacing:-.02em;color:$green;white-space:nowrap}.heard span{display:inline-block;padding:2px 6px;animation:heard 27s linear infinite both}
.hold{position:absolute;left:0;right:0;bottom:44px;display:flex;justify-content:center;align-items:center;gap:22px;height:76px}
.hold kbd{margin:0;width:76px;height:70px;border-radius:19px;font-size:25px;background:#fff;box-shadow:0 7px 0 #64AB0C;animation:down 9s infinite}
@keyframes down{0%,7%,54%,100%{transform:none;box-shadow:0 7px 0 #64AB0C}9%,52%{transform:translateY(7px);box-shadow:0 0 0 #64AB0C;background:$lime2}}
.pill{display:flex;align-items:center;gap:17px;height:72px;padding:0 26px;border-radius:36px;background:$ink;box-shadow:0 18px 36px -12px rgba(20,20,20,.6);animation:pill 9s infinite both}
@keyframes pill{0%,8%{opacity:0;transform:translateY(40px) scale(.6);animation-timing-function:cubic-bezier(.3,1.5,.5,1)}13%,86%{opacity:1;transform:none;animation-timing-function:ease-in}91%,100%{opacity:0;transform:translateY(30px) scale(.7)}}
.bars{display:flex;align-items:center;gap:5px;height:44px;overflow:hidden;max-width:0;opacity:0;animation:bars 9s infinite both}.bars i{flex:none;width:5px;height:var(--h);border-radius:3px;background:$lime;animation:voice .42s ease-in-out infinite alternate}
@keyframes bars{0%,60%{max-width:180px;opacity:1}63%,100%{max-width:0;opacity:0}}
.done{animation:done 9s infinite both;margin-left:-17px}
@keyframes done{0%,60%{width:0;opacity:0;transform:scale(0);animation-timing-function:cubic-bezier(.3,1.8,.5,1)}66%,100%{width:36px;opacity:1;transform:none}}
@media (prefers-reduced-motion:reduce){.turn~.turn,.heard{display:none}}
""")

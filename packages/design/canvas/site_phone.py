"""The site on a phone: the same pages, the same markup, one more style sheet.

On a wide board it waits behind a media query, as on the real site. Beside each page, a 390 px board shows it applied."""
from dataclasses import replace

from boards import Board
from site_demo import SCENE, moves
from site_pieces import WIDTH, styled

PHONE = 390
HEIGHTS = {"Site-Accueil.dc.html": 14818, "Site-Dictee.dc.html": 7051, "Site-Correction.dc.html": 5774, "Site-Reunions.dc.html": 6359,
           "Site-Tarifs.dc.html": 4778, "Site-Blog.dc.html": 5005, "Site-Article.dc.html": 5197, "Site-Pourquoi.dc.html": 5033}
SAID = 3 * SCENE  # the three messages of the desk

GENERAL = """
.wide{display:none!important}.phone{display:block}
.nav{height:68px;padding:0 20px}.nav>a:first-child{font-size:24px!important;padding:5px 0}
.pocket,.pocket:last-child{border:0}.pocket summary{padding:12px 20px;border-radius:999px;background:$ink;color:#fff;font:600 16px Inter,sans-serif;letter-spacing:0}
.pocket>div{position:absolute;left:10px;right:10px;top:66px;padding:10px;border-radius:30px;background:#fff;box-shadow:0 30px 70px -12px rgba(25,46,5,.42),0 2px 6px rgba(25,46,5,.08);font-weight:450;font-size:15px;line-height:1.35}
.tariffs{display:block;padding:15px 18px;font-weight:650;font-size:19px}
.get{padding:19px 28px;font-size:17px;white-space:nowrap}.downloads .get{display:none}.downloads .get.send{display:inline-flex}
h2{font-size:44px;line-height:1.02}
.rail{margin:28px 0 0;padding:8px 0}
.panel{margin:0 10px 14px;padding:40px 18px 44px;border-radius:36px}.panel header{grid-template-columns:1fr;gap:18px}.panel h3{font-size:44px;line-height:1}
.name{font-size:19px;gap:13px;margin-bottom:20px}.say p{font-size:18px}.more{font-size:18px;margin-top:18px;position:relative}.more:after,.article-top .back:after{content:"";position:absolute;inset:-12px -8px}
.points{grid-auto-flow:row;grid-auto-columns:auto;gap:24px;margin-top:38px;font-size:17px}.points b{font-size:23px;margin-bottom:5px}
.end{height:520px;padding-top:60px;box-shadow:none;clip-path:none}.end h2{font-size:min(56px,14.3vw);margin:0 20px 28px;line-height:.98}.end-mascot{bottom:-104px}.end-mascot svg{height:350px}
.foot{grid-template-columns:1fr 1fr;gap:36px 20px;padding:48px 20px 56px;font-size:16px}.foot>div:first-child{grid-column:1/3}.foot div>a{padding:11px 0}
.questions{grid-template-columns:1fr;gap:28px;padding:0 20px 84px}.questions h2{font-size:44px}summary{font-size:21px;line-height:1.2;padding:21px 0}summary svg{flex:none}details p{font-size:17px;margin-bottom:24px}
.desk{height:510px;border-radius:30px}.window{left:10px;right:10px;width:auto;margin:0;top:10px;height:318px;border-radius:22px}.bar{padding:11px 15px;gap:7px;font-size:16px}.bar i{width:9px;height:9px}.bar img{width:32px;height:32px;margin-left:7px}
.before{margin:16px 16px 0;font-size:16px}.before.whatsapp,.before.slack{padding:9px 15px;border-radius:18px 18px 18px 6px}.entry{margin:13px 16px 0;font-size:20px;line-height:1.4}.caret{height:25px}
.heard{top:346px;left:0;right:0;font-size:24px;text-align:left;overflow:hidden;-webkit-mask:linear-gradient(90deg,transparent,#000 12%,#000 88%,transparent);mask:linear-gradient(90deg,transparent,#000 12%,#000 88%,transparent)}.heard span{animation-name:heard-phone}
.hold{bottom:28px;gap:14px}.hold kbd{width:62px;height:58px;font-size:21px}.pill{height:60px;padding:0 19px;gap:12px}.pill svg:first-child{height:36px}.bars{gap:4px}.bars i{width:3px}.done{margin-left:-12px}
""" + moves("heard-phone", SAID, [(0, "transform:translateX(360px);opacity:1"), (.8, "transform:translateX(330px);opacity:1"), (5.2, "transform:translateX(calc(-100% + 330px));opacity:1"), (5.6, "transform:translateX(calc(-100% + 330px));opacity:0"), (SAID, "transform:translateX(calc(-100% + 330px));opacity:0")])

HOME = """
.hero{height:900px;overflow:hidden}.hero h1{top:92px;font-size:min(57px,14.4vw);line-height:.98;letter-spacing:-.038em;text-wrap:balance}
.hero-get{top:284px;bottom:auto;font-size:15px}.hero-mascot{left:115px;top:529px}.hero-mascot svg{height:240px}
.card{z-index:1;animation-name:card-phone;gap:13px;padding:14px 20px 16px 14px;border-radius:22px}.card b{font-size:13px}.card p{font-size:18px}
@keyframes card-phone{0%,20.5%{opacity:0;transform:translate(var(--x),var(--y)) scale(.06) rotate(-30deg);animation-timing-function:$out}21%{opacity:1}29%,49%{opacity:1;transform:rotate(var(--r));animation-timing-function:ease-in}53%,100%{opacity:0;transform:translateY(40px) rotate(var(--r))}}
.apps{padding:56px 0 76px}.apps h2{font-size:36px;margin:0 20px}.apps .track span{padding:0 12px}.apps .track img{width:60px;height:60px}
.race{padding:0 20px 84px}.race h2{font-size:42px}.lanes{grid-template-columns:1fr;gap:12px;margin:32px 0 16px}.lanes article{padding:26px 22px 24px;border-radius:30px}.lanes p{font-size:18px}.lanes h3{font-size:30px;margin-bottom:20px}.speaker{right:34px;top:22px}.speaker svg{height:84px}.lanes footer{margin-top:24px}
.keys{grid-template-columns:repeat(8,15px);gap:4px}.keys i{height:16px;border-radius:4px;font-size:9px}.voice{height:60px;gap:3px}.voice i{width:3px}.voice kbd{width:42px;height:40px;margin-right:7px;border-radius:11px;font-size:15px}.clock{font-size:62px}.year-won{font-size:27px;margin-top:34px}
.french{padding:68px 20px 60px}.french-top{display:block;height:auto}.french-top h2{font-size:43px}.french-top svg{height:220px;margin:2px 28px -30px auto}
.sentence{padding:28px 24px 30px;border-radius:30px;font-size:min(32px,8.2vw);line-height:1.36;white-space:normal;min-height:277px;box-sizing:border-box}.french ul{grid-template-columns:1fr 1fr;gap:30px 18px;margin-top:38px}.french li b{font-size:44px}.french li span{font-size:16px;margin-top:6px}
.audience{grid-template-columns:1fr;padding:84px 20px 84px}.audience h2{grid-column:auto;font-size:54px;margin-bottom:26px}.audience li{font-size:25px;padding:10px 0;transform-origin:0 50%}
.scenes{height:330px;margin-top:118px}.scenes .peek{right:34px;top:-102px}.scenes .peek svg{height:170px}.scenes article{padding:26px 22px 22px;border-radius:32px}.scenes p{font-size:23px}.scenes article div{padding:18px;gap:14px;border-radius:22px}.scenes img{width:42px;height:42px}.scenes span{font-size:21px}
.promise{padding:20px 20px 72px}.promise h2{font-size:min(58px,14.8vw)}
.dictation .desk{margin-top:32px}
.extras{display:flex;gap:16px;margin:38px -18px 0;padding:0 18px;overflow-x:auto;scroll-snap-type:x mandatory;scroll-padding:18px;scrollbar-width:none}.extras article{flex:0 0 272px;scroll-snap-align:start}.extras article>div{height:180px;margin-bottom:18px}.extras b{font-size:24px}.extras p{font-size:17px}
.paper{margin-top:32px;padding:20px 20px 92px;border-radius:28px}.to{gap:12px;padding-bottom:18px;font-size:15px}.to img{width:38px;height:38px}.to b{font-size:16px}.count{font-size:20px}.typing{margin-top:20px;font-size:27px;min-height:196px}.typing .wrong{text-decoration-thickness:2px;text-underline-offset:5px}.tab{right:20px;bottom:24px;padding:13px 22px;font-size:18px;border-radius:14px}
.stage{display:flex;flex-direction:column;height:auto;margin-top:34px}.call{position:static;width:auto;gap:10px;order:0}.talk{font-size:18px;padding:13px 19px;border-radius:22px 22px 22px 7px}.me{border-radius:22px 22px 7px 22px}.talk b{font-size:13px}
.frame{order:1;margin-top:22px}.screen{position:static;display:block;width:100%;height:340px;object-fit:cover;object-position:47% 0;border-radius:22px}.ask{position:static;order:2;width:auto;margin-top:18px;font-size:18px}.ask p{padding:15px 20px;border-radius:22px}.ask .q{margin-left:40px}.ask .a{margin:10px 20px 0 0}
.trust{grid-template-columns:1fr;gap:44px;padding:76px 20px 84px}.trust h2{font-size:56px;margin-bottom:30px}.trust ul{grid-template-columns:1fr;gap:24px;font-size:17px}.trust li b{font-size:25px;margin-bottom:4px}
.secret{height:390px;border-radius:36px;padding-top:40px}.secret>svg{height:310px}.field{left:16px;right:16px;bottom:16px;padding:17px 22px 21px;border-radius:22px}
.habit{display:block;margin:0 10px;padding:40px 20px 44px;border-radius:36px}.streak{font-size:23px;gap:12px}.streak b{font-size:132px;min-width:162px}.flame{height:84px}.habit h2{font-size:44px;margin-top:34px}.why p{font-size:18px;margin-top:12px}
.year{gap:4px;margin-top:34px}.year i{border-radius:4px;animation-delay:calc((var(--t) - 14)*.28s)}.year i:nth-child(-n+98){display:none}
.habit ul{flex-wrap:wrap;justify-content:flex-start;gap:10px 12px;margin-top:-12px}.habit li{padding:10px 13px 12px;font-size:13px;border-radius:17px}.habit li b{font-size:17px}
.prices{grid-template-columns:1fr;gap:44px;padding:88px 20px}.trial h2{font-size:50px}.trial p{font-size:19px;margin:16px 0 26px}.offers article{padding:26px 24px;border-radius:30px}.offers b{font-size:50px}.offers .main{padding:32px 24px}.offers .main b{font-size:68px}.offers b small{font-size:20px}.offers p{font-size:17px}.offers .life{flex-direction:column;align-items:flex-start;gap:22px}
"""

PRODUCTS = """
.top{padding-top:68px}.lead h1{font-size:52px;line-height:.98}.lead p{font-size:19px;margin-bottom:24px}
.said-why{grid-template-columns:1fr;gap:14px;margin-bottom:30px}.said-why h2{font-size:44px}.said-why p{font-size:18px}
.sec{padding:84px 20px 0}.sec.panel{margin:84px 10px 0;padding:44px 20px 46px}.sec+.end{margin-top:92px}
.centred .lead{padding:36px 20px 34px}.centred .lead p{margin:20px auto 24px}.centred .desk{margin:0 10px}
.mess{padding:28px 24px 32px;border-radius:30px;font-size:min(31px,7.6vw);white-space:normal;min-height:344px;box-sizing:border-box}.mess br{display:none}
.tones{grid-template-columns:1fr;margin:0 -10px}.tone{min-height:0;padding:22px;border-radius:28px}.tone img{width:50px;height:50px}.tone h4{margin:12px 0 5px;font-size:16px}.tone p{font-size:20px}
.sec.names{padding-left:0;padding-right:0}.centre{padding:0 20px}.centre h2{font-size:54px}.centre p{font-size:18px;margin-top:18px}.names .rail{margin-top:30px}.names .track span{font-size:34px;padding:9px 22px 12px;margin:0 5px}
.rewrite{grid-template-columns:1fr;gap:12px}.rewrite>*{height:auto;border-radius:28px}.first{padding:24px}.rewrite .first{font-size:19px}.rewrite .results{height:270px}.order{padding:24px}.order em,.shorts em{font-size:18px;padding:9px 18px}.order p{font-size:27px;margin-top:20px}
.shorts li{grid-template-columns:1fr;gap:14px;padding:22px 0}.shorts span{font-size:29px;line-height:1.14;text-wrap:balance}
.comfort{grid-template-columns:1fr;gap:12px}.comfort article{border-radius:32px;padding:26px 24px 34px}.comfort article>div{height:180px}.comfort h3{font-size:35px;margin:26px 0 8px}.comfort p{font-size:18px}.comfort .music{padding-right:104px;gap:3px}.comfort .music kbd{top:50px}.comfort kbd{width:80px;height:74px}
.night:before,.pale:before{left:10px;right:10px;top:72px;border-radius:36px}
.night .lead{grid-template-columns:1fr;gap:20px;padding:44px 30px 36px}.night h1{font-size:49px}.night .lead p{margin-bottom:24px}
.night{padding-bottom:20px}.night .letter{margin:0 20px;padding:18px 18px 226px;border-radius:28px}.letter .typed-in p{font-size:20px;line-height:1.75}.letter .to{margin-bottom:14px}.bad{text-decoration-thickness:2px;text-underline-offset:5px}
.offer{left:12px;right:12px;bottom:18px;flex-wrap:wrap;gap:9px 14px;padding:17px 18px 22px;border-radius:22px;font-size:18px}.offer b{padding:10px 18px;font-size:17px;margin-left:auto}
.traps ul{grid-template-columns:1fr}.traps li{font-size:46px;padding:15px 0 19px}
.chat{flex-direction:column;gap:14px}.chat img{width:52px;height:52px}.chat p{order:-1;padding:24px 24px 28px;border-radius:30px 30px 30px 8px;font-size:31px;min-height:250px;box-sizing:border-box}.chat mark{border-bottom-width:5px}
.choices{grid-template-columns:1fr;gap:38px}.choices article>div{height:170px;border-radius:32px;margin-bottom:18px}.choices h3{font-size:33px;margin-bottom:6px}.choices p{font-size:18px}
.where{grid-template-columns:1fr;gap:30px}.where h2{font-size:44px}.where p{font-size:18px;margin-top:14px}.where ul{padding:6px 18px;border-radius:32px}.where li{grid-template-columns:50px 1fr auto;gap:0 14px;padding:17px 0}.where li img{width:50px;height:50px;grid-row:1/3}.where b{font-size:22px;align-self:end}.where li span{grid-column:2;font-size:15px}.switch{grid-column:3;grid-row:1/3}
.pale .lead{padding:44px 30px 30px}.pale .lead h1{font-size:49px;white-space:normal}.pale .lead>div{grid-template-columns:1fr;gap:22px;margin-top:18px;justify-items:start}
.live-call{grid-template-columns:1fr;gap:12px;padding:0 20px 20px}.room{padding:12px;border-radius:28px}.faces{gap:8px}.face{height:128px;border-radius:20px}.face span{width:58px;height:58px;font-size:28px;margin-bottom:14px}.face b{left:12px;bottom:9px;font-size:14px}.words{height:82px}.words p{font-size:18px;line-height:1.35;white-space:normal;padding:10px 8px 0}.sheet{padding:22px 24px 8px;border-radius:28px}.sheet li{font-size:20px;margin-bottom:17px}
.scribbles li{grid-template-columns:1fr;gap:12px;padding:22px 0 26px;font-size:24px}.scribbles li i{width:62px;height:9px}.scribbles li b{font-size:32px;text-wrap:balance}
.report img{height:420px;object-fit:cover;object-position:35% 0;border-radius:22px}
.asking{grid-template-columns:1fr;gap:26px}.asking h2{font-size:46px}.asking p{font-size:18px}.asks{height:290px}.asked p{font-size:20px;padding:19px 24px;max-width:310px;border-radius:26px}
.polite{grid-template-columns:1fr;gap:36px}.polite h2{font-size:44px}.polite p{font-size:18px;margin-top:18px}.polite blockquote{font-size:18px;padding:20px 22px;border-radius:24px 24px 24px 8px}.edge{height:430px;border-radius:26px}.edge img{height:430px}
.evening{grid-template-columns:1fr;gap:26px}.evening h2{font-size:50px}.evening li{font-size:20px;gap:15px;padding:11px 0}.evening i{width:44px;height:44px;border-radius:14px}
"""

OTHERS = """
.tariff .lead{padding:38px 20px 0}.tariff .lead h1{font-size:54px}.tariff .lead p{margin-top:18px}.rhythm{margin-top:26px;font-size:16px;padding:5px}.rhythm label{padding:12px 17px}
.cards{grid-template-columns:1fr;gap:44px;padding:122px 12px 0}.cards article{padding:30px 26px 34px;border-radius:34px}.cards article:not(.best){margin-top:0}.cards .best{order:-1;padding:34px 26px 34px}.price,.best .price{font-size:68px}.price small{font-size:20px;margin-left:6px}.cards p,.cards ul{font-size:18px}.cards ul{margin-top:20px}.cards .best .downloads{margin-top:24px}.sticker{right:10px;top:-30px;padding:12px 20px 14px;font-size:15px}.sticker b{font-size:25px}.tariff>.first{font-size:17px;padding:0 30px;margin-top:30px}
.worth{grid-template-columns:1fr;gap:34px}.worth h2{font-size:44px}.worth p{font-size:18px;margin-top:16px}.dials{gap:12px}.about-money{padding-top:84px}.about-money+.end{margin-top:92px}
.blog-top h1{font-size:49px;padding:38px 20px 30px;line-height:.98;text-wrap:balance}.lead-post{grid-template-columns:1fr;gap:8px;margin:0 12px;padding:0}.lead-post .cover{height:300px;border-radius:36px}.lead-post .accent{font-size:250px}.lead-post>div:last-child{padding:0 8px}.lead-post h2{font-size:38px;margin:6px 0 10px}.lead-post p{font-size:18px}
.posts{grid-template-columns:1fr;gap:50px;padding:72px 12px 0}.post .cover{height:240px;border-radius:32px}.note{font-size:33px;padding:22px 28px 26px}.struck-out{font-size:88px;text-decoration-thickness:11px}.wave{gap:8px}.wave i{width:12px}.quotes{gap:44px;font-size:190px}
.post small,.post h3,.post p{margin-left:8px;margin-right:8px}.post small{margin-top:18px}.post h3{font-size:30px}.posts+.end,.next+.end{margin-top:92px}
.article-top{padding:96px 20px 0}.article-top .nav{left:0;right:0;width:auto;margin:0}.article-top h1{font-size:45px;margin:18px 0 14px}.article-top small{font-size:15px}
.story{margin-top:36px;padding:0 20px;font-size:18px}.story .answer{font-size:27px}.story h2{font-size:36px;margin:58px 0 16px}.press{height:220px;gap:13px;margin:32px 0 34px;border-radius:32px}.press kbd{width:78px;height:74px;min-width:0;border-radius:20px;font-size:32px}.press .result{font-size:128px;margin-left:14px}
.signs{grid-template-columns:1fr}.signs li{padding:13px 0}.signs b{font-size:42px}.headline{font-size:43px;gap:8px;margin-top:24px}
.next{padding:84px 12px 0}.next h2{font-size:44px;margin:0 8px 28px}.next>div{grid-template-columns:1fr;gap:44px}
.why-top h1{font-size:51px;padding:40px 20px 0;line-height:.98}.why-top+.letter{grid-template-columns:1fr;gap:34px;padding:34px 20px 0}.writer{order:2;padding:0}.writer svg{height:210px}.why-top+.letter p{font-size:19px;margin-bottom:20px}.why-top+.letter .big{font-size:30px;margin-bottom:26px}.letter .signed{margin:26px 0 0}
.senses h2{margin-bottom:34px}.senses>div{grid-template-columns:1fr;gap:38px}.scene-of{height:230px;border-radius:30px}.senses h3{font-size:34px;margin:20px 0 4px}.senses p{font-size:18px}.hint-of{font-size:72px}
.vows h2{margin-bottom:30px}.vows li{grid-template-columns:1fr;gap:8px;padding:24px 0}.vows h3{font-size:34px}.vows p{font-size:18px}
"""

PHONE_CSS = styled(GENERAL + HOME + PRODUCTS + OTHERS)
END_OF_STYLE = "</style>\n</helmet>"


def fluid(board: Board, width: int) -> str:
    """The page follows its window instead of a fixed frame."""
    fixed = f"width:{board.width}px;height:{board.height}px;margin:0 auto;"
    assert board.markup.count(fixed) == 1
    return board.markup.replace(fixed, f"max-width:{width}px;margin:0 auto;")


def responsive(board: Board) -> Board:
    return replace(board, markup=fluid(board, WIDTH).replace(END_OF_STYLE, f"@media(max-width:760px){{{PHONE_CSS}}}{END_OF_STYLE}", 1))


def phone_file(file: str) -> str:
    return file.replace(".dc.html", "-Telephone.dc.html")


def on_phone(board: Board, pages: list[Board]) -> Board:
    """The same page as a phone shows it, its links leading to the other phone pages."""
    markup = fluid(board, PHONE).replace(END_OF_STYLE, f"{PHONE_CSS}{END_OF_STYLE}", 1).replace("position:relative;background", "position:relative;overflow:clip;background", 1)
    for page in pages:
        markup = markup.replace(f'href="{page.file}"', f'href="{phone_file(page.file)}"')
    return replace(board, file=phone_file(board.file), title=f"{board.title}, sur téléphone", width=PHONE, height=HEIGHTS[board.file], markup=markup)

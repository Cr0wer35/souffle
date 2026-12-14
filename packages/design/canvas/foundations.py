"""Section 01 of the canvas: colours (from tokens.json), type, shapes, rules."""
import json
from pathlib import Path

from boards import BORDER, SECONDARY, SURFACE, Board, document

TITLE = "font-family:'Bricolage Grotesque';font-weight:700;letter-spacing:-.01em"


def page(file: str, title: str, body: str) -> Board:
    inner = f'<div style="height:100%;box-sizing:border-box;padding:40px;display:flex;flex-direction:column;gap:24px">{body}</div>'
    return Board(file, title, 1000, 660, document(1000, 660, inner))


def swatch(name: str, hex_code: str, use: str, height: int) -> str:
    return (f'<div style="min-width:0"><div style="height:{height}px;border-radius:12px;background:{hex_code};box-shadow:inset 0 0 0 1px rgba(20,20,20,.08)"></div>'
            f'<div style="font-weight:600;font-size:13px;margin-top:8px">{name}</div>'
            f'<div style="font-size:12px;color:{SECONDARY}">{hex_code}</div><div style="font-size:12px;color:{SECONDARY}">{use}</div></div>')


def colours(tokens_file: Path) -> Board:
    tokens = json.loads(tokens_file.read_text())["color"]
    hex_of = lambda token: token["$value"]["hex"]
    lime_uses = {"50": "Fond choisi", "100": "Étiquette", "200": "Carte forte", "400": "La marque", "600": "Allumé", "700": "Lien", "950": "Texte sur citron"}
    lime = "".join(swatch(step, hex_of(token), lime_uses.get(step, ""), 96) for step, token in tokens["lime"].items() if step != "$type")
    neutral_names = [("ink", "Encre", "Texte"), ("secondaryText", "Texte secondaire", "Explications"), ("muted", "Estompé", "Repères"),
                     ("border", "Bord", "Cartes, filets"), ("surface", "Surface", "Barre latérale")]
    neutral = "".join(swatch(label, hex_of(tokens[key]), use, 72) for key, label, use in neutral_names)
    states = "".join(swatch(*s, 72) for s in [("Rouge", "#D92D20", "Enregistre, efface"), ("Rouge doux", "#FDE7E5", "Son fond"),
                                              ("Ambre", "#FFB454", "Attend, alerte"), ("Ambre doux", "#FFF1DC", "Son fond"), ("Ambre texte", "#8A4B00", "Sur ambre doux")])
    heading = lambda text: f'<div style="{TITLE};font-size:17px;margin-bottom:12px">{text}</div>'
    row = lambda content, n: f'<div style="display:grid;grid-template-columns:repeat({n},minmax(0,1fr));gap:12px">{content}</div>'
    return page("01-Couleurs.dc.html", "Couleurs",
                f'<div>{heading("Citron")}{row(lime, 11)}</div>'
                f'<div>{heading("Neutres")}{row(neutral, 5)}</div><div>{heading("États")}{row(states, 5)}</div>')


def typography() -> Board:
    def line(size, sample, use, style, name):
        return (f'<div style="display:grid;grid-template-columns:minmax(0,1fr) 300px;align-items:baseline;gap:24px;padding:7px 0;border-bottom:1px solid {BORDER}">'
                f'<div style="{style};font-size:{size}px;line-height:1.2;white-space:nowrap">{sample}</div>'
                f'<div style="font-size:12px;color:{SECONDARY}">{name} {size} · {use}</div></div>')
    titles = [(44, "664 mots", "Grand chiffre"), (34, "Votre e-mail, et c’est parti", "Première ouverture"), (30, "Réunions", "Titre de page"),
              (28, "Point produit de la semaine", "Titre de réunion"), (21, "souffle", "Nom, barre latérale"), (17, "Décisions", "Partie du compte rendu")]
    texts = [(15, 600, "Aujourd’hui", "Titre de partie"), (14, 500, "Couper le son pendant la dictée", "Ligne, bouton"),
             (14, 400, "Je te renvoie le devis signé demain matin.", "Texte"), (13, 400, "Vos appels, gardés sur ce Mac.", "Explication"),
             (12, 400, "24 dictées", "Légende"), (11, 600, "Google Meet", "Étiquette")]
    body = "".join(line(s, t, u, TITLE, "Bricolage Grotesque") for s, t, u in titles)
    body += "".join(line(s, t, u, f"font-weight:{w}", "Inter") for s, w, t, u in texts)
    return page("01-Typographie.dc.html", "Typographie", f"<div>{body}</div>")


def shapes() -> Board:
    heading = lambda text: f'<div style="{TITLE};font-size:17px;margin-bottom:14px">{text}</div>'
    def corner(radius, use):
        return (f'<div><div style="height:120px;border:1.5px solid #9DE833;background:#F6FEE7;border-radius:{radius}px"></div>'
                f'<div style="font-weight:600;font-size:13px;margin-top:8px">{radius}</div><div style="font-size:12px;color:{SECONDARY}">{use}</div></div>')
    corners = "".join(corner(*c) for c in [(6, "Touche"), (9, "Choix, petit bouton"), (12, "Bouton, champ"), (16, "Carte"), (20, "Grand chiffre"), (28, "Petite fenêtre")])
    spaces = "".join(f'<div style="display:flex;align-items:center;gap:12px;font-size:13px"><span style="width:28px"><span style="display:block;width:{v}px;height:22px;background:#9DE833;border-radius:3px"></span></span><b style="width:22px">{v}</b><span style="color:{SECONDARY}">{u}</span></div>'
                     for v, u in [(8, "Icône et texte"), (12, "Titre et contenu"), (16, "Entre deux cartes"), (22, "En-tête et page"), (28, "Entre deux parties")])
    shadow = lambda css, name, use: (f'<div><div style="height:150px;border-radius:14px;background:#fff;box-shadow:{css}"></div>'
                                     f'<div style="font-weight:600;font-size:13px;margin-top:24px">{name}</div><div style="font-size:12px;color:{SECONDARY}">{use}</div></div>')
    # A SwiftUI shadow radius is half of the CSS blur.
    shadows = (shadow(f"inset 0 0 0 1px {BORDER}", "Posée", "Carte dans une page") + shadow("0 6px 32px rgba(25,46,5,.10)", "Flottante", "Correction")
               + shadow("0 14px 60px rgba(25,46,5,.12)", "Au-dessus", "Recherche partout"))
    return page("01-Formes.dc.html", "Formes et espaces",
                f'<div>{heading("Arrondis")}<div style="display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:16px">{corners}</div></div>'
                f'<div style="display:grid;grid-template-columns:300px minmax(0,1fr);gap:56px;margin-top:28px"><div>{heading("Espaces")}<div style="display:grid;gap:22px">{spaces}</div></div>'
                f'<div>{heading("Ombres")}<div style="display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:36px">{shadows}</div></div></div>')


def rules() -> Board:
    items = [("Vous", "L’interface vouvoie, avec les accents et les espaces du français."),
             ("Peu de mots", "Un dessin ou une animation avant une phrase."),
             ("Un seul bouton citron", "Une action principale par écran. Les autres sont blanches."),
             ("Pas de barre colorée", "Jamais sur le bord d’une carte. Un choix se voit à son fond."),
             ("Jamais dans le passage", "Souffle se fait petit pendant que vous travaillez."),
             ("La couleur dit l’état", "Rouge enregistre ou efface. Ambre attend. Gris situe.")]
    cards = "".join(f'<div style="background:{SURFACE};border-radius:20px;padding:26px"><div style="{TITLE};font-size:22px;line-height:1.2">{t}</div>'
                    f'<div style="margin-top:10px;color:{SECONDARY};font-size:15px">{d}</div></div>' for t, d in items)
    return page("01-Regles.dc.html", "Règles", f'<div style="flex:1;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:20px">{cards}</div>')

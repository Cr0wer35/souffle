"""Cuts the app's two fonts down to what a French page needs, for the web. Needs `fonttools` and `brotli`.

Run: python3 packages/design/fonts/generate.py  (only when a font of the Mac app changes, or a sign is missing)
Writes: the .woff2 beside this file, read by apps/web and apps/admin
"""
from pathlib import Path

from fontTools import subset

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[2] / "apps/macos/Resources/Fonts"
FONTS = {"InterVariable.ttf": "inter.woff2", "BricolageGrotesque.ttf": "bricolage-grotesque.woff2"}
# Latin, la ponctuation, l'euro, les flèches et les signes du clavier (⇪ ⇧ ⌥ ⇥).
SIGNS = [*range(0x20, 0x180), *range(0x2BB, 0x2DE), *range(0x300, 0x30D), *range(0x2000, 0x2070), 0x20AC, 0x2122,
         *range(0x2190, 0x2200), 0x2212, *range(0x2300, 0x2400)]


def cut(source: Path, target: Path) -> None:
    options = subset.Options(flavor="woff2")
    options.layout_features += ["tnum"]  # les chiffres qui défilent gardent leur largeur
    font = subset.load_font(str(source), options)
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=SIGNS)
    subsetter.subset(font)
    subset.save_font(font, str(target), options)
    print(f"{target.name}: {target.stat().st_size // 1024} KB")


if __name__ == "__main__":
    for source, target in FONTS.items():
        cut(SOURCE / source, HERE / target)

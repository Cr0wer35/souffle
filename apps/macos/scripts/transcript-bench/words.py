"""What was said and what was written, brought to the same words: the hand-made transcript has no punctuation, writes
numbers in letters and marks noises; the models punctuate and write digits."""
import re

FILLERS = {"euh", "heu", "hum", "hm", "hmm", "mh", "mmh", "mm", "mhm"}
UNITS = ("zéro un deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze seize dix-sept dix-huit "
         "dix-neuf").split()
TENS = {2: "vingt", 3: "trente", 4: "quarante", 5: "cinquante", 6: "soixante", 8: "quatre-vingt"}


def in_letters(number):
    """42 → « quarante deux », as the hand-made transcript writes it, up to 999 999."""
    if number < 20:
        return UNITS[number]
    if number < 100:
        ten, unit = divmod(number, 10)
        if ten in (7, 9):
            ten, unit = ten - 1, unit + 10
        if unit == 0:
            return TENS[ten] + ("s" if ten == 8 else "")
        return f"{TENS[ten]} {'et ' if unit in (1, 11) and ten != 8 else ''}{UNITS[unit]}"
    size, name = (1000, "mille") if number >= 1000 else (100, "cent")
    many, rest = divmod(number, size)
    if many >= 1000:
        return str(number)
    head = name if many == 1 else f"{in_letters(many)} {name}{'s' if size == 100 and rest == 0 else ''}"
    return head if rest == 0 else f"{head} {in_letters(rest)}"


def normalized(text):
    """The words of a text, without what the two sides write differently."""
    text = text.lower().replace("’", "'")
    text = re.sub(r"\{[^}]*\}|=\w+=", " ", text)           # comments and liaisons of the hand-made transcript
    text = re.sub(r"\[([^\],]*),[^\]]*\]", r"\1", text)      # [example,eczap] : how it was pronounced
    text = re.sub(r"\S+-(?=\s|$|[,.…])", " ", text)          # cut words: « les in- »
    text = re.sub(r"(?<=\d)[   .](?=\d{3}\b)", "", text)
    text = re.sub(r"(\d+)\s*h\s*(\d*)", r"\1 heures \2", text)
    text = text.replace("1er", "premier").replace("%", " pour cent").replace("€", " euros")
    text = re.sub(r"(\d+)(?:e|ème)\b", r"\1 ième", text)
    text = re.sub(r"\d+", lambda found: f" {in_letters(int(found.group()))} ", text)
    words = re.findall(r"[a-zàâäéèêëîïôöùûüÿçœæ]+", text)
    return [word for word in words if word not in FILLERS]


def aligned(said, written):
    """The shortest way from one list to the other: pairs (index said or None, index written or None)."""
    rows = [list(range(len(written) + 1))]
    for i, word in enumerate(said, 1):
        above, row = rows[-1], [i]
        for j, other in enumerate(written, 1):
            row.append(min(above[j - 1] + (word != other), above[j] + 1, row[j - 1] + 1))
        rows.append(row)
    i, j, pairs = len(said), len(written), []
    while i or j:
        if i and j and rows[i][j] == rows[i - 1][j - 1] + (said[i - 1] != written[j - 1]):
            i, j = i - 1, j - 1
            pairs.append((i, j))
        elif i and rows[i][j] == rows[i - 1][j] + 1:
            i -= 1
            pairs.append((i, None))
        else:
            j -= 1
            pairs.append((None, j))
    return pairs[::-1]

"""Counts what each transcription got wrong, against what was really said.

usage: score.py <folder>     (`truth.json` from prepare.py, and the four transcripts of the bench)
"""
import itertools
import json
import sys
from pathlib import Path

from words import aligned, normalized

# The proper nouns of the extract: the words a compte rendu cannot get wrong.
NAMES = {"alexandre", "raoult", "timone", "laure"}
WAYS = [("En direct (aujourd’hui)", "live"), ("Relu après l’appel", "after")]
# This many words in a row that nobody on this side said: a sentence, not a slip.
INVENTED_RUN = 4
NEAR_MS = 3_000


def spread(segments):
    """Every word of the segments, with a time guessed inside its segment, and its voice."""
    words = []
    for segment in segments:
        texts = normalized(segment["text"])
        length = (segment["endMs"] - segment["startMs"]) / max(len(texts), 1)
        words += [{"text": text, "ms": segment["startMs"] + length * (index + 0.5), "voice": segment.get("speakerIndex")}
                  for index, text in enumerate(texts)]
    return words


def errors(said, written):
    """(share of wrong words, sentences nobody said, pairs of words both sides agree on)."""
    pairs = aligned([word["text"] for word in said], [word["text"] for word in written])
    agreed = [(said[i], written[j]) for i, j in pairs
              if i is not None and j is not None and said[i]["text"] == written[j]["text"]]
    wrong = len(pairs) - len(agreed)
    invented, run = [], []
    for i, j in pairs + [(0, None)]:
        if i is None:
            run.append(written[j]["text"])
        else:
            if len(run) >= INVENTED_RUN:
                invented.append(" ".join(run))
            run = []
    return wrong / max(len(said), 1), invented, agreed


def of_others(written, agreed, others):
    """The words put under « Moi » that the others were saying at that moment."""
    mine = {id(word) for _, word in agreed}
    left, count = list(others), 0
    for word in written:
        if id(word) in mine:
            continue
        match = next((other for other in left if other["text"] == word["text"] and abs(other["ms"] - word["ms"]) < NEAR_MS), None)
        if match:
            left.remove(match)
            count += 1
    return count


def right_voice(agreed):
    """Share of the words under the right person, once each voice has been given its best name."""
    people = sorted({said["speaker"] for said, _ in agreed})
    voices = sorted({word["voice"] for _, word in agreed if word["voice"] is not None})
    pairs = [(said["speaker"], word["voice"]) for said, word in agreed]
    padded = voices + [None] * max(0, len(people) - len(voices))
    best = max(sum(pairs.count((person, voice)) for person, voice in zip(people, chosen) if voice is not None)
               for chosen in itertools.permutations(padded, len(people)))
    return best / max(len(pairs), 1), len(voices)


def percent(share):
    return f"{share * 100:.1f} %".replace(".", ",")


def table(head, rows):
    return "\n".join("| " + " | ".join(map(str, row)) + " |" for row in [head, ["---"] * len(head), *rows])


def main(folder):
    truth = json.loads((folder / "truth.json").read_text())
    said = [{"text": text, "ms": (word["start"] + word["end"]) * 500, "speaker": word["speaker"]}
            for word in truth["words"] for text in normalized(word["text"])]
    me = [word for word in said if word["speaker"] == truth["me"]]
    others = [word for word in said if word["speaker"] != truth["me"]]
    print(f"{len(me)} mots dits par « Moi », {len(others)} par les autres.\n")
    heard, micro, sentences, seconds = [], [], [], None
    for title, way in WAYS:
        transcripts = {held: json.loads((folder / f"{way}-{held}.json").read_text()) for held in ("headphones", "speakers")}
        seconds = transcripts["headphones"].get("seconds") or seconds
        written = spread([s for s in transcripts["headphones"]["segments"] if s["source"] == "system"])
        wrong, invented, agreed = errors(others, written)
        voice, voices = right_voice(agreed)
        names = [word for word in others if word["text"] in NAMES]
        found = sum(1 for word, _ in agreed if word["text"] in NAMES)
        heard.append([title, percent(wrong), len(invented), f"{found} sur {len(names)}", percent(voice), f"{voices} (3 en vrai)"])
        sentences += [(title, "les autres", text) for text in invented]
        for label, held, part in [("au casque", "headphones", "shown"), ("haut-parleurs, tel que reçu", "speakers", "segments"),
                                  ("haut-parleurs, notre filtre", "speakers", "shown")]:
            written = spread([s for s in transcripts[held][part] if s["source"] == "microphone"])
            wrong, invented, agreed = errors(me, written)
            borrowed = of_others(written, agreed, others)
            micro.append([title, label, percent(wrong), len(invented), percent(borrowed / max(len(written), 1))])
            sentences += [(title, label, text) for text in invented]
    print("Les autres (le son du Mac)\n")
    print(table(["", "Mots faux", "Phrases en trop", "Noms justes", "Bonne personne", "Voix trouvées"], heard))
    print("\nVous (le micro)\n")
    print(table(["", "Écoute", "Mots faux", "Phrases en trop", "Mots des autres sous « Moi »"], micro))
    if seconds:
        print(f"\nAttente de la relecture, pour cinq minutes d’appel : {seconds:.0f} s.")
    if sentences:
        print("\nLes phrases en trop (que personne n’a dites de ce côté) :")
        for title, where, text in sentences:
            print(f"- {title}, {where} : {text}")


if __name__ == "__main__":
    main(Path(sys.argv[1]))

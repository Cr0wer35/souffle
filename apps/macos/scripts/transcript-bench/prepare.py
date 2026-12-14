"""The sound of a call, made from the four microphones of a real meeting, and what was really said.

usage: prepare.py <folder>    (ROWS_URL: another source of the same shape, for `run.sh check`)
Writes `others.wav` (what the Mac plays), `me.wav` (one's microphone, with headphones), `me-echo.wav` (the same without:
the loudspeakers are heard in it) and `truth.json`.
"""
import json
import os
import subprocess
import sys
import urllib.request
from pathlib import Path

ROWS_URL = ("https://datasets-server.huggingface.co/rows?dataset=linagora/SUMM-RE&config=example&split=train"
            "&offset=0&length=10")
ME = "016"
# Loudspeakers heard by the microphone of a laptop: later, quieter, without their highs, with a little of the room.
ECHO = "volume=-15dB,adelay=90:all=1,lowpass=f=3800,aecho=0.8:0.5:35:0.25"


def mix(inputs, filters, output):
    command = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"]
    for path in inputs:
        command += ["-i", str(path)]
    command += ["-filter_complex", filters, "-map", "[out]", "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", str(output)]
    subprocess.run(command, check=True)


def main(folder):
    with urllib.request.urlopen(os.environ.get("ROWS_URL", ROWS_URL), timeout=60) as reply:
        rows = [row["row"] for row in json.load(reply)["rows"]]
    truth, tracks = [], {}
    for row in rows:
        speaker = row["speaker_id"]
        tracks[speaker] = folder / f"speaker-{speaker}.audio"
        if not tracks[speaker].exists():
            partial = tracks[speaker].with_suffix(".partial")
            urllib.request.urlretrieve(row["audio"][0]["src"], partial)
            partial.rename(tracks[speaker])
        truth += [{"speaker": speaker, "start": word["start"], "end": word["end"], "text": word["word"]}
                  for segment in row["segments"] for word in segment["words"]]
    me, others = tracks[ME], [path for speaker, path in sorted(tracks.items()) if speaker != ME]
    mix(others, f"amix=inputs={len(others)}:duration=longest:normalize=0,alimiter=limit=0.95[out]", folder / "others.wav")
    mix([me], "anull[out]", folder / "me.wav")
    mix([me, folder / "others.wav"], f"[1:a]{ECHO}[echo];[0:a][echo]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.95[out]",
        folder / "me-echo.wav")
    truth.sort(key=lambda word: word["start"])
    (folder / "truth.json").write_text(json.dumps({"me": ME, "words": truth}, ensure_ascii=False))
    print(f"{len(rows)} voix, {len(truth)} mots retranscrits à la main.")


if __name__ == "__main__":
    main(Path(sys.argv[1]))

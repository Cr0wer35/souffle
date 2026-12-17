"""The whole road without a key: voices of this Mac for the meeting, fakes for ElevenLabs. Only says that each piece hands
the right thing to the next one; what the fakes answer means nothing.

usage: check.py <TranscriptBench> <folder>
"""
import http.server
import json
import os
import subprocess
import sys
import threading
import wave
from pathlib import Path

here = Path(__file__).parent
SENTENCES = {"013": "Il nous faut une réponse rapide.", "014": "Le douze avril.", "015": "On garde la date du trois juin.",
             "016": "Je contacte les intervenants."}
received = []


class FakeAfter(http.server.BaseHTTPRequestHandler):
    """Gives a token to each live socket, and answers what « others » said, whatever the sound."""

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path.startswith("/v1/single-use-token/realtime_scribe?"):
            return self.reply({"token": "check"})
        fields = {part.split(b'name="')[1].split(b'"')[0].decode(): part.split(b"\r\n\r\n", 1)[1][:-2]
                  for part in body.split(b"--" + self.headers["Content-Type"].split("boundary=")[1].encode()) if b'name="' in part}
        received.append({name: value.decode() if name != "file" else value[:4] for name, value in fields.items()})
        words = [{"text": text, "type": "word", "start": i * 0.4, "end": i * 0.4 + 0.3, "speaker_id": "speaker_0", "logprob": 0}
                 for i, text in enumerate(SENTENCES["013"].split())]
        self.reply({"language_code": "fr", "text": "", "words": words})

    def reply(self, answer):
        reply = json.dumps(answer).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(reply)))
        self.end_headers()
        self.wfile.write(reply)

    def log_message(self, *_):
        pass


def rows(folder):
    made = []
    for index, (speaker, text) in enumerate(SENTENCES.items()):
        sound = folder / f"say-{speaker}.aiff"
        subprocess.run(["say", "-v", "Thomas", "-o", str(sound), text], check=True)
        words = [{"word": word, "start": index * 2 + i * 0.3, "end": index * 2 + i * 0.3 + 0.25} for i, word in enumerate(text.split())]
        made.append({"row": {"speaker_id": speaker, "audio": [{"src": sound.as_uri()}], "segments": [{"words": words}]}})
    path = folder / "rows.json"
    path.write_text(json.dumps({"rows": made}))
    return path.as_uri()


def number_words(path):
    """The sound the fake live transcription understands: each half second, at a constant level, is a numbered word."""
    with wave.open(str(path), "wb") as sound:
        sound.setparams((1, 2, 16_000, 0, "NONE", ""))
        for number in range(1, 13):
            sound.writeframes(number.to_bytes(2, "little") * 8_000)


def main(bench, folder):
    for old in folder.iterdir():
        old.unlink()
    after = http.server.ThreadingHTTPServer(("127.0.0.1", 0), FakeAfter)
    threading.Thread(target=after.serve_forever, daemon=True).start()
    port = 18998  # below those macOS hands out: the next one after `after` is often taken before the fake listens
    local = {**os.environ, "ELEVENLABS_API_KEY": "check", "ROWS_URL": rows(folder), "BENCH_PORT": str(port),
             "BENCH_LIVE": f"ws://127.0.0.1:{port}", "BENCH_AFTER": f"http://127.0.0.1:{after.server_port}"}
    live = subprocess.Popen([bench, "fake", str(folder)], env=local)
    try:
        subprocess.run([sys.executable, here / "prepare.py", folder], env=local, check=True)
        subprocess.run([bench, "after", folder], env=local, check=True, timeout=60)
        for name in ("others", "me", "me-echo"):
            number_words(folder / f"{name}.wav")
        subprocess.run([bench, "live", folder], env=local, check=True, timeout=120)
        subprocess.run([sys.executable, here / "score.py", folder], check=True)
    finally:
        live.terminate()
    assert len(received) == 3 and all(one["model_id"] == "scribe_v3" and one["file"] == b"RIFF" for one in received), received
    assert sorted(one["diarize"] for one in received) == ["false", "false", "true"], received
    heard = json.loads((folder / "live-speakers.json").read_text())["segments"]
    for source in ("system", "microphone"):
        words = " ".join(s["text"] for s in heard if s["source"] == source)
        assert words == " ".join(f"w{number}" for number in range(1, 13)), (source, words)
    print("\nok   the road is whole (the figures above come from fakes)")


if __name__ == "__main__":
    main(sys.argv[1], Path(sys.argv[2]))

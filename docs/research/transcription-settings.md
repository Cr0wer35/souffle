# Transcription: the settings we send, the ones we do not, and what the contract asks

Read 2026-12-14 in ElevenLabs' documentation (realtime and batch reference, guides, prices) and terms. **Nothing here is
measured on our side yet**: « to try » means the documentation gives a reason, not that it is better in French.

## Settings

| Setting | Ours | Documentation | Verdict |
|---|---|---|---|
| Model | `scribe_v3_live` everywhere | the most accurate live model; `scribe_v3` is the one for recorded sound | right live; second reading after a meeting waits for its measure |
| Sound | 16 kHz PCM | recommended | right |
| Language | sent when chosen | helps when known | right |
| End of a dictation | commit by hand on release | commits itself after about 36 s of sound | right |
| `keyterms` | the personal dictionary | 100 terms, 1,000 characters; +0.05 $ an hour while the list is not empty | right; send none when the dictionary is empty (done) |
| `previous_text` | not sent | free, under 50 characters, first chunk only | to try: the words before the cursor |
| `filter_background_audio` | not sent | free; refused with `include_timestamps` | to try: dictation, and the sound of the Mac in a meeting |
| Commit every 20 to 30 s, in a silence | no | « good practice to improve latency » | to try: dictations over 30 s |
| `turn_prediction` | `vad` in meetings | v3 live only; cuts at the end of a turn | to try: meetings |
| `vad_silence_threshold_secs` | default, not documented | 0.192 to 3 s; too short cuts people off | to try: meetings |
| `secondary_languages` | not sent | limits detection to the expected languages | to try: French with English words |
| `numbers_format` | not sent | batch v3 only | to try: second reading |

`scripts/transcript-bench` compares live and second reading on five minutes of a real French meeting transcribed by hand. It has
never been run with a key. It tries none of the settings above, and no short dictation.

## What the terms ask

- [Speech to text, 3.2](https://elevenlabs.io/speech-to-text-terms): before speech is captured in real time, disclose « clearly and
  prominently » that sound and transcripts are processed by ElevenLabs, its affiliates and its providers; a privacy notice will do.
  Hence the « Qui les traite » row, and no other name on an everyday screen.
- [OEM terms, 3.B](https://elevenlabs.io/oem-terms): under Free, Starter, Creator or Pro, offering the service inside one's own product is
  « expressly prohibited ». The [API terms](https://elevenlabs.io/elevenapi-terms) do speak of « Customer Applications » with users.
  **To settle in writing with ElevenLabs before the first paying user.**
- [Terms, EU, 4.d and 4.i](https://elevenlabs.io/terms-of-use-eu): content may be used to improve their models until the account opts out
  (« Data use »). To switch off on the account that serves Souffle.
- Anthropic's terms ask for no name.
- GDPR 13.1.e: recipients « or categories of recipients »; 13.1.f: a transfer outside the Union is said. Not read: the guidelines on
  naming them, and the court case on giving the names to whoever asks (C-154/21). To check with whoever writes the notice.

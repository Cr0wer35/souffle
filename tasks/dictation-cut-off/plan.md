---
validated: yes
---

# Dictation: no dash at the end of a dictation

Mathis, 2026-12-12: « Quand je parle avec lui il finit souvent avec un - » (screenshot: « Je viens de merge la 20- »).

Cause: the microphone stopped the instant the key was released. People release during the last syllable, the last
word is cut, and ElevenLabs marks a cut word with a dash.

- The microphone stays open 200 ms after the release (`DictationSession.releaseTail`), so the last syllable is heard.
  It adds 200 ms to the time between release and paste; the timeline still measures from the release.
- A dash after the last word of the transcript is removed before formatting (`SouffleCore/CutOffWord`, tested): hyphens
  inside a word (« peut-être »), scores (« 3-2 ») and a dash mid-sentence are kept.

## Verification

- [x] `make test`: `CutOffWordTests` seen failing before the rule, then the whole suite passes.
- [ ] Mathis, live: ten dictations released quickly, none ends with a dash, and the last word is complete.

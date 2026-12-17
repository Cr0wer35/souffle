#!/usr/bin/env bash
# Which transcription is right on a French meeting: ours, live (`scribe_v3_live`), or the same sound read again after the
# call (`scribe_v3`). The sound is the public extract of SUMM-RE (linagora/SUMM-RE, CC BY-SA 4.0): five minutes of a real
# meeting, four people with a microphone each, transcribed by hand. One of them is « Moi », the three others are the call.
#
#   ./scripts/transcript-bench/run.sh          asks for your ElevenLabs key, lasts six minutes, costs about 0.11 $
#   ./scripts/transcript-bench/run.sh score    counts the last results again, without calling anyone
#   ./scripts/transcript-bench/run.sh check    the same road against fakes on this Mac: no key, nothing leaves it
#
# The key is typed, never shown, never written. Sound and results stay in `.build/transcript-bench/`.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../.."
work="$app/.build/transcript-bench"
mode="${1:-measure}"
data="$work/data"
[[ $mode == check ]] && data="$work/check"
mkdir -p "$work/Sources/TranscriptBench" "$data"

if [[ $mode == score ]]; then exec python3 "$here/score.py" "$data"; fi

rsync -a --delete "$app/Sources/SouffleCore" "$work/Sources/"
for file in Meetings/Transcription/MeetingTranscriber Meetings/Transcription/ScribeLiveSession \
            Dictation/Transcription/ScribeSocket System/Log; do
  rsync -a "$app/Sources/Souffle/$file.swift" "$work/Sources/TranscriptBench/"
done
# The fake ElevenLabs of `check`. In place of Souffle's server, `OwnKeyTokens` asks for the tokens with the key, and gives the
# server's settings.
export SCRIBE_SETTINGS="$app/../../server/fixtures/scribe_session/cases.json"
rsync -a "$app/scripts/meeting-bench/FakeServers.swift" "$here"/*.swift "$work/Sources/TranscriptBench/"
sed -i '' 's#"com.cr0wer35.souffle"#"com.cr0wer35.souffle.bench"#' "$work/Sources/TranscriptBench/Log.swift"
request="$work/Sources/SouffleCore/Notetaker/ElevenLabsRequest.swift"
sed -i '' 's#"wss://api.elevenlabs.io/#(ProcessInfo.processInfo.environment["BENCH_LIVE"] ?? "wss://api.elevenlabs.io") + "/#' "$request"
grep -q BENCH_LIVE "$request" || { echo "The address of the live transcription moved: fix run.sh." >&2; exit 1; }
cat > "$work/Package.swift" <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "TranscriptBench", platforms: [.macOS(.v14)], targets: [
    .target(name: "SouffleCore"),
    .executableTarget(name: "TranscriptBench", dependencies: ["SouffleCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
])
P
if ! swift build --build-system native --package-path "$work" > "$work/build.log" 2>&1; then
  grep error "$work/build.log" | sort -u >&2; exit 1
fi
bench="$work/.build/debug/TranscriptBench"

if [[ $mode == check ]]; then
  python3 "$here/score_test.py"
  python3 "$here/check.py" "$bench" "$data"
  exit
fi

if [[ -z ${ELEVENLABS_API_KEY:-} ]]; then
  read -rsp "Clé ElevenLabs (elle ne s’affiche pas) : " ELEVENLABS_API_KEY < /dev/tty; echo
fi
export ELEVENLABS_API_KEY
[[ -n $ELEVENLABS_API_KEY ]] || { echo "Pas de clé, rien n’est envoyé." >&2; exit 1; }
python3 "$here/prepare.py" "$data"
rm -f "$data"/after-*.json "$data"/live-*.json
"$bench" after "$data"
echo "En direct : cinq minutes, au rythme d’un vrai appel."
caffeinate -i "$bench" live "$data"
unset ELEVENLABS_API_KEY
python3 "$here/score.py" "$data" | tee "$data/result.md"

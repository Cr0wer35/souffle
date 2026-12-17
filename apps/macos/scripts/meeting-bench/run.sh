#!/usr/bin/env bash
# The meeting bench: the app's real recorder, transcription sessions, token rules and SQLite store, with a fake microphone,
# a fake system sound and a fake ElevenLabs on this Mac. Nothing leaves 127.0.0.1, no permission is asked, no key is read.
# Every half second of sound is a numbered word, so a lost, doubled or misplaced word is seen.
#
#   ./scripts/meeting-bench/run.sh            every scenario, about two minutes
#   ./scripts/meeting-bench/run.sh freeze     one scenario
#   ./scripts/meeting-bench/run.sh soak 3600  an hour of meeting with random cuts
#   ./scripts/meeting-bench/run.sh moments    the same stops at moments that follow each other closely
#   ./scripts/meeting-bench/run.sh long       the outages that last and a meeting of an hour, about 62 minutes
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../.."
work="$app/.build/meeting-bench"
mkdir -p "$work/Sources/MeetingBench" "$work/runs"

rsync -a --delete "$app/Sources/SouffleCore" "$app/Sources/SouffleStorage" "$work/Sources/"
for file in Meetings/MeetingRecorder Meetings/ActiveMeeting Meetings/LiveCall Meetings/Capture/CaptureSpan Meetings/StayAwake \
            Meetings/Transcription/MeetingTranscriber Meetings/Transcription/ScribeLiveSession \
            Dictation/Transcription/ScribeSocket System/Log; do
  rsync -a "$app/Sources/Souffle/$file.swift" "$work/Sources/MeetingBench/"
done
rsync -a "$here"/*.swift "$work/Sources/MeetingBench/"
request="$work/Sources/SouffleCore/Notetaker/ElevenLabsRequest.swift"
sed -i '' 's#"wss://api.elevenlabs.io/#"ws://127.0.0.1:" + (ProcessInfo.processInfo.environment["BENCH_PORT"] ?? "18999") + "/#' "$request"
sed -i '' 's#"com.cr0wer35.souffle"#"com.cr0wer35.souffle.bench"#' "$work/Sources/MeetingBench/Log.swift"
if grep -rn '"wss://' "$work/Sources"; then echo "The bench would reach a real server: stopped." >&2; exit 1; fi

cat > "$work/Package.swift" <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "MeetingBench", platforms: [.macOS(.v14)], targets: [
    .target(name: "SouffleCore"),
    .target(name: "SouffleStorage", dependencies: ["SouffleCore"]),
    .executableTarget(name: "MeetingBench", dependencies: ["SouffleCore", "SouffleStorage"], swiftSettings: [.swiftLanguageMode(.v5)]),
])
P
if ! swift build --build-system native --package-path "$work" > "$work/build.log" 2>&1; then
  grep -E "error" "$work/build.log" | sort -u >&2; exit 1
fi
bench="$work/runs/bench-$$"
cp "$work/.build/debug/MeetingBench" "$bench"

if [[ ${1:-} == long || ${1:-} == moments ]]; then
  IFS=' ' read -r -a scenarios <<< "$("$bench" "$1")"; shift
elif [[ $# -gt 0 ]]; then
  scenarios=("$1"); shift
else
  IFS=' ' read -r -a scenarios <<< "$("$bench" all) after-crash"
fi
# An hour-long soak and a quick run can go on at the same time.
runs="$work/runs/$$"
rm -rf "$runs"; mkdir -p "$runs"
trap 'rm -f "$bench"' EXIT
port=$((20000 + $$ % 20000))
# `-s` and not `-i`: with the screen off after a background wake, `-i` does not hold and the Mac goes back to sleep.
caffeinate -s -w $$ &
pids=()
for name in "${scenarios[@]}"; do
  port=$((port + 1))
  (
    if [[ $name == after-crash ]]; then BENCH_PORT=$port "$bench" crash "$runs/$name" > /dev/null 2>&1 || true; fi
    BENCH_PORT=$port "$bench" "$name" "$runs/$name" "$@" > "$runs/$name.txt" 2>&1 || echo "FAILED $name (exit $?)" >> "$runs/$name.txt"
  ) &
  pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done
status=0
for name in "${scenarios[@]}"; do
  tail -1 "$runs/$name.txt"
  grep -q '^ok' "$runs/$name.txt" || { status=1; sed '$d' "$runs/$name.txt" | sed 's/^/      /'; }
done
exit $status

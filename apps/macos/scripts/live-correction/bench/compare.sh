#!/usr/bin/env bash
# The same lines corrected by each model whose key you give: how many are right, how long it takes, what it costs.
#
#   ./scripts/live-correction/bench/compare.sh          about 54 calls a model, under 0.05 $ in all
#
# Keys are typed, never shown, never written; an empty one skips its models. Only the made-up lines of the corpus are sent.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
results="$here/../../../.build/correction-bench/compare"
mkdir -p "$results"
ask() {
  if [[ -z ${!1:-} ]]; then read -rsp "Clé $2 (elle ne s’affiche pas, Entrée pour passer) : " "$1" < /dev/tty; echo; fi
  export "${1?}"
}
ask ANTHROPIC_API_KEY "Anthropic"
ask MISTRAL_API_KEY "Mistral"
ask OVH_AI_KEY "OVHcloud AI Endpoints"
ask GEMINI_API_KEY "Google Gemini"
models=()
[[ -n $ANTHROPIC_API_KEY ]] && models+=(haiku)
[[ -n $MISTRAL_API_KEY ]] && models+=(mistral-small-4 mistral-small-4-eu)
[[ -n $OVH_AI_KEY ]] && models+=(ovh-gemma-4 ovh-mistral-small-3.2)
[[ -n $GEMINI_API_KEY ]] && models+=(flash-lite)
[[ ${#models[@]} -gt 0 ]] || { echo "Pas de clé, rien n’est envoyé." >&2; exit 1; }
for model in "${models[@]}"; do
  echo "$model…"
  BENCH_MODEL="$model" "$here/run.sh" check > "$results/$model.txt" || echo "  a échoué : $results/$model.txt"
done
echo
grep -h "^| Model" "$results/${models[0]}.txt" && echo "|---|---|---|---|---|---|---|---|"
for model in "${models[@]}"; do grep -h "^| $model " "$results/$model.txt" || true; done

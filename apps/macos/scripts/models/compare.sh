#!/usr/bin/env bash
# The models Souffle could use, on the same made-up French: corrections, then reports of meetings. One table each: what is right,
# how long it takes, what it costs.
#
#   ./scripts/models/compare.sh               both tables, about 20 minutes; the price of each call is in the tables
#   ./scripts/models/compare.sh corrections   one of them: `corrections` or `reports`
#
# Keys are typed, never shown, never written. OpenRouter's opens every model but OVHcloud's. Only made-up text is sent.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
scripts="$here/.."
results="$scripts/../.build/models"
mkdir -p "$results"
ask() {
  if [[ -z ${!1+given} ]]; then read -rsp "Clé $2 (elle ne s’affiche pas, Entrée pour passer) : " "$1" < /dev/tty; echo; fi
  export "${1?}"
}
ask OPENROUTER_API_KEY "OpenRouter"
ask OVH_AI_KEY "OVHcloud AI Endpoints"
[[ -n $OPENROUTER_API_KEY$OVH_AI_KEY ]] || { echo "Pas de clé, rien n’est envoyé." >&2; exit 1; }

# $1 the models, $2 the script, $3 the file it goes to, then its arguments around the model's name.
corrections() { BENCH_MODEL="$1" "$scripts/live-correction/bench/run.sh" check; }
reports() { for meeting in meeting podcast workshop; do MEETING=$meeting "$scripts/meeting-claude/run.sh" --check "$1" 3 || true; done; }
table() {
  local job="$1" models=(); shift
  [[ -n $OPENROUTER_API_KEY ]] && models+=($1)
  [[ -n $OVH_AI_KEY ]] && models+=($2)
  for model in "${models[@]}"; do
    echo "${job}, ${model}…" >&2
    "$job" "$model" > "$results/$job-$model.txt" 2>&1 || true
    grep -m1 -E "^(error|unreadable)" "$results/$job-$model.txt" | cut -c1-200 >&2 || true
  done
  echo
  grep -h -m1 "^| Model" "$results/$job-${models[0]}.txt" || true
  for model in "${models[@]}"; do grep -h "^| $model " "$results/$job-$model.txt" || true; done
}
job="${1:-both}"
if [[ $job != reports ]]; then
  table corrections "haiku mistral-small-4 deepseek-chez-mistral gemini-flash-lite gpt-6-luna gemma-4" "ovh-gemma-4 ovh-mistral-small-3.2"
fi
if [[ $job != corrections ]]; then
  table reports "sonnet haiku deepseek-chez-mistral mistral-large-4 mistral-small-4 gemini-4-hydrogen gpt-6-luna" "ovh-deepseek"
fi

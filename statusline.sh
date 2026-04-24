#!/usr/bin/env bash
# Custom Claude Code status line.
# Row 1: ◆ model │ cwd │ ⎇ branch [●] │ $cost │ N% ctx [⚠]
# Row 2 (when ccusage block data is available): 5-hour block meter
#   default:  ⏱ [████░░░░] 45%  $2.51→$4.21  2h43m left
#   or (if CLAUDE_BLOCK_CAP_USD is set): $ [███░░░░] 12%  $2.51 / $20.00
set -o pipefail

input=$(cat)

R=$'\033[0m'; B=$'\033[1m'; D=$'\033[2m'
C_MODEL=$'\033[38;5;141m'
C_GIT=$'\033[38;5;108m'
C_DIRTY=$'\033[38;5;215m'
C_DIR=$'\033[38;5;111m'
C_LO=$'\033[38;5;108m'
C_MD=$'\033[38;5;179m'
C_HI=$'\033[38;5;174m'
C_SEP=$'\033[38;5;240m'
SEP="${C_SEP}│${R}"

model_name=$(jq -r '.model.display_name // "Claude"' <<<"$input")
model_id=$(jq -r '.model.id // ""' <<<"$input")
cwd=$(jq -r '.workspace.current_dir // .cwd // "."' <<<"$input")
cost=$(jq -r '.cost.total_cost_usd // 0' <<<"$input")
transcript=$(jq -r '.transcript_path // ""' <<<"$input")
exceeds=$(jq -r '.exceeds_200k_tokens // false' <<<"$input")

short_cwd="${cwd/#$HOME/~}"

git_seg=""
if [[ -d "$cwd" ]]; then
  br=$(git -C "$cwd" branch --show-current 2>/dev/null)
  [[ -z "$br" ]] && br=$(git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
  if [[ -n "$br" ]]; then
    if [[ -n $(git -C "$cwd" status --porcelain 2>/dev/null | head -n1) ]]; then
      git_seg=" ${C_DIRTY}⎇ ${br} ●${R}"
    else
      git_seg=" ${C_GIT}⎇ ${br}${R}"
    fi
  fi
fi

cost_fmt=$(awk -v c="$cost" 'BEGIN{printf "%.2f", c}')
cost_col="$C_LO"
awk -v c="$cost" 'BEGIN{exit !(c>0.5)}' && cost_col="$C_MD"
awk -v c="$cost" 'BEGIN{exit !(c>2.0)}' && cost_col="$C_HI"

ctx_seg=""
if [[ -f "$transcript" ]]; then
  cap=200000
  [[ "$model_id" == *"[1m]"* ]] && cap=1000000
  ctx_tokens=$(jq -s '
    map(select(.message.usage))
    | if length==0 then 0
      else (.[-1].message.usage
            | (.input_tokens // 0)
            + (.cache_read_input_tokens // 0)
            + (.cache_creation_input_tokens // 0)
            + (.output_tokens // 0))
      end' "$transcript" 2>/dev/null)
  if [[ "$ctx_tokens" =~ ^[0-9]+$ ]] && (( ctx_tokens > 0 )); then
    pct=$(awk -v t="$ctx_tokens" -v c="$cap" 'BEGIN{printf "%d", (t/c)*100}')
    ctx_col="$C_LO"
    (( pct >= 50 )) && ctx_col="$C_MD"
    (( pct >= 80 )) && ctx_col="$C_HI"
    ctx_seg=" ${ctx_col}${pct}% ctx${R}"
  fi
fi

warn_seg=""
[[ "$exceeds" == "true" ]] && warn_seg=" ${C_HI}⚠${R}"

# Stale-while-revalidate cache for ccusage block data (ccusage is ~2s, too slow on hot path).
CACHE_FILE="${TMPDIR:-/tmp}/claude-block-cache.json"
CACHE_MAX_AGE=15
now=$(date +%s)
cache_age=$(( now - $(stat -f %m "$CACHE_FILE" 2>/dev/null || echo 0) ))
if (( cache_age > CACHE_MAX_AGE )) && command -v ccusage >/dev/null 2>&1; then
  LOCK="${CACHE_FILE}.lock"
  if mkdir "$LOCK" 2>/dev/null; then
    (
      ccusage blocks --active --json >"${CACHE_FILE}.tmp" 2>/dev/null \
        && mv "${CACHE_FILE}.tmp" "$CACHE_FILE"
      rmdir "$LOCK"
    ) &
    disown 2>/dev/null || true
  fi
fi

make_bar() {
  local pct=$1 width=${2:-12}
  (( pct < 0 )) && pct=0
  (( pct > 100 )) && pct=100
  local filled=$(( pct * width / 100 ))
  local bar=""
  local i
  for ((i=0; i<filled; i++)); do bar+="█"; done
  for ((i=filled; i<width; i++)); do bar+="░"; done
  printf '%s' "$bar"
}

bar_color_for() {
  local pct=$1
  if (( pct >= 90 )); then printf '%s' "$C_HI"
  elif (( pct >= 66 )); then printf '%s' "$C_MD"
  else printf '%s' "$C_LO"
  fi
}

block_line=""
if [[ -s "$CACHE_FILE" ]] && jq -e '.blocks[0]' "$CACHE_FILE" >/dev/null 2>&1; then
  read -r start_s end_s cost_block proj_cost < <(jq -r '.blocks[0] | "\(.startTime|sub("\\.[0-9]+Z$";"Z")|fromdate) \(.endTime|sub("\\.[0-9]+Z$";"Z")|fromdate) \(.costUSD) \(.projection.totalCost // 0)"' "$CACHE_FILE")
  cb=$(awk -v c="$cost_block" 'BEGIN{printf "%.2f", c}')
  pj=$(awk -v c="$proj_cost" 'BEGIN{printf "%.2f", c}')
  if [[ -n "${CLAUDE_BLOCK_CAP_USD:-}" ]]; then
    cap_usd="$CLAUDE_BLOCK_CAP_USD"
    pct=$(awk -v c="$cost_block" -v m="$cap_usd" 'BEGIN{printf "%d", (c/m)*100}')
    bar=$(make_bar "$pct" 14)
    col=$(bar_color_for "$pct")
    block_line="${D}\$${R} ${col}${bar}${R} ${col}${pct}%${R} ${D}\$${cb} / \$${cap_usd}${R}"
  else
    total=$(( end_s - start_s ))
    (( total < 1 )) && total=1
    elapsed=$(( now - start_s ))
    (( elapsed < 0 )) && elapsed=0
    (( elapsed > total )) && elapsed=$total
    pct=$(( elapsed * 100 / total ))
    bar=$(make_bar "$pct" 14)
    col=$(bar_color_for "$pct")
    rem=$(( end_s - now )); (( rem < 0 )) && rem=0
    rh=$(( rem / 3600 )); rm=$(( (rem % 3600) / 60 ))
    if (( rh > 0 )); then time_str="${rh}h${rm}m"; else time_str="${rm}m"; fi
    block_line="${D}⏱${R} ${col}${bar}${R} ${col}${pct}%${R} ${D}\$${cb}→\$${pj} · ${time_str} left${R}"
  fi
fi

out="${C_MODEL}${B}◆ ${model_name}${R}"
out+=" ${SEP} ${C_DIR}${short_cwd}${R}"
[[ -n "$git_seg" ]] && out+=" ${SEP}${git_seg}"
out+=" ${SEP} ${cost_col}\$${cost_fmt}${R}"
[[ -n "$ctx_seg" ]] && out+=" ${SEP}${ctx_seg}"
out+="${warn_seg}"
[[ -n "$block_line" ]] && out+=$'\n'"${block_line}"

printf '%s' "$out"

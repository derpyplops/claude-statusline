#!/usr/bin/env bash
# Custom Claude Code status line.
# Row 1: ◆ model │ cwd │ ⎇ branch [●] │ $cost │ N% ctx
# Row 2 (Pro/Max, when Anthropic rate-limit data is available):
#   ⏱ [█████░░░░░░░░] 69%  5h resets 1h50m · 7d 11%
# Row 2 (no rate-limit data, ccusage present): falls back to the 5-hour cost block.
# Row 2 (with CLAUDE_BLOCK_CAP_USD set): spend-vs-cap meter from ccusage.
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
cwd=$(jq -r '.workspace.current_dir // .cwd // "."' <<<"$input")
cost=$(jq -r '.cost.total_cost_usd // 0' <<<"$input")
ctx_pct_raw=$(jq -r '.context_window.used_percentage // empty' <<<"$input")
q5_pct=$(jq -r '.rate_limits.five_hour.used_percentage // empty' <<<"$input")
q5_reset=$(jq -r '.rate_limits.five_hour.resets_at // empty' <<<"$input")
q7_pct=$(jq -r '.rate_limits.seven_day.used_percentage // empty' <<<"$input")
effort=$(jq -r '.effort.level // empty' <<<"$input")

short_cwd="${cwd/#$HOME/~}"

effort_seg=""
case "$effort" in
  xhigh)  effort_seg=" ${D}—${R} ${C_HI}xhi${R}" ;;
  high)   effort_seg=" ${D}—${R} ${C_MD}hi${R}" ;;
  medium) effort_seg=" ${D}—${R} ${C_LO}md${R}" ;;
  low)    effort_seg=" ${D}—${R} ${D}lo${R}" ;;
esac

pct_color() {
  local p=$1
  if (( p >= 80 )); then printf '%s' "$C_HI"
  elif (( p >= 50 )); then printf '%s' "$C_MD"
  else printf '%s' "$C_LO"
  fi
}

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
if [[ "$ctx_pct_raw" =~ ^[0-9.]+$ ]]; then
  pct=$(awk -v v="$ctx_pct_raw" 'BEGIN{printf "%d", v}')
  ctx_col=$(pct_color "$pct")
  ctx_seg=" ${ctx_col}${pct}% ctx${R}"
fi

make_bar() {
  local pct=$1 width=${2:-12}
  (( pct < 0 )) && pct=0
  (( pct > 100 )) && pct=100
  local filled=$(( pct * width / 100 ))
  local bar="" i
  for ((i=0; i<filled; i++)); do bar+="█"; done
  for ((i=filled; i<width; i++)); do bar+="░"; done
  printf '%s' "$bar"
}

fmt_rem() {
  local rem=$1
  (( rem < 0 )) && rem=0
  local d=$(( rem / 86400 ))
  local h=$(( (rem % 86400) / 3600 ))
  local m=$(( (rem % 3600) / 60 ))
  if (( d > 0 )); then printf '%dd%dh' "$d" "$h"
  elif (( h > 0 )); then printf '%dh%dm' "$h" "$m"
  else printf '%dm' "$m"
  fi
}

now=$(date +%s)
block_line=""

if [[ "$q5_pct" =~ ^[0-9.]+$ ]]; then
  # Anthropic-reported quota: authoritative.
  p5=$(awk -v v="$q5_pct" 'BEGIN{printf "%d", v}')
  col5=$(pct_color "$p5")
  bar=$(make_bar "$p5" 14)
  block_line="${D}⏱${R} ${col5}${bar}${R} ${col5}${p5}%${R} ${D}5h${R}"
  if [[ "$q5_reset" =~ ^[0-9]+$ ]]; then
    block_line+=" ${D}resets $(fmt_rem $((q5_reset - now)))${R}"
  fi
  if [[ "$q7_pct" =~ ^[0-9.]+$ ]]; then
    p7=$(awk -v v="$q7_pct" 'BEGIN{printf "%d", v}')
    col7=$(pct_color "$p7")
    block_line+=" ${C_SEP}·${R} ${D}7d${R} ${col7}${p7}%${R}"
  fi
else
  # Fallback: ccusage-based 5-hour cost block (stale-while-revalidate cache).
  CACHE_FILE="${TMPDIR:-/tmp}/claude-block-cache.json"
  CACHE_MAX_AGE=15
  cache_age=$(( now - $(stat -f %m "$CACHE_FILE" 2>/dev/null || stat -c %Y "$CACHE_FILE" 2>/dev/null || echo 0) ))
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

  if [[ -s "$CACHE_FILE" ]] && jq -e '.blocks[0]' "$CACHE_FILE" >/dev/null 2>&1; then
    read -r start_s end_s cost_block proj_cost < <(jq -r '.blocks[0] | "\(.startTime|sub("\\.[0-9]+Z$";"Z")|fromdate) \(.endTime|sub("\\.[0-9]+Z$";"Z")|fromdate) \(.costUSD) \(.projection.totalCost // 0)"' "$CACHE_FILE")
    cb=$(awk -v c="$cost_block" 'BEGIN{printf "%.2f", c}')
    pj=$(awk -v c="$proj_cost" 'BEGIN{printf "%.2f", c}')
    if [[ -n "${CLAUDE_BLOCK_CAP_USD:-}" ]]; then
      cap_usd="$CLAUDE_BLOCK_CAP_USD"
      pct=$(awk -v c="$cost_block" -v m="$cap_usd" 'BEGIN{printf "%d", (c/m)*100}')
      bar=$(make_bar "$pct" 14)
      col=$(pct_color "$pct")
      block_line="${D}\$${R} ${col}${bar}${R} ${col}${pct}%${R} ${D}\$${cb} / \$${cap_usd}${R}"
    else
      total=$(( end_s - start_s )); (( total < 1 )) && total=1
      elapsed=$(( now - start_s ))
      (( elapsed < 0 )) && elapsed=0
      (( elapsed > total )) && elapsed=$total
      pct=$(( elapsed * 100 / total ))
      bar=$(make_bar "$pct" 14)
      col=$(pct_color "$pct")
      rem=$(( end_s - now ))
      block_line="${D}⏱${R} ${col}${bar}${R} ${col}${pct}%${R} ${D}\$${cb}→\$${pj} · $(fmt_rem "$rem") left${R}"
    fi
  fi
fi

out="${C_MODEL}${B}◆ ${model_name}${R}${effort_seg}"
out+=" ${SEP} ${C_DIR}${short_cwd}${R}"
[[ -n "$git_seg" ]] && out+=" ${SEP}${git_seg}"
out+=" ${SEP} ${cost_col}\$${cost_fmt}${R}"
[[ -n "$ctx_seg" ]] && out+=" ${SEP}${ctx_seg}"
[[ -n "$block_line" ]] && out+=$'\n'"${block_line}"

printf '%s' "$out"

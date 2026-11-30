#!/usr/bin/env bash
#
# Claude Code status line. Claude Code pipes session JSON on stdin and shows
# whatever this prints. Schema: https://code.claude.com/docs/en/statusline
#
#   󰚩 Opus │  dev-setup │  main +1 ~3 ?2 │ 84k tok │ $1.23
#
# Linked to ~/.claude/statusline.sh by `bootstrap.sh claude`.
# Icons need Nerd Font glyphs in the terminal.

input=$(cat)

US=$'\x1f' # non-whitespace field separator so empty fields survive `read`
IFS="$US" read -r model dir tokens cost < <(
  jq -r --arg us "$US" '[
    (.model.display_name // .model.id // "?"),
    (.workspace.current_dir // .cwd // ""),
    (.context_window.total_input_tokens // 0),
    (.cost.total_cost_usd // 0)
  ] | map(tostring) | join($us)' <<<"$input"
)

# Colours
RST=$'\033[0m'
DIM=$'\033[2m'
BLUE=$'\033[34m'
MAGENTA=$'\033[35m'
GREEN=$'\033[32m'
YELLOW=$'\033[33m'
RED=$'\033[31m'
CYAN=$'\033[36m'

SEP=" ${DIM}│${RST} "
parts=()

# Model
parts+=("${DIM}󰚩 ${model}${RST}")

# Directory: repo name if in a git repo, else folder name. Then git status.
name=$(basename "${dir:-$PWD}")
git_part=""
if [ -n "$dir" ] && top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then
  name=$(basename "$top")

  # One porcelain v2 call gives branch + per-file states.
  # --no-optional-locks: don't fight with git commands running in the repo.
  status=$(git -C "$dir" --no-optional-locks status --porcelain=v2 --branch 2>/dev/null)
  read -r branch staged modified untracked < <(awk '
    /^# branch.head / { b = $3 }
    /^# branch.oid /  { oid = substr($3, 1, 7) }
    /^[12u] / {
      x = substr($2, 1, 1); y = substr($2, 2, 1)
      if (x != ".") s++
      if (y != ".") m++
    }
    /^\? / { u++ }
    END {
      if (b == "(detached)") b = oid
      printf "%s %d %d %d\n", b, s, m, u
    }' <<<"$status")

  git_part="${MAGENTA} ${branch}${RST}"
  [ "$staged" -gt 0 ]    && git_part+=" ${GREEN}+${staged}${RST}"
  [ "$modified" -gt 0 ]  && git_part+=" ${YELLOW}~${modified}${RST}"
  [ "$untracked" -gt 0 ] && git_part+=" ${RED}?${untracked}${RST}"
fi
parts+=("${BLUE} ${name}${RST}")
[ -n "$git_part" ] && parts+=("$git_part")

# Context tokens (input + cache, from the last API response). 0 = no response yet.
if [ "${tokens:-0}" -gt 0 ] 2>/dev/null; then
  tok=$(awk -v t="$tokens" 'BEGIN {
    if (t >= 1000000) printf "%.1fM", t / 1000000
    else if (t >= 1000) printf "%dk", t / 1000
    else printf "%d", t
  }')
  parts+=("${CYAN}${tok} tok${RST}")
fi

# Session cost; yellow past $5.
cost_fmt=$(printf '$%.2f' "$cost")
if awk -v c="$cost" 'BEGIN { exit !(c >= 5) }'; then
  parts+=("${YELLOW}${cost_fmt}${RST}")
else
  parts+=("$cost_fmt")
fi

# Join with separators.
out="${parts[0]}"
for p in "${parts[@]:1}"; do out+="${SEP}${p}"; done
printf '%s\n' "$out"

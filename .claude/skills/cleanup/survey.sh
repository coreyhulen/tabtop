#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail

git fetch --quiet origin
main="$(git worktree list --porcelain | sed -n '1s/^worktree //p')"
pulls="$(gh pr list --state all --limit 1000 --json number,state,headRefOid,headRefName --jq '.[] | [.state, .number, .headRefOid, .headRefName] | @tsv')"
folders="$(lsof -a -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' || true)"
programs="$(ps -axo comm=)"
command_link="$(readlink "$(command -v tabtop || true)" 2>/dev/null || true)"
shopt -s nullglob
setups=(
    "$HOME/Library/Application Support/Tabtop/ai-apps.json"
    "$HOME/Library/Application Support/Claude/claude_desktop_config.json"
    "$HOME/.claude.json" "$HOME/.claude/settings.json" "$HOME/.cursor/mcp.json"
    "$HOME/.codex/config.toml" "${CODEX_HOME:-$HOME/.codex}/config.toml"
    "$HOME/.grok/"*.json "$HOME/.grok/"*.toml
)
for file in "${setups[@]}"; do
    if [ -e "$file" ] && [ ! -r "$file" ]; then echo "Cannot read $file, so it is not known which copies of Tabtop AI apps use." >&2; exit 1; fi
done

is_under() { awk -v folder="$1" '$0 == folder || index($0, folder "/") == 1 { found = 1 } END { exit !found }'; }

pull_with() { awk -F '\t' -v state="$1" -v commit="$2" -v branch="$3" '$1 == state && ($3 == commit || (branch != "" && $4 == branch)) { print $2; exit }' <<<"$pulls"; }

ai_app_uses() {
    local file text
    for file in "${setups[@]}"; do
        [ -e "$file" ] || continue
        text="$(tr -d '\\' < "$file")"
        if [[ "$text" == *"${1#"$HOME"/}/dist/"* || "$text" == *"${1#"$HOME"/}/.build/"* ]]; then return 0; fi
    done
    return 1
}

merged_pull_holding() {
    local state number tip
    while IFS=$'\t' read -r state number tip _; do
        [ "$state" = MERGED ] || continue
        if [ "$tip" = "$1" ] || git merge-base --is-ancestor "$1" "$tip" 2>/dev/null; then echo "$number"; return; fi
    done <<<"$pulls"
}

describe() {
    local path="$1" commit="$2" branch="$3" number changes
    if [ "$path" = "$main" ] || [ "$branch" = main ]; then echo "PROTECTED|never removed"; return; fi
    if [ ! -d "$path" ]; then echo "MISSING|the folder is gone"; return; fi
    if is_under "$path" <<<"$programs"; then echo "IN_USE|Tabtop or another program runs from it"; return; fi
    if [[ "$command_link" == "$path/"* ]]; then echo "IN_USE|the tabtop command links to it"; return; fi
    if ai_app_uses "$path"; then echo "IN_USE|an AI app was set up with it"; return; fi
    if is_under "$path" <<<"$folders"; then echo "IN_USE|a terminal or an AI session is in it"; return; fi
    changes="$(git -C "$path" status --porcelain | wc -l | tr -d ' ')"
    if [ "$changes" != 0 ]; then echo "DIRTY|$changes changed files"; return; fi
    number="$(pull_with OPEN "$commit" "$branch")"
    if [ -n "$number" ]; then echo "OPEN_PR|#$number is open"; return; fi
    number="$(pull_with MERGED "$commit" "")"
    if [ -n "$number" ]; then echo "READY|#$number is merged and holds every commit"; return; fi
    if git merge-base --is-ancestor "$commit" origin/main; then echo "NEW|no commits that main lacks"; return; fi
    number="$(merged_pull_holding "$commit")"
    if [ -n "$number" ]; then echo "READY|#$number is merged and holds every commit"; return; fi
    number="$(pull_with MERGED "$commit" "$branch")"
    if [ -n "$number" ]; then echo "UNMERGED|commits that merged #$number lacks"; return; fi
    echo "NO_PR|no pull request holds its commits"
}

report() {
    [ -n "$path" ] || return 0
    local answer
    answer="$(describe "$path" "$commit" "$branch")"
    if [[ "$answer" == READY* && -e "$path/dist/Tabtop.app" ]]; then answer+=", but ask first: it has a built Tabtop"; fi
    printf '%-10s %-26s %-36s %s\n' "${answer%%|*}" "$(basename "$path")" "${branch:-(detached)}" "${answer#*|}"
}

path='' commit='' branch=''
while IFS= read -r line; do
    case "$line" in
        "worktree "*) path="${line#worktree }" ;;
        "HEAD "*) commit="${line#HEAD }" ;;
        "branch "*) branch="${line#branch refs/heads/}" ;;
        "") report; path='' commit='' branch='' ;;
    esac
done < <(git worktree list --porcelain)
report

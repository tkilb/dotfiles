#!/usr/bin/env bash
# Tests that drift builds its scan list from drift.yaml. Run: bash test-scan.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRIFT="$HERE/../drift.sh"

FAILS=0
check() { if [[ "$2" -eq 0 ]]; then echo "PASS: $1"; else echo "FAIL: $1"; FAILS=$((FAILS + 1)); fi; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" MACHINE=test-box
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME/.config/drift" "$HOME/.local/bin" "$HOME/Git/a" "$HOME/Git/b" "$HOME/Solo" "$HOME/Hidden" "$HOME/Elsewhere"
for d in Git/a Git/b Solo Hidden Elsewhere; do git init -q "$HOME/$d"; done

cat >"$HOME/.config/drift/drift.yaml" <<'YAML'
- path: ~/Git/*
- path: ~/Solo
  origin: git@example.com:x/solo.git
- path: ~/Git/a
- path: ~/Missing
- path: ~/Hidden
  machines:
    - other-box
YAML

OUT="$(bash "$DRIFT" --no-fetch --all 2>&1)"

check "scans glob children" "$(grep -q 'Git/a' <<<"$OUT"; echo $?)"
check "scans glob second child" "$(grep -q 'Git/b' <<<"$OUT"; echo $?)"
check "scans single path" "$(grep -q 'Solo' <<<"$OUT"; echo $?)"
check "lists a repeated repo once" "$([[ "$(grep -c 'Git/a' <<<"$OUT")" -eq 1 ]]; echo $?)"
check "skips missing paths silently" "$(! grep -q 'Missing' <<<"$OUT"; echo $?)"
check "skips other-machine entry" "$(! grep -q 'Hidden' <<<"$OUT"; echo $?)"
check "ignores unlisted repo" "$(! grep -q 'Elsewhere' <<<"$OUT"; echo $?)"

[[ $FAILS -eq 0 ]] && echo "All passed" || { echo "$FAILS failed"; echo "$OUT"; exit 1; }

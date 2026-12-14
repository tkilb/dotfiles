#!/usr/bin/env bash
# Tests for linker's symlink phase and unified table output. Run: bash test-links.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINKER="$HERE/../linker.sh"

FAILS=0
check() { if [[ "$2" -eq 0 ]]; then echo "PASS: $1"; else echo "FAIL: $1"; FAILS=$((FAILS + 1)); fi; }
has() { grep -Eq "$1" <<<"$2"; echo $?; }
hasnt() { ! grep -Eq "$1" <<<"$2"; echo $?; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" MACHINE=test-box COLUMNS=100
mkdir -p "$HOME/.local/bin" "$HOME/.config/linker" "$HOME/.config/drift" "$HOME/src"
ln -s "$LINKER" "$HOME/.local/bin/linker"
: >"$HOME/.config/drift/drift.yaml" # keep the test off the real manifest and the network
for n in new same wrong plain other; do echo "$n" >"$HOME/src/$n"; done

mkdir -p "$HOME/.cfg"
ln -s "$HOME/src/same" "$HOME/.cfg/same"
ln -s "$HOME/src/new" "$HOME/.cfg/wrong"
echo "mine" >"$HOME/.cfg/plain"

cat >"$HOME/.config/linker/linker.yaml" <<YAML
- name: new
  source: $HOME/src/new
  path: ~/.cfg/new
- name: same
  source: $HOME/src/same
  path: ~/.cfg/same
- name: wrong
  source: $HOME/src/wrong-target
  path: ~/.cfg/wrong
- name: plain
  source: $HOME/src/plain
  path: ~/.cfg/plain
- name: gone
  source: $HOME/src/does-not-exist
  path: ~/.cfg/gone
- name: deep
  source: $HOME/src/new
  path: ~/.cfg/aaaaaaaa/bbbbbbbb/cccccccc/dddddddd/eeeeeeee/ffffffff/final-file
- name: long
  source: $HOME/src/new
  path: ~/.gemini/antigravity-cli/settings.json
- name: other
  source: $HOME/src/other
  path: ~/.cfg/other
  machines:
    - elsewhere
YAML
echo "x" >"$HOME/src/wrong-target"

OUT="$(bash "$LINKER" 2>&1)"
RC=$?

check "exits zero" "$RC"
check "no repo rows (test is isolated from the real drift.yaml)" "$(hasnt '^repo ' "$OUT")"
check "deep path truncated from the left" "$(has '\.\.\.[^ ]*ffffffff/final-file +linked' "$OUT")"
check "deep path prefix dropped" "$(hasnt 'aaaaaaaa' "$OUT")"
check "40-char path is not truncated" "$(has '~/\.gemini/antigravity-cli/settings\.json +linked' "$OUT")"
check "short paths are not truncated" "$(has '~/\.cfg/new +linked' "$OUT")"
check "link detail is shown in full" "$(has 'linked +-> src/new$' "$OUT")"
check "has table header" "$(has '^TYPE +PATH +RESULT +DETAIL' "$OUT")"
check "new link created" "$([[ "$(readlink "$HOME/.cfg/new")" == "$HOME/src/new" ]]; echo $?)"
check "new link reported as linked" "$(has 'link +.*\.cfg/new +linked' "$OUT")"
check "wrong symlink repointed" "$([[ "$(readlink "$HOME/.cfg/wrong")" == "$HOME/src/wrong-target" ]]; echo $?)"
check "wrong symlink reported as relinked" "$(has 'link +.*\.cfg/wrong +relinked' "$OUT")"
check "plain file backed up" "$([[ "$(cat "$HOME/.cfg/plain.bak")" == mine ]]; echo $?)"
check "plain file reported as linked with backup" "$(has 'link +.*\.cfg/plain +linked +\(backup\) -> ' "$OUT")"
check "missing source reported" "$(has 'link +.*\.cfg/gone +missing' "$OUT")"
check "unchanged link hidden by default" "$(hasnt '\.cfg/same' "$OUT")"
check "other-machine entry hidden by default" "$(hasnt '\.cfg/other' "$OUT")"
check "no per-action text dump" "$(hasnt 'Creating symlink|Removing existing|Backing up|Skipping ' "$OUT")"
check "compact footer counts hidden rows" "$(has '^[0-9]+ of [0-9]+ shown \(-a for all\)' "$OUT")"
check "columns use a two-space gap" "$(has '^TYPE  PATH' "$OUT")"
check "link detail drops the ~/ prefix" "$(has 'linked +-> [^~/ ]' "$OUT")"

OUT2="$(bash "$LINKER" 2>&1)"
check "second run has no linked rows" "$(hasnt ' linked | relinked ' "$OUT2")"
OUT3="$(bash "$LINKER" --all 2>&1)"
check "--all shows unchanged link as ok" "$(has 'link +.*\.cfg/same +ok' "$OUT3")"
check "--all shows other-machine as skipped" "$(has 'link +.*\.cfg/other +skipped +other machine$' "$OUT3")"

[[ $FAILS -eq 0 ]] && echo "All passed" || { echo "$FAILS failed"; echo "$OUT" | awk "{print length(\$0) \": \" \$0}"; exit 1; }

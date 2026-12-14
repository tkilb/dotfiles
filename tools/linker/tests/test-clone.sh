#!/usr/bin/env bash
# Tests for linker's repo-clone phase. Run: bash test-clone.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINKER="$HERE/../linker.sh"

FAILS=0
check() { # name condition-exit-code
  if [[ "$2" -eq 0 ]]; then echo "PASS: $1"; else echo "FAIL: $1"; FAILS=$((FAILS + 1)); fi
}

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" MACHINE=test-box GIT_TERMINAL_PROMPT=0 COLUMNS=100
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME/.local/bin" "$HOME/.config/linker" "$HOME/.config/drift"
ln -s "$LINKER" "$HOME/.local/bin/linker"
: >"$HOME/.config/linker/linker.yaml"

make_origin() { # name -> bare repo with one commit
  git init -q --bare "$T/origins/$1.git"
  git clone -q "$T/origins/$1.git" "$T/seed-$1" 2>/dev/null
  git -C "$T/seed-$1" commit -q --allow-empty -m init
  git -C "$T/seed-$1" push -q origin HEAD 2>/dev/null
}
for n in fresh exists mismatch emptydir other; do make_origin "$n"; done

# Pre-existing states
git clone -q "$T/origins/exists.git" "$HOME/Repos/exists"
git clone -q "$T/origins/other.git" "$HOME/Repos/mismatch"
mkdir -p "$HOME/Repos/notrepo" "$HOME/Repos/emptydir"
echo keep >"$HOME/Repos/notrepo/file.txt"

cat >"$HOME/.config/drift/drift.yaml" <<YAML
- path: ~/Repos/fresh
  origin: $T/origins/fresh.git
- path: ~/Deep/Nested/fresh2
  origin: $T/origins/fresh.git
- path: ~/Repos/exists
  origin: $T/origins/exists.git
- path: ~/Repos/mismatch
  origin: $T/origins/mismatch.git
- path: ~/Repos/notrepo
  origin: $T/origins/fresh.git
- path: ~/Repos/emptydir
  origin: $T/origins/emptydir.git
- path: ~/Repos/broken
  origin: $T/origins/does-not-exist.git
- path: ~/Repos/otherbox
  origin: $T/origins/fresh.git
  machines:
    - some-other-machine
- path: ~/Repos/scanonly
- path: ~/Repos/globbed/*
YAML

OUT="$(bash "$LINKER" 2>&1)"
RC=$?

check "linker exits zero despite a failed clone" "$RC"
check "clones a missing repo" "$([[ -d $HOME/Repos/fresh/.git ]]; echo $?)"
check "creates missing parent directories" "$([[ -d $HOME/Deep/Nested/fresh2/.git ]]; echo $?)"
check "clones into an empty directory" "$([[ -d $HOME/Repos/emptydir/.git ]]; echo $?)"
check "reports cloned" "$(grep -E 'Repos/fresh .*cloned' <<<"$OUT" >/dev/null; echo $?)"
check "hides existing repo by default" "$(! grep -E 'Repos/exists ' <<<"$OUT" >/dev/null; echo $?)"
check "--all reports existing repo" "$(bash "$LINKER" --all 2>&1 | grep -E 'Repos/exists +ok' >/dev/null; echo $?)"
check "reports origin mismatch" "$(grep -E 'Repos/mismatch .*origin mismatch' <<<"$OUT" >/dev/null; echo $?)"
check "leaves mismatched repo origin unchanged" \
  "$([[ "$(git -C "$HOME/Repos/mismatch" remote get-url origin)" == "$T/origins/other.git" ]]; echo $?)"
check "warns and skips non-repo directory" "$(grep -E 'Repos/notrepo .*not a git repo' <<<"$OUT" >/dev/null; echo $?)"
check "does not touch non-repo contents" "$([[ -f $HOME/Repos/notrepo/file.txt && ! -d $HOME/Repos/notrepo/.git ]]; echo $?)"
check "failed detail drops the fatal: prefix" "$(! grep -E 'Repos/broken .*fatal:' <<<"$OUT" >/dev/null; echo $?)"
check "non-repo detail is compact" "$(grep -E 'Repos/notrepo .*not a git repo +non-empty$' <<<"$OUT" >/dev/null; echo $?)"
check "reports failed clone" "$(grep -E 'Repos/broken .*failed' <<<"$OUT" >/dev/null; echo $?)"
check "skips other-machine entry" "$([[ ! -e $HOME/Repos/otherbox ]]; echo $?)"
check "does not clone scan-only entry" "$([[ ! -e $HOME/Repos/scanonly ]]; echo $?)"
check "does not clone glob entry" "$([[ ! -e $HOME/Repos/globbed ]]; echo $?)"
check "failed detail is shown in full" "$(grep -E 'Repos/broken .*failed .*does-not-exist\.git. does not exist$' <<<"$OUT" >/dev/null; echo $?)"
check "failed detail has no ellipsis" "$(! grep -E 'Repos/broken .*\.\.\.$' <<<"$OUT" >/dev/null; echo $?)"
check "table has header" "$(grep -E '^TYPE +PATH +RESULT +DETAIL' <<<"$OUT" >/dev/null; echo $?)"

[[ $FAILS -eq 0 ]] && echo "All passed" || { echo "$FAILS failed"; echo "$OUT"; exit 1; }

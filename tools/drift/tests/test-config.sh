#!/usr/bin/env bash
# Tests for tools/drift/config.sh (drift.yaml parser). Run: bash test-config.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../config.sh
source "$HERE/../config.sh"

FAILS=0
check() { # name expected actual
  if [[ "$2" == "$3" ]]; then
    echo "PASS: $1"
  else
    echo "FAIL: $1"
    echo "  expected: $(printf '%q' "$2")"
    echo "  actual:   $(printf '%q' "$3")"
    FAILS=$((FAILS + 1))
  fi
}

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
cat >"$T/drift.yaml" <<'YAML'
# comment line
- path: ~/.dotfiles
  origin: git@github.com:tkilb/dotfiles.git
  machines:
    - linux-box
    - work-book

- path: ~/Git/*
  machines:
    - linux-box

- path: ~/.config/alfred # trailing comment
  machines:
    - work-book

- path: "~/Quoted"
  origin: 'git@github.com:tkilb/quoted.git' # note

- path: ~/Open
YAML

HOME=/home/t MACHINE=work-book
check "work-book entries" \
  $'/home/t/.dotfiles|git@github.com:tkilb/dotfiles.git\n/home/t/.config/alfred|\n/home/t/Quoted|git@github.com:tkilb/quoted.git\n/home/t/Open|' \
  "$(drift_config_entries "$T/drift.yaml")"

MACHINE=linux-box
check "linux-box entries (glob kept, no origin)" \
  $'/home/t/.dotfiles|git@github.com:tkilb/dotfiles.git\n/home/t/Git/*|\n/home/t/Quoted|git@github.com:tkilb/quoted.git\n/home/t/Open|' \
  "$(drift_config_entries "$T/drift.yaml")"

MACHINE=steam-deck
check "unlisted machine only gets unscoped entries" \
  $'/home/t/Quoted|git@github.com:tkilb/quoted.git\n/home/t/Open|' \
  "$(drift_config_entries "$T/drift.yaml")"

cat >"$T/alias.yaml" <<'YAML'
- path: ~/Notes/personal
  origin: git@github.com-alias:tkilb/n.git
  machines:
    - work-book
- path: ~/Notes/personal
  origin: git@github.com:tkilb/n.git
  machines:
    - linux-box
YAML
MACHINE=work-book
check "same path, per-machine origin (work-book)" \
  "/home/t/Notes/personal|git@github.com-alias:tkilb/n.git" "$(drift_config_entries "$T/alias.yaml")"
MACHINE=linux-box
check "same path, per-machine origin (linux-box)" \
  "/home/t/Notes/personal|git@github.com:tkilb/n.git" "$(drift_config_entries "$T/alias.yaml")"

MACHINE=""
check "unset MACHINE returns every entry" "5" \
  "$(drift_config_entries "$T/drift.yaml" | wc -l | tr -d ' ')"

[[ $FAILS -eq 0 ]] && echo "All passed" || { echo "$FAILS failed"; exit 1; }

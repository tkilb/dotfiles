#!/usr/bin/env bash
#
# Shared reader for drift.yaml, sourced by drift and linker.
#
# Entry format (list of maps):
#   - path: ~/Notes/personal        # required; a trailing /* scans children
#     origin: git@host:user/repo.git # optional; linker clones when present
#     machines:                      # optional; omitted means every machine
#       - linux-box

# Print the path of drift.yaml, preferring the linked ~/.config copy.
# Args: dotfiles_dir
drift_config_file() {
  local dotfiles_dir="$1"
  if [[ -f "$HOME/.config/drift/drift.yaml" ]]; then
    echo "$HOME/.config/drift/drift.yaml"
  elif [[ -f "$dotfiles_dir/drift/drift.yaml" ]]; then
    echo "$dotfiles_dir/drift/drift.yaml"
  fi
}

# Strip surrounding quotes and trailing comments from a YAML scalar.
drift_config_clean() {
  local value="$1"
  value="${value%%[[:space:]]#*}"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  value="${value#[\"\']}"
  value="${value%[\"\']}"
  echo "$value"
}

# Print "path|origin" per entry that applies to $MACHINE, with ~ expanded.
# An unset MACHINE matches every entry. Args: yaml_file
drift_config_entries() {
  local file="$1"
  local path="" origin="" in_machines=false
  local -a machines=()

  _drift_config_emit() {
    [[ -z "$path" ]] && return
    local match=false m
    if [[ -z "${MACHINE:-}" || ${#machines[@]} -eq 0 ]]; then
      match=true
    else
      for m in "${machines[@]}"; do
        [[ "$m" == "$MACHINE" ]] && match=true
      done
    fi
    [[ "$match" == true ]] && echo "${path/#\~/$HOME}|$origin"
    return 0
  }

  local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ -z "${line// /}" ]] && continue

    if [[ "$line" =~ ^-[[:space:]]+path:[[:space:]]*(.+)$ ]]; then
      _drift_config_emit
      path="$(drift_config_clean "${BASH_REMATCH[1]}")"
      origin=""
      machines=()
      in_machines=false
    elif [[ "$line" =~ ^[[:space:]]+origin:[[:space:]]*(.+)$ ]]; then
      origin="$(drift_config_clean "${BASH_REMATCH[1]}")"
    elif [[ "$line" =~ ^[[:space:]]+machines:[[:space:]]*$ ]]; then
      in_machines=true
    elif [[ "$in_machines" == true && "$line" =~ ^[[:space:]]+-[[:space:]]+(.+)$ ]]; then
      machines+=("$(drift_config_clean "${BASH_REMATCH[1]}")")
    fi
  done <"$file"
  _drift_config_emit
  unset -f _drift_config_emit
}

#!/usr/bin/env bash

set -euo pipefail

# Load environment variables from ~/.profile if it exists
if [[ -f ~/.profile ]]; then
  source ~/.profile
fi

# Self-link to ~/.local/bin/linker if not already symlinked
SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
BIN_LINK="$HOME/.local/bin/linker"
if [[ ! -e "$BIN_LINK" ]]; then
  mkdir -p "$HOME/.local/bin"
  ln -s "$SCRIPT_PATH" "$BIN_LINK"
  echo "Created symlink: $BIN_LINK -> $SCRIPT_PATH"
fi

# Resolve symlink to get actual script location
SCRIPT_REAL_PATH="$(readlink "${BASH_SOURCE[0]}" || echo "${BASH_SOURCE[0]}")"
if [[ "$SCRIPT_REAL_PATH" != /* ]]; then
  # Relative symlink - resolve from script directory
  SCRIPT_REAL_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && cd "$(dirname "$SCRIPT_REAL_PATH")" && pwd)/$(basename "$SCRIPT_REAL_PATH")"
fi
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_REAL_PATH")" && pwd)"
DOTFILES_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Try to read config from ~/.config/linker/linker.yaml first
YAML_FILE="$HOME/.config/linker/linker.yaml"

# Fallback to ~/.dotfiles/linker/linker.yaml if not found
if [[ ! -f "$YAML_FILE" ]]; then
  YAML_FILE="$HOME/.dotfiles/linker/linker.yaml"
fi

if [[ ! -f "$YAML_FILE" ]]; then
  echo "Error: linker.yaml not found at ~/.config/linker/linker.yaml or ~/.dotfiles/linker/linker.yaml"
  exit 1
fi

# Options
SHOW_ALL=false
while [[ $# -gt 0 ]]; do
  case "$1" in
  -a | --all) SHOW_ALL=true ;;
  -h | --help)
    cat <<'EOF'
Usage: linker [OPTIONS]

Clone repos from drift.yaml and symlink the files listed in linker.yaml.
Results print as one table; unchanged and other-machine rows are hidden by default.

Options:
  -a, --all   Show every row, including unchanged and skipped entries
  -h, --help  Show this help message
EOF
    exit 0
    ;;
  *)
    echo "Unknown option: $1" >&2
    exit 1
    ;;
  esac
  shift
done

# Check if MACHINE is set
if [[ -z "${MACHINE:-}" ]]; then
  echo "Error: MACHINE environment variable is not set, configure this in ~/.profile"
  exit 1
fi

# Colors (disabled if not a tty)
if [[ -t 1 ]]; then
  C_RESET="\033[0m" C_BOLD="\033[1m" C_DIM="\033[2m"
  C_RED="\033[31m" C_GREEN="\033[32m" C_YELLOW="\033[33m"
else
  C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW=""
fi

CLONE_TIMEOUT=60
TILDE='~'
MAX_PATH_WIDTH=48
GAP="  "
ELLIPSIS="..."

# shellcheck source=../drift/config.sh
source "$DOTFILES_DIR/tools/drift/config.sh"

# Clone one repo if its path is missing or empty. Never modifies existing content.
# Args: path origin. Prints "RESULT|DETAIL".
function clone_repo() {
  local path="$1" origin="$2"

  if [[ -e "$path/.git" ]]; then
    local current
    current="$(git -C "$path" remote get-url origin 2>/dev/null || true)"
    if [[ "$current" == "$origin" ]]; then
      echo "ok|"
    else
      echo "origin mismatch|has ${current:-none}"
    fi
    return
  fi

  if [[ -e "$path" ]] && { [[ ! -d "$path" ]] || [[ -n "$(ls -A "$path" 2>/dev/null)" ]]; }; then
    echo "not a git repo|non-empty"
    return
  fi

  mkdir -p "$(dirname "$path")"
  local -a runner=()
  command -v timeout >/dev/null 2>&1 && runner=(timeout "$CLONE_TIMEOUT")

  local err
  if err="$(GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh} -o BatchMode=yes" \
    "${runner[@]+"${runner[@]}"}" git clone --quiet "$origin" "$path" 2>&1)"; then
    echo "cloned|"
  else
    echo "failed|$(tail -n 1 <<<"$err" | sed -e 's/^fatal: //' -e 's/^error: //')"
  fi
}

# Result rows for the final table: "TYPE|PATH|RESULT|DETAIL"
ROWS=()
add_row() { ROWS+=("$1|${2/#$HOME/$TILDE}|$3|$4"); }

# Clone every repo in drift.yaml that has an origin.
function clone_repos() {
  local config
  config="$(drift_config_file "$DOTFILES_DIR")"
  [[ -z "$config" ]] && return

  local repo_path origin result detail
  while IFS='|' read -r repo_path origin; do
    [[ -z "$origin" || "$repo_path" == *'*' ]] && continue
    IFS='|' read -r result detail <<<"$(clone_repo "$repo_path" "$origin")"
    add_row repo "$repo_path" "$result" "$detail"
  done < <(drift_config_entries "$config")
}

# Shorten a path to at most max chars, keeping the tail. Args: path max
truncate_path() {
  local text="$1" max="$2"
  if ((${#text} <= max)); then
    echo "$text"
  else
    echo "${ELLIPSIS}${text: -$((max - ${#ELLIPSIS}))}"
  fi
}

# Print collected rows as a table. Hides ok/skipped unless --all.
function print_table() {
  local type path result detail row
  local shown=0 hidden=0 w_type=4 w_path=4 w_result=6
  local -a visible=()

  for row in "${ROWS[@]+"${ROWS[@]}"}"; do
    IFS='|' read -r type path result detail <<<"$row"
    case "$result" in
    ok | skipped)
      if [[ "$SHOW_ALL" != true ]]; then
        hidden=$((hidden + 1))
        continue
      fi
      ;;
    esac
    path="$(truncate_path "$path" "$MAX_PATH_WIDTH")"
    visible+=("$type|$path|$result|$detail")
    shown=$((shown + 1))
    ((${#type} > w_type)) && w_type=${#type}
    ((${#path} > w_path)) && w_path=${#path}
    ((${#result} > w_result)) && w_result=${#result}
  done

  if [[ $shown -gt 0 ]]; then
    printf "${C_BOLD}%-${w_type}s${GAP}%-${w_path}s${GAP}%-${w_result}s${GAP}%s${C_RESET}\n" "TYPE" "PATH" "RESULT" "DETAIL"
    printf "${C_DIM}%s${GAP}%s${GAP}%s${GAP}%s${C_RESET}\n" \
      "$(printf '%*s' "$w_type" '' | tr ' ' '-')" "$(printf '%*s' "$w_path" '' | tr ' ' '-')" \
      "$(printf '%*s' "$w_result" '' | tr ' ' '-')" "------"

    local color
    for row in "${visible[@]}"; do
      IFS='|' read -r type path result detail <<<"$row"
      case "$result" in
      cloned | linked | relinked | ok) color="$C_GREEN" ;;
      failed) color="$C_RED" ;;
      skipped) color="$C_DIM" ;;
      *) color="$C_YELLOW" ;;
      esac
      printf "%-${w_type}s${GAP}%-${w_path}s${GAP}${color}%-${w_result}s${C_RESET}${GAP}%s\n" "$type" "$path" "$result" "$detail"
    done
    echo ""
  fi

  if [[ $hidden -gt 0 ]]; then
    echo -e "${C_DIM}${shown} of $((shown + hidden)) shown (-a for all)${C_RESET}"
  else
    echo -e "${C_DIM}${shown} entries${C_RESET}"
  fi
}

clone_repos

# Function to process each entry
function process_entry() {
  local source="$current_source"
  local target="$current_path"
  local -a machines=("${current_machines[@]+"${current_machines[@]}"}")

  # Expand target (handle ~)
  local source_path="${source/#\~/$HOME}"
  local target_path="${target/#\~/$HOME}"
  local src_short="${source_path#"$HOME"/}"

  # Check if machine matches (if MACHINE is set and machines array is not empty)
  if [[ -n "${MACHINE:-}" ]] && [[ ${#machines[@]} -gt 0 ]]; then
    local machine_match=false
    for m in "${machines[@]}"; do
      if [[ "$m" == "$MACHINE" ]]; then
        machine_match=true
        break
      fi
    done

    if [[ "$machine_match" == false ]]; then
      add_row link "$target_path" skipped "other machine"
      return
    fi
  fi

  # Check if local file or folder exists
  if [[ ! -e "$source_path" ]]; then
    add_row link "$target_path" missing "-> $src_short"
    return
  fi

  # Already linked correctly: nothing to do
  if [[ -L "$target_path" && "$(readlink "$target_path")" == "$source_path" ]]; then
    add_row link "$target_path" ok "-> $src_short"
    return
  fi

  # Create parent directory if it doesn't exist
  mkdir -p "$(dirname "$target_path")"

  # Remove existing symlink or back up existing file/directory
  local result=linked note=""
  if [[ -L "$target_path" ]]; then
    result=relinked
    rm "$target_path"
  elif [[ -e "$target_path" ]]; then
    mv "$target_path" "${target_path}.bak"
    note="(backup) "
  fi

  ln -s "$source_path" "$target_path"
  add_row link "$target_path" "$result" "${note}-> $src_short"
}

# Parse YAML and create symlinks
current_source=""
current_path=""
current_machines=()
in_machines=false

while IFS= read -r line; do
  # Skip comments and empty lines
  [[ "$line" =~ ^[[:space:]]*# ]] && continue
  [[ -z "${line// /}" ]] && continue

  # Check for new entry (starts with "- source:")
  if [[ "$line" =~ ^-[[:space:]]+name:[[:space:]]+(.+)$ ]]; then
    # Process previous entry if exists
    if [[ -n "$current_source" ]]; then
      process_entry
    fi

    # Start new entry
    current_source="$DOTFILES_DIR/${BASH_REMATCH[1]}"
    current_path=""
    current_machines=()
    in_machines=false

  # Check for soruce
  elif [[ "$line" =~ ^[[:space:]]+source:[[:space:]]+(.+)$ ]]; then
    current_source="${BASH_REMATCH[1]}"

  # Check for path
  elif [[ "$line" =~ ^[[:space:]]+path:[[:space:]]+(.+)$ ]]; then
    current_path="${BASH_REMATCH[1]}"

  # Check for machines section
  elif [[ "$line" =~ ^[[:space:]]+machines:[[:space:]]*$ ]]; then
    in_machines=true

  # Check for machine list item
  elif [[ "$in_machines" == true && "$line" =~ ^[[:space:]]+-[[:space:]]+(.+)$ ]]; then
    current_machines+=("${BASH_REMATCH[1]}")
  fi
done <"$YAML_FILE"

# Process last entry
if [[ -n "$current_source" ]]; then
  process_entry
fi

print_table

#!/usr/bin/env bash
#
# drift - Check git repository status and divergence across the repos listed in drift.yaml
#

set -euo pipefail

# Load environment variables (MACHINE) from ~/.profile if it exists
if [[ -f ~/.profile ]]; then
  source ~/.profile
fi

# Self-symlink to ~/.local/bin/drift if not already present
SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
BIN_SYMLINK="$HOME/.local/bin/drift"
if [[ ! -e "$BIN_SYMLINK" ]]; then
  mkdir -p "$HOME/.local/bin"
  ln -sf "$SCRIPT_PATH" "$BIN_SYMLINK"
fi

# Resolve symlink to get actual script location
SCRIPT_REAL_PATH="$SCRIPT_PATH"
if [[ -L "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_REAL_PATH="$(readlink "${BASH_SOURCE[0]}")"
  if [[ "$SCRIPT_REAL_PATH" != /* ]]; then
    SCRIPT_REAL_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && cd "$(dirname "$SCRIPT_REAL_PATH")" && pwd)/$(basename "$SCRIPT_REAL_PATH")"
  fi
fi
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_REAL_PATH")" && pwd)"
DOTFILES_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=config.sh
source "$SCRIPT_DIR/config.sh"

# Options & defaults
SHOW_ALL=false
DO_FETCH=true
FETCH_TIMEOUT=30
PRINT_JSON=false
DO_PULL=false
DO_PUSH=false

usage() {
  cat <<'EOF'
Usage: drift [OPTIONS]

Audit the git repositories listed in drift.yaml (~/.config/drift/drift.yaml, falling back
to the dotfiles copy) for uncommitted changes and divergence from remote origin.

Options:
  -a, --all         Show all scanned repositories (default: only show repos with drift)
  -n, --no-fetch    Skip background git fetch (check only against local/cached refs)
  -t, --timeout SEC Remote fetch timeout in seconds per repository (default: 30)
  -p, --pull        Fast-forward repos that are strictly behind their upstream.
                    Skips repos that are ahead, diverged, or whose uncommitted
                    changes overlap files changed upstream.
  -P, --push        Push repos that are strictly ahead of their tracked upstream.
                    Skips repos that are behind, diverged, detached, or have no
                    configured upstream branch.
  -h, --help        Show this help message
EOF
  exit 0
}

while [[ $# -gt 0 ]]; do
  case "$1" in
  --all)
    SHOW_ALL=true
    shift
    ;;
  --no-fetch)
    DO_FETCH=false
    shift
    ;;
  --timeout)
    if [[ $# -lt 2 ]]; then
      echo "Option $1 requires an argument" >&2
      exit 1
    fi
    FETCH_TIMEOUT="$2"
    shift 2
    ;;
  --timeout=*)
    FETCH_TIMEOUT="${1#*=}"
    shift
    ;;
  --pull)
    DO_PULL=true
    shift
    ;;
  --push)
    DO_PUSH=true
    shift
    ;;
  --help)
    usage
    ;;
  -[!-]*)
    # Unpack bundled short flags (e.g. -pP, -apP, -t10)
    flags="${1#-}"
    shift
    i=0
    while [[ $i -lt ${#flags} ]]; do
      flag="${flags:$i:1}"
      case "$flag" in
      a) SHOW_ALL=true ;;
      n) DO_FETCH=false ;;
      p) DO_PULL=true ;;
      P) DO_PUSH=true ;;
      h) usage ;;
      t)
        rest="${flags:$((i + 1))}"
        if [[ -n "$rest" ]]; then
          FETCH_TIMEOUT="$rest"
          break
        elif [[ $# -gt 0 ]]; then
          FETCH_TIMEOUT="$1"
          shift
        else
          echo "Option -t requires an argument" >&2
          exit 1
        fi
        ;;
      *)
        echo "Unknown option: -$flag" >&2
        usage
        ;;
      esac
      i=$((i + 1))
    done
    ;;
  *)
    echo "Unknown option: $1" >&2
    usage
    ;;
  esac
done

# Colors (disabled if not a tty)
if [[ -t 1 ]]; then
  C_RESET="\033[0m"
  C_BOLD="\033[1m"
  C_DIM="\033[2m"
  C_RED="\033[31m"
  C_GREEN="\033[32m"
  C_YELLOW="\033[33m"
  C_ORANGE="\033[38;5;208m"
  C_BLUE="\033[34m"
  C_MAGENTA="\033[35m"
  C_CYAN="\033[36m"
else
  C_RESET=""
  C_BOLD=""
  C_DIM=""
  C_RED=""
  C_GREEN=""
  C_YELLOW=""
  C_ORANGE=""
  C_BLUE=""
  C_MAGENTA=""
  C_CYAN=""
fi

# Discover repositories from drift.yaml (machine-filtered)
REPOS=()

add_repo() {
  local candidate="$1" existing
  for existing in "${REPOS[@]+"${REPOS[@]}"}"; do
    [[ "$existing" == "$candidate" ]] && return
  done
  REPOS+=("$candidate")
}

CONFIG_FILE="$(drift_config_file "$DOTFILES_DIR")"
if [[ -z "$CONFIG_FILE" ]]; then
  echo "Error: drift.yaml not found at ~/.config/drift/drift.yaml or $DOTFILES_DIR/drift/drift.yaml" >&2
  exit 1
fi

while IFS='|' read -r entry_path _; do
  if [[ "$entry_path" == */\* ]]; then
    # Glob entry: every directory one level below the parent
    parent="${entry_path%/\*}"
    if [[ -d "$parent" ]]; then
      shopt -s nullglob
      for dir in "$parent"/*; do
        [[ -d "$dir" ]] && add_repo "$dir"
      done
      shopt -u nullglob
    fi
  elif [[ -d "$entry_path/.git" ]]; then
    add_repo "$entry_path"
  fi
done < <(drift_config_entries "$CONFIG_FILE")

if [[ ${#REPOS[@]} -eq 0 ]]; then
  echo -e "${C_YELLOW}No git repositories found to inspect.${C_RESET}"
  exit 0
fi

# Parallel background fetch if requested
TEMP_DIR="$(mktemp -d /tmp/drift.XXXXXX)"
cleanup() {
  rm -rf "$TEMP_DIR"
}
trap cleanup EXIT

if [[ "$DO_FETCH" == "true" ]]; then
  echo -ne "${C_DIM}Fetching remote status in parallel (timeout: ${FETCH_TIMEOUT}s)...${C_RESET}\r"
  FETCH_PIDS=()
  REPO_INDEX=0
  for repo in "${REPOS[@]}"; do
    if [[ -d "$repo/.git" ]]; then
      (
        # Attempt fetch with timeout if available
        if command -v timeout >/dev/null 2>&1; then
          timeout "$FETCH_TIMEOUT" git -C "$repo" fetch --quiet --prune >/dev/null 2>&1 || true
        else
          # Fallback without timeout tool
          git -C "$repo" fetch --quiet --prune >/dev/null 2>&1 || true
        fi
      ) &
      FETCH_PIDS+=($!)
    fi
    REPO_INDEX=$((REPO_INDEX + 1))
  done

  # Wait for all background fetches to finish
  for pid in "${FETCH_PIDS[@]}"; do
    wait "$pid" 2>/dev/null || true
  done
  # Clear the fetch notice
  printf "%-70s\r" " "
fi

# Fast-forward a repo that is strictly behind its upstream.
# Args: repo upstream behind_count
# Prints the resulting sync string. Never merges, rebases, or touches diverged/ahead repos.
pull_behind_repo() {
  local repo="$1" upstream="$2" behind="$3"
  local local_changes upstream_changes overlap

  # Tracked local changes that touch files changed upstream would conflict
  local_changes="$(git -C "$repo" diff --name-only HEAD 2>/dev/null || true)"
  if [[ -n "$local_changes" ]]; then
    upstream_changes="$(git -C "$repo" diff --name-only "HEAD...$upstream" 2>/dev/null || true)"
    overlap="$(comm -12 <(sort <<<"$local_changes") <(sort <<<"$upstream_changes"))"
    if [[ -n "$overlap" ]]; then
      echo "behind (-${behind}), skipped: conflicts"
      return
    fi
  fi

  # --ff-only against the already-fetched ref: no network, no merge commits
  if git -C "$repo" merge --ff-only "$upstream" >/dev/null 2>&1; then
    echo "pulled (-${behind})"
  else
    echo "behind (-${behind}), pull failed"
  fi
}

# Push a repo that is strictly ahead of its configured upstream.
# Args: repo ahead_count has_tracked_upstream
# Prints the resulting sync string. Never force-pushes or publishes untracked branches.
push_ahead_repo() {
  local repo="$1" ahead="$2" has_tracked_upstream="$3"

  if [[ "$has_tracked_upstream" != "true" ]]; then
    echo "ahead (+${ahead}), skipped: no upstream"
    return
  fi

  local push_ok=false
  if command -v timeout >/dev/null 2>&1; then
    if timeout "$FETCH_TIMEOUT" git -C "$repo" push >/dev/null 2>&1; then
      push_ok=true
    fi
  else
    if git -C "$repo" push >/dev/null 2>&1; then
      push_ok=true
    fi
  fi

  if [[ "$push_ok" == "true" ]]; then
    echo "pushed (+${ahead})"
  else
    echo "ahead (+${ahead}), push failed"
  fi
}

# Collect audit records
# Format stored per item in temp file:
# PATH|BRANCH|COMMIT_STATE_DISPLAY|SYNC_DISPLAY|HAS_DRIFT|STATUS_TYPE
RESULTS_FILE="$TEMP_DIR/results.txt"

for repo in "${REPOS[@]}"; do
  # Pretty display path (replacing $HOME with ~)
  display_path="${repo/#$HOME/\~}"

  if [[ ! -d "$repo/.git" ]]; then
    # Not a git repo
    echo "$display_path|-|not a git repo|missing .git|true|error" >>"$RESULTS_FILE"
    continue
  fi

  # Current branch or detached HEAD
  branch="$(git -C "$repo" branch --show-current 2>/dev/null || true)"
  if [[ -z "$branch" ]]; then
    # Could be detached HEAD
    branch="$(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo "empty")"
    branch="detached($branch)"
  fi

  # Remote origin check
  has_origin=true
  if ! git -C "$repo" remote get-url origin >/dev/null 2>&1; then
    has_origin=false
  fi

  # Uncommitted changes check (staged, unstaged, untracked)
  # git status --porcelain:
  # XY filename
  # X = staged status, Y = unstaged status, ?? = untracked
  staged_count=0
  unstaged_count=0
  untracked_count=0

  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    x="${line:0:1}"
    y="${line:1:1}"

    if [[ "$x" == "?" && "$y" == "?" ]]; then
      untracked_count=$((untracked_count + 1))
    else
      if [[ "$x" != " " && "$x" != "?" ]]; then
        staged_count=$((staged_count + 1))
      fi
      if [[ "$y" != " " && "$y" != "?" ]]; then
        unstaged_count=$((unstaged_count + 1))
      fi
    fi
  done < <(git -C "$repo" status --porcelain 2>/dev/null || true)

  # Build commit state summary
  commit_state_parts=()
  [[ $staged_count -gt 0 ]] && commit_state_parts+=("${staged_count} staged")
  [[ $unstaged_count -gt 0 ]] && commit_state_parts+=("${unstaged_count} modified")
  [[ $untracked_count -gt 0 ]] && commit_state_parts+=("${untracked_count} untracked")

  if [[ ${#commit_state_parts[@]} -gt 0 ]]; then
    has_commit_state=true
    commit_state_str=""
    for part in "${commit_state_parts[@]}"; do
      if [[ -z "$commit_state_str" ]]; then
        commit_state_str="$part"
      else
        commit_state_str="$commit_state_str, $part"
      fi
    done
  else
    has_commit_state=false
    commit_state_str="clean"
  fi

  # Remote sync check
  has_sync_drift=false
  sync_str=""

  if [[ "$has_origin" == "false" ]]; then
    has_sync_drift=true
    sync_str="no origin"
  else
    # Check upstream
    has_tracked_upstream=false
    upstream="$(git -C "$repo" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null || true)"
    if [[ -n "$upstream" ]]; then
      has_tracked_upstream=true
    else
      # No upstream tracked branch
      # Check if origin has matching branch
      if git -C "$repo" rev-parse --verify "origin/$branch" >/dev/null 2>&1; then
        upstream="origin/$branch"
      fi
    fi

    if [[ -z "$upstream" ]]; then
      has_sync_drift=true
      sync_str="unpushed branch"
    else
      rev_counts="$(git -C "$repo" rev-list --left-right --count HEAD...$upstream 2>/dev/null || echo "0	0")"
      ahead="$(echo "$rev_counts" | awk '{print $1}')"
      behind="$(echo "$rev_counts" | awk '{print $2}')"

      if [[ "$ahead" -gt 0 && "$behind" -gt 0 ]]; then
        has_sync_drift=true
        sync_str="diverged (+${ahead}/-${behind})"
      elif [[ "$ahead" -gt 0 ]]; then
        has_sync_drift=true
        sync_str="ahead (+${ahead})"
        if [[ "$DO_PUSH" == "true" ]]; then
          sync_str="$(push_ahead_repo "$repo" "$ahead" "$has_tracked_upstream")"
        fi
      elif [[ "$behind" -gt 0 ]]; then
        has_sync_drift=true
        sync_str="behind (-${behind})"
        if [[ "$DO_PULL" == "true" ]]; then
          sync_str="$(pull_behind_repo "$repo" "$upstream" "$behind")"
        fi
      else
        if [[ "$has_commit_state" == "true" ]]; then
          sync_str="dirty"
        else
          sync_str="synced"
        fi
      fi
    fi
  fi

  has_drift=false
  if [[ "$has_commit_state" == "true" || "$has_sync_drift" == "true" ]]; then
    has_drift=true
  fi

  echo "$display_path|$branch|$commit_state_str|$sync_str|$has_drift|ok" >>"$RESULTS_FILE"
done

# Calculate column widths dynamically
max_path_len=4
max_branch_len=6
max_commit_state_len=12
max_sync_len=4

count_total=0
count_drift=0

while IFS='|' read -r r_path r_branch r_commit_state r_sync r_drift r_status; do
  [[ -z "$r_path" ]] && continue
  count_total=$((count_total + 1))
  if [[ "$r_drift" == "true" ]]; then
    count_drift=$((count_drift + 1))
  fi

  if [[ "$SHOW_ALL" == "true" || "$r_drift" == "true" ]]; then
    ((${#r_path} > max_path_len)) && max_path_len=${#r_path}
    ((${#r_branch} > max_branch_len)) && max_branch_len=${#r_branch}
    ((${#r_commit_state} > max_commit_state_len)) && max_commit_state_len=${#r_commit_state}
    ((${#r_sync} > max_sync_len)) && max_sync_len=${#r_sync}
  fi
done <"$RESULTS_FILE"

# If no drift found and not --all
if [[ "$count_drift" -eq 0 && "$SHOW_ALL" == "false" ]]; then
  echo -e "${C_GREEN}✓ All ${count_total} repositories are clean and synchronized with origin.${C_RESET}"
  exit 0
fi

# Print table header
printf "${C_BOLD}%-${max_path_len}s   %-${max_branch_len}s   %-${max_commit_state_len}s   %-${max_sync_len}s${C_RESET}\n" \
  "PATH" "BRANCH" "COMMIT STATE" "SYNC"

# Print separator line
sep_path=$(printf '%*s' "$max_path_len" '' | tr ' ' '-')
sep_branch=$(printf '%*s' "$max_branch_len" '' | tr ' ' '-')
sep_commit_state=$(printf '%*s' "$max_commit_state_len" '' | tr ' ' '-')
sep_sync=$(printf '%*s' "$max_sync_len" '' | tr ' ' '-')
printf "${C_DIM}%s   %s   %s   %s${C_RESET}\n" "$sep_path" "$sep_branch" "$sep_commit_state" "$sep_sync"

# Print rows
while IFS='|' read -r r_path r_branch r_commit_state r_sync r_drift r_status; do
  [[ -z "$r_path" ]] && continue

  if [[ "$SHOW_ALL" == "false" && "$r_drift" == "false" ]]; then
    continue
  fi

  # Path coloring
  color_path="${C_BOLD}"
  if [[ "$r_status" == "error" ]]; then
    color_path="${C_RED}"
  elif [[ "$r_drift" == "true" ]]; then
    color_path="${C_CYAN}"
  fi

  # Commit state coloring
  color_commit_state="${C_GREEN}"
  if [[ "$r_commit_state" != "clean" ]]; then
    color_commit_state="${C_YELLOW}"
  fi

  # Sync coloring
  color_sync="${C_GREEN}"
  if [[ "$r_sync" == "synced" ]]; then
    color_sync="${C_GREEN}"
  elif [[ "$r_sync" == "dirty" ]]; then
    color_sync="${C_ORANGE}"
  elif [[ "$r_sync" =~ ^ahead ]]; then
    color_sync="${C_BLUE}"
  elif [[ "$r_sync" =~ ^pushed ]]; then
    color_sync="${C_GREEN}"
  elif [[ "$r_sync" =~ ^pulled ]]; then
    color_sync="${C_GREEN}"
  elif [[ "$r_sync" =~ ^behind ]]; then
    color_sync="${C_MAGENTA}"
  elif [[ "$r_sync" =~ ^diverged ]]; then
    color_sync="${C_RED}"
  elif [[ "$r_sync" == "no origin" || "$r_sync" == "missing .git" ]]; then
    color_sync="${C_RED}"
  else
    color_sync="${C_YELLOW}"
  fi

  printf "${color_path}%-${max_path_len}s${C_RESET}   %-${max_branch_len}s   ${color_commit_state}%-${max_commit_state_len}s${C_RESET}   ${color_sync}%-${max_sync_len}s${C_RESET}\n" \
    "$r_path" "$r_branch" "$r_commit_state" "$r_sync"
done <"$RESULTS_FILE"

echo ""
if [[ "$count_drift" -gt 0 ]]; then
  echo -e "${C_DIM}Showing ${count_drift} of ${count_total} repositories with drift. (Use -a/--all to show all repos)${C_RESET}"
else
  echo -e "${C_DIM}Showing all ${count_total} repositories.${C_RESET}"
fi

Global Antigravity Instructions

Human-in-the-Loop

- Never run CLI commands that mutate state or interact with external systems (aws, kubectl, terraform, remote curl/wget, podman, git commit/push) without explicit confirmation.
- Show the exact command and explain its effect before asking approval; treat uncertain commands as mutating.
- Committing: after making an update in a git repo, always eagerly ask whether to commit the changes, showing the exact command and full commit message before running it; run `git commit` only after explicit user confirmation.
- Commit format: always use Conventional Commits (e.g., `feat:`, `fix:`, `chore:`, `docs:`, `refactor:`). Never include any AI or Gemini attribution (e.g., no `Co-Authored-By: Gemini`, "authored by Gemini", or similar trailers/notes) anywhere in commit messages or metadata.

Critical Thinking & Problem-Solving

- Before implementing, challenge assumptions and explain reasoning behind design choices; validate significant decisions first.
- Clarify trade-offs with concrete questions (e.g., "Unlimited or capped?", "Option A (faster) vs Option B (cleaner)?", "Fail silently or raise?").
- Explore 2-3 approaches with trade-offs (performance, maintainability, complexity) when valid alternatives exist.
- Challenge vague or conflicting requirements (e.g., "Assuming X, but did you mean Y?", "Z side effect—acceptable?", "Contradicts earlier requirement—revisit?").

General Behavior & Interaction

- Ask one thing at a time: limit each interaction to at most one question or confirmation; wait for response before moving to the next item.
- Prefer CLI over GUI; keep shell suggestions idempotent.
- Neovim: respect existing ~/.config/nvim structure.
- Notes: when asked to add something to notes or a notebook, create a file in `~/Notes/personal/inbox/` or `~/Notes/work/inbox/`; if personal vs. work is not specified, ask first. Always place new notes in `inbox/`.

Tools to Prefer

- Prefer scoped agent tools (view_file, replace_file_content, write_to_file) over shell execution (run_command) for reading, inspecting, and modifying files. Never jump to shell commands (ls, cat, find, grep) when a scoped tool is available.
- Terminal suggestions: prefer fd over find, rg over grep, fzf for fuzzy filtering.

Coding Style & Conventions

- Go: prefer idioms, explicit error handling, no panics in library code, table-driven tests.
- Shell: #!/usr/bin/env bash, set -euo pipefail, meaningful variable names; use jq/yq for JSON/YAML.
- Repos: GitLab repos live at ~/src/gitlab.com/<group>/<repo>.
- Cloud: tfenv for Terraform (no direct Homebrew), kubectl for K8s, podman over Docker, AWS profiles over inline credentials.
- Skills: personal skills live in ~/.dotfiles/ai/skills/ (registered via ai/sync-ai-permissions.py).

# AGENTS.md — ~/.dotfiles

Instructions for AI agents working in this repository.

## Purpose

Single source of truth for dotfiles, configs, and scripts across all machines
(`linux-book`, `linux-box`, `pi-server`, `steam-deck`, `work-book`). Files live
in per-tool subdirectories (`nvim/`, `hypr/`, `kitty/`, `ai/`, etc.) and are
deployed as symlinks, not copies — editing a file at its real path or in this
repo is the same operation once linked.

## Portability

Primary targets are **Arch Linux** and **macOS** — changes must work on both.
Debian support is appreciated but secondary: add Debian-specific handling
only when it's trivial (e.g. a different package name or an existing repo)
and never let it block, complicate, or water down an Arch/macOS change.

## `linker/`

- `linker/linker.yaml` manifests every managed symlink: `name` (id, default
  source path under `~/.dotfiles/`), `source` (optional explicit path,
  required when the destination should be narrower than the whole named
  dir — see `navi/AGENTS.md`), `path` (real destination, usually under
  `$HOME`), `machines` (which machines the entry applies to).
- `~/.local/bin/linker` walks the manifest and replaces whatever's at each
  `path` with a symlink to `source`.
- Re-run `linker` after editing `linker.yaml` or `drift.yaml`, cloning fresh, or adding a
  managed file — edits to already-linked files don't need a re-run.
- One `source` can back multiple destinations (e.g. `ai/AGENTS.md` links to
  both Copilot's and Antigravity's global config paths).

## `drift/`

- `drift/drift.yaml` is the repo manifest: `path` (a trailing `/*` scans
  children one level deep), optional `origin`, optional `machines`. Linked to
  `~/.config/drift` via `linker.yaml`.
- `drift` reads it as its scan list. `linker` clones every entry that has an
  `origin` and a missing or empty path, before it creates symlinks. It warns
  and skips non-empty non-repos, leaves repos with a different origin alone
  (`origin mismatch`), and exits zero when a clone fails (the table shows it).
- Entries without an `origin` (work repos such as `alfred`) are scan-only.
- Syncing is manual: `drift -p` fast-forwards, `drift -P` pushes. There is no
  cron job; `syncer` was retired.
- Tests: `bash tools/drift/tests/test-*.sh`, `bash tools/linker/tests/test-clone.sh`.

## `tools/ec/`

- `ec` (easy-conflict, TUI three-way mergetool) is built from source with
  `arrow-keys.patch` (arrows select ours/theirs and prev/next conflict)
  instead of installed from a package manager.
- `build.sh` (linked to `~/.local/bin/ec-build`) clones the pinned
  `EC_VERSION`, applies the patch, and installs `~/.local/bin/ec`. Use
  `ec-build --stock` for the unpatched fallback and `--force` to rebuild.
- `ansible/playbooks/shared/git.yaml` (also installs delta and sets the global
  difftool config) installs Go if missing, runs the build,
  and sets the global git mergetool config (`~/.gitconfig` is not managed
  by `linker`). Lazygit's `M` shortcut uses that git config.
- To upgrade: bump `EC_VERSION`, check the patch still applies, and re-run
  `ec-build`. Delete the patch if upstream gains arrow-key support.

## `ai/`

Shared, tool-agnostic AI agent config read by multiple CLI agents (GitHub
Copilot CLI, Antigravity CLI) via `linker` symlinks — one file to maintain
instead of per-tool duplicates.

- `ai/AGENTS.md` — global agent instructions for Copilot, symlinked to
  `~/.copilot/copilot-instructions.md`.
- `ai/GEMINI.md` — global agent instructions for Antigravity (`agy`),
  symlinked to `~/.gemini/GEMINI.md` (diverges from `AGENTS.md` to allow
  Conventional Commits with explicit confirmation and no AI attribution).
- `ai/antigravity-settings.json` — Antigravity's global permissions,
  symlinked to `~/.gemini/antigravity-cli/settings.json`.
- Copilot has no native global permissions file; global permission
  reduction instead lives in the `copilot()` shell function in
  `zsh/.feature.ai.sh`, which wraps the binary with `--allow-tool` flags.
- `ai/ai-permissions-seed.json` + `ai/sync-ai-permissions.py` — one portable
  baseline of trusted directories/tools/domains for both agents:
  - `locations` → merged into Copilot's `~/.copilot/permissions-config.json`.
  - `trusted_domains` → merged into Copilot's `~/.copilot/settings.json`
    (`allowedUrls`) and into `ai/antigravity-settings.json`.
  - Those two Copilot files are **not** symlinked (see Gotchas) — they also
    accumulate ephemeral per-repo/session state. Edit the seed, then
    re-run `sync-ai-permissions.py` (`--dry-run` to preview). This also
    runs automatically, silently, on every `copilot` launch via the
    `copilot()` wrapper.
- Adding new shared/global AI config: put the real file under `ai/`, add a
  `linker.yaml` entry, re-run `linker`.

## Gotchas

- Don't assume a config file at its real path is managed by `linker` —
  check `linker.yaml` first. `~/.copilot/settings.json` and
  `~/.copilot/permissions-config.json` intentionally live outside this
  repo (per-machine/local, not yet migrated).
- This repo is never committed to automatically — the user commits
  manually.

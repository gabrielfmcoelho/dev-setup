# Daily use

A cheat sheet for the tools dev-setup installs: where each one lives and the commands worth remembering.
`devtips docs` opens this file; `devtips` has short tips for each tool. What each component installs and how to
undo it is in [components.md](components.md).


## Go
- **Install path:** `~/.local/go` (the toolchain). Binaries you `go install` land in `~/go/bin`.
- `go install <pkg>@latest` — grab a CLI; on PATH automatically.
- `go mod init`, `go mod tidy`, `go test ./...` — daily commands.

## nvm + Node LTS
- **Install path:** `~/.nvm`. Default alias: `lts/*`.
- `nvm install 20` to add another version. `nvm use <ver>` to switch in this shell.
- **Gotcha:** `nvm` is a *shell function*, not a binary. Non-interactive scripts must `source $NVM_DIR/nvm.sh` first.

## Miniconda
- **Install path:** `~/miniconda3`. `conda init bash` already run.
- **`auto_activate_base` is OFF** in this setup — opening a shell doesn't load base. Run `conda activate <env>` explicitly.
- New env: `conda create -n proj python=3.12 -y && conda activate proj`.

## uv (Astral)
- **Install path:** `~/.local/bin/uv`.
- `uv venv` + `uv pip install` replace pip/virtualenv — much faster.
- `uv tool install <cli>` is the pipx equivalent. That's how Aider was installed.
- `uv run script.py` runs scripts in ephemeral envs from PEP-723 inline metadata.
- `uv python install 3.12` — uv manages Python versions too.

## Docker
- System install (`docker-ce`). Your user is in the `docker` group → no sudo needed.
- **Gotcha:** group membership only applies to **new login sessions**. Log out + log in (or `newgrp docker` in a single shell).
- Compose v2 is `docker compose` (no hyphen). Don't install the old `docker-compose`.
- **Security note:** the `docker` group is effectively root — anyone in it can mount `/` into a container and own the host. Fine for a personal dev machine; not for shared servers.

## Astronomer CLI (`astro`)
- **Install path:** `~/.local/bin/astro` (no sudo).
- `astro dev start` boots local Airflow via Docker (web at :8080). `astro dev kill` tears it all down.
- `astro dev logs -f scheduler` follows scheduler logs. `astro run <dag_id>` runs a DAG locally.

## GitHub CLI (`gh`)
- System install. Run `gh auth login` first time.
- `gh pr create --fill -w` — auto-fill from commit, open in browser. Everyday PR command.
- `gh pr checkout 123`, `gh run watch`, `gh repo clone owner/repo`.

## GitLab CLI (`glab`)
- `.deb` from gitlab.com releases. `glab auth login` (`--hostname` from the profile's `GITLAB_HOST` for a self-hosted GitLab).
- `glab mr create --fill`, `glab mr list`, `glab ci status`, `glab ci view` (live pipeline).

## Tailscale
- Official apt repo. `sudo tailscale up` to sign in, `tailscale status`, `tailscale ip -4`.
- `tailscale ssh host` if the tailnet allows Tailscale SSH.

## Warp
- Official apt repo (`warp-terminal`), updates with `apt upgrade`. Sign-in is optional.

## DBX
- `.deb` from github.com/t8y2/dbx releases. Lightweight client for MySQL, Postgres, SQLite, Redis, Mongo, ClickHouse, DuckDB...
- Re-run `./setup-dev.sh --only dbx` after `sudo apt remove dbx` to move to a newer release.

## NotchNux
- GNOME Shell extension from upstream (or `NOTCHNUX_REPO` in your profile), cloned to `NOTCHNUX_DIR` (default `$PROJECTS_DIR/tools/NotchNux`) and installed with its `install.sh`. Log out and back in to load it.
- Update: `git -C <NOTCHNUX_DIR> pull && <NOTCHNUX_DIR>/install.sh`. Settings: `gnome-extensions prefs notchnux@adityasah.programs`.
- Optional one-time setups, run by hand: `sudo sh ~/.local/share/gnome-shell/extensions/notchnux@adityasah.programs/src/tools/vpn-setup.sh` (VPN from the notch), `.../fan-setup.sh` (fan control).

## OpenWiki
- `npm install -g openwiki`, then `openwiki integrations install claude` (MCP server + skill).
- In a repo, ask Claude: "Initialize this repository's OpenWiki from the current source and tests."

## Claude Code
- **Install path:** native installer (`~/.local/share/claude/versions/`, link in `~/.local/bin/claude`). Updates itself.
- `claude` in any repo. `claude -p "..."` for one-shot non-interactive mode.
- Try `/init` in a new project to generate a CLAUDE.md. `/agents`, `/skills`, `/help` for what's available.

## opencode
- **Install path:** `~/.opencode/bin/opencode` (the official installer's default).
- Multi-provider TUI. Configure Anthropic / OpenAI / local models in `~/.config/opencode/config.json`.

## Aider
- Installed via `uv tool install aider-chat` — isolated venv under `~/.local/share/uv/tools/aider-chat`.
- `aider file1 file2` — multi-file pair programming.
- `aider --architect` enables 2-model planning (architect plans, editor writes diffs).
- Auto-commits each change. Easy to revert one suggestion.

## tmux
- `tmux new -s name` start. `Ctrl-b d` detach. `tmux a -t name` reattach.
- `Ctrl-b "` horizontal split, `Ctrl-b %` vertical, `Ctrl-b z` zoom toggle, `Ctrl-b arrow` navigate.
- Sessions survive SSH disconnects — that's the killer feature.

## lazygit
- `lazygit` in any repo. `?` shows all keys.
- Stage hunks: focus file → enter → space on hunks. Interactive rebase: focus commit → `e` to start.
- `c` commit, `P` push, `p` pull, `b` branches, `R` reset, `M` merge.

## zoxide
- `z partial-name` jumps to most-frecent dir matching. `zi` opens an fzf picker. `z -` previous dir.
- Database: `~/.local/share/zoxide/db.zo`. `zoxide query -s` to inspect.

## fzf / ripgrep / fd / bat / eza
- **fzf:** `Ctrl-R` fuzzy history, `Ctrl-T` fuzzy file picker, `Alt-C` fuzzy cd. Shell keybindings loaded via `~/.bashrc`.
- **ripgrep:** `rg pattern` (respects .gitignore). `rg -t py 'def foo'` filetype filter. `rg -A3 -B3` for context.
- **fd:** `fd pattern` (sane defaults). `fd -e py` by extension. `fd -x cmd` exec per match.
- **bat:** `bat file` syntax-highlighted cat. `bat -p` plain. `bat --diff` highlights uncommitted changes.
- **eza:** `eza -la --git --icons` better ls with git status. `eza --tree --level=2` built-in tree.

## jq / yq
- `... | jq '.field'` for JSON. `yq '.field' file.yaml` for YAML — same syntax.
- `jq -r` for raw output (no quotes). `yq -i '...'` for in-place edits.

---

## The `devtips` CLI / TUI

```text
devtips              # interactive browser (TUI via fzf)
devtips tip          # random tip          (alias: random)
devtips list         # all tools           (alias: ls)
devtips <tool>       # all tips for one tool
devtips search <q>   # grep across tips    (alias: find)
devtips docs         # open this file with bat or $PAGER
devtips help         # usage
```

`devtips` with no arguments opens a two-pane fzf browser: tool list on the left, tips on the right. Type to filter,
**enter** prints, **ctrl-/** toggles the preview, **ctrl-r** shows a random tip, **f1** opens this file, **esc** quits.

A tip every time you open a shell — add this to `~/.bashrc` after the dev-setup block:

```bash
[[ $- == *i* ]] && command -v devtips >/dev/null && devtips tip
```

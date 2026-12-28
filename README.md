# dev-setup

Set up an Ubuntu machine for development by ticking boxes: languages, containers, editors, AI coding tools, VPNs.
If you keep a **profile** (your dotfiles, package lists, repos, Claude Code skills and an encrypted vault of
secrets), it also restores your whole setup on a new machine in one run.

- **Pick exactly what you want.** Open a category, set each item to install, skip, keep or remove, with a pane
  that explains it: what it does, where it installs, how to undo it. Or skip the menus with flags.
- **Same result every time.** Tools install at the versions pinned in `versions.env`, and every step checks first
  and skips what's already there. sudo is asked once, only if needed.
  Nothing personal is in this repo, and nothing changes before you confirm the plan.
- **Yours stays yours.** Your data lives in a separate profile repo (usually private). Without one, you get the
  tools only.

Built for **Ubuntu 24.04 or newer**, x86_64 or arm64. Daily commands (`docker`, `node`, `go`, `uv`...) work without
sudo afterwards.

## Quick start

```bash
git clone https://github.com/gabrielfmcoelho/dev-setup.git && cd dev-setup
./setup-dev.sh --dry-run      # look first: prints the plan, changes nothing
./setup-dev.sh                # menus, then a plan to confirm
```

The menus:

1. **New machine** (everything missing set to install, every config step set to run) or **Pick by category**
   (missing tools set to install, config steps set to skip).
2. **The hub:** one line per category with what you've chosen inside it ("3 install · 1 remove"). **Enter** opens
   the category under the cursor; **Review the plan and run** finishes; **esc** quits.
3. **Inside a category,** every item shows its status and its action. **Space** or **tab** changes the action:
   `[install]`/`[skip]` for missing tools, `[keep]`/`[remove]` for installed ones, `[run]`/`[skip]` for config
   steps. **Enter** or **esc** goes back to the hub. The pane on the right explains the item under the cursor.
   With a profile, **Claude skills** and **Claude plugins** are categories too: one item per skill, plugin and
   marketplace in your profile, so you pick exactly which to install, update (copy the profile's newer version) or
   remove.
4. **The plan,** then "Go ahead?". Removals are listed with exactly what they delete and get their own question,
   which defaults to no.

Type to filter any list; **ctrl-/** hides the explanation. On a fresh machine the script fetches fzf into
`~/.cache/dev-setup` first (no sudo). Without it you get whiptail or a numbered prompt instead: install-only
checklists.

After it finishes: open a new shell (PATH, nvm, zoxide), log out and in once if Docker was installed, and try
`devtips`.

## What it can install

| Category | Components |
|---|---|
| Core | base apt packages (curl, git, build-essential, gnupg, jq...) |
| CLI tools | ripgrep, fd, fzf, bat, eza, yq, lazygit, tmux, zoxide, tree, htop (each on its own) |
| Git hosting | gh (GitHub CLI, sign-in required), glab (GitLab CLI) |
| Languages | Go, Node LTS via nvm, Miniconda, uv |
| Containers | Docker CE + Compose |
| Data | Astronomer CLI (local Airflow), DBX database client |
| Network & VPN | rclone, openfortivpn, Tailscale |
| Editors & desktop | VS Code, Warp terminal, NotchNux (GNOME Shell notch) |
| AI coding | Claude Code, opencode, Aider, OpenWiki |

Every component, with where it installs and how to undo it: [docs/components.md](docs/components.md), or
`./setup-dev.sh --explain <id>`.

## How it works

```
                 ┌──────────────────────────┐        ┌──────────────────────────────┐
                 │ dev-setup (this repo)    │        │ your profile (private repo)  │
                 │ how to install things    │ reads  │ what you want restored       │
                 │ setup-dev.sh, lib/, docs ├───────▶│ profile.conf, home/, claude/ │
                 └────────────┬─────────────┘        │ packages/, repos.tsv, ...    │
                              │                      └──────────────────────────────┘
        menus ──▶ plan ──▶ "Go ahead?" ──▶ run each step in order ──▶ summary
                                            │
                     tools ─▶ dotfiles ─▶ vault ─▶ sign-ins ─▶ skills/plugins ─▶ repos ─▶ .env files
```

- **Tools** come first, in a fixed order (base packages, then gh and its sign-in, then the rest).
- **Config steps** restore your profile: dotfiles before the vault (so the vault's real settings land last), repos
  before the `.env` files that go inside them.
- If a step fails, the run stops and prints the command to retry just that step.

## Restore your setup with a profile

A profile is a folder or repo with a `profile.conf` and your data. Start from
[profiles/example](profiles/example/README.md), or snapshot your current machine with `lib/export.sh`. The full
guide: [docs/profiles.md](docs/profiles.md).

On a new machine, two commands:

```bash
# 1. GitHub access (browser sign-in), then this repo
sudo apt install -y git gh && gh auth login
gh repo clone gabrielfmcoelho/dev-setup ~/dev-setup && cd ~/dev-setup

# 2. Everything: tools, dotfiles, secrets, sign-ins, skills and plugins, repos, .env files
./setup-dev.sh --profile you/your-profile --bootstrap
```

`--bootstrap` runs, in order:

1. `gh auth login` (required; skipped if you're already signed in).
2. Every missing tool.
3. Your dotfiles, package lists and `/etc/hosts` lines.
4. The vault's secrets: SSH keys, API keys, VPN login. See [docs/vault.md](docs/vault.md).
5. Tailscale sign-in.
6. Claude skills and plugins.
7. Your repos. If your profile names a VPN, it waits for you to start it.
8. Each project's `.env`.
9. Cleanup of the downloaded vault files.

The profile is cloned next to this repo and remembered, so later runs are just `./setup-dev.sh`.

Some things can't be copied, so sign in again on the new machine: GNOME keyring (Wi-Fi, saved passwords), Claude
Code, browser sync, mail, database tools.

## Options

| Option | What it does |
|---|---|
| *(none)* | Menus, then the plan, then "Go ahead?" |
| `--dry-run` | Print the plan and stop. Combine with anything below. |
| `--list` | Every component by category, whether it's installed, whether it needs sudo |
| `--explain <id\|all>` | What a component does, where it installs, how to undo it |
| `--bootstrap` | New machine, no menus: missing tools and every config step your profile supports |
| `--yes` | Missing tools, no menus (also what happens without a terminal) |
| `--all` | Every tool, no config steps |
| `--only a,b` | Exactly these components |
| `--uninstall a,b` | Remove these tools (listed in the plan with what gets deleted; `base` and `gh` stay) |
| `--skip a,b` | The defaults (or `--bootstrap`) minus these |
| `--categories a,b` / `--skip-categories a,b` | Limit to, or leave out, whole categories |
| `--files`, `--packages`, `--skills`, `--plugins` | Inside a step: `all`, `none` or a list (dotfile parts, package lists, skills, plugins) |
| `--profile <dir\|owner/repo\|url>` | Use this profile (and remember it) |
| `--no-profile` | Tools only for this run |
| `--versions` | Installed version of each tool next to its pin |
| `--docs` | Print `docs/components.md` |

Environment: `DEV_SETUP_PROFILE` (profile folder), `VAULT_DIR` (where vault files are downloaded, default
`~/restore-vault`), `DEV_SETUP_MENU=fzf|whiptail|text` (force a menu style), `VSCODE_SKIP_SIGNATURE=yes|no` (answer ahead the
question asked when VS Code can't verify extension signatures on a machine), and any `*_VERSION` from
`versions.env` (`GO_VERSION=1.26.0 ./setup-dev.sh --only go`).

## Versions

Tools downloaded from releases (Go, Node, uv, Miniconda, glab, DBX, lazygit, yq, Astro, opencode, Aider,
OpenWiki, nvm, fzf) install at the versions pinned in [versions.env](versions.env), so two machines set up from the
same commit match. Tools from vendor apt repos (gh, Docker, VS Code, Warp, Tailscale) follow `apt upgrade`, and
Claude Code updates itself.

- **See what you have:** `./setup-dev.sh --versions`. Every run also writes
  `~/.local/share/dev-setup/installed.tsv` (each tool and its version) and appends to `runs.log` (date, commit,
  what ran).
- **Change one:** set it in your profile's `profile.conf` (`GO_VERSION=1.26.0`), or for a single run in the
  environment. `latest` means the newest at install time.
- **Move them all forward:** `scripts/bump-versions.sh` rewrites `versions.env` with today's newest releases
  (`DRY=1` to preview). `scripts/check.sh --install` installs the new pins: run it before you merge.

## Checking your changes

The GitHub workflow is switched off, so the checks run on your machine, from one script:

- **Before a commit:** `scripts/check.sh` (under a minute, installs nothing). Bash syntax, shellcheck (from its
  container image when it isn't installed), `docs/components.md` in sync with the script, a secret scan of the
  whole history, dry-run plans with no profile and with the example profile, and `lib/restore.sh` and
  `lib/export.sh` against a temp home.
- **Before a release, or after touching `setup-dev.sh`:** `scripts/check.sh --install` (needs Docker, takes a
  while and downloads a lot). In a clean Ubuntu 24.04 container it installs every command-line tool, checks each
  installed version matches `versions.env`, runs again to prove nothing reinstalls, uninstalls, and restores the
  example profile. `IMAGES="ubuntu:24.04 ubuntu:26.04"` tests more than one release. No GitHub token goes into the
  container, so `gh auth login` is the one step it doesn't perform.

Each check prints one `PASS` or `FAIL` line, and the script exits non-zero when a blocking one failed.

## Safety

- **Idempotent.** Each step checks before acting; re-running skips what's done. Delete a tool's folder and re-run to
  reinstall it.
- **Previews.** `--dry-run`, the plan screen and `DRY=1 lib/restore.sh <step>` show what would happen first.
- **Removal is explicit.** Nothing is removed unless you set it to `[remove]` or pass `--uninstall`, and the plan
  shows the exact commands first. Your data stays: Docker images, `~/go`, the NotchNux clone.
- **No silent overwrites.** Restoring a dotfile over a different one keeps the old file as `<name>.bak-restore`.
- **sudo only when needed**, asked once and kept alive for the run. Tools that can live in `$HOME` do.
- **No secrets in git.** Private keys and `.env` files go in the encrypted [vault](docs/vault.md). A pre-commit
  hook (this repo and profiles) blocks commits that look like they contain keys or tokens.
- **The docker group is root-equivalent.** Fine on your own machine; think twice on shared ones.

## Docs

| | |
|---|---|
| [docs/components.md](docs/components.md) | Every component: what, where, undo (generated from `lib/explain.sh`) |
| [docs/profiles.md](docs/profiles.md) | Making, using and updating a profile; every `profile.conf` setting |
| [docs/vault.md](docs/vault.md) | How the encrypted secrets work, setting it up, restoring by hand |
| [docs/daily-use.md](docs/daily-use.md) | Cheat sheet for the installed tools (also `devtips docs`) |
| [docs/adding-a-component.md](docs/adding-a-component.md) | Add your own tool to the menus |

## Repo layout

| Path | What |
|---|---|
| `setup-dev.sh` | The installer: menus, plan, and one `do_<id>` function per component |
| `lib/profile.sh` | Profile defaults and loading |
| `lib/explain.sh` | The explanation of every component (menu pane, `--explain`, docs) |
| `lib/restore.sh` | Restores a profile: `files`, `packages`, `system`, `repos` |
| `lib/export.sh` | Snapshots this machine into your profile |
| `scripts/vault-*.sh` | Build the encrypted vault files: secrets, `.env` files, VPN config |
| `scripts/secretscan.py` | Secret scan used by the pre-commit hook (prints file:line, never the value) |
| `versions.env` | Pinned version of every download-installed tool |
| `lib/versions.sh` | Reads installed versions (`--versions`, the install record) |
| `scripts/bump-versions.sh` | Moves every pin to the newest release |
| `scripts/check.sh` | The checks above: static by default, `--install` for the container install |
| `.github/workflows/ci.yml` | Runs `scripts/check.sh` on GitHub Actions (switched off) |
| `scripts/resize-swap.sh` | `sudo ./resize-swap.sh 16G [swappiness] [priority]`: safely create/resize `/swap.img` and recover leftover `/swap.img.new` |
| `scripts/remove-nvidia.sh` | `sudo ./remove-nvidia.sh [--dry-run] [-y]`: purge unused NVIDIA driver packages on AMD/Intel-only machines |
| `scripts/configure-brave-memory-saver.sh` | `sudo ./configure-brave-memory-saver.sh [--mode moderate\|balanced\|maximum] [--recommended] [--uninstall]`: enable Brave Memory Saver policy |
| `devtips` | Cheat-sheet CLI, installed to `~/.local/bin` |
| `profiles/example/` | A commented starter profile |
| `.githooks/pre-commit` | Runs the secret scan on staged changes |

## License

[MIT](LICENSE).

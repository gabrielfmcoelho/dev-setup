# Profiles

dev-setup keeps two things apart:

- **The tool** (this repo): how to install and configure things. Generic, public, the same for everyone.
- **Your profile**: what *you* want restored. Your dotfiles, package lists, the repos you work on, Claude Code
  skills and plugins, and a `profile.conf` with personal settings. Usually a private git repo.

Without a profile, `setup-dev.sh` only shows the tool categories. With one, the config steps appear
(Restore dotfiles, Vault, Claude skills & plugins, Repos), and only for the data your profile actually has.

## Using a profile

```bash
./setup-dev.sh --profile ~/my-dev-profile              # a folder
./setup-dev.sh --profile you/my-dev-profile            # a GitHub repo (private works, through gh)
./setup-dev.sh --profile https://git.example.com/x.git # any git URL
```

A repo is cloned next to this one (`../my-dev-profile`). The path is saved in `~/.config/dev-setup/profile`, so
later runs pick it up on their own. `--no-profile` ignores it for one run; `DEV_SETUP_PROFILE=<folder>` overrides it.

## Making one

The quickest way is to snapshot the machine you already have:

```bash
cp -r profiles/example ~/my-dev-profile && cd ~/my-dev-profile && git init
$EDITOR profile.conf                                   # set PROJECTS_DIR, file lists, vault...
DEV_SETUP_PROFILE=~/my-dev-profile ~/dev-setup/lib/export.sh
git diff                                               # read it before committing
```

`lib/export.sh` copies your dotfiles, `~/.ssh/config` (aliases only), VS Code settings (API keys blanked), GNOME
shortcuts, Claude Code settings and skills, the package lists (apt, snap, uv, npm, conda) and every repo under
`PROJECTS_DIR` into the profile, plus `~/.config/dev-kb/config.env` if there is one. Systemd user units and
Antigravity plugin files are refreshed only if the profile already has them (copy a new one into
`system/systemd-user/` or `antigravity/` once). It never copies private keys or project `.env` files: those go in
the [vault](vault.md).

Then push it somewhere private, and on a new machine use `--profile you/my-dev-profile`.

## What goes where

| Path | Used by | Notes |
|---|---|---|
| `profile.conf` | everything | Bash variables. Every one is optional; defaults are in `lib/profile.sh`. |
| `home/` | restore-files: shell, git | The files named in `SHELL_FILES` and `GIT_FILES`, plus `allowed_signers`. |
| `ssh/config` | restore-files: ssh | Host aliases only. Keys come from the vault. |
| `local-bin/` | restore-files: scripts | Your own scripts, copied to `~/.local/bin`. |
| `claude/` | restore-files: claude; claude-skills; claude-plugins | `CLAUDE.md`, `settings.json`, `skills/<name>/`, `plugins.txt` (`plugin@marketplace` per line), `marketplaces.tsv` (`name<TAB>owner/repo`). |
| `system/systemd-user/` | restore-files: systemd | Unit files copied to `~/.config/systemd/user`, then `systemctl --user daemon-reload`. Nothing is enabled or started. |
| `system/dev-kb-config.env` | restore-files: kb | Copied to `~/.config/dev-kb/config.env`. |
| `antigravity/` | restore-files: antigravity | Copied as it is into `~/.gemini/config/` (`plugins/<name>/`, `skills.json`). A plugin with no `rules/AGENTS.md` gets one linked to `~/.claude/CLAUDE.md`. |
| `vscode/` | restore-files: vscode | `settings.json`, `snippets/`, `extensions.txt` (missing ones installed in one `code` call; if VS Code can't verify signatures on the machine, you're asked whether to install those without the check, which stays on in your own settings). |
| `gnome/` | restore-files: gnome | `dconf dump` output for shortcuts, plus `favorite-apps.txt`. |
| `texmf/`, `datagrip/` | restore-files: texmf, datagrip | Optional. |
| `packages/` | restore-packages | `apt-manual.txt`, `snap.txt` (`name [--classic]`), `uv-tools.txt`, `npm-global.txt`, `conda/<env>.yml`. |
| `system/hosts-extra` | restore-system | Lines appended to `/etc/hosts`. |
| `repos.tsv` | restore-repos | `path<TAB>remote<TAB>url`. `origin` first for each path; parents before nested repos. |

Anything missing is fine: the matching step or part just doesn't appear.

In the menu, each skill in `claude/skills/` and each plugin and marketplace in `claude/plugins.txt` and
`claude/marketplaces.tsv` is its own item under **Claude skills** and **Claude plugins**: install the ones you want,
update or remove ones you already have. Without the menu, `--skills` and `--plugins` take `all`, `none` or a list.

## profile.conf settings

| Setting | Default | What it does |
|---|---|---|
| `PROJECTS_DIR` | `~/Projects` | Where repos are cloned; `repos.tsv` paths are relative to it. |
| `SHELL_FILES`, `GIT_FILES` | `(.bashrc .profile)`, `(.gitconfig)` | Files in `home/` that restore-files and export.sh handle. |
| `LOCAL_BIN` | `()` | Script names export.sh copies from `~/.local/bin`. |
| `DATAGRIP_PROJECTS` | `()` | DataGrip projects whose data sources are kept. |
| `REPOS_SKIP` | `()` | Repo paths export.sh leaves out of `repos.tsv`. |
| `VAULT_REMOTE` | empty | rclone `remote:path` holding the vault. Empty: no vault steps. |
| `VAULT_RCLONE_TYPE` | `drive` | Backend created when the rclone remote doesn't exist yet. |
| `VAULT_SECRETS_PREFIX`, `VAULT_ENVS_PREFIX` | `secrets`, `envs` | Vault files are `<prefix>-YYYYMMDD.tar.gz.gpg`. |
| `VAULT_SECRETS_PATHS` | `(.ssh .config/Code/User/settings.json .claude.json)` | What the secrets file holds (relative to `~`). |
| `VPN_NAME` | empty | A VPN some repos need. Empty: no VPN step. |
| `VPN_CMD`, `VPN_CONFIG`, `VAULT_VPN_FILE` | `sudo openfortivpn`, `/etc/openfortivpn/config`, `vpn.conf.gpg` | How to start it, its config file, and that file's name in the vault. |
| `GITLAB_HOST` | empty | Self-hosted GitLab for `glab auth login --hostname`. |
| `NOTCHNUX_REPO`, `NOTCHNUX_UPSTREAM`, `NOTCHNUX_BRANCH`, `NOTCHNUX_DIR` | upstream, empty, empty, `$PROJECTS_DIR/tools/NotchNux` | Install NotchNux from your fork. |

## Keeping it current

Re-run `lib/export.sh` whenever your setup changes, review `git diff` in the profile, commit. The profile's
pre-commit hook (in `.githooks/`, copied from the example; setup-dev.sh turns it on) blocks commits whose added lines
look like secrets: private keys, tokens, passwords. It prints the file and line, never the value.

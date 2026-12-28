# shellcheck shell=bash
# What each component does, where it puts things and how to undo it. One source for the menu's
# preview pane, `setup-dev.sh --explain <id>` and `setup-dev.sh --docs` (docs/components.md).
# Format: id|what it does|where it goes|how to undo. Keep each field to a sentence or two.

EXPLAIN=(
  "swap|Makes /swap.img exactly SWAP_SIZE (from your profile): creates it if missing, resizes it safely without renaming an active swapfile, recovers leftover /swap.img.new files, keeps it in /etc/fstab (with pri=10 when zram is configured), and sets SWAPPINESS for good when the profile has one. Shown only when the profile sets SWAP_SIZE.|/swap.img, /etc/fstab, /etc/sysctl.d/99-swappiness.conf.|Set SWAP_SIZE to the old size and run it again; delete /etc/sysctl.d/99-swappiness.conf for the default swappiness."
  "zram|Installs systemd-zram-generator to create a compressed zstd swap device in RAM (priority 100, ahead of disk swap) and tunes vm.swappiness/watermark/page-cluster so cold pages compress early instead of freezing the desktop.|/etc/systemd/zram-generator.conf, /etc/sysctl.d/99-zram-vm.conf, /etc/fstab (/swap.img priority).|sudo systemctl stop /dev/zram0; sudo rm /etc/systemd/zram-generator.conf /etc/sysctl.d/99-zram-vm.conf; sudo apt remove systemd-zram-generator."
  "earlyoom|Installs and enables earlyoom so runaway memory usage kills one process quickly before the desktop freezes under RAM exhaustion.|apt package earlyoom and earlyoom.service.|sudo systemctl disable --now earlyoom; sudo apt remove earlyoom."
  "base|The apt packages every other step relies on: curl, CA certificates, gnupg, build-essential, git, unzip, xz-utils, rsync, jq, lsb-release, software-properties-common.|System packages (apt).|Usually kept. sudo apt remove <package> for any you don't want."
  "gh|GitHub CLI from GitHub's apt repo, then gh auth login (required, skipped when already signed in) and gh auth setup-git so git uses gh's token for https clones.|/usr/bin/gh; repo in /etc/apt/sources.list.d/github-cli.list; login in the keyring or ~/.config/gh.|gh auth logout; sudo apt remove gh; sudo rm /etc/apt/sources.list.d/github-cli.list."
  "ripgrep|ripgrep (rg) from Ubuntu's apt: recursive grep that skips .gitignored files.|apt package ripgrep (/usr/bin/rg).|sudo apt remove ripgrep."
  "fd|fd from Ubuntu's apt (named fdfind there), plus an fd link so the usual name works.|apt package fd-find; link ~/.local/bin/fd.|sudo apt remove fd-find; rm ~/.local/bin/fd."
  "fzf|fzf from Ubuntu's apt; the dev-setup shell block loads its Ctrl-R / Ctrl-T key bindings. (The menus use their own copy in ~/.cache/dev-setup when this one is too old.)|apt package fzf.|sudo apt remove fzf."
  "bat|bat from Ubuntu's apt (named batcat there), plus a bat link.|apt package bat; link ~/.local/bin/bat.|sudo apt remove bat; rm ~/.local/bin/bat."
  "eza|eza from its upstream apt repo (not in Ubuntu main).|apt package eza; repo in /etc/apt/sources.list.d/gierens.list.|sudo apt remove eza; sudo rm /etc/apt/sources.list.d/gierens.list /etc/apt/keyrings/gierens.gpg."
  "yq|yq (mikefarah), the YQ_VERSION release binary.|~/.local/bin/yq.|rm ~/.local/bin/yq."
  "lazygit|lazygit, the LAZYGIT_VERSION release binary.|~/.local/bin/lazygit.|rm ~/.local/bin/lazygit."
  "tmux|tmux from Ubuntu's apt.|apt package tmux.|sudo apt remove tmux."
  "zoxide|zoxide from Ubuntu's apt; the dev-setup shell block runs zoxide init.|apt package zoxide; its database in ~/.local/share/zoxide.|sudo apt remove zoxide."
  "tree|tree from Ubuntu's apt.|apt package tree.|sudo apt remove tree."
  "htop|htop from Ubuntu's apt.|apt package htop.|sudo apt remove htop."
  "rclone|rclone, the sync tool the vault steps use to download encrypted files from your VAULT_REMOTE (Google Drive by default).|apt package; its remotes in ~/.config/rclone/rclone.conf.|sudo apt remove rclone; rm ~/.config/rclone/rclone.conf."
  "openfortivpn|openfortivpn, a client for Fortinet SSL VPNs. Your profile's VPN_* settings say whether repos need it.|apt package; config in /etc/openfortivpn/config (restored by vault-secrets).|sudo apt remove openfortivpn."
  "tailscale|Tailscale from its official apt repo (falls back to the Ubuntu 24.04 repo when your release isn't listed yet). Signing in is the tailscale-login step.|apt package and tailscaled service; repo in /etc/apt/sources.list.d/tailscale.list.|sudo tailscale logout; sudo apt remove tailscale; sudo rm /etc/apt/sources.list.d/tailscale.list."
  "go|The Go toolchain from go.dev, at GO_VERSION from versions.env.|~/.local/go (toolchain), ~/go/bin (go install binaries).|rm -rf ~/.local/go ~/go."
  "node|nvm (NVM_VERSION), then Node NODE_VERSION as the default version (both in versions.env; NODE_VERSION=lts takes the newest LTS).|~/.nvm (nvm, every Node version and its global npm packages).|rm -rf ~/.nvm."
  "conda|Miniconda (MINICONDA_VERSION), with conda init bash and auto_activate_base off (opening a shell doesn't activate base).|~/miniconda3; conda init adds a block to ~/.bashrc.|~/miniconda3/bin/conda init --reverse; rm -rf ~/miniconda3."
  "uv|uv from Astral (UV_VERSION): fast pip/venv replacement, Python version manager and tool installer.|~/.local/bin/uv and uvx; caches and tools in ~/.local/share/uv.|rm ~/.local/bin/uv ~/.local/bin/uvx; rm -rf ~/.local/share/uv ~/.cache/uv."
  "glab|GitLab CLI, the GLAB_VERSION .deb from gitlab.com releases. Signing in is the glab-login step.|/usr/bin/glab (apt package glab).|sudo apt remove glab."
  "astro|Astronomer CLI (ASTRO_VERSION) for running Airflow locally on Docker.|~/.local/bin/astro.|rm ~/.local/bin/astro."
  "docker|Docker CE, Buildx and Compose v2 from Docker's apt repo, and your user in the docker group (so no sudo; that group is root-equivalent). Needs a log out/in.|apt packages and the docker service; repo in /etc/apt/sources.list.d/docker.list.|sudo apt remove docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin; sudo gpasswd -d \$USER docker."
  "vscode|Visual Studio Code from Microsoft's apt repo (updates with apt upgrade).|apt package code; repo in /etc/apt/sources.list.d/vscode.list.|sudo apt remove code; sudo rm /etc/apt/sources.list.d/vscode.list."
  "warp|Warp terminal from Warp's apt repo (updates with apt upgrade).|apt package warp-terminal; repo in /etc/apt/sources.list.d/warpdotdev.list.|sudo apt remove warp-terminal; sudo rm /etc/apt/sources.list.d/warpdotdev.list."
  "dbx|DBX, a lightweight client for 100+ databases (github.com/t8y2/dbx), from its DBX_VERSION .deb.|apt package dbx (/usr/bin/dbx).|sudo apt remove dbx. To upgrade: raise DBX_VERSION, remove it and re-run --only dbx."
  "notchnux|NotchNux, a macOS-style notch and dashboard for GNOME Shell. Clones NOTCHNUX_REPO (upstream, or your fork from the profile), installs gnome-shell-extensions and GStreamer plugins, and runs its install.sh. Skipped without GNOME Shell.|Clone in NOTCHNUX_DIR; extension in ~/.local/share/gnome-shell/extensions/notchnux@adityasah.programs.|gnome-extensions uninstall notchnux@adityasah.programs; rm -rf the clone."
  "claude|Claude Code with Anthropic's native installer, CLAUDE_VERSION channel (it updates itself afterwards).|~/.local/bin/claude, versions in ~/.local/share/claude.|rm ~/.local/bin/claude; rm -rf ~/.local/share/claude."
  "opencode|opencode (OPENCODE_VERSION), a multi-provider coding TUI, with its official installer (without touching your shell rc).|~/.opencode/bin/opencode.|rm -rf ~/.opencode."
  "aider|Aider (AIDER_VERSION) pair-programming CLI as a uv tool, pinned to Python 3.12 (its numpy/pandas wheels don't exist for newer Pythons yet).|Isolated venv in ~/.local/share/uv/tools/aider-chat; ~/.local/bin/aider.|uv tool uninstall aider-chat."
  "openwiki|OpenWiki (OPENWIKI_VERSION, npm) and its Claude Code integration (MCP server and skill), so Claude can build a linked wiki of a repo.|Global npm package in the nvm Node; integration files in Claude Code's config.|npm uninstall -g openwiki (see openwiki --help to remove the integration)."
  "obsidian|Obsidian (OBSIDIAN_VERSION, official .deb from obsidianmd/obsidian-releases) — registers obsidian:// URIs natively for NotchNux and dev-kb.|/usr/bin/obsidian (apt package obsidian); user data in ~/.config/obsidian.|sudo apt remove obsidian."
  "agy|Antigravity CLI (agy, official installer) for interactive TUI and headless (-p) automation using unified Google Antigravity auth.|~/.local/bin/agy; settings in ~/.gemini/antigravity-cli/settings.json.|rm -f ~/.local/bin/agy."
  "qmd|QMD (QMD_VERSION, npm @tobilu/qmd) local-first hybrid Markdown search engine (BM25 + local GGUF embeddings + Qwen3 reranking + MCP HTTP daemon).|Global npm package in the nvm Node; SQLite index and GGUF models in ~/.cache/qmd/.|npm uninstall -g @tobilu/qmd (index stays in ~/.cache/qmd/)."
  "restore-files|Copies the profile's dotfiles into ~, part by part (you pick): shell rc files, git config and signers, ssh config, own scripts, Claude settings, systemd user units (not enabled), dev-kb settings, Antigravity plugins, VS Code settings and extensions, GNOME shortcuts, LaTeX tree, DataGrip sources.|Your home folder. A different existing file is kept as <name>.bak-restore.|Move a <name>.bak-restore file back over the restored one."
  "restore-packages|Installs the profile's package lists (you pick): apt packages one by one, snaps, uv tools, npm globals, conda environments.|System packages, ~/.local/share/uv/tools, the nvm Node, ~/miniconda3/envs.|Remove individually (sudo apt remove, snap remove, uv tool uninstall, npm uninstall -g, conda env remove -n)."
  "restore-system|Appends the profile's system/hosts-extra lines to /etc/hosts (lines already there are skipped).|/etc/hosts.|sudo edit /etc/hosts and delete the lines."
  "vault-secrets|Downloads the newest <VAULT_SECRETS_PREFIX>-*.tar.gz.gpg from VAULT_REMOTE (connecting rclone on first use), asks the vault password, unpacks it into ~ (SSH keys, API keys, the paths in VAULT_SECRETS_PATHS), then restores the VPN config when the profile names a VPN.|~ and VPN_CONFIG; downloads in VAULT_DIR (~/restore-vault).|The unpacked files replace what was there; keep a copy first if you need it."
  "glab-login|glab auth login (with --hostname GITLAB_HOST from the profile). Optional, never pre-ticked.|Token in ~/.config/glab-cli.|glab auth logout."
  "tailscale-login|sudo tailscale up: prints a URL to sign this machine into your tailnet. Skipped when already signed in.|Tailscale state in /var/lib/tailscale.|sudo tailscale logout."
  "claude-skills|Copies the skills you pick from the profile's claude/skills into Claude Code.|~/.claude/skills/<name>.|rm -rf ~/.claude/skills/<name>."
  "claude-plugins|Adds the marketplaces of the plugins you pick (plus any marketplace ticked on its own), then installs the plugins, at user scope.|Claude Code's user settings and plugin cache.|claude plugin uninstall <plugin>; claude plugin marketplace remove <name>."
  "restore-repos|Clones every repo in the profile's repos.tsv under PROJECTS_DIR (origin first, then the other remotes). Waits for the VPN first when the profile names one. Existing clones are left alone.|PROJECTS_DIR/<path> for each line.|rm -rf the folders you don't want."
  "vault-envs|Downloads the newest <VAULT_ENVS_PREFIX>-*.tar.gz.gpg and unpacks each project's .env back into its folder (run after restore-repos).|.env files under PROJECTS_DIR.|The unpacked files replace what was there."
  "vault-cleanup|Deletes the downloaded vault files from VAULT_DIR, and the folder when it's empty.|VAULT_DIR (~/restore-vault).|Nothing to undo: the originals stay on VAULT_REMOTE."
)

# Read EXPLAIN into maps once (explain runs for every menu item; no subprocess per lookup)
declare -A E_WHAT E_WHERE E_UNDO
_e=""; for _e in "${EXPLAIN[@]}"; do
  IFS='|' read -r _id _what _where _undo <<<"$_e"
  E_WHAT[$_id]=$_what; E_WHERE[$_id]=$_where; E_UNDO[$_id]=$_undo
done; unset _e _id _what _where _undo

explain_field() {   # explain_field <id> <2=what 3=where 4=undo>
  case $2 in 2) echo "${E_WHAT[$1]:-}" ;; 3) echo "${E_WHERE[$1]:-}" ;; 4) echo "${E_UNDO[$1]:-}" ;; esac
}

# explain <id>: plain-text explanation (menu preview and --explain)
explain() {
  local id=$1 st deps="" title line
  st="not installed"; is_installed "$id" && st="installed"; is_config "$id" && st="config step"
  case $id in aider) deps="uv" ;; openwiki|qmd) deps="node" ;; vault-*) deps="rclone (when files aren't already in VAULT_DIR)" ;; esac
  title="$id — ${C_DESC[$id]}"
  printf -v line '%*s' "${#title}" ''
  printf '%s\n%s\n\n' "$title" "${line// /─}"
  printf 'What:   %s\n\n' "${E_WHAT[$id]:-}"
  printf 'Where:  %s\n\n' "${E_WHERE[$id]:-}"
  printf 'Undo:   %s\n\n' "${E_UNDO[$id]:-}"
  printf 'Sudo:   %s\n' "$( [[ ${C_SUDO[$id]} == 1 ]] && echo yes || echo no)"
  printf 'Status: %s\n' "$st"
  [[ -n "$deps" ]] && printf 'Pulls in: %s\n' "$deps"
  return 0
}

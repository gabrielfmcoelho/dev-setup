#!/usr/bin/env bash
# setup-dev.sh — Ubuntu dev environment: install tools and restore this setup, pick what you want.
# Idempotent: every component is guarded, so re-running is safe.
# Target: Ubuntu 24.04+ / 26.04+ on x86_64 or arm64.
#
#   ./setup-dev.sh                     fzf menus: new machine or pick, then categories, then items
#   ./setup-dev.sh --bootstrap         new machine, no menu: missing tools + every config step
#   ./setup-dev.sh --all               every tool (no config steps), no menu
#   ./setup-dev.sh --only go,node      just these components
#   ./setup-dev.sh --skip docker       the defaults minus these (with --bootstrap: bootstrap minus these)
#   ./setup-dev.sh --categories a,b    only components in these categories (see --list)
#   ./setup-dev.sh --skip-categories a everything but these categories
#   ./setup-dev.sh --yes               the defaults (missing tools), no menu
#   ./setup-dev.sh --list              categories, components and whether each is installed
#   ./setup-dev.sh --dry-run ...       show what would run, change nothing
#   ./setup-dev.sh --explain <id|all>  what a component does, where it installs, how to undo it
#   ./setup-dev.sh --docs              print docs/components.md (generated from the same data)
#   ./setup-dev.sh --versions          installed version of each tool next to its pin (versions.env)
#   ./setup-dev.sh --uninstall a,b     remove these tools (shown in the plan first; base and gh stay)
#   ./setup-dev.sh --profile <dir|owner/repo>   your profile (dotfiles, packages, repos, vault...);
#                                      a GitHub repo is cloned next to this one. Remembered for next runs.
#   ./setup-dev.sh --no-profile        tools only, ignore the remembered profile
#   Inside a step (all | none | a,b; default: a menu, or all):
#   --files shell,git,...   restore-files parts     --packages apt,snap,...   restore-packages parts
#   --skills a,b            Claude skills           --plugins a@m,b@m         Claude plugins
#
# gh auth login is required: it runs right after gh is installed, unless you're already signed in.
# Menus: fzf (downloaded to ~/.cache/dev-setup on a fresh machine), else whiptail, else a numbered
# prompt; DEV_SETUP_MENU=fzf|whiptail|text forces one.
# Without a profile only the tool categories show. See profiles/example/ and lib/profile.sh.
# VAULT_DIR (default ~/restore-vault) holds the .gpg files; ones already there are not downloaded.

set -euo pipefail

# ─────────────────────────────── helpers ───────────────────────────────
log()  { printf '\n\033[1;34m▶ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[1;32m✓\033[0m %s\n' "$*"; }
skip() { printf '  \033[2m• %s (already done)\033[0m\n' "$*"; }
warn() { printf '  \033[1;33m! %s\033[0m\n' "$*"; }
die()  { printf '\n\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }
has()  { command -v "$1" >/dev/null 2>&1; }
pkgs_ok() { local p; for p in "$@"; do dpkg -s "$p" >/dev/null 2>&1 || return 1; done; }
tty_ok() { [[ -t 0 && -t 1 ]]; }

require_not_root() {
  [[ $EUID -ne 0 ]] || die "Don't run this as root. It will sudo only when needed."
}

ensure_sudo() {
  if ! sudo -n true 2>/dev/null; then
    log "Caching sudo credentials (you'll be prompted once)"
    sudo -v || die "sudo required"
  fi
  # keep sudo alive while the script runs (no output: its last sleep outlives the script, and would
  # hold a pipe like `./setup-dev.sh | tee log` open for up to a minute)
  ( while true; do sudo -n true; sleep 60; kill -0 "$$" 2>/dev/null || exit; done ) >/dev/null 2>&1 &
  SUDO_KEEPALIVE_PID=$!   # killed by on_exit
}

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export PATH="$HOME/.local/bin:$HOME/.local/go/bin:$PATH"
# shellcheck source=lib/profile.sh
. "$SCRIPT_DIR/lib/profile.sh"
# shellcheck source=lib/explain.sh
. "$SCRIPT_DIR/lib/explain.sh"
# shellcheck source=versions.env
. "$SCRIPT_DIR/versions.env"
# shellcheck source=lib/versions.sh
. "$SCRIPT_DIR/lib/versions.sh"

# gh_latest <owner/repo>: newest release tag without the leading v (for pins set to "latest")
gh_latest() { curl -fsSL "https://api.github.com/repos/$1/releases/latest" | grep -Po '"tag_name":\s*"v?\K[^"]+'; }
# pinned <VAR> <command printing the latest>: the pinned version, or the latest when the pin is "latest"
pinned() { local v="${!1}"; if [[ "$v" == latest ]]; then "${@:2}"; else echo "$v"; fi; }

# ────────────────────────────── components ─────────────────────────────
# Categories, in menu order: id | label
CATEGORIES=(
  "core|Core"
  "cli|CLI tools"
  "git|Git hosting"
  "languages|Languages"
  "containers|Containers"
  "data|Data"
  "network|Network & VPN"
  "desktop|Editors & desktop"
  "ai|AI coding"
  "restore|Restore dotfiles"
  "vault|Vault (secrets)"
  "signins|Sign-ins"
  "claude|Claude skills & plugins"
  "repos|Repos"
)

# id | needs sudo | tool or config | category | description. Order here is the run order.
COMPONENTS=(
  "base|1|tool|core|Base apt packages (curl, build-essential, git, gnupg, jq, unzip, rsync...)"
  "swap|1|tool|core|Swap file /swap.img sized to the profile's SWAP_SIZE"
  "zram|1|tool|core|Compressed RAM swap (systemd-zram-generator, zstd) + VM tuning"
  "earlyoom|1|tool|core|Userspace OOM killer that terminates runaway apps before desktop freezes"
  "gh|1|tool|git|GitHub CLI (gh) + gh auth login (required)"
  "ripgrep|1|tool|cli|ripgrep (rg): fast grep that respects .gitignore"
  "fd|1|tool|cli|fd: a friendlier find"
  "fzf|1|tool|cli|fzf: fuzzy finder (Ctrl-R history, Ctrl-T files)"
  "bat|1|tool|cli|bat: cat with syntax highlighting"
  "eza|1|tool|cli|eza: ls with git status and icons"
  "yq|0|tool|cli|yq: jq for YAML"
  "lazygit|0|tool|cli|lazygit: git in a TUI"
  "tmux|1|tool|cli|tmux: terminal multiplexer"
  "zoxide|1|tool|cli|zoxide: smart cd (z, zi)"
  "tree|1|tool|cli|tree: directory tree"
  "htop|1|tool|cli|htop: process viewer"
  "rclone|1|tool|network|rclone (pulls the encrypted vaults from Google Drive)"
  "openfortivpn|1|tool|network|openfortivpn (Fortinet VPN client)"
  "tailscale|1|tool|network|Tailscale"
  "go|0|tool|languages|Go toolchain in ~/.local/go"
  "node|0|tool|languages|nvm + Node LTS"
  "conda|0|tool|languages|Miniconda in ~/miniconda3"
  "uv|0|tool|languages|uv (Astral) Python tooling"
  "glab|1|tool|git|GitLab CLI (glab)"
  "astro|0|tool|data|Astronomer CLI (local Airflow)"
  "docker|1|tool|containers|Docker CE + Compose, adds you to the docker group"
  "vscode|1|tool|desktop|VS Code (Microsoft apt repo)"
  "warp|1|tool|desktop|Warp terminal (Warp apt repo)"
  "dbx|1|tool|data|DBX database client (MySQL, Postgres, Redis, Mongo...)"
  "notchnux|1|tool|desktop|NotchNux: macOS-style notch and dashboard for GNOME Shell"
  "obsidian|1|tool|desktop|Obsidian Markdown knowledge base (.deb, registers obsidian:// URIs)"
  "claude|0|tool|ai|Claude Code"
  "opencode|0|tool|ai|opencode"
  "aider|0|tool|ai|Aider (via uv tool, pulls in uv)"
  "openwiki|0|tool|ai|OpenWiki (npm) + its Claude Code integration (pulls in node)"
  "agy|0|tool|ai|Antigravity CLI (agy) — TUI and headless -p runner"
  "qmd|0|tool|ai|QMD local Markdown hybrid search + MCP daemon (pulls in node)"
  "restore-files|0|config|restore|Profile dotfiles: shell, git, ssh, scripts, Claude, VS Code, GNOME... (you pick)"
  "restore-packages|1|config|restore|Profile package lists: apt, snap, uv, npm, conda (you pick)"
  "restore-system|1|config|restore|Profile /etc/hosts lines (system/hosts-extra)"
  "vault-secrets|1|config|vault|Encrypted secrets from VAULT_REMOTE: SSH keys, API keys, VPN login"
  "glab-login|0|config|signins|glab auth login (optional, never pre-ticked)"
  "tailscale-login|1|config|signins|sudo tailscale up (skipped if already signed in)"
  "claude-skills|0|config|claude|Skills from the profile's claude/skills (you pick)"
  "claude-plugins|0|config|claude|Marketplaces + plugins from the profile's claude/ (you pick)"
  "restore-repos|0|config|repos|Clone every repo of the profile's repos.tsv"
  "vault-envs|0|config|vault|Every project's .env (after the repos)"
  "vault-cleanup|0|config|vault|Delete the downloaded .gpg vault files"
)

# installed_<id>: true when the component is already in place
# swap: /swap.img active and its file exactly SWAP_SIZE (swapon reports one page less than the file)
installed_swap()         { [[ -n "$SWAP_SIZE" ]] && grep -q '^/swap.img ' /proc/swaps && [[ "$(stat -c %s /swap.img 2>/dev/null)" == "$(numfmt --from=iec "$SWAP_SIZE" 2>/dev/null)" ]]; }
installed_zram()         { pkgs_ok systemd-zram-generator && [[ -f /etc/systemd/zram-generator.conf ]]; }
installed_earlyoom()     { pkgs_ok earlyoom; }
# One list for the check and the install, so base is skipped only when all of it is there
BASE_PKGS=(curl ca-certificates gnupg lsb-release software-properties-common build-essential git unzip xz-utils rsync jq)
installed_base()         { pkgs_ok "${BASE_PKGS[@]}"; }
# CLI tools from Ubuntu's apt: id → package
declare -A APT_PKG=([ripgrep]=ripgrep [fd]=fd-find [fzf]=fzf [bat]=bat [tmux]=tmux [zoxide]=zoxide [tree]=tree [htop]=htop)
installed_ripgrep()      { pkgs_ok ripgrep; }
installed_fd()           { pkgs_ok fd-find; }
installed_fzf()          { pkgs_ok fzf; }
installed_bat()          { pkgs_ok bat; }
installed_eza()          { has eza; }
installed_yq()           { has yq; }
installed_lazygit()      { has lazygit; }
installed_tmux()         { pkgs_ok tmux; }
installed_zoxide()       { pkgs_ok zoxide; }
installed_tree()         { pkgs_ok tree; }
installed_htop()         { pkgs_ok htop; }
installed_rclone()       { has rclone; }
installed_openfortivpn() { has openfortivpn; }
installed_tailscale()    { has tailscale; }
installed_go()           { [[ -x "$HOME/.local/go/bin/go" ]]; }
installed_node()         { [[ -d "$HOME/.nvm/versions/node" ]] && [[ -n "$(ls -A "$HOME/.nvm/versions/node")" ]]; }
installed_conda()        { [[ -d "$HOME/miniconda3" ]]; }
installed_uv()           { has uv; }
installed_gh()           { has gh; }
installed_glab()         { has glab; }
installed_astro()        { has astro; }
installed_docker()       { has docker && id -nG "$USER" | grep -qw docker; }
installed_vscode()       { has code; }
installed_warp()         { pkgs_ok warp-terminal; }
installed_dbx()          { pkgs_ok dbx; }
NOTCHNUX_UUID="notchnux@adityasah.programs"
installed_notchnux()     { [[ -f "$HOME/.local/share/gnome-shell/extensions/$NOTCHNUX_UUID/metadata.json" ]]; }
installed_claude()       { has claude; }
installed_opencode()     { has opencode || [[ -x "$HOME/.opencode/bin/opencode" ]]; }
installed_aider()        { has aider; }
installed_openwiki()     { has openwiki || compgen -G "$HOME/.nvm/versions/node/*/bin/openwiki" >/dev/null; }
installed_obsidian()     { pkgs_ok obsidian || has obsidian; }
installed_agy()          { has agy || [[ -x "$HOME/.local/bin/agy" ]]; }
installed_qmd()          { has qmd || compgen -G "$HOME/.nvm/versions/node/*/bin/qmd" >/dev/null; }

# Lookups read maps filled once by index_components (no subprocess per lookup: the menus call
# these hundreds of times). IDS follows COMPONENTS; the maps cover every component.
declare -A C_SUDO C_KIND C_CAT C_DESC INST
IDS=()
index_components() {
  local c id s k cat d
  IDS=()
  for c in "${COMPONENTS[@]}"; do
    IFS='|' read -r id s k cat d <<<"$c"
    IDS+=("$id"); C_SUDO[$id]=$s; C_KIND[$id]=$k; C_CAT[$id]=$cat; C_DESC[$id]=$d
  done
}
index_components
comp_ids()   { printf '%s\n' "${IDS[@]}"; }
comp_sudo()  { echo "${C_SUDO[$1]}"; }
comp_cat()   { echo "${C_CAT[$1]}"; }
comp_desc()  { echo "${C_DESC[$1]}"; }
is_config()  { [[ ${C_KIND[$1]} == config ]]; }
# is_installed: installed_<id>, checked once per run (warm_installed fills the cache up front,
# since checks made inside $(...) can't update it)
is_installed() {
  is_config "$1" && return 1
  if [[ -z "${INST[$1]:-}" ]]; then if "installed_$1"; then INST[$1]=1; else INST[$1]=0; fi; fi
  [[ ${INST[$1]} == 1 ]]
}
warm_installed() { local id; for id in "${IDS[@]}"; do is_installed "$id" || true; done; }
# removable: every tool except the two everything else needs (each has an un_<id> function)
removable() { ! is_config "$1" && [[ $1 != base && $1 != gh && $1 != swap ]]; }
cat_ids()    { local c; for c in "${CATEGORIES[@]}"; do echo "${c%%|*}"; done; }
cat_label()  { local c; for c in "${CATEGORIES[@]}"; do [[ "${c%%|*}" == "$1" ]] && { echo "${c#*|}"; return; }; done; }
cat_items()  { local id; for id in "${IDS[@]}"; do [[ ${C_CAT[$id]} == "$1" ]] && echo "$id"; done; return 0; }

# Default selection: missing tools; with PRESET=bootstrap also every config step
PRESET=tools
default_on() {
  [[ $1 == glab-login ]] && return 1   # optional: only when you tick it
  if is_config "$1"; then [[ $PRESET == bootstrap ]]; else ! is_installed "$1"; fi
}

# ─────────────────────────────── arguments ─────────────────────────────
UNINSTALL=""
MODE=menu; ONLY=""; SKIP=""; DRY=0; CATS=""; SKIP_CATS=""; PROFILE_ARG=""; NO_PROFILE=0; EXPLAIN_ID=""
PLUGINS_ARG=""; SKILLS_ARG=""; FILES_ARG=""; PACKAGES_ARG=""
usage() { sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; }
val() { [[ -n "${2:-}" && "$2" != --* ]] || die "$1 needs a value"; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --bootstrap)        MODE=defaults; PRESET=bootstrap ;;
    --all)              MODE=all ;;
    --only)             val "$@"; MODE=only; ONLY=$2; shift ;;
    --skip)             val "$@"; SKIP=$2; shift; [[ $MODE == menu ]] && MODE=defaults ;;
    --uninstall)        val "$@"; UNINSTALL=$2; shift; [[ $MODE == menu ]] && MODE=only ;;
    --categories)       val "$@"; CATS=$2; shift; [[ $MODE == menu ]] && MODE=defaults ;;
    --skip-categories)  val "$@"; SKIP_CATS=$2; shift; [[ $MODE == menu ]] && MODE=defaults ;;
    --profile)          val "$@"; PROFILE_ARG=$2; shift ;;
    --no-profile)       NO_PROFILE=1 ;;
    --plugins)          val "$@"; PLUGINS_ARG=$2; shift ;;
    --skills)           val "$@"; SKILLS_ARG=$2; shift ;;
    --files)            val "$@"; FILES_ARG=$2; shift ;;
    --packages)         val "$@"; PACKAGES_ARG=$2; shift ;;
    --*=*)              k=${1%%=*}; v=${1#*=}; shift; set -- "$k" "$v" "$@"; continue ;;
    -y|--yes)           MODE=defaults ;;
    --list)             MODE=list ;;
    --explain)          val "$@"; MODE=explain; EXPLAIN_ID=$2; shift ;;
    --docs)             MODE=docs ;;
    --versions)         MODE=versions ;;
    -n|--dry-run)       DRY=1 ;;
    -h|--help)          usage; exit 0 ;;
    *) usage; die "Unknown option: $1" ;;
  esac
  shift
done

# ─────────────────────────────── profile ───────────────────────────────
# fetch_profile <owner/repo|url>: clone it next to this repo (gh for private repos), print the path
fetch_profile() {
  local src=$1 name dest
  name="$(basename "${src%.git}")"; dest="$(dirname "$SCRIPT_DIR")/$name"
  if [[ -d "$dest/.git" ]]; then echo "$dest"; return 0; fi
  echo "Cloning profile $src into $dest" >&2
  if [[ "$src" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then
    if has gh; then
      gh auth status >/dev/null 2>&1 || { tty_ok && gh auth login >&2; } || die "gh auth login is needed to clone $src"
      gh repo clone "$src" "$dest" >&2 -- -q || die "could not clone $src"
    else
      git clone -q "https://github.com/$src.git" "$dest" >&2 || die "could not clone $src (private? install gh and run gh auth login)"
    fi
  else
    git clone -q "$src" "$dest" >&2 || die "could not clone $src"
  fi
  echo "$dest"
}

PROFILE_SRC=""
if [[ $NO_PROFILE == 0 ]]; then
  PROFILE_SRC="${PROFILE_ARG:-${DEV_SETUP_PROFILE:-}}"
  [[ -z "$PROFILE_SRC" && -f "$PROFILE_SAVED" ]] && PROFILE_SRC="$(cat "$PROFILE_SAVED")"
fi
if [[ -n "$PROFILE_SRC" && ! -d "$PROFILE_SRC" ]]; then
  [[ $MODE == list || $DRY == 1 ]] && [[ -z "$PROFILE_ARG" ]] || PROFILE_SRC="$(fetch_profile "$PROFILE_SRC")"
fi
if [[ -n "$PROFILE_SRC" && -d "$PROFILE_SRC" ]]; then
  load_profile "$PROFILE_SRC" || die "not a profile: $PROFILE_SRC (it needs a profile.conf)"
  [[ -n "$PROFILE_ARG" && $DRY == 0 && $MODE != list ]] && remember_profile "$PROFILE_DIR"
else
  load_profile
fi
CLAUDE_DIR="$PROFILE_DIR/claude"

# available <id>: config steps need the matching profile data
available() {
  [[ $1 == swap ]] && { [[ -n "$SWAP_SIZE" ]]; return; }   # only when the profile asks for a size
  [[ -n "$PROFILE_DIR" ]] || { ! is_config "$1" || [[ $1 == *-login ]]; return; }
  case $1 in
    restore-packages) [[ -d "$PROFILE_DIR/packages" ]] ;;
    restore-system)   [[ -s "$PROFILE_DIR/system/hosts-extra" ]] ;;
    vault-*)          [[ -n "$VAULT_REMOTE" ]] || compgen -G "$VAULT_DIR/*.gpg" >/dev/null ;;
    claude-skills)    [[ -d "$CLAUDE_DIR/skills" ]] ;;
    claude-plugins)   [[ -s "$CLAUDE_DIR/plugins.txt" ]] ;;
    restore-repos)    [[ -s "$PROFILE_DIR/repos.tsv" ]] ;;
    *) return 0 ;;
  esac
}
ALL_COMPONENTS=("${COMPONENTS[@]}"); COMPONENTS=(); UNAVAILABLE=()
for c in "${ALL_COMPONENTS[@]}"; do
  COMPONENTS+=("$c")
  if ! available "${c%%|*}"; then unset 'COMPONENTS[-1]'; UNAVAILABLE+=("${c%%|*}"); fi
done
index_components
warm_installed

valid_id()  {
  comp_ids | grep -qx -- "$1" && return 0
  printf '%s\n' "${UNAVAILABLE[@]}" | grep -qx -- "$1" && die "'$1' needs a profile with that data (see --profile)"
  die "Unknown component '$1'. See --list."
}
valid_cat() { cat_ids | grep -qx -- "$1" || die "Unknown category '$1'. See --list."; }
SKIP_LIST=" $(tr ',' ' ' <<<"$SKIP") ";          for id in $SKIP_LIST; do valid_id "$id"; done
CAT_LIST=" $(tr ',' ' ' <<<"$CATS") ";           for c in $CAT_LIST; do valid_cat "$c"; done
SKIP_CAT_LIST=" $(tr ',' ' ' <<<"$SKIP_CATS") "; for c in $SKIP_CAT_LIST; do valid_cat "$c"; done

if [[ $MODE == list ]]; then
  for c in $(cat_ids); do
    [[ -n "$(cat_items "$c")" ]] || continue
    printf '\n\033[1m%s\033[0m  (%s)\n' "$(cat_label "$c")" "$c"
    for id in $(cat_items "$c"); do
      st="missing"; is_installed "$id" && st="installed"; is_config "$id" && st="config"
      printf '  %-17s %-5s %-10s %s\n' "$id" "$( [[ $(comp_sudo "$id") == 1 ]] && echo sudo || echo -)" "$st" "$(comp_desc "$id")"
    done
  done
  echo
  if [[ -n "$PROFILE_DIR" ]]; then echo "Profile: $PROFILE_DIR"; else echo "Profile: none (tools only; see --profile)"; fi
  [[ ${#UNAVAILABLE[@]} -gt 0 ]] && echo "Need profile data: ${UNAVAILABLE[*]}"
  exit 0
fi

if [[ $MODE == versions ]]; then print_versions; exit 0; fi

if [[ $MODE == explain ]]; then
  COMPONENTS=("${ALL_COMPONENTS[@]}"); index_components   # explain anything, profile or not
  if [[ $EXPLAIN_ID == all ]]; then for id in $(comp_ids); do explain "$id"; echo; done
  else valid_id "$EXPLAIN_ID"; explain "$EXPLAIN_ID"; fi
  exit 0
fi

# --docs: docs/components.md, from COMPONENTS + EXPLAIN (all components, profile or not)
if [[ $MODE == docs ]]; then
  COMPONENTS=("${ALL_COMPONENTS[@]}"); index_components
  cat <<'EOF'
# Components

<!-- Generated by `./setup-dev.sh --docs > docs/components.md`. Edit lib/explain.sh, not this file. -->

Everything `setup-dev.sh` can do, by category, in menu order. **Tools** install software. **Config steps** restore
your setup and need a [profile](profiles.md); without one they're hidden. Run `./setup-dev.sh --explain <id>` for
any of these in the terminal, or look at the preview pane in the menu.

EOF
  md_code() { sed -E 's/(<[A-Za-z_][A-Za-z0-9_ .\/-]*>([^ ;,]*[^ ;,.])?)/`\1`/g'; }   # <placeholders> survive Markdown
  for c in $(cat_ids); do
    printf '## %s\n\n' "$(cat_label "$c")"
    for id in $(cat_items "$c"); do
      printf '### `%s`: %s\n\n' "$id" "$(comp_desc "$id")"
      printf '%s\n\n' "$(explain_field "$id" 2 | md_code)"
      printf -- '- **Where:** %s\n' "$(explain_field "$id" 3 | md_code)"
      printf -- '- **Undo:** %s\n' "$(explain_field "$id" 4 | md_code)"
      printf -- '- **Sudo:** %s · **Kind:** %s\n\n' "$( [[ $(comp_sudo "$id") == 1 ]] && echo yes || echo no)" \
        "$(is_config "$id" && echo "config step (needs a profile)" || echo tool)"
    done
  done
  cat <<'EOF'
## Always done

Every run, whatever you pick (no sudo, cheap, safe to repeat):

- Adds a marked block to `~/.bashrc` (`# >>> dev-setup >>>` … `# <<< dev-setup <<<`) that puts `~/.local/bin`,
  Go and opencode on PATH and loads nvm, zoxide and fzf's key bindings. Delete the block to undo.
- Installs `devtips` to `~/.local/bin` and the daily-use reference to `~/.local/share/dev-setup/DEV-TOOLS.md`.
- Turns on the secret-scan pre-commit hook in this repo and in your profile repo.
EOF
  exit 0
fi

require_not_root

# ──────────────────────────────── menus ────────────────────────────────
# One API, three backends: ui_single <title> <tag desc>...      → prints the tag
#                          ui_multi  <title> <tag desc ON|OFF>... → sets PICKED
# Preview: before a ui_multi call, preview_new then preview <tag> <text> per item; fzf shows it
# beside the list, the text prompt shows it on "?N". preview_off for a menu without one.
PREVIEW_ROOT=""; PV=""
preview_new() {
  if [[ -z "$PREVIEW_ROOT" ]]; then
    PREVIEW_ROOT="$(mktemp -d)"
    trap 'rm -rf "$PREVIEW_ROOT"' EXIT   # menus may die before the run's own trap is set
  fi
  PV="$(mktemp -d "$PREVIEW_ROOT/m.XXXX")"
}
preview()     { printf '%s\n' "$2" > "$PV/$1"; }
preview_off() { PV=""; }
UI=""
FZF_MIN=0.73.0   # --id-nth (the hub keeps the cursor on an item while its action changes)
fzf_ok() {
  local v; v="$("$1" --version 2>/dev/null | awk '{print $1}')"
  [[ -n "$v" && "$(printf '%s\n' "$FZF_MIN" "$v" | sort -V | head -n1)" == "$FZF_MIN" ]]
}
# ensure_fzf: a recent fzf for the menus; downloads one to ~/.cache/dev-setup (no sudo) if needed
ensure_fzf() {
  local c="$HOME/.cache/dev-setup/bin/fzf" dl tag
  if has fzf && fzf_ok fzf; then FZF=fzf; return 0; fi
  if [[ -x "$c" ]] && fzf_ok "$c"; then FZF=$c; return 0; fi
  if has curl; then dl="curl -fsSL"; elif has wget; then dl="wget -qO-"; else return 1; fi
  echo "Getting fzf for the menus (one time, into ~/.cache/dev-setup)..." >&2
  tag="$FZF_VERSION"
  [[ "$tag" == latest ]] && { tag="$($dl https://api.github.com/repos/junegunn/fzf/releases/latest | grep -Po '"tag_name":\s*"v\K[^"]+')" || return 1; }
  mkdir -p "${c%/*}"
  $dl "https://github.com/junegunn/fzf/releases/download/v$tag/fzf-$tag-linux_$(dpkg --print-architecture).tar.gz" \
    | tar -xz -C "${c%/*}" fzf || return 1
  fzf_ok "$c" && FZF=$c
}
pick_ui() {
  case "${DEV_SETUP_MENU:-}" in
    text) UI=text; return ;;
    whiptail) has whiptail && { UI=whiptail; return; } ;;
  esac
  if ensure_fzf; then UI=fzf
  elif has whiptail; then UI=whiptail; warn "fzf unavailable, using whiptail"
  else UI=text; fi
}

C_TAG=$'\033[1;36m'; C_DIM=$'\033[2m'; C_OFF=$'\033[0m'
strip_ansi() { sed 's/\x1b\[[0-9;]*m//g'; }
FZF_COMMON=(--layout=reverse --height=90% --border=rounded --ansi --info=inline-right
  --pointer='▶' --marker='✓' --prompt='filter › '
  --color='border:6,label:6:bold,header:7:italic,marker:2,pointer:6,prompt:6,hl:3,hl+:3')

ui_single() {
  local title=$1; shift
  local tags=() descs=() i line
  while [[ $# -gt 0 ]]; do tags+=("$1"); descs+=("$2"); shift 2; done
  case $UI in
    fzf)
      for i in "${!tags[@]}"; do printf '%s%-12s%s %s\n' "$C_TAG" "${tags[$i]}" "$C_OFF" "${descs[$i]}"; done \
        | "$FZF" "${FZF_COMMON[@]}" --height=40% --border-label=" $title " \
            --header='↑↓ move · enter: choose · esc: quit' | strip_ansi | awk '{print $1}' ;;
    whiptail)
      local args=(); for i in "${!tags[@]}"; do args+=("${tags[$i]}" "${descs[$i]}"); done
      whiptail --title "$title" --menu "" 14 90 ${#tags[@]} "${args[@]}" 3>&1 1>&2 2>&3 ;;
    text)
      echo "$title" >&2
      for i in "${!tags[@]}"; do printf '  %d) %s\n' $((i+1)) "${descs[$i]}" >&2; done
      read -rp "> " line || return 1
      [[ "$line" =~ ^[0-9]+$ ]] && (( line >= 1 && line <= ${#tags[@]} )) || return 1
      echo "${tags[$((line-1))]}" ;;
  esac
}

ui_multi() {
  local title=$1; shift
  local tags=() descs=() on=() i line n out
  while [[ $# -gt 0 ]]; do tags+=("$1"); descs+=("$2"); [[ $3 == ON ]] && on+=(1) || on+=(0); shift 3; done
  PICKED=()
  case $UI in
    fzf)
      local w=12 bind="load:" pv=()   # "load", not "start": start fires before the list is read
      [[ -n "$PV" ]] && pv=(--preview "cat '$PV'/{1} 2>/dev/null" --preview-window 'right,46%,wrap,<120(down,45%,wrap)'
                            --bind 'ctrl-/:toggle-preview' --preview-label ' ctrl-/: hide ')
      for i in "${!tags[@]}"; do (( ${#tags[$i]} > w )) && w=${#tags[$i]}; done
      for i in "${!tags[@]}"; do [[ ${on[$i]} == 1 ]] && bind+="pos($((i+1)))+toggle+"; done
      bind+="first"
      out=$(for i in "${!tags[@]}"; do printf "%s%-${w}s%s  %s\n" "$C_TAG" "${tags[$i]}" "$C_OFF" "${descs[$i]}"; done \
        | "$FZF" "${FZF_COMMON[@]}" --multi --border-label=" $title " "${pv[@]}" \
            --header='space/tab: toggle · ctrl-a: all · ctrl-d: none · type: filter · enter: confirm · esc: quit' \
            --bind "$bind" --bind 'space:toggle+down' --bind 'ctrl-a:select-all' --bind 'ctrl-d:deselect-all' \
            --bind 'enter:become([ "$FZF_SELECT_COUNT" -gt 0 ] && cat {+f} || true)') || die "Cancelled."
      [[ -n "$out" ]] && mapfile -t PICKED < <(strip_ansi <<<"$out" | awk '{print $1}') ;;
    whiptail)
      local args=(); for i in "${!tags[@]}"; do args+=("${tags[$i]}" "${descs[$i]}" "$( ((on[i])) && echo ON || echo OFF)"); done
      out=$(whiptail --title "$title" --separate-output --checklist "Space toggles, Enter confirms." \
        30 110 22 "${args[@]}" 3>&1 1>&2 2>&3) || die "Cancelled."
      [[ -n "$out" ]] && mapfile -t PICKED <<<"$out" ;;
    text)
      while true; do
        echo; echo "$title (numbers toggle, Enter confirms, a = all, n = none, q = quit$([[ -n "$PV" ]] && echo ', ?N = explain N')):"
        for i in "${!tags[@]}"; do
          printf '  %2d [%s] %-30s %s\n' $((i+1)) "$( ((on[i])) && echo x || echo ' ')" "${tags[$i]}" "${descs[$i]}"
        done
        read -rp "> " line || die "Cancelled."
        case "$line" in
          "") break ;;
          q) die "Cancelled." ;;
          \?[0-9]*) n=${line#\?}; [[ -n "$PV" && -f "$PV/${tags[$((n-1))]:-}" ]] && { echo; cat "$PV/${tags[$((n-1))]}"; } ;;
          a) for i in "${!tags[@]}"; do on[$i]=1; done ;;
          n) for i in "${!tags[@]}"; do on[$i]=0; done ;;
          *) for n in ${line//,/ }; do
               [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#tags[@]} )) && on[$((n-1))]=$(( 1 - on[n-1] ))
             done ;;
        esac
      done
      for i in "${!tags[@]}"; do ((on[i])) && PICKED+=("${tags[$i]}"); done ;;
  esac
  return 0
}

# from_arg <what> <arg> <all items...>: all | none | comma list (checked) → PICKED
from_arg() {
  local what=$1 arg=$2 x; shift 2
  PICKED=()
  case "$arg" in
    all|"") PICKED=("$@") ;;
    none) ;;
    *) for x in ${arg//,/ }; do
         printf '%s\n' "$@" | grep -qx -- "$x" || die "'$x' is not a valid $what (choices: $*)"
         PICKED+=("$x")
       done ;;
  esac
}

# ─────────────────────────────── selection ─────────────────────────────
SELECTED=()
INTERACTIVE=0; [[ $MODE == menu ]] && tty_ok && INTERACTIVE=1
[[ $INTERACTIVE == 1 ]] && pick_ui

item_label() {
  local d; d="$(comp_desc "$1")"
  is_installed "$1" && d+=" ${C_DIM}(installed)${C_OFF}"
  [[ $UI == fzf ]] || d="$(strip_ansi <<<"$d")"
  echo "$d"
}

menu_flow() {
  local who="no profile: tools only"; [[ -n "$PROFILE_DIR" ]] && who="profile: $PROFILE_DIR"
  PRESET="$(ui_single "dev-setup · $who" \
    bootstrap "New machine: every category ticked (tools, dotfiles, vault, sign-ins, repos)" \
    pick      "Pick by category: missing tools ticked, config steps unticked")" || die "Cancelled."
  [[ -n "$PRESET" ]] || die "Cancelled."

  local c id n todo args=()
  for c in $(cat_ids); do
    n=0; todo=0
    [[ -n "$(cat_items "$c")" ]] || continue
    for id in $(cat_items "$c"); do n=$((n+1)); default_on "$id" && todo=$((todo+1)); done
    args+=("$c" "$(cat_label "$c") ${C_DIM}— $(cat_items "$c" | tr '\n' ' ')· $todo/$n ticked${C_OFF}" \
           "$( ((todo)) && echo ON || echo OFF)")
  done
  [[ $UI == fzf ]] || for ((n=1; n<${#args[@]}; n+=3)); do args[$n]="$(strip_ansi <<<"${args[$n]}")"; done
  preview_new
  for c in $(cat_ids); do
    local txt; txt="$(cat_label "$c")"$'\n'"$(sed 's/./─/g' <<<"$(cat_label "$c")")"$'\n'
    for id in $(cat_items "$c"); do
      txt+=$'\n'"$( default_on "$id" && echo '[x]' || echo '[ ]') $id"$'\n'"    $(comp_desc "$id")"
      is_installed "$id" && txt+=" (installed)"
    done
    preview "$c" "$txt"$'\n\n'"[x] = ticked by default. Pick the category, then the items inside it."
  done
  ui_multi "Categories ($PRESET)" "${args[@]}"
  local cats=("${PICKED[@]}")

  for c in "${cats[@]}"; do
    args=(); preview_new
    for id in $(cat_items "$c"); do preview "$id" "$(explain "$id")"; done
    for id in $(cat_items "$c"); do
      args+=("$id" "$(item_label "$id")" "$(default_on "$id" && echo ON || echo OFF)")
    done
    ui_multi "$(cat_label "$c")" "${args[@]}"
    SELECTED+=("${PICKED[@]}")
  done
}

# ──────────────────────────────── the hub ──────────────────────────────
# fzf only. Home screen: one line per category with what you chose inside it; Enter opens a
# category, where every item shows its action ([install] [skip] [keep] [remove] [run]) and space
# or tab changes it. The state lives in state.tsv; hub.sh (written below) draws the lists and
# changes actions, so fzf can redraw instantly. Without fzf, menu_flow's checklists (install only).
write_hub_helper() {
  cat > "$1" <<'HUB'
#!/usr/bin/env bash
# dev-setup menu helper (temporary): fzf calls it to draw lists and change actions.
# state.tsv: id <TAB> category <TAB> action <TAB> allowed actions <TAB> status <TAB> description
D="$(cd "$(dirname "$0")" && pwd)"; ST="$D/state.tsv"
G=$'\033[1;32m' R=$'\033[1;31m' C=$'\033[1;36m' DIM=$'\033[2m' B=$'\033[1m' O=$'\033[0m'
Y=$'\033[1;33m'
col() { case $1 in install|add) printf %s "$G" ;; update) printf %s "$Y" ;; remove) printf %s "$R" ;; run) printf %s "$C" ;; *) printf %s "$DIM" ;; esac; }
summary() {   # summary <cat|all>: "2 install · 1 remove", colored
  awk -F'\t' -v c="$1" -v G="$G" -v R="$R" -v C="$C" -v Y="$Y" -v DIM="$DIM" -v O="$O" '
    (c=="all" || $2==c) && $3!="keep" && $3!="skip" { n[$3]++ }
    END { s=""
      if (n["install"]) s=s G n["install"] " install" O
      if (n["add"])     s=s (s?" · ":"") G n["add"] " add" O
      if (n["update"])  s=s (s?" · ":"") Y n["update"] " update" O
      if (n["run"])     s=s (s?" · ":"") C n["run"] " run" O
      if (n["remove"])  s=s (s?" · ":"") R n["remove"] " remove" O
      print (s ? s : DIM "nothing to do" O) }' "$ST"
}
case $1 in
  render)   # the items of one category
    while IFS=$'\t' read -r id cat act ch st desc; do
      [[ $cat == "$2" ]] || continue
      printf '%s\t%s%-15s%s %s%-10s%s %s%-10s%s %s\n' "$id" "$B" "$id" "$O" "$DIM" "$st" "$O" "$(col "$act")" "[$act]" "$O" "$desc"
    done < "$ST" ;;
  cycle)    # next allowed action for one item
    awk -F'\t' -v OFS='\t' -v id="$2" '$1==id { n=split($4,a,","); for (i=1;i<=n;i++) if (a[i]==$3) { $3=a[i%n+1]; break } } { print }' \
      "$ST" > "$ST.tmp" && mv "$ST.tmp" "$ST" ;;
  hub)      # the home screen
    while IFS=$'\t' read -r c label; do printf '%s\t%s%-26s%s %s\n' "$c" "$B" "$label" "$O" "$(summary "$c")"; done < "$D/cats.tsv"
    printf '__run\t%s▶ Review the plan and run%s     %s\n' "$G" "$O" "$(summary all)"
    printf '__quit\t%sQuit without changes%s\n' "$DIM" "$O" ;;
  peek)     # hub preview: a category's items, or the whole plan
    if [[ $2 == __run ]]; then
      echo "The plan so far"; echo "───────────────"
      for a in install add update run remove; do
        l=$(awk -F'\t' -v a="$a" '$3==a {printf "%s ", $1}' "$ST")
        [[ -n $l ]] && printf '\n%s:\n  %s\n' "$a" "$l"
      done
      echo; echo "Enter shows it again with sudo needs and asks before anything runs."
    elif [[ $2 == __quit ]]; then echo "Leave without installing or removing anything."
    else
      awk -F'\t' -v c="$2" '$1==c {print $2; gsub(/./,"─",$2); print $2}' "$D/cats.tsv"; echo
      awk -F'\t' -v c="$2" '$2==c {printf "%-10s %-15s %s\n", "[" $3 "]", $1, $5}' "$ST"
      echo; echo "Enter opens it: space or tab changes an item's action."
    fi ;;
esac
HUB
  chmod +x "$1"
}

REMOVE=(); HUB_CLAUDE=0
FILES_PICK=(); PKGS_PICK=(); SKILLS_PICK=(); PLUGINS_PICK=(); MARKETS_PICK=()
SKILLS_REMOVE=(); PLUGINS_REMOVE=(); MARKETS_REMOVE=()

# skill_desc <dir>: the description line of its SKILL.md (handles "description: >-" blocks)
skill_desc() {
  awk '/^description:/ { sub(/^description: */, ""); if ($0 ~ /^[>|]-?$/ || $0 == "") { getline; sub(/^ +/, "") } print; exit }' \
    "$1/SKILL.md" 2>/dev/null | cut -c1-80
}
mkt_src() { awk -F'\t' -v n="$1" '$1==n {print $2}' "$CLAUDE_DIR/marketplaces.tsv"; }

hub_flow() {
  local who="no profile: tools only"; [[ -n "$PROFILE_DIR" ]] && who="profile: $PROFILE_DIR"
  PRESET="$(ui_single "dev-setup · $who" \
    bootstrap "New machine: everything missing set to install, every config step set to run" \
    pick      "Pick by category: missing tools set to install, config steps to skip; change anything")" || die "Cancelled."
  [[ -n "$PRESET" ]] || die "Cancelled."

  preview_new
  local H="$PREVIEW_ROOT/hub.sh" ST="$PREVIEW_ROOT/state.tsv" id c act choices st pick pos=1
  write_hub_helper "$H"
  : > "$ST"
  row() { printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$@" >> "$ST"; }
  for id in "${IDS[@]}"; do
    [[ $id == claude-skills || $id == claude-plugins ]] && continue   # replaced by one item per skill/plugin below
    if is_config "$id"; then
      st=config; choices="run,skip"; if default_on "$id"; then act=run; else act=skip; fi
    elif is_installed "$id"; then
      st=installed; act=keep; if removable "$id"; then choices="keep,remove"; else choices="keep"; fi
    else
      st=missing; choices="install,skip"; if default_on "$id"; then act=install; else act=skip; fi
    fi
    row "$id" "$(comp_cat "$id")" "$act" "$choices" "$st" "$(comp_desc "$id")"
    preview "$id" "$(explain "$id")"
  done

  # Claude skills and plugins from the profile: one item each. New ones start as install with
  # "New machine", skip with "Pick by category"; ones you have can be kept, updated or removed.
  local x m fresh=skip; [[ $PRESET == bootstrap ]] && fresh=install
  local has_skills=0 has_plugins=0
  if [[ " ${IDS[*]} " == *" claude-skills "* ]]; then
    has_skills=1
    while read -r x; do
      if [[ -d "$HOME/.claude/skills/$x" ]]; then
        row "skill:$x" skills keep "keep,update,remove" installed "$(skill_desc "$CLAUDE_DIR/skills/$x")"
      else
        row "skill:$x" skills "$fresh" "install,skip" missing "$(skill_desc "$CLAUDE_DIR/skills/$x")"
      fi
      preview "skill:$x" "$(head -n 40 "$CLAUDE_DIR/skills/$x/SKILL.md" 2>/dev/null)"$'\n\n'"install/update: copies the profile's version to ~/.claude/skills/$x"$'\n'"remove: deletes ~/.claude/skills/$x"
    done < <(find "$CLAUDE_DIR/skills" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)
  fi
  if [[ " ${IDS[*]} " == *" claude-plugins "* ]]; then
    has_plugins=1
    local inst="$HOME/.claude/plugins/installed_plugins.json" known="$HOME/.claude/plugins/known_marketplaces.json"
    while read -r x; do
      [[ -n "$x" ]] || continue
      if grep -qF "\"$x\"" "$inst" 2>/dev/null; then row "plugin:$x" plugins keep "keep,remove" installed "from ${x##*@}"
      else row "plugin:$x" plugins "$fresh" "install,skip" missing "from ${x##*@}"; fi
      preview "plugin:$x" "Plugin ${x%@*} from marketplace ${x##*@} ($(mkt_src "${x##*@}"))"$'\n\n'"install: claude plugin install $x (user scope); its marketplace is added first"$'\n'"remove:  claude plugin uninstall $x"
    done < "$CLAUDE_DIR/plugins.txt"
    while IFS=$'\t' read -r m _; do
      [[ -n "$m" ]] || continue
      if grep -qF "\"$m\"" "$known" 2>/dev/null; then row "market:$m" plugins keep "keep,remove" added "marketplace $(mkt_src "$m")"
      else row "market:$m" plugins skip "add,skip" missing "marketplace $(mkt_src "$m") (plugins add theirs anyway)"; fi
      preview "market:$m" "Marketplace $m ($(mkt_src "$m"))"$'\n\n'"add:    claude plugin marketplace add $(mkt_src "$m")"$'\n'"remove: claude plugin marketplace remove $m"$'\n\n'"Plugins from it in your profile:"$'\n'"$(grep "@$m\$" "$CLAUDE_DIR/plugins.txt" | sed 's/^/  /')"
    done < "$CLAUDE_DIR/marketplaces.tsv"
  fi
  for c in $(cat_ids); do
    if [[ $c == claude ]]; then
      [[ $has_skills == 1 ]]  && printf 'skills\tClaude skills (profile)\n'
      [[ $has_plugins == 1 ]] && printf 'plugins\tClaude plugins (profile)\n'
      continue
    fi
    [[ -n "$(cat_items "$c")" ]] && printf '%s\t%s\n' "$c" "$(cat_label "$c")"
  done > "$PREVIEW_ROOT/cats.tsv"

  local tab=(--delimiter $'\t' --with-nth 2..)
  local pvw=(--preview-window 'right,46%,wrap,<120(down,45%,wrap)' --bind 'ctrl-/:toggle-preview')
  while true; do
    pick="$("$H" hub | "$FZF" "${FZF_COMMON[@]}" "${tab[@]}" "${pvw[@]}" --border-label " dev-setup · $who " \
      --header 'enter: open a category · esc: quit' --bind "load:pos($pos)" --preview "'$H' peek {1}" \
      | cut -f1)" || die "Cancelled."
    case "$pick" in
      ""|__quit) die "Cancelled." ;;
      __run) break ;;
    esac
    pos="$("$H" hub | cut -f1 | grep -nx -- "$pick" | cut -d: -f1)"
    "$H" render "$pick" | "$FZF" "${FZF_COMMON[@]}" "${tab[@]}" "${pvw[@]}" --track --id-nth 1 \
      --border-label " $(cat_label "$pick") " \
      --header 'space/tab: change action · enter or esc: back to the categories' \
      --bind "space:execute-silent('$H' cycle {1})+reload('$H' render $pick)" \
      --bind "tab:execute-silent('$H' cycle {1})+reload('$H' render $pick)" \
      --preview "cat '$PV'/{1} 2>/dev/null" >/dev/null || true
  done
  while IFS=$'\t' read -r id _ act _; do
    case "$id:$act" in
      skill:*:install|skill:*:update) x=${id#skill:}; SKILLS_PICK+=("${x%:*}") ;;
      skill:*:remove)   x=${id#skill:}; SKILLS_REMOVE+=("${x%:*}") ;;
      plugin:*:install) x=${id#plugin:}; PLUGINS_PICK+=("$x"); MARKETS_PICK+=("${x##*@}") ;;
      plugin:*:remove)  PLUGINS_REMOVE+=("${id#plugin:}") ;;
      market:*:add)     MARKETS_PICK+=("${id#market:}") ;;
      market:*:remove)  MARKETS_REMOVE+=("${id#market:}") ;;
      skill:*|plugin:*|market:*) ;;
      *:install|*:run)  SELECTED+=("$id") ;;
      *:remove)         REMOVE+=("$id") ;;
    esac
  done < "$ST"
  [[ ${#MARKETS_PICK[@]} -gt 0 ]] && mapfile -t MARKETS_PICK < <(printf '%s\n' "${MARKETS_PICK[@]}" | sort -u)
  HUB_CLAUDE=1
  [[ ${#SKILLS_PICK[@]} -gt 0 || ${#SKILLS_REMOVE[@]} -gt 0 ]] && SELECTED+=(claude-skills)
  [[ ${#PLUGINS_PICK[@]} -gt 0 || ${#PLUGINS_REMOVE[@]} -gt 0 || ${#MARKETS_PICK[@]} -gt 0 || ${#MARKETS_REMOVE[@]} -gt 0 ]] && SELECTED+=(claude-plugins)
  return 0
}

case "$MODE" in
  all)      for id in $(comp_ids); do is_config "$id" || SELECTED+=("$id"); done ;;
  only)     for id in $(tr ',' ' ' <<<"$ONLY"); do valid_id "$id"; SELECTED+=("$id"); done ;;
  defaults) for id in $(comp_ids); do default_on "$id" && SELECTED+=("$id"); done ;;
  menu)     if [[ $INTERACTIVE == 1 && $UI == fzf ]]; then hub_flow
            elif [[ $INTERACTIVE == 1 ]]; then menu_flow
            else for id in $(comp_ids); do default_on "$id" && SELECTED+=("$id"); done; fi ;;
esac

# --uninstall: what to remove (only tools that are installed and removable)
for id in ${UNINSTALL//,/ }; do
  valid_id "$id"
  removable "$id" || die "$id can't be removed by this script (base and gh are needed by everything else; config steps aren't removable)"
  if is_installed "$id"; then REMOVE+=("$id"); else warn "$id isn't installed, nothing to remove"; fi
done

# --categories / --skip-categories filter what was selected
in_cats() {
  local c; c="$(comp_cat "$1")"
  [[ -n "${CAT_LIST// }" && "$CAT_LIST" != *" $c "* ]] && return 1
  [[ "$SKIP_CAT_LIST" == *" $c "* ]] && return 1
  return 0
}

# Add dependencies, apply the skips, keep the canonical order
picked() { printf '%s\n' "${SELECTED[@]}" | grep -qx -- "$1"; }
needs()  { picked "$1" && ! picked "$2" && ! "installed_$2" && SELECTED+=("$2") || true; }
needs aider uv
needs openwiki node
needs qmd node
# rclone only when the vault files aren't already in VAULT_DIR (downloaded by hand)
if [[ -n "$VAULT_REMOTE" ]] && ! compgen -G "$VAULT_DIR/*.gpg" >/dev/null; then
  needs vault-secrets rclone; needs vault-envs rclone
fi
[[ -n "$VPN_NAME" && "$VPN_CMD" == *openfortivpn* ]] && needs restore-repos openfortivpn
PLAN=()
for id in $(comp_ids); do
  picked "$id" || continue
  in_cats "$id" || continue
  [[ "$SKIP_LIST" == *" $id "* ]] && continue
  PLAN+=("$id")
done
# gh is required (for the login): add it if missing, whatever the filters say
if ! installed_gh && [[ " ${PLAN[*]} " != *" gh "* ]]; then
  [[ "$SKIP_LIST" == *" gh "* ]] && die "gh is required (gh auth login); don't --skip it"
  PLAN=(gh "${PLAN[@]}")
fi

[[ ${#PLAN[@]} -gt 0 || ${#REMOVE[@]} -gt 0 ]] || { echo "Nothing selected."; exit 0; }
inplan() { [[ " ${PLAN[*]} " == *" $1 "* ]]; }

# ───────────────────────── picks inside steps ──────────────────────────
# pick_parts <what> <flag value> <title> <tag desc>...: menu (if interactive and no flag) or flag → PICKED
pick_parts() {
  local what=$1 arg=$2 title=$3; shift 3
  local tags=() args=()
  while [[ $# -gt 0 ]]; do tags+=("$1"); args+=("$1" "$2" ON); shift 2; done
  if [[ -z "$arg" && $INTERACTIVE == 1 ]]; then ui_multi "$title" "${args[@]}"
  else from_arg "$what" "$arg" "${tags[@]}"; fi
}
count() { grep -cv '^[[:space:]]*$' "$1" 2>/dev/null || echo 0; }

if inplan restore-files; then
  D="$PROFILE_DIR"; parts=()
  [[ -n "$(compgen -G "$D/home/.*" || true)" ]] && parts+=(shell "${SHELL_FILES[*]}")
  [[ -n "$(compgen -G "$D/home/.git*" || true)" ]] && parts+=(git "${GIT_FILES[*]}, allowed_signers")
  [[ -e "$D/ssh/config" ]]  && parts+=(ssh "~/.ssh/config (host aliases, no keys)")
  [[ -d "$D/local-bin" ]]   && parts+=(scripts "your scripts into ~/.local/bin: $(ls "$D/local-bin" | tr '\n' ' ')")
  [[ -d "$D/claude" ]]      && parts+=(claude "~/.claude/CLAUDE.md + settings.json (skills: the claude-skills step)")
  [[ -d "$D/system/systemd-user" ]]    && parts+=(systemd "systemd user units, not enabled: $(ls "$D/system/systemd-user" | tr '\n' ' ')")
  [[ -e "$D/system/dev-kb-config.env" ]] && parts+=(kb "settings of the dev-kb tools into ~/.config/dev-kb/config.env")
  [[ -d "$D/antigravity" ]] && parts+=(antigravity "Antigravity plugins and skills.json into ~/.gemini/config")
  [[ -d "$D/vscode" ]]      && parts+=(vscode "VS Code settings, snippets, extensions")
  [[ -d "$D/gnome" ]]       && parts+=(gnome "GNOME keyboard shortcuts and dock favorites")
  [[ -d "$D/texmf" ]]       && parts+=(texmf "personal LaTeX tree into ~/texmf")
  [[ -d "$D/datagrip" ]]    && parts+=(datagrip "DataGrip data sources (no passwords): ${DATAGRIP_PROJECTS[*]}")
  preview_new
  lst() { local f out=""; for f in "$@"; do [[ -e "$f" ]] && out+="  ${f#"$D"/}"$'\n'; done; printf '%s' "${out:-  (nothing)}"; }
  preview shell    "Copied to ~ (a different existing file is kept as <name>.bak-restore):"$'\n'"$(lst "${SHELL_FILES[@]/#/$D/home/}")"
  preview git      "Copied to ~ and ~/.config/git/:"$'\n'"$(lst "${GIT_FILES[@]/#/$D/home/}" "$D/home/allowed_signers")"
  preview ssh      "Copied to ~/.ssh/config (mode 600). Host aliases only; keys come from the vault."$'\n'"$(lst "$D/ssh/config")"
  preview scripts  "Copied to ~/.local/bin (executable):"$'\n'"$(lst "$D"/local-bin/*)"
  preview claude   "Copied to ~/.claude/ (skills are the claude-skills step):"$'\n'"$(lst "$D/claude/CLAUDE.md" "$D/claude/settings.json")"
  preview systemd  "Copied to ~/.config/systemd/user, then systemctl --user daemon-reload. Nothing is enabled or started:"$'\n'"$(lst "$D"/system/systemd-user/*)"
  preview kb       "Copied to ~/.config/dev-kb/config.env:"$'\n'"$(lst "$D/system/dev-kb-config.env")"
  preview antigravity "Copied into ~/.gemini/config/ (same tree). A plugin with no rules/AGENTS.md gets one linked to ~/.claude/CLAUDE.md:"$'\n'"$(find "$D/antigravity" -type f 2>/dev/null | sort | sed "s#^$D/#  #")"
  preview vscode   "Settings and snippets into ~/.config/Code/User/, then each extension installed:"$'\n'"$(lst "$D/vscode/settings.json")"$'\n'"$(sed 's/^/  /' "$D/vscode/extensions.txt" 2>/dev/null | head -40)"
  preview gnome    "Loaded with dconf (needs a desktop session):"$'\n'"$(lst "$D"/gnome/*)"
  preview texmf    "Copied into ~/texmf, then mktexlsr:"$'\n'"$(find "$D/texmf" -maxdepth 3 -mindepth 3 2>/dev/null | sed "s#^$D/#  #" | head -20)"
  preview datagrip "Data sources (no passwords) into ~/DataGripProjects/<project>/.idea/:"$'\n'"$(lst "$D"/datagrip/*)"
  pick_parts "restore-files part" "$FILES_ARG" "Restore dotfiles: which parts" "${parts[@]}"
  FILES_PICK=("${PICKED[@]}")
fi
if inplan restore-packages; then
  P="$PROFILE_DIR/packages"; parts=()
  [[ -s "$P/apt-manual.txt" ]] && parts+=(apt "$(count "$P/apt-manual.txt") apt packages (one by one, missing repos listed)")
  [[ -s "$P/snap.txt" ]]       && parts+=(snap "$(count "$P/snap.txt") snaps: $(cut -d' ' -f1 "$P/snap.txt" | tr '\n' ' ')")
  [[ -s "$P/uv-tools.txt" ]]   && parts+=(uv "$(count "$P/uv-tools.txt") uv tools: $(tr '\n' ' ' < "$P/uv-tools.txt")")
  [[ -s "$P/npm-global.txt" ]] && parts+=(npm "$(count "$P/npm-global.txt") npm globals: $(tr '\n' ' ' < "$P/npm-global.txt")")
  compgen -G "$P/conda/*.yml" >/dev/null && parts+=(conda "$(ls "$P"/conda/*.yml | wc -l) conda envs: $(ls "$P"/conda/ | sed 's/\.yml$//' | tr '\n' ' ')")
  preview_new
  for x in apt:apt-manual.txt snap:snap.txt uv:uv-tools.txt npm:npm-global.txt; do
    [[ -s "$P/${x#*:}" ]] && preview "${x%%:*}" "Installs what's missing from ${x#*:}:"$'\n\n'"$(sed 's/^/  /' "$P/${x#*:}")"
  done
  compgen -G "$P/conda/*.yml" >/dev/null && preview conda "Creates each env that doesn't exist yet (conda env create -f):"$'\n\n'"$(for e in "$P"/conda/*.yml; do echo "  $(basename "$e" .yml): $(grep -c '^  - ' "$e") packages"; done)"
  pick_parts "restore-packages part" "$PACKAGES_ARG" "Restore packages: which lists" "${parts[@]}"
  PKGS_PICK=("${PICKED[@]}")
fi

if inplan claude-skills && [[ $HUB_CLAUDE == 0 ]]; then
  mapfile -t all < <(find "$CLAUDE_DIR/skills" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)
  if [[ -z "$SKILLS_ARG" && $INTERACTIVE == 1 ]]; then
    args=()
    for x in "${all[@]}"; do
      d="$(skill_desc "$CLAUDE_DIR/skills/$x")"
      [[ -d "$HOME/.claude/skills/$x" ]] && d+=" ${C_DIM}(installed)${C_OFF}"
      [[ $UI == fzf ]] || d="$(strip_ansi <<<"$d")"
      args+=("$x" "$d" ON)
    done
    preview_new
    for x in "${all[@]}"; do preview "$x" "$(head -n 40 "$CLAUDE_DIR/skills/$x/SKILL.md" 2>/dev/null)"$'\n\n'"Copied to ~/.claude/skills/$x"; done
    ui_multi "Claude skills" "${args[@]}"
  else from_arg skill "$SKILLS_ARG" "${all[@]}"; fi
  SKILLS_PICK=("${PICKED[@]}")
fi
if inplan claude-plugins && [[ $HUB_CLAUDE == 0 ]]; then
  mapfile -t all < <(grep -v '^[[:space:]]*$' "$CLAUDE_DIR/plugins.txt")
  mapfile -t mkts < <(cut -f1 "$CLAUDE_DIR/marketplaces.tsv" | grep -v '^[[:space:]]*$')
  if [[ -z "$PLUGINS_ARG" && $INTERACTIVE == 1 ]]; then
    args=()
    for x in "${all[@]}"; do args+=("$x" "plugin (adds its marketplace)" ON); done
    for x in "${mkts[@]}"; do
      args+=("market:$x" "marketplace only: $(awk -F'\t' -v n="$x" '$1==n {print $2}' "$CLAUDE_DIR/marketplaces.tsv")" OFF)
    done
    preview_new
    for x in "${all[@]}"; do
      preview "$x" "Plugin ${x%@*} from marketplace ${x##*@}"$'\n'"($(awk -F'\t' -v n="${x##*@}" '$1==n {print $2}' "$CLAUDE_DIR/marketplaces.tsv"))"$'\n\n'"Runs: claude plugin install $x (user scope). Its marketplace is added first."
    done
    for x in "${mkts[@]}"; do
      preview "market:$x" "Marketplace $x ($(awk -F'\t' -v n="$x" '$1==n {print $2}' "$CLAUDE_DIR/marketplaces.tsv"))"$'\n\n'"Adds it without installing a plugin. Plugins from it in your list:"$'\n'"$(grep "@$x\$" "$CLAUDE_DIR/plugins.txt" | sed 's/^/  /')"
    done
    ui_multi "Claude plugins and marketplaces" "${args[@]}"
  else from_arg plugin "$PLUGINS_ARG" "${all[@]}"; fi
  for x in "${PICKED[@]}"; do
    if [[ $x == market:* ]]; then MARKETS_PICK+=("${x#market:}"); else PLUGINS_PICK+=("$x"); MARKETS_PICK+=("${x##*@}"); fi
  done
  [[ ${#MARKETS_PICK[@]} -gt 0 ]] && mapfile -t MARKETS_PICK < <(printf '%s\n' "${MARKETS_PICK[@]}" | sort -u)
fi

[[ -n "$PREVIEW_ROOT" ]] && { rm -rf "$PREVIEW_ROOT"; PREVIEW_ROOT=""; trap - EXIT; }

# ─────────────────────────────── the plan ──────────────────────────────
NEEDS_SUDO=0
for id in "${PLAN[@]}" "${REMOVE[@]}"; do [[ $(comp_sudo "$id") == 1 ]] && NEEDS_SUDO=1; done

log "Plan"
if [[ -n "$PROFILE_DIR" ]]; then echo "  profile: $PROFILE_DIR"; else echo "  profile: none (tools only)"; fi
for c in $(cat_ids); do
  line=""; for id in $(cat_items "$c"); do inplan "$id" && line+="$id "; done
  [[ -n "$line" ]] && printf '  %-24s %s\n' "$(cat_label "$c")" "$line"
done
[[ ${#PLAN[@]} -gt 0 ]] && echo "  + gh auth login (required; skipped if already signed in)"
if [[ ${#REMOVE[@]} -gt 0 ]]; then
  printf '  \033[1;31m%-24s %s\033[0m\n' "Remove" "${REMOVE[*]}"
  for id in "${REMOVE[@]}"; do printf '    %-12s %s\n' "$id" "$(explain_field "$id" 4)"; done
fi
inplan restore-files    && echo "  dotfiles: ${FILES_PICK[*]:-none}"
inplan restore-packages && echo "  packages: ${PKGS_PICK[*]:-none}"
inplan claude-skills    && echo "  skills (${#SKILLS_PICK[@]}): ${SKILLS_PICK[*]:-none}"
inplan claude-plugins   && echo "  plugins (${#PLUGINS_PICK[@]}): ${PLUGINS_PICK[*]:-none}" && echo "  marketplaces: ${MARKETS_PICK[*]:-none}"
[[ ${#SKILLS_REMOVE[@]} -gt 0 ]]  && printf '  \033[1;31mremove skills:\033[0m %s  (rm -rf ~/.claude/skills/<name>)\n' "${SKILLS_REMOVE[*]}"
[[ ${#PLUGINS_REMOVE[@]} -gt 0 ]] && printf '  \033[1;31mremove plugins:\033[0m %s  (claude plugin uninstall)\n' "${PLUGINS_REMOVE[*]}"
[[ ${#MARKETS_REMOVE[@]} -gt 0 ]] && printf '  \033[1;31mremove marketplaces:\033[0m %s  (claude plugin marketplace remove)\n' "${MARKETS_REMOVE[*]}"
[[ $NEEDS_SUDO == 1 ]] && echo "  (some steps use sudo)"
if [[ $DRY == 1 ]]; then echo "  dry run: nothing changed"; exit 0; fi
if [[ $INTERACTIVE == 1 ]]; then
  read -rp $'\n'"Go ahead? [Y/n] " a || die "Cancelled."
  [[ -z "$a" || "$a" == [yY]* ]] || die "Cancelled."
  # removals get their own, default-no question
  gone=("${REMOVE[@]}" "${SKILLS_REMOVE[@]/#/skill:}" "${PLUGINS_REMOVE[@]/#/plugin:}" "${MARKETS_REMOVE[@]/#/marketplace:}")
  if [[ ${#gone[@]} -gt 0 ]]; then
    read -rp "Remove ${gone[*]}? This deletes them as listed above. [y/N] " a || die "Cancelled."
    if [[ "$a" != [yY]* ]]; then
      warn "keeping them: nothing will be removed"
      REMOVE=(); SKILLS_REMOVE=(); PLUGINS_REMOVE=(); MARKETS_REMOVE=()
    fi
    [[ ${#PLAN[@]} -gt 0 || ${#REMOVE[@]} -gt 0 ]] || { echo "Nothing left to do."; exit 0; }
  fi
fi

# ───────────────────────────── pre-flight ──────────────────────────────
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/dev-setup"

ARCH="$(dpkg --print-architecture)"   # amd64 / arm64
UNAME_ARCH="$(uname -m)"              # x86_64 / aarch64
. /etc/os-release
UBUNTU_CODENAME="${UBUNTU_CODENAME:-${VERSION_CODENAME:-noble}}"

[[ $NEEDS_SUDO == 1 ]] && ensure_sudo

APT_UPDATED=0
apt_update() { [[ $APT_UPDATED == 1 ]] || { sudo apt-get update -qq; APT_UPDATED=1; }; }

# repo_codename <url with CODENAME>: this Ubuntu's codename if the vendor repo has it, else noble
# (vendors lag behind new Ubuntu releases)
repo_codename() {
  if curl -fsI "${1//CODENAME/$UBUNTU_CODENAME}" >/dev/null 2>&1; then echo "$UBUNTU_CODENAME"
  else echo "  (no '$UBUNTU_CODENAME' in that repo yet, using noble)" >&2; echo noble; fi
}

# install_deb <url>: download a .deb and install it with apt (pulls its dependencies)
install_deb() {
  local tmp; tmp="$(mktemp -d)"
  curl -fsSL "$1" -o "$tmp/pkg.deb"
  chmod 755 "$tmp"; chmod 644 "$tmp/pkg.deb"   # apt's _apt user must read it
  sudo apt-get install -y -qq "$tmp/pkg.deb"
  rm -rf "$tmp"
}

# load_nvm: make node/npm usable in this script (nvm.sh isn't written for `set -u`)
load_nvm() { export NVM_DIR="$HOME/.nvm"; set +u; . "$NVM_DIR/nvm.sh"; set -u; }

# ─────────────────────────────── installers ────────────────────────────
do_base() {
  if installed_base; then skip base; return; fi
  log "Installing base apt packages"
  apt_update
  sudo apt-get install -y -qq "${BASE_PKGS[@]}"
}

do_rclone() {
  if has rclone; then skip rclone; return; fi
  log "Installing rclone"; apt_update; sudo apt-get install -y -qq rclone
}

do_openfortivpn() {
  if has openfortivpn; then skip openfortivpn; return; fi
  log "Installing openfortivpn"; apt_update; sudo apt-get install -y -qq openfortivpn
}

do_tailscale() {
  if has tailscale; then skip tailscale; return; fi
  log "Installing Tailscale (official repo)"
  local c; c="$(repo_codename https://pkgs.tailscale.com/stable/ubuntu/CODENAME.noarmor.gpg)"
  sudo install -m 0755 -d /usr/share/keyrings
  curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/$c.noarmor.gpg" \
    | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
  curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/$c.tailscale-keyring.list" \
    | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
  sudo apt-get update -qq
  sudo apt-get install -y -qq tailscale
  echo "  sign in later with: sudo tailscale up   (or the 'tailscale-login' step)"
}

do_glab() {
  if has glab; then skip glab; return; fi
  local url rel="permalink/latest"
  [[ "$GLAB_VERSION" == latest ]] || rel="v$GLAB_VERSION"
  log "Installing GitLab CLI (glab $GLAB_VERSION, .deb from gitlab.com)"
  url="$(curl -fsSL "https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases/$rel" \
    | jq -r --arg a "linux_${ARCH}.deb" '.assets.links[] | select(.name | endswith($a)) | .url' | head -n1)"
  [[ -n "$url" ]] || die "no glab .deb for $ARCH in release $GLAB_VERSION"
  install_deb "$url"
}

do_warp() {
  if pkgs_ok warp-terminal; then skip warp; return; fi
  log "Installing Warp terminal (Warp repo)"
  sudo install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://releases.warp.dev/linux/keys/warp.asc \
    | sudo gpg --yes --dearmor -o /etc/apt/keyrings/warpdotdev.gpg
  sudo chmod 644 /etc/apt/keyrings/warpdotdev.gpg
  echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/warpdotdev.gpg] https://releases.warp.dev/linux/deb stable main" \
    | sudo tee /etc/apt/sources.list.d/warpdotdev.list >/dev/null
  sudo apt-get update -qq
  sudo apt-get install -y -qq warp-terminal
}

do_dbx() {
  if pkgs_ok dbx; then skip dbx; return; fi
  local url rel="latest"
  [[ "$DBX_VERSION" == latest ]] || rel="tags/v$DBX_VERSION"
  log "Installing DBX $DBX_VERSION (.deb from github.com/t8y2/dbx)"
  # the stable asset is DBX_<ver>_<arch>.deb; skip the -beta builds
  url="$(curl -fsSL "https://api.github.com/repos/t8y2/dbx/releases/$rel" \
    | jq -r --arg a "_${ARCH}.deb" '.assets[] | select((.name | endswith($a)) and (.name | test("beta") | not)) | .browser_download_url' | head -n1)"
  [[ -n "$url" ]] || die "no DBX .deb for $ARCH in release $DBX_VERSION"
  install_deb "$url"
}

# Obsidian — official .deb from GitHub releases (registers obsidian:// URIs natively)
do_obsidian() {
  if pkgs_ok obsidian; then skip obsidian; return; fi
  local url rel="latest"
  [[ "$OBSIDIAN_VERSION" == latest ]] || rel="tags/v$OBSIDIAN_VERSION"
  log "Installing Obsidian $OBSIDIAN_VERSION (.deb from github.com/obsidianmd/obsidian-releases)"
  url="$(curl -fsSL "https://api.github.com/repos/obsidianmd/obsidian-releases/releases/$rel" \
    | jq -r --arg a "_${ARCH}.deb" '.assets[] | select(.name | endswith($a)) | .browser_download_url' | head -n1)"
  [[ -n "$url" ]] || die "no Obsidian .deb for $ARCH in release $OBSIDIAN_VERSION"
  install_deb "$url"
}

# NotchNux — GNOME Shell extension. NOTCHNUX_REPO (default upstream) is cloned into NOTCHNUX_DIR;
# when it is a fork, NOTCHNUX_UPSTREAM becomes "origin" and the fork the remote "fork".
do_notchnux() {
  has gnome-shell || { warn "no GNOME Shell on this machine: NotchNux skipped"; return 0; }
  log "Installing NotchNux"
  apt_update
  sudo apt-get install -y -qq gnome-shell-extensions gstreamer1.0-plugins-good gstreamer1.0-plugins-bad
  if [[ -d "$NOTCHNUX_DIR/.git" ]]; then
    ok "using the existing clone in $NOTCHNUX_DIR"
  else
    local args=(-q); [[ -n "$NOTCHNUX_BRANCH" ]] && args+=(-b "$NOTCHNUX_BRANCH")
    if [[ -n "$NOTCHNUX_UPSTREAM" ]]; then
      git clone "${args[@]}" -o fork "$NOTCHNUX_REPO" "$NOTCHNUX_DIR"
      git -C "$NOTCHNUX_DIR" remote add origin "$NOTCHNUX_UPSTREAM"
    else
      git clone "${args[@]}" "$NOTCHNUX_REPO" "$NOTCHNUX_DIR"
    fi
  fi
  (cd "$NOTCHNUX_DIR" && ./install.sh)
  echo "  log out and back in to load it. Optional one-time setups (VPN from the notch, fan control):"
  echo "    sudo sh ~/.local/share/gnome-shell/extensions/$NOTCHNUX_UUID/src/tools/vpn-setup.sh"
}

do_swap() {
  local pri=""
  [[ -f /etc/systemd/zram-generator.conf ]] && pri=10
  log "Swap: /swap.img → $SWAP_SIZE${SWAPPINESS:+, swappiness $SWAPPINESS}${pri:+, priority $pri}"
  sudo "$SCRIPT_DIR/scripts/resize-swap.sh" "$SWAP_SIZE" "${SWAPPINESS:-}" "$pri"
}

do_zram() {
  if installed_zram && [[ -f /etc/sysctl.d/99-zram-vm.conf ]]; then skip zram; return; fi
  log "Installing zram ($ZRAM_SIZE, $ZRAM_ALGO, swappiness $ZRAM_SWAPPINESS)"
  apt_update
  sudo apt-get install -y -qq systemd-zram-generator
  sudo tee /etc/systemd/zram-generator.conf >/dev/null <<EOF
[zram0]
zram-size = ${ZRAM_SIZE}
compression-algorithm = ${ZRAM_ALGO}
swap-priority = 100
EOF
  sudo tee /etc/sysctl.d/99-zram-vm.conf >/dev/null <<EOF
vm.swappiness = ${ZRAM_SWAPPINESS}
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
vm.page-cluster = 0
EOF
  if [[ -f /etc/fstab ]] && awk '$1 == "/swap.img" && $4 == "sw" {found=1} END {exit !found}' /etc/fstab; then
    awk '$1 == "/swap.img" && $4 == "sw" {$4 = "sw,pri=10"} {print}' /etc/fstab \
      | sudo tee /etc/fstab.tmp >/dev/null
    sudo chmod 644 /etc/fstab.tmp
    sudo mv /etc/fstab.tmp /etc/fstab
    log "updated /swap.img in /etc/fstab to sw,pri=10 so zram (100) takes priority"
  fi
  sudo sysctl -q -p /etc/sysctl.d/99-zram-vm.conf || true
  if [[ -d /run/systemd/system ]]; then
    sudo systemctl daemon-reload
    sudo systemctl start /dev/zram0
  fi
}

do_earlyoom() {
  if installed_earlyoom; then skip earlyoom; return; fi
  log "Installing earlyoom"
  apt_update
  sudo apt-get install -y -qq earlyoom
  if [[ -d /run/systemd/system ]]; then
    sudo systemctl enable --now earlyoom
  fi
}

# apt_tool <id>: install the Ubuntu package behind a CLI tool
apt_tool() {
  if pkgs_ok "${APT_PKG[$1]}"; then skip "$1"; return; fi
  log "Installing $1 (apt ${APT_PKG[$1]})"; apt_update; sudo apt-get install -y -qq "${APT_PKG[$1]}"
}
do_ripgrep() { apt_tool ripgrep; }
do_fzf()     { apt_tool fzf; }
do_tmux()    { apt_tool tmux; }
do_zoxide()  { apt_tool zoxide; }
do_tree()    { apt_tool tree; }
do_htop()    { apt_tool htop; }
# Ubuntu ships fd as `fdfind` and bat as `batcat`: add the usual names
do_fd()  { apt_tool fd;  [[ -e "$HOME/.local/bin/fd"  ]] || ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"; }
do_bat() { apt_tool bat; [[ -e "$HOME/.local/bin/bat" ]] || ln -sf "$(command -v batcat)" "$HOME/.local/bin/bat"; }

# eza — upstream apt repo (not in Ubuntu main)
do_eza() {
  if has eza; then skip eza; return; fi
  log "Installing eza"
  sudo install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://raw.githubusercontent.com/eza-community/eza/main/deb.asc \
    | sudo gpg --yes --dearmor -o /etc/apt/keyrings/gierens.gpg
  echo "deb [signed-by=/etc/apt/keyrings/gierens.gpg] http://deb.gierens.de stable main" \
    | sudo tee /etc/apt/sources.list.d/gierens.list >/dev/null
  sudo chmod 644 /etc/apt/keyrings/gierens.gpg /etc/apt/sources.list.d/gierens.list
  sudo apt-get update -qq
  sudo apt-get install -y -qq eza
}

# yq — single binary (YQ_VERSION)
do_yq() {
  if has yq; then skip yq; return; fi
  log "Installing yq $YQ_VERSION"
  local yq_url="https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${ARCH}"
  [[ "$YQ_VERSION" == latest ]] || yq_url="https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_linux_${ARCH}"
  curl -fsSL "$yq_url" -o "$HOME/.local/bin/yq"
  chmod +x "$HOME/.local/bin/yq"
}

# lazygit — release binary from GitHub (LAZYGIT_VERSION)
do_lazygit() {
  if has lazygit; then skip lazygit; return; fi
  local LG_VERSION LG_ARCH tmp
  LG_VERSION="$(pinned LAZYGIT_VERSION gh_latest jesseduffield/lazygit)"
  log "Installing lazygit $LG_VERSION"
  LG_ARCH="$UNAME_ARCH"; [[ "$LG_ARCH" == "aarch64" ]] && LG_ARCH="arm64"
  tmp="$(mktemp -d)"
  curl -fsSL "https://github.com/jesseduffield/lazygit/releases/download/v${LG_VERSION}/lazygit_${LG_VERSION}_Linux_${LG_ARCH}.tar.gz" \
    | tar -xz -C "$tmp" lazygit
  install -m 0755 "$tmp/lazygit" "$HOME/.local/bin/lazygit"
  rm -rf "$tmp"
}

do_go() {
  if [[ ! -x "$HOME/.local/go/bin/go" ]]; then
    local v; v="$(pinned GO_VERSION sh -c "curl -fsSL 'https://go.dev/VERSION?m=text' | head -n1 | sed 's/^go//'")"
    log "Installing Go $v"
    curl -fsSL "https://go.dev/dl/go${v}.linux-${ARCH}.tar.gz" \
      | tar -xz -C "$HOME/.local"
    mkdir -p "$HOME/go/bin"
  else
    skip "go"
  fi
}

do_node() {
  if [[ ! -d "$HOME/.nvm" ]]; then
    log "Installing nvm"
    # PROFILE=/dev/null tells nvm's installer not to modify any shell rc.
    # Our managed bashrc block (below) is the single source of truth for nvm sourcing.
    # NOTE: must export inside a subshell so `bash` (the piped reader) sees it,
    # not just `curl`. An inline `PROFILE=… curl … | bash` would only apply to curl.
    (
      export PROFILE=/dev/null
      curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/v$(pinned NVM_VERSION gh_latest nvm-sh/nvm)/install.sh" | bash
    )
  fi
  load_nvm
  set +u   # nvm functions trip on `set -u` too
  local v="$NODE_VERSION"; [[ "$v" == lts || "$v" == latest ]] && v="lts/*"
  if nvm ls "$v" >/dev/null 2>&1; then
    skip "Node $v"
  else
    log "Installing Node $v"
    nvm install "$v"
    nvm alias default "$v"
  fi
  set -u
}

do_conda() {
  if [[ ! -d "$HOME/miniconda3" ]]; then
    log "Installing Miniconda"
    # Installer requires $0 to end in .sh (line 13 of the installer itself),
    # so we must download to a .sh-suffixed path.
    local tmp
    tmp="$(mktemp --suffix=.sh)"
    local v="$MINICONDA_VERSION"
    log "  Miniconda3-${v}"
    curl -fsSL "https://repo.anaconda.com/miniconda/Miniconda3-${v}-Linux-${UNAME_ARCH}.sh" -o "$tmp"
    bash "$tmp" -b -p "$HOME/miniconda3"
    rm -f "$tmp"
    "$HOME/miniconda3/bin/conda" init bash >/dev/null
    "$HOME/miniconda3/bin/conda" config --set auto_activate_base false
  else
    skip "miniconda3"
  fi
}

do_uv() {
  if ! has uv; then
    log "Installing uv $UV_VERSION (Astral)"
    if [[ "$UV_VERSION" == latest ]]; then curl -fsSL https://astral.sh/uv/install.sh | sh
    else curl -fsSL "https://astral.sh/uv/$UV_VERSION/install.sh" | sh; fi
  else
    skip "uv"
  fi
}

do_gh() {
  if ! has gh; then
    log "Installing GitHub CLI"
    sudo install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      | sudo dd of=/etc/apt/keyrings/githubcli-archive-keyring.gpg status=none
    sudo chmod 644 /etc/apt/keyrings/githubcli-archive-keyring.gpg
    echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
    sudo apt-get update -qq
    sudo apt-get install -y -qq gh
  else
    skip "gh"
  fi
}

do_astro() {
  if ! has astro; then
    log "Installing Astronomer CLI"
    local ASTRO_VER tmp
    ASTRO_VER="$(pinned ASTRO_VERSION gh_latest astronomer/astro-cli)"
    tmp="$(mktemp -d)"
    curl -fsSL "https://github.com/astronomer/astro-cli/releases/download/v${ASTRO_VER}/astro_${ASTRO_VER}_linux_${ARCH}.tar.gz" \
      | tar -xz -C "$tmp" astro
    install -m 0755 "$tmp/astro" "$HOME/.local/bin/astro"
    rm -rf "$tmp"
  else
    skip "astro"
  fi
}

NEED_RELOGIN=0
do_docker() {
  if ! has docker; then
    log "Installing Docker (official repo)"
    sudo install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
      | sudo gpg --yes --dearmor -o /etc/apt/keyrings/docker.gpg
    sudo chmod a+r /etc/apt/keyrings/docker.gpg

    # Docker may not have the current Ubuntu codename yet — fall back to noble.
    local DOCKER_CODENAME
    DOCKER_CODENAME="$(repo_codename https://download.docker.com/linux/ubuntu/dists/CODENAME/Release)"

    echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $DOCKER_CODENAME stable" \
      | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
    sudo apt-get update -qq
    sudo apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  else
    skip "docker"
  fi

  if ! id -nG "$USER" | grep -qw docker; then
    log "Adding $USER to docker group"
    sudo groupadd -f docker
    sudo usermod -aG docker "$USER"
    NEED_RELOGIN=1
  fi
}

# Microsoft's apt repo (the dotfiles restore installs the extensions with `code`)
do_vscode() {
  if ! has code; then
    log "Installing VS Code (Microsoft repo)"
    sudo install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
      | sudo gpg --yes --dearmor -o /etc/apt/keyrings/packages.microsoft.gpg
    sudo chmod 644 /etc/apt/keyrings/packages.microsoft.gpg
    echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/packages.microsoft.gpg] https://packages.microsoft.com/repos/code stable main" \
      | sudo tee /etc/apt/sources.list.d/vscode.list >/dev/null
    sudo apt-get update -qq
    sudo apt-get install -y -qq code
  else
    skip "code"
  fi
}

# Claude Code — native installer (self-updating binary under ~/.local/share/claude, link in ~/.local/bin)
do_claude() {
  if ! has claude; then log "Installing Claude Code ($CLAUDE_VERSION)"; curl -fsSL https://claude.ai/install.sh | bash -s "$CLAUDE_VERSION"
  else skip "claude"; fi
}

# opencode — official installer (installs to ~/.opencode/bin).
# --no-modify-path: don't touch shell rc files; our managed block handles PATH.
do_opencode() {
  if ! installed_opencode; then
    log "Installing opencode"
    local args=(--no-modify-path); [[ "$OPENCODE_VERSION" == latest ]] || args+=(--version "$OPENCODE_VERSION")
    curl -fsSL https://opencode.ai/install | bash -s -- "${args[@]}"
  else
    skip "opencode"
  fi
}

# Aider — installed in an isolated venv via uv tool.
# Pin to Python 3.12: numpy/pandas/etc. have no wheels for 3.14 (Ubuntu 26.04's
# default), so without the pin uv would try to compile numpy from source and fail.
# uv auto-downloads CPython 3.12 if it's not already installed.
do_aider() {
  if ! has aider; then
    log "Installing Aider"
    local pkg=aider-chat; [[ "$AIDER_VERSION" == latest ]] || pkg="aider-chat==$AIDER_VERSION"
    "$HOME/.local/bin/uv" tool install --python 3.12 "$pkg"
  else
    skip "aider"
  fi
}

# OpenWiki — npm global, then its Claude Code integration (MCP server + skill)
do_openwiki() {
  load_nvm
  local pkg=openwiki; [[ "$OPENWIKI_VERSION" == latest ]] || pkg="openwiki@$OPENWIKI_VERSION"
  if ! has openwiki; then log "Installing OpenWiki $OPENWIKI_VERSION"; npm install -g "$pkg"
  else skip "openwiki"; fi
  if has claude; then openwiki integrations install claude
  else warn "Claude Code missing: later run  openwiki integrations install claude"; fi
}

# Antigravity CLI (agy) — official user-local installer
do_agy() {
  if installed_agy; then skip "agy"; return; fi
  log "Installing Antigravity CLI (agy)"
  curl -fsSL https://antigravity.google/cli/install.sh | bash
  warn "Run 'agy login' to authenticate Antigravity CLI"
}

# QMD (@tobilu/qmd) — local hybrid Markdown search + MCP server (with Node 26 allow-scripts)
do_qmd() {
  load_nvm
  local pkg=@tobilu/qmd; [[ "$QMD_VERSION" == latest ]] || pkg="@tobilu/qmd@$QMD_VERSION"
  if installed_qmd; then skip "qmd"; return; fi
  log "Installing QMD $QMD_VERSION"
  if npm install --help 2>/dev/null | grep -q "allow-scripts"; then
    npm install -g --allow-scripts=node-llama-cpp,tree-sitter-go,tree-sitter-python,tree-sitter-rust,tree-sitter-typescript,tree-sitter-javascript "$pkg"
  else
    npm install -g "$pkg"
  fi
}

# ──────────────────────────── uninstallers ─────────────────────────────
# un_<id> removes what do_<id> installed (the "Undo" in lib/explain.sh). A component with no un_
# function can't be removed from the menus (base and gh: everything else needs them).
# Data you made is left alone: Docker images, ~/go, conda envs' projects, the NotchNux clone.
apt_remove() { log "Removing $*"; sudo apt-get remove -y -qq "$@"; }
rm_list()    { sudo rm -f "/etc/apt/sources.list.d/$1.list" "/etc/apt/keyrings/$2"; }

un_zram() {
  if [[ -d /run/systemd/system ]]; then
    sudo systemctl stop /dev/zram0 2>/dev/null || true
  fi
  sudo rm -f /etc/systemd/zram-generator.conf /etc/sysctl.d/99-zram-vm.conf
  apt_remove systemd-zram-generator
  if [[ -d /run/systemd/system ]]; then
    sudo systemctl daemon-reload
  fi
}
un_earlyoom() {
  if [[ -d /run/systemd/system ]]; then
    sudo systemctl disable --now earlyoom 2>/dev/null || true
  fi
  apt_remove earlyoom
}
un_ripgrep() { apt_remove ripgrep; }
un_fzf()     { apt_remove fzf; }
un_tmux()    { apt_remove tmux; }
un_zoxide()  { apt_remove zoxide; }
un_tree()    { apt_remove tree; }
un_htop()    { apt_remove htop; }
un_fd()      { apt_remove fd-find; rm -f "$HOME/.local/bin/fd"; }
un_bat()     { apt_remove bat; rm -f "$HOME/.local/bin/bat"; }
un_eza()     { apt_remove eza; rm_list gierens gierens.gpg; }
un_yq()      { log "Removing yq"; rm -f "$HOME/.local/bin/yq"; }
un_lazygit() { log "Removing lazygit"; rm -f "$HOME/.local/bin/lazygit"; }
un_rclone()  { apt_remove rclone; }
un_openfortivpn() { apt_remove openfortivpn; }
un_tailscale() { sudo tailscale logout >/dev/null 2>&1 || true; apt_remove tailscale; sudo rm -f /etc/apt/sources.list.d/tailscale.list; }
un_glab()    { apt_remove glab; }
un_dbx()     { apt_remove dbx; }
un_obsidian() { apt_remove obsidian; }
un_warp()    { apt_remove warp-terminal; rm_list warpdotdev warpdotdev.gpg; }
un_vscode()  { apt_remove code; rm_list vscode packages.microsoft.gpg; }
un_docker()  {
  apt_remove docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  rm_list docker docker.gpg
  sudo gpasswd -d "$USER" docker >/dev/null 2>&1 || true
  echo "  images and volumes stay in /var/lib/docker (sudo rm -rf it to free the space)"
}
un_go()      { log "Removing Go"; rm -rf "$HOME/.local/go"; echo "  ~/go (your go install binaries and module cache) is left in place"; }
un_node()    { log "Removing nvm, every Node version and their global npm packages"; rm -rf "$HOME/.nvm"; }
un_conda()   {
  log "Removing Miniconda and its environments"
  [[ -x "$HOME/miniconda3/bin/conda" ]] && "$HOME/miniconda3/bin/conda" init --reverse bash >/dev/null 2>&1 || true
  rm -rf "$HOME/miniconda3"
}
un_uv()      { log "Removing uv"; rm -f "$HOME/.local/bin/uv" "$HOME/.local/bin/uvx"; rm -rf "$HOME/.cache/uv"; echo "  tools installed with uv (in ~/.local/share/uv) keep working"; }
un_astro()   { log "Removing Astronomer CLI"; rm -f "$HOME/.local/bin/astro"; }
un_notchnux() {
  log "Removing NotchNux"
  has gnome-extensions && gnome-extensions uninstall "$NOTCHNUX_UUID" 2>/dev/null || rm -rf "$HOME/.local/share/gnome-shell/extensions/$NOTCHNUX_UUID"
  echo "  the clone in $NOTCHNUX_DIR is left in place"
}
un_claude()  { log "Removing Claude Code"; rm -f "$HOME/.local/bin/claude"; rm -rf "$HOME/.local/share/claude"; }
un_opencode() { log "Removing opencode"; rm -rf "$HOME/.opencode"; }
un_aider()   { log "Removing Aider"; "$HOME/.local/bin/uv" tool uninstall aider-chat 2>/dev/null || uv tool uninstall aider-chat; }
un_openwiki() { log "Removing OpenWiki"; load_nvm; npm uninstall -g openwiki; }
un_agy()      { log "Removing Antigravity CLI"; rm -f "$HOME/.local/bin/agy"; }
un_qmd()      { log "Removing QMD"; load_nvm; npm uninstall -g @tobilu/qmd; }

# ─────────────────────────── config steps ──────────────────────────────
# skills come from the claude-skills step, so you can pick them
do_restore-files() {
  log "Restoring dotfiles: ${FILES_PICK[*]:-none}"
  [[ ${#FILES_PICK[@]} -gt 0 ]] || return 0
  RESTORE_SKILLS=0 RESTORE_PARTS="${FILES_PICK[*]}" DEV_SETUP_PROFILE="$PROFILE_DIR" "$SCRIPT_DIR/lib/restore.sh" files
  # a restored ~/.gitconfig drops gh's credential helper: put it back
  gh auth status >/dev/null 2>&1 && gh auth setup-git >/dev/null 2>&1 || true
}
do_restore-packages() {
  log "Restoring packages: ${PKGS_PICK[*]:-none}"
  [[ ${#PKGS_PICK[@]} -gt 0 ]] || return 0
  [[ -s "$HOME/.nvm/nvm.sh" ]] && load_nvm   # npm globals need node on PATH
  RESTORE_PARTS="${PKGS_PICK[*]}" DEV_SETUP_PROFILE="$PROFILE_DIR" "$SCRIPT_DIR/lib/restore.sh" packages
}
do_restore-system()   { log "Restoring /etc/hosts"; DEV_SETUP_PROFILE="$PROFILE_DIR" "$SCRIPT_DIR/lib/restore.sh" system; }

# vault_file <glob>: newest local vault file matching glob, downloading it from Drive if missing
vault_file() {
  local pat=$1 f name
  mkdir -p "$VAULT_DIR"; chmod 700 "$VAULT_DIR"
  f="$(compgen -G "$VAULT_DIR/$pat" | sort | tail -n1 || true)"
  if [[ -z "$f" ]]; then
    [[ -n "$VAULT_REMOTE" ]] || die "no $pat in $VAULT_DIR and no VAULT_REMOTE in profile.conf"
    has rclone || die "rclone missing and no $pat in $VAULT_DIR (download it from $VAULT_REMOTE by hand)"
    local remote="${VAULT_REMOTE%%:*}"
    if ! rclone listremotes 2>/dev/null | grep -qx "$remote:"; then
      log "Connecting rclone remote '$remote' ($VAULT_RCLONE_TYPE; a browser window may open)"
      if [[ $VAULT_RCLONE_TYPE == drive ]]; then rclone config create "$remote" drive scope=drive >/dev/null
      else rclone config create "$remote" "$VAULT_RCLONE_TYPE" >/dev/null; fi
    fi
    name="$(rclone lsf "$VAULT_REMOTE" --include "$pat" | sort | tail -n1)"
    [[ -n "$name" ]] || die "no $pat in $VAULT_REMOTE"
    echo "  downloading $name" >&2
    rclone copyto "$VAULT_REMOTE/$name" "$VAULT_DIR/$name"
    f="$VAULT_DIR/$name"
  fi
  echo "$f"
}

do_vault-secrets() {
  log "Restoring secrets from the vault (gpg asks the vault password)"
  export GPG_TTY; GPG_TTY="$(tty || true)"
  local f
  f="$(vault_file "$VAULT_SECRETS_PREFIX-*.tar.gz.gpg")"
  gpg --quiet -d "$f" | tar -xzf - -C "$HOME"
  ok "$(basename "$f") → ~ (${VAULT_SECRETS_PATHS[*]})"
  chmod 700 "$HOME/.ssh" 2>/dev/null || true
  [[ -n "$VPN_NAME" ]] || return 0
  f="$(vault_file "$VAULT_VPN_FILE")"
  sudo install -m 0755 -d "$(dirname "$VPN_CONFIG")"
  gpg --quiet -d "$f" | sudo tee "$VPN_CONFIG" >/dev/null
  sudo chmod 600 "$VPN_CONFIG"
  ok "$VPN_NAME login → $VPN_CONFIG"
}

# gh auth login: required, so a failure stops the run
gh_login() {
  if gh auth status >/dev/null 2>&1; then skip "gh login"
  else
    tty_ok || die "gh auth login is required: run it in a terminal, then re-run this script"
    log "GitHub login (required)"
    gh auth login || die "gh auth login failed (required)"
  fi
  gh auth setup-git >/dev/null 2>&1 || true   # git over https uses gh's token (private clones)
}

do_glab-login() {
  has glab || die "glab missing (pick the 'glab' component)"
  if glab auth status >/dev/null 2>&1; then skip "glab login"; return 0; fi
  tty_ok || { warn "no terminal: run  glab auth login  yourself"; return 0; }
  if [[ -n "$GITLAB_HOST" ]]; then log "GitLab login ($GITLAB_HOST)"; glab auth login --hostname "$GITLAB_HOST"
  else log "GitLab login"; glab auth login; fi
}

do_tailscale-login() {
  has tailscale || die "tailscale missing (pick the 'tailscale' component)"
  if tailscale status >/dev/null 2>&1; then skip "tailscale login"; return 0; fi
  log "Tailscale login (opens a URL to sign in)"
  sudo tailscale up
}

do_claude-skills() {
  log "Claude Code skills: ${#SKILLS_PICK[@]} to install or update, ${#SKILLS_REMOVE[@]} to remove"
  local x
  for x in "${SKILLS_REMOVE[@]}"; do rm -rf "$HOME/.claude/skills/$x"; ok "removed $x"; done
  for x in "${SKILLS_PICK[@]}"; do
    mkdir -p "$HOME/.claude/skills/$x"
    cp -r "$CLAUDE_DIR/skills/$x/." "$HOME/.claude/skills/$x/"
    ok "$x"
  done
}

do_claude-plugins() {
  log "Claude Code marketplaces and plugins"
  has claude || die "Claude Code missing (pick the 'claude' component)"
  local name src p have
  have="$(claude plugin marketplace list 2>/dev/null || true)"
  for name in "${MARKETS_PICK[@]}"; do
    src="$(awk -F'\t' -v n="$name" '$1==n {print $2}' "$CLAUDE_DIR/marketplaces.tsv")"
    [[ -n "$src" ]] || { warn "marketplace $name is not in marketplaces.tsv"; continue; }
    if grep -qw -- "$name" <<<"$have"; then skip "marketplace $name"
    else claude plugin marketplace add "$src" || warn "marketplace $src failed"; fi
  done
  for p in "${PLUGINS_PICK[@]}"; do
    claude plugin install "$p" || warn "plugin $p failed (retry inside claude: /plugin install $p)"
  done
  for p in "${PLUGINS_REMOVE[@]}"; do
    claude plugin uninstall "$p" || warn "plugin $p: uninstall failed (inside claude: /plugin uninstall $p)"
  done
  for name in "${MARKETS_REMOVE[@]}"; do
    claude plugin marketplace remove "$name" || warn "marketplace $name: remove failed"
  done
}

vpn_up() { [[ "$(ip -o link show 2>/dev/null)" == *": ppp"* ]]; }
do_restore-repos() {
  log "Cloning repos"
  if [[ -n "$VPN_NAME" ]] && ! vpn_up && tty_ok; then
    echo "  Some repos need the $VPN_NAME. In another terminal run:"
    echo "      $VPN_CMD"
    local a
    while ! vpn_up; do
      read -rp "  Press Enter once it says 'Tunnel is up' (s = clone without VPN) " a || break
      [[ "$a" == s ]] && break
    done
  fi
  [[ -z "$VPN_NAME" ]] || vpn_up || warn "$VPN_NAME is down: repos behind it will fail (re-run --only restore-repos later)"
  gh auth status >/dev/null 2>&1 || warn "gh is not logged in (gh auth login); private GitHub clones may fail"
  DEV_SETUP_PROFILE="$PROFILE_DIR" "$SCRIPT_DIR/lib/restore.sh" repos
}

do_vault-envs() {
  log "Restoring project .env files from the vault"
  export GPG_TTY; GPG_TTY="$(tty || true)"
  local f
  f="$(vault_file "$VAULT_ENVS_PREFIX-*.tar.gz.gpg")"
  gpg --quiet -d "$f" | tar -xzf - -C "$HOME"
  ok "$(basename "$f") → each project's .env"
}

do_vault-cleanup() {
  log "Deleting the downloaded vault files"
  [[ -d "$VAULT_DIR" ]] || { skip "nothing in $VAULT_DIR"; return 0; }
  rm -f "$VAULT_DIR/$VAULT_SECRETS_PREFIX"-*.tar.gz.gpg "$VAULT_DIR/$VAULT_ENVS_PREFIX"-*.tar.gz.gpg "$VAULT_DIR/$VAULT_VPN_FILE"
  rmdir "$VAULT_DIR" 2>/dev/null && ok "removed $VAULT_DIR" || warn "$VAULT_DIR has other files, left in place"
}

# ──────────────────────────── PATH / bashrc ────────────────────────────
# Always runs (no sudo, cheap): keeps the managed block in ~/.bashrc.
shell_block() {
  local RC="$HOME/.bashrc" BLOCK_START="# >>> dev-setup >>>"
  touch "$RC"

  # Strip installer-added lines that exist OUTSIDE our managed block:
  #   - nvm: 3 lines with a distinctive `# This loads nvm` comment + the export NVM_DIR
  #   - opencode: `export PATH=…/.opencode/bin:$PATH` written by its installer
  # Fresh installs suppress these via PROFILE=/dev/null and --no-modify-path; this
  # cleanup handles bashrcs that were written before those flags were in place.
  # The awk pass-through preserves our managed-block contents intact.
  if grep -qE '# This loads nvm|\.opencode/bin' "$RC"; then
    log "Consolidating bashrc (removing installer-added lines outside managed block)"
    awk '
      /^# >>> dev-setup >>>$/                { in_block=1 }
      /^# <<< dev-setup <<<$/                { in_block=0; print; next }
      in_block                               { print; next }
      /# This loads nvm/                     { next }
      /^export NVM_DIR=/                     { next }
      /^export PATH=.*\.opencode\/bin/       { next }
                                             { print }
    ' "$RC" > "$RC.tmp" && mv "$RC.tmp" "$RC"
  fi

  if ! grep -qF "$BLOCK_START" "$RC"; then
    log "Adding PATH block to ~/.bashrc"
    cat >>"$RC" <<'EOF'

# >>> dev-setup >>>
export PATH="$HOME/.local/bin:$HOME/.local/go/bin:$HOME/go/bin:$HOME/.opencode/bin:$PATH"

# nvm
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"

# zoxide (smart cd)
command -v zoxide >/dev/null && eval "$(zoxide init bash)"

# fzf keybindings (Ctrl-R history, Ctrl-T files)
[ -f /usr/share/doc/fzf/examples/key-bindings.bash ] && . /usr/share/doc/fzf/examples/key-bindings.bash
[ -f /usr/share/doc/fzf/examples/completion.bash ]   && . /usr/share/doc/fzf/examples/completion.bash
# <<< dev-setup <<<
EOF
  fi

  # README + devtips into ~/.local
  [[ -f "$SCRIPT_DIR/docs/daily-use.md" ]] && install -m 0644 "$SCRIPT_DIR/docs/daily-use.md" "$HOME/.local/share/dev-setup/DEV-TOOLS.md"
  [[ -f "$SCRIPT_DIR/devtips"   ]] && install -m 0755 "$SCRIPT_DIR/devtips"   "$HOME/.local/bin/devtips"

  # This repo's pre-commit hook (secret scan): git doesn't enable versioned hooks on clone
  [[ -d "$SCRIPT_DIR/.githooks" ]] && git -C "$SCRIPT_DIR" config core.hooksPath .githooks
  # ...and the profile's, when it has one
  [[ -n "$PROFILE_DIR" && -d "$PROFILE_DIR/.githooks" && -d "$PROFILE_DIR/.git" ]] && git -C "$PROFILE_DIR" config core.hooksPath .githooks
  return 0
}

# ──────────────────────────────── run ──────────────────────────────────
# Tools first, then restore files/packages/system, then the bashrc block
# (after restore-files, which may replace ~/.bashrc), repos last.
# Stop at the first error (set -e), saying which component it was.
CURRENT=""; DONE=()
on_exit() {
  local rc=$?
  [[ -n "${SUDO_KEEPALIVE_PID:-}" ]] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null
  if [[ $rc -ne 0 && -n "$CURRENT" ]]; then
    printf '\n\033[1;31m✗ %s failed.\033[0m Done before it: %s\n' "$CURRENT" "${DONE[*]:-nothing}" >&2
    if [[ $CURRENT == gh-login ]]; then printf '  Run  gh auth login  then re-run the same command.\n' >&2
    elif [[ $CURRENT == remove:* ]]; then printf '  Fix it, then re-run: ./setup-dev.sh --uninstall %s\n' "${CURRENT#remove:}" >&2
    else printf '  Fix it, then re-run: ./setup-dev.sh --only %s\n' "$CURRENT" >&2; fi
  fi
}
trap on_exit EXIT
run_comp() { CURRENT=$1; "do_$1"; DONE+=("$1"); CURRENT=""; }
# The bashrc block goes in after restore-files (which may replace ~/.bashrc) and before the
# vault/login/repo steps, so a failure there still leaves a working shell.
SHELL_DONE=0
# Removals first, in reverse install order (so a tool goes before what it was installed with)
for ((i=${#IDS[@]}-1; i>=0; i--)); do
  id=${IDS[$i]}
  [[ " ${REMOVE[*]} " == *" $id "* ]] || continue
  CURRENT="remove:$id"; "un_$id"; DONE+=("removed $id"); CURRENT=""
done
[[ ${#PLAN[@]} -eq 0 ]] || inplan gh || { CURRENT=gh-login; gh_login; CURRENT=""; }
for id in "${PLAN[@]}"; do
  case "$id" in
    vault-*|*-login|claude-*|restore-repos)
      if [[ $SHELL_DONE == 0 ]]; then CURRENT=bashrc; shell_block; CURRENT=""; SHELL_DONE=1; fi ;;
  esac
  run_comp "$id"
  if [[ $id == gh ]]; then CURRENT=gh-login; gh_login; CURRENT=""; fi
done
if [[ $SHELL_DONE == 0 ]]; then CURRENT=bashrc; shell_block; CURRENT=""; fi

record_versions "${PLAN[@]}" "${REMOVE[@]/#/removed:}"

# ──────────────────────────────── Done ─────────────────────────────────
ran() { [[ " ${PLAN[*]} " == *" $1 "* ]]; }
cat <<EOF

═══════════════════════════════════════════════════════════════
  ✓ dev-setup done: ${PLAN[*]:-}${PLAN[*]:+${REMOVE[*]:+ · }}${REMOVE[*]:+removed: ${REMOVE[*]}}
═══════════════════════════════════════════════════════════════

Next steps:
  • Open a new shell  (or:  source ~/.bashrc )  to load PATH / nvm / zoxide.
EOF
[[ "$NEED_RELOGIN" == 1 ]] && cat <<EOF
  • ⚠  Log out and back in so the 'docker' group is active, then:  docker run --rm hello-world
EOF
if ran restore-repos || ran vault-secrets; then cat <<EOF
  • Sign in where nothing can be copied: GNOME keyring (Wi-Fi, DB passwords), Claude Code,
    browser sync (Chrome, Brave), Thunderbird, DataGrip passwords.
EOF
fi
cat <<EOF
  • Try: devtips  (random tip)   devtips list   devtips docs
  • What's installed, at which version: ~/.local/share/dev-setup/installed.tsv (or ./setup-dev.sh --versions)

  Add more later:  ./setup-dev.sh  (menu)   or   ./setup-dev.sh --list
EOF

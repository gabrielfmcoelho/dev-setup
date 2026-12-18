# shellcheck shell=bash
# Profiles: everything personal (dotfiles, package lists, repos, Claude skills, vault settings)
# lives in a separate folder or repo with a profile.conf at its root. This file holds the
# defaults and loads a profile. Sourced by setup-dev.sh, lib/restore.sh, lib/export.sh and
# scripts/vault-*.sh. See profiles/example/ for a commented profile.conf.

profile_defaults() {
  PROJECTS_DIR="$HOME/Projects"          # repos.tsv paths are relative to this
  SHELL_FILES=(.bashrc .profile)         # home/ files restored by the "shell" part
  GIT_FILES=(.gitconfig)                 # home/ files restored by the "git" part
  LOCAL_BIN=()                           # your own scripts, snapshotted from ~/.local/bin
  DATAGRIP_PROJECTS=()                   # DataGrip projects whose data sources are kept
  REPOS_SKIP=()                          # repo paths export.sh leaves out of repos.tsv

  # Vault: encrypted tarballs (gpg, AES-256) on an rclone remote
  VAULT_REMOTE=""                        # e.g. gdrive:Backups; empty = no vault
  VAULT_RCLONE_TYPE=drive                # rclone backend created if the remote is missing
  VAULT_SECRETS_PREFIX=secrets           # <prefix>-YYYYMMDD.tar.gz.gpg
  VAULT_ENVS_PREFIX=envs
  VAULT_SECRETS_PATHS=(.ssh .config/Code/User/settings.json .claude.json)   # relative to ~

  # VPN needed to clone some repos (empty VPN_NAME = no VPN step)
  VPN_NAME=""
  VPN_CMD="sudo openfortivpn"
  VPN_CONFIG=/etc/openfortivpn/config    # restored from the vault file below
  VAULT_VPN_FILE=vpn.conf.gpg

  GITLAB_HOST=""                         # self-hosted GitLab for glab auth login

  SWAP_SIZE=""                           # e.g. 16G: size /swap.img (empty = leave swap alone)
  SWAPPINESS=""                          # 0-200, e.g. 10 (empty = keep the system's)
  ZRAM_SIZE="ram"                        # systemd-zram-generator zram-size (e.g. ram, min(ram, 8192))
  ZRAM_ALGO="zstd"                       # compression algorithm for zram0
  ZRAM_SWAPPINESS="180"                  # 0-200: high swappiness lets Linux compress cold pages in zram early

  # NotchNux GNOME extension
  NOTCHNUX_REPO=https://github.com/Adityasah2004/NotchNux.git
  NOTCHNUX_UPSTREAM=""                   # set when NOTCHNUX_REPO is your fork
  NOTCHNUX_BRANCH=""
  NOTCHNUX_DIR=""                        # default: $PROJECTS_DIR/tools/NotchNux
}

PROFILE_DIR=""
PROFILE_SAVED="$HOME/.config/dev-setup/profile"   # remembers the last profile path

# load_profile [dir]: defaults, then <dir>/profile.conf when given
load_profile() {
  profile_defaults
  if [[ -n "${1:-}" ]]; then
    [[ -f "$1/profile.conf" ]] || { echo "no profile.conf in $1" >&2; return 1; }
    PROFILE_DIR="$(cd "$1" && pwd)"
    # shellcheck disable=SC1091
    . "$PROFILE_DIR/profile.conf"
  fi
  NOTCHNUX_DIR="${NOTCHNUX_DIR:-$PROJECTS_DIR/tools/NotchNux}"
  VAULT_DIR="${VAULT_DIR:-$HOME/restore-vault}"
}

remember_profile() { mkdir -p "${PROFILE_SAVED%/*}"; echo "$1" > "$PROFILE_SAVED"; }

# profile_from_env: DEV_SETUP_PROFILE, else the remembered one (for the standalone scripts)
profile_from_env() {
  local p="${DEV_SETUP_PROFILE:-}"
  [[ -z "$p" && -f "$PROFILE_SAVED" ]] && p="$(cat "$PROFILE_SAVED")"
  [[ -n "$p" && -f "$p/profile.conf" ]] || {
    echo "No profile: set DEV_SETUP_PROFILE=<folder with profile.conf> or run ./setup-dev.sh --profile ..." >&2
    return 1
  }
  echo "$p"
}

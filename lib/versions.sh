# shellcheck shell=bash
# What version of each component is installed, for `setup-dev.sh --versions` and the install record
# written after every run (~/.local/share/dev-setup/installed.tsv).

STATE_DIR="$HOME/.local/share/dev-setup"

ver() { "$@" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1; }
deb_ver() { dpkg-query -W -f='${Version}' "$1" 2>/dev/null | sed 's/-.*//'; }

# installed_version <id>: version string of what's installed, empty when it isn't
installed_version() {
  case $1 in
    base)         pkgs_ok build-essential git curl && echo "apt" ;;
    swap)         swapon --show=NAME,SIZE --noheadings 2>/dev/null | awk '$1=="/swap.img" {print $2}' ;;
    zram)         deb_ver systemd-zram-generator ;;
    earlyoom)     deb_ver earlyoom ;;
    gh)           ver gh --version ;;
    ripgrep)      ver rg --version ;;
    fd)           ver fdfind --version ;;
    fzf)          pkgs_ok fzf && ver fzf --version ;;
    bat)          ver batcat --version ;;
    eza)          ver eza --version ;;
    yq)           ver yq --version ;;
    lazygit)      ver lazygit --version ;;
    tmux)         ver tmux -V ;;
    zoxide)       ver zoxide --version ;;
    tree)         ver tree --version ;;
    htop)         ver htop --version ;;
    rclone)       ver rclone version ;;
    openfortivpn) ver openfortivpn --version ;;
    tailscale)    ver tailscale version ;;
    go)           ver "$HOME/.local/go/bin/go" version ;;
    node)         [[ -d "$HOME/.nvm/versions/node" ]] && ls "$HOME/.nvm/versions/node" | sed 's/^v//' | sort -V | tr '\n' ' ' | sed 's/ $//' ;;
    conda)        ver "$HOME/miniconda3/bin/conda" --version ;;
    uv)           ver uv --version ;;
    glab)         ver glab --version ;;
    astro)        ver astro version ;;
    docker)       ver docker --version ;;
    vscode)       ver code --version ;;
    warp)         deb_ver warp-terminal ;;
    dbx)          deb_ver dbx ;;
    obsidian)     deb_ver obsidian ;;
    notchnux)     installed_notchnux && echo "commit $(git -C "$NOTCHNUX_DIR" rev-parse --short HEAD 2>/dev/null || echo '?')" ;;
    claude)       ver claude --version ;;
    opencode)     ver "$HOME/.opencode/bin/opencode" --version || ver opencode --version ;;
    aider)        ver aider --version ;;
    openwiki)     local b; b="$(compgen -G "$HOME/.nvm/versions/node/*/lib/node_modules/openwiki/package.json" | head -n1)"
                  [[ -n "$b" ]] && ver grep -m1 '"version"' "$b" ;;   # the CLI has no --version
    qmd)          local q; q="$(compgen -G "$HOME/.nvm/versions/node/*/bin/qmd" | head -n1)"
                  [[ -n "$q" ]] && ver "$q" --version ;;
    agy)          ver "$HOME/.local/bin/agy" --version || ver agy --version ;;
  esac
  return 0
}

# pin_var <id>: the versions.env variable that pins it (empty: follows apt or updates itself)
pin_var() {
  case $1 in
    go) echo GO_VERSION ;; node) echo NODE_VERSION ;; uv) echo UV_VERSION ;; conda) echo MINICONDA_VERSION ;;
    glab) echo GLAB_VERSION ;; astro) echo ASTRO_VERSION ;; dbx) echo DBX_VERSION ;; obsidian) echo OBSIDIAN_VERSION ;; opencode) echo OPENCODE_VERSION ;;
    aider) echo AIDER_VERSION ;; openwiki) echo OPENWIKI_VERSION ;; qmd) echo QMD_VERSION ;; agy) echo AGY_VERSION ;; claude) echo CLAUDE_VERSION ;;
    yq) echo YQ_VERSION ;; lazygit) echo LAZYGIT_VERSION ;; swap) echo SWAP_SIZE ;;
  esac
}
pin_of() { local v out=""; for v in $(pin_var "$1"); do out+="${out:+, }${!v}"; done; echo "${out:--}"; }

# print_versions: table of every tool component
print_versions() {
  local id v
  printf '%-14s %-44s %s\n' COMPONENT INSTALLED PINNED
  for id in "${IDS[@]}"; do
    is_config "$id" && continue
    v="$(installed_version "$id")"
    printf '%-14s %-44s %s\n' "$id" "${v:--}" "$(pin_of "$id")"
  done
}

# record_versions <plan...>: snapshot what's installed now, and log this run
record_versions() {
  local id v
  mkdir -p "$STATE_DIR"
  {
    echo "# dev-setup install record, $(date -Iseconds). component<TAB>installed version<TAB>pinned"
    for id in "${IDS[@]}"; do
      is_config "$id" && continue
      v="$(installed_version "$id")"
      [[ -n "$v" ]] && printf '%s\t%s\t%s\n' "$id" "$v" "$(pin_of "$id")"
    done
  } > "$STATE_DIR/installed.tsv"
  printf '%s\t%s\t%s\n' "$(date -Iseconds)" "$(git -C "$SCRIPT_DIR" rev-parse --short HEAD 2>/dev/null || echo '?')" "$*" \
    >> "$STATE_DIR/runs.log"
}

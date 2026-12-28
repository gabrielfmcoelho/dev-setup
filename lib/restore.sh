#!/usr/bin/env bash
# Restore a profile's snapshot on this machine (setup-dev.sh calls it; you can too).
# The profile is DEV_SETUP_PROFILE or the one setup-dev.sh remembered (see lib/profile.sh).
#   ./restore.sh files      shell, git, ssh, scripts, Claude, systemd user units, dev-kb config, Antigravity, VS Code, texmf, GNOME (no sudo)
#   ./restore.sh packages   apt, snap, uv tools, npm globals, conda envs                        (sudo)
#   ./restore.sh system     extra /etc/hosts lines (system/hosts-extra)                          (sudo)
#   ./restore.sh repos      clone every repo of repos.tsv into PROJECTS_DIR (gh auth, VPN if needed)
#   ./restore.sh all        all of the above, in that order
# Existing files are never overwritten silently: a different file is kept as <name>.bak-restore.
# DRY=1 ./restore.sh <step> prints the sudo/network commands instead of running them.
# RESTORE_PARTS="shell git ..." limits files/packages to those parts (default: all of them):
#   files:    shell git ssh scripts claude systemd kb antigravity vscode gnome texmf datagrip
#   packages: apt snap uv npm conda
set -uo pipefail
. "$(dirname "$0")/profile.sh"
load_profile "$(profile_from_env)" || exit 1
D="$PROFILE_DIR"
run() { if [ "${DRY:-0}" = 1 ]; then printf '  [dry] %s\n' "$*"; else "$@"; fi; }
want() { [ -z "${RESTORE_PARTS:-}" ] || [[ " $RESTORE_PARTS " == *" $1 "* ]]; }
put() {  # put <src> <dst> [mode]: copy, keeping a backup of a different existing file
    local s=$1 t=$2 m=${3:-}
    mkdir -p "$(dirname "$t")"
    if [ -e "$t" ] && ! cmp -s "$s" "$t"; then cp -p "$t" "$t.bak-restore"; fi
    cp "$s" "$t"; [ -n "$m" ] && chmod "$m" "$t"
    echo "  $t"
}

# vscode_extensions: install the missing ones from vscode/extensions.txt in one `code` call.
# Some machines can't run VS Code's signature check ("Signature verification failed: UnknownError").
# Those extensions are retried without the check only if you agree (VSCODE_SKIP_SIGNATURE=yes|no
# answers ahead; no terminal = no), through a throwaway settings folder: your own VS Code keeps the check.
vscode_extensions() {
    command -v code >/dev/null || { echo "  VS Code extensions: install VS Code first"; return 0; }
    local have want=() args=() x out failed=() ans tmp
    have="$(code --list-extensions 2>/dev/null)"
    while read -r x; do
        [ -n "$x" ] && ! grep -qix -- "$x" <<<"$have" && want+=("$x")
    done < "$D/vscode/extensions.txt"
    if [ ${#want[@]} -eq 0 ]; then echo "  VS Code extensions: all already installed"; return 0; fi
    echo "  VS Code extensions: installing ${#want[@]} (one call, can take a minute)"
    for x in "${want[@]}"; do args+=(--install-extension "$x"); done
    if [ "${DRY:-0}" = 1 ]; then printf '  [dry] code %s\n' "${args[*]}"; return 0; fi
    out="$(code "${args[@]}" --force 2>&1 | grep -v -e DeprecationWarning -e trace-deprecation)"
    mapfile -t failed < <(grep -oP "Error while installing extension \K[^:]+" <<<"$out")
    if [ ${#failed[@]} -gt 0 ] && grep -q 'Signature verification failed' <<<"$out"; then
        ans="${VSCODE_SKIP_SIGNATURE:-}"
        if [ -z "$ans" ] && [ -t 0 ]; then
            echo "  VS Code couldn't verify the signature of ${#failed[@]} extension(s) on this machine (a VS Code"
            echo "  bug on some systems, not a problem with the extensions): ${failed[*]}"
            read -rp "  Install them without the signature check? Your VS Code settings keep it on. [y/N] " ans || ans=no
        fi
        if [[ "$ans" == [yY]* ]]; then
            tmp="$(mktemp -d)"; mkdir -p "$tmp/User"
            echo '{"extensions.verifySignature": false}' > "$tmp/User/settings.json"
            args=(); for x in "${failed[@]}"; do args+=(--install-extension "$x"); done
            out="$(code --user-data-dir "$tmp" --extensions-dir "$HOME/.vscode/extensions" "${args[@]}" --force 2>&1 \
                | grep -v -e DeprecationWarning -e trace-deprecation)"
            rm -rf "$tmp"
            mapfile -t failed < <(grep -oP "Error while installing extension \K[^:]+" <<<"$out")
        fi
    fi
    echo "  VS Code extensions: $(( ${#want[@]} - ${#failed[@]} )) installed${failed[0]:+, ${#failed[@]} not installed: ${failed[*]}}"
    return 0
}

files() {
    echo "== files"
    if want shell; then for f in "${SHELL_FILES[@]}"; do [ -e "$D/home/$f" ] && put "$D/home/$f" "$HOME/$f"; done; fi
    if want git; then
        for f in "${GIT_FILES[@]}"; do [ -e "$D/home/$f" ] && put "$D/home/$f" "$HOME/$f"; done
        [ -e "$D/home/allowed_signers" ] && put "$D/home/allowed_signers" "$HOME/.config/git/allowed_signers"
    fi
    if want ssh && [ -e "$D/ssh/config" ]; then mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"; put "$D/ssh/config" "$HOME/.ssh/config" 600; fi
    if want scripts && [ -d "$D/local-bin" ]; then for f in "$D"/local-bin/*; do put "$f" "$HOME/.local/bin/$(basename "$f")" 755; done; fi
    if want claude && [ -d "$D/claude" ]; then
        for f in CLAUDE.md settings.json; do [ -e "$D/claude/$f" ] && put "$D/claude/$f" "$HOME/.claude/$f"; done
        # RESTORE_SKILLS=0: skip the skills (../setup-dev.sh copies only the ones you pick)
        if [ "${RESTORE_SKILLS:-1}" = 1 ] && [ -d "$D/claude/skills" ]; then
            mkdir -p "$HOME/.claude/skills" && cp -r "$D/claude/skills/." "$HOME/.claude/skills/" && echo "  $HOME/.claude/skills/ ($(ls "$D/claude/skills" | wc -l) skills)"
        fi
    fi
    if want systemd && [ -d "$D/system/systemd-user" ]; then
        for f in "$D"/system/systemd-user/*; do put "$f" "$HOME/.config/systemd/user/$(basename "$f")"; done
        # systemd only learns the units: enabling and starting them stays with you
        systemctl --user show-environment >/dev/null 2>&1 && run systemctl --user daemon-reload
    fi
    if want kb && [ -e "$D/system/dev-kb-config.env" ]; then put "$D/system/dev-kb-config.env" "$HOME/.config/dev-kb/config.env"; fi
    if want antigravity && [ -d "$D/antigravity" ]; then
        while IFS= read -r f; do put "$D/antigravity/$f" "$HOME/.gemini/config/$f"; done < <(find "$D/antigravity" -type f -printf '%P\n' | sort)
        # One instructions file for both agents: a plugin with no rules of its own reads ~/.claude/CLAUDE.md
        if [ -e "$D/claude/CLAUDE.md" ]; then
            for p in "$D"/antigravity/plugins/*/; do
                f="$HOME/.gemini/config/plugins/$(basename "$p")/rules/AGENTS.md"
                [ -d "$p" ] && [ ! -e "$f" ] && mkdir -p "$(dirname "$f")" && ln -sfn "$HOME/.claude/CLAUDE.md" "$f" && echo "  $f -> $HOME/.claude/CLAUDE.md"
            done
        fi
    fi
    if want vscode && [ -d "$D/vscode" ]; then
        put "$D/vscode/settings.json" "$HOME/.config/Code/User/settings.json"
        [ -d "$D/vscode/snippets" ] && mkdir -p "$HOME/.config/Code/User/snippets" && cp -r "$D/vscode/snippets/." "$HOME/.config/Code/User/snippets/"
        [ -s "$D/vscode/extensions.txt" ] && vscode_extensions
    fi
    if want texmf && [ -d "$D/texmf" ]; then
        mkdir -p "$HOME/texmf" && cp -r "$D/texmf/." "$HOME/texmf/" && echo "  $HOME/texmf/"
        command -v mktexlsr >/dev/null && mktexlsr "$HOME/texmf" >/dev/null 2>&1
    fi
    if want datagrip; then
        for p in "${DATAGRIP_PROJECTS[@]}"; do
            [ -e "$D/datagrip/$p-dataSources.xml" ] && put "$D/datagrip/$p-dataSources.xml" "$HOME/DataGripProjects/$p/.idea/dataSources.xml"
        done
    fi
    if want gnome && [ -d "$D/gnome" ]; then
        if command -v dconf >/dev/null && [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
            [ -s "$D/gnome/wm-keybindings.ini" ] && dconf load /org/gnome/desktop/wm/keybindings/ < "$D/gnome/wm-keybindings.ini"
            [ -s "$D/gnome/media-keys.ini" ] && dconf load /org/gnome/settings-daemon/plugins/media-keys/ < "$D/gnome/media-keys.ini"
            [ -s "$D/gnome/favorite-apps.txt" ] && dconf write /org/gnome/shell/favorite-apps "$(cat "$D/gnome/favorite-apps.txt")"
            echo "  GNOME shortcuts and dock"
        else echo "  GNOME: no desktop session, skipped"; fi
    fi
    return 0
}

packages() {
    echo "== packages"
    if want apt; then
    run sudo apt-get update -qq
    local missing=()
    while read -r p; do
        dpkg -s "$p" >/dev/null 2>&1 && continue
        run sudo apt-get install -y -qq "$p" >/dev/null 2>&1 || missing+=("$p")
    done < "$D/packages/apt-manual.txt"
    [ ${#missing[@]} -gt 0 ] && echo "  apt: not installed (repo not configured yet?): ${missing[*]}"
    fi
    if want snap; then
    while read -r s flag; do snap list "$s" >/dev/null 2>&1 || run sudo snap install "$s" $flag; done < "$D/packages/snap.txt"
    fi
    if want uv; then
    while read -r t; do
        uv tool list 2>/dev/null | grep -q "^$t " && continue
        case "$t" in aider-chat) run uv tool install --python 3.12 "$t";; *) run uv tool install "$t";; esac  # aider: no wheels for 3.14
    done < "$D/packages/uv-tools.txt"
    fi
    if want npm; then
    while read -r m; do npm ls -g --depth=0 "$m" >/dev/null 2>&1 || run npm install -g "$m"; done < "$D/packages/npm-global.txt"
    fi
    if want conda; then
    for e in "$D"/packages/conda/*.yml; do
        n=$(basename "$e" .yml); [ -d "$HOME/miniconda3/envs/$n" ] && continue
        run "$HOME/miniconda3/bin/conda" env create -q -f "$e" || echo "  conda: $n failed (check pins in $e)"
    done
    fi
    return 0
}

system() {
    echo "== system"
    [ -s "$D/system/hosts-extra" ] || { echo "  no system/hosts-extra in the profile"; return 0; }
    while read -r line; do
        grep -qxF "$line" /etc/hosts || { if [ "${DRY:-0}" = 1 ]; then echo "  [dry] append to /etc/hosts: $line"; else echo "$line" | sudo tee -a /etc/hosts >/dev/null; fi; }
    done < "$D/system/hosts-extra"
}

repos() {
    echo "== repos (parents before nested; origin first, then the other remotes)"
    while IFS=$'\t' read -r p n u; do
        t="$PROJECTS_DIR/$p"
        if [ "$n" = origin ]; then
            [ -e "$t/.git" ] && continue
            if [ -e "$t" ] && [ -n "$(ls -A "$t")" ]; then echo "  SKIP $p: folder exists and is not a repo"; continue; fi
            run git clone -q "$u" "$t" || echo "  FAILED $p ($u)"
        else
            [ -e "$t/.git" ] && ! git -C "$t" remote get-url "$n" >/dev/null 2>&1 && run git -C "$t" remote add "$n" "$u" && run git -C "$t" fetch -q "$n"
        fi
    done < "$D/repos.tsv"
}

case "${1:-}" in
    files|packages|system|repos) "$1";;
    all) files; packages; system; repos;;
    *) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 1;;
esac

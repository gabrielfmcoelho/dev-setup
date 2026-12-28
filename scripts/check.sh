#!/usr/bin/env bash
# Verify this repository on your own machine (the GitHub workflow is off, and calls this script too).
#   scripts/check.sh             syntax, shellcheck, docs, secret scan, dry-run plans, and the restore and
#                                export tests against a temp home. Under a minute, installs nothing.
#   scripts/check.sh --install   the real install in a clean Ubuntu container (needs Docker): tools at the
#                                pinned versions, a second run that installs nothing, uninstall, the example
#                                profile. Takes a while. IMAGES="ubuntu:24.04 ubuntu:26.04" and TOOLS=id,id
#                                override the defaults; containers run one after another and are removed.
# One PASS/FAIL line per check; exit 1 when a blocking one failed.
# No GitHub token goes into the container, so `gh auth login` is the one step it leaves out (see c_gh).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
ROOT=$PWD
SHELLCHECK_IMAGE=koalaman/shellcheck:v0.12.0   # used when shellcheck isn't installed
SCRIPTS=(setup-dev.sh lib/*.sh scripts/*.sh devtips)
# Command-line tools only: desktop apps and services (docker, tailscale) need a real machine
: "${TOOLS:=base,gh,ripgrep,fd,fzf,bat,eza,yq,lazygit,tmux,zoxide,tree,htop,rclone,openfortivpn,go,node,conda,uv,glab,astro,claude,opencode,aider,openwiki}"
E=profiles/example
PARTS="shell git ssh scripts claude systemd kb antigravity"   # never gnome or vscode: they reach the real desktop session
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAILED=0; LIVE=""

# check [-r] <name> <command...>: one PASS/FAIL line, plus the end of the output on FAIL.
# -r: reported only, it never fails the run and prints a count (V=1 scripts/check.sh shows the lines).
# LIVE=1 (container): show setup-dev.sh's "▶" lines as they come and stop at the first failure, since
# every later step builds on it.
check() {
  local soft="" name t=$SECONDS rc
  [ "$1" = -r ] && { soft=1; shift; }
  name=$1; shift
  if [ -n "$LIVE" ]; then
    printf '....  %s\n' "$name"
    "$@" 2>&1 | tee "$TMP/log" | grep --line-buffered -a '▶'; rc=${PIPESTATUS[0]}
  else "$@" >"$TMP/log" 2>&1; rc=$?; fi
  if [ "$rc" = 0 ]; then printf 'PASS  %s (%ss)\n' "$name" $((SECONDS - t)); return 0; fi
  if [ -n "$soft" ]; then
    printf 'FAIL  %s (reported only, %s lines)\n' "$name" "$(wc -l < "$TMP/log")"
    [ -z "${V:-}" ] || sed 's/^/      /' "$TMP/log"
    return 0
  fi
  printf 'FAIL  %s (%ss)\n' "$name" $((SECONDS - t)); tail -n 40 "$TMP/log" | sed 's/^/      /'
  FAILED=1; [ -z "$LIVE" ] || exit 1
}

# ───────────────────────────── static checks ─────────────────────────────
syntax() { local f rc=0; for f in "${SCRIPTS[@]}" versions.env; do bash -n "$f" || rc=1; done; return $rc; }   # bash -n reads one file
sc() {
  if command -v shellcheck >/dev/null; then shellcheck "$@"
  else docker run --rm --network none -v "$ROOT:/mnt:ro" -w /mnt "$SHELLCHECK_IMAGE" "$@"; fi
}
docs() { ./setup-dev.sh --docs | diff -u docs/components.md -; }
plans() (   # a fresh home, like a new machine: the plans don't depend on (or touch) yours
  export HOME="$TMP/plans"; mkdir -p "$HOME"
  ./setup-dev.sh --no-profile --list &&
  ./setup-dev.sh --no-profile --bootstrap --dry-run &&
  ./setup-dev.sh --profile "$E" --bootstrap --dry-run &&
  ./setup-dev.sh --explain all > /dev/null &&
  ./setup-dev.sh --versions
)

# ───────────────── restore and export against a temp home ─────────────────
# restored <home>: the example profile's systemd, kb and antigravity parts are in place
restored() {
  local h=$1
  cmp "$E/system/systemd-user/dev-setup-example.service" "$h/.config/systemd/user/dev-setup-example.service" &&
  cmp "$E/system/dev-kb-config.env" "$h/.config/dev-kb/config.env" &&
  cmp "$E/antigravity/skills.json" "$h/.gemini/config/skills.json" &&
  cmp "$E/antigravity/plugins/example/plugin.json" "$h/.gemini/config/plugins/example/plugin.json" &&
  [ "$(readlink "$h/.gemini/config/plugins/example/rules/AGENTS.md")" = "$h/.claude/CLAUDE.md" ] ||
    { echo "not as the example profile has it, under $h"; return 1; }
}
tree_of() { (cd "$1" && find . -printf '%y %p %l\n' | sort && find . -type f -exec cksum {} + | sort); }
EDITED=(.config/systemd/user/dev-setup-example.service .config/dev-kb/config.env .gemini/config/skills.json)

t_restore() {
  local h="$TMP/restore" f
  # env -i: no session bus either, so the systemd part doesn't reload your real user manager
  local run=(env -i PATH="$PATH" HOME="$h" DEV_SETUP_PROFILE="$ROOT/$E" RESTORE_PARTS="$PARTS" lib/restore.sh files)
  mkdir -p "$h"
  "${run[@]}" && restored "$h" || return 1
  tree_of "$h" > "$TMP/tree1"; "${run[@]}" || return 1
  tree_of "$h" | diff "$TMP/tree1" - || { echo "a second run changed the home"; return 1; }
  for f in "${EDITED[@]}"; do echo "mine" > "$h/$f"; done
  "${run[@]}" && restored "$h" || return 1
  for f in "${EDITED[@]}"; do
    [ "$(cat "$h/$f.bak-restore" 2>/dev/null)" = mine ] || { echo "no backup of the different $f"; return 1; }
  done
}

t_export() {
  local h="$TMP/export" p="$TMP/profile" bin="$TMP/bin" f
  mkdir -p "$h/miniconda3/bin" "$h/miniconda3/envs/base" "$bin" && cp -R "$E" "$p" || return 1
  # export.sh snapshots a whole desktop: silent stand-ins for the tools it asks, so nothing reads yours
  printf '#!/bin/sh\n' > "$bin/code"; printf '#!/bin/sh\necho "name: base"\n' > "$h/miniconda3/bin/conda"
  chmod +x "$bin/code" "$h/miniconda3/bin/conda"
  for f in dconf snap uv npm node apt-mark; do cp "$bin/code" "$bin/$f"; done
  local e=(env -i PATH="$bin:$PATH" HOME="$h" DEV_SETUP_PROFILE="$p")
  local a="$h/Projects/app" g=("${e[@]}" git -c user.name=check -c user.email=check@example.invalid)

  # A home restored from that profile, plus the other files export.sh expects on a machine
  "${e[@]}" RESTORE_PARTS="$PARTS" lib/restore.sh files || return 1
  mkdir -p "$h/.claude/plugins" "$h/.config/Code/User/snippets" "$h/texmf"
  echo '{}' > "$h/.claude/settings.json"; echo '{}' > "$h/.config/Code/User/settings.json"
  echo '{"plugins": {}}' > "$h/.claude/plugins/installed_plugins.json"; echo '{}' > "$h/.claude/plugins/known_marketplaces.json"
  for f in "${EDITED[@]}"; do echo "changed on the machine" >> "$h/$f"; done

  # Projects: a repository with two remotes, a linked worktree of it beside it and one inside it, a nested repository
  "${g[@]}" init -q "$a" && "${g[@]}" -C "$a" commit -q --allow-empty -m init &&
  "${g[@]}" -C "$a" remote add upstream https://example.invalid/them/app.git &&
  "${g[@]}" -C "$a" remote add origin https://example.invalid/you/app.git &&
  "${g[@]}" -C "$a" worktree add -q "$h/Projects/app-feature" -b feature &&
  "${g[@]}" -C "$a" worktree add -q "$a/.claude/worktrees/fix" -b fix &&
  "${g[@]}" init -q "$a/vendor/nested" &&
  "${g[@]}" -C "$a/vendor/nested" remote add origin https://example.invalid/you/nested.git || return 1

  "${e[@]}" lib/export.sh || return 1
  printf '%s\t%s\t%s\n' app origin https://example.invalid/you/app.git app upstream https://example.invalid/them/app.git \
    app/vendor/nested origin https://example.invalid/you/nested.git | diff - "$p/repos.tsv" || { echo "repos.tsv is not the two repositories"; return 1; }
  cmp "$h/${EDITED[0]}" "$p/system/systemd-user/dev-setup-example.service" && cmp "$h/${EDITED[1]}" "$p/system/dev-kb-config.env" &&
  cmp "$h/${EDITED[2]}" "$p/antigravity/skills.json" || { echo "a changed file did not come back into the profile"; return 1; }
}

# ─────────────────────── real install, in a container ──────────────────────
c_user() {   # a normal user with sudo: setup-dev.sh refuses to run as root
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq && apt-get install -y -qq sudo git curl ca-certificates python3 >/dev/null &&
  useradd -m -s /bin/bash dev && echo 'dev ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/dev &&
  cp -R /src /home/dev/dev-setup && chown -R dev:dev /home/dev/dev-setup &&
  sudo -u dev -H git -C /home/dev/dev-setup init -q   # a repository, as a clone is: setup-dev.sh sets its hooksPath
}
# setup-dev.sh requires `gh auth login` on every install run (gh_login), and with no terminal only a
# token satisfies it. There is none here, so: prove gh installs and the run stops at the login, then put
# a stand-in first on PATH that answers yes to `gh auth ...` and hands everything else to the real gh.
# Nothing else needs the token: the example profile's repos are public and cloned with plain git.
c_gh() {
  local out
  if out="$(./setup-dev.sh --no-profile --only gh 2>&1)"; then echo "$out"; echo "expected the run to stop at gh auth login"; return 1; fi
  echo "$out"; grep -q 'gh auth login is required' <<<"$out" && [ -x /usr/bin/gh ] || return 1
  # shellcheck disable=SC2016  # the stand-in's own $1 and $@, not this script's
  mkdir -p ~/.local/bin && printf '#!/bin/sh\n[ "$1" = auth ] && exit 0\nexec /usr/bin/gh "$@"\n' > ~/.local/bin/gh && chmod +x ~/.local/bin/gh
}
c_versions() (
  # shellcheck source=versions.env
  . ./versions.env
  rec=~/.local/share/dev-setup/installed.tsv; cat "$rec"; fail=0
  for pair in go:GO_VERSION uv:UV_VERSION glab:GLAB_VERSION astro:ASTRO_VERSION opencode:OPENCODE_VERSION \
              aider:AIDER_VERSION openwiki:OPENWIKI_VERSION node:NODE_VERSION; do
    id=${pair%%:*}; var=${pair#*:}; want=${!var}
    got=$(awk -F'\t' -v i="$id" '$1==i {print $2}' "$rec")
    if [[ "$got" == *"$want"* ]]; then echo "ok   $id $want"; else echo "FAIL $id: want $want, got '$got'"; fail=1; fi
  done
  exit $fail
)
c_second() {
  local out; out="$(./setup-dev.sh --no-profile --only "$TOOLS" 2>&1)" || { echo "$out"; return 1; }
  echo "$out"; if grep 'Installing' <<<"$out"; then echo "the second run installed something (the lines just above)"; return 1; fi
}
c_uninstall() {
  ./setup-dev.sh --no-profile --uninstall yq,lazygit,tree &&
  ! test -e ~/.local/bin/yq && ! test -e ~/.local/bin/lazygit && ! dpkg -s tree >/dev/null 2>&1
}
c_profile() {
  ./setup-dev.sh --profile "$E" --only restore-files,restore-packages,claude-skills,restore-repos --packages all &&
  test -f ~/.gitconfig && test -f ~/.claude/skills/hello-profile/SKILL.md && test -d ~/Projects/tools/dev-setup/.git &&
  command -v shellcheck && ~/.local/bin/uv tool list | grep ruff && restored "$HOME"
}

in_container() {
  LIVE=1
  if [ "$EUID" = 0 ]; then
    check "A normal user with sudo, the checkout copied in" c_user
    exec sudo -u dev -H --preserve-env=TOOLS bash /home/dev/dev-setup/scripts/check.sh --in-container
  fi
  echo "NOTE  no GitHub token in this run: 'gh auth login' is not performed, a stand-in answers it"
  check "gh installs, and the run stops at the required login" c_gh
  check "Install the tools" ./setup-dev.sh --no-profile --only "$TOOLS"
  check "Installed versions match versions.env" c_versions
  check "A second run installs nothing" c_second
  check "Uninstall removes what install added" c_uninstall
  check "Restore the example profile (systemd, kb and antigravity parts included)" c_profile
  check "restore: second run, backups (temp home)" t_restore
  check "export: repos.tsv, snapshot of the new parts (temp home)" t_export
  echo "NOTE  downloaded about $(( $(cat /sys/class/net/eth0/statistics/rx_bytes 2>/dev/null || echo 0) / 1048576 )) MB"
}

containers() {
  local img src="$TMP/src" t; mkdir "$src"
  # Only what git tracks or would track: no ignored folders, and no .git (a worktree's points outside the mount)
  git ls-files -coz --exclude-standard | tar --null -T - -cf - | tar -C "$src" -xf - || { echo "could not copy the checkout"; exit 1; }
  for img in ${IMAGES:-ubuntu:24.04}; do
    printf '\n== %s (tools: %s)\n' "$img" "$TOOLS"; t=$SECONDS
    docker run --rm --init -e TOOLS -v "$src:/src:ro" "$img" bash /src/scripts/check.sh --in-container || FAILED=1
    echo "== $img took $(( (SECONDS - t) / 60 ))m$(( (SECONDS - t) % 60 ))s"
  done
}

case "${1:-}" in
  "")
    check "bash -n (syntax)" syntax
    check "shellcheck errors" sc -S error -x "${SCRIPTS[@]}"
    check -r "shellcheck warnings" sc -S warning -x -f gcc "${SCRIPTS[@]}"
    check "docs/components.md matches the script" docs
    check "secret scan (whole history)" python3 scripts/secretscan.py . history
    check "plans (dry runs, no install)" plans
    check "restore: systemd, kb, antigravity parts, second run, backups (temp home)" t_restore
    check "export: repos.tsv, snapshot of the new parts (temp home)" t_export ;;
  --install) containers ;;
  --in-container) in_container ;;
  *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
if [ "$FAILED" = 0 ]; then echo "OK: every blocking check passed"; else echo "FAILED: see the FAIL lines above"; fi
exit "$FAILED"

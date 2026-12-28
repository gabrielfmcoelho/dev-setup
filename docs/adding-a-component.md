# Adding a component

A component is one item in the menu. Adding one touches five places, all small.

## 1. Declare it — `setup-dev.sh`, `COMPONENTS`

```bash
"mytool|1|tool|data|MyTool CLI (short description for the menu)"
#  id   sudo kind category description
```

- **id:** lowercase, used in `--only`, `--skip`, `--explain` and the function names below.
- **sudo:** `1` if any command needs sudo (apt, `/etc`), else `0`. The script asks for sudo once, only when needed.
- **kind:** `tool` installs software; `config` restores something from a profile (and is hidden without one).
- **category:** one of the ids in `CATEGORIES` (`--list` shows them).
- The position in the list is the run order. Put it after anything it depends on.

## 2. Say how to tell it's installed — `installed_<id>`

```bash
installed_mytool() { has mytool; }
```

Used to pre-tick missing tools and to show "(installed)". Keep it cheap: it runs for every menu.

## 3. Install it — `do_<id>`

```bash
do_mytool() {
  if has mytool; then skip mytool; return; fi
  log "Installing MyTool"
  install_deb "$(curl -fsSL https://api.github.com/repos/me/mytool/releases/latest \
    | jq -r --arg a "_${ARCH}.deb" '.assets[] | select(.name | endswith($a)) | .browser_download_url' | head -n1)"
}
```

Rules every `do_` function follows:

- **Idempotent:** check first, skip when it's already there. Re-running the script must be safe.
- **Fail loudly:** the script runs with `set -euo pipefail`; a failing command stops the run and prints
  `--only <id>` to retry. Use `die "why"` for errors you can explain.
- **Pin downloads:** add `: "${MYTOOL_VERSION:=x.y.z}"` to `versions.env`, use it in the URL (accept `latest`
  via `pinned MYTOOL_VERSION gh_latest owner/repo`), add a line for it in `scripts/bump-versions.sh`, and teach
  `installed_version` and `pin_var` in `lib/versions.sh` about it.
- **Prefer `$HOME`:** install into `~/.local/bin` when the tool allows it; use apt (with the vendor's repo) when not.
- **Don't edit shell rc files:** if the tool needs PATH, add it to the managed block in `shell_block()`.
- Helpers you can use: `apt_update`, `install_deb <url>`, `repo_codename <url with CODENAME>` (falls back to
  noble when a vendor lags behind new Ubuntu releases), `load_nvm`, `has`, `pkgs_ok`, `log`/`ok`/`skip`/`warn`/`die`,
  `$ARCH` (amd64/arm64), `$UNAME_ARCH` (x86_64/aarch64).

If it needs another component, add a line next to the other `needs` calls: `needs mytool node`.

## 4. Remove it — `un_<id>`

```bash
un_mytool() { apt_remove mytool; rm_list mytool mytool.gpg; }
```

Every tool except `base` and `gh` must have one: it's what `[remove]` in the menu and `--uninstall mytool` run.
Undo exactly what `do_mytool` did (package, repo list, binaries in `~/.local/bin`) and leave the user's data alone.
Helpers: `apt_remove <pkg...>`, `rm_list <list name> <keyring file>`.

## 5. Explain it — `lib/explain.sh`, `EXPLAIN`

```bash
"mytool|What it is and what the step does.|Where it puts files.|How to remove it."
```

This feeds the menu's preview pane and `--explain mytool`. Then regenerate the reference:

```bash
./setup-dev.sh --docs > docs/components.md
```

## Check it

```bash
bash -n setup-dev.sh
./setup-dev.sh --explain mytool
./setup-dev.sh --only mytool --dry-run
./setup-dev.sh --only mytool            # for real
./setup-dev.sh --only mytool            # again: it should skip
./setup-dev.sh --uninstall mytool       # and back off
./setup-dev.sh --versions               # shows it, next to its pin
```

`scripts/check.sh --install` runs the same install in a clean container: add the id to `TOOLS` in
`scripts/check.sh` if it's a command-line tool that works without a desktop or services.

If the tool has daily commands worth remembering, add a section to [daily-use.md](daily-use.md) and a few tips to
the `TIPS` block in `devtips`.

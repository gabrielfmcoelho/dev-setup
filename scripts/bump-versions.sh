#!/usr/bin/env bash
# Move every pin in versions.env to today's newest release, and print what changed.
# Then test (CI runs a real install) and commit versions.env. DRY=1 only prints.
set -euo pipefail
cd "$(dirname "$0")/.."
F=versions.env

gh_latest()  { curl -fsSL "https://api.github.com/repos/$1/releases/latest" | grep -Po '"tag_name":\s*"v?\K[^"]+'; }
node_lts()   { curl -fsSL https://nodejs.org/dist/index.json | python3 -c 'import json,sys; print(next(r["version"][1:] for r in json.load(sys.stdin) if r["lts"]))'; }
go_latest()  { curl -fsSL 'https://go.dev/VERSION?m=text' | head -n1 | sed 's/^go//'; }
glab_latest(){ curl -fsSL 'https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases/permalink/latest' | grep -Po '"tag_name":\s*"v\K[^"]+'; }
pypi()       { curl -fsSL "https://pypi.org/pypi/$1/json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["info"]["version"])'; }
npm_latest() { curl -fsSL "https://registry.npmjs.org/$1/latest" | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])'; }
miniconda()  { curl -fsSL https://repo.anaconda.com/miniconda/ \
                 | grep -oE 'Miniconda3-py3[0-9]+_[0-9.]+-[0-9]+-Linux-x86_64\.sh' | sort -V | tail -n1 \
                 | sed -E 's/^Miniconda3-(.*)-Linux-x86_64\.sh$/\1/'; }

declare -A NEW=(
  [NVM_VERSION]="$(gh_latest nvm-sh/nvm)"
  [NODE_VERSION]="$(node_lts)"
  [GO_VERSION]="$(go_latest)"
  [UV_VERSION]="$(gh_latest astral-sh/uv)"
  [MINICONDA_VERSION]="$(miniconda)"
  [LAZYGIT_VERSION]="$(gh_latest jesseduffield/lazygit)"
  [YQ_VERSION]="$(gh_latest mikefarah/yq)"
  [FZF_VERSION]="$(gh_latest junegunn/fzf)"
  [GLAB_VERSION]="$(glab_latest)"
  [ASTRO_VERSION]="$(gh_latest astronomer/astro-cli)"
  [DBX_VERSION]="$(gh_latest t8y2/dbx)"
  [OBSIDIAN_VERSION]="$(gh_latest obsidianmd/obsidian-releases)"
  [OPENCODE_VERSION]="$(gh_latest anomalyco/opencode)"
  [AIDER_VERSION]="$(pypi aider-chat)"
  [OPENWIKI_VERSION]="$(npm_latest openwiki)"
  [QMD_VERSION]="$(npm_latest @tobilu/qmd)"
)

changed=0
for var in "${!NEW[@]}"; do
  new="${NEW[$var]}"
  [[ -n "$new" ]] || { echo "  ! $var: couldn't fetch the latest, left alone" >&2; continue; }
  old="$(grep -Po "^: \"\\\$\\{$var:=\\K[^}]+" "$F" || true)"
  [[ "$old" == "$new" || "$old" == latest ]] && continue
  printf '  %-18s %s → %s\n' "$var" "$old" "$new"
  changed=1
  [[ "${DRY:-0}" == 1 ]] || sed -i -E "s|^(: \"\\\$\\{$var:=)[^}]+|\\1$new|" "$F"
done
[[ $changed == 1 ]] || echo "  every pin is already the newest"

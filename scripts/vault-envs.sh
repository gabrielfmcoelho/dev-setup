#!/usr/bin/env bash
# Encrypted file with every project .env (not the .example templates, which are in git) plus the config secrets.
# Paths are relative to ~, so after cloning the repos:  gpg -d <prefix>-AAAAMMDD.tar.gz.gpg | tar -xzf - -C ~
# Run again whenever a .env changes; each run makes a new dated file.
set -euo pipefail
. "$(dirname "$0")/vault-lib.sh"
cd ~
OUT=~/$VAULT_ENVS_PREFIX-$(date +%Y%m%d).tar.gz.gpg
[ -e "$OUT" ] && { echo "already exists: $OUT"; exit 1; }

mapfile -t ENVS < <(find "${PROJECTS_DIR#"$HOME"/}" \
    \( -name node_modules -o -name .venv -o -name venv -o -name .git -o -name .next \) -prune -o -type f \
    \( -name '.env' -o -name '.env.*' -o -name '*.env' -o -name '.envrc' -o -name 'env.local' \) -print 2>/dev/null \
    | grep -v -i -E '\.(example|sample|template|dist|tpl)$|env\.example$' | sort)
mapfile -t CFG < <(find .config -maxdepth 3 -type f \( -name '*.env' -o -name token -o -name '*.key' \
    -o -name '*secret*' -o -name '*.pem' -o -name 'api-key*' \) | sort)
LIST=("${ENVS[@]}" "${CFG[@]}")
[ "${#LIST[@]}" -gt 0 ] || { echo "nothing found"; exit 1; }
echo "1/4 ${#ENVS[@]} project .env files + ${#CFG[@]} config secret files = ${#LIST[@]}"

tar -czf - -- "${LIST[@]}" | gpg --symmetric --cipher-algo AES256 --output "$OUT"
chmod 600 "$OUT"; echo "2/4 written: $OUT ($(du -h "$OUT" | cut -f1))"

got=$(gpg --quiet --decrypt "$OUT" | tar -tzf - | wc -l)
[ "$got" -eq "${#LIST[@]}" ] || { echo "CHECK FAILED: $got of ${#LIST[@]} files. Delete $OUT and retry."; exit 1; }
echo "3/4 OK: decrypts to $got/${#LIST[@]} files"
vault_upload "$OUT" && echo "4/4 done"

#!/usr/bin/env bash
# Encrypted snapshot of this machine's secrets: the profile's VAULT_SECRETS_PATHS (SSH keys, Claude MCP
# settings, VS Code settings with real API keys...) plus secret-looking files in ~/.config.
# Restore: setup-dev.sh's vault-secrets step, or  gpg -d <prefix>-AAAAMMDD.tar.gz.gpg | tar -xzf - -C ~
# Each run makes a new dated file; older ones stay on Drive.
# ROLLBACK: nothing on this machine changes; delete the new file on Drive if unwanted.
set -euo pipefail
. "$(dirname "$0")/vault-lib.sh"
cd ~
OUT=~/$VAULT_SECRETS_PREFIX-$(date +%Y%m%d).tar.gz.gpg
[ -e "$OUT" ] && { echo "already exists: $OUT"; exit 1; }

mapfile -t CFG < <(find .config -maxdepth 3 -type f \( -name '*.env' -o -name token -o -name '*.key' \
    -o -name '*secret*' -o -name '*.pem' -o -name 'api-key*' \) | sort)
LIST=()
for p in "${VAULT_SECRETS_PATHS[@]}" "${CFG[@]}"; do
    [ -e "$p" ] && LIST+=("$p")   # paths missing on this machine are skipped
done
EXC=(--exclude=.ssh/.claude --exclude=.ssh/.harness-mem)
expected=$(tar "${EXC[@]}" -czf - "${LIST[@]}" | tar -tzf - | wc -l)
echo "1/4 ${#LIST[@]} paths, $expected entries (SSH, ${#CFG[@]} files from ~/.config, MCP, VS Code)"

tar "${EXC[@]}" -czf - "${LIST[@]}" | gpg --symmetric --cipher-algo AES256 --output "$OUT"
chmod 600 "$OUT"; echo "2/4 written: $OUT ($(du -h "$OUT" | cut -f1))"

got=$(gpg --quiet --decrypt "$OUT" | tar -tzf - | wc -l)
[ "$got" -eq "$expected" ] || { echo "CHECK FAILED: $got of $expected entries. Delete $OUT and retry."; exit 1; }
echo "3/4 OK: decrypts to $got/$expected entries"
vault_upload "$OUT" && echo "4/4 done"

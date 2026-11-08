#!/usr/bin/env bash
# Encrypts the profile's VPN_CONFIG (root-only, holds the VPN login): sudo cat pipes straight into gpg.
# Restore: setup-dev.sh's vault-secrets step, or  gpg -d <VAULT_VPN_FILE> | sudo tee <VPN_CONFIG> >/dev/null
set -euo pipefail
. "$(dirname "$0")/vault-lib.sh"
OUT=~/$VAULT_VPN_FILE
[ -e "$OUT" ] && { echo "already exists: $OUT"; exit 1; }
size=$(sudo stat -c %s "$VPN_CONFIG")
sudo cat "$VPN_CONFIG" | gpg --symmetric --cipher-algo AES256 --output "$OUT"
chmod 600 "$OUT"
got=$(gpg --quiet --decrypt "$OUT" | wc -c)
[ "$got" -eq "$size" ] || { echo "CHECK FAILED: $got of $size bytes. Delete $OUT and retry."; exit 1; }
echo "OK: decrypts to all $size bytes"
vault_upload "$OUT"

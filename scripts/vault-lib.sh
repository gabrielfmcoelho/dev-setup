# shellcheck shell=bash
# Shared by vault-*.sh: encrypt a tar stream with gpg (AES-256), check it, upload it to the profile's
# VAULT_REMOTE (an rclone path) and check that too. Plain text never touches the disk.
# Use the same password for every vault file.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/profile.sh"
load_profile "$(profile_from_env)" || exit 1
DRIVE_DIR="$VAULT_REMOTE"

# vault_upload <file>: copy to the remote, compare MD5, then remove the local copy (the remote holds it)
vault_upload() {
    local f=$1 d
    if [ -z "$DRIVE_DIR" ]; then echo "   VAULT_REMOTE not set in profile.conf: kept $f"; return 0; fi
    if ! rclone listremotes 2>/dev/null | grep -qx "${DRIVE_DIR%%:*}:"; then
        echo "   rclone remote '${DRIVE_DIR%%:*}' not configured: upload $f to $DRIVE_DIR by hand"; return 0
    fi
    rclone copyto "$f" "$DRIVE_DIR/$(basename "$f")" --tpslimit 2
    d=$(rclone md5sum "$DRIVE_DIR/$(basename "$f")" | cut -c1-32)
    if [ "$d" = "$(md5sum "$f" | cut -c1-32)" ]; then
        rm -f "$f"; echo "   uploaded: $DRIVE_DIR/$(basename "$f") (MD5 matches; local copy removed)"
    else
        echo "   UPLOAD CHECK FAILED: kept $f"; return 1
    fi
}

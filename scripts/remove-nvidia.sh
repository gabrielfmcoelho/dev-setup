#!/usr/bin/env bash
# Remove unused NVIDIA driver packages on this AMD-only system.
#
# Rollback:
#   sudo apt update && sudo apt install nvidia-driver-615-open
#
# Note on exclusions:
#   linux-firmware-nvidia-* is intentionally excluded because Ubuntu's
#   linux-firmware metapackage depends on it; purging it triggers replacing
#   linux-firmware with linux-firmware-hwe-*.
#
# Note on explicit Package:Architecture:
#   Passing explicit arch qualifiers (e.g., libnvidia-gl-615:i386) ensures apt
#   purges the multiarch packages cleanly instead of installing newer
#   libnvidia-*-620:i386 replacements.

set -euo pipefail

DRY_RUN=0
YES_FLAG=""

usage() {
    cat <<EOF
Usage: $(basename "$0") [--dry-run] [-y|--yes] [-h|--help]

Removes installed and residual-config NVIDIA driver packages (excluding
linux-firmware-nvidia-*), cleans up /etc/modprobe.d/nvidia-graphics-drivers-kms.conf,
and refreshes initramfs.

Options:
  --dry-run   Simulate removal with apt-get -s purge (no root required)
  -y, --yes   Pass -y to apt-get purge and autoremove
  -h, --help  Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -y|--yes)
            YES_FLAG="-y"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [[ "$DRY_RUN" -eq 0 && "$EUID" -ne 0 ]]; then
    echo "Error: root privileges are required to purge packages." >&2
    echo "Run with: sudo bash \"$0\"${YES_FLAG:+ $YES_FLAG}" >&2
    exit 1
fi

collect_nvidia_packages() {
    dpkg-query -W -f='${Status}\t${Package}:${Architecture}\n' '*nvidia*' 'screen-resolution-extra' 2>/dev/null \
        | awk '$1=="install" || $1=="deinstall" {print $4}' \
        | grep -v '^linux-firmware-nvidia' \
        | sort -u || true
}

mapfile -t PKGS < <(collect_nvidia_packages)

if [[ ${#PKGS[@]} -eq 0 ]]; then
    echo "No NVIDIA driver packages (excluding linux-firmware-nvidia-*) found."
    exit 0
fi

echo "Found ${#PKGS[@]} NVIDIA driver package(s) to purge:"
printf '  %s\n' "${PKGS[@]}"
echo

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "=== Dry run: apt-get -s purge ==="
    apt-get -s purge "${PKGS[@]}"
    echo
    echo "Dry run complete. No changes were made."
    exit 0
fi

echo "=== Purging NVIDIA packages ==="
apt-get purge ${YES_FLAG} "${PKGS[@]}"

echo "=== Running apt-get autoremove --purge ==="
apt-get autoremove --purge ${YES_FLAG}

MODPROBE_FILE="/etc/modprobe.d/nvidia-graphics-drivers-kms.conf"
if [[ -e "$MODPROBE_FILE" ]]; then
    echo "=== Removing $MODPROBE_FILE ==="
    rm -f "$MODPROBE_FILE"
fi

echo "=== Updating initramfs ==="
update-initramfs -u

echo "=== Verifying removal ==="
mapfile -t REMAINING < <(collect_nvidia_packages)
if [[ ${#REMAINING[@]} -gt 0 ]]; then
    echo "Warning: some NVIDIA packages remain:" >&2
    printf '  %s\n' "${REMAINING[@]}" >&2
    exit 1
fi

echo "Done: all NVIDIA driver packages removed (linux-firmware-nvidia-* preserved)."

#!/usr/bin/env bash
# Configure Brave's Memory Saver policy via Chromium/Brave enterprise policy JSON.
#
# Both brave-origin-beta and brave read policies from:
#   /etc/brave/policies/managed/      (enforced)
#   /etc/brave/policies/recommended/  (default, user-overridable in UI)
#
# Rollback:
#   sudo ./scripts/configure-brave-memory-saver.sh --uninstall
#
# Policy keys used (verified in /opt/brave.com/brave-origin-beta/brave):
#   HighEfficiencyModeEnabled : true
#   MemorySaverModeSavings    : 0 (moderate) | 1 (balanced) | 2 (maximum)
#   BackgroundModeEnabled     : false (omitted with --keep-background)

set -euo pipefail

MODE="balanced"
SCOPE="managed"
KEEP_BACKGROUND=0
DRY_RUN=0
UNINSTALL=0

POLICY_FILENAME="memory-saver.json"
MANAGED_PATH="/etc/brave/policies/managed/${POLICY_FILENAME}"
RECOMMENDED_PATH="/etc/brave/policies/recommended/${POLICY_FILENAME}"

usage() {
    cat <<EOF
Usage: $(basename "$0") [options]

Configures Brave Memory Saver via /etc/brave/policies/{managed,recommended}/${POLICY_FILENAME}.

Options:
  --mode moderate|balanced|maximum  Memory Saver aggressiveness (default: balanced)
  --recommended                     Write to recommended/ instead of managed/ (user-overridable)
  --keep-background                 Do not set BackgroundModeEnabled: false
  --dry-run                         Print target path and JSON without modifying files
  --uninstall                       Remove ${POLICY_FILENAME} from managed/ and recommended/
  -h, --help                        Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)
            if [[ $# -lt 2 ]]; then
                echo "Error: --mode requires a value (moderate, balanced, or maximum)." >&2
                exit 2
            fi
            MODE="$2"
            shift 2
            ;;
        --recommended)
            SCOPE="recommended"
            shift
            ;;
        --keep-background)
            KEEP_BACKGROUND=1
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --uninstall)
            UNINSTALL=1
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

case "$MODE" in
    moderate) SAVINGS=0 ;;
    balanced) SAVINGS=1 ;;
    maximum)  SAVINGS=2 ;;
    *)
        echo "Error: invalid --mode '$MODE'. Use moderate, balanced, or maximum." >&2
        exit 2
        ;;
esac

if [[ "$UNINSTALL" -eq 1 ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
        echo "Would remove (if present):"
        echo "  $MANAGED_PATH"
        echo "  $RECOMMENDED_PATH"
        exit 0
    fi
    if [[ "$EUID" -ne 0 ]]; then
        echo "Error: root privileges are required to remove policy files." >&2
        echo "Run with: sudo bash \"$0\" --uninstall" >&2
        exit 1
    fi
    removed=0
    for p in "$MANAGED_PATH" "$RECOMMENDED_PATH"; do
        if [[ -e "$p" ]]; then
            rm -f "$p"
            echo "Removed: $p"
            removed=1
        fi
    done
    if [[ "$removed" -eq 0 ]]; then
        echo "No memory-saver policy file found to remove."
    fi
    echo "Restart Brave or open brave://policy and click 'Reload policies'."
    exit 0
fi

TARGET_DIR="/etc/brave/policies/${SCOPE}"
TARGET_PATH="${TARGET_DIR}/${POLICY_FILENAME}"

if [[ "$KEEP_BACKGROUND" -eq 1 ]]; then
    JSON_CONTENT="$(cat <<EOF
{
  "HighEfficiencyModeEnabled": true,
  "MemorySaverModeSavings": ${SAVINGS}
}
EOF
)"
else
    JSON_CONTENT="$(cat <<EOF
{
  "HighEfficiencyModeEnabled": true,
  "MemorySaverModeSavings": ${SAVINGS},
  "BackgroundModeEnabled": false
}
EOF
)"
fi

# Validate generated JSON
printf '%s\n' "$JSON_CONTENT" | python3 -m json.tool > /dev/null

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "Target path: $TARGET_PATH"
    echo "Mode: $MODE (MemorySaverModeSavings=$SAVINGS)"
    echo "JSON content:"
    printf '%s\n' "$JSON_CONTENT"
    echo
    echo "Dry run complete. No files were modified."
    exit 0
fi

if [[ "$EUID" -ne 0 ]]; then
    echo "Error: root privileges are required to write $TARGET_PATH." >&2
    echo "Run with: sudo bash \"$0\" --mode $MODE$([[ "$SCOPE" == "recommended" ]] && printf ' --recommended')$([[ "$KEEP_BACKGROUND" -eq 1 ]] && printf ' --keep-background')" >&2
    exit 1
fi

mkdir -p "$TARGET_DIR"
printf '%s\n' "$JSON_CONTENT" > "$TARGET_PATH"
chmod 644 "$TARGET_PATH"

echo "Wrote Brave policy to: $TARGET_PATH"
echo "Mode: $MODE (MemorySaverModeSavings=$SAVINGS)"
python3 -m json.tool "$TARGET_PATH"
echo
echo "Next step: restart Brave, or open brave://policy and click 'Reload policies'."

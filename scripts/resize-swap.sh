#!/usr/bin/env bash
# Size the swap file /swap.img: creates it when missing, resizes it safely otherwise, and makes
# sure it's in /etc/fstab so it comes back after a reboot.
#   sudo ./resize-swap.sh SIZE [SWAPPINESS] [PRIORITY]
#     e.g.  16G   or   16G 10   or   16G 180 10
# setup-dev.sh's swap step calls it with the profile's SWAP_SIZE, SWAPPINESS, and priority
# (priority 10 when zram is configured so zram at 100 takes precedence).
#
# Never renames an active swapfile: Linux returns EBUSY for rename() on an active swapfile.
# When resizing an active /swap.img:
#   - Direct path (used swap + 512 MiB headroom fits in MemAvailable):
#       swapoff /swap.img -> rm /swap.img -> create & swapon new /swap.img
#   - Bridge path (swap doesn't fit in free RAM):
#       create & swapon temporary /swap.img.new -> swapoff /swap.img -> rm /swap.img
#       -> create & swapon new /swap.img -> swapoff /swap.img.new -> rm /swap.img.new
# Leftover /swap.img.new files from an interrupted run are recovered or cleaned up safely.
# Works on ext4 (Ubuntu's default); not on btrfs.
set -euo pipefail

TARGET="${1:?usage: sudo $0 SIZE [SWAPPINESS] [PRIORITY]   (e.g. 16G)}"
SWAPPINESS="${2:-}"
PRIORITY="${3:-}"
SWAPFILE=/swap.img
NEW="$SWAPFILE.new"
HEADROOM_B=$((512 * 1024 * 1024))
MIN_BRIDGE_B=$((1024 * 1024 * 1024))

log()  { printf '\033[1;34m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
fail() { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || fail "run as root: sudo $0 $*"
TARGET_BYTES=$(numfmt --from=iec "$TARGET" 2>/dev/null) || fail "invalid size: $TARGET (use e.g. 8G, 16G)"
[[ -z "$SWAPPINESS" || ( "$SWAPPINESS" =~ ^[0-9]+$ && "$SWAPPINESS" -le 200 ) ]] || fail "swappiness must be 0-200"
[[ -z "$PRIORITY" || "$PRIORITY" =~ ^[0-9]+$ ]] || fail "priority must be a non-negative integer"

CURRENT_BYTES=0; [[ -f "$SWAPFILE" ]] && CURRENT_BYTES=$(stat -c '%s' "$SWAPFILE")
active() { awk -v f="$1" '$1 == f {found=1} END {exit !found}' /proc/swaps; }
swap_priority() { awk -v f="$1" '$1 == f {print $5; exit}' /proc/swaps; }

# make_swap <file> <size> [pri]: create a <size> swap file and activate it
make_swap() {
  local f=$1 sz=$2 pri=${3:-}
  fallocate -l "$sz" "$f"
  chmod 600 "$f"
  mkswap "$f" >/dev/null
  if [[ -n "$pri" ]]; then
    swapon -p "$pri" "$f"
  else
    swapon "$f"
  fi
}

FREE_BYTES=$(df --output=avail -B1 / | tail -1)

if [[ "$TARGET_BYTES" -eq "$CURRENT_BYTES" ]] && active "$SWAPFILE"; then
  log "$SWAPFILE is already $TARGET and active."
  if [[ -n "$PRIORITY" ]]; then
    cur_pri="$(swap_priority "$SWAPFILE")"
    if [[ "$cur_pri" != "$PRIORITY" ]]; then
      log "active priority is $cur_pri (requested $PRIORITY); /etc/fstab will apply pri=$PRIORITY on next boot"
    fi
  fi
elif ! active "$SWAPFILE" && active "$NEW"; then
  # Recover from an interrupted run that left /swap.img.new active and /swap.img missing/inactive
  [[ "$TARGET_BYTES" -lt "$FREE_BYTES" ]] \
    || fail "not enough disk on /: need $TARGET free to recreate $SWAPFILE, have $(numfmt --to=iec "$FREE_BYTES")"
  log "Recovering: $NEW is active and $SWAPFILE is not; creating $SWAPFILE ($TARGET)..."
  rm -f "$SWAPFILE"
  make_swap "$SWAPFILE" "$TARGET" "$PRIORITY"
  log "Moving pages off $NEW onto $SWAPFILE..."
  swapoff "$NEW"
  rm -f "$NEW"
elif ! active "$SWAPFILE" && [[ -f "$NEW" ]]; then
  NEW_BYTES=$(stat -c '%s' "$NEW")
  if [[ "$NEW_BYTES" -eq "$TARGET_BYTES" ]]; then
    log "Recovering inactive $NEW ($(numfmt --to=iec "$NEW_BYTES")) -> $SWAPFILE..."
    rm -f "$SWAPFILE"
    mv "$NEW" "$SWAPFILE"
    chmod 600 "$SWAPFILE"
    mkswap "$SWAPFILE" >/dev/null
    if [[ -n "$PRIORITY" ]]; then
      swapon -p "$PRIORITY" "$SWAPFILE"
    else
      swapon "$SWAPFILE"
    fi
  else
    log "Removing stale inactive $NEW ($(numfmt --to=iec "$NEW_BYTES"))..."
    rm -f "$NEW"
    [[ "$TARGET_BYTES" -lt $(( FREE_BYTES + NEW_BYTES )) ]] \
      || fail "not enough disk on /: need $TARGET free, have $(numfmt --to=iec "$FREE_BYTES")"
    log "Plan: $SWAPFILE $( [[ -f $SWAPFILE ]] && numfmt --to=iec "$CURRENT_BYTES" || echo 'missing' ) → $TARGET"
    rm -f "$SWAPFILE"
    make_swap "$SWAPFILE" "$TARGET" "$PRIORITY"
  fi
elif active "$SWAPFILE"; then
  USED_B=$(( $(awk '/SwapTotal|SwapFree/ {a[$1]=$2} END {print a["SwapTotal:"] - a["SwapFree:"]}' /proc/meminfo) * 1024 ))
  AVAIL_B=$(( $(awk '/MemAvailable/ {print $2}' /proc/meminfo) * 1024 ))
  [[ "$USED_B" -le $(( TARGET_BYTES + AVAIL_B )) ]] \
    || fail "$(numfmt --to=iec "$USED_B") is in swap, more than $TARGET plus free RAM ($(numfmt --to=iec "$AVAIL_B")). Pick a bigger size or close some apps."

  if [[ $(( USED_B + HEADROOM_B )) -le "$AVAIL_B" ]]; then
    # Direct path: active swap fits comfortably in available RAM
    [[ "$TARGET_BYTES" -lt $(( FREE_BYTES + CURRENT_BYTES )) ]] \
      || fail "not enough disk on /: need $TARGET free (after releasing $(numfmt --to=iec "$CURRENT_BYTES")), have $(numfmt --to=iec "$FREE_BYTES")"
    log "Plan (direct): $SWAPFILE $(numfmt --to=iec "$CURRENT_BYTES") → $TARGET (used swap fits in free RAM)"
    swapoff "$SWAPFILE"
    rm -f "$SWAPFILE"
    make_swap "$SWAPFILE" "$TARGET" "$PRIORITY"
  else
    # Bridge path: use a temporary swapfile so swapoff never runs out of RAM
    TMP_BYTES=$(( USED_B + HEADROOM_B ))
    [[ "$TMP_BYTES" -lt "$MIN_BRIDGE_B" ]] && TMP_BYTES=$MIN_BRIDGE_B
    TMP_MIB=$(( (TMP_BYTES + 1048575) / 1048576 ))
    TMP_BYTES=$(( TMP_MIB * 1048576 ))
    NEED_BYTES=$(( TMP_BYTES + TARGET_BYTES ))
    [[ "$FREE_BYTES" -gt "$NEED_BYTES" ]] \
      || fail "not enough disk on /: bridge ($(numfmt --to=iec "$TMP_BYTES")) + $TARGET requires $(numfmt --to=iec "$NEED_BYTES"), have $(numfmt --to=iec "$FREE_BYTES")"

    log "Plan (bridge): $SWAPFILE $(numfmt --to=iec "$CURRENT_BYTES") → $TARGET via temporary $NEW (${TMP_MIB}M)"
    rm -f "$NEW"
    log "[1/4] create and turn on bridge $NEW (${TMP_MIB}M)..."
    make_swap "$NEW" "${TMP_MIB}M"
    log "[2/4] swapoff $SWAPFILE (pages move to $NEW; can take a minute)..."
    swapoff "$SWAPFILE"
    log "[3/4] replace $SWAPFILE ($TARGET)..."
    rm -f "$SWAPFILE"
    make_swap "$SWAPFILE" "$TARGET" "$PRIORITY"
    log "[4/4] swapoff and remove bridge $NEW..."
    swapoff "$NEW"
    rm -f "$NEW"
  fi
else
  [[ "$TARGET_BYTES" -lt "$FREE_BYTES" ]] \
    || fail "not enough disk on /: need $TARGET free, have $(numfmt --to=iec "$FREE_BYTES")"
  log "Plan: $SWAPFILE $( [[ -f $SWAPFILE ]] && numfmt --to=iec "$CURRENT_BYTES" || echo 'missing' ) → $TARGET"
  rm -f "$SWAPFILE"
  make_swap "$SWAPFILE" "$TARGET" "$PRIORITY"
fi

OPTS="sw"
[[ -n "$PRIORITY" ]] && OPTS="sw,pri=$PRIORITY"

if ! grep -q "^${SWAPFILE}[[:space:]]" /etc/fstab; then
  echo "$SWAPFILE none swap $OPTS 0 0" >> /etc/fstab
  log "added $SWAPFILE ($OPTS) to /etc/fstab (it comes back after a reboot)"
elif [[ -n "$PRIORITY" ]] && ! awk -v f="$SWAPFILE" -v p="pri=$PRIORITY" '$1 == f && $4 ~ "(^|,)" p "(,|$)" {found=1} END {exit !found}' /etc/fstab; then
  awk -v f="$SWAPFILE" -v opts="$OPTS" '$1 == f {$4 = opts} {print}' /etc/fstab > /etc/fstab.tmp
  chmod 644 /etc/fstab.tmp
  mv /etc/fstab.tmp /etc/fstab
  log "updated $SWAPFILE options in /etc/fstab to $OPTS"
fi

if [[ -n "$SWAPPINESS" ]]; then
  echo "vm.swappiness=$SWAPPINESS" > /etc/sysctl.d/99-swappiness.conf
  sysctl -q vm.swappiness="$SWAPPINESS"
  log "vm.swappiness=$SWAPPINESS (kept in /etc/sysctl.d/99-swappiness.conf)"
fi

swapon --show

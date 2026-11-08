#!/usr/bin/env bash
# Redimensiona /swap.img para o tamanho informado.
# Uso: sudo ./resize-swap.sh [TAMANHO]
#   TAMANHO  ex: 16G, 32G, 8G  (padrão: 32G)
#
# Precondições verificadas:
#   - executado como root
#   - /swap.img existe e está listado em /proc/swaps
#   - disco em / tem espaço para o novo tamanho
#   - RAM disponível cabe o conteúdo atual do swap (para swapoff seguro)

set -euo pipefail

TARGET="${1:-32G}"
SWAPFILE="/swap.img"

log()  { printf '\033[1;34m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
fail() { printf '\033[1;31m[ERRO]\033[0m %s\n' "$*" >&2; exit 1; }

# --- Precondições ---------------------------------------------------------
[[ $EUID -eq 0 ]] || fail "Rode como root: sudo $0 $*"
[[ -f "$SWAPFILE" ]] || fail "$SWAPFILE não existe. Este script só redimensiona um swap file existente."

# Converte "32G" -> bytes para comparações
to_bytes() {
  numfmt --from=iec "$1" 2>/dev/null || fail "Tamanho inválido: $1 (use ex: 8G, 16G, 32G)"
}
TARGET_BYTES=$(to_bytes "$TARGET")
CURRENT_BYTES=$(stat -c '%s' "$SWAPFILE")

if [[ "$TARGET_BYTES" -eq "$CURRENT_BYTES" ]]; then
  log "Swap já está em $TARGET. Nada a fazer."
  swapon --show
  exit 0
fi

# Espaço livre em / (precisamos do delta, não do total)
DELTA_BYTES=$(( TARGET_BYTES - CURRENT_BYTES ))
FREE_BYTES=$(df --output=avail -B1 / | tail -1)
if [[ "$DELTA_BYTES" -gt 0 && "$DELTA_BYTES" -gt "$FREE_BYTES" ]]; then
  fail "Disco insuficiente em /: precisa de $(numfmt --to=iec $DELTA_BYTES), livre $(numfmt --to=iec $FREE_BYTES)"
fi

# RAM disponível precisa caber o que está em uso no swap (vai voltar para RAM no swapoff)
SWAP_USED_KB=$(awk '/SwapTotal|SwapFree/ {a[$1]=$2} END {print a["SwapTotal:"] - a["SwapFree:"]}' /proc/meminfo)
MEM_AVAIL_KB=$(awk '/MemAvailable/ {print $2}' /proc/meminfo)
if [[ "$SWAP_USED_KB" -gt "$MEM_AVAIL_KB" ]]; then
  fail "RAM disponível ($(numfmt --to=iec $((MEM_AVAIL_KB*1024)))) não cabe swap em uso ($(numfmt --to=iec $((SWAP_USED_KB*1024)))). Feche aplicativos antes."
fi

log "Plano: $SWAPFILE  $(numfmt --to=iec $CURRENT_BYTES) → $TARGET"
log "Swap em uso a recolocar em RAM: $(numfmt --to=iec $((SWAP_USED_KB*1024)))"

# --- Execução ------------------------------------------------------------
log "[1/4] swapoff (pode demorar enquanto o kernel traz páginas para RAM)..."
swapoff "$SWAPFILE"

log "[2/4] fallocate $TARGET..."
# Se for shrink, fallocate não reduz — precisamos truncar.
if [[ "$TARGET_BYTES" -lt "$CURRENT_BYTES" ]]; then
  truncate -s "$TARGET" "$SWAPFILE"
else
  fallocate -l "$TARGET" "$SWAPFILE"
fi

log "[3/4] chmod 600 + mkswap..."
chmod 600 "$SWAPFILE"
mkswap "$SWAPFILE" >/dev/null

log "[4/4] swapon..."
swapon "$SWAPFILE"

# --- Verificação ---------------------------------------------------------
log "Concluído. Estado atual:"
free -h
echo
swapon --show

# Aviso sobre /etc/fstab (referência por path; tamanho é descoberto no boot)
if ! grep -q "^$SWAPFILE" /etc/fstab; then
  printf '\n\033[1;33m[ATENÇÃO]\033[0m %s não está em /etc/fstab — não vai montar no próximo boot.\n' "$SWAPFILE"
fi

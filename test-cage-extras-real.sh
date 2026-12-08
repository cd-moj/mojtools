#!/bin/bash
# test-cage-extras-real.sh — a prova NUM JUIZ (bwrap de verdade + a rootfs da jaula) do `-b` de um caminho que a rootfs
# não tem (08/12/2026, compiladores#*-sas: "Can't mkdir parents for /home/moj/rootfs-extras/planners: Read-only file
# system"). O test-cage-extras.sh prova a ORDEM dos argumentos com um bwrap falso; isto prova o efeito no kernel.
#
#   CAGE_ROOT=<rootfs da jaula> bash test-cage-extras-real.sh [<dir do host a bindar>]
#
# Sem argumento: /home/moj/rootfs-extras se existir no host; senão um diretório temporário em $HOME (apagado no fim).
# Sai 0 com "SKIP" sem bwrap de verdade (o fbwrap do Firejail não monta nada), sem CAGE_ROOT, ou quando o caminho já
# existe na rootfs (aí não há o que provar). Confere DENTRO da jaula:
#   1. o diretório bindado aparece e lista;
#   2. o que a rootfs tinha no ancestral (ex.: /home/ubuntu) continua lá — o tmpfs não esconde nada;
#   3. o ancestral NÃO aceita escrita (o --remount-ro pegou; senão o programa do aluno ganharia um tmpfs gravável).
set -u
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
[[ -n "${CAGE_ROOT:-}" && -d "${CAGE_ROOT:-}" ]] || { echo "SKIP: CAGE_ROOT não aponta para a rootfs da jaula"; exit 0; }
bwrap --version 2>/dev/null | grep -qi bubblewrap || { echo "SKIP: sem bwrap de verdade ($(bwrap --version 2>&1 | head -1))"; exit 0; }
echo "bwrap: $(bwrap --version 2>&1 | head -1) · rootfs: $CAGE_ROOT"
echo "/home da rootfs: $(ls -A "$CAGE_ROOT/home" 2>&1 | paste -sd' ' -)"

T="$(mktemp -d)"; MADE=""
trap 'rm -rf "$T"; [[ -n "$MADE" ]] && rm -rf "$MADE"' EXIT
TGT="${1:-}"
if [[ -z "$TGT" ]]; then
  if [[ -d /home/moj/rootfs-extras ]]; then TGT=/home/moj/rootfs-extras
  else TGT="$(mktemp -d "$HOME/cage-extras.XXXXXX")"; MADE="$TGT"; echo marca > "$TGT/marca"; fi
fi
# o caminho LITERAL (o pacote binda o literal; um readlink -f mudaria o destino se rootfs-extras for symlink)
[[ "$TGT" == /* ]] || { echo "FAIL: o destino precisa ser absoluto: $TGT"; exit 1; }
[[ -d "$TGT" ]] || { echo "FAIL: $TGT não é diretório no host"; exit 1; }
[[ -e "$CAGE_ROOT$TGT" ]] && { echo "SKIP: $TGT existe na rootfs (o bind já tinha onde montar)"; exit 0; }
echo "destino: $TGT ($(ls -A "$TGT" | head -5 | paste -sd' ' -))"

PLAN="$(CAGE_LIB_ONLY=1 source "$HERE/cage-run.sh"; cage_extra_mounts "$CAGE_ROOT" "$TGT")"
echo "plano: $(paste -sd'|' - <<<"$PLAN")"
ANC="$(awk '$1 == "tmpfs" {print $2; exit}' <<<"$PLAN")"
[[ -n "$ANC" ]] || { echo "FAIL: o cage-run não acha onde montar o tmpfs (o bind vai falhar como antes)"; exit 1; }
mapfile -t KEEP < <(awk '$1 == "bind" || $1 == "symlink" {print $3}' <<<"$PLAN")

# o script de DENTRO da jaula (valores gravados com %q: o ambiente não é a garantia)
{
  echo '#!/bin/bash'
  printf 'TGT=%q; ANC=%q; KEEP=(' "$TGT" "$ANC"; (( ${#KEEP[@]} )) && printf ' %q' "${KEEP[@]}"; echo ' )'
  cat <<'IN'
o=/tmp/rwdir/out
{
  if ls -A "$TGT" >/dev/null 2>&1; then echo "OK destino lista: $(ls -A "$TGT" | head -5 | paste -sd' ' -)"; else echo "FAIL destino não lista"; fi
  for k in "${KEEP[@]}"; do
    if [[ -e "$k" || -L "$k" ]]; then echo "OK a rootfs mantém $k"; else echo "FAIL sumiu $k"; fi
  done
  if ( : > "$ANC/.cage-extras-w" ) 2>/dev/null; then echo "FAIL $ANC aceitou escrita"; else echo "OK $ANC somente leitura"; fi
} > "$o" 2>&1
IN
} > "$T/inner.sh"; chmod +x "$T/inner.sh"
mkdir -p "$T/w"

[[ -n "${CAGE_REAL_INNER_ONLY:-}" ]] && { echo "$T/inner.sh"; cp "$T/inner.sh" "$CAGE_REAL_INNER_ONLY"; exit 0; }   # teste do gerador
( cd "$HERE" && bash cage-run.sh -w "$T/w" -r "$T/inner.sh" -s "$T/err" -t "$T/tl" -T 10 -B "$T/bt" -b "$TGT" ) >"$T/cage.out" 2>&1
rc=$?
if [[ ! -s "$T/w/out" ]]; then
  echo "FAIL: a jaula não rodou (rc=$rc)"; sed 's/^/  | /' "$T/cage.out" "$T/err" 2>/dev/null | head -20; exit 1
fi
sed 's/^/  /' "$T/w/out"
if grep -q '^FAIL' "$T/w/out"; then echo "RESULT: FAIL"; exit 1; fi
echo "RESULT: ok"

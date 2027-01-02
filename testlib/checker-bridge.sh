#!/bin/bash
# mojtools/testlib/checker-bridge.sh — BRIDGE de um checker TESTLIB PADRÃO para o contrato
# do juiz do MOJ. É a FONTE ÚNICA: o pacote NÃO carrega uma cópia disto, carrega um STUB
# (testlib/compare-stub.sh, instalado como scripts/compare.sh) que chama este arquivo. Assim
# um bug aqui se conserta EM UM LUGAR — e não em cada pacote já empacotado (foi exatamente o
# que aconteceu com o bind do bwrap abaixo: 198 pacotes nasceram com a cópia quebrada).
#
# Uso:  checker-bridge.sh [--pkg <dir do pacote>] <team_output> <answer> <input>
#       sem --pkg: deriva o pacote de $0/.. — COMPAT com o padrão antigo (bridge COPIADA
#       como scripts/compare.sh).
#       checker-bridge.sh --build --pkg <dir do pacote>: só compila e imprime o caminho do binário.
#
# ONDE RODA: o build-and-test chama o compare.sh DENTRO da jaula (compare-cage.sh). A compilação é antes dos testes
# (--build, o g++ também numa jaula); dentro da jaula a ponte recebe o binário pronto em MOJ_CHECKER_BIN. Chamada à mão,
# fora do juiz, ela compila e roda ali mesmo.
#
# O MOJ chama:      compare.sh <team_output> <answer> <input>   -> exit 4=AC 5=AC,PE 6=WA (outros=UE)
# O testlib quer:   checker <input> <team_output> <answer>      -> exit 0=ok 1=wa 2=pe 3=fail
#                                                                  (4=dirt 7=points 8=eof-inesperado)
# ATENÇÃO à semântica: o _pe da testlib ("saída fora do formato esperado/não parseável")
# NÃO é o PE do MOJ/BOCA ("resposta certa, só espaçamento difere" — aceito). _pe da
# testlib é resposta ERRADA => Wrong Answer, SEMPRE (idem _dirt e eof inesperado).
#
# O fonte viaja no pacote (scripts/checker.cpp, testlib PADRÃO — sem -DBOCA_SUPPORT); o
# testlib.h vem VENDORADO no mojtools (testlib/testlib.h; um scripts/testlib.h local, se
# existir, tem precedência). Compila no juiz no 1º julgamento e cacheia o binário FORA de scripts/ (não entra no tl-checksum). Guia de autoria:
# mojtools/docs/checker-testlib.md.
set -u

PKG=""; BUILD=0
[[ "${1:-}" == --build ]] && { BUILD=1; shift; }
[[ "${1:-}" == --pkg ]] && { PKG="${2:?--pkg precisa do diretório do pacote}"; shift 2; }
if (( BUILD )); then [[ -n "$PKG" ]] || { echo "checker-bridge: --build precisa do --pkg"; exit 7; }
else TEAM="${1:?}"; ANS="${2:?}"; IN="${3:?}"; fi
[[ -n "$PKG" ]] || PKG="$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)"   # compat: bridge copiada no pacote

BIN="${MOJ_CHECKER_BIN:-}"
if [[ -z "$BIN" ]]; then
SRC="$PKG/scripts/checker.cpp"
[[ -f "$SRC" ]] || { echo "checker-bridge: scripts/checker.cpp não existe no pacote ($PKG)"; exit 7; }

# testlib.h: override do pacote > vendorado do mojtools (o build-and-test EXPORTA MOJTOOLS_DIR)
MOJTOOLS_DIR="${MOJTOOLS_DIR:-$PWD}"
TESTLIB="$PKG/scripts/testlib.h"
[[ -f "$TESTLIB" ]] || TESTLIB="$MOJTOOLS_DIR/testlib/testlib.h"
[[ -f "$TESTLIB" ]] || { echo "checker-bridge: testlib.h não encontrado (nem em scripts/ nem em $MOJTOOLS_DIR/testlib/)"; exit 7; }

# gcc >= 15: o <bits/stdc++.h> não puxa mais cassert/cstring/cstdint transitivamente, e
# vários checkers do Polygon usam assert()/memset() sem incluir. Sem isto o checker NÃO
# COMPILA num juiz de gcc novo -> exit 7 -> TODO teste vira UE. Inofensivo no gcc antigo.
CFLAGS=(-O2 -std=gnu++17 -include cassert -include cstring -include cstdint)

# Cache do binário FORA de scripts/ (o tl-checksum cobre scripts/*: binário lá dentro
# divergiria o checksum do juiz do do servidor). Chave = fonte + testlib + o COMPILADOR que
# de fato vai compilar: o da rootfs quando ela tem g++ (o caso do juiz), senão o do host.
CACHE="$PKG/.checker-cache"
ROOTFS_CC=""; HOST_CC=""
if [[ -n "${CAGE_ROOT:-}" && -x "$CAGE_ROOT/usr/bin/g++" ]]; then
  ROOTFS_CC="$CAGE_ROOT $(stat -c %Y "$CAGE_ROOT/usr/bin/g++" 2>/dev/null)"
elif command -v g++ >/dev/null 2>&1; then
  HOST_CC="$(g++ --version 2>/dev/null)"
else
  echo "checker-bridge: nenhum g++ disponível (host sem g++ e sem CAGE_ROOT com toolchain)"; exit 7
fi
HASH="$(cat "$SRC" "$TESTLIB" <([[ -n "$HOST_CC" ]] && printf '%s\n' "$HOST_CC") <(printf '%s\n' "$ROOTFS_CC") \
        2>/dev/null | sha256sum | cut -c1-16)"
BIN="$CACHE/checker.$HASH"

# _gpp <saída> — compila numa jaula que só tem o compilador, o fonte e a testlib; TUDO entra SOB /tmp (o --tmpfs): a
# rootfs é montada READ-ONLY em / e o bwrap não cria ponto de montagem nela ("Can't mkdir parents for /…/pkg"). Com a
# rootfs o binário é ESTÁTICO; com o g++ do host, dinâmico (roda com as bibliotecas do host). O teto de tempo é da
# compilação (macro/template sem fim); sem bwrap (máquina do autor) compila direto.
_gpp(){
  local -a raiz st=()
  if [[ -n "$ROOTFS_CC" ]]; then raiz=(--ro-bind "$CAGE_ROOT" /); st=(-static)
  elif command -v bwrap >/dev/null 2>&1; then
    raiz=(--ro-bind /usr /usr --ro-bind /etc /etc)
    local d; for d in /lib /lib64 /bin /sbin; do [[ -e "$d" ]] && raiz+=(--ro-bind "$d" "$d"); done
  else g++ "${CFLAGS[@]}" -o "$1/checker" "$SRC" -I "$(dirname "$TESTLIB")"; return; fi
  timeout -k 2 120 bwrap --die-with-parent --unshare-all "${raiz[@]}" --dev /dev --proc /proc --tmpfs /tmp \
    --clearenv --setenv PATH /usr/bin:/bin --setenv TMPDIR /tmp ${LANG:+--setenv LANG "$LANG"} \
    --ro-bind "$SRC" /tmp/checker.cpp --ro-bind "$TESTLIB" /tmp/testlib.h --bind "$1" /tmp/out --chdir /tmp \
    /usr/bin/g++ "${CFLAGS[@]}" "${st[@]}" -o /tmp/out/checker /tmp/checker.cpp -I /tmp
}

if [[ ! -f "$BIN" || ! -x "$BIN" || -L "$BIN" ]]; then
  # o cache fica no pacote: só vale diretório e trava de verdade, nunca um link
  [[ -L "$CACHE" || -L "$CACHE/.lock" ]] && { echo "checker-bridge: .checker-cache do pacote não pode ser um link"; exit 7; }
  mkdir -p "$CACHE" 2>/dev/null
  [[ -d "$CACHE" ]] || { echo "checker-bridge: não deu para criar $CACHE (na jaula do comparador o pacote é somente leitura: o checker se compila antes dos testes, no compare-cage.sh prepare)"; exit 7; }
  # LOCK (fd LOCAL ao bloco — nada de `exec 9>…`, que mexeria no shell inteiro): o juiz roda
  # vários slots em paralelo e a 1ª submissão de cada um cai aqui junto; sem trava, um apagaria
  # (find -delete) o binário que o outro acabou de gravar.
  {
    flock 9 2>/dev/null || true
    if [[ ! -f "$BIN" || ! -x "$BIN" || -L "$BIN" ]]; then       # rechecar: outro slot pode ter compilado
      find "$CACHE" -mindepth 1 -maxdepth 1 -name 'checker.*' -exec rm -rf {} + 2>/dev/null   # versões antigas
      NOVO="$(mktemp -d "$CACHE/novo.XXXXXX")" || { echo "checker-bridge: sem escrita em $CACHE"; exit 7; }
      if ! _gpp "$NOVO" > "$NOVO.log" 2>&1 || [[ ! -f "$NOVO/checker" ]]; then
        echo "checker-bridge: falha ao compilar o checker (g++ ${ROOTFS_CC:+da rootfs $CAGE_ROOT}${HOST_CC:+do host}):"
        head -c 65536 "$NOVO.log"; rm -rf "$NOVO" "$NOVO.log"; exit 7
      fi
      chmod 755 "$NOVO/checker" && mv -fT "$NOVO/checker" "$BIN"; rm -rf "$NOVO" "$NOVO.log"
    fi
  } 9>"$CACHE/.lock"
fi
[[ -x "$BIN" ]] || { echo "checker-bridge: binário do checker não foi produzido ($BIN)"; exit 7; }
fi
(( BUILD )) && { printf '%s\n' "$BIN"; exit 0; }

# executa na interface PADRÃO do testlib; a mensagem do checker (stderr) vai p/ o log .compare
"$BIN" "$IN" "$TEAM" "$ANS"; rc=$?
case "$rc" in
  0)     exit 4 ;;   # _ok                        -> Accepted
  1|2|4|8) exit 6 ;; # _wa/_pe/_dirt/eof          -> Wrong Answer (o _pe da testlib é
                     #   "formato inválido/não parseável" = resposta errada; não confundir
                     #   com o AC,PE do MOJ, que é exclusivo do comparador diff default)
  3) echo "checker-bridge: checker devolveu _fail (rc=3) — gabarito/checker inválido"; exit 7 ;;
  7) echo "checker-bridge: checker devolveu _points (rc=7) — parcial por checker NÃO é suportado (use grupos em tests/score)"; exit 7 ;;
  *) echo "checker-bridge: exit inesperado do checker (rc=$rc)"; exit 7 ;;
esac

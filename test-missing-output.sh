#!/bin/bash
# test-missing-output.sh — saída esperada AUSENTE = VAZIA no build-and-test.sh (16/12/2026).
#
# O carimbo do pacote (tl-checksum.sh) sempre tratou tests/output vazio ≡ ausente, mas o compare saía 43 (Judge Error)
# quando o arquivo faltava: o `xor` perdeu num push a saída vazia do teste N=0, e um juiz que tinha o pacote sem o
# arquivo no cache seguiu dando UE depois do conserto, porque a versão do pacote era a mesma. Agora o juiz compara com
# uma saída vazia — o mesmo julgamento do arquivo vazio presente.
#
# Roda o build-and-test.sh REAL (compare.sh padrão real) numa cópia do mojtools com um cage-run.sh FALSO que devolve a
# própria entrada como saída. Sem jaula, sem rede. `make test-missing-output`.
set -u
MT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: ${DBG:0:300}"; ((fail++)); fi; }

H="$W/mt"; mkdir -p "$H"
cp "$MT"/build-and-test.sh "$MT"/compare-cage.sh "$MT"/gen-report.sh "$MT"/lang-canon.sh "$MT"/score-summary.sh "$MT"/tl-methods.sh "$H"/
cp -r "$MT"/lang "$H"/lang
cat > "$H/cage-run.sh" <<'EOF'
#!/bin/bash
IN=""; OUT=""; TLOG=""; RW=""; SERR=""; BW=""
while (( $# )); do case "$1" in
  -i) IN="$2"; shift 2;; -o) OUT="$2"; shift 2;; -t) TLOG="$2"; shift 2;; -w) RW="$2"; shift 2;;
  -s) SERR="$2"; shift 2;; -B) BW="$2"; shift 2;; -T|-r|-d|-R|-M|-b|-S|-U|-C) shift 2;; *) shift;; esac; done
[[ -n "$BW" ]] && : > "$BW"; [[ -n "$SERR" ]] && : > "$SERR"
if [[ -n "$RW" && -z "$IN" ]]; then echo "BIN=sol" > "$OUT"; : > "$TLOG"; exit 0; fi   # compilação
cat "$IN" > "$OUT"                                                                       # a "solução" ecoa a entrada
printf 'real 0.05\nuser 0\nsys 0\nres 100\ncpu 99%%\n' > "$TLOG"
exit 0
EOF
chmod +x "$H/cage-run.sh"

# pacote: cada argumento é <nome>=<entrada>=<saída esperada | AUSENTE>
mkpkg(){
  P="$W/pkg"; rm -rf "$P"; mkdir -p "$P/tests/input" "$P/tests/output"
  printf 'ULIMITS[-u]=%s\nRUNALL=y\n' "$(ulimit -Hu)" > "$P/conf"
  local t n i o
  for t in "$@"; do IFS='=' read -r n i o <<<"$t"
    printf '%s' "$i" > "$P/tests/input/$n"
    [[ "$o" == AUSENTE ]] || printf '%s' "$o" > "$P/tests/output/$n"
  done
  printf 'TL[c]=1\nTL[default]=1\n' > "$P/tl"
  printf 'int main(){return 0;}\n' > "$W/sol.c"
}
run(){ # [env…] a mais (ex.: a calibração)
  local out; out="$(cd "$H" && env MOJ_PARALLEL=1 "$@" bash build-and-test.sh c "$W/sol.c" "$P" y 2>"$W/err")"
  WB="$(head -n1 <<<"$out")"; FIN="$(tail -n1 <<<"$out")"; TR="$WB/run-trace.log"
  DBG="FIN=$FIN | trace: $(grep -E '^EXECTIME' "$TR" 2>/dev/null | tr '\n' ' ') | err: $(tail -3 "$W/err" | tr '\n' ' ')"
}
code(){ grep -E "^EXECTIME $1 " "$TR" | awk '{print $4}'; }

echo "== saída esperada vazia PRESENTE (a referência) =="
mkpkg "t0==" "t1=7=7"
run
ck "Accepted,100p"                                        '[[ "$FIN" == "Accepted,100p" ]]'

echo "== saída esperada vazia AUSENTE: o mesmo julgamento (era Judge Error) =="
mkpkg "t0==AUSENTE" "t1=7=7"
run
ck "Accepted,100p (o compare viu uma saída VAZIA)"        '[[ "$FIN" == "Accepted,100p" ]]'
ck "t0: AC"                                               '[[ "$(code t0)" == AC ]]'
ck "o run-trace avisa qual teste ficou sem a saída"     'grep -q "AVISO: sem tests/output/t0" "$TR"'
ck "o pacote não foi tocado (nada criado em tests/output)" '[[ ! -e "$P/tests/output/t0" ]]'

echo "== saída AUSENTE e a solução imprime algo: Wrong Answer, não Judge Error =="
mkpkg "t0=x=AUSENTE" "t1=7=7"
run
ck "t0: WA"                                               '[[ "$(code t0)" == WA ]]'
ck "nenhum UE no trace"                                   '! grep -qE "^EXECTIME [^ ]+ [^ ]+ UE" "$TR"'

echo "== na CALIBRAÇÃO (o compare também roda pelo outro método): o mesmo julgamento =="
mkpkg "t0==AUSENTE" "t1=7=7"
printf 'declare -A TLKATTIS\nTL[c]=1\nTL[default]=1\nTLKATTIS[c]=1\nTLKATTIS[default]=1\n' > "$P/tl"
run MOJ_CALIBRATING=1 MOJ_CALIB_ALT=1
ck "Accepted,100p na calibração"                          '[[ "$FIN" == "Accepted,100p" ]]'
ck "veredicto alternativo: t0 AC (e não UE)"              'grep -q "^VERDICTALT\[t0\]=AC" "$WB/log.verdictalt" && ! grep -q "=UE" "$WB/log.verdictalt"'

echo "RESULT: $pass passed, $fail failed"
(( fail == 0 ))

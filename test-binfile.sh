#!/bin/bash
# test-binfile.sh — o binfile.sh (o canal do build-and-test.sh para dentro da jaula) é sempre um arquivo novo, qualquer que
# seja o que a compilação tenha deixado com esse nome no diretório dela (31/12/2026).
#
# Roda o build-and-test.sh REAL numa cópia do mojtools com um cage-run.sh FALSO, que na compilação deixa um binfile.sh e na
# execução devolve o BIN que recebeu. Sem jaula, sem rede. `make test-binfile`.
set -u
MT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
W="$(mktemp -d)"; trap 'rm -rf "${W:?}"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: [$V]"; ((fail++)); fi; }

H="$W/mt"; mkdir -p "$H" "$W/pkg/tests/input" "$W/pkg/tests/output" "$W/dir"
cp "$MT"/{build-and-test,compare-cage,gen-report,lang-canon,score-summary,tl-methods}.sh "$H"/; cp -r "$MT/lang" "$H/lang"
cat > "$H/cage-run.sh" <<'SH'
#!/bin/bash
IN=""; OUT=""; TLOG=""; RW=""; SERR=""; BW=""; D=""
while (( $# )); do case "$1" in
  -i) IN="$2"; shift 2;; -o) OUT="$2"; shift 2;; -t) TLOG="$2"; shift 2;; -w) RW="$2"; shift 2;; -d) D="$2"; shift 2;;
  -s) SERR="$2"; shift 2;; -B) BW="$2"; shift 2;; -T|-r|-R|-M|-b|-S|-U|-C) shift 2;; *) shift;; esac; done
[[ -n "$BW" ]] && : > "$BW"; [[ -n "$SERR" ]] && : > "$SERR"
if [[ -n "$RW" && -z "$IN" ]]; then
  echo "BIN=sol" > "$OUT"; : > "$TLOG"
  case "$DEIXA" in
    link)    ln -s "$ALVO" "$RW/binfile.sh";;
    arquivo) echo "BIN=outro" > "$RW/binfile.sh"; chmod 444 "$RW/binfile.sh";;
  esac
  exit 0
fi
( source "$D/binfile.sh"; echo "$BIN" ) > "$OUT"
printf 'real 0.05\nuser 0\nsys 0\nres 100\ncpu 99%%\n' > "$TLOG"
SH
chmod +x "$H/cage-run.sh"
printf 'ULIMITS[-u]=%s\n' "$(ulimit -Hu)" > "$W/pkg/conf"; echo 'TL[default]=1' > "$W/pkg/tl"
echo x > "$W/pkg/tests/input/1"; echo sol > "$W/pkg/tests/output/1"; echo 'int main(){}' > "$W/sol.c"
export ALVO="$W/alvo"
julga(){ echo intacto > "$ALVO"; V="$(cd "$H" && DEIXA="$1" TMPDIR="$W/dir" bash ./build-and-test.sh c "$W/sol.c" "$W/pkg" n 2>/dev/null | tail -n1)"; }

julga nada;    ck "nada com esse nome: o BIN chega ao run"        '[[ "$V" == Accepted* ]]'
julga link;    ck "um link: o alvo dele fica como estava"         '[[ "$(cat "$ALVO")" == intacto ]]'
               ck "um link: o BIN chega ao run"                   '[[ "$V" == Accepted* ]]'
julga arquivo; ck "um arquivo só leitura: vale o do julgamento"   '[[ "$V" == Accepted* ]]'
echo; echo "RESULT: $pass passed, $fail failed"; (( fail == 0 ))

#!/bin/bash
# test-spim-ascii.sh — o fonte SPIM chega à jaula só com ASCII (16/12/2026).
#
# O spim 8.0 da rootfs (Ubuntu noble) TRAVA com dois ou mais bytes ≥0x80 seguidos no fonte (todo acento UTF-8), em
# qualquer locale — sondado num juiz. O build-and-test.sh troca cada byte ≥0x80 da CÓPIA de trabalho por "?" e avisa
# no run-trace; o arquivo do aluno não muda, e as outras linguagens não são tocadas.
#
# Roda o build-and-test.sh REAL numa cópia do mojtools com um cage-run.sh FALSO (sem jaula, sem spim): a "execução"
# devolve a entrada como saída. O que se confere é a cópia de trabalho ($WB/cagefiles/). `make test-spim-ascii`.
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
cat "$IN" > "$OUT"
printf 'real 0.05\nuser 0\nsys 0\nres 100\ncpu 99%%\n' > "$TLOG"
exit 0
EOF
chmod +x "$H/cage-run.sh"

P="$W/pkg"; mkdir -p "$P/tests/input" "$P/tests/output"
printf 'ULIMITS[-u]=%s\n' "$(ulimit -Hu)" > "$P/conf"
printf '7\n' > "$P/tests/input/t1"; printf '7\n' > "$P/tests/output/t1"
printf 'TL[spim]=1\nTL[c]=1\nTL[default]=1\n' > "$P/tl"

# run <linguagem> <arquivo-fonte>
run(){
  local out; out="$(cd "$H" && env MOJ_PARALLEL=1 bash build-and-test.sh "$1" "$2" "$P" y 2>/dev/null)"
  WB="$(head -n1 <<<"$out")"; FIN="$(tail -n1 <<<"$out")"; TR="$WB/run-trace.log"
  CP="$WB/cagefiles/$(basename "$2")"
  DBG="FIN=$FIN | cópia: $(od -An -c "$CP" 2>/dev/null | tr -s ' \n' ' ' | cut -c1-160)"
}
hi(){ LC_ALL=C tr -d '\000-\177' < "$1" | wc -c; }

echo "== fonte .spim com acento (comentário e string) =="
printf '\t.data\nmsg:\t.asciiz "ol\xc3\xa1\\n"\n\t.text\n# coment\xc3\xa1rio: a\xc3\xa7\xc3\xa3o\nmain:\n\tli $v0, 10\n\tsyscall\n' > "$W/sol.spim"
ORIG="$(md5sum < "$W/sol.spim")"
run spim "$W/sol.spim"
ck "a cópia de trabalho não tem byte ≥0x80"                '[[ -f "$CP" && "$(hi "$CP")" -eq 0 ]]'
ck "cada byte virou um \"?\" (mesmo tamanho; \"ol??\", \"a????o\")" '[[ "$(wc -c < "$CP")" -eq "$(wc -c < "$W/sol.spim")" ]] && grep -q "ol??" "$CP" && grep -q "a????o" "$CP"'
ck "o run-trace avisa quantos bytes"                       'grep -q "AVISO: 8 byte(s) fora do ASCII" "$TR"'
ck "o arquivo do aluno não mudou"                          '[[ "$(md5sum < "$W/sol.spim")" == "$ORIG" ]]'
ck "o julgamento seguiu (Accepted)"                        '[[ "$FIN" == "Accepted,100p" ]]'

echo "== fonte .spim só ASCII: intocado, sem aviso =="
printf '\t.text\n# comentario\nmain:\n\tli $v0, 10\n\tsyscall\n' > "$W/b.spim"
run spim "$W/b.spim"
ck "a cópia é idêntica ao original"                        'cmp -s "$CP" "$W/b.spim"'
ck "sem aviso no run-trace"                                '! grep -q "fora do ASCII" "$TR"'

echo "== outra linguagem com acento: intocada =="
printf '// coment\xc3\xa1rio\nint main(){return 0;}\n' > "$W/sol.c"
run c "$W/sol.c"
ck "a cópia .c mantém os bytes"                            'cmp -s "$CP" "$W/sol.c"'
ck "sem aviso no run-trace"                                '! grep -q "fora do ASCII" "$TR"'

echo "RESULT: $pass passed, $fail failed"
(( fail == 0 ))

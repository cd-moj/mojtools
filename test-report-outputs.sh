#!/bin/bash
# test-report-outputs.sh — o report.html mostra a SAÍDA DO PROGRAMA e a SAÍDA ESPERADA nos testes que falharam
# (17/12/2026; pedido do Daniel Saad: com checker o log só trazia a mensagem dele), e o título do painel do compare
# segue o tipo da comparação (COMPARE_KIND do report.env). build-and-test.sh REAL, cage-run FALSO; os pacotes de
# checker e de interativo saem dos instaladores de verdade (install-checker.sh / install-interactive.sh).
#   uso: bash test-report-outputs.sh      (make test-report-outputs)
set -u
MT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
W="$(mktemp -d)"; WBS=()   # os workdirs do build-and-test (mktemp -d dele) saem junto
trap 'rm -rf "$W" "${WBS[@]}"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: ${DBG:0:300}"; ((fail++)); fi; }

H="$W/mt"; mkdir -p "$H/testlib"
export MOJ_ROOTFS_EXTRAS=/nao/existe   # a camada extra se monta por uma função do cage-run.sh, que aqui é falso
cp "$MT"/build-and-test.sh "$MT"/compare-cage.sh "$MT"/gen-report.sh "$MT"/lang-canon.sh "$MT"/score-summary.sh "$MT"/tl-methods.sh "$H"/
cp -r "$MT"/lang "$H"/lang
cp -r "$MT"/interactive "$H"/interactive
cp "$MT"/testlib/install-checker.sh "$MT"/testlib/compare-stub.sh "$H"/testlib/   # o smoke do instalador usa a bridge falsa
# a bridge FALSA: a mensagem começa com "- " (o difffmt a pintaria como linha de diff)
cat > "$H/testlib/checker-bridge.sh" <<'EOF'
#!/bin/bash
[[ "$1" == --build ]] && { echo "$0"; exit 0; }   # a compare-cage.sh pede o binário antes dos testes
shift 2   # --pkg <dir>
if cmp -s "$1" "$2"; then echo "ok answer is correct"; exit 4; fi
printf -- "- wrong answer: esperado '%s', lido '%s'\n" "$(head -c 20 "$2")" "$(head -c 20 "$1")"; exit 6
EOF
chmod +x "$H/testlib/checker-bridge.sh"
# a jaula FALSA ecoa a entrada; pelo NOME do teste: xtle = TLE (imprime "parcial" antes), xrte = RE (exit 139, imprime
# "antes" antes), xnada = não imprime nada,
# xlixo = bytes que não são UTF-8 + HTML hostil, xnul = bytes NUL (o diff o vê como binário), xacento = 3000 "á" (o
# teto corta no meio de um)
cat > "$H/cage-run.sh" <<'EOF'
IN=""; OUT=""; TLOG=""; RW=""; SERR=""; BW=""
while (( $# )); do case "$1" in
  -i) IN="$2"; shift 2;; -o) OUT="$2"; shift 2;; -t) TLOG="$2"; shift 2;; -w) RW="$2"; shift 2;;
  -s) SERR="$2"; shift 2;; -B) BW="$2"; shift 2;; -T|-r|-d|-R|-M|-b|-S|-U|-C) shift 2;; *) shift;; esac; done
[[ -n "$BW" ]] && : > "$BW"; [[ -n "$SERR" ]] && : > "$SERR"
if [[ -n "$RW" && -z "$IN" ]]; then echo "BIN=sol" > "$OUT"; : > "$TLOG"; exit 0; fi   # compilação
name="$(basename "$IN")"; real=0.05; rc=0
case "$name" in
  *xtle*)    echo parcial > "$OUT"; real=9 ;;
  *xrte*)    echo antes > "$OUT"; rc=139 ;;
  *xnada*)   : > "$OUT" ;;
  *xlixo*)   printf 'antes\n\377\376\303(</pre><script>alert(1)</script>\ndepois\n' > "$OUT" ;;
  *xnul*)    printf 'a\000\000b\n' > "$OUT" ;;
  *xacento*) for _ in $(seq 3000); do printf 'á'; done > "$OUT"; echo >> "$OUT" ;;
  *)         cat "$IN" > "$OUT" ;;
esac
printf 'real %s\nuser 0\nsys 0\nres 100\ncpu 99%%\n' "$real" > "$TLOG"
exit "$rc"
EOF
chmod +x "$H/cage-run.sh"

# pacote: cada argumento é <nome>=<entrada>=<saída esperada>
mkpkg(){
  P="$W/pkg"; rm -rf "$P"; mkdir -p "$P/tests/input" "$P/tests/output"
  printf 'ULIMITS[-u]=%s\nRUNALL=y\n' "$(ulimit -Hu)" > "$P/conf"
  local t n i o
  for t in "$@"; do IFS='=' read -r n i o <<<"$t"
    printf '%s' "$i" > "$P/tests/input/$n"; printf '%s' "$o" > "$P/tests/output/$n"
  done
  printf 'TL[c]=1\nTL[default]=1\n' > "$P/tl"
  printf 'int main(){return 0;}\n' > "$W/sol.c"
}
run(){ # [env…] a mais
  local out; out="$(cd "$H" && env MOJ_PARALLEL=1 "$@" bash build-and-test.sh c "$W/sol.c" "$P" y 2>"$W/err")"
  WB="$(head -n1 <<<"$out")"; R="$WB/report.html"; E="$WB/report.env"; [[ -d "$WB" ]] && WBS+=("$WB")
  DBG="FIN=$(tail -n1 <<<"$out") | env: $(grep COMPARE_KIND "$E" 2>/dev/null) | err: $(tail -3 "$W/err" | tr '\n' ' ')"
}
kind(){ ( source "$E" 2>/dev/null; echo "${COMPARE_KIND:-}" ); }
# o trecho do report de UM teste (do id dele até o próximo)
sec(){ awk -v id="id=\"test-$1\"" 'index($0,id){p=1} p&&/id="test-/&&!index($0,id){exit} p' "$R"; }
has(){ sec "$1" | grep -qF -- "$2"; }
# o TEXTO do bloco recolhido "<título>" do teste $1 (até o </details> dele), sem as tags
blk(){ sec "$1" | awk -v t="<summary>$2</summary>" 'index($0,t){p=1} p{print} p&&/<\/details>/{exit}' | sed 's/<[^>]*>//g'; }
utf8_ok(){ ! grep -q 'not UTF-8' "$WB/gen-report.err" 2>/dev/null && iconv -f UTF-8 -t UTF-8 "$R" >/dev/null 2>&1 \
           && grep -q 'Resultados por teste' "$R"; }

echo "== diff (o compare padrão): as duas saídas nos testes que falharam =="
mkpkg "t1ok=5=5" "t2wa=7=9" "t3xtle=1=1" "t4xnada=1=1" "t5xrte=1=1"
run
ck "COMPARE_KIND=diff"                                      '[[ "$(kind)" == diff ]]'
ck "t2wa: painel Diff de sempre"                            'has t2wa "Diff (esperado × obtido)"'
ck "t2wa: Saída do programa = 7"                            'blk t2wa "Saída do programa" | grep -qx "7"'
ck "t2wa: Saída esperada = 9"                               'blk t2wa "Saída esperada" | grep -qx "9"'
ck "t1ok (AC): sem os blocos de saída"                      '! has t1ok "Saída do programa" && ! has t1ok "Saída esperada"'
ck "t3xtle: a saída parcial do programa aparece"            'blk t3xtle "Saída do programa" | grep -qx "parcial"'
ck "t3xtle: a esperada NÃO (o compare não rodou no TLE)"    '! has t3xtle "Saída esperada"'
ck "t5xrte: RE, a saída do programa sim, a esperada não"  '[[ "$(grep -o "VERDICT\[t5xrte\]=[A-Z_]*" "$WB/log.verdictall")" == *=RE* ]] && blk t5xrte "Saída do programa" | grep -qx "antes" && ! has t5xrte "Saída esperada"'
ck "t4xnada: a saída vazia diz (vazia)"                     'blk t4xnada "Saída do programa" | grep -qF "(vazia)"'
ck "report em UTF-8 (sem fallback latin1)"                  'utf8_ok'

echo "== checker testlib (install-checker.sh): mensagem do corretor + as duas saídas =="
mkpkg "t1ok=5=5" "t2wa=7=9"
printf '// checker de mentira: o juiz do teste usa a bridge falsa\n' > "$W/checker.cpp"
bash "$H/testlib/install-checker.sh" "$P" "$W/checker.cpp" >/dev/null 2>"$W/ic.err"; icrc=$?
ck "install-checker.sh (o de verdade, com a bridge falsa) passa" '(( icrc == 0 ))'
run
ck "COMPARE_KIND=checker"                                   '[[ "$(kind)" == checker ]]'
ck "t2wa: painel Mensagem do corretor, nada de Diff"        'has t2wa "Mensagem do corretor" && ! has t2wa "Diff (esperado"'
ck "a mensagem não é pintada como diff"                     'has t2wa "wrong answer: esperado" && ! sec t2wa | grep -q "d-old"'
ck "t2wa: Saída do programa = 7 e Saída esperada = 9"      'blk t2wa "Saída do programa" | grep -qx "7" && blk t2wa "Saída esperada" | grep -qx "9"'
ck "t1ok (AC): mensagem sim, saídas não"                    'has t1ok "Mensagem do corretor" && ! has t1ok "Saída do programa"'

echo "== interativo (install-interactive.sh): sem as saídas (o team_output é a linha do árbitro) =="
mkpkg "t1wa=WRONG foi mal=x"
printf '#!/bin/bash\necho OK >&2\n' > "$W/arbitro.sh"
bash "$MT/interactive/install-interactive.sh" "$P" "$W/arbitro.sh" >/dev/null 2>&1
run
ck "COMPARE_KIND=interactive"                               '[[ "$(kind)" == interactive ]]'
ck "sem Saída do programa / esperada"                       '! grep -q "Saída do programa\|Saída esperada" "$R"'
ck "painel Mensagem do árbitro"                             'grep -q "Mensagem do árbitro" "$R"'
echo "== árbitro pronto (scripts/arbitro, sem extensão) com compare próprio: ainda é interativo =="
mkpkg "t1=1=2"; mkdir -p "$P/scripts"; printf '#!/bin/bash\n' > "$P/scripts/arbitro"
printf '#!/bin/bash\necho "Wrong Answer: x"; exit 6\n' > "$P/scripts/compare.sh"; chmod +x "$P/scripts/arbitro" "$P/scripts/compare.sh"
run
ck "COMPARE_KIND=interactive"                               '[[ "$(kind)" == interactive ]]'

echo "== compare próprio do pacote =="
mkpkg "t1wa=7=9"; mkdir -p "$P/scripts"
printf '#!/bin/bash\necho "- valores diferentes"; exit 6\n' > "$P/scripts/compare.sh"; chmod +x "$P/scripts/compare.sh"
run
ck "COMPARE_KIND=custom"                                    '[[ "$(kind)" == custom ]]'
ck "painel Saída da comparação, sem pintar"                 'has t1wa "Saída da comparação" && ! sec t1wa | grep -q "d-old"'
ck "as duas saídas"                                         'blk t1wa "Saída do programa" | grep -qx "7" && blk t1wa "Saída esperada" | grep -qx "9"'
echo "== cópia do compare do BOCA no pacote: é diff =="
mkpkg "t1wa=7=9"; mkdir -p "$P/scripts"; cp "$MT/lang/compare.sh" "$P/scripts/compare.sh"
run
ck "COMPARE_KIND=diff"                                      '[[ "$(kind)" == diff ]]'

echo "== bytes hostis na saída (e, no diff, no -log.compare): o report segue UTF-8 e escapado =="
mkpkg "t1xlixo=1=1" "t2xacento=1=1" "t3xnul=1=1"
run REPORT_OUT_MAX_BYTES=2049
ck "nenhum aviso de latin1; acentos do report intactos"     'utf8_ok && grep -q "Saída do programa" "$R"'
ck "o -log.compare tinha mesmo o byte inválido"             '! iconv -f UTF-8 -t UTF-8 "$WB/t1xlixo-log.compare" >/dev/null 2>&1'
ck "o texto depois do lixo continua lá"                     'blk t1xlixo "Saída do programa" | grep -qx "depois"'
ck "<script> do programa escapado"                          '! grep -q "<script>alert" "$R" && grep -q "&lt;script&gt;alert" "$R"'
ck "o teto (2049 B) cortou no meio de um á e avisou"        'blk t2xacento "Saída do programa" | grep -qF "truncado: mostrando 2 KB"'
ck "sem NUL no report; o texto em volta do NUL fica"       '! grep -qaP "\\x00" "$R" && blk t3xnul "Saída do programa" | grep -qx "ab"'

echo "== teto de testes: só os primeiros REPORT_OUT_MAX_TESTS que falharam ganham as saídas =="
mkpkg "t1=1=a" "t2=2=b" "t3=3=c"
run REPORT_OUT_MAX_TESTS=2
ck "t1 e t2 com as saídas"                                  'has t1 "Saída do programa" && has t2 "Saída do programa"'
ck "t3 sem elas, com o aviso"                               '! has t3 "Saída do programa" && has t3 "Saídas não mostradas"'

echo "== sem pandoc (o fallback em awk): os mesmos blocos, em UTF-8 =="
mkdir -p "$W/nopandoc"; printf '#!/bin/sh\nexit 1\n' > "$W/nopandoc/pandoc"; chmod +x "$W/nopandoc/pandoc"
mkpkg "t1xlixo=1=1" "t2wa=7=9"
run PATH="$W/nopandoc:$PATH"
ck "o fallback rodou"                                       'grep -q "pandoc falhou" "$WB/run-trace.log"'
ck "Saída do programa e esperada no fallback"               'blk t2wa "Saída do programa" | grep -qx "7" && blk t2wa "Saída esperada" | grep -qx "9"'
ck "fallback em UTF-8 válido, script escapado"              'iconv -f UTF-8 -t UTF-8 "$R" >/dev/null 2>&1 && ! grep -q "<script>alert" "$R"'

echo "== report.env antigo (sem COMPARE_KIND): o painel de sempre, e as saídas =="
mkpkg "t1wa=7=9"
run
sed -i '/^COMPARE_KIND=/d' "$E"; rm -f "$R"; bash "$H/gen-report.sh" "$WB" 2>/dev/null
ck "Diff de sempre + Saída do programa"                     'has t1wa "Diff (esperado × obtido)" && blk t1wa "Saída do programa" | grep -qx "7"'

echo "RESULT: $pass passed, $fail failed"
(( fail == 0 ))

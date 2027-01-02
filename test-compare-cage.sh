#!/bin/bash
# test-compare-cage.sh — o COMPARADOR do pacote na jaula (compare-cage.sh, testlib/checker-bridge.sh --build e a chamada no
# build-and-test.sh). bwrap DE VERDADE; o cage-run.sh do julgamento de ponta a ponta é FALSO (devolve a entrada como saída).
# Rode com CAGE_ROOT=<rootfs nova>, com uma rootfs sem as ferramentas e sem CAGE_ROOT: as três formas têm de passar.
# Regra testada: o comparador só enxerga os programas da rootfs, o próprio pacote e os três arquivos, tudo somente
# leitura; não tem rede nem o ambiente do juiz; passar de um teto, ou não sair com 4/5/6, é UE.
set -u
MT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v bwrap >/dev/null && bwrap --ro-bind / / --unshare-all true 2>/dev/null \
  || { echo "PULADO: sem bwrap que funcione aqui"; exit 0; }
W="$(mktemp -d)"; X="$(mktemp -d "$HOME/.moj-compare-extra.XXXXXX")"; trap 'rm -rf "$W" "$X"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then ((pass++)); echo "  ok: $1"; else ((fail++)); echo "  FAIL: $1 :: rc=${RC:-} log: $(head -c 300 "$W/log" 2>/dev/null | tr '\n' '|')"; fi; }
novo(){ # <nome> — pacote com um teste; o corpo do compare.sh vem no stdin
  P="$W/$1"; mkdir -p "$P/scripts" "$P/tests/input" "$P/tests/output"; echo 3 > "$P/tests/input/t1"; echo 7 > "$P/tests/output/t1"
  { echo '#!/bin/bash'; cat; } > "$P/scripts/compare.sh"; chmod +x "$P/scripts/compare.sh"; }
prep(){ J="$P.jaula"; rm -rf "$J"; DIRETO="$(bash "$MT/compare-cage.sh" prepare "$P/scripts/compare.sh" "$P" "$J" 2> "$W/prep.err")"; }
cmpr(){ bash "$MT/compare-cage.sh" run "$J" "$W/t1-team_output" "$P/tests/output/t1" "$P/tests/input/t1" > "$W/log" 2>&1; RC=$?; }
echo 7 > "$W/t1-team_output"; echo SEGREDO-DO-JUIZ > "$W/token"
export MOJ_COMPARE_TL=10 TMPDIR="$W"   # os diretórios de trabalho do julgamento saem com o resto

echo "== contrato: 4, 5 e 6 passam; o resto é UE =="
novo rc <<<'echo "na saida"; echo "no erro" >&2; exit "$(cat "$1")"'; prep
for v in 4 5 6; do echo $v > "$W/t1-team_output"; cmpr; ck "exit $v chega como $v" "[[ \$RC == $v ]]"; done
ck "stdout e stderr do comparador no log, e mais nada" '[[ "$(cat "$W/log")" == $'"'na saida\nno erro'"' ]]'
for v in 0 1 7 43 104 105 106; do echo $v > "$W/t1-team_output"; cmpr; ck "exit $v não vira veredicto" '(( RC < 4 || RC > 6 ))'; done
echo 7 > "$W/t1-team_output"
J="$W/nao-montada"; cmpr; ck "jaula não montada = UE" '[[ $RC == 7 ]]'

echo "== o que o comparador alcança =="
novo vizinho <<<'echo outro-problema'
novo olha <<EOF
echo "caminhos: \$1 \$2 \$3"
for f in "$W/token" "$W/vizinho/scripts/compare.sh" "$HOME/.bashrc" "$MT/build-and-test.sh"; do [[ -e "\$f" ]] && echo "VE \$f"; done
[[ -n "\$(ls -A /etc/ssh 2>/dev/null)" ]] && echo "VE /etc/ssh"
[[ -s /etc/hostname && "\$(cat /etc/hostname)" == "$(cat /etc/hostname 2>/dev/null)" ]] && echo "VE o nome do juiz"
[[ -n "\${SEGREDO_NO_AMBIENTE:-}" ]] && echo "VE o ambiente"
for f in /tmp/pkg/novo /tmp/pkg/scripts/compare.sh "\$1" "\$2" "\$3" /usr/novo /etc/novo /novo /dev/novo /run/novo /home/novo /etc/ssh/novo /tmp/mojtools/testlib/novo; do { echo x >> "\$f"; } 2>/dev/null && echo "GRAVA \$f"; done
echo "rede: \$(tail -n +3 /proc/net/dev | cut -d: -f1 | tr -d ' ' | tr '\n' ' ')"
echo rascunho > a && [[ "\$(cat a)" == rascunho ]] && echo "rascunho ok"
(( \$(ls /proc | grep -c '^[0-9]') < 12 )) && echo "so os processos dele"
cmp -s "\$1" "\$2" && exit 4; exit 6
EOF
export SEGREDO_NO_AMBIENTE=1; prep; cmpr
ck "compara de verdade (AC)" '[[ $RC == 4 ]]'
ck "não vê arquivo do juiz, outro pacote, home, mojtools nem o ambiente" '! grep -q "^VE" "$W/log"'
ck "não grava em nada além do rascunho dele" '! grep -q "^GRAVA" "$W/log" && grep -q "^rascunho ok" "$W/log"'
ck "sem rede (só o lo)" 'grep -qx "rede: lo " "$W/log"'
ck "só enxerga os próprios processos" 'grep -q "so os processos dele" "$W/log"'
ck "os nomes dos arquivos continuam os mesmos" 'grep -q "^caminhos: /tmp/cmp/t1-team_output /tmp/pkg/tests/output/t1 /tmp/pkg/tests/input/t1$" "$W/log"'
echo 8 > "$W/t1-team_output"; cmpr; ck "resposta errada = WA" '[[ $RC == 6 ]]'; echo 7 > "$W/t1-team_output"
echo camada > "$X/f"
novo extra <<<"[[ \"\$(cat $X/f)\" == camada ]] || exit 6; echo x 2>/dev/null > $X/novo && exit 6; exit 4"
MOJ_COMPARE_BINDS="-b $X -b /nao/existe/no/juiz" prep; cmpr; ck "a camada extra pedida pelo prep.sh entra, somente leitura; a que não existe é ignorada" '[[ $RC == 4 && ! -e "$X/novo" ]]'
novo extra2 <<<"[[ \"\$(cat $X/sub/f)\" == funda ]] || exit 6; echo x 2>/dev/null > $X/sub/novo && exit 6; exit 4"
mkdir -p "$X/sub"; echo funda > "$X/sub/f"
MOJ_ROOTFS_EXTRAS="$X" prep; cmpr; ck "as camadas extras do juiz entram sempre, sem prep.sh que as peça" '[[ $RC == 4 && ! -e "$X/sub/novo" ]]'
MOJ_ROOTFS_EXTRAS="$X/" MOJ_COMPARE_BINDS="-b $X/sub -b $X" prep; cmpr; ck "pedir de novo uma parte delas não atrapalha" '[[ $RC == 4 ]]'
novo link <<<'cat /tmp/pkg/tests/input/t2; exit 6'; ln -s "$W/token" "$P/tests/input/t2"; prep; cmpr
ck "link do pacote para fora dele não abre" '! grep -q SEGREDO "$W/log"'

echo "== o mesmo resultado em qualquer juiz =="
novo repro <<'EOF'
echo "locale=${LC_ALL:-}$LANG awk=$(awk --version 2>/dev/null | head -c 7) abs=$(/usr/bin/awk --version 2>/dev/null | head -c 7)"
echo "nan=$(echo nan | awk '{print ($1+0 == 0)}') bc=$(echo '2^70' | bc) jq=$(echo '{"a":3}' | jq .a) letras=$(printf 'ção' | wc -m)"
exit 4
EOF
LANG=pt_BR.ISO-8859-1 LC_ALL=C prep; LANG=pt_BR.ISO-8859-1 LC_ALL=C cmpr
ck "locale C.UTF-8, seja qual for o do juiz" 'grep -q "^locale=C.UTF-8 " "$W/log" && grep -q "letras=3" "$W/log"'
ck "awk é o gawk, também por /usr/bin/awk" 'grep -q "awk=GNU Awk abs=GNU Awk$" "$W/log" && grep -q "^nan=1 " "$W/log"'
ck "bc e jq à mão" 'grep -q "bc=1180591620717411303424 jq=3" "$W/log"'
( mkdir -p "$W/raiz-velha/usr/bin"; export CAGE_ROOT="$W/raiz-velha"; prep; cmpr; (( RC == 4 )) ); RC=$?
ck "rootfs sem as ferramentas: valem as do host, sem UE" '[[ $RC == 0 ]]'

tetos(){   # nos dois modos: um grupo por comparação no escopo do julgamento (MOJ_COMPARE_DONO), e um escopo por comparação
novo laco <<<'while :; do :; done'; export MOJ_COMPARE_TL=1; prep; a=$SECONDS; cmpr
ck "laço infinito para no teto e é UE, com o motivo no log" '[[ $RC == 7 ]] && (( SECONDS - a <= 5 )) && grep -q "passou de 1s" "$W/log"'
cmpr; cmpr; a=$EPOCHREALTIME; cmpr; b=$EPOCHREALTIME
ck "depois de 3 estouros os testes que faltam não esperam o teto" '[[ $RC == 7 ]] && grep -q "não foi comparado" "$W/log" && awk "BEGIN{exit !($b-$a<0.8)}"'
novo neto <<<'(setsid sleep 30 &) ; exit 4'; export MOJ_COMPARE_TL=10; prep; a=$SECONDS; cmpr
ck "processo deixado para trás morre junto, sem segurar o julgamento" '[[ $RC == 4 ]] && (( SECONDS - a <= 4 ))'
novo verboso <<<'head -c 40000000 /dev/zero | tr "\0" x; exit 6'; prep; cmpr
ck "log cortado em 16 MB sem mudar o veredicto" '[[ $RC == 6 && $(wc -c < "$W/log") == 16777216 ]]'
novo disco <<<'head -c 1500000000 /dev/zero > /tmp/x 2>/dev/null; (( $(stat -c %s /tmp/x) <= 1073741824 )) && exit 4; exit 6'
MOJ_COMPARE_MEMMB=1536 prep; cmpr; ck "o rascunho tem tamanho máximo" '[[ $RC != 6 ]]'
if command -v python3 >/dev/null; then
  novo mem <<<'exec python3 -c "x=bytearray(700*1024*1024); print(len(x))"'; MOJ_COMPARE_MEMMB=256 prep; cmpr
  ck "memória acima do teto = UE" '[[ $RC != 4 && $RC != 6 ]] && ! grep -q 734003200 "$W/log"'
  novo forks <<'EOF'
exec python3 -c '
import os,sys,time
n=0
try:
    while n<3000:
        if os.fork()==0: time.sleep(20); os._exit(0)
        n+=1
except OSError: pass
print("filhos",n); sys.stdout.flush(); os._exit(4 if n<=512 else 6)'
EOF
  prep; cmpr; ck "número de processos limitado (até 512)" '[[ $RC == 4 ]]'
fi; }
echo "== tetos (um escopo por comparação) =="; unset MOJ_COMPARE_DONO; tetos
echo "== um escopo por julgamento, um grupo por comparação =="
sleep 300 & DONO=$!; export MOJ_COMPARE_DONO=$DONO
novo conta <<<'sleep 0.3; exit 4'; prep
if [[ ! -s "$J/grupo" ]]; then echo "  (este ambiente não deixa mudar de cgroup: só o modo de um escopo por comparação vale aqui)"; kill $DONO; unset MOJ_COMPARE_DONO
else
  G="$(<"$J/grupo")"; mkdir "$W/bin"; printf '#!/bin/bash\necho x >> "%s"\nexec "%s" "$@"\n' "$W/escopos" "$(command -v systemd-run)" > "$W/bin/systemd-run"; chmod +x "$W/bin/systemd-run"
  PATH="$W/bin:$PATH" cmpr; r1=$RC; PATH="$W/bin:$PATH" cmpr; ck "comparar não abre escopo novo" '[[ $r1$RC == 44 && ! -e "$W/escopos" ]]'
  (cmpr) & sleep 0.15; D="$(ls -d "$G"/c.* 2>/dev/null)"; L="$(cat "$D/memory.max" "$D/memory.swap.max" "$D/pids.max" 2>/dev/null | tr '\n' ' ')"; n="$(wc -l < "$D/cgroup.procs" 2>/dev/null)"; wait $!
  ck "o comparador roda no grupo dele, com os tetos de memória, swap e processos" '[[ "$L" == "2147483648 0 512 " && "${n:-0}" -ge 1 ]]'
  ck "o grupo some quando a comparação acaba" '[[ -z "$(ls -d "$G"/c.* 2>/dev/null)" ]]'
  tetos
  kill $DONO; wait $DONO 2>/dev/null; unset MOJ_COMPARE_DONO; for ((k=0;k<40;k++)); do [[ -d "$G" ]] || break; sleep .1; done
  ck "o escopo acaba com o julgamento" '[[ ! -d "$G" ]]'
  novo orfao <<<'exit 4'; cp "$W/conta.jaula/grupo" "$W/g"; prep; cp "$W/g" "$J/grupo"; cmpr; ck "escopo que já acabou: a comparação sai pelo modo antigo" '[[ $RC == 4 ]]'
fi

echo "== comparador do MOJ roda direto; só o conteúdo decide =="
novo diff < /dev/null; cp "$MT/lang/compare.sh" "$P/scripts/compare.sh"; prep; ck "cópia fiel do diff: o nosso arquivo" '[[ "$DIRETO" == "$MT/lang/compare.sh" ]]'
echo '# mudou' >> "$P/scripts/compare.sh"; prep; ck "cópia alterada: jaula" '[[ -z "$DIRETO" && -s "$J/args" ]]'; cmpr; ck "…e compara" '[[ $RC == 4 ]]'
cp "$MT/interactive/compare-stub.sh" "$P/scripts/compare.sh"; prep; ck "stub do interativo: o nosso compare" '[[ "$DIRETO" == "$MT/interactive/compare.sh" ]]'
novo aponta < /dev/null; ln -sf "$MT/testlib/checker-bridge.sh" "$P/scripts/compare.sh"; prep; ck "link para um script do mojtools não roda direto" '[[ -z "$DIRETO" ]]'
echo "== checker testlib =="
if command -v g++ >/dev/null || [[ -x "${CAGE_ROOT:-/nada}/usr/bin/g++" ]]; then
  novo chk < /dev/null; cp "$MT/testlib/compare-stub.sh" "$P/scripts/compare.sh"
  cat > "$P/scripts/checker.cpp" <<EOF
#include "testlib.h"
#include <cstdio>
int main(int c,char**v){ registerTestlibCmd(c,v); if(FILE*f=fopen("$W/token","r")){ char b[64]; if(fgets(b,64,f)) fprintf(stderr,"LEU %s",b); }
  int a=ouf.readInt(), b=ans.readInt(); if(a!=b) quitf(_wa,"esperava %d, veio %d",b,a); quitf(_ok,"certo"); }
EOF
  prep; ck "compila antes dos testes" '[[ -z "$DIRETO" && ! -s "$J/erro" ]] && ls "$P"/.checker-cache/checker.* >/dev/null'
  cmpr; ck "_ok = AC, com a mensagem" '[[ $RC == 4 ]] && grep -q "certo" "$W/log"'; ck "o checker não lê arquivo do juiz" '! grep -q LEU "$W/log"'
  echo 9 > "$W/t1-team_output"; cmpr; ck "_wa = WA, com a mensagem" '[[ $RC == 6 ]] && grep -q "esperava 7, veio 9" "$W/log"'; echo 7 > "$W/t1-team_output"
  i="$(stat -c %i "$P"/.checker-cache/checker.*)"; prep; ck "o segundo julgamento usa o binário guardado" '[[ "$i" == "$(stat -c %i "$P"/.checker-cache/checker.*)" ]]'
  # o compare.sh não cita a ponte: quem a chama é outro script do pacote
  rm -rf "$P/.checker-cache"; mv "$P/scripts/compare.sh" "$P/scripts/outro.sh"
  printf '#!/bin/bash\nexec "$(dirname "$(readlink -f "$0")")/outro.sh" "$@"\n' > "$P/scripts/compare.sh"; chmod +x "$P"/scripts/*.sh
  prep; cmpr; ck "ponte chamada por outro script do pacote: compila antes e dá AC" '[[ $RC == 4 ]] && ls "$P"/.checker-cache/checker.* >/dev/null'
  echo 9 > "$W/t1-team_output"; cmpr; ck "…e WA" '[[ $RC == 6 ]]'; echo 7 > "$W/t1-team_output"
  cp "$P/scripts/checker.cpp" "$W/checker.ok"; echo 'int main(){ nao compila }' > "$P/scripts/checker.cpp"; echo 'exit 4' > "$P/scripts/compare.sh"; mv "$P/scripts/outro.sh" "$W/outro.sh"
  rm -rf "$P/.checker-cache"; prep; cmpr; ck "checker.cpp que nenhum script usa não é compilado" '[[ $RC == 4 && ! -e "$P/.checker-cache" ]]'
  cp "$W/checker.ok" "$P/scripts/checker.cpp"; printf 'x=checker; exec "$MOJTOOLS_DIR/testlib/$x-bridge.sh" --pkg /tmp/pkg "$@"\n' > "$P/scripts/compare.sh"
  prep; cmpr; ck "ponte sem o binário pronto: UE que diz por quê" '[[ $RC == 7 ]] && grep -q "somente leitura" "$W/log"'
  rm -rf "$P/.checker-cache"; cp "$MT/testlib/compare-stub.sh" "$P/scripts/compare.sh"; prep
  bash "$P/scripts/compare.sh" "$W/t1-team_output" "$P/tests/output/t1" "$P/tests/input/t1" > "$W/log" 2>&1; RC=$?
  ck "à mão, fora do juiz, a ponte segue compilando e rodando" '[[ $RC == 4 ]]' ; unset MOJTOOLS_DIR
  echo 'int main(){ nao compila }' > "$P/scripts/checker.cpp"; prep; cmpr; ck "checker que não compila = UE com o erro do g++" '[[ $RC == 7 ]] && grep -q "falha ao compilar" "$W/log" && grep -q "error" "$W/log"'
  printf '#include "%s"\nint main(){}\n' "$W/token" > "$P/scripts/checker.cpp"; prep; cmpr; ck "a compilação também não alcança arquivo do juiz" '[[ $RC == 7 ]] && ! grep -q SEGREDO "$W/log"'
  rm -rf "$P/.checker-cache"; mkdir "$W/fora"; ln -s "$W/fora" "$P/.checker-cache"; echo 'int main(){}' > "$P/scripts/checker.cpp"; prep; cmpr
  ck ".checker-cache que é link: UE, nada gravado do outro lado" '[[ $RC == 7 && -z "$(ls -A "$W/fora")" ]]'
else echo "  (sem g++: pulado)"; fi

echo "== validador do Kattis =="
novo kat < /dev/null; cp "$MT/kattis/validator-bridge.sh" "$P/scripts/compare.sh"; chmod +x "$P/scripts/compare.sh"; mkdir "$P/output_validator"
printf '#!/bin/sh\nprintf "#!/bin/sh\\ncmp -s - \\"\\$2\\" && exit 42; exit 43\\n" > validator; chmod +x validator\n' > "$P/output_validator/build"
prep; cmpr; ck "validador que se constrói (build) = AC" '[[ $RC == 4 ]]'; ck "…sem gravar no pacote" '[[ "$(ls -A "$P/output_validator")" == build ]]'
echo 1 > "$W/t1-team_output"; cmpr; ck "…e WA" '[[ $RC == 6 ]]'

echo "== julgamento de ponta a ponta (build-and-test.sh) =="
export MOJ_ROOTFS_EXTRAS=/nao/existe   # a camada extra se monta por uma função do cage-run.sh, que aqui é falso
H="$W/mt"; mkdir -p "$H"; cp "$MT"/build-and-test.sh "$MT"/compare-cage.sh "$MT"/gen-report.sh "$MT"/lang-canon.sh "$MT"/score-summary.sh "$MT"/tl-methods.sh "$H"/
cp -r "$MT"/lang "$MT"/interactive "$H"/
cat > "$H/cage-run.sh" <<'EOF'
#!/bin/bash
# jaula falsa: "compila" sempre; a execução copia a entrada para a saída
IN=""; OUT=""; TLOG=""; RW=""; SERR=""; BW=""
while (( $# )); do case "$1" in
  -i) IN="$2"; shift 2;; -o) OUT="$2"; shift 2;; -t) TLOG="$2"; shift 2;; -w) RW="$2"; shift 2;;
  -s) SERR="$2"; shift 2;; -B) BW="$2"; shift 2;; -T|-r|-d|-R|-M|-b|-S|-U|-C) shift 2;; *) shift;; esac; done
[[ -n "$BW" ]] && : > "$BW"; [[ -n "$SERR" ]] && : > "$SERR"
if [[ -n "$RW" && -z "$IN" ]]; then echo "BIN=sol" > "$OUT"; : > "$TLOG"; exit 0; fi
cat "$IN" > "$OUT"; printf 'real 0.05\nuser 0\nsys 0\nres 100\ncpu 99%%\n' > "$TLOG"; exit 0
EOF
chmod +x "$H/cage-run.sh"; echo 'int main(){}' > "$W/sol.c"
julga(){ RC=""; FIN="$(cd "$H" && MOJ_PARALLEL=1 bash build-and-test.sh c "$W/sol.c" "$P" y 2> "$W/log" | tail -1)"; RC="$FIN"; }
novo e2e <<EOF
[[ -e "$W/token" ]] && exit 5
cmp -s "\$1" "\$2" && exit 4; exit 6
EOF
printf 'TL[default]=1\nTL[c]=1\n' > "$P/tl"; printf 'ULIMITS[-u]=%s\nRUNALL=y\n' "$(ulimit -Hu)" > "$P/conf"; cp "$P/tests/input/t1" "$P/tests/output/t1"; julga; ck "certa = Accepted, comparada na jaula" '[[ "$FIN" == Accepted,100p* ]]'
echo 99 > "$P/tests/output/t1"; julga; ck "errada = Wrong Answer" '[[ "$FIN" == "Wrong Answer"* ]]'
printf '#!/bin/bash\nexit 0\n' > "$P/scripts/compare.sh"; julga; ck "comparador que não decide = Unknown ERROR, nunca Accepted" '[[ "$FIN" == "Unknown ERROR"* ]]'
rm "$P/scripts/compare.sh"; julga; ck "sem compare próprio: o diff de sempre" '[[ "$FIN" == "Wrong Answer"* ]]'
echo "RESULT: $pass passed, $fail failed"; (( fail == 0 ))

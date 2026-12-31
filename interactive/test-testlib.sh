#!/bin/bash
# interactive/test-testlib.sh — o ÁRBITRO escrito com a testlib (31/12/2026): o interactor do Polygon entra só com o
# `#include "testlib.h"`. Compila pelo prep.sh REAL, roda pelo run.sh REAL e decide pelo compare.sh REAL (sem a jaula).
#   uso: bash interactive/test-testlib.sh      (make test-interactive-testlib)
#
# Compila com o g++ do host, se ele faz binário estático; senão com o da rootfs, como num juiz (CAGE_ROOT, ou
# ~/moj-sysroot). Sem nenhum dos dois, pula. Usa os caminhos /tmp FIXOS do driver, como o test-driver.sh: não rode numa
# máquina com julgamento ativo.
set -u
prlimit --pid $$ --core=1:1 2>/dev/null || ulimit -c 0
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export MOJTOOLS_DIR="$(cd "$HERE/.." && pwd)"
TMPFILES=(/tmp/dir /tmp/fifo.in /tmp/fifo.out /tmp/out /tmp/in
          /tmp/arbitro.log /tmp/arbitro.time /tmp/aluno.log /tmp/aluno.time /tmp/stderrlog)
for f in "${TMPFILES[@]}"; do [[ -e "$f" ]] && { echo "ERRO: $f já existe (julgamento ou outro teste em curso?)" >&2; exit 1; }; done
W="$(mktemp -d)"; trap 'rm -rf "$W" "${TMPFILES[@]}" /tmp/arbitro-testlib.*' EXIT
pass=0; fail=0; RC=""; CMP=""
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else
        echo "  FAIL: $1 :: rc=$RC compare=$CMP out=[$(head -1 /tmp/out 2>/dev/null)]"; ((fail++))
        sed -n '1,25p' /tmp/stderrlog 2>/dev/null | sed 's/^/    | /'
      fi; }

# --- o compilador -------------------------------------------------------------------------
if echo 'int main(){}' | g++ -static -x c++ -o "$W/t" - 2>/dev/null; then echo "(g++ do host)"; unset CAGE_ROOT
else
  export CAGE_ROOT="${CAGE_ROOT:-$HOME/moj-sysroot}"
  [[ -x "$CAGE_ROOT/usr/bin/g++" ]] && command -v bwrap >/dev/null \
    || { echo "PULADO: sem g++ que faça binário estático no host e sem rootfs com g++ (CAGE_ROOT)"; exit 0; }
  echo "(g++ da rootfs $CAGE_ROOT, via bwrap)"
  # o prep.sh pergunta com `command -v g++`: aqui a resposta é a de um juiz, "não há" (vale também no instalador, um processo filho)
  command(){ [[ "$*" == "-v g++" ]] && return 1; builtin command "$@"; }; export -f command
fi

# --- os árbitros --------------------------------------------------------------------------
mkpkg(){ rm -rf "$W/$1"; mkdir -p "$W/$1/scripts" "$W/$1/tests/input" "$W/$1/tests/output"; echo x > "$W/$1/tests/input/1"; }
prep(){ rm -rf "$W/$1.dir"; mkdir "$W/$1.dir"; ( PROBLEMTEMPLATEDIR="$W/$1"; source "$HERE/prep.sh" "$W/$1.dir" ) 2>"$W/$1.err"; }

# o interactor típico do Polygon, sem uma linha a mais (BOM e CRLF: arquivo salvo no Windows)
mkpkg jogo
{ printf '\xef\xbb\xbf'; sed 's/$/\r/' <<'CPP'
#include "testlib.h"
#include <iostream>
#include <unistd.h>
using namespace std;
int main(int argc, char* argv[]) {
    registerInteraction(argc, argv);
    int alvo = inf.readInt(), maxt = inf.readInt();
    cout << maxt << endl;
    for (int i = 1; i <= maxt; i++) {
        int p = ouf.readInt(1, 1000, "palpite");
        if (p == alvo) {
            usleep(300000);   // determinismo: quem sai sem ler o OK já fechou o FIFO
            cout << "OK" << endl; tout << i << endl;
            quitf(_ok, "%d tentativas", i);
        }
        cout << (p < alvo ? "MAIOR" : "MENOR") << endl;
    }
    quitf(_wa, "estourou as %d tentativas", maxt);
}
CPP
} > "$W/jogo/scripts/arbitro.cpp"

# cada fim possível, escolhido pelo teste
mkpkg fins
cat > "$W/fins/scripts/arbitro.cpp" <<'CPP'
#include <bits/stdc++.h>
#include <testlib.h>
int main(int argc, char* argv[]) {
    registerInteraction(argc, argv);
    std::string m = inf.readToken();
    assert(!m.empty());
    std::cout << "oi" << std::endl;
    if (m == "score")  quitf(_ok, "15");
    if (m == "vazia")  quitf(_ok, "%s", "");
    if (m == "okwrong") quitf(_ok, "WRONG guesses: 0");
    if (m == "linhas") quitf(_wa, "linha um\nlinha dois");
    if (m == "pe")     quitf(_pe, "formato");
    if (m == "fail")   { ouf.readEof(); quitf(_fail, "teste invalido"); }
    if (m == "points") quitp(10, "parcial");
    if (m == "pc0")    quitf(_pc(0), "parcial");
    if (m == "ans")    { int x = ans.readInt(); quitf(_ok, "%d", x); }
    if (m == "crash")  abort();
    if (m == "mojok")  { std::cerr << "log\n7" << std::endl; return 0; }
    if (m == "mojwa")  { std::cerr << "WRONG na mao" << std::endl; return 0; }
    if (m == "mudo")   return 0;
    if (m == "conta")  { int n = 0; while (!ouf.seekEof()) { ouf.readInt(); n++; } quitf(_ok, "%d consultas", n); }
    if (m == "linha")  { std::string l = ouf.readLine(); if (l != "sim") quitf(_wa, "esperava sim"); quitf(_ok, "sim"); }
    quitf(_fail, "modo %s", m.c_str());
}
CPP

# o árbitro no protocolo do MOJ, sem testlib
mkpkg nativo
cat > "$W/nativo/scripts/arbitro.cpp" <<'CPP'
#include <cstdio>
// #include "testlib.h"
int main(int argc, char**) { puts("oi"); fflush(stdout); fprintf(stderr, "%d\n", argc); return 0; }
CPP

# --- os jogadores -------------------------------------------------------------------------
busca='read -r m; lo=1; hi=1000; while :; do p=$(( (lo+hi)/2 )); echo $p; '
printf '#!/bin/bash\n%s read -r r; case $r in OK) exit 0;; MAIOR) lo=$((p+1));; MENOR) hi=$((p-1));; *) exit 9;; esac; done\n' "$busca" > "$W/pl-ok.sh"
printf '#!/bin/bash\nread -r m; echo 42; exit 0\n'                              > "$W/pl-acerta-e-sai.sh"
printf '#!/bin/bash\nread -r m; while echo 1; do read -r r || exit 0; done\n'   > "$W/pl-errado.sh"
printf '#!/bin/bash\nread -r m; echo 5000; read -r r; exit 0\n'                 > "$W/pl-faixa.sh"
printf '#!/bin/bash\nread -r m; echo abc; read -r r; exit 0\n'                  > "$W/pl-lixo.sh"
printf '#!/bin/bash\nread -r m; echo 1; read -r r; exit 0\n'                    > "$W/pl-sai0.sh"
printf '#!/bin/bash\nread -r m; echo 1; exit 7\n'                               > "$W/pl-morre.sh"
printf '#!/bin/bash\nread -r m; echo 1; kill -SEGV $$\n'                        > "$W/pl-segv.sh"
printf '#!/bin/bash\nread -r m; exit 7\n'                                       > "$W/pl-morre-ja.sh"
printf '#!/bin/bash\nread -r m; exit 0\n'                                       > "$W/pl-le.sh"
printf '#!/bin/bash\nread -r m; kill -ABRT $$\n'                                > "$W/pl-aborta.sh"
printf '#!/bin/bash\nread -r m; echo 1; echo 2; exit 0\n'                       > "$W/pl-dois.sh"
printf '#!/bin/bash\nread -r m; echo 42; read -r r; exit 7\n'                   > "$W/pl-acerta-e-7.sh"
printf '#!/bin/bash\nread -r m; printf "\\377\\n"; read -r r; exit 0\n'         > "$W/pl-ff.sh"

# run_case <pacote> <teste> <jogador>  -> RC (driver), /tmp/out, CMP (exit do compare)
run_case(){
  rm -rf "${TMPFILES[@]}"; cp -r "$W/$1.dir" /tmp/dir; cp "$W/$3" /tmp/dir/
  printf 'BIN=%s\n' "$3" > /tmp/dir/binfile.sh; echo "$2" > /tmp/in; : > /tmp/out
  timeout 5 bash "$HERE/run.sh"; RC=$?
  if (( RC == 124 )); then pkill -f '^(/bin/bash )?/tmp/dir/arbitro'; pkill -f '^bash /tmp/dir/pl-'; fi   # travou: solta os dois
  bash "$HERE/compare.sh" /tmp/out > "$W/cmp" 2>&1; CMP=$?
}
out_is(){ [[ "$(cat /tmp/out 2>/dev/null)" == $1 ]]; }
AC='[[ $RC == 0 && $CMP == 4 ]]'; WA='[[ $RC == 0 && $CMP == 6 ]]'; UE='[[ $RC == 0 && $CMP == 13 ]]'; RTE='[[ $RC == 3 ]]'

echo "== prep: compila só com o include =="
mkpkg local; cp "$W/nativo/scripts/arbitro.cpp" "$W/local/scripts/"; sed -i 's,^// ,,' "$W/local/scripts/arbitro.cpp"
echo '#error testlib do pacote' > "$W/local/scripts/testlib.h"
mkpkg chave; cp "$W/fins/scripts/arbitro.cpp" "$W/chave/scripts/"   # testlib.h antigo: a `{` do quit na linha de baixo
sed '/^NORETURN void InStream::quit(TResult/s/{/\n{/' "$MOJTOOLS_DIR/testlib/testlib.h" > "$W/chave/scripts/testlib.h"
prep jogo & prep fins & prep nativo & prep local & prep chave & wait   # a testlib leva segundos p/ compilar
ck "interactor do Polygon (BOM, CRLF)"  '[[ -x $W/jogo.dir/arbitro && -x $W/jogo.dir/arbitro.bin ]] || { cat "$W/jogo.err"; false; }'
ck "include com <> e assert sem cassert" '[[ -x $W/fins.dir/arbitro && -x $W/fins.dir/arbitro.bin ]] || { cat "$W/fins.err"; false; }'
ck "scripts/testlib.h do pacote tem precedência" 'grep -q "testlib do pacote" "$W/local.err" && [[ ! -e $W/local.dir/arbitro ]]'
ck "sem testlib: o binário direto, sem adaptador" '[[ -x $W/nativo.dir/arbitro && ! -e $W/nativo.dir/arbitro.bin ]] && ! cmp -s "$W/nativo.dir/arbitro" "$HERE/testlib-adapter.sh"'
b="$(ls "$W"/jogo/.arbitro-cache/arbitro.*)"; prep jogo
ck "segunda vez: o binário sai do cache"              '[[ "$b" == "$(ls "$W"/jogo/.arbitro-cache/arbitro.*)" && ! "$W/jogo.dir" -ot "$b" && -x $W/jogo.dir/arbitro ]]'

echo "== jogo =="
run_case jogo "42 10" pl-ok.sh;            ck "acertou -> AC"                               "$AC"' && out_is "ok * tentativas"'
run_case jogo "42 10" pl-acerta-e-sai.sh;  ck "acertou e saiu sem ler o OK -> AC"           "$AC"' && out_is "ok 1 tentativas"'
run_case jogo "42 3"  pl-errado.sh;        ck "_wa -> WA com a mensagem"                    "$WA"' && out_is "WRONG estourou as 3 tentativas"'
run_case jogo "42 10" pl-faixa.sh;         ck "fora da faixa -> WA"                         "$WA"' && out_is "WRONG *5000*range*"'
run_case jogo "42 10" pl-lixo.sh;          ck "não é número -> WA"                          "$WA"' && out_is "WRONG wrong output format: *abc*"'
run_case jogo "42 10" pl-sai0.sh;          ck "saiu com 0 no meio -> WA"                    "$WA"' && out_is "WRONG o programa encerrou antes*"'
run_case jogo "42 10" pl-morre.sh;         ck "exit 7 no meio -> RTE"                       "$RTE"
run_case jogo "42 10" pl-segv.sh;          ck "SIGSEGV no meio -> RTE"                      "$RTE"
trap '' PIPE   # o agente do juiz é serviço do systemd (IgnoreSIGPIPE=yes): a jaula herda o SIGPIPE ignorado
run_case jogo "42 10" pl-morre.sh;         ck "SIGPIPE já ignorado: exit 7 -> RTE"          "$RTE"
run_case jogo "42 10" pl-sai0.sh;          ck "SIGPIPE já ignorado: saiu com 0 -> WA"       "$WA"
run_case jogo "x"     pl-morre-ja.sh;      ck "SIGPIPE já ignorado: teste inválido -> UE"   "$UE"
trap - PIPE

run_case jogo "42 10" pl-ff.sh;            ck "byte 0xFF com o jogador vivo -> WA de formato" "$WA"' && out_is "WRONG wrong output format*"'
for i in 1 2 3 4 5; do run_case jogo "42 10" pl-acerta-e-7.sh; eval "$AC" || break; done
ck "decidiu antes do fim da entrada: vale, 5 de 5 -> AC" "$AC"

echo "== o interactor que lê até o fim da entrada =="
run_case fins conta pl-dois.sh;     ck "terminou com 0 -> AC"                         "$AC"' && out_is "ok 2 consultas"'
run_case fins conta pl-aborta.sh;   ck "SIGABRT sem escrever nada -> RTE, não AC"     "$RTE"
run_case fins conta pl-morre.sh;    ck "exit 7 depois de escrever -> RTE, não AC"     "$RTE"
run_case fins conta pl-segv.sh;     ck "SIGSEGV depois de escrever -> RTE, não AC"    "$RTE"
run_case chave conta pl-morre.sh;   ck "testlib do pacote com a { embaixo: exit 7 -> RTE" "$RTE"' && [[ ! -s $W/chave.err ]]'
run_case fins linha pl-le.sh;       ck "readLine: saiu com 0 -> WA"                   "$WA"' && out_is "WRONG esperava sim"'
run_case fins linha pl-morre-ja.sh; ck "readLine: exit 7 -> RTE"                      "$RTE"
run_case fins linha pl-aborta.sh;   ck "readLine: SIGABRT -> RTE"                     "$RTE"

echo "== os outros fins =="
run_case fins score pl-le.sh;       ck "_ok só com número -> o score puro"            "$AC"' && out_is 15 && grep -qx "SCORE=15" "$W/cmp"'
run_case fins vazia pl-le.sh;       ck "_ok sem mensagem -> AC"                       "$AC"' && out_is ok'
run_case fins okwrong pl-le.sh;     ck "_ok com mensagem 'WRONG…' -> AC"              "$AC"
run_case fins linhas pl-le.sh;      ck "mensagem de 2 linhas -> WA com as duas"       "$WA"' && out_is "WRONG linha um linha dois"'
run_case fins pe pl-le.sh;          ck "_pe -> WA"                                    "$WA"
run_case fins fail pl-le.sh;        ck "_fail -> UE"                                  "$UE"
run_case fins fail pl-morre-ja.sh;  ck "_fail com o jogador morto -> UE, não RTE"     "$UE"
run_case fins points pl-le.sh;      ck "_points -> UE"                                "$UE"
run_case fins pc0 pl-le.sh;         ck "_pc(0) -> UE, nunca AC"                       "$UE"
run_case fins ans pl-le.sh;         ck "lê ans -> UE, com o motivo no log"            "$UE"' && grep -q "answer-file-indisponivel-no-MOJ" /tmp/stderrlog'
run_case fins crash pl-le.sh;       ck "abort do árbitro -> UE"                       "$UE"
run_case fins mojok pl-le.sh;       ck "sem quitf: a última linha do stderr vale"     "$AC"' && out_is 7'
run_case fins mojwa pl-le.sh;       ck "sem quitf: WRONG escrito à mão -> WA"         "$WA"
run_case fins mudo pl-le.sh;        ck "sem quitf e sem linha -> UE"                  "$UE"
run_case nativo x pl-le.sh;         ck "árbitro sem testlib segue com 1 argumento"    "$AC"' && out_is 2'

echo "== o instalador =="
RC=-; CMP=-
cp "$MOJTOOLS_DIR/testlib/testlib.h" "$W/jogo/scripts/testlib.h"; cp "$W/jogo/scripts/arbitro.cpp" "$W/i.cpp"
bash "$HERE/install-interactive.sh" "$W/jogo" "$W/i.cpp" > "$W/inst" 2>&1; irc=$?
ck "instala o interactor e tira o testlib.h idêntico" '[[ $irc == 0 && ! -e $W/jogo/scripts/testlib.h ]] || { cat "$W/inst"; false; }'
ck "avisa que o tout é descartado"                    'grep -q "tout" "$W/inst" && ! grep -q "answer\|do júri" "$W/inst"'
sed 's/_wa/_ok/' "$W/i.cpp" > "$W/semwa.cpp"
bash "$HERE/install-interactive.sh" "$W/local" "$W/semwa.cpp" > "$W/inst" 2>&1; irc=$?
ck "recusa quem escreve em tout e nunca reprova"      '[[ $irc == 1 ]] && grep -q "ERRO.*tout" "$W/inst" && ! grep -q registerInteraction "$W/local/scripts/arbitro.cpp"'
ck "comentário não conta"                             '[[ "$("$HERE/arbitro-lint.sh" <(sed "s,tout <<,// tout <<," "$W/semwa.cpp"))" == "" ]]'
mkdir -p "$W/local/docs"; cp "$W/semwa.cpp" "$W/local/scripts/arbitro.cpp"; printf '%% T\n\nx\n\n## Interação\n\ny\n' > "$W/local/docs/enunciado.md"
( cd "$MOJTOOLS_DIR" && MOJ_WORKROOT="$W" RUNDIR="$W/run" bash validate-problem.sh "$W/local" x#y ) > "$W/val" 2>&1
ck "o validate-problem avisa o mesmo, sem reprovar por isso" 'grep -rqs "arbitro-tout-sem-reprovar" "$W/val" "$W/run" || { tail -5 "$W/val"; false; }'
if [[ -n "${CAGE_ROOT:-}" ]] && builtin command -v g++ >/dev/null; then
  mv "$W/nativo/.arbitro-cache" "$W/cache-antigo"; ( unset -f command; export LC_ALL=en_US.UTF-8 LANGUAGE=pt_BR; prep nativo )
  ck "g++ do host sem libs estáticas: compila com o da rootfs" '[[ -x $W/nativo.dir/arbitro ]] || { cat "$W/nativo.err"; false; }'
fi
bash "$HERE/install-interactive.sh" "$W/fins" "$W/fins/scripts/arbitro.cpp" > "$W/inst" 2>&1
ck "avisa que o ans não existe na jaula"              'grep -q "do júri" "$W/inst" && ! grep -q "tout" "$W/inst"'

echo; echo "passed=$pass failed=$fail"
(( fail == 0 ))

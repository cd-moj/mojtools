#!/bin/bash
# mojtools/interactive/testlib-adapter.sh — ADAPTADOR do árbitro escrito com a TESTLIB (31/12/2026, pergunta do Daniel
# Saad): o interactor do Polygon entra como scripts/arbitro.cpp SEM mudar nada, só com o `#include "testlib.h"`.
#
# Roda DENTRO da jaula, no lugar do árbitro: o prep.sh compila o fonte em $workdir/arbitro.bin e copia ESTE arquivo para
# $workdir/arbitro. O pacote não carrega cópia dele, e o driver (scripts/c/run.sh, que é cópia no pacote) não muda: para
# ele isto é um árbitro que cumpre o protocolo do MOJ (última linha do stderr = resultado).
#
#   o driver chama:  arbitro <teste>
#   a testlib quer:  interactor <input-file> <output-file> <answer-file> <report-file>
#
#   quitf              exit   →  resultado para o driver            →  veredicto
#   _ok                0      →  a mensagem (só o número = score)   →  Accepted
#   _wa                1      →  WRONG <mensagem>                   →  Wrong Answer
#   _pe / _dirt        2/4    →  WRONG wrong output format: <msg>   →  Wrong Answer
#   fim da entrada     8      →  WRONG o programa encerrou antes…   →  Wrong Answer
#   _fail              3      →  aborta                             →  UE (erro do problema)
#   _points/_pc/crash  7/50+… →  aborta                             →  UE (erro do problema)
#   sem quitf          —      →  nada muda: vale o protocolo do MOJ (a última linha do stderr)
#
# JOGADOR QUE MORREU (exit != 0 ou sinal) e o árbitro chegou ao fim da entrada: Runtime Error, qualquer que seja o quitf de
# acerto ou erro. O interactor que lê até o fim (`while (!ouf.seekEof())`) não distingue quem terminou de quem quebrou. Se
# ele decidiu ANTES do fim da entrada, a decisão vale, como no driver.
#
# `tout` é descartado (não há checker depois do árbitro) e o answer-file é VAZIO (tests/output não entra na jaula, onde
# roda também o programa do aluno): ler `ans` dá _fail = UE, com o nome do arquivo na mensagem.

# erro do PROBLEMA: morrer por sinal é o único fim que o driver transforma em UE também quando o jogador morreu junto
# (exit != 0 com jogador morto viraria Runtime Error, e a culpa não é do aluno)
aborta(){ echo "ARBITRO (testlib): $1" >&2; kill -ABRT $$; exit 1; }

DIR="$(mktemp -d /tmp/arbitro-testlib.XXXXXX)" || aborta "sem diretório temporário"
ANS="$DIR/answer-file-indisponivel-no-MOJ"; MSG="$DIR/mensagem"
: > "$ANS"

# SIGPIPE ignorado (o binário herda), como no Polygon: jogador que acerta e sai sem ler a última linha continua certo, e
# para o que sumiu no meio a próxima leitura dá fim da entrada (exit 8)
trap '' PIPE
"${0%/*}/arbitro.bin" "$1" /dev/null "$ANS" "$MSG"; rc=$?

# o quitf não rodou (o árbitro só usa a testlib para ler, ou caiu antes): fica o que ele escreveu
if [[ ! -e "$MSG" ]]; then
  (( rc == 3 )) && aborta "_fail antes de começar"
  (( rc >= 128 )) && aborta "morreu com exit $rc"
  exit "$rc"
fi

msg="$(tr '\n\r\t' '   ' < "$MSG")"
# o .eof é a testlib do prep.sh dizendo que o stdin já tinha acabado quando o quitf rodou. O `time` do jogador também segura
# o FIFO: se acabou, ele já saiu e o aluno.time (do driver) está completo — o veredicto não depende de quem termina antes
eof=0; [[ -e "$MSG.eof" ]] && eof=1
if (( eof )) && [[ "$rc" == [01248] ]] && grep -Eqi '(non-zero|signal)' /tmp/aluno.time 2>/dev/null; then
  echo "ARBITRO (testlib): o programa morreu no meio da conversa (o árbitro disse, exit $rc: $msg)" >&2
  exit 1                                      # sem resultado e com jogador morto o driver dá Runtime Error
fi
case "$rc" in
  0) # o prefixo "ok" impede que uma mensagem que comece com WRONG vire Wrong Answer; número puro é o score do ranking
     if [[ "$msg" =~ ^-?[0-9]+([.][0-9]+)?$ ]]; then echo "$msg" >&2; else echo "ok${msg:+ $msg}" >&2; fi ;;
  1) echo "WRONG ${msg:-wrong answer}" >&2 ;;
  2|4|8) # 8 sem o .eof = o byte 0xFF, que a testlib 0.9.40 lê como fim da entrada: é formato errado
     if (( rc == 8 && eof )); then echo "WRONG o programa encerrou antes do fim da conversa" >&2
     else echo "WRONG wrong output format: $msg" >&2; fi ;;
  3) aborta "_fail: $msg" ;;
  7) aborta "_points não é suportado (ranking: quitf(_ok, \"%d\", score)): $msg" ;;
  *) aborta "exit $rc: $msg" ;;
esac
exit 0

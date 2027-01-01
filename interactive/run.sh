#!/bin/bash
# scripts/c/run.sh (instalado por mojtools/interactive/install-interactive.sh; as demais
# linguagens symlinkam o diretório: scripts/<lang> -> c) — DRIVER COMUM de PROBLEMA
# INTERATIVO do MOJ. Roda ÁRBITRO + JOGADOR dentro da jaula, cruzando stdin/stdout por
# FIFOs, e materializa o RESULTADO em /tmp/out p/ o compare decidir o veredicto.
#
# Protocolo (tutorial: mojtools/docs/problema-interativo.md):
#   - árbitro = /tmp/moj/arbitro (materializado pelo prep.sh; /tmp/dir/arbitro quando a pasta /tmp/moj não foi montada),
#     recebe o teste em argv[1];
#   - o jogador roda pelo /tmp/moj/jogador (interactive/jogador.c), que lhe dá o contexto dele: os arquivos dele em
#     /tmp/dir, um /tmp e um /dev/shm em que pode gravar (começa em /tmp/jogador), e só os processos dele;
#   - árbitro stdout -> stdin do jogador; jogador stdout -> stdin do árbitro (stdbuf -oL);
#   - a ÚLTIMA linha do stderr do árbitro é o RESULTADO: score/info no sucesso,
#     "WRONG <motivo>" no erro. (Compat: árbitro que grava /tmp/out direto é respeitado.)
#   - O RESULTADO do árbitro MANDA: com resultado, o exit do jogador é ignorado;
#     sem resultado, jogador que morreu = RTE (exit 3) e silêncio = UE (compare 13).
#   - "WRONG EOF <motivo>" = o árbitro reprovou porque a conversa ACABOU no meio, e não pela resposta: jogador que
#     morreu = RTE (exit 3); jogador que só saiu = "WRONG <motivo>". Num driver anterior a mesma linha é um WRONG comum.
#   - Morte ANORMAL do árbitro: SIGPIPE (13) = o JOGADOR fechou o pipe -> RTE (jogador
#     morto) ou WRONG (saiu sem ler); qualquer outro sinal = erro do JUIZ -> UE; exit != 0
#     sem resultado = UE. De árbitro morto/anormal só se honra /tmp/out explícito ou última
#     linha "WRONG …" — linha de log benigna viraria AC FALSO (compare: não-WRONG = SCORE).
#   - Só vale resultado de árbitro que TERMINOU: sem o registro do `time` dele, ou num TERM, fica no máximo um WRONG.
#   - TL: o juiz manda TERM e saímos 0 (o TLE sai pelo tempo medido, como em qualquer problema).
#   - Este arquivo vai em CÓPIA para o pacote, mas o build-and-test roda o do mojtools quando a cópia é de uma versão
#     publicada (run.sh.versoes).

exec 2>/tmp/stderrlog

# materializa /tmp/out: respeita se o árbitro já gravou algo; senão usa a última linha
# não-vazia do log (stderr) dele. NUNCA recriar /tmp/out (é um bind de arquivo): só '>'.
materializa() {
  [[ -s /tmp/out ]] && return 0
  ultima_linha && entrega
}

# entrega: a ULTIMA vira o resultado. O "WRONG EOF" (a conversa acabou no meio) é o único que olha como o jogador terminou, e
# não depende de quem termina antes: o `time` do jogador segura as duas FIFOs até gravar o aluno.time, então o árbitro só vê o
# fim da entrada, ou a escrita falhar, depois que esse registro está completo
entrega() {
  if [[ "$ULTIMA" == "WRONG EOF" || "$ULTIMA" == "WRONG EOF"[[:space:]]* ]]; then
    local motivo="${ULTIMA#WRONG EOF}"; motivo="${motivo#"${motivo%%[![:space:]]*}"}"
    : "${motivo:=o programa encerrou antes do fim da conversa}"
    if (( aluno_died )); then
      echo "DRIVER: o programa morreu no meio da conversa (o árbitro disse: $motivo) -> Runtime Error" >&2
      exit 3
    fi
    ULTIMA="WRONG $motivo"
  fi
  printf '%s\n' "$ULTIMA" > /tmp/out
}

# ultima_linha: a última linha não vazia do stderr do árbitro, em ULTIMA (bytes, em qualquer codificação). Só vale lida até o
# fim: o exit do grep e do tail vem junto (1 no grep = não há linha), e se um deles não terminou o próprio bash relê o log
ultima_linha() {
  local r LC_ALL=C; ULTIMA=""
  if r="$(LC_ALL=C grep -av '^[[:space:]]*$' /tmp/arbitro.log 2>/dev/null | tail -n1; echo "fim ${PIPESTATUS[*]}")" 2>/dev/null; then
    case "${r##*$'\n'}" in
      "fim 0 0") ULTIMA="${r%$'\n'*}"; return 0 ;;
      "fim 1 0") return 1 ;;
    esac
  fi
  [[ -r /tmp/arbitro.log ]] || return 1
  while IFS= read -r r || [[ -n "$r" ]]; do [[ "$r" == *[![:space:]]* ]] && ULTIMA="$r"; done < /tmp/arbitro.log
  [[ -n "$ULTIMA" ]]
}

# registro: o arquivo que o GNU time gravou, inteiro, em REG (lido pelo próprio bash; vazio se não há)
registro() { REG=""; [[ -r "$1" ]] && read -r -d '' REG < "$1"; }

# wrong_do_log: honra a última linha do stderr do árbitro SÓ se for um "WRONG …" — a última
# linha de um árbitro que MORREU é log benigno, e o compare trata qualquer não-WRONG como
# ACCEPTED (SCORE=<linha>); materializá-la seria AC falso. (Árbitro com a proteção de SIGPIPE
# imprime o WRONG antes de sair — inclusive sob driver antigo.)
wrong_do_log() {
  ultima_linha && [[ "$ULTIMA" == WRONG* ]] || return 1
  entrega
}

aluno_died=0
sai_tl() {
  aluno_died=0   # no TL saímos sempre 0
  echo "======== DRIVER: TERM recebido (time limit do jogador)" >&2
  cat /tmp/arbitro.log >&2 2>/dev/null
  [[ -s /tmp/out ]] || wrong_do_log
  exit 0
}
trap sai_tl TERM

# /tmp/moj: a pasta do driver (árbitro, jogador, binfile.sh), montada pelo cage-run.sh. Sem ela, tudo sai do /tmp/dir
IA=/tmp/dir; [[ -d /tmp/moj ]] && IA=/tmp/moj
cd /tmp/dir
source "$IA/binfile.sh"

# dispatch de linguagem pela extensão do binário/fonte (testado: compilados ELF, py, sh,
# java, kt; melhor esforço: js — ver limitações no tutorial). Os ramos da JVM espelham
# lang/java/run.sh e lang/kt/run.sh (mesmas flags de heap/stack, locale e charset): java roda a CLASSE
# (compile.sh elege a que tem main), kotlin roda o JAR (kotlinc -include-runtime já põe o
# Main-Class no manifest). ⚠ na JVM o `stdbuf -oL` abaixo é NO-OP (I/O próprio, não libc):
# a solução TEM de dar flush a cada resposta — está no enunciado/tutorial.
CMD=(/tmp/dir/"$BIN")
_JVM=(-Duser.language=en -Duser.country=US -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8
      -Djava.io.tmpdir=/tmp/jogador   # a JVM não lê o TMPDIR
      -Xms10m -Xmx${MOJ_MEMLIMITMB:-500}m -Xss${MOJ_STACKKB:-131072}k)
case "$BIN" in
  *.py|*.py2|*.py3) CMD=(python3 /tmp/dir/"$BIN") ;;
  *.sh)             CMD=(bash /tmp/dir/"$BIN") ;;
  *.js)             CMD=(node /tmp/dir/"$BIN") ;;
  *.class)          export CLASSPATH=/tmp/dir
                    CMD=(java "${_JVM[@]}" "$(basename "$BIN" .class)") ;;
  *.jar)            CMD=(java "${_JVM[@]}" -jar /tmp/dir/"$BIN") ;;
esac

ARBITRO="$IA/arbitro"
JOGADOR=(); [[ -x /tmp/moj/jogador ]] && JOGADOR=(/tmp/moj/jogador)
mkdir -p /tmp/jogador
mkfifo /tmp/fifo.in /tmp/fifo.out
cd /tmp/

stdbuf -oL /bin/time --output /tmp/aluno.time -f "%M %U" "${JOGADOR[@]}" "${CMD[@]}" < /tmp/fifo.out > /tmp/fifo.in 2>/tmp/aluno.log &
stdbuf -oL /bin/time --output /tmp/arbitro.time -f "%M %U" "$ARBITRO" /tmp/in > /tmp/fifo.out < /tmp/fifo.in 2> /tmp/arbitro.log &

wait
if (( ${#JOGADOR[@]} )) && [[ "$(cat /tmp/jogador.modo 2>/dev/null)" != namespaces ]]; then
  echo "DRIVER: AVISO: o jogador rodou no contexto de reserva ($(cat /tmp/jogador.modo 2>/dev/null)): ver check-deps.sh" >&2
fi

# log do árbitro + stderr do JOGADOR + medidas vão p/ o stderr (aparecem no report). O
# stderr do jogador é o único diagnóstico de exceção em JVM/Python — não jogar fora.
cat /tmp/arbitro.log >&2 2>/dev/null
if [[ -s /tmp/aluno.log ]]; then
  echo "======== stderr do jogador (últimas 40 linhas)" >&2
  tail -n 40 /tmp/aluno.log >&2 2>/dev/null
fi
registro /tmp/aluno.time
read -r MEMORIA TEMPO <<< "${REG##*$'\n'}"
echo "Tempo do jogador (segundos de CPU): ${TEMPO:-?}" >&2
echo "Memória do jogador (KB): ${MEMORIA:-?}" >&2

# --- pós-morte: decidir o veredicto a partir de COMO cada lado terminou -----------------
# aluno_died: o texto do GNU time é a única fonte (o `wait` sem PID não colhe status)
aluno_died=0
[[ "${REG,,}" =~ non-zero|signal ]] && aluno_died=1
# número do sinal que matou o árbitro ("Command terminated by signal N"), vazio = sem sinal
registro /tmp/arbitro.time; ARBTIME="$REG"; arbsig=""
[[ "${ARBTIME,,}" =~ terminated\ by\ signal\ ([0-9]+) ]] && arbsig="${BASH_REMATCH[1]}"

if [[ "$arbsig" == 13 ]]; then
  # SIGPIPE = o JOGADOR fechou o pipe e o árbitro morreu escrevendo a resposta: erro do
  # ALUNO, não do juiz (era a vala comum do "sinal ⇒ UE" — cada aluno virava chamado).
  if [[ -s /tmp/out ]] || wrong_do_log; then
    echo "DRIVER: árbitro levou SIGPIPE (jogador fechou o pipe); resultado do árbitro mantido" >&2
  elif (( aluno_died )); then
    echo "DRIVER: jogador morreu sem ler a resposta pendente (árbitro levou SIGPIPE) -> Runtime Error" >&2
    exit 3
  else
    echo "DRIVER: jogador ENCERROU sem ler a resposta pendente (árbitro levou SIGPIPE) -> Wrong Answer" >&2
    printf 'WRONG o programa encerrou sem ler a resposta do árbitro\n' > /tmp/out
  fi
  exit 0
fi

if [[ -n "$arbsig" ]]; then
  # qualquer OUTRO sinal (SEGV/ABRT/…) = erro do JUIZ: invalida o resultado -> UE (compare 13)
  echo "DRIVER: árbitro terminou por SINAL $arbsig — resultado invalidado (vira UE)" >&2
  : > /tmp/out
  exit 0
fi

if [[ "${ARBTIME,,}" == *non-zero* ]]; then
  # árbitro saiu ≠0 (o contrato manda SEMPRE 0). Cobrir o caso Python: pipe quebrado vira
  # BrokenPipeError + exit 1 (SEM sinal) e a última linha do TRACEBACK virava "resultado"
  # (= AC FALSO, pois compare trata não-WRONG como Accepted). Resultado explícito/WRONG
  # valem; senão jogador morto -> RTE; senão árbitro bugado -> UE.
  if [[ -s /tmp/out ]] || wrong_do_log; then
    echo "DRIVER: árbitro saiu com exit != 0, mas deixou resultado — mantido" >&2
  elif (( aluno_died )); then
    echo "DRIVER: jogador morreu e o árbitro saiu com exit != 0 sem resultado -> Runtime Error" >&2
    exit 3
  else
    echo "DRIVER: árbitro saiu com exit != 0 sem resultado (vira UE)" >&2
    : > /tmp/out
  fi
  exit 0
fi

# terminou bem = o registro inteiro é a linha "<KB> <s>" do formato, sem mais nada
if [[ ! "$ARBTIME" =~ ^[0-9]+\ [0-9.]+$ ]]; then
  echo "DRIVER: sem o registro de término do árbitro — resultado invalidado (vira UE)" >&2
  wrong_do_log || : > /tmp/out
  exit 0
fi

materializa

# sem resultado do árbitro: jogador que morreu explica o silêncio -> RTE; senão UE
if [[ ! -s /tmp/out ]] && (( aluno_died )); then
  echo "DRIVER: jogador terminou com erro e o árbitro não produziu resultado -> Runtime Error" >&2
  exit 3
fi

exit 0

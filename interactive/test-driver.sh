#!/bin/bash
# interactive/test-driver.sh — MATRIZ DE REGRESSÃO do driver interativo (run.sh).
#
# Cobre o contrato pós-morte (bug do SIGPIPE, 2026-08-06): jogador que morre/sai sem ler a
# resposta pendente vira RTE/WA (nunca UE); árbitro py com BrokenPipeError não vira AC falso;
# árbitro genuinamente bugado segue UE; TERM (TL) inalterado. "WRONG EOF" (a conversa acabou no meio): RTE se o jogador
# morreu, WA se só saiu. Os três árbitros do guia (docs/problema-interativo.md) e os dois modelos do editor
# (script-templates/interativo*) rodam aqui.
#
# DOIS ESTADOS DO SINAL (01/01/2027): no juiz o SIGPIPE chega IGNORADO (o agente é serviço do systemd, IgnoreSIGPIPE=yes, e a
# jaula herda); num terminal ele vem normal. A matriz roda com ele normal, e a última seção com ele ignorado, como no juiz.
#
# Roda FORA da jaula (dev ou container) e usa os caminhos /tmp FIXOS do driver — NÃO rode
# numa máquina com julgamento ativo. Precisa: bash, python3, /bin/time (GNU), mkfifo.
set -u
# a matriz começa com o SIGPIPE no padrão, venha de onde vier: o bash não consegue desfazer um sinal que já chegou ignorado
if [[ -z "${TD_SINAL:-}" ]]; then
  env --default-signal=PIPE true 2>/dev/null || { echo "test-driver: precisa do env --default-signal (coreutils 8.31+)"; exit 2; }
  exec env --default-signal=PIPE TD_SINAL=1 bash "$0" "$@"
fi
# o MESMO limite de core da jaula (cage-run.sh): sem ele, o coletor de core do host segura aberto o pipe de quem morreu por sinal
prlimit --pid $$ --core=1:1 2>/dev/null || ulimit -c 0
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
W="$(mktemp -d)"
TMPFILES=(/tmp/dir /tmp/fifo.in /tmp/fifo.out /tmp/out /tmp/in
          /tmp/arbitro.log /tmp/arbitro.time /tmp/aluno.log /tmp/aluno.time /tmp/stderrlog)
trap 'rm -rf "$W" "${TMPFILES[@]}"' EXIT

# ---------- árbitros de teste (protocolo: PING -> PONG, 2x; resultado "10" no stderr) ------
cat > "$W/arb.sh" <<'EOF'
#!/bin/bash
echo "PING"
read -r r; [[ "$r" == PONG ]] || { echo "WRONG resposta errada" >&2; exit 0; }
echo "log benigno (nao pode virar resultado)" >&2
sleep 0.4   # determinismo do teste: garante que o jogador sumido já fechou o FIFO
echo "PING"
read -r r; [[ "$r" == PONG ]] || { echo "WRONG resposta errada" >&2; exit 0; }
echo "10" >&2
exit 0
EOF
cat > "$W/arb-patched.sh" <<'EOF'
#!/bin/bash
trap 'printf "WRONG o programa encerrou sem ler a resposta\n" >&2; exit 0' PIPE
echo "PING"
read -r r; [[ "$r" == PONG ]] || { echo "WRONG resposta errada" >&2; exit 0; }
echo "log benigno (nao pode virar resultado)" >&2
sleep 0.4   # determinismo do teste: garante que o jogador sumido já fechou o FIFO
echo "PING"
read -r r; [[ "$r" == PONG ]] || { echo "WRONG resposta errada" >&2; exit 0; }
echo "10" >&2
exit 0
EOF
cat > "$W/arb.py" <<'EOF'
#!/usr/bin/env python3
import sys, time
def ask():
    print("PING", flush=True)
    return sys.stdin.readline().strip()
if ask() != "PONG":
    print("WRONG resposta errada", file=sys.stderr); sys.exit(0)
print("log benigno (nao pode virar resultado)", file=sys.stderr)
time.sleep(0.4)   # determinismo: o jogador sumido já fechou o FIFO
if ask() != "PONG":
    print("WRONG resposta errada", file=sys.stderr); sys.exit(0)
print("10", file=sys.stderr)
EOF
cat > "$W/arb-patched.py" <<'EOF'
#!/usr/bin/env python3
import os, sys, time
def main():
    def ask():
        print("PING", flush=True)
        return sys.stdin.readline().strip()
    if ask() != "PONG":
        print("WRONG resposta errada", file=sys.stderr); return
    print("log benigno (nao pode virar resultado)", file=sys.stderr)
    time.sleep(0.4)   # determinismo: o jogador sumido já fechou o FIFO
    if ask() != "PONG":
        print("WRONG resposta errada", file=sys.stderr); return
    print("10", file=sys.stderr)
try:
    main()
except BrokenPipeError:
    print("WRONG o programa encerrou sem ler a resposta", file=sys.stderr)
    sys.stderr.flush()
    os._exit(0)   # o flush do stdout QUEBRADO na saída do interpretador viraria exit != 0
sys.exit(0)
EOF
cat > "$W/arb-segv.py" <<'EOF'
#!/usr/bin/env python3
import os, signal, sys
print("PING", flush=True)
sys.stdin.readline()
os.kill(os.getpid(), signal.SIGSEGV)   # árbitro genuinamente bugado
EOF
cat > "$W/arb-wrong-exit1.sh" <<'EOF'
#!/bin/bash
echo "PING"
read -r r
[[ "$r" == PONG ]] || { echo "WRONG resposta errada" >&2; exit 1; }  # árbitro ANTIGO: WRONG + exit != 0
echo "10" >&2; exit 0
EOF

# decide e SÓ ENTÃO manda a última linha, que o jogador pode não ler; -ign = com a proteção dos modelos em C++ (SIG_IGN)
cat > "$W/arb-final.sh" <<'EOF'
#!/bin/bash
echo "PING"
read -r r; [[ "$r" == PONG ]] || { echo "WRONG resposta errada" >&2; exit 0; }
sleep 0.4   # determinismo: o jogador que não lê o fim já saiu
echo "OK"
echo "10" >&2
exit 0
EOF
sed "2i trap '' PIPE" "$W/arb-final.sh" > "$W/arb-final-ign.sh"
sed "2i trap '' PIPE" "$W/arb.sh" > "$W/arb-ign.sh"

# "WRONG EOF": a conversa acabou no meio. Um por jeito de o dizer
cat > "$W/arb-eof.sh" <<'EOF'
#!/bin/bash
for i in 1 2; do
  echo "PING"
  read -r r || { echo "WRONG EOF o programa sumiu" >&2; exit 0; }
  [[ "$r" == PONG ]] || { echo "WRONG resposta errada" >&2; exit 0; }
done
echo "10" >&2; exit 0
EOF
sed 's/; exit 0; }$/; exit 1; }/' "$W/arb-eof.sh" > "$W/arb-eof-exit1.sh"
sed 's/WRONG EOF o programa sumiu/WRONG EOF/' "$W/arb-eof.sh" > "$W/arb-eof-so.sh"
sed 's/WRONG EOF o programa sumiu/WRONG EOFX 1/' "$W/arb-eof.sh" > "$W/arb-eofx.sh"
sed 's/o programa sumiu" >&2; exit 0/o programa sumiu" >\&2; exec sleep 300/' "$W/arb-eof.sh" > "$W/arb-eof-trava.sh"
# os modelos do guia: o 1º bloco de código depois do título de cada um
GUIA="$HERE/../docs/problema-interativo.md"
modelo(){ awk -v t="### Árbitro em $1 " 'index($0, t) == 1 {a=1; next} a && /^```/ {if (b) exit; b=1; next} b' "$GUIA"; }
modelo bash > "$W/guia-bash"; modelo python > "$W/guia-python.src"; modelo C++ > "$W/guia.cpp"
{ echo '#!/usr/bin/env python3'; cat "$W/guia-python.src"; } > "$W/guia-python"
MODELOS=(guia-bash guia-python)
if command -v g++ >/dev/null 2>&1; then g++ -O1 -o "$W/guia-cpp" "$W/guia.cpp" 2>"$W/gxx" && MODELOS+=(guia-cpp) || { echo "o modelo em C++ do guia não compila"; cat "$W/gxx"; exit 1; }
else echo "PULADO: sem g++, o modelo em C++ do guia"; fi
chmod +x "$W"/guia-*
# e os modelos que o editor de problemas oferece (o +x deles vale: é o arquivo que vai para o pacote)
for m in interativo interativo-rank; do cp -p "$HERE/../script-templates/$m/files/arbitro.sh" "$W/molde-$m"; MODELOS+=("molde-$m"); done

# os mesmos, com uma pausa antes do OK: o jogador que acerta e sai sem o ler já saiu quando ele é escrito
for m in "${MODELOS[@]}"; do case $m in
  guia-python) sed 's/^\( *\)\(try: \)\{0,1\}print("OK", flush=True)/\1import time; time.sleep(0.4)\n&/' "$W/$m" > "$W/$m-lento" ;;
  guia-cpp) { echo '#include <unistd.h>'; sed 's/puts("OK");/usleep(400000); &/' "$W/guia.cpp"; } > "$W/lento.cpp"; g++ -O1 -o "$W/$m-lento" "$W/lento.cpp" 2>/dev/null; continue ;;
  *) sed 's/^ *echo OK$/sleep 0.4\n&/' "$W/$m" > "$W/$m-lento" ;;
  esac; grep -q 'sleep' "$W/$m-lento" || { echo "a pausa não entrou em $m"; exit 1; }; chmod +x "$W/$m-lento"
done

# ---------- jogadores de teste --------------------------------------------------------------
cat > "$W/pl-ok.sh"    <<'EOF'
#!/bin/bash
read -r l; echo "PONG"; read -r l; echo "PONG"; exit 0
EOF
cat > "$W/pl-exit0.sh" <<'EOF'
#!/bin/bash
read -r l; echo "PONG"; exit 0        # sai SEM ler a resposta pendente (protocolo incompleto)
EOF
cat > "$W/pl-die.sh"   <<'EOF'
#!/bin/bash
read -r l; echo "PONG"; exit 7        # "crash" (exit != 0) sem ler a resposta pendente
EOF
cat > "$W/pl-segv.py"  <<'EOF'
#!/usr/bin/env python3
import os, signal, sys
sys.stdin.readline(); print("PONG", flush=True)
os.kill(os.getpid(), signal.SIGSEGV)
EOF
cat > "$W/pl-wrong.sh" <<'EOF'
#!/bin/bash
read -r l; echo "NOPE"; read -r l; exit 0
EOF
cat > "$W/pl-wrong-die.sh" <<'EOF'
#!/bin/bash
read -r l; echo "NOPE"; read -r l; exit 7     # responde errado e SÓ DEPOIS morre: o árbitro já decidiu pela resposta
EOF
printf '#!/bin/bash\nread -r l; exit 7\n' > "$W/pl-die-ja.sh"     # somem sem responder nada
printf '#!/bin/bash\nread -r l; exit 0\n' > "$W/pl-sai-ja.sh"
# os do guia: o alvo é 42, e um palpite só não acaba o jogo
cat > "$W/pg-ok.sh"   <<'EOF'
#!/bin/bash
read -r n; echo 10; read -r r; echo 42; read -r r; exit 0
EOF
printf '#!/bin/bash\nread -r n; echo 42; exit 0\n' > "$W/pg-some.sh"     # acerta e sai sem ler o OK
cat > "$W/pg-sai0.sh" <<'EOF'
#!/bin/bash
read -r n; echo 10; exit 0
EOF
sed 's/exit 0/exit 7/' "$W/pg-sai0.sh" > "$W/pg-die.sh"
sed 's/exit 0/kill -SEGV $$/' "$W/pg-sai0.sh" > "$W/pg-segv.sh"
printf '#!/bin/bash\nread -r n; echo dez; read -r r; exit 0\n'  > "$W/pg-texto.sh"     # fala, mas não é um número
printf '#!/bin/bash\nread -r n; echo 41+1; read -r r; exit 7\n' > "$W/pg-conta.sh"
cat > "$W/pg-erra.sh" <<'EOF'
#!/bin/bash
read -r n; while echo 1; read -r r; do :; done; exit 7
EOF
cat > "$W/pl-sleep.sh" <<'EOF'
#!/bin/bash
sleep 300
EOF
chmod +x "$W"/*.sh "$W"/*.py

pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else
        echo "  FAIL: $1 :: rc=$RC out=[$(cat /tmp/out 2>/dev/null | head -1)]"; ((fail++))
        sed -n '1,25p' /tmp/stderrlog 2>/dev/null | sed 's/^/    | /'
      fi; }

# run_case <árbitro> <jogador> [term]  -> RC + /tmp/out
run_case(){
  rm -rf "${TMPFILES[@]}"
  mkdir -p /tmp/dir
  cp "$W/$1" /tmp/dir/arbitro
  cp "$W/$2" "/tmp/dir/$2"
  printf 'BIN=%s\n' "$2" > /tmp/dir/binfile.sh
  printf '%s\n' "${TESTE:-teste}" > /tmp/in
  : > /tmp/out
  if [[ "${3:-}" == term ]]; then
    bash "$HERE/run.sh" & local pid=$!
    sleep 1.5; kill -TERM "$pid" 2>/dev/null
    wait "$pid"; RC=$?
    pkill -f 'sleep 300' 2>/dev/null; sleep 0.2
  else
    bash "$HERE/run.sh"; RC=$?
  fi
}
out_is(){ [[ "$(cat /tmp/out 2>/dev/null)" == $1 ]]; }

echo "== caminho feliz =="
run_case arb.sh pl-ok.sh;              ck "AC (árbitro sh): rc0 + score"      '[[ $RC == 0 ]] && out_is "10"'
run_case arb.py pl-ok.sh;              ck "AC (árbitro py): rc0 + score"      '[[ $RC == 0 ]] && out_is "10"'
run_case arb.sh pl-wrong.sh;           ck "WA clássico (WRONG do árbitro)"    '[[ $RC == 0 ]] && out_is "WRONG resposta errada"'

echo "== o BUG: jogador some sem ler (árbitro morre de SIGPIPE) =="
run_case arb.sh pl-exit0.sh;           ck "saiu 0 sem ler -> WRONG sintético" '[[ $RC == 0 ]] && out_is "WRONG o programa encerrou sem ler*"'
run_case arb.sh pl-die.sh;             ck "morreu (exit!=0) sem ler -> RTE"   '[[ $RC == 3 ]]'
run_case arb.sh pl-segv.py;            ck "morreu (SIGSEGV) sem ler -> RTE"   '[[ $RC == 3 ]]'

echo "== agravante: árbitro PY com BrokenPipeError (era AC FALSO) =="
run_case arb.py pl-die.sh;             ck "py sem patch + jogador morto -> RTE (nunca AC)" '[[ $RC == 3 ]]'
run_case arb.py pl-exit0.sh;           ck "py sem patch + saiu 0 -> UE (out vazio; nunca AC)" '[[ $RC == 0 ]] && [[ ! -s /tmp/out ]]'

echo "== árbitros com a proteção (camada 1): WRONG com motivo =="
run_case arb-patched.sh pl-exit0.sh;   ck "sh patched: WRONG do árbitro"      '[[ $RC == 0 ]] && out_is "WRONG o programa encerrou sem ler*"'
run_case arb-patched.py pl-die.sh;     ck "py patched: resultado MANDA (WA)"  '[[ $RC == 0 ]] && out_is "WRONG o programa encerrou sem ler*"'

echo "== árbitro genuinamente bugado / compat =="
run_case arb-segv.py pl-ok.sh;         ck "árbitro SIGSEGV -> UE (out vazio)" '[[ $RC == 0 ]] && [[ ! -s /tmp/out ]]'
run_case arb-wrong-exit1.sh pl-wrong.sh; ck "árbitro antigo WRONG+exit1 -> WA" '[[ $RC == 0 ]] && out_is "WRONG resposta errada"'

echo "== TERM (TL): caminho inalterado =="
run_case arb.sh pl-sleep.sh term;      ck "TERM -> exit 0 (TLE sai pelo tempo)" '[[ $RC == 0 ]]'

RTE='[[ $RC == 3 && ! -s /tmp/out ]]'
# os mesmos casos nos dois estados do sinal
fim_da_conversa(){
  echo "== WRONG EOF: a conversa acabou no meio ($1) =="
  run_case arb-eof.sh pl-ok.sh;          ck "$1: conversa completa -> AC"                 '[[ $RC == 0 ]] && out_is "10"'
  run_case arb-eof.sh pl-wrong.sh;       ck "$1: resposta errada -> WA"                   '[[ $RC == 0 ]] && out_is "WRONG resposta errada"'
  run_case arb-eof.sh pl-wrong-die.sh;   ck "$1: resposta errada, e depois morreu -> WA"  '[[ $RC == 0 ]] && out_is "WRONG resposta errada"'
  run_case arb-eof-exit1.sh pl-die.sh;   ck "$1: o árbitro saiu com 1: morreu -> RTE"     "$RTE"
  run_case arb-eofx.sh pl-die-ja.sh;     ck "$1: 'WRONG EOFX' é um WRONG comum -> WA"     '[[ $RC == 0 ]] && out_is "WRONG EOFX 1"'
  run_case arb-eof-so.sh pl-sai-ja.sh;   ck "$1: sem motivo, saiu com 0 -> WA com motivo" '[[ $RC == 0 ]] && out_is "WRONG o programa encerrou antes*"'
  run_case arb-eof.sh pl-sai-ja.sh;      ck "$1: saiu com 0 -> WA com o motivo do árbitro" '[[ $RC == 0 ]] && out_is "WRONG o programa sumiu"'
  run_case arb-eof.sh pl-die-ja.sh;      ck "$1: morreu (exit 7) -> RTE, com o motivo no log" "$RTE"' && grep -q "morreu no meio.*o programa sumiu" /tmp/stderrlog'
  local m; for m in "${MODELOS[@]}"; do
    TESTE="42 10"
    run_case $m pg-ok.sh;    ck "$1: $m: acertou -> AC com o score"     '[[ $RC == 0 ]] && out_is 9'
    run_case $m-lento pg-some.sh; ck "$1: $m: acertou e saiu sem ler o OK -> AC" '[[ $RC == 0 ]] && out_is 10'
    run_case $m pg-erra.sh;  ck "$1: $m: gastou os palpites -> WA, mesmo morrendo depois" '[[ $RC == 0 ]] && out_is "WRONG estourou*"'
    run_case $m pg-texto.sh; ck "$1: $m: palpite que não é número -> WA" '[[ $RC == 0 ]] && out_is "WRONG palpite invalido"'
    # (o de C++ lê número a número: 41+1 são dois palpites, 41 e +1)
    [[ $m == guia-cpp ]] || { run_case $m pg-conta.sh; ck "$1: $m: uma conta não é um número -> WA, mesmo morrendo depois" '[[ $RC == 0 ]] && out_is "WRONG palpite invalido"'; }
    run_case $m pg-sai0.sh;  ck "$1: $m: saiu no meio -> WA"            '[[ $RC == 0 ]] && out_is "WRONG o programa encerrou*"'
    run_case $m pg-die.sh;   ck "$1: $m: exit 7 no meio -> RTE"         "$RTE"
    run_case $m pg-segv.sh;  ck "$1: $m: SIGSEGV no meio -> RTE"        "$RTE"
    TESTE=""
  done
}
fim_da_conversa "sinal normal"
run_case arb-eof-trava.sh pl-die-ja.sh term; ck "WRONG EOF e um TERM: exit 0, o TLE sai pelo tempo" '[[ $RC == 0 ]]'

echo "== quem acerta e sai sem ler a última linha =="
run_case arb-final.sh pl-exit0.sh;     ck "sinal normal, árbitro sem proteção -> WA"  '[[ $RC == 0 ]] && out_is "WRONG o programa encerrou sem ler*"'
run_case arb-final-ign.sh pl-exit0.sh; ck "sinal normal, árbitro com SIG_IGN -> AC"   '[[ $RC == 0 ]] && out_is "10"'

echo "== SIGPIPE ignorado, como no juiz: a escrita falha, o árbitro segue e o RESULTADO dele manda =="
trap '' PIPE   # daqui em diante o driver, o árbitro e o jogador herdam
ck "o sinal está mesmo ignorado nos filhos" '(( 0x$(sed -n "s/^SigIgn:[[:space:]]*//p" /proc/self/status) & 0x1000 ))'
run_case arb.sh pl-ok.sh;              ck "AC: rc0 + score"                            '[[ $RC == 0 ]] && out_is "10"'
run_case arb-final.sh pl-exit0.sh;     ck "acertou e saiu sem ler a última linha -> AC" '[[ $RC == 0 ]] && out_is "10"'
run_case arb.sh pl-exit0.sh;           ck "saiu 0 no meio -> WA do árbitro"            '[[ $RC == 0 ]] && out_is "WRONG resposta errada"'
run_case arb.sh pl-die.sh;             ck "morreu (exit!=0) no meio -> WA do árbitro"  '[[ $RC == 0 ]] && out_is "WRONG resposta errada"'
run_case arb-ign.sh pl-segv.py;        ck "morreu (SIGSEGV) no meio -> WA do árbitro"  '[[ $RC == 0 ]] && out_is "WRONG resposta errada"'
run_case arb.py pl-die.sh;             ck "py sem patch + jogador morto -> RTE (nunca AC)" '[[ $RC == 3 ]]'
run_case arb.py pl-exit0.sh;           ck "py sem patch + saiu 0 -> UE (nunca AC)"     '[[ $RC == 0 ]] && [[ ! -s /tmp/out ]]'
run_case arb-patched.py pl-die.sh;     ck "py patched: resultado MANDA (WA)"           '[[ $RC == 0 ]] && out_is "WRONG o programa encerrou sem ler*"'
run_case arb-segv.py pl-ok.sh;         ck "árbitro SIGSEGV -> UE (out vazio)"          '[[ $RC == 0 ]] && [[ ! -s /tmp/out ]]'
fim_da_conversa "sinal ignorado"

echo; echo "passed=$pass failed=$fail"
(( fail == 0 ))

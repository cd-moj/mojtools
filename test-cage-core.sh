#!/bin/bash
# test-cage-core.sh — a jaula roda SEM CORE DUMP: RLIMIT_CORE = 1 byte, mole e duro (19/12/2026). Com o core_pattern do
# host em pipe (systemd-coredump/apport), o kernel chama o tratador mesmo com RLIMIT_CORE 0, e o crash levava ~0,18 s de
# parede nos juízes: com TL de parede abaixo disso, todo segfault/abort saía Time Limit Exceeded. 1 é o valor que o kernel
# trata como "não faça core" nos dois tipos de core_pattern.
#
#   bash test-cage-core.sh        (ou: make test-cage-core)
#
# O cage-run.sh REAL com um `bwrap` falso no PATH (o dev só tem o fbwrap do Firejail, que não monta nada): o falso roda,
# fora da jaula mas com os limites que o cage-run deixou, a MESMA conferência do caso 7 do stress-cage.sh — o limite é
# "1 1" e um crash não diz "(core dumped)". Num juiz, o stress-cage.sh confere dentro da jaula de verdade.
set -u
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: ${DBG:-}"; ((fail++)); fi; DBG=""; }

for x in /usr/bin/time timeout getopt prlimit; do
  command -v "$x" >/dev/null || { echo "  PULADO: sem $x no host"; echo "RESULT: $pass passed, $fail failed"; exit 0; }
done
getopt -T >/dev/null 2>&1; [[ $? -eq 4 ]] || { echo "  PULADO: getopt não é o do util-linux"; echo "RESULT: $pass passed, $fail failed"; exit 0; }

B="$T/bin"; mkdir -p "$B"
# o bwrap falso: grava o limite que herdou e se um crash passa pelo core dump; com CRASH=1 morre ele mesmo por SIGSEGV
cat > "$B/bwrap" <<EOF
#!/bin/bash
awk '/^Max core file size/{print \$5, \$6}' /proc/self/limits > "$T/lim"
bash -c 'bash -c "kill -SEGV \\\$\\\$"; :' > "$T/msg" 2>&1
[[ "\${CRASH:-}" == 1 ]] && kill -SEGV \$\$
exit 0
EOF
chmod +x "$B/bwrap"
mkdir -p "$T/w"; printf '#!/bin/bash\necho oi\n' > "$T/run.sh"; chmod +x "$T/run.sh"
run(){ rm -f "$T/lim" "$T/msg"; ( cd "$HERE" && PATH="$B:$PATH" bash cage-run.sh -w "$T/w" -r "$T/run.sh" \
         -s "$T/err" -t "$T/tl" -T 5 -B "$T/bt" ) >/dev/null 2>"$T/stderr"; RC=$?
       DBG="rc=$RC lim=$(cat "$T/lim" 2>/dev/null) msg=$(head -c 120 "$T/msg" 2>/dev/null) err=$(grep -v '^Info' "$T/stderr" | tail -2 | tr '\n' ' ')"; }

echo "== o caminho normal: RLIMIT_CORE = 1 byte, mole e duro =="
run
ck "o bwrap foi chamado"                                  '[[ -s "$T/lim" ]]'
ck "limite \"1 1\" (mole e duro)"                         '[[ "$(cat "$T/lim")" == "1 1" ]]'
ck "um crash não passa pelo core dump"                    '[[ -s "$T/msg" ]] && grep -q "Segmentation fault" "$T/msg" && ! grep -q "core dumped" "$T/msg"'
ck "sem aviso no stderr"                                  '! grep -q "RLIMIT_CORE" "$T/stderr"'

echo "== o exit de um crash não muda (128 + sinal) =="
CRASH=1 run
ck "exit 139 (SIGSEGV)"                                   '(( RC == 139 ))'

echo "== sem prlimit que funcione: ulimit -c 0, aviso, a jaula roda igual =="
printf '#!/bin/sh\nexit 1\n' > "$B/prlimit"; chmod +x "$B/prlimit"
run
ck "o bwrap foi chamado"                                  '[[ -s "$T/lim" ]]'
ck "limite \"0 0\""                                       '[[ "$(cat "$T/lim")" == "0 0" ]]'
ck "aviso no stderr"                                      'grep -q "RLIMIT_CORE=1 falhou" "$T/stderr"'
rm -f "$B/prlimit"

echo "== o agente já com o limite DURO em 0: não dá p/ subir a 1 — avisa e segue =="
rm -f "$T/lim"
( cd "$HERE" && PATH="$B:$PATH" prlimit --core=0:0 bash cage-run.sh -w "$T/w" -r "$T/run.sh" \
    -s "$T/err" -t "$T/tl" -T 5 -B "$T/bt" ) >/dev/null 2>"$T/stderr"
DBG="lim=$(cat "$T/lim" 2>/dev/null)"
ck "o bwrap foi chamado, limite \"0 0\""                  '[[ "$(cat "$T/lim" 2>/dev/null)" == "0 0" ]]'
ck "aviso no stderr"                                      'grep -q "RLIMIT_CORE=1 falhou" "$T/stderr"'

echo "RESULT: $pass passed, $fail failed"
(( fail == 0 ))

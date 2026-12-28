#!/bin/bash
# test-cage-scope.sh — as medidas do ESCOPO do systemd (MOJ_CAGE_CPUSTAT e MOJ_CAGE_MEMEVENTS) são as do programa, com
# qualquer systemd-run (28/12/2026). O systemd novo troca ${VAR} nos argumentos do comando do escopo; o invólucro que lê
# o cpu.stat/memory.events tem ${cg}, que virava vazio e apontava para o cgroup RAIZ: o CPU passava a ser o da máquina
# inteira (TLCLOCK=cpu: TLE em solução certa) e o oom_kill sumia (RE no lugar de MLE). O cage-run pede
# --expand-environment=no e, se o systemd não conhece a opção, segue sem ela.
#
#   bash test-cage-scope.sh        (ou: make test-cage-scope; num juiz, com CAGE_ROOT=<rootfs> se o agente usa)
#
# Parte 1 (sempre): cage-run.sh REAL com systemd-run e bwrap FALSOS, nos três comportamentos do systemd.
# Parte 2 (onde há bwrap de verdade e user manager; senão PULADA): a jaula real queima CPU e estoura a memória.
set -u
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: ${DBG:-}"; ((fail++)); fi; }
fim(){ echo "RESULT: $pass passed, $fail failed"; (( fail == 0 )); exit; }
for x in /usr/bin/time timeout getopt prlimit; do command -v "$x" >/dev/null || { echo "  PULADO: sem $x no host"; fim; }; done
[[ "$(id -un)" != root ]] || { echo "  PULADO: como root o cage-run não usa o escopo do systemd"; fim; }

B="$T/bin"; mkdir -p "$B" "$T/w"; printf '#!/bin/bash\necho oi\n' > "$T/run.sh"; chmod +x "$T/run.sh"
printf '#!/bin/bash\nexit "${BWRC:-0}"\n' > "$B/bwrap"
# o systemd-run falso. MODO: novo = sem a opção, expande ${VAR} (variável ausente = vazio); atual = nunca expande e
# aceita a opção; antigo = não conhece a opção (sai 1). Anota os argumentos em $FALSO_ARGS.
cat > "$B/systemd-run" <<'FALSO'
#!/bin/bash
printf '%s\n' "${*//$'\n'/ }" >> "$FALSO_ARGS"
exp=1
while (( $# )); do case "$1" in
  --expand-environment=no) [[ "$MODO" == antigo ]] && { echo "unrecognized option" >&2; exit 1; }; exp=0; shift;;
  -p) shift 2;; --) shift; break;; --*) shift;; *) break;; esac; done
if [[ "$MODO" == novo && $exp == 1 ]]; then
  a=()
  for x in "$@"; do
    while [[ "$x" =~ \$\{([A-Za-z_][A-Za-z0-9_]*)\} ]]; do n="${BASH_REMATCH[1]}"; x="${x//"\${$n}"/"${!n:-}"}"; done
    a+=("$x")
  done
  set -- "${a[@]}"
fi
exec "$@"
FALSO
chmod +x "$B/bwrap" "$B/systemd-run"
run(){ rm -f "$T/args" "$T/cpu" "$T/mem"
  ( cd "$HERE" && PATH="$B:$PATH" FALSO_ARGS="$T/args" MODO="$1" BWRC="${2:-0}" MOJ_CAGE_CPUSTAT="$T/cpu" MOJ_CAGE_MEMEVENTS="$T/mem" \
      bash cage-run.sh -w "$T/w" -r "$T/run.sh" -s "$T/err" -t "$T/tl" -T 5 -B "$T/bt" -M 600 ) >/dev/null 2>"$T/stderr"; RC=$?
  DBG="rc=$RC args=$(tail -1 "$T/args" 2>/dev/null | head -c 200) mem=$(head -c 40 "$T/mem" 2>/dev/null) err=$(grep -v '^Info' "$T/stderr" | tail -1)"; }

# a prova falsa lê o cgroup de quem roda o teste: só serve se ele não for o raiz (o raiz não tem memory.events)
CG="$(grep -m1 '^0::' /proc/self/cgroup 2>/dev/null | cut -d: -f3-)"
if [[ -n "$CG" && "$CG" != / && -r "/sys/fs/cgroup$CG/memory.events" ]]; then
  for m in novo atual antigo; do
    echo "== systemd-run $m (falso) =="
    run "$m"
    ck "memory.events do cgroup do programa"  'grep -q "^oom_kill " "$T/mem" 2>/dev/null'
    ck "cpu.stat gravado"                     'grep -q "^usage_usec " "$T/cpu" 2>/dev/null'
    ck "limite de memória e OOMPolicy"        'tail -1 "$T/args" | grep -q -- "-p MemoryMax=600M -p MemorySwapMax=0 -p OOMPolicy=continue -- "'
    run "$m" 139
    ck "o exit do programa atravessa"         '(( RC == 139 ))'
  done
else
  echo "  PULADA a parte 1: este processo está no cgroup raiz (${CG:-sem cgroup v2})"
fi

echo "== a jaula de verdade =="
if ! bwrap --version 2>/dev/null | grep -qi bubblewrap; then echo "  PULADA: sem bwrap de verdade"; fim; fi
if ! systemd-run --user --scope --quiet -p MemoryMax=64M true 2>/dev/null; then echo "  PULADA: sem user manager (systemd-run --user)"; fim; fi
real(){ # <script> <MB>
  printf '#!/bin/bash\n%s\n' "$1" > "$T/s.sh"; chmod +x "$T/s.sh"; mkdir -p "$T/d"
  local f; for f in in out err tl bt; do : > "$T/$f"; done; rm -f "$T/cpu" "$T/mem"
  MOJ_CAGE_CPUSTAT="$T/cpu" MOJ_CAGE_MEMEVENTS="$T/mem" bash "$HERE/cage-run.sh" ${CAGE_ROOT:+-R "$CAGE_ROOT"} -d "$T/d" -i "$T/in" \
    -o "$T/out" -r "$T/s.sh" -s "$T/err" -t "$T/tl" -T 20 -B "$T/bt" -M "$2" >/dev/null 2>"$T/stderr"; RC=$?
  US="$(awk '$1=="usage_usec"{print $2}' "$T/cpu" 2>/dev/null)"; OK="$(awk '$1=="oom_kill"{print $2}' "$T/mem" 2>/dev/null)"
  IN="$(awk '$1=="user"||$1=="sys"{s+=$2} END{printf "%d", s*1000000}' "$T/tl" 2>/dev/null)"
  DBG="rc=$RC usage_usec=${US:-nada} dentro=${IN:-nada} oom_kill=${OK:-nada} err=$(grep -v '^Info' "$T/stderr" | tail -1)"; }
real 'i=0; while (( i < 400000 )); do ((i++)); done' 600
ck "CPU do escopo = CPU do programa (+ até 1 s da jaula)" '[[ -n "$US" && "${IN:-0}" -gt 0 ]] && (( US >= IN * 8 / 10 && US <= IN + 1000000 ))'
ck "sem estouro de memória: oom_kill 0"                   '[[ "$OK" == 0 ]]'
real 'a=x; while :; do a="$a$a"; done' 100
ck "estouro de memória: oom_kill > 0"                     '[[ -n "$OK" ]] && (( OK > 0 ))'
fim

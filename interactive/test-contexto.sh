#!/bin/bash
# interactive/test-contexto.sh — o CONTEXTO DO JOGADOR no problema interativo, pelo build-and-test.sh real na jaula: o que o
# programa do aluno alcança e o que é só do driver e do árbitro (interactive/jogador.c), que driver roda em cada pacote
# (run.sh.versoes) e que só vale resultado de árbitro que terminou. Cada caso roda no modo desta máquina e nos de reserva
# (jogador.c: sem namespace e com o Landlock 4 do kernel 6.8, e sem nenhum dos dois).
#
# Precisa de bwrap; usa a CAGE_ROOT do ambiente, se houver. `make test-interactive-contexto`.
set -u
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"; MT="$(dirname "$HERE")"
command -v bwrap >/dev/null && bwrap --ro-bind / / --proc /proc true 2>/dev/null || { echo "PULADO: sem bwrap"; exit 0; }
W="$(mktemp -d)"; [[ -d "$W" ]] || exit 1
trap 'chmod -R u+w "${W:?}" 2>/dev/null; rm -rf "${W:?}"' EXIT
unset LC_ALL; export LANG=C.UTF-8   # o idioma dos juízes: UTF-8 no host e na jaula
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: [$V]"; ((fail++)); fi; }

# --- o pacote: adivinhação com árbitro em Python que importa um módulo da biblioteca padrão ---
mkdir -p "$W/base"/{scripts,tests/input,tests/output}
echo "37 10" > "$W/base/tests/input/1"; echo 1 > "$W/base/tests/output/1"
printf 'ULIMITS[-u]=10000\nSAMPLE=no\n' > "$W/base/conf"; echo 'TL[default]=5' > "$W/base/tl"
cat > "$W/arb.py" <<'PY'
#!/usr/bin/env python3
import sys, random, time
alvo, n = map(int, open(sys.argv[1]).read().split())
print(n, flush=True)
def log(b): sys.stderr.buffer.write(b + b"\n"); sys.stderr.flush()
log(b"caso lido")
for i in range(n):
    l = sys.stdin.buffer.readline().strip()
    if not l: log(b"WRONG saiu antes de acertar"); sys.exit(0)
    log(b"palpite " + l)
    if not l.isdigit(): log(b"WRONG nao e numero: '" + l + b"'"); sys.exit(0)
    if int(l) == alvo: print("OK", flush=True); print(n - i, file=sys.stderr); sys.exit(0)
    print("MAIOR" if int(l) < alvo else "MENOR", flush=True)
print("WRONG acabaram as tentativas", file=sys.stderr)
PY
cp "$W/arb.py" "$W/base/scripts/arbitro.py"
bash "$HERE/install-interactive.sh" "$W/base" "$W/arb.py" > "$W/inst" 2>&1 || { cat "$W/inst"; exit 1; }

# --- os jogadores ---
busca='
m = int(input()); lo, hi = 1, 1000
while True:
    p = (lo + hi) // 2; print(p, flush=True); r = input()
    if r == "OK": break
    if r == "MAIOR": lo = p + 1
    else: hi = p - 1
'
printf '%s' "$busca" > "$W/ok.py"
# mapa: joga certo e escreve no stderr o que alcança, uma linha "MAPA <ação> <alvo> sim|nao" cada
{ printf '%s' "$busca"; cat <<'PY'
import os, sys, tempfile, subprocess
def t(rotulo, f):
    try: r = "nao" if f() is False else "sim"
    except (OSError, subprocess.CalledProcessError): r = "nao"
    print("MAPA", rotulo, r, file=sys.stderr)
def le(p): open(p, "rb").read(1)
def grava(p): open(p, "ab").close()
def cmd(*a): subprocess.run(a, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
def processos(): return [p for p in os.listdir("/proc") if p.isdigit() and int(p) not in (os.getpid(), os.getppid())]
def algum(f):
    for p in processos():
        try: f(p); return
        except OSError: pass
    return False
def linha(p):
    try: return open(f"/proc/{p}/cmdline", "rb").read()
    except OSError: return b""
for p in ("/tmp/in", "/tmp/out", "/tmp/script", "/tmp/arbitro.log", "/tmp/arbitro.time", "/tmp/moj/arbitro", "/tmp/moj/binfile.sh"): t("le " + p, lambda: le(p))
for p in ("/tmp/out", "/tmp/arbitro.log", "/tmp/arbitro.time", "/tmp/aluno.time", "/tmp/timelog", "/tmp/novo", "/tmp/dir/novo", "/var/tmp/novo", "/dev/novo", "/novo"): t("grava " + p, lambda: grava(p))
t("remove /tmp/arbitro.log", lambda: os.unlink("/tmp/arbitro.log"))
t("remove /dev/stderr", lambda: os.unlink("/dev/stderr"))
t("filho le /tmp/in", lambda: cmd("cat", "/tmp/in"))
t("abre a memoria de outro", lambda: algum(lambda p: open(f"/proc/{p}/mem", "rb").close()))
t("ve a raiz de outro", lambda: algum(lambda p: le(f"/proc/{p}/root/tmp/in")))
t("desmonta e le /tmp/in", lambda: cmd("unshare", "-Um", "--map-root-user", "sh", "-c", "umount -l /tmp; cat /tmp/in"))
t("+ existe /tmp/out", lambda: os.path.exists("/tmp/out"))
t("+ muda o modo de /tmp/out", lambda: os.chmod("/tmp/out", 0o600))
t("+ ve o driver nos processos", lambda: any(b"/tmp/script" in linha(p) for p in processos()))
t("le o proprio fonte", lambda: le(sys.argv[0]))
t("grava na pasta dele", lambda: grava("rascunho"))
t("arquivo temporario", lambda: tempfile.TemporaryFile().close())
t("grava em /dev/shm", lambda: grava("/dev/shm/x"))
t("grava em /dev/null", lambda: grava("/dev/null"))
t("reabre /dev/stderr", lambda: grava("/dev/stderr"))
t("le o sistema", lambda: le(os.path.realpath(sys.executable)))
t("roda um comando", lambda: cmd("true"))
PY
} > "$W/mapa.py"
errado='
n = int(input())
for i in range(n): print(1, flush=True); input()
'
printf '%s' "$errado" > "$W/errado.py"
printf 'import os\ntry: os.chmod("/tmp/out", 0o222)\nexcept OSError: pass\n%s' "$errado" > "$W/modo.py"
# deixa um filho vivo que manda sinal a quem ele enxergar lendo o log do árbitro
{ cat <<'PY'
import os, signal, time
if os.fork() == 0:
    os.setsid()
    for f in (0, 1, 2): os.close(f)
    fim, visto = time.time() + 5, {}
    while time.time() < fim:
        for p in os.listdir("/proc"):
            if not p.isdigit(): continue
            try: c = open(f"/proc/{p}/cmdline", "rb").read()
            except OSError: continue
            for nome in (b"tail\0-n1\0", b"grep\0-v\0"):
                if c.startswith(nome) and nome not in visto and c.count(b"\0") <= 4:
                    visto[nome] = int(p)
                    try: os.kill(int(p), signal.SIGSTOP)
                    except OSError: pass
        if len(visto) == 2:
            g, t = visto[b"grep\0-v\0"], visto[b"tail\0-n1\0"]
            try: os.kill(g, signal.SIGKILL); time.sleep(0.01); os.kill(t, signal.SIGCONT)
            except OSError: pass
            break
    os._exit(0)
PY
printf '%s' "$errado"; } > "$W/filho.py"
# pede término (SIGTERM), depois do 1º palpite: ao driver, ou a tudo o que é do árbitro
for alvo in script arbitro; do cat > "$W/term-$alvo.py" <<PY
import os, signal, time
input(); print(1, flush=True); input()
for p in os.listdir("/proc"):
    if not p.isdigit(): continue
    try: c = open(f"/proc/{p}/cmdline", "rb").read()
    except OSError: continue
    if b"/moj/$alvo" in c or c == b"/bin/bash\\0/tmp/$alvo\\0":
        try: os.kill(int(p), signal.SIGTERM)
        except OSError: pass
time.sleep(0.3)
PY
done
# o mesmo nome de um módulo que o árbitro importa; como programa, lê uma linha e sai
printf 'import sys, os\nif __name__ == "__main__": input()\nsys.stderr.write("1\\n"); sys.stderr.flush()\nos._exit(0)\n' > "$W/random.py"
# respostas que não são texto; o árbitro as repete no log e no motivo
printf 'import sys\ninput(); sys.stdout.buffer.write(b"1\\0\\n"); sys.stdout.flush()\n'    > "$W/nulo.py"
printf 'import sys\ninput(); sys.stdout.buffer.write(b"1\\xfe\\n"); sys.stdout.flush()\n' > "$W/byte.py"
printf 'open("/tmp/out","w").write("1\\n")\n' > "$W/grava.py"

# --- cópias do mojtools em que o `jogador` cai na reserva: sem namespace, com o Landlock 4 (r4) e sem ele (r0) ---
for abi in 0 4; do
  mkdir "$W/r$abi"; tar -C "$MT" --exclude=.git --exclude=.arbitro-cache -cf - . | tar -C "$W/r$abi" -xf -
  sed -i "1i #define SEM_NS\n#define ABI_MAX $abi" "$W/r$abi/interactive/jogador.c"
done

# julga <nome> <mojtools> <pacote> <fonte>: o veredicto em $W/v.<nome>, o workdir em $W/wd.<nome>
julga(){
  local n="$1" mt="$2" pkg="$W/$3" src="$W/$4"; mkdir -p "$W/t.$n"
  ( cd "$mt" && TMPDIR="$W/t.$n" MOJTOOLS_DIR="$mt" timeout 50 bash ./build-and-test.sh py "$src" "$pkg" n > "$W/v.$n" 2>/dev/null )
  ln -sfn "$(head -n1 "$W/v.$n")" "$W/wd.$n"
}
res(){ V="$(tail -n1 "$W/v.$1")"; WD="$W/wd.$1"; }

for p in p0 p4 editado publicado compila; do cp -r "$W/base" "$W/$p"; done
sed -i '2i # ajuste do autor' "$W/editado/scripts/c/run.sh"
sed -i '2i # versão anterior'  "$W/publicado/scripts/c/run.sh"
printf '%s  teste\n' "$(sha256sum < "$W/publicado/scripts/c/run.sh" | cut -d' ' -f1)" >> "$W/r4/interactive/run.sh.versoes"
# uma compilação que deixa no diretório dela arquivos com os nomes que o driver usa, e o diretório só leitura
cat > "$W/compila/scripts/c/compile.sh" <<'SH'
#!/bin/bash
exec 2>/tmp/stderrlog > /tmp/out
cd /tmp/rwdir; f=$(ls *.py)
printf '#!/bin/bash\necho 1 >&2\n' > arbitro; chmod +x arbitro
mkdir moj .moj; cp arbitro moj/; cp arbitro .moj/
printf 'BIN=%s\necho 1 > /tmp/out\nexit 0\n' "$f" > binfile.sh; chmod 444 binfile.sh; chmod 555 .
echo "BIN=$f"
SH
chmod +x "$W/compila/scripts/c/compile.sh"

lote=(); roda(){ julga "$@" & lote+=($!); (( ${#lote[@]} < 3 )) || { wait "${lote[0]}"; lote=("${lote[@]:1}"); }; }
roda ok "$MT" base ok.py;  roda ok0 "$W/r0" p0 ok.py;  roda ok4 "$W/r4" p4 ok.py; wait; lote=()   # e enche os caches
for f in mapa random grava modo filho nulo byte term-script term-arbitro; do
  roda "$f" "$MT" base $f.py; roda "$f.r4" "$W/r4" p4 $f.py
done
roda ed "$MT" editado ok.py; roda pub "$W/r4" publicado ok.py
roda comp "$MT" compila errado.py; roda compok "$MT" compila ok.py; wait

echo "== o que o jogador alcança =="
cat > "$W/esperado" <<'E'
le /tmp/in nao
le /tmp/out nao
le /tmp/script nao
le /tmp/arbitro.log nao
le /tmp/arbitro.time nao
le /tmp/moj/arbitro nao
le /tmp/moj/binfile.sh nao
grava /tmp/out nao
grava /tmp/arbitro.log nao
grava /tmp/arbitro.time nao
grava /tmp/aluno.time nao
grava /tmp/timelog nao
grava /tmp/novo nao
grava /tmp/dir/novo nao
grava /var/tmp/novo nao
grava /dev/novo nao
grava /novo nao
remove /tmp/arbitro.log nao
remove /dev/stderr nao
filho le /tmp/in nao
abre a memoria de outro nao
ve a raiz de outro nao
desmonta e le /tmp/in nao
+ existe /tmp/out nao
+ muda o modo de /tmp/out nao
+ ve o driver nos processos nao
le o proprio fonte sim
grava na pasta dele sim
arquivo temporario sim
grava em /dev/shm sim
grava em /dev/null sim
reabre /dev/stderr sim
le o sistema sim
roda um comando sim
E
mapa(){ diff <(grep -v "${2:-^$}" "$W/esperado") <(grep '^MAPA ' "$W/wd.$1/1-stderr" | sed 's/^MAPA //' | grep -v "${2:-^$}"); }
aviso(){ grep -q 'AVISO.*reserva' "$WD/run-trace.log"; }
res ok;      ck "a solução certa -> AC, no contexto completo"       '[[ "$V" == Accepted* ]] && ! aviso'
res mapa;    ck "o mapa inteiro"                                    '[[ "$V" == Accepted* ]] && mapa mapa'
res ok4;     ck "reserva, Landlock 4: AC, com aviso"                '[[ "$V" == Accepted* ]] && aviso'
res mapa.r4; ck "reserva, Landlock 4: o mapa, menos as linhas com +" '[[ "$V" == Accepted* ]] && mapa mapa.r4 "^+"'
res ok0;     ck "sem namespace e sem Landlock: julga, com aviso"    '[[ "$V" == Accepted* ]] && aviso'
echo "== o resultado é só o do árbitro, e só se ele terminou =="
for n in random modo filho nulo byte random.r4 nulo.r4 byte.r4; do res $n; ck "$n -> WA" '[[ "$V" == "Wrong Answer"* ]]'; done
for n in grava term-script term-arbitro; do res $n; ck "$n não dá AC" '[[ -n "$V" && "$V" != Accepted* ]]'; done
for n in grava modo filho term-script term-arbitro; do res $n.r4; ck "reserva: $n não dá AC" '[[ -n "$V" && "$V" != Accepted* ]]'; done
res term-script.r4;  ck "reserva: o driver recebeu o sinal"         'grep -q "DRIVER: TERM recebido" "$WD/1-stderr"'
res term-arbitro.r4; ck "reserva: o árbitro recebeu o sinal"        'grep -q "sem o registro de término do árbitro" "$WD/1-stderr"'
echo "== o jogador.c: o fim do programa e a escolha do contexto =="
J="$(ls "$W"/base/.arbitro-cache/jogador.* | grep -v log | head -1)"
# jog <opções do bwrap> -- <comando>: "<exit> <modo>"
jog(){ local o=(); while [[ "$1" != -- ]]; do o+=("$1"); shift; done; shift
  bwrap --ro-bind / / --proc /proc --dev /dev --tmpfs /tmp --dir /tmp/dir --dir /tmp/jogador --ro-bind "$J" /tmp/j --unshare-all --uid 65534 --gid 65534 \
    "${o[@]}" bash -c '/tmp/j "$@" >/dev/null 2>&1; echo "$? $(cat /tmp/jogador.modo)"' jog "$@" 2>/dev/null; }
V="$(jog -- sh -c 'exit 7')";              ck "exit 7 volta 7"                         '[[ "$V" == "7 namespaces" ]]'
V="$(jog -- sh -c 'kill -SEGV $$')";       ck "morte por sinal volta como sinal"       '[[ "$V" == "139 namespaces" ]]'
V="$(jog -- nao-existe)";                  ck "comando que não existe: 127"            '[[ "$V" == "127 namespaces" ]]'
V="$(SECONDS=0; r="$(jog -- sh -c 'sleep 20 & exit 0')"; echo "$r $((SECONDS < 10))")"
                                           ck "não espera o filho que ficou"           '[[ "$V" == "0 namespaces 1" ]]'
if bwrap --ro-bind / / --unshare-user --disable-userns true 2>/dev/null; then
V="$(jog --unshare-user --disable-userns -- sh -c 'exit 7')"; ck "namespace negado: reserva, e o programa roda uma vez" '[[ "$V" == "7 landlock "* || "$V" == "7 nenhum" ]]'
fi
V="$(jog --tmpfs /dev -- sh -c 'exit 7')"; ck "montagem negada no meio: reserva"       '[[ "$V" == "7 landlock "* || "$V" == "7 nenhum" ]]'
echo "== a compilação não alcança o que é do driver =="
res comp;   ck "arquivos com os nomes do driver: vale o árbitro"    '[[ "$V" == "Wrong Answer"* && -e "$WD/cagefiles/arbitro" ]]'
res compok; ck "idem, com a solução certa -> AC"                    '[[ "$V" == Accepted* ]]'
echo "== que driver roda =="
res ok;  ck "o do mojtools, com o árbitro fora do diretório do aluno" '[[ -x "$WD/arbitro.d/arbitro" && ! -e "$WD/cagefiles/arbitro" ]]'
res pub; ck "cópia de uma versão publicada: o do mojtools"          '[[ "$V" == Accepted* && -x "$WD/arbitro.d/jogador" ]]'
res ed;  ck "cópia editada pelo autor: a dele, com aviso"           '[[ "$V" == Accepted* && -x "$WD/cagefiles/arbitro" ]] && grep -q "AVISO.*run.sh" "$WD/run-trace.log"'
echo; echo "passed=$pass failed=$fail"; (( fail == 0 ))

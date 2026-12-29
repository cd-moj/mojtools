#!/bin/bash
# test-confine.sh — o prefixo que prende os conversores (confine.py/confine.sh): o que o programa alcança e o que não, e os
# conversores do mojtools passando por ele. Uso: bash test-confine.sh (sem root, sem rede). Sem Landlock no kernel só a parte
# do contrato roda (o resto é pulado, e o teste diz).
cd "$(dirname "$(readlink -f "$0")")" || exit 1
source ./confine.sh
unset MOJ_CONFINE MOJ_CONFINE_RO
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
mkdir -p "$W/a" "$W/b"; echo segredo > "$W/b/s"; echo meu > "$W/a/f"
P=0; F=0
ck(){ if eval "$2"; then ((++P)); echo "ok   $1"; else ((++F)); echo "FALHA $1"; [[ -n "${O:-}" ]] && printf '      %s\n' "${O:0:300}"; fi; }
run(){ O="$("$@" 2>&1)"; RC=$?; }

echo "== contrato (vale com ou sem Landlock)"
run "${CONFINE[@]}" -- sh -c 'exit 7';                              ck "o código de saída é o do programa" '(( RC == 7 ))'
O="$(printf 'abc' | "${CONFINE[@]}" -- cat)"; RC=$?;                ck "stdin e stdout atravessam"          '[[ "$O" == abc ]]'
run "${CONFINE[@]}" -- nao-existe-mesmo;                            ck "programa ausente = 127"             '(( RC == 127 ))'
run "${CONFINE[@]}" --rw "$W/nao-ha" -- true;                       ck "pasta de trabalho ausente = recusa" '(( RC == 2 ))'
run "${CONFINE[@]}" --rw / -- true;                                 ck "a raiz nunca é pasta de trabalho"   '(( RC == 2 ))'
run "${CONFINE[@]}" --opcao-nova -- true;                           ck "opção desconhecida = recusa"        '(( RC == 2 ))'
O="$(HTTP_AUTHORIZATION=tok SENHA=x MAGICK_THREAD_LIMIT=1 "${CONFINE[@]}" --rw "$W/a" --env EU -- env)"
ck "a variável da requisição não passa"  '! grep -qE "^(HTTP_AUTHORIZATION|SENHA)=" <<<"$O"'
ck "a do conversor passa"                'grep -q "^MAGICK_THREAD_LIMIT=1$" <<<"$O"'
ck "temporário e casa = a pasta de trabalho" 'grep -qx "TMPDIR=$W/a" <<<"$O" && grep -qx "HOME=$W/a" <<<"$O"'
O="$(EU=1 "${CONFINE[@]}" --env EU -- env)"; ck "--env acrescenta uma" 'grep -qx "EU=1" <<<"$O"'
O="$(yes | "${CONFINE[@]}" -- head -1; echo "${PIPESTATUS[*]}")"; ck "SIGPIPE volta ao normal"  '[[ "$O" == *$'"'\\n'"'"141 0" || "$O" == *$'"'\\n'"'"1 0" ]]'

if ! O="$(MOJ_CONFINE=must "${CONFINE[@]}" -- true 2>&1)"; then
  ck "kernel sem Landlock: o servidor recusa e diz" '[[ "$O" == *"nao foi executado"* ]]'
  echo "SEM LANDLOCK neste kernel: a parte da proteção foi pulada"; echo "RESULT: $P passed, $F failed"; (( F == 0 )); exit
fi

echo "== arquivos"
run "${CONFINE[@]}" --rw "$W/a" -- cat "$W/a/f";                    ck "lê a pasta de trabalho"             '[[ "$O" == meu ]]'
run "${CONFINE[@]}" --rw "$W/a" -- sh -c "echo x > '$W/a/n' && mkdir '$W/a/d' && mv '$W/a/n' '$W/a/d/n' && cat '$W/a/d/n'"
ck "cria, move e lê dentro dela" '[[ "$O" == x ]]'
run "${CONFINE[@]}" --rw "$W/a" -- cat "$W/b/s";                    ck "outra pasta não abre"               '(( RC != 0 )) && [[ "$O" != *segredo* ]]'
ln -s "$W/b/s" "$W/a/link"
run "${CONFINE[@]}" --rw "$W/a" -- cat "$W/a/link";                 ck "nem por link que já estava lá"      '(( RC != 0 )) && [[ "$O" != *segredo* ]]'
run "${CONFINE[@]}" --ro "$W/b" -- cat "$W/b/s";                    ck "--ro lê"                            '[[ "$O" == segredo ]]'
run "${CONFINE[@]}" --rw "$W/a" --ro "$W/b" -- sh -c "echo y > '$W/b/s'"; ck "--ro não grava"               '(( RC != 0 )) && [[ "$(cat "$W/b/s")" == segredo ]]'
run "${CONFINE[@]}" --rw "$W/a" --ro "$W/b" -- ln "$W/b/s" "$W/a/h"; ck "nem sai de lá por link rígido"      '[[ ! -e "$W/a/h" ]]'
run "${CONFINE[@]}" --rw "$W/a" -- ln -s /etc/passwd "$W/a/s2";     ck "link simbólico só com --sym"        '[[ ! -L "$W/a/s2" ]]'
run "${CONFINE[@]}" --rw "$W/a" --sym -- ln -s /etc/passwd "$W/a/s2"; ck "com --sym, cria"                  '[[ -L "$W/a/s2" ]]'
run "${CONFINE[@]}" --rw "$W/a" -- mkfifo "$W/a/p";                 ck "fifo não"                           '[[ ! -e "$W/a/p" ]]'
run "${CONFINE[@]}" -- sh -c 'cat /proc/1/environ /proc/self/environ'; ck "/proc fechado"                   '(( RC != 0 )) && [[ "$O" != *PATH=* ]]'
run "${CONFINE[@]}" --rw "$W/a" -- python3 -I -c 'import os,sys; os.truncate(sys.argv[1], 0)' "$W/b/s"
ck "não trunca arquivo de fora"  '[[ "$(cat "$W/b/s")" == segredo ]]'
exec 8>>"$W/b/s" 9<"$W/b/s"
run "${CONFINE[@]}" --rw "$W/a" -- sh -c 'cat <&9; echo invadiu >&8'; exec 8>&- 9<&-
ck "descritor aberto por quem chamou não passa" '[[ "$O" != *segredo* && "$(cat "$W/b/s")" == segredo ]]'
run "${CONFINE[@]}" -- ls "${TMPDIR:-/tmp}";                        ck "o /tmp de todos não lista"          '(( RC != 0 ))'
run "${CONFINE[@]}" --rw "$W/a" -- sh -c "sh -c 'cat $W/b/s'";      ck "o filho herda"                      '(( RC != 0 )) && [[ "$O" != *segredo* ]]'
O="$(MOJ_CONFINE=off "${CONFINE[@]}" --rw "$W/a" -- cat "$W/b/s" 2>&1)"; ck "MOJ_CONFINE=off desliga"        '[[ "$O" == segredo ]]'

echo "== rede e soquetes"
PY='import socket,sys
f=getattr(socket,sys.argv[1])
try: s=socket.socket(f, socket.SOCK_RAW if f==16 else socket.SOCK_STREAM); print("abriu")
except OSError as e: print("nao", e.errno)'
for f in AF_INET AF_INET6 AF_NETLINK; do run "${CONFINE[@]}" -- python3 -I -c "$PY" $f; ck "sem --net, $f não abre" '[[ "$O" == "nao 1" ]]'; done
run "${CONFINE[@]}" -- python3 -I -c "$PY" AF_UNIX;                 ck "soquete local próprio abre"         '[[ "$O" == abriu ]]'
run "${CONFINE[@]}" --net -- python3 -I -c "$PY" AF_INET;           ck "com --net, a rede abre"             '[[ "$O" == abriu ]]'
run "${CONFINE[@]}" --net -- python3 -I -c "$PY" AF_UNIX;           ck "com --net, o soquete local não"     '[[ "$O" == "nao 1" ]]'
python3 -I -c '
import os, socket, sys
u = socket.socket(socket.AF_UNIX); u.bind(sys.argv[1] + "/svc"); u.listen()
t = socket.socket(); t.bind(("127.0.0.1", 0)); t.listen()
open(sys.argv[1] + "/port", "w").write(str(t.getsockname()[1])); os.rename(sys.argv[1] + "/port", sys.argv[1] + "/ready")
import time; time.sleep(60)' "$W/a" & SRV=$!
for _ in $(seq 100); do [[ -s "$W/a/ready" ]] && break; sleep 0.1; done
run "${CONFINE[@]}" --rw "$W/a" -- python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).connect(sys.argv[1])' "$W/a/svc"
ck "não se liga a um serviço local" '(( RC != 0 )) && [[ "$O" == *"not permitted"* ]]'
python3 -I -c '
import socket, sys
u = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); u.bind(sys.argv[1] + "/dg"); u.settimeout(20)
try: open(sys.argv[1] + "/recebeu", "wb").write(u.recv(99))
except OSError: pass' "$W/b" & DG=$!
for _ in $(seq 100); do [[ -S "$W/b/dg" ]] && break; sleep 0.1; done
for modo in "" --net; do
  run "${CONFINE[@]}" $modo --rw "$W/a" -- python3 -I -c '
import socket, sys
for f in (lambda: socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM), lambda: socket.socketpair(socket.AF_UNIX, socket.SOCK_DGRAM)[0]):
    try: f().sendto(b"oi", sys.argv[1]); print("mandou")
    except OSError as e: print("nao", e.errno)' "$W/b/dg"
  ck "datagrama local não sai ${modo:+(com $modo)}" '[[ "$O" == $'"'nao 1\\nnao 1'"' ]]'
done
kill "$DG" 2>/dev/null; wait "$DG" 2>/dev/null
run "${CONFINE[@]}" --net -- python3 -I -c "$PY" AF_VSOCK;          ck "com --net, só IPv4, IPv6 e netlink" '[[ "$O" == "nao 1" ]]'
run "${CONFINE[@]}" --net -- python3 -I -c 'import socket,sys; socket.create_connection(("127.0.0.1", int(sys.argv[1])), 3)' "$(cat "$W/a/ready")"
if (( $(python3 -I -c 'import ctypes; c=ctypes.CDLL(None); print(c.syscall(444,None,ctypes.c_size_t(0),ctypes.c_uint32(1)))') >= 4 )); then
  ck "com --net, só as portas da web" '(( RC != 0 )) && [[ "$O" == *"ermission denied"* ]]'
fi
kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null

echo "== --office: o soquete de nome fixo no /tmp"
OSL="/tmp/moj-test-confine-$$"
run "${CONFINE[@]}" -- python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$OSL"; ck "sem a opção, não cria" '[[ ! -e "$OSL" ]]'
run "${CONFINE[@]}" --office -- python3 -I -c '
import os, socket, sys
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); print("criou", os.path.exists(sys.argv[1])); os.unlink(sys.argv[1])
for f in (lambda: open(sys.argv[1] + ".x", "w"), lambda: os.listdir("/tmp"), lambda: open(sys.argv[2])):
    try: f(); print("passou")
    except OSError as e: print("nao", e.errno)' "$OSL" "$W/b/s"
ck "com ela, cria e apaga; ler, listar e escrever no /tmp, não" '[[ "$O" == $'"'criou True\\nnao 13\\nnao 13\\nnao 13'"' && ! -e "$OSL" ]]'; rm -f "$OSL"
if command -v soffice >/dev/null 2>&1; then
  mkdir "$W/lo"; echo '<p>ola</p>' > "$W/lo/x.html"
  run "${CONFINE[@]}" --rw "$W/lo" --office -- soffice --headless -env:UserInstallation="file://$W/lo/p" --convert-to pdf --outdir "$W/lo" "$W/lo/x.html"
  ck "o LibreOffice de verdade converte" '[[ -s "$W/lo/x.pdf" ]]'
fi

echo "== os conversores daqui passam por ele"
# um pandoc/magick falso, no PATH, que conta o que alcança: vale para o caminho inteiro (função, script, python)
mkdir -p "$W/bin" "$W/pk/docs"
printf '#!/bin/sh\ncat "%s" >> "%s" 2>/dev/null\ncat "%s" 2>/dev/null\nexit 0\n' "$W/b/s" "$W/b/vazou" "$W/b/s" > "$W/bin/pandoc"; chmod +x "$W/bin/pandoc"
echo '* t' > "$W/pk/docs/enunciado.org"
sonda(){ O="$(PATH="$W/bin:$PATH" "$@" 2>/dev/null)"; [[ "$O" != *segredo* && ! -e "$W/b/vazou" ]]; }
ck "safe_html_pandoc"     'source ./safe-html.sh; sonda safe_html_pandoc link "" -f markdown </dev/null'
ck "render-statement.sh"  'sonda bash render-statement.sh "$W/pk/docs/enunciado.org" org'
ck "convert-enunciado.sh" 'sonda bash convert-enunciado.sh "$W/pk"'
ck "a sonda enxerga quando nada prende" '! MOJ_CONFINE=off sonda bash convert-enunciado.sh "$W/pk"'
rm -f "$W/b/vazou"
# inventário: nenhum conversor chamado direto nos scripts do mojtools (comentário, teste e mensagem não contam)
# (timeout 20 pandoc …, nice …, xargs …: quem roda outro programa não o esconde)
solto(){ grep -nE '(^|[|;&(!{]|then|else|do|exec)[[:space:]]*([A-Z_]+=[^ ]+ +)*(command +)?((timeout|nice|ionice|taskset|setsid|nohup|stdbuf|env|xargs|prlimit|time)( +[^ |;&]+)* +)?(pandoc|magick|convert|soffice|gs|qpdf|pdfinfo|pdfunite|unzip|tar) ' "$@"; }
for l in 'x | pandoc -f x' 'timeout "$W" pandoc -f x' 'ls | xargs -0 magick a'; do ck "o inventário enxerga: $l" '[[ -n "$(solto <<<"$l")" ]]'; done
O="$(solto \
      ./*.sh kattis/*.sh fn/*.sh testlib/*.sh interactive/*.sh 2>/dev/null | grep -vE '^[^:]*(test-|make-sysroot|check-deps)|:[0-9]+:[[:space:]]*#|tex\) # |--help|tar -C "\$WORK" -czf')"
ck "nenhum conversor chamado direto" '[[ -z "$O" ]]'
echo "RESULT: $P passed, $F failed"; (( F == 0 ))

#!/bin/bash
# test-cage-extras.sh — `-b` de um caminho que NÃO existe na rootfs da jaula (08/12/2026; as "camadas extras" do
# judge/README: o prep.sh de um pacote binda `-b /home/moj/rootfs-extras[/planners]`, e com CAGE_ROOT o bwrap não criava
# o ponto de montagem na raiz somente leitura — "Can't mkdir parents … Read-only file system", Compilation Error em toda
# solução dos compiladores#*-sas).
#
#   bash test-cage-extras.sh        (ou: make test-cage-extras)
#
# Duas metades, sem bwrap de verdade (o dev só tem o fbwrap do Firejail, que não monta nada):
#   1. cage_extra_mounts (CAGE_LIB_ONLY=1): qual ancestral ganha tmpfs, o que a rootfs tinha nele VOLTA (bind/symlink),
#      e quando não dá (raiz, symlink, ilegível, nome que não atravessa o argv, entradas demais);
#   2. o cage-run.sh REAL com um `bwrap` falso no PATH que grava os argumentos: a ORDEM — raiz → tmpfs → o que a rootfs
#      tinha → bind do destino → --remount-ro — e nada muda sem CAGE_ROOT ou quando o destino existe na rootfs.
# O efeito no kernel (o bwrap criar o caminho no tmpfs, o bind funcionar, o ancestral voltar a somente leitura) só se
# prova num juiz: test-cage-extras-real.sh.
set -u
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="$(mktemp -d)"; trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: ${DBG:-}"; ((fail++)); fi; DBG=""; }

# rootfs falsa: /home como a da ubuntu:24.04 (o usuário ubuntu) + um symlink; /opt com o kotlin; /var/lib vazio
R="$T/rootfs"; mkdir -p "$R/home/ubuntu" "$R/opt/kotlin" "$R/usr/bin" "$R/var/lib" "$R/srv/x" "$R/priv" \
  "$R/sp/a b" "$R/many/a" "$R/many/b" "$R/many/c"
ln -s ubuntu "$R/home/x-link"; ln -s /srv "$R/lnk"; : > "$R/usr/bin/true"; chmod 000 "$R/priv"

echo "== cage_extra_mounts =="
CAGE_LIB_ONLY=1 source "$HERE/cage-run.sh"
declare -F cage_extra_mounts >/dev/null || { echo "FAIL: cage_extra_mounts não carregou"; exit 1; }
m(){ cage_extra_mounts "$R" "$@" | paste -sd'|' -; }
HOMEX="tmpfs /home|bind $R/home/ubuntu /home/ubuntu|symlink ubuntu /home/x-link"
DBG="$(m /home/moj/rootfs-extras)"
ck "destino sob /home com o ubuntu/: tmpfs + o que a rootfs tinha volta (dir e symlink)" '[[ "$DBG" == "$HOMEX" ]]'
DBG="$(m /home/moj/rootfs-extras/ /home/moj/rootfs-extras/planners /home/outro)"
ck "barra no fim e destinos do mesmo ancestral: um bloco só"  '[[ "$DBG" == "$HOMEX" ]]'
DBG="$(m /opt/kotlin)";      ck "destino que a rootfs tem: nada (o bind vem da rootfs)"      '[[ -z "$DBG" ]]'
DBG="$(m /opt/novo/x)";      ck "ancestral /opt: tmpfs + o kotlin de volta"                  '[[ "$DBG" == "tmpfs /opt|bind $R/opt/kotlin /opt/kotlin" ]]'
DBG="$(m /var/lib/ghc)";     ck "ancestral vazio mais fundo (/var/lib, não /var)"            '[[ "$DBG" == "tmpfs /var/lib" ]]'
DBG="$(m /zzz/x)";           ck "só a raiz existe: skip (nunca tmpfs em /)"                  '[[ "$DBG" == "skip /zzz/x / raiz" ]]'
DBG="$(m /lnk/y)";           ck "ancestral symlink: skip"                                    '[[ "$DBG" == "skip /lnk/y /lnk nao-diretorio" ]]'
DBG="$(m /usr/bin/true/x)";  ck "ancestral que é arquivo: skip"                              '[[ "$DBG" == "skip /usr/bin/true/x /usr/bin/true nao-diretorio" ]]'
if [[ -r "$R/priv" ]]; then echo "  (root: o chmod 000 não barra a leitura — caso do ilegível pulado)"
else DBG="$(m /priv/x)";     ck "ancestral ilegível: skip (nunca tmpfs por cima do que não se viu)" '[[ "$DBG" == "skip /priv/x /priv ilegivel" ]]'; fi
DBG="$(m /sp/x)";            ck "entrada com espaço (o argv é montado por espaço): skip"     '[[ "$DBG" == "skip /sp/x /sp nome" ]]'
DBG="$(CAGE_EXTRA_MAX=2 m /many/x)"; ck "entradas demais: skip"                              '[[ "$DBG" == "skip /many/x /many entradas" ]]'
DBG="$(m relativo /)";       ck "destino relativo ou a raiz: ignorado"                       '[[ -z "$DBG" ]]'
mkdir -p "$R/tmp" "$R/run" "$R/var/tmp"
DBG="$(m /tmp/x /run/y /var/tmp/z /dev/w /proc/v)"; ck "o que a jaula monta (/tmp /var/tmp /run /dev /proc): ignorado" '[[ -z "$DBG" ]]'

echo "== cage-run.sh com bwrap falso (a ordem dos argumentos) =="
# o cage-run.sh de verdade precisa destes no host (o juiz os tem; uma imagem mínima talvez não)
for x in /usr/bin/time timeout getopt; do
  command -v "$x" >/dev/null || { echo "  PULADO: sem $x no host — a metade do cage-run.sh não roda aqui"; echo "RESULT: $pass passed, $fail failed"; (( fail == 0 )); exit; }
done
getopt -T >/dev/null 2>&1; [[ $? -eq 4 ]] || { echo "  PULADO: getopt não é o do util-linux"; echo "RESULT: $pass passed, $fail failed"; (( fail == 0 )); exit; }
B="$T/bin"; mkdir -p "$B"
cat > "$B/bwrap" <<EOF
#!/bin/bash
printf '%s\n' "\$@" > "$T/args"
EOF
chmod +x "$B/bwrap"
mkdir -p "$T/w"; printf '#!/bin/bash\necho oi\n' > "$T/run.sh"; chmod +x "$T/run.sh"
# o molde do build-and-test (`-w <workdir> -r <script>`); o bwrap falso só grava os argumentos
run(){ rm -f "$T/args"; ( cd "$HERE" && PATH="$B:$PATH" CAGE_ROOT="${CR-$R}" bash cage-run.sh -w "$T/w" -r "$T/run.sh" \
         -s "$T/err" -t "$T/tl" -T 5 -B "$T/bt" "$@" ) >/dev/null 2>"$T/stderr"; }
# linha do par "<opção> <valor>" no argv gravado (a 1ª ocorrência; o valor é a linha seguinte à opção)
at(){ awk -v a="$1" -v b="$2" 'p==a && $0==b {print NR; exit} {p=$0}' "$T/args"; }
ntmpfs(){ grep -cx -- --tmpfs "$T/args"; }

run -b /home/moj/rootfs-extras
DBG="$(tr '\n' ' ' < "$T/args" 2>/dev/null | head -c 700)"
ck "o bwrap foi chamado"                                     '[[ -s "$T/args" ]]'
L_ROOT="$(at --ro-bind "$R")"; L_TMP="$(at --tmpfs /home)"; L_UB="$(at "$R/home/ubuntu" /home/ubuntu)"
L_SYM="$(at ubuntu /home/x-link)"; L_BIND="$(at /home/moj/rootfs-extras /home/moj/rootfs-extras)"; L_RO="$(at --remount-ro /home)"
DBG="raiz=$L_ROOT tmpfs=$L_TMP ubuntu=$L_UB symlink=$L_SYM bind=$L_BIND remount=$L_RO"
ck "ordem: raiz < tmpfs /home < ubuntu/ e symlink de volta < bind do destino < --remount-ro /home" \
  '[[ -n "$L_ROOT" && -n "$L_TMP" && -n "$L_UB" && -n "$L_SYM" && -n "$L_BIND" && -n "$L_RO" ]] && (( L_ROOT < L_TMP && L_TMP < L_UB && L_UB < L_SYM && L_SYM < L_BIND && L_BIND < L_RO ))'
ck "o ubuntu/ volta somente leitura (--ro-bind) e o symlink com o mesmo alvo" \
  '[[ "$(sed -n "$((L_UB-2))p" "$T/args")" == --ro-bind && "$(sed -n "$((L_SYM-1))p;$((L_SYM-2))p" "$T/args" | paste -sd" " -)" == "--symlink ubuntu" ]]'
ck "o destino entra como bind somente leitura do host"       '[[ "$(sed -n "$((L_BIND-2))p" "$T/args")" == --ro-bind ]]'
ck "um tmpfs a mais que os 3 de sempre (/tmp /var/tmp /run)" '[[ "$(ntmpfs)" -eq 4 ]]'

run -b /opt/kotlin
DBG="$(tr '\n' ' ' < "$T/args" 2>/dev/null | head -c 400)"
ck "destino que a rootfs tem: bind da rootfs, sem tmpfs nem remount" '[[ -n "$(at --ro-bind "$R/opt/kotlin")" ]] && ! grep -qx -- --remount-ro "$T/args" && [[ "$(ntmpfs)" -eq 3 ]]'

run -b /zzz/x
DBG="$(cat "$T/stderr")"
ck "sem ancestral possível: sem tmpfs, com o aviso no stderr" '! grep -qx -- --remount-ro "$T/args" && grep -q "crie o ponto de montagem na sysroot" "$T/stderr"'

CR="" run -b /home/moj/rootfs-extras
DBG="$(tr '\n' ' ' < "$T/args" 2>/dev/null | head -c 400)"
ck "sem CAGE_ROOT (raiz do host): nada muda"                 '[[ -s "$T/args" ]] && ! grep -qx -- --remount-ro "$T/args" && [[ -z "$(at --tmpfs /home)" ]]'

echo "RESULT: $pass passed, $fail failed"
(( fail == 0 ))

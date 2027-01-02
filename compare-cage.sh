#!/bin/bash
# compare-cage.sh — o COMPARADOR do pacote roda DENTRO da jaula.
#
# O comparador (scripts/compare.sh, o checker testlib, o output_validator do Kattis) é código do AUTOR do problema e lê
# a saída do ALUNO. Regra: ele só enxerga os programas da rootfs, o próprio pacote e os três arquivos da comparação, tudo
# somente leitura; não tem rede, nem o ambiente do juiz, e tem teto de tempo, memória, processos e tamanho do log. Comparador
# que passa de um teto, ou que não sai com 4/5/6, é erro do PROBLEMA (UE), nunca do aluno.
#
# Uso (build-and-test.sh):
#   compare-cage.sh prepare <compare.sh> <pacote> <dir>       uma vez por julgamento: compila o checker e monta a jaula
#        imprime um caminho quando o comparador é um dos NOSSOS (conteúdo idêntico): quem chama o executa direto
#   compare-cage.sh run <dir> <saída do time> <esperada> <entrada>      uma vez por teste
#        sai com 4=AC 5=AC,PE 6=WA; qualquer outro = UE. O que o comparador imprime sai no stdout.
#
# Dentro da jaula:  /tmp/pkg = o pacote · /tmp/cmp/<arquivo> = o que não é do pacote (a saída do time) ·
#   /tmp/mojtools = as pontes (testlib/, interactive/, checkers/, lang/compare.sh) · /tmp/work = diretório de trabalho.
# REPRODUTÍVEL: os programas são os da ROOTFS (awk, bc, jq, grep, python3…), o locale é sempre C.UTF-8 e o `awk` é o gawk,
# com que os compares do acervo sempre rodaram — o mawk lê "nan", "inf" e "0x10" de outro jeito, e a tolerância numérica
# daria outro veredicto. O juiz não entra na conta. Rootfs antiga, sem essas ferramentas (RAIZ_TEM), ou CAGE_ROOT vazio:
# valem os programas do host, e o check-deps.sh acusa.
# Ambiente: CAGE_ROOT (a rootfs), MOJ_ROOTFS_EXTRAS (as camadas extras do juiz, padrão ~/rootfs-extras),
#   MOJ_COMPARE_BINDS (o EXTRABINDINGS do prep.sh: "-b <dir> …"), CAGE_CPUS (pin: as CPUs do teste, as mesmas da jaula da
#   solução), MOJ_COMPARE_DONO (pid do julgamento: o escopo do systemd dura enquanto ele viver), MOJ_COMPARE_TL (s, padrão 60, teto 300), MOJ_COMPARE_MEMMB (padrão 2048, teto 8192).
set -u
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd -P)"

_teto(){ # <valor> <padrão> <teto>: inteiro de 1 ao teto
  local v="$1"; [[ "$v" =~ ^[0-9]{1,6}$ ]] && (( 10#$v >= 1 )) || v="$2"
  v=$((10#$v)); (( v > $3 )) && v="$3"; echo "$v"; }
TL="$(_teto "${MOJ_COMPARE_TL:-}" 60 300)"
MEM="$(_teto "${MOJ_COMPARE_MEMMB:-}" 2048 8192)"
LOGMAX=$((16*1024*1024))   # o -log.compare: o resto é lido e jogado fora (o comparador não leva SIGPIPE)
TASKS=512
TRAVADAS=3                 # estouros de tempo num julgamento; depois disso os testes que faltam são UE sem rodar

# o que a rootfs precisa ter para o comparador rodar nela (o Containerfile instala; o check-deps.sh confere a mesma lista)
RAIZ_TEM=(gawk mawk bc jq g++)
# raiz do host: do /etc, só o que os programas precisam para abrir (alternatives = para onde aponta o awk; ld.so.* = as
# bibliotecas; o resto é configuração dos interpretadores)
ETC=(/etc/alternatives /etc/ld.so.cache /etc/ld.so.conf /etc/ld.so.conf.d /etc/localtime /etc/perl /etc/python3*)

_raiz(){ # imprime a rootfs, se ela serve ao comparador
  local r="${CAGE_ROOT:-}" b; [[ -n "$r" && -d "$r" ]] || return 0
  for b in "${RAIZ_TEM[@]}"; do [[ -x "$r/usr/bin/$b" ]] || return 0; done
  printf '%s\n' "$r"; }

# UM ESCOPO DO SYSTEMD POR JULGAMENTO, e dentro dele um grupo (cgroup v2) por comparação, com os mesmos tetos. Quem abre
# escopo é o gerenciador do usuário, um processo só: com os 27 slots ocupados, um escopo por teste esperava 0,3 s na fila e
# gastava quase uma CPU inteira, tirada de quem estivesse julgando nela. O grupo se cria direto no kernel.
# _grupo <caminho> <MB>: cria o grupo com os tetos (o que passa da memória morre inteiro)
_grupo(){ mkdir "$1" 2>/dev/null && echo $(($2*1024*1024)) > "$1/memory.max" && echo "$TASKS" > "$1/pids.max" \
  && { [[ ! -e "$1/memory.swap.max" ]] || echo 0 > "$1/memory.swap.max"; } && echo 1 > "$1/memory.oom.group"; } 2>/dev/null
# _desfaz <caminho>: mata o que sobrou no grupo e o remove
_desfaz(){ local k; echo 1 > "$1/cgroup.kill"; for ((k=0; k<100; k++)); do rmdir "$1" && return 0; [[ -d "$1" ]] || return 0; sleep .01; done; } 2>/dev/null
# _abre_escopo <dir> <systemd-run …>: abre o escopo do julgamento e grava o caminho dele em <dir>/grupo. Falha (sem
# MOJ_COMPARE_DONO, cgroup v1, chamador que não pode mudar de grupo) = um escopo por comparação.
_abre_escopo(){
  local j="$1" dono="${MOJ_COMPARE_DONO:-}" pid g k; shift
  [[ "$dono" =~ ^[1-9][0-9]*$ ]] && kill -0 "$dono" 2>/dev/null || return 1
  rm -f "$j/grupo"
  "$@" -p Delegate=yes -p MemorySwapMax=0 -p TasksMax=infinity -- /bin/bash -c '
    g="/sys/fs/cgroup$(cut -d: -f3- /proc/self/cgroup)"; [[ -e "$g/cgroup.procs" ]] || exit 1
    mkdir "$g/guarda" && echo $$ > "$g/guarda/cgroup.procs" && echo "+memory +pids" > "$g/cgroup.subtree_control" || exit 1
    printf "%s" "$g" > "$1.tmp" && mv "$1.tmp" "$1" || exit 1
    exec tail --pid="$2" -f /dev/null' guarda "$j/grupo" "$dono" < /dev/null > /dev/null 2>&1 &
  pid=$!
  for ((k=0; k<1000; k++)); do [[ -s "$j/grupo" ]] && break; kill -0 "$pid" 2>/dev/null || break; sleep .01; done
  # a prova: um processo daqui entra mesmo num grupo de lá?
  if g="$(cat "$j/grupo" 2>/dev/null)" && [[ -n "$g" ]] && _grupo "$g/prova" "$MEM" && /bin/bash -c "$ENTRA" "$g/prova" true 2>/dev/null; then _desfaz "$g/prova"; return 0; fi
  kill "$pid" 2>/dev/null; rm -f "$j/grupo"; return 1; }
# entra no grupo e vira o comando; sem conseguir entrar, não roda nada sem teto
ENTRA='echo $$ > "$0/cgroup.procs" || exit 125; exec "$@"'

preparar(){
  local cmp="$1" pkg="$2" j="$3" d bin k root a b c
  local -a A=() P=() xb=() xd=() xr=()
  # Comparador do MOJ: roda o NOSSO arquivo, direto. O pacote só é reconhecido pelo CONTEÚDO.
  if cmp -s -- "$cmp" "$HERE/lang/compare.sh"; then echo "$HERE/lang/compare.sh"; return 0; fi
  if cmp -s -- "$cmp" "$HERE/interactive/compare-stub.sh"; then echo "$HERE/interactive/compare.sh"; return 0; fi
  if [[ "$cmp" == "$HERE"/lang/*/compare.sh && "$cmp" != "$pkg"/* ]]; then echo "$cmp"; return 0; fi

  mkdir -p "$j" || return 1
  if [[ "$cmp" != "$pkg"/* ]]; then echo "compare-cage: o comparador está fora do pacote: $cmp" > "$j/erro"; return 0; fi

  # O checker testlib se compila aqui (na jaula, pela ponte), antes dos testes; os testes só leem o binário. Quem chama a
  # ponte pode ser outro script do pacote, chamado pelo compare.sh (um interativo com checker depois do árbitro).
  bin=""
  if [[ -f "$pkg/scripts/checker.cpp" ]] && grep -rqsIE --exclude='*.cpp' --exclude='*.h' 'checker-bridge|checker\.cpp' "$cmp" "$pkg/scripts"; then
    if ! bin="$(MOJTOOLS_DIR="$HERE" bash "$HERE/testlib/checker-bridge.sh" --build --pkg "$pkg" 2> "$j/build.err")"; then
      { printf '%s\n' "$bin"; cat "$j/build.err"; } > "$j/erro"; return 0
    fi
  fi

  # As camadas extras do juiz (~/rootfs-extras: planejadores e afins) entram SEMPRE: o comparador é um só para todas as
  # linguagens, e o prep.sh que as pede para o aluno é por linguagem. Mais o que esse prep.sh pede (EXTRABINDINGS), se existe.
  c="${MOJ_ROOTFS_EXTRAS:-${HOME:-}/rootfs-extras}"; c="${c%/}"
  [[ "$c" == /?*/* && -d "$c" ]] && xd+=("$c")
  read -ra xb <<<"${MOJ_COMPARE_BINDS:-}"
  for ((k=0; k<${#xb[@]}; k++)); do
    case "${xb[k]}" in -b|--bind) d="${xb[k+1]:-}"; ((k++)); [[ "$d" == /?* && -e "$d" && "$d/" != "$c"/* ]] && xd+=("$d");; esac
  done

  root="$(_raiz)"
  if [[ -n "$root" ]]; then
    A+=(--ro-bind "$root" / --proc /proc --tmpfs /run)
    if (( ${#xd[@]} )); then    # o ponto de montagem que a rootfs não tem: a mesma regra da jaula da solução
      while read -r k a b c; do
        case "$k" in tmpfs) A+=(--tmpfs "$a"); xr+=(--remount-ro "$a");; bind) A+=(--ro-bind "$a" "$b");; symlink) A+=(--symlink "$a" "$b");;
          skip) echo "compare-cage: -b $a: não existe na rootfs ($root) e não dá p/ montar em $b ($c)" >&2;; esac
      done < <(CAGE_LIB_ONLY=1; . "$HERE/cage-run.sh"; cage_extra_mounts "$root" "${xd[@]}")
    fi
    # as máscaras do cage-run.sh, e o awk: /usr/bin/awk -> alternatives -> mawk, que aqui é o gawk
    for d in /etc/shadow /etc/gshadow /etc/shadow- /etc/gshadow- /etc/passwd- /etc/group- /etc/sudoers /etc/machine-id /etc/krb5.keytab; do
      [[ -e "$root$d" ]] && A+=(--ro-bind /dev/null "$d"); done
    for d in /etc/sudoers.d /etc/ssh /etc/ssl/private; do [[ -d "$root$d" ]] && { A+=(--tmpfs "$d"); xr+=(--remount-ro "$d"); }; done
    A+=(--ro-bind "$root/usr/bin/gawk" /usr/bin/mawk); xr+=(--remount-ro /run)
  else
    A+=(--ro-bind /usr /usr --proc /proc)
    for d in /lib /lib64 /bin /sbin "${ETC[@]}"; do [[ -e "$d" ]] && A+=(--ro-bind "$d" "$d"); done
  fi
  A+=(--dev /dev --size $((64*1024*1024)) --tmpfs /dev/shm --remount-ro /dev
      --size $((1024*1024*1024)) --tmpfs /tmp --size $((64*1024*1024)) --tmpfs /var/tmp)
  getent passwd 65534 > "$j/passwd"; getent group 65534 > "$j/group"
  A+=(--ro-bind "$j/passwd" /etc/passwd --ro-bind "$j/group" /etc/group)
  for d in "${xd[@]}"; do A+=(--ro-bind "$d" "$d"); done

  A+=(--ro-bind "$pkg" /tmp/pkg --dir /tmp/work --dir /tmp/cmp --dir /tmp/mojtools/lang)
  for d in testlib interactive checkers lang/compare.sh; do [[ -e "$HERE/$d" ]] && A+=(--ro-bind "$HERE/$d" "/tmp/mojtools/$d"); done
  # fechada a escrita em tudo o mais, só /tmp, /var/tmp e /dev/shm aceitam arquivo, com tamanho
  A+=("${xr[@]}" --remount-ro /)
  A+=(--unshare-all --die-with-parent --new-session --uid 65534 --gid 65534 --cap-drop ALL --chdir /tmp/work --clearenv
      --setenv PATH /usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin --setenv HOME /tmp/work --setenv TMPDIR /tmp
      --setenv MOJTOOLS_DIR /tmp/mojtools --setenv LANG C.UTF-8)
  [[ -n "$bin" ]] && A+=(--ro-bind "$bin" /tmp/checker --setenv MOJ_CHECKER_BIN /tmp/checker)
  # Quem compila dentro do próprio pacote (ponte antiga copiada, `build` do Kattis) escreve num tmpfs, não no pacote.
  [[ -d "$pkg/.checker-cache" ]] && A+=(--size $((64*1024*1024)) --tmpfs /tmp/pkg/.checker-cache)
  [[ -f "$pkg/output_validator/build" ]] \
    && A+=(--ro-bind "$pkg/output_validator" /tmp/ov --size $((256*1024*1024)) --tmpfs /tmp/pkg/output_validator)

  # memória e processos: um grupo por comparação, no escopo deste julgamento (_abre_escopo). Não deu: um escopo por
  # comparação, como o cage-run.sh. Sem user manager valem os rlimits por processo e o tamanho dos tmpfs.
  local -a S=(systemd-run --user --scope --quiet --expand-environment=no) T=(-p MemoryMax="${MEM}M" -p MemorySwapMax=0 -p TasksMax="$TASKS")
  if command -v systemd-run >/dev/null 2>&1; then
    if _abre_escopo "$j" "${S[@]}" || "${S[@]}" "${T[@]}" true 2>/dev/null; then P=("${S[@]}" "${T[@]}" --)
    else unset 'S[4]'; if _abre_escopo "$j" "${S[@]}" || "${S[@]}" "${T[@]}" true 2>/dev/null; then P=("${S[@]}" "${T[@]}" --); fi; fi
  fi
  if (( ${#P[@]} == 0 )); then
    echo "compare-cage: sem user manager p/ cgroup v2; memória do comparador limitada por processo" >&2
    command -v prlimit >/dev/null 2>&1 && P=(prlimit --as=$((MEM*1024*1024)) --)
  fi
  # sem tratador de core dump (ver o RLIMIT_CORE do cage-run.sh)
  prlimit --core=1:1 true >/dev/null 2>&1 && printf '%s\0' prlimit --core=1:1 -- > "$j/core" || : > "$j/core"

  printf '%s\0' "$cmp" "$pkg" > "$j/alvo"; echo "$MEM" > "$j/mem"   # os tetos são os de agora, não os da hora do teste
  if (( ${#P[@]} )); then printf '%s\0' "${P[@]}" > "$j/prefixo"; else : > "$j/prefixo"; fi
  printf '%s\0' "${A[@]}" > "$j/args.tmp" && mv -f "$j/args.tmp" "$j/args"   # por último: sem ele, `run` é UE
}

# Do lado de dentro. O 4/5/6 do comparador volta somado de 100: um 4 de qualquer outro (bwrap, systemd-run) não é um AC.
DENTRO='ulimit -u '"$TASKS"' 2>/dev/null; exec 2>&1
[[ -d /tmp/ov ]] && cp -r /tmp/ov/. /tmp/pkg/output_validator/
"$@"; rc=$?
case "$rc" in 4|5|6) exit $((rc+100));; 104|105|106) exit 7;; esac; exit "$rc"'

rodar(){
  local j="$1" f n rc k; shift
  if [[ -s "$j/erro" ]]; then cat "$j/erro"; return 7; fi
  if [[ ! -s "$j/args" ]]; then echo "compare-cage: a jaula do comparador não foi montada"; return 7; fi
  if [[ -f "$j/travadas" ]] && (( $(wc -c < "$j/travadas") >= TRAVADAS )); then
    echo "O comparador do problema estourou o tempo $TRAVADAS vezes neste julgamento; este teste não foi comparado."; return 7
  fi
  local -a A P N alvo B=() V=()
  mapfile -d '' -t A < "$j/args"; mapfile -d '' -t P < "$j/prefixo"; mapfile -d '' -t N < "$j/core"; mapfile -d '' -t alvo < "$j/alvo"
  local pkg="${alvo[1]}"
  for f in "$@"; do
    if [[ "$f" == "$pkg"/* ]]; then V+=("/tmp/pkg/${f#"$pkg"/}")
    else n="/tmp/cmp/${f##*/}"; B+=(--ro-bind "$f" "$n"); V+=("$n"); fi
  done
  # o grupo desta comparação, no escopo do julgamento; sem ele, o prefixo (um escopo só para ela)
  local g=""
  if [[ -s "$j/grupo" ]]; then
    g="$(<"$j/grupo")/c.$BASHPID"
    if _grupo "$g" "$(<"$j/mem")"; then P=(/bin/bash -c "$ENTRA" "$g"); else _desfaz "$g"; g=""; fi
  fi
  P=("${N[@]}" "${P[@]}")
  # na MESMA CPU da jaula da solução: o comparador nunca ocupa a de outro teste
  if [[ "${CAGE_CPUS:-}" =~ ^[0-9]+([,-][0-9]+)*$ ]] && command -v taskset >/dev/null 2>&1; then P=(taskset -c "$CAGE_CPUS" "${P[@]}"); fi
  timeout -k 2 "$TL" "${P[@]}" bwrap "${A[@]}" "${B[@]}" -- /bin/bash -c "$DENTRO" compare \
      "/tmp/pkg/${alvo[0]#"$pkg"/}" "${V[@]}" < /dev/null 2>&1 | { head -c "$LOGMAX"; cat > /dev/null; }
  rc=${PIPESTATUS[0]}; [[ -n "$g" ]] && _desfaz "$g"
  case "$rc" in
    104|105|106) return $((rc-100)) ;;
    124) printf x >> "$j/travadas"; echo "O comparador do problema passou de ${TL}s neste teste."; return 7 ;;
    137) echo "O comparador do problema foi morto (memória acima de ${MEM} MB, ou tempo acima de ${TL}s)."; return 7 ;;
    4|5|6) echo "compare-cage: a jaula do comparador não abriu (código $rc)"; return 7 ;;
    *) echo "O comparador do problema saiu com o código $rc (esperado: 4, 5 ou 6)."; return 7 ;;
  esac
}

case "${1:-}" in
  prepare) [[ $# == 4 ]] || { echo "uso: $0 prepare <compare.sh> <pacote> <dir>" >&2; exit 2; }; preparar "$2" "$3" "$4" ;;
  run)     [[ $# == 5 ]] || { echo "uso: $0 run <dir> <saída do time> <esperada> <entrada>" >&2; exit 2; }; rodar "$2" "$3" "$4" "$5" ;;
  *) echo "uso: $0 prepare|run …" >&2; exit 2 ;;
esac

#!/bin/bash
#This file is part of CD-MOJ.
#
#CD-MOJ is free software: you can redistribute it and/or modify
#it under the terms of the GNU General Public License as published by
#the Free Software Foundation, either version 3 of the License, or
#(at your option) any later version.
#
#Foobar is distributed in the hope that it will be useful,
#but WITHOUT ANY WARRANTY; without even the implied warranty of
#MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#GNU General Public License for more details.
#
#You should have received a copy of the GNU General Public License
#along with Foobar.  If not, see <http://www.gnu.org/licenses/>.


LC_ALL=C
LANGUAGE=C

# Raiz da jaula: vazio = raiz do sistema (host, como sempre). Se setado (env CAGE_ROOT
# ou flag -R/--cage-root), a jaula usa esse rootfs (ex.: Ubuntu 24.04 com os compiladores).
CAGEROOT="${CAGE_ROOT:-}"

function printhelp()
{
  cat <<EOF
Usage: $0 <options>
-b, --bind                Bind file/dir to the cage
-d, --directory           Directory with all files to be run
-r, --run-script-filename Filename of script inside '-d' to run
              this script will actually run a binary file or an interpreter
              taking exposed input file
-i, --input-file          File to be processed
-o, --output-file         Output file to be generate as output of execution of -b
-s, --stderr-log-file     stderr log of the cage
-t, --time-log-file       File with execution times
-T, --time-limit          Limit of execution time, this should be greater than the problem TLE
              (wall clock). Env MOJ_CAGE_CPUSEC=<s>: also a CPU-time cap per process
              (ulimit -t; used when the problem's TL is CPU time, TLCLOCK=cpu). Env
              MOJ_CAGE_CPUSTAT=<file>: write the cpu.stat of the systemd scope there
              (the exact CPU of the run, orphans included; only with a scope)
              MOJ_CAGE_MEMEVENTS=<file>: write the memory.events of the scope there
              (oom_kill > 0 = the program was killed for memory; only with a scope)
-B, --bwrap-time-file     Time log of all bubblewrap execution
-w, --rw-dir              Exposes a directory as a persistend dir at '/tmp/rwdir'
              this option allows '-d','-i' and '-o' to be ommited
-R, --cage-root           Root filesystem to run the cage from (default: the host system
              root). Point it at an Ubuntu/other rootfs with all compilers installed for a
              reproducible toolchain. Falls back to the CAGE_ROOT env var.
-S, --shield-cpu          List of CPU's to be shielded
              this option will reserve a CPU, the program will not be able to
              run outside this group (must be invoked as root)
-U, --shield-user         User to be used to run inside the shield (must be invoked as root)
-M, --memlimit            Memory limit, in MB. As root: cgroup v1 do shield (cset). Sem
              root: cgroup v2 via systemd-run --user (MemoryMax; degrada com
              aviso se não houver user manager)
-C, --cpus                Lista de CPUs (formato do taskset: "0,1" ou "4-7") onde a jaula
              roda PINADA (taskset -c antes do bwrap; só sem root — como root
              quem manda é o shield -S). É como o build-and-test dá a cada
              teste o seu grupo de k CPUs (CPUNEEDED).
EOF
}

# cage_extra_mounts <rootfs> <destino>… — BIND DO HOST num caminho que NÃO existe na rootfs (as "camadas extras" do
# judge/README, `~/rootfs-extras`, que o prep.sh de um pacote binda com `-b /home/moj/rootfs-extras[/planners]`;
# 08/12/2026: os compiladores#*-sas davam Compilation Error em toda solução — "Can't mkdir parents … Read-only file
# system"). A raiz da jaula é a rootfs em `--ro-bind … /` e o bwrap não cria o ponto de montagem num fs somente leitura.
# Conserto: um tmpfs no ancestral MAIS FUNDO que existe na rootfs (nunca a raiz), onde o bwrap cria o resto do caminho.
# O tmpfs não pode ESCONDER nada: o que a rootfs tinha ali volta, entrada por entrada (`--ro-bind`, ou `--symlink` com o
# mesmo alvo — a `ubuntu:24.04` traz /home/ubuntu); depois dos binds o ancestral volta a ser somente leitura
# (`--remount-ro`, que não é recursivo). Ecoa, na ordem em que vão ao bwrap: "tmpfs <anc>", "bind <src> <dst>",
# "symlink <alvo> <dst>" — e "skip <destino> <anc> <motivo>" quando não dá (o bind falha como antes, agora com aviso):
# a raiz, ancestral que é symlink ou que não se lê, nome que não atravessa o argv montado por espaço (o $ROOTBINDS vai
# sem aspas: espaço ou curinga), ou mais de CAGE_EXTRA_MAX (64) entradas.
cage_extra_mounts(){
  local root="$1" d a e t n why; shift; local -A seen=(); local -a ents
  for d in "$@"; do
    while [[ "$d" == */ && "$d" != / ]]; do d="${d%/}"; done
    [[ "$d" == /?* ]] || continue
    # o que a própria jaula monta (tmpfs graváveis, proc, dev) já aceita o ponto de montagem — e um tmpfs nosso por cima
    # deixaria o /tmp somente leitura
    case "$d" in /tmp|/tmp/*|/var/tmp|/var/tmp/*|/run|/run/*|/proc|/proc/*|/dev|/dev/*) continue;; esac
    [[ -e "$root$d" || -L "$root$d" ]] && continue
    a="$d"
    while :; do a="${a%/*}"; [[ -n "$a" ]] || a=/; [[ "$a" == / || -e "$root$a" || -L "$root$a" ]] && break; done
    [[ -n "${seen[$a]:-}" ]] && continue
    why=""
    if [[ "$a" == / ]]; then why=raiz
    elif [[ -L "$root$a" || ! -d "$root$a" ]]; then why=nao-diretorio
    elif [[ ! "$a" =~ ^[A-Za-z0-9._/+@-]+$ ]]; then why=nome
    elif ! n="$(ls -A "$root$a" 2>/dev/null)" || [[ ! -r "$root$a" || ! -x "$root$a" ]]; then why=ilegivel
    else
      ents=(); [[ -n "$n" ]] && mapfile -t ents <<<"$n"
      if (( ${#ents[@]} > ${CAGE_EXTRA_MAX:-64} )); then why=entradas
      else
        for e in "${ents[@]}"; do
          [[ "$e" =~ ^[A-Za-z0-9._+@-]+$ && ( -e "$root$a/$e" || -L "$root$a/$e" ) ]] || { why=nome; break; }
          if [[ -L "$root$a/$e" ]]; then t="$(readlink "$root$a/$e")"; [[ "$t" =~ ^[A-Za-z0-9._/+@-]+$ ]] || { why=nome; break; }; fi
        done
      fi
    fi
    if [[ -n "$why" ]]; then echo "skip $d $a $why"; continue; fi
    seen[$a]=1; echo "tmpfs $a"
    for e in "${ents[@]}"; do
      if [[ -L "$root$a/$e" ]]; then echo "symlink $(readlink "$root$a/$e") $a/$e"
      else echo "bind $root$a/$e $a/$e"; fi
    done
  done
}
# teste da função sem rodar nada (test-cage-extras.sh)
if [[ "${CAGE_LIB_ONLY:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi

TEMP=$(getopt -a -o 'hd:i:o:s:t:r:T:B:w:S:U:M:b:R:C:' -l 'bind:,memlimit:,shield-cpu:,shield-user:,rw-dir:,help,directory:,input-file:,output-file:,stderr-log-file:,time-log-file:,run-script-file:,time-limit:,bwrap-time-file:,cage-root:,cpus:' -n "$0" -- "$@")

eval set -- "$TEMP"
unset TEMP
ARGS=0
declare -a missingparam
missingparam=(--directory --input-file --output-file --stderr-log-file --time-log-file --run-script-file --time-limit --bwrap-time-file)

BWRAPPARAM=
XBDIRS=(); XREMOUNT=""   # destinos de -b (p/ o cage_extra_mounts) e os --remount-ro que vão depois dos binds
while [[ "$1" != "--" ]]; do
  case "$1" in
    '-S'|'--shield-cpu')
      SHIELDCPU="$2"
      shift 2
      continue
    ;;
    '-U'|'--shield-user')
      SHIELDUSER="$2"
      shift 2
      continue
    ;;
    '-M'|'--memlimit')
      MEMLIMIT="$2"
      shift 2
      continue
    ;;
    '-C'|'--cpus')
      CPUS="$2"
      shift 2
      continue
    ;;
    '-d'|'--directory')
      DIR="$2"
      shift 2
      ((ARGS++))
      unset missingparam[0]
      BWRAPPARAM+=" --ro-bind $DIR /tmp/dir"
      continue
    ;;
    '-R'|'--cage-root')
      CAGEROOT="$2"
      shift 2
      continue
    ;;
    '-b'|'--bind')
      DIR="$2"
      shift 2
      ((ARGS++))
      unset missingparam[0]
      # toolchain config (vinda dos prep.sh de linguagem): em modo rootfs pega do rootfs
      # se existir lá; senão (ou em modo host) binda do host. IO usa -d/-i/-o/-w/-r, não -b.
      if [[ -n "$CAGEROOT" && -e "$CAGEROOT$DIR" ]]; then
        BWRAPPARAM+=" --ro-bind $CAGEROOT$DIR $DIR"
      else
        BWRAPPARAM+=" --ro-bind $DIR $DIR"
      fi
      XBDIRS+=("$DIR")
      continue
    ;;
    '-i'|'--input-file')
      IN="$2"
      shift 2
      if [[ ! -e "$IN" ]]; then
        stat "$IN"
        exit 1
      fi
      ((ARGS++))
      unset missingparam[1]
      BWRAPPARAM+=" --ro-bind $IN /tmp/in"
      continue
    ;;
    '-o'|'--output-file')
      OUTPUT="$2"
      shift 2
      if [[ ! -e "$OUTPUT" ]]; then
        echo "Creating output file '$OUTPUT'" >&2
        touch $OUTPUT
      fi
      ((ARGS++))
      BWRAPPARAM+=" --bind $OUTPUT /tmp/out"
      unset missingparam[2]
      continue
    ;;
    '-T'|'--time-limit')
      TLE="$2"
      shift 2
      ((ARGS++))
      unset missingparam[3]
      continue
    ;;
    '-s'|'--stderr-log-file')
      STDERRLOG="$2"
      shift 2
      touch "$STDERRLOG"
      ((ARGS++))
      unset missingparam[4]
      continue
    ;;
    '-t'|'--time-log-file')
      TIMELOG="$2"
      shift 2
      touch "$TIMELOG"
      ((ARGS++))
      unset missingparam[5]
      continue
    ;;
    '-B'|'--bwrap-time-file')
      BWRAPTIMEFILE="$2"
      shift 2
      ((ARGS++))
      unset missingparam[6]
      continue
    ;;
    '-r'|'--run-script-file')
      RUNSCRIPTFILE="$2"
      shift 2
      if [[ ! -e "$RUNSCRIPTFILE" ]]; then
        stat "$RUNSCRIPTFILE"
        exit 1
      fi
      if [[ ! -x "$RUNSCRIPTFILE" ]]; then
        "$RUNSCRIPTFILE: is no executable"
        exit 2
      fi
      ((ARGS++))
      unset missingparam[7]
      continue
    ;;
    '-w'|'--rw-dir')
      RWDIR=$2
      shift 2
      if [[ ! -d $RWDIR ]]; then
        stat $RWDIR
        exit 3
      fi
      BWRAPPARAM+="--bind $RWDIR /tmp/rwdir"
      ((ARGS+=3))
      unset missingparam[2]
      unset missingparam[1]
      unset missingparam[0]
      continue
    ;;
    '-h'|'--help')
      printhelp
      exit 0
      continue
    ;;
    *)
      echo 'Internal error' >&2
      exit 1
      continue
    ;;
  esac
done

shift

if [[ "$*" != "" ]] ; then
  echo "Unknow param: $*"
  exit 2
fi

if [[ "${#missingparam[@]}" != "0" ]]; then
  echo "Missing options: ${missingparam[@]}"
  echo
  echo
  printhelp
  exit 3
fi

if ( [[ ! -n "$SHIELDUSER" ]] && [[ -n "$SHIELDCPU" ]] ) || ([[ -n "$SHIELDUSER" ]] && [[ ! -n "$SHIELDCPU" ]] ); then
  echo "--shield-user and --shield-cpu must be used together"
  echo
  printhelp
  exit 3
fi

[[ -n "$OUTPUT" ]] && touch $OUTPUT
[[ -n "$OUTPUTTEMPO" ]] && $OUTPUTTEMPO
if [[ -n "$BINARIO" ]] || [[ -n "$IN" ]]; then
  cat $BINARIO $IN > /dev/null
fi

if [[ "$USER" == "root" ]] && [[ -n "$(which cset)" ]]; then
  cset shield --cpu=$SHIELDCPU
  SHIELD="cset shield --user $SHIELDUSER --exec --"
  if [[ -n "$DIR" ]]; then
    chown -R $SHIELDUSER $DIR $(dirname $TIMELOG)
  fi
  if [[ -n "$RWDIR" ]]; then
    chown -R $SHIELDUSER $RWDIR $(dirname $TIMELOG)
  fi
  if [[ -n "$MEMLIMIT" ]]; then
    # cgroup ÚNICO por invocação: o antigo /sys/fs/cgroup/memory/mojtools fixo era GLOBAL —
    # cages concorrentes compartilhavam um só budget de memória e o limite virava o do último
    # escritor (multi-slot: MLE mal aplicado + OOM cruzando slots). Removido no fim do script.
    # (Modo root continua single-slot only — ver SANDBOX.md; isto é hardening barato.)
    MOJCG="/sys/fs/cgroup/memory/mojtools.$$"
    if [[ ! -d "$MOJCG" ]]; then
      mkdir "$MOJCG"
    fi
    echo $((MEMLIMIT*1024*1024)) > "$MOJCG/memory.limit_in_bytes"
    echo $$ > "$MOJCG/tasks"
  fi

fi

# Limite de memória SEM root (hardening p/ prova): cgroup v2 DELEGADO via
# `systemd-run --user --scope` envolvendo o bwrap — MemoryMax mata alocação
# desenfreada na hora (antes só havia o MLE por RSS medido DEPOIS da execução, que não
# contém um estouro rápido). Sem user manager (CI/containers), degrada com aviso p/ o
# comportamento clássico. Root continua no caminho cset/cgroup v1 acima.
# OOMPolicy=continue (09/11/2026; LATAM: 29 envios que estouraram a memória saíram como Runtime Error): com o
# padrão `stop`, depois que o kernel mata o programa por memória o systemd PARA o escopo e manda SIGTERM ao resto
# da jaula — o `time` de dentro e o wrapper do cpu.stat/memory.events morrem sem gravar, e o build-and-test não tem
# como saber que foi memória. Com `continue` o kernel mata só o programa e o resto termina normalmente. O probe é UM
# (MemoryMax + OOMPolicy); systemd sem OOMPolicy em escopo cai no probe de antes, sem ele.
# --expand-environment=no (28/12/2026): o systemd novo (medido no 262, Fedora 45) troca ${VAR} nos argumentos do
# comando do escopo, e o invólucro do cpu.stat/memory.events (CPUWRAP, abaixo) usa ${cg}: virava vazio e o caminho
# caía no cgroup RAIZ — cpu.stat da máquina inteira (TLCLOCK=cpu: TLE em solução certa) e memory.events perdido (RE
# no lugar de MLE). O 255 dos juízes já não expande e aceita a opção; systemd que não a conhece cai no probe seguinte.
SCOPE=""
if [[ "$USER" != root && -n "$MEMLIMIT" ]] && command -v systemd-run >/dev/null 2>&1; then
  if systemd-run --user --scope --quiet --expand-environment=no -p MemoryMax=64M -p OOMPolicy=continue true 2>/dev/null; then
    SCOPE="systemd-run --user --scope --quiet --expand-environment=no -p MemoryMax=${MEMLIMIT}M -p MemorySwapMax=0 -p OOMPolicy=continue --"
  elif systemd-run --user --scope --quiet -p MemoryMax=64M -p OOMPolicy=continue true 2>/dev/null; then
    SCOPE="systemd-run --user --scope --quiet -p MemoryMax=${MEMLIMIT}M -p MemorySwapMax=0 -p OOMPolicy=continue --"
  elif systemd-run --user --scope --quiet -p MemoryMax=64M true 2>/dev/null; then
    SCOPE="systemd-run --user --scope --quiet -p MemoryMax=${MEMLIMIT}M -p MemorySwapMax=0 --"
  else
    echo "cage-run: sem user manager p/ cgroup v2 (systemd-run --user falhou); MLE fica só por RSS medido" >&2
  fi
fi

SAFETLE=$(echo "$TLE + 1"|bc -l)

# PIN de CPU sem root (-C): `taskset -c` na frente do bwrap — a afinidade herda p/ o time, o
# script e o binário do aluno; dentro da jaula `nproc` = k. Formato inválido = sem pin (o
# taskset recusaria e a jaula não rodaria). Como root o shield (-S) é quem pina.
PIN=""
if [[ -n "${CPUS:-}" && "$USER" != root ]]; then
  if [[ "$CPUS" =~ ^[0-9]+([,-][0-9]+)*$ ]] && command -v taskset >/dev/null 2>&1; then
    PIN="taskset -c $CPUS"
  else
    echo "cage-run: -C '$CPUS' inválido ou sem taskset — rodando sem pin" >&2
  fi
fi

# Montagem da RAIZ da jaula + mounts dinâmicos/IO. Default (CAGEROOT vazio) = userland do
# host (igual a sempre). Com CAGEROOT setado, a jaula usa o rootfs inteiro como '/' (ro) e só
# sobrepõe /proc,/dev,/tmp,/var,/run/user — todo o toolchain (/usr,/lib,/etc/...) vem do rootfs.
# O usrmerge do Ubuntu (/bin->/usr/bin etc.) resolve sozinho ao bindar o rootfs inteiro como '/'.
if [[ -n "$CAGEROOT" ]]; then
  if [[ ! -d "$CAGEROOT" ]]; then
    echo "cage-run: CAGE_ROOT inexistente ou não é diretório: $CAGEROOT" >&2
    exit 4
  fi
  # rootfs inteiro como / (ro). Áreas graváveis via --tmpfs (o rootfs já tem /tmp,/var/tmp,
  # /run como dirs reais e read-only sob o ro-bind; --dir/--symlink falhariam — "destination
  # exists"). proc/dev sobrepostos.
  ROOTBINDS="--ro-bind $CAGEROOT / --proc /proc --dev /dev --tmpfs /tmp --tmpfs /var/tmp --tmpfs /run --dir /run/user/$(id -u)"
  ETCSRC="$CAGEROOT"
  # -b de caminho que a rootfs não tem: tmpfs no ancestral vazio ANTES dos binds (ver cage_extra_mounts)
  if (( ${#XBDIRS[@]} )); then
    while read -r _k _a _b _c; do
      case "$_k" in
        tmpfs)   ROOTBINDS+=" --tmpfs $_a"; XREMOUNT+=" --remount-ro $_a";;
        bind)    ROOTBINDS+=" --ro-bind $_a $_b";;
        symlink) ROOTBINDS+=" --symlink $_a $_b";;
        skip)    echo "cage-run: -b $_a: não existe na rootfs ($CAGEROOT) e não dá p/ montar um tmpfs em $_b ($_c) — crie o ponto de montagem na sysroot" >&2;;
      esac
    done < <(cage_extra_mounts "$CAGEROOT" "${XBDIRS[@]}")
  fi
else
  # raiz do host: /etc entra INTEIRO (ro) — toolchains precisam de muito mais que fragmentos
  # (alternatives, ld.so.conf.d, java.security, mono, fpc.cfg, localtime, …) e binds pontuais
  # por prep.sh quebravam quando o mountpoint não existia na outra raiz ("Can't mkdir /etc/…").
  # O sensível é MASCARADO logo abaixo; passwd/group são SOBREPOSTOS pelos sintéticos (fd 11/12).
  ROOTBINDS="--ro-bind /usr /usr --dir /tmp --dir /var --ro-bind /etc /etc --symlink ../tmp var/tmp --proc /proc --dev /dev --ro-bind /lib /lib --ro-bind /lib64 /lib64 --ro-bind /bin /bin --ro-bind /sbin /sbin --dir /run/user/$(id -u)"
  ETCSRC=""
fi
# passwd/group SINTÉTICOS (1 linha, uid 65534) nos DOIS modos — a jaula não lista usuário
# nenhum (nem os de sistema do rootfs). --ro-bind-data (não --file): com /etc ro-bindado o
# --file tentaria CRIAR o arquivo num fs read-only; o bind-data MONTA o conteúdo do fd.
PASSWDBINDS="--ro-bind-data 11 /etc/passwd --ro-bind-data 12 /etc/group"

# Máscaras sobre o /etc (host E rootfs, por uniformidade): a jaula não deve nem ENXERGAR
# segredos/identidade — /dev/null sobre arquivos, tmpfs sobre diretórios. Só mascara o que
# EXISTE na raiz escolhida (bind de mountpoint inexistente = o "Can't mkdir" que já nos mordeu).
# As perms já bloqueiam a maioria p/ o uid 65534; isto é defesa em profundidade.
ETCMASKS=""
for _m in /etc/shadow /etc/gshadow /etc/shadow- /etc/gshadow- /etc/passwd- /etc/group- /etc/sudoers /etc/machine-id /etc/krb5.keytab; do
  [[ -e "$ETCSRC$_m" ]] && ETCMASKS+=" --ro-bind /dev/null $_m"
done
for _m in /etc/sudoers.d /etc/ssh /etc/ssl/private; do
  [[ -d "$ETCSRC$_m" ]] && ETCMASKS+=" --tmpfs $_m"
done

# -f (tamanho de arquivo) do problema entra AQUI, no subshell do exec — herdado por
# time/bwrap/código enjaulado e por NINGUÉM mais (nem o pós-processamento deste script).
# O b-a-t exporta MOJ_CAGE_FSIZE e NÃO aplica -f em si mesmo: o -f no harness matava o
# próprio julgamento com SIGXFSZ quando o trace ingeria stderr gigante do time (Maratona
# 29/08). Sem a env (standalone/calibração) nada muda.
# MOJ_CAGE_CPUSEC (relógio do TL = cpu, TLCLOCK=cpu no conf; 05/11/2026): o TETO DE CPU de cada processo
# enjaulado (RLIMIT_CPU: SIGXCPU no N, SIGKILL no N+1), pelo mesmo caminho do -f — no harness ele somaria o
# CPU do julgamento inteiro. É só freio (quem queima CPU morre perto do teto em vez de rodar até a parede, -T);
# o veredicto é do build-and-test, pelo CPU medido. Sem a env (relógio de parede) nada muda.
# MOJ_CAGE_CPUSTAT=<arq> (relógio de CPU): o CPU do teste é o do CGROUP do escopo do systemd (o `cpu.stat`, que conta
# todo processo que passou pelo escopo — filho órfão inclusive). O `time` de fora da jaula NÃO serve: a bancada num juiz
# real (05/11/2026) deu user 0.00 até p/ um laço infinito (o bwrap não repassa o rusage), e o `time` de dentro não vê o
# filho que o aluno deixa órfão (quem o colhe é o init do bwrap). Um bash DENTRO do escopo e FORA do bwrap grava o
# cpu.stat no fim; sem escopo (root, ou sem user manager) não há arquivo e o build-and-test cai no timelog de dentro.
# MOJ_CAGE_MEMEVENTS=<arq> (09/11/2026): o mesmo bash grava o `memory.events` do escopo — o `oom_kill` > 0 é o sinal
# EXATO de que o programa morreu por memória (o build-and-test dá MLE em vez de RE). Precisa do OOMPolicy=continue
# acima: com `stop`, este bash também levava SIGTERM e não gravava nada.
CPUWRAP=()
if [[ -n "$SCOPE" && ( -n "${MOJ_CAGE_CPUSTAT:-}" || -n "${MOJ_CAGE_MEMEVENTS:-}" ) ]]; then
  [[ -n "${MOJ_CAGE_CPUSTAT:-}" ]] && rm -f "$MOJ_CAGE_CPUSTAT" 2>/dev/null
  [[ -n "${MOJ_CAGE_MEMEVENTS:-}" ]] && rm -f "$MOJ_CAGE_MEMEVENTS" 2>/dev/null
  CPUWRAP=(bash -c '"$@"; rc=$?; cg="$(grep -m1 "^0::" /proc/self/cgroup 2>/dev/null | cut -d: -f3-)"
    if [[ -n "$cg" ]]; then
      [[ -n "${MOJ_CAGE_CPUSTAT:-}" ]] && cat "/sys/fs/cgroup${cg}/cpu.stat" > "$MOJ_CAGE_CPUSTAT" 2>/dev/null
      [[ -n "${MOJ_CAGE_MEMEVENTS:-}" ]] && cat "/sys/fs/cgroup${cg}/memory.events" > "$MOJ_CAGE_MEMEVENTS" 2>/dev/null
    fi; exit $rc' cage-cpu)
fi
# SEM CORE DUMP NA JAULA (19/12/2026): RLIMIT_CORE = 1 BYTE, mole e duro, herdado por time/bwrap/código enjaulado. O
# crash de um programa (segfault, abort, SIGFPE) levava ~0,18 s de parede nos juízes, e com TL de parede abaixo de
# ~0,16 s todo crash saía Time Limit Exceeded (o _verdict_for confere o tempo antes do sinal). O atraso é o tratador de
# core dump do host: com o kernel.core_pattern em pipe o kernel o chama mesmo com RLIMIT_CORE 0 (medido no dev; nos
# juízes é a inferência da sonda em que PR_SET_DUMPABLE 0 zerou o tempo e RLIMIT_CORE 0 não). 1 é o valor especial do kernel: o pipe
# aborta ("RLIMIT_CORE is set to 1, aborting core") e o padrão de arquivo não grava (1 < tamanho mínimo) — o crash fica
# tão rápido quanto uma saída normal e o exit (128+sinal) não muda. O `ulimit -c` do bash conta blocos de 1024 bytes, daí
# o prlimit (util-linux), em bytes. O limite duro impede o programa de subir de volta. Sem prlimit: `ulimit -c 0` (não
# grava core em arquivo; o pipe segue lento).
# MOJ_CAGE_ARBITRO=<pasta> (problema interativo, 31/12/2026): entra só leitura em /tmp/moj, com o árbitro, o `jogador` e o
# binfile.sh (interactive/prep.sh). O build-and-test só a define para rodar os testes, nunca para compilar.
[[ -n "${MOJ_CAGE_ARBITRO:-}" ]] && BWRAPPARAM+=" --ro-bind $MOJ_CAGE_ARBITRO /tmp/moj"
([[ "${MOJ_CAGE_FSIZE:-}" =~ ^[0-9]+$ ]] && ulimit -f "$MOJ_CAGE_FSIZE" 2>/dev/null
 prlimit --pid "$BASHPID" --core=1:1 >/dev/null 2>&1 \
   || { ulimit -c 0 2>/dev/null; echo "cage-run: aviso: RLIMIT_CORE=1 falhou (sem prlimit, ou limite duro já 0): crash pode passar pelo tratador de core dump" >&2; }
 if [[ "${MOJ_CAGE_CPUSEC:-}" =~ ^[0-9]+$ ]] && (( MOJ_CAGE_CPUSEC >= 1 )); then
   ulimit -H -t "$(( MOJ_CAGE_CPUSEC + 1 ))" 2>/dev/null; ulimit -S -t "$MOJ_CAGE_CPUSEC" 2>/dev/null
 fi
 exec /usr/bin/time -f "real %e\nuser %U\nsys %S\nres %M\ncpu %P" -o $BWRAPTIMEFILE timeout "$SAFETLE" $SHIELD $PIN $SCOPE "${CPUWRAP[@]}" bwrap $ROOTBINDS \
  --chdir / \
  --unshare-all \
  --die-with-parent \
  --setenv TMPDIR /tmp \
  $PASSWDBINDS $ETCMASKS \
  --ro-bind $RUNSCRIPTFILE /tmp/script\
  --bind $TIMELOG /tmp/timelog\
  --bind $STDERRLOG /tmp/stderrlog $BWRAPPARAM $XREMOUNT\
  --uid 65534 \
  --gid 65534 \
  /usr/bin/time -f "real %e\nuser %U\nsys %S\nres %M\ncpu %P" -o /tmp/timelog timeout $TLE /tmp/script) \
  11< <(getent passwd 65534) \
  12< <(getent group 65534)
_rc=$?
# devolve o próprio processo ao cgroup raiz e remove o cgroup da invocação (modo root/v1)
if [[ -n "$MOJCG" && -d "$MOJCG" ]]; then
  echo $$ > /sys/fs/cgroup/memory/tasks 2>/dev/null
  rmdir "$MOJCG" 2>/dev/null
fi
exit $_rc

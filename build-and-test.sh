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


function LOG()
{
  echo "$*" >&2
}

SELFDIR="$(cd "$(dirname "$0")" && pwd)"

# escreve os metadados que o gen-report.sh consome (mapa VERDICT vem de
# log.verdictall; o resto, daqui). $1 = REPORTMODE (normal|ce)
function write_report_env()
{
  {
    # id real do problema (no modelo cache o pacote vive em <id>/pkg, então basename="pkg";
    # o juiz passa MOJ_PROBLEM_ID com o id correto).
    printf 'PROBLEM=%q\n'            "${MOJ_PROBLEM_ID:-$(basename "$PROBLEMTEMPLATEDIR")}"
    printf 'LANGUAGE=%q\n'           "$LANGUAGE"
    printf 'TOOLCHAIN_ROOT=%q\n'     "${CAGE_ROOT:-sistema do host}"
    printf 'TOOLCHAIN_VER=%q\n'      "${TOOLCHAIN_VER:-}"
    printf 'SRCBASENAME=%q\n'        "$(basename "$SRCCODE")"
    printf 'TL_LANG=%q\n'            "${TL[$LANGUAGE]:-}"
    printf 'TL_DRIFT=%q\n'           "${TLDRIFT:-0}"   # tolerância acima do TL antes de TLE
    # método do TL (tl-methods.sh): o usado; o pedido, se a tabela não tinha a metade Kattis; o teto de tempo
    # de cada teste; e, na calibração, o TL do OUTRO método (os veredictos dele estão em log.verdictalt)
    printf 'TL_METHOD=%q\n'          "${TL_METHOD:-moj}"
    printf 'TL_METHOD_WANTED=%q\n'   "${TL_METHOD_WANTED:-${TL_METHOD:-moj}}"
    printf 'ETL=%q\n'                "${ETL:-}"
    printf 'TL_METHOD_ALT=%q\n'      "${TL_METHOD_ALT:-}"
    [[ -n "${TL_UNIFIED:-}" ]] && printf 'TL_UNIFIED=%q\n' y   # TL único (TLUNIFIED=y): o mesmo em toda linguagem
    printf 'TL_LANG_ALT=%q\n'        "${TL_ALT:-}"
    # relógio do TL (TLCLOCK=cpu): os tempos são de CPU, o ETL acima é o teto de CPU e WALLCAP o de parede. Só no
    # cpu — sem a linha, quem lê assume a parede (o report.env de sempre)
    if [[ "${TL_CLOCK:-wall}" == cpu ]]; then
      printf 'TL_CLOCK=%q\n'         cpu
      printf 'WALLCAP=%q\n'          "${WALLCAP:-}"
      printf 'TL_CPU_SOURCE=%q\n'    "${TL_CPU_SOURCE:-}"   # cgroup (exato) | timelog (sem os filhos órfãos)
    fi
    printf 'COMPARE_KIND=%q\n'       "${COMPARE_KIND:-}"        # diff | checker | interactive | custom (vazio = compilação)
    printf 'VERDICT_RULE=%q\n'       "${VERDICT_RULE:-worst}"   # worst | first (MOJ_VERDICT_RULE do job)
    printf 'FIRST_FAIL=%q\n'         "${FIRST_FAIL:-}"          # o 1º teste que falhou na ordem julgada
    printf 'SMALLRESP=%q\n'          "${SMALLRESP:-}"
    printf 'FINALRESP=%q\n'          "${FINALRESP:-}"
    # veredicto CANÔNICO limpo (sem score) + score estruturado, p/ o backend casar/montar strings
    printf 'VERDICT_CANON=%q\n'      "${VERDICT_CANON:-}"
    printf 'SCORE=%q\n'              "${SCORE:-0}"
    printf 'SCORE_MAX=%q\n'          "${SCORE_MAX:-100}"
    printf 'SCORE_KIND=%q\n'         "${SCORE_KIND:-tests}"
    # grupos (subtasks) estruturados: JSON [{"earned":N|null,"max":N},...] na ordem do
    # tests/score, só grupos de peso>0; vazio = sem grupos (score-summary.sh)
    printf 'SCORE_GROUPS=%q\n'       "${SCORE_GROUPS:-}"
    printf 'CORRECT=%q\n'            "${CORRECT:-0}"
    printf 'TOTALTESTS=%q\n'         "${TOTALTESTS:-0}"
    printf 'TOTALTIME=%q\n'          "${TOTALTIME:-0}"
    printf 'PROBLEMTEMPLATEDIR=%q\n' "${PROBLEMTEMPLATEDIR:-}"
    printf 'HOSTBT=%q\n'             "${HOSTNAME:-}"
    printf 'STARTDATE=%q\n'          "${STARTDATE:-}"
    printf 'RUNALL=%q\n'             "${RUNALL:-}"
    printf 'NPROCINFO=%q\n'          "${NPROC:-}"          # P: testes ao mesmo tempo
    printf 'CPUNEEDEDINFO=%q\n'      "${K:-}"              # k: CPUs por teste
    printf 'CPUGROUPSINFO=%q\n'      "${MOJ_CPU_GROUPS:-}" # grupos de CPU do agente (vazio = sem pin)
    printf 'REPORTMODE=%q\n'         "${1:-normal}"
  } > "$workdirbase/report.env"
}

# gera report.org + report.html (auto-contido). Toda saída vai para o trace —
# nunca para stdout, que carrega o contrato do veredicto lido pelo agente do juiz.
function gen_report()
{
  write_report_env "${1:-normal}"
  bash "$SELFDIR/gen-report.sh" "$workdirbase" >> "$workdirbase/run-trace.log" 2>&1
}

# coleta a VERSÃO do toolchain (compilador/interpretador) RODANDO DENTRO DA JAULA — reflete o
# que de fato compilou/rodou (host ou rootfs via CAGE_ROOT). Só p/ submissões reais (o juiz
# manda MOJ_PROBLEM_ID); pulado na calibração p/ não pagar uma jaula extra por solução.
declare -A _VERCMD=(
  [c]="gcc --version" [cpp]="g++ --version" [java]="javac -version" [py]="python3 --version"
  [go]="gccgo --version" [rs]="rustc --version" [hs]="ghc --version" [cs]="mcs --version"
  [pas]="fpc -iV" [pl]="swipl --version" [js]="node --version" [ml]="ocamlopt -version"
  [spim]="spim -version" [sh]="bash --version" [riscv]="java -version"
  [kt]="kotlinc -version"
)
collect_toolchain()
{
  TOOLCHAIN_VER=""
  [[ -n "${MOJ_PROBLEM_ID:-}" ]] || return 0
  # na calibração, NÃO: o agente também passa MOJ_PROBLEM_ID ao calibreitor (o nome do report usa), e cada
  # solução calibrada pagava uma jaula a mais só p/ ler a versão do compilador (26/10/2026)
  [[ -n "${MOJ_CALIBRATING:-}" ]] && return 0
  local vc="${_VERCMD[$LANGUAGE]:-}"; [[ -n "$vc" ]] || return 0
  local vs="$workdirbase/.ver.sh"
  printf '#!/bin/bash\n%s 2>&1 | head -2\n' "$vc" > "$vs"; chmod +x "$vs"
  TOOLCHAIN_VER="$(bash cage-run.sh $CAGEROOTARG -w $workdir -r "$vs" $SHIELDPARAMS $EXTRABINDINGS \
      -s "$workdirbase/.vers" -t "$workdirbase/.vert" -T 10 -B "$workdirbase/.verb" 2>/dev/null \
      | tr '\n' ' ' | sed 's/  */ /g')"; TOOLCHAIN_VER="${TOOLCHAIN_VER:0:250}"
}

if [[ ! -n "$3" ]]; then
  echo "$0 <LANGUAGE> <SRCFILE> <PROBLEMTEMPLATEDIR> [<RUNALL?y:n>]"
  exit 1
fi

LANGUAGE=$1
# Extensão -> linguagem CANÔNICA (lang-canon.sh, fonte única): python unificado 'py' (py2/py3
# são extensões LEGADAS de submissões antigas e sols de pacotes) e C++ = cpp|cc|cxx|c++ (pedido
# do Ribas, 2026-09-14 — antes `sol.cc` morria em "Language 'cc' not availale"). O lang-dir, o TL
# e o _VERCMD veem só o canônico. A porta do cdmoj já manda canônico; aqui cobre spool legado,
# `moj test` e calibração com sols/*.cc.
LANGUAGE_RAW="$(printf '%s' "$LANGUAGE" | tr '[:upper:]' '[:lower:]')"
source "$(dirname "${BASH_SOURCE[0]}")/lang-canon.sh"
LANGUAGE="$(lang_canon "$LANGUAGE_RAW")"
# ⚠ ASPAS: o $2 é o arquivo do ALUNO, com o nome que ELE mandou (o agente do juiz materializa a
# fonte preservando o nome). Sem aspas, "minha sol.cpp" vira dois argumentos do realpath.
SRCCODE=$(realpath "$2")
PROBLEMTEMPLATEDIR=$(realpath "$3")
RUNALL=$4
RUNALL=${RUNALL:=no}

workdirbase=$(mktemp -d)
workdir=$workdirbase/cagefiles/

if [[ ! -e "$workdirbase" ]]; then
  echo "Could not create $workdirbase"
  exit 1
fi

exec 2> $workdirbase/run-trace.log

LOG "% Running: $(basename "$PROBLEMTEMPLATEDIR")"
LOG ""
LOG "- Minimal Information"
LOG "  - Submission Language: $LANGUAGE"
LOG "  - Submission SRCFILE: $(basename "$SRCCODE")"
LOG "  - Run all even on critical error: $RUNALL"
LOG ""
STARTDATE="$(date -R)"
LOG "- Starting at $STARTDATE"
LOG "- Running on host '$HOSTNAME'"
LOG ""

STARTTIME=$EPOCHSECONDS
mkdir -p $workdir
echo $workdirbase

cd $(dirname $0)

# Raiz do mojtools, EXPORTADA: o compare.sh do pacote é EXECUTADO (não sourced), então não
# enxerga as variáveis daqui. Os comparadores baseados em testlib precisam achar o cabeçalho
# compartilhado em $MOJTOOLS_DIR/checkers/testlib.h em vez de cada pacote carregar sua cópia
# de 190KB. Ver checkers/README.md.
MOJTOOLS_DIR=$PWD
export MOJTOOLS_DIR

# A cópia de trabalho leva a extensão CANÔNICA quando a do aluno é um alias (sol.cc -> sol.cpp,
# x.h -> x.c): o lang/cpp/compile.sh e os scripts/cpp/compile.sh de dezenas de pacotes globam
# `*.cpp` — renomear a cópia faz todos funcionarem sem tocar em nenhum. Python fica como está
# (py3 já funciona por symlink de dir). O nome ORIGINAL do aluno nunca muda no servidor.
# (compara a extensão CRUA: `sol.CPP` também precisa virar `sol.cpp` p/ o glob `*.cpp`)
_src_ext="${SRCCODE##*.}"
if [[ "$SRCCODE" == *.* && "$_src_ext" != "$LANGUAGE" ]] && [[ "$LANGUAGE" == cpp || "$LANGUAGE" == c ]]; then
  _src_base="$(basename "$SRCCODE")"
  cp "$SRCCODE" "$workdir/${_src_base%.*}.$LANGUAGE"
else
  cp "$SRCCODE" $workdir/
fi

# SPIM: o spim 8.0 da rootfs (Ubuntu noble) TRAVA com dois ou mais bytes ≥0x80 seguidos no fonte — todo acento UTF-8,
# em comentário ou em string — em qualquer locale (sondado num juiz em 16/12/2026: C.UTF-8, LC_ALL=C e sem locale
# travam igual; o escape octal do spim 8.0 também não preserva o byte). A cópia de trabalho troca cada byte ≥0x80 por
# "?" (decisão do Ribas): acento em comentário deixa de travar, string acentuada vira resposta errada em vez de TLE
# no teto. Aqui, e não no lang/spim/, para valer também no pacote com scripts/spim/ próprio. O arquivo do aluno não muda.
if [[ "$LANGUAGE" == spim ]]; then
  _spim_src="$workdir/$(basename "$SRCCODE")"
  _spim_hi="$(LC_ALL=C tr -d '\000-\177' < "$_spim_src" | wc -c)"
  if (( _spim_hi > 0 )); then
    LC_ALL=C tr '\200-\377' '?' < "$_spim_src" > "$_spim_src.ascii" && mv -f "$_spim_src.ascii" "$_spim_src"
    LOG "  - AVISO: $_spim_hi byte(s) fora do ASCII no fonte trocados por '?' (o spim 8.0 trava com acento)"
  fi
fi

declare -a BIN

declare -A ULIMITS
declare -A TLMOD
declare -A TLOVERRIDE

DEFAULTSHIELDCPU=3
DEFAULTSHIELDUSER=judge
DEFAULTMEMLIMIT=600

# Raiz da jaula (default: raiz do sistema). Global via env CAGE_ROOT; o conf do problema pode
# sobrescrever; e há override por linguagem via CAGE_ROOT_<LANG> (ex.: CAGE_ROOT_JAVA). Aponta
# p/ um rootfs (ex.: Ubuntu 24.04 com os compiladores) p/ um toolchain reprodutível.
: "${CAGE_ROOT:=}"

#set default values
#configurações de variáveis do ulimit
## stack
### default: 128MB p/ TODAS as linguagens (rlimit herdado através do bwrap; a JVM espelha
### em -Xss via binfile.sh). Override por conf: STACKLIMITMB (MB) ou ULIMITS[-s] (KB).
ULIMITS[-s]=131072

## file size
### default to 100MB
ULIMITS[-f]=256000

## virtual memory
### default to 600MB
#ULIMITS[-v]=614400

## max processes
### default to 1024
ULIMITS[-u]=1024

#check if there is conf
[[ -e $PROBLEMTEMPLATEDIR/conf ]] && source $PROBLEMTEMPLATEDIR/conf

# STACKLIMITMB (MB, simétrico ao MEMLIMITMB) é a forma preferida de mudar a stack no conf;
# vence o ULIMITS[-s] (KB), que segue aceito p/ ajuste fino quando STACKLIMITMB ausente.
[[ "${STACKLIMITMB:-}" =~ ^[0-9]+$ ]] && ULIMITS[-s]=$((STACKLIMITMB*1024))

# Limite de memória por RSS MEDIDO (MEMLIMITMB, em MB) — alternativa ao ulimit -v. Quando o
# conf liga isso, NÃO aplicamos o limite de memória VIRTUAL (que penaliza linguagens que
# reservam heaps enormes — JVM/Go/etc. — sem usar essa memória de fato). O veredito MLE é dado
# comparando o pico de RSS (res %M do /usr/bin/time) com MEMLIMITMB.
[[ -n "${MEMLIMITMB:-}" ]] && unset 'ULIMITS[-v]'

LOG "## LIMITS via ulimits"
LOG ""
#set ulimits
# ⚠ -f (tamanho de arquivo) NÃO se aplica ao próprio harness (Maratona 29/08): o stderr de
# 79 MB/teste de um time entrava inteiro no run-trace.log e o -f matava o b-a-t com SIGXFSZ
# no meio do julgamento — a saída parava no workdir e o agente reportava lixo. O limite vale
# SÓ para as execuções ENJAULADAS: exportamos o valor e o cage-run.sh (processo-filho) o
# aplica em si mesmo antes do bwrap — compile, run e checker continuam limitados como sempre;
# o gerador de log/trace pode crescer além do limite do problema.
export MOJ_CAGE_FSIZE="${ULIMITS[-f]:-}"

# ---- PARALELISMO DOS TESTES: k CPUs por teste × P testes ao mesmo tempo (24/09/2026) -----------
# k = CPUNEEDED do conf (requisito DURO de cada teste; default 1; 1..64). Quem sabe quantas CPUs
# este julgamento ganhou é o AGENTE do juiz, que manda pelo ambiente e VENCE conf e nproc:
#   MOJ_TEST_CPUS=k   MOJ_PARALLEL=P   MOJ_CPU_GROUPS="c0,c1|c2,c3|…" (P grupos de k CPUs; cada
#   worker pina a jaula no seu grupo com cage-run -C)   MOJ_RELEASE_FILE=<arq> (grupo que ficou
#   sem teste é anotado aqui p/ o agente liberar os slots ANTES do fim — liberação de cauda).
# Sem env (local, `moj test --run`, agente/servidor antigos): P = min(nproc/k, MAXPARALLELTESTS),
# ALLOWPARALLELTEST=n ⇒ P=1, sem pin (a semântica de sempre, agora com teto). A calibração exporta
# MOJ_PARALLEL=1: o TL é medido com UM teste por vez em k CPUs — a mesma forma do julgamento.
CPUNEEDED="${CPUNEEDED:-1}"
[[ "$CPUNEEDED" =~ ^[0-9]+$ && "$CPUNEEDED" -ge 1 && "$CPUNEEDED" -le 64 ]] || CPUNEEDED=1
K="${MOJ_TEST_CPUS:-$CPUNEEDED}"; [[ "$K" =~ ^[0-9]+$ && "$K" -ge 1 ]] || K="$CPUNEEDED"
CPU_GROUPS=()
[[ -n "${MOJ_CPU_GROUPS:-}" ]] && IFS='|' read -ra CPU_GROUPS <<<"$MOJ_CPU_GROUPS"
if [[ "${MOJ_PARALLEL:-}" =~ ^[0-9]+$ && "${MOJ_PARALLEL:-0}" -ge 1 ]]; then
  NPROC="$MOJ_PARALLEL"
  LOG " - Paralelismo dado pelo agente: $NPROC teste(s) ao mesmo tempo × $K CPU(s) por teste${MOJ_CPU_GROUPS:+ [grupos: $MOJ_CPU_GROUPS]}"
else
  HOSTCPUS="$(nproc 2>/dev/null)"; [[ "$HOSTCPUS" =~ ^[0-9]+$ ]] || HOSTCPUS=1
  NPROC=$(( HOSTCPUS / K )); (( NPROC < 1 )) && NPROC=1
  (( HOSTCPUS < K )) && LOG " - AVISO: CPUNEEDED=$K mas só há $HOSTCPUS CPU(s) aqui — o teste roda com MENOS CPU do que o problema pede (o tempo medido aqui não vale como TL)"
  [[ "${ALLOWPARALLELTEST:-y}" == "n" ]] && NPROC=1 && LOG " - Parallel Test not allowed in this problem"
  if [[ "${MAXPARALLELTESTS:-}" =~ ^[0-9]+$ && "$MAXPARALLELTESTS" -ge 1 ]] && (( NPROC > MAXPARALLELTESTS )); then
    NPROC=$MAXPARALLELTESTS; LOG " - Setting MAX Parallel Tests to $MAXPARALLELTESTS"
  fi
fi
(( ${#CPU_GROUPS[@]} > 0 && NPROC > ${#CPU_GROUPS[@]} )) && NPROC=${#CPU_GROUPS[@]}
LOG " - NPROC: $NPROC (CPUs por teste: $K)"
for l in ${!ULIMITS[@]}; do
  [[ "$l" == -f ]] && { LOG "set: ulimit -f ${ULIMITS[$l]} (só na jaula, via cage-run)"; continue; }
  ulimit $l ${ULIMITS[$l]}
  LOG "set: ulimit $l ${ULIMITS[$l]}"
done
LOG ""
LOG ""

#default locations
LANGUAGEDIR=lang/$LANGUAGE
PROBLEMLANGUAGEDIR="$PROBLEMTEMPLATEDIR/scripts/$LANGUAGE"
# compat da unificação do python: LANGUAGE já virou 'py' (linha ~98), mas pacote legado tem a
# correção especial em scripts/py3 (ou py2) — sem este fallback o compile/run/compare CUSTOM
# era silenciosamente IGNORADO (function-submission do APC rodava a solução pelada => WA vazio).
if [[ "$LANGUAGE" == py && ! -d "$PROBLEMLANGUAGEDIR" ]]; then
  for _pl in py3 py2; do
    [[ -d "$PROBLEMTEMPLATEDIR/scripts/$_pl" ]] && { PROBLEMLANGUAGEDIR="$PROBLEMTEMPLATEDIR/scripts/$_pl"; break; }
  done
fi
DEFAULTLANGUAGEDIR=$(realpath $LANGUAGEDIR)
#LANGCOMPILE=$(realpath $LANGCOMPILE)

#search for special compile script for problem
#if it does not exist defaults to default language compile
LANGCOMPILE=$PROBLEMLANGUAGEDIR/compile.sh
[[ ! -e "$LANGCOMPILE" ]] && LANGCOMPILE="$DEFAULTLANGUAGEDIR/compile.sh"

if [[ ! -e "$LANGCOMPILE" ]]; then
  echo "Language '$LANGUAGE' not availale"
  LOG "Language '$LANGUAGE' not availale"
  LOG "$LANGCOMPILE not found"
  exit 3
fi

# tempo-limite de COMPILAÇÃO (segundos): default 30; linguagens de compilador lento (JVM
# fria do kotlinc) sobem via arquivo `compile-tl` no lang-dir (problema pode sobrescrever).
COMPILETL=30
if   [[ -f "$PROBLEMLANGUAGEDIR/compile-tl" ]]; then COMPILETL="$(< "$PROBLEMLANGUAGEDIR/compile-tl")"
elif [[ -f "$DEFAULTLANGUAGEDIR/compile-tl" ]]; then COMPILETL="$(< "$DEFAULTLANGUAGEDIR/compile-tl")"
fi
[[ "$COMPILETL" =~ ^[0-9]+$ ]] || COMPILETL=30

# override de raiz da jaula por linguagem: CAGE_ROOT_<LANG> (ex.: CAGE_ROOT_PY, CAGE_ROOT_JAVA)
LANGUC="${LANGUAGE^^}"; LANGUC="${LANGUC//[^A-Z0-9]/_}"
CAGEROOTVAR="CAGE_ROOT_$LANGUC"
[[ -n "${!CAGEROOTVAR:-}" ]] && CAGE_ROOT="${!CAGEROOTVAR}"
export CAGE_ROOT                                    # p/ os prep.sh enxergarem (ex.: pas/prep.sh)
CAGEROOTARG=""; [[ -n "$CAGE_ROOT" ]] && CAGEROOTARG="-R $CAGE_ROOT"
[[ -n "$CAGE_ROOT" ]] && LOG "## CAGE_ROOT=$CAGE_ROOT"

EXTRABINDINGS=
IA_RUN=""; IA_DIR="$workdirbase/arbitro.d"   # problema interativo: ver interactive/prep.sh (CONTEXTO DO JOGADOR)
PREPLANGUAGE="$PROBLEMLANGUAGEDIR/prep.sh"
[[ -x "$PREPLANGUAGE" ]] && . $PREPLANGUAGE $workdir
[[ ! -e "$PREPLANGUAGE" ]] && [[ -e "$DEFAULTLANGUAGEDIR/prep.sh" ]] &&
. $DEFAULTLANGUAGEDIR/prep.sh $workdir

# teto DURO de memória (cgroup): max(default, MEMLIMITMB do problema + folga) — a folga de
# 64MB deixa o overhead de runtime (metaspace/threads da JVM) fora do OOM; quem manda no
# veredito MLE continua sendo o RSS medido vs MEMLIMITMB. Vale p/ root (cgroup v1) e sem
# root (cgroup v2 via systemd-run; degrada p/ MLE-por-RSS sem user manager).
HARDMEM=$DEFAULTMEMLIMIT
[[ "${MEMLIMITMB:-}" =~ ^[0-9]+$ ]] && (( MEMLIMITMB + 64 > HARDMEM )) && HARDMEM=$(( MEMLIMITMB + 64 ))
if [[ "$USER" == root ]]; then
  SHIELDPARAMS="--shield-cpu $DEFAULTSHIELDCPU --shield-user $DEFAULTSHIELDUSER -M $HARDMEM"
  COMPILESHIELDPARAMS="--shield-cpu $DEFAULTSHIELDCPU --shield-user $DEFAULTSHIELDUSER -M ${COMPILEMEMLIMIT:-2048}"
else
  # a COMPILAÇÃO ganha teto próprio maior (kotlinc/JVM passam de 600MB — COMPILEMEMLIMIT)
  SHIELDPARAMS="-M $HARDMEM"
  COMPILESHIELDPARAMS="-M ${COMPILEMEMLIMIT:-2048}"
fi

collect_toolchain   # versão do compilador/interpretador na jaula (p/ o report; só submissão real)
[[ -n "${TOOLCHAIN_VER:-}" ]] && LOG "## TOOLCHAIN: $TOOLCHAIN_VER (root=${CAGE_ROOT:-host})"

LOG "# Compiling code"
LOG ""
bash cage-run.sh $CAGEROOTARG -w $workdir -r $LANGCOMPILE ${COMPILESHIELDPARAMS:-$SHIELDPARAMS} $EXTRABINDINGS\
                    -s $workdirbase/compile.log.stderr \
                    -o $workdirbase/compile.log.stdout \
                    -t $workdirbase/compile.log.time \
                    -T $COMPILETL\
                    -B $workdirbase/compile.log.bwraptime &> $workdirbase/compile.log.cage-run

CAGERET=$?

if ! grep -q ^BIN= $workdirbase/compile.log.stdout || (( CAGERET != 0 )) ; then
  LOG "   COMPILATION ERROR"
  LOG ""
  LOG "CE $workdir"
  for f in $workdirbase/compile.log.{stdout,stderr,cage-run,time,bwraptime}; do
    LOG "## $f"
    LOG "$(< $f)"
    LOG ""
  done
  SMALLRESP=CE
  FINALRESP="Compilation Error"
  VERDICT_CANON="Compilation Error"; SCORE=0; SCORE_MAX=100; SCORE_KIND=tests
  gen_report ce
  echo "Compilation Error"
  exit 1
fi
#cut -d'=' -f2 < $workdir/log.stdout
# A MESMA linha que o guard acima exigiu (`^BIN=`), sem word-splitting: o BIN sai do nome do
# arquivo do ALUNO e pode ter qualquer coisa — um `$(cut -d= -f2)` pelado partia "meu bin" em
# dois elementos do array e comia tudo depois de um segundo '='.
_binline="$(grep -m1 '^BIN=' "$workdirbase/compile.log.stdout")"
BIN+=( "${_binline#BIN=}" )
# binfile.sh é o canal p/ DENTRO da jaula (todo run.sh faz `source binfile.sh`): além do BIN,
# carrega os limites do problema — a JVM dimensiona -Xmx/-Xss por eles (java/kt/interactive).
# ⚠ O BIN sai por %q porque este arquivo é SOURCEADO: `BIN=l(1)` cru é erro de sintaxe do bash
# lá dentro, e aí a submissão morre no RUN (a mesma doutrina do conf/sessão do cdmoj).
{ printf 'BIN=%q\n' "${BIN[0]}"
  echo "MOJ_MEMLIMITMB=${MEMLIMITMB:-}"
  echo "MOJ_STACKKB=${ULIMITS[-s]}"
  # CPUs deste teste (CPUNEEDED / o que o agente deu): o run.sh de MPI faz `mpirun -np
  # "$MOJ_TEST_CPUS"`; o OpenMP se dimensiona sozinho pelo OMP_NUM_THREADS (exportados: o
  # run.sh sourceia isto e dá exec no binário do aluno). Com k=1 é 1 — um OpenMP num slot
  # de 1 CPU não fica criando threads que só se revezam.
  echo "export MOJ_TEST_CPUS=${K:-1}"
  echo "export OMP_NUM_THREADS=${K:-1}"
} > "$workdirbase/binfile.sh"
cp -T --remove-destination "$workdirbase/binfile.sh" "$workdir/binfile.sh"   # nunca grava por cima do que a compilação deixou

LOG ""
LOG ""
LOG "# Running test files"

#search for runner script, first in problem second default
LANGRUN=$PROBLEMLANGUAGEDIR/run.sh
[[ ! -e "$LANGRUN" ]] && LANGRUN=$DEFAULTLANGUAGEDIR/run.sh
# interativo com o driver do mojtools: roda o run.sh canônico, com a pasta do árbitro montada à parte (/tmp/moj). Ela não passa
# pelo $workdir, que é da compilação e do programa do aluno
if [[ -n "$IA_RUN" ]]; then
  cp "$workdirbase/binfile.sh" "$IA_DIR/binfile.sh"
  LANGRUN="$IA_RUN"; export MOJ_CAGE_ARBITRO="$IA_DIR"
fi

#Search for compare script, first: language specific in problem
# second: common in problem
# third: language specific default
# fourth: commom default
LANGCOMPARE=$PROBLEMLANGUAGEDIR/compare.sh
[[ ! -e "$LANGCOMPARE" ]] && LANGCOMPARE=$PROBLEMTEMPLATEDIR/scripts/compare.sh
[[ ! -e "$LANGCOMPARE" ]] && LANGCOMPARE=$DEFAULTLANGUAGEDIR/compare.sh
[[ ! -e "$LANGCOMPARE" ]] && LANGCOMPARE=$(realpath lang/compare.sh)
#LANGCOMPARE=$(realpath $LANGCOMPARE)

# TIPO DA COMPARAÇÃO, p/ o report.html (17/12/2026; pedido do Daniel Saad: com checker o log só mostrava a mensagem
# dele): diff = o compare do BOCA (o nosso ou uma cópia dele no pacote) · checker = testlib (checker-bridge) ·
# interactive = árbitro (o team_output é a linha de resultado dele, não a saída do jogador) · custom = compare próprio
# do pacote. Decide só o rótulo do painel e se o report mostra as saídas — o veredicto não muda.
if [[ -n "$(find "$PROBLEMTEMPLATEDIR/scripts" -maxdepth 1 -name 'arbitro*' -print -quit 2>/dev/null)" ]] \
   || grep -qs 'interactive/compare' "$LANGCOMPARE"; then
  COMPARE_KIND=interactive
elif [[ -f "$PROBLEMTEMPLATEDIR/scripts/checker.cpp" ]] || grep -qs 'checker-bridge' "$LANGCOMPARE"; then
  COMPARE_KIND=checker
elif [[ "$LANGCOMPARE" -ef "$SELFDIR/lang/compare.sh" ]] || grep -qs 'files dont match - see output' "$LANGCOMPARE"; then
  COMPARE_KIND=diff
else
  COMPARE_KIND=custom
fi

#[[ -e "$PROBLEMTEMPLATEDIR/scripts/$LANGUAGE/compare.sh" ]] && LANGCOMPARE="$PROBLEMTEMPLATEDIR/scripts/$LANGUAGE/compare.sh"

if [[ ! -e "$LANGRUN" ]]; then
  echo "Language '$LANGUAGE' not availale"
  LOG "$LANGRUN not found"
  exit 3
fi

if [[ ! -e "$LANGCOMPARE" ]]; then
  echo "Language '$LANGUAGE' not availale"
  LOG "$LANGCOMPARE not found"
  exit 3
fi

# O COMPARADOR É CÓDIGO DO AUTOR: roda na jaula dele, montada uma vez aqui (com o checker já compilado) e aberta a cada
# teste. COMPAREDIRECT só vem preenchido quando o arquivo é um dos nossos. Falha ao montar = UE nos testes.
COMPAREJAIL="$workdirbase/.compare-jail"
COMPAREDIRECT="$(MOJ_COMPARE_DONO=$$ MOJ_COMPARE_BINDS="$EXTRABINDINGS" bash "$SELFDIR/compare-cage.sh" prepare "$LANGCOMPARE" "$PROBLEMTEMPLATEDIR" "$COMPAREJAIL" 2>> "$workdirbase/compare-jail.err")"

declare -A TL TLKATTIS
# TL por host: usa tl.<hostname> se existir (calibração específica da máquina,
# calibrada neste host), senão o tl padrão do pacote. MOJ_TLFILE (env) VENCE os dois:
# é como o calibreitor aponta os filhos p/ uma tabela PRIVADA (fora do pacote
# compartilhado) — nenhum placeholder/tabela parcial fica visível a outro slot do juiz.
TLFILE="$PROBLEMTEMPLATEDIR/tl"
[[ -e "$PROBLEMTEMPLATEDIR/tl.$HOSTNAME" ]] && TLFILE="$PROBLEMTEMPLATEDIR/tl.$HOSTNAME"
[[ -n "${MOJ_TLFILE:-}" && -e "${MOJ_TLFILE:-}" ]] && TLFILE="$MOJ_TLFILE"
if [[ ! -e "$TLFILE" ]]; then
  echo "Wrong package format. No TimeLimit found"
  LOG "Timelimit is not set"
  exit 3
fi
source $TLFILE
LOG "TL file: $(basename "$TLFILE")"

# MÉTODO DO TL (26/10/2026, tl-methods.sh): a tabela traz as DUAS metades — TL[] (MOJ) e TLKATTIS[] (Kattis,
# por linguagem) — e o método escolhe qual vira a tabela de trabalho. Quem manda é o JOB (MOJ_TL_METHOD: o
# servidor lê o conf ATUAL ao entregar o job; o TLMETHOD fica fora dos dois carimbos do tl-checksum, então o
# conf do cache pode estar velho), depois o conf (local, calibração), depois `moj`. Daqui p/ baixo nada muda:
# TLMOD sum/mult, TLOVERRIDE (final, vence qualquer método), drift e ETL valem p/ os dois.
source "$SELFDIR/tl-methods.sh"
declare -A TLMOJTAB
for _k in "${!TL[@]}"; do TLMOJTAB[$_k]="${TL[$_k]}"; done
TL_METHOD="$(tl_method_of)"; TL_METHOD_WANTED="$TL_METHOD"
if [[ "$TL_METHOD" == kattis ]]; then
  if (( ${#TLKATTIS[@]} > 0 )); then
    TL=(); for _k in "${!TLKATTIS[@]}"; do TL[$_k]="${TLKATTIS[$_k]}"; done
  else
    # tabela local ou de calibração antiga, sem a metade Kattis: julga pelo MOJ e DIZ (log + report.env).
    # Num job isto não acontece: o agente recalibra antes de julgar quando o job pede kattis e falta a tabela.
    LOG "AVISO: o método do TL é kattis, mas a tabela não tem TLKATTIS (calibração antiga ou tabela local) — julgando pelo MOJ"
    TL_METHOD=moj
  fi
fi
LOG "TL method: $TL_METHOD"

# shim de compat: tl calibrado antes da unificação do python tem chave py3 (às vezes py2);
# sem isto TL[py] cairia no TL[default] (o MENOR) => falso TLE até recalibrar.
[[ -z "${TL[py]:-}" && -n "${TL[py3]:-}" ]] && TL[py]="${TL[py3]}"
[[ -z "${TL[py]:-}" && -n "${TL[py2]:-}" ]] && TL[py]="${TL[py2]}"

# TL ÚNICO (TLUNIFIED=y no conf; 05/11/2026, pedido do Roberto p/ a LATAM): o mesmo TL em toda linguagem = o máx da tabela
# do método (o TL do pior W entre todas as good). ANTES do default, do TLMOD e do TLOVERRIDE, que seguem valendo por cima
# (escolha explícita do autor). A linha entra no tl-checksum: ligar recalibra, e a fase pass/slow/wrong já julga por ele.
TL_UNIFIED=""
if tl_unified_on; then
  tl_unify_table TL; TL_UNIFIED=y
  LOG " - TL único (TLUNIFIED=y): ${TL[default]}s em toda linguagem (o máx da tabela do método)"
fi

[[ ! -n "${TL[$LANGUAGE]}" ]] && TL[$LANGUAGE]=${TL[default]}

if [[ -n "${TLMOD[$LANGUAGE.sum]}" ]]; then
  TL[$LANGUAGE]=$(echo "${TL[$LANGUAGE]}+${TLMOD[$LANGUAGE.sum]}"|bc -l)
fi
if [[ -n "${TLMOD[$LANGUAGE.mult]}" ]]; then
  TL[$LANGUAGE]=$(echo "${TL[$LANGUAGE]}*${TLMOD[$LANGUAGE.mult]}"|bc -l)
fi

# TLOVERRIDE (conf): o AUTOR decide o TL na marra — por linguagem, com default — e ele é
# FINAL: vence o calibrado E os ajustes TLMOD acima (quem quer compor, compõe no próprio
# valor). Não se aplica DURANTE a calibração (MOJ_CALIBRATING): lá se mede de verdade.
if [[ -z "${MOJ_CALIBRATING:-}" ]]; then
  # shim de compat, gêmeo do TL[py] acima: o LANGUAGE já foi normalizado p/ 'py' na linha 98,
  # então um TLOVERRIDE[py3] do conf NUNCA seria encontrado — e o servidor, que normaliza a
  # CHAVE (py3/py2 -> py) ao exibir, prometeria ao aluno um TL que o juiz não aplicaria.
  # Exibir 2,5s e julgar com 0,08s é TLE injusto, e mudo.
  [[ -z "${TLOVERRIDE[py]:-}" && -n "${TLOVERRIDE[py3]:-}" ]] && TLOVERRIDE[py]="${TLOVERRIDE[py3]}"
  [[ -z "${TLOVERRIDE[py]:-}" && -n "${TLOVERRIDE[py2]:-}" ]] && TLOVERRIDE[py]="${TLOVERRIDE[py2]}"
  TLOV="${TLOVERRIDE[$LANGUAGE]:-${TLOVERRIDE[default]:-}}"
  if [[ "$TLOV" =~ ^([0-9]+\.?[0-9]*|\.[0-9]+)$ ]]; then
    TL[$LANGUAGE]="$TLOV"
    LOG "TL override (conf): TL[$LANGUAGE]=$TLOV"
  fi
fi

# TOLERÂNCIA (drift): quanto o tempo pode passar do TL antes de virar TLE (a decisão em run-testinput).
# TLMOD[<lang>.drift] vence; sem ela vale TLMOD[default.drift] (uma tolerância p/ toda linguagem sem a
# sua — pedido do Ribas, 2026-09-24); sem as duas, 0. Valor que não é número vira 0: o `bc` da decisão
# morreria calado e ninguém tomaria TLE. Resolvida UMA vez e gravada de volta na chave da linguagem, que
# é a que o resto do script (ETL, decisão) lê; o report.env leva o valor (TL_DRIFT) p/ o gen-report.sh
# pintar de amarelo o teste aceito acima do limite.
TLDRIFT="${TLMOD[$LANGUAGE.drift]:-${TLMOD[default.drift]:-0}}"
[[ "$TLDRIFT" =~ ^([0-9]+\.?[0-9]*|\.[0-9]+)$ ]] || TLDRIFT=0
TLMOD[$LANGUAGE.drift]="$TLDRIFT"
LOG " - Drift (tolerância): ${TLDRIFT}s"

ETL=$(echo 2+${TL[$LANGUAGE]}+0.2+${TLMOD[$LANGUAGE.drift]}*2|bc -l)

# ---- CALIBRAÇÃO: julgar TAMBÉM pelo OUTRO método (26/10/2026; decisão do Ribas: medição completa) --------
# Só na fase pass/slow/wrong do calibreitor (MOJ_CALIBRATING + MOJ_CALIB_ALT, com a tabela das duas metades).
# O julgamento de job NÃO passa por aqui. TL_ALT = o TL do outro método p/ esta linguagem, com os mesmos
# sum/mult (sem TLOVERRIDE, como o ativo em calibração). O teste roda até um PISO de tempo maior que o ETL de
# sempre, p/ que o tempo e a saída sejam conhecidos até o TL do outro método e até b × o TL Kattis (a folga que
# o Kattis exige da solução lenta) — teto de 30 s por teste. O veredicto ATIVO não muda: só a duração.
TL_ALT=""; TL_METHOD_ALT=""
if [[ -n "${MOJ_CALIBRATING:-}" && -n "${MOJ_CALIB_ALT:-}" && ${#TLKATTIS[@]} -gt 0 && "$TL_METHOD" == "$TL_METHOD_WANTED" ]]; then
  declare -A _ALTTAB=()
  if [[ "$TL_METHOD" == kattis ]]; then TL_METHOD_ALT=moj; for _k in "${!TLMOJTAB[@]}"; do _ALTTAB[$_k]="${TLMOJTAB[$_k]}"; done
  else TL_METHOD_ALT=kattis; for _k in "${!TLKATTIS[@]}"; do _ALTTAB[$_k]="${TLKATTIS[$_k]}"; done; fi
  [[ -z "${_ALTTAB[py]:-}" && -n "${_ALTTAB[py3]:-}" ]] && _ALTTAB[py]="${_ALTTAB[py3]}"
  [[ -n "$TL_UNIFIED" ]] && tl_unify_table _ALTTAB      # o outro método também pelo TL único
  TL_ALT="${_ALTTAB[$LANGUAGE]:-${_ALTTAB[default]:-}}"
  if tl_num "$TL_ALT"; then
    [[ -n "${TLMOD[$LANGUAGE.sum]}" ]]  && TL_ALT=$(echo "${TL_ALT}+${TLMOD[$LANGUAGE.sum]}"|bc -l)
    [[ -n "${TLMOD[$LANGUAGE.mult]}" ]] && TL_ALT=$(echo "${TL_ALT}*${TLMOD[$LANGUAGE.mult]}"|bc -l)
    read -r _KA _KB _KR < <(kattis_params 2>/dev/null)
    _TLK="$TL_ALT"; [[ "$TL_METHOD" == kattis ]] && _TLK="${TL[$LANGUAGE]}"
    _FLOOR="$(echo "f = $TL_ALT + ${TLMOD[$LANGUAGE.drift]}; g = $_KB * $_TLK; if (g > f) f = g; f = f + 0.5; if (f > 30) f = 30; f" | bc -l)"
    [[ "$(echo "$_FLOOR > $ETL" | bc -l)" == 1 ]] && ETL="$_FLOOR"
    LOG " - Calibração, os dois métodos: TL $TL_METHOD=${TL[$LANGUAGE]} · $TL_METHOD_ALT=$TL_ALT · tempo máximo por teste ${ETL}s"
  else
    TL_ALT=""; TL_METHOD_ALT=""
  fi
fi

# ---- RELÓGIO DO TL (05/11/2026; pedido do Roberto/Ribas): TLCLOCK=cpu no conf cobra o TL pelo TEMPO DE CPU ------
# (user+sys) e a parede vira só um teto MAIOR, que pega quem fica bloqueado ou dorme (sleep) sem gastar CPU. O padrão
# é a parede (`wall`, tudo como sempre: os problemas paralelos e de compilador precisam dela). No cpu:
#   CPUCAP  = o ETL calculado acima (TL + 2,2 + 2·drift, ou o piso da calibração) — teto do tempo COBRADO, imposto
#             por RLIMIT_CPU na jaula (MOJ_CAGE_CPUSEC = ⌈CPUCAP⌉, só no run-testinput: compilação não);
#   WALLCAP = max(3 × TL, ⌈CPUCAP⌉ + 1, WALLTL do conf) — teto de parede, o -T do cage-run (1 s acima do teto de CPU:
#             quem só queima CPU morre pelo SIGXCPU, nunca rotulado como morto pela parede);
#   o report.env leva ETL = ⌈CPUCAP⌉ (o teto do tempo que a calibração e o servidor comparam com o TL).
# O TLCLOCK/WALLTL entram no tl-checksum (o conf inteiro): trocar o relógio recalibra — o W medido muda de natureza.
TL_CLOCK=wall; WALLCAP=""; CPUSEC=""; RUNCAP="$ETL"; TL_CPU_SOURCE=""
if [[ "${TLCLOCK:-}" == cpu ]]; then
  TL_CLOCK=cpu
  CPUSEC="$(LC_ALL=C awk -v e="$ETL" 'BEGIN{ c = int(e); if (c < e) c++; if (c < 1) c = 1; print c }')"
  _WT="${WALLTL:-}"; [[ "$_WT" =~ ^([0-9]+\.?[0-9]*|\.[0-9]+)$ ]] || _WT=0
  WALLCAP="$(LC_ALL=C awk -v tl="${TL[$LANGUAGE]}" -v c="$CPUSEC" -v w="$_WT" 'BEGIN{ m = 3 * tl; if (c + 1 > m) m = c + 1; if (w + 0 > m) m = w + 0; printf "%.2f", m }')"
  RUNCAP="$WALLCAP"; ETL="$CPUSEC"
  LOG " - Relógio do TL: CPU (user+sys) · teto de CPU ${CPUSEC}s · teto de parede ${WALLCAP}s"
fi
RESP=""
RESPERRO=0
CORRECT=0
TOTALTESTS=$(ls -d $PROBLEMTEMPLATEDIR/tests/input/*|wc -l)

function run-testinput()
{
  local INPUT=$1
  local FILE
  FILE=$(basename $INPUT)
  # CAGE_CPUS (do worker, ou o grupo 0 no rerun): a jaula deste teste fica PINADA nessas CPUs
  # MOJ_CAGE_CPUSEC/MOJ_CAGE_CPUSTAT vazios (relógio de parede) = o cage-run de sempre
  rm -f "$workdirbase/$FILE-log.memevents"   # o da execução ANTERIOR (o rerun) nunca decide esta (revisão de 10/11/2026)
  MOJ_CAGE_CPUSEC="$CPUSEC" MOJ_CAGE_CPUSTAT="${CPUSEC:+$workdirbase/$FILE-log.cpustat}" \
  MOJ_CAGE_MEMEVENTS="$workdirbase/$FILE-log.memevents" bash cage-run.sh $CAGEROOTARG $EXTRABINDINGS ${CAGE_CPUS:+-C "$CAGE_CPUS"} -d $workdir -i $INPUT -o $workdirbase/$FILE-team_output \
       -s $workdirbase/$FILE-stderr $SHIELDPARAMS\
       -r $LANGRUN \
       -t $workdirbase/$FILE-log.timelog\
       -T $RUNCAP\
       -B $workdirbase/$FILE-log.bwraptime &> $workdirbase/$FILE-log.cage-run
  local BWRAPEXITCODE=$?
  echo $BWRAPEXITCODE > $workdirbase/$FILE-log.bwrapexitcode
  local EXECTIME _JT _WALLKILL=0 _CPUSRC=""
  _judged_time "$FILE"; EXECTIME="$_JT"
  local _CMP="" _V=""
  _verdict_for "${TL[$LANGUAGE]}"
  local VERDICT="$_V" ERR _RC
  _verdict_rc "$VERDICT"; ERR=$_RC
  echo "VERDICT[$FILE]=$VERDICT" >> $workdirbase/log.verdictall
  echo "$VERDICT" > $workdirbase/$FILE-log.verdict
  # calibração: o veredicto do MESMO teste pelo outro método. Arquivo PRÓPRIO: o log.verdictall é sourced com
  # só `declare -A VERDICT`, e uma linha `VERDICTALT[t-1]` lá viraria subscrito aritmético.
  if [[ -n "$TL_ALT" ]]; then
    _verdict_for "$TL_ALT" alt
    echo "VERDICTALT[$FILE]=$_V" >> $workdirbase/log.verdictalt
  fi
  return $ERR
}

# _judged_time <FILE> — o tempo COBRADO do teste em _JT e, no relógio cpu, _WALLKILL=1 quando ele morreu pelo teto de
# parede e _CPUSRC = de onde veio o CPU (sem subshell; são locais de quem chama). Parede: o `real` do timelog de DENTRO,
# exatamente como sempre. CPU, nesta ordem:
#   cgroup  = o `usage_usec` do cpu.stat do escopo do systemd (<FILE>-log.cpustat, que o cage-run grava com
#             MOJ_CAGE_CPUSTAT): exato, conta todo processo do teste, filho órfão inclusive;
#   timelog = sem escopo (juiz root, ou sem user manager): user+sys do timelog de DENTRO — threads e filhos esperados
#             entram; o filho que o aluno deixa órfão (o init do bwrap o colhe) NÃO.
# O timelog de FORA (-B) não serve p/ CPU: numa jaula real ele marca user 0.00 até p/ um laço infinito (bancada no
# juiz, 05/11/2026). Ele só entra na morte pela parede: o `real` de dentro ≥ WALLCAP − 0,05; sem timelog de dentro (o
# timeout não tem -k: quem ignora SIGTERM só morre no teto de fora, que leva o `time` de dentro junto) vale o `real`
# de fora ≥ WALLCAP. O rc 124 sozinho NÃO decide: o aluno pode sair com 124. No cpu o tempo cobrado vai também p/
# <FILE>-log.exectime (fora da jaula): é o que o calibreitor, o gen-report e o agente do juiz leem antes do `^real`.
_judged_time() {
  local tf="$workdirbase/$1-log.timelog" cs="$workdirbase/$1-log.cpustat" bf="$workdirbase/$1-log.bwraptime"
  if [[ "$TL_CLOCK" != cpu ]]; then
    _JT=$(grep '^real' $tf|awk '{print $NF}')
    return 0
  fi
  # arquivo que falta vira /dev/null (o awk não para num arquivo inexistente em toda implementação)
  [[ -s "$cs" ]] || cs=/dev/null; [[ -e "$tf" ]] || tf=/dev/null; [[ -e "$bf" ]] || bf=/dev/null
  read -r _JT _WALLKILL _CPUSRC < <(LC_ALL=C awk -v tf="$tf" -v bf="$bf" -v cap="$WALLCAP" '
    FILENAME == tf && /^real / && ir == "" { ir = $2 }
    FILENAME == tf && /^user / && iu == "" { iu = $2 }
    FILENAME == tf && /^sys / && is == "" { is = $2 }
    FILENAME == bf && /^real / && orl == "" { orl = $2 }
    FILENAME != tf && FILENAME != bf && $1 == "usage_usec" && cg == "" { cg = $2 }
    END { k = 0
          if (ir != "") { if (ir + 0 >= cap - 0.05) k = 1 } else if (orl != "" && orl + 0 >= cap + 0) k = 1
          if (cg != "") { t = sprintf("%.2f", cg / 1000000); src = "cgroup" }
          else if (iu != "" || is != "") { t = sprintf("%.2f", iu + is); src = "timelog" }
          else { t = "-"; src = "none" }
          print t, k, src }' "$tf" "$bf" "$cs" 2>/dev/null)
  [[ "$_JT" == "-" ]] && _JT=""
  [[ "$_WALLKILL" == 1 ]] || _WALLKILL=0
  printf '%s\n' "$_JT" > "$workdirbase/$1-log.exectime"
  # a marca da morte pela parede (o calibreitor a leva ao .calib-sols.json como `wall`: a simulação do TL no servidor
  # precisa saber que o TLE desse teste não veio do CPU, que pode ter ficado abaixo do TL)
  if (( _WALLKILL )); then : > "$workdirbase/$1-log.wallkill"; else rm -f "$workdirbase/$1-log.wallkill"; fi
  return 0
}
# _wall_of <FILE> — o `real` do timelog de dentro (o da parede, que no relógio cpu só aparece no log)
_wall_of() { grep -m1 '^real' "$workdirbase/$1-log.timelog" 2>/dev/null | awk '{print $NF}'; }

# _verdict_rc <veredicto> — o código de saída do run-testinput para esse veredicto, em _RC (sem subshell).
_verdict_rc() {
  case "$1" in
    AC|AC,PE) _RC=0 ;; TLE) _RC=3 ;; WA) _RC=6 ;; RE) _RC=127 ;; RE_NZEC) _RC=126 ;; MLE) _RC=9 ;; *) _RC=7 ;;
  esac
}
# _stops <rc> — a REGRA DE PARADA (STOPWHEN_* do conf e RUNALL), a MESMA no pool paralelo e no laço final:
# verdadeiro = depois deste teste não se roda mais nenhum. O MLE (rc 9) para com o STOPWHEN_RE (09/11/2026): morrer
# por memória é falha de execução, e até o MLE deixar de sair como RE era assim que esses testes paravam.
_stops() {
  { (( $1 == 6 ))   && [[ "${STOPWHEN_WA:-}" == "y" ]];  } && return 0
  { (( $1 == 3 ))   && [[ "${STOPWHEN_TLE:-}" == "y" ]]; } && return 0
  { (( $1 >= 126 || $1 == 9 )) && [[ "${STOPWHEN_RE:-}" == "y" ]];  } && return 0
  { (( $1 != 0 ))   && [[ "$RUNALL" != "y" ]];           } && return 0
  return 1
}

# _verdict_for <TL> [alt] — a cadeia de decisão de UM teste pelo TL dado: TLE → RE → RE_NZEC → compare → MLE.
# Lê EXECTIME/BWRAPEXITCODE/FILE/INPUT do run-testinput (escopo dinâmico) e devolve em _V — sem subshell,
# porque o compare roda NO MÁXIMO uma vez por execução (memo em _CMP, local do run-testinput): o veredicto
# ativo e o do outro método (calibração) compartilham. Quando o ativo deu TLE e o processo terminou antes do
# teto, o compare roda só p/ o outro método — e grava em -log.compare-alt, p/ o report.html (que mostra o
# -log.compare) não exibir um diff num teste que, pelo método ativo, estourou o tempo.
_verdict_for() {
  local tl="$1" cmpf="$workdirbase/$FILE-log.compare"
  [[ "${2:-}" == alt ]] && cmpf="$workdirbase/$FILE-log.compare-alt"
  if [[ "${_WALLKILL:-0}" == 1 ]] || echo "($EXECTIME - $tl) > ${TLMOD[$LANGUAGE.drift]} "|bc -l |grep -q 1; then
    _V=TLE
  elif (( BWRAPEXITCODE >= 127 )) ; then
    _V=RE
  elif (( BWRAPEXITCODE != 0 )) ; then
    _V=RE_NZEC
  else
    if [[ -z "$_CMP" ]]; then
      # saída esperada AUSENTE = VAZIA (16/12/2026): é o que o carimbo do pacote sempre supôs (tl-checksum.sh: em
      # tests/output, vazio ≡ ausente). O compare saía 43 (Judge Error) e o juiz que tinha no cache o pacote SEM o
      # arquivo seguia dando UE depois do conserto, porque a versão do pacote era a mesma (o `xor` perdeu a saída vazia
      # do teste N=0 num push). O validador segue reprovando teste sem par. Arquivo REGULAR vazio, não /dev/null: um
      # compare.sh de pacote pode testar `-f "$2"`.
      local _exp="$PROBLEMTEMPLATEDIR/tests/output/$FILE"
      if [[ ! -e "$_exp" ]]; then
        _exp="$workdirbase/.expected-empty"; : > "$_exp"
        LOG "AVISO: sem tests/output/$FILE — comparando com a saída esperada VAZIA"
      fi
      # o comparador do pacote roda na jaula dele (compare-cage.sh); o nosso, direto, no mesmo locale de lá
      if [[ -n "$COMPAREDIRECT" ]]; then
        LC_ALL=C.UTF-8 "$COMPAREDIRECT" $workdirbase/$FILE-team_output "$_exp" $INPUT &> "$cmpf"
      else
        CAGE_CPUS="${CAGE_CPUS:-}" bash "$SELFDIR/compare-cage.sh" run "$COMPAREJAIL" $workdirbase/$FILE-team_output "$_exp" $INPUT &> "$cmpf"
      fi
      _CMP=$?
    fi
    if (( _CMP == 4 )); then _V=AC
    elif (( _CMP == 5 )); then _V=AC,PE
    elif (( _CMP == 6 )); then _V=WA
    else _V=UE; fi
  fi
  # limite de memória por RSS medido (res %M) — só se MEMLIMITMB no conf e o teste rodou.
  if [[ -n "${MEMLIMITMB:-}" && "$_V" != TLE && "$_V" != RE && "$_V" != RE_NZEC ]]; then
    local RSSKB
    RSSKB=$(grep '^res' $workdirbase/$FILE-log.timelog 2>/dev/null|awk '{print $NF}')
    if [[ "$RSSKB" =~ ^[0-9]+$ ]] && (( RSSKB > MEMLIMITMB*1024 )); then _V=MLE; fi
  fi
  # MORTO POR MEMÓRIA = MLE, não RE (09/11/2026; LATAM: 29 envios que estouraram a memória saíram como Runtime
  # Error). O teto duro do cgroup (max(600, MEMLIMITMB+64)) mata o programa com SIGKILL, e o exit 137 fazia a cadeia
  # acima dizer RE. Dois sinais, nesta ordem:
  #   1. `oom_kill` > 0 no memory.events do escopo (`-log.memevents`, gravado pelo cage-run): exato, vale até sem
  #      MEMLIMITMB (o teto de 600 MB também é limite de memória) e vale para QUALQUER veredicto menos o TLE — com
  #      OOMPolicy=continue um programa de vários processos pode ter um filho morto por memória e ainda terminar
  #      (AC/WA): o conjunto passou do teto;
  #   2. sem esse arquivo (root/cgroup v1, sem user manager): o RSS medido acima do MEMLIMITMB num teste que morreu.
  # O TLE fica: estourou o tempo antes.
  if [[ "$_V" != TLE && "$_V" != MLE ]]; then
    local _OOMK; _OOMK="$(awk '$1 == "oom_kill" { print $2; exit }' "$workdirbase/$FILE-log.memevents" 2>/dev/null)"
    if [[ "$_OOMK" =~ ^[0-9]+$ ]] && (( _OOMK > 0 )); then
      _V=MLE
    elif [[ -n "${MEMLIMITMB:-}" && ( "$_V" == RE || "$_V" == RE_NZEC ) ]]; then
      local _RSSKB; _RSSKB="$(grep '^res' "$workdirbase/$FILE-log.timelog" 2>/dev/null | awk '{print $NF}')"
      [[ "$_RSSKB" =~ ^[0-9]+$ ]] && (( _RSSKB > MEMLIMITMB*1024 )) && _V=MLE
    fi
  fi
}

# POOL DE P WORKERS sobre a fila de testes (24/09/2026; antes: `run-testinput &` + `wait -n`).
# Cada worker é um subshell dono de UM grupo de CPUs (CPU_GROUPS[g], vazio = sem pin) e consome
# a fila até acabar: a reivindicação do teste i é um `mkdir .claim/i` (atômico em qualquer fs;
# sem flock, sem FIFO — dois `read` concorrentes num pipe se embaralham byte a byte). STOPWHEN/
# RUNALL viram um flag `.stop` que TODO worker confere antes de pegar o próximo (o de antes só
# via o job que o `wait -n` colheu). Worker que fica sem teste anota o grupo em MOJ_RELEASE_FILE
# (liberação de cauda: o agente devolve os slots antes do fim do job); o grupo 0 fica p/ o rerun.
TESTS=()
for INPUT in $PROBLEMTEMPLATEDIR/tests/input/*; do
  if [[ ! -e "$INPUT" ]]; then
    echo "Wrong package format. No input found"
    LOG "$INPUT not found"
    exit 3
  fi
  TESTS+=("$INPUT")
done
# REGRA DO VEREDICTO (09/11/2026; opção por contest, o job a traz em MOJ_VERDICT_RULE — o agente a repassa):
#   worst (padrão, o de sempre) = o veredicto mais GRAVE entre os testes (VERDICTORDER abaixo);
#   first = o do 1º teste que falhou NA ORDEM CANÔNICA: os exemplos (tests/input/sample*, a mesma seleção do
#           enunciado) primeiro, depois o resto; dentro de cada parte, ordem de nome NATURAL (LC_ALL=C sort -V:
#           2 antes de 10). É a regra do ICPC/BOCA: o time vê o erro do 1º teste em que errou.
# Só no `first` a fila muda de ordem (pool E laço final): no worst a ordem do glob decide em que teste o STOPWHEN
# para e, portanto, o "Xp" — o treino e as provas de antes não mudam nada.
VERDICT_RULE=worst; FIRST_FAIL=""; FIRST_FAIL_VERDICT=""
if [[ "${MOJ_VERDICT_RULE:-}" == first ]]; then
  VERDICT_RULE=first
  _TESTS0=("${TESTS[@]}")
  mapfile -t TESTS < <(printf '%s\n' "${TESTS[@]}" | LC_ALL=C awk -F/ '{ print ($NF ~ /^sample/ ? 0 : 1) "\t" $NF "\t" $0 }' \
                         | LC_ALL=C sort -t $'\t' -k1,1n -k2,2V | cut -f3-)
  # o reordenamento não saiu completo (fork/EAGAIN sob carga, sort quebrado): vale a ordem de antes — a fila tem
  # sempre todos os testes, e a regra continua "o 1º que falhou".
  if (( ${#TESTS[@]} != ${#_TESTS0[@]} )); then
    TESTS=("${_TESTS0[@]}")
    LOG "  - Verdict rule: could not sort the tests; keeping the default order"
  fi
  LOG "  - Verdict rule: the FIRST failing test (samples first, then natural name order)"
fi
mkdir -p "$workdirbase/.claim"
BAT_PID=$$; export BAT_PID
_release_group() {  # anota em MOJ_RELEASE_FILE que o grupo $1 acabou (append-only; o agente dedupa)
  [[ -n "${MOJ_RELEASE_FILE:-}" ]] || return 0
  echo "$1" >> "$MOJ_RELEASE_FILE" 2>/dev/null
  return 0
}
_test_worker() {  # $1 = índice do grupo (0..P-1)
  local g="$1" i=0 n=${#TESTS[@]} RET
  local CAGE_CPUS="${CPU_GROUPS[$g]:-}"   # run-testinput (escopo dinâmico) passa -C ao cage
  # o worker INTEIRO fica nas CPUs do grupo dele: o comparador (o do pacote, na jaula, ou o nosso, direto) e os auxiliares
  # herdam, e nada deste teste roda na CPU em que outro teste está sendo medido
  [[ -n "$CAGE_CPUS" ]] && taskset -pc "$CAGE_CPUS" "$BASHPID" >/dev/null 2>&1
  while (( i < n )); do
    [[ -e "$workdirbase/.stop" ]] && break
    [[ -d "/proc/$BAT_PID" ]] || exit 0     # o harness morreu: worker órfão não roda mais nada
    if mkdir "$workdirbase/.claim/$i" 2>/dev/null; then
      run-testinput "${TESTS[$i]}"; RET=$?
      _stops "$RET" && : > "$workdirbase/.stop"
    fi
    ((i++))
  done
  (( g > 0 )) && _release_group "$g"
  return 0
}
for (( g=0; g<NPROC; g++ )); do _test_worker "$g" & done
wait

# Antes do rerun SERIAL de TLE: os grupos ≥ 1 não são mais usados — libera todos p/ o agente
# (idempotente: quem já liberou na cauda só repete a linha) e re-pina o HARNESS no grupo 0 (o
# rerun herda a afinidade; o cage também recebe -C pelo CAGE_CPUS global).
if (( ${#CPU_GROUPS[@]} > 1 )); then
  for (( g=1; g<${#CPU_GROUPS[@]}; g++ )); do _release_group "$g"; done
  taskset -pc "${CPU_GROUPS[0]}" $$ >/dev/null 2>&1
fi
CAGE_CPUS="${CPU_GROUPS[0]:-}"

TLERERUN=${TLERERUN:=y}
# RERUN SÓ DO TLE PERTO DO TL (10/11/2026; bancada de 06–07/11: vizinhos pesados em memória no mesmo soquete
# inflam o tempo em até +64%, e uma solução correta perto do TL vira TLE por azar). O TLE cujo tempo cobrado ficou
# até TLERERUN_BAND × (TL + drift) roda de novo, em série no grupo 0, e o resultado do rerun é o que vale — o time não
# vê nada além do veredicto (silencioso). O TLE LONGE (laço infinito, morto no ETL, ou morto pela PAREDE no cpu) não
# repete mais: não é interferência, e o rerun custava o ETL inteiro de novo. Sem tempo medido = repete (o de sempre).
# O 1º rerun que CONFIRMA o TLE desliga os seguintes (TLERERUN=n), como antes: o custo fica limitado.
# Padrão 2,0; conf `TLERERUN_BAND=<x>` (número > 1) ou env `MOJ_TLE_RERUN_BAND` (vence) — inválido = 2,0.
TLERERUN_BAND="${MOJ_TLE_RERUN_BAND:-${TLERERUN_BAND:-2.0}}"
[[ "$TLERERUN_BAND" =~ ^[0-9]+\.?[0-9]*$ ]] && LC_ALL=C awk -v b="$TLERERUN_BAND" 'BEGIN{exit !(b > 1)}' || TLERERUN_BAND=2.0
# _tle_near <teste> -> rc 0 se o TLE desse teste ficou perto do TL (vale repetir). Usa o tempo cobrado (_judged_time).
# "Perto" = até TLERERUN_BAND × (TL + drift), e NUNCA menos que TL + drift + 1 s: o TL mínimo da calibração é 0,0335 s
# (1,35 × 0,01 + 0,02 — mais da metade dos TLs de C/C++), e só o múltiplo dava 0,07 s; um soluço de 80 ms (cache frio,
# vizinho) virava TLE definitivo, que o rerun de antes salvava (revisão de 10/11/2026). O morto no TETO (tempo ≥ ETL −
# 0,05: laço infinito, o SIGXCPU no relógio de CPU) nunca é perto, qualquer que seja o TL.
_tle_near() {
  local _JT="" _WALLKILL=0 _CPUSRC=""
  _judged_time "$1"
  (( _WALLKILL )) && return 1
  [[ "$_JT" =~ ^[0-9]+\.?[0-9]*$ ]] || return 0
  LC_ALL=C awk -v t="$_JT" -v tl="${TL[$LANGUAGE]:-0}" -v d="${TLDRIFT:-0}" -v b="$TLERERUN_BAND" -v e="${ETL:-0}" \
    'BEGIN{ if (tl + 0 <= 0) exit 0
            if (e + 0 > 0 && t + 0 >= e - 0.05) exit 1
            lim = b * (tl + d); f = tl + d + 1.0; if (f > lim) lim = f
            exit !(t + 0 <= lim) }'
}

declare -A VERDICT
[[ -e $workdirbase/log.verdictall ]] && source $workdirbase/log.verdictall

declare -A VERDICTORDER
VERDICTORDER[UE]=6
VERDICTORDER[MLE]=5
VERDICTORDER[TLE]=5
VERDICTORDER[RE]=4
VERDICTORDER[RE_NZEC]=4
VERDICTORDER[TMT]=3
VERDICTORDER[WA]=2
VERDICTORDER[AC]=1
VERDICTORDER[AC,PE]=1
SMALLRESP=AC

# O LAÇO FINAL NÃO CONFIA NO `.stop` DO POOL (26/10/2026). A parada do pool pode ser ESPÚRIA: o teste que a
# disparou (TLE por disputa de CPU entre os testes paralelos) passa no rerun serial logo abaixo. Antes, os
# testes que a parada deixou de fora viravam "INPUT NOT TESTED" e o veredicto saía "Unknown ERROR" — ou, com
# grupos (tests/score), um "Accepted" FALSO, com grupo pontuando sem ter rodado inteiro. Agora a regra de parada
# (_stops) é reaplicada em ordem, sobre os veredictos FINAIS (depois do rerun): enquanto nada a disparou, o teste
# que o pool não rodou roda AQUI, em série no grupo 0, sem rerun de TLE (a execução serial é a referência).
STOPPED=0
NOTTESTED=()
# a MESMA fila do pool (TESTS, já validada lá): no worst é a ordem do glob de sempre; no first, a canônica
for INPUT in "${TESTS[@]}"; do
  LOG "--------------------------------------------------------------------"
  FILE=$(basename $INPUT)
  LOG ""
  LOG "## Testfile: $FILE"
  LOG ""
  THISRERUN=0
  THISVERDICT=${VERDICT[$FILE]:-}
  if [[ -z "$THISVERDICT" && $STOPPED -eq 0 ]]; then
    LOG " - Not run by the parallel pass (its stop was not confirmed): running it now, serially"
    run-testinput "$INPUT"
    THISRERUN=1
    source $workdirbase/log.verdictall
    THISVERDICT="${VERDICT[$FILE]:-}"
  fi
  # ((RESPERRO++)) && continue NÃO pulava quando RESPERRO era 0: o post-increment vale 0 (falso) — o teste
  # seguia com veredicto vazio, contava duas vezes e logava uma linha EXECTIME vazia
  if [[ -z "$THISVERDICT" ]]; then
    LOG " - Can't find VERDICT for this FILE($INPUT)$( (( STOPPED )) && echo ' (not run: a previous test stopped the run)')"
    RESP="INPUT NOT TESTED"; RESPERRO=$((RESPERRO+1)); NOTTESTED+=("$FILE")
    continue
  fi

  if [[ "$THISVERDICT" == "TLE" && $THISRERUN -eq 0 ]]; then
    if [[ "$TLERERUN" == "y" ]] && ! _tle_near "$FILE"; then
	    LOG " - Rerun: not needed — this TLE is far from the time limit (over ${TLERERUN_BAND}x, or killed at the wall cap)"
    elif [[ "$TLERERUN" == "y" ]]; then
	    LOG " - Rerun: because got TLE near the time limit (within ${TLERERUN_BAND}x)"
	    run-testinput $INPUT
	    THISRERUN=1
      source $workdirbase/log.verdictall
      THISVERDICT="${VERDICT[$FILE]}"
      [[ "$THISVERDICT" == "TLE" ]] && TLERERUN=n
    else
	    LOG " - Rerun: It will not be RERUNNED because previous RERUN were TLE"
    fi
  fi
  _verdict_rc "$THISVERDICT"; _stops "$_RC" && STOPPED=1

  LOG ""
  LOG "### CAGE CONTROL DATA this is for Bruno to check"
  LOG "8<-------------------------8<------------------"
  for f in $workdirbase/$FILE-{stderr,log.cage-run,log.timelog,log.bwraptime,log.bwrapexitcode}; do
    wc -c "$f"|grep -q "^0 " && continue;
    [[ "$f" == "$workdirbase/$FILE-team_output" ]] && continue
    LOG "#### $(basename $f) ($(wc -c < "$f") bytes)"
    # EXCERTO, nunca o arquivo inteiro: um stderr de 79 MB/teste aqui era 79 MB numa variável
    # bash E no run-trace.log por teste (Maratona 29/08). O arquivo cheio segue no workdir.
    LOG "$(head -c 65536 "$f")"
  done
  LOG "8<-------------------------8<------------------"
  LOG "### END CAGE CONTROL DATA"
  LOG ""
  LOG ""

  _JT=""; _WALLKILL=0; _CPUSRC=""; _judged_time "$FILE"; EXECTIME="$_JT"
  # a fonte do CPU do julgamento: basta um teste sem o cgroup p/ o report dizer "timelog" (o mais fraco)
  [[ "$TL_CLOCK" == cpu && -n "$_CPUSRC" ]] && { [[ "$TL_CPU_SOURCE" == timelog || "$_CPUSRC" != cgroup ]] && TL_CPU_SOURCE=timelog || TL_CPU_SOURCE=cgroup; }
  LOG "EXECTIME $FILE $EXECTIME $THISVERDICT"
  LOG " - Execution Time: $EXECTIME"
  if [[ "$TL_CLOCK" == cpu ]]; then
    # linha PRÓPRIA (o calibreitor lê o resto da linha EXECTIME como veredicto): a parede, só p/ log/report
    LOG "WALLTIME $FILE $(_wall_of "$FILE")"
    LOG " - Execution Time is CPU time (source: ${_CPUSRC:-?}); wall clock: $(_wall_of "$FILE") (wall cap ${WALLCAP}s)$( (( _WALLKILL )) && echo ' — KILLED AT THE WALL CAP')"
  fi
  LOG " - Time Limit for this problem is: ${TL[$LANGUAGE]}"
  LOG " - Verdict for this output: $THISVERDICT"
  LOG ""

  [[ "$THISVERDICT" =~ "AC" ]] || ((RESPERRO++))
  [[ "$THISVERDICT" =~ "AC" ]] && ((CORRECT++))

  LOG "### CHECKING SOLUTION THIS IS USUALLY A DIFF OUTPUT"

  ((RESPERRO > 2 )) && [[ "$THISVERDICT" != "AC" ]] && [[ "$THISVERDICT" != "AC,PE" ]] && LOG " - Will NOT show DIFFS or Courtesy for MORE than 2 errors"
  ((RESPERRO <= 2 )) && [[ "$THISVERDICT" != "AC" ]] && [[ "$THISVERDICT" != "TMT" ]] && [[ "$THISVERDICT" != "TLE" ]] && [[ "$THISVERDICT" != "RE" ]] && LOG "$(< $workdirbase/$FILE-log.compare)"
  ((RESPERRO <= 2 )) && [[ "$THISVERDICT" != "AC,PE" ]] && [[ "$THISVERDICT" != "AC" ]] && [[ "$INPUT" =~ "sample" || "$INPUT" =~ "example" ]] && LOG "" && LOG "#### INPUT COURTESY [this is the raw input file]" && LOG "\`\`\`" && LOG "$(< $INPUT)" && LOG "\`\`\`" && LOG ""
  LOG ""
  ##ORDEM PIOR PARA MELHOR UE -> TLE -> RE -> TMT -> WA -> AC
  #LOG "SMALLRESP=$SMALLRESP"
  #LOG "THISVERDICT=$THISVERDICT"
  #LOG "${VERDICTORDER[$SMALLRESP]} , ${VERDICTORDER[$THISVERDICT]}"
  (( ${VERDICTORDER[$SMALLRESP]} < ${VERDICTORDER[$THISVERDICT]} )) && SMALLRESP=$THISVERDICT
  [[ -z "$FIRST_FAIL" && ! "$THISVERDICT" =~ "AC" ]] && { FIRST_FAIL="$FILE"; FIRST_FAIL_VERDICT="$THISVERDICT"; }
done
# regra first: vale o 1º que falhou na ordem (o pior segue no log, p/ quem audita)
if [[ "$VERDICT_RULE" == first && -n "$FIRST_FAIL" ]]; then
  [[ "$SMALLRESP" != "$FIRST_FAIL_VERDICT" ]] && LOG "  - Verdict rule first: $FIRST_FAIL_VERDICT (test $FIRST_FAIL) instead of the most severe, $SMALLRESP"
  SMALLRESP="$FIRST_FAIL_VERDICT"
fi

[[ "$SMALLRESP" =~ "AC" ]] && (( RESPERRO > 0 )) && SMALLRESP=UE

declare -A VERDICTFULLNAME
VERDICTFULLNAME[UE]="Unknown ERROR"
VERDICTFULLNAME[MLE]="Memory Limit Exceeded"
VERDICTFULLNAME[TLE]="Time Limit Exceeded"
VERDICTFULLNAME[RE]="Runtime Error"
VERDICTFULLNAME[RE_NZEC]="Possible Runtime Error, non-zero return"
VERDICTFULLNAME[TMT]="Runtime Error, signaled PPDI"
VERDICTFULLNAME[WA]="Wrong Answer"
VERDICTFULLNAME[AC]="Accepted"
VERDICTFULLNAME[AC,PE]="Accepted,PE"
((TOTALTIME=EPOCHSECONDS-STARTTIME))
LOG ""
LOG ""
LOG "# FINAL VERDICT"
LOG "  - Total build-and-test time: $TOTALTIME seconds"
LOG "  - $SMALLRESP - ${VERDICTFULLNAME[$SMALLRESP]}"
LOG "  - $CORRECT correct in $TOTALTESTS , $((CORRECT*100/TOTALTESTS))%"

FINALRESP="${VERDICTFULLNAME[$SMALLRESP]},$((CORRECT*100/TOTALTESTS))p"

# Veredicto CANÔNICO (sem score) + score estruturado, p/ o backend casar o auto-veredicto e o
# treino montar o resumo. O mapa colapsa variações de erro nos rótulos do vocabulário oficial.
declare -A VERDICTCANON=(
  [AC]="Accepted" [AC,PE]="Accepted" [WA]="Wrong Answer" [TLE]="Time Limit Exceeded"
  [MLE]="Memory Limit Exceeded" [RE]="Runtime Error" [RE_NZEC]="Runtime Error"
  [TMT]="Runtime Error" [UE]="Runtime Error" [CE]="Compilation Error" )
VERDICT_CANON="${VERDICTCANON[$SMALLRESP]:-${VERDICTFULLNAME[$SMALLRESP]}}"
SCORE=$(( TOTALTESTS>0 ? CORRECT*100/TOTALTESTS : 0 )); SCORE_MAX=100; SCORE_KIND=tests
SCORE_GROUPS=""

# Pontuação por grupos (subtasks): se o problema traz um scripts/summary.sh próprio,
# usa o dele (compat com os problemas OBI legados); senão, se há tests/score, usa o
# scorer canônico genérico. Qualquer um sobrescreve FINALRESP com a soma dos grupos.
SUMMARY=$PROBLEMTEMPLATEDIR/scripts/summary.sh
if [[ -e "$SUMMARY" ]]; then
  source "$SUMMARY"
elif [[ -e "$PROBLEMTEMPLATEDIR/tests/score" ]]; then
  source "$SELFDIR/score-summary.sh"
fi

gen_report normal

echo $FINALRESP
exit 0

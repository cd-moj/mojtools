#!/bin/bash
# mojtools/interactive/prep.sh — PREP do PROBLEMA INTERATIVO: materializa o ÁRBITRO
# executável em $1/arbitro (o $workdir, que a jaula monta RO em /tmp/dir na execução).
#
# É a FONTE ÚNICA: o pacote NÃO carrega uma cópia disto — carrega um STUB
# (interactive/prep-stub.sh, instalado como scripts/c/prep.sh) que faz `source` deste
# arquivo. Bug aqui = conserto em um lugar só, não em cada pacote já empacotado.
#
# É SOURCED pelo build-and-test NO HOST (antes da compilação), com $1 = workdir e
# $PROBLEMTEMPLATEDIR no ambiente — por isso NUNCA usar exit (só return). O árbitro vem de
# scripts/arbitro.{cpp,cc,py,sh} (o primeiro que existir) ou de um scripts/arbitro pronto.
# C++ é compilado com -static (o binário roda DENTRO do rootfs da jaula) e cacheado FORA de
# scripts/ ($pkg/.arbitro-cache — não entra no tl-checksum; o FONTE entra, então mudar o
# árbitro recalibra e o hash novo recompila). Sem g++ no host — o caso NORMAL num juiz, que
# só tem compilador na rootfs — ou com um que não faz binário estático (Fedora sem glibc-static),
# cai p/ o g++ do CAGE_ROOT via bwrap.
#
# TESTLIB (31/12/2026): fonte com `#include "testlib.h"` compila contra a testlib vendorada (testlib/testlib.h; um
# scripts/testlib.h do pacote tem precedência, como no checker) e entra como $1/arbitro.bin, com o testlib-adapter.sh
# em $1/arbitro traduzindo argumentos e exit codes. Sem o include, tudo como antes (inclusive a chave do cache).

# CONTEXTO DO JOGADOR (31/12/2026): o build-and-test passa em IA_DIR uma pasta FORA do workdir. Se o driver do pacote é uma
# cópia do nosso (run.sh.versoes), o árbitro vai para lá, junto do `jogador` (jogador.c, que prende o programa do aluno ao
# que é dele), e IA_RUN diz ao build-and-test que rode o run.sh DAQUI, com a pasta montada na jaula dos testes em /tmp/moj.
# Driver editado pelo autor, ou ninguém passou IA_DIR (o smoke do instalador): $1/arbitro, como sempre.

_ia_pkg="$PROBLEMTEMPLATEDIR"
_ia_mt="${MOJTOOLS_DIR:-$PWD}"
_ia_dst="$1/arbitro"
_ia_ok=0
IA_RUN=""
if [[ -n "${IA_DIR:-}" && -f "${PROBLEMLANGUAGEDIR:-}/run.sh" ]] \
   && grep -q "^$(sha256sum < "$PROBLEMLANGUAGEDIR/run.sh" | cut -d' ' -f1) " "$_ia_mt/interactive/run.sh.versoes"; then
  mkdir -p "$IA_DIR" && IA_RUN="$_ia_mt/interactive/run.sh" && _ia_dst="$IA_DIR/arbitro"
elif [[ -n "${IA_DIR:-}" ]]; then
  echo "interactive/prep: AVISO: o run.sh deste pacote foi editado pelo autor: roda como está, sem o contexto do jogador" >&2
fi

_ia_src=""
for _ia_e in cpp cc cxx c++; do [[ -f "$_ia_pkg/scripts/arbitro.$_ia_e" ]] && { _ia_src="$_ia_pkg/scripts/arbitro.$_ia_e"; break; }; done
if [[ -n "$_ia_src" ]]; then
  _ia_cache="$_ia_pkg/.arbitro-cache"
  # cassert/cstring/cstdint: o <bits/stdc++.h> do gcc >= 15 não os puxa mais (ver testlib/checker-bridge.sh). Os dois -D
  # dão exit próprio ao fim inesperado da entrada (8) e ao _pc (50+, que sem isso sairia 0 = ok no _pc(0)).
  # _ia_sed: na 0.9.40 (a vendorada) o registerInteraction procura um BOM no stdin, isto é, espera o JOGADOR falar: todo
  # interactor que fala primeiro travava (TLE). É o conserto do upstream (issue #160, PR #161) aplicado à cópia que só o
  # árbitro usa: na testlib vendorada ele recompilaria todos os checkers e mudaria os validadores. Numa testlib já
  # consertada não casa com nada. Por causa dela o fonte também compila de uma cópia: o include com aspas acha primeiro o
  # testlib.h da pasta do fonte. A segunda edição deixa <report-file>.eof quando o quitf roda depois do fim da entrada: é
  # como o adaptador sabe que o jogador já tinha saído, também num quitf(_ok).
  _ia_tl=""; _ia_fl=(); _ia_cp="$_ia_src"; _ia_cpin=/tmp/arbitro.cpp
  _ia_sed='/^void InStream::init(std::FILE/,/^}/{/^[[:space:]]*skipBom();/d}
/^\(NORETURN \)\{0,1\}void InStream::quit(TResult/{:q
/{/!{N;bq
}
s/{/{ if (testlibMode == _interactor \&\& resultName != "" \&\& feof(stdin)) { FILE *e = fopen((resultName + ".eof").c_str(), "w"); if (e) fclose(e); }/
}'
  if LC_ALL=C grep -qE $'^(\xef\xbb\xbf)?[[:space:]]*#[[:space:]]*include[[:space:]]*["<]testlib\\.h[">]' "$_ia_src"; then
    _ia_tl="$_ia_pkg/scripts/testlib.h"
    [[ -f "$_ia_tl" ]] || _ia_tl="$_ia_mt/testlib/testlib.h"
    _ia_fl=(-include cassert -include cstring -include cstdint -DENABLE_UNEXPECTED_EOF -DPC_BASE_EXIT_CODE=50)
    _ia_cp="$_ia_cache/src/arbitro.cpp"; _ia_cpin=/tmp/out/src/arbitro.cpp
  fi
  # a chave do cache inclui o COMPILADOR que vai compilar: num juiz não há g++ no host
  # (`g++ --version` vazio) e, sem a rootfs na chave, o binário sobreviveria a uma troca dela.
  _ia_cc=""
  [[ -n "${CAGE_ROOT:-}" && -x "$CAGE_ROOT/usr/bin/g++" ]] \
    && _ia_cc="$CAGE_ROOT $(stat -c %Y "$CAGE_ROOT/usr/bin/g++" 2>/dev/null)"
  _ia_hash="$(cat "$_ia_src" <(g++ --version 2>/dev/null || true) <(printf '%s\n' "$_ia_cc") \
              ${_ia_tl:+"$_ia_tl"} <(printf '%s' "${_ia_fl[*]}${_ia_tl:+$_ia_sed}") \
              2>/dev/null | sha256sum | cut -c1-16)"
  _ia_bin="$_ia_cache/arbitro.$_ia_hash"
  if [[ ! -x "$_ia_bin" ]]; then
    mkdir -p "$_ia_cache" 2>/dev/null
    # LOCK (fd local ao bloco): vários slots do juiz caem aqui juntos na 1ª submissão; sem
    # trava, um apagaria (find -delete) o binário que o outro acabou de gravar.
    {
      flock 9 2>/dev/null || true
      if [[ ! -x "$_ia_bin" ]]; then                    # outro slot pode ter compilado
        find "$_ia_cache" -maxdepth 1 -name 'arbitro.*' -delete 2>/dev/null
        if [[ -n "$_ia_tl" ]]; then
          mkdir -p "$_ia_cache/src" && cp -f "$_ia_src" "$_ia_cp" && sed "$_ia_sed" "$_ia_tl" > "$_ia_cache/src/testlib.h"
          grep -qF '".eof"' "$_ia_cache/src/testlib.h" \
            || echo "interactive/prep: AVISO: não achei o InStream::quit no scripts/testlib.h: sem a marca de fim da entrada, um jogador que morre pode receber o quitf do árbitro em vez de RTE. Tire o testlib.h do pacote para usar o do mojtools" >&2
        fi
        : > "$_ia_cache/compile.log"
        if command -v g++ >/dev/null 2>&1; then
          # LC_ALL=C: a mensagem do ld é traduzida, e é por ela que se sabe que falta a lib estática
          LC_ALL=C g++ -O2 -std=gnu++17 "${_ia_fl[@]}" ${_ia_tl:+-I "${_ia_cp%/*}"} -static -o "$_ia_cache/arbitro.new" "$_ia_cp" 2> "$_ia_cache/compile.log"
          _ia_semlib=0; grep -q 'cannot find -l' "$_ia_cache/compile.log" && _ia_semlib=1
        else _ia_semlib=2; fi
        if (( _ia_semlib )) && [[ -n "$_ia_cc" ]] && command -v bwrap >/dev/null 2>&1; then
          # TUDO entra SOB /tmp (o --tmpfs). A rootfs é montada READ-ONLY em /; bindar um
          # caminho do host lá dentro faz o bwrap tentar CRIAR o ponto de montagem na raiz RO
          # ("Can't mkdir parents for /…: Read-only file system") => árbitro não compila =>
          # UE em todo teste. É o mesmo padrão do cage-run.sh.
          bwrap --die-with-parent --ro-bind "$CAGE_ROOT" / --dev /dev --proc /proc --tmpfs /tmp \
                --setenv TMPDIR /tmp \
                --ro-bind "$_ia_src" /tmp/arbitro.cpp --bind "$_ia_cache" /tmp/out --chdir /tmp \
                /usr/bin/g++ -O2 -std=gnu++17 "${_ia_fl[@]}" ${_ia_tl:+-I "${_ia_cpin%/*}"} -static -o /tmp/out/arbitro.new "$_ia_cpin" \
                2> "$_ia_cache/compile.log"
        elif (( _ia_semlib == 1 )); then
          echo "interactive/prep: o g++ desta máquina não faz binário estático: instale a libc e a libstdc++ estáticas (Fedora: glibc-static libstdc++-static), ou aponte CAGE_ROOT para uma rootfs com g++" >&2
        elif (( _ia_semlib == 2 )); then
          echo "interactive/prep: nenhum g++ p/ compilar o árbitro (host sem g++ e sem CAGE_ROOT com toolchain)" >&2
        fi
        [[ -x "$_ia_cache/arbitro.new" ]] && mv -f "$_ia_cache/arbitro.new" "$_ia_bin"
        [[ -x "$_ia_bin" ]] || { echo "interactive/prep: FALHA ao compilar o árbitro:" >&2; cat "$_ia_cache/compile.log" >&2 2>/dev/null; }
      fi
    } 9>"$_ia_cache/.lock"
  fi
  if [[ -x "$_ia_bin" && -n "$_ia_tl" ]]; then
    cp -f "$_ia_bin" "$_ia_dst.bin" && cp -f "$_ia_mt/interactive/testlib-adapter.sh" "$_ia_dst" \
      && chmod +x "$_ia_dst.bin" "$_ia_dst" && _ia_ok=1
  elif [[ -x "$_ia_bin" ]]; then
    cp -f "$_ia_bin" "$_ia_dst" && chmod +x "$_ia_dst" && _ia_ok=1
  fi
elif [[ -f "$_ia_pkg/scripts/arbitro.py" ]]; then
  if head -1 "$_ia_pkg/scripts/arbitro.py" | grep -q '^#!'; then
    cp -f "$_ia_pkg/scripts/arbitro.py" "$_ia_dst"
  else
    { echo '#!/usr/bin/env python3'; cat "$_ia_pkg/scripts/arbitro.py"; } > "$_ia_dst"
  fi
  chmod +x "$_ia_dst" && _ia_ok=1
elif [[ -f "$_ia_pkg/scripts/arbitro.sh" ]]; then
  if head -1 "$_ia_pkg/scripts/arbitro.sh" | grep -q '^#!'; then
    cp -f "$_ia_pkg/scripts/arbitro.sh" "$_ia_dst"
  else
    { echo '#!/bin/bash'; cat "$_ia_pkg/scripts/arbitro.sh"; } > "$_ia_dst"
  fi
  chmod +x "$_ia_dst" && _ia_ok=1
elif [[ -x "$_ia_pkg/scripts/arbitro" ]]; then
  cp -f "$_ia_pkg/scripts/arbitro" "$_ia_dst" && chmod +x "$_ia_dst" && _ia_ok=1
fi

# o `jogador`: C estático (na rootfs, como o árbitro), no mesmo cache. Sem rootfs a jaula é a do host e o dinâmico serve
if [[ -n "$IA_RUN" ]]; then
  _ia_cache="$_ia_pkg/.arbitro-cache"; _ia_src="$_ia_mt/interactive/jogador.c"; _ia_cc=""
  [[ -n "${CAGE_ROOT:-}" && -x "$CAGE_ROOT/usr/bin/g++" ]] \
    && _ia_cc="$CAGE_ROOT $(stat -c %Y "$CAGE_ROOT/usr/bin/g++" 2>/dev/null)"
  _ia_bin="$_ia_cache/jogador.$(cat "$_ia_src" <(printf '%s\n' "$_ia_cc") | sha256sum | cut -c1-16)"
  if [[ ! -x "$_ia_bin" ]]; then
    mkdir -p "$_ia_cache" 2>/dev/null
    {
      flock 9 2>/dev/null || true
      if [[ ! -x "$_ia_bin" ]]; then
        find "$_ia_cache" -maxdepth 1 -name 'jogador.*' -delete 2>/dev/null
        if [[ -n "$_ia_cc" ]] && command -v bwrap >/dev/null 2>&1; then
          bwrap --die-with-parent --ro-bind "$CAGE_ROOT" / --dev /dev --proc /proc --tmpfs /tmp --setenv TMPDIR /tmp \
                --ro-bind "$_ia_src" /tmp/jogador.c --bind "$_ia_cache" /tmp/out --chdir /tmp \
                /usr/bin/g++ -x c -O2 -static -o /tmp/out/jogador.new /tmp/jogador.c
        else
          g++ -x c -O2 -static -o "$_ia_cache/jogador.new" "$_ia_src" 2>/dev/null \
            || g++ -x c -O2 -o "$_ia_cache/jogador.new" "$_ia_src"
        fi 2> "$_ia_cache/jogador.log"
        [[ -x "$_ia_cache/jogador.new" ]] && mv -f "$_ia_cache/jogador.new" "$_ia_bin"
      fi
    } 9>"$_ia_cache/.lock"
  fi
  if ! { [[ -x "$_ia_bin" ]] && cp -f "$_ia_bin" "$IA_DIR/jogador"; }; then
    echo "interactive/prep: AVISO: o jogador.c não compilou: o jogador roda sem o contexto dele" >&2
    cat "$_ia_cache/jogador.log" >&2 2>/dev/null
  fi
fi

# sem árbitro, o run.sh interativo não tem o que rodar -> /tmp/out vazio -> UE (visível)
(( _ia_ok )) || echo "interactive/prep: árbitro NÃO materializado (scripts/arbitro.{cpp,py,sh} ausente ou falhou)" >&2
unset _ia_mt _ia_pkg _ia_dst _ia_src _ia_cache _ia_cc _ia_hash _ia_bin _ia_ok _ia_tl _ia_fl _ia_cp _ia_cpin _ia_sed _ia_semlib

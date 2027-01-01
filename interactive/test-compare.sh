#!/bin/bash
# interactive/test-compare.sh — o interactive/compare.sh lê o RESULTADO como bytes: a última linha decide o veredicto em
# qualquer codificação e em qualquer idioma do host (31/12/2026). `make test-interactive-compare`.
set -u
HERE="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
W="$(mktemp -d)"; trap 'rm -rf "${W:?}"' EXIT
pass=0; fail=0
# t <rc esperado> <rótulo> <conteúdo, no formato do printf>
t(){ local rc; printf "$3" > "$W/out"; bash "$HERE/compare.sh" "$W/out" /dev/null /dev/null > "$W/msg" 2>&1; rc=$?
  if (( rc == $1 )); then echo "  ok: [$L] $2"; ((pass++)); else echo "  FAIL: [$L] $2 :: rc=$rc $(head -c 80 "$W/msg")"; ((fail++)); fi; }
unset LC_ALL
for L in C $(locale -a 2>/dev/null | grep -iE '^(C|en_US|pt_BR)\.utf-?8$'); do
  export LANG="$L"
  t 4  "score"                                '10\n'
  t 4  "texto acentuado em UTF-8"             'ok é isso\n'
  t 6  "WRONG"                                'log\nWRONG motivo\n'
  t 6  "WRONG EOF, de um driver que não o trata" 'WRONG EOF motivo\n'
  t 6  "WRONG acentuado em UTF-8"             "WRONG não é número\n"
  t 6  "WRONG com byte que não é UTF-8"       "WRONG veio '1\376'\n"
  t 6  "WRONG com byte nulo"                  "WRONG veio '1\000'\n"
  t 6  "byte que não é UTF-8 antes do WRONG"  "log \376\nWRONG motivo\n"
  t 6  "WRONG sem quebra de linha no fim"     'WRONG motivo'
  t 13 "vazio"                                ''
done
if (( EUID != 0 )); then
  echo 10 > "$W/fechado"; chmod 200 "$W/fechado"; bash "$HERE/compare.sh" "$W/fechado" /dev/null /dev/null >/dev/null 2>&1; rc=$?
  if (( rc == 13 )); then echo "  ok: não dá para ler -> UE"; ((pass++)); else echo "  FAIL: não dá para ler :: rc=$rc"; ((fail++)); fi
fi
echo; echo "passed=$pass failed=$fail"; (( fail == 0 ))

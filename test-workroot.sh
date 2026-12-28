#!/bin/bash
# test-workroot.sh — os scripts que rodam no SERVIDOR acham contests/, run/ e moj-problems/ pela POSIÇÃO do mojtools
# (MOJ_WORKROOT = o diretório que o contém), nunca por um caminho de máquina no código (28/12/2026). Copia os scripts
# para outro workspace e os roda SEM variável nenhuma no ambiente: tudo tem de sair lá. Sem jaula. `make test-workroot`.
set -u
MT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
W="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: $(tail -c 300 "$W/log" 2>/dev/null)"; ((fail++)); fi; }
mkdir -p "$W/mojtools" "$W/contests/treino/var" "$W/run"
( cd "$MT" && tar -c --exclude=./.git --exclude=./lang-test --exclude=./sysroot . ) | tar -x -C "$W/mojtools"
P="$W/moj-problems/org/prob"; mkdir -p "$P"/{docs,tests/input,tests/output,sols/good}
printf 'Leia.\n\n## Entrada\n\nx\n\n## Saída\n\ny\n' > "$P/docs/enunciado.md"; echo CALIBRATIONTL=5 > "$P/conf"; echo autor > "$P/author"
echo 1 > "$P/tests/input/sample1"; echo 1 > "$P/tests/output/sample1"; echo 'int main(){}' > "$P/sols/good/a.c"
printf '{"owner":"ana","public":true,"display_title":"Prob"}\n' > "$P/.moj-meta.json"
git -C "$P" init -q && git -C "$P" add -A && git -C "$P" -c user.name=t -c user.email=t@t commit -qm x
limpo(){ env -i PATH="$PATH" HOME="$W" LC_ALL=C.UTF-8 "$@" >"$W/log" 2>&1; }

limpo bash "$W/mojtools/gen-problem-owners.sh"
ck "gen-problem-owners: lê moj-problems/ e escreve em contests/"  'jq -e ".[\"org#prob\"].owner == \"ana\" or ([.. | .owner? // empty] | index(\"ana\") != null)" "$W/contests/treino/var/problem-owners.json" >/dev/null 2>&1'
limpo VALIDATE_RUN_SOLS=0 bash "$W/mojtools/validate-problem.sh" "$P"
ck "validate-problem: relatório em run/validation/"               '[[ -n "$(find "$W/run/validation" -name "*.json" 2>/dev/null)" ]]'
limpo bash "$W/mojtools/gen-problem-json.sh" "$P"
ck "gen-problem-json: índice em contests/treino/var/"             '[[ -n "$(find "$W/contests/treino/var" -path "*jsons*" -name "*prob.json" 2>/dev/null)" ]]'
eu="/home/""ribas"
ck "nenhum caminho da máquina de quem programa no código"         '[[ -z "$(cd "$MT" && grep -rlI --exclude-dir=.git "$eu" . | tee "$W/log")" ]]'
echo "RESULT: $pass passed, $fail failed"; (( fail == 0 ))

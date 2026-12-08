#!/bin/bash
# test-dir-tests.sh — TESTE COM ENTRADA EM DIRETÓRIO (tests/input/<nome>/ com vários arquivos + tests/output/<nome>, lido
# pelo run.sh próprio do pacote; compiladores#analisador-*-pddl e os *-sas, 08/12/2026). O juiz sempre os julgou (passa o
# caminho ao run.sh); as ferramentas é que os viam errado. Garante, rodando os scripts REAIS num pacote temporário:
#   · validate-problem.sh: o par entrada-diretório × saída vale (antes: "sem par: out:<nome>" e o pacote reprovava);
#     saída sem entrada nenhuma segue reprovando;
#   · gen-problem-json.sh: `tests` conta o diretório como teste (antes dava 0 — e o checklist da prova o lê);
#   · tl-checksum.sh: mudar um arquivo DENTRO do diretório muda o carimbo (recalibra).
# Opcional: MOJ_DIRTEST_PKG=<pacote real> roda o validate também nele (ex.: a cópia do analisador-lexico-pddl).
set -u
MT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
export CONTESTSDIR="$W/c" RUNDIR="$W/run" VALIDATE_RUN_SOLS=0 LC_ALL=C MOJ_TL_STORE="$W/run/tl"
mkdir -p "$CONTESTSDIR/treino/var/jsons" "$RUNDIR" "$MOJ_TL_STORE"
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: ${3:-}"; ((fail++)); fi; }
P="$W/repo/pd"
mkdir -p "$P/docs" "$P/tests/input" "$P/tests/output" "$P/sols/good" "$P/scripts/c"
printf '# PD\n\nLeia.\n\n## Entrada\n\nx\n\n## Saída\n\ny\n' > "$P/docs/enunciado.md"; printf 'CALIBRATIONTL=5\nSAMPLE=no\n' > "$P/conf"
for t in fga mprime; do mkdir -p "$P/tests/input/$t"; printf '(domain %s)\n' $t > "$P/tests/input/$t/domain.pddl"
  printf '(problem %s)\n' $t > "$P/tests/input/$t/problem.pddl"; printf 'saida %s\n' $t > "$P/tests/output/$t"; done
echo 1 > "$P/tests/input/t3"; echo 1 > "$P/tests/output/t3"
printf '#!/bin/bash\ncat "$1"/*.pddl\n' > "$P/scripts/c/run.sh"; chmod +x "$P/scripts/c/run.sh"
echo autor > "$P/author"; echo 'int main(){}' > "$P/sols/good/a.c"
R="$W/run/validation/x.json"
val(){ rm -f "$RUNDIR"/validation/*.json; bash "$MT/validate-problem.sh" "$1" x >/dev/null 2>&1; }
chk(){ jq -r --arg n "$1" '.checks[] | select(.name == $n) | "\(.ok)|\(.detail // "")"' "$R" 2>/dev/null; }

echo "== validate-problem: pares =="
val "$P"; r="$(chk tests_paired)"
ck "entrada em diretório + saída = par (3 pares)" '[[ "$r" == "true|3 par(es)" ]]' "$r"
printf 'x\n' > "$P/tests/output/orfao"; val "$P"; r="$(chk tests_paired)"
ck "saída SEM entrada nenhuma segue reprovando" '[[ "$r" == "false|sem par: out:orfao " ]]' "$r"
rm -f "$P/tests/output/orfao"

echo "== gen-problem-json: nº de testes =="
bash "$MT/gen-problem-json.sh" "$P" >/dev/null 2>"$W/gpj.err"
J="$(ls "$CONTESTSDIR"/treino/var/jsons*/*pd.json 2>/dev/null | head -1)"
ck "tests = 3 (os dois diretórios + o arquivo)" '[[ "$(jq -r .tests "$J" 2>/dev/null)" == 3 ]]' "$(jq -c .tests "$J" 2>&1) $(head -c 200 "$W/gpj.err")"

echo "== tl-checksum: o conteúdo do diretório entra =="
c0="$(bash "$MT/tl-checksum.sh" "$P" 2>/dev/null)"
printf '(domain fga mudou)\n' > "$P/tests/input/fga/domain.pddl"
c1="$(bash "$MT/tl-checksum.sh" "$P" 2>/dev/null)"
ck "mudar um arquivo dentro do diretório muda o carimbo" '[[ -n "$c0" && "$c0" != "$c1" ]]' "$c0 / $c1"

if [[ -n "${MOJ_DIRTEST_PKG:-}" && -d "${MOJ_DIRTEST_PKG}/tests/input" ]]; then
  echo "== pacote real: $MOJ_DIRTEST_PKG =="
  cp -a "$MOJ_DIRTEST_PKG" "$W/repo/real"; val "$W/repo/real"; r="$(chk tests_paired)"
  ck "tests_paired passa no pacote real ($r)" '[[ "$r" == true\|* ]]' "$r"
fi

echo "RESULT: $pass passed, $fail failed"
(( fail == 0 ))

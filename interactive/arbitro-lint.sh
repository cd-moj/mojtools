#!/bin/bash
# mojtools/interactive/arbitro-lint.sh <arbitro.cpp> — o que um interactor do Polygon usa e o MOJ não tem. Um código por
# linha, nada se está tudo certo. Lido pelo install-interactive.sh (na máquina do autor) e pelo validate-problem.sh (no
# servidor, que é por onde passa também o pacote montado no editor web).
#   tout-sem-reprovar  escreve em `tout` e não tem nenhum _wa/_pe: no Polygon quem reprovava era o checker
#   tout               escreve em `tout`, que aqui é descartado
#   ans                lê a resposta do júri, que não entra na jaula
src="$(sed 's,//.*,,' "${1:?uso: arbitro-lint.sh <arbitro.cpp>}")" || exit 1
grep -q registerInteraction <<<"$src" || exit 0
if grep -qE '(^|[^A-Za-z0-9_.])tout[[:space:]]*(<<|\.)' <<<"$src"; then
  if grep -qE '(^|[^A-Za-z0-9_])_(wa|pe)([^A-Za-z0-9_]|$)' <<<"$src"; then echo tout; else echo tout-sem-reprovar; fi
fi
grep -qE '(^|[^A-Za-z0-9_.])ans\.(read|eof|seek|skip|next|cur)' <<<"$src" && echo ans
exit 0

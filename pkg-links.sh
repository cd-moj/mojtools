#!/bin/bash
# pkg-links.sh <pasta> — os links simbólicos de um pacote RECEBIDO que apontam para fora dele, um por linha; rc 1 = há algum (28/12/2026).
# Pacote é texto de autor aberto pelo servidor: um link só vale se o alvo, resolvido, fica dentro do próprio pacote (é o caso de `scripts/cpp -> c`).
# Quem recebe (upload do cdmoj, kattis/import.sh) confere ANTES de ler ou copiar qualquer coisa. O `.git` do envio nunca é aproveitado.
root="$(realpath -e -- "${1:?uso: pkg-links.sh <pasta>}")" || exit 2
bad=0
while IFS= read -r -d '' l; do
  t="$(realpath -m -- "$l")"
  [[ "$t" == "$root"/* ]] || { printf '%s\n' "${l#"$root"/}"; bad=1; }
done < <(find "$root" -name .git -prune -o -type l -print0)
exit "$bad"

# confine.sh (sourceável) — o prefixo que prende um conversor à pasta de trabalho dele (confine.py, 28/12/2026).
# Todo programa que ABRE arquivo de autor, competidor ou admin roda por aqui, no servidor e no juiz:
#   "${CONFINE[@]}" --rw "$pasta" -- soffice …        timeout 60 "${CONFINE[@]}" --ro "$pdf" -- pdfinfo "$pdf"
#   "${CONFINE[@]}" -- magick png:- -resize 100 png:- < entrada > saida      (só stdin/stdout: nenhuma pasta)
# É um array, e não função, para caber depois do `timeout` e do `xargs`. Regras e limites: o cabeçalho do confine.py.
_CONFINE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
CONFINE=(python3 -I "$_CONFINE_DIR/confine.py")
# sem python3 (máquina de autor): pula as opções e roda direto. No servidor (MOJ_CONFINE=must) não: o comando falha.
[[ "${MOJ_CONFINE:-}" == must ]] || command -v python3 >/dev/null 2>&1 \
  || CONFINE=(sh -c 'while [ $# -gt 0 ] && [ "$1" != -- ]; do shift; done; shift; exec "$@"' confine)

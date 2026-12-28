# safe-html.sh (sourceável) — o ÚNICO jeito de transformar texto de autor em HTML com o pandoc (28/12/2026): leitura em `--sandbox`, saída pelo
# html-safe.lua (a lista do que é permitido) e nenhuma figura aberta fora da lista. Quem usa: render-statement.sh, statement-langs.sh (nota de
# exemplo) e, no cdmoj, o render_markdown_html (notícias, documentos da prova, resolução).
#
# safe_html_pandoc <embed|link> <pasta das figuras ou ""> <args do pandoc…>   (texto no stdin ou por arquivo; HTML no stdout; rc do pandoc)
_SAFE_HTML_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
safe_html_pandoc(){
  local mode="$1" dir="$2" l rc; shift 2
  l="$(mktemp)" || return 1
  # arquivo REGULAR, com extensão de imagem, dentro da pasta (o find não segue link simbólico; a própria pasta também não pode ser um)
  [[ -n "$dir" && -d "$dir" && ! -L "$dir" ]] && find "$dir" -maxdepth 4 -type f \
    \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.gif' -o -iname '*.svg' -o -iname '*.webp' \) -printf '%P\n' > "$l" 2>/dev/null
  MOJ_HTML_IMG="$mode" MOJ_HTML_IMGDIR="$dir" MOJ_HTML_IMGLIST="$l" \
    pandoc --sandbox -t html5 --mathml "$@" --lua-filter="$_SAFE_HTML_DIR/html-safe.lua" 2>/dev/null; rc=$?
  rm -f "$l"; return "$rc"
}

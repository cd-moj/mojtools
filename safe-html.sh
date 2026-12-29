# safe-html.sh (sourceável) — o ÚNICO jeito de transformar texto de autor em HTML com o pandoc (28/12/2026): leitura em `--sandbox`, saída pelo
# html-safe.lua (a lista do que é permitido) e nenhuma figura aberta fora da lista. Quem usa: render-statement.sh, statement-langs.sh (nota de
# exemplo) e, no cdmoj, o render_markdown_html (notícias, documentos da prova, resolução).
#
# safe_html_pandoc <embed|link> <pasta das figuras ou ""> <args do pandoc…>   (texto no stdin ou por arquivo; HTML no stdout; rc do pandoc)
# O pandoc e tudo o que ele chama (dot, base64, fetch-image.py) rodam presos (confine.sh): só leem o texto, a pasta das figuras e a lista.
_SAFE_HTML_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
source "$_SAFE_HTML_DIR/confine.sh"
safe_html_pandoc(){
  local mode="$1" dir="$2" l rc a; shift 2
  local -a c=()
  l="$(mktemp)" || return 1
  # arquivo REGULAR, com extensão de imagem, dentro da pasta (o find não segue link simbólico; a própria pasta também não pode ser um)
  [[ -n "$dir" && -d "$dir" && ! -L "$dir" ]] && find "$dir" -maxdepth 16 -type f \
    \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.gif' -o -iname '*.svg' -o -iname '*.webp' \) -printf '%P\n' > "$l" 2>/dev/null
  # rede só no modo que baixa a figura de link; dos argumentos, os que são arquivo (o texto, um filtro) entram para leitura
  [[ "$mode" == embed ]] && c+=(--net)
  for a in "$dir" "$l" "$@"; do a="${a#--lua-filter=}"; [[ -n "$a" && -e "$a" ]] && c+=(--ro "$a"); done
  MOJ_HTML_IMG="$mode" MOJ_HTML_IMGDIR="$dir" MOJ_HTML_IMGLIST="$l" \
    "${CONFINE[@]}" "${c[@]}" -- pandoc --sandbox -t html5 --mathml "$@" --lua-filter="$_SAFE_HTML_DIR/html-safe.lua" 2>/dev/null; rc=$?
  rm -f "$l"; return "$rc"
}

# safe_html_ready <arquivo.html> [args do pandoc…] — a PÁGINA HTML já pronta (o enunciado que o admin do contest envia, o que veio num contest
# exportado) pela mesma lista. Vale o corpo dela: cabeçalho, folha de estilo e script saem inteiros, e a etiqueta fora da lista some com o
# conteúdo mantido. Quem garante a saída é o html-safe.lua; o recorte abaixo só evita que o miolo de um <style> apareça como texto. Figura:
# embutida (`data:`) ou da rede, nunca de uma pasta.
safe_html_ready(){
  local src="$1"; shift
  python3 -I -c '
import re, sys
s = open(sys.argv[1], encoding="utf-8", errors="replace").read().replace("\x00", "").lstrip("\ufeff")
s = re.sub(r"<!--.*?-->", "", s, flags=re.S)
s = re.sub(r"<(script|style|head|noscript|template)\b[^>]*>.*?</\1\s*>", "", s, flags=re.S | re.I)
s = re.sub(r"<!doctype[^>]*>", "", s, flags=re.I)
m = re.search(r"<body\b[^>]*>", s, re.I)
if m: s = s[m.end():]
s = re.split(r"</body\s*>", s, flags=re.I)[0]
f = "`" * max([2] + [len(x) for x in re.findall(r"`+", s)]) + "`"
sys.stdout.write(f + "{=html}\n" + s + "\n" + f + "\n")' "$src" 2>/dev/null \
    | MOJ_HTML_READY=1 safe_html_pandoc embed "" -f markdown --preserve-tabs "$@"
}

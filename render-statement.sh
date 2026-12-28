#!/bin/bash
# render-statement.sh <enunciado-file> [fmt=md] [examples-html-file] [title] [lang=pt] -> HTML completo no stdout.
#
# FONTE ÚNICA de renderização do enunciado: o MESMO que o "Pré-visualizar" do editor
# (handlers/problems/preview.sh) usa. Pandoc standalone — NÃO depende do Makefile nem do
# scaffolding (.pandocfilters/pandoc.css) de cada repositório, então funciona igual para
# problemas legados e para os criados no Gitea. "O que você pré-visualiza é o que o aluno vê."
#
# O TÍTULO vem do CAMPO (não do "% Título" do markdown): injeta um <h1> no topo do body e remove
# um bloco "% ..." legado do início do fonte. Injeta os exemplos (HTML pronto, num arquivo) antes
# de </body> e um CSS limpo. Usado por preview.sh, gen-problem-json.sh e validate-problem.sh.
# O 5º argumento é o IDIOMA do enunciado (pt|en|es, ver statement-langs.sh): só ajusta o
# `<html lang="…">` — a tradução mora em docs/enunciado.<lang>.md e os rótulos dos exemplos vêm
# prontos no HTML dos exemplos. Um renderizador só, para todos os idiomas.
# fmt = md | org | tex | html (página HTML já pronta: o enunciado que o admin do contest envia; vale o corpo dela, pela mesma lista).
set -u
# dir deste script — p/ achar o lua-filter dos grafos (graphviz.lua, ver docs/enunciado-grafos.md)
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || SELF="."
src="${1:?uso: render-statement.sh <enunciado> [fmt] [examples-html-file] [title] [lang]}"
fmt="${2:-md}"; exf="${3:-}"; title="${4:-}"; lang="${5:-pt}"
case "$lang" in en) hlang=en;; es) hlang=es;; *) hlang=pt-BR;; esac
case "$fmt" in org) pf=org;; tex) pf=latex;; html) pf=html;; *) pf=markdown;; esac

esc(){ sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# As figuras do enunciado moram na pasta DELE (o chamador passa caminho absoluto, de outro CWD).
srcdir="$(cd "$(dirname "$src")" 2>/dev/null && pwd)" || srcdir="."
# o enunciado e a pasta docs/ são arquivo e pasta DE VERDADE no pacote: link simbólico não é seguido
[[ -f "$src" && ! -L "$src" && ! -L "$srcdir" ]] || { echo "render-statement: enunciado ausente ou link simbólico" >&2; exit 1; }

# o título vem do campo -> remove um "% Título" legado da 1ª linha do fonte (não duplica)
rsrc="$src"
if [[ "$pf" != html ]] && head -1 "$src" 2>/dev/null | grep -q '^%'; then rsrc="$(mktemp)"; tail -n +2 "$src" > "$rsrc"; fi

# O texto é do AUTOR e quem o renderiza é o servidor: a leitura vai em `--sandbox` e o HTML sai pelo html-safe.lua, que só
# deixa passar o que está na lista e embute as figuras DESTA lista (arquivo regular de imagem dentro de docs/).
source "$SELF/safe-html.sh"
if [[ "$pf" == html ]]; then html="$(safe_html_ready "$rsrc" -s)"   # página pronta (contest): a mesma lista e a mesma moldura
else html="$(safe_html_pandoc embed "$srcdir" -f "$pf" -s --lua-filter="$SELF/graphviz.lua" "$rsrc")"; fi
[[ -n "$html" ]] || html="$(printf '<!DOCTYPE html><html><head></head><body><pre>%s</pre></body></html>' \
  "$(esc < "$rsrc")")"
[[ "$rsrc" != "$src" ]] && rm -f "$rsrc"

# IMAGENS NO TAMANHO EM QUE APARECEM (06/12/2026; IX CFP UnB: PNG de 1280 px exibido com 202 px, enunciado de 3,1 MB,
# até 12 s para abrir na rede do laboratório): o html-safe.lua embute a imagem do pacote — ou a do link externo, que
# o fetch-image.py baixa — no tamanho ORIGINAL. O statement-images.py reduz cada uma a 2× a largura exibida (teto 1600 px),
# mantendo o formato; fail-open: sem python3/convert, ou com qualquer erro, o HTML segue como saiu do pandoc. É aqui,
# no renderizador único, para o preview, o treino, o contest, o caderno e o relatório receberem o MESMO HTML.
# MOJ_STMT_IMG=0 desliga. O cache por imagem poupa o `convert` no "Pré-visualizar" repetido.
if [[ "${MOJ_STMT_IMG:-1}" != 0 && "$html" == *'data:image/'* ]] && command -v python3 >/dev/null 2>&1; then
  _imgh="$(printf '%s' "$html" | MOJ_STMT_IMG_CACHE="${MOJ_STMT_IMG_CACHE-${TMPDIR:-/tmp}/moj-stmt-img}" \
           python3 "$SELF/statement-images.py" 2>/dev/null)" && [[ "$_imgh" == *'</html>'* ]] && html="$_imgh"
  unset _imgh
fi

th=""; [[ -n "$title" ]] && th="<h1 class=\"moj-title\">$(printf '%s' "$title" | esc)</h1>"

# a página aberta sozinha (moj preview, a aba do HTML): nada de script nem de recurso de fora, como no report
csp="<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:\">"
style='<style>body{font-family:system-ui,Arial,sans-serif;max-width:52rem;margin:1rem auto;padding:0 1rem;line-height:1.55;color:#111}.moj-title{margin:.2rem 0 1.1rem}pre{background:#f3f4f6;padding:.6rem;border-radius:6px;overflow:auto;white-space:pre-wrap}.moj-exemplos h2{margin-top:1.2rem}.moj-exemplo{border:1px solid #e5e7eb;border-radius:8px;padding:.2rem .8rem;margin:.6rem 0}.moj-exemplo h3,.moj-exemplo h4{margin:.5rem 0 .2rem}.moj-exemplo-nota{margin:.1rem 0 .5rem;color:#374151}img{max-width:100%}.moj-graph{margin:1rem 0}.moj-graph.center{text-align:center}.moj-graph svg{max-width:100%;height:auto}table{border-collapse:collapse}td,th{border:1px solid #ccc;padding:.2rem .5rem}</style>'

# <html lang>: o pandoc emite `<html xmlns=… lang="" xml:lang="">` (ou sem lang) — a 1ª tag <html
# ganha o idioma do enunciado (leitor de tela, hifenização, CSS :lang()).
awk -v exfile="$exf" -v st="$style" -v csp="$csp" -v th="$th" -v hl="$hlang" '
  BEGIN{ s=""; if(exfile!=""){ while((getline l<exfile)>0) s=s l "\n" } }
  !done && /<html/{ gsub(/ (xml:)?lang(="[^"]*")?/,""); sub(/<html/,"<html lang=\"" hl "\""); done=1 }
  /<head>/{ print; print csp; next }
  /<\/head>/{ print st }
  /<body[^>]*>/{ print; if(th!="") print th; next }
  /<\/body>/{ printf "%s", s }
  { print }' <<<"$html"

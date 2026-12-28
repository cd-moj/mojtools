#!/bin/bash
# test-html-safe.sh — do texto de um autor só sai o HTML da lista, e o servidor não abre nada por ele (html-safe.lua, safe-html.sh, fetch-image.py,
# pkg-links.sh; 28/12/2026). Pelo render-statement.sh REAL:
#   · md, org e tex: arquivo de fora do pacote não entra por imagem, inclusão, atributo, metadado nem link simbólico; a figura de docs/ entra embutida;
#   · etiqueta, atributo, estilo e endereço fora da lista não saem como HTML; o que os enunciados usam sai igual;
#   · bloco .graph: só programa do graphviz, e o SVG passa pela mesma lista;
#   · imagem da rede: só de endereço público, também depois de redirecionar; a que não vem vira link;
#   · fragmento (nota de exemplo) e modo `link` (notícia); link simbólico do pacote só para dentro dele.
set -u
MT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
command -v pandoc >/dev/null 2>&1 || { echo "html-safe: sem pandoc — pulando"; exit 0; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: ${H:0:400}"; ((fail++)); fi; }
D="$W/p/docs"; mkdir -p "$D/sub" "$D/a/b/c/d/e" "$W/fora"; SEG="SEGREDO-FIXTURE"; printf '%s\n' "$SEG" > "$W/fora/s.txt"; cp "$W/fora/s.txt" "$W/fora/s.png"; SB="$(base64 -w0 < "$W/fora/s.txt" | cut -c1-16)"
PNG=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
base64 -d <<<"$PNG" > "$D/fig.png"; cp "$D/fig.png" "$D/sub/com espaço.png"; cp "$D/fig.png" "$D/a/b/c/d/e/funda.png"; ln -s "$W/fora/s.png" "$D/link.png"; ln -s "$W/fora" "$D/pasta"
r(){ local e="$1"; cat > "$D/enunciado.$e"; H="$(MOJ_STMT_IMG=0 bash "$MT/render-statement.sh" "$D/enunciado.$e" "$e" "" T pt 2>/dev/null)"; B="$(sed -n '/<body/,$p' <<<"$H")"; }
source "$MT/safe-html.sh"
seg(){ ! grep -qE "$SEG|$SB" <<<"$H"; }
has(){ grep -qF -- "$1" <<<"$B"; }
no(){ ! grep -qiE -- "$1" <<<"$B"; }

echo "== arquivo do servidor =="
r md <<EOF2
![a]($W/fora/s.png) ![b](../fora/s.png) ![c](link.png) ![d](pasta/s.png) ![e](file://$W/fora/s.png) ![f](sub/../../../fora/s.png)

<img src="$W/fora/s.png"> <video src="$W/fora/s.txt"></video> <iframe src="$W/fora/s.txt"></iframe>

::: {src="$W/fora/s.txt" data-src="$W/fora/s.txt" data-background-image="$W/fora/s.png"}
x
:::

[y]{src="$W/fora/s.txt" poster="$W/fora/s.txt"} <link rel="stylesheet" href="$W/fora/s.txt"><style>@import url($W/fora/s.txt);</style>
EOF2
ck "md: nenhum caminho de fora é lido" 'seg && has "[link.png]" && no "<(video|iframe|link|style|embed)"'
ck "md: toda figura que sai é embutida" 'no "<img[^>]*src=\"(?!data:)" 2>/dev/null; [[ -z "$(tr "\n" " " <<<"$B" | grep -oE "<img[^>]*>" | grep -v "src=\"data:image/")" ]]'
r md <<EOF2
---
title: "Do cabeçalho"
css: $W/fora/s.txt
header-includes: "<script>alert(1)</script>"
include-before: "<script>alert(2)</script>"
---

oi
EOF2
ck "metadado: folha de estilo e trecho de cabeçalho não entram" 'seg && ! grep -qi "<script\|<link" <<<"$H" && has "oi"'
r org <<EOF2
#+title: T
#+include: "$W/fora/s.txt"
[[file:fig.png]]
#+begin_export html
<script>alert(1)</script><b>ok</b>
#+end_export
EOF2
ck "org: inclusão não lê, figura de docs/ entra, HTML cru passa pela lista" 'seg && has "data:image/png;base64,$PNG" && no "<script" && has "<b>ok</b>"'
r tex <<EOF2
\\section{A}\\input{$W/fora/s.txt}\\include{$W/fora/s.txt}\\lstinputlisting{$W/fora/s.txt} \$x^2\$ \\includegraphics{fig.png}
EOF2
ck "tex: inclusão não lê, fórmula e figura de docs/ saem" 'seg && has "<math" && has "data:image/png;base64,$PNG"'
printf 'oi\n' > "$D/outro.md"; rm -f "$D/enunciado.md"; ln -s "$W/fora/s.txt" "$D/enunciado.md"
H="$(bash "$MT/render-statement.sh" "$D/enunciado.md" md "" T pt 2>/dev/null)"; rc=$?; rm -f "$D/enunciado.md"
ck "o próprio enunciado como link simbólico: recusado" '[[ $rc != 0 && -z "$H" ]]'
ln -s p/docs "$W/dl"; printf '![](fig.png)\n' > "$D/e2.md"; H="$(bash "$MT/render-statement.sh" "$W/dl/e2.md" md "" T pt 2>/dev/null)"
ck "docs/ como link simbólico: recusado" '[[ -z "$H" ]]'

echo "== HTML da lista =="
r md <<'EOF2'
<script>alert(1)</script> <img src=x onerror=alert(1)> <b onclick="alert(1)">a</b> <form action="/x"><input name=q></form> <nome>

::: {.center onclick="alert(1)" onmouseover="x"}
[t]{onclick="alert(1)" style="position:fixed;color:red"} [z]{style="background:url(https://x.test/a)"}
:::

`<script>alert(3)</script>`{=html} `<b>cru</b>`{=html5} `<w:p/>`{=openxml}

[l1](javascript:alert(1)) [l2](JaVa%53cript:alert(1)) [l3](data:text/html,x) [l4](vbscript:x) <a href="java&#115;cript:alert(1)">l5</a> <a href=" java
script:alert(1)">l6</a> <a href='javascript&colon;alert(1)'>l7</a>

<svg><script>alert(1)</script><use href="data:x"/><foreignObject><p>x</p></foreignObject><a xlink:href="javascript:alert(1)">s</a></svg>

| a | b |
|---|---|
| [c]{onclick="x"} | d |
EOF2
ck "script, formulário e quadro não saem como etiqueta" 'no "<(script|form|input|iframe|use|foreignobject)"'
ck "nenhum evento em etiqueta nenhuma" '[[ -z "$(tr "\n" " " <<<"$B" | grep -oiE "<[a-z][^>]*[[:space:]]on[a-z]+=[^>]*>")" ]]'
ck "nenhum endereço que executa" '[[ -z "$(tr -d "\n" <<<"$B" | grep -oiE "(href|src)=\"[^\"]*(script|colon|&#|data:text)[^\"]*\"")" ]]'
ck "estilo: posição e url() saem, a cor fica" 'no "style=\"[^\"]*(position|url)" && has "color:"'
ck "etiqueta desconhecida vira texto; HTML cru permitido passa" 'has "&lt;nome&gt;" && has "<b>cru</b>" && has "<b>a</b>"'
r md <<'EOF2'
<p align="center"><img src="fig.png" width="202px" alt="leg"></p>

![Mapa](fig.png){width=50%} e ![](<sub/com espaço.png>) e ![d](data:image/png;base64,iVBORw0KGgo=)

::: center
| a | b |
|:-:|--:|
| 1 | 2 |
:::

<div style="text-align:center;color:#333">x<br>y</div> [z](https://moj.naquadah.com.br/a?b=1&c=2) [m](mailto:a@b.c) [n](#entrada) <ul><li>i</li></ul>

$\frac{a}{b}$

```cpp
vector<int> v;
```

> cit

1. um
2. dois
EOF2
ck "o que os enunciados usam sai: parágrafo centrado, figura com largura, nome com espaço, data:" 'has "<p align=\"center\">" && has "width=\"202px\"" && has "width:50" && [[ "$(grep -o "data:image/png;base64," <<<"$B" | wc -l)" == 4 ]]'
ck "…bloco center, estilo, quebra, links, lista, fórmula, código, citação" 'has "<div class=\"center\">" && has "text-align:center;color:#333" && has "<br>" && has "a?b=1&amp;c=2" && has "mailto:a@b.c" && has "href=\"#entrada\"" && has "<li>" && has "<math" && has "&lt;" && has "<blockquote>" && has "<ol"'
ck "a página aberta sozinha leva a política que barra script" 'grep -q "Content-Security-Policy.*default-src .none." <<<"$H"'

H="$(printf '<table onclick="x"><thead onclick="x"><tr onclick="x"><th onclick="x">a</th></tr></thead><tbody onclick="x"><tr onclick="x" style="color:red"><td onclick="x" align="center">b</td></tr></tbody><tfoot onclick="x"><tr onclick="x"><td onclick="x">c</td></tr></tfoot></table>' | safe_html_pandoc embed "" -f html)"; B="$H"
ck "tabela: cada parte dela perde o que não está na lista, e a tabela sai" 'no "onclick" && has "<tbody" && has "<tfoot" && has "<thead" && has "color:red"'

echo "== bloco .graph =="
printf '#!/bin/sh\necho rodou > %s/rodou\necho "<svg></svg>"\n' "$W" > "$W/prog"; chmod +x "$W/prog"
r md <<EOF2
\`\`\`{.graph prog="$W/prog"}
graph G {a--b}
\`\`\`

\`\`\`{.graph prog=circo}
digraph G {a->b [URL="javascript:alert(1)"]; c [image="$W/fora/s.png"]}
\`\`\`
EOF2
ck "programa fora da lista não roda; o bloco fica como código" '[[ ! -e "$W/rodou" ]] && has "graph G {a--b}"'
if command -v dot >/dev/null 2>&1; then ck "circo desenha, sem o link que executa e sem imagem de fora" 'has "<svg" && has "<ellipse" && no "<[^>]*javascript" && no "<image"'; else echo "  (sem graphviz: desenho não conferido)"; fi

echo "== imagem da rede =="
H="$(python3 -I -B - "$MT" <<'PY'
import base64, http.server, importlib.util, socket, sys, threading
sp = importlib.util.spec_from_file_location('f', sys.argv[1] + '/fetch-image.py'); f = importlib.util.module_from_spec(sp); sp.loader.exec_module(f)
png = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')
hits = []
class S(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        hits.append(self.headers['Host'] + self.path)
        to = {'/r-dentro': 'http://127.0.0.1/ok.png', '/r-fora': '/ok.png', '/laco': '/laco'}.get(self.path)
        self.send_response(302 if to else 200)
        if to: self.send_header('Location', to)
        self.end_headers()
        if not to: self.wfile.write(png if self.path == '/ok.png' else b'SEGREDO-FIXTURE')
s = http.server.ThreadingHTTPServer(('127.0.0.1', 0), S); threading.Thread(target=s.serve_forever, daemon=True).start()
real_info, real_conn = socket.getaddrinfo, socket.create_connection
# 'publico.test' resolve para um endereço público de mentira, e a conexão a ele cai no servidor local; o resto é o resolvedor de verdade
socket.getaddrinfo = lambda h, *a, **k: [(2, 1, 6, '', ('93.184.216.34', 80))] if h == 'publico.test' else real_info(h, *a, **k)
socket.create_connection = lambda a, **k: real_conn(('127.0.0.1', s.server_port) if a[0] == '93.184.216.34' else a, **k)
def t(u):
    try: return bool(f.fetch(u))
    except Exception: return False
print('publica', t('http://publico.test/ok.png'), 'redireciona', t('http://publico.test/r-fora'))
print('texto', t('http://publico.test/x.png'), 'para-dentro', t('http://publico.test/r-dentro'), 'laco', t('http://publico.test/laco'))
n = len(hits)
for u in ('http://127.0.0.1/ok.png', 'http://localhost/ok.png', 'http://2130706433/ok.png', 'http://0x7f.1/ok.png', 'http://[::1]/ok.png', 'http://10.0.0.1/a.png', 'http://192.168.1.1/a.png',
          'http://169.254.169.254/a.png', 'http://publico.test:8080/ok.png', 'http://u@publico.test/ok.png', 'ftp://publico.test/ok.png', 'file:///etc/hostname', 'http://0.0.0.0/a.png', 'http://100.64.0.1/a.png'):
    if t(u): print('PASSOU', u)
print('pedidos', len(hits) - n)
PY
)"
ck "a pública vem, também por redirecionamento" 'grep -q "publica True redireciona True" <<<"$H"'
ck "o que não é imagem, o redirecionamento para dentro e o laço não vêm" 'grep -q "texto False para-dentro False laco False" <<<"$H"'
ck "endereço que não é público, porta, usuário e esquema: nem conecta" '! grep -q PASSOU <<<"$H" && grep -q "pedidos 0" <<<"$H"'
r md <<'EOF2'
![mapa](http://127.0.0.1:9/m.png) <img src="http://127.0.0.1:9/n.png">
EOF2
ck "no enunciado, a que não veio vira link, nunca <img>" 'has "<a href=\"http://127.0.0.1:9/m.png\"" && has "<a href=\"http://127.0.0.1:9/n.png\">" && no "<img"'

echo "== figura funda e página HTML pronta =="
r md <<<'![](a/b/c/d/e/funda.png) ![](./sub/com%20espaço.png)'
ck "figura em subpasta funda de docs/ entra embutida" '[[ "$(grep -o "data:image/png;base64,$PNG" <<<"$B" | wc -l)" == 2 ]]'
# a página que o próprio renderizador gerou volta igual (contest exportado e importado): fórmula, tabela, código, figura, SVG
r md <<'EOF2'
Seja $a_i \le \frac{10^5}{2}$ e

$$\sum_{i=1}^{n} \begin{matrix} a & b \\ c & d \end{matrix}$$

| a | b |
|--:|:-:|
| 1 | **2** |

``` {.graph}
digraph { a -> b }
```

~~~
x < y && z	`tab`
~~~

![Mapa](fig.png){width=50%} <span style="color:red">x &amp; y</span>
EOF2
printf '<div class="moj-exemplo"><h3>Entrada</h3><pre data-sample="s1" data-kind="input">1 &lt; 2</pre></div>\n' > "$W/ex.html"
H="$(MOJ_STMT_IMG=0 bash "$MT/render-statement.sh" "$D/enunciado.md" md "$W/ex.html" T pt 2>/dev/null)"; B="$(sed -n '/<body/,$p' <<<"$H")"
P1="$B"; printf '%s' "$H" > "$W/pronta.html"
H="$(MOJ_STMT_IMG=0 bash "$MT/render-statement.sh" "$W/pronta.html" html "" "" en 2>/dev/null)"; B="$(sed -n '/<body/,$p' <<<"$H")"
nz(){ sed -E 's/ ?\/>/>/g; s/[[:space:]]+/ /g' <<<"$1" | tr '\n' ' ' | sed -E 's/ +/ /g; s/> </></g' | sed -E 's/<\/(polygon|ellipse|path)>//g'; }
ck "a página do próprio renderizador volta igual, com a fórmula" '[[ "$(nz "$B")" == "$(nz "$P1")" ]] && has "<mfrac>" && has "<svg" && has "<pre data-sample=\"s1\" data-kind=\"input\">1 &lt; 2</pre>" && grep -q "<html lang=\"en\"" <<<"$H"'
cat > "$W/pronta.html" <<EOF2
<!DOCTYPE html><html><head><title>TIT</title><style>p{color:red}/*SOBRA*/</style><script>ALERTA1</script></head>
<body onload="ALERTA2" class="x"><header><h1 onclick="ALERTA3">Prova</h1></header><main><p align="center">Texto &nbsp;fim &lt;b&gt;</p></main>
<script>ALERTA4</script ><style>SOBRA</style><img src="$W/fora/s.png" onerror="ALERTA5"><img src="/etc/hostname"><iframe src="file:///etc/hostname">dentro</iframe>
<img src="data:image/png;base64,$PNG" width="30"><a href="javascript:ALERTA6">l</a> <scr<script>ipt>x</scr</script>ipt> <math href="javascript:1"><mi>k</mi><annotation-xml encoding="text/html"><img src=x onerror=ALERTA7></annotation-xml></math>
\`\`\`
{=html} \`\`\`\`\` <b>negrito</b> <form action="https://x.test"><button formaction="javascript:1">B</button></form></body></html>
EOF2
H="$(MOJ_STMT_IMG=0 bash "$MT/render-statement.sh" "$W/pronta.html" html "" "" pt 2>/dev/null)"; B="$(sed -n '/<body/,$p' <<<"$H")"
ck "página pronta: nada de script, evento, quadro, formulário nem arquivo do servidor" 'seg && no "<(script|iframe|style|form|button|header|main|annotation-xml|embed|object)[ >]|<[^>]*( on[a-z]+=|javascript:|formaction)" && no "<img[^>]*(hostname|s\.png)"'
ck "página pronta: folha de estilo e script saem inteiros, sem virar texto" 'no "SOBRA|ALERTA[14]|TIT"'
ck "página pronta: o resto fica (centrado, entidade, figura embutida, negrito, crases)" 'has "<p align=\"center\">Texto &nbsp;fim &lt;b&gt;</p>" && has "data:image/png;base64,$PNG" && has "<b>negrito</b>" && has "Prova</h1>" && has "{=html}"'
printf 'só um pedaço <i>x</i>' > "$W/pronta.html"; H="$(bash "$MT/render-statement.sh" "$W/pronta.html" html 2>/dev/null)"; B="$H"
ck "pedaço de HTML, sem <body>, também vale" 'has "só um pedaço <i>x</i>" && has "</html>"'

echo "== nota de exemplo, notícia e links do pacote =="
source "$MT/statement-langs.sh"; mkdir -p "$W/p/tests"/{input,output} "$D/notes"; echo 1 > "$W/p/tests/input/sample1"; echo 2 > "$W/p/tests/output/sample1"
printf '![](%s/fora/s.png) ![](fig.png) <script>x</script>\n' "$W" > "$D/notes/sample1.md"; ln -s "$W/fora/s.txt" "$W/p/tests/input/sample2"; echo 3 > "$W/p/tests/output/sample2"
B="$(stmt_samples_html "$W/p" pt)"; H="$B$(stmt_samples_json "$W/p")"
ck "nota: figura de docs/ sim, de fora não; exemplo por link simbólico não entra" 'seg && has "data:image/png;base64,$PNG" && no "<script" && has "data-sample=\"sample1\"" && no "sample2"'
B="$(printf '![a](/img/x.png) ![b](https://x.test/y.png) ![c](x.pdf) [d](javascript:1) `<script>x</script>`{=html} [e]{onclick="x"}\n' | safe_html_pandoc link "" -f markdown-raw_html)"; H="$B"
ck "notícia: a figura fica como endereço, sem baixar; o resto pela lista" 'has "src=\"/img/x.png\"" && has "src=\"https://x.test/y.png\"" && no "<(script|embed)|onclick|href=\"javascript"'
L="$W/l"; mkdir -p "$L/scripts/c" "$L/docs"; ln -s c "$L/scripts/cpp"; bash "$MT/pkg-links.sh" "$L" >/dev/null; a=$?; ln -s ../../fora/s.txt "$L/docs/x"; H="$(bash "$MT/pkg-links.sh" "$L")"; b=$?
rm "$L/docs/x"; ln -s "$W/fora" "$L/scripts/y"; bash "$MT/pkg-links.sh" "$L" >/dev/null; c=$?; rm "$L/scripts/y"; ln -s . "$L/docs/z"; bash "$MT/pkg-links.sh" "$L" >/dev/null; d=$?
ck "pkg-links: para dentro vale; relativo ou absoluto para fora é apontado" '[[ $a == 0 && $b == 1 && "$H" == docs/x && $c == 1 && $d == 0 ]]'
echo "RESULT: pass=$pass fail=$fail"; ((fail == 0))

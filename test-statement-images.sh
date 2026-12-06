#!/bin/bash
# test-statement-images.sh — as IMAGENS do enunciado no tamanho em que aparecem (statement-images.py, chamado pelo
# render-statement.sh; 06/12/2026, IX CFP UnB: PNG de 1280 px exibido com 202 px, enunciado de 3,1 MB). Rodando o
# render-statement.sh REAL sobre um pacote temporário, afirma:
#   · width="202px" ⇒ a imagem fica com 404 px (2×), continua PNG e fica menor; JPEG com {width=300px} ⇒ 600 px, JPEG;
#   · sem largura: acima do teto (2400 px) ⇒ 1600; abaixo do teto e leve ⇒ intocada (mesmos bytes);
#   · só `height` ⇒ a largura sai da proporção; `width` em % ⇒ vale a coluna;
#   · GIF intocado; o número de imagens não muda; o HTML segue fechado;
#   · determinístico (gerar de novo = mesmo HTML); MOJ_STMT_IMG=0 = o HTML do pandoc;
#   · fail-open: sem `convert`/`magick` que funcione, ou com base64 estragado, nada se perde;
#   · duas figuras DIFERENTES de mesmo tamanho e mesmo número de bytes não trocam de lugar (a chave era o começo do
#     base64 + o tamanho); a foto com orientação EXIF 6 sai de pé (o -strip apagava a orientação); a figura de 300 dpi
#     mantém o tamanho FÍSICO (a densidade encolhe junto: o caderno mede por ela); acima do teto de megapixels, intocada;
#   · o validate-problem.sh avisa (soft) enunciado acima de 500 KB e imagem de link externo (traduções incluídas).
set -u
MT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
command -v pandoc >/dev/null 2>&1 || { echo "statement-images: sem pandoc — pulando"; exit 0; }
CV="$(command -v magick || command -v convert)"; [[ -n "$CV" ]] || { echo "statement-images: sem ImageMagick — pulando"; exit 0; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ck(){ if eval "$2"; then echo "  ok: $1"; ((pass++)); else echo "  FAIL: $1 :: ${DBG:-}"; ((fail++)); fi; }
D="$W/p/docs"; mkdir -p "$D"
# diagrama (PNG com formas sobre fundo claro, como os do CFP) e foto (JPEG)
diag(){ "$CV" -size "$1" gradient:'#f4f8ff-#dde8ff' -fill '#1b4f9c' -draw 'circle 300,300 300,120' -fill '#c0392b' \
          -draw 'rectangle 600,200 1100,700' -stroke black -strokewidth 6 -draw 'line 0,0 1280,1000' "$2" 2>/dev/null; }
diag 1280x1067 "$D/d202.png"; diag 2400x1600 "$D/huge.png"; diag 1280x1067 "$D/hgt.png"; diag 1280x1067 "$D/pct.png"
"$CV" -size 300x200 xc:white -fill '#1b4f9c' -draw 'circle 150,100 150,20' "$D/small.png" 2>/dev/null
"$CV" -size 1280x900 plasma:fractal -blur 0x2 -quality 95 "$D/photo.jpg" 2>/dev/null
"$CV" -size 200x100 xc:'#ffcc00' "$D/anim.gif" 2>/dev/null
cat > "$D/enunciado.md" <<'EOF'
Texto.

<img src="d202.png" width="202px">

![grande](huge.png)

<img src="hgt.png" height="150">

<img src="pct.png" width="50%">

![pequena](small.png)

![foto](photo.jpg){width=300px}

![gif](anim.gif)

## Entrada
x

## Saída
y
EOF
render(){ bash "$MT/render-statement.sh" "$D/enunciado.md" md "" "T" pt; }
# as imagens de um HTML, em ordem: formato, largura natural e bytes (decodificadas num diretório)
imgs(){ python3 - "$1" <<'PY'
import re, sys, base64, subprocess, tempfile, os
h = open(sys.argv[1], encoding='utf-8').read()
for i, m in enumerate(re.finditer(r'src="data:image/([a-z+]+);base64,([^"]+)"', h)):
    raw = base64.b64decode(m.group(2)); f = os.path.join(tempfile.mkdtemp(), 'x')
    open(f, 'wb').write(raw)
    w = subprocess.run(['identify', '-format', '%w', f + '[0]'], capture_output=True, text=True).stdout.strip()
    print(m.group(1), w, len(raw))
PY
}
export MOJ_STMT_IMG_CACHE=""   # sem cache: o teste mede o `convert` de verdade

echo "== a redução =="
MOJ_STMT_IMG=0 render > "$W/orig.html"; render > "$W/out.html"
mapfile -t O < <(imgs "$W/orig.html"); mapfile -t N < <(imgs "$W/out.html")
DBG="orig=[${O[*]}] novo=[${N[*]}]"
f(){ local a=(${1}); printf '%s' "${a[$2]}"; }
ck "o mesmo número de imagens (7) e o HTML fechado" '[[ ${#O[@]} == 7 && ${#N[@]} == 7 ]] && grep -q "</html>" "$W/out.html"'
ck "width=\"202px\": 1280 → 404 px, PNG, menor" '[[ "$(f "${N[0]}" 0)" == png && "$(f "${N[0]}" 1)" == 404 && $(f "${N[0]}" 2) -lt $(f "${O[0]}" 2) ]]'
ck "sem largura, 2400 px: → 1600 (o teto)" '[[ "$(f "${N[1]}" 1)" == 1600 ]]'
ck "só height=150 (proporção 1280×1067): → 2×180 = 360 px" '[[ "$(f "${N[2]}" 1)" == 360 ]]'
ck "width em %: vale a coluna (1280 cabe, fica 1280)" '[[ "$(f "${N[3]}" 1)" == 1280 ]]'
ck "pequena (300 px, leve): mesmos bytes" '[[ "${N[4]}" == "${O[4]}" ]]'
ck "JPEG com {width=300px}: → 600 px, continua JPEG, menor" '[[ "$(f "${N[5]}" 0)" == jpeg && "$(f "${N[5]}" 1)" == 600 && $(f "${N[5]}" 2) -lt $(f "${O[5]}" 2) ]]'
ck "GIF intocado" '[[ "${N[6]}" == "${O[6]}" ]]'
ck "o enunciado inteiro ficou bem menor" '(( $(stat -c %s "$W/out.html") * 2 < $(stat -c %s "$W/orig.html") ))'
render > "$W/out2.html"
ck "determinístico: gerar de novo dá o mesmo HTML" 'cmp -s "$W/out.html" "$W/out2.html"'
ck "MOJ_STMT_IMG=0: as imagens no tamanho original (1280 e 2400 px)" '[[ "$(f "${O[0]}" 1)" == 1280 && "$(f "${O[1]}" 1)" == 2400 ]]'

echo "== figuras iguais no tamanho, orientação, densidade, teto =="
E="$W/e/docs"; mkdir -p "$E"
# PNG SEM compressão: o número de bytes só depende das dimensões — duas figuras diferentes, mesmo tamanho exato
"$CV" -size 1280x1067 xc:'#c0392b' -define png:compression-level=0 "$E/vermelho.png" 2>/dev/null
"$CV" -size 1280x1067 xc:'#1b4f9c' -define png:compression-level=0 "$E/azul.png" 2>/dev/null
# foto de celular: gravada 800×600 com EXIF Orientation=6 (gire 90° = de pé, 600×800); EXIF montado à mão (portável)
"$CV" -size 800x600 plasma:fractal -blur 0x2 "$E/raw.jpg" 2>/dev/null
cat > "$W/exif6.py" <<'PY'
import struct, sys
j = open(sys.argv[1], 'rb').read()
tiff = b'MM\x00*' + struct.pack('>I', 8) + struct.pack('>H', 1) + struct.pack('>HHIHH', 0x0112, 3, 1, 6, 0) + struct.pack('>I', 0)
app1 = b'Exif\x00\x00' + tiff
open(sys.argv[2], 'wb').write(j[:2] + b'\xff\xe1' + struct.pack('>H', len(app1) + 2) + app1 + j[2:])
PY
python3 "$W/exif6.py" "$E/raw.jpg" "$E/pe.jpg"
"$CV" -size 2400x1600 gradient:'#f4f8ff-#dde8ff' -fill '#1b4f9c' -draw 'circle 300,300 300,120' \
  -units PixelsPerInch -density 300 "$E/dpi300.png" 2>/dev/null
printf '%s\n' '<img src="vermelho.png" width="202px">' '' '<img src="azul.png" width="202px">' '' \
  '![foto](pe.jpg){width=150px}' '' '![](dpi300.png)' '' '## Entrada' 'x' '' '## Saída' 'y' > "$E/enunciado.md"
bash "$MT/render-statement.sh" "$E/enunciado.md" md "" T pt > "$W/e.html"
# o n-ésimo <img> do HTML: identify com o formato pedido
cat > "$W/nth.py" <<'PY'
import re, sys, base64, subprocess
h = open(sys.argv[1], encoding='utf-8').read()
m = list(re.finditer(r'src="data:image/[a-z]+;base64,([^"]+)"', h))[int(sys.argv[2])]
print(subprocess.run(['identify', '-format', sys.argv[3], '-'], input=base64.b64decode(m.group(1)), capture_output=True).stdout.decode())
PY
nth(){ python3 "$W/nth.py" "$W/e.html" "$1" "$2"; }
DBG="$(nth 0 '%w %[pixel:p{5,5}]') | $(nth 1 '%w %[pixel:p{5,5}]')"
ck "duas figuras diferentes de mesmo tamanho: continuam diferentes, as duas com 404 px" \
  '[[ "$(nth 0 "%[pixel:p{5,5}]")" != "$(nth 1 "%[pixel:p{5,5}]")" && "$(nth 0 %w)" == 404 && "$(nth 1 %w)" == 404 ]]'
D2="$(nth 2 '%w %h %[orientation]')"; DBG="$D2"
ck "foto com EXIF 6: sai de pé (300×400), sem orientação pendente" '[[ "$D2" == "300 400 Undefined" || "$D2" == "300 400 TopLeft" ]]'
D3="$(nth 3 '%w %x %U')"; DBG="$D3"
# 2400 px a 300 dpi = 8 polegadas; reduzida a 1600 px tem de ficar a 200 dpi (78,74 px/cm): as mesmas 8 polegadas
ck "figura de 300 dpi: 1600 px a 200 dpi (o mesmo tamanho no papel)" \
  'awk -v d="$D3" '"'"'BEGIN{split(d,a," "); ppi=(a[3]=="PixelsPerCentimeter")?a[2]*2.54:a[2]; exit !(a[1]==1600 && ppi>199 && ppi<201)}'"'"''
MOJ_STMT_IMG_MAX_PIXELS=1000000 bash "$MT/render-statement.sh" "$E/enunciado.md" md "" T pt > "$W/e.html"
DBG="$(nth 0 %w)"
ck "acima do teto de megapixels: intocada (1280 px)" '[[ "$(nth 0 %w)" == 1280 ]]'

echo "== fail-open =="
mkdir -p "$W/bin"; printf '#!/bin/sh\nexit 1\n' > "$W/bin/magick"; cp "$W/bin/magick" "$W/bin/convert"; chmod +x "$W/bin/"*
PATH="$W/bin:$PATH" render > "$W/fail.html"
DBG="$(imgs "$W/fail.html" | tr '\n' ' ')"
ck "ImageMagick que falha: as imagens originais, nada perdido" '[[ "$(imgs "$W/fail.html")" == "$(imgs "$W/orig.html")" ]]'
printf '<html><body><img src="data:image/png;base64,@@@estragado@@@" width="10"></body></html>' > "$W/bad.html"
python3 "$MT/statement-images.py" < "$W/bad.html" > "$W/bad.out"
ck "base64 estragado: o HTML sai igual" 'cmp -s "$W/bad.html" "$W/bad.out"'
printf '<html>\xff\xfe nao-utf8 <img src="data:image/png;base64,AAAA"></html>' > "$W/bin8.html"
python3 "$MT/statement-images.py" < "$W/bin8.html" > "$W/bin8.out"
ck "entrada que não é UTF-8: sai igual (sem exceção)" 'cmp -s "$W/bin8.html" "$W/bin8.out"'

echo "== avisos do validate-problem.sh =="
export CONTESTSDIR="$W/c" RUNDIR="$W/run" VALIDATE_RUN_SOLS=0 LC_ALL=C
mkdir -p "$CONTESTSDIR/treino/var/jsons" "$RUNDIR"
P="$W/repo/pp"; mkdir -p "$P/docs" "$P/tests/input" "$P/tests/output" "$P/sols/good"
cp "$D"/*.png "$D"/*.jpg "$P/docs/"
printf 'Texto.\n\n![g](huge.png)\n\n![g2](d202.png)\n\n![ext](https://exemplo.invalid/x.png)\n\n<img src="http://exemplo.invalid/y.png">\n\n## Entrada\nx\n\n## Saída\ny\n' > "$P/docs/enunciado.md"
printf 'Text.\n\n![e](https://exemplo.invalid/en.png)\n\n## Input\nx\n\n## Output\ny\n' > "$P/docs/enunciado.en.md"
printf 'Texto.\n\n![e](https://exemplo.invalid/es.png)\n\n## Entrada\nx\n\n## Salida\ny\n' > "$P/docs/enunciado.es.md"
printf 'CALIBRATIONTL=5\nSAMPLE=no\n' > "$P/conf"; echo 1 > "$P/tests/input/t1"; echo 1 > "$P/tests/output/t1"; echo autor > "$P/author"
echo 'int main(){}' > "$P/sols/good/a.c"
STMT_HEAVY_BYTES=100000 bash "$MT/validate-problem.sh" "$P" pp >/dev/null 2>&1
R="$RUNDIR/validation/pp.json"; DBG="$(jq -r .render_warnings "$R" 2>/dev/null)"
ck "enunciado acima do teto: aviso enunciado-grande(<KB>KB)" '[[ "$DBG" =~ enunciado-grande\([0-9]+KB\) ]]'
ck "links externos (2 no PT + 1 no en + 1 no es): aviso imagem-externa(4)" '[[ "$DBG" == *"imagem-externa(4)"* ]]'
STMT_HEAVY_BYTES=99999999 bash "$MT/validate-problem.sh" "$P" pp >/dev/null 2>&1; DBG="$(jq -r .render_warnings "$R" 2>/dev/null)"
ck "abaixo do teto: sem o aviso de tamanho" '[[ "$DBG" != *enunciado-grande* ]]'

echo ""; echo "RESULT: $pass passed, $fail failed"; exit $(( fail > 0 ? 1 : 0 ))

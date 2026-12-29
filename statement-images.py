#!/usr/bin/env python3
# statement-images.py — reduz as IMAGENS EMBUTIDAS de um enunciado HTML ao tamanho em que aparecem (06/12/2026).
#
#   statement-images.py < enunciado.html > enunciado.html      (filtro: HTML no stdin, HTML no stdout)
#   statement-images.py --check < enunciado.html                (só mede: JSON {images, bytes, bytes_after} no stdout)
#
# Por quê: o render-statement.sh chama o pandoc com --embed-resources, e cada imagem do pacote — ou de um LINK EXTERNO,
# que o pandoc baixa — entra no HTML em base64 no TAMANHO ORIGINAL. Na IX CFP UnB (05/12/2026) os enunciados tinham
# PNGs de 1280 px exibidos com 202 px: até 3,1 MB por enunciado, e a abertura levava até 12 s na rede do laboratório.
# Reduzir cada imagem a 2× a largura exibida deixou aqueles enunciados 86% menores.
#
# A regra, por <img src="data:image/...">:
#   · largura EXIBIDA = o atributo `width` (ou `width:` no style) em px; só `height` dá a largura pela proporção;
#     sem nenhum (ou em % / em), a coluna do enunciado;
#   · alvo = min(largura natural, FATOR × exibida, TETO); nunca aumenta;
#   · PNG continua PNG (redimensiona e comprime sem perder cor); JPEG continua JPEG (qualidade 85); GIF (pode ser
#     animado), SVG e WebP ficam como estão; a orientação do EXIF é aplicada (foto de celular não sai deitada); a
#     densidade (DPI) encolhe na mesma proporção (o caderno em PDF mede a figura por ela); acima de 50 megapixels, fica;
#   · imagem que já cabe no alvo só é recomprimida se passar de 256 KB;
#   · troca SÓ se o resultado ficar menor (só recomprimida, sem mudar de dimensão: pelo menos 10% menor); qualquer falha (sem `convert`, imagem corrompida, tempo
#     esgotado) deixa a imagem original — o enunciado nunca piora nem quebra.
# O resultado é determinístico (sem data/hora dentro do PNG): gerar de novo dá o mesmo HTML.
#
# Ambiente: MOJ_STMT_IMG=0 desliga; MOJ_STMT_IMG_FACTOR (2), MOJ_STMT_IMG_MAX (1600 px), MOJ_STMT_IMG_COLUMN (800 px:
# a coluna do enunciado, `max-width:52rem` no CSS do render-statement.sh), MOJ_STMT_IMG_CACHE (diretório de cache por
# imagem; vazio = sem cache). Usa só a stdlib e o `convert` (ImageMagick), que a imagem do servidor já tem.
import base64, hashlib, json, os, re, shutil, struct, subprocess, sys, tempfile

FACTOR = float(os.environ.get('MOJ_STMT_IMG_FACTOR') or 2)
MAXW = int(os.environ.get('MOJ_STMT_IMG_MAX') or 1600)
COLUMN = int(os.environ.get('MOJ_STMT_IMG_COLUMN') or 800)
RECOMPRESS_OVER = 256 * 1024
MAX_PIXELS = int(os.environ.get('MOJ_STMT_IMG_MAX_PIXELS') or 50_000_000)   # acima: fica como está (não segura um worker da API)
CACHE = os.environ.get('MOJ_STMT_IMG_CACHE', '')
HERE = os.path.dirname(os.path.realpath(__file__))
CONVERT = shutil.which('magick') or shutil.which('convert')   # IM7 tem os dois (o convert avisa "deprecated"); IM6, só o convert

IMG_TAG = re.compile(r'<img\b[^>]*>', re.I)
DATA_SRC = re.compile(r'src="data:image/(png|jpeg|jpg|gif|webp|svg\+xml);base64,([A-Za-z0-9+/=\s]+)"', re.I)
ATTR_PX = lambda name: re.compile(r'\b' + name + r'\s*=\s*"?\s*(\d+(?:\.\d+)?)\s*(px)?\s*"?(?=[\s/>"])', re.I)
W_ATTR, H_ATTR = ATTR_PX('width'), ATTR_PX('height')
STYLE = re.compile(r'\bstyle\s*=\s*"([^"]*)"', re.I)


def natural_size(raw, fmt):
    """(largura, altura) pelo cabeçalho, sem processo; None se não reconhece."""
    try:
        if fmt == 'png' and raw[:8] == b'\x89PNG\r\n\x1a\n':
            return struct.unpack('>II', raw[16:24])
        if fmt in ('jpeg', 'jpg') and raw[:2] == b'\xff\xd8':
            i = 2
            while i + 9 < len(raw):
                if raw[i] != 0xFF:
                    i += 1; continue
                mk = raw[i + 1]
                if mk in (0xD8, 0x01) or 0xD0 <= mk <= 0xD7:
                    i += 2; continue
                ln = struct.unpack('>H', raw[i + 2:i + 4])[0]
                if mk in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                    h, w = struct.unpack('>HH', raw[i + 5:i + 9])
                    return w, h
                i += 2 + ln
    except Exception:
        pass
    return None


def density_ppi(raw, fmt):
    """A densidade gravada (pixels por polegada) ou None — PNG `pHYs`, JPEG JFIF. O caderno (PDF) dimensiona a figura
    por ela: a imagem reduzida tem de levar a densidade reduzida na mesma proporção, senão muda de tamanho no papel."""
    try:
        if fmt == 'png':
            i = raw.find(b'pHYs', 8, 1 << 20)
            if i > 0:
                x, _y, unit = struct.unpack('>IIB', raw[i + 4:i + 13])
                return x * 0.0254 if unit == 1 and x > 0 else None
        elif raw[:2] == b'\xff\xd8':
            i = raw.find(b'JFIF\x00', 2, 64)
            if i > 0:
                unit, x = raw[i + 7], struct.unpack('>H', raw[i + 8:i + 10])[0]
                return float(x) if unit == 1 and x > 1 else (x * 2.54 if unit == 2 and x > 0 else None)
    except Exception:
        pass
    return None


def shown_width(tag, nat):
    """A largura em que a imagem aparece, em px, ou None (então vale a coluna)."""
    w = W_ATTR.search(tag)
    if w and not re.search(r'\bwidth\s*=\s*"?\s*[\d.]+\s*%', tag, re.I):
        return float(w.group(1))
    st = STYLE.search(tag)
    if st:
        m = re.search(r'(?<![-\w])width\s*:\s*(\d+(?:\.\d+)?)px', st.group(1), re.I)
        if m:
            return float(m.group(1))
    h = H_ATTR.search(tag)
    if h and nat and nat[1]:
        return float(h.group(1)) * nat[0] / nat[1]
    return None


def shrink(raw, fmt, target, natw):
    key = hashlib.sha256(raw).hexdigest() + '-%s-%d' % (fmt, target)
    if CACHE:
        cf = os.path.join(CACHE, key)
        if os.path.isfile(cf):
            with open(cf, 'rb') as f:
                return f.read()
    if not CONVERT:
        return None
    # -auto-orient primeiro: tirar o EXIF apaga a orientação, e a foto de celular sairia deitada. `+profile '*'` (EXIF,
    # ICC…) e, no PNG, os blocos de texto e data FORA — e não o -strip, que no ImageMagick 7 também derruba a densidade
    # densidade: a original × a proporção da redução (sem ela o caderno em PDF mudaria o tamanho da figura)
    dens = density_ppi(raw, fmt)
    if dens and natw and target < natw:
        dens = dens * target / natw
    dargs = ['-units', 'PixelsPerInch', '-density', '%.2f' % dens] if dens else []
    if fmt == 'png':
        # -depth 8: o redimensionamento em alta precisão (IM7/HDRI) devolve PNG de 16 bits, MAIOR que o original
        args = ['png:-', '-auto-orient', '+profile', '*', '-resize', '%dx>' % target] + dargs + \
               ['-depth', '8', '-define', 'png:compression-level=9',
                '-define', 'png:exclude-chunk=date,time,tEXt,zTXt,iTXt', 'png:-']
    else:
        args = ['jpeg:-', '-auto-orient', '+profile', '*', '-resize', '%dx>' % target] + dargs + \
               ['-quality', '85', '-sampling-factor', '4:2:0', 'jpeg:-']
    try:
        with tempfile.TemporaryDirectory(prefix='moj-img-') as d:      # preso (confine.py): só enxerga esta pasta vazia
            out = subprocess.run([sys.executable, '-I', os.path.join(HERE, 'confine.py'), '--rw', d, '--', CONVERT] + args,
                                 input=raw, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=30).stdout
    except Exception:
        return None
    if not out:
        return None
    if CACHE:
        try:
            os.makedirs(CACHE, exist_ok=True)
            tmp = os.path.join(CACHE, key + '.tmp.%d' % os.getpid())
            with open(tmp, 'wb') as f:
                f.write(out)
            os.replace(tmp, os.path.join(CACHE, key))
        except Exception:
            pass
    return out


def process(html, stats):
    done = {}

    def one(m):
        tag = m.group(0)
        s = DATA_SRC.search(tag)
        if not s:
            return tag
        fmt = s.group(1).lower()
        b64 = re.sub(r'\s+', '', s.group(2))
        try:
            raw = base64.b64decode(b64, validate=True)
        except Exception:
            return tag
        stats['images'] += 1
        stats['bytes'] += len(raw)
        if fmt not in ('png', 'jpeg', 'jpg'):
            stats['bytes_after'] += len(raw)
            return tag
        nat = natural_size(raw, fmt)
        sw = shown_width(tag, nat)
        target = int(min(FACTOR * sw, MAXW) + 0.5) if sw else int(min(FACTOR * COLUMN, MAXW))
        target = max(target, 16)
        natw = nat[0] if nat else None
        if nat and nat[0] * nat[1] > MAX_PIXELS:
            stats['bytes_after'] += len(raw)
            return tag
        if natw is not None and natw <= target and len(raw) <= RECOMPRESS_OVER:
            stats['bytes_after'] += len(raw)
            return tag
        # a chave é o hash da imagem INTEIRA: o começo do base64 de um PNG é só o cabeçalho, e duas figuras do mesmo
        # tamanho e do mesmo número de bytes trocavam de lugar
        k = (hashlib.sha256(raw).hexdigest(), target)
        if k not in done:
            new = shrink(raw, 'png' if fmt == 'png' else 'jpeg', target if natw is None else min(target, natw), natw)
            # reduzida de dimensão: basta ficar menor; só recomprimida (já cabia no alvo): pelo menos 10% menor
            resized = natw is None or target < natw
            done[k] = new if (new and len(new) < (len(raw) if resized else 0.9 * len(raw))) else None
        new = done[k]
        if not new:
            stats['bytes_after'] += len(raw)
            return tag
        stats['bytes_after'] += len(new)
        stats['shrunk'] += 1
        return tag[:s.start(2)] + base64.b64encode(new).decode('ascii') + tag[s.end(2):]

    return IMG_TAG.sub(one, html)


def main():
    data = sys.stdin.buffer.read()
    check = '--check' in sys.argv[1:]
    stats = {'images': 0, 'shrunk': 0, 'bytes': 0, 'bytes_after': 0}
    if os.environ.get('MOJ_STMT_IMG', '1') == '0' or b'data:image/' not in data:
        if check:
            print(json.dumps(stats))
        else:
            sys.stdout.buffer.write(data)
        return
    try:
        html = data.decode('utf-8')
        out = process(html, stats)
    except Exception:
        out = None
    if check:
        print(json.dumps(stats))
        return
    sys.stdout.buffer.write(out.encode('utf-8') if out is not None else data)


if __name__ == '__main__':
    main()

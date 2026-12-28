#!/usr/bin/env python3
# fetch-image.py <url> — baixa a imagem de um LINK do enunciado e a devolve como `data:image/…;base64,…` no stdout; rc 1 = não veio (28/12/2026).
#
# O endereço é escolhido pelo AUTOR do texto, e quem busca é o servidor. Por isso: só http(s) nas portas padrão; o nome é resolvido AQUI e a
# conexão vai para o endereço conferido (o nome não é resolvido de novo no meio); só endereço público, também em cada redirecionamento (até 3); e o
# que volta tem de ser imagem pelo conteúdo. Tetos: 8 MB e 10 s no total. Só IPv4. Usado pelo html-safe.lua.
import base64, http.client, ipaddress, re, socket, ssl, sys, time
from urllib.parse import urljoin, urlsplit

MAX_BYTES, SECONDS, HOPS = 8 << 20, 10, 3


def public_ip(host, port):
    ips = {a[4][0] for a in socket.getaddrinfo(host, port, socket.AF_INET, socket.SOCK_STREAM)}
    for ip in ips:
        a = ipaddress.ip_address(ip)
        if not a.is_global or a.is_multicast or a.is_reserved:
            raise ValueError('endereço que não é público')
    return sorted(ips)[0]


def kind(raw):
    if raw.startswith(b'\x89PNG\r\n\x1a\n'): return 'png'
    if raw.startswith(b'\xff\xd8\xff'): return 'jpeg'
    if raw[:6] in (b'GIF87a', b'GIF89a'): return 'gif'
    if raw[:4] == b'RIFF' and raw[8:12] == b'WEBP': return 'webp'
    if re.match(rb'\s*(<\?xml[^>]*>\s*)?(<!--.*?-->\s*)*(<!DOCTYPE svg[^>]*>\s*)?<svg[\s>]', raw[:4096], re.S): return 'svg+xml'
    return None


def fetch(url):
    end = time.monotonic() + SECONDS
    for _ in range(HOPS + 1):
        u = urlsplit(url)
        port = {'http': 80, 'https': 443}.get(u.scheme)
        if not port or not u.hostname or u.port not in (None, port) or u.username is not None:
            return None
        left = lambda: max(0.1, end - time.monotonic())
        sock = socket.create_connection((public_ip(u.hostname, port), port), timeout=left())
        try:
            if port == 443:
                sock = ssl.create_default_context().wrap_socket(sock, server_hostname=u.hostname)
            c = http.client.HTTPConnection(u.hostname, port); c.sock = sock
            path = (u.path or '/') + ('?' + u.query if u.query else '')
            c.request('GET', path.encode('ascii', 'ignore').decode().replace(' ', '%20'), headers={'User-Agent': 'moj', 'Accept': 'image/*'})
            r = c.getresponse()
            if r.status in (301, 302, 303, 307, 308):
                url = urljoin(url, r.getheader('Location') or ''); continue
            if r.status != 200:
                return None
            raw = b''
            while len(raw) <= MAX_BYTES:
                sock.settimeout(left())
                b = r.read1(1 << 16)
                if not b: break
                raw += b
                if time.monotonic() > end: return None
            k = kind(raw)
            return None if len(raw) > MAX_BYTES or not k else 'data:image/%s;base64,%s' % (k, base64.b64encode(raw).decode())
        finally:
            sock.close()
    return None


if __name__ == '__main__':
    try:
        out = fetch(sys.argv[1])
    except Exception:
        out = None
    if not out: sys.exit(1)
    sys.stdout.write(out)

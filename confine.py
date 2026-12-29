#!/usr/bin/python3 -I
"""confine.py - roda UM programa que le arquivo de gente (pandoc, ImageMagick, LibreOffice, ghostscript...) enxergando so
o que ele precisa (28/12/2026). Uso, pelo confine.sh:

  confine.py [--rw PASTA]... [--ro CAMINHO]... [--sym] [--office] [--net] [--env NOME]... -- programa args...

O que o programa alcanca:
  * leitura e execucao: /usr /bin /sbin /lib* /etc e o codigo do MOJ (a pasta do mojtools e MOJ_CONFINE_RO);
  * escrita: so as pastas dadas por --rw (sem criar dispositivo, fifo nem link simbolico; --sym libera o link, para o tar
    de um pacote: escrever ATRAVES dele para fora da pasta continua proibido); /dev/null e afins;
  * leitura: os caminhos dados por --ro (arquivo ou pasta);
  * rede: nenhuma, nem os servicos locais da maquina. --net libera TCP nas portas 53, 80 e 443 e UDP (a resolucao de
    nomes; o kernel nao limita a porta dele) - so o pandoc de texto com figura de link; quem confere o endereco e o
    fetch-image.py;
  * --office (LibreOffice): ele cria e apaga um soquete com nome fixo direto no /tmp, sem olhar o TMPDIR. A opcao da SO
    criar soquete e apagar arquivo ali; ler, listar e escrever no /tmp continuam fechados;
  * ambiente: so a lista de _ENV mais o que --env nomear (as variaveis da requisicao trazem a credencial da sessao).
O /tmp de todos fica fechado: TMPDIR e a primeira --rw. Programa que ignora o TMPDIR (o tmpfile() da libc: paps 0.8 fazendo
PostScript pela cairo) nao tem temporario, e alguns saem com rc 0 e nada escrito: confira a SAIDA, nao so o rc.
Arquivo ja aberto por quem chamou passa SO por stdin, stdout e stderr (<, >): os outros descritores (uma trava de flock,
por exemplo) sao fechados antes do programa. Por isso `<(...)` nao serve de argumento.

Quem impoe e o KERNEL: Landlock (arquivos) + seccomp (soquetes, io_uring). O programa chamado nao tem como desfazer, e
os filhos dele herdam. Custo: uma largada do python (~15 ms).

Com MOJ_CONFINE=must (a imagem do servidor) o kernel tem de dar a protecao INTEIRA, senao NAO roda e sai 126: Landlock ABI 3
(Linux 6.2; antes dela da para truncar arquivo de fora) e, com --net, ABI 4 (6.7, as portas). Sem o must (maquina do autor,
Mac), roda com o que o kernel tiver, e sem Landlock diz isso no stderr. MOJ_CONFINE=off desliga.
"""
import ctypes
import os
import resource
import shutil
import signal
import struct
import sys

_ENV = ("PATH", "LANG", "LANGUAGE", "TZ", "TMPDIR", "HOME", "TERM", "SOURCE_DATE_EPOCH", "MOJTOOLS_DIR", "MOJ_CONFINE",
        "MOJ_CONFINE_RO")
_ENV_PRE = ("LC_", "MAGICK_", "MOJ_HTML_", "MOJ_STMT_", "STMT_", "FONTCONFIG_", "SAL_")
_SYS = ("/usr", "/bin", "/sbin", "/lib", "/lib32", "/lib64", "/etc", "/opt/libreoffice", "/var/cache/fontconfig",
        "/var/lib/ghostscript", "/var/lib/libreoffice", "/var/spool/libreoffice")
_DEV = ("/dev/null", "/dev/zero", "/dev/full", "/dev/random", "/dev/urandom", "/dev/tty")

# direitos do Landlock (linux/landlock.h)
EXEC, WRITE, READ, READDIR, RMDIR, RMFILE = 1, 2, 4, 8, 16, 32
MK_CHAR, MK_DIR, MK_REG, MK_SOCK, MK_FIFO, MK_BLOCK, MK_SYM = 64, 128, 256, 512, 1024, 2048, 4096
REFER, TRUNC, IOCTL = 8192, 16384, 32768
FILE_ONLY = EXEC | WRITE | READ | TRUNC | IOCTL

libc = ctypes.CDLL(None, use_errno=True)
libc.syscall.restype = ctypes.c_long


def warn(msg):
    sys.stderr.write("confine: " + msg + "\n")


def die(msg, rc=126):
    warn(msg)
    sys.exit(rc)


def call(nr, *a):
    return libc.syscall(ctypes.c_long(nr), *a)


def abi():
    v = call(444, None, ctypes.c_size_t(0), ctypes.c_uint32(1))
    return int(v) if v > 0 else 0


def landlock(ver, ro, rw, net, sym, office):
    fs = (1 << 13) - 1
    if ver >= 2:
        fs |= REFER
    if ver >= 3:
        fs |= TRUNC
    if ver >= 5:
        fs |= IOCTL
    # rede (portas TCP: 1 = escutar, 2 = ligar) desde a ABI 4; escopo (sinal, soquete abstrato) desde a 6
    attr = struct.pack("=QQQ", fs, 3 if ver >= 4 else 0, 3 if ver >= 6 else 0)
    size = 8 if ver < 4 else 16 if ver < 6 else 24
    buf = ctypes.create_string_buffer(attr[:size], size)
    fd = call(444, buf, ctypes.c_size_t(size), ctypes.c_uint32(0))
    if fd < 0:
        raise OSError(ctypes.get_errno(), "create_ruleset")

    def allow(path, rights):
        try:
            p = os.open(path, os.O_PATH | os.O_CLOEXEC)
        except OSError:
            return False
        if not os.path.isdir(path):
            rights &= FILE_ONLY
        rule = ctypes.create_string_buffer(struct.pack("=Qi", rights & fs, p), 12)
        r = call(445, ctypes.c_int(fd), ctypes.c_int(1), rule, ctypes.c_uint32(0))
        e = ctypes.get_errno()
        os.close(p)
        if r != 0:
            raise OSError(e, "add_rule " + path)
        return True

    for p in _SYS:
        allow(p, EXEC | READ | READDIR)
    for p in _DEV:
        allow(p, READ | WRITE | IOCTL)
    for p in ro:
        allow(p, EXEC | READ | READDIR)
    for p in rw:
        if not allow(p, EXEC | WRITE | READ | READDIR | RMDIR | RMFILE | MK_DIR | MK_REG | MK_SOCK | REFER | TRUNC
                     | (MK_SYM if sym else 0)):
            raise OSError(2, "pasta de trabalho " + p)
    if office:
        allow("/tmp", MK_SOCK | RMFILE)
    for port in (53, 80, 443) if net and ver >= 4 else ():
        rule = ctypes.create_string_buffer(struct.pack("=QQ", 2, port), 16)
        if call(445, ctypes.c_int(fd), ctypes.c_int(2), rule, ctypes.c_uint32(0)) != 0:
            raise OSError(ctypes.get_errno(), "add_rule porta")
    if call(446, ctypes.c_int(fd), ctypes.c_uint32(0)) != 0:
        raise OSError(ctypes.get_errno(), "restrict_self")
    os.close(fd)


# seccomp: so x86_64 e aarch64; nos outros (nao ha servidor neles) fica o Landlock sozinho
_NR = {"x86_64": (0xC000003E, 41, 42, 53, 425), "aarch64": (0xC00000B7, 198, 203, 199, 425)}


def seccomp(net):
    m = os.uname().machine
    if m not in _NR:
        return
    arch, n_socket, n_connect, n_pair, n_uring = _NR[m]
    deny, ok = (0x06, 0, 0, 0x00050000 | 1), (0x06, 0, 0, 0x7FFF0000)      # EPERM, deixa
    kill, low4 = (0x06, 0, 0, 0x80000000), (0x54, 0, 0, 0xF)               # mata; o tipo do soquete sem os sinalizadores

    def load(k):
        return (0x20, 0, 0, k)                                    # A = seccomp_data[k] (16 = 1o argumento, 24 = 2o)

    def jeq(k, t, f):
        return (0x15, t, f, k)
    prog = [load(4), jeq(arch, 1, 0), kill, load(0)]
    if m == "x86_64":                                             # ABI x32: os mesmos numeros com o bit 30
        prog += [(0x35, 0, 1, 0x40000000), deny]

    def when(nr, *body):
        prog.extend([jeq(nr, 0, len(body)), *body])
    when(n_uring, deny)                                           # io_uring faria soquete por fora desta lista
    # datagrama local manda para qualquer endereco sem `connect`, ate pelo par de um socketpair
    when(n_pair, load(24), low4, jeq(2, 0, 1), deny, ok)
    if net:                                                       # IPv4, IPv6 e netlink (a libc, ao resolver nome); local nao
        when(n_socket, load(16), jeq(2, 3, 0), jeq(10, 2, 0), jeq(16, 1, 0), deny, ok)
    else:                                                         # soquete local proprio, de fluxo (LibreOffice); ligar em alguem nao
        when(n_connect, deny)
        when(n_socket, load(16), jeq(1, 0, 3), load(24), low4, jeq(1, 1, 0), deny, ok)
    prog.append(ok)
    raw = b"".join(struct.pack("=HBBI", *i) for i in prog)
    code = ctypes.create_string_buffer(raw, len(raw))

    class Prog(ctypes.Structure):
        _fields_ = [("len", ctypes.c_ushort), ("filter", ctypes.c_void_p)]
    fp = Prog(len(prog), ctypes.addressof(code))
    if libc.prctl(22, 2, ctypes.byref(fp), 0, 0) != 0:
        raise OSError(ctypes.get_errno(), "seccomp")


def main():
    ro, rw, keep, net, sym, office, a = [], [], set(_ENV), False, False, False, sys.argv[1:]
    while a:
        o = a.pop(0)
        if o == "--":
            break
        if o == "--net":
            net = True
        elif o == "--sym":
            sym = True
        elif o == "--office":
            office = True
        elif o in ("--rw", "--ro", "--env") and a:
            v = a.pop(0)
            if o == "--env":
                keep.add(v)
            elif v:
                (rw if o == "--rw" else ro).append(os.path.realpath(v))
        else:
            die("opcao desconhecida: " + o, 2)
    if not a:
        die("falta o programa", 2)
    for p in rw:
        if p == "/" or not os.path.isdir(p):
            die("--rw pede uma pasta: " + p, 2)
    ro.append(os.path.dirname(os.path.realpath(__file__)))
    ro += [p for p in os.environ.get("MOJ_CONFINE_RO", "").split(":") if p]
    if net:                                                       # o resolv.conf costuma ser link para o /run
        ro.append(os.path.realpath("/etc/resolv.conf"))
    prog = shutil.which(a[0])                                     # o programa pode morar fora do /usr (~/.local/bin do autor)
    if prog:
        ro.append(os.path.realpath(prog))
    env = {k: v for k, v in os.environ.items() if k in keep or k.startswith(_ENV_PRE)}
    # temporario e casa do programa: a 1a pasta de trabalho (o /tmp de todos nao entra)
    if rw:
        env["TMPDIR"] = env["HOME"] = rw[0]
    else:
        env.pop("TMPDIR", None)
        env["HOME"] = "/nonexistent"
    mode = os.environ.get("MOJ_CONFINE", "")
    if mode != "off":
        ver = abi() if sys.platform == "linux" else 0
        try:
            if ver < 1:
                raise OSError(38, "kernel sem Landlock")
            if mode == "must" and ver < (4 if net else 3):
                raise OSError(38, "Landlock ABI %d, antiga demais" % ver)
            if libc.prctl(38, 1, 0, 0, 0) != 0:
                raise OSError(ctypes.get_errno(), "no_new_privs")
            landlock(ver, ro, rw, net, sym, office)
            seccomp(net)
        except OSError as e:
            if mode == "must" or ver >= 1:
                die("nao deu para confinar (%s: %s); %s nao foi executado" % (e.args[1], os.strerror(e.args[0]), a[0]))
            warn("sem Landlock neste sistema: %s roda sem confinamento" % a[0])
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))              # nada de core com o arquivo de alguem dentro
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)                 # o python liga o ignorar, e isso atravessa o exec
    os.closerange(3, os.sysconf("SC_OPEN_MAX") if os.sysconf("SC_OPEN_MAX") > 0 else 65536)      # so o stdin, stdout e stderr passam
    try:
        os.execvpe(a[0], a, env)
    except OSError as e:
        die("%s: %s" % (a[0], e.strerror), 127)


if __name__ == "__main__":
    main()

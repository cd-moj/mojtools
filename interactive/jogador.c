/* mojtools/interactive/jogador.c — roda o PROGRAMA DO ALUNO de um problema interativo no contexto dele. O driver (run.sh)
 * o chama na frente do comando do jogador; o prep.sh o compila (estático, no mesmo cache do árbitro).
 *
 *   jogador <comando> [args…]    sai com o exit do comando, ou morre do mesmo sinal
 *
 * O CONTEXTO (namespaces de usuário, montagem, processos e IPC, dentro da jaula):
 *   leitura e execução   a raiz da jaula e os arquivos dele em /tmp/dir, tudo só leitura (o /dev também)
 *   escrita              um /tmp e um /dev/shm só dele; começa em /tmp/jogador, que é também o TMPDIR
 *   processos            só os dele; quando o programa termina, os filhos que deixou terminam junto, ANTES de este sair
 *   a conversa           os descritores 0, 1 e 2, já abertos pelo driver
 *   namespaces           não abre outros
 * O /tmp do driver (teste, árbitro, logs, resultado) e os processos do driver não existem para ele.
 *
 * RESERVA, se a máquina não deixa criar o namespace: Landlock, com as mesmas pastas (do /tmp, só /tmp/jogador). Vale menos: os processos continuam à
 * vista e, abaixo da ABI 6, ao alcance de sinal; o Landlock também não trata de modo de arquivo. Quem segura aí é o run.sh,
 * que descarta o resultado quando algo dele não terminou direito. O modo em uso fica em /tmp/jogador.modo, e o run.sh avisa
 * quando não é "namespaces" (o check-deps.sh confere a máquina).
 *
 * -DSEM_NS e -DABI_MAX=n: só para o teste (como roda numa máquina sem um ou outro). */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define CASA "/tmp/jogador"

static void die(const char *what) {
  fprintf(stderr, "jogador: %s: %s\n", what, strerror(errno));
  _exit(126);
}

static int grava(const char *path, const char *s) {
  int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
  int ok = fd >= 0 && write(fd, s, strlen(s)) == (ssize_t)strlen(s);
  if (fd >= 0) close(fd);
  return ok;
}

/* o programa, já no contexto dele: só stdin, stdout e stderr passam */
static void roda(char **argv) {
  if (chdir(CASA) == 0) setenv("TMPDIR", CASA, 1);
  for (int fd = 3; fd < 1024; fd++) close(fd);
  execvp(argv[1], argv + 1);
  fprintf(stderr, "jogador: %s: %s\n", argv[1], strerror(errno));
  _exit(errno == ENOENT ? 127 : 126);
}

/* ---------- namespaces ---------- */

/* a árvore de arquivos do jogador; 0 se alguma parte não deu (e aí nada disto vale: usa-se a reserva) */
static int monta(uid_t uid, gid_t gid) {
  char s[64];
  struct { uint64_t set, clr, propagation, userns; } ro = { 1 /* MOUNT_ATTR_RDONLY */, 0, 0, 0 }, rw = { 0, 1, 0, 0 };
  const unsigned long f = MS_NOSUID | MS_NODEV;
  if (!grava("/proc/self/setgroups", "deny")) return 0;
  snprintf(s, sizeof s, "%u %u 1", uid, uid); if (!grava("/proc/self/uid_map", s)) return 0;
  snprintf(s, sizeof s, "%u %u 1", gid, gid); if (!grava("/proc/self/gid_map", s)) return 0;
  if (mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL)) return 0;
  /* um /tmp novo, com o /tmp/dir de antes dentro */
  int dir = open("/tmp/dir", O_PATH | O_DIRECTORY | O_CLOEXEC);
  if (dir < 0 || mount("tmpfs", "/tmp", "tmpfs", f, "mode=1777")) return 0;
  if (mkdir("/tmp/dir", 0755) || mkdir(CASA, 0755)) return 0;
  snprintf(s, sizeof s, "/proc/self/fd/%d", dir);
  if (mount(s, "/tmp/dir", NULL, MS_BIND | MS_REC, NULL)) return 0;
  close(dir);
  if (syscall(442 /* mount_setattr */, AT_FDCWD, "/", 0x8000 /* AT_RECURSIVE */, &ro, sizeof ro)) return 0;
  if (syscall(442, AT_FDCWD, "/tmp", 0, &rw, sizeof rw)) return 0;        /* só ele: o /tmp/dir, montado dentro, segue leitura */
  if (mount("tmpfs", CASA, "tmpfs", f, "mode=0755")) return 0;
  if (mount("tmpfs", "/dev/shm", "tmpfs", f | MS_NOEXEC, "mode=1777")) return 0;
  if (mount("proc", "/proc", "proc", f | MS_NOEXEC, NULL)) return 0;
  grava("/proc/sys/user/max_user_namespaces", "0");      /* limite deste namespace; se não der, o contexto já montado vale mais que a reserva */
  return 1;
}

/* o processo 1 do namespace: monta, larga os privilégios, roda o programa e devolve o fim dele por `fd` */
static void init(int fd, uid_t uid, gid_t gid, char **argv) {
  struct { uint32_t version; int pid; } h = { 0x20080522, 0 };
  uint32_t zero[6] = { 0 };
  int st = 0;
  pid_t p, w;
  prctl(PR_SET_PDEATHSIG, SIGKILL);
  int ok = monta(uid, gid) && !prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) && !syscall(SYS_capset, &h, zero)
           && !prctl(PR_SET_DUMPABLE, 0) && setsid() >= 0;
  if (write(fd, &ok, sizeof ok) != sizeof ok || !ok) _exit(0);
  if ((p = fork()) == 0) roda(argv);
  if (p < 0) die("fork");
  for (int i = 0; i < 3; i++) close(i);
  while ((w = wait(&st)) != p) if (w < 0 && errno != EINTR) _exit(1);
  if (write(fd, &st, sizeof st) != sizeof st) _exit(1);
  _exit(0);                              /* o kernel termina quem sobrou no namespace antes de este processo acabar */
}

/* só volta se não deu para criar o contexto (e o programa não rodou) */
static void com_namespaces(char **argv) {
  int fd[2], ok = 0, st = SIGKILL, tem;
  uid_t uid = getuid();
  gid_t gid = getgid();
  if (pipe2(fd, O_CLOEXEC)) return;
  pid_t p = syscall(SYS_clone, SIGCHLD | CLONE_NEWUSER | CLONE_NEWNS | CLONE_NEWPID | CLONE_NEWIPC, 0, 0, 0, 0);
  if (p < 0) { close(fd[0]); close(fd[1]); return; }
  if (p == 0) { close(fd[0]); init(fd[1], uid, gid, argv); }
  close(fd[1]);
  tem = read(fd[0], &ok, sizeof ok) == sizeof ok && ok;
  if (tem) {
    grava("/tmp/jogador.modo", "namespaces\n");
    if (read(fd[0], &st, sizeof st) != sizeof st) st = SIGKILL;       /* o init foi morto (falta de memória): idem */
  }
  close(fd[0]);
  while (waitpid(p, NULL, 0) < 0 && errno == EINTR) {}
  if (!tem) return;
  if (WIFSIGNALED(st)) {
    sigset_t nada;
    sigemptyset(&nada);
    signal(WTERMSIG(st), SIG_DFL);
    sigprocmask(SIG_SETMASK, &nada, NULL);
    kill(getpid(), WTERMSIG(st));
    _exit(128 + WTERMSIG(st));
  }
  _exit(WEXITSTATUS(st));
}

/* ---------- a reserva: Landlock (linux/landlock.h à mão: o cabeçalho de quem compila pode ser antigo) ---------- */

enum { EXEC = 1, WRITE = 2, READ = 4, LIST = 8, REFER = 1 << 13, TRUNC = 1 << 14 };
#define SEE (EXEC | READ | LIST)
#define ON_FILE (EXEC | WRITE | READ | TRUNC)
struct ruleset { uint64_t fs, net, scoped; };
struct rule { uint64_t allowed; int32_t fd; } __attribute__((packed));

static uint64_t handled;
static int rs;

/* o que não existe (ou é link: o alvo tem a regra dele) fica de fora */
static void allow(const char *path, uint64_t rights) {
  struct stat st;
  int fd = open(path, O_PATH | O_NOFOLLOW | O_CLOEXEC);
  if (fd < 0) return;
  if (fstat(fd, &st) == 0 && !S_ISLNK(st.st_mode)) {
    struct rule r = { (S_ISDIR(st.st_mode) ? rights : rights & ON_FILE) & handled, fd };
    if (r.allowed && syscall(445, rs, 1, &r, 0) != 0) die(path);
  }
  close(fd);
}

static void com_landlock(void) {
  long abi = syscall(444, NULL, 0, 1);
  char path[4096], modo[32];
  struct dirent *e;
#ifdef ABI_MAX
  if (abi > ABI_MAX) abi = ABI_MAX;
#endif
  if (abi < 1) { grava("/tmp/jogador.modo", "nenhum\n"); return; }
  snprintf(modo, sizeof modo, "landlock %ld\n", abi);
  grava("/tmp/jogador.modo", modo);
  /* tudo o que esta ABI sabe negar nos arquivos, menos o ioctl de dispositivo (ABI 5) */
  handled = (1u << 13) - 1;
  if (abi >= 2) handled |= REFER;
  if (abi >= 3) handled |= TRUNC;
  struct ruleset a = { handled, 0, abi >= 6 ? 3 : 0 };        /* escopo: soquete abstrato e sinal */
  rs = syscall(444, &a, abi >= 6 ? sizeof a : sizeof a.fs, 0);
  if (rs < 0) die("landlock_create_ruleset");
  DIR *d = opendir("/");
  if (!d) die("/");
  while ((e = readdir(d))) {
    if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..") || !strcmp(e->d_name, "tmp")) continue;
    snprintf(path, sizeof path, "/%s", e->d_name);
    allow(path, SEE);
  }
  closedir(d);
  allow("/dev", SEE | WRITE | TRUNC);
  allow("/dev/shm", handled);
  allow("/tmp/dir", SEE);
  allow(CASA, handled);
  allow("/tmp/fifo.out", READ);
  allow("/tmp/fifo.in", WRITE | TRUNC);
  allow("/tmp/aluno.log", WRITE | TRUNC);
  if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) die("no_new_privs");
  if (syscall(446, rs, 0) != 0) die("landlock_restrict_self");
}

int main(int argc, char **argv) {
  if (argc < 2) { fprintf(stderr, "uso: jogador <comando> [args]\n"); return 2; }
#ifndef SEM_NS
  com_namespaces(argv);
#endif
  com_landlock();
  roda(argv);
}

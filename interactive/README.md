# mojtools/interactive — driver comum de PROBLEMA INTERATIVO

Infra normalizada para problemas em que a solução do aluno **conversa com um árbitro**
por stdin/stdout dentro da jaula. **Tutorial de autoria (comece por aqui):
[`docs/problema-interativo.md`](../docs/problema-interativo.md).**

| arquivo | vira no pacote | papel |
|---|---|---|
| `run.sh` | `scripts/c/run.sh` (+ symlinks `scripts/<lang> -> c`) — **CÓPIA REAL**, mas o juiz roda o DAQUI quando a cópia está em `run.sh.versoes` | roda árbitro+jogador cruzados por FIFOs (`stdbuf -oL`, `/bin/time` nos dois), materializa o RESULTADO em `/tmp/out`, trata TL (TERM), RTE, SIGPIPE do árbitro (= jogador sumiu ⇒ RTE/WA, nunca UE) e crash real do árbitro (UE). Regressão: `test-driver.sh` (com o SIGPIPE normal e ignorado, e os modelos do guia; rodar em dev/container, usa /tmp fixo). Driver ÚNICO — dispatch por extensão do `$BIN` (compilados, `.py`, `.sh`; melhor esforço `.js`/`.class`). |
| `prep.sh` | `scripts/c/prep.sh` = **STUB** (`prep-stub.sh`; roda no HOST) | materializa o árbitro (em `$IA_DIR`, que entra na jaula como `/tmp/moj`; ou em `$workdir/arbitro`, se o `run.sh` foi editado ou no smoke) a partir de `scripts/arbitro.{cpp,cc,py,sh}` (ou `scripts/arbitro` pronto). C++ compila com `-static` (roda dentro do rootfs) e cache em `<pkg>/.arbitro-cache/` (fora do tl-checksum; o FONTE entra no checksum), com `flock` (juiz multi-slot). Usa o `g++` do host ou — o caso normal num juiz — o da rootfs via `bwrap`, **bindando tudo sob `/tmp`** (a rootfs é `/` READ-ONLY: bindar caminho do host lá dentro é `Can't mkdir parents` ⇒ árbitro não compila ⇒ UE). Sourced — nunca `exit`. |
| `jogador.c` | — (o `prep.sh` o compila, no mesmo cache) | abre o contexto do programa do aluno (namespaces) e o executa (seção abaixo). |
| `run.sh.versoes` | — | sha256 de cada versão do `run.sh`; o `prep.sh` decide por ela se o driver do pacote é o nosso ou foi editado. O `make check` cobra a versão atual. |
| `testlib-adapter.sh` | — (o `prep.sh` o copia p/ `arbitro` a cada julgamento) | árbitro C++ com `#include "testlib.h"`: o binário vira `arbitro.bin` e este script, na JAULA, o chama com os 4 argumentos do `registerInteraction` e traduz o exit code p/ o protocolo (tabela abaixo). Regressão: `test-testlib.sh` (`make test-interactive-testlib`). |
| `compare.sh` | `scripts/compare.sh` = **STUB** (`compare-stub.sh`; o juiz o reconhece pelo conteúdo e roda este arquivo direto) | veredicto por teste a partir de `/tmp/out`, lido como bytes (`test-compare.sh`): vazio ou ilegível ⇒ **13**=UE; última linha `WRONG …` ⇒ **6**=WA; senão ⇒ **4**=AC + ecoa `SCORE=<resultado>`. Problema pode substituir por um custom (ex.: razão contra `tests/output`, padrão fcte-delivery). |
| `summary-score.sh` | `scripts/summary.sh` = **STUB** (`summary-stub.sh`, com `--score`) | ranking: soma os `SCORE` dos testes AC; qualquer WA zera; RE/TLE/MLE num teste não soma nem zera; sem nenhum teste aceito, o veredicto é o dos testes (`Runtime Error, Score 0, …`), nunca `Accepted`; sobrescreve `FINALRESP` (+`SCORE`/`SCORE_MAX`/`SCORE_KIND=rank`). |
| `install-interactive.sh` | — | instala tudo: `install-interactive.sh <pkg> <arbitro> [--score] [--langs "…"] [--keep-compare]` + smoke do prep. |

**Regra:** driver que roda **no HOST** vai p/ o pacote como **stub** (aponta p/ o canônico daqui —
`build-and-test.sh` exporta `MOJTOOLS_DIR`); só o `run.sh`, que **entra na JAULA**, é **cópia real**, e a cópia que o autor
não editou é trocada pelo canônico no julgamento. Assim um
bug no driver se conserta em UM lugar, e não em cada pacote já empacotado (foi o que aconteceu com o
bind do `bwrap`: nasceu replicado em 198 pacotes).

## Fluxo dentro da jaula

```
          /tmp/in (teste, RO)
              │ argv[1]
        ┌─────▼──────┐   stdout ──► /tmp/fifo.out ──► stdin ┌──────────┐
        │  ÁRBITRO   │                                      │ JOGADOR  │
        │ (arbitro)  │   stdin ◄── /tmp/fifo.in ◄── stdout  │  ($BIN)  │
        └─────┬──────┘                                      └──────────┘
              │ stderr = log; ÚLTIMA linha = RESULTADO
              ▼
        /tmp/arbitro.log ──(driver materializa)──► /tmp/out ──► compare.sh
```

## O contexto do jogador (31/12/2026)

O jogador roda pelo `jogador` (`jogador.c`), que abre namespaces próprios dentro da jaula (usuário, montagem, processos e
IPC) e chama o programa. A regra vale para ele e para os filhos:

| | o jogador |
|---|---|
| a raiz da jaula, `/dev` incluído, e os arquivos dele em `/tmp/dir` | só leitura e execução |
| `/tmp` e `/dev/shm` | dele, vazios no começo: lê e grava. A pasta inicial, que é também o `TMPDIR`, é `/tmp/jogador` |
| stdin, stdout e stderr | já abertos pelo driver |
| namespaces | não abre outros |
| processos | só os dele. Os filhos que ele deixa terminam antes de o driver ler o resultado |
| o `/tmp` do driver (teste, árbitro, logs, resultado) e os processos do driver | não existem para ele |

- **O que é do driver não passa pelo diretório da compilação.** O `build-and-test.sh` passa `IA_DIR`; o `prep.sh` materializa lá
  o árbitro e o `jogador` e devolve em `IA_RUN` o driver a rodar. O `binfile.sh` vai para a mesma pasta, que o `cage-run.sh`
  monta em `/tmp/moj` (`MOJ_CAGE_ARBITRO`) só para rodar os testes.
- **Que driver roda:** o daqui, se o `scripts/<lang>/run.sh` do pacote está em `run.sh.versoes`. Mudou o `run.sh`? Troque o
  hash de cima se a versão ainda não foi publicada; se foi, acrescente o novo e não tire nenhum.
- **Só vale resultado de árbitro que terminou, lido até o fim.** Sem o registro inteiro do `time` dele, num TERM, ou se a
  leitura do log não terminou com exit 0, o driver aceita no máximo uma linha `WRONG`. O `compare.sh` dá UE se não consegue
  ler o resultado.
- **Reserva:** se a máquina não deixa abrir o namespace, vale o Landlock com as mesmas pastas (do `/tmp`, só
  `/tmp/jogador`). O driver põe um `AVISO` no `run-trace.log`, e o `check-deps.sh` confere a máquina. Na reserva o jogador ainda vê os outros processos e,
  abaixo da ABI 6 (kernel < 6.12), pode mandar sinal a eles; quem segura é a regra de cima, que troca o resultado por UE.
- **Sem namespace e sem Landlock** (kernel < 5.13, ou os dois desligados) o jogador roda sem contexto próprio, e o veredicto de
  interativo nessa máquina não é garantido. O `AVISO` diz `nenhum`: acerte a máquina antes de pôr o juiz para julgar interativo.
- **Custo:** uns 4 ms por teste (dev).

Regressão: `test-contexto.sh` (`make test-interactive-contexto`), que roda também na reserva com o Landlock 4 (kernel 6.8) e sem
nada (`-DSEM_NS` e `-DABI_MAX`, no `jogador.c`).

## Semântica de veredictos (o RESULTADO do árbitro manda)

| situação | veredicto |
|---|---|
| resultado = score/info | **Accepted** (exit do jogador é ignorado — jogo concluído) |
| resultado = `WRONG <motivo>` | **Wrong Answer** (mesmo se o jogador morreu — decisão do árbitro) |
| resultado = `WRONG EOF <motivo>` (01/01/2027: a conversa acabou no meio) | jogador morreu ⇒ **Runtime Error** (driver exit 3); só saiu ⇒ **Wrong Answer** com o motivo. Driver anterior: WA |
| sem resultado + jogador morreu (non-zero/sinal) | **Runtime Error** (driver exit 3) |
| sem resultado + jogador ok | **UE** (compare exit 13 — anormal, investigar) |
| árbitro morto por **SIGPIPE** (o jogador fechou o pipe — RE clássico de aluno) | resultado explícito/`WRONG` do árbitro MANDA; senão jogador morto ⇒ **RTE**; jogador saiu 0 ⇒ **WA** sintético "encerrou sem ler a resposta" |
| árbitro morto por OUTRO sinal | **UE** (resultado invalidado — erro do juiz/setter) |
| árbitro exit ≠ 0 (contrato manda 0) | `/tmp/out`/última linha `WRONG` valem; senão jogador morto ⇒ **RTE** (fecha o AC falso do `BrokenPipeError` py); senão **UE**. Linha de log NUNCA vira resultado de árbitro anormal (não-`WRONG` ⇒ compare daria AC) |
| sem o registro de término do árbitro | **UE** (ou WA, se a última linha é `WRONG`) |
| tempo medido > TL | **TLE** (o juiz manda TERM; driver sai 0) |

**SIGPIPE: no juiz ele chega IGNORADO, e deve continuar assim.** O agente é serviço do systemd (`IgnoreSIGPIPE=yes`) e a jaula
herda. Quem dá o RTE do programa que quebra é o `WRONG EOF` do árbitro, não o sinal. A linha "morto por SIGPIPE" da tabela só
acontece fora do juiz (terminal, CI); no juiz a escrita falha, o árbitro segue e o resultado dele manda. Devolver o sinal ao
padrão na jaula não daria RTE a quem morre no meio (os árbitros dos modelos já se protegem do sinal) e tiraria o AC de quem
acerta e sai sem ler a última linha de um árbitro sem proteção. Medido em 01/01/2027 em 44 pacotes interativos do acervo, 244
programas em cada estado: nenhum veredicto muda. O `test-driver.sh` cobra os dois estados.

## Árbitro com a testlib (31/12/2026)

O autor escreve só o `#include "testlib.h"` (guia: [`docs/problema-interativo.md`](../docs/problema-interativo.md)). Tudo
mora no mojtools, fora do pacote: pacote já instalado não muda.

| testlib | exit | o adaptador entrega ao driver | veredicto |
|---|---|---|---|
| `_ok` | 0 | `ok <mensagem>`, ou só o número (score) | AC |
| `_wa` | 1 | `WRONG <mensagem>` | WA |
| `_pe`, `_dirt` | 2, 4 | `WRONG wrong output format: <mensagem>` | WA |
| fim inesperado da entrada (`-DENABLE_UNEXPECTED_EOF`) | 8 | `WRONG o programa encerrou antes…` | WA |
| qualquer um dos de cima, com o stdin no fim **e** o jogador morto (`/tmp/aluno.time`) | 0–8 | exit 1, sem resultado | RTE |
| `_fail`, `_points`, `_pc` (`-DPC_BASE_EXIT_CODE=50`), crash | 3, 7, 50+, 128+ | morre por SIGABRT | UE |
| sem `quitf` | — | nada: vale a última linha do stderr | — |

- **UE por SIGABRT, e não por exit ≠ 0:** com o jogador morto o driver lê exit ≠ 0 como RTE, e quando o árbitro dá `_fail`
  o jogador costuma morrer junto.
- **RTE pelo fim da entrada:** o `prep.sh` acrescenta uma linha ao `quit` da cópia da testlib, que deixa `<report-file>.eof`
  quando o stdin já acabou. O `time` do jogador segura o mesmo FIFO; se o stdin acabou, ele já saiu e o `aluno.time` está
  completo. Por isso o veredicto não depende de quem termina antes. Sem o `.eof`, o resultado do árbitro manda.
- **SIGPIPE ignorado**, como no Polygon: quem acerta e sai sem ler a última linha continua certo. Não dá para contar com o
  SIGPIPE de qualquer forma: o agente é serviço do systemd (`IgnoreSIGPIPE=yes`) e a jaula herda o sinal ignorado.
- **`skipBom` no stdin:** na testlib 0.9.40 (a vendorada) o `registerInteraction` procura um BOM no stdin, ou seja, espera
  o jogador falar, e todo interactor que fala primeiro trava. O `prep.sh` aplica o conserto do upstream (issue #160, PR
  #161) só na cópia que compila com o árbitro. A vendorada fica como está: mudá-la recompila todos os checkers e altera os
  validadores. Com uma testlib já consertada o `sed` não acha nada e pode sair.
- `arbitro-lint.sh` diz o que o interactor usa e o MOJ não tem (`tout`, `ans`). O instalador recusa quem escreve em `tout` e
  nunca reprova (`--tout-ok` força); o `validate-problem.sh` avisa (`arbitro-tout-sem-reprovar`, `arbitro-le-ans`).
- `tout` vai p/ `/dev/null`; o answer-file é vazio, com um nome que explica a si mesmo na mensagem do `_fail`.

## Limitações v1

- Dispatch de jogador TESTADO: compilados (ELF), `py`, `sh`, **`java`** (roda a classe com
  `main`, eleita pelo `lang/java/compile.sh`) e **`kt`** (`java -jar` do jar do `kotlinc
  -include-runtime`); melhor esforço `js`; `cs`/`riscv`/`spim`/`apl`/`pl` sem dispatch —
  restrinja as linguagens do problema às suportadas.
- **JVM ignora o `stdbuf -oL`** do driver (I/O próprio): solução Java/Kotlin PRECISA de
  `System.out.flush()` a cada resposta, senão trava (TLE). Diga isso no enunciado — o
  guia de autoria tem os modelos.
- **TL e memória INCLUEM o árbitro** (mesmo cgroup/tempo real): calibre com folga
  (`TLMOD[calibrafactor]`, `CALIBRATIONTL`) e lembre disso ao definir `MEMLIMITMB`. Com o relógio de
  CPU (`TLCLOCK=cpu`) também: o tempo cobrado é o user+sys da jaula inteira, árbitro e jogador. O jogador
  que trava esperando o árbitro (sem `flush`) não gasta CPU e leva TLE no teto de parede.
- Score contínuo só via `summary.sh` (`--score`); por teste o veredicto é binário.
- Linguagem SEM o driver julga NÃO-interativamente (errado em silêncio) — por isso o
  instalador cobre todas as linguagens de `mojtools/lang/` por default.

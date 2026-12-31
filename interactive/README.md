# mojtools/interactive — driver comum de PROBLEMA INTERATIVO

Infra normalizada para problemas em que a solução do aluno **conversa com um árbitro**
por stdin/stdout dentro da jaula. **Tutorial de autoria (comece por aqui):
[`docs/problema-interativo.md`](../docs/problema-interativo.md).**

| arquivo | vira no pacote | papel |
|---|---|---|
| `run.sh` | `scripts/c/run.sh` (+ symlinks `scripts/<lang> -> c`) — **CÓPIA REAL** (entra na JAULA) | roda árbitro+jogador cruzados por FIFOs (`stdbuf -oL`, `/bin/time` nos dois), materializa o RESULTADO em `/tmp/out`, trata TL (TERM), RTE, SIGPIPE do árbitro (= jogador sumiu ⇒ RTE/WA, nunca UE) e crash real do árbitro (UE). Regressão: `test-driver.sh` (matriz de 13 casos; rodar em dev/container, usa /tmp fixo). Driver ÚNICO — dispatch por extensão do `$BIN` (compilados, `.py`, `.sh`; melhor esforço `.js`/`.class`). |
| `prep.sh` | `scripts/c/prep.sh` = **STUB** (`prep-stub.sh`; roda no HOST) | materializa `$workdir/arbitro` a partir de `scripts/arbitro.{cpp,cc,py,sh}` (ou `scripts/arbitro` pronto). C++ compila com `-static` (roda dentro do rootfs) e cache em `<pkg>/.arbitro-cache/` (fora do tl-checksum; o FONTE entra no checksum), com `flock` (juiz multi-slot). Usa o `g++` do host ou — o caso normal num juiz — o da rootfs via `bwrap`, **bindando tudo sob `/tmp`** (a rootfs é `/` READ-ONLY: bindar caminho do host lá dentro é `Can't mkdir parents` ⇒ árbitro não compila ⇒ UE). Sourced — nunca `exit`. |
| `testlib-adapter.sh` | — (o `prep.sh` o copia p/ `$workdir/arbitro` a cada julgamento) | árbitro C++ com `#include "testlib.h"`: o binário vira `$workdir/arbitro.bin` e este script, na JAULA, o chama com os 4 argumentos do `registerInteraction` e traduz o exit code p/ o protocolo (tabela abaixo). Regressão: `test-testlib.sh` (`make test-interactive-testlib`). |
| `compare.sh` | `scripts/compare.sh` = **STUB** (`compare-stub.sh`; roda no HOST) | veredicto por teste a partir de `/tmp/out`, lido como bytes (`test-compare.sh`): vazio ou ilegível ⇒ **13**=UE; última linha `WRONG …` ⇒ **6**=WA; senão ⇒ **4**=AC + ecoa `SCORE=<resultado>`. Problema pode substituir por um custom (ex.: razão contra `tests/output`, padrão fcte-delivery). |
| `summary-score.sh` | `scripts/summary.sh` = **STUB** (`summary-stub.sh`, com `--score`) | ranking: soma os `SCORE` dos testes AC; qualquer WA zera; sobrescreve `FINALRESP` (+`SCORE`/`SCORE_MAX`/`SCORE_KIND=rank`). |
| `install-interactive.sh` | — | instala tudo: `install-interactive.sh <pkg> <arbitro> [--score] [--langs "…"] [--keep-compare]` + smoke do prep. |

**Regra:** driver que roda **no HOST** vai p/ o pacote como **stub** (aponta p/ o canônico daqui —
`build-and-test.sh` exporta `MOJTOOLS_DIR`); só o que **entra na JAULA** é **cópia real**. Assim um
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

## Semântica de veredictos (o RESULTADO do árbitro manda)

| situação | veredicto |
|---|---|
| resultado = score/info | **Accepted** (exit do jogador é ignorado — jogo concluído) |
| resultado = `WRONG <motivo>` | **Wrong Answer** (mesmo se o jogador morreu — decisão do árbitro) |
| sem resultado + jogador morreu (non-zero/sinal) | **Runtime Error** (driver exit 3) |
| sem resultado + jogador ok | **UE** (compare exit 13 — anormal, investigar) |
| árbitro morto por **SIGPIPE** (o jogador fechou o pipe — RE clássico de aluno) | resultado explícito/`WRONG` do árbitro MANDA; senão jogador morto ⇒ **RTE**; jogador saiu 0 ⇒ **WA** sintético "encerrou sem ler a resposta" |
| árbitro morto por OUTRO sinal | **UE** (resultado invalidado — erro do juiz/setter) |
| árbitro exit ≠ 0 (contrato manda 0) | `/tmp/out`/última linha `WRONG` valem; senão jogador morto ⇒ **RTE** (fecha o AC falso do `BrokenPipeError` py); senão **UE**. Linha de log NUNCA vira resultado de árbitro anormal (não-`WRONG` ⇒ compare daria AC) |
| tempo medido > TL | **TLE** (o juiz manda TERM; driver sai 0 com o parcial) |

## Árbitro com a testlib (31/12/2026)

O autor escreve só o `#include "testlib.h"` (guia: [`docs/problema-interativo.md`](../docs/problema-interativo.md)). Tudo
mora no mojtools, fora do pacote: pacote já instalado e a cópia do `run.sh` dele não mudam.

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

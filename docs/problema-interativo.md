# Montando um problema INTERATIVO no MOJ — guia de autoria

Num problema interativo a solução do aluno (o **jogador**) conversa com um **árbitro**
por stdin/stdout — o árbitro conduz o jogo, valida cada jogada e decide o resultado.
Este guia é o protocolo canônico + passo a passo. A parte técnica do driver está em
[`../interactive/README.md`](../interactive/README.md); a mecânica geral de `scripts/`
em [`correcao-especial.md`](correcao-especial.md).

> **Vem do Polygon?** O `interactor.cpp` compila como árbitro sem mudança; confira se é ele quem reprova, porque aqui não
> há checker depois: ver [Árbitro com a testlib](#árbitro-com-a-testlib-o-interactor-do-polygon).

> **Composição**: o interativo é dono dos slots RUN e COMPARE — NÃO compõe com checker
> testlib nem com submissão de função. Ver os 4 slots em `correcao-especial.md`.

## Componentes

```
tests/input/N      dado do ÁRBITRO (mapa, alvo, semente…) — o jogador não o alcança
tests/output/N     PLACEHOLDER (precisa existir em par com o input; conteúdo livre —
                   um compare custom pode usá-lo, ex.: score de referência)
scripts/arbitro.*  o árbitro (você escreve — .cpp, .py ou .sh)
scripts/c/         o DRIVER comum (prep.sh + run.sh, instalados do mojtools)
scripts/<lang>     symlinks -> c (todas as linguagens; instalados automaticamente)
scripts/compare.sh veredicto por teste (genérico do protocolo; pode customizar)
scripts/summary.sh (opcional, --score) veredicto final somando scores — ranking
```

## O protocolo do árbitro

```
              /tmp/in (o teste)
                  │ argv[1]
            ┌─────▼──────┐  stdout ───────► stdin  ┌─────────┐
            │  ÁRBITRO   │                         │ JOGADOR │
            │            │  stdin  ◄─────── stdout │         │
            └─────┬──────┘                         └─────────┘
                  │ stderr = log livre
                  ▼
        ÚLTIMA linha do stderr = RESULTADO
```

**Cada um no seu contexto.** O jogador fala com o árbitro só pela conversa. Ele lê os arquivos dele em `/tmp/dir` e o
sistema, grava só no `/tmp` e no `/dev/shm`, que são dele (começa em `/tmp/jogador`, que é também o `TMPDIR`), e vê só os
próprios processos, que terminam junto com ele. O teste, o árbitro, o log e o resultado são do driver. Isso vale para todo pacote com o driver do mojtools, inclusive os já publicados: o juiz usa sempre a
versão atual dele. Se você **editou** o `scripts/c/run.sh`, o pacote roda com o seu e fica fora dessa regra; o
`run-trace.log` do julgamento avisa. Prefira levar o que é do problema para o árbitro ou para o `compare.sh`.

Regras do árbitro:

1. **Recebe o caminho do teste em `argv[1]`** e lê o cenário DELE (nunca do stdin —
   o stdin é o jogador).
2. **Tudo que imprimir no stdout vira entrada do jogador** e vice-versa. **Sempre dê
   flush por linha** (`fflush(stdout)` no C, `flush=True` no Python; `echo` do bash já
   é por linha). Sem flush = deadlock = TLE injusto.
3. **stderr é o seu log** (aparece no report do aluno conforme a política do contest).
   A **ÚLTIMA linha do stderr é o RESULTADO**:
   - sucesso ⇒ imprima o **score** (número) ou uma informação final;
   - erro do jogador ⇒ imprima **`WRONG <motivo>`** (ex.: `WRONG clicou em bomba (10,5)`);
   - a conversa acabou no meio ⇒ imprima **`WRONG EOF <motivo>`** (regra 5).
4. **Termine com exit 0 SEMPRE** (inclusive no WRONG — quem decide o veredicto é o
   resultado, não o exit). Crash/sinal do árbitro = erro do PROBLEMA ⇒ vira UE — com UMA
   exceção: **SIGPIPE (o jogador fechou o pipe) é erro do ALUNO**, e o driver o trata
   (RTE/WA); ainda assim, PROTEJA o árbitro (regra 5½), para o aluno receber o motivo. No juiz o
   SIGPIPE chega **ignorado**: a escrita falha e o árbitro segue até a próxima leitura.
5. **Jogador sumiu no meio** (EOF ao ler): imprima **`WRONG EOF <motivo>`** e saia 0. O driver olha
   como o programa terminou: se ele **morreu** (exit ≠ 0 ou sinal), o aluno vê **Runtime Error**; se só
   saiu, vê **Wrong Answer** com o motivo. Use o `EOF` só quando a conversa acabou: resposta errada é
   `WRONG <motivo>`, e é WA mesmo que o programa quebre depois. Com `WRONG` sem o `EOF`, o programa que
   quebra no meio aparece como WA. (Juiz com driver anterior a 01/01/2027 lê `WRONG EOF` como um `WRONG`
   comum: nada quebra.)
   **Veio algo que não é o que você pediu** (texto no lugar do número)? É `WRONG <motivo>`, e confira **antes**
   de usar o valor: em Python, `except ValueError`; em bash, a expressão regular do modelo, porque `(( … ))`
   calcula o que estiver escrito ali (`41+1` passaria por 42).
5½. **Jogador sumiu na ESCRITA** (você responde e ele já morreu — o RE mais comum de
   aluno): vale a mesma linha, `WRONG EOF <motivo>`. Sem proteção o árbitro morre mudo (SIGPIPE em
   C/bash; `BrokenPipeError` + exit≠0 em Python). Os modelos abaixo trazem a proteção de cada
   linguagem — trap `PIPE` no bash, `except BrokenPipeError` + `os._exit(0)` no python, `SIG_IGN` no
   C++ (a escrita falha e a próxima leitura cai no EOF da regra 5). O driver já converte árbitro morto
   de SIGPIPE em RTE/WA, mas com a proteção o aluno recebe o MOTIVO, e o veredicto é o mesmo no juiz
   (SIGPIPE ignorado) e no seu terminal (SIGPIPE normal). No bash, o `trap` de `PIPE` só vale no
   terminal: no juiz quem decide é a leitura seguinte, então confira **toda** leitura
   (`read … || { echo "WRONG EOF …" >&2; exit 0; }`).
   **A última resposta é a exceção**: quem já acertou pode sair sem lê-la, e isso é Accepted. Deixe essa
   escrita falhar em silêncio e imprima o resultado depois dela, como nos modelos.
6. **Não trate time limit**: o juiz mata todo mundo no TL (o driver recebe TERM e o
   veredicto sai TLE pelo tempo medido).

### Como vira veredicto (driver + compare genérico)

| o árbitro produziu | veredicto |
|---|---|
| score/info (última linha) | **Accepted** (o compare ecoa `SCORE=<valor>` p/ o summary) |
| `WRONG <motivo>` | **Wrong Answer** (mesmo se o jogador morreu) |
| `WRONG EOF <motivo>` | **Runtime Error** se o jogador morreu; **Wrong Answer** com o motivo se ele só saiu |
| nada + jogador morreu | **Runtime Error** |
| nada + jogador ok | **UE** (anormal — árbitro com bug) |
| (árbitro morto por **SIGPIPE** — o jogador fechou o pipe) | **RTE** (jogador morto) ou **WA** "encerrou sem ler" (saiu 0); resultado `WRONG` do árbitro, se houver, MANDA |
| (árbitro morto por outro sinal, ou exit ≠ 0 sem resultado `WRONG`) | **UE** — e linha de log NUNCA vira resultado (seria AC falso) |

## Exemplo completo: "adivinha o número"

O teste (`tests/input/1`) tem `alvo max_tentativas` (ex.: `42 10`). O árbitro informa o
número de tentativas; a cada palpite responde `MAIOR`, `MENOR` ou `OK`; o score é quantas
tentativas sobraram.

### Árbitro em bash (`arbitro.sh`)

```bash
#!/bin/bash
# jogador fechou o pipe (morreu/saiu sem ler a resposta)? SIGPIPE -> a conversa acabou no meio
trap 'echo "WRONG EOF o programa encerrou sem ler a resposta" >&2; exit 0' PIPE
read -r ALVO MAX < "$1"                 # o teste vem de argv[1]
echo "$MAX"                             # stdout -> jogador
for ((i=1; i<=MAX; i++)); do
  read -r palpite || { echo "WRONG EOF o programa encerrou sem acertar" >&2; exit 0; }
  echo "palpite $i: $palpite" >&2       # log livre
  [[ $palpite =~ ^-?[0-9]{1,18}$ ]] || { echo "WRONG palpite invalido" >&2; exit 0; }   # confira ANTES de fazer conta com ele
  if [ "$palpite" -eq "$ALVO" ]; then
    trap '' PIPE                        # acertou: sair sem ler este OK não é erro
    echo OK
    echo "$((MAX - i + 1))" >&2         # ÚLTIMA linha do stderr = SCORE
    exit 0
  fi
  [ "$palpite" -lt "$ALVO" ] && echo MAIOR || echo MENOR
done
echo "WRONG estourou as $MAX tentativas" >&2
```

### Árbitro em python (`arbitro.py`)

```python
import os, sys

def jogo():
    alvo, maxt = map(int, open(sys.argv[1]).read().split())
    print(maxt, flush=True)
    for i in range(1, maxt + 1):
        try:
            p = int(input())
        except EOFError:
            print("WRONG EOF o programa encerrou sem acertar", file=sys.stderr); return
        except ValueError:                         # veio outra coisa no lugar do número
            print("WRONG palpite invalido", file=sys.stderr); return
        print(f"palpite {i}: {p}", file=sys.stderr)
        if p == alvo:
            try: print("OK", flush=True)
            except BrokenPipeError: pass           # acertou: sair sem ler este OK não é erro
            print(maxt - i + 1, file=sys.stderr)   # última linha = score
            return
        print("MAIOR" if p < alvo else "MENOR", flush=True)
    print(f"WRONG estourou as {maxt} tentativas", file=sys.stderr)

try:
    jogo()
except BrokenPipeError:
    # jogador fechou o pipe (morreu/saiu sem ler a resposta)
    print("WRONG EOF o programa encerrou sem ler a resposta", file=sys.stderr)
sys.stderr.flush()
os._exit(0)   # SEMPRE: sem ele, o flush do stdout QUEBRADO na saída viraria exit != 0
```

### Árbitro em C++ (`arbitro.cpp` — compilado pelo driver, com cache)

```cpp
#include <cstdio>
#include <csignal>
int main(int argc, char** argv) {
    // jogador fechou o pipe? a escrita falha (em vez de SIGPIPE matar o árbitro) e a
    // PRÓXIMA leitura cai no EOF -> "WRONG EOF …" (regra 5)
    std::signal(SIGPIPE, SIG_IGN);
    long alvo, maxt;
    FILE* f = fopen(argv[1], "r");
    if (!f || fscanf(f, "%ld %ld", &alvo, &maxt) != 2) {
        // GABARITO inválido é erro do PROBLEMA, não do aluno: logue e saia SEM
        // resultado (vira UE, visível p/ o setter) — nunca WRONG (viraria WA injusto)
        fprintf(stderr, "arbitro: teste invalido em %s\n", argv[1]);
        return 0;
    }
    printf("%ld\n", maxt); fflush(stdout);
    for (long i = 1, p; i <= maxt; i++) {
        if (scanf("%ld", &p) != 1) {                   // acabou a conversa, ou não é número?
            fputs(feof(stdin) ? "WRONG EOF o programa encerrou sem acertar\n" : "WRONG palpite invalido\n", stderr);
            return 0;
        }
        if (p == alvo) {
            puts("OK"); fflush(stdout);
            fprintf(stderr, "%ld\n", maxt - i + 1);   // última linha = score
            return 0;
        }
        puts(p < alvo ? "MAIOR" : "MENOR"); fflush(stdout);
    }
    fprintf(stderr, "WRONG estourou as tentativas\n");
    return 0;
}
```

### Árbitro com a testlib (o interactor do Polygon)

Desde 31/12/2026 basta o `#include "testlib.h"`: o mojtools compila o árbitro com a testlib dele e traduz os argumentos e
os códigos de saída. O `interactor.cpp` do Polygon compila sem mudança. Não cole a testlib no fonte, não ponha o `testlib.h`
no pacote e não trate exit code nem SIGPIPE à mão.

```cpp
#include "testlib.h"
#include <iostream>
using namespace std;

int main(int argc, char* argv[]) {
    registerInteraction(argc, argv);
    int alvo = inf.readInt(), maxt = inf.readInt();      // inf = o teste (tests/input/N)
    cout << maxt << endl;                                // cout -> jogador (endl dá o flush)
    for (int i = 1; i <= maxt; i++) {
        int p = ouf.readInt(1, 1000, "palpite");         // ouf = o que o jogador escreve
        if (p == alvo) {
            cout << "OK" << endl;
            quitf(_ok, "%d tentativas", i);
        }
        cout << (p < alvo ? "MAIOR" : "MENOR") << endl;
    }
    quitf(_wa, "estourou as %d tentativas", maxt);
}
```

```bash
moj interactive <pacote> interactor.cpp      # vira scripts/arbitro.cpp
```

| no árbitro | veredicto |
|---|---|
| `quitf(_ok, …)` | **Accepted**. Se a mensagem for só um número, ela é o score (ranking, `--score`): `quitf(_ok, "%d", score)` |
| `quitf(_wa, …)`, `quitf(_pe, …)`, valor fora da faixa ou do formato num `ouf.read…` | **Wrong Answer**, com a mensagem |
| o jogador saiu com 0 no meio (fim da entrada num `ouf.read…`) | **Wrong Answer** |
| o jogador morreu (exit ≠ 0 ou sinal) e o árbitro chegou ao fim da entrada | **Runtime Error**, mesmo com `quitf(_ok, …)`: quem lê com `while (!ouf.seekEof())` não vê a diferença entre terminar e quebrar. Se o árbitro decidiu antes do fim da entrada, a decisão dele vale |
| `quitf(_fail, …)`, teste que o `inf` não consegue ler, crash do árbitro | **UE** (erro do problema), mesmo que o jogador tenha morrido junto |
| `quitp(…)` / `_pc(…)` | **UE**: ponto parcial por teste não existe no MOJ |
| terminou sem `quitf` | vale o protocolo do MOJ (a última linha do stderr) |

Leia o jogador sempre por `ouf`. Quem lê com `cin` depois de `ios::sync_with_stdio(false)` tira do MOJ a marca de fim da
entrada, e um jogador que morre pode receber o `quitf(_ok, …)` do árbitro.

**Três diferenças para o Polygon.** O `moj interactive` e a validação do pacote avisam das duas primeiras:

- **Não há checker depois do árbitro.** O que ele escreve em `tout` é descartado. No Polygon é comum o interactor terminar
  sempre com `_ok`, gravar o resultado em `tout` e deixar o checker reprovar. Convertido sem mudança, um problema assim
  **aceita tudo**: traga a conferência do checker para o árbitro e termine com `_wa`. Se o fonte escreve em `tout` e não
  tem nenhum `_wa` nem `_pe`, o `moj interactive` recusa (`--tout-ok` instala assim mesmo). Isso vale para o compare
  padrão: um pacote com `compare.sh` próprio pode ler o resultado do árbitro e depois chamar a bridge do checker, direto ou
  por outro script de `scripts/`.
- **`ans` não existe.** A saída esperada não entra na jaula, onde roda também o programa do aluno. Ler `ans` dá UE. Ponha o
  dado no próprio `tests/input/N` e leia de `inf`.
- **Só a testlib é encontrada.** Outro cabeçalho seu (`#include "jogo.h"`) não vai para o compilador: junte no `arbitro.cpp`.

Um `scripts/testlib.h` no pacote tem precedência sobre o do mojtools, como no checker. Só use se for de propósito.

## Passo a passo no MOJ

```bash
# 1. monte o pacote normal (enunciado, tests/input com os cenários, tests/output
#    como PLACEHOLDER em par — pode ser "ok"), sols/good, sols/wrong.
#    O ENUNCIADO descreve a conversa numa seção "## Interação" (Interaction, Interacción): ela
#    vale pelo par Entrada/Saída na validação (05/11/2026), então NÃO escreva "## Entrada / veja a
#    Interação" só p/ passar. Esqueleto: o problema, "## Interação" (quem fala primeiro, cada
#    mensagem, limites de perguntas, o flush), "## Exemplo" (a conversa em duas colunas).

# 2. instale o árbitro + driver comum:
bash mojtools/interactive/install-interactive.sh <pacote> arbitro.cpp          # clássico
bash mojtools/interactive/install-interactive.sh <pacote> arbitro.py --score   # RANKING
#    -> scripts/arbitro.*, scripts/c/{prep,run}.sh + symlinks p/ TODAS as linguagens,
#       scripts/compare.sh (e scripts/summary.sh com --score); roda um smoke do árbitro

# 3. conf recomendado (o instalador grava o SAMPLE=no e avisa se faltar o resto):
#    SAMPLE=no                      # sem caixa de exemplo: a "entrada" é o cenário SECRETO do
#                                   # árbitro. O exemplo vai no TEXTO (## Exemplo, a conversa
#                                   # juiz↔jogador em duas colunas). Não crie tests/input/sample*.
#    ULIMITS[-u]=10000              # interativo roda 2+ processos
#    TLMOD[calibrafactor]="10+1.5"  # o tempo do ÁRBITRO entra no TL: calibre com folga
#    CALIBRATIONTL=5                # TL usado na calibração antes de existir tl
#    ALLOWPARALLELTEST=n            # (recomendado) sem contenção entre árbitros
#    STOPWHEN_WA=y                  # (rank) para no primeiro WRONG

# 2b. atalho equivalente pela CLI (localiza o mojtools sozinho; MOJTOOLS_DIR aponta):
moj interactive <pacote> arbitro.cpp [--score]

# 4. teste com as suas soluções (num juiz real ou máquina com bwrap; no dev a jaula é fake):
bash mojtools/build-and-test.sh py <pacote>/sols/good/sol.py <pacote> y
moj test <pacote> --run          # equivalente pela CLI (todas as good)

# 5. transporte: 'moj push' agora CARREGA scripts/ (round-trip completo — symlinks do driver
#    incluídos); 'moj upload <id> <pacote>' (aceita o DIRETÓRIO) segue valendo p/ o tar inteiro:
moj push <pacote>
```

## Ranking (score contínuo)

Com `--score`, o `scripts/summary.sh` soma o `SCORE` de cada teste aceito e o veredicto
final vira `Accepted, Score <soma>, AAA… (N/T)`; **qualquer WRONG zera tudo**.
Teste em que o programa quebrou ou estourou o tempo ou a memória não soma, e os outros continuam valendo; se
nenhum teste foi aceito, o veredicto é o do erro (`Runtime Error, Score 0, RRR… (0/N)`). O score de
cada teste é a última linha do stderr do árbitro (precisa ser numérico; info não-numérica
conta 0). Para score RELATIVO a uma referência (ex.: razão contra o custo ótimo), grave a
referência em `tests/output/N` e substitua o `scripts/compare.sh` por um custom que
calcule `SCORE=<referência>/<obtido>` — o resto do driver continua igual (é o padrão do
`fcte-delivery`).

## O jogador: linguagens e o FLUSH obrigatório

O driver despacha o jogador pela extensão do artefato compilado (`BIN`):

| Linguagem | como o driver invoca | flush no jogador |
|---|---|---|
| C, C++, Rust, Go, Pascal… (ELF) | `/tmp/dir/$BIN` | `fflush(stdout)` / `cout << flush` / `io::stdout().flush()` — **o `-static` do C ignora o `stdbuf`** |
| Python (`py`) | `python3 /tmp/dir/$BIN` | `print(..., flush=True)` |
| Bash (`sh`) | `bash /tmp/dir/$BIN` | `echo` já é por linha |
| **Java** | `java -Xmx… -Xss… <Classe>` (a classe com `main`, eleita no compile) | **`System.out.flush()` a cada resposta** |
| **Kotlin** | `java -Xmx… -Xss… -jar prog.jar` (`kotlinc -include-runtime`) | **`System.out.flush()` a cada resposta** |
| JavaScript | `node /tmp/dir/$BIN` | melhor esforço |

Sem ramo no dispatch (julgariam NÃO-interativamente): `cs`, `apl`, `riscv`, `spim`, `pl` —
restrinja as linguagens do problema.

> **JVM não obedece o `stdbuf`.** Java e Kotlin têm I/O próprio; sem `flush()` explícito a
> resposta fica no buffer, o árbitro nunca a recebe e o veredicto vira TLE (ou WRONG por
> "jogador encerrou"). **Diga isso no enunciado** de todo problema interativo que aceite
> JVM. Modelos que funcionam (`interativos#adivinhe-o-numero` traz os dois em `sols/good/`):

```java
BufferedReader in = new BufferedReader(new InputStreamReader(System.in));
int n = Integer.parseInt(in.readLine().trim());
System.out.println(palpite);
System.out.flush();                 // <<< a cada resposta
String r = in.readLine();           // uma linha por vez (nunca "leia tudo até EOF")
```

```kotlin
val n = readLine()!!.trim().toInt()
println(palpite)
System.out.flush()                  // <<< a cada resposta
val r = readLine()?.trim() ?: return
```

Ler **uma linha por vez** também é obrigatório (a armadilha do `read_to_string` do Rust vale
para qualquer linguagem: o árbitro só fala depois de cada jogada, então ler até EOF trava).

## Erros comuns

- **Esquecer o flush** no árbitro ou no jogador ⇒ deadlock ⇒ TLE. O driver usa
  `stdbuf -oL`, mas isso não salva `printf` sem `\n`/flush — e **não alcança a JVM nem
  binário `-static`** (o `stdbuf` age por `LD_PRELOAD` sobre o stdio da libc). Ver a seção
  de flush por linguagem abaixo: em Java/Kotlin o flush explícito é OBRIGATÓRIO.
- **Árbitro saindo com exit ≠ 0** ou morrendo por sinal ⇒ UE (erro do problema, não WA) — exceto SIGPIPE, que o driver converte em RTE/WA (jogador fechou o pipe); resultado `WRONG` explícito é honrado mesmo com exit ≠ 0. **Árbitro SEM a proteção da regra 5½** ⇒ em Python, o aluno que morre no meio ganha veredicto sem motivo (RTE) em vez do WA explicativo; em C++ e bash, o veredicto do seu terminal pode não ser o do juiz.
- **Programa que quebra aparece como WA, e não RTE**: o árbitro disse `WRONG` no fim da entrada sem o `EOF` (regra 5). Troque por `WRONG EOF <motivo>`. O árbitro com a testlib já dá RTE nesse caso, sem mudar nada.
- **`tests/output` faltando**: o portão de validação exige input/output em PARES —
  crie placeholders.
- **Linguagem sem o driver** julga NÃO-interativamente (o jogador recebe o teste como entrada) —
  o instalador cobre todas por default; se usar `--langs`, restrinja as linguagens do
  problema (`problem-langs`) às mesmas.
- **TL apertado**: o tempo do árbitro entra na medição — `TLMOD[calibrafactor]` generoso
  (os problemas reais usam de `"10+1.5"` a `"20+1"`). Se a calibração continuar dando um número
  em que você não confia (árbitro pesado, jogo com muitas rodadas), **decida o TL na marra** com
  `TLOVERRIDE` no `conf` do pacote (`TLOVERRIDE[default]=3.0`, `TLOVERRIDE[java]=6.0`): o juiz
  honra o override e é ELE que o aluno vê no enunciado. A calibração continua rodando e medindo —
  o override só manda no valor final. Ver `cdmoj/docs/PACOTE.md`.
- **Depurar o árbitro NO JUIZ, sem gastar submissão**: `moj testrun <id> sols/good.cpp` roda UMA
  solução na jaula real (mesma máquina, mesmo TL) e devolve o veredicto teste a teste, **fora do
  history**; `--report f.html` traz o relatório rico. É o caminho para ver o driver funcionando
  sem publicar nem sujar a estatística do problema.
- **Testar score parcial via checker**: não existe — parcial por teste é binário; rank é
  o `summary.sh`, e pontuação por grupos é `tests/score` (não misture os dois).
- **CLI antiga** (push que ignora `scripts/`): o `moj push` atual faz round-trip completo de
  `scripts/` (com os symlinks do driver); atualize a CLI ou use `moj upload <id> <dir>`.

# mojtools

Ferramentas de **julgamento** e de **enunciado** do MOJ, o juiz online do CD
(`moj.naquadah.com.br`). Tudo aqui é bash.

O mojtools roda em **dois lugares diferentes**, e isso explica a divisão do repositório:

| Metade | Onde roda | O que faz |
|---|---|---|
| **Julgamento** | em cada **máquina de juiz** | compila e executa código de aluno dentro de um sandbox, compara a saída, decide o veredito, mede o tempo-limite |
| **Enunciado e validação** | no **servidor web** | renderiza o enunciado, confere se o pacote está completo, gera o índice que o aluno consome |

Uma máquina de juiz precisa de dois repositórios apenas: o `judge` (o agente) e este. Ela **não**
precisa do `cdmoj`.

> **O formato do pacote de problema está documentado em `cdmoj/docs/PACOTE.md`.** Aquele documento é
> a referência (o que é cada arquivo, o que são orgs e coleções, o que são os metadados). Este aqui é
> o manual das **ferramentas**: o roteiro de montagem e o que cada comando faz.

## Sumário

1. [Preparar a máquina](#1-preparar-a-máquina)
2. [Roteiro: montar um pacote do zero](#2-roteiro-montar-um-pacote-do-zero)
3. [Recursos opcionais](#3-recursos-opcionais)
4. [O caminho normal do autor: a CLI](#4-o-caminho-normal-do-autor-a-cli)
5. [Referência de comandos](#5-referência-de-comandos)
6. [As linguagens (`lang/`)](#6-as-linguagens-lang)
7. [Como um problema customiza o julgamento](#7-como-um-problema-customiza-o-julgamento)
8. [Mapa do repositório](#8-mapa-do-repositório)

---

## 1. Preparar a máquina

Para **renderizar e validar** enunciados basta ter `pandoc` e `jq`. Para **julgar** código de aluno
você precisa do sandbox (`bwrap`, do bubblewrap) e dos compiladores.

```sh
make deps            # confere o que falta na máquina (roda o check-deps.sh)
```

O `make deps` lista o que está faltando. Dependência **dura** faz o comando sair com erro;
dependência opcional (como `cset` ou `podman`) só vira aviso.

Os compiladores podem vir de dois lugares:

- **Da própria máquina** (o default). Simples, mas o toolchain é o que estiver instalado ali.
- **De um rootfs próprio**, um Ubuntu com todos os compiladores na versão certa. É o modo
  recomendado para um juiz de verdade, porque o toolchain fica igual em todas as máquinas:

```sh
make sysroot                       # constrói o rootfs (precisa de podman) e exporta p/ ~/moj-sysroot
export CAGE_ROOT=$HOME/moj-sysroot # a partir daqui, a jaula roda dentro do rootfs
```

Antes de usar a máquina numa prova de verdade, rode a bateria de estresse do sandbox:

```sh
bash stress-cage.sh
```

Ela tenta fork bomb, alocar memória sem parar, encher o disco, abrir rede e ler segredos do
`/etc`. Se **qualquer** caso falhar, não use aquela máquina em prova. Detalhes do sandbox, da
escolha da raiz e do endurecimento: **[SANDBOX.md](SANDBOX.md)**.

## 2. Roteiro: montar um pacote do zero

Vamos montar um problema chamado `soma`, que lê dois inteiros e imprime a soma. O roteiro é o
caminho manual, usando os scripts direto. É o que a CLI e o editor web fazem por baixo, e conhecê-lo
ajuda a entender o que deu errado quando algo dá errado.

### Passo 1: criar o esqueleto

```sh
mkdir -p soma/docs soma/tests/input soma/tests/output soma/sols/good
cd soma
```

### Passo 2: escrever o enunciado

O arquivo é `docs/enunciado.md`. **As seções `## Entrada` e `## Saída` são obrigatórias**: sem elas
a validação reprova o problema.

```sh
cat > docs/enunciado.md <<'EOF'
Dados dois números inteiros, calcule a soma dos dois.

## Entrada

A entrada contém dois inteiros $a$ e $b$ ($0 \le a, b \le 1000$), um em cada linha.

## Saída

Imprima um único inteiro, a soma de $a$ e $b$.
EOF
```

Repare em duas coisas que **não** estão no arquivo:

- **Não há título.** O título é um campo do metadado, não uma linha do texto. Se você escrever
  `% Soma` na primeira linha, o renderizador vai apagar (é um formato legado).
- **Não há exemplo.** Os exemplos são montados a partir dos arquivos de teste, no passo seguinte, e
  injetados no fim do enunciado. Se você escrever um exemplo à mão aqui, ele vai aparecer duas vezes.
  A exceção é o problema **sem exemplo** (`SAMPLE=no`, fim do Passo 3): nele o exemplo vai no texto.

#### Enunciado em outros idiomas (opcional)

O português fica em `docs/enunciado.md` e é obrigatório. Para oferecer o problema em inglês ou
espanhol, escreva a tradução ao lado, com o código do idioma no nome:

```sh
cat > docs/enunciado.en.md <<'EOF'
Given two integers, print their sum.

## Input

The input has two integers $a$ and $b$ ($0 \le a, b \le 1000$), one per line.

## Output

Print one integer: the sum of $a$ and $b$.
EOF
```

Regras: `en` e `es` são os idiomas aceitos; só markdown. A tradução tem as mesmas seções
obrigatórias (`## Input`/`## Output`, ou `## Entrada`/`## Salida`). A explicação de um exemplo
traduzida vai em `docs/notes/<sample>.en.md`; sem ela, o exemplo mostra a explicação em
português. O editorial traduzido vai em `docs/solucao.en.md`. O título da tradução fica no
metadado (`titles`; pela CLI: `moj title . --lang en "Sum"`). Os exemplos aparecem em todos os
idiomas, com os rótulos do idioma. O formato completo está em `cdmoj/docs/PACOTE.md`, seção
"Idiomas".

### Passo 3: criar os exemplos

Exemplo é todo teste cujo nome **começa com `sample`**. Ele aparece no enunciado **e** corrige a
submissão, como qualquer outro teste.

```sh
printf '2\n3\n' > tests/input/sample1
printf '5\n'    > tests/output/sample1
```

O nome do arquivo de entrada e o do arquivo de saída têm que ser **iguais**. A validação confere isso
nos dois sentidos.

#### Problema sem exemplo: `SAMPLE=no`

Em alguns problemas, entrada e saída de exemplo não fazem sentido para o aluno: submissão de
função (a entrada é o formato interno do driver), problema interativo (a entrada é o cenário
secreto do árbitro) e problema com linguagem própria, entre outros. Nesses casos:

1. Não crie `tests/input/sample*`.
2. Ponha a linha `SAMPLE=no` no `conf`. No editor web, é a opção **Sem exemplos** da aba
   **Limites**. O `moj interactive` já grava essa linha.
3. Explique o exemplo no texto do enunciado, numa seção `## Exemplo` (uma figura, uma chamada da
   função, a transcrição da conversa com o árbitro).

Com `SAMPLE=no`, o enunciado não mostra a caixa de exemplos e não há exemplo para baixar, nem se
existirem arquivos `sample*` (eles continuam corrigindo, como qualquer teste). A validação exige
uma das duas coisas: pelo menos um `sample*`, ou `SAMPLE=no`. **Teste oculto nunca aparece como
exemplo.** A linha `SAMPLE` não entra no tl-checksum: marcar ou desmarcar não pede recalibração.

### Passo 4: criar os testes ocultos

Qualquer nome que não comece com `sample` é um teste oculto: corrige, mas o aluno não vê.

```sh
printf '0\n0\n'       > tests/input/test-001
printf '0\n'          > tests/output/test-001
printf '1000\n1000\n' > tests/input/test-002
printf '2000\n'       > tests/output/test-002
```

#### Validador de entrada (recomendado)

Um validador confere se cada teste segue o formato e os limites do enunciado. Escreva
`scripts/validator.cpp` com a testlib (`registerValidation`, `inf.readInt(1, 1000, "N")`, …) e rode:

```sh
bash mojtools/testlib/install-validator.sh <pacote> validator.cpp   # ou: moj validator . validator.cpp
```

Ele compila com o seu `g++` e mostra, por entrada, ✓ ou a mensagem da testlib. A calibração completa
roda o mesmo validador no juiz. Guia: **[docs/validador-testlib.md](docs/validador-testlib.md)**.

### Passo 5: escrever a solução de referência

Pelo menos **uma** solução correta em `sols/good/` é obrigatória. **A extensão do arquivo é o que
diz a linguagem.** C++ aceita `.cpp`, `.cc`, `.cxx` e `.c++`. O julgador trata as quatro como `cpp`.

```sh
cat > sols/good/sol.c <<'EOF'
#include <stdio.h>
int main(void){ int a, b; scanf("%d %d", &a, &b); printf("%d\n", a + b); return 0; }
EOF
```

Ponha uma solução `good` **em cada linguagem que você quer liberar para o aluno**. O tempo-limite é
calibrado por linguagem, e linguagem sem solução `good` aceita não ganha tempo-limite próprio: o aluno
ainda envia nela, mas o `build-and-test.sh` a julga pelo `TL[default]`, que o `calibreitor.sh` grava como o
MENOR entre as linguagens calibradas (com `TLUNIFIED=y`, o único) — TLE injusto para a linguagem mais
lenta. Detalhes: `cdmoj/docs/PACOTE.md`.

### Passo 6: escrever o `conf`

Os limites de execução. Para a maioria dos problemas os defaults servem, e o `conf` fica curto:

```sh
cat > conf <<'EOF'
TLMOD[calibrafactor]=1.35
ULIMITS[-u]=10000
ALLOWPARALLELTEST=y
EOF
```

O `calibrafactor` é a **folga**: o tempo-limite vai ser o tempo da sua solução `good` multiplicado por
1.35. O `ULIMITS[-u]` é o número de processos (Java e outras runtimes precisam de bem mais do que o
default de 1024). A lista completa das chaves está em `cdmoj/docs/PACOTE.md`.

Se você prefere o **método do Kattis** (spec 2025-09: o tempo-limite é o menor múltiplo de 1 s que é pelo
menos 2 × o tempo da `good`), acrescente `TLMETHOD=kattis` ao `conf`. A calibração mede os dois métodos
sempre, então trocar de método não pede recalibração. Os parâmetros (`KATTIS_AC_TO_TIME_LIMIT`,
`KATTIS_TIME_LIMIT_TO_TLE`, `KATTIS_TIME_RESOLUTION`) e as regras estão em `cdmoj/docs/PACOTE.md`, seção
"Métodos de TL".

O tempo-limite é medido no **relógio de parede** (wall clock), o padrão. Num problema estilo ICPC você pode
cobrá-lo pelo **tempo de CPU** (user+sys): acrescente `TLCLOCK=cpu` ao `conf`. A parede vira só um teto maior
(3 × o tempo-limite, no mínimo o teto de CPU + 1 s; `WALLTL=<s>` sobe esse mínimo), que pega o programa
bloqueado esperando algo ou dormindo. Não use em problema paralelo (`CPUNEEDED` > 1): lá o CPU soma as threads.
Trocar o relógio recalibra. Detalhes em `cdmoj/docs/PACOTE.md`, seção "Relógio do TL".

O tempo-limite sai **por linguagem**: cada linguagem com `good` tem o seu. Para ter o **mesmo tempo-limite em todas
as linguagens** (como na spec do Kattis), acrescente `TLUNIFIED=y` ao `conf`. Ele vira o maior tempo-limite entre as
linguagens, isto é, o do pior tempo entre todas as `good`, nos dois métodos. Ligar ou desligar recalibra. Detalhes em
`cdmoj/docs/PACOTE.md`, seção "TL único".

Falta ainda o arquivo `author`, que é obrigatório:

```sh
echo 'Fulano de Tal' > author
printf '#implementacao\n#iniciante\n' > tags
```

### Passo 7: julgar localmente

Agora dá para rodar o julgamento na sua própria solução, para ver se o pacote funciona:

```sh
bash ../mojtools/build-and-test.sh c sols/good/sol.c . y
```

A saída tem duas linhas que importam:

- a **primeira** linha é o diretório de trabalho, onde ficaram os artefatos (inclusive o
  `report.html`, o mesmo relatório que o aluno vê);
- a **última** linha é o **veredito**, por exemplo `Accepted,100p`.

Se der `Compilation Error`, o compilador reclamou. Se der `Wrong Answer`, a saída não bateu. Abra o
`report.html` do diretório de trabalho: ele mostra, teste a teste, a entrada, o que era esperado, o
que saiu, o tempo e o pico de memória. Num teste que falhou, a saída do programa e a esperada aparecem
inteiras (até o teto), também quando o problema tem checker.

> Este passo precisa de um sandbox **de verdade**. Se na sua máquina o `bwrap` for o `fbwrap` (o
> no-op do firejail, comum em máquina de desenvolvimento), o julgamento local não roda. Isso não é
> defeito do pacote: mande o problema para o servidor e deixe a calibração num juiz de verdade fazer
> a conferência.

### Passo 8: validar (o portão de qualidade)

```sh
bash ../mojtools/validate-problem.sh . soma#soma
```

O comando sai com 0 se passou, e escreve um relatório em `run/validation/<id>.json` dizendo, item a
item, o que passou e o que não passou. Ele confere: autor, enunciado (e cada tradução
`docs/enunciado.<lang>.md`, com as mesmas regras), as seções `## Entrada` e
`## Saída`, se o pandoc renderiza, se há exemplo, se todo teste está pareado, se há solução `good`,
e se a `good` é aceita.

**Todas** as checagens precisam passar. Se o comando reprovar, ele imprime no stderr a lista do que
falhou.

Se passar, ele já **indexa** o problema (chama o `gen-problem-json.sh` sozinho).

### Passo 9: calibrar (descobrir o tempo-limite)

```sh
bash ../mojtools/calibreitor.sh .
```

O calibrador roda cada solução de `sols/good/`, mede o pior tempo por linguagem, multiplica pelo
`calibrafactor` e grava o resultado em `tl.<nome-da-máquina>` (e uma cópia em `tl`). Depois roda as
soluções de `pass/`, `slow/` e `wrong/`, se existirem, para você conferir que o tempo-limite reprova
o que tem que reprovar.

**Sem o arquivo `tl` não é possível julgar submissão nenhuma**: o julgamento precisa saber o
tempo-limite. Num juiz de verdade isso é automático, o agente calibra o problema na primeira vez que
recebe uma submissão dele.

Você **não escreve** o tempo-limite à mão. Ele é medido.

### Passo 10: gerar o índice do aluno

```sh
bash ../mojtools/gen-problem-json.sh . soma#soma
```

Gera o JSON que o frontend consome: o título, o autor, as tags, as coleções, os tempos-limite, o
enunciado já em HTML e os exemplos. É o passo final, e ele já foi executado pelo passo 8 se a
validação passou.

**Onde o arquivo cai depende de o problema ser público**, e o portão é **fail-closed**: o índice
público (`var/jsons/`) é servido **sem login**, então só entra ali um pacote cujo `.moj-meta.json`
diga `public: true`. Um pacote feito à mão como este não tem esse arquivo, e o JSON vai para
`var/jsons-private/` — que é o certo: um problema só vira público pelo servidor, quando você manda
publicar (`moj public on`), e depois de ele validar e calibrar.

Pronto: o pacote está completo, validado, calibrado e indexado.

## 3. Recursos opcionais

Os recursos abaixo são opcionais, e cada um já tem um guia próprio. Aqui vai só o suficiente para
você saber que existem e quando usar.

### Grafos no enunciado

Se o enunciado precisa **desenhar um grafo** (rede de cidades, árvore, autômato), escreva-o em
[graphviz DOT](https://graphviz.org/doc/info/lang.html) dentro de um bloco de código com a classe
`.graph` — o renderizador roda o `dot` e troca por um **SVG** (a fonte DOT fica **editável** no
`docs/enunciado.md`, não é uma imagem colada):

````
```{ .graph .center caption="Rede de cidades" }
graph G { a -- b; b -- c; a -- c; }
```
````

`.center` centraliza a figura; `caption="…"` é o rótulo acessível; `prog="neato"` troca o layout
(default `dot`). Precisa do `dot` (graphviz) no servidor de render — já está na imagem. Se o DOT tiver
erro, o bloco fica como código (não quebra o resto). Guia: **[docs/enunciado-grafos.md](docs/enunciado-grafos.md)**.

### Pontuação por grupos (subtarefas)

Por padrão a nota do problema é a **porcentagem de testes** que passaram. Se você quer **subtarefas**
(o estilo da OBI: um grupo de testes fáceis vale 40 pontos, o grupo geral vale 60), crie o arquivo
`tests/score`:

```
sample* - 0 pontos
soma_facil_* - 40 pontos
soma_geral_* - 60 pontos
```

Cada linha é um grupo: um ou mais globs de nome de teste, ` - `, e o peso. O grupo é **tudo ou nada**
(um teste falhou, o grupo vale 0), e o valor do problema é a **soma dos pesos**. Linha começando com
`#` é comentário; linha fora do formato é ignorada com aviso. O casamento teste→grupo é por glob
mesmo (`aula_*` casa `aula_2_1`) e **todo teste precisa cair num grupo** — o `validate-problem.sh`
confere (check `score_file_sane`). Quem interpreta o arquivo é o `score-summary.sh`, sozinho, sem
você precisar chamar nada.

Os grupos decidem só a **nota**. O **veredito** que o aluno recebe é o mesmo que os testes dariam
sem grupos — o pior teste: um grupo que caiu por estouro de tempo sai **Time Limit Exceeded** (com a
nota dos grupos que passaram), não "resposta errada". Um grupo de peso 0 sem nenhum teste (ex.:
`sample* - 0 pontos` num problema `SAMPLE=no`) não derruba nada.

### Checker (quando há mais de uma resposta certa)

Se a resposta não é única (tolerância de ponto flutuante, várias ordens válidas, qualquer caminho
mínimo serve), a comparação exata não funciona. Você precisa de um **checker**, um programa que olha a
entrada, a resposta do aluno e o gabarito, e decide.

O jeito recomendado é escrever o checker em C++ com a [testlib](https://github.com/MikeMirzayanov/testlib)
(o padrão do Codeforces) e instalá-lo:

```sh
bash mojtools/testlib/install-checker.sh <pacote> checker.cpp [--force]
```

Isso põe o **fonte** em `scripts/checker.cpp` e um **stub** de 10 linhas em `scripts/compare.sh`,
que chama a bridge do mojtools (`testlib/checker-bridge.sh`) — é ela que compila o checker no juiz
sob demanda. O pacote **não** carrega a bridge nem o `testlib.h`. **Nunca commite o binário do
checker.**

Os três instaladores **recusam sobrescrever** um `scripts/` que já existe: `--force` manda
substituir mesmo assim (use quando estiver trocando de checker/driver, não por reflexo).

Guia de autoria, com receitas prontas: **[docs/checker-testlib.md](docs/checker-testlib.md)**.

### Problema interativo

Quando a solução do aluno precisa **conversar** com um árbitro (fazer perguntas e receber respostas,
como num jogo de adivinhação), o problema é interativo:

```sh
bash mojtools/interactive/install-interactive.sh <pacote> arbitro.cpp \
     [--score] [--langs "c cpp py"] [--keep-compare]
```

O árbitro recebe o teste como argumento e conversa com a solução por FIFOs. A **última linha** do
stderr do árbitro é o resultado (`WRONG <motivo>` reprova; `WRONG EOF <motivo>`, quando a conversa acaba no meio, vira Runtime
Error se o programa morreu). Com `--score`, o problema vira um ranking
(a nota é o desempenho, não o acerto).

Em C++ o árbitro pode usar a **testlib**: basta o `#include "testlib.h"`, e o `interactor.cpp` do Polygon compila sem
mudança (`registerInteraction`, `quitf`). Confira se é ele quem reprova: não há checker depois do árbitro (`tout` é
descartado) nem `ans`. Ver
[Árbitro com a testlib](docs/problema-interativo.md#árbitro-com-a-testlib-o-interactor-do-polygon).

Por padrão o instalador escreve driver para **todas** as linguagens que o mojtools conhece;
`--langs "c cpp py"` restringe a lista, e `--keep-compare` preserva um `scripts/compare.sh` que
você já tinha escrito à mão (sem ele, o instalador reescreve o comparador).

Linguagens do jogador: compilados (ELF), `py`, `sh`, **`java`** e **`kt`** (as duas da JVM
desde 2026-07-28); `js` é melhor esforço. ⚠ **Java/Kotlin exigem `System.out.flush()` a cada
resposta** — a JVM não obedece o `stdbuf` do driver e sem flush o jogador trava (TLE).

Guia de autoria: **[docs/problema-interativo.md](docs/problema-interativo.md)**. O driver tem uma
**matriz de regressão** própria — `bash interactive/test-driver.sh` — que cobre o contrato de morte
do jogador (quem sai sem ler a resposta vira RTE/WA, nunca erro de juiz), com o SIGPIPE normal e ignorado (como no juiz). Ela usa caminhos fixos em
`/tmp`: não rode numa máquina com julgamento ativo.

### Submissão de função (o aluno entrega só a função)

O driver (main do autor) vive inline em `scripts/<lang>/compile.sh`. Instale os templates
prontos (5 linguagens, com a **sentinela anti-IO** embutida — detecta função que consome a
entrada) com:

```sh
moj fn <dir> [--langs c,cpp,py,java,rs]    # ou: bash fn/install-fn.sh <dir> [--force]
```

Guia de autoria (anatomia por linguagem, boas práticas, erros comuns):
**[docs/submissao-de-funcao.md](docs/submissao-de-funcao.md)**.

### Problema paralelo (OpenMP / MPI)

Quando cada teste precisa de **várias CPUs** (OpenMP, MPI, pthreads), declare no `conf`
**`CPUNEEDED=<k>`** — o juiz junta k slots para cada teste, mede o tempo-limite **com k CPUs, um
teste por vez**, e entrega k à jaula por `MOJ_TEST_CPUS`/`OMP_NUM_THREADS` (o `run.sh` de MPI faz
`mpirun -np "$MOJ_TEST_CPUS"`; nunca um número fixo). `SAMENUMA=y` pede as k CPUs no mesmo nó NUMA.
Templates prontos: `paralelo-openmp` e `paralelo-mpi` (seletor do editor web). Guia:
**[docs/problema-paralelo.md](docs/problema-paralelo.md)**. E, para QUALQUER problema, o juiz
pode rodar **vários testes ao mesmo tempo** quando tem CPU ociosa (`ALLOWPARALLELTEST`,
`MAXPARALLELTESTS`) — a mesma seção do guia explica o que isso muda (nada no tempo-limite).

### Outros ajustes de correção

Proibir uma função da biblioteca para forçar a implementação na mão, comparador com tolerância
de ponto flutuante: tudo isso é `scripts/`, e está em
**[docs/correcao-especial.md](docs/correcao-especial.md)**.

Há **templates prontos** em `script-templates/`, que o editor web oferece num seletor —
**aditivos por SLOT** (compile/run/compare/summary): função + checker compõem; só o
interativo não mistura (a matriz completa está no topo do `docs/correcao-especial.md`).

## 4. O caminho normal do autor: a CLI

Na prática, quem escreve problema não chama estes scripts na mão: usa a CLI `moj` (o repositório
`moj-cli`), que fala com a API do servidor. A CLI e o editor web fazem exatamente o que o roteiro da
seção 2 descreve.

```sh
moj login
moj new <org> soma            # cria o esqueleto do pacote
                              # (edita enunciado, testes, soluções)
moj test soma --run           # pré-voo local e julga, chamando o build-and-test.sh daqui
moj preview soma              # abre o enunciado renderizado, pelo render-statement.sh daqui
moj push soma                 # envia o pacote para o servidor
moj publish <org>#soma        # o servidor valida e calibra; se passar, o problema entra no treino
moj check <org>#soma          # acompanha: validação, tempo-limite por juiz, good sem TL
```

Para os recursos opcionais, a CLI tem atalhos que chamam os instaladores deste repositório:
`moj checker <dir> <checker.cpp>` e `moj interactive <dir> <arbitro>`.

Para a CLI achar o mojtools, tenha um checkout dele ao lado (`~/moj/mojtools`) ou aponte a variável
`MOJTOOLS_DIR`.

## 5. Referência de comandos

Os scripts abaixo estão todos na raiz do repositório. Salvo indicação em contrário, todos aceitam
caminho relativo e escrevem mensagens de erro no stderr.

### `build-and-test.sh`: julgar uma solução

O coração do juiz. Compila uma solução e a roda contra todos os testes do pacote, dentro do sandbox.

```
build-and-test.sh <linguagem> <arquivo-fonte> <pacote> [y|n]
```

O quarto argumento (`y`) manda rodar **todos** os testes mesmo depois de já ter dado erro (útil para
calibrar e para pontuação por grupos).

**A saída tem um contrato**, e os dois lados dela importam:

- a **primeira linha** do stdout é o **diretório de trabalho**, onde ficam todos os artefatos;
- a **última linha** do stdout é o **veredito**, com a nota embutida (`Accepted,100p`,
  `Wrong Answer,40p`). Em problema **pontuado por grupos** vem o detalhe dos grupos depois da nota:
  `Time Limit Exceeded,30p. Pontos | 30 | 0 | quantitativos TLE(2) AC(8)` (seção do
  `score-summary.sh`, abaixo).

Artefatos que ficam no diretório de trabalho (ele **não** é apagado; quem chamou é que recolhe):

| Arquivo | O que é |
|---|---|
| `report.html` | o relatório da submissão, autocontido. É o que o aluno vê |
| `report.env` | o veredito **estruturado**, para quem for consumir por programa (ver abaixo) |
| `compile.log.*` | o que o compilador disse |
| `<teste>-team_output`, `<teste>-log.*` | por teste: a saída do aluno, o tempo, o veredito |

O `report.env` é a fonte de verdade para o servidor. Ele traz `VERDICT_CANON` (o veredito **limpo**,
sem a nota: `Accepted`, `Wrong Answer`, `Time Limit Exceeded`, `Memory Limit Exceeded`,
`Runtime Error`, `Compilation Error`), `SCORE` e `SCORE_MAX`, `SCORE_KIND` (`tests` para porcentagem
de testes, `points` para soma de grupos, `rank` para pontuação por posição — a do interativo com
`--score`), `SCORE_GROUPS` (os grupos, em JSON, na ordem do
`tests/score`) e `CORRECT`/`TOTALTESTS`. `COMPARE_KIND` diz como as saídas foram comparadas: `diff` (o
`lang/compare.sh` ou uma cópia dele no pacote), `checker` (testlib), `interactive` (árbitro) ou `custom` (um
`compare.sh` próprio do pacote). O `gen-report.sh` o usa para o título do painel e para decidir se mostra as
saídas. O veredito não depende dele.

Códigos de saída: `0` julgou (o veredito está na última linha), `1` erro de uso **ou Compilation
Error**, `3` a linguagem não está disponível, ou falta o arquivo `tl`, ou o pacote não tem testes.

Lê do ambiente: `CAGE_ROOT` (a raiz do sandbox), `CAGE_ROOT_<LANG>` (raiz diferente para uma
linguagem específica), `MOJ_PROBLEM_ID`, **`MOJ_TLFILE`** (aponta uma tabela de TL FORA do pacote e
vence `tl.<máquina>`/`tl` — é como o calibreitor isola os filhos dele), **`MOJ_CALIBRATING`**
(setado, desliga o `TLOVERRIDE` do conf: durante a calibração se mede de verdade), **`MOJ_TL_METHOD`**
(`moj`|`kattis`: o método do TL que o job manda; vence o `TLMETHOD` do conf, que pode estar velho no cache
do juiz) e **`MOJ_CALIB_ALT`** (com `MOJ_CALIBRATING`: julga também pelo outro método — o piso de tempo e o
`log.verdictalt`; é o calibreitor quem liga, na fase pass/slow/wrong). O `report.env` traz `TL_METHOD` (o
usado), `TL_METHOD_WANTED` (o pedido, quando a tabela não tinha a metade Kattis e o julgamento caiu no MOJ),
`ETL` (o teto de cada teste) e, na calibração, `TL_METHOD_ALT`/`TL_LANG_ALT`.

**Morte por memória = MLE** (09/11/2026). O teto duro do cgroup do teste (`max(600, MEMLIMITMB+64)` MB) mata o
programa com SIGKILL. O escopo do systemd roda com `OOMPolicy=continue`: o kernel mata só o programa e o resto da
jaula termina normalmente. O cage-run grava o `memory.events` do escopo em `<teste>-log.memevents` (via
`MOJ_CAGE_MEMEVENTS`). O veredicto do teste é:

- `MLE`, quando o `oom_kill` do `memory.events` é maior que 0, qualquer que seja o resto (menos TLE): um programa
  de vários processos pode ter um filho morto por memória e ainda terminar. Vale mesmo sem `MEMLIMITMB`;
- `MLE`, quando o teste morreu, não há `memory.events` (juiz root, ou sem user manager) e o RSS medido passou do
  `MEMLIMITMB`;
- `TLE`, quando o tempo estourou antes: o TLE vence;
- `MLE`, como sempre, quando o teste terminou com RSS acima do `MEMLIMITMB`.

Com `STOPWHEN_RE=y`, o MLE também interrompe a execução. Teste: `test-mle-oom.sh` (`make test-mle`).

**Relógio do TL** (05/11/2026; `TLCLOCK=cpu` no conf, o padrão é `wall`). No `wall` tudo é como sempre: o tempo é
o `real` do timelog de dentro da jaula e o teto é `ETL = TL + 2,2 + 2·drift`. No `cpu`:

- o tempo cobrado é o `usage_usec` do `cpu.stat` do cgroup do escopo do systemd em que o teste roda (o cage-run o
  grava em `<teste>-log.cpustat`, via `MOJ_CAGE_CPUSTAT`): é exato e conta todo processo, até o filho que o aluno
  deixa órfão. Sem escopo (juiz root, ou sem user manager) vale o `user + sys` do timelog de **dentro**, que não vê
  esse filho (quem o colhe é o init do bwrap). O timelog de **fora** (`-B`) não serve: numa jaula real ele marca
  `user 0.00` até para um laço infinito (bancada num juiz, 05/11/2026). O `report.env` diz a fonte
  (`TL_CPU_SOURCE=cgroup|timelog`);
- o `ETL` vira o teto de CPU (`⌈ETL⌉`, imposto por `ulimit -t` na jaula via `MOJ_CAGE_CPUSEC`, nunca na
  compilação) e o teto de parede é `WALLCAP = max(3 × TL, ⌈ETL⌉ + 1, WALLTL)`;
- TLE = `CPU − TL > drift` **ou** morte pela parede (o `real` de dentro ≥ `WALLCAP − 0,05`, ou sem timelog de
  dentro e o de fora ≥ `WALLCAP`); o rc 124 sozinho não decide (o aluno pode sair com 124);
- o tempo cobrado vai para `<teste>-log.exectime` (o calibreitor, o `gen-report.sh` e o agente o preferem ao
  `real`), a parede numa linha própria `WALLTIME <teste> <s>` do trace, e o `report.env` ganha `TL_CLOCK=cpu` e
  `WALLCAP` (o `ETL` é o teto de CPU).

A calibração herda o tempo cobrado: o W sai em segundos de CPU nos dois métodos. O `validate-problem.sh` reprova
`TLCLOCK` fora de `wall|cpu`, `WALLTL` fora de 1..60 e `TLCLOCK=cpu` com `CPUNEEDED` > 1 (`conf_tlclock_sane`).
Teste: `test-tl-clock.sh` (`make test-tl-clock`; o modo `wall` tem o run-trace idêntico ao de antes).

**TL único** (05/11/2026; `TLUNIFIED=y` no conf). O `build-and-test.sh` unifica a tabela de trabalho logo depois de
escolher a metade do método (`tl_unify_table`, `tl-methods.sh`): o máximo das chaves ≠ `default` em toda chave e no
`default`. Na calibração, a tabela do outro método também. A tabela gravada continua **por linguagem**: o único é
derivado dela, porque as duas fórmulas crescem com o W. O `TLMOD` sum/mult e o `TLOVERRIDE` por linguagem valem por
cima (o `validate-problem.sh` avisa, soft). A linha entra no tl-checksum: ligar recalibra, e a fase pass/slow/wrong já
julga pelo TL único. O `report.env` ganha `TL_UNIFIED=y`. Testes: `test-calib-methods.sh` e `test-tl-methods.sh`.

**Paralelismo dos testes** (24/09/2026): cada teste roda em **k CPUs** (`CPUNEEDED` do conf, default 1)
e até **P testes rodam ao mesmo tempo**. Quem decide P e quais CPUs é o **agente do juiz**, pelo
ambiente — e o ambiente **vence** o conf e o `nproc`:

| Variável | Significado |
|---|---|
| `MOJ_TEST_CPUS=k` | CPUs por teste que este julgamento ganhou (normalmente = `CPUNEEDED`) |
| `MOJ_PARALLEL=P` | testes ao mesmo tempo (P workers). O calibreitor exporta `1` |
| `MOJ_CPU_GROUPS="0,1\|2,3\|…"` | P grupos de k CPUs; o worker g fica inteiro no grupo g: a jaula da solução (`cage-run -C`), o comparador e os auxiliares |
| `MOJ_RELEASE_FILE=<arq>` | o worker que fica sem teste anota o índice do grupo aqui (append-only); o agente devolve esses slots antes do fim do job. Antes do **rerun serial de TLE** todos os grupos ≥ 1 são liberados e o harness se re-pina no grupo 0 |

Sem essas variáveis (rodando à mão, `moj test --run`, agente antigo): `P = min(nproc/k,
MAXPARALLELTESTS)`, `ALLOWPARALLELTEST=n` força `P = 1`, e nada é pinado — a semântica de sempre,
agora com teto (`MAXPARALLELTESTS` não passa mais de `nproc/k`). Os P workers consomem a fila de
testes com uma reivindicação atômica por teste (`mkdir`), todo worker confere o `STOPWHEN_*`/`RUNALL`
antes de pegar o próximo, e o `report.env` leva `NPROCINFO=P` e `CPUNEEDEDINFO=k` (o report mostra
"P teste(s) ao mesmo tempo × k CPU(s) por teste"). Teste: `make test-parallel`.

O laço final, depois do pool, reaplica a MESMA regra de parada (`_stops`) em ordem, sobre os veredictos
finais (depois do rerun serial de TLE). Se o teste que parou o pool passa no rerun, a parada era espúria
(disputa de CPU entre testes paralelos): os testes que ela deixou de fora rodam ali, em série, no grupo 0.
Com uma falha confirmada, eles não rodam, e um grupo de `tests/score` com teste que não rodou não pontua.
Antes, a parada espúria dava "Unknown ERROR" e, com grupos, um "Accepted" falso. Teste: `make
test-final-loop`.

**Calibração incremental (10/11/2026, opt-in).** Com `MOJ_CALIB_MEMO_DIR=<dir>` o `calibreitor.sh` guarda um retrato do
resultado de cada solução; com `MOJ_CALIB_REUSE=1` ele reaproveita o retrato da solução cuja chave não mudou, em vez de
rodá-la. A chave cobre o contexto de julgamento (`tl-checksum.sh --context`: conf, testes, scripts), o código do
mojtools, a largura, a jaula, o host, a solução e — para pass/slow/wrong — a tabela de TL que saiu das good. Uma
solução nova roda sozinha; uma good editada (W novo) faz a fase 2 inteira rodar; conf ou teste mudado roda tudo.
Retratos com mais de `MOJ_CALIB_MEMO_TTL_DAYS` (14) não valem. A chave leva também a impressão do toolchain da jaula
(`os-release` e os compiladores), falha de ambiente (Compilation Error, Judge Error, linguagem indisponível) nunca vai ao
memo, e os retratos ficam num subdiretório por contexto — o de contexto velho sai na calibração seguinte. O agente do juiz passa o diretório sempre e o reuse só
quando o autor pede (`moj calibrate --reuse`, ☐ ♻ no editor). Teste: `make test-calib-memo`.

**Rerun só do TLE perto do TL (10/11/2026).** O rerun serial vale para o TLE cujo tempo cobrado ficou até
`TLERERUN_BAND` × (TL + tolerância), e nunca menos que TL + tolerância + 1 s (o piso: com o TL mínimo da calibração,
0,0335 s, o múltiplo sozinho dava 0,07 s e um soluço de 80 ms virava TLE) — padrão 2,0; conf `TLERERUN_BAND=<x>` (número > 1, o `validate-problem.sh`
reprova outro valor) ou env `MOJ_TLE_RERUN_BAND`, que vence. Vizinhos pesados em memória no mesmo soquete inflam o
tempo em até ~1,6× (bancada de 06–07/11): a solução correta perto do TL vira TLE por azar e passa no rerun. O TLE
longe (laço infinito, morto no teto ETL — conferido pelo tempo, qualquer que seja o TL —, ou morto pela parede no
`TLCLOCK=cpu`) não repete mais — custava o ETL inteiro de
novo. O 1º rerun que confirma o TLE desliga os seguintes, como antes. O trace diz qual foi o caso. Teste: `make
test-final-loop`.

**Regra do veredicto (09/11/2026).** É uma opção do CONTEST, não do pacote: o job a traz e o agente do juiz a
passa em `MOJ_VERDICT_RULE`.
- `worst` (o padrão; treino e provas antigas): o veredicto é o do teste mais grave (`VERDICTORDER`).
- `first`: o veredicto é o do **1º teste que falhou** na ordem canônica — os exemplos (`tests/input/sample*`)
  primeiro, depois o resto, cada parte em ordem natural de nome (`LC_ALL=C sort -V`: `t2` antes de `t10`). O pool
  e o laço final usam essa ordem, então com `STOPWHEN_*` a execução para no 1º erro dessa ordem. Com grupos e
  sem `STOPWHEN_*`, a nota não muda, só o veredicto. Com `STOPWHEN_*` a parada cai em outro teste, e os grupos que
  não rodaram ficam zerados: a nota pode mudar. Por isso o contest novo só nasce `first` no modo icpc.

Só no `first` a ordem dos testes muda. No `worst`, a ordem do glob decide em que teste o `STOPWHEN` para (e o
`Xp`), e isso fica como sempre foi. O `report.env` leva `VERDICT_RULE` e `FIRST_FAIL` (o 1º teste que falhou), e
o report mostra o teste no cabeçalho. A calibração não passa a variável (`worst`). Teste: `make test-final-loop`.

Lê do `conf` do problema: todas as chaves de limite (ver `cdmoj/docs/PACOTE.md`).

### `cage-run.sh`: a jaula

O sandbox propriamente dito, feito com **bubblewrap** (`bwrap`). Roda **um** script isolado: sem
rede, sem acesso ao seu `$HOME`, com o sistema de arquivos só-leitura, como usuário sem privilégio, e
com limite de tempo e de memória.

Você normalmente **não chama este script à mão**: quem chama é o `build-and-test.sh`, uma vez para
compilar e uma vez por teste.

```
cage-run.sh -d <dir> -i <entrada> -o <saída> -s <log-stderr> -t <log-tempo> -r <script> -T <limite> -B <arq>
            [-w <dir-rw>] [-b <bind>]... [-R <rootfs>] [-M <MB>] [-C <cpus>] [-S <cpus> -U <user>]
```

| Flag | O que faz |
|---|---|
| `-r` | o script a executar (precisa ter o bit de execução) |
| `-d` | diretório com os arquivos, entra na jaula como `/tmp/dir`, só-leitura |
| `-i` / `-o` | a entrada (`/tmp/in`, só-leitura) e a saída (`/tmp/out`, escrita) |
| `-w` | um diretório de escrita em `/tmp/rwdir`. É o modo usado na **compilação** |
| `-T` | tempo-limite duro de parede (maior que o do problema, é uma rede de segurança). Com a variável `MOJ_CAGE_CPUSEC=<s>`, cada processo da jaula também tem um teto de CPU (`ulimit -t`; o relógio de CPU, `TLCLOCK=cpu`) |
| `-M` | limite de memória, em MB |
| `-R` | a raiz do sistema de arquivos da jaula (o rootfs). Também vem da variável `CAGE_ROOT` |
| `-b` | um bind extra para dentro da jaula (usado pelos `prep.sh` das linguagens e dos pacotes). Com rootfs, um caminho que ela não tem (ex.: `/home/moj/rootfs-extras`) ganha um tmpfs no ancestral, que devolve o que a rootfs tinha ali e volta a ser somente leitura (ver `SANDBOX.md`) |
| `-C` | lista de CPUs (formato do `taskset`: `0,1` ou `4-7`) onde a jaula roda **pinada** (`taskset -c` antes do `bwrap`, só sem root). É como cada teste recebe o seu grupo de k CPUs; dentro da jaula `nproc` = k |
| `-S` / `-U` | fixa CPU e usuário (só como root; os dois têm que vir juntos — e aí o `-C` é ignorado) |

O `/etc` entra inteiro na jaula, mas com **máscaras**: `shadow`, `sudoers`, chaves de `ssh` e afins
são zerados, e `passwd`/`group` viram arquivos sintéticos de uma linha. Detalhes em
**[SANDBOX.md](SANDBOX.md)**.

A jaula roda **sem core dump**: o `cage-run.sh` põe o limite de core (`RLIMIT_CORE`) em 1 byte, mole e duro, pelo
`prlimit`. Um programa que morre por sinal (segfault, abort, SIGFPE) sai tão rápido quanto uma saída normal, com o
mesmo exit (128 + sinal). Sem isso, o crash passava pelo tratador de core dump do host (com o `kernel.core_pattern` em
pipe ele roda mesmo com limite 0): ~0,18 s de parede nos juízes, e com um limite de tempo de parede pequeno virava
Time Limit Exceeded.
Teste: `test-cage-core.sh`; num juiz, o caso 7 do `stress-cage.sh`.

O tempo de CPU e o sinal de morte por memória são lidos do **escopo do systemd** em que a jaula roda. O `cage-run.sh`
pede `--expand-environment=no` ao `systemd-run`, porque as versões novas trocam `${VAR}` nos argumentos do comando e a
leitura cairia no cgroup da máquina inteira. Teste (serve também num juiz): `test-cage-scope.sh`.

### `calibreitor.sh`: medir o tempo-limite

```
calibreitor.sh <pacote>
```

Roda cada solução de `sols/good/`, pega o pior tempo por linguagem e grava `tl.<máquina>` e `tl` dentro
do pacote com as DUAS metades da tabela (os dois métodos de TL — `tl-methods.sh`; formato e regras em
`cdmoj/docs/PACOTE.md`, "Métodos de TL"):

```
TL[cpp]=.3035                 # MOJ: calibrafactor (1,35) × pior tempo AC + 0,02
TL[default]=.3035             #      o menor entre as linguagens
declare -A TLKATTIS           # (dentro do arquivo: o agente do juiz faz source dele sob set -u)
TLKATTIS[cpp]=1               # Kattis: o menor múltiplo de KATTIS_TIME_RESOLUTION (1 s) que é
TLKATTIS[default]=1           #         ≥ KATTIS_AC_TO_TIME_LIMIT (2,0) × pior tempo AC; default = o menor
```

Quem escolhe a metade é o `TLMETHOD` do conf (`moj`, o padrão, ou `kattis`), no julgamento: o
`build-and-test.sh` usa o `MOJ_TL_METHOD` do job (o servidor lê o conf ATUAL ao entregar o job) ›
`TLMETHOD` do conf › `moj`. O `TLMOD` sum/mult, o drift e o `TLOVERRIDE` valem por cima dos dois. Os
parâmetros do Kattis têm faixa (`KATTIS_AC_TO_TIME_LIMIT` e `KATTIS_TIME_LIMIT_TO_TLE` de 1 a 100,
`KATTIS_TIME_RESOLUTION` > 0 e ≤ 10); o `validate-problem.sh` reprova o valor fora dela (`conf_tlmethod_sane`).
Quem confere é o `_tlm_in`, em awk e sem `bc`, porque ele roda também no servidor (teste: `make test-tl-methods`).
Roda
**um teste por vez** (exporta `MOJ_PARALLEL=1`; o `ALLOWPARALLELTEST=n` de antes era vencido pelo
conf do pacote), cada um com as **k CPUs** do problema (`CPUNEEDED`; o agente dá o grupo de CPUs
via `MOJ_CPU_GROUPS`) — o tempo-limite é medido na MESMA forma em que o julgamento roda cada
teste. Só emite
tempo-limite para linguagem que teve pelo menos uma solução `good` **aceita** naquela máquina — com
`ALLOWTLEDURINGCALIBRATION=y` no conf, um **TLE** também conta como calibrada (para a `good` que
vive no limite de propósito). A conta exata é `calibrafactor × pior_tempo_AC + 0,02`.

Depois, roda as soluções de `pass/`, `slow/` e `wrong/` para conferência (o `CALIBRATE_ONLY_GOOD=1`
pula essa parte, e é o que o agente do juiz usa quando está com pressa).

**Raias (26/10/2026).** Com mais de um grupo de CPU no `MOJ_CPU_GROUPS` (`"g0|g1|…"`, do agente), o calibreitor
roda as soluções do mesmo tipo em paralelo: uma raia por grupo, cada uma pinada no seu grupo e rodando
`build-and-test.sh` com `MOJ_CPU_GROUPS=<o grupo>` e `MOJ_PARALLEL=1`. Cada solução segue com um teste por vez
em k CPUs. São duas fases com barreira: as `good` (a tabela sai delas) e depois `pass`+`slow`+`wrong`. Só o
processo principal lê os resultados, em ordem, e calcula a tabela, então o log e os arquivos saem iguais aos do
serial, só que no fim de cada fase. Sem grupos, ou com `MOJ_CALIB_LANES=0`, há uma raia só: o caminho de sempre.
O agente procura o nome `MOJ_CALIB_LANES` no `calibreitor.sh` para saber se pode pedir raias. Teste:
`test-calib-lanes.sh` (`make test-calib-lanes`). O calibreitor só roda e
registra; quem decide se cada solução fez o que a categoria pede é o **servidor**
(`cdmoj/server/api/v1/lib/calib-expect.sh`, tabela em `cdmoj/docs/PACOTE.md` §10).

Essas soluções são julgadas pelos **dois métodos** de uma vez (o calibreitor exporta `MOJ_CALIB_ALT=1`):
o `build-and-test.sh` julga pelo método do conf e grava, por teste, também o veredicto pelo OUTRO método
(`log.verdictalt`). Para isso o teste roda além do teto de sempre (TL + 2,2 s), até
`max(TL do outro método + drift, KATTIS_TIME_LIMIT_TO_TLE × TL Kattis) + 0,5 s` (teto de 30 s), e o
compare roda mesmo depois de um TLE pelo método ativo quando o processo terminou (o "compare tardio",
gravado em `<teste>-log.compare-alt`, fora do report). O veredicto ativo não muda; só a duração. Assim a
margem do Kattis (a solução lenta tem de passar de 1,5 × TL) fica medível, e trocar de método não perde o
juízo das soluções.

Antes das soluções, a calibração completa roda o **validador de entrada** do pacote
(`scripts/validator.cpp`, via `testlib/validator-run.sh`) e anexa o resultado ao `.calib-sols.json`
como uma entrada `category:"validator"` (o modo `CALIBRATE_ONLY_GOOD` não roda o validador).

Grava também um `report.html` por solução em `.calib-reports/`, que o agente sobe para o servidor,
e o vetor **ESTRUTURADO** da calibração em **`.calib-sols.json`**: por solução executada,
`{file, lang, category:good|pass|slow|wrong, verdict, method, etl, tests:[{name,code,time,tl,code_alt,tl_alt}]}`
— o vetor `tests` tem o mesmo formato do de uma submissão normal, UM item por teste (o rerun de TLE vale
pela última linha); `method` é o método dos `code`, `etl` o teto de tempo de cada teste, e
`code_alt`/`tl_alt` o veredicto e o TL pelo outro método (só pass/slow/wrong). O agente o envia no `/judge/calib-report`
(campo `sols`) e o autor o consome estruturado no `/problems/calib` (`moj calib`, `moj --json
calib`) para integrar com ferramentas externas. Durante a calibração o `tl` de cada teste é o
`CALIBRATIONTL` (dummy de medição), não o TL final.

**`TLOVERRIDE` no conf** (`TLOVERRIDE[default]=1.0`, `TLOVERRIDE[java]=2.5` — ver
`cdmoj/docs/PACOTE.md`): o autor decide o TL na marra. A calibração **ignora** o override (mede
de verdade: o calibreitor exporta `MOJ_CALIBRATING=1`); o **julgamento** o aplica no
`build-and-test.sh` DEPOIS dos `TLMOD` (o override é final) e o servidor o aplica em toda exibição.

**Concorrência (juiz multi-slot):** a tabela de TL de trabalho é PRIVADA — o calibreitor exporta
**`MOJ_TLFILE`** (um temp) para os `build-and-test.sh` filhos, e essa env **vence** a seleção
`tl.<máquina>`/`tl` (é o único jeito de apontar um TL fora do pacote). Os `tl.<máquina>`/`tl`
finais são publicados **atomicamente** (mktemp no mesmo diretório + `mv`) e o `.calib-reports/`
é montado em staging e trocado por rename no fim: outro slot julgando o MESMO problema nunca vê
placeholder, tabela parcial nem dir de reports pela metade. (Duas calibrações do mesmo pacote no
mesmo host continuam NÃO devendo rodar em paralelo — o agente serializa com flock por-problema;
rodando na mão, não dispare duas.)

### `validate-problem.sh`: o portão de qualidade

```
validate-problem.sh <pacote> [<id>]
```

Sai com 0 se o pacote passou, diferente de 0 se reprovou, e sempre escreve um relatório em
`$RUNDIR/validation/<id>.json` com o resultado de cada checagem. **Todas** as checagens são
obrigatórias: `has_author`, `has_statement`, `html_builds`, `secao_entrada`, `secao_saida` (o enunciado tem
`## Entrada` e `## Saída` — ou uma seção `## Interação`/`Interaction`/`Interacción`, que vale pelo par no problema
interativo; `SAMPLE=no` não dispensa), `examples_present`, `tests_paired`, `has_good_sol`, `good_sol_accepts`, **`scripts_exec`** (todo `scripts/**/*.sh` com +x — sem o bit, TUDO vira Compilation Error na jaula) e **`checker_src`** (compare.sh de testlib exige o `scripts/checker.cpp` junto), mais `score_file_sane` quando há `tests/score`.

Alguns avisos são só informativos e **não** reprovam: LaTeX vazando na prosa do enunciado, exemplo
escrito à mão no texto, checker commitado como binário, interativo (`scripts/arbitro.*`) sem a seção
`## Interação` (`interativo-sem-secao-interacao`), árbitro com a testlib que conta com o checker ou com a resposta do júri
(`arbitro-tout-sem-reprovar`, `arbitro-le-ans`) e a seção `## Interação` no lugar de Entrada/Saída num pacote sem
árbitro (`secao-interacao-sem-arbitro`).

Se o pacote passa, o script chama o `gen-problem-json.sh` sozinho.

Sem um sandbox de verdade (isto é, quando o `bwrap` é o `fbwrap`), a checagem `good_sol_accepts` é
**adiada** para a calibração, que roda num juiz real. Não é bug.

Variáveis: `VALIDATE_RUN_SOLS=0` pula a execução das soluções; `RUNDIR` diz onde escrever o relatório
(padrão: o `run/` ao lado do `mojtools/`; a raiz do workspace sai da posição do checkout, ou de `MOJ_WORKROOT`).

### `gen-problem-json.sh`: gerar o índice do aluno

Além de título/autor/TL/tags/coleções/idiomas/exemplos, o json leva **`cpu_needed`** e **`same_numa`**
(o `CPUNEEDED`/`SAMENUMA` do conf, lidos por sed): é por ele que o checklist pré-prova do contest sabe
que um problema paralelo precisa de juiz com k CPUs, sem abrir pacote. E leva **`script_langs`**: as linguagens que o
PACOTE traz (`scripts/<lang>/compile.sh`; `py3`/`py2` → `py`). Linguagem que não é da plataforma (grepe, l, lpp…) só roda
no problema que a traz, e o servidor recusa o envio dela nos outros (`lang_unavailable`).

```
gen-problem-json.sh <pacote> [<id>]
```

Lê o pacote e escreve `contests/treino/var/jsons/<id>.json`, que é o que o frontend consome:

```json
{ "id": "...", "title": "...", "author": "...", "time_limits": {...}, "tags": [...],
  "collections": [...], "languages": [...], "statement_html_b64": "...",
  "statement_langs": ["pt", "en"], "statements": { "en": { "title": "...", "html_b64": "..." } } }
```

Os **exemplos** vêm sempre dos arquivos de teste (`tests/input/sample*`, na ordem), nunca do texto do
enunciado, e são injetados no HTML. As explicações de cada exemplo vêm de **`docs/notes/<sample>.md`** (markdown, pareado pelo NOME do teste — é o formato de autoria; o antigo `docs/sample-notes.json`, por índice, só é lido como legado).
O editorial (`docs/solucao.md`) é **ignorado** de propósito: ele não pode chegar ao aluno.

**Idiomas.** O script renderiza um HTML por idioma do pacote (`docs/enunciado.<lang>.md`, ver
`statement-langs.sh`): o português vai em `title`/`statement_html_b64`, como sempre; cada tradução
vai em `statements.<lang>` com o título de `titles` do meta (ou o título em português). Os exemplos
saem em cada idioma com os rótulos do idioma, e a explicação traduzida (`docs/notes/<sample>.<lang>.md`)
cai na explicação em português quando falta. `statement_langs` lista os idiomas servidos. O HTML dos
exemplos é o de **`stmt_samples_html`** (`statement-langs.sh`) — o mesmo que o "Pré-visualizar" do
editor usa.

Os tempos-limite vêm do store dos juízes (`run/tl/<id>.json`) e são o **máximo entre as máquinas**,
mas só valem se o checksum do pacote ainda bate. Se o pacote mudou e ninguém recalibrou, cai no
arquivo `tl` do próprio pacote (o formato local, útil fora do servidor); se nem isso existe, o campo
sai vazio. As chaves legadas `py2`/`py3` fundem em `py` pelo maior valor.

Se o `conf` do pacote tem **`TLOVERRIDE`** ou **`TLMOD[<lang>.sum|.mult]`**, eles são aplicados por cima do
calibrado — a conta do juiz: `override[lang] // override[default] // ((calibrado[lang] // calibrado[default]) +
sum) × mult` —, porque o número que o aluno lê tem de ser o que o juiz vai cobrar. A regra é a `tl_eff`, cópia
literal da do servidor (`cdmoj lib/tl-store.sh`). Este script roda no **servidor** e o `conf` é código do autor:
o override e os ajustes são lidos por `sed`, **nunca** por `source`.

**O portão do índice público mora aqui** (`var/jsons/` é servido sem login: lista *e* enunciado).
É fail-closed: o default é privado, e só vira público se o `.moj-meta.json` disser `public: true` —
teste com `jq -e '.public == true'`, nunca com o `//` do jq, que trata `false` como ausente (foi
esse `//` que já vazou prova em elaboração). `PUBLIC=no` no `conf` legado e a variável
`MOJ_FORCE_PRIVATE=1` (que o servidor liga para org sem `public_allowed`) forçam privado. O JSON
carrega o campo `public`, e quem serve recusa `public:false` — defesa em profundidade, caso um
arquivo privado reapareça no diretório público por qualquer caminho.

Se o problema é privado, o JSON vai só para `jsons-private/`, e o do `jsons/` é removido.

### `confine.py` e `confine.sh`: prender um conversor

```
source confine.sh
"${CONFINE[@]}" [--rw PASTA]… [--ro CAMINHO]… [--sym] [--office] [--net] [--env NOME]… -- programa args…
```

Todo programa que **abre arquivo de alguém** (pandoc, `dot`, ImageMagick, LibreOffice, ghostscript, `tar`, `unzip`…) roda por aqui. Ele só
enxerga os programas e bibliotecas do sistema, o código do mojtools, o que `--ro` e `--rw` derem, e escreve só nas pastas `--rw`. Não tem rede
(`--net` libera as portas 80 e 443 e a resolução de nomes, para a figura de link), não fala com serviço local e não recebe o ambiente de quem
chamou, só uma lista curta. Quem impõe é o kernel (Landlock para arquivos, seccomp para soquetes); os filhos herdam e não há como desfazer. Custo:
a largada de um python. `--sym` deixa criar link simbólico (extrair pacote). `--office` é do LibreOffice: ele cria um soquete com nome fixo direto
no `/tmp`, e sem a opção não converte nada.

| `MOJ_CONFINE` | O que acontece |
|---|---|
| vazia | prende; em sistema sem Landlock (Mac, kernel antigo), roda solto e avisa no stderr |
| `must` (o servidor, pelo `lib/confine.sh` do cdmoj) | sem Landlock, ou com o de um kernel anterior ao 6.2 (6.7 com `--net`), **não** executa: sai 126 |
| `off` | não prende |

`MOJ_CONFINE_RO` (caminhos separados por `:`) acrescenta leitura. Três avisos para quem for usar: do que já está aberto só passam stdin, stdout e
stderr (`<`, `>`), então `<(…)` não serve de argumento; `TMPDIR` e `HOME` passam a ser a primeira pasta `--rw`, e o `/tmp` de todos fica fechado, então programa que ignora o `TMPDIR`
fica sem temporário e às vezes sai com 0 sem escrever nada (confira a saída); e a pessoa ainda consegue saber se um caminho **existe**, só não
consegue abri-lo. Teste: `make test-confine`.

### `render-statement.sh`: renderizar o enunciado

```
render-statement.sh <arquivo-do-enunciado> [formato] [html-dos-exemplos] [título] [idioma]
```

Escreve o HTML completo no stdout. `[formato]` é `md` (padrão), `org`, `tex` ou `html`: a página HTML já pronta, que o
admin de um contest envia. Dela vale o corpo, pela mesma lista; script, folha de estilo, formulário e quadro saem. Usa pandoc com `--mathml` (a matemática vira MathML de verdade), sempre pela
`safe_html_pandoc` (`safe-html.sh`): leitura em `--sandbox` (inclusão do org e do LaTeX não lê arquivo) e saída pelo
filtro `html-safe.lua`, que só deixa passar o HTML de uma lista e embute as imagens que são arquivo de `docs/` (a de um
link é baixada pelo `fetch-image.py`, só de endereço público). Etiqueta fora da lista vira texto. Enunciado ou `docs/`
que seja link simbólico: rc 1. Teste: `make test-html-safe`. Injeta o `<h1>` a partir do
**título**, que é um argumento, e remove um `% Título` legado da primeira linha. O 5º argumento é o
**idioma** (`pt`, `en`, `es`; default `pt`) e só define o `<html lang>` — a tradução mora no arquivo
que você passa e os rótulos dos exemplos vêm prontos no HTML dos exemplos. Blocos de código
` ```{.graph} ` (fonte graphviz DOT) viram **SVG** via `dot` (lua-filter `graphviz.lua`) —
ver **[docs/enunciado-grafos.md](docs/enunciado-grafos.md)**.

**Este é o único renderizador de enunciado do MOJ.** O botão "Pré-visualizar" do editor, o HTML que o
aluno lê e o que a validação confere passam todos por aqui. Se você precisa mudar como o enunciado é
renderizado, é neste arquivo, e a mudança vale para os três de uma vez. Não crie um segundo pandoc por
fora. Texto de autor que vira HTML em outro lugar (nota de exemplo, notícia, documento da prova) usa a mesma
`safe_html_pandoc`.

### `pkg-links.sh`: os links simbólicos de um pacote recebido

`pkg-links.sh <pasta>` lista os links simbólicos que apontam para fora da pasta e sai com rc 1 se houver algum. O upload
do servidor e o `kattis/import.sh` o rodam antes de ler o pacote.

**As imagens saem no tamanho em que aparecem.** Depois do pandoc, o `statement-images.py` reduz cada imagem
embutida a **2× a largura em que ela aparece** (o atributo `width` do autor, ou a coluna do enunciado quando
não há largura), com teto de 1600 px. Nunca aumenta; PNG continua PNG e JPEG continua JPEG; GIF, SVG e WebP
ficam como estão; a imagem só é trocada se ficar menor. Qualquer falha (sem `python3`, sem ImageMagick,
imagem corrompida) deixa o HTML como o pandoc gerou. Na IX CFP UnB, os enunciados tinham PNGs de 1280 px
exibidos com 202 px e chegavam a 3,1 MB; reduzidos assim, ficaram 86% menores. `MOJ_STMT_IMG=0` desliga;
`MOJ_STMT_IMG_FACTOR`, `MOJ_STMT_IMG_MAX` e `MOJ_STMT_IMG_COLUMN` ajustam o fator, o teto e a coluna.
`statement-images.py --check < enunciado.html` só mede (JSON com o número de imagens e os bytes antes e
depois). A validação avisa, sem bloquear, o enunciado que passa de 500 KB mesmo depois disso
(`enunciado-grande(<KB>KB)`) e a imagem de **link externo** (`imagem-externa(<n>)`): o pandoc a baixa ao gerar
o enunciado, e se o site sair do ar a próxima geração perde a imagem — ponha a imagem no pacote (`docs/`).
Teste: `make test-images`.

### `gen-report.sh`: o relatório da submissão

```
gen-report.sh <diretório-de-trabalho>
```

Recebe o diretório que o `build-and-test.sh` imprimiu na primeira linha e gera o `report.html`:
veredito, barra de tempo de cada teste em relação ao limite, pico de memória, e o diff colorido entre
o que saiu e o que era esperado. O HTML é autocontido.

O painel do que o compare disse muda de título com o `COMPARE_KIND` do `report.env`:

| `COMPARE_KIND` | Título | Como aparece |
|---|---|---|
| `diff` | Diff (esperado × obtido) | colorido, linha a linha |
| `checker` | Mensagem do corretor | texto puro: a mensagem da testlib |
| `interactive` | Mensagem do árbitro | texto puro |
| `custom` | Saída da comparação | texto puro, ou diff colorido se o arquivo começa como um diff |
| vazio (`report.env` antigo) | Diff (esperado × obtido) | como antes |

Num teste que **falhou** e rodou, o report mostra também dois blocos recolhidos (pedido do Daniel Saad,
17/12/2026: com checker, o log só trazia a mensagem dele):

- **Saída do programa**: o que o programa imprimiu. Em TLE e RE é o que saiu antes de parar.
- **Saída esperada**: só quando o compare rodou, isto é, onde o diff padrão já a mostraria. Em TLE e RE o
  compare não roda, e ela não aparece. No MLE ele roda antes de a memória decidir, e ela aparece.

Saída vazia (ou esperada ausente) aparece como "(vazia)". Teste AC não ganha os blocos. Interativo também não:
lá o `team_output` é a linha de resultado do árbitro, não o que o jogador escreveu. Os tetos são próprios (ver
[Tamanho do report](#tamanho-do-report)). Quem vê esses blocos é quem já vê o log: o servidor não mudou.

A barra de tempo tem três cores, com legenda própria:
- **azul**: dentro do limite;
- **amarelo**: acima do limite, mas o teste não é TLE, porque passou pela tolerância (`TL_DRIFT` do
  `report.env`, que o `build-and-test.sh` grava a partir de `TLMOD[<lang>.drift]` › `TLMOD[default.drift]`
  › 0);
- **a cor de TLE do mapa de testes**: estourou.

O vermelho do Wrong Answer não aparece no gráfico: antes um AC dentro da tolerância saía vermelho (relato
do Daniel Saad, 24/09/2026).

Você não costuma chamar este script: o `build-and-test.sh` já o chama no fim.

### `tl-checksum.sh`: os dois carimbos do pacote

```
tl-checksum.sh <pacote>              # 16 dígitos hex — o carimbo ESTREITO (tl_checksum)
tl-checksum.sh --all-sols <pacote>   # 16 dígitos hex — a VERSÃO do pacote (pkg_version)
```

O **estreito** cobre *o que pode mudar o tempo de execução ou o veredicto*: o `conf`, os
`tests/{input,output,score}`, as `sols/good/*` e o `scripts/*` (conteúdo **e** bit de execução),
**menos** `scripts/validator.cpp` (o validador de entrada não julga solução; ele entra só na versão do
pacote, abaixo).
Em `tests/output`, arquivo **vazio conta como ausente** — sem isso um problema interativo (que não
tem saída esperada) pedia recalibração para sempre. O juiz faz a mesma conta: saída esperada ausente é
comparada como vazia (com um aviso no `run-trace.log`), nunca Judge Error. O validador continua
reprovando teste sem par.
Não cobre o enunciado, as tags nem o autor.

É por isso que **corrigir um typo no enunciado não força recalibração**, mas trocar um teste (entrada
ou saída esperada), o `tests/score`, uma solução `good`, o `conf` ou um script força.

Do `conf` ficam de fora, nos DOIS carimbos, as linhas que não mudam TL medido nenhum: `SAMPLE` (exemplos no
enunciado), `FUNCTION_LANGS` (o editor do aluno) e `TLMETHOD` (o método do TL: a tabela traz as duas
metades, e o juiz recebe o método no job). Os `KATTIS_*` entram: mudam o TL Kattis. O `TLCLOCK` e o `WALLTL`
entram também: o relógio muda o que a calibração mede, então trocá-lo (ou só o teto de parede) recalibra.

Com **`--all-sols`** entram também as `sols/{pass,slow,wrong,upcoming}`, e o resultado é a **versão
do pacote**: é ela que o servidor devolve ao juiz em `/judge/package-meta`, e é comparando-a que o
agente decide **re-baixar o pacote**. Por que dois carimbos: o estreito também é o que diz se o TL
medido ainda vale, então ele não pode mudar quando o autor salva uma solução `wrong` (o tempo-limite
sumiria da prova); mas o juiz precisa enxergar QUALQUER mudança em `sols/`, senão o "Calibrar" roda
o `sols/` do cache velho — julgando solução já apagada e ignorando a recém-escrita (2026-09-20).

### `score-summary.sh`: pontuação por grupos

Não é um comando: é um trecho que o `build-and-test.sh` carrega sozinho quando o pacote tem
`tests/score` (e não tem um `scripts/summary.sh` próprio). Interpreta os grupos, aplica o tudo ou nada
por grupo, soma os pesos e reescreve o veredito com a nota.

O veredito é o do **pior teste** (ou o do 1º que falhou, com a regra `first` do contest), como no problema sem
grupos (a mesma conta do `build-and-test.sh`: `SMALLRESP` → `VERDICT_CANON`); os grupos decidem só a nota. A última linha fica
`<veredito canônico>,<pontos>p. Pontos | <por grupo> | [quantitativos <código>(<n>) …]`:

| Situação | Última linha (exemplo) |
|---|---|
| todos os grupos aceitos | `Accepted,100p. Pontos \| 30 \| 70 \|` |
| um grupo caiu; pior teste WA / TLE / MLE / RE | `Wrong Answer,30p. …` · `Time Limit Exceeded,30p. …` · `Memory Limit Exceeded,30p. …` · `Runtime Error,30p. …` |
| pacote quebrado: teste sem grupo, ou grupo de peso>0 sem teste com todos os testes aceitos | `Judge Error,0p. teste 'x' sem grupo em tests/score (erro do pacote)` |

O rótulo é o **canônico** (nunca `Possible Runtime Error, non-zero return`, que tem vírgula) e nunca
tem dígito seguido de `p`: o primeiro `NNp` da linha é a nota, e é assim que o servidor a lê. Até
24/09/2026 toda falha de grupo saía `Wrong,<n>p` — o aluno lia "resposta errada" num TLE. O
histórico gravado antes disso fica como está (o servidor lê `Wrong` como Wrong Answer). Pacote
quebrado é **Judge Error com nota 0**: erro do pacote, não do aluno (o `validate-problem.sh` já barra
os dois casos). Teste: `make test-score` (`test-score-summary.sh`).

### `gen-problem-owners.sh`: o índice de donos (roda no servidor)

Sem argumentos. Varre **todos** os pacotes e escreve
`contests/treino/var/problem-owners.json`, que a gestão de problemas usa para saber, de cada problema:
quem é o dono, em que coleções está, se é público, o checksum atual, quando foi publicado pela
primeira vez, em quais linguagens existe solução `good` (`good_langs`, medido do pacote) e a
**whitelist** de linguagens que o autor declarou (`languages`, do `.moj-meta.json` — as duas coisas
são diferentes: a primeira é o que existe, a segunda é o que o aluno pode enviar).

Ele mantém um cache por commit de cada problema, para não ter que recalcular o checksum de um pacote
que não mudou.

### `make-sysroot.sh`: construir o rootfs da jaula

```
make-sysroot.sh [--base ubuntu:24.04] [--out DIR] [--tag moj-sysroot] [--pkgs "..."] [--apl arq.deb]
```

Constrói uma imagem com todos os compiladores (a partir de `sysroot/Containerfile`, com podman) e a
exporta para um diretório. Aponte a variável `CAGE_ROOT` para esse diretório e a jaula passa a rodar
dentro dele.

Vale a pena porque o toolchain fica **igual em todas as máquinas de juiz**, e não depende do que
alguém instalou no host.

### `check-deps.sh`: o doutor de dependências

```
check-deps.sh [--rootfs DIR] [--quiet]
```

Diz o que falta na máquina. Sem `--rootfs`, confere os compiladores no `PATH` do host. Com
`--rootfs`, confere os compiladores dentro do rootfs e só o runtime no host. Diz também se a jaula deixa abrir
outro namespace, que é o contexto do programa do aluno no problema interativo. Sai com erro apenas se faltar dependência **dura**.

### `stress-cage.sh`: testar o sandbox

```
stress-cage.sh [limite-de-memória-em-MB]
```

Seis ataques contra a jaula: fork bomb, alocação infinita, escrita em massa, acesso à rede, leitura do
seu `$HOME` e leitura dos segredos do `/etc`. Imprime PASS ou FAIL para cada um. **Qualquer FAIL
significa que a máquina não deve receber prova hostil.**

### `convert-enunciado.sh`: converter enunciado antigo

```
convert-enunciado.sh <pacote> [--write]
```

Converte um `docs/enunciado.tex` ou `.org` para markdown canônico. Sem `--write` só imprime o
resultado, para você conferir. É uma ferramenta de mão, usada em migração, e o resultado sempre pede
uma revisão humana.

### `Makefile`

| Alvo | O que faz |
|---|---|
| `make help` | lista os alvos |
| `make check` | roda `bash -n` em todos os `.sh` **e confere o bit +x no ÍNDICE DO GIT** dos drivers que a jaula executa (`lang/*/{compile,run,compare}.sh`, os stubs de `testlib/` e de `interactive/`) e que o `interactive/run.sh` está em `run.sh.versoes` — é o gate que impediu uma linguagem inteira de não rodar em juiz nenhum. **Rode antes de commitar** |
| `make deps` | o `check-deps.sh` |
| `make sysroot` | constrói o rootfs e exporta para um diretório |
| `make sysroot-image` | só a imagem, sem exportar |
| `make sysroot-tar` | um tarball do rootfs, para máquinas que não têm podman |
| `make sysroot-push` | publica a imagem no registry |

## 6. As linguagens (`lang/`)

Cada linguagem aceita é um diretório `lang/<lang>/`, e todas seguem o **mesmo contrato**. Adicionar
uma linguagem é criar um diretório novo, não mexer no julgador.

As 17 linguagens de hoje: `apl`, `c`, `cpp`, `cs`, `go`, `hs`, `java`, `js`, `kt`, `ml`, `pas`, `pl`
(Prolog), `py`, `riscv`, `rs`, `sh`, `spim`.

> **Python é uma linguagem só: `py`**, rodada com **pypy3**. As extensões `.py2` e `.py3` são
> **legadas**: o julgador as normaliza para `py` sozinho. O `lang/py/compile.sh` faz uma checagem de
> sintaxe, então erro de sintaxe em Python vira **Compilation Error**, e não Runtime Error.

> **SPIM só recebe ASCII.** O `spim` 8.0 da rootfs (pacote do Ubuntu 24.04) trava com qualquer acento em
> UTF-8 no fonte, em comentário ou em string, em qualquer locale. O `build-and-test.sh` troca cada byte fora do
> ASCII da cópia de trabalho por `?` e avisa no `run-trace.log`. Um acento num comentário deixa de travar; uma
> string acentuada sai com `?`, e a saída fica errada em vez de estourar o tempo. O arquivo do aluno não muda.

> **C++ é uma linguagem só: `cpp`**, com quatro extensões: `.cpp`, `.cc`, `.cxx` e `.c++`. A tabela
> extensão → linguagem tem uma fonte só: `lang-canon.sh`. O `build-and-test.sh` copia o arquivo
> para a jaula com a extensão canônica (`sol.cc` vira `sol.cpp`). Assim o `lang/cpp/compile.sh` e
> os `scripts/cpp/compile.sh` dos pacotes, que procuram `*.cpp`, funcionam sem mudança.

### `lang/<lang>/compile.sh`

Roda **dentro da jaula**, num diretório de escrita (`/tmp/rwdir`) que já tem o fonte do aluno.

```sh
exec 2>/tmp/stderrlog > /tmp/out   # stderr vai p/ o log, stdout vai p/ /tmp/out
cd /tmp/rwdir
gcc -O2 -static sol.c -o main      # ... compila ...
echo BIN=main                      # OBRIGATÓRIO
```

**A regra que importa: o script tem que imprimir `BIN=<artefato>` no stdout.** Se não imprimir, o
julgador entende que a compilação falhou e o veredito é **Compilation Error**. É assim que se
implementa "proibir a função `exp()`": o `compile.sh` faz um `grep` no fonte do aluno e, se achar,
sai sem imprimir o `BIN=`.

O tempo-limite da compilação é de 30 segundos. Uma linguagem de compilador lento sobe isso com um
arquivo `lang/<lang>/compile-tl` (em segundos) — e o **pacote** pode sobrescrever com
`scripts/<lang>/compile-tl`, que tem precedência. Hoje só o Kotlin usa (120 segundos, porque a JVM
do `kotlinc` demora a esquentar).

### `lang/<lang>/run.sh`

Roda **dentro da jaula**, com o binário em `/tmp/dir` (só-leitura), a entrada em `/tmp/in` e a saída
em `/tmp/out`.

```sh
exec &>/tmp/stderrlog
cd /tmp/dir
source binfile.sh                  # define BIN, MOJ_MEMLIMITMB, MOJ_STACKKB; exporta MOJ_TEST_CPUS, OMP_NUM_THREADS
exec ./$BIN < /tmp/in > /tmp/out
```

O `binfile.sh` **não é um arquivo deste repositório**: ele é gerado em tempo de execução pelo
`build-and-test.sh`, e é o canal por onde os limites do problema entram na jaula. É por isso que o
`run.sh` do Java consegue dimensionar a JVM com o limite certo:

```sh
exec java -Xmx${MOJ_MEMLIMITMB:-500}m -Xss${MOJ_STACKKB:-131072}k $(basename $BIN .class) < /tmp/in > /tmp/out
```

E é por ele que um problema paralelo sabe **quantas CPUs o teste tem**: `MOJ_TEST_CPUS` (= `CPUNEEDED`
do conf, ou o que o agente deu) e `OMP_NUM_THREADS` com o mesmo valor, já **exportados** — um
programa OpenMP se dimensiona sozinho, e o `run.sh` de MPI faz `mpirun -np "$MOJ_TEST_CPUS"`
(template `paralelo-mpi`). Com k = 1 os dois valem 1: um OpenMP num slot de uma CPU não fica criando
threads que só se revezam.

### `lang/<lang>/prep.sh`

Opcional. É carregado **no host**, fora da jaula, antes de compilar. Só serve para duas coisas: copiar
um arquivo para o diretório de trabalho, e acrescentar um bind à jaula
(`EXTRABINDINGS+=" -b /opt/kotlin"`; o caminho pode nem existir na rootfs — `-b /home/moj/rootfs-extras/planners`, as
camadas extras do juiz —, desde que exista no host). Precisa do bit de execução, e **nunca** deve chamar `exit` (use
`return`), porque ele é carregado, não executado.

### `lang/compare.sh`

O comparador **padrão**, usado quando o problema não traz um checker próprio. Compara a saída do
aluno com o gabarito, tolerando cada vez mais diferença, e responde pelo código de saída:

| Código | Significado |
|---|---|
| `4` | as saídas batem exatamente. **Accepted** |
| `5` | batem ignorando espaços em branco e maiúsculas. **Accepted, com erro de formatação** |
| `6` | não batem. **Wrong Answer** |
| outro | erro do próprio comparador. **Erro de juiz** |

Este é o mesmo contrato que um `scripts/compare.sh` de problema tem que cumprir, e ele recebe três
argumentos: `$1` a saída do aluno, `$2` o gabarito, `$3` a entrada.

### `compare-cage.sh`: a jaula do comparador

```sh
compare-cage.sh prepare <compare.sh> <pacote> <dir>              # uma vez por julgamento
compare-cage.sh run <dir> <saída do time> <gabarito> <entrada>   # uma vez por teste
```

O `scripts/compare.sh`, o checker testlib e o `output_validator` do Kattis são código do autor do problema, e leem a saída
do aluno. O `build-and-test.sh` os roda numa jaula própria:

- **O que ele enxerga:** os programas da rootfs, as camadas extras do juiz (`~/rootfs-extras`, no mesmo caminho, se a pasta
  existe), o próprio pacote (em `/tmp/pkg`) e os três arquivos, tudo somente leitura.
  Não há rede, nem outro pacote, nem o ambiente do juiz. Rascunho: o diretório de trabalho e o `/tmp`, que somem no fim.
- **Limites:** 60 s por teste (`MOJ_COMPARE_TL`, até 300), 2 GB (`MOJ_COMPARE_MEMMB`, até 8192), 512 processos e 16 MB de
  log. Passar de um limite, ou sair com código diferente de 4, 5 e 6, é erro de juiz (UE). Depois de 3 estouros de tempo no
  mesmo julgamento, os testes que faltam saem UE sem rodar.
- **Mesmo resultado em qualquer juiz:** `awk` (gawk), `bc`, `jq`, `grep` e `python3` (PyPy) são os da rootfs, e o locale é
  sempre `C.UTF-8`. Rootfs antiga, sem gawk, bc ou jq: valem os programas do host, e o `make deps` com `--rootfs` avisa.
- **O que segue direto:** o comparador padrão e o do interativo, que são do MOJ. Quem decide é o conteúdo do arquivo.

Custa cerca de 50 ms por teste (medido na máquina de desenvolvimento). Teste: `make test-compare-cage`.

### `lang-test/`

Uma bateria de fumaça: um "olá, mundo" em cada uma das linguagens, julgado contra um pacote mínimo.

```sh
cd lang-test && make alltests
```

Se alguma linguagem parar de funcionar na máquina, é aqui que aparece primeiro.

E há a bateria irmã, com o **nome de arquivo que o navegador produz** quando o aluno baixa o
código duas vezes (`OlaMundo(1).<lang>`):

```sh
cd lang-test && make hostile
```

Ela existe porque esse nome já custou um veredicto errado: o mesmo código dava AC como `l.cpp` e
**Compilation Error** como `l(1).cpp` — o nome chega ao recipe do make, que o entrega ao
`/bin/sh`.

**Java e Rust ficam de fora por definição**: nas duas o nome do arquivo é semântico para o
compilador (`javac` exige que o arquivo case a classe pública; `rustc` deriva daí o *crate name*
e recusa parênteses), então ali `OlaMundo(1)` é Compilation Error legítimo — quem evita isso é o
servidor, normalizando o nome na submissão.

As duas baterias precisam de `bwrap` de verdade **e do rootfs do juiz**
(`CAGE_ROOT=$HOME/moj-sysroot`), e a leitura é por comparação: rode `make alltests` antes, na
mesma máquina. A checagem que roda em qualquer máquina é `make check` na raiz
(`check-quoting.sh`).

## 7. Como um problema customiza o julgamento

O `build-and-test.sh` procura os scripts **do problema antes** dos padrões da linguagem. Essa é a
única coisa que você precisa entender sobre correção especial:

| Ele procura primeiro | Se não achar, usa |
|---|---|
| `<pacote>/scripts/<lang>/compile.sh` | `mojtools/lang/<lang>/compile.sh` |
| `<pacote>/scripts/<lang>/run.sh` | `mojtools/lang/<lang>/run.sh` |
| `<pacote>/scripts/<lang>/prep.sh` | `mojtools/lang/<lang>/prep.sh` |
| `<pacote>/scripts/<lang>/compare.sh` | `<pacote>/scripts/compare.sh` | `mojtools/lang/<lang>/compare.sh` | `mojtools/lang/compare.sh` |
| `<pacote>/scripts/summary.sh` | `mojtools/score-summary.sh` (se houver `tests/score`) |

É só isso. Submissão de função, ban de função da biblioteca, checker com tolerância, problema
interativo: tudo é alguma combinação dessa tabela. Os detalhes estão em
**[docs/correcao-especial.md](docs/correcao-especial.md)**.

Lembre que **qualquer** mexida em `scripts/` muda o checksum do pacote e dispara recalibração no
juiz.

## 8. Mapa do repositório

| Diretório | O que é |
|---|---|
| `lang/` | uma pasta por linguagem aceita, todas com o mesmo contrato (seção 6) |
| `lang-test/` | o "olá, mundo" de cada linguagem, para conferir a máquina (`make alltests`; `make hostile` = o mesmo com nome de arquivo hostil) |
| `check-quoting.sh` | portão do `make check`: o nome do arquivo do aluno nunca chega solto a um shell (recipe do make, `$BIN`, `binfile.sh`) |
| `interactive/` | o driver comum dos problemas interativos, mais o instalador. Técnico: `interactive/README.md` |
| `testlib/` | a testlib vendorada, a ponte de compilação e o instalador de checker. Técnico: `testlib/README.md` |
| `script-templates/` | templates de correção especial que o editor web oferece num seletor. Criar um template é criar uma pasta aqui |
| `kattis/` | importar e exportar problemas no formato Kattis (usado no ICPC). Ver `kattis/README.md` |
| `sysroot/` | a receita do rootfs com os compiladores (`Containerfile`) |
| `docs/` | os guias de autoria: correção especial, checker testlib, problema interativo |

### Documentação

- **[SANDBOX.md](SANDBOX.md)**: como a jaula funciona, como escolher a raiz, o endurecimento.
- **[docs/correcao-especial.md](docs/correcao-especial.md)**: `scripts/` por problema.
- **[docs/checker-testlib.md](docs/checker-testlib.md)**: escrever um checker.
- **[docs/validador-testlib.md](docs/validador-testlib.md)**: escrever um validador de entrada.
- **[docs/problema-interativo.md](docs/problema-interativo.md)**: escrever um problema interativo.
- **[docs/submissao-de-funcao.md](docs/submissao-de-funcao.md)**: problema de submissão de função.
- **[docs/problema-paralelo.md](docs/problema-paralelo.md)**: problema paralelo (OpenMP/MPI): `CPUNEEDED`, `SAMENUMA`, como o TL é medido, o que o `run.sh` deve fazer.
- **[docs/enunciado-grafos.md](docs/enunciado-grafos.md)**: desenhar grafo no enunciado (graphviz).
- **`cdmoj/docs/PACOTE.md`** (no repositório `cdmoj`): o **formato do pacote**, orgs, coleções e
  metadados. É a referência.
- **`cdmoj/docs/FLOW.md`**: o caminho de uma submissão, do browser até o placar.

### Antes de commitar

```sh
make check          # bash -n em todos os .sh
```

Licença: GNU General Public License, versão 2 (GPL-2.0-only). O texto completo está em [LICENSE](LICENSE).

### Exemplos como dado

`gen-problem-json.sh` grava no json servível o campo `samples` (`[{name, input, output}]`), com os mesmos
exemplos que o enunciado mostra (`stmt_sample_names`, em `statement-langs.sh`). Um teste oculto nunca
entra nesse campo. O servidor serve esse campo em `/treino/problem` e `/contest/samples`; a CLI
`moj-comp samples` e o botão **Exemplos** da web leem dali. Tetos: `STMT_SAMPLE_MAX_BYTES` (256 KB)
trunca o bloco no HTML com o aviso "Exemplo grande"; `STMT_SAMPLE_JSON_MAX_BYTES` (4 MB) troca o dado
por `{name, size, too_big:true}`.

### Tamanho do report

`gen-report.sh` corta cada bloco embutido (entrada, stderr, diff, logs) em `REPORT_MAX_BYTES`
(64 KB) além do corte por linhas — uma linha de 1 MB não entra inteira.

As saídas do programa e esperada têm tetos menores: `REPORT_OUT_MAX_BYTES` (16 KB) e `REPORT_OUT_MAX_LINES`
(100) por bloco, e só os primeiros `REPORT_OUT_MAX_TESTS` (20) testes que falharam as trazem. Os outros dizem
que foram omitidas.

O `.org` passa por `tr -d '\000'` e `iconv -f UTF-8 -t UTF-8 -c` antes do pandoc. Um byte inválido em
qualquer bloco (a saída do programa, o stderr, o diff, um corte no meio de um acento) fazia o pandoc ler o
arquivo inteiro como latin1, e todo acento do report virava lixo ("SaÃ­da"). Sem um `iconv` que funcione,
só o `tr` roda.

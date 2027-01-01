# mojtools — sandbox de julgamento + enunciados

Ferramentas de **julgamento** e de **enunciado/validação** de problemas. Repo git próprio
(`cd-moj/mojtools`). Roda em **dois lugares**: no **servidor** (validar/indexar problema) e em
cada **juiz** (compilar/rodar em sandbox, calibrar). Uma máquina de juiz clona só `judge` + este.
Workspace multi-repo: ver `../CLAUDE.md`.

**Manual de uso (humano): `README.md`** daqui — roteiro de montar um pacote do zero + referência de
cada comando + contrato de `lang/<lang>/`. **Formato do pacote: `cdmoj/docs/PACOTE.md`** (fonte única).

## Scripts principais

- `cage-run.sh` — sandbox **bubblewrap** (`bwrap`). Roda do **root do host** (default) ou de um
  rootfs via `CAGE_ROOT`. `make-sysroot.sh` monta um rootfs Ubuntu com os compiladores. O
  default de `python3` é **PyPy3**. Limite de memória `-M`: root = cgroup v1 (cset); **sem root
  = cgroup v2 via `systemd-run --user --scope` (MemoryMax; degrada com aviso sem user manager)**.
  **/etc entra INTEIRO da raiz escolhida, com MÁSCARAS** (shadow/sudoers/ssh/… zerados; passwd/
  group sintéticos nos DOIS modos) — `prep.sh` NÃO binda nada de /etc (só /opt/kotlin, /opt/mdyalog,
  /var/lib/ghc); ver SANDBOX.md. Antes de prova hostil, rode **`stress-cage.sh`** num juiz real
  (ver `SANDBOX.md` §Hardening). **`-b` de caminho que a ROOTFS não tem** (08/12/2026; `~/rootfs-extras` do juiz, os
  `compiladores#*-sas`: "Can't mkdir parents … Read-only file system"): `cage_extra_mounts` põe `--tmpfs` no ancestral mais
  fundo que a rootfs tem, DEVOLVE o que ela tinha ali (`--ro-bind`/`--symlink` por entrada — a `ubuntu:24.04` traz
  `/home/ubuntu`; o tmpfs nunca esconde nada) e fecha com `--remount-ro`; fora disso (raiz, symlink, ilegível, nome com
  espaço/curinga, > `CAGE_EXTRA_MAX`, e o que a jaula já monta: /tmp /var/tmp /run /proc /dev) avisa e não mexe. Sem
  `CAGE_ROOT` ou com o caminho na rootfs, o argv é o de sempre byte a byte. `Can't find source path` = camada não
  provisionada no HOST (nada a ver com isto). Testes: `test-cage-extras.sh` (bwrap falso; `CAGE_LIB_ONLY=1` sourceia só
  a função) e, num juiz, `test-cage-extras-real.sh` (bwrap de verdade).
  **Sem core dump na jaula (19/12/2026; achado da sessão do artigo científico na pesquisa de TL):** `RLIMIT_CORE` = 1
  BYTE, mole e duro (`prlimit --pid $BASHPID --core=1:1` no subshell do exec, ao lado do `-f`/`-t`). Com o core_pattern
  do host em pipe o kernel chama o tratador mesmo com limite 0 (medido no dev; nos juízes, inferido de sonda), o crash
  levava ~0,18 s de parede nos juízes e, com TL de
  parede < ~0,16 s, todo segfault/abort/SIGFPE saía TLE (o `_verdict_for` confere o tempo ANTES do sinal — ordem MANTIDA
  de propósito: quem passa do TL e depois crasha segue TLE). 1 é o valor especial do kernel (o pipe aborta; o padrão de
  arquivo não grava); o `ulimit -c` do bash conta blocos de 1024, daí o prlimit. Sem prlimit ou com o limite DURO do
  agente já 0: `ulimit -c 0` + aviso no stderr. Testes: `test-cage-core.sh` (cage-run real, bwrap falso) e o caso 7 do
  `stress-cage.sh` (num juiz).
  **O escopo pede `--expand-environment=no` (28/12/2026)**: o systemd novo (medido no 262) troca `${VAR}` nos argumentos
  do comando, e o invólucro do `cpu.stat`/`memory.events` usa `${cg}` — lia o cgroup RAIZ (CPU da máquina inteira ⇒ TLE com
  `TLCLOCK=cpu`; `oom_kill` perdido ⇒ RE no lugar de MLE). O 255 dos juízes não expande e aceita a opção; systemd que
  não a conhece cai no probe sem ela. Teste: `test-cage-scope.sh` (`make test-cage-scope`; roda também num juiz).
- `build-and-test.sh <lang> <sol> <pkg> [y]` — compila + roda contra os testes; o veredicto é a
  **última linha** da saída (`FINALRESP`, ex.: `Accepted,100p` — nome + score embutido). Usa
  `lang/<lang>/run.sh` (um por linguagem, mesmo contrato). Além do stdout, grava `report.env`
  (`KEY=%q`, lido por `gen-report.sh` e pelos backends de juiz) com o veredicto **estruturado**:
  `SMALLRESP` (código curto), `FINALRESP` (display c/ score), **`VERDICT_CANON`** (nome canônico
  **limpo**, sem score — `Accepted`/`Wrong Answer`/… — p/ o backend casar o auto-veredicto),
  **`SCORE`/`SCORE_MAX`/`SCORE_KIND`** (`tests`=% de testes, `points`=soma de grupos),
  **`SCORE_GROUPS`** (grupos estruturados: JSON `[{"earned":N|null,"max":N},…]` na ordem do
  `tests/score`, só grupos de peso>0 — `earned`=peso (passou) | `0` (falhou) | `null` (não
  executado); vazio = sem grupos) e `CORRECT`/`TOTALTESTS`. O `FINALRESP`/contrato do stdout
  **não muda** (compat; em problema com grupos a forma é a do `score-summary.sh`, abaixo). O banner
  do `report.html` mostra o **`VERDICT_CANON`** + detalhe (pct de testes ou pontos/grupos).
- **O COMPARADOR DO PACOTE RODA NA JAULA DELE: `compare-cage.sh` (31/12/2026; pergunta do Ribas: "o checker roda na
  jaula?").** `scripts/compare.sh`, checker testlib e `output_validator` do Kattis são código do AUTOR. O `build-and-test.sh`
  chama `prepare` uma vez por julgamento (compila o checker pela `checker-bridge.sh --build`, monta os argumentos do bwrap em
  `$workdirbase/.compare-jail`) e `run` a cada teste. Lá dentro: a rootfs, o `~/rootfs-extras` do juiz (SEMPRE: o `prep.sh`
  que o pede é por linguagem, o compare é um só), o pacote em `/tmp/pkg` e os três arquivos, tudo somente leitura; sem rede, sem o ambiente do juiz, uid 65534; 60 s (`MOJ_COMPARE_TL`), 2 GB (`MOJ_COMPARE_MEMMB`), 512
  processos, log de 16 MB; 3 estouros de tempo = os testes que faltam são UE sem rodar. Só 4/5/6 valem, e voltam somados de
  100: um 4 do bwrap ou do systemd-run nunca vira AC. **Comparador NOSSO, reconhecido pelo CONTEÚDO** (`lang/compare.sh`,
  stub do interativo), roda direto (o diff padrão não paga os ~50 ms da jaula por teste), em `LC_ALL=C.UTF-8`.
  **Reprodutível** (pedido do Ribas): programas da ROOTFS e locale C.UTF-8 fixo. O `awk` do comparador é o **gawk** (bind sobre
  o `/usr/bin/mawk`), o do ALUNO segue o mawk: o mawk lê `nan`/`inf`/`0x10` como número e um `nan` impresso passava na tolerância. O
  `sysroot/Containerfile` traz gawk, bc e jq; rootfs sem eles (`RAIZ_TEM`) = programas do host, e o `check-deps.sh` avisa.
  **UM escopo do systemd por JULGAMENTO, um grupo (cgroup v2) por comparação** (01/01/2027): quem abre escopo é o
  `systemd --user`, um processo só e sem CPU fixa; um por teste esperava 0,3 s com os 27 slots ocupados e tirava quase uma CPU
  de quem julgava nela. O `prepare` abre o escopo (`_abre_escopo`, vivo enquanto o `MOJ_COMPARE_DONO` viver) e o `run` cria o
  grupo direto no kernel, com os mesmos tetos; onde não dá para mudar de cgroup, um escopo por comparação, como antes.
  Ferramenta nova para compare entra no Containerfile E no `RAIZ_TEM`. ⚠ Suíte que copia o `build-and-test.sh` para um diretório
  falso copia também a `compare-cage.sh`. Seguem no HOST, com código do autor: `conf`, `prep.sh`, `summary.sh` e o
  `validator.cpp`. Teste: `test-compare-cage.sh` (`make test-compare-cage`; com `CAGE_ROOT` novo, antigo e vazio).
- **Paralelismo dos testes (24/09/2026)** no `build-and-test.sh`: cada teste roda em **k CPUs**
  (`CPUNEEDED` do conf, 1..64, default 1) e até **P** ao mesmo tempo. O AGENTE manda pelo ambiente
  e o ambiente VENCE conf/nproc: `MOJ_TEST_CPUS=k`, `MOJ_PARALLEL=P`, `MOJ_CPU_GROUPS="c0,c1|c2,c3|…"`
  (P grupos; o worker g fica INTEIRO no grupo g, e a jaula recebe o mesmo `-C`. REGRA do Ribas, 01/01/2027: qualquer
  comparador, o do pacote ou o nosso, roda na CPU que rodou o programa daquele teste), `MOJ_RELEASE_FILE` (worker
  sem teste anota o grupo — liberação de cauda; antes do rerun serial de TLE todos os grupos ≥1 são
  liberados e o harness se re-pina no grupo 0). Sem env: `P = min(nproc/k, MAXPARALLELTESTS)`,
  `ALLOWPARALLELTEST=n` ⇒ 1, sem pin. **Pool**: P workers (subshells) sobre a fila de testes,
  reivindicação por `mkdir .claim/<i>` (atômico; NUNCA FIFO com vários `read` — o bash lê pipe
  byte a byte e as linhas se embaralham), `.stop` conferido por todo worker (STOPWHEN/RUNALL),
  `/proc/$BAT_PID` sumiu ⇒ worker sai. O `binfile.sh` EXPORTA `MOJ_TEST_CPUS` e
  `OMP_NUM_THREADS` (= k) p/ a jaula; o `run.sh` de MPI faz `mpirun -np "$MOJ_TEST_CPUS"`.
  `report.env`: `NPROCINFO=P`, `CPUNEEDEDINFO=k`, `CPUGROUPSINFO`. **Laço final (26/10/2026)**: a
  regra de parada é UMA função (`_stops <rc>`, com `_verdict_rc`), usada pelo pool e reaplicada EM ORDEM
  no laço final sobre os veredictos finais (depois do rerun de TLE): parada espúria (o TLE que a disparou
  passa no rerun) ⇒ os testes que o pool não rodou rodam ali, em série no grupo 0, sem rerun; com falha
  confirmada eles não rodam (e o `score-summary.sh` conta `SOMA[g,NT]`: grupo com teste que não rodou
  NÃO pontua). Antes: "Unknown ERROR" e, com grupos, "Accepted" FALSO; e o `((RESPERRO++)) && continue`
  não pulava com RESPERRO 0 (linha EXECTIME vazia). ⚠ o `score-summary.sh` roda sob `set -f`: glob só
  com `set +f` local. Teste: `test-final-loop.sh`. O `calibreitor.sh` exporta
  `MOJ_PARALLEL=1` (um teste por vez em k CPUs = a forma do julgamento; o `ALLOWPARALLELTEST=n`
  de antes era vencido pelo conf sourced depois — bug (f)) e tira o `MOJ_RELEASE_FILE` (a calibração
  nunca libera grupo: a disparada por um job de P grupos devolvia os slots dele no meio do julgamento,
  26/10/2026; teste em `test-calib-methods.sh`). `validate-problem.sh` reprova valor
  inválido das 4 chaves (`conf_parallel_sane`, por grep) e avisa soft quando nenhum juiz do
  registry tem k CPUs (num nó, com `SAMENUMA=y`). Templates `script-templates/paralelo-openmp`
  (compile `-fopenmp`) e `paralelo-mpi` (`mpirun --bind-to none --oversubscribe -np
  "$MOJ_TEST_CPUS"`, `set -o pipefail` — o `| grep -v UCX` legado mascarava o exit). Modo root
  do cage-run ignora `-C` (single-slot; ver SANDBOX.md). Guia: `docs/problema-paralelo.md`.
  Teste: `test-parallel.sh` (`make test-parallel`; cage-run FALSO + `nproc` falso). ⚠ Os
  templates ainda não foram provados na ROOTFS (dev sem podman): passo 3 do rollout, no juiz.
- `gen-report.sh` — gera o `report.html` por submissão. O gráfico de tempo pinta pelo VEREDICTO e pela
  tolerância: azul (≤ TL), amarelo (acima do TL e não-TLE = passou pela tolerância, `TL_DRIFT` do
  `report.env`), cor de TLE (estourou) — nunca o vermelho do WA (um AC na tolerância saía vermelho, relato do
  Daniel Saad 24/09/2026). Teste: `cdmoj/server/test/smoke-report-timing.sh`.
- **Saída do programa × saída esperada no `report.html` (17/12/2026; pedido do Daniel Saad: com checker o log só
  trazia a mensagem dele).** O `build-and-test.sh` grava `COMPARE_KIND` no `report.env` (`diff` = o `lang/compare.sh`
  ou cópia dele · `checker` = o stub da testlib ou `scripts/checker.cpp` · `interactive` = `scripts/arbitro*` ou o stub
  do interativo · `custom` = compare próprio). O `gen-report.sh` titula o painel do `-log.compare` por ele (Diff /
  Mensagem do corretor / Mensagem do árbitro / Saída da comparação; mensagem em `prefile`, nunca no `difffmt`, que
  pinta linha que começa com `- + < >`) e, em teste que FALHOU e rodou (existe `-team_output`), põe os blocos
  recolhidos "Saída do programa" (vazia = "(vazia)") e "Saída esperada" — esta SÓ com `-log.compare` (onde o diff
  padrão já a mostra; em TLE/RE o compare não roda; no MLE roda). Interativo fica de fora (o `team_output` é a linha do árbitro).
  Tetos próprios: `REPORT_OUT_MAX_BYTES` 16 KB, `REPORT_OUT_MAX_LINES` 100, `REPORT_OUT_MAX_TESTS` 20 testes. Sem
  `COMPARE_KIND` (report.env antigo) = o painel Diff de sempre, com as saídas. **O `.org` só leva UTF-8 válido**: `tr -d
  '\000'` + `iconv -c` (com sonda; sem iconv, só o tr) logo antes do pandoc — um byte inválido em QUALQUER bloco fazia
  o pandoc ler o arquivo inteiro como latin1 (todo acento do report virava "SaÃ­da"; bug antigo, via stderr). Mesmo
  portão do log de sempre (`SHOWLOG`), nada no servidor. Teste: `test-report-outputs.sh` (`make test-report-outputs`;
  checker e interativo pelos instaladores de verdade, bridge falsa, e o caminho sem pandoc).
- **Saída esperada AUSENTE = VAZIA** no `build-and-test.sh` (16/12/2026): o compare recebe um arquivo regular vazio
  (`$workdirbase/.expected-empty`, aviso no run-trace) — a MESMA equivalência do `tl-checksum.sh` (`-size +0c` em
  `tests/output`). Antes dava Judge Error (compare 43) e o juiz com o pacote sem o arquivo no cache não via o conserto
  (versão igual). Mexeu numa, mexa na outra. Teste: `test-missing-output.sh` (`make test-missing-output`).
- **Fonte SPIM só com ASCII** no `build-and-test.sh` (16/12/2026, decisão do Ribas): o spim 8.0 da rootfs (Ubuntu
  noble) TRAVA (TLE no teto) com dois ou mais bytes ≥0x80 seguidos — todo acento UTF-8, em comentário ou string — em
  QUALQUER locale (sondado no goiabada; `LC_ALL` não conserta; o escape octal dele não preserva o byte; um byte isolado
  não trava). A CÓPIA de trabalho troca cada byte ≥0x80 por `?` (aviso no run-trace) — no build-and-test, não no
  `lang/spim/`, p/ valer no pacote com `scripts/spim/` próprio. String acentuada vira WA em vez de TLE. Spim novo na
  rootfs foi a alternativa NÃO escolhida (não provada). Teste: `test-spim-ascii.sh` (`make test-spim-ascii`).
- **Tolerância (drift)** no `build-and-test.sh`: `TLMOD[<lang>.drift]` › `TLMOD[default.drift]` (toda
  linguagem sem a sua — pedido do Ribas) › 0, resolvida UMA vez em `TLDRIFT` (valor não-numérico = 0) e
  gravada de volta em `TLMOD[<lang>.drift]`; TLE só quando `tempo − TL > TLDRIFT`. O servidor espelha a regra
  por grep no juízo das soluções (`cdmoj lib/calib-expect.sh` `calx_drift`): mexeu numa, mexa na outra.
- **Raias na calibração (26/10/2026)**: com `MOJ_CPU_GROUPS` de G grupos, o `calibreitor.sh` roda as soluções do
  mesmo tipo em paralelo — `_run_phase`: L = min(G, soluções) subshells (`trap - EXIT`; pinadas com `taskset -pc` no
  grupo; reivindicam por `mkdir $TEMP.claim/<i>`) rodando `MOJ_CPU_GROUPS=<g> MOJ_PARALLEL=1 build-and-test`, com
  barreira entre as good e pass+slow+wrong. SÓ o pai lê `$TEMP.item.<i>.out` EM ORDEM (`_item_tv`: 1ª/última linha
  como o agente; `_exectimes` do run-trace) e calcula W/LANGOK/tabela/`sols`: log e arquivos idênticos ao serial.
  Saíram o coproc, o FIFO, o fd 7 e o `tail -f`; no lugar do log "ao vivo", cada raia imprime `  [raia N] <solução>`
  quando a pega (uma calibração morta no teto de wall-clock ainda diz qual rodava) e o pai põe o fim do stderr do
  build-and-test no log quando não há veredicto (`_item_err`). `MOJ_CALIB_LANES=0` = uma raia; o agente grepa o nome
  p/ saber se pode pedir raias. Teste: `test-calib-lanes.sh` (serial × 3 raias, pin, sobreposição, grupos vazios,
  sem veredicto, bordas).
- `calibreitor.sh` — calibra um problema num juiz: roda as soluções, define o **TL** pelos DOIS métodos
  (tabela `TL[]` MOJ + `TLKATTIS[]` Kattis — ver "MÉTODOS DE TL" nas Regras), grava o
  vetor ESTRUTURADO **`.calib-sols.json`** (por solução, `{file,lang,category,verdict,method,etl,tests:
  [{name,code,time,tl,code_alt,tl_alt}]}` — o `tests` no formato do de submissão, UM item por teste; o agente
  sobe como `sols` do calib-report) e reporta
  (`ensure_cached <id> [force] [full]`; `full` roda todas as soluções). **Concorrência
  (multi-slot)**: a tabela de trabalho é PRIVADA (`MOJ_TLFILE`, env que VENCE a seleção
  `tl.<host>`/`tl` no build-and-test); `tl.<host>`/`tl` finais são publicados ATÔMICOS
  (mktemp+mv) e `.calib-reports/` troca por rename no fim — outro slot julgando o mesmo
  problema nunca vê placeholder/tabela parcial. Nunca reintroduzir escrita direta no
  diretório compartilhado do pacote durante a calibração (raiz de veredicto errado).
- **Calibração INCREMENTAL (10/11/2026, opt-in)** no `calibreitor.sh`: com `MOJ_CALIB_MEMO_DIR` (o agente passa
  `<cache>/<id>/calib-memo`) toda solução rodada grava o retrato do workdir (`_memo_save`: verdictall/alt, report.env/
  html, `<teste>-log.{exectime,timelog,wallkill}`, as linhas EXECTIME/WALLTIME do trace); com `MOJ_CALIB_REUSE=1` a raia
  restaura o da MESMA chave (`_memo_restore`, workdir novo + `$TEMP.item.<i>.out`) e o pai segue igual. Revisão de 10/11:
  a chave leva a impressão do toolchain (`_memo_toolchain`), falha de ambiente não é salva, e os retratos moram em
  `<dir>/<contexto>/` (o contexto velho sai na largada). Chave
  (`_memo_key`): `tl-checksum.sh --context` (o estreito SEM `sols/`) + o código VERSIONADO do mojtools (`git ls-files`;
  sem git, `find`) + `MOJ_TEST_CPUS` + `CAGE_ROOT` + host + categoria + runall + nome e conteúdo da solução + (fora as
  good) a tabela de TL das good sem a linha da data + `MOJ_CALIB_ALT`. TTL `MOJ_CALIB_MEMO_TTL_DAYS` (14). O `sols`
  leva `reused_at`; o log diz "reaproveitado (medido em …)" e o resumo conta. Teste: `test-calib-memo.sh`
  (`make test-calib-memo`).
- `statement-langs.sh` (sourceável) — **FONTE ÚNICA dos idiomas do enunciado** (2026-09-15):
  `stmt_langs_all` (pt en es), `stmt_file <pkg> <lang>` (PT = enunciado.{md,org,tex}; outro =
  `docs/enunciado.<lang>.md`), `stmt_langs_of`, `stmt_note_file` (nota do idioma › PT),
  `stmt_label` (Exemplos/Examples/Ejemplos…), `stmt_title` (titles[lang] › display_title) e
  **`stmt_samples_html <pkg> <lang> [samples…]`** — o ÚNICO gerador do HTML dos exemplos (h3 +
  nota por idioma), usado pelo `gen-problem-json.sh` E pelo `problems/preview.sh` do cdmoj (a cópia
  do preview usava h4 e divergia). Quem procura arquivo de enunciado por idioma chama isto.
  **EXEMPLO = SÓ `tests/input/sample*`** (`stmt_sample_names`, fonte única do HTML E do campo
  `samples` do json — botão Exemplos, `/contest/samples`, `moj-comp samples`). Problema sem exemplo
  (função, interativo, linguagem própria…) declara **`SAMPLE=no` no `conf`** (`stmt_no_samples`, lido
  por grep — NUNCA source; aceita no|n|nao|não|false|0): nada vira exemplo, nem os `sample*` que
  existam. **Teste oculto nunca vira exemplo** — em 2026-09-23 saíram o fallback que mostrava os 2
  primeiros testes quando faltava `sample*` (em função, o formato interno do driver: relato do Daniel
  Saad) e o arquivo `samples` (lista; vazio = sem exemplos). O validador exige `sample*` OU `SAMPLE=no`
  (`examples_present`); `install-interactive.sh` grava `SAMPLE=no`. A mesma regra está no editor web
  (`sampleOff`) e na CLI (`sample_off`) — mexeu numa, mexa nas três.
- `render-statement.sh <enunf> [fmt=md] [exemplos.html] [titulo] [lang=pt]` — **renderizador único** do
  enunciado (pandoc standalone, `--mathml`, pela `safe_html_pandoc`). **= o "Pré-visualizar" do editor
  = o HTML servido.** Injeta `<h1 class="moj-title">` do título e remove `% Título` legado. Blocos
  ` ```{.graph} ` (fonte graphviz DOT) viram **SVG inline** via `dot` (lua-filter `graphviz.lua`;
  precisa do `graphviz` na imagem do servidor — degrada p/ código se faltar) — guia `docs/enunciado-grafos.md`.
  **Imagens no tamanho em que aparecem (06/12/2026; IX CFP UnB: PNG de 1280 px exibido com 202 px, enunciado de
  3,1 MB, 12 s para abrir no laboratório)**: depois do pandoc, `statement-images.py` (stdlib + `magick`/`convert`)
  reduz cada `<img src="data:image/png|jpeg…">` a min(natural, 2× a largura exibida — `width`/`style`/proporção do
  `height`; sem elas, a coluna de 800 px —, 1600 px), mesmo formato (PNG `-depth 8`: o resize do IM7 devolve 16 bits,
  maior), sem data/texto no PNG (determinístico), `-auto-orient` (foto de celular de pé), densidade (DPI) encolhida na
  mesma proporção (o caderno mede a figura por ela — por isso `+profile '*'` e não `-strip`, que no IM7 derruba o DPI),
  chave de dedupe = sha256 da imagem, > 50 MP intocada, troca só se ficar menor (só recomprimir: ≥10%); GIF/SVG/WebP intocados;
  FAIL-OPEN (sem python3/IM, erro, base64 ruim ⇒ o HTML do pandoc). Cache por imagem em `MOJ_STMT_IMG_CACHE`
  (o render-statement.sh usa `$TMPDIR/moj-stmt-img`). `MOJ_STMT_IMG=0` desliga. O `validate-problem.sh` avisa (soft)
  `enunciado-grande(<KB>KB)` (> `STMT_HEAVY_BYTES`, 500 KB, medido DEPOIS da redução) e `imagem-externa(<n>)` (o
  servidor baixa o link na geração). Teste: `test-statement-images.sh` (`make test-images`).
- **HTML DE AUTOR: `safe-html.sh` + `html-safe.lua` (28/12/2026).** Todo texto de autor que vira HTML no servidor passa pela
  `safe_html_pandoc <embed|link> <pasta> …`: `pandoc --sandbox` (inclusão não lê arquivo), NUNCA `--embed-resources` (é o pandoc quem abriria
  arquivo e rede, de qualquer atributo que ele conheça), e o `html-safe.lua` como ÚLTIMO filtro, uma lista do que é permitido (etiqueta,
  atributo, propriedade de estilo, esquema de link). O que não está na lista vira texto. Cada etiqueta crua é ESCRITA de novo, a original nunca
  passa. Figura: só arquivo regular listado pelo `find` dentro da pasta, em base64; a de link vem pelo `fetch-image.py` (IPv4 público, conexão no
  endereço conferido, redirecionamento conferido de novo, 8 MB, 10 s, conteúdo de imagem) ou vira link. Modos: `embed` (tudo o que o servidor
  converte depois), `link` (notícia: quem busca a figura é o navegador), `only` (só as imagens: o HTML pronto que vira ODT no cdmoj). **Página já
  pronta** (o HTML que o admin do contest envia ou importa): `safe_html_ready` = o formato `html` do `render-statement.sh`; vale o corpo, e a etiqueta
  fora da lista some em vez de virar texto. A página do próprio renderizador volta igual (contest exportado e importado), por isso o MathML está
  na lista. Precisa de
  uma etiqueta nova? É na lista, com caso no teste. Quem usa: `render-statement.sh`, `stmt_samples_html` e o `render_markdown_html` do cdmoj.
  **Pacote recebido**: `pkg-links.sh` recusa link simbólico para fora dele (upload do cdmoj e `kattis/import.sh`). Testes: `test-html-safe.sh`
  (`make test-html-safe`) e, no cdmoj, `smoke-safe-html.sh`.
- **QUEM ABRE ARQUIVO DE ALGUÉM RODA PRESO: `confine.py` + `confine.sh` (28/12/2026; ideia do Ribas de isolar quem cuida de problema).** Prefixo
  `"${CONFINE[@]}" --rw <pasta> --ro <arquivo> -- programa …`: Landlock (arquivos, portas TCP) + seccomp (soquetes, io_uring) + ambiente filtrado; só stdin, stdout e stderr atravessam. LibreOffice leva `--office` (soquete de nome fixo no `/tmp`).
  Script novo que chame pandoc, magick, soffice, gs, tar, unzip… passa por ele: o `test-confine.sh` tem o inventário e reprova a chamada direta.
  Vale também no juiz (`gen-report.sh`: o `.org` leva a saída do aluno). Sem Landlock: roda solto com aviso, menos com `MOJ_CONFINE=must`, que é o do
  servidor. O contexto do compilador e da solução continua sendo o `cage-run.sh` (bwrap). ⚠ `tmpfile()` da libc usa o `/tmp` fixo, que fica fechado: o paps
  0.8 saía com rc 0 e VAZIO. Confira a saída, nunca só o rc. Teste: `test-confine.sh` (`make test-confine`; também na imagem).
- `gen-problem-json.sh <pkg> [id]` — gera o índice servível do treino
  (`contests/treino/var/jsons/<id>.json`): título + autor (arquivo `author`, verbatim) + TL +
  tags + **coleções** (`.moj-meta.json` `collections` — um problema pode estar em várias; VAZIO = a coleção homônima da org, a MESMA regra do `gen-problem-owners.sh`, desde 25/09/2026) +
  HTML (via render-statement) + exemplos (de `tests/*`, ordem `sample*`) + explicações
  (`docs/sample-notes.json`).
  **Ignora `docs/solucao.md`** (editorial não vai ao aluno). **`script_langs`** (20/11/2026) = os `scripts/<lang>/` com
  `compile.sh` (py3/py2 → py), a regra do build-and-test p/ "Language not availale": o servidor recusa no envio a linguagem
  fora da plataforma que o pacote não traz (cdmoj `lang_runnable`). **Um render por idioma**: PT em
  `title`/`statement_html_b64` (compat), traduções em `statements{<lang>:{title,html_b64}}` +
  `statement_langs`; a nota de exemplo sem tradução cai na PT.
- `validate-problem.sh <pkg> [id]` — **portão de qualidade** (relatório em
  `run/validation/<id>.json`). `ok = (map(.ok)|all)` → todo check `add` é **HARD**. Exige
  `## Entrada` e `## Saída` (aceita Input/Output e Salida) — OU uma seção `## Interação` (Interaction/Interacción),
  que vale pelo PAR (05/11/2026, relato do Daniel Saad e do Roberto: o interativo escrevia "## Input / See the
  Interaction section" só p/ passar; é a convenção do Kattis). NÃO é o `SAMPLE=no` que dispensa (função também o usa,
  e lá Entrada = parâmetros). Mesmos ids (`secao_entrada`/`secao_saida`, detalhe "dispensada"); avisos soft
  `interativo-sem-secao-interacao` (há `scripts/arbitro.*`) e `secao-interacao-sem-arbitro`. Variantes acentuadas à
  mão no regex (`RX_INT`): a imagem roda em POSIX. Teste: `test-statement-sections.sh` (`make test-sections`). Cada
  tradução ganha `html_builds_<lang>`/`secao_*_<lang>` HARD e o aviso soft `nota-sem-traducao(<sample>,<lang>)`.
  Avisos *soft* em `render_warnings` (ex.: exemplo embutido no texto). O par de testes (`tests_paired`) aceita a
  entrada em DIRETÓRIO (`tests/input/<nome>/` + `tests/output/<nome>`, lido pelo `run.sh` do pacote — PDDL/SAS,
  08/12/2026): confere com `-e`, e o `gen-problem-json.sh` conta o diretório em `tests` (antes: "sem par: out:<nome>"
  e 0 testes). O juiz (`for INPUT in tests/input/*`) e o `tl-checksum.sh` (`find -type f`) sempre os viram. Teste:
  `make test-dir-tests`.
  Se passar, chama `gen-problem-json.sh`.
- **Transporte de `scripts/`**: o `moj push`/`clone` fazem round-trip COMPLETO da correção
  especial (conteúdo+`+x`+symlinks, campo `scripts_files` da API) — `moj upload <id> <dir>`
  (aceita diretório) segue como via do tar inteiro. Atalhos da CLI: `moj checker`,
  `moj interactive`, `moj test --run` (julga local via build-and-test; exige bwrap real).
- `interactive/` — **problemas INTERATIVOS normalizados**: driver comum entre linguagens
  (`run.sh` roda árbitro+jogador por FIFOs; `prep.sh` materializa o árbitro — C++ compilado
  com `-static` e cache FORA de `scripts/`; `compare.sh` genérico 13/6/4;
  `summary-score.sh` p/ ranking) + `install-interactive.sh <pkg> <arbitro> [--score]`.
  Protocolo: árbitro lê o teste de `argv[1]`; ÚLTIMA linha do stderr = resultado
  (`WRONG <motivo>` ⇒ WA; `WRONG EOF <motivo>` ⇒ RTE/WA). **Morte anormal do árbitro (2026-08-06)**: SIGPIPE = o JOGADOR
  fechou o pipe ⇒ RTE/WA (nunca UE — era a vala "sinal ⇒ UE" que virava chamado em prova);
  outro sinal/exit≠0 sem `WRONG` ⇒ UE, e linha de log de árbitro morto NUNCA vira resultado
  (compare trata não-`WRONG` como AC — py com `BrokenPipeError` dava AC FALSO). Árbitros levam
  a proteção por linguagem (trap PIPE / excepthook+`os._exit(0)` / `SIG_IGN`); regressão:
  `interactive/test-driver.sh` (/tmp fixo — dev/container; roda também os árbitros do guia e os modelos do editor, `script-templates/interativo*`). **`WRONG EOF <motivo>`** (01/01/2027) = a conversa acabou no
  meio: jogador morto ⇒ RTE, jogador que só saiu ⇒ WA (driver antigo lê como `WRONG`). ⚠ No juiz o SIGPIPE chega IGNORADO (agente = serviço do
  systemd): o ramo "morto por SIGPIPE" só vale em terminal/CI, e o sinal NÃO deve voltar ao padrão na jaula (README do
  interactive). **Árbitro com a testlib (31/12/2026, Daniel
  Saad)**: `arbitro.cpp` com `#include "testlib.h"` (o interactor do Polygon, sem mudança) ⇒ o `prep.sh` compila contra a
  vendorada em `arbitro.bin` e põe o `testlib-adapter.sh` em `arbitro`, que traduz argumentos e exit
  codes. Nada no pacote mudou; sem o include, a chave do `.arbitro-cache` é a
  de antes. ⚠ A 0.9.40 vendorada trava todo interactor que fala primeiro (`skipBom` no stdin, upstream #160/#161): o
  `prep.sh` conserta só a cópia do árbitro. A
  mesma edição marca o fim da entrada (`<report-file>.eof`): com ele e o jogador morto o veredicto é RTE, também num
  `quitf(_ok)`. Sem `tout`→checker e sem `ans`: `arbitro-lint.sh`, lido pelo instalador (recusa quem nunca reprova;
  `--tout-ok`) e pelo `validate-problem.sh` (soft `arbitro-tout-sem-reprovar`, `arbitro-le-ans`). Teste:
  `interactive/test-testlib.sh` (`make test-interactive-testlib`), sempre com entrada por FIFO: com a entrada já pronta no
  pipe o travamento não aparece.
  **Contexto do jogador (31/12/2026)**: o programa do aluno roda pelo `interactive/jogador.c`, em namespaces próprios dentro
  da jaula: `/tmp`, `/proc`, `/dev/shm` e processos só dele, o resto só leitura; os filhos que ele deixa terminam antes de o
  driver ler o resultado. Sem namespace na máquina: reserva com Landlock e AVISO no `run-trace.log` (`check-deps.sh`
  confere). O que é do driver (árbitro, `jogador`, `binfile.sh`) fica em `IA_DIR`, fora do diretório da compilação, e entra
  em `/tmp/moj` só nos testes (`MOJ_CAGE_ARBITRO` do `cage-run.sh`). ⚠ O `$workdir` é do ALUNO depois da compilação: nada de
  lá decide veredicto. O `run.sh` segue em cópia nos pacotes, mas o juiz roda o do mojtools quando o hash da cópia está em
  `interactive/run.sh.versoes` ⇒ **mudou o `run.sh`, acrescente o hash em cima e não tire nenhum já publicado** (`make check`
  cobra o atual). `run.sh` editado pelo autor roda como está, sem o contexto, com AVISO. Teste: `interactive/test-contexto.sh`
  (`make test-interactive-contexto`).
  Guia: `docs/problema-interativo.md`; técnico: `interactive/README.md`.
- `fn/` — **submissão de função normalizada**: `install-fn.sh <pkg> [--langs …]` instala os
  drivers-template de `script-templates/submissao-de-funcao/files/` (fonte única com o editor
  web) em `scripts/<lang>/compile.sh` (cópia real +x — roda NA JAULA). Os 5 drivers (c/cpp/
  py/java/rs) trazem a **SENTINELA anti-IO** (última linha de todo teste = 424242; função que
  consome a entrada ⇒ SENTINELA-VIOLADA ⇒ WA determinístico). Guia:
  `docs/submissao-de-funcao.md`; atalho da CLI: `moj fn`. **`FUNCTION_LANGS=c,py` no conf**
  (30/09/2026) DECLARA as linguagens de função: o `install-fn.sh` a grava (união, ids canônicos, no
  COMEÇO do conf, sem `sed -i` — roda no Mac do autor), o `gen-problem-json.sh` a serve como
  `function_langs` e o editor do aluno (treino e o módulo `esqueletos` do contest) abre VAZIO nelas.
  O json servível leva também `stop_when:{wa,tle,re}` (os STOPWHEN_* do conf, última linha vale) e `tests` (nº de
  arquivos em tests/input) — o checklist da prova (cdmoj preflight `stop_first`) avisa o problema ICPC que segue
  julgando depois do 1º erro sem abrir o pacote (TCP 2026: G com 214 testes, 4 min por TLE).
  Ter `scripts/<lang>/compile.sh` NÃO é o sinal (o slot COMPILE também é ban e OpenMP/MPI): a
  heurística `fn/driver-langs.sh` (main num heredoc; 156/45 no acervo, sem ambíguo) só serve ao aviso
  do `validate-problem.sh` (`conf_function_sane` reprova linguagem sem driver) e à migração do cdmoj.
  O `tl-checksum.sh` ignora a linha, como o `SAMPLE`. ⚠ `lang-canon.sh` sourced sob `set -e`: a última
  linha é `if`, não `&&` (o `[[ ]]` falso virava o rc do `source`).
- **Validador de ENTRADA** (`scripts/validator.cpp`, 2026-09-24): `testlib/validator-run.sh <pkg>` roda o
  validador (testlib `registerValidation`) sobre cada `tests/input/*` e imprime UMA linha JSON
  `category:"validator"` (`verdict` none|ok|invalid|error, `tests[{name,code:OK|INVALID|FAIL,msg}]`); a
  calibração COMPLETA a anexa ao `.calib-sols.json` (o agente sobe o `sols` inteiro — o repo `judge` não
  mudou) e o servidor a separa (`cdmoj lib/calib-expect.sh`). Freios: 5 s por entrada, 60 s de orçamento
  total — validador em laço não pode comer o teto da calibração. Compila como a `checker-bridge.sh` (CÓPIA
  de propósito: a bridge roda em ~200 pacotes e não tem teste da rota bwrap — unificar pede esse teste
  antes; mexeu numa, confira a outra). `install-validator.sh` (= `moj validator`) roda o MESMO script na
  máquina do autor (portável: sem flock/timeout/sha256sum no Mac). `tl-checksum.sh` deixa o
  `scripts/validator.cpp` FORA do estreito e DENTRO do `--all-sols`. Guia: `docs/validador-testlib.md`.
- `testlib/` — **checkers testlib normalizados**: `testlib.h` vendorada + `checker-bridge.sh`
  (compila `scripts/checker.cpp` no juiz sob demanda, cache FORA de `scripts/` p/ não poluir o
  tl-checksum) + `compare-stub.sh` + `install-checker.sh <pkg> <checker.cpp>`.
  Checker é testlib PADRÃO (sem `-DBOCA_SUPPORT`); mapa: `_ok`⇒AC, `_wa`/`_pe`/eof⇒WA (o `_pe`
  da testlib é "formato inválido" = errado, NÃO é o AC,PE do MOJ), `_fail`/`quitp`⇒UE. **Nunca
  commitar binário de checker** (padrão antigo deprecado; o validate avisa). Guia de autoria:
  `docs/checker-testlib.md`; técnico: `testlib/README.md`.
- **DRIVER CANÔNICO NO PACOTE = STUB, NUNCA CÓPIA** (regra, e ela é cara de aprender): o que
  roda **fora da jaula do aluno** — `scripts/compare.sh` (checker/interativo; na jaula do comparador, que enxerga as
  pontes em `/tmp/mojtools`), `scripts/<lang>/prep.sh`, `scripts/summary.sh` — vai p/ o pacote como um **stub de ~10 linhas** que chama o canônico do
  mojtools (`testlib/compare-stub.sh`, `interactive/{prep,compare,summary}-stub.sh`; o
  `build-and-test.sh` **exporta `MOJTOOLS_DIR`**). Só o que **entra na JAULA**
  (`scripts/<lang>/{run,compile}.sh`) é **cópia real** — lá dentro o mojtools não existe.
  Motivo: cada pacote carregava a sua cópia da bridge, e um bug de `bwrap` nela (bind do pacote
  no caminho absoluto do host dentro da rootfs READ-ONLY ⇒ `Can't mkdir parents` ⇒ checker não
  compila ⇒ **UE em todo teste**) nasceu replicado em **198 pacotes** — o conserto no mojtools
  não alcançava nenhum. O `+x` dos stubs é load-bearing (o `make check` confere no índice do
  git): o handler de `script-templates` do cdmoj copia p/ o pacote o bit **do alvo** do symlink.
- `tl-checksum.sh` — **DOIS carimbos, um programa**. Sem flag = o ESTREITO (`tl_checksum`, o que
  invalida o TL): `conf` (menos as linhas `SAMPLE`, `FUNCTION_LANGS` e `TLMETHOD` — fora dos DOIS carimbos,
  porque não mudam TL medido nenhum; o `TLCLOCK`/`WALLTL` ficam DENTRO: mudam o que se mede; filtradas por `sed`, só quando existem, p/ conf sem elas e sem `\n` final
  dar o hash de sempre) + `tests/{input,output,score}` + `sols/good` + `scripts` (tudo que muda TL
  OU veredicto — `tests/score`/`output` entraram em 2026-07-19: fora do hash, um score corrigido
  nunca chegava ao juiz; mudou a cobertura? RE-STAMPE os checksums de `run/tl/*.json` em vez de
  recalibrar tudo). Com **`--all-sols`** = a VERSÃO do pacote (`pkg_version`), que soma
  `sols/{pass,slow,wrong,upcoming}` e é a **chave do cache do juiz** (`/judge/package-meta`).
  ⚠ Os dois papéis não cabem num carimbo só: alargar o estreito faria o TL sumir da prova a cada
  solução salva, e mantê-lo estreito fazia o "Calibrar" rodar o `sols/` do cache velho — julgando
  solução apagada e ignorando a nova (2026-09-20). Detalhes: `cdmoj/docs/PACOTE.md` §10.
  Também é **carimbado no
  índice de donos** por `gen-problem-owners.sh` (campo `tl_checksum`, SÓ p/ problemas já calibrados
  — têm `run/tl/<id>.json`) p/ a gestão comparar com o checksum calibrado e marcar "precisa
  recalibrar" sem re-hashear pacote a cada request. O `gen-problem-owners.sh` também carimba
  **`public_at`** (epoch da 1ª publicação; do `.moj-meta.json` ou do seed
  `contests/treino/var/public-at-seed.json`) p/ o mapa de calor de entrada de públicos, e
  **`good_langs`** (extensões de `sols/good/*` = linguagens) p/ a gestão marcar "revisar" quando uma
  linguagem good não tem TL calibrado (solução good que não rodou/passou em juiz nenhum), e o
  **`tl_override`**/**`tl_mods`** do conf (TLOVERRIDE e TLMOD sum/mult, por sed) p/ o Painel exibir o TL
  efetivo sem abrir pacote. O `gen-problem-json.sh` aplica os dois no `time_limits` servido com a `tl_eff`,
  cópia LITERAL da `_TL_EFF_DEF` do cdmoj (`smoke-tl-mods.sh` de lá confere).
  **Storage MOJ-nativo (repo git local por problema):** cada problema é um repo git LOCAL em
  `MOJ_PROBLEMS_DIR/<org>/<prob>`; o servidor commita direto (`problem_commit` em `cdmoj/lib/problems.sh`,
  flock por-problema). `gen-problem-owners.sh` assina o cache de `tl_checksum` com **HEAD por
  problema + statsig** (cksum da metadata path/modo/tamanho/mtime dos caminhos do hash) — só o
  HEAD não pega mudança FORA do git (ex.: `normalize-pkg-modes --apply`) e o cache servia
  checksum velho p/ sempre ⇒ "precisa recalibrar" fantasma no painel.
  (O antigo mirror/LFS/serviço externo foi removido no cut-over — ver `cdmoj`.)
  `score-summary.sh` — pontuação por grupos (o valor do problema é a **soma dos pesos**; pode
  passar de 100). Os grupos decidem só a NOTA; o **veredicto é o do pior teste**, como sem grupos
  (`VERDICTCANON[$SMALLRESP]`, do escopo do `build-and-test.sh`): `FINALRESP` =
  `<veredicto canônico>,<n>p. Pontos | … quantitativos …` e `VERDICT_CANON` mudam JUNTOS — o que o
  aluno vê é o PREFIXO do `FINALRESP` (o history o guarda e o `canon()` do cdmoj corta na 1ª vírgula).
  Até 24/09/2026 era SEMPRE `Wrong,<n>p` + "Wrong Answer" (TLE/RE/MLE chegavam ao aluno como WA —
  relato do Ribas). Regras: rótulo canônico (sem vírgula, sem dígito+`p` — o 1º `NNp` é a nota);
  NUNCA prefixo `Accepted` com grupo falho; pacote quebrado (teste sem grupo; grupo de peso>0 sem teste
  com tudo AC) = `Judge Error,0p. …` (e `SMALLRESP=UE`, só p/ a cor do banner); grupo de peso 0 sem
  teste = vácuo. Emite também o **`SCORE_GROUPS`** estruturado (acima). Teste: `test-score-summary.sh`
  (`make test-score`; cage-run FALSO: `xwa/xtle/xrte/xnz/xmle` no nome do teste). O `gen-report.sh`
  ganhou MLE nas barras/legenda (testes MLE sumiam do gráfico).

## Regras

- **O `conf` e o `tl` do PACOTE nunca são `source`ados em script que roda NO SERVIDOR** (incidente de
  26/10/2026): `kattis/` (o `sidecar.sh` roda a cada create/edit/upload de problema), `gen-problem-json.sh`,
  `gen-problem-owners.sh`, `validate-problem.sh` e o resto do que a API chama. O conf é texto do AUTOR, e um
  `source` executa `X=$(…)` com o usuário da API — o `kt_collect` fazia isso e o fallback do
  `gen-problem-json.sh` fazia com o `tl`. Leia por regex (`kt_conf_json` em `kattis/lib.sh`, ou o `sed` no
  molde do `TLOVERRIDE`). No JUIZ o `source` segue (calibreitor/build-and-test: lá o autor já roda código no
  host por desenho — `prep.sh`, `summary.sh`; o `compare.sh` vai na jaula). Teste: `test-no-source.sh` (`make test-no-source`), com conf e
  tl envenenados e um inventário por grep.
- **Nenhum caminho de máquina no código (28/12/2026).** `gen-problem-json.sh`, `gen-problem-owners.sh` e `validate-problem.sh`
  acham `contests/`, `run/` e `moj-problems/` por `MOJ_WORKROOT` = o diretório que contém o mojtools (env vence; mesmo nome do
  `cdmoj/server/api/v1/lib/workroot.sh`). Teste: `test-workroot.sh` (`make test-workroot`).
- **Um renderizador só.** Mexeu no enunciado? é em `render-statement.sh` — o preview, o servido
  e a validação acompanham juntos. Não criar um pandoc paralelo.
- Exemplos do enunciado vêm **sempre** de `tests/input|output/sample*` (na ordem), nunca do texto.
- **MÉTODOS DE TL (26/10/2026, `tl-methods.sh`; pedido do Ribas: o do Kattis first class ao lado do MOJ).** A
  tabela `tl.<host>` leva SEMPRE as duas metades: `TL[lang]` (MOJ, intocado: `calibrafactor × W + 0,02`) e
  `TLKATTIS[lang]` (Kattis spec 2025-09 POR LINGUAGEM: o menor múltiplo de `KATTIS_TIME_RESOLUTION` ≥
  `KATTIS_AC_TO_TIME_LIMIT × W`), com o MESMO `W` = pior tempo de teste AC das good; default = o menor nas duas.
  O `declare -A TLKATTIS` vai DENTRO do arquivo (o agente faz `source` dele sob `set -u` declarando só TL/TLMOD
  — sem isso a reportagem do TL morre). Quem escolhe a metade é o `build-and-test.sh`: `MOJ_TL_METHOD` (o JOB —
  o servidor lê o conf ATUAL ao entregar) › `TLMETHOD` do conf › `moj`; sem `TLKATTIS` na tabela cai no MOJ e
  diz (`TL_METHOD_WANTED` no report.env). `TLMOD` sum/mult, drift e `TLOVERRIDE` valem por cima dos dois. Na
  fase pass/slow/wrong (`MOJ_CALIBRATING` + `MOJ_CALIB_ALT`) o b-a-t julga também pelo OUTRO método:
  `_verdict_for <TL>` é a cadeia de decisão (TLE → RE → RE_NZEC → compare → MLE) e roda duas vezes com o
  compare MEMOIZADO (sem subshell; o tardio grava em `-log.compare-alt`, fora do report); o veredicto
  alternativo vai p/ `log.verdictalt` (arquivo próprio: o `log.verdictall` é sourced com só `declare -A
  VERDICT`), e o teste roda até `max(TL do outro + drift, b × TL Kattis) + 0,5` (teto 30 s) — o veredicto
  ativo não muda. O servidor classifica por método (`code` × `code_alt`, `cdmoj lib/calib-expect.sh`). Testes:
  `test-calib-methods.sh` (`make test-calib`) e `kattis/test-kattis.sh` (`make test-kattis`). Formato:
  `cdmoj/docs/PACOTE.md` "Métodos de TL". ⚠ A FAIXA dos parâmetros (`_tlm_in`) é awk, nunca `bc`: o `validate-problem.sh` a usa NO SERVIDOR, cuja
  imagem não tem `bc` — com ele todo `KATTIS_*` explícito reprovava o pacote (27/10/2026, fotos-do-drone). É a regra
  do `_num_in` da CLI; `test-tl-methods.sh` roda sem `bc` no PATH e compara as duas. As CONTAS seguem em `bc` (juiz).
- **RELÓGIO DO TL (05/11/2026; pedido do Roberto/Ribas: TL de CPU p/ problema ICPC, parede maior como teto).**
  `TLCLOCK=wall|cpu` no conf (padrão `wall`: NADA muda — enquanto o git HEAD não tem o TLCLOCK, o `test-tl-clock.sh` compara o
  run-trace com o do build-and-test de lá; depois do commit, a comparação é pulada) e `WALLTL=<s>` (mínimo do teto de parede). No `cpu` o `build-and-test.sh`:
  tempo cobrado (`_judged_time`) = o `usage_usec` do `cpu.stat` do CGROUP do escopo do systemd (`MOJ_CAGE_CPUSTAT` →
  um `bash -c` DENTRO do escopo e FORA do bwrap grava `<teste>-log.cpustat` no fim: exato, órfão incluso); sem escopo
  (root, sem user manager) = `user+sys` do timelog de DENTRO (sem o filho órfão, que o init do bwrap colhe), e o
  `report.env` diz `TL_CPU_SOURCE=cgroup|timelog`. ⚠ O timelog de FORA (`-B`) é CEGO: numa jaula real marca user
  0.00 até p/ um laço infinito (bancada na .9, 05/11/2026) — nunca use p/ CPU. CPUCAP = o ETL de sempre, imposto por
  `ulimit -t` (`MOJ_CAGE_CPUSEC` → subshell do exec do `cage-run.sh`, no molde do `-f`; NUNCA no harness — RLIMIT_CPU
  somaria o CPU do julgamento inteiro — nem na compilação); `WALLCAP = max(3×TL efetivo, ⌈CPUCAP⌉+1, WALLTL)` é o
  `-T` (1 s acima do teto de CPU: quem só queima CPU morre pelo SIGXCPU, nunca rotulado como morto pela parede); TLE = CPU − TL > drift OU morte pela parede
  (`_WALLKILL`: `real` de dentro ≥ WALLCAP−0,05, ou timelog de dentro vazio e o de fora ≥ WALLCAP — o timeout não
  tem `-k`); rc 124 sozinho NÃO decide. O tempo cobrado vai p/ `<teste>-log.exectime` — o calibreitor
  (`.calib-sols.json`), o `gen-report.sh` e o agente do juiz (`agent_tests_json`) o preferem ao `^real` — e a parede
  numa linha `WALLTIME` própria (a EXECTIME NÃO ganha campo: o `read … sr` do calibreitor pega o resto da linha). A
  morte pela parede deixa `<teste>-log.wallkill`, e o calibreitor põe `wall: true` no teste do `.calib-sols.json` (a
  simulação do TL no servidor não pode tratar como "não estourou" o TLE de quem dormiu com CPU abaixo do TL).
  `report.env`: `TL_CLOCK=cpu`, `WALLCAP` e `ETL=⌈CPUCAP⌉` (o `etl` que o servidor compara com b×TL). As DUAS chaves
  ficam DENTRO do tl-checksum (o contrário do TLMETHOD: o W medido muda de natureza ⇒ trocar recalibra; o juiz lê o
  conf do próprio cache). `conf_tlclock_sane` reprova valor inválido e `cpu` com `CPUNEEDED>1`. Servido como
  `tl_clock`/`wall_tl` (gen-problem-json) e `tl_clock` no índice de donos; o sidecar `kattis/` o leva na ida e volta
  (o import de pacote Kattis nativo NÃO liga o cpu). Testes: `test-tl-clock.sh`, `test-calib-methods.sh`
  (calibração no cpu, checksum, validate) e `kattis/test-kattis.sh`. Formato: `cdmoj/docs/PACOTE.md` "Relógio do TL".
- **TL ÚNICO (05/11/2026; pedido do Roberto p/ a LATAM).** `TLUNIFIED=y` no conf = o mesmo TL em toda linguagem, como
  se todas as good fossem de uma linguagem só (o modelo da spec do Kattis). Não se mede nada novo: as duas fórmulas
  crescem com o W, então o TL único = o MÁX da tabela do método (`tl_unify_table`, `tl-methods.sh`, awk sem bc), aplicado
  no `build-and-test.sh` logo depois da metade do método e dos shims do py, ANTES do default/TLMOD/TLOVERRIDE (que seguem
  por cima; aviso soft `tl-unico-com-ajuste-por-linguagem`); na calibração também na tabela do outro método. A tabela
  gravada segue por linguagem. A linha entra no tl-checksum (ligar recalibra: as pass/slow/wrong precisam ser julgadas
  pelo único); nada no job. O servidor faz a MESMA conta no `tl_eff` (`tl_unify`, o `unified` vem no `tl_mods`; a cópia
  literal está no `gen-problem-json.sh`, que serve `tl_unified`). O import Kattis NATIVO liga `TLUNIFIED=y` (decisão do
  Ribas); a ida e volta preserva. `conf_tlunified_sane` (y|n). Testes: `test-calib-methods.sh`, `test-tl-methods.sh`,
  `kattis/test-kattis.sh`.
- **REGRA DO VEREDICTO (09/11/2026; opção do CONTEST, decisão do Ribas pós-LATAM).** `MOJ_VERDICT_RULE` (o job traz
  `verdict_rule`, o agente repassa): `worst` (padrão; treino, contests antigos, calibração) = o teste mais grave;
  `first` = o do 1º teste que falhou na ordem canônica — `tests/input/sample*` primeiro, depois o resto, cada parte em
  `LC_ALL=C sort -V` (natural: t2 antes de t10). Só no `first` o `TESTS` (pool E laço final) é reordenado: no `worst` a
  ordem do glob decide onde o STOPWHEN para e o `Xp` — mudar isso mexeria em prova antiga. `report.env`:
  `VERDICT_RULE`, `FIRST_FAIL`; o report o mostra no banner. Com grupos e SEM `STOPWHEN_*` a nota não muda (o
  `score-summary.sh` lê o `SMALLRESP`); com STOPWHEN a parada cai em outro teste e a nota pode mudar (o contest novo
  só nasce `first` no icpc — cdmoj `cc_settings_conf_lines`). Teste: `test-final-loop.sh`.
- **RERUN SÓ DO TLE PERTO DO TL (10/11/2026; interferência de memória medida até ~1,6×).** No laço final, o TLE com
  tempo cobrado ≤ max(`TLERERUN_BAND` × (TL + drift), TL + drift + 1 s) e abaixo do teto ETL roda de novo em série (`_tle_near`;
o piso de 1 s é da revisão de 10/11: com TL de 0,0335 s o múltiplo sozinho não salvava um soluço de 80 ms; padrão 2,0, conf ou env
  `MOJ_TLE_RERUN_BAND`, inválido = 2,0) e o rerun vale; o longe (e a morte pela parede) não repete. O 1º rerun que
  confirma desliga os seguintes (`TLERERUN=n`), como antes. `conf_tlererun_sane` (HARD, awk). Testes:
  `test-final-loop.sh` (xslow/xflk/xtle), `test-calib-methods.sh`.
- **`TLOVERRIDE[<lang>|default]` no conf** (ver `cdmoj/docs/PACOTE.md`): o autor manda no TL —
  o `build-and-test.sh` o aplica DEPOIS dos `TLMOD` (override é FINAL), exceto sob
  `MOJ_CALIBRATING=1` (a calibração mede de verdade; o calibreitor exporta). O servidor lê o
  conf por GREP (nunca source) e exibe o efetivo em todo lugar.
- **Limites de memória/stack**: `MEMLIMITMB` (conf) decide o MLE por RSS e a **JVM dimensiona
  `-Xmx = MEMLIMITMB`** (java/kt/interativo leem `MOJ_MEMLIMITMB`/`MOJ_STACKKB` do `binfile.sh`,
  o canal p/ dentro da jaula); cgroup duro = `max(600, MEMLIMITMB+64)` (root e sem root). Stack:
  **default 128MB p/ todas as linguagens** (`ULIMITS[-s]=131072`, herdado através do bwrap);
  override por conf `STACKLIMITMB=<MB>` (vence) ou `ULIMITS[-s]=<KB>`; a JVM espelha em `-Xss`.
  **Morte pelo teto do cgroup = MLE (09/11/2026)**: o escopo roda com `OOMPolicy=continue` (com `stop` o systemd
  matava o `time` e o wrapper junto e saía RE); o wrapper grava o `memory.events` (`MOJ_CAGE_MEMEVENTS` →
  `<teste>-log.memevents`) e o `_verdict_for` dá MLE a todo teste com `oom_kill` > 0 (até AC/WA: filho morto, principal
  terminou) e, sem o arquivo, ao teste morto com RSS acima do MEMLIMITMB; TLE vence; o MLE para com `STOPWHEN_RE`. Teste: `test-mle-oom.sh`.
- `lang/<lang>/run.sh`: mesmo contrato p/ toda linguagem aceita. O tempo-limite de **compilação**
  é 30s por default; linguagem de compilador lento sobe via arquivo **`lang/<lang>/compile-tl`**
  (segundos; o problema pode sobrescrever com `scripts/<lang>/compile-tl`) — ex.: `kt` (Kotlin,
  JVM fria do kotlinc) usa 120. Kotlin no rootfs: camada própria no `sysroot/Containerfile`
  (zip da JetBrains em `/opt/kotlin`, `ARG KOTLIN_VER`); em modo host o `lang/kt/prep.sh` binda
  `/opt/kotlin` na jaula.
- **Python é UMA linguagem: `py`** (interpretador **pypy3**, fallback `python3` no modo host).
  O `lang/py/compile.sh` faz **check de sintaxe** (`py_compile`) — erro de sintaxe vira
  **Compilation Error**. `py2` foi extinto; `.py2`/`.py3` são extensões LEGADAS: `build-and-test.sh`
  e `calibreitor.sh` normalizam `py2|py3 → py` (lang-dir, chave de TL, _VERCMD), o
  **`PROBLEMLANGUAGEDIR` cai p/ `scripts/py3` (ou `py2`)** quando o pacote legado não tem
  `scripts/py` (sem isso a correção especial py do APC era ignorada — solução pelada ⇒ WA
  vazio), e o `build-and-test.sh` tem shim `TL[py]=TL[py3]` p/ caches `tl.<host>` calibrados
  antes da unificação.
- **Extensão → linguagem tem FONTE ÚNICA: `lang-canon.sh`** (`lang_canon`; gêmea de
  `cdmoj/lib/langs.sh lang_canon_ext`). C++ = `cpp|cc|cxx|c++` (+`hpp`), C = `c` (+`h`), Python =
  `py` (+`py2|py3`). `build-and-test.sh`, `calibreitor.sh` (chave de TL E o argumento passado —
  antes ia `${AC##*.}` cru), `validate-problem.sh` e `gen-problem-owners.sh` chamam a função; NÃO
  reescreva o `case` inline. O `build-and-test.sh` copia a fonte p/ a jaula com a extensão
  CANÔNICA quando a do aluno é alias (`sol.cc`/`sol.CPP` → `sol.cpp`): o `lang/cpp/compile.sh` e os
  ~55 `scripts/cpp/compile.sh` de pacotes globam `*.cpp` — renomear a cópia faz todos funcionarem
  sem tocar em nenhum (pedido do Ribas, 2026-09-14; antes `sol.cc` morria em "Language 'cc' not
  availale"). Fixtures `lang-test/OlaMundo/OlaMundo.{cc,cxx,c++}` entram no `make alltests`/`hostile`.
- **O NOME DO ARQUIVO CHEGA CRU AQUI — cite sempre.** O agente do juiz materializa a fonte com o
  nome que o aluno mandou, o `build-and-test.sh` a copia p/ dentro da jaula e o
  `lang/*/compile.sh` monta um Makefile cujo recipe o make entrega ao **`/bin/sh`**. Um
  `l(1).cpp` — a marca que o navegador gruda em download repetido — virava
  `g++ … l(1).cpp -o l` e dava **Compilation Error** com o código que passava como `l.cpp`
  (relato de time, 2026-08-24). São três famílias, e as três já foram copiadas de linguagem em
  linguagem: **recipe do make** (`'$^'`/`'$@'`, `@echo "BIN=$@"`), **`$BIN` dos `run.sh`** (o BIN
  sai do nome do arquivo) e o **`binfile.sh`**, que é `source`ado DENTRO da jaula — `BIN=l(1)`
  cru é erro de sintaxe do bash e mata a submissão no RUN, não na compilação. Portão:
  **`check-quoting.sh`**, no `make check`. Bateria de juiz: `lang-test/` alvo **`hostile`**
  (java fica de fora POR DEFINIÇÃO — `javac` exige que o arquivo case a classe pública).
  ⚠ Espaço não tem conserto dentro do make (whitespace É o separador de lista): quem o remove é
  o servidor, no `/submit` (`safe_src_filename`) — aqui é defesa em profundidade.
- `bash -n` antes de commitar.
- Rodapé de commit: **só** `Co-Authored-By:`, **nunca** uma linha `Claude-Session:` (ruído no histórico).
- **Doc junto com o código** (doc atrasada = bug): mudou render/validação/cálculo de TL, ou o que um
  script faz/como se chama? atualize o **`README.md` daqui** (roteiro + referência de comandos) e, se
  for contrato de rota, `cdmoj/docs/API.md` (+ `cdmoj/web/api/openapi.json`) no mesmo commit.
  **O FORMATO DO PACOTE tem fonte única: `cdmoj/docs/PACOTE.md`** (arquivos, `.moj-meta.json`,
  `.moj-id`, orgs, coleções). Mexeu no formato? é lá que se atualiza; aqui e no `moj-cli` só se
  aponta p/ ele, nunca se redescreve (a divergência de cópias já gerou o bug do título vazio).
  Lembre: o **título** vem do campo `display_title` (o `% Título` do enunciado é legado — o
  `render-statement.sh` o remove e injeta o `<h1>` a partir do campo).

- **Exemplos como dado (2026-09-16)**: `stmt_sample_names <pkg>` é a SELEÇÃO ÚNICA dos exemplos (arquivo
  `samples` › `tests/input/sample*` › primeiros `SAMPLE_LIMIT`); `stmt_samples_html` (HTML, agora com
  `data-sample`/`data-kind` nos `<pre>`) e `stmt_samples_json` (`[{name,input,output}]`, campo `samples`
  do json servível gerado pelo `gen-problem-json.sh`) usam a mesma. Por construção o dado exposto pela
  API (`/treino/problem`, `/contest/samples`) é o que o enunciado já mostra — nunca varra `tests/input`
  inteiro em nenhum dos dois.

- **Tetos de tamanho (2026-09-16)**: `gen-report.sh` `REPORT_MAX_BYTES` (64 KB por bloco — antes o corte
  era só por linhas e havia report de 17 MB; as saídas do programa/esperada têm os `REPORT_OUT_MAX_*`, acima); `statement-langs.sh` `STMT_SAMPLE_MAX_BYTES` (256 KB no HTML,
  aviso `stmt_label truncated` DEPOIS do `</pre>` — o botão Copiar da web casa `h3+pre`) e
  `STMT_SAMPLE_JSON_MAX_BYTES` (4 MB; acima = `too_big` sem bytes). `gen-problem-json.sh` publica por
  HARDLINK (`ln -f`) do json privado. Teste: `cdmoj/server/test/smoke-report-caps.sh`.

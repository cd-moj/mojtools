# mojtools/Makefile — sandbox: constrói/publica o rootfs da jaula (moj-sysroot) e checa deps.
# O rootfs (sysroot/Containerfile) traz os compiladores das linguagens aceitas. O judge o
# consome por `--sysroot pull` (imagem OCI) ou `--sysroot tar` (tarball, p/ o C3SL sem podman).
#
#   make sysroot                 # build + EXPORTA p/ um diretório (uso local direto)
#   make sysroot-image           # só constrói a imagem OCI (tag moj-sysroot)
#   make sysroot-tar             # imagem -> tarball zstd (artefato p/ máquinas sem podman)
#   make sysroot-push            # publica em ghcr.io/cd-moj/moj-sysroot:<TAG>

SHELL      := /bin/bash
TAG        ?= $(shell date +%Y-%m-%d)
IMAGE      ?= moj-sysroot
REGISTRY   ?= ghcr.io/cd-moj/moj-sysroot
BASE       ?= ubuntu:24.04
OUT        ?= $(HOME)/moj-sysroot
TARFILE    ?= moj-sysroot-$(TAG).tar.zst
# .deb proprietário do Dyalog APL (opcional): make sysroot-image APL=/caminho/dyalog.deb
APL        ?=

.PHONY: help check test-validator test-sections test-dir-tests test-cage-extras test-cage-core test-cage-scope test-compare-cage test-workroot test-html-safe test-confine test-images test-parallel test-score test-final-loop test-missing-output test-binfile test-spim-ascii test-report-outputs test-mle test-fn test-interactive-testlib test-interactive-compare test-interactive-contexto test-no-source test-calib test-calib-lanes test-calib-memo test-tl-methods test-tl-clock test-kattis deps sysroot sysroot-image sysroot-tar sysroot-push

help:
	@sed -n '1,12p' Makefile

## check — bash -n em todos os .sh do repo + bit de execução dos scripts de linguagem/drivers
##         + aspas no caminho do NOME DO ARQUIVO DO ALUNO (check-quoting.sh)
# O +x de lang/*/{compile,run,compare}.sh é LOAD-BEARING: o cage-run.sh monta cada um como
# /tmp/script (bind READ-ONLY) e o executa DIRETO (`timeout $$TLE /tmp/script`, sem `bash`) — sem o
# bit é "Permission denied", e nem dá p/ consertar de dentro da jaula. Checamos o modo NO ÍNDICE DO
# GIT (é ele que um `clone` materializa; um `chmod` local não viaja). O `kt` nasceu 644 e Kotlin
# (linguagem oficial do ICPC) não rodava em juiz nenhum provisionado do repositório.
# Vale IGUAL p/ os drivers canônicos de testlib/ e interactive/: o juiz EXECUTA o compare.sh do
# pacote direto (na jaula do comparador) e testa o prep.sh com -x antes do source; e o handler de
# script-templates do cdmoj copia p/ o pacote o bit +x DO ALVO do symlink — stub sem +x = todo
# problema criado pelo editor web nasce dando UE em todos os testes.
check:
	@find . -name '*.sh' -not -path './sysroot/rootfs/*' -print0 | xargs -0 -n1 bash -n \
	  && echo "sintaxe ok"
	@bad="$$(git ls-files -s 'lang/*/compile.sh' 'lang/*/run.sh' 'lang/*/compare.sh' 'lang/compare.sh' \
	         'compare-cage.sh' 'testlib/checker-bridge.sh' 'testlib/compare-stub.sh' \
	         'interactive/prep.sh' 'interactive/run.sh' 'interactive/compare.sh' \
	         'interactive/summary-score.sh' 'interactive/prep-stub.sh' 'interactive/testlib-adapter.sh' 'interactive/arbitro-lint.sh' \
	         'interactive/compare-stub.sh' 'interactive/summary-stub.sh' 2>/dev/null \
	         | awk '$$1 != "100755" { print "    " $$4 }')"; \
	if [ -n "$$bad" ]; then \
	  echo "SEM +x NO GIT (o juiz/a jaula executa o script direto -> Permission denied):"; echo "$$bad"; \
	  echo "  conserte: git update-index --chmod=+x <arquivo>"; exit 1; \
	else echo "bits de execução ok (lang/*, testlib/*, interactive/*)"; fi
	@grep -q "^$$(sha256sum < interactive/run.sh | cut -d' ' -f1) " interactive/run.sh.versoes \
	  && echo "interactive/run.sh está em run.sh.versoes" \
	  || { echo "interactive/run.sh mudou: ponha em cima, em interactive/run.sh.versoes, SEM tirar as outras:"; \
	       echo "  $$(sha256sum < interactive/run.sh | cut -d' ' -f1)  atual"; exit 1; }
	@bash check-quoting.sh

## test-validator — o validador de ENTRADA (testlib/validator-run.sh, install-validator.sh) e a regra do
##                  tl-checksum p/ scripts/validator.cpp (precisa de g++; sem ele, pula)
test-validator:
	@bash testlib/test-validator.sh

## test-parallel — o pool de testes do build-and-test (P workers × k CPUs, -C, STOPWHEN, liberação de
##                 cauda, fallback sem env, canal p/ a jaula) com cage-run e nproc FALSOS
test-parallel:
	@bash test-parallel.sh

## test-score — o veredicto de problema pontuado por grupos (score-summary.sh): o pior teste (TLE/RE/MLE/WA),
##              nunca "Wrong" fixo; pacote quebrado = Judge Error (build-and-test real, cage-run FALSO)
test-score:
	@bash test-score-summary.sh

## test-final-loop — o laço final depois do pool (26/10/2026): parada espúria (TLE que passa no rerun) roda a
##                   cauda em série; parada confirmada não roda; grupo com teste que não rodou não pontua;
##                   sem linha EXECTIME vazia; regra do veredicto worst × first (MOJ_VERDICT_RULE)
##                   (build-and-test real, cage-run FALSO)
test-final-loop:
	@bash test-final-loop.sh

## test-binfile — o binfile.sh que entra na jaula é sempre um arquivo novo, qualquer que seja o que a compilação tenha deixado
##                com esse nome (build-and-test real, cage-run FALSO)
test-binfile:
	@bash test-binfile.sh

## test-missing-output — saída esperada AUSENTE = VAZIA no compare (16/12/2026): o mesmo julgamento do arquivo vazio,
##                       nunca Judge Error; aviso no run-trace (build-and-test real, cage-run FALSO)
test-missing-output:
	@bash test-missing-output.sh

## test-spim-ascii — fonte .spim chega à jaula só com ASCII (16/12/2026): cada byte ≥0x80 da CÓPIA vira "?" (o spim
##                   8.0 trava com acento UTF-8); o arquivo do aluno e as outras linguagens ficam intactos
test-spim-ascii:
	@bash test-spim-ascii.sh

## test-report-outputs — report.html: saída do programa e esperada nos testes que falharam, título do painel pelo tipo
##                       da comparação (diff/checker/árbitro/próprio), report em UTF-8 válido com bytes hostis (17/12/2026)
test-report-outputs:
	@bash test-report-outputs.sh

## test-mle — morte por memória vira MLE (oom_kill do memory.events; RSS sem ele), TLE vence, STOPWHEN_RE para no
##            MLE (build-and-test real, cage-run FALSO)
test-mle:
	@bash test-mle-oom.sh

## test-fn — FUNCTION_LANGS (submissão de função): tl-checksum a ignora, gen-problem-json a serve,
##           validate-problem a confere, install-fn a grava, driver-langs.sh (a heurística)
test-fn:
	@bash fn/test-function-langs.sh

## test-interactive-testlib — o árbitro com `#include "testlib.h"` (o interactor do Polygon, 31/12/2026): prep, run e compare
##   REAIS, cada quitf no veredicto certo (/tmp fixo do driver: não rode com julgamento em curso; sem g++ estático nem
##   rootfs, pula)
test-interactive-testlib:
	@bash interactive/test-testlib.sh

## test-interactive-compare — o compare.sh do interativo lê o resultado como bytes, em qualquer idioma do host
test-interactive-compare:
	@bash interactive/test-compare.sh

## test-interactive-contexto — o que o programa do aluno alcança num problema interativo e que driver roda em cada pacote, pelo
##   build-and-test.sh real na jaula (sem bwrap, pula; usa a CAGE_ROOT do ambiente)
test-interactive-contexto:
	@bash interactive/test-contexto.sh

## test-no-source — o conf e o tl do PACOTE nunca são `source`ados no servidor (kattis/sidecar.sh, export.sh,
##                  gen-problem-json.sh): conf/tl envenenados não executam nada e os valores certos saem
test-no-source:
	@bash test-no-source.sh

## test-calib — os DOIS métodos de TL (tl-methods.sh): a tabela com as metades MOJ e Kattis, pass/slow/wrong
##              julgadas pelos dois (code_alt), o piso de tempo da calibração, o método do job, o tl-checksum
##              e o validate (calibreitor + build-and-test reais, cage-run FALSO)
test-calib:
	@bash test-calib-methods.sh

## test-calib-lanes — a calibração em RAIAS (as soluções do mesmo tipo em paralelo, uma por grupo de CPU): o mesmo
##                    resultado e o mesmo log do serial, o pin por raia, a sobreposição no tempo e as bordas
test-calib-lanes:
	@bash test-calib-lanes.sh

## test-calib-memo — a calibração INCREMENTAL (opt-in): o memo por solução no MOJ_CALIB_MEMO_DIR e o reuse
##   (MOJ_CALIB_REUSE=1) que só roda o que mudou (solução nova; good mudada ⇒ a fase 2 inteira; conf/teste ⇒ tudo).
test-calib-memo:
	@bash test-calib-memo.sh

## test-tl-methods — a faixa dos parâmetros do Kattis (_tlm_in) SEM bc: a conferência do pacote roda no
##                   servidor, cuja imagem não tem bc; e a mesma resposta do _num_in da CLI
test-tl-methods:
	@bash test-tl-methods.sh

## test-sections — as seções obrigatórias do enunciado (05/11/2026): `## Entrada`+`## Saída`, OU `## Interação`
##                 (Interaction/Interacción), que vale pelo par no problema interativo; SAMPLE=no não dispensa
test-sections:
	@bash test-statement-sections.sh

## test-dir-tests — teste com a ENTRADA EM DIRETÓRIO (tests/input/<nome>/ lido pelo run.sh do pacote, 08/12/2026): o par
##                  diretório × saída passa no validate, o gen-problem-json o conta, o tl-checksum vê o conteúdo
test-dir-tests:
	@bash test-dir-tests.sh

## test-cage-extras — `-b` de um caminho que a rootfs não tem (cage_extra_mounts, 08/12/2026): tmpfs no ancestral, o que
##                    a rootfs tinha volta, --remount-ro; bwrap FALSO (a ordem). Num juiz, com bwrap de verdade:
##                    CAGE_ROOT=<rootfs> bash test-cage-extras-real.sh
test-cage-extras:
	@bash test-cage-extras.sh

## test-compare-cage — o comparador do pacote na jaula dele (compare-cage.sh): o que alcança, os tetos, o mesmo resultado
##                  em qualquer juiz, checker testlib, validador do Kattis e o julgamento inteiro (precisa de bwrap;
##                  rode com CAGE_ROOT=<rootfs> e sem)
test-compare-cage:
	@bash test-compare-cage.sh

## test-cage-core — a jaula roda sem core dump (19/12/2026): RLIMIT_CORE = 1 byte, mole e duro; sem prlimit (ou com o
##                  limite duro já 0) avisa e segue; o exit do crash não muda. cage-run REAL, bwrap FALSO. Num juiz, o
##                  caso 7 do stress-cage.sh confere dentro da jaula de verdade
test-cage-core:
	@bash test-cage-core.sh

## test-cage-scope — o CPU e o oom_kill lidos do escopo do systemd são os do programa, com qualquer versão do systemd-run
##                   (28/12/2026: o novo expandia o ${cg} do invólucro). systemd-run FALSO nos três comportamentos e, com
##                   bwrap de verdade e user manager, a jaula real
test-cage-scope:
	@bash test-cage-scope.sh

## test-workroot — os scripts do servidor acham contests/, run/ e moj-problems/ pela posição do mojtools (MOJ_WORKROOT), sem
##                 variável nenhuma no ambiente (28/12/2026)
test-workroot:
	@bash test-workroot.sh

## test-html-safe — do texto de um autor só sai o HTML da lista, e o servidor não abre arquivo nem rede por ele (html-safe.lua, safe-html.sh,
##                  fetch-image.py, pkg-links.sh; 28/12/2026)
test-html-safe:
	@bash test-html-safe.sh

## test-confine — o conversor que abre arquivo de alguém só alcança a pasta de trabalho dele (confine.py, confine.sh; 28/12/2026): arquivos, rede,
##                soquetes, ambiente, e os conversores daqui passando por ele. Precisa de um kernel com Landlock.
test-confine:
	@bash test-confine.sh

## test-images — as imagens do enunciado no tamanho em que aparecem (statement-images.py, 06/12/2026): 2× a largura
##               exibida, teto 1600 px, mesmo formato, nunca aumenta, fail-open; e os avisos enunciado-grande/imagem-externa
test-images:
	@bash test-statement-images.sh

## test-tl-clock — o RELÓGIO do TL (TLCLOCK=cpu, 05/11/2026): user+sys de fora decide, a parede é só o teto
##                 (quem dorme/fica bloqueado morre nele = TLE, nunca RE); o padrão (parede) com o run-trace idêntico
##                 ao de antes (build-and-test real, cage-run FALSO)
test-tl-clock:
	@bash test-tl-clock.sh

## test-kattis — o tempo na ida e volta MOJ ⇄ Kattis (kattis/import.sh, export.sh): método, multiplicadores,
##               time_limit = TLOVERRIDE[default], pass/brute_force (precisa de python3+pyyaml)
test-kattis:
	@bash kattis/test-kattis.sh

## deps — doctor de dependências (host e, com --rootfs, dentro da jaula)
deps:
	bash check-deps.sh $(if $(ROOTFS),--rootfs $(ROOTFS),)

## sysroot — build da imagem + EXPORTA p/ $(OUT) (make-sysroot.sh)
sysroot:
	bash make-sysroot.sh --base $(BASE) --tag $(IMAGE) --out $(OUT) $(if $(APL),--apl $(APL),)

## sysroot-image — só constrói a imagem OCI (sem exportar)
sysroot-image:
	bash make-sysroot.sh --base $(BASE) --tag $(IMAGE) --no-export $(if $(APL),--apl $(APL),)

## sysroot-tar — imagem -> tarball zstd (para máquinas SEM podman: judge --sysroot tar)
sysroot-tar: sysroot-image
	@command -v zstd >/dev/null || { echo "preciso de zstd"; exit 1; }
	cid=$$(podman create $(IMAGE) true); \
	podman export "$$cid" | zstd -q -o $(TARFILE); \
	podman rm "$$cid" >/dev/null 2>&1 || true; \
	echo ">> $(TARFILE) pronto (use: judge/install.sh --sysroot tar --sysroot-tar $(TARFILE))"

## sysroot-push — publica a imagem no registry (precisa `podman login $(REGISTRY)`)
sysroot-push: sysroot-image
	podman tag $(IMAGE) $(REGISTRY):$(TAG)
	podman tag $(IMAGE) $(REGISTRY):latest
	podman push $(REGISTRY):$(TAG)
	podman push $(REGISTRY):latest
	@echo ">> publicado $(REGISTRY):$(TAG) (+ :latest)"

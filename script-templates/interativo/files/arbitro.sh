#!/bin/bash
# EXEMPLO de árbitro: "adivinha o número" — adapte (tutorial: mojtools/docs/problema-interativo.md)
# Contrato: teste em $1; stdout->jogador; stdin<-jogador; ÚLTIMA linha do stderr = resultado
# (score no sucesso, "WRONG <motivo>" no erro); exit SEMPRE 0. Conversa que acabou no meio é
# "WRONG EOF <motivo>": Runtime Error se o programa morreu, Wrong Answer se ele só saiu.
# Jogador fechou o pipe (morreu/saiu sem ler a resposta)? A conversa acabou no meio:
trap 'echo "WRONG EOF o programa encerrou sem ler a resposta" >&2; exit 0' PIPE
read -r ALVO MAX < "$1"
echo "$MAX"
for ((i=1; i<=MAX; i++)); do
  read -r palpite || { echo "WRONG EOF o programa encerrou sem acertar" >&2; exit 0; }
  echo "palpite $i: $palpite" >&2
  [[ $palpite =~ ^-?[0-9]{1,18}$ ]] || { echo "WRONG palpite invalido" >&2; exit 0; }   # confira ANTES de fazer conta com ele
  if [ "$palpite" -eq "$ALVO" ]; then
    trap '' PIPE   # acertou: sair sem ler este OK não é erro
    echo OK
    echo "$((MAX - i + 1))" >&2
    exit 0
  fi
  [ "$palpite" -lt "$ALVO" ] && echo MAIOR || echo MENOR
done
echo "WRONG estourou as $MAX tentativas" >&2

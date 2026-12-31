#!/usr/bin/env bash
# Sort Loteria: sugere dezenas da Mega-Sena pelo histórico de cinco anos.
# Autor: Rafael Ruscher <rruscher@gmail.com>. Licença: GPL-3.0-or-later.
# Requer Bash 4.4, awk e coreutils; curl, jq e flock só para atualizar a base.
set -uo pipefail

VERSAO=1.1.0
API=https://servicebus2.caixa.gov.br/portaldeloterias/api/megasena
PASTA=${XDG_DATA_HOME:-${HOME:-}/.local/share}/sort-loteria
ARQUIVO=$PASTA/historico.tsv
SORTEADOS=$PASTA/jogos.tsv
NOMES=('' 'superior esquerda' 'superior direita' 'inferior esquerda' 'inferior direita')
CANTOS=(0 1 6 31 36)

erro() { printf 'Erro: %s\n' "$*" >&2; }
aviso() { printf 'Aviso: %s\n' "$*" >&2; }

erro_de_uso() {
  erro "$1"
  printf 'Veja os comandos com --ajuda.\n' >&2
  exit 2
}

mostrar_ajuda() {
  cat <<'AJUDA'
Sort Loteria: sugestão de dezenas da Mega-Sena

Uso: bash sort-loteria.sh [comando] [opções]
(instalado pelo pacote, o comando é só sort-loteria)

Comandos (sem comando, abre o menu; fora de um terminal, mostra o mapa):
  --mapa           mapa de calor, sugestão e motivo de cada dezena
  --ranking        as 60 dezenas ordenadas por quadrante
  --jogo           só as seis dezenas, em uma linha
  --jogos N        sorteia N jogos novos (1 a 7) e guarda no histórico
  --historico      os jogos já sorteados
  --analisar [ARQUIVO]
                   analisa os seus jogos, um por linha, do arquivo ou da entrada
  --atualizar      busca na CAIXA os concursos que faltam
  --corrigir N     confere o concurso N na CAIXA e corrige a base se divergir
  --ajuda          esta ajuda
  --versao         a versão do programa

Opções:
  --data AAAA-MM-DD  analisa os cinco anos até essa data (padrão: hoje)
  --tinta            desempata pela menor quantidade de traços
  --detalhes         com --jogos, mostra o motivo de cada dezena
  --semente N        com --jogos, repete o sorteio de número N, sem histórico
  --json             resultado em JSON, com os dados para refazer o cálculo
  --sem-cor          não usa cores (NO_COLOR também funciona)

Códigos de saída: 0 certo, 1 falha, 2 uso incorreto, 130 interrompido.
AJUDA
}

# --- Datas ---

dias_no_mes() {
  local ano=$1 mes=$2
  case $mes in
    4 | 6 | 9 | 11) DIAS=30 ;;
    2) DIAS=$((ano % 4 == 0 && (ano % 100 != 0 || ano % 400 == 0) ? 29 : 28)) ;;
    *) DIAS=31 ;;
  esac
}

# A Mega-Sena começou em 1996; antes disso não há o que analisar.
data_valida() {
  [[ $1 == [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] ]] || return 1
  local ano=$((10#${1:0:4})) mes=$((10#${1:5:2})) dia=$((10#${1:8:2}))
  ((ano >= 1996 && mes >= 1 && mes <= 12 && dia >= 1)) || return 1
  dias_no_mes "$ano" "$mes"
  ((dia <= DIAS))
}

data_br() { DATA_BR=${1:8:2}/${1:5:2}/${1:0:4}; }

# A janela é (LIMITE, DATA]; INICIO é o primeiro dia dentro dela.
definir_janela() {
  local ano=$((${DATA:0:4} - 5)) mes dia
  LIMITE=$ano${DATA:4}
  # O quinto ano antes de um bissexto nunca é bissexto.
  [[ $LIMITE != *-02-29 ]] || LIMITE=$ano-02-28
  mes=$((10#${LIMITE:5:2})) dia=$((10#${LIMITE:8:2} + 1))
  dias_no_mes "$ano" "$mes"
  if ((dia > DIAS)); then
    dia=1 mes=$((mes + 1))
    ((mes <= 12)) || mes=1 ano=$((ano + 1))
  fi
  printf -v INICIO '%04d-%02d-%02d' "$ano" "$mes" "$dia"
}

# --- Base histórica ---

# Lê o TSV em stdin. O segundo campo não pode passar da data em $1, se houver.
validar_base() {
  LC_ALL=C awk -F '\t' -v maxima="${1-}" '
    function falha(texto) {
      printf "linha %d: %s\n", NR, texto > "/dev/stderr"
      ruim = 1
      exit 1
    }
    function dias(a, m) {
      if (m == 2) return (a % 4 == 0 && (a % 100 != 0 || a % 400 == 0)) ? 29 : 28
      return (m == 4 || m == 6 || m == 9 || m == 11) ? 30 : 31
    }
    /^#/ { next }
    {
      if (NF != 8) falha("esperados 8 campos, recebidos " NF)
      if ($1 !~ /^[1-9][0-9]*$/) falha("concurso inválido")
      if ($2 !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) falha("data inválida")
      mes = substr($2, 6, 2) + 0
      dia = substr($2, 9, 2) + 0
      if (mes < 1 || mes > 12 || dia < 1 || dia > dias(substr($2, 1, 4) + 0, mes))
        falha("data inexistente: " $2)
      if (maxima != "" && $2 > maxima) falha("data futura: " $2)
      if (total && $1 + 0 != anterior + 1)
        falha("sequência quebrada: " $1 " depois de " anterior)
      if (total && $2 < ultima) falha("data anterior à do concurso " anterior)
      for (i = 3; i <= 8; i++) {
        if ($i !~ /^[1-9][0-9]?$/ || $i > 60) falha("dezena fora de 1 a 60: " $i)
        if (visto[$i] == NR) falha("dezena repetida: " $i)
        visto[$i] = NR
      }
      anterior = $1 + 0
      ultima = $2
      total++
    }
    END {
      if (!ruim && !total) { print "base vazia" > "/dev/stderr"; ruim = 1 }
      exit ruim
    }'
}

ultimo_concurso() {
  ULTIMO=${1##*$'\n'}
  ULTIMO=${ULTIMO%%$'\t'*}
}

carregar_base() {
  local guardada motivo embutido
  BASE=$(base_embutida)
  ORIGEM='CAIXA (cópia que vem com o programa)'
  BASE_CORROMPIDA=0
  if [[ -e $ARQUIVO ]]; then
    if guardada=$(cat -- "$ARQUIVO" 2>&1) && motivo=$(validar_base <<<"$guardada" 2>&1); then
      ultimo_concurso "$BASE"
      embutido=$ULTIMO
      ultimo_concurso "$guardada"
      if ((ULTIMO >= embutido)); then
        BASE=$guardada
        ORIGEM='CAIXA (base atualizada neste computador)'
      fi
    else
      BASE_CORROMPIDA=1
      aviso "a base em $ARQUIVO foi ignorada (${motivo:-$guardada}). Usando a que vem com o programa. Para refazer: --atualizar"
    fi
  fi
  CONFERIDA=
  if [[ $BASE == *'# conferida: '* ]]; then
    CONFERIDA=${BASE#*'# conferida: '}
    CONFERIDA=${CONFERIDA:0:10}
  fi
  data_valida "$CONFERIDA" || CONFERIDA=
}

# --- Atualização pela CAIXA ---

# Imprime a linha TSV do concurso $1, ou do mais recente quando vazio.
baixar_concurso() {
  local concurso=$1 resposta=$TEMP/resposta.json linha
  if ! curl -q --proto '=https' --fail --silent --show-error \
    --connect-timeout 10 --max-time 20 --retry 2 --retry-delay 1 \
    --max-filesize 1000000 --user-agent "sort-loteria/$VERSAO" \
    --output "$resposta" "$API${concurso:+/$concurso}"; then
    erro "a CAIXA não respondeu à consulta do concurso ${concurso:-mais recente}."
    return 1
  fi
  linha=$(jq -r --argjson pedido "${concurso:-0}" '
    select(type == "object" and .tipoJogo == "MEGA_SENA"
      and (.numero | type == "number") and ($pedido == 0 or .numero == $pedido)
      and (.dataApuracao | type == "string" and test("^[0-9]{2}/[0-9]{2}/[0-9]{4}$"))
      and (.listaDezenas | type == "array" and length == 6
        and all(.[]; type == "string" and test("^[0-9]{2}$"))))
    | [.numero, (.dataApuracao | split("/") | reverse | join("-")),
       (.listaDezenas | map(tonumber) | sort[])] | @tsv' "$resposta" 2>/dev/null)
  if ! validar_base "$HOJE" <<<"$linha" 2>/dev/null; then
    erro "a resposta da CAIXA para o concurso ${concurso:-mais recente} veio incompleta ou inválida."
    return 1
  fi
  printf '%s\n' "$linha"
}

# Grava as linhas de $1 como a nova base, só depois de validar tudo. $2 é a data
# da última consulta ao concurso mais recente, vazia se desconhecida.
publicar_base() {
  local nova=$TEMP/historico.tsv
  {
    printf '# Mega-Sena: concurso, data de apuração, seis dezenas\n'
    printf '# origem: %s\n' "$API"
    [[ -z $2 ]] || printf '# conferida: %s\n' "$2"
    grep -v '^#' <<<"$1"
  } >"$nova" || return 1
  validar_base "$HOJE" <"$nova" || return 1
  if ((BASE_CORROMPIDA)); then
    cp -- "$ARQUIVO" "$ARQUIVO.corrompido" || return 1
  fi
  mv -f -- "$nova" "$ARQUIVO"
}

# Subshell: a trava e os temporários acabam junto com a operação.
atualizar_base() (
  corrigir=${1-}
  trap 'exit 130' INT
  trap 'exit 143' TERM HUP
  for programa in curl jq flock; do
    if ! command -v "$programa" >/dev/null; then
      erro "para consultar a CAIXA, instale o programa $programa. A base atual continua valendo."
      exit 1
    fi
  done
  mkdir -p -- "$PASTA" || exit 1
  exec 9>"$PASTA/.trava" || exit 1
  if ! flock -w 60 9; then
    erro 'outra atualização está em andamento. Tente de novo em instantes.'
    exit 1
  fi
  # Com a trava, só um processo usa a pasta; o que sobrou de uma queda sai aqui.
  TEMP=$PASTA/.novo
  trap 'rm -rf -- "$TEMP"' EXIT
  rm -rf -- "$TEMP" "$TEMP".* && mkdir -- "$TEMP" || exit 1
  carregar_base
  if [[ $corrigir ]]; then
    corrigir_concurso "$corrigir"
  else
    acrescentar_concursos
  fi || {
    erro 'a base não foi alterada; a última versão íntegra continua valendo.'
    exit 1
  }
)

acrescentar_concursos() {
  local recente local_ultimo remoto n linha novas=''
  ultimo_concurso "$BASE"
  local_ultimo=$ULTIMO
  recente=$(baixar_concurso '') || return 1
  remoto=${recente%%$'\t'*}
  if ((remoto < local_ultimo)); then
    erro "a CAIXA informou o concurso $remoto como o mais recente, mas a base já vai até o $local_ultimo. Tente mais tarde."
    return 1
  fi
  if ((remoto == local_ultimo)) && [[ ${BASE##*$'\n'} != "$recente" ]]; then
    erro "o concurso $remoto está diferente na CAIXA. Confira com: --corrigir $remoto"
    return 1
  fi
  for ((n = local_ultimo + 1; n <= remoto; n++)); do
    if ((n == remoto)); then
      linha=$recente
    else
      printf 'Baixando o concurso %d de %d...\n' "$n" "$remoto" >&2
      linha=$(baixar_concurso "$n") || return 1
      sleep 0.2
    fi
    novas+=$'\n'$linha
  done
  publicar_base "$BASE$novas" "$HOJE" || return 1
  if [[ $novas ]]; then
    printf 'Base atualizada: %d concurso(s) novo(s), até o %d.\n' "$((remoto - local_ultimo))" "$remoto"
  else
    printf 'A base já está em dia: o último concurso é o %d.\n' "$local_ultimo"
  fi
}

corrigir_concurso() {
  local n=$1 atual oficial corrigida agora copia
  atual=$(awk -F '\t' -v n="$n" '$1 == n' <<<"$BASE")
  if [[ -z $atual ]]; then
    erro "o concurso $n não está na base."
    return 1
  fi
  oficial=$(baixar_concurso "$n") || return 1
  if [[ $atual == "$oficial" ]]; then
    printf 'O concurso %d confere com a CAIXA; nada a corrigir.\n' "$n"
    return 0
  fi
  corrigida=$(awk -F '\t' -v n="$n" -v linha="$oficial" '$1 == n { print linha; next } 1' <<<"$BASE")
  printf -v agora '%(%Y%m%dT%H%M%S)T' -1
  copia=$PASTA/historico.anterior-$agora-$n.tsv
  printf '%s\n' "$BASE" >"$copia" || return 1
  publicar_base "$corrigida" "$CONFERIDA" || return 1
  printf '%s\tantes: %s\tdepois: %s\tfonte: %s/%d\n' \
    "$agora" "${atual//$'\t'/ }" "${oficial//$'\t'/ }" "$API" "$n" >>"$PASTA/divergencias.log" ||
    aviso 'a correção foi feita, mas o registro da divergência não pôde ser gravado.'
  printf 'Concurso %d corrigido.\n  antes:  %s\n  depois: %s\nCópia da base anterior: %s\n' \
    "$n" "${atual//$'\t'/ }" "${oficial//$'\t'/ }" "$copia"
}

# --- Cálculo ---

# Escreve registros TSV: R (resumo), S (soma do quadrante), D (dezena),
# J (dezena escolhida, com o motivo). $1 liga o desempate por traços; $2 é a
# quantidade de jogos e $3 a semente do sorteio, ou 0 para a sugestão fixa.
calcular() {
  LC_ALL=C awk -F '\t' -v tinta="$1" -v jogos="$2" -v semente="$3" -v limite="$LIMITE" -v fim="$DATA" '
    function tracos(d) { return (d > 9 ? segmentos[int(d / 10)] : 0) + segmentos[d % 10] }
    function antes(a, b) {
      if (f[a] != f[b]) return f[a] > f[b]
      if (tinta && tracos(a) != tracos(b)) return tracos(a) < tracos(b)
      return a < b
    }
    function empate(v, p) {
      if (!p || f[v] != f[p]) return ""
      return sprintf("; empate com %02d, decidido %s", p, \
        tinta && tracos(v) != tracos(p) ? "por menos traços (" tracos(v) " contra " tracos(p) ")" : "pela menor dezena")
    }
    # Gerador próprio (MINSTD): o rand() muda de um awk para outro.
    function aleatorio() {
      semente = (semente * 16807) % 2147483647
      return semente / 2147483647
    }
    # Vezes que saiu, nível de calor e posição no quadrante. O mais um deixa a
    # dezena que nunca saiu também ser sorteada.
    function peso(d) { return (f[d] + 1) * (nivel[d] + 1) * (16 - posicao[d]) }
    function sortear_quadrante(fora,    q, total, alvo) {
      for (q = 1; q <= 4; q++) if (q != fora) total += soma[q] + 1
      alvo = aleatorio() * total
      for (q = 1; q <= 4; q++) {
        if (q == fora) continue
        alvo -= soma[q] + 1
        if (alvo < 0) break
      }
      return q
    }
    function sortear(g, q,    i, d, total, alvo) {
      for (i = 1; i <= 15; i++) if (!(ordem[q, i] in jogo)) total += peso(ordem[q, i])
      alvo = aleatorio() * total
      for (i = 1; i <= 15; i++) {
        d = ordem[q, i]
        if (d in jogo) continue
        alvo -= peso(d)
        if (alvo < 0) break
      }
      jogo[d] = g
      papel[d] = "sorteada"
      motivo[d] = "-"
    }
    function escolher(d, tipo, texto) {
      jogo[d] = 1
      papel[d] = tipo
      motivo[d] = texto
    }
    BEGIN {
      split("6 2 5 5 4 5 6 3 7 6", lista, " ")
      for (i = 1; i <= 10; i++) segmentos[i - 1] = lista[i]
      # O sorteio usa o ranking completo, com o desempate por traços.
      if (semente) tinta = 1
    }
    /^#/ { next }
    $2 <= limite { previo = $1; next }
    $2 <= fim {
      if (!n++) { primeiro = $1; data_primeiro = $2 }
      ultimo = $1
      data_ultimo = $2
      for (i = 3; i <= 8; i++) f[$i + 0]++
    }
    END {
      if (!n) exit
      min = max = f[1] + 0
      for (d = 1; d <= 60; d++) {
        f[d] += 0
        if (f[d] < min) min = f[d]
        if (f[d] > max) max = f[d]
      }
      print "R", n, primeiro, data_primeiro, ultimo, data_ultimo, min, max, previo + 0
      for (d = 1; d <= 60; d++) {
        q = 1 + 2 * (d > 30) + ((d - 1) % 10 >= 5)
        soma[q] += f[d]
        for (i = ++tam[q]; i > 1 && antes(d, ordem[q, i - 1]); i--) ordem[q, i] = ordem[q, i - 1]
        ordem[q, i] = d
      }
      for (q = 1; q <= 4; q++) {
        print "S", q, soma[q]
        for (i = 1; i <= 15; i++) {
          d = ordem[q, i]
          posicao[d] = i
          nivel[d] = max == min ? 2 : int(5 * (f[d] - min) / (max - min))
          if (nivel[d] > 4) nivel[d] = 4
          print "D", d, q, i, f[d], sprintf("%.2f", 100 * f[d] / n), nivel[d], tracos(d)
        }
      }
      if (semente) {
        for (g = 1; g <= jogos; g++) {
          for (q = 1; q <= 4; q++) sortear(g, q)
          a = sortear_quadrante(0)
          b = sortear_quadrante(a)
          sortear(g, a)
          sortear(g, b)
        }
      } else {
        for (q = 1; q <= 4; q++) {
          escolher(ordem[q, 1], "lider", "líder do Q" q empate(ordem[q, 1], ordem[q, 2]))
          for (i = q; i > 1 && antes(ordem[q, 2], vice[i - 1]); i--) {
            vice[i] = vice[i - 1]
            de[i] = de[i - 1]
          }
          vice[i] = ordem[q, 2]
          de[i] = q
        }
        for (i = 1; i <= 2; i++)
          escolher(vice[i], "extra", "vaga extra, vice do Q" de[i] empate(vice[i], ordem[de[i], 3]) \
            (i == 2 ? empate(vice[2], vice[3]) : ""))
      }
      for (d = 1; d <= 60; d++)
        if (d in jogo) print "J", jogo[d], d, papel[d], motivo[d]
    }' OFS='\t' - <<<"$BASE"
}

# Põe em MOTIVO o que o ranking diz da dezena $2 no jogo $1.
explicar_dezena() {
  MOTIVO[$1,$2]="${POSICAO[$2]}ª do quadrante, calor $((NIVEL[$2] + 1)) de 5, ${TRACOS[$2]} traços"
}

# Preenche as variáveis globais usadas pelas telas.
analisar() {
  local tipo a b c d e f g h
  FREQ=() PCT=() NIVEL=() TRACOS=() POSICAO=() QUAD=() ORDEM=() SOMA=() JOGOS=()
  declare -gA PAPEL=() MOTIVO=()
  TOTAL=0
  while IFS=$'\t' read -r tipo a b c d e f g h; do
    case $tipo in
      R) TOTAL=$a PRIMEIRO=$b DATA_PRIMEIRO=$c FINAL=$d DATA_FINAL=$e MIN=$f MAX=$g PREVIO=$h ;;
      S) SOMA[a]=$b ;;
      D)
        QUAD[a]=$b POSICAO[a]=$c ORDEM[(b - 1) * 15 + c]=$a FREQ[a]=$d
        PCT[a]=$e NIVEL[a]=$f TRACOS[a]=$g
        ;;
      J)
        printf -v JOGOS[a] '%s%02d' "${JOGOS[a]:+${JOGOS[a]} }" "$b"
        PAPEL[$a,$b]=$c MOTIVO[$a,$b]=$d
        [[ $c != sorteada ]] || explicar_dezena "$a" "$b"
        ;;
    esac
  done < <(calcular "$TINTA" "$QUANTOS" "$SEMENTE")
  if ((TOTAL == 0)); then
    data_br "$INICIO"
    local de=$DATA_BR
    data_br "$DATA"
    erro "a base não tem concursos entre $de e $DATA_BR."
    return 1
  fi
}

# --- Sorteio de jogos novos ---

ler_sorteados() {
  HISTORICO=''
  [[ -e $SORTEADOS ]] || return 0
  HISTORICO=$(cat -- "$SORTEADOS")$'\n'
}

# Sorteia $1 jogos que não estejam no histórico e os guarda nele.
sortear_jogos() {
  local jogo repetido=1 agora linhas=''
  QUANTOS=$1
  ler_sorteados
  while ((repetido)); do
    SEMENTE=$(od -An -N4 -tu4 /dev/urandom) || return 1
    SEMENTE=$((SEMENTE % 2147483646 + 1))
    analisar || return 1
    repetido=0
    for jogo in "${JOGOS[@]}"; do
      [[ $HISTORICO != *$'\t'"$jogo"$'\n'* ]] || repetido=1
    done
  done
  TZ=$FUSO printf -v agora '%(%Y-%m-%d %H:%M)T' -1
  for jogo in "${JOGOS[@]}"; do linhas+=$agora$'\t'$jogo$'\n'; done
  GUARDADOS=1
  if ! { mkdir -p -- "$PASTA" && printf '%s' "$linhas" >>"$SORTEADOS"; }; then
    GUARDADOS=0
    aviso 'os jogos não foram guardados no histórico e podem se repetir.'
  fi
}

# --- Análise dos jogos da pessoa ---

# Recusa a entrada e descarta o resto do que foi colado no terminal, para que as
# linhas seguintes não virem opções do menu nem comandos do shell.
recusar_jogos() {
  erro "$1"
  if [[ -t 0 ]]; then
    while read -r -t 0.1; do :; done
  fi
  return 2
}

# Lê jogos de stdin para JOGOS, um por linha. No terminal, a linha vazia encerra,
# a não ser que venha no meio de uma lista colada.
ler_jogos() {
  local linha='' parte d n=0 jogo
  local -a partes visto
  JOGOS=()
  while IFS= read -r linha || [[ $linha ]]; do
    n=$((n + 1))
    ((n > 1)) || linha=${linha#$'\xef\xbb\xbf'}
    linha=${linha//[[:cntrl:],;-]/ }
    read -ra partes <<<"$linha"
    if ((${#partes[@]} == 0)); then
      if [[ -t 0 ]] && ! read -r -t 0; then break; fi
      continue
    fi
    visto=()
    for parte in "${partes[@]}"; do
      if [[ $parte != ?([0-9])[0-9] ]] || ((10#$parte < 1 || 10#$parte > 60)); then
        recusar_jogos "linha $n: \"$parte\" não é uma dezena de 01 a 60."
        return
      fi
      if [[ ${visto[10#$parte]-} ]]; then
        recusar_jogos "linha $n: a dezena $parte está repetida."
        return
      fi
      visto[10#$parte]=1
    done
    if ((${#partes[@]} != 6)); then
      recusar_jogos "linha $n: um jogo simples tem seis dezenas; esta linha tem ${#partes[@]}."
      return
    fi
    jogo=''
    for d in "${!visto[@]}"; do printf -v jogo '%s%02d' "${jogo:+$jogo }" "$d"; done
    JOGOS[${#JOGOS[@]} + 1]=$jogo
  done
  if ((${#JOGOS[@]} == 0)); then
    erro 'nenhum jogo foi informado. Escreva seis dezenas por linha.'
    return 2
  fi
}

# Para cada jogo de JOGOS, escreve em TSV: soma das ocorrências, porcentagem das
# combinações com soma menor, senas, quinas e quadras na janela, e o melhor
# resultado com concurso e data. A porcentagem é exata: conta por soma todas as
# combinações de seis dezenas.
avaliar_jogos() {
  {
    printf '%s\n' "$BASE"
    printf 'J %s\n' "${JOGOS[@]}"
  } | LC_ALL=C awk -v limite="$LIMITE" -v fim="$DATA" '
    /^#/ { next }
    $1 == "J" { jogos++; for (i = 1; i <= 6; i++) dezena[jogos, i] = $(i + 1) + 0; next }
    $2 > limite && $2 <= fim {
      n++
      concurso[n] = $1
      data[n] = $2
      for (i = 3; i <= 8; i++) { f[$i + 0]++; saiu[n, $i + 0] }
    }
    END {
      for (d = 1; d <= 60; d++) if (f[d] > max) max = f[d]
      faixa = 6 * max + 1
      conta[0] = 1
      for (d = 1; d <= 60; d++)
        for (k = (d < 6 ? d : 6); k >= 1; k--)
          for (s = k * max; s >= f[d]; s--) {
            antes = (k - 1) * faixa + s - f[d]
            if (antes in conta) conta[k * faixa + s] += conta[antes]
          }
      for (g = 1; g <= jogos; g++) {
        soma = menores = melhor = quando = 0
        for (i = 4; i <= 6; i++) acertou[i] = 0
        for (i = 1; i <= 6; i++) soma += f[dezena[g, i]]
        for (s = 0; s < soma; s++) menores += conta[6 * faixa + s]
        for (c = 1; c <= n; c++) {
          acertos = 0
          for (i = 1; i <= 6; i++) if ((c, dezena[g, i]) in saiu) acertos++
          acertou[acertos]++
          if (acertos >= melhor) { melhor = acertos; quando = c }
        }
        printf "%d\t%.1f\t%d\t%d\t%d\t%d\t%d\t%s\n", soma, int(1000 * menores / 50063860) / 10, \
          acertou[6], acertou[5], acertou[4], melhor, concurso[quando], data[quando]
      }
    }'
}

# --- Telas ---

preparar_tela() {
  local tamanho
  LARGURA=${COLUMNS:-80}
  if [[ -t 1 ]] && tamanho=$(stty size <&1 2>/dev/null) && ((${tamanho#* } > 0)); then
    LARGURA=${tamanho#* }
  fi
  [[ $LARGURA == [1-9]*([0-9]) ]] || LARGURA=80
  SIMBOLOS=('.' '-' '+' '*' '#')
  [[ ${LC_ALL:-${LC_CTYPE:-${LANG:-}}} != *[Uu][Tt][Ff]* ]] || SIMBOLOS=('·' '░' '▒' '▓' '█')
  CORES=('' '' '' '' '') NEGRITO='' NORMAL='' DESTAQUE=''
  if [[ $COR == 1 && -t 1 && -z ${NO_COLOR:-} && ${TERM:-dumb} != dumb ]]; then
    NEGRITO=$'\e[1m' NORMAL=$'\e[0m'
    if [[ $TERM == *256color* || -n ${COLORTERM:-} ]]; then
      # Preto e branco da paleta fixa: o negrito clarearia o preto comum (30).
      CORES=($'\e[38;5;231;48;5;18m' $'\e[38;5;231;48;5;24m' $'\e[38;5;16;48;5;187m' $'\e[38;5;16;48;5;214m' $'\e[38;5;231;48;5;124m')
      DESTAQUE=$'\e[1;4m'
    else
      DESTAQUE=$'\e[4m'
      CORES=($'\e[97;44m' $'\e[30;46m' $'\e[30;47m' $'\e[30;43m' $'\e[97;41m')
    fi
  fi
}

# Quebra $3 na largura da tela; $1 abre a primeira linha, $2 as demais.
paragrafo() {
  local linha=$1 recuo=$2 palavra vazio=1
  local -a palavras
  read -ra palavras <<<"$3"
  for palavra in "${palavras[@]}"; do
    if ((! vazio && ${#linha} + 1 + ${#palavra} > LARGURA)); then
      printf '%s\n' "$linha"
      linha=$recuo vazio=1
    fi
    ((vazio)) || linha+=' '
    linha+=$palavra vazio=0
  done
  printf '%s\n' "$linha"
}

titulo() { printf '\n%s%s%s\n' "$NEGRITO" "$1" "$NORMAL"; }

cabecalho() {
  local de ate
  printf '%sSORT LOTERIA | Mega-Sena%s\n' "$NEGRITO" "$NORMAL"
  data_br "$INICIO" && de=$DATA_BR
  data_br "$DATA" && ate=$DATA_BR
  paragrafo 'Período:  ' '          ' "$de a $ate"
  data_br "$DATA_FINAL"
  paragrafo 'Último:   ' '          ' "concurso $FINAL, de $DATA_BR"
  paragrafo 'Análise:  ' '          ' "$TOTAL concursos ($PRIMEIRO a $FINAL)"
  paragrafo 'Origem:   ' '          ' "$ORIGEM"
  if [[ $CONFERIDA ]]; then
    data_br "$CONFERIDA"
    if [[ $CONFERIDA < $HOJE && ! $DATA < $HOJE ]]; then
      paragrafo 'Situação: ' '          ' "consultada em $DATA_BR; pode haver sorteio mais novo (use --atualizar)"
    else
      paragrafo 'Situação: ' '          ' "consultada em $DATA_BR"
    fi
  else
    paragrafo 'Situação: ' '          ' 'data da última consulta desconhecida (use --atualizar)'
  fi
  if ((PREVIO == 0)); then
    data_br "$DATA_PRIMEIRO"
    paragrafo 'ATENÇÃO:  ' '          ' "cobertura parcial. A base só começa em $DATA_BR; faltam os concursos anteriores para completar cinco anos."
  fi
}

legenda_calor() {
  local n
  printf 'Calor: '
  for n in 0 1 2 3 4; do printf '%s %s %s ' "${CORES[n]}" "${SIMBOLOS[n]}" "$NORMAL"; done
  printf '\n'
  paragrafo '       ' '       ' "do mais frio (mínimo $MIN) ao mais quente (máximo $MAX), na mesma escala para as 60 dezenas."
}

legenda() {
  legenda_calor
  paragrafo '       ' '       ' '[10] = dezena sugerida; o número ao lado do símbolo é quantas vezes saiu.'
}

# Põe em CELULA a dezena $1: 5 colunas fixas mais os dígitos da contagem.
celula() {
  local d=$1 abre=' ' fecha=' ' destaque=''
  [[ -z ${PAPEL[1,$d]:-} ]] || abre='[' fecha=']' destaque=$DESTAQUE
  printf -v CELULA '%s%s%s%02d%s%s%*d%s' "${CORES[NIVEL[d]]}" "$destaque" "$abre" "$d" "$fecha" \
    "${SIMBOLOS[NIVEL[d]]}" "$DIGITOS" "${FREQ[d]}" "$NORMAL"
}

mapa() {
  local grupo q linha coluna largura separador
  local -a grupos=('1 2' '3 4') quadrantes
  DIGITOS=$((${#MAX} > 2 ? ${#MAX} : 2))
  largura=$((5 * (5 + DIGITOS)))
  ((LARGURA >= 2 * largura + 3)) || grupos=(1 2 3 4)
  for grupo in "${grupos[@]}"; do
    read -ra quadrantes <<<"$grupo"
    printf '\n'
    separador=''
    for q in "${quadrantes[@]}"; do
      printf '%s%s%-*s%s' "$separador" "$NEGRITO" "$largura" "Q$q ${NOMES[q]}: ${SOMA[q]}" "$NORMAL"
      separador=' | '
    done
    printf '\n'
    for linha in 0 1 2; do
      separador=''
      for q in "${quadrantes[@]}"; do
        printf '%s' "$separador"
        for coluna in 0 1 2 3 4; do
          celula $((CANTOS[q] + 10 * linha + coluna))
          printf '%s' "$CELULA"
        done
        separador=' | '
      done
      printf '\n'
    done
  done
  printf '\n'
  legenda
}

justificativas() {
  local g=$1 d numero abertura
  for d in ${JOGOS[g]}; do
    numero=$((10#$d))
    printf -v abertura '  %s  Q%d  %*d vezes  %5s%%  ' \
      "$d" "${QUAD[numero]}" "$DIGITOS" "${FREQ[numero]}" "${PCT[numero]/./,}"
    paragrafo "$abertura" '      ' "${MOTIVO[$g,$numero]}"
  done
}

tela_mapa() {
  cabecalho
  mapa
  titulo "SUGESTÃO: ${JOGOS[1]}"
  justificativas 1
  if ((TINTA)); then tela_comparacao; fi
  printf '\n'
  paragrafo '' '' 'Regra: a mais frequente de cada quadrante, mais as duas melhores vice-líderes. Frequência passada não muda a chance de nenhuma dezena.'
  paragrafo '' '' 'Esta sugestão só muda quando há sorteio novo. Para jogos diferentes a cada vez, use --jogos ou a opção 5 do menu.'
}

tela_ranking() {
  local grupo q i d colunas largura=26 tracos separador
  local -a grupos=('1 2 3 4') quadrantes
  DIGITOS=$((${#MAX} > 2 ? ${#MAX} : 2))
  colunas=$(((LARGURA + 3) / (largura + 3)))
  if ((colunas < 2)); then
    grupos=(1 2 3 4)
  elif ((colunas < 4)); then
    grupos=('1 2' '3 4')
  fi
  cabecalho
  for grupo in "${grupos[@]}"; do
    read -ra quadrantes <<<"$grupo"
    printf '\n'
    separador=''
    for q in "${quadrantes[@]}"; do
      printf '%s%s%-*s%s' "$separador" "$NEGRITO" "$largura" "Q$q ${NOMES[q]}: ${SOMA[q]}" "$NORMAL"
      separador=' | '
    done
    printf '\n'
    for ((i = 1; i <= 15; i++)); do
      separador=''
      for q in "${quadrantes[@]}"; do
        d=${ORDEM[(q - 1) * 15 + i]}
        celula "$d"
        tracos=''
        ((! TINTA)) || printf -v tracos '%2dt' "${TRACOS[d]}"
        printf '%s%2d. %s %6s%% %-*s' "$separador" "$i" "$CELULA" "${PCT[d]/./,}" \
          $((largura - 18 - DIGITOS)) "$tracos"
        separador=' | '
      done
      printf '\n'
    done
  done
  printf '\n'
  if ((TINTA)); then
    paragrafo 'Traços: ' '       ' '12t = 12 traços no mostrador de sete segmentos, usados só no desempate.'
  fi
  legenda
}

tela_comparacao() {
  local modo tipo g d papel q ordem saem='' entram=''
  local -a jogo=('' '')
  local -A lider=()
  for modo in 0 1; do
    while IFS=$'\t' read -r tipo g d papel _; do
      [[ $tipo == J ]] || continue
      printf -v ordem '%02d' "$d"
      jogo[modo]+="${jogo[modo]:+ }$ordem"
      [[ $papel != lider ]] || lider[$modo,${QUAD[d]}]=$ordem
    done < <(calcular "$modo" 1 0)
  done
  titulo 'COMPARAÇÃO: desempate por traços'
  if ((LARGURA >= 52)); then
    printf '  %-12s %-17s  %s\n' '' 'Sem' 'Com' 'Dezenas' "${jogo[0]}" "${jogo[1]}"
    for q in 1 2 3 4; do
      printf '  %-12s %-17s  %s\n' "Lidera o Q$q" "${lider[0,$q]}" "${lider[1,$q]}"
    done
  else
    printf '  Sem: %s\n  Com: %s\n' "${jogo[@]}"
    for q in 1 2 3 4; do
      printf '  Lidera o Q%d: %s sem, %s com\n' "$q" "${lider[0,$q]}" "${lider[1,$q]}"
    done
  fi
  if [[ ${jogo[0]} == "${jogo[1]}" ]]; then
    paragrafo '' '' 'As seis dezenas são iguais nos dois modos.'
  else
    for d in ${jogo[0]}; do [[ " ${jogo[1]} " == *" $d "* ]] || saem+=" $d"; done
    for d in ${jogo[1]}; do [[ " ${jogo[0]} " == *" $d "* ]] || entram+=" $d"; done
    printf 'Com traços, saem:%s. Entram:%s.\n' "$saem" "$entram"
  fi
  paragrafo '' '' 'Os traços são os segmentos de um mostrador digital: uma experiência visual, sem relação com o peso das bolas, que são padronizadas pela CAIXA (66 g e 50 mm).'
}

tela_probabilidade() {
  titulo 'O QUE O MAPA DIZ, E O QUE NÃO DIZ'
  paragrafo '- ' '  ' 'Cada dezena tem 6 chances em 60, ou 10%, de sair em qualquer concurso. As quentes e as frias têm a mesma chance no próximo.'
  paragrafo '- ' '  ' 'Um jogo simples acerta as seis dezenas em 1 de 50.063.860 combinações, seja qual for o jogo.'
  paragrafo '- ' '  ' "Em $TOTAL concursos, o esperado é cada dezena sair perto de $((TOTAL / 10)),$((TOTAL % 10)) vezes. Aqui elas vão de $MIN a $MAX: variar em torno do esperado é normal no acaso."
  paragrafo '- ' '  ' 'A porcentagem do mapa conta o passado; não é a chance futura.'
  paragrafo '- ' '  ' 'Escolher por quadrantes só espalha as dezenas no volante. Não aumenta a chance de ganhar.'
}

# Mostra o jogo $1 nas cores do mapa e deixa a soma das ocorrências em SOMA_JOGO.
linha_do_jogo() {
  local g=$1 d texto='' media='' decimos
  SOMA_JOGO=0
  for d in ${JOGOS[g]}; do
    texto+="${CORES[NIVEL[10#$d]]} $d${SIMBOLOS[NIVEL[10#$d]]}$NORMAL"
    SOMA_JOGO=$((SOMA_JOGO + FREQ[10#$d]))
  done
  # Média com uma casa, arredondada: soma / 6.
  decimos=$(((SOMA_JOGO * 10 + 3) / 6))
  ((LARGURA < 60)) || printf -v media '  média de %d,%d vezes' $((decimos / 10)) $((decimos % 10))
  printf '  %d) %s%s\n' "$g" "$texto" "$media"
}

tela_jogos() {
  local g
  DIGITOS=$((${#MAX} > 2 ? ${#MAX} : 2))
  titulo "JOGOS NOVOS: $QUANTOS"
  for ((g = 1; g <= QUANTOS; g++)); do
    linha_do_jogo "$g"
    if ((DETALHES)); then
      justificativas "$g"
      ((g == QUANTOS)) || printf '\n'
    fi
  done
  printf '\n'
  legenda_calor
  paragrafo '' '' 'Sorteados na hora pelo ranking: pesa mais a dezena que saiu mais vezes, com mais calor e em posição melhor no quadrante. Os traços desempatam a posição. O quadrante que mais saiu tem mais chance de entrar com duas.'
  ((GUARDADOS == 0)) || paragrafo '' '' 'Ficam no histórico para não se repetirem.'
  paragrafo '' '' "Chance de as seis saírem em um deles: $QUANTOS em 50.063.860, igual à de qualquer outra escolha."
}

tela_analise() {
  local g d soma menores senas quinas quadras melhor concurso data quentes mornas frias diferenca lado
  local maior=1 menor=1
  local -a no_quadrante somas
  local -A vistos=()
  DIGITOS=$((${#MAX} > 2 ? ${#MAX} : 2))
  cabecalho
  titulo "ANÁLISE DOS SEUS JOGOS: ${#JOGOS[@]}"
  g=0
  while IFS=$'\t' read -r soma menores senas quinas quadras melhor concurso data; do
    g=$((g + 1)) no_quadrante=(0 0 0 0 0) quentes=0 mornas=0 frias=0 somas[g]=$soma
    vistos[${JOGOS[g]}]=1
    for d in ${JOGOS[g]}; do
      d=$((10#$d))
      explicar_dezena "$g" "$d"
      no_quadrante[QUAD[d]]=$((no_quadrante[QUAD[d]] + 1))
      case ${NIVEL[d]} in
        3 | 4) quentes=$((quentes + 1)) ;;
        2) mornas=$((mornas + 1)) ;;
        *) frias=$((frias + 1)) ;;
      esac
    done
    ((soma <= somas[maior])) || maior=$g
    ((soma >= somas[menor])) || menor=$g
    # Décimos de vez entre a média do jogo e o esperado, TOTAL / 10.
    diferenca=$(((soma * 10 + 3) / 6 - TOTAL))
    lado=acima
    ((diferenca >= 0)) || lado=abaixo diferenca=$((-diferenca))
    linha_do_jogo "$g"
    justificativas "$g"
    paragrafo '  Quadrantes: ' '              ' "Q1 ${no_quadrante[1]}, Q2 ${no_quadrante[2]}, Q3 ${no_quadrante[3]}, Q4 ${no_quadrante[4]}"
    paragrafo '  Calor:      ' '              ' "quentes $quentes, mornas $mornas, frias $frias"
    paragrafo '  Média:      ' '              ' "$((diferenca / 10)),$((diferenca % 10)) $lado do esperado ($((TOTAL / 10)),$((TOTAL % 10))); mais quente que ${menores/./,}% das combinações possíveis"
    data_br "$data"
    paragrafo '  No passado: ' '              ' "sena $senas, quina $quinas, quadra $quadras em $TOTAL concursos; melhor resultado: $melhor de 6, no concurso $concurso, de $DATA_BR"
    paragrafo '  Chance:     ' '              ' 'sena 1 em 50.063.860, quina 1 em 154.518, quadra 1 em 2.332'
    printf '\n'
  done < <(avaliar_jogos)
  legenda_calor
  if ((${#JOGOS[@]} > 1)); then
    paragrafo '' '' "Mais quente: jogo $maior. Mais frio: jogo $menor. A chance de cada um no próximo concurso é a mesma."
    ((${#vistos[@]} == ${#JOGOS[@]})) || paragrafo '' '' "Há jogos iguais na lista; sem as repetições, o total é ${#vistos[@]}."
    paragrafo '' '' "Chance de as seis saírem em um deles: ${#vistos[@]} em 50.063.860."
  fi
  paragrafo '' '' 'Quente é calor 4 ou 5, morna é 3 e fria é 1 ou 2. A análise descreve o passado; não prevê o próximo sorteio.'
}

# Analisa os jogos de JOGOS com o ranking completo, desempatado por traços.
analisar_informados() {
  local -a informados=("${JOGOS[@]}")
  local g
  TINTA=1 analisar || return 1
  JOGOS=()
  for ((g = 1; g <= ${#informados[@]}; g++)); do JOGOS[g]=${informados[g - 1]}; done
  tela_analise
}

tela_historico() {
  local momento jogo
  ler_sorteados
  if [[ -z $HISTORICO ]]; then
    printf 'Nenhum jogo sorteado ainda.\n'
    return
  fi
  while IFS=$'\t' read -r momento jogo; do
    [[ $jogo ]] || continue
    data_br "$momento"
    printf '%s %s  %s\n' "$DATA_BR" "${momento:11}" "$jogo"
  done <<<"$HISTORICO"
}

imprimir_json() {
  local d g numero virgula soma lista='' completa=false tinta=false conferida=null semente=null
  ((SEMENTE == 0)) || semente=$SEMENTE
  [[ -z $CONFERIDA ]] || conferida="\"$CONFERIDA\""
  ((PREVIO == 0)) || completa=true
  ((TINTA == 0 && SEMENTE == 0)) || tinta=true
  soma=$(grep -v '^#' <<<"$BASE" | awk -F '\t' -v a="$PRIMEIRO" -v b="$FINAL" '$1 + 0 >= a && $1 + 0 <= b' | sha256sum)
  for ((d = 1; d <= 60; d++)); do lista+="${lista:+,}${FREQ[d]}"; done
  printf '{"programa":"sort-loteria","versao":"%s","data_referencia":"%s",' "$VERSAO" "$DATA"
  printf '"janela":{"inicio":"%s","fim":"%s","cobertura_completa":%s},' "$INICIO" "$DATA" "$completa"
  printf '"base":{"fonte":"%s","conferida":%s,"primeiro_concurso":%d,"ultimo_concurso":%d,"data_ultimo_concurso":"%s","concursos":%d,"sha256":"%s"},' \
    "$API" "$conferida" "$PRIMEIRO" "$FINAL" "$DATA_FINAL" "$TOTAL" "${soma%% *}"
  printf '"configuracao":{"tinta":%s,"jogos":%d,"semente":%s},' "$tinta" "$QUANTOS" "$semente"
  printf '"frequencias":[%s],"quadrantes":[%d,%d,%d,%d],"jogos":[' "$lista" "${SOMA[@]}"
  for ((g = 1; g <= QUANTOS; g++)); do
    lista='' virgula=''
    for d in ${JOGOS[g]}; do lista+="${lista:+,}$((10#$d))"; done
    ((g == 1)) || printf ','
    printf '{"dezenas":[%s],"texto":"%s","escolhas":[' "$lista" "${JOGOS[g]}"
    for d in ${JOGOS[g]}; do
      numero=$((10#$d))
      printf '%s{"dezena":%d,"quadrante":%d,"ocorrencias":%d,"percentual":%s,"calor":%d,"posicao":%d,"tracos":%d,"papel":"%s","motivo":"%s"}' \
        "$virgula" "$numero" "${QUAD[numero]}" "${FREQ[numero]}" "${PCT[numero]}" "$((NIVEL[numero] + 1))" "${POSICAO[numero]}" "${TRACOS[numero]}" \
        "${PAPEL[$g,$numero]}" "${MOTIVO[$g,$numero]}"
      virgula=,
    done
    printf ']}'
  done
  printf ']}\n'
}

# --- Menu ---

encerrar_menu() {
  printf '\nAté logo!\n'
  exit "${1:-0}"
}

menu() {
  local opcao estado
  trap 'encerrar_menu 130' INT
  analisar || exit 1
  preparar_tela
  cabecalho
  while true; do
    estado=desligado
    ((! TINTA)) || estado=ligado
    preparar_tela
    titulo 'MENU'
    printf '  1  Mapa e sugestão\n  2  Ranking por quadrante\n  3  Entenda as probabilidades\n'
    printf '  4  Desempate por traços (%s)\n  5  Sortear cinco jogos novos\n' "$estado"
    printf '  6  Jogos já sorteados\n  7  Analisar os meus jogos\n  8  Atualizar a base pela CAIXA\n  0  Sair\n'
    read -rp 'Escolha uma opção: ' opcao || encerrar_menu
    preparar_tela
    printf '\n'
    case ${opcao//[[:space:]]/} in
      1) tela_mapa ;;
      2) tela_ranking ;;
      3) tela_probabilidade ;;
      4)
        TINTA=$((1 - TINTA))
        analisar || exit 1
        if ((TINTA)); then
          printf 'Desempate por traços ligado.\n'
        else
          printf 'Desempate por traços desligado.\n'
        fi
        tela_comparacao
        ;;
      5)
        sortear_jogos 5 || exit 1
        tela_jogos
        SEMENTE=0 QUANTOS=1
        analisar || exit 1
        ;;
      6) tela_historico ;;
      7)
        printf 'Digite ou cole os jogos, seis dezenas por linha. Uma linha vazia termina.\n'
        if ler_jogos; then
          printf '\n'
          analisar_informados || exit 1
        fi
        # A leitura troca JOGOS mesmo quando recusa a lista; o mapa mostra a sugestão fixa.
        analisar || exit 1
        ;;
      8)
        printf 'Consultando a CAIXA...\n'
        if atualizar_base; then
          carregar_base
          analisar || exit 1
          printf '\n'
          cabecalho
        fi
        ;;
      0) encerrar_menu ;;
      *)
        printf 'Opção inválida. Digite um número de 0 a 8.\n'
        continue
        ;;
    esac
    printf '\n'
    read -rp 'Pressione Enter para voltar ao menu. ' _ || encerrar_menu
  done
}

# --- Início ---

escolher_comando() {
  [[ -z $COMANDO ]] || erro_de_uso "escolha só um comando: --$COMANDO ou --$1."
  COMANDO=$1
}

principal() {
  local alvo='' quantidade='' so_analise=''
  shopt -s extglob
  FUSO=America/Sao_Paulo
  # Sem o banco de fusos, o Bash usaria UTC em silêncio.
  [[ -e /usr/share/zoneinfo/$FUSO ]] || FUSO='<-03>3'
  TZ=$FUSO printf -v HOJE '%(%Y-%m-%d)T' -1
  COMANDO='' DATA=$HOJE TINTA=0 COR=1 JSON=0 QUANTOS=1 SEMENTE=0 GUARDADOS=0 DETALHES=0
  while (($#)); do
    case $1 in
      --mapa | --ranking | --jogo | --historico | --atualizar | --ajuda | --versao) escolher_comando "${1#--}" ;;
      -h | --help) escolher_comando ajuda ;;
      --jogos)
        escolher_comando jogos
        [[ ${2-} == [1-7] ]] || erro_de_uso '--jogos pede uma quantidade de 1 a 7.'
        quantidade=$2
        shift
        ;;
      --analisar)
        escolher_comando analisar
        if [[ ${2-} && $2 != --* ]]; then
          alvo=$2
          shift
        fi
        ;;
      --corrigir)
        escolher_comando corrigir
        [[ ${2-} == [1-9]*([0-9]) && ${#2} -le 6 ]] || erro_de_uso '--corrigir pede o número de um concurso.'
        alvo=$2
        shift
        ;;
      --data)
        data_valida "${2-}" || erro_de_uso '--data pede uma data real no formato AAAA-MM-DD, como 2026-12-31.'
        DATA=$2 so_analise=$1
        shift
        ;;
      --semente)
        [[ ${2-} == [1-9]*([0-9]) && ${#2} -le 10 && $2 -lt 2147483647 ]] || erro_de_uso '--semente pede um número de 1 a 2147483646.'
        SEMENTE=$2
        shift
        ;;
      --detalhes) DETALHES=1 ;;
      --tinta) TINTA=1 so_analise=$1 ;;
      --json) JSON=1 so_analise=$1 ;;
      --sem-cor) COR=0 ;;
      *) erro_de_uso "não conheço a opção $1." ;;
    esac
    shift
  done

  if [[ $so_analise && $COMANDO == @(atualizar|corrigir|historico|ajuda|versao) ]]; then
    erro_de_uso "$so_analise não se aplica a --$COMANDO."
  fi
  if ((SEMENTE)) && [[ $COMANDO != jogos ]]; then
    erro_de_uso '--semente só se aplica a --jogos.'
  fi
  if ((DETALHES)) && [[ $COMANDO != jogos || $JSON == 1 ]]; then
    erro_de_uso '--detalhes só se aplica a --jogos, sem --json.'
  fi
  if ((TINTA)) && [[ $COMANDO == jogos ]]; then
    erro_de_uso '--jogos já considera os traços; tire --tinta.'
  fi
  if [[ $COMANDO == analisar ]] && ((TINTA || JSON)); then
    erro_de_uso '--analisar não aceita --json nem --tinta; os traços já aparecem na análise.'
  fi
  case $COMANDO in
    historico)
      tela_historico
      return
      ;;
    ajuda)
      mostrar_ajuda
      return
      ;;
    versao)
      printf 'sort-loteria %s\n' "$VERSAO"
      return
      ;;
    atualizar | corrigir)
      atualizar_base "$alvo"
      return
      ;;
  esac

  definir_janela
  carregar_base
  if [[ $DATA > $HOJE ]]; then
    aviso 'a data pedida está no futuro; só entram os concursos já realizados.'
  fi
  if [[ -z $COMANDO && $JSON == 0 && -t 0 && -t 1 ]]; then
    menu
  fi
  if [[ $COMANDO == analisar ]]; then
    if [[ $alvo ]]; then
      if [[ ! -r $alvo || -d $alvo ]]; then
        erro "não foi possível ler o arquivo $alvo."
        return 1
      fi
      ler_jogos <"$alvo" || return
    else
      [[ ! -t 0 ]] || printf 'Digite ou cole os jogos, seis dezenas por linha. Uma linha vazia termina.\n' >&2
      ler_jogos || return
    fi
    preparar_tela
    analisar_informados
    return
  fi
  if [[ $COMANDO == jogos ]] && ((SEMENTE == 0)); then
    sortear_jogos "$quantidade" || return 1
  else
    QUANTOS=${quantidade:-1}
    analisar || return 1
  fi
  if ((PREVIO == 0)) && { ((JSON)) || [[ $COMANDO == jogo* ]]; }; then
    data_br "$DATA_PRIMEIRO"
    aviso "cobertura parcial: a base só começa em $DATA_BR."
  fi
  if ((JSON)); then
    imprimir_json
    return
  fi
  preparar_tela
  case $COMANDO in
    '' | mapa) tela_mapa ;;
    ranking) tela_ranking ;;
    jogo) printf '%s\n' "${JOGOS[1]}" ;;
    jogos)
      if ((DETALHES)); then
        tela_jogos
      else
        printf '%s\n' "${JOGOS[@]}"
      fi
      ;;
  esac
}

# --- Dados: concurso, data de apuração e seis dezenas, separados por tabulação ---

base_embutida() {
  cat <<'FIM_DA_BASE'
# Mega-Sena: concurso, data de apuração, seis dezenas
# origem: https://servicebus2.caixa.gov.br/portaldeloterias/api/megasena
# conferida: 2026-12-31
2440	2021-12-31	12	15	23	32	33	46
2441	2022-01-05	9	41	42	46	47	54
2442	2022-01-08	2	7	9	25	41	49
2443	2022-01-12	1	5	12	13	17	31
2444	2022-01-15	15	17	20	35	37	43
2445	2022-01-19	11	25	32	37	47	56
2446	2022-01-22	1	13	27	41	51	58
2447	2022-01-25	13	19	29	42	49	52
2448	2022-01-27	18	30	32	35	40	48
2449	2022-01-29	14	20	21	31	49	52
2450	2022-02-02	2	6	11	15	17	39
2451	2022-02-05	13	26	31	46	51	60
2452	2022-02-09	8	10	51	56	57	58
2453	2022-02-12	10	14	15	24	34	44
2454	2022-02-16	9	14	22	24	44	47
2455	2022-02-19	21	38	50	53	56	59
2456	2022-02-22	28	34	40	41	52	55
2457	2022-02-24	10	19	46	47	49	50
2458	2022-02-26	15	40	44	45	47	51
2459	2022-03-03	15	24	33	49	53	59
2460	2022-03-05	16	17	18	28	35	47
2461	2022-03-09	8	11	16	21	32	37
2462	2022-03-12	3	16	23	41	45	57
2463	2022-03-16	11	16	31	37	42	51
2464	2022-03-19	2	7	24	43	52	56
2465	2022-03-23	3	8	23	29	53	54
2466	2022-03-26	2	3	13	20	53	54
2467	2022-03-30	1	10	19	34	35	45
2468	2022-04-02	22	35	41	42	53	57
2469	2022-04-06	5	28	30	38	52	55
2470	2022-04-09	8	33	40	42	48	51
2471	2022-04-13	8	23	29	30	36	55
2472	2022-04-16	5	13	18	23	35	36
2473	2022-04-20	15	18	28	42	55	60
2474	2022-04-23	22	30	38	39	49	56
2475	2022-04-26	1	40	44	45	58	60
2476	2022-04-28	2	7	32	46	49	55
2477	2022-04-30	20	33	37	38	49	50
2478	2022-05-04	2	17	23	28	39	46
2479	2022-05-07	10	15	17	20	21	35
2480	2022-05-11	4	6	9	31	50	56
2481	2022-05-14	1	8	21	27	36	37
2482	2022-05-18	1	32	35	44	45	57
2483	2022-05-21	20	34	38	40	49	54
2484	2022-05-25	11	14	36	41	54	59
2485	2022-05-28	5	12	32	38	47	60
2486	2022-05-31	8	9	17	19	33	56
2487	2022-06-02	23	36	42	48	54	58
2488	2022-06-04	17	31	34	40	56	57
2489	2022-06-08	3	10	13	25	41	42
2490	2022-06-11	11	16	17	41	46	59
2491	2022-06-15	22	29	38	43	48	53
2492	2022-06-18	10	30	31	33	42	52
2493	2022-06-22	4	9	37	43	44	56
2494	2022-06-25	1	4	10	22	53	54
2495	2022-06-28	8	12	14	30	33	41
2496	2022-06-30	7	26	31	38	46	58
2497	2022-07-02	5	14	23	46	48	52
2498	2022-07-06	9	12	26	29	46	47
2499	2022-07-09	11	19	38	47	56	59
2500	2022-07-13	5	16	25	32	39	55
2501	2022-07-16	11	27	32	40	58	59
2502	2022-07-20	16	20	21	39	44	55
2503	2022-07-23	3	14	16	38	43	45
2504	2022-07-27	14	33	41	42	44	55
2505	2022-07-30	3	5	19	26	43	51
2506	2022-08-02	21	22	29	34	40	44
2507	2022-08-04	4	6	12	34	35	53
2508	2022-08-06	41	45	48	51	53	58
2509	2022-08-10	8	37	39	50	59	60
2510	2022-08-13	8	13	25	32	44	57
2511	2022-08-17	4	10	15	39	41	49
2512	2022-08-20	7	10	34	47	49	52
2513	2022-08-24	13	19	21	35	46	50
2514	2022-08-27	5	15	24	34	45	52
2515	2022-08-31	3	12	19	41	45	54
2516	2022-09-03	8	17	49	51	52	53
2517	2022-09-08	1	5	6	16	22	39
2518	2022-09-10	3	22	23	44	53	60
2519	2022-09-13	3	8	20	36	38	57
2520	2022-09-15	2	17	22	41	58	60
2521	2022-09-17	23	28	33	38	55	59
2522	2022-09-21	4	5	25	32	39	40
2523	2022-09-24	1	10	27	36	37	45
2524	2022-09-28	3	20	22	37	41	43
2525	2022-10-01	4	13	21	26	47	51
2526	2022-10-05	2	16	24	38	43	59
2527	2022-10-08	8	19	29	38	48	56
2528	2022-10-13	4	15	22	53	56	60
2529	2022-10-15	3	5	32	56	57	59
2530	2022-10-18	14	17	18	28	30	44
2531	2022-10-20	1	5	18	49	55	56
2532	2022-10-22	10	14	17	18	23	30
2533	2022-10-26	17	18	20	37	45	53
2534	2022-10-29	28	36	39	44	56	60
2535	2022-11-03	1	3	24	37	51	56
2536	2022-11-05	9	22	27	30	33	45
2537	2022-11-09	12	24	26	31	37	48
2538	2022-11-12	6	15	19	20	33	52
2539	2022-11-16	1	23	32	33	36	59
2540	2022-11-19	2	8	28	34	41	49
2541	2022-11-22	10	28	45	47	57	59
2542	2022-11-24	12	20	22	25	26	55
2543	2022-11-26	2	5	27	30	46	53
2544	2022-11-30	25	38	45	53	55	56
2545	2022-12-03	20	23	32	36	39	57
2546	2022-12-07	3	23	28	34	38	48
2547	2022-12-10	10	25	31	37	38	57
2548	2022-12-14	9	15	23	25	29	30
2549	2022-12-17	1	6	10	30	33	35
2550	2022-12-31	4	5	10	34	58	59
2551	2023-01-04	1	25	29	43	46	48
2552	2023-01-07	5	24	25	33	38	41
2553	2023-01-10	13	15	53	54	55	58
2554	2023-01-12	19	25	43	44	48	49
2555	2023-01-14	3	20	45	52	53	58
2556	2023-01-18	2	6	10	14	34	56
2557	2023-01-21	3	13	16	25	27	33
2558	2023-01-25	2	10	18	25	34	44
2559	2023-01-28	9	12	20	30	32	35
2560	2023-02-01	4	5	17	20	48	52
2561	2023-02-04	19	22	37	44	51	56
2562	2023-02-08	6	12	32	44	51	57
2563	2023-02-11	5	9	14	30	38	50
2564	2023-02-14	7	8	14	19	32	45
2565	2023-02-16	9	13	25	39	46	54
2566	2023-02-18	11	23	45	53	57	59
2567	2023-02-23	10	11	19	33	58	60
2568	2023-02-25	16	22	29	35	38	49
2569	2023-03-01	6	7	25	28	31	52
2570	2023-03-04	8	18	26	27	47	50
2571	2023-03-08	9	18	33	38	41	51
2572	2023-03-11	3	7	15	22	24	50
2573	2023-03-14	6	26	32	35	37	49
2574	2023-03-16	12	17	43	44	48	60
2575	2023-03-18	4	12	14	41	46	53
2576	2023-03-22	29	32	33	35	38	43
2577	2023-03-25	12	18	22	31	44	50
2578	2023-03-29	37	39	47	50	59	60
2579	2023-04-01	5	10	26	35	38	44
2580	2023-04-05	3	4	13	29	36	43
2581	2023-04-08	14	17	32	36	39	60
2582	2023-04-12	10	14	17	19	21	34
2583	2023-04-15	2	20	27	30	52	59
2584	2023-04-19	1	5	12	36	53	55
2585	2023-04-22	14	26	34	36	43	59
2586	2023-04-26	10	18	41	49	53	59
2587	2023-04-29	5	10	11	22	23	37
2588	2023-05-03	9	13	22	31	57	58
2589	2023-05-06	1	15	16	25	32	36
2590	2023-05-09	2	12	28	36	43	48
2591	2023-05-11	10	11	21	23	28	30
2592	2023-05-13	15	17	28	34	35	51
2593	2023-05-17	10	14	17	25	32	39
2594	2023-05-20	7	26	32	35	49	55
2595	2023-05-24	1	13	34	39	50	52
2596	2023-05-27	34	35	39	47	51	56
2597	2023-05-31	14	26	34	54	56	58
2598	2023-06-03	7	14	24	53	58	60
2599	2023-06-07	23	28	34	43	47	60
2600	2023-06-10	4	18	37	38	46	60
2601	2023-06-14	3	8	34	40	44	55
2602	2023-06-17	11	14	16	30	32	46
2603	2023-06-21	3	7	13	29	52	56
2604	2023-06-24	16	17	19	22	46	57
2605	2023-06-27	5	11	26	35	46	54
2606	2023-06-29	2	10	16	32	45	49
2607	2023-07-01	7	11	25	51	57	60
2608	2023-07-05	7	13	17	24	29	52
2609	2023-07-08	3	21	27	32	35	60
2610	2023-07-12	10	23	34	53	55	57
2611	2023-07-15	4	12	18	21	25	49
2612	2023-07-19	20	27	34	44	50	54
2613	2023-07-22	14	26	40	42	46	52
2614	2023-07-25	3	8	13	14	19	25
2615	2023-07-27	5	7	22	23	41	59
2616	2023-07-29	6	16	23	35	38	49
2617	2023-08-02	3	14	36	42	43	44
2618	2023-08-05	6	17	29	35	45	48
2619	2023-08-09	5	36	39	41	44	50
2620	2023-08-12	4	6	13	21	26	28
2621	2023-08-16	6	9	14	16	42	47
2622	2023-08-19	9	19	22	24	50	60
2623	2023-08-22	10	15	20	35	37	59
2624	2023-08-24	5	31	37	47	52	58
2625	2023-08-26	9	10	35	44	55	58
2626	2023-08-29	1	9	13	16	52	59
2627	2023-08-31	13	25	31	43	57	58
2628	2023-09-02	5	14	32	40	53	54
2629	2023-09-05	11	32	35	40	41	48
2630	2023-09-09	14	18	22	26	31	38
2631	2023-09-12	14	26	36	39	50	53
2632	2023-09-14	5	10	27	38	56	57
2633	2023-09-16	2	23	25	33	45	54
2634	2023-09-19	8	27	28	32	48	56
2635	2023-09-21	6	11	29	37	56	58
2636	2023-09-23	5	16	38	42	43	48
2637	2023-09-26	1	2	10	32	34	59
2638	2023-09-28	9	30	34	44	54	55
2639	2023-09-30	2	8	11	22	48	49
2640	2023-10-03	4	8	10	27	28	32
2641	2023-10-05	9	24	34	39	45	50
2642	2023-10-07	8	13	31	33	49	50
2643	2023-10-10	2	10	29	31	56	59
2644	2023-10-14	4	17	22	28	30	49
2645	2023-10-17	8	22	34	42	51	59
2646	2023-10-19	18	28	30	39	41	58
2647	2023-10-21	9	33	39	43	50	54
2648	2023-10-24	20	44	45	46	56	59
2649	2023-10-26	6	11	26	32	46	56
2650	2023-10-28	9	18	29	37	39	58
2651	2023-11-01	6	23	35	36	37	59
2652	2023-11-04	13	23	26	29	45	59
2653	2023-11-07	14	32	41	43	48	60
2654	2023-11-09	11	17	23	36	47	51
2655	2023-11-11	10	23	30	31	49	56
2656	2023-11-14	20	24	27	46	57	58
2657	2023-11-18	7	27	32	33	36	53
2658	2023-11-21	5	13	39	51	58	60
2659	2023-11-23	11	36	46	53	55	60
2660	2023-11-25	6	12	13	20	38	60
2661	2023-11-28	6	30	35	38	41	56
2662	2023-11-30	17	20	31	34	40	42
2663	2023-12-02	7	11	27	41	56	59
2664	2023-12-05	12	15	17	30	40	52
2665	2023-12-07	3	14	21	22	37	39
2666	2023-12-09	5	25	29	30	43	47
2667	2023-12-12	1	4	8	21	46	51
2668	2023-12-14	1	27	30	41	46	57
2669	2023-12-16	4	7	16	35	46	54
2670	2023-12-31	21	24	33	41	48	56
2671	2024-01-04	16	19	43	53	57	58
2672	2024-01-06	10	13	20	40	43	56
2673	2024-01-09	4	27	35	45	52	56
2674	2024-01-11	8	14	15	21	23	46
2675	2024-01-13	1	26	31	34	42	45
2676	2024-01-16	4	6	14	19	22	29
2677	2024-01-18	3	7	32	34	42	54
2678	2024-01-20	10	13	16	18	37	54
2679	2024-01-23	7	18	20	26	38	51
2680	2024-01-25	3	11	42	45	46	57
2681	2024-01-27	10	20	30	42	47	53
2682	2024-01-30	4	17	29	30	52	58
2683	2024-02-01	1	3	23	27	47	57
2684	2024-02-03	17	26	45	46	48	53
2685	2024-02-06	9	16	31	46	47	51
2686	2024-02-08	6	12	20	41	43	59
2687	2024-02-10	2	4	24	30	34	50
2688	2024-02-15	12	17	33	41	46	54
2689	2024-02-17	9	16	20	47	48	52
2690	2024-02-20	9	28	33	43	45	55
2691	2024-02-22	13	15	28	37	40	57
2692	2024-02-24	9	33	45	55	56	59
2693	2024-02-27	11	29	44	45	46	50
2694	2024-02-29	7	20	22	29	41	58
2695	2024-03-02	15	17	32	33	34	40
2696	2024-03-05	4	13	18	39	55	59
2697	2024-03-07	10	11	13	25	27	42
2698	2024-03-09	2	18	19	35	45	60
2699	2024-03-12	9	23	31	49	54	58
2700	2024-03-14	1	11	19	20	28	48
2701	2024-03-16	6	15	18	31	32	47
2702	2024-03-19	6	13	20	34	40	46
2703	2024-03-21	3	7	11	35	38	56
2704	2024-03-23	3	7	10	25	31	52
2705	2024-03-26	2	16	22	27	35	47
2706	2024-03-30	10	11	17	24	30	45
2707	2024-04-02	7	9	11	39	54	57
2708	2024-04-04	10	11	12	19	23	28
2709	2024-04-06	12	22	23	24	47	53
2710	2024-04-09	5	6	25	42	44	50
2711	2024-04-11	14	36	38	46	55	60
2712	2024-04-13	7	15	19	35	40	42
2713	2024-04-16	9	23	25	26	35	58
2714	2024-04-18	16	17	42	45	52	57
2715	2024-04-20	7	19	25	46	50	53
2716	2024-04-23	5	20	27	28	48	49
2717	2024-04-25	6	22	34	36	44	50
2718	2024-04-27	6	30	34	41	46	59
2719	2024-04-30	16	25	27	30	42	48
2720	2024-05-04	8	15	16	23	42	43
2721	2024-05-07	9	10	11	25	46	48
2722	2024-05-09	19	23	25	36	44	46
2723	2024-05-11	6	12	19	28	50	60
2724	2024-05-14	11	21	24	26	42	54
2725	2024-05-16	2	10	32	33	38	47
2726	2024-05-18	27	45	49	53	55	59
2727	2024-05-21	4	32	39	48	51	57
2728	2024-05-23	2	9	11	25	43	51
2729	2024-05-25	20	27	41	47	53	54
2730	2024-05-28	7	24	29	41	46	60
2731	2024-06-01	4	12	32	45	49	58
2732	2024-06-04	1	3	16	18	49	60
2733	2024-06-06	14	20	21	39	44	56
2734	2024-06-08	21	27	35	48	59	60
2735	2024-06-11	5	33	46	47	53	59
2736	2024-06-13	11	17	24	26	35	43
2737	2024-06-15	16	20	30	34	37	45
2738	2024-06-18	2	19	25	44	46	60
2739	2024-06-20	19	25	37	45	47	53
2740	2024-06-22	13	16	17	34	41	47
2741	2024-06-25	1	33	35	39	42	56
2742	2024-06-27	2	11	25	32	37	57
2743	2024-06-29	13	25	27	30	37	53
2744	2024-07-02	10	25	26	33	34	38
2745	2024-07-04	2	5	7	11	52	57
2746	2024-07-06	22	27	30	43	51	56
2747	2024-07-10	14	17	24	28	36	45
2748	2024-07-13	19	32	43	46	50	52
2749	2024-07-16	8	25	27	38	43	44
2750	2024-07-18	7	11	12	19	36	52
2751	2024-07-20	4	13	18	42	52	53
2752	2024-07-23	4	15	24	40	44	47
2753	2024-07-25	6	26	31	46	52	55
2754	2024-07-27	10	14	44	55	56	58
2755	2024-07-30	7	13	17	33	41	58
2756	2024-08-01	1	6	13	18	43	46
2757	2024-08-03	1	21	37	40	51	54
2758	2024-08-06	19	35	36	37	41	60
2759	2024-08-08	3	10	38	40	48	59
2760	2024-08-10	8	11	19	39	47	48
2761	2024-08-13	3	22	34	44	49	57
2762	2024-08-15	1	17	30	40	48	50
2763	2024-08-17	15	16	19	43	44	49
2764	2024-08-20	20	31	34	38	42	51
2765	2024-08-22	8	12	34	39	43	47
2766	2024-08-24	9	10	34	36	38	44
2767	2024-08-27	14	21	42	47	50	59
2768	2024-08-29	2	12	18	28	32	33
2769	2024-08-31	10	16	35	46	49	60
2770	2024-09-03	21	28	37	44	50	60
2771	2024-09-06	7	13	14	33	38	50
2772	2024-09-10	1	12	33	41	53	56
2773	2024-09-12	19	23	32	34	38	57
2774	2024-09-14	6	16	22	24	38	50
2775	2024-09-17	1	4	14	26	44	51
2776	2024-09-19	5	17	22	37	51	52
2777	2024-09-21	2	13	21	38	42	52
2778	2024-09-24	20	33	34	40	43	57
2779	2024-09-26	14	19	32	44	51	54
2780	2024-09-28	7	9	10	14	46	53
2781	2024-10-01	10	31	35	45	50	55
2782	2024-10-03	6	11	16	25	28	45
2783	2024-10-05	7	30	38	39	43	54
2784	2024-10-08	27	30	35	44	57	59
2785	2024-10-11	20	27	48	50	57	59
2786	2024-10-16	6	11	17	20	40	51
2787	2024-10-19	8	10	23	34	36	50
2788	2024-10-22	23	37	39	47	52	56
2789	2024-10-24	3	17	18	19	20	55
2790	2024-10-26	29	32	40	42	49	58
2791	2024-10-29	2	3	11	25	37	43
2792	2024-11-01	16	22	33	34	49	59
2793	2024-11-05	7	9	25	37	57	59
2794	2024-11-07	3	9	14	20	28	52
2795	2024-11-09	13	16	33	43	46	55
2796	2024-11-13	3	6	14	33	55	58
2797	2024-11-16	1	3	15	25	45	52
2798	2024-11-19	3	9	18	54	59	60
2799	2024-11-23	1	31	38	40	45	60
2800	2024-11-26	1	13	19	46	50	57
2801	2024-11-28	25	27	33	46	48	56
2802	2024-11-30	17	21	26	28	32	60
2803	2024-12-03	1	20	32	43	57	59
2804	2024-12-05	14	24	25	31	33	60
2805	2024-12-07	1	6	24	47	55	58
2806	2024-12-10	5	11	13	33	45	46
2807	2024-12-12	8	25	49	52	55	56
2808	2024-12-14	10	24	33	35	41	46
2809	2024-12-17	2	4	15	28	34	39
2810	2024-12-31	1	17	19	29	50	57
2811	2025-01-04	8	27	36	37	39	45
2812	2025-01-07	15	18	27	31	39	42
2813	2025-01-09	10	21	32	38	51	58
2814	2025-01-11	11	17	19	26	49	54
2815	2025-01-14	5	20	28	38	50	53
2816	2025-01-16	4	17	19	20	40	48
2817	2025-01-18	24	30	43	46	55	60
2818	2025-01-21	7	10	12	15	25	47
2819	2025-01-23	11	12	39	43	46	50
2820	2025-01-25	6	15	19	25	32	42
2821	2025-01-28	14	22	30	33	44	45
2822	2025-01-30	29	39	46	47	53	56
2823	2025-02-01	7	15	21	37	57	60
2824	2025-02-04	4	16	34	43	54	57
2825	2025-02-06	2	38	50	54	58	59
2826	2025-02-08	6	10	20	54	58	60
2827	2025-02-11	1	11	13	27	45	59
2828	2025-02-13	15	21	25	55	58	59
2829	2025-02-15	13	22	38	46	51	56
2830	2025-02-18	1	28	34	36	51	52
2831	2025-02-20	2	9	32	38	48	55
2832	2025-02-22	2	12	18	21	24	37
2833	2025-02-25	1	3	13	16	36	56
2834	2025-02-27	5	8	11	15	39	47
2835	2025-03-01	9	24	27	36	43	54
2836	2025-03-06	1	6	10	30	42	50
2837	2025-03-08	3	14	34	35	42	50
2838	2025-03-11	4	7	29	32	36	53
2839	2025-03-13	27	30	37	40	46	47
2840	2025-03-15	1	33	39	49	57	60
2841	2025-03-18	4	5	12	34	36	48
2842	2025-03-20	4	8	49	51	52	55
2843	2025-03-22	1	37	39	40	43	59
2844	2025-03-25	7	20	31	54	55	58
2845	2025-03-27	10	31	40	52	54	56
2846	2025-03-29	1	12	16	17	25	57
2847	2025-04-01	3	5	22	35	53	56
2848	2025-04-03	5	14	19	29	30	54
2849	2025-04-05	13	19	25	29	31	43
2850	2025-04-08	1	2	15	26	43	50
2851	2025-04-10	5	6	17	37	43	54
2852	2025-04-12	6	22	24	49	53	56
2853	2025-04-15	4	18	23	48	53	56
2854	2025-04-19	2	13	16	31	44	55
2855	2025-04-24	12	16	24	31	51	55
2856	2025-04-26	3	5	10	27	38	48
2857	2025-04-29	2	18	28	38	41	50
2858	2025-05-03	8	18	27	28	48	52
2859	2025-05-06	7	8	15	17	20	51
2860	2025-05-08	2	5	17	24	38	57
2861	2025-05-10	2	21	27	46	51	53
2862	2025-05-13	2	4	14	18	22	44
2863	2025-05-15	5	23	32	34	47	56
2864	2025-05-17	5	6	15	17	31	53
2865	2025-05-20	2	25	30	39	47	51
2866	2025-05-22	1	12	17	19	36	60
2867	2025-05-24	5	9	15	24	25	60
2868	2025-05-27	10	19	22	26	38	51
2869	2025-05-29	2	10	13	40	41	53
2870	2025-05-31	6	13	15	19	32	60
2871	2025-06-03	4	19	38	43	48	55
2872	2025-06-05	8	23	32	34	35	57
2873	2025-06-07	4	5	17	27	52	56
2874	2025-06-10	4	5	9	17	49	53
2875	2025-06-12	6	15	31	38	40	49
2876	2025-06-14	9	31	32	40	45	55
2877	2025-06-17	3	5	15	37	54	57
2878	2025-06-21	15	16	43	46	47	51
2879	2025-06-24	11	20	29	47	52	56
2880	2025-06-26	8	14	15	33	34	54
2881	2025-06-28	11	13	16	34	35	39
2882	2025-07-01	11	15	19	23	49	51
2883	2025-07-03	1	40	43	56	57	60
2884	2025-07-05	5	31	34	37	52	56
2885	2025-07-08	10	25	28	36	37	56
2886	2025-07-10	2	13	19	20	55	59
2887	2025-07-12	14	29	30	50	53	57
2888	2025-07-15	3	9	15	27	39	59
2889	2025-07-17	13	16	36	39	40	55
2890	2025-07-19	15	16	18	32	35	54
2891	2025-07-22	19	24	26	34	35	54
2892	2025-07-24	14	24	36	44	46	54
2893	2025-07-26	10	40	41	45	48	50
2894	2025-07-29	5	21	24	25	29	49
2895	2025-07-31	9	11	44	51	52	56
2896	2025-08-02	8	9	12	16	43	53
2897	2025-08-05	1	6	24	27	28	57
2898	2025-08-07	14	23	30	32	38	48
2899	2025-08-09	10	22	28	42	44	51
2900	2025-08-12	33	50	54	55	59	60
2901	2025-08-14	2	20	28	38	44	47
2902	2025-08-16	8	21	22	42	45	48
2903	2025-08-19	20	24	27	46	50	54
2904	2025-08-21	2	37	38	46	52	55
2905	2025-08-23	4	17	18	26	43	52
2906	2025-08-26	17	33	37	41	46	49
2907	2025-08-28	30	33	42	44	52	56
2908	2025-08-30	20	35	36	37	38	50
2909	2025-09-02	8	21	31	41	53	58
2910	2025-09-04	3	4	11	15	28	29
2911	2025-09-06	23	27	32	54	56	59
2912	2025-09-09	9	25	37	41	51	59
2913	2025-09-11	17	21	34	52	55	60
2914	2025-09-13	18	25	35	40	46	47
2915	2025-09-16	10	11	15	38	52	60
2916	2025-09-18	5	11	16	27	40	45
2917	2025-09-20	6	19	38	41	46	57
2918	2025-09-23	11	27	31	41	48	54
2919	2025-09-25	3	26	28	37	42	53
2920	2025-09-27	8	12	16	19	31	58
2921	2025-09-30	9	12	14	16	26	36
2922	2025-10-02	4	23	30	39	40	41
2923	2025-10-04	18	27	32	39	55	56
2924	2025-10-07	10	19	30	40	48	54
2925	2025-10-09	7	9	12	13	24	27
2926	2025-10-11	3	4	14	35	45	49
2927	2025-10-14	11	27	34	55	56	58
2928	2025-10-16	14	24	29	32	46	48
2929	2025-10-18	3	7	8	34	35	51
2930	2025-10-21	1	11	13	14	36	45
2931	2025-10-23	4	19	23	36	47	52
2932	2025-10-25	4	13	25	36	40	53
2933	2025-10-28	1	18	22	42	48	50
2934	2025-10-30	9	17	23	26	33	59
2935	2025-11-01	9	18	28	34	38	57
2936	2025-11-04	4	7	9	15	29	32
2937	2025-11-06	12	17	26	34	44	52
2938	2025-11-08	10	14	15	35	44	56
2939	2025-11-11	22	31	33	37	42	49
2940	2025-11-14	7	8	9	13	22	53
2941	2025-11-18	14	30	33	35	48	51
2942	2025-11-22	12	30	40	46	54	60
2943	2025-11-25	8	29	30	36	39	60
2944	2025-11-27	8	15	23	39	40	59
2945	2025-11-29	1	2	3	7	27	33
2946	2025-12-02	4	13	17	21	49	54
2947	2025-12-04	4	10	15	37	39	44
2948	2025-12-06	6	24	37	52	53	58
2949	2025-12-09	4	6	11	38	49	54
2950	2025-12-11	21	23	42	49	50	60
2951	2025-12-13	5	8	30	31	37	45
2952	2025-12-16	1	20	45	48	51	58
2953	2025-12-18	5	10	24	25	47	54
2954	2025-12-20	1	9	37	39	42	44
2955	2026-01-01	9	13	21	32	33	59
2956	2026-01-06	10	18	21	24	43	47
2957	2026-01-08	19	28	36	37	48	52
2958	2026-01-10	7	9	14	35	42	49
2959	2026-01-13	18	26	35	41	44	45
2960	2026-01-15	3	13	15	16	46	47
2961	2026-01-17	10	13	55	56	59	60
2962	2026-01-20	6	29	33	38	53	56
2963	2026-01-22	6	20	34	44	53	57
2964	2026-01-24	3	9	15	17	30	60
2965	2026-01-27	1	20	22	23	35	57
2966	2026-01-29	6	7	9	43	44	53
2967	2026-01-31	1	6	38	47	56	60
2968	2026-02-03	10	11	22	26	36	46
2969	2026-02-05	1	2	5	14	18	32
2970	2026-02-07	22	32	37	41	42	59
2971	2026-02-10	1	27	39	40	46	56
2972	2026-02-12	9	10	15	46	49	51
2973	2026-02-14	16	24	27	31	45	46
2974	2026-02-19	3	10	12	19	37	40
2975	2026-02-21	7	10	17	35	44	46
2976	2026-02-24	7	9	10	21	28	43
2977	2026-02-26	8	19	27	32	38	52
2978	2026-02-28	6	9	13	20	42	50
2979	2026-03-03	18	27	37	43	47	53
2980	2026-03-05	3	14	27	33	43	45
2981	2026-03-07	15	22	27	32	50	58
2982	2026-03-10	2	35	41	46	49	58
2983	2026-03-12	3	15	30	32	40	52
2984	2026-03-14	6	11	15	28	42	60
2985	2026-03-17	6	8	21	32	41	60
2986	2026-03-19	1	5	13	26	41	53
2987	2026-03-21	16	17	20	28	46	47
2988	2026-03-24	21	23	28	36	57	58
2989	2026-03-26	6	14	28	31	56	59
2990	2026-03-28	6	14	18	29	30	44
2991	2026-03-31	4	14	19	23	36	53
2992	2026-04-04	4	17	23	33	36	49
2993	2026-04-07	3	15	31	42	43	51
2994	2026-04-09	1	10	23	31	40	55
2995	2026-04-11	8	29	42	49	50	58
2996	2026-04-14	7	9	27	38	49	52
2997	2026-04-16	14	20	32	37	39	42
2998	2026-04-18	15	18	28	31	52	58
2999	2026-04-23	9	24	26	38	45	58
3000	2026-04-25	22	23	36	40	52	60
3001	2026-04-28	1	13	32	36	43	60
3002	2026-04-30	4	27	51	52	54	58
3003	2026-05-02	8	24	27	37	47	55
3004	2026-05-05	1	5	7	22	50	59
3005	2026-05-07	17	23	29	30	48	50
3006	2026-05-09	25	42	45	48	50	60
3007	2026-05-12	17	19	27	32	38	44
3008	2026-05-14	11	12	14	20	42	44
3009	2026-05-16	4	6	8	18	21	30
3010	2026-05-24	3	30	33	35	45	47
3011	2026-05-26	2	5	27	36	40	60
3012	2026-05-28	5	7	17	41	42	49
3013	2026-05-30	2	14	21	22	34	44
3014	2026-06-02	27	30	35	40	44	58
3015	2026-06-06	9	18	26	31	53	58
3016	2026-06-09	11	19	33	52	55	60
3017	2026-06-11	4	6	26	28	32	45
3018	2026-06-14	5	6	17	27	57	58
3019	2026-06-16	5	31	32	48	54	56
3020	2026-06-18	6	9	17	27	29	45
3021	2026-06-20	16	19	22	24	46	58
3022	2026-06-23	2	3	8	11	17	22
3023	2026-06-25	22	25	30	31	39	60
3024	2026-06-27	13	39	42	44	47	49
3025	2026-06-30	7	14	16	21	33	58
3026	2026-07-02	14	19	42	45	48	54
3027	2026-07-04	6	15	16	24	34	47
3028	2026-07-07	2	10	11	25	51	56
3029	2026-07-09	1	11	24	33	35	59
3030	2026-07-11	6	11	25	45	48	58
3031	2026-07-14	20	28	32	35	40	54
3032	2026-07-16	8	12	23	27	42	43
3033	2026-07-19	18	21	23	43	55	58
3034	2026-07-21	8	28	30	37	39	60
3035	2026-07-23	5	7	17	51	56	59
3036	2026-07-26	5	12	21	33	43	50
3037	2026-07-28	2	11	22	30	51	54
3038	2026-07-30	30	35	38	39	46	50
3039	2026-08-02	14	16	21	39	53	58
3040	2026-08-04	3	16	24	30	49	54
3041	2026-08-06	16	21	24	31	43	54
3042	2026-08-09	2	5	10	35	40	53
3043	2026-08-11	10	11	16	37	42	53
3044	2026-08-13	4	15	17	40	55	58
3045	2026-08-16	23	29	33	42	43	57
3046	2026-08-18	16	23	24	33	36	52
3047	2026-08-20	4	18	22	26	31	58
3048	2026-08-23	2	6	27	39	44	50
3049	2026-08-25	6	13	36	43	53	55
3050	2026-08-27	11	14	30	38	49	55
3051	2026-08-30	11	15	20	21	38	48
3052	2026-09-01	16	30	40	47	48	60
3053	2026-09-03	1	13	25	35	39	51
3054	2026-09-06	8	17	24	43	47	58
3055	2026-09-08	1	11	36	43	48	49
3056	2026-09-10	14	21	25	40	51	56
3057	2026-09-13	2	4	16	21	48	53
3058	2026-09-15	14	23	53	56	57	60
3059	2026-09-17	1	2	7	18	33	35
3060	2026-09-20	6	15	23	36	37	38
3061	2026-09-22	24	25	28	37	47	55
3062	2026-09-24	5	9	11	17	18	38
3063	2026-09-27	5	35	36	41	43	48
3064	2026-09-29	4	10	20	25	27	48
3065	2026-10-01	8	10	30	38	50	53
3066	2026-10-03	4	6	9	13	28	48
3067	2026-10-06	1	4	17	33	41	52
3068	2026-10-08	7	10	39	40	43	57
3069	2026-10-11	5	19	22	44	47	57
3070	2026-10-14	19	27	29	43	54	60
3071	2026-10-18	12	22	41	45	51	52
3072	2026-10-20	2	6	9	16	31	40
3073	2026-10-22	4	13	23	28	41	58
3074	2026-10-24	2	3	20	25	39	57
3075	2026-10-26	7	10	14	27	36	55
3076	2026-10-27	6	30	32	38	49	57
3077	2026-10-28	2	14	18	31	35	40
3078	2026-10-29	5	7	12	29	34	36
3079	2026-10-30	5	9	16	40	41	59
3080	2026-11-01	13	17	28	29	39	58
3081	2026-11-04	10	17	42	43	57	59
3082	2026-11-06	4	16	23	24	38	44
3083	2026-11-08	22	25	29	37	46	54
3084	2026-11-10	6	14	22	30	31	37
3085	2026-11-12	10	27	29	37	39	59
3086	2026-11-15	3	20	35	38	43	46
3087	2026-11-17	6	10	23	25	48	50
3088	2026-11-19	10	21	24	28	34	44
3089	2026-11-22	17	18	27	36	58	59
3090	2026-11-24	10	14	27	28	47	57
3091	2026-11-26	4	19	22	23	28	37
3092	2026-11-29	3	29	30	39	44	51
3093	2026-12-01	9	11	20	32	40	49
3094	2026-12-03	1	9	17	22	28	53
3095	2026-12-06	33	36	44	46	47	60
3096	2026-12-08	28	30	36	44	53	59
3097	2026-12-10	8	12	33	37	39	60
3098	2026-12-13	14	16	25	33	34	35
3099	2026-12-15	28	30	33	43	51	57
FIM_DA_BASE
}

principal "$@"

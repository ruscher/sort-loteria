#!/usr/bin/env bash
# Testa o sort-loteria.sh com dados temporários e uma API simulada.
# --ao-vivo consulta também o serviço da CAIXA.
set -uo pipefail
shopt -s extglob

RAIZ=$(cd -- "${BASH_SOURCE[0]%/*}/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT
# O programa roda copiado sozinho, longe de docs/ e do repositório.
mkdir -p "$T/app" "$T/bin" "$T/api"
cp -- "$RAIZ/sort-loteria.sh" "$T/app/"
APP=$T/app/sort-loteria.sh
export HOME=$T/casa XDG_DATA_HOME=$T/dados API_FALSA=$T/api LC_ALL=C.UTF-8
unset NO_COLOR COLORTERM COLUMNS
PASTA=$XDG_DATA_HOME/sort-loteria
REF=2026-12-31
feitos=0 falhas=0

igual() {
  feitos=$((feitos + 1))
  if [[ $2 == "$3" ]]; then
    printf 'ok    %s\n' "$1"
  else
    falhas=$((falhas + 1))
    printf 'FALHA %s\n  esperado: %q\n  obtido:   %q\n' "$1" "$2" "$3"
  fi
}
contem() {
  if [[ $3 == *"$2"* ]]; then igual "$1" sim sim; else igual "$1" "...$2..." "$3"; fi
}
# Roda o programa; deixa stdout em SAIDA, stderr em ERROS e o código em CODIGO.
rodar() {
  SAIDA=$(PATH=$T/bin:$PATH bash "$APP" "$@" 2>"$T/erros" </dev/null)
  CODIGO=$?
  ERROS=$(<"$T/erros")
}
guardar() {
  mkdir -p "$PASTA"
  printf '%s\n' "$1" >"$PASTA/historico.tsv"
}
limpar() {
  rm -rf -- "$PASTA" "$T/api"
  mkdir -p "$T/api"
}
resposta() { # arquivo, concurso, data BR, dezenas, modalidade
  local lista
  local -a partes
  read -ra partes <<<"$4"
  printf -v lista '"%s",' "${partes[@]}"
  printf '{"numero":%d,"dataApuracao":"%s","listaDezenas":[%s],"tipoJogo":"%s"}\n' \
    "$2" "$3" "${lista%,}" "${5:-MEGA_SENA}" >"$T/api/$1"
}
# Base sintética: cada argumento é um grupo de seis dezenas, um concurso por dia.
sintetica() {
  local n=9000 dia=1 jogo linha
  linha=$'8999\t2020-01-01\t1\t2\t3\t4\t5\t6'
  for jogo; do
    printf -v linha '%s\n%d\t2026-01-%02d\t%s' "$linha" "$n" "$dia" "${jogo// /$'\t'}"
    n=$((n + 1)) dia=$((dia + 1))
  done
  guardar "$linha"
}

cat >"$T/bin/curl" <<'CURL'
#!/usr/bin/env bash
# Curl simulado: entrega o arquivo do concurso pedido, ou "recente".
while (($#)); do
  case $1 in --output) destino=$2; shift ;; https://*) url=$1 ;; esac
  shift
done
printf '%s\n' "$url" >>"$API_FALSA/pedidos"
nome=${url##*/}
[[ $nome != megasena ]] || nome=recente
[[ ! -e $API_FALSA/lenta ]] || sleep "$(<"$API_FALSA/lenta")"
[[ -e $API_FALSA/$nome ]] || { echo 'curl: (6) falha simulada' >&2; exit 6; }
cp -- "$API_FALSA/$nome" "$destino"
CURL
chmod +x "$T/bin/curl"

echo '# Caso de referência'
limpar
rodar --jogo --data $REF
igual 'jogo de referência' '10 14 17 32 38 46' "$SAIDA"
igual 'jogo termina em uma quebra de linha' 18 "$(bash "$APP" --jogo --data $REF | wc -c | tr -d ' ')"
rodar --jogo --tinta --data $REF
igual 'jogo de referência com traços' '10 14 17 32 38 46' "$SAIDA"
rodar --jogo --json --data $REF
if command -v jq >/dev/null; then
  igual 'janela e total' '[2441,3099,659,true]' "$(jq -c '[.base.primeiro_concurso,.base.ultimo_concurso,.base.concursos,.janela.cobertura_completa]' <<<"$SAIDA")"
  igual 'somas dos quadrantes' '[965,979,995,1015]' "$(jq -c .quadrantes <<<"$SAIDA")"
  igual 'soma total, mínimo e máximo' '[3954,46,88,60]' "$(jq -c '.frequencias|[add,min,max,length]' <<<"$SAIDA")"
  igual 'contagens da sugestão' '[88,78,78,76,79,79]' "$(jq -c '[.jogos[0].escolhas[].ocorrencias]' <<<"$SAIDA")"
  igual 'sem traços a 38 lidera o Q4' '[38]' "$(jq -c '[.jogos[0].escolhas[]|select(.quadrante==4 and .papel=="lider").dezena]' <<<"$SAIDA")"
  rodar --json --tinta --data $REF
  igual 'com traços a 46 lidera o Q4' '[46]' "$(jq -c '[.jogos[0].escolhas[]|select(.quadrante==4 and .papel=="lider").dezena]' <<<"$SAIDA")"
  igual 'traços de 1, 11, 38 e 46' '[10,12]' "$(jq -c '[.jogos[0].escolhas[]|select(.quadrante==4).tracos]|sort' <<<"$SAIDA")"
fi
echo '# Sorteio de jogos'
rodar --jogos 7 --data $REF
igual 'sete jogos usam 42 dezenas distintas' '7 42' "$(wc -l <<<"$SAIDA" | tr -d ' ') $(tr ' ' '\n' <<<"$SAIDA" | sort -u | wc -l | tr -d ' ')"
igual 'todo jogo usa os quatro quadrantes, até duas dezenas em cada' 7 "$(awk '{
  split("", q); for (i = 1; i <= 6; i++) q[1 + 2 * ($i > 30) + (($i - 1) % 10 >= 5)]++
  if (q[1] && q[2] && q[3] && q[4] && q[1] < 3 && q[2] < 3 && q[3] < 3 && q[4] < 3) n++
} END { print n + 0 }' <<<"$SAIDA")"
primeiros=$SAIDA
rodar --jogos 7 --data $REF
igual 'outro sorteio traz outros jogos' 14 "$(printf '%s\n' "$primeiros" "$SAIDA" | sort -u | wc -l | tr -d ' ')"
rodar --historico
igual 'o histórico guarda os jogos na ordem' "$primeiros"$'\n'"$(tail -7 <<<"$SAIDA" | cut -c19-)" "$(cut -c19- <<<"$SAIDA")"
rodar --jogos 3 --semente 2026 --data $REF
semeados=$SAIDA
rodar --jogos 3 --semente 2026 --data $REF
igual 'a mesma semente repete o sorteio' "$semeados" "$SAIDA"
rodar --historico
igual 'com semente nada entra no histórico' 14 "$(wc -l <<<"$SAIDA" | tr -d ' ')"
# od simulado: a primeira semente repete um jogo do histórico e a segunda não.
limpar
rodar --jogos 1 --semente 6 --data $REF
repetido=$SAIDA
rodar --jogos 1 --semente 7 --data $REF
esperado=$SAIDA
mkdir -p "$PASTA"
printf '2026-12-31 10:00\t%s\n' "$repetido" >"$PASTA/jogos.tsv"
printf '#!/usr/bin/env bash\nif [[ -e %q ]]; then echo 6; else : >%q; echo 5; fi\n' "$T/chamado" "$T/chamado" >"$T/bin/od"
chmod +x "$T/bin/od"
rodar --jogos 1 --data $REF
rm "$T/bin/od"
igual 'jogo que já está no histórico não se repete' "$esperado" "$SAIDA"
# Sorteio às cegas daria média de 65,9 vezes por dezena; só pelas ocorrências, 66,8.
igual 'o sorteio segue o ranking' sim "$(for ((n = 1; n <= 150; n++)); do
  bash "$APP" --jogos 1 --semente $((n * 9973)) --data $REF
done | awk -F '\t' 'NR == FNR { if ($2 > "2021-12-31") for (i = 3; i <= 8; i++) f[$i]++; next }
  { split($0, d, " "); for (i in d) s += f[d[i] + 0]; n += 6 }
  END { print (s / n > 69.5 ? "sim" : s / n) }' <(grep -E $'^[0-9]+\t2' "$APP") -)"
if command -v jq >/dev/null; then
  rodar --ranking --tinta --data $REF
  posicoes=$(tr '|' '\n' <<<"$SAIDA" | sed -nE 's/^ *([0-9]+)\. .([0-9]{2}). ?.*/\2 \1/p' | sort)
  rodar --jogos 7 --semente 2026 --json --data $REF
  sorteadas=$(jq -r '.jogos[].escolhas[] | "\(.dezena + 100 | tostring | .[1:]) \(.posicao)"' <<<"$SAIDA" | sort)
  igual 'a posição usada no sorteio é a do ranking com traços' '42|' \
    "$(wc -l <<<"$sorteadas" | tr -d ' ')|$(comm -13 <(printf '%s\n' "$posicoes") <(printf '%s\n' "$sorteadas"))"
fi
rodar --jogos 2 --semente 2026 --detalhes --data $REF
igual 'os detalhes explicam as doze dezenas' 12 "$(grep -cE '^  [0-9]{2}  Q[1-4] .*ª do quadrante' <<<"$SAIDA")"
igual 'os detalhes trazem os mesmos jogos' "$(head -2 <<<"$semeados")" \
  "$(sed -n 's/  média.*//; s/^  [1-7])  //p' <<<"$SAIDA" | sed 's/[·░▒▓█]//g')"
limpar
rodar --historico
igual 'histórico vazio' '0|Nenhum jogo sorteado ainda.' "$CODIGO|$SAIDA"
mkdir -p "${PASTA%/*}"
: >"$PASTA"
rodar --jogos 2 --data $REF
igual 'sem onde guardar, sorteia do mesmo jeito' '0 2' "$CODIGO $(wc -l <<<"$SAIDA" | tr -d ' ')"
contem 'sem onde guardar, avisa' 'não foram guardados' "$ERROS"
rodar --jogos 2 --detalhes --data $REF
igual 'sem onde guardar, a tela não promete histórico' 0 "$(grep -c 'Ficam no histórico' <<<"$SAIDA")"
limpar

echo '# Análise dos jogos da pessoa'
# Somas, posição entre as combinações e acertos calculados à parte, em Python.
rodar_com() { # texto da entrada, opções
  local entrada=$1
  shift
  SAIDA=$(PATH=$T/bin:$PATH bash "$APP" "$@" 2>"$T/erros" <<<"$entrada")
  CODIGO=$?
  ERROS=$(<"$T/erros")
}
limpar
seus=$'46 38 32 17 14 10\n\n1,19,22,39,45,59\r\n09-13-16-33-34-60'
COLUMNS=200 rodar_com "$seus" --analisar --data $REF
igual 'três jogos aceitos com vírgula, hífen e linha vazia' '0|10 14 17 32 38 46|01 19 22 39 45 59|09 13 16 33 34 60' \
  "$CODIGO|$(sed -n 's/  média.*//; s/^  [1-7])  //p' <<<"$SAIDA" | sed 's/[·░▒▓█]//g' | paste -sd '|')"
igual 'posição entre todas as combinações' '99,9 52,2 81,3' "$(sed -nE 's/.*quente que ([0-9,]+)%.*/\1/p' <<<"$SAIDA" | paste -sd ' ')"
contem 'quadra no passado' 'sena 0, quina 0, quadra 1 em 659 concursos; melhor resultado: 4 de 6, no concurso 2593, de 17/05/2023' "$SAIDA"
contem 'melhor resultado mais recente' 'melhor resultado: 3 de 6, no concurso 3098, de 13/12/2026' "$SAIDA"
contem 'compara os jogos' 'Mais quente: jogo 1. Mais frio: jogo 2.' "$SAIDA"
rodar_com '28 30 33 43 51 57' --analisar --data $REF
contem 'jogo que já foi sorteado' 'sena 1, quina 0' "$SAIDA"
rodar_com $'1 2 3 4 5 6\n6 5 4 3 2 1' --analisar --data $REF
contem 'jogos iguais contam uma vez' '1 em 50.063.860.' "$SAIDA"
contem 'jogos iguais são avisados' 'o total é 1.' "$SAIDA"
printf '1 2 3 4 5 6' >"$T/jogos.txt"
rodar --analisar "$T/jogos.txt" --data $REF
contem 'lê de arquivo sem quebra no fim' '1)  01' "$SAIDA"
rodar --analisar "$T/nao-existe"
igual 'arquivo que não existe falha' "1||Erro: não foi possível ler o arquivo $T/nao-existe." "$CODIGO|$SAIDA|$ERROS"
rodar --analisar "$T/api"
igual 'pasta no lugar do arquivo falha' "1||Erro: não foi possível ler o arquivo $T/api." "$CODIGO|$SAIDA|$ERROS"
printf '\xef\xbb\xbf01 02 03 04 05 06\r\n' >"$T/bom.txt"
for idioma in C C.UTF-8; do
  LC_ALL=$idioma rodar --analisar "$T/bom.txt" --data $REF
  igual "arquivo do Windows com BOM, em $idioma" 0 "$CODIGO"
done
rodar_com $'1 2 \e[31m3 4 5 6' --analisar
igual 'o erro não repassa sequências ao terminal' '2|0' "$CODIGO|$(grep -c $'\e' <<<"$ERROS")"
igual 'a análise não grava nada' nao "$([[ -e $PASTA ]] && echo sim || echo nao)"
for ruim in '1 2 3 4 5' '1 2 3 4 5 6 7' '0 2 3 4 5 6' '1 2 3 4 5 61' '1 1 3 4 5 6' '1 2 3 4 5 a' '08 09 010 1 2 3' ''; do
  rodar_com "$ruim" --analisar
  igual "jogo recusado: '$ruim'" '2|' "$CODIGO|$SAIDA"
done
rodar --analisar --json --data $REF
contem 'o erro diz a opção que não serve' '--json' "$ERROS"
rodar_com $'1 2 3 4 5 6\n1 2 3 4 5' --analisar
contem 'o erro diz a linha' 'linha 2:' "$ERROS"

echo '# Volante'
rodar --ranking --data $REF
ranking=$SAIDA
rodar --mapa --data $REF
dezenas=$(grep -oE '[ []([0-5][0-9]|60)[] ][·░▒▓█]' <<<"$SAIDA" | tr -dc '0-9\n' | sort | uniq -c | awk '{ n += $1; u++ } END { print n, u }')
igual 'mapa tem as 60 dezenas, uma vez cada' '60 60' "$dezenas"
dezenas=$(grep -oE '[ []([0-5][0-9]|60)[] ][·░▒▓█]' <<<"$ranking" | tr -dc '0-9\n' | sort -u | wc -l | tr -d ' ')
igual 'ranking tem as 60 dezenas' 60 "$dezenas"
contem 'primeira linha do Q3 e do Q4' ' 31 ░58[32]▓76 33 ▒69 34 ▒69 35 ▓72 |  36 ▒65 37 ▓72[38]▓79 39 ▒67 40 ▒63' "$SAIDA"

echo '# Datas'
janela() {
  rodar --mapa --data "$1"
  igual "janela de $1" "$2" "$(sed -n 's/^Período:  //p' <<<"$SAIDA")"
}
janela 2026-12-31 '01/01/2022 a 31/12/2026'
janela 2024-02-29 '01/03/2019 a 29/02/2024'
janela 2025-02-28 '29/02/2020 a 28/02/2025'
janela 2026-02-28 '01/03/2021 a 28/02/2026'
janela 2025-12-30 '31/12/2020 a 30/12/2025'
rodar --jogo --data 2024-02-29
contem 'cobertura parcial é avisada' 'cobertura parcial' "$ERROS"
rodar --mapa --data 2024-02-29
contem 'cobertura parcial aparece no mapa' 'ATENÇÃO:  cobertura parcial' "$SAIDA"
rodar --mapa --data 2026-01-01
contem 'o 2955 entra na data de apuração' 'concurso 2955, de 01/01/2026' "$SAIDA"
rodar --mapa --data 2025-12-31
contem 'o 2955 fica fora em 31/12/2025' 'concurso 2954' "$SAIDA"
for data in 1000-12-31 2026-02-29 2026-13-01 2026-04-31 31/12/2026 ''; do
  rodar --jogo --data "$data"
  igual "data recusada: '$data'" 2 "$CODIGO"
done
rodar --jogo --data 1997-01-01
igual 'janela sem concursos falha' '1|' "$CODIGO|$SAIDA"

echo '# Empates'
# 26 (11 traços) e 41 (6 traços) empatam na disputa da sexta vaga.
sintetica '1 6 31 36 2 26' '1 6 31 36 2 26' '1 6 31 36 2 41' '1 6 31 36 2 41'
rodar --jogo --data $REF
igual 'sem traços a sexta vaga é da 26' '01 02 06 26 31 36' "$SAIDA"
rodar --jogo --tinta --data $REF
igual 'com traços a sexta vaga é da 41' '01 02 06 31 36 41' "$SAIDA"
rodar --mapa --tinta --data $REF
contem 'a comparação mostra a troca' 'saem: 26. Entram: 41.' "$SAIDA"
todas=()
for ((d = 1; d <= 55; d += 6)); do todas+=("$d $((d + 1)) $((d + 2)) $((d + 3)) $((d + 4)) $((d + 5))"); done
sintetica "${todas[@]}"
rodar --jogo --data $REF
igual 'frequências iguais seguem a menor dezena' '01 02 06 07 31 36' "$SAIDA"
rodar --mapa --data $REF
igual 'frequências iguais ficam no nível do meio' '60' "$(grep -oE '[0-9][] ]▒' <<<"$SAIDA" | wc -l | tr -d ' ')"

echo '# Base guardada inválida'
b=$'9000\t2026-01-01\t1\t2\t3\t4\t5\t6'
recusar() {
  limpar
  guardar "$2"
  rodar --jogo --data $REF
  igual "$1: usa a base do programa" '10 14 17 32 38 46|0' "$SAIDA|$CODIGO"
  contem "$1: avisa" "$3" "$ERROS"
}
recusar 'vazia' '' 'foi ignorada'
recusar 'dezena 00' "${b%6}0" 'fora de 1 a 60'
recusar 'dezena 61' "${b%6}61" 'fora de 1 a 60'
recusar 'dezena repetida' "${b%6}5" 'dezena repetida'
recusar 'cinco dezenas' "${b%$'\t'6}" '8 campos'
recusar 'concurso duplicado' "$b"$'\n'"$b" 'sequência quebrada'
recusar 'lacuna' "$b"$'\n9002\t2026-01-03\t1\t2\t3\t4\t5\t6' 'sequência quebrada'
recusar 'fora de ordem' $'9001\t2026-01-03\t1\t2\t3\t4\t5\t6\n'"$b" 'sequência quebrada'
recusar 'data inexistente' "${b/01-01/02-30}" 'data inexistente'
recusar 'data que recua' "$b"$'\n9001\t2025-01-03\t1\t2\t3\t4\t5\t6' 'data anterior'
recusar 'HTML no lugar da base' '<html><body>erro</body></html>' '8 campos'

echo '# Atualização simulada'
base=$'3098\t2020-12-13\t14\t16\t25\t33\t34\t35\n3099\t2020-12-15\t28\t30\t33\t43\t51\t57'
preparar() {
  limpar
  guardar "$base"
  antes=$(cksum <"$PASTA/historico.tsv")
}
intacta() {
  igual "$1: falha e mantém a base" "1|$antes" "$CODIGO|$(cksum <"$PASTA/historico.tsv")"
  igual "$1: não deixa temporários" '' "$(find "$PASTA" -name '.novo*')"
}
preparar
resposta recente 3102 24/12/2020 '01 02 03 04 08 09'
resposta 3100 3100 17/12/2020 '60 05 04 03 02 01'
resposta 3101 3101 19/12/2020 '11 12 13 14 15 16'
rodar --atualizar
contem 'acrescenta três concursos' '3 concurso(s) novo(s), até o 3102' "$SAIDA"
igual 'pede só o que falta' 'megasena 3100 3101' "$(sed 's|.*/||' "$T/api/pedidos" | tr '\n' ' ' | sed 's/ $//')"
igual 'grava em ordem e sem zeros à esquerda' $'3100\t2020-12-17\t1\t2\t3\t4\t5\t60' "$(grep '^3100' "$PASTA/historico.tsv")"
rodar --atualizar
contem 'segunda vez não há novidade' 'já está em dia' "$SAIDA"
igual 'atualização registra a data da consulta' "# conferida: $(TZ=America/Sao_Paulo date +%F)" "$(grep conferida "$PASTA/historico.tsv")"
rodar --mapa --data 2020-12-31
contem 'a tela mostra a base local' 'atualizada neste computador' "$SAIDA"
preparar
rodar --atualizar
intacta 'sem rede'
resposta recente 3101 19/12/2020 '01 02 03 04 08 09'
rodar --atualizar
intacta 'queda no meio'
for caso in '3100|19/12/2020|01 02 03 04 05|MEGA_SENA' '3000|19/12/2020|01 02 03 04 05 06|MEGA_SENA' '3100|19/12/2020|01 02 03 04 05 61|MEGA_SENA' \
  '3100|19/12/2020|00 02 03 04 05 06|MEGA_SENA' '3100|19/12/2020|01 01 03 04 05 06|MEGA_SENA' \
  '3100|31/02/2020|01 02 03 04 05 06|MEGA_SENA' '3100|19/12/2999|01 02 03 04 05 06|MEGA_SENA' \
  '3100|19/12/2020|01 02 03 04 05 06|QUINA' '3099|15/12/2020|01 02 03 04 05 06|MEGA_SENA'; do
  IFS='|' read -r n data dez tipo <<<"$caso"
  preparar
  resposta recente "$n" "$data" "$dez" "$tipo"
  rodar --atualizar
  intacta "resposta recusada: $caso"
done
for corpo in '<html>erro</html>' '{"numero":3100,' '' '[]'; do
  preparar
  printf '%s' "$corpo" >"$T/api/recente"
  rodar --atualizar
  intacta "corpo recusado: '$corpo'"
done
preparar
resposta recente 3101 19/12/2020 '01 02 03 04 08 09'
resposta 3101 3101 19/12/2020 '01 02 03 04 08 09'
resposta 3100 3101 19/12/2020 '01 02 03 04 08 09'
rodar --atualizar
intacta 'concurso trocado na resposta'

preparar
resposta recente 3100 17/12/2020 '01 02 03 04 05 60'
echo 1 >"$T/api/lenta"
PATH=$T/bin:$PATH bash "$APP" --atualizar >"$T/a" 2>&1 &
um=$!
PATH=$T/bin:$PATH bash "$APP" --atualizar >"$T/b" 2>&1 &
dois=$!
wait "$um"
c1=$?
wait "$dois"
c2=$?
igual 'duas atualizações juntas: uma grava, a outra vê em dia' '0 0 1 1' \
  "$c1 $c2 $(cat "$T/a" "$T/b" | grep -c 'novo(s)') $(cat "$T/a" "$T/b" | grep -c 'em dia')"
igual 'duas atualizações juntas: base sem repetição' 1 "$(grep -c '^3100' "$PASTA/historico.tsv")"

preparar
echo 2 >"$T/api/lenta"
resposta recente 3100 17/12/2020 '01 02 03 04 05 60'
PATH=$T/bin:$PATH timeout --preserve-status -s INT 0.7 bash "$APP" --atualizar >/dev/null 2>&1
igual 'atualização interrompida: código 130' 130 $?
CODIGO=1
intacta 'atualização interrompida'
rm "$T/api/lenta"
mkdir -p "$PASTA/.novo" "$PASTA/.novo.Ab12Cd"
: >"$PASTA/.novo/resposta.json"
rodar --atualizar
igual 'a atualização seguinte limpa o que sobrou de uma queda' '0|' "$CODIGO|$(find "$PASTA" -name '.novo*')"

limpar
guardar 'lixo'
resposta recente 3099 15/12/2026 '28 30 33 43 51 57'
rodar --atualizar
igual 'base corrompida é refeita e a antiga fica guardada' '0|lixo' "$CODIGO|$(<"$PASTA/historico.tsv.corrompido")"

preparar
guardar "# conferida: 2020-12-16"$'\n'"$base"
resposta 3098 3098 13/12/2020 '14 16 25 33 34 36'
rodar --corrigir 3098
igual 'correção troca só o concurso' $'3098\t2020-12-13\t14\t16\t25\t33\t34\t36' "$(grep '^3098' "$PASTA/historico.tsv")"
igual 'correção mantém a data da última consulta geral' '# conferida: 2020-12-16' "$(grep conferida "$PASTA/historico.tsv")"
igual 'correção guarda a base anterior' "# conferida: 2020-12-16"$'\n'"$base" "$(cat "$PASTA"/historico.anterior-*.tsv)"
contem 'correção registra a divergência' '34 35' "$(<"$PASTA/divergencias.log")"
mkdir "$T/pobre"
for p in bash awk cat mkdir date; do ln -s "$(command -v "$p")" "$T/pobre/$p"; done
SAIDA=$(PATH=$T/pobre bash "$APP" --atualizar 2>&1)
igual 'sem curl: código 1' 1 $?
contem 'sem curl: diz o que instalar' 'instale o programa curl' "$SAIDA"

echo '# Terminal'
limpar
rodar --data $REF
igual 'sem terminal mostra o mapa e não espera' '0|' "$CODIGO|$ERROS"
igual 'saída redirecionada sem ANSI' 0 "$(grep -c $'\e' <<<"$SAIDA")"
for largura in 40 60 80 120; do
  export COLUMNS=$largura
  for tela in '--mapa --tinta' '--ranking --tinta' '--jogos 7 --semente 9 --detalhes' "--analisar $T/jogos.txt"; do
    # shellcheck disable=SC2086
    rodar $tela --data $REF
    maior=$(while IFS= read -r linha; do
      linha=${linha%%+( )}
      echo "${#linha}"
    done <<<"$SAIDA" | sort -n | tail -1)
    igual "$tela cabe em $largura colunas" sim "$( ((maior <= largura)) && echo sim || echo "$maior")"
  done
done
unset COLUMNS
for tela in --mapa --ranking --jogo --json; do
  for tinta in '' --tinta; do
    # shellcheck disable=SC2086
    bash "$APP" $tela $tinta --data $REF >/dev/full 2>/dev/null
    igual "$tela $tinta com o disco cheio falha" 1 $?
  done
done
# 170 concursos com as seis dezenas no Q3 somam 1020 ocorrências.
linhas=$'8000\t2020-01-01\t1\t2\t3\t4\t5\t6'
for ((n = 1; n <= 170; n++)); do linhas+=$'\n'$((8000 + n))$'\t2026-01-01\t31\t32\t33\t34\t35\t41'; done
guardar "$linhas"
igual 'o quadrante que mais saiu leva duas dezenas' 20 "$(for ((n = 1; n <= 20; n++)); do
  bash "$APP" --jogos 1 --semente $((n * 9973)) --data $REF
done | awk '{ c = 0; for (i = 1; i <= 6; i++) c += $i > 30 && ($i - 1) % 10 < 5; n += c == 2 } END { print n }')"
COLUMNS=80 rodar --ranking --data $REF
colunas=$(while IFS= read -r linha; do
  [[ $linha != @(Q|[\ 0-9])*' | '* ]] || {
    linha=${linha%% | *}
    echo "${#linha}"
  }
done <<<"$SAIDA" | sort -u | wc -l | tr -d ' ')
igual 'soma de quatro dígitos não desalinha o ranking' 1 "$colunas"
limpar
for opcoes in '--nada' '--mapa --ranking' '--jogos 8' '--jogos' '--corrigir abc' '--json --atualizar' '--atualizar --data 2025-01-01' '--corrigir 3000 --tinta' '--jogos 2 --tinta' '--jogo --semente 3' '--jogos 2 --semente 0' '--jogo --detalhes' '--analisar --json' '--analisar --tinta' '--jogos 2 --detalhes --json'; do
  # shellcheck disable=SC2086
  rodar $opcoes
  igual "uso recusado: $opcoes" '2|' "$CODIGO|$SAIDA"
done
rodar --ajuda
igual 'ajuda' 0 "$CODIGO"
rodar --versao
igual 'versão igual à do pacote' "sort-loteria $(sed -n 's/^pkgver=//p' "$RAIZ/pkgbuild/PKGBUILD")" "$SAIDA"

# O script(1) dá um terminal de verdade ao menu.
if command -v script >/dev/null; then
  terminal() { # teclas (| espera um segundo), variáveis e opções
    local trecho
    while IFS= read -r -d '|' trecho; do
      printf '%b' "$trecho"
      sleep 1
    done <<<"$1|" | script -qec "stty cols 80 -echo; env $2 bash '$APP' $3; echo codigo=\$?" /dev/null 2>&1 | tr -d '\r'
  }
  SAIDA=$(terminal '9\n1\n\n5\n\n4\n\n3\n\n2\n\n7\n1 2 3 4 5 6\n\n|\n1\n\n0\n' TERM=xterm-256color "--data $REF")
  contem 'menu recusa opção inválida' 'Opção inválida' "$SAIDA"
  contem 'menu mostra a sugestão' 'SUGESTÃO: 10 14 17 32 38 46' "$SAIDA"
  contem 'menu liga os traços' 'traços (ligado)' "$SAIDA"
  igual 'menu sorteia cinco jogos' 5 "$(sed -n '/JOGOS NOVOS/,/Calor/p' <<<"$SAIDA" | grep -cE '^  [1-5]\) .*média de')"
  contem 'menu analisa o jogo digitado' 'ANÁLISE DOS SEUS JOGOS: 1' "$SAIDA"
  igual 'o mapa segue com a sugestão depois da análise' 2 "$(grep -c 'SUGESTÃO: 10 14 17 32 38 46' <<<"$SAIDA")"
  contem 'menu sai com 0' 'codigo=0' "$SAIDA"
  contem 'terminal recebe cores' $'\e[' "$SAIDA"
  igual 'não apaga o histórico do terminal' 0 "$(grep -cE $'\e\\[[0-9]*J|\ec' <<<"$SAIDA")"
  SAIDA=$(terminal '7\n1 2 3 4 5 6\n\n7 8 9 10 11 12\n\n|\n0\n' TERM=dumb "--data $REF")
  contem 'linha vazia no meio da lista colada não encerra' 'ANÁLISE DOS SEUS JOGOS: 2' "$SAIDA"
  limpar
  SAIDA=$(terminal '7\n|1 2 3 4 5 6\n1 2 3 4 5\n5\n5\n5\n|\n1\n\n0\n' TERM=dumb "--data $REF")
  contem 'lista colada com erro é recusada' 'linha 2:' "$SAIDA"
  igual 'o resto da lista recusada não vira opção do menu' '0|nao' \
    "$(grep -c 'JOGOS NOVOS' <<<"$SAIDA")|$([[ -e $PASTA/jogos.tsv ]] && echo sim || echo nao)"
  contem 'o mapa segue com a sugestão depois da lista recusada' 'SUGESTÃO: 10 14 17 32 38 46' "$SAIDA"
  contem 'o menu segue depois da lista recusada' 'codigo=0' "$SAIDA"
  contem 'fim de arquivo encerra o menu' 'codigo=0' "$(terminal '\0004' TERM=xterm "--data $REF")"
  # exec: com sh -c no meio, o Ctrl+C mataria também o shell que espera.
  (
    sleep 1
    printf '\003'
    sleep 0.5
  ) | script -qec "exec bash '$APP'" /dev/null >/dev/null 2>&1
  igual 'Ctrl+C encerra o menu com 130' 130 $?
  for sem in 'NO_COLOR=1 TERM=xterm|' 'TERM=dumb|' 'TERM=xterm|--sem-cor'; do
    SAIDA=$(terminal '' "${sem%|*}" "--mapa --data $REF ${sem#*|}")
    igual "sem cor: $sem" 0 "$(grep -c $'\e' <<<"$SAIDA")"
    contem "sem cor: $sem mostra a sugestão" 'SUGESTÃO: 10 14 17 32 38 46' "$SAIDA"
  done
fi

if [[ ${1-} == --ao-vivo ]]; then
  echo '# Ao vivo na CAIXA'
  limpar
  SAIDA=$(bash "$APP" --atualizar 2>&1)
  igual 'atualização ao vivo' 0 $?
  printf '      %s\n' "$SAIDA"
  contem 'concurso 2955 confere' 'confere com a CAIXA' "$(bash "$APP" --corrigir 2955 2>&1)"
fi

printf '\n%d verificações, %d falhas\n' "$feitos" "$falhas"
((falhas == 0))

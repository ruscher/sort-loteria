# Terminal

## Menu

Abre quando a entrada e a saída são um terminal e nenhum comando foi dado.

| Opção | Tela |
| --- | --- |
| 1 | mapa, sugestão e motivos |
| 2 | ranking por quadrante |
| 3 | o que as probabilidades dizem |
| 4 | liga ou desliga o desempate por traços e compara os dois modos |
| 5 | sorteia cinco jogos novos |
| 6 | jogos já sorteados |
| 7 | análise dos jogos digitados ou colados |
| 8 | atualização pela CAIXA |
| 0 | sair |

Enter volta ao menu. Uma opção inválida mostra o aviso e o menu de novo. Fim de arquivo (Ctrl+D) sai com código 0; Ctrl+C, com 130.

## Comandos

| Comando | stdout |
| --- | --- |
| nenhum, fora de um terminal | igual a `--mapa`, sem esperar entrada |
| `--mapa` | cabeçalho, mapa, sugestão e motivos; com `--tinta`, também a comparação |
| `--ranking` | cabeçalho e as 60 dezenas em ordem |
| `--jogo` | seis dezenas em ordem crescente, separadas por um espaço, e uma quebra de linha |
| `--jogos N` | N jogos sorteados no formato de `--jogo`, um por linha, com N de 1 a 7; guarda no histórico |
| `--jogos N --detalhes` | os jogos com símbolos de calor, média e o motivo de cada dezena |
| `--jogos N --semente S` | repete o sorteio S, sem ler nem gravar o histórico |
| `--analisar [ARQUIVO]` | análise de cada jogo do arquivo ou da entrada padrão; não grava nada |
| `--historico` | data, hora e dezenas de cada jogo sorteado, do mais antigo ao mais novo |
| `--atualizar` | uma linha com o resultado; o progresso vai para stderr |
| `--corrigir N` | se o concurso confere ou o que mudou |
| `--ajuda`, `--versao` | ajuda; nome e versão |

`--data`, `--tinta` e `--json` só combinam com os comandos de análise; `--tinta` não vale para `--jogos`, que já considera os traços. `--analisar` aceita só `--data` e `--sem-cor`; as seis dezenas podem vir separadas por espaço, vírgula, ponto e vírgula ou hífen. `--data` aceita datas a partir de 1996. Avisos e erros saem em stderr. Códigos: 0 certo, 1 falha, 2 uso incorreto, 130 interrompido.

O JSON traz a janela, a base com SHA-256 dos concursos analisados, a configuração, as 60 frequências e cada jogo com `dezenas` (números) e `texto` (formatado).

## Acessibilidade

- Cinco símbolos acompanham as cores: `·`, `░`, `▒`, `▓` e `█`. Fora de UTF-8, são `.`, `-`, `+`, `*` e `#`.
- As dezenas sugeridas ficam entre colchetes.
- `NO_COLOR`, `TERM=dumb`, `--sem-cor` e saída redirecionada tiram as cores.
- Os quadrantes aparecem em 2 × 2 a partir de 73 colunas e empilhados abaixo disso. O histórico do terminal não é apagado.
- A média ao lado de cada jogo aparece a partir de 60 colunas.

## Saída real

```text
$ bash sort-loteria.sh --mapa --sem-cor
SORT LOTERIA | Mega-Sena
Período:  01/01/2022 a 31/12/2026
Último:   concurso 3099, de 15/12/2026
Análise:  659 concursos (2441 a 3099)
Origem:   CAIXA (base atualizada neste computador)
Situação: consultada em 31/12/2026

Q1 superior esquerda: 965           | Q2 superior direita: 979
 01 ▒67 02 ░60 03 ░60 04 ▒64 05 ▒69 |  06 ▒69 07 ░56 08 ░58 09 ▒69[10]█88
 11 ▓72 12 ·48 13 ▒69[14]▓78 15 ▒64 |  16 ▒68[17]▓78 18 ░55 19 ▒66 20 ▒65
 21 ·53 22 ▒66 23 ▒65 24 ░58 25 ▓72 |  26 ·46 27 ▓74 28 ▒65 29 ·50 30 ▓72

Q3 inferior esquerda: 995           | Q4 inferior direita: 1015
 31 ░58[32]▓76 33 ▒69 34 ▒69 35 ▓72 |  36 ▒65 37 ▓72[38]▓79 39 ▒67 40 ▒63
 41 ░61 42 ░61 43 ▓74 44 ▓72 45 ▒65 | [46]▓79 47 ▒65 48 ▒64 49 ▒64 50 ░61
 51 ░60 52 ▒65 53 ▓73 54 ░61 55 ░59 |  56 ▓73 57 ▒64 58 ▒65 59 ▒66 60 ▒68

Calor:  ·   ░   ▒   ▓   █
       do mais frio (mínimo 46) ao mais quente (máximo 88), na mesma escala para
       as 60 dezenas.
       [10] = dezena sugerida; o número ao lado do símbolo é quantas vezes saiu.

SUGESTÃO: 10 14 17 32 38 46
  10  Q2  88 vezes  13,35%  líder do Q2
  14  Q1  78 vezes  11,84%  líder do Q1
  17  Q2  78 vezes  11,84%  vaga extra, vice do Q2
  32  Q3  76 vezes  11,53%  líder do Q3
  38  Q4  79 vezes  11,99%  líder do Q4; empate com 46, decidido pela menor
      dezena
  46  Q4  79 vezes  11,99%  vaga extra, vice do Q4

Regra: a mais frequente de cada quadrante, mais as duas melhores vice-líderes.
Frequência passada não muda a chance de nenhuma dezena.
Esta sugestão só muda quando há sorteio novo. Para jogos diferentes a cada vez,
use --jogos ou a opção 5 do menu.
```

```text
$ bash sort-loteria.sh --jogos 5 --semente 2026
14 17 30 38 45 53
11 16 25 43 51 56
04 06 10 33 37 60
13 19 27 44 46 57
09 20 23 32 39 42
```

```text
$ bash sort-loteria.sh --jogos 1 --semente 2026 --detalhes
JOGOS NOVOS: 1
  1)  14▓ 17▓ 30▓ 38▓ 45▒ 53▓  média de 74,2 vezes
  14  Q1  78 vezes  11,84%  1ª do quadrante, calor 4 de 5, 6 traços
  17  Q2  78 vezes  11,84%  2ª do quadrante, calor 4 de 5, 5 traços
  30  Q2  72 vezes  10,93%  4ª do quadrante, calor 4 de 5, 11 traços
  38  Q4  79 vezes  11,99%  2ª do quadrante, calor 4 de 5, 12 traços
  45  Q3  65 vezes   9,86%  8ª do quadrante, calor 3 de 5, 9 traços
  53  Q3  73 vezes  11,08%  3ª do quadrante, calor 4 de 5, 10 traços

Calor:  ·   ░   ▒   ▓   █
       do mais frio (mínimo 46) ao mais quente (máximo 88), na mesma escala para
       as 60 dezenas.
Sorteados na hora pelo ranking: pesa mais a dezena que saiu mais vezes, com mais
calor e em posição melhor no quadrante. Os traços desempatam a posição. O
quadrante que mais saiu tem mais chance de entrar com duas.
Chance de as seis saírem em um deles: 1 em 50.063.860, igual à de qualquer outra
escolha.
```

```text
$ echo 10 14 17 32 38 46 | bash sort-loteria.sh --analisar
ANÁLISE DOS SEUS JOGOS: 1
  1)  10█ 14▓ 17▓ 32▓ 38▓ 46▓  média de 79,7 vezes
  10  Q2  88 vezes  13,35%  1ª do quadrante, calor 5 de 5, 8 traços
  14  Q1  78 vezes  11,84%  1ª do quadrante, calor 4 de 5, 6 traços
  17  Q2  78 vezes  11,84%  2ª do quadrante, calor 4 de 5, 5 traços
  32  Q3  76 vezes  11,53%  1ª do quadrante, calor 4 de 5, 10 traços
  38  Q4  79 vezes  11,99%  2ª do quadrante, calor 4 de 5, 12 traços
  46  Q4  79 vezes  11,99%  1ª do quadrante, calor 4 de 5, 10 traços
  Quadrantes: Q1 1, Q2 2, Q3 1, Q4 2
  Calor:      quentes 6, mornas 0, frias 0
  Média:      13,8 acima do esperado (65,9); mais quente que 99,9% das
              combinações possíveis
  No passado: sena 0, quina 0, quadra 1 em 659 concursos; melhor resultado: 4 de
              6, no concurso 2593, de 17/05/2023
  Chance:     sena 1 em 50.063.860, quina 1 em 154.518, quadra 1 em 2.332

Calor:  ·   ░   ▒   ▓   █
       do mais frio (mínimo 46) ao mais quente (máximo 88), na mesma escala para
       as 60 dezenas.
Quente é calor 4 ou 5, morna é 3 e fria é 1 ou 2. A análise descreve o passado;
não prevê o próximo sorteio.
```

O último exemplo mostra a saída a partir do título da análise.

# Histórico

## Fontes

| Fonte | Papel | Cobertura conferida |
| --- | --- | --- |
| [Serviço de resultados da CAIXA](https://servicebus2.caixa.gov.br/portaldeloterias/api/megasena) | primária | concursos 2440 a 3099, um a um |
| [As Loterias](https://asloterias.com.br/resultados-da-mega-sena-2026), 2021 a 2026 | conferência | 655 dos 659 concursos e as datas |
| [Lotorama](https://lotorama.com.br/mega-sena/todos-os-resultados/) | conferência | 651 dos 659 concursos |

Conferência feita em 31/12/2026. O download em planilha do portal da CAIXA respondeu 404 nessa data; por isso a base veio das consultas por concurso.

## Divergências

- **Concurso 2955**: o As Loterias o lista em 31/12/2025. A CAIXA registra a apuração em 01/01/2026, e essa é a data usada.
- **2550, 2670, 2810 e 2955**: na página anual do As Loterias, as dezenas desses concursos de fim de ano têm outro formato e não foram comparadas. Valem as da CAIXA.
- **2955 a 2962**: ficaram fora das páginas do Lotorama consultadas. As datas batem nas páginas individuais; as dezenas não foram comparadas ali.

Nenhuma dezena comparada divergiu entre as fontes.

## Janela

A janela é (D menos 5 anos, D], em anos civis e no fuso America/Sao_Paulo. O primeiro dia analisado é o seguinte ao limite. Para 29 de fevereiro, o limite cai em 28 de fevereiro.

| Data D | Primeiro dia | Último dia |
| --- | --- | --- |
| 31/12/2026 | 01/01/2022 | 31/12/2026 |
| 29/02/2024 | 01/03/2019 | 29/02/2024 |

A cobertura é completa quando a base tem o concurso anterior ao início da janela; na base que vem com o programa, é o 2440, de 31/12/2021. Sem essa prova, a tela avisa "cobertura parcial" e mostra desde quando há dados.

## Formato

Arquivo TSV, uma linha por concurso: número, data ISO e seis inteiros sem zero à esquerda. Linhas com `#` guardam a origem e a data da consulta.

```text
3099	2026-12-15	28	30	33	43	51	57
```

Cada leitura da base local exige: oito campos, data real, dezenas distintas de 1 a 60 e números de concurso em sequência, sem lacuna nem repetição. Uma base que falha é ignorada com aviso, e vale a que vem com o programa.

## Atualização

`--atualizar` grava em `${XDG_DATA_HOME:-$HOME/.local/share}/sort-loteria/historico.tsv`:

1. Uma trava impede duas atualizações ao mesmo tempo; a segunda espera até 60 segundos.
2. O programa consulta o concurso mais recente e baixa só os que faltam, por HTTPS, com limite de 20 segundos e até duas novas tentativas.
3. A resposta precisa ser da Mega-Sena, do concurso pedido, com data que não seja futura. Se o mais recente vier abaixo do que a base já tem, a atualização falha.
4. A base nova é validada inteira e troca a antiga de uma vez. Qualquer falha mantém a antiga.

`--corrigir N` consulta o concurso N na CAIXA. Se houver diferença, guarda a base anterior em `historico.anterior-*.tsv`, corrige a linha e anota os dois valores em `divergencias.log`. A data da última consulta não muda, porque só um concurso foi conferido.

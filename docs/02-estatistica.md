# Estatística

## Quadrantes

| Matriz | Linha superior | Linha central | Linha inferior |
| --- | --- | --- | --- |
| Q1, superior esquerda | 01 a 05 | 11 a 15 | 21 a 25 |
| Q2, superior direita | 06 a 10 | 16 a 20 | 26 a 30 |
| Q3, inferior esquerda | 31 a 35 | 41 a 45 | 51 a 55 |
| Q4, inferior direita | 36 a 40 | 46 a 50 | 56 a 60 |

Para a dezena d, `q = 1 + 2*(d > 30) + (((d-1) % 10) >= 5)`.

## Calor

f(d) é o número de concursos da janela em que d saiu. A porcentagem é 100 × f(d)/N. O nível é `min(4, floor(5*(f-m)/(M-m)))`, com m e M o mínimo e o máximo das 60 dezenas, para que a mesma cor valha o mesmo em todo o volante. Se todas empatam, todas ficam no nível do meio.

## Escolha

1. Cada quadrante é ordenado por f(d), da maior para a menor.
2. Entram as quatro líderes.
3. Entram as duas vice-líderes com maior f(d).
4. Empate: com `--tinta`, menos traços; depois, a menor dezena.

A distribuição fica sempre 2+2+1+1. É uma escolha de desenho para espalhar as dezenas, sem efeito na chance de acerto.

## Sorteio de jogos

`--jogos N` sorteia em vez de calcular a sugestão fixa:

1. Uma dezena de cada quadrante e mais duas de dois quadrantes sorteados. A distribuição 2+2+1+1 se mantém. O peso do quadrante é a soma das suas ocorrências mais 1.
2. Dentro do quadrante, o peso de cada dezena é `(f(d) + 1) × calor × (16 - posição)`. O calor vai de 1 a 5 e a posição, de 1 a 15, é a do ranking com desempate por traços. O + 1 deixa aberta a vez da dezena que nunca saiu na janela.
3. As dezenas de um jogo saem dos seguintes do mesmo pedido. O limite é sete porque cada jogo usa até duas dezenas de um quadrante, que tem 15.
4. Se um dos jogos já está no histórico, o pedido inteiro é sorteado de novo.

A semente vem de `/dev/urandom` e alimenta um gerador MINSTD escrito no próprio cálculo, porque o `rand()` muda de um `awk` para outro. O JSON informa a semente: `--jogos N --semente S`, com a mesma versão, base e data, repete o resultado e não mexe no histórico.

Na base de 31/12/2026, as dezenas do primeiro jogo de cada pedido saíram em média 71,4 vezes, medido em 1.200 pedidos de cinco jogos. No quinto jogo a média é 68,0, porque as mais fortes já foram usadas. Um sorteio sem pesos daria 65,9.

A porcentagem não entra separada: ela é f(d) dividido pelo total de concursos, então repetiria o mesmo dado. O peso não aumenta a chance de ganhar; só faz o sorteio seguir o ranking.

## Análise de jogos

`--analisar` descreve jogos simples escolhidos pela pessoa:

- **Média**: soma de f(d) das seis dezenas dividida por 6, comparada ao esperado, N/10.
- **Mais quente que X% das combinações**: parcela das C(60,6) combinações com soma de f(d) menor que a do jogo. A conta é exata: soma a soma, o programa conta quantas combinações existem. O valor é truncado em uma casa.
- **No passado**: concursos da janela em que o jogo teria feito exatamente 6, 5 ou 4 acertos. O melhor resultado mais recente aparece com concurso e data.
- **Chance**: sena 1 em 50.063.860; quina, C(6,5) × 54 em C(60,6), 1 em 154.518; quadra, C(6,4) × C(54,2) em C(60,6), 1 em 2.332.

Ser mais quente ou já ter acertado no passado não muda a chance no próximo concurso.

## Referência em 31/12/2026

| Medida | Valor |
| --- | --- |
| Concursos | 659, do 2441 ao 3099 |
| Q1, Q2, Q3 e Q4 | 965, 979, 995 e 1015 (soma 3.954 = 6 × 659) |
| Mínimo e máximo | 46 e 88 |

| Dezena | Quadrante | Vezes | Porcentagem | Motivo |
| --- | --- | --- | --- | --- |
| 10 | Q2 | 88 | 13,35% | líder |
| 14 | Q1 | 78 | 11,84% | líder |
| 17 | Q2 | 78 | 11,84% | vaga extra |
| 32 | Q3 | 76 | 11,53% | líder |
| 38 | Q4 | 79 | 11,99% | líder sem traços; vaga extra com traços |
| 46 | Q4 | 79 | 11,99% | vaga extra sem traços; líder com traços |

As seis dezenas são iguais com e sem traços.

## Hipótese da tinta

O desempate usa um mostrador de sete segmentos. De 0 a 9, os traços são 6, 2, 5, 5, 4, 5, 6, 3, 7 e 6, somados por algarismo sem o zero à esquerda: 1 vale 2, 11 vale 4, 38 vale 12 e 46 vale 10.

É uma experiência visual. Não mede a tinta impressa nem o peso das bolas, que são [padronizadas e aferidas](https://caixanoticias.caixa.gov.br/Paginas/Not%C3%ADcias/2025/12-DEZEMBRO/Mega-da-Virada-2025-conhe%C3%A7a-5-verdades-para-n%C3%A3o-cair-em-fake-news.aspx), com 66 g e 50 mm.

## Limites

- Cada dezena tem 6/60 = 10% de chance em qualquer concurso.
- Um jogo simples acerta as seis em 1 de C(60,6) = 50.063.860 combinações. N jogos diferentes têm N chances nesse total.
- O esperado por dezena é N/10: 65,9 em 659 concursos. Ficar acima ou abaixo é normal no acaso.
- A frequência observada descreve o passado; não é a chance futura.

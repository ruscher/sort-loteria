# Testes

## Como rodar

```sh
shellcheck sort-loteria.sh testes/executar.sh
bash testes/executar.sh
bash testes/executar.sh --ao-vivo
```

A suíte copia o script sozinho para uma pasta temporária e troca o `curl` por um simulado; não toca na base da pessoa. Ela precisa de `curl`, `jq`, `util-linux` e do `coreutils` do GNU, que não vem no Alpine. `--ao-vivo` acrescenta duas consultas reais à CAIXA.

## O que é coberto

- Caso de referência: janela, somas, mínimo, máximo, sugestão, contagens e desempate do Q4.
- Datas: anos bissextos, limites da janela, datas inexistentes e o concurso 2955.
- Sorteio: quadrantes, jogos diferentes a cada vez, histórico sem repetição, semente, média acima do acaso, posição igual à do ranking e pasta sem escrita.
- Análise de jogos: formatos de entrada, recusas, lista colada no terminal, acertos no passado e posição entre as combinações, conferidos com um cálculo separado em Python.
- Empates: sexta vaga decidida pelos traços e todas as frequências iguais.
- Base inválida: vazia, 00, 61, repetidas, lacuna, fora de ordem, data inexistente e HTML.
- Atualização: falta de rede, queda no meio, JSON incompleto, outra loteria, data futura, interrupção, duas ao mesmo tempo, base corrompida, correção e falta do `curl`.
- Terminal: 40, 60, 80 e 120 colunas, disco cheio, sem ANSI, menu real, fim de arquivo e Ctrl+C.

## Resultado em 31/12/2026

| Ambiente | Bash | awk | Resultado |
| --- | --- | --- | --- |
| Manjaro | 5.3 | gawk | 214 verificações, 0 falhas; 216 com `--ao-vivo` |
| Debian estável, contêiner | 5.2 | mawk | 214 verificações, 0 falhas |
| Ubuntu 22.04, contêiner | 5.1 | mawk | 214 verificações, 0 falhas |
| Alpine, contêiner `bash:4.4` | 4.4 | BusyBox | 214 verificações, 0 falhas |

`bash -n` e ShellCheck não apontam nada.

## Desempenho sem rede

Mediana de 20 execuções no Manjaro.

| Comando | Tempo | Memória máxima de um processo |
| --- | --- | --- |
| `--jogo` | 11 ms | 14,1 MiB |
| `--mapa` | 14 ms | 14,1 MiB |
| `--ranking` | 14 ms | 14,1 MiB |
| `--jogos 5` | 16 ms | 14,1 MiB |

A análise não abre conexão de rede, conferido com `strace`.

## Correções feitas a partir dos testes

- A comparação passava da largura em 40 colunas; ganhou uma versão empilhada.
- `--corrigir` marcava a base inteira como consultada no dia; a data da última consulta geral é mantida.
- Uma resposta da CAIXA mais antiga que a base passava por "em dia"; virou falha.
- No Konsole, o negrito deixava cinza o texto preto das dezenas sugeridas; as cores do mapa passaram a usar a paleta fixa.

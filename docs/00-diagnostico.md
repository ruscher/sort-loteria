# Diagnóstico

## Repositório

O projeto começou em um repositório vazio, [ruscher/sort-loteria](https://github.com/ruscher/sort-loteria), sem script anterior para auditar. O programa foi escrito do zero a partir da especificação.

## Requisitos que definem o desenho

- Um único script Bash, que funciona copiado sozinho para uma pasta vazia.
- Análise sem rede: a base dos cinco anos vai dentro do script, como texto que nunca é executado.
- Rede só quando a pessoa pede, com `--atualizar` ou `--corrigir`.
- Sugestão fixa igual para a mesma base, data e configuração; jogos novos a cada sorteio, sem repetir os do histórico.

## Dependências

| Programa | Uso | Sem ele |
| --- | --- | --- |
| `bash` 4.4 ou mais novo | tudo | não roda |
| `awk` (gawk, mawk ou BusyBox), `grep`, `coreutils` | cálculo e telas | não roda |
| `curl`, `jq`, `flock` | atualização | a base atual continua valendo e o programa diz o que instalar |

## Plano seguido

1. Baixar e conferir o histórico.
2. Escrever cálculo, telas e atualização.
3. Testar com dados temporários e API simulada, depois com a CAIXA.
4. Documentar, empacotar e publicar.

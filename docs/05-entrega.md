# Entrega

## Guia rápido

```sh
bash sort-loteria.sh
```

Escolha 1 para ver o mapa e a sugestão. Com a base de 31/12/2026, o jogo é 10 14 17 32 38 46, com e sem traços.

## Arquivos

| Arquivo | Conteúdo |
| --- | --- |
| `sort-loteria.sh` | o programa e a base, do concurso 2440 ao 3099 |
| `testes/executar.sh` | suíte com dados temporários e API simulada |
| `pkgbuild/PKGBUILD` | pacote para BigLinux, Manjaro e Arch |
| `docs/` | esta documentação e as imagens do README |

## Reproduzir a sugestão

```sh
bash sort-loteria.sh --jogo --data 2026-12-31
bash sort-loteria.sh --jogo --tinta --data 2026-12-31
bash sort-loteria.sh --jogo --json --data 2026-12-31
```

O campo `base.sha256` do JSON identifica os concursos usados. Se ele for igual em dois computadores, a sugestão também é, com a mesma opção `--tinta`.

## Nova versão

1. Troque as linhas de dados em `base_embutida` pelas de uma base atualizada e ajuste a data de `# conferida:`.
2. Mude `VERSAO` no script e `pkgver` no `PKGBUILD`; um teste exige que sejam iguais.
3. Rode os testes, publique a tag `v` com a versão e crie o release.

## Riscos residuais

- O serviço da CAIXA não tem contrato público e pode mudar. Nesse caso a atualização falha com aviso e a base atual continua valendo.
- A CAIXA pode corrigir um concurso antigo. `--atualizar` só confere o último; use `--corrigir N` para os demais.
- Entre um sorteio e a próxima atualização, a tela mostra o último concurso conhecido e a data da consulta.

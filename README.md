# 🍀 Sort Loteria

Sugere seis dezenas da Mega-Sena no terminal e mostra por que cada uma foi escolhida.

![Mapa de calor do volante com as seis dezenas sugeridas em destaque e o motivo de cada escolha](docs/imagens/mapa.png)

- 🔥 **Mapa de calor** das 60 dezenas nos quatro quadrantes do volante, com os concursos dos últimos cinco anos.
- 🎯 **Sugestão explicada**: quantas vezes cada dezena saiu e por que ela entrou no jogo.
- 🎟️ **Jogos novos a cada sorteio**, baseados no ranking completo e guardados em um histórico para nunca repetir.
- 🔍 **Análise dos seus jogos**: dezena por dezena, o quanto cada jogo é quente e o que ele teria acertado nos últimos cinco anos.
- 📴 **Funciona sem internet**: o histórico conferido na CAIXA vem dentro do programa.
- ♿ **Legível sem cores**: cada nível de calor também tem um símbolo.

> [!IMPORTANT]
> Este programa não aumenta a chance de ganhar. Todo jogo simples tem 1 chance em 50.063.860, e os sorteios passados não mudam o próximo.

## 📦 Instalar

### BigLinux, Manjaro e Arch

O `PKGBUILD` instala o comando `sort-loteria` e todas as dependências:

```sh
git clone https://github.com/ruscher/sort-loteria.git
cd sort-loteria/pkgbuild
makepkg -si
```

### Qualquer Linux, sem instalar

O programa é um arquivo só. Baixe e execute:

```sh
curl -fLO https://raw.githubusercontent.com/ruscher/sort-loteria/main/sort-loteria.sh
bash sort-loteria.sh
```

| Para | Precisa de |
| --- | --- |
| Ver o mapa, o ranking e os jogos | `bash` 4.4 ou mais novo, `awk`, `grep` e `coreutils` |
| Atualizar a base pela CAIXA | também `curl`, `jq` e `flock` (do `util-linux`) |

No Debian e no Ubuntu, `sudo apt install curl jq` completa a segunda linha.

## 🚀 Usar

Sem opções, o programa abre o menu. A opção 1 mostra o mapa e a sugestão:

```sh
bash sort-loteria.sh
```

![Menu do programa depois de sortear cinco jogos novos](docs/imagens/menu.png)

Para usar direto ou em scripts:

| Comando | Resultado |
| --- | --- |
| `bash sort-loteria.sh --mapa` | 🔥 mapa, sugestão e motivos |
| `bash sort-loteria.sh --mapa --tinta --sem-cor` | ✏️ com desempate por traços, comparado ao modo normal, sem cores |
| `bash sort-loteria.sh --ranking` | 🏆 as 60 dezenas em ordem, por quadrante |
| `bash sort-loteria.sh --jogo --data 2026-12-31` | 🎯 só as seis dezenas, para a data pedida |
| `bash sort-loteria.sh --jogos 5` | 🎟️ sorteia cinco jogos novos, um por linha |
| `bash sort-loteria.sh --jogos 5 --detalhes` | 🔎 cinco jogos novos, com o motivo de cada dezena |
| `bash sort-loteria.sh --analisar jogos.txt` | 🔍 analisa os seus jogos, um por linha no arquivo |
| `bash sort-loteria.sh --historico` | 🗂️ os jogos já sorteados, com data e hora |
| `bash sort-loteria.sh --jogo --json` | 🧩 resultado e dados do cálculo em JSON |
| `bash sort-loteria.sh --atualizar` | 🔄 busca na CAIXA só os concursos que faltam |
| `bash sort-loteria.sh --corrigir 2955` | 🩹 confere um concurso na CAIXA e corrige a base |
| `bash sort-loteria.sh --ajuda` | ❓ todos os comandos e opções |

### Analisar os seus jogos

Rode o comando, cole os jogos com seis dezenas por linha e termine com uma linha vazia:

```sh
bash sort-loteria.sh --analisar
```

![Análise de dois jogos, com o motivo de cada dezena, a média e os acertos no passado](docs/imagens/analise.png)

Para cada jogo, a tela mostra:

- 🔢 cada dezena com ocorrências, porcentagem, posição, calor e traços;
- 🌡️ a média do jogo e de quantas combinações possíveis ele é mais quente;
- 🏆 quantas vezes ele teria feito sena, quina ou quadra na janela, e o melhor resultado;
- 🎲 a chance de sena, quina e quadra no próximo concurso, igual para qualquer jogo.

## 🧮 Como as dezenas são escolhidas

### Sugestão fixa, no mapa e em `--jogo`

1. O volante é dividido em quatro quadrantes de 3 × 5 dezenas.
2. A dezena que mais saiu em cada quadrante entra no jogo: são quatro.
3. Das quatro segundas colocadas, entram as duas que mais saíram.
4. No empate, vale a menor dezena. Com `--tinta`, vale antes a que tem menos traços em um mostrador digital.

Ela só muda quando há concurso novo na base.

### Sorteio, em `--jogos` e na opção 5 do menu

Cada jogo sai na hora: uma dezena de cada quadrante e mais duas de quadrantes diferentes. Tudo o que o ranking mostra entra na conta:

| Dado do ranking | Efeito no sorteio |
| --- | --- |
| 🔢 Vezes que saiu (e a porcentagem) | quanto mais saiu, mais peso |
| 🔥 Nível de calor, de 1 a 5 | multiplica o peso |
| 🏅 Posição no quadrante, de 1ª a 15ª | multiplica o peso |
| ✏️ Traços | decidem a posição quando há empate |
| 🧭 Soma do quadrante | o que mais saiu tem mais chance de entrar com duas |

Os jogos de um mesmo sorteio não repetem dezenas, e um jogo do histórico não volta a sair.

O histórico fica em `~/.local/share/sort-loteria/jogos.tsv`. Para recomeçar, apague esse arquivo.

![Ranking das 60 dezenas por quadrante, com ocorrências, porcentagem e traços](docs/imagens/ranking.png)

## 📊 A base em números

| Dado | Valor em 31/12/2026 |
| --- | --- |
| Período analisado | 01/01/2022 a 31/12/2026 |
| Concursos | 659, do 2441 ao 3099 |
| Dezena que mais saiu | 10, com 88 vezes |
| Dezena que menos saiu | 26, com 46 vezes |
| Esperado por dezena | 65,9 vezes |
| Sugestão | 10 14 17 32 38 46 |

Os 659 concursos foram conferidos um a um no serviço de resultados da CAIXA.

## 📚 Documentação

- [Diagnóstico e requisitos](docs/00-diagnostico.md)
- [Histórico, fontes e atualização](docs/01-historico.md)
- [Estatística e limites](docs/02-estatistica.md)
- [Telas e comandos](docs/03-terminal.md)
- [Testes e desempenho](docs/04-testes.md)
- [Guia de entrega](docs/05-entrega.md)

## 🆘 Ajuda e contribuição

Relate problemas nas [issues do projeto](https://github.com/ruscher/sort-loteria/issues). Antes de enviar uma mudança, rode os testes:

```sh
shellcheck sort-loteria.sh testes/executar.sh
bash testes/executar.sh
```

## 👏 Créditos

| | |
| --- | --- |
| 👤 **Criação, desenvolvimento e melhorias de 2026** | **Rafael Ruscher** · [rruscher@gmail.com](mailto:rruscher@gmail.com) · [@ruscher](https://github.com/ruscher) |
| 🎱 **Resultados** | [Loterias CAIXA](https://loterias.caixa.gov.br/Paginas/Mega-Sena.aspx) |

Projeto independente, sem vínculo com a CAIXA. Não vende nem registra apostas.

## 📄 Licença

[GPL-3.0-or-later](LICENSE)

# ULTRA-BOT

Expert Advisor para MetaTrader 5 (MQL5).

Arquivo principal: `ULTRABOTv321FIXED_v322.mq5`

## Dependências

O EA depende dos seguintes cabeçalhos, que precisam estar na mesma pasta:

- `SwingEngine.mqh`
- `VolumeProfileEngine.mqh`
- `InternetAgent.mqh`
- `FreeDataAgent.mqh`
- `InstitutionalIdentification.mqh`

## Checagem automática

O repositório roda uma análise estática a cada push e pull request
(`.github/workflows/mql5-check.yml`). Ela **não substitui o MetaEditor** — é um
pré-filtro que pega, sem precisar do compilador da MetaQuotes, a classe de erro
que passou despercebida na v3.2.2: um `input` usado mas nunca declarado, que
impedia a compilação do EA inteiro.

Para rodar localmente:

```bash
python3 tools/mql5_check.py           # verifica todos os .mq5/.mqh
python3 tools/test_mql5_check.py      # autoteste do próprio checador
```

O que **derruba** a checagem (erro):

- delimitadores desbalanceados (`{}`, `()`, `[]`);
- identificador `InpXxx` usado sem declaração `input`/`sinput`/`extern`;
- argumento padrão declarado no protótipo **e** na definição (o MQL5 rejeita);
- função com protótipo, sem definição no arquivo, mas que é chamada;
- número de parâmetros divergente entre protótipo e definição.

O que gera apenas **aviso**:

- protótipo declarado, nunca definido e nunca chamado;
- divergência apenas no nome de um parâmetro;
- chamada a identificador não resolvido (pode ser função interna do MQL5 fora
  da lista do checador — confira antes de tratar como problema);
- `#include "arquivo.mqh"` local ausente do repositório. Os cinco cabeçalhos do
  EA não estão versionados aqui, então esse aviso é esperado.

O checador tem autoteste próprio (`tools/test_mql5_check.py`, 14 casos), que o
workflow executa **antes** da análise: um checador que parou de detectar coisas
é pior que nenhum, porque dá segurança falsa.

Validação da versão atual: o checador reprova a v3.2.2 (2 erros, incluindo o
`InpUseVI`) e aprova a v3.2.3.

## Versão 3.2.3 — revisão de lógica e programação

A v3.2.3 corrige 37 defeitos encontrados numa revisão linha a linha da v3.2.2.
Cada correção está marcada no código com uma etiqueta `[Rnn]` e um comentário
explicando o que estava errado antes.

### Bloqueador de compilação

| # | Defeito |
|---|---------|
| R01 | `InpUseVI` era usado em `DetectVolumeImbalances()` mas nunca declarado — o EA não compilava. |

### Lógica com impacto direto em entradas e saídas

| # | Defeito |
|---|---------|
| R02 | Os filtros das seções 10.1–10.5 (Swing Engine, Volume Profile, Internet Agent, Free Data Agent, Institutional Identification) liam `signal.signal` **antes** de a direção ser decidida: nunca executavam. Movidos para a seção 12B. |
| R03 | `signal.confidence` não controlava nada — o único teste que o lia (`> 0.8`) era inalcançável, tornando todos os boosts e penalidades de confiança aritmética descartada. Introduzidos `confidenceBase`, a razão de qualidade e o gate `InpConfidenceDecayFloor`. |
| R04 | `bufferATR` era copiado com offset 1 enquanto todos os demais buffers usavam offset 0. Os ~62 pontos que liam `bufferATR[1]` "para pegar a barra fechada" liam, na verdade, duas barras atrás. |
| R05 | `CheckBullishDivergence` / `CheckBearishDivergence` estavam com as comparações invertidas — detectavam divergência oculta em vez de regular. |
| R06 | `GetMACDDivergenceScore` multiplicava uma diferença de preço por `point` antes de comparar com um limiar em preço: a condição era inalcançável e o indicador (peso 14) devolvia sempre 0/0. |
| R07 | `DetectHarmonicPattern` lia os pontos X→D em ordem cronológica invertida. |
| R08 | `DetectBreakerBlocks` fazia `ArrayFree` no início, zerando `barsAge` e `tested` a cada candle. |
| R09 | `InitializeIndicators` ignorava falha crítica de buffers em contas de debug. |
| R10 | `ConfigureOperationMode` e `AdaptStrategyToRegime` desfaziam a calibração por ativo sem recriar os handles. |
| R11 | Todo o bloco `isNewCandle` do `OnTick` rodava antes de `UpdateIndicatorBuffers()`. |
| R12 | `DetectBOSOrderBlocks` rodava antes de `DetectSwingPoints`. |
| R13 | `CheckIndicatorReversal` era chamada dentro do loop de posições — O(N²) e fechamento durante a iteração. |
| R14 | O bypass de spread do Breakout Momentum era inalcançável. |
| R15 | `signal.reason` era sobrescrito com `=` na decisão final, apagando o rastro dos filtros. |
| R16 | `signal.confluence` quase sempre passava de 60, tornando o gate inócuo. |

### Diluição de sinal, vazamento e código morto

| # | Defeito |
|---|---------|
| R17 | `KILLZONE`, `SESSION_BIAS`, `VWAP` e `VWAP_MTF` nunca retornavam 0/0 e entravam no score ponderado em todos os ciclos. |
| R18 | `viZones[]` crescia sem limite (só marcava `active=false`). |
| R19 | `DetectBPRZones()` preenchia um array que ninguém lia. |
| R20 | `GetSeasonalProb` recarregava milhares de barras a cada sinal. |
| R21 | 18 funções mortas removidas; `InitializeDOM`/`ReleaseDOM` passaram a ser realmente usadas; protótipo sem definição eliminado. |
| R22 | `ManageOpenPositions` misturava `SelectByIndex` com `PositionSelectByTicket`. |
| R23 | `CheckPartialTP` media posições vendidas pelo bid em vez do ask. |
| R24 | Log de breakeven dividia por `_Digits` em vez de `point`. |
| R25 | `IsSpreadAcceptable` e `CheckSpread` usavam conversões de pip diferentes. |
| R26 | `CheckCandlePatterns` nunca retornava Morning/Evening Star e o Doji engolia Hammer e Shooting Star. |
| R27 | Filtro RSI+BB duplicado com limiares conflitantes. |
| R28 | `stats.maxDrawdown` e `stats.peakBalance` nunca eram atualizados. |
| R29 | A acurácia do ensemble de ML podia colapsar para ~0. |
| R30 | `DetectSwingPoints` era condicional, mas Elliott, CHoCH, harmônicos, BOS e o SL estrutural dependem dele. |
| R31 | `AddSRLevel` deixava `strength` passar de 10, quebrando a escala usada pelos testes de nível "forte". |
| R32 | `CalculateVolatilityPercentile` usava um offset de ATR inconsistente. |
| R33 | O comentário da ordem podia passar dos 31 caracteres do MT5. |
| R34 | `GetKillzoneScore` calculava `barsInSession` e descartava. |
| R35 | `OnTimer` podia bloquear até 15 s por hora no `WebRequest` de licença. |
| R36 | `aguardandoExecucao` era inoperante em modo síncrono. |
| R37 | `GetVIScore` e `GetBPRScore` comparavam diferenças de preço contra um ATR convertido para pontos. |

## Novos parâmetros

| Parâmetro | Padrão | Função |
|-----------|--------|--------|
| `InpUseVI` | `true` | Ativa as zonas de Volume Imbalance (input que faltava). |
| `InpWeightVI` | `8.0` | Peso do VI no score (antes fixo no código). |
| `InpVIMaxZones` | `60` | Teto de zonas VI mantidas em memória. |
| `InpUseBPR` | `true` | Ativa o Balanced Price Range. |
| `InpWeightBPR` | `10.0` | Peso do BPR no score (antes fixo no código). |
| `InpConfidenceDecayFloor` | `0.55` | Piso de qualidade: rejeita o sinal quando as penalidades acumuladas derrubam a confiança abaixo desta fração da original. `0` desliga. |

## Aviso

Este robô é apenas uma ferramenta de automação e **não garante resultados ou
lucros**. Operações em conta real envolvem risco de perda total e são
responsabilidade exclusiva do usuário.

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
python3 tools/weight_audit.py         # distribuição de peso do score
python3 tools/test_weight_audit.py    # autoteste da auditoria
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

O checador e a auditoria de pesos têm autoteste próprio
(`tools/test_mql5_check.py`, 14 casos; `tools/test_weight_audit.py`, 8 casos),
que o workflow executa **antes** de rodar qualquer um dos dois: uma ferramenta
que parou de detectar coisas é pior que nenhuma, porque dá segurança falsa.

Validação da versão atual: o checador reprova a v3.2.2 (2 erros, incluindo o
`InpUseVI`) e aprova a v3.2.3 e a v3.2.4.

## Auditoria de pesos

`tools/weight_audit.py` soma o peso nominal dos componentes do score por
**família** — componentes que leem essencialmente a mesma informação. Roda no
mesmo workflow, de forma **informativa** (nunca derruba o build).

Ele existe porque o peso real de uma família não aparecia em lugar nenhum do
código. O peso nominal do MACD é um `input` de 8 pontos; a soma dos seis
componentes que liam o MACD era 74 — 15,2% de todo o voto. Ninguém decidiu
isso, aconteceu por acúmulo.

O relatório é o peso **nominal**. Em tempo de execução ele ainda é ajustado
por regime, classificação leading/lagging e confirmação temporal.

Estado atual (v3.2.4, 37 componentes, peso total 455):

| Família | Peso | % |
|---------|------|---|
| Breakout/Vol | 133 | 29,2% |
| ICT/SMC | 111 | 24,4% |
| Tendência | 43 | 9,5% |
| MACD | 42 | 9,2% |
| Osciladores | 41 | 9,0% |
| Fluxo/Volume | 32 | 7,0% |
| Padrões | 26 | 5,7% |
| VWAP | 20 | 4,4% |
| Contexto | 7 | 1,5% |

A concentração em Breakout/Vol vem quase toda de `BREAKOUT_MOMENTUM`, que
sozinho vale 50 pontos (11% do voto) quando ativo. **Isso ainda não foi
tratado** — está registrado aqui para não sumir de vista.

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

## Versão 3.2.4 — consolidação da família MACD

Seis componentes do score liam o MACD e somavam **74 de 487 pontos de peso —
15,2% de todo o voto**, para um indicador cujo peso nominal (`InpWeightMACD`)
é 8. Três deles liam literalmente o mesmo `bufferMACDHist` em recortes
diferentes do mesmo movimento, então disparavam juntos por construção: uma
opinião contada três vezes, não confluência.

| # | Mudança |
|---|---------|
| R38 | `MACD`, `MACD_FAST`, `MACD_ACCEL` e `MACD_ZC` viraram recortes internos de `GetMACDCompositeScore` e produzem **um** voto, de peso `InpWeightMACD * 2` (16). |
| R38 | `MACD_DIVERGENCE` segue separado de propósito: mede desacordo entre preço e indicador, não o estado do indicador. |
| R38 | `MACD_VWAP_PB` caiu de `InpWeightVWAP * 1.5` (18) para `InpWeightVWAP` (12) — é um sinal de VWAP com o MACD confirmando, e o multiplicador inflava as duas famílias ao mesmo tempo. |
| R38 | `GetIndicatorType("MACD")` passou de `TYPE_LAGGING` para `TYPE_NEUTRAL`: o composto agora mistura recortes leading e lagging, e aplicar qualquer um dos multiplicadores classificaria errado metade dele. |
| R38 | `CheckTimeConfirmation("MACD")` deixou de reprovar por definição a virada de direção. Isso cortava o peso pela metade exatamente no momento que os recortes precoces existem para detectar. A virada continua sendo confirmada, mas pelo histograma em barras fechadas. |

**Resultado:** família MACD de **74/487 (15,2%)** para **42/455 (9,2%)**.
Continua sendo o indicador isolado mais pesado do robô, agora com peso
proporcional ao que ele é.

Como combina: cada lado recebe o **maior** score entre os quatro recortes,
com um bônus pequeno de concordância (0,85× com um recorte ativo até 1,00×
com os quatro). A capacidade de detecção é preservada — qualquer recorte
sozinho ainda gera voto — sem que a concordância entre leituras redundantes
multiplique o peso.

### O que esta versão NÃO faz

- **Não melhora o winrate por si só.** Ela corrige a *aritmética* do voto.
  O efeito esperado é o gap entre `buyPct` e `sellPct` ficar mais honesto,
  o que abre espaço para revisar o `gapThreshold` (hoje rebaixado até 2,5).
  **O `gapThreshold` não foi alterado** — mexer no limiar de decisão é uma
  mudança de comportamento e precisa de validação própria.
- **Não foi validada contra resultado financeiro.** O robô ainda não registra
  atribuição de P&L por componente, então não existe forma de medir se
  qualquer poda ajudou ou atrapalhou. Compile no MetaEditor e valide no
  Strategy Tester antes de operar.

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

//+------------------------------------------------------------------+
//|ULTRA TRADING BOT                                                 |
//+------------------------------------------------------------------+
#property copyright "Ultra Trading Bot"
#property link      ""
#property version   "3.2.4"

#include "SwingEngine.mqh"
#include "VolumeProfileEngine.mqh"
#include "InternetAgent.mqh"
#include "FreeDataAgent.mqh"
#include "InstitutionalIdentification.mqh"
// ============================================================
// ULTRA-BOT v3.2.4 — Revisão de lógica, programação e pesos
// ------------------------------------------------------------
// Esta versão corrige 37 defeitos identificados na revisão do
// código v3.2.2. Os grupos abaixo resumem o que mudou.
//
// [R01] InpUseVI não declarado — impedia a compilação.
// [R02] Filtros 10.1-10.5 (Swing/VolProfile/Agents) eram código
//       morto: liam signal.signal antes da decisão ser tomada.
//       Movidos para depois da decisão (bloco 12B).
// [R03] signal.confidence não controlava nada (nunca passava de
//       0.8). Agora há confidenceBase + qualityRatio e um gate
//       real (InpConfidenceDecayFloor).
// [R04] bufferATR estava 1 barra à frente dos demais buffers
//       (CopyBuffer com offset 1). Alinhado em offset 0: agora
//       [0]=barra viva e [1]=última fechada, como os comentários.
// [R05] CheckBullish/BearishDivergence com comparações invertidas
//       (detectavam divergência oculta, não regular).
// [R06] GetMACDDivergenceScore multiplicava por point em vez de
//       comparar direto — divergência nunca disparava.
// [R07] DetectHarmonicPattern lia X..D em ordem cronológica
//       invertida (D era o swing mais antigo).
// [R08] DetectBreakerBlocks fazia ArrayFree no início, zerando
//       barsAge/tested a cada candle.
// [R09] InitializeIndicators ignorava falha crítica em conta de
//       debug (if(!debugEhPermitido) return false).
// [R10] ConfigureOperationMode/AdaptStrategyToRegime desfaziam
//       AdjustParametersForAsset sem recriar handles.
// [R11] Bloco isNewCandle do OnTick rodava antes de
//       UpdateIndicatorBuffers (buffers da barra anterior).
// [R12] DetectBOSOrderBlocks rodava antes de DetectSwingPoints.
// [R13] CheckIndicatorReversal era chamada dentro do loop de
//       posições (O(N²) + fechamento durante a iteração).
// [R14] Bypass de spread do Breakout Momentum era inalcançável
//       (CheckSpread bloqueava antes em OnTick).
// [R15] signal.reason sobrescrito com '=' na decisão final.
// [R16] signal.confluence quase sempre >= 60 (gate inócuo).
// [R17] KILLZONE/SESSION_BIAS/VWAP/VWAP_MTF nunca retornavam 0/0
//       e diluíam o score ponderado.
// [R18] viZones crescia sem limite.
// [R19] bprZones era calculado e nunca usado.
// [R20] GetSeasonalProb recarregava milhares de barras por sinal.
// [R21] Remoção de 18 funções mortas + protótipo sem definição.
// [R22] ManageOpenPositions misturava SelectByIndex com
//       PositionSelectByTicket.
// [R23] CheckPartialTP comparava SELL contra bid (deve ser ask).
// [R24] Log do breakeven dividia por _Digits em vez de point.
// [R25] IsSpreadAcceptable e CheckSpread usavam conversões
//       diferentes de pips.
// [R26] CheckCandlePatterns nunca retornava Morning/Evening Star.
// [R27] Filtro RSI+BB duplicado (GWS §11 e OnTick) com limiares
//       conflitantes.
// [R28] stats.maxDrawdown/peakBalance nunca eram atualizados.
// [R29] Acurácia do ensemble ML podia colapsar para ~0.
// [R30] DetectSwingPoints era condicional, mas Elliott, CHoCH,
//       Harmônico, BOS e SL estrutural dependem dele.
// [R31] AddSRLevel deixava strength passar de 10.
// [R32] CalculateVolatilityPercentile usava offset de ATR
//       inconsistente.
// [R33] Comentário da ordem podia passar de 31 caracteres.
// [R34] GetKillzoneScore calculava barsInSession e descartava.
// [R35] OnTimer bloqueava até 15s por hora no WebRequest.
// [R36] aguardandoExecucao era inoperante em modo síncrono.
// [R37] GetVIScore/GetBPRScore misturavam unidades (preço x pontos).
// ------------------------------------------------------------
// v3.2.4 — consolidação da família MACD
//
// [R38] Seis componentes do score liam o MACD: "MACD"(8),
//       "MACD_FAST"(6), "MACD_ACCEL"(12), "MACD_DIVERGENCE"(14),
//       "MACD_ZC"(16) e "MACD_VWAP_PB"(18) — 74 de 487 pontos
//       de peso total, 15,2% do voto, para um indicador de peso
//       nominal 8. Três deles liam literalmente o mesmo
//       bufferMACDHist em recortes diferentes do mesmo
//       movimento, então disparavam juntos por construção: uma
//       opinião contada três vezes, não confluência.
//       Os quatro recortes de ESTADO do MACD (clássico, fast
//       3-10-16, aceleração do histograma e cruzamento de zero)
//       passaram para GetMACDCompositeScore e agora produzem UM
//       voto, de peso InpWeightMACD*2. MACD_DIVERGENCE segue
//       separado — mede desacordo entre preço e indicador, não o
//       estado do indicador. MACD_VWAP_PB caiu de
//       InpWeightVWAP*1.5 para InpWeightVWAP.
//       Família MACD: 74/487 (15,2%) -> 42/455 (9,2%).
//       Medido por tools/weight_audit.py, que passou a existir
//       nesta versão justamente para essa soma ficar visível.
//       Efeitos colaterais tratados junto: "MACD" saiu de
//       TYPE_LAGGING para TYPE_NEUTRAL (virou composto de
//       recortes leading e lagging) e CheckTimeConfirmation
//       deixou de reprovar por definição a virada de direção,
//       que é justamente o que os recortes precoces detectam.
//
//       ATENÇÃO: esta mudança corrige a ARITMÉTICA do voto. Ela
//       não foi validada contra resultado financeiro, porque o
//       robô ainda não registra atribuição de P&L por
//       componente. Valide no Strategy Tester antes de operar.
// ============================================================
//#property icon      "\\Images\\ultra-bot.ico"
#property description "Este robô é apenas uma ferramenta de automação e NÃO garante resultados ou lucros."
#property description "Operações em conta real envolvem risco de perda total e são responsabilidade exclusiva do usuário."
#property description "Ao ativar \"Permitir Algotrading\", declaro estar ciente dos riscos envolvidos. O desenvolvedor não responde"
#property description "nem se responsabiliza por danos, prejuízos, falhas técnicas, corretora, conexão, internet ou uso indevido. "

#property strict

#include <Trade\Trade.mqh>
#include <Trade\SymbolInfo.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\AccountInfo.mqh>
#include <Indicators\Trend.mqh>
#include <Indicators\Oscilators.mqh>
#include <Arrays\ArrayLong.mqh>
#include <Arrays\ArrayString.mqh>
//#include <limits.mqh>
//#include <Calendar\Calendar.mqh>
#define M_PI 3.14159265358979323846

//+------------------------------------------------------------------+
//| ENUMERAÇÕES                                                       |
//+------------------------------------------------------------------+
enum ENUM_OPERATION_MODE {
    MODE_SCALPING_M1 = 0,    // Scalping M1 Turbo
    MODE_DAYTRADE = 1,       // Day Trade M5/H1
    MODE_SWING = 2,          // Swing Trade H4/D1
    MODE_AUTOMATIC = 3       // Modo Automático Adaptativo
};

enum ENUM_ASSET_CATEGORY {
    CAT_FOREX_MAJOR = 0,
    CAT_FOREX_MINOR = 1,
    CAT_INDICES = 2,
    CAT_METALS = 3,
    CAT_ENERGY = 4,
    CAT_CRYPTO = 5,
    CAT_UNKNOWN = 6
};

enum ENUM_SIGNAL_TYPE {
    SIGNAL_NONE = 0,
    SIGNAL_BUY = 1,
    SIGNAL_SELL = 2,
    SIGNAL_HOLD = 3
};

enum ENUM_MARKET_REGIME {
    REGIME_TRENDING_UP = 0,
    REGIME_TRENDING_DOWN = 1,
    REGIME_RANGING = 2,
    REGIME_VOLATILE = 3,
    REGIME_UNKNOWN = 4
};

enum ENUM_CANDLE_PATTERN {
    PATTERN_NONE = 0,
    PATTERN_DOJI = 1,
    PATTERN_HAMMER = 2,
    PATTERN_SHOOTING_STAR = 3,
    PATTERN_ENGULFING_BULL = 4,
    PATTERN_ENGULFING_BEAR = 5,
    PATTERN_MORNING_STAR = 6,
    PATTERN_EVENING_STAR = 7
};

//+------------------------------------------------------------------+
//| INPUT PARAMETERS - CONFIGURAÇÕES GERAIS                          |
//+------------------------------------------------------------------+
input group "=== CONFIGURAÇÕES ACESSO ==="
sinput string  emailUsuario = ""; // Email usuario
input group "=== CONFIGURAÇÕES GERAIS ==="
input ENUM_OPERATION_MODE InpOperationMode = MODE_AUTOMATIC;
input double   InpRiskPercent = 1.0;
input double   InpMaxLotSize = 5.0;
input double   InpMinLotSize = 0.01;
input int      InpMagicNumber = 202412;
input double   InpSpreadMax = 0;                                 // Spread Máximo [ 0 = automatico]
input bool     InpUseML = true;
input bool     InpUseEnsembleML = true;                          // Usar Ensemble de ML
input int      InpMaxDailyTrades = 50;
input int      InpDelayBetweenTrades = 60;
input int      InpMaxConcurrentPositions = 3;                    // Máximo de posições simultâneas

input group "=== STOP LOSS / TAKE PROFIT ==="
input double   InpDailyStopLossUSD = 500.0;
input double   InpDailyStopLossPercent = 5.0;
input double   InpDailyTakeProfitUSD = 1000.0;
input double   InpMinRiskReward = 1.5;
input bool     InpUseDynamicSL = true;
input double   InpATRMultiplierSL = 1.5;
input bool     InpUseDynamicTP = true;
input double   InpATRMultiplierTP = 2.5;
input bool     InpUseChandelierExit = true;                      // Usar Chandelier Exit

input group "=== PARTIAL TP (BOOKING PARCIAL) ==="
input bool     InpUsePartialTP       = true;         // Booking parcial de 50-60% da posição
input double   InpPartialTPPercent   = 55.0;         // % do TP original para booking parcial
input double   InpPartialCloseRatio  = 0.50;         // Fechar 50% da posição no partial TP
input bool     InpMoveSLToBreakeven  = true;         // Mover SL para breakeven após partial TP
input double   InpBreakevenMinPct    = 30.0;         // % mínimo do TP para ativar trailing stop (0=usar ATR)
input double   InpTrailingStepMult   = 1.5;          // Multiplicador ATR para step do trailing (1.0-3.0)

input group "=== STOP LOSS POR VALOR POR TRADE ==="
input bool     InpUseValueBasedSL = true;                        // Ativar Stop Loss por valor
input double   InpMaxLossPerTradeUSD = 100.0;                    // Perda máxima por trade em USD
input bool     InpUseDynamicValueSL = true;                      // Ajustar dinamicamente pelo lote
input double   InpMaxLossPercentPerTrade = 2.0;                  // Perda máxima % por trade
input double   InpMinLotRiskMultiple = 3.0;                      // Risco máx c/ lote mínimo (x vezes o limite)

input group "=== TRAILING STOP ==="
input bool     InpUseTrailingStop = true;
input int      InpTrailingStart = 20;
input int      InpTrailingStep = 10;
input bool     InpTrailingDynamic = true;
input bool     InpUseParabolicSAR = false;                       // Trailing por Parabolic SAR

input group "=== GESTÃO DE LOTE INTELIGENTE ==="
input bool     InpUseDynamicLot = true;
input bool     InpUseKellyCriterion = true;                      // Usar Critério de Kelly
input double   InpKellyFraction = 0.25;                          // Fração de Kelly (conservador)
input double   InpLotIncrementProfit = 0.01;
input int      InpConsecutiveLossesReset = 3;
input double   InpLotDecrementLoss = 0.01;
input bool     InpUseAntiMartingale = true;                      // Sistema Anti-Martingale

input group "=== WATCHDOG DE CONEXÃO ==="
input bool   InpEnableWatchdog = true;          // Ativar monitor de conexão
input int    InpWatchdogCheckInterval = 5;      // Verificação a cada (segundos)
input int    InpWatchdogTimeout = 30;           // Alerta após (segundos sem ticks)
input bool   InpWatchdogAttemptRecovery = true; // Tentar recuperação automática

input group "=== CALENDÁRIO ECONÔMICO NATIVO MQL5 ==="
input bool     InpUseNewsFilter = true;
input int      InpNewsMinutesBefore = 30;
input int      InpNewsMinutesAfter = 30;
input bool     InpCloseBeforeNews = true;
input bool     InpTradeNewsDirection = false;
input int      InpMinNewsImportance = 2;                         // 1=Low, 2=Medium, 3=High
input bool     InpFilterByCurrency = true;                       // Filtrar por moeda do par
input bool     InpUseEconomicCalendarAPI = true;                 // Usar API nativa do MQL5

input group "=== INDICADORES TÉCNICOS - PESOS ==="
input double   InpWeightMA = 8.0;
input double   InpWeightRSI = 15.0;
input double   InpWeightMACD = 8.0;
input double   InpWeightADX = 5.0;
input double   InpWeightStoch = 12.0;
input double   InpWeightCCI = 12.0;
input double   InpWeightBB = 5.0;
input double   InpWeightWilliams = 2.0;
input double   InpWeightVolume = 10.0;
input double   InpWeightSR = 7.0;
input double   InpWeightCandlePattern = 20.0;
input double   InpWeightROC = 15.0;

input group "=== PARÂMETROS INDICADORES ==="
input int      InpRSIPeriod = 14;
input int      InpRSIOverbought = 70;
input int      InpRSIOversold = 30;
input int      InpMACDFast = 12;
input int      InpMACDSlow = 26;
input int      InpMACDSignal = 9;
input int      InpADXPeriod = 14;
input int      InpADXMinStrength = 25;
input int      InpStochK = 14;
input int      InpStochD = 3;
input int      InpStochSlowing = 3;
input int      InpStochOversold = 20;                            // Estocástico Sobrevendido
input int      InpStochOverbought = 80;                          // Estocástico Sobrecomprado
input int      InpCCIPeriod = 20;
input int      InpCCIOversold = -100;                            // CCI Sobrevendido
input int      InpCCIOverbought = 100;                           // CCI Sobrecomprado
input int      InpBBPeriod = 20;
input double   InpBBDeviation = 2.0;
input int      InpATRPeriod = 14;
input int      InpWilliamsPeriod = 14;
input int      InpWilliamsOversold = -80;                        // Williams %R Sobrevendido
input int      InpWilliamsOverbought = -20;                      // Williams %R Sobrecomprado

input group "=== MÉDIAS MÓVEIS ==="
input int      InpMA9Period = 9;
input int      InpMA21Period = 21;
input int      InpMA50Period = 50;
input int      InpMA200Period = 200;
input ENUM_MA_METHOD InpMAMethod = MODE_EMA;

input group "=== SUPORTE E RESISTÊNCIA ==="
input bool     InpUseSR = true;
input int      InpSRLookback = 100;
input int      InpSRMinDistance = 10;
input bool     InpUsePivotPoints = true;
input bool     InpUseFibonacci = true;

input group "=== FILTRO DE TENDÊNCIA PRINCIPAL ==="
input bool     InpUseMainTrendFilter = true;           // Ativar filtro
input ENUM_TIMEFRAMES InpMainTrendTF = PERIOD_H1;      // Timeframe da tendência
input int       InpMainTrendMAPeriod = 200;            // Período da média

input group "=== SUPER TREND ==="
input bool     InpUseSuperTrend     = true;         // Ativar filtro SuperTrend
input int      InpSTperiod          = 10;           // Período ATR do SuperTrend
input double   InpSTmultiplier      = 3.0;          // Multiplicador do SuperTrend
input ENUM_TIMEFRAMES InpSTtimeframe = PERIOD_CURRENT; // Timeframe do SuperTrend
input bool     InpSTasHardFilter    = true;         // ST age no MTF: bloqueia Camada 1 e desempata Camada 3
input bool     InpSTinScores        = true;         // Incluir como score ponderado
input double   InpSTweight          = 15.0;         // Peso no score final

input group "=== FILTRO DE FORÇA DA TENDÊNCIA ==="
input bool     InpUseADXFilter = true;               // Ativar filtro de força baseado no ADX do timeframe superior
input int      InpADXStrengthLevel = 25;             // Nível mínimo de ADX para considerar tendência forte
input ENUM_TIMEFRAMES InpADXFilterTF = PERIOD_H1;    // Timeframe para o ADX (ex: H1)

input group "=== MACHINE LEARNING AVANÇADO ==="
input int      InpMLNeurons = 20;                                // Neurônios aumentados
input double   InpMLLearningRate = 0.001;
input int      InpMLMinSamples = 200;
input int      InpMLBatchSize = 32;                              // Tamanho do batch
input bool     InpMLOnlineTraining = true;
input double   InpMLConfidenceThreshold = 0.65;
input int      InpMLLookbackBars = 100;                          // Barras para análise
input bool     InpUseFeatureEngineering = true;                  // Engenharia de features

input group "=== HORÁRIOS DE TRADING ==="
input int      InpStartHour = 0;
input int      InpEndHour = 24;
input bool     InpTradeMonday = true;
input bool     InpTradeTuesday = true;
input bool     InpTradeWednesday = true;
input bool     InpTradeThursday = true;
input bool     InpTradeFriday = true;
input bool     InpTrade24Hours = true;

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
input group "=== FAIR VALUE GAP (FVG) CONFIGURAÇÕES AVANÇADAS ==="
input bool     InpUseFVG = false;                    // Ativar FVG (comece desligado!)
input int      InpFVGMinPoints = 30;                  // Gap mínimo em pontos
input bool     InpUseATRFilters = true;               // Usar filtro ATR adaptativo
input bool     InpIgnoreOverlaps = true;              // Ignorar FVGs sobrepostos
input int      InpFVGLookback = 100;                   // Candles para detectar
input int      InpFVGMaxBars = 50;                     // Máx candles ativo sem toque
input int      InpFVGMaxMitigatedBars = 20;            // Máx candles após mitigação
input int      InpFVGMaxAge = 120;                      // Máx idade em minutos
input bool     InpPrintFVGs = true;                     // Logar detecções
input color    InpColorFVG_Buy = clrGreen;              // Cor FVG compra
input color    InpColorFVG_Sell = clrRed;               // Cor FVG venda
input color    InpColorFVG_Mitigated = clrPurple;       // Cor FVG mitigado
input color    InpColorIFVG = clrOrange;                 // Cor IFVG
input double   InpFVGWeight = 5.0;                      // Peso na decisão final

input group "=== SMC CONFIGURATIONS ==="
input bool     InpUseMarketStructure = true;        // Usar Market Structure
input double   InpWeightMktStruct = 10.0;           // Peso da Market Structure
input bool     InpUseOrderBlocks = true;            // Usar Order Blocks
input double   InpWeightOrderBlock = 8.0;           // Peso dos Order Blocks
input int      InpOrderBlockMaxAge = 50;            // Idade máxima (candles) dos Order Blocks
input bool     InpUseLiquidityGrab = true;          // Usar Liquidity Grab
input double   InpWeightLiqGrab = 12.0;             // Peso do Liquidity Grab
input double   InpOrderBlockProximity = 15;         // Distância em pontos para considerar Order Blo
input double   InpOBVolumeMultiplier = 1.5;        // Multiplicador de volume para Order Blocks
input int      InpOBConsecutiveCandles = 2;         // Velas consecutivas para confirmar OB


input group "=== DEPTH OF MARKET CONFIGURATIONS ==="
input bool     InpUseDOM = true;                 // Usar Depth of Market
input double   InpWeightDOM = 15.0;               // Peso do DOM na decisão
input int      InpDOMProximityPoints = 30;        // Distância em pontos para considerar volume próximo
input double   InpDOMWallThresholdPercent = 20.0; // % do volume total para considerar "parede"
input int      InpDOMDataTimeout = 5;             // Timeout em segundos para considerar dados obsoletos

input group "=== ICT: VOLUME IMBALANCE / BPR ==="
// [R01] InpUseVI era usado em DetectVolumeImbalances() mas nunca declarado.
//       Sem esta linha o EA não compila.
input bool     InpUseVI = true;                   // Usar Volume Imbalance (zonas de volume)
input double   InpWeightVI = 8.0;                 // Peso do Volume Imbalance
input int      InpVIMaxZones = 60;                // [R18] Máximo de zonas VI mantidas em memória
input bool     InpUseBPR = true;                  // Usar Balanced Price Range (FVGs opostos)
input double   InpWeightBPR = 10.0;               // Peso do BPR

input group "=== CONFLUÊNCIA E FILTROS ==="
input int      InpMinConfluence = 60;                            // Score mínimo (0-100)
// [R03] Piso de qualidade: o sinal é descartado quando as penalidades
//       acumuladas derrubam a confiança abaixo desta fração da confiança
//       original. 1.0 = qualquer penalidade rejeita; 0 = filtro desligado.
input double   InpConfidenceDecayFloor = 0.55;                   // Piso de decaimento da confiança (0=off)
input bool     InpRequireMTFConfirm = true;                      // Confirmação Multi-Timeframe
input bool     InpUseMarketRegimeFilter = true;                  // Filtrar por regime de mercado
input bool     InpUseVolatilityFilter = true;                    // Filtrar por volatilidade
input double   InpVolatilityThreshold = 50.0;                    // Threshold volatilidade (%)
input int      InpVolatilityLookback = 50;                       // Períodos para cálculo de volatil

input group "=== AJUSTES FINOS DE SINAL ==="
input double   InpStrongSignalThreshold = 0.7;                    // Score mínimo para considerar um sinal "forte" (0.7 = 70%)
input double   InpAgreementRatio = 0.3;                           // Concordância mínima de sinais fortes (0.3 = 30%)
input double   InpVeryStrongThreshold   = 0.85;                   // Score mínimo para considerar um sinal "muito forte"

//+------------------------------------------------------------------+
//| NOVOS CONCEITOS (Harmônico, Sazonalidade, Monte Carlo, Multi-Tendência)
//+------------------------------------------------------------------+
input group "=== NOVOS CONCEITOS ==="
input bool     InpUseHarmonic = true;                     // Usar Padrões Harmônicos
input double   InpWeightHarmonic = 8.0;                   // Peso dos Harmônicos
input double   InpHarmonicTolerance = 0.05;               // Tolerância para razões de Fibonacci

input bool     InpUseSeasonal = true;                     // Usar Sazonalidade
input double   InpWeightSeasonal = 2.0;                   // Peso da Sazonalidade
input int      InpSeasonalLookbackDays = 30;              // Dias para análise sazonal

input bool     InpUseMonteCarloWeight = true;              // Usar simulação Monte Carlo (filtro)
input double   InpMonteCarloWeight = 15.0;                // Peso na decisão final (se usado como indicador)
input int      InpMonteCarloSimulations = 1000;           // Número de simulações
input double   InpMonteCarloMinProb = 0.6;                // Probabilidade mínima para aceitar trade

input bool     InpUseMultiTrend = true;                   // Usar Tendência Multi-Fator
input double   InpWeightMultiTrend = 15.0;                // Peso da Tendência Multi-Fator

input double   InpWeightSmartMoney = 20.0;                // Peso global do Smart Money (agrupado)

input group "=== VWAP (Volume Weighted Average Price) ==="
input bool     InpUseVWAP          = true;   // Ativar VWAP como confluência
input double   InpWeightVWAP       = 12.0;   // Peso do VWAP no score final
input bool     InpVWAPUseBands     = true;   // Usar bandas ±1σ e ±2σ do VWAP
input double   InpVWAPBandMult1    = 1.0;    // Multiplicador 1ª banda (1σ)
input double   InpVWAPBandMult2    = 2.0;    // Multiplicador 2ª banda (2σ)
input bool     InpVWAPPrintLog     = false;  // Log detalhado do VWAP
input bool     InpUseVWAPMTF        = true;   // VWAP do TF superior como confluência
input double   InpWeightVWAPMTF     = 8.0;    // Peso do VWAP MTF (confirmador HTF)

input group "=== ONDAS DE ELLIOTT ==="
input bool     InpUseElliottWaves   = true;   // Ativar análise de Ondas de Elliott
input double   InpWeightElliott     = 18.0;   // Peso das Ondas de Elliott
input double   InpElliottFibTol     = 0.12;   // Tolerância Fibonacci (0.12 = ±12%)
input bool     InpElliottPrintLog   = false;  // Log detalhado das ondas

input group "=== BREAKOUT MOMENTUM (ANTI-SPIKE) ==="
input bool   InpUseBreakoutMomentum  = true;   // Ativar detector de breakout explosivo (bar[0])
input double InpBMMinBodyPct         = 0.60;   // Corpo mínimo do candle vivo (60% do range)
input double InpBMMinATRMult         = 0.80;   // Tamanho mínimo do candle vs ATR (0.8×)
input double InpBMSpreadMultiplier   = 2.5;    // Permite spread até 2.5× o limite normal durante spike
input double InpBMWeightMultiplier   = 2.0;    // Multiplicador de peso do score no breakout
input int    InpBMCooldownBars       = 3;      // Barras de cooldown após um breakout entry
input bool   InpBMRequireVolume      = true;   // Exigir volume acima da média no breakout
input double InpBMVolumeMinMult      = 1.5;    // Volume mínimo vs média (1.5× = 50% acima)
input bool   InpBMPrintLog           = true;   // Log detalhado do Breakout Momentum

// Estrutura para Killzones de sessão
struct SessionKillzone {
    int startHourUTC;   // hora UTC de início
    int endHourUTC;     // hora UTC de fim
    string name;        // nome da sessão
    bool isActive;      // se está ativa agora
    double qualityMult; // multiplicador de qualidade do sinal (1.0-2.0)
};

// Estrutura para Premium/Discount zones
struct PremiumDiscountZone {
    double rangeHigh;    // máxima do range de referência
    double rangeLow;     // mínima do range de referência
    double equilibrium;  // 50% do range
    double premiumTop;   // zona premium (acima de 50%)
    double discountBot;  // zona discount (abaixo de 50%)
    bool   inPremium;    // preço atual em premium
    bool   inDiscount;   // preço atual em discount
    double currentPct;   // posição % dentro do range (0-100)
};

// Estrutura para CHoCH (Change of Character)
struct CHoCHContext {
    bool     detected;
    bool     isBullish;       // true = CHoCH bullish (possível reversão de baixa para alta)
    double   chochLevel;      // nível da quebra
    datetime detectedTime;
    int      barsAge;         // candles desde a detecção
    bool     confirmed;       // confirmado por 2ª barra
};
CHoCHContext g_choch;

// Estrutura para Equal Highs/Lows (alvos de liquidez)
struct EqualLevelCluster {
    double price;
    bool   isHigh;            // true = equal highs, false = equal lows
    int    touchCount;        // quantas vezes foi tocado
    bool   swept;             // já foi varrido
    datetime lastTouch;
};
EqualLevelCluster equalLevels[];


// ════════════════════════════════════════════════════════════════════
// ONDAS DE ELLIOTT — Estruturas
// ════════════════════════════════════════════════════════════════════
enum ENUM_ELLIOTT_WAVE {
    EW_NONE        = 0,  // Contagem não identificada
    EW_WAVE_1      = 1,  // Impulso — Onda 1 (início do movimento)
    EW_WAVE_2      = 2,  // Correção — fim da Onda 2 → ENTRY BUY/SELL
    EW_WAVE_3      = 3,  // Impulso — Onda 3 em andamento (mais forte)
    EW_WAVE_4      = 4,  // Correção — fim da Onda 4 → ENTRY BUY/SELL
    EW_WAVE_5      = 5,  // Impulso final — Onda 5 (exaustão próxima)
    EW_WAVE_5_END  = 6,  // Fim da Onda 5 → REVERSÃO esperada
    EW_WAVE_A      = 7,  // Correção A (após impulso)
    EW_WAVE_B      = 8,  // Correção B (bounce dentro da correção)
    EW_WAVE_C      = 9,  // Correção C → ENTRY contra-tendência (fim correção)
    EW_WAVE_C_END  = 10  // Fim da Onda C → RETORNO ao impulso
};

struct ElliottWaveContext {
    ENUM_ELLIOTT_WAVE currentWave;   // Posição atual na contagem
    bool              isBullish;     // true=impulso de alta, false=baixa
    bool              isValid;       // Contagem válida (Fibonacci OK)
    double            wave1Start;    // Preço início onda 1
    double            wave1End;      // Preço fim onda 1
    double            wave2End;      // Preço fim onda 2
    double            wave3End;      // Preço fim onda 3
    double            wave4End;      // Preço fim onda 4
    double            wave5Target;   // Alvo projetado onda 5
    double            fibQuality;    // 0-1 qualidade dos ratios Fibonacci
    datetime          lastUpdate;    // Última atualização
    int               barsInWave;    // Barras na onda atual
    // Ondas corretivas ABC
    double            waveAEnd;
    double            waveBEnd;
    double            waveCTarget;
    double            buyScore;      // Score calculado para BUY
    double            sellScore;     // Score calculado para SELL
};
ElliottWaveContext g_elliott;  // Estado global

// Estrutura para Breaker Blocks
struct BreakerBlock {
    datetime time;
    double   high;
    double   low;
    bool     isBullish;       // bloco agora age como suporte/resistência invertida
    int      barsAge;
    bool     tested;          // já foi retestado
};
BreakerBlock breakerBlocks[];

// Handle para MACD 3-10-16 (Linda Raschke — mais responsivo)
int handleMACDFast = INVALID_HANDLE;
double bufferMACDFast[], bufferMACDFastSig[], bufferMACDFastHist[];

//+------------------------------------------------------------------+
//| ESTRUTURAS                                                        |
//+------------------------------------------------------------------+
struct AssetConfig {
    string            symbol;
    ENUM_ASSET_CATEGORY category;
    double            spreadMax;
    int               slMin;
    int               tpMin;
    double            lotDefault;
    bool              trade24Hours;
    bool              tradeWeekend;
    string            baseCurrency;
    string            quoteCurrency;
};

enum ENUM_REVERSAL_STATE {
    REVERSAL_NONE       = 0,  // Sem reversão detectada
    REVERSAL_PEAK       = 1,  // Topo/fundo extremo detectado — fechou posição
    REVERSAL_WAITING    = 2,  // Aguardando confirmação dos critérios
    REVERSAL_CONFIRMED  = 3,  // Confirmada — permite entrada oposta
    REVERSAL_EXPIRED    = 4   // Expirou sem confirmar
};

struct BOSContext {
bool      active;
bool      isBullish;       // true=BOS de alta, false=BOS de baixa
double    breakLevel;      // nível rompido (swing high/low que foi quebrado)
double    structuralSL;    // SL no último fundo/topo estrutural
datetime  bosTime;         // quando ocorreu o BOS
int       state;           // 0=aguardando pullback, 1=em pullback, 2=confirmado
int       barsWaiting;
};
BOSContext g_bos;

struct ReversalContext {
    ENUM_REVERSAL_STATE state;
    ENUM_SIGNAL_TYPE    originalDirection;  // Direção da posição fechada (BUY/SELL)
    ENUM_SIGNAL_TYPE    reversalDirection;  // Direção da reversão esperada
    double              peakPrice;          // Preço do topo/fundo extremo
    double              atrAtPeak;          // ATR no momento do pico
    datetime            detectedTime;       // Quando foi detectado
    datetime            confirmedTime;      // Quando foi confirmado
    int                 candlesWaited;      // Candles aguardando confirmação
    int                 maxCandlesWait;     // Máximo de candles para aguardar
    // Critérios confirmados
    bool                macdConfirmed;
    bool                candlesConfirmed;
    bool                rsiConfirmed;
    bool                diConfirmed;
    int                 confirmationScore;  // 0-4 critérios confirmados
};
ReversalContext g_reversal;  // Estado global da reversão

struct NeuralNetwork {
    double            inputWeights[];
    double            hiddenWeights[];
    double            outputWeights[];
    double            hiddenBias[];
    double            hiddenBias2[];
    double            outputBias;
    double            momentum;
    double            velocityInputWeights[];
    double            velocityHiddenWeights[];
    double            velocityOutputWeights[];
    double            velocityBias[];
    double            velocityBias1[];   // FIX #4: momentum para hiddenBias (camada 1)
    int               samplesCollected;
    int               validationSamples;
    double            validationLoss;
    double            trainingLoss;
    datetime          lastValidation;
    bool              modelDegraded;
    double            accuracy;
    bool              isTrained;
    double            learningRate;
    double            lastLoss;
    double            winRate;
    double            profitFactor;
    int               neurons;
    int               trainingBatch;
    int               validationBatch;

    NeuralNetwork() :
        outputBias(0.0),
        samplesCollected(0),
        accuracy(0.5),
        isTrained(false),
        learningRate(0.01),
        momentum(0.9),
        lastLoss(1.0),
        winRate(0.5),
        profitFactor(1.0),
        neurons(20),
        validationSamples(0),
        validationLoss(1.0),
        trainingLoss(1.0),
        lastValidation(0),
        modelDegraded(false),
        trainingBatch(0),
        validationBatch(0) {
    }

    int InputWeightIndex(int i, int j)  const { return i * neurons + j; }
    int HiddenWeightIndex(int i, int j) const { return i * neurons + j; }
};

struct TradeStats {
    int               totalTrades;
    int               winTrades;
    int               lossTrades;
    double            totalProfit;
    double            dailyProfit;
    int               consecutiveLosses;
    int               consecutiveWins;
    double            currentLot;
    datetime          lastTradeTime;
    double            maxDrawdown;
    double            peakBalance;
    double            tradeHistory[];
    double            predictionAccuracy;
};

struct SRLevel {
    double            price;
    bool              isResistance;
    int               strength;
    int               touches;
    datetime          lastTouch;
};

struct SweepShiftContext {
    bool     sweepDetected;      // H4 fez sweep de SSL/BSL
    bool     isBullishSweep;     // true=sweep de baixa (SSL), false=de alta (BSL)
    double   sweepLevel;         // nível varrido (mínimo H4 anterior)
    double   h4TargetLevel;      // topo/fundo H4 oposto (target)
    datetime sweepTime;          // quando ocorreu o sweep
    int      barsAfterSweep;     // barras M5 desde o sweep
    bool     shiftConfirmed;     // BOS M5 confirmado após o sweep
    datetime shiftTime;          // quando ocorreu o shift M5
    bool     fvgEntryReady;      // FVG formado após o shift
    int      maxBarsAfterSweep;  // máximo de barras M5 para aguardar shift (ex: 24 = 2h)
};
SweepShiftContext g_sweepShift;

struct SignalData {
    ENUM_SIGNAL_TYPE  signal;
    double            confidence;
    // [R03] confidenceBase guarda a confiança no instante em que a direção foi
    // decidida. A razão confidence/confidenceBase (qualityRatio) é o que os
    // boosts e penalidades realmente movem — e agora é usada de fato:
    //  - CalculateRiskParameters aperta o SL quando a razão > 1.05
    //  - GenerateWeightedSignal rejeita quando a razão < InpConfidenceDecayFloor
    double            confidenceBase;
    int               confluence;
    double            suggestedSL;
    double            suggestedTP;
    string            reason;
    double            mlPrediction;
    double            riskReward;
    ENUM_MARKET_REGIME regime;
    ENUM_CANDLE_PATTERN pattern;
};

struct IndicatorScore {
    double            buyScore;
    double            sellScore;
    double            weight;
    string            name;
};

struct EconomicEvent {
    ulong             id;           // ID único do registro no calendário
    ulong             event_id;     // ID do tipo de evento
    string            name;         // Nome do evento (ex: "CPI m/m")
    string            country;      // Código do país (2 letras: US, JP, GB)
    string            currency;     // Moeda (USD, JPY, GBP)
    int               importance;   // 0=None, 1=Low, 2=Medium, 3=High
    datetime          time;         // Data/hora programada
    double            actualValue;  // Valor real (só preenchido APÓS divulgação)
    double            forecast;     // Previsão (só disponível APÓS divulgação)
    double            previous;     // Anterior (só disponível APÓS divulgação)
    bool              hasActual;    // TRUE se o evento já foi divulgado
};

struct MLTradeRecord {
    double            features[];  // Mudar de features[25] para features[]
    ENUM_SIGNAL_TYPE  signal;
    double            result;
    datetime          openTime;
    datetime          closeTime;
    double            profit;
    bool              isWin;
};

struct TradeRiskData {
    ulong             ticket;
    double            entryPrice;
    double            stopLossPrice;
    double            originalTP;          // NOVO
    double            maxLossUSD;
    datetime          openTime;
    bool              valueSLActivated;
};

enum ENUM_FVG_STATE {
    FVG_STATE_NORMAL,        // Gap ativo não tocado
    FVG_STATE_MITIGATED,     // Gap tocado mas ainda válido
    FVG_STATE_INVERTED,      // Gap invertido (IFVG)
    FVG_STATE_EXPIRED        // Expirou (muitos candles)
};

struct FVGZone {
    long            id;
    datetime        formationTime;
    datetime        lastUpdate;
    datetime        mitigationTime;   // <-- NOVO: momento da mitigação
    double          upper;
    double          lower;
    bool            isBullish;
    ENUM_FVG_STATE  state;
    double          mitigationPrice;
    int             barsActive;
    string          name;
};

FVGZone fvgZones[];  // Array global

//+------------------------------------------------------------------+
//| ESTRUTURAS SMC                                                   |
//+------------------------------------------------------------------+
struct SwingPoint {
    datetime          time;
    double            price;
    bool              isHigh; // true = topo, false = fundo
};

struct OrderBlock {
    datetime          time;
    double            high;
    double            low;
    bool              isBullish; // true = bloco de compra, false = venda
    int               strength;
};

// Novos arrays globais
SwingPoint           swingPoints[];
OrderBlock           orderBlocks[];

// Enum para estrutura de mercado (coloque junto com as outras enumerações)
enum ENUM_MARKET_STRUCTURE {
    STRUCTURE_UPTREND,
    STRUCTURE_DOWNTREND,
    STRUCTURE_RANGING
};

//+------------------------------------------------------------------+
//| ESTRUTURAS PARA DEPTH OF MARKET                                  |
//+------------------------------------------------------------------+
struct DOMData {
    long            bidVolume;           // Volume total de compras (BID)
    long            askVolume;           // Volume total de vendas (ASK)
    long            nearBidVolume;       // Volume de compras próximo ao preço atual
    long            nearAskVolume;       // Volume de vendas próximo ao preço atual
    double            wallBidPrice;        // Preço da maior parede de compra (se houver)
    long            wallBidVolume;       // Volume da maior parede de compra
    double            wallAskPrice;        // Preço da maior parede de venda
    long            wallAskVolume;       // Volume da maior parede de venda
    datetime          lastUpdate;          // Timestamp da última atualização
    bool              isValid;             // TRUE se os dados são válidos
    long            deltaAggressiveBid;   // Variação do volume de compras a mercado
    long            deltaAggressiveAsk;   // Variação do volume de vendas a mercado
};

// BOS: cooldown após expirar (evita re-detecção imediata)
datetime             g_bosExpiredAt = 0;

// Partial TP: rastrear tickets que já fizeram booking parcial
ulong                g_partialTPdone[];  // tickets com partial já executado
const int            BOS_COOLDOWN_BARS = 30;   // barras sem re-detectar após expirar

// Variável global para armazenar os dados do DOM
DOMData              domState;
MqlBookInfo          lastBookArray[];   // Snapshot anterior do DOM
datetime             lastBookTime = 0;   // Timestamp do último snapshot

// Array para armazenar histórico de volumes (opcional, para detectar spoofing)
MqlBookInfo          domHistory[];        // Último snapshot completo (opcional)

//+------------------------------------------------------------------+
//| VARIÁVEIS GLOBAIS                                                 |
//+------------------------------------------------------------------+
CTrade            trade;
CSymbolInfo       symbolInfo;
CPositionInfo     positionInfo;
CAccountInfo      accountInfo;

// Handles dos Indicadores
int               handleRSI, handleMACD, handleADX, handleStoch;
int               handleCCI, handleBB, handleATR, handleWilliams;
int               handleMA9, handleMA21, handleMA50, handleMA200;
int               handleRSI_MTF, handleMACD_MTF, handleADX_MTF;
int               handleSAR, handleOBV, handleMFI;
int               handleATR_FVG = INVALID_HANDLE;   // Handle para cálculo de ATR usado nos FVGs
int               handleMainMA_Global     = INVALID_HANDLE;
int               handleADX_Higher_Global = INVALID_HANDLE;
ENUM_TIMEFRAMES   lastMainTF      = PERIOD_CURRENT;
ENUM_TIMEFRAMES   lastADXFilterTF = PERIOD_CURRENT;

// Buffers
double            bufferRSI[], bufferMACD[], bufferMACDSignal[], bufferMACDHist[];
double            bufferADX[], bufferADXPlus[], bufferADXMinus[];
double            bufferStochK[], bufferStochD[], bufferCCI[];
double            bufferBBUpper[], bufferBBMiddle[], bufferBBLower[];
double            bufferATR[], bufferWilliams[];
double            bufferMA9[], bufferMA21[], bufferMA50[], bufferMA200[];
double            bufferSAR[], bufferOBV[], bufferMFI[];

datetime          recoveryStartTime = 0;
bool              recoveryWaiting = false;

// Fator de conversão de pips para pontos (calculado no OnInit)
int g_pipFactor = 1;

// No início do código, junto com as outras variáveis globais
bool              aguardandoExecucao = false;  // TRUE enquanto a ordem não for confirmada
datetime          aguardandoSince    = 0;          // Timestamp para timeout
const int         EXEC_TIMEOUT_SEC   = 8;           // Timeout máximo de execução

int handleATR_H4_Global = INVALID_HANDLE;

// Próximo às outras variáveis globais
bool              g_mtfHandleValid = false;        // Indica se o handle MA_MTF está OK
datetime          g_lastMTFAttempt = 0;            // Última tentativa de recriação
const int         MTF_RETRY_INTERVAL = 60;         // Segundos entre tentativas

// No início do arquivo, junto com os outros handles
int               handleMA_MTF = INVALID_HANDLE;   // Handle da Média Móvel para MTF
ENUM_TIMEFRAMES   lastMTFPeriod = PERIOD_CURRENT;  // Guarda o último período usado

ENUM_TIMEFRAMES   g_fvgTimeframe = PERIOD_CURRENT;   // Timeframe usado para detectar FVGs

// ===== BREAKOUT MOMENTUM — Estado global =====
struct BreakoutMomentumState {
    bool      active;          // Breakout detectado na barra viva atual
    bool      isBullish;       // Direção do breakout
    double    bodyPct;         // % corpo do candle vivo (0-1)
    double    atrMult;         // Tamanho vs ATR
    double    volMult;         // Volume vs média
    double    score;           // Score calculado (0-1)
    int       cooldownBarsLeft;// Barras de cooldown restantes
    datetime  lastBreakoutBar; // Última barra de breakout
};
BreakoutMomentumState g_bm;

// ===== ICT Arrays: VI (Volume Imbalance) =====
struct VIZone {
    double   high;        // Top do gap
    double   low;         // Bottom do gap
    datetime time;        // Vela onde foi formado
    bool     isBullish;   // true = gap altista (close[1] < open[0])
    bool     active;
};
VIZone viZones[];         // Array global VI

// [R19] struct BPRZone e o array bprZones[] foram removidos junto com
// DetectBPRZones(): nada no EA lia esses dados.

// ========== NOVAS VARIÁVEIS PARA O CALENDÁRIO CORRIGIDO ==========
ulong             g_monitoredEventId = 0;   // ID do evento que estamos monitorando
bool              g_eventMonitored = false; // Flag para saber se já estamos monitorando

// Controle de funcionalidades (podem ser modificadas em runtime)
bool              g_mtfConfirmEnabled;   // True se a confirmação MTF estiver ativa

// SuperTrend — calculado nativamente (sem indicador externo)
double            g_stUpperBand  = 0.0;   // Banda superior atual
double            g_stLowerBand  = 0.0;   // Banda inferior atual
double            g_stValue      = 0.0;   // Valor atual da linha SuperTrend
bool              g_stBullish    = true;  // true=bullish (price > ST), false=bearish
bool              g_stValid      = false; // true quando calculado com sucesso
datetime          g_stLastCandle = 0;     // Controle de novo candle para ST

// VWAP — Volume Weighted Average Price (calculado nativamente)
double            g_vwapValue      = 0.0;   // Valor atual do VWAP
double            g_vwapStdDev1Up  = 0.0;   // VWAP + 1 desvio padrão
double            g_vwapStdDev1Dn  = 0.0;   // VWAP - 1 desvio padrão
double            g_vwapStdDev2Up  = 0.0;   // VWAP + 2 desvios padrões
double            g_vwapStdDev2Dn  = 0.0;   // VWAP - 2 desvios padrões
bool              g_vwapValid      = false; // true quando calculado com sucesso
datetime          g_vwapLastDay    = 0;     // Data do último cálculo completo

// VWAP MTF — timeframe superior
double            g_vwapMTFValue   = 0.0;   // VWAP do TF superior
bool              g_vwapMTFValid   = false; // válido quando calculado
bool              g_vwapPriceAboveMTF = false; // price > VWAP MTF

// Limite do histórico ML (evita crescimento ilimitado em sessões longas)
const int         MAX_ML_HISTORY = 500;
const int         MAX_TRADE_HISTORY = 200;

// Redes Neurais (Ensemble)
NeuralNetwork     neuralNet1;
NeuralNetwork     neuralNet2;
NeuralNetwork     neuralNet3;

// Estatísticas
TradeStats        stats;
AssetConfig       assetConfig;
SRLevel           srLevels[];
MLTradeRecord     mlHistory[];
TradeRiskData     tradeRiskData[];

// Controle
bool              isInitialized = false;
bool              isDailyLimitReached = false;
bool              isNewsTime = false;
bool              indicatorsCriticalFailure = false;  // NOVA: Falha crítica nos indicadores
datetime          currentDay = 0;
ENUM_OPERATION_MODE currentMode;
datetime          ultimaVerificacao = 0;

// Swing Engine
CSwingEngine      swingEngine;
string            swingTrend = "UNKNOWN";

// Volume Profile Engine
CVolumeProfileEngine volumeProfileEngine;
double             volumePOC = 0.0;

// Internet Agent
CInternetAgent    internetAgent;
MarketData        marketData[];

// Free Data Agent
CFreeDataAgent    freeDataAgent;
MarketData        freeMarketData[];

// Institutional Identification
CInstitutionalIdentification institutionalIdentification;
MarketData        institutionalMarketData[];

ENUM_MARKET_REGIME currentRegime = REGIME_UNKNOWN;

// Flags de validação
bool              rsiValid, macdValid, adxValid, stochValid, cciValid;
bool              bbValid, atrValid, williamsValid, ma9Valid, ma21Valid;
bool              ma50Valid, ma200Valid, sarValid, obvValid, mfiValid;

// Parâmetros ajustáveis
int               ATRPeriodAdjusted, RSIPeriodAdjusted, BBPeriodAdjusted;
double            BBDeviationAdjusted;

// [R10] Linha de base efetiva: valor consolidado depois de aplicar o modo de
// operação E a calibração por ativo. AdaptStrategyToRegime deriva os ajustes
// de regime destes valores — antes derivava direto de InpATRPeriod/InpRSIPeriod,
// o que jogava fora o ATR(50) do ouro e o ATR(100) da cripto no primeiro
// mudança de regime.
int               g_baseATRPeriod    = 14;
int               g_baseRSIPeriod    = 14;
int               g_baseBBPeriod     = 20;
double            g_baseBBDeviation  = 2.0;

// Calendário Econômico
EconomicEvent     upcomingEvents[];
datetime          lastNewsCheck = 0;

// Watchdog de Conexão
datetime      lastTickTimeGlobal;
int           watchdogTimerID = -1;
bool          isConnectionAlertSent = false;
int           connectionRecoveryAttempts = 0;
const int     MAX_RECOVERY_ATTEMPTS = 3;

// No início do arquivo, junto com as outras variáveis globais
bool          g_useDOM; // true se o DOM estiver ativo e funcionando
// Conta pode mostrar prints
bool          debugEhPermitido = false;

// Controle idempotente de deals: evita dupla contabilização entre
// OnTradeTransaction e OnTrade, inclusive após partial close.
ulong         g_processedDealTickets[];
ulong         g_completedPositionIds[];
const int     MAX_PROCESSED_DEALS = 2000;
const int     MAX_COMPLETED_POSITIONS = 1000;


//+------------------------------------------------------------------+
//| PROTÓTIPOS                                                        |
//+------------------------------------------------------------------+
void InitReversalContext();
bool IsLocalRegimeUnfavorable(ENUM_SIGNAL_TYPE signalDirection);
bool IsTrendContinuation(ENUM_SIGNAL_TYPE signalDir);
bool IsGoldActiveSession();
void GetPullbackEntryScore(double &buyScore, double &sellScore);
double MonteCarloProbability(double entry, double sl, double tp, double atr, int simulations);
bool IsBullishDivergenceStillValid();
bool IsBearishDivergenceStillValid();
void UpdateReversalConfirmation();
ENUM_SIGNAL_TYPE GetReversalSignal();
void ResetReversalAfterEntry();
void DetectFVGs();
void DetectVolumeImbalances();
void GetVIScore(double &buyScore, double &sellScore);
void GetBPRScore(double &buyScore, double &sellScore);
double GetCELevel(int fvgIndex);
void CheckIndicatorReversal();
bool   DetectBBSqueeze(double &squeezeRatio);
bool   CalculateSuperTrend(int period, double multiplier, ENUM_TIMEFRAMES tf,
                            double &stValue, bool &stBullish);
void   UpdateSuperTrend();
void   GetSuperTrendScore(double &buyScore, double &sellScore);
void   CheckPartialTP();
bool   DetectWickRejectionAtFVG(bool isBullishFVG);
double GetDisplacementFibLevel(bool isBullish, double &fibHigh, double &fibLow);
void   GetFVGPullbackScore(double &buyScore, double &sellScore);
int    DetectDisplacement(double &dispSize);
void   GetDisplacementScore(double &buyScore, double &sellScore);
void   GetBBSqueezeReleaseScore(double &buyScore, double &sellScore);
void   GetMACDAccelerationScore(double &buyScore, double &sellScore);
void   GetMACDDivergenceScore(double &buyScore, double &sellScore);
// [R38] Consolida os quatro recortes do MACD num voto só.
void   GetMACDStandardScore(double &buyScore, double &sellScore);
void   GetMACDZeroCrossScore(double &buyScore, double &sellScore);
void   GetMACDCompositeScore(double &buyScore, double &sellScore);
// BREAKOUT MOMENTUM — v3.2.1
void   UpdateBreakoutMomentumState();
void   RegisterBreakoutMomentumEntry();
void   GetBreakoutMomentumScore(double &buyScore, double &sellScore);
void CleanupExpiredFVGs();
void   CalculateVWAP();
void   CalculateVWAPMTF();
void   GetVWAPScore(double &buyScore, double &sellScore);
void   GetVWAPMTFScore(double &buyScore, double &sellScore);
void   DetectElliottWaves();
void   GetElliottWaveScore(double &buyScore, double &sellScore);
bool   ValidateElliottFibRatio(double ratio, double target, double tolerance);
double ElliottFibQuality(double w1Len, double w2Retrace, double w3Len, double w4Retrace);
string ElliottWaveName(ENUM_ELLIOTT_WAVE wave);
bool OverlapsExisting(double newLower, double newUpper);
double GetATRValue();
void AddFVGZone(datetime time, double lower, double upper, bool isBullish, double gapSize, double gapPercent);
void UpdateFVGStates();
void DrawFVGZone(FVGZone &zone);
void UpdateFVGVisual(FVGZone &zone);
void GetFVGScoreContextual(double &fvgBuyScore, double &fvgSellScore, bool h4SweepBullish, bool h4SweepBearish, bool m5ShiftBullish, bool m5ShiftBearish);
int DetectBBRiding();
void ProcessDOM(const MqlBookInfo &bookArray[]);
bool InitializeDOM();
void ReleaseDOM();
void AnalyzeDOM(double &buyScore, double &sellScore);
bool CalculateVolumeProfileFallback(double &buyScore, double &sellScore);
bool CheckHighVolumeCandlesFallback(double &buyScore, double &sellScore);
bool CheckStrongSRLevelsFallback(double &buyScore, double &sellScore);
double GetSeasonalProb(int hour, int dayOfWeek, int month);
void GetMultiTrendScore(double &buyScore, double &sellScore);
void GetMarketStructureScore(double &buy, double &sell);
void GetOrderBlockScore(double &buy, double &sell);
void GetLiquidityGrabScore(double &buy, double &sell);
bool DetectReversalPeak(long posType);
void UpdateBOSContext();
void CalculatePivotPoints();
void CalculateFibonacciLevels();
void SortSRLevels();
void AddSRLevel(double price, bool isResistance, int index);
void CleanupOldOrderBlocks();
bool IsValidOrderBlock(datetime time, double low, double high, bool isBullish);
void AddOrderBlockFromFVG(datetime time, double low, double high, bool isBullish);
void AddOrderBlockFromBOS(int index);
void DetectSwingPoints(int lookback);
ENUM_MARKET_STRUCTURE GetMarketStructure();
double CalculateMarketDrift(bool isBuySignal);
bool DetectH4LiquiditySweep(bool &isBullish, double &sweepLevel, double &targetLevel);
bool CheckM5ShiftAfterSweep(bool bullishSweep);
void InitializeNeuralNetworks();
double GetEnsembleMLPrediction(double &individualPredictions[]);
void TrainNeuralNetwork(NeuralNetwork &net, double &features[], ENUM_SIGNAL_TYPE actualSignal, double result);
void Backpropagate(NeuralNetwork &net, double &inputs[], double target);
double Activate(double x);
double ActivateDerivative(double x);
void CheckEconomicCalendar();
void GetRelevantEconomicEvents(EconomicEvent &events[]);
ENUM_MARKET_REGIME DetectMarketRegime();
//SignalData GenerateWeightedSignal();
void CalculateIndicatorScores(IndicatorScore &scores[]);
double CalculatePositionSizeKelly(double winRate, double avgWin, double avgLoss);
bool AdaptStrategyToRegime();
double CalculateVolatilityPercentile();
void VerifyNeuralNetworkIntegrity();
string GetCurrencyFromCountryId(ulong countryId);
void SortEventsByTime(EconomicEvent &events[]);
void CheckNewsFallback();
double PredictSingleNetwork(NeuralNetwork &net, double &inputs[]);
void ExtractFeatures(double &features[]);
double CalculatePositionSizeVolatility(double slRealPoints = 0);
ENUM_CANDLE_PATTERN CheckCandlePatterns();
double Sigmoid(double x);
double SigmoidDerivative(double x);
bool VerifyAllIndicators();  // NOVA: Verifica todos os indicadores

// Watchdog de Conexão
void AttemptConnectionRecovery();

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool VerifyCriticalIndicators();
bool CheckDataQuality();
bool IsRegimeFavorableForTrading(ENUM_MARKET_REGIME regime);
bool IsSpreadAcceptable(bool allowBreakoutMomentum = false);
double GetSpreadPips();
double GetMaxSpreadPips(bool allowBreakoutMomentum);
double AdjustWeightByRegime(double baseWeight, string indicatorName);
bool IsIndicatorRequiringConfirmation(string indicatorName);
bool CheckTimeConfirmation(string indicatorName);
double GetPatternReliability(ENUM_CANDLE_PATTERN pattern);
bool IsBullishPattern(ENUM_CANDLE_PATTERN pattern);
bool IsBearishPattern(ENUM_CANDLE_PATTERN pattern);
string GetPatternName(ENUM_CANDLE_PATTERN pattern);

// Protótipos para divergência DI+ e DI-

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool CalculateVolumeProfileFallback(double &buyScore, double &sellScore);
bool CheckHighVolumeCandlesFallback(double &buyScore, double &sellScore);
bool CheckStrongSRLevelsFallback(double &buyScore, double &sellScore);
string SafeSymbolName(string sym);

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool IsIndicatorValid(string indicatorName);
bool CheckBullishDivergence();
bool CheckBearishDivergence();
double CalculateMomentumScore();
double GetVolumeConfirmation();
double GetRegimeMultiplier(ENUM_MARKET_REGIME regime);
bool CheckMTFConfirmation(bool buySignal, bool sellSignal);
void CalculateRiskParameters(SignalData &signal);

// Funções existentes mantidas
void AdjustParametersForAsset();
void ConfigureForexMajor();
void ConfigureForexMinor();
void ConfigureMetal();
void ConfigureIndex();
void ConfigureCrypto();
void ConfigureEnergy();
void DetectAssetCategory();
void PrintSymbolInfo();
bool InitializeIndicators();
bool UpdateIndicatorBuffers();
void ReleaseIndicators();
bool IsWithinTradingHours();
bool IsTradingDay();
bool CheckSpread(bool allowBreakoutMomentum = false);
void ExecuteTrade(SignalData &signal);
double CalculateLotSize(double slPoints);
void ManageOpenPositions();
void ApplyTrailingStop(ulong ticket, long posType, double openPrice, double currentPrice, double currentSL);
void CalculateSupportResistance();
void AddSRLevel(double price, bool isResistance, int index);
void SortSRLevels();
void SaveMLModel();
void LoadMLModel();
void CheckNewDay();
void ResetDailyStats();
void CheckDailyLimits();
void CloseAllPositions(string reason);
int GetSlippageForAsset();
ENUM_TIMEFRAMES GetMTFPeriod();
void CreateDashboard();
void CreateLabel(string name, string text, int x, int y, color clr);
void UpdateDashboard();
void UpdateDashboardMessage(string message);
int CountOpenPositions();
bool HasOpenPosition();
void OnTrade();
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest    &request,
                        const MqlTradeResult     &result);
void ProcessClosedDeal(ulong dealTicket);
double NormalizeLot(double lot);
bool ValidateUserInputs();
bool IsIndicatorDataReady(int indicatorIndex);
string GetIndicatorName(int index);

double CalculateMarketDrift(bool isBuySignal);
// Novas funções para gestão de risco por valor
void CheckValueBasedStopLoss();
double CalculateTradeRiskUSD(ENUM_ORDER_TYPE orderType, double entryPrice, double stopPrice, double volume);
ulong FindOpenedPositionTicket(ENUM_SIGNAL_TYPE direction, double entryPrice);
ulong FindPositionTicketFromDeal(ulong dealTicket);
void ReconcileOpenRiskRecords();
bool IsDealAlreadyProcessed(ulong dealTicket);
void MarkDealProcessed(ulong dealTicket);
bool IsPositionCycleProcessed(ulong positionIdentifier);
void MarkPositionCycleProcessed(ulong positionIdentifier);
bool IsPositionIdentifierOpen(ulong positionIdentifier);
double GetNetDealResult(ulong dealTicket);
double SumClosedPositionResult(ulong positionIdentifier);
void ApplyCompletedTradeStats(double netProfit);
int FindTradeRiskDataIndex(ulong ticket);
void RegisterTradeForRiskManagement(ulong ticket, double entryPrice, double slPrice, double tpPrice, double volume);
void CleanClosedTradesData();
void ApplyChandelierExit(ulong ticket, long posType);
void DetectBOSOrderBlocks();

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool contaPermiteDebug() {
    // Substitua pelos números de conta reais que deseja autorizar
    long allowedAccounts[] = {92020469, 309969581, 1090207018};
    long currentAccount = AccountInfoInteger(ACCOUNT_LOGIN);
    for(int i = 0; i < ArraySize(allowedAccounts); i++) {
        if(currentAccount == allowedAccounts[i]) return true;
    }
    return false;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
void PrintDebug(string txt1) {
    if(debugEhPermitido)
        Print(txt1);
}



//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
string Sanitizar(string texto) {
    StringReplace(texto, "'", "''");       // Substitui aspas simples
    StringReplace(texto, "\"", "\\\"");    // Substitui aspas duplas
    StringReplace(texto, ";", "\\;");      // Substitui ponto-e-vírgula
    StringReplace(texto, "\\", "\\\\");    // Substitui barras invertidas
    StringReplace(texto, " ", "");         // Remove espaços em branco

    return texto;
}

string SafeSymbolName(string sym) {
    StringReplace(sym, "/",  "_");
    StringReplace(sym, "\\", "_");
    StringReplace(sym, ":",  "_");
    StringReplace(sym, "*",  "_");
    StringReplace(sym, "?",  "_");
    StringReplace(sym, "\"", "_");
    StringReplace(sym, "<",  "_");
    StringReplace(sym, ">",  "_");
    StringReplace(sym, "|",  "_");
    StringReplace(sym, " ",  "_");
    return sym;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool ContaAutorizada(long account) {
    string nomeRobo = "ULTRA-BOT";
    string emailSanitizado = Sanitizar(emailUsuario);
    string resultHeader;
    char response[];
    char postData[];
    string jsonData = StringFormat("{\n\r\"conta\": %d, \n\r\"robo\": \"%s\", \n\r\"email\": \"%s\"\n}", account, nomeRobo, emailSanitizado);
    StringToCharArray(jsonData, postData, 0, StringLen(jsonData), CP_UTF8);

    string url     = "https://metatrader.h2systech.com.br";
    string headers = "Content-Type: application/json";
    // [R35] Timeout reduzido de 15s para 3s. WebRequest é SÍNCRONO e roda na
    // thread do EA: com 15s, a verificação horária de licença disparada pelo
    // OnTimer podia congelar todo o processamento (ticks, trailing, gestão de
    // posições) por 15 segundos. Falha de rede já é tratada como "licença OK"
    // logo abaixo, então um timeout curto não tem custo funcional.
    int res = WebRequest("POST", url, headers, 3000, postData, response, resultHeader);

    // [FIX #5] Erros de rede (res <= 0) NÃO são conta inválida
    if(res <= 0) {
        int err = GetLastError();
        Print("Aviso: Falha de rede na verificação de licença (erro=", err, "). EA mantido.");
        return true;  // falha de rede ≠ licença inválida
    }

    if(res != 200 && res != 202) {
        PrintFormat("Conta inválida! Código HTTP: %d", res);
        Print("Conta inválida ! Este EA não pode ser usado nesta conta!");
        return false;
    }

    return true;
}

//+------------------------------------------------------------------+
//| Classifica um indicador como leading, lagging ou neutro        |
//+------------------------------------------------------------------+
enum ENUM_INDICATOR_TYPE { TYPE_LEADING, TYPE_LAGGING, TYPE_NEUTRAL };

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
ENUM_INDICATOR_TYPE GetIndicatorType(string name) {
    // Leading: reagem ANTES do preço
    if(name == "RSI"      || name == "STOCH"      || name == "CCI"      ||
       name == "WILLIAMS" || name == "ROC"         || name == "MOMENTUM" ||
       name == "CANDLE"   || name == "PATTERN"     ||
       name == "CHOCH"    ||                          // NOVO: CHoCH é leading
       name == "EQUAL_LEVELS" ||                      // NOVO: alvos são leading
       name == "PULLBACK_ENTRY"      ||  // Pullback entry é leading
       name == "BB_SQUEEZE_RELEASE"  ||  // Squeeze é precoce
name == "DISPLACEMENT"         ||  // Displacement é precoce
       name == "FVG_PULLBACK"   ||        // FVG pullback é precoce (slide 5)
       name == "ELLIOTT_WAVES")            // Ondas de Elliott são preditivas
        return TYPE_LEADING;

    // [R38] "MACD_FAST" e "MACD_ACCEL" saíram desta lista: deixaram de existir
    // como componentes próprios e viraram recortes internos do voto "MACD".
    // O "MACD" também saiu da lista de lagging logo abaixo — agora ele é um
    // composto de recortes leading (fast, aceleração, cruzamento de zero) e
    // lagging (cruzamento da linha de sinal). Aplicar qualquer um dos dois
    // multiplicadores ao conjunto seria classificar errado metade dele, então
    // ele cai em TYPE_NEUTRAL e entra no score com o peso nominal.

    // Lagging: confirmam APÓS o preço
    if(name == "MA"        || name == "ADX"   || name == "BB" ||
       name == "VOLUME"    || name == "SR"           ||
       name == "MULTI_TREND" ||
       name == "SUPERTREND"  ||                       // SuperTrend confirma tendência
       name == "SESSION_BIAS" ||                      // viés de sessão é lagging
       name == "VWAP"   ||                         // VWAP é lagging (confirma tendência)
       name == "VWAP_MTF")                         // VWAP MTF é lagging (HTF confirma)
        return TYPE_LAGGING;

    // Neutro: sem classificação temporal clara
    return TYPE_NEUTRAL;
}

//+------------------------------------------------------------------+
//| FUNÇÃO PARA FORÇA DE TENDENCIA PRINCIPAL                         |
//+------------------------------------------------------------------+
double GetADXHigherTF() {
    if(!InpUseADXFilter) return 100.0; // retorna alto para não filtrar

    // [CORRIGIDO] Usar handle global em vez de estático local.
    // Verificar se o TF configurado mudou ou se o handle ficou inválido.
    if(handleADX_Higher_Global == INVALID_HANDLE ||
       lastADXFilterTF != InpADXFilterTF) {

        // Liberar handle antigo se existir
        if(handleADX_Higher_Global != INVALID_HANDLE) {
            IndicatorRelease(handleADX_Higher_Global);
            handleADX_Higher_Global = INVALID_HANDLE;
        }

        // Criar novo handle
        handleADX_Higher_Global = iADX(_Symbol, InpADXFilterTF, InpADXPeriod);
        lastADXFilterTF         = InpADXFilterTF;

        if(handleADX_Higher_Global == INVALID_HANDLE) {
            if(debugEhPermitido)
                Print("GetADXHigherTF: Falha ao criar handle ADX em ",
                      EnumToString(InpADXFilterTF),
                      ". Código: ", GetLastError());
            return 0.0; // retorna 0 para bloquear por segurança
        }

        if(debugEhPermitido)
            Print("GetADXHigherTF: Handle recriado para ",
                  EnumToString(InpADXFilterTF));
    }

    // Copiar valor do ADX
    double adx[1];
    if(CopyBuffer(handleADX_Higher_Global, 0, 0, 1, adx) != 1) {
        if(debugEhPermitido)
            Print("GetADXHigherTF: Falha ao copiar buffer. ",
                  "Código: ", GetLastError());
        return 0.0;
    }

    return adx[0];
}

//+------------------------------------------------------------------+
//| FUNÇÃO PARA COMPRARAÇÃO DE TENDENCIA PRINCIPAL                   |
//+------------------------------------------------------------------+
ENUM_SIGNAL_TYPE GetMainTrendWithStrength() {
    if(!InpUseMainTrendFilter) return SIGNAL_NONE;

    if(handleMainMA_Global == INVALID_HANDLE ||
       lastMainTF != InpMainTrendTF) {

        if(handleMainMA_Global != INVALID_HANDLE) {
            IndicatorRelease(handleMainMA_Global);
            handleMainMA_Global = INVALID_HANDLE;
        }

        handleMainMA_Global = iMA(_Symbol, InpMainTrendTF,
                                  InpMainTrendMAPeriod, 0,
                                  InpMAMethod, PRICE_CLOSE);
        lastMainTF = InpMainTrendTF;

        if(handleMainMA_Global == INVALID_HANDLE) {
            if(debugEhPermitido)
                Print("GetMainTrendWithStrength: Falha ao criar handle MA em ",
                      EnumToString(InpMainTrendTF),
                      ". Código: ", GetLastError());
            return SIGNAL_NONE;
        }
        if(debugEhPermitido)
            Print("GetMainTrendWithStrength: Handle MA recriado para ",
                  EnumToString(InpMainTrendTF), " período ", InpMainTrendMAPeriod);
    }

    double ma[1];
    if(CopyBuffer(handleMainMA_Global, 0, 1, 1, ma) != 1) {
        if(debugEhPermitido)
            Print("GetMainTrendWithStrength: Falha ao copiar buffer MA. ",
                  "Código: ", GetLastError());
        return SIGNAL_NONE;
    }

    double price = iClose(_Symbol, InpMainTrendTF, 1);
    if(price <= 0) return SIGNAL_NONE;

    ENUM_SIGNAL_TYPE maDirection = SIGNAL_NONE;
    if(price > ma[0])      maDirection = SIGNAL_BUY;
    else if(price < ma[0]) maDirection = SIGNAL_SELL;
    else return SIGNAL_NONE;

    if(InpUseADXFilter) {
        double adxValue = GetADXHigherTF();

        if(adxValue == 0.0) return maDirection;

        if(adxValue < InpADXStrengthLevel) {
            if(debugEhPermitido)
                Print("GetMainTrendWithStrength: Tendência fraca no TF superior. ",
                      "ADX=", DoubleToString(adxValue, 1),
                      " < limiar=", InpADXStrengthLevel,
                      ". Filtro neutralizado.");
            return SIGNAL_NONE;
        }
    }

    // [CORRIGIDO] Print rate-limitado: apenas 1x por candle do TF principal
    // Antes: imprimia a cada tick → dezenas de vezes por segundo
    static datetime lastPrintCandle = 0;
    datetime currentCandle = iTime(_Symbol, InpMainTrendTF, 0);
    if(debugEhPermitido && currentCandle != lastPrintCandle) {
        lastPrintCandle = currentCandle;
        double adxVal = InpUseADXFilter ? GetADXHigherTF() : 0.0;
        Print("GetMainTrendWithStrength: Tendência confirmada. ",
              "Direção=", EnumToString(maDirection),
              " ADX=", DoubleToString(adxVal, 1),
              " MA=", DoubleToString(ma[0], _Digits),
              " Preço=", DoubleToString(price, _Digits));
    }

    return maDirection;
}

SessionKillzone GetCurrentKillzone() {
    SessionKillzone result;
    result.name       = "DEAD_ZONE";
    result.isActive   = false;
    result.qualityMult = 0.5;

    // FIX BUG CRÍTICO: TimeCurrent() retorna horário DO SERVIDOR DO BROKER (XM = UTC+2/+3)
    // As killzones são definidas em UTC — precisamos converter para UTC antes de comparar
    // TimeGMT() retorna o tempo GMT (UTC) diretamente, independente do servidor
    MqlDateTime dt;
    TimeToStruct(TimeGMT(), dt); // FIX: usar TimeGMT() em vez de TimeCurrent()
    double timeDecimal = dt.hour + dt.min / 60.0;

    // FIX T3: Para metais, dead zone é muito menor
    bool isGold = (assetConfig.category == CAT_METALS);

    // ── Asian Killzone (00:00 - 03:00 UTC) ──
    if(timeDecimal >= 0.0 && timeDecimal < 3.0) {
        result.name        = "ASIAN";
        result.isActive    = true;
        result.startHourUTC = 0;
        result.endHourUTC   = 3;
        // FIX T3: Ouro é ativo na sessão asiática (China, India)
        result.qualityMult  = isGold ? 1.2 : 0.7;
        return result;
    }

    // ── Pre-London (03:00 - 07:00 UTC) — gold ativo ──
    if(timeDecimal >= 3.0 && timeDecimal < 7.0) {
        result.name        = "PRE_LONDON";
        result.isActive    = isGold; // só ativo para gold
        result.startHourUTC = 3;
        result.endHourUTC   = 7;
        result.qualityMult  = isGold ? 1.0 : 0.5;
        return result;
    }

    // ── London Killzone (07:00 - 10:00 UTC) ──
    if(timeDecimal >= 7.0 && timeDecimal < 10.0) {
        result.name        = "LONDON_OPEN";
        result.isActive    = true;
        result.startHourUTC = 7;
        result.endHourUTC   = 10;
        result.qualityMult  = 2.0;
        return result;
    }

    // ── Mid-Session (10:00 - 13:00 UTC) ──
    if(timeDecimal >= 10.0 && timeDecimal < 13.0) {
        result.name        = "MID_SESSION";
        result.isActive    = true;
        result.startHourUTC = 10;
        result.endHourUTC   = 13;
        result.qualityMult  = isGold ? 1.3 : 0.9;
        return result;
    }

    // ── NY Open / London-NY Overlap (13:00 - 16:30 UTC) ──
    if(timeDecimal >= 13.0 && timeDecimal < 16.5) {
        result.name        = "NY_LONDON_OVERLAP";
        result.isActive    = true;
        result.startHourUTC = 13;
        result.endHourUTC   = 16;
        result.qualityMult  = 2.0;
        return result;
    }

    // ── London Close / NY PM (16:30 - 20:00 UTC) ──
    if(timeDecimal >= 16.5 && timeDecimal < 20.0) {
        result.name        = "NY_PM";
        result.isActive    = true;
        result.startHourUTC = 16;
        result.endHourUTC   = 20;
        // FIX T3: Ouro continua ativo — 21:00 UTC do gráfico está aqui
        result.qualityMult  = isGold ? 1.4 : 0.8;
        return result;
    }

    // ── Post-NY (20:00 - 22:00 UTC) — gold ainda ativo ──
    if(timeDecimal >= 20.0 && timeDecimal < 22.0) {
        result.name        = "POST_NY";
        result.isActive    = isGold;
        result.startHourUTC = 20;
        result.endHourUTC   = 22;
        result.qualityMult  = isGold ? 1.1 : 0.4;
        return result;
    }

    // ── Dead Zone real: 22:00 - 00:00 UTC ──
    result.name        = "DEAD_ZONE";
    result.isActive    = false;
    result.qualityMult = isGold ? 0.6 : 0.3; // ouro: nunca tão morto quanto forex
    return result;
}

void GetKillzoneScore(double &buyScore, double &sellScore) {
    // [R17] Antes esta função NUNCA retornava 0/0: o piso era 0.3/0.3 (fora da
    // killzone) ou 0.5/0.5 (dentro). Como o laço de ponderação só ignora um
    // indicador quando max(buy,sell) <= 0.1, a KILLZONE entrava em totalWeight
    // (peso 12) e em activeIndicators em TODOS os ciclos, mesmo sem informação
    // direcional alguma — empurrando buyPct/sellPct para baixo e inflando o
    // denominador de agreementRatio. O mesmo vale para SESSION_BIAS, VWAP e
    // VWAP_MTF, corrigidos nas respectivas funções.
    //
    // Regra nova: a killzone só pontua quando (a) a sessão é de qualidade e
    // (b) existe um viés direcional real (VWAP, MA9/MA21 ou regime). Sem viés,
    // devolve 0/0 e sai da média ponderada.
    buyScore  = 0.0;
    sellScore = 0.0;

    SessionKillzone kz = GetCurrentKillzone();
    if(!kz.isActive || kz.qualityMult < 0.8) return;   // sessão fraca: sem voto

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

    // Score base proporcional à qualidade da sessão (0.55 a 0.85)
    double baseScore = MathMin(0.55 * kz.qualityMult / 2.0, 0.85);

    // ── Contagem de viés direcional ──────────────────────────────────
    int biasVotes = 0;   // >0 = bullish, <0 = bearish
    double biasBuy  = baseScore;
    double biasSell = baseScore;

    // Viés 1: VWAP — instituições operam acima/abaixo do VWAP
    if(g_vwapValid && g_vwapValue > 0) {
        if(bid > g_vwapValue * 1.0001) {
            biasBuy  *= 1.30; biasSell *= 0.70; biasVotes++;
        } else if(bid < g_vwapValue * 0.9999) {
            biasSell *= 1.30; biasBuy  *= 0.70; biasVotes--;
        }
    }

    // Viés 2: MA9 vs MA21 (curto prazo, barra fechada)
    if(ma9Valid && ma21Valid &&
       ArraySize(bufferMA9) > 1 && ArraySize(bufferMA21) > 1) {
        if(bufferMA9[1] > bufferMA21[1])      { biasBuy  *= 1.15; biasSell *= 0.85; biasVotes++; }
        else if(bufferMA9[1] < bufferMA21[1]) { biasSell *= 1.15; biasBuy  *= 0.85; biasVotes--; }
    }

    // Viés 3: Regime de mercado
    if(currentRegime == REGIME_TRENDING_UP)   { biasBuy  *= 1.20; biasSell *= 0.80; biasVotes++; }
    if(currentRegime == REGIME_TRENDING_DOWN) { biasSell *= 1.20; biasBuy  *= 0.80; biasVotes--; }

    // Sem nenhum viés apurado, a killzone não tem o que dizer sobre direção.
    if(biasVotes == 0) return;

    // Sessão asiática é menos direcional
    if(kz.name == "ASIAN") { biasBuy *= 0.85; biasSell *= 0.85; }

    // [R17] Publica apenas o lado vencedor. Emitir os dois lados fazia a
    // killzone somar peso em totalBuyScore E em totalSellScore ao mesmo tempo,
    // o que só diluía a diferença entre eles.
    if(biasVotes > 0) buyScore  = MathMin(biasBuy,  1.0);
    else              sellScore = MathMin(biasSell, 1.0);

    // [R34] O cálculo de barsInSession que existia aqui (para "Judas Swing")
    // era atribuído e descartado sem nunca ser lido. Removido.
}

PremiumDiscountZone CalculatePremiumDiscount() {
    PremiumDiscountZone pd;
    pd.rangeHigh   = 0;
    pd.rangeLow    = 0;
    pd.equilibrium = 0;
    pd.premiumTop  = 0;
    pd.discountBot = 0;
    pd.inPremium   = false;
    pd.inDiscount  = false;
    pd.currentPct  = 50;

    // Usar swings dos últimos 50 candles para definir o range
    int lookback = 50;
    double hh = iHigh(_Symbol, PERIOD_CURRENT, 0);
    double ll = iLow(_Symbol,  PERIOD_CURRENT, 0);

    for(int i = 1; i < lookback; i++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, i);
        double l = iLow(_Symbol,  PERIOD_CURRENT, i);
        if(h > hh) hh = h;
        if(l < ll) ll = l;
    }

    if(hh <= ll) return pd;

    pd.rangeHigh   = hh;
    pd.rangeLow    = ll;
    pd.equilibrium = (hh + ll) / 2.0;
    pd.premiumTop  = pd.equilibrium; // acima de 50% = premium
    pd.discountBot = pd.equilibrium; // abaixo de 50% = discount

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    pd.currentPct  = (bid - ll) / (hh - ll) * 100.0;
    pd.inPremium   = (bid > pd.equilibrium);  // acima de 50% = premium
    pd.inDiscount  = (bid < pd.equilibrium);  // abaixo de 50% = discount

    return pd;
}

// Retorna true se o preço está na zona OTE para BUY (discount 62-79%)
bool IsInOTEZoneBuy() {
    PremiumDiscountZone pd = CalculatePremiumDiscount();
    if(pd.rangeHigh <= pd.rangeLow) return false;
    // OTE para BUY: preço entre 21% e 38% do range (62-79% de retracement)
    return (pd.currentPct >= 21.0 && pd.currentPct <= 38.0);
}

// Retorna true se o preço está na zona OTE para SELL (premium 62-79%)
bool IsInOTEZoneSell() {
    PremiumDiscountZone pd = CalculatePremiumDiscount();
    if(pd.rangeHigh <= pd.rangeLow) return false;
    // OTE para SELL: preço entre 62% e 79% do range
    return (pd.currentPct >= 62.0 && pd.currentPct <= 79.0);
}

// Score baseado na posição no Premium/Discount
void GetPremiumDiscountScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    PremiumDiscountZone pd = CalculatePremiumDiscount();
    if(pd.rangeHigh <= pd.rangeLow) return;

    double pct = pd.currentPct;

    // Score base por posição na faixa
    double rawBuy  = 0.0, rawSell = 0.0;
    if(pct <= 20.0)       rawBuy  = 1.0;
    else if(pct <= 35.0)  rawBuy  = 0.75;
    else if(pct <= 50.0)  rawBuy  = 0.4;
    if(pct >= 80.0)       rawSell = 1.0;
    else if(pct >= 65.0)  rawSell = 0.75;
    else if(pct >= 50.0)  rawSell = 0.4;
    if(rawBuy > 0 && rawSell > 0) { rawBuy = 0.3; rawSell = 0.3; }

    // FIX CRÍTICO: regime-awareness obrigatório
    // ICT "discount zone" em downtrend forte NÃO é sinal de BUY —
    // é o preço continuando a cair para novos mínimos (knife catching)
    // Em TRENDING_DOWN: penalizar fortemente o buyScore de discount
    // Em TRENDING_UP  : penalizar fortemente o sellScore de premium
    // Em RANGING      : usar score puro (sem penalidade)
    // Confirmação adicional: MA e ADX alinhados multiplicam a penalidade
    double buyMult  = 1.0;
    double sellMult = 1.0;

    if(currentRegime == REGIME_TRENDING_DOWN) {
        buyMult = 0.20; // desconto em downtrend = armadilha, não oportunidade
        // Adicional: se MA e ADX concordam com downtrend
        bool maAligned = ma50Valid && ma200Valid &&
                         ArraySize(bufferMA50)>1 && ArraySize(bufferMA200)>1 &&
                         bufferMA50[1] < bufferMA200[1];
        bool diAligned = adxValid && ArraySize(bufferADXMinus)>1 &&
                         ArraySize(bufferADXPlus)>1 &&
                         bufferADXMinus[1] > bufferADXPlus[1];
        // FIX v3.2: cap mínimo 0.15 — antes chegava a 0.05, matando o score completamente
        // Um score de 0.30 × 0.05 = 0.015 fica abaixo do threshold de 0.10 e vira IND_ZERO
        if(maAligned && diAligned) buyMult = 0.15; // era 0.05 → capturado como IND_ZERO
    } else if(currentRegime == REGIME_TRENDING_UP) {
        sellMult = 0.20; // premium em uptrend = pullback, não reversão
        bool maAligned = ma50Valid && ma200Valid &&
                         ArraySize(bufferMA50)>1 && ArraySize(bufferMA200)>1 &&
                         bufferMA50[1] > bufferMA200[1];
        bool diAligned = adxValid && ArraySize(bufferADXPlus)>1 &&
                         ArraySize(bufferADXMinus)>1 &&
                         bufferADXPlus[1] > bufferADXMinus[1];
        // FIX v3.2: cap mínimo 0.15
        if(maAligned && diAligned) sellMult = 0.15; // era 0.05
    }
    // VOLATILE: reduzir ambos (P/D menos confiável em volatilidade extrema)
    else if(currentRegime == REGIME_VOLATILE) {
        buyMult  = 0.50;
        sellMult = 0.50;
    }

    buyScore  = rawBuy  * buyMult;
    sellScore = rawSell * sellMult;
}

void DetectCHoCH() {
    if(ArraySize(swingPoints) < 4) return;

    double atr   = (atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0) ?
                    bufferATR[0] : SymbolInfoDouble(_Symbol, SYMBOL_POINT)*10;
    double closedBar = iClose(_Symbol, PERIOD_CURRENT, 1);
    double minBreak  = atr * 0.08; // threshold menor que BOS (mais precoce)

    // Resetar se muito antigo
    if(g_choch.detected && g_choch.barsAge > 15) {
        g_choch.detected  = false;
        g_choch.confirmed = false;
        g_choch.barsAge   = 0;
    }

    if(g_choch.detected) {
        g_choch.barsAge++;
        // Confirmar na 2ª barra
        if(!g_choch.confirmed) {
            double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);
            double o1 = iOpen(_Symbol,  PERIOD_CURRENT, 1);
            if(g_choch.isBullish  && c1 > o1 && c1 > g_choch.chochLevel)
                g_choch.confirmed = true;
            if(!g_choch.isBullish && c1 < o1 && c1 < g_choch.chochLevel)
                g_choch.confirmed = true;
        }
        return;
    }

    // Encontrar a sequência de swings mais recente
    // CHoCH Bullish: Em downtrend (LL, LH), price quebra o último LH
    // Isso sinaliza possível reversão ANTES de termos HH confirmado

    // Pegar os últimos 4 swings alternados
    SwingPoint sp[4];
    int found = 0;
    for(int i = 0; i < ArraySize(swingPoints) && found < 4; i++) {
        if(found == 0 || swingPoints[i].isHigh != sp[found-1].isHigh) {
            sp[found] = swingPoints[i];
            found++;
        }
    }
    if(found < 4) return;

    // CHoCH Bullish: Sequência LH-LL-LH e price quebra o LH mais recente
    // sp[0]=mais recente
    // Downtrend claro: sp[1]<sp[3] (highs descendentes) e sp[0]<sp[2] (lows descendentes)
    bool downtrend = false;
    bool uptrend   = false;

    if(sp[0].isHigh && !sp[1].isHigh && sp[2].isHigh && !sp[3].isHigh) {
        // ordem: H, L, H, L
        downtrend = (sp[0].price < sp[2].price) && (sp[1].price < sp[3].price);
        // CHoCH bullish: price quebra o último High (sp[0]) em downtrend
        if(downtrend && closedBar > sp[0].price + minBreak) {
            g_choch.detected      = true;
            g_choch.isBullish     = true;
            g_choch.chochLevel    = sp[0].price;
            g_choch.detectedTime  = iTime(_Symbol, PERIOD_CURRENT, 1);
            g_choch.barsAge       = 0;
            g_choch.confirmed     = false;
            if(debugEhPermitido)
                Print("CHoCH BULLISH detectado | Nível=",
                      DoubleToString(g_choch.chochLevel, _Digits),
                      " | Indica possível reversão de baixa para alta");
        }
    }

    if(!sp[0].isHigh && sp[1].isHigh && !sp[2].isHigh && sp[3].isHigh) {
        // ordem: L, H, L, H
        uptrend = (sp[0].price > sp[2].price) && (sp[1].price > sp[3].price);
        // CHoCH bearish: price quebra o último Low (sp[0]) em uptrend
        if(uptrend && closedBar < sp[0].price - minBreak) {
            g_choch.detected      = true;
            g_choch.isBullish     = false;
            g_choch.chochLevel    = sp[0].price;
            g_choch.detectedTime  = iTime(_Symbol, PERIOD_CURRENT, 1);
            g_choch.barsAge       = 0;
            g_choch.confirmed     = false;
            if(debugEhPermitido)
                Print("CHoCH BEARISH detectado | Nível=",
                      DoubleToString(g_choch.chochLevel, _Digits),
                      " | Indica possível reversão de alta para baixa");
        }
    }
}

// CHoCH score: boost para sinais alinhados com o CHoCH
void GetCHoCHScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!g_choch.detected || g_choch.barsAge > 10) return;

    double score = g_choch.confirmed ? 0.85 : 0.55;

    if(g_choch.isBullish)  buyScore  = score;
    else                    sellScore = score;
}

void DetectEqualHighsLows() {
    ArrayFree(equalLevels);

    double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    // FIX v3.2: usar bufferATR[1] (barra fechada) em vez de [0] (live)
    double atr       = (atrValid && ArraySize(bufferATR)>1) ? bufferATR[1] : point*10;
    double tolerance = atr * 0.20; // FIX v3.2: tolerância aumentada de 0.15→0.20 para BTCUSD
    int    lookback  = 60;

    // Coletar todos os highs e lows dos últimos lookback candles
    double highs[], lows[];
    datetime highTimes[], lowTimes[];
    ArrayResize(highs, 0); ArrayResize(highTimes, 0);
    ArrayResize(lows,  0); ArrayResize(lowTimes,  0);

    for(int i = 2; i < lookback-2; i++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, i);
        double l = iLow(_Symbol,  PERIOD_CURRENT, i);
        datetime t = iTime(_Symbol, PERIOD_CURRENT, i);

        // Verificar se é topo local
        if(h > iHigh(_Symbol, PERIOD_CURRENT, i-1) &&
           h > iHigh(_Symbol, PERIOD_CURRENT, i+1) &&
           h > iHigh(_Symbol, PERIOD_CURRENT, i-2) &&
           h > iHigh(_Symbol, PERIOD_CURRENT, i+2)) {
            int s = ArraySize(highs);
            ArrayResize(highs, s+1); ArrayResize(highTimes, s+1);
            highs[s] = h; highTimes[s] = t;
        }
        // Verificar se é fundo local
        if(l < iLow(_Symbol, PERIOD_CURRENT, i-1) &&
           l < iLow(_Symbol, PERIOD_CURRENT, i+1) &&
           l < iLow(_Symbol, PERIOD_CURRENT, i-2) &&
           l < iLow(_Symbol, PERIOD_CURRENT, i+2)) {
            int s = ArraySize(lows);
            ArrayResize(lows, s+1); ArrayResize(lowTimes, s+1);
            lows[s] = l; lowTimes[s] = t;
        }
    }

    // Detectar Equal Highs (2+ topos no mesmo nível ±tolerance)
    for(int i = 0; i < ArraySize(highs); i++) {
        for(int j = i+1; j < ArraySize(highs); j++) {
            if(MathAbs(highs[i] - highs[j]) <= tolerance) {
                // Equal High encontrado
                bool alreadyExists = false;
                for(int k = 0; k < ArraySize(equalLevels); k++) {
                    if(equalLevels[k].isHigh &&
                       MathAbs(equalLevels[k].price - highs[i]) <= tolerance) {
                        equalLevels[k].touchCount++;
                        alreadyExists = true;
                        break;
                    }
                }
                if(!alreadyExists) {
                    int s = ArraySize(equalLevels);
                    ArrayResize(equalLevels, s+1);
                    equalLevels[s].price      = (highs[i] + highs[j]) / 2.0;
                    equalLevels[s].isHigh     = true;
                    equalLevels[s].touchCount = 2;
                    equalLevels[s].swept      = false;
                    equalLevels[s].lastTouch  = MathMax(highTimes[i], highTimes[j]);
                }
                break; // apenas um par por high
            }
        }
    }

    // Detectar Equal Lows (2+ fundos no mesmo nível ±tolerance)
    for(int i = 0; i < ArraySize(lows); i++) {
        for(int j = i+1; j < ArraySize(lows); j++) {
            if(MathAbs(lows[i] - lows[j]) <= tolerance) {
                bool alreadyExists = false;
                for(int k = 0; k < ArraySize(equalLevels); k++) {
                    if(!equalLevels[k].isHigh &&
                       MathAbs(equalLevels[k].price - lows[i]) <= tolerance) {
                        equalLevels[k].touchCount++;
                        alreadyExists = true;
                        break;
                    }
                }
                if(!alreadyExists) {
                    int s = ArraySize(equalLevels);
                    ArrayResize(equalLevels, s+1);
                    equalLevels[s].price      = (lows[i] + lows[j]) / 2.0;
                    equalLevels[s].isHigh     = false;
                    equalLevels[s].touchCount = 2;
                    equalLevels[s].swept      = false;
                    equalLevels[s].lastTouch  = MathMax(lowTimes[i], lowTimes[j]);
                }
                break;
            }
        }
    }

    // Verificar se algum nivel foi varrido recentemente
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    for(int i = 0; i < ArraySize(equalLevels); i++) {
        if(equalLevels[i].isHigh  && bid > equalLevels[i].price)
            equalLevels[i].swept = true;
        if(!equalLevels[i].isHigh && bid < equalLevels[i].price)
            equalLevels[i].swept = true;
    }
}

void GetEqualLevelsScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(ArraySize(equalLevels) == 0) return;

    double bid  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    // FIX: usar bufferATR[1] (barra fechada)
    double atr  = (atrValid && ArraySize(bufferATR)>1) ? bufferATR[1] : 0.001;
    double prox = atr * 0.6;

    for(int i = 0; i < ArraySize(equalLevels); i++) {
        double dist = MathAbs(bid - equalLevels[i].price);

        // ── LÓGICA ICT CORRETA ───────────────────────────────────────
        // EQUAL HIGHS = acumulação de buy stops ACIMA do nível
        //   → Instituições empurram o preço ACIMA para ativar esses stops
        //   → Após o sweep, VENDEM contra os compradores capturados
        //   → SELL signal: preço JÁ sweepou (swept=true) E agora está
        //     ABAIXO do equal high (reversão confirmada)
        //
        // EQUAL LOWS = acumulação de sell stops ABAIXO do nível
        //   → Instituições empurram o preço ABAIXO para ativar esses stops
        //   → Após o sweep, COMPRAM contra os vendedores capturados
        //   → BUY signal: preço JÁ sweepou (swept=true) E agora está
        //     ACIMA do equal low (reversão confirmada)
        //
        // Fonte: ICT/Michael Huddleston, TrendSpider, SmartMoneyICT
        // O código anterior dava score com swept=false (ANTES do sweep)
        // o que é o oposto da lógica — entrava contra a instituição

        if(equalLevels[i].isHigh) {
            // Equal High já sweepado: preço voltou abaixo = SELL (reversão)
            if(equalLevels[i].swept && bid < equalLevels[i].price && dist <= prox) {
                double str = (equalLevels[i].touchCount >= 3) ? 0.90 : 0.70;
                sellScore = MathMax(sellScore, str);
            }
            // Pre-sweep: preço se aproximando do equal high = aguardar,
            // mas pequena pontuação de venda antecipada (opcional, fraca)
            else if(!equalLevels[i].swept && bid < equalLevels[i].price &&
                    dist <= prox * 0.3) { // muito próximo — setup iminente
                sellScore = MathMax(sellScore, 0.35); // sinal fraco antecipado
            }
        } else {
            // Equal Low já sweepado: preço voltou acima = BUY (reversão)
            if(equalLevels[i].swept && bid > equalLevels[i].price && dist <= prox) {
                double str = (equalLevels[i].touchCount >= 3) ? 0.90 : 0.70;
                buyScore = MathMax(buyScore, str);
            }
            // Pre-sweep: preço muito próximo do equal low = sinal fraco antecipado
            else if(!equalLevels[i].swept && bid > equalLevels[i].price &&
                    dist <= prox * 0.3) {
                buyScore = MathMax(buyScore, 0.35);
            }
        }
    }
}

void DetectBreakerBlocks() {
    // [R08] O ArrayFree(breakerBlocks) que existia aqui destruía o estado a
    // cada candle: barsAge voltava sempre a 1 (a expiração em 30 barras nunca
    // disparava) e o flag 'tested' era perdido, anulando o
    // "if(breakerBlocks[i].tested) continue" de GetBreakerBlockScore.
    // Agora o array PERSISTE: primeiro envelhecemos/expiramos o que já existe,
    // depois acrescentamos apenas os blocos novos (dedupe pelo time do OB).

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    // ── 1. Envelhecer, marcar reteste e expirar os blocos existentes ──────
    for(int i = ArraySize(breakerBlocks)-1; i >= 0; i--) {
        breakerBlocks[i].barsAge++;

        // Reteste: price entrou na zona do breaker block
        if(bid >= breakerBlocks[i].low && bid <= breakerBlocks[i].high)
            breakerBlocks[i].tested = true;

        // Expirar após 30 barras
        if(breakerBlocks[i].barsAge > 30) {
            for(int j = i; j < ArraySize(breakerBlocks)-1; j++)
                breakerBlocks[j] = breakerBlocks[j+1];
            ArrayResize(breakerBlocks, ArraySize(breakerBlocks)-1);
        }
    }

    if(ArraySize(orderBlocks) == 0) return;

    double closedBar = iClose(_Symbol, PERIOD_CURRENT, 1);

    // ── 2. Detectar OBs recém-quebrados e registrar novos breakers ────────
    for(int i = 0; i < ArraySize(orderBlocks); i++) {
        bool broken   = false;
        bool nowBull  = false;

        if(orderBlocks[i].isBullish) {
            // OB bullish é "quebrado" se o preço fechou abaixo do low do OB
            // → antigo suporte vira resistência (breaker bearish)
            if(closedBar < orderBlocks[i].low) { broken = true; nowBull = false; }
        } else {
            // OB bearish é "quebrado" se o preço fechou acima do high do OB
            // → antiga resistência vira suporte (breaker bullish)
            if(closedBar > orderBlocks[i].high) { broken = true; nowBull = true; }
        }
        if(!broken) continue;

        // Já registramos este breaker num candle anterior?
        bool exists = false;
        for(int k = 0; k < ArraySize(breakerBlocks); k++) {
            if(breakerBlocks[k].time == orderBlocks[i].time) { exists = true; break; }
        }
        if(exists) continue;

        int s = ArraySize(breakerBlocks);
        ArrayResize(breakerBlocks, s+1);
        breakerBlocks[s].time      = orderBlocks[i].time;
        breakerBlocks[s].high      = orderBlocks[i].high;
        breakerBlocks[s].low       = orderBlocks[i].low;
        breakerBlocks[s].isBullish = nowBull;
        breakerBlocks[s].barsAge   = 0;
        breakerBlocks[s].tested    = false;
    }
}

// Score baseado em Breaker Blocks
void GetBreakerBlockScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(ArraySize(breakerBlocks) == 0) return;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    // FIX: usar bufferATR[1] (barra fechada)
    double atr   = (atrValid && ArraySize(bufferATR)>1) ? bufferATR[1] : 0.001;
    double prox  = atr * 0.8;

    for(int i = 0; i < ArraySize(breakerBlocks); i++) {
        if(breakerBlocks[i].tested) continue; // já testado = menos confiável

        bool inZone  = (bid >= breakerBlocks[i].low && bid <= breakerBlocks[i].high);
        bool nearZone = (MathAbs(bid - breakerBlocks[i].low) <= prox ||
                         MathAbs(bid - breakerBlocks[i].high) <= prox);

        if(!inZone && !nearZone) continue;

        // Breaker bullish (antigo bearish OB que foi quebrado = agora suporte)
        if(breakerBlocks[i].isBullish) {
            // Comprar quando price retorna ao breaker bullish
            if(bid >= breakerBlocks[i].low) {
                buyScore = MathMax(buyScore, inZone ? 0.90 : 0.70);
                if(debugEhPermitido && inZone)
                    Print("BREAKER BLOCK BULLISH: Price no suporte invertido | ",
                          DoubleToString(breakerBlocks[i].low, _Digits),
                          " - ", DoubleToString(breakerBlocks[i].high, _Digits));
            }
        }
        // Breaker bearish (antigo bullish OB que foi quebrado = agora resistência)
        else {
            if(bid <= breakerBlocks[i].high) {
                sellScore = MathMax(sellScore, inZone ? 0.90 : 0.70);
                if(debugEhPermitido && inZone)
                    Print("BREAKER BLOCK BEARISH: Price na resistência invertida | ",
                          DoubleToString(breakerBlocks[i].low, _Digits),
                          " - ", DoubleToString(breakerBlocks[i].high, _Digits));
            }
        }
    }
}

bool InitializeMACDFast() {
    if(handleMACDFast != INVALID_HANDLE) {
        IndicatorRelease(handleMACDFast);
        handleMACDFast = INVALID_HANDLE;
    }

    handleMACDFast = iMACD(_Symbol, PERIOD_CURRENT, 3, 10, 16, PRICE_CLOSE);
    if(handleMACDFast == INVALID_HANDLE) {
        Print("AVISO: MACD Fast (3-10-16) não criado. Usando MACD padrão.");
        return false;
    }

    ArraySetAsSeries(bufferMACDFast,     true);
    ArraySetAsSeries(bufferMACDFastSig,  true);
    ArraySetAsSeries(bufferMACDFastHist, true);

    if(debugEhPermitido)
        Print("MACD Fast (3-10-16) inicializado com sucesso.");
    return true;
}

bool UpdateMACDFastBuffer() {
    if(handleMACDFast == INVALID_HANDLE) return false;

    int copied = CopyBuffer(handleMACDFast, 0, 0, 10, bufferMACDFast);
    if(copied <= 0) return false;

    CopyBuffer(handleMACDFast, 1, 0, 10, bufferMACDFastSig);

    ArrayResize(bufferMACDFastHist, 10);
    for(int i = 0; i < 10; i++)
        bufferMACDFastHist[i] = bufferMACDFast[i] - bufferMACDFastSig[i];

    return true;
}

// Score do MACD Fast — mais responsivo a mudanças de momentum
void GetMACDFastScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(handleMACDFast == INVALID_HANDLE ||
       ArraySize(bufferMACDFast)    < 4 ||
       ArraySize(bufferMACDFastSig) < 4 ||
       ArraySize(bufferMACDFastHist)< 4) return;

    // FIX: usar barras fechadas — [0] é barra viva
    double hist0 = bufferMACDFastHist[1]; // última fechada
    double hist1 = bufferMACDFastHist[2];
    double hist2 = bufferMACDFastHist[3];

    bool crossBull   = (hist0 > 0 && hist1 <= 0);
    bool momentumBull = (hist0 > 0 && hist0 > hist1 && hist1 > hist2);
    bool crossBear   = (hist0 < 0 && hist1 >= 0);
    bool momentumBear = (hist0 < 0 && hist0 < hist1 && hist1 < hist2);

    if(crossBull)         buyScore  = 1.0;
    else if(momentumBull) buyScore  = 0.7;

    if(crossBear)         sellScore = 1.0;
    else if(momentumBear) sellScore = 0.7;
}

// ============================================================
// NOVA FUNÇÃO — CheckSessionBias()
// Determina o viés da sessão atual baseado no ADR e OHLC do dia
// Research: o low/high da sessão anterior define o bias diário
// ============================================================
void GetSessionBiasScore(double &buyScore, double &sellScore) {
    // [R17] Antes esta função sempre devolvia 0.6/0.2 ou 0.2/0.6 — jamais 0/0.
    // Com peso 5 em CalculateIndicatorScores, ela entrava em totalWeight e em
    // activeIndicators em todos os ciclos, mesmo com o preço colado na abertura
    // do dia (situação em que não há viés algum). Agora exige um afastamento
    // mínimo da abertura para votar, e publica só o lado vencedor.
    buyScore  = 0.0;
    sellScore = 0.0;

    // Dados dos dias anteriores (para o ADR)
    MqlRates daily[];
    ArraySetAsSeries(daily, true);
    if(CopyRates(_Symbol, PERIOD_D1, 1, 5, daily) < 2) return;

    // ADR (Average Daily Range) dos últimos dias disponíveis
    int    adrBars = ArraySize(daily);
    double adr = 0;
    for(int i = 0; i < adrBars; i++) adr += daily[i].high - daily[i].low;
    adr /= (double)adrBars;
    if(adr <= 0) return;

    double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double dayOpen = iOpen(_Symbol, PERIOD_D1, 0);
    double dayHigh = iHigh(_Symbol, PERIOD_D1, 0);
    double dayLow  = iLow(_Symbol,  PERIOD_D1, 0);
    if(dayOpen <= 0) return;

    // Viés só existe com afastamento relevante da abertura (>= 10% do ADR).
    double distFromOpen = bid - dayOpen;
    if(MathAbs(distFromOpen) < adr * 0.10) return;

    bool   bullishDay = (distFromOpen > 0);
    double score      = MathMin(0.40 + MathAbs(distFromOpen) / adr, 0.85);

    // Perto do extremo do dia (< 10% do ADR) o movimento está esticado:
    // reduz o score na direção do extremo em vez de reforçá-lo.
    double distFromHigh = dayHigh - bid;
    double distFromLow  = bid - dayLow;
    if(bullishDay && distFromHigh < adr * 0.10) score *= 0.40;
    if(!bullishDay && distFromLow  < adr * 0.10) score *= 0.40;

    if(score < 0.15) return;   // resíduo irrelevante: não vota

    if(bullishDay) buyScore  = score;
    else           sellScore = score;
}

// ══════════════════════════════════════════════════════════════════
// NOVA FUNÇÃO — Detectar Bollinger Band Riding
// Retorna: 1=riding bullish, -1=riding bearish, 0=não está em riding
// ══════════════════════════════════════════════════════════════════
 
int DetectBBRiding() {
    if(!bbValid || !atrValid || !adxValid) return 0;
    if(ArraySize(bufferBBMiddle) < 5 || ArraySize(bufferBBUpper) < 5) return 0;
    if(ArraySize(bufferBBLower) < 5 || ArraySize(bufferATR) < 3) return 0;
    if(ArraySize(bufferADXPlus) < 2 || ArraySize(bufferADXMinus) < 2) return 0;
 
    // ── 1. Verificar fechamentos consecutivos acima/abaixo da BB middle ──
    int barsAboveMiddle = 0, barsBelowMiddle = 0;
    int lookback = 5;
 
    for(int i = 1; i <= lookback; i++) {
        double c = iClose(_Symbol, PERIOD_CURRENT, i);
        if(ArraySize(bufferBBMiddle) > i) {
            if(c > bufferBBMiddle[i]) barsAboveMiddle++;
            if(c < bufferBBMiddle[i]) barsBelowMiddle++;
        }
    }
 
    // Exige 4 de 5 barras acima/abaixo para confirmar riding
    bool ridingUp   = (barsAboveMiddle >= 4);
    bool ridingDown = (barsBelowMiddle >= 4);
 
    if(!ridingUp && !ridingDown) return 0;
 
    // ── 2. ATR expandindo — FIX: barras fechadas [1] e [2] ───────
    bool atrExpanding = (ArraySize(bufferATR)>2 && bufferATR[1] > bufferATR[2] * 1.05);
 
    // ── 3. ADX crescendo — FIX: barras fechadas [1] e [2] ────────
    bool adxGrowing = (adxValid && ArraySize(bufferADX) > 2 &&
                       bufferADX[1] > bufferADX[2]);
 
    // FIX: usar [1] para DI ratio
    double diRatioBull = (ArraySize(bufferADXMinus)>1 && bufferADXMinus[1] > 0) ?
                          bufferADXPlus[1] / bufferADXMinus[1] : 1.0;
    double diRatioBear = (ArraySize(bufferADXPlus)>1 && bufferADXPlus[1] > 0) ?
                          bufferADXMinus[1] / bufferADXPlus[1] : 1.0;
 
    // ── 4. MACD histograma — FIX: barras fechadas [1],[2],[3] ────
    bool macdAccelUp   = false, macdAccelDown = false;
    if(macdValid && ArraySize(bufferMACDHist) > 3) {
        macdAccelUp   = (bufferMACDHist[1] > 0 &&
                         bufferMACDHist[1] > bufferMACDHist[2] &&
                         bufferMACDHist[2] > bufferMACDHist[3]);
        macdAccelDown = (bufferMACDHist[1] < 0 &&
                         bufferMACDHist[1] < bufferMACDHist[2] &&
                         bufferMACDHist[2] < bufferMACDHist[3]);
    }
 
    // ── Decisão ──────────────────────────────────────────────────
    // Riding bullish confirmado: fechamentos acima + ATR expansão
    // + ADX crescendo + DI bullish + MACD acelerando
    if(ridingUp && atrExpanding && adxGrowing &&
       diRatioBull >= 1.40 && macdAccelUp) {
        if(debugEhPermitido) {
            static datetime lastRidingLog = 0;
            datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
            if(cc != lastRidingLog) {
                lastRidingLog = cc;
                Print("BB RIDING BULLISH | Barras acima: ", barsAboveMiddle,
                      "/", lookback, " | ATR=", DoubleToString(bufferATR[0],2),
                      " | ADX=", DoubleToString(bufferADX[0],1),
                      " | DI_ratio=", DoubleToString(diRatioBull,2), "x");
            }
        }
        return 1;
    }
 
    if(ridingDown && atrExpanding && adxGrowing &&
       diRatioBear >= 1.40 && macdAccelDown) {
        if(debugEhPermitido) {
            static datetime lastRidingLog2 = 0;
            datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
            if(cc != lastRidingLog2) {
                lastRidingLog2 = cc;
                Print("BB RIDING BEARISH | Barras abaixo: ", barsBelowMiddle,
                      "/", lookback, " | DI_ratio=",
                      DoubleToString(diRatioBear,2), "x");
            }
        }
        return -1;
    }
 
    return 0;
}


//+------------------------------------------------------------------+
//| VERIFICAR SE É CONTINUAÇÃO DE TENDÊNCIA (FIX T1)               |
//+------------------------------------------------------------------+
bool IsTrendContinuation(ENUM_SIGNAL_TYPE signalDir) {
    if(!adxValid || !macdValid || !atrValid) return false;
    if(ArraySize(bufferADX)      == 0) return false;
    if(ArraySize(bufferADXPlus)  == 0) return false;
    if(ArraySize(bufferADXMinus) == 0) return false;
    if(ArraySize(bufferATR)      == 0 || bufferATR[0] <= 0) return false;

    double adx    = bufferADX[0];
    double diPlus = bufferADXPlus[0];
    double diMinus= bufferADXMinus[0];
    double atr    = bufferATR[0];
    double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    // ── Critério 1: Tendência estabelecida (ADX + DI dominante) ────
    bool trendBullish = (adx >= (double)InpADXMinStrength &&
                         diPlus  > diMinus &&
                         (diMinus > 0 ? diPlus/diMinus : 99.0) >= 1.4);

    bool trendBearish = (adx >= (double)InpADXMinStrength &&
                         diMinus > diPlus &&
                         (diPlus > 0 ? diMinus/diPlus : 99.0) >= 1.4);

    // Não é uma tendência estabelecida
    if(signalDir == SIGNAL_BUY  && !trendBullish) return false;
    if(signalDir == SIGNAL_SELL && !trendBearish) return false;

    // ── Critério 2: MACD alinhado com a direção ─────────────────────
    bool macdAligned = false;
    if(signalDir == SIGNAL_BUY &&
       ArraySize(bufferMACD) > 0 && ArraySize(bufferMACDSignal) > 0)
        macdAligned = (bufferMACD[0] > bufferMACDSignal[0]) ||
                      (ArraySize(bufferMACDHist) > 1 &&
                       bufferMACDHist[0] > bufferMACDHist[1] &&
                       bufferMACDHist[0] > -atr * 0.5 / point);

    if(signalDir == SIGNAL_SELL &&
       ArraySize(bufferMACD) > 0 && ArraySize(bufferMACDSignal) > 0)
        macdAligned = (bufferMACD[0] < bufferMACDSignal[0]) ||
                      (ArraySize(bufferMACDHist) > 1 &&
                       bufferMACDHist[0] < bufferMACDHist[1] &&
                       bufferMACDHist[0] < atr * 0.5 / point);

    // ── Critério 3: Regime confirma a direção ───────────────────────
    bool regimeConfirms =
        (signalDir == SIGNAL_BUY  && currentRegime == REGIME_TRENDING_UP)   ||
        (signalDir == SIGNAL_SELL && currentRegime == REGIME_TRENDING_DOWN);

    // ── Critério 4: Price acima/abaixo da MA200 ─────────────────────
    bool ma200Confirms = false;
    if(ma200Valid && ArraySize(bufferMA200) > 0) {
        if(signalDir == SIGNAL_BUY  && bid > bufferMA200[0]) ma200Confirms = true;
        if(signalDir == SIGNAL_SELL && bid < bufferMA200[0]) ma200Confirms = true;
    }

    // ── Critério 5: Estrutura de mercado (swing sequence) ────────────
    bool structureConfirms = false;
    ENUM_MARKET_STRUCTURE ms = GetMarketStructure();
    if(signalDir == SIGNAL_BUY  && ms == STRUCTURE_UPTREND)   structureConfirms = true;
    if(signalDir == SIGNAL_SELL && ms == STRUCTURE_DOWNTREND)  structureConfirms = true;

    // ── Score de continuação ─────────────────────────────────────────
    int score = (macdAligned      ? 1 : 0) +
                (regimeConfirms   ? 2 : 0) + // peso duplo — regime é crítico
                (ma200Confirms    ? 1 : 0) +
                (structureConfirms ? 1 : 0);

    bool isContinuation = (score >= 3); // exige pelo menos 3 de 5 pontos

    if(isContinuation && debugEhPermitido) {
        static datetime lastContLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastContLog) {
            lastContLog = cc;
            Print("TREND_CONTINUATION confirmado | Dir=", EnumToString(signalDir),
                  " | ADX=", DoubleToString(adx, 1),
                  " | Score=", score, "/5",
                  " | macd=", macdAligned ? "S" : "N",
                  " | regime=", regimeConfirms ? "S" : "N",
                  " | ma200=", ma200Confirms ? "S" : "N",
                  " | struct=", structureConfirms ? "S" : "N");
        }
    }

    return isContinuation;
}

//+------------------------------------------------------------------+
//| VERIFICAR SESSÃO ATIVA PARA OURO (FIX T3)                      |
//+------------------------------------------------------------------+
bool IsGoldActiveSession() {
    // FIX CRÍTICO: usar TimeGMT() — TimeCurrent() é UTC+2/+3 no XM
    // Com TimeCurrent(), o dead zone 22:00-23:30 era detectado com 2h de defasagem
    // resultando em: bloqueio às 00:00-01:30 UTC real (correto seria 22:00-23:30 UTC)
    MqlDateTime dt;
    TimeToStruct(TimeGMT(), dt);  // FIX: TimeGMT()
    double h = dt.hour + dt.min / 60.0;

    // Dead zone real confirmada por múltiplas fontes (TMGM, EBC, TradeFactor):
    // 22:00-23:00 UTC = daily market reset/restart (spread máximo, liquidez mínima)
    // 23:00-00:00 UTC = início do Sydney (liquidez ainda muito baixa para GOLD)
    // Ampliamos para 22:00-23:30 para cobrir o rollover completo
    bool deadZone = (h >= 22.0 && h < 23.5);
    return !deadZone;
}

//+------------------------------------------------------------------+
//| SCORE DE ENTRADA EM PULLBACK (FIX T6)                           |
//+------------------------------------------------------------------+
void GetPullbackEntryScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!adxValid || !atrValid || !bbValid) return;
    if(ArraySize(bufferADX)     < 2) return;
    if(ArraySize(bufferATR)     < 2 || bufferATR[1] <= 0) return;
    if(ArraySize(bufferBBUpper) < 2 || ArraySize(bufferBBLower) < 2) return;

    // FIX 5: usar barra FECHADA [1] — [0] é barra viva com dados parciais
    double adx     = bufferADX[1];
    double atr     = bufferATR[1];
    double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double bbRange = bufferBBUpper[1] - bufferBBLower[1];

    if(adx < (double)InpADXMinStrength * 0.8 || bbRange <= 0) return;

    double diPlus  = (ArraySize(bufferADXPlus)  > 1) ? bufferADXPlus[1]  : 0.0;
    double diMinus = (ArraySize(bufferADXMinus) > 1) ? bufferADXMinus[1] : 0.0;

    // ── Pullback em tendência de BAIXA ───────────────────────────────
    // FIX 3b simétrico: exigir DI ratio >= 1.4x para pullback SELL
    bool bearishTrend = (diMinus > diPlus * 1.4); // FIX: era 1.3x
    if(bearishTrend) {
        double bbPos = (bid - bufferBBLower[1]) / bbRange;  // FIX: [1]

        bool goodPullback = (bbPos >= 0.30 && bbPos <= 0.65);
        bool rsiPullback  = rsiValid && ArraySize(bufferRSI) > 2 &&
                            bufferRSI[1] >= 40.0 && bufferRSI[1] <= 60.0;  // FIX: [1]

        bool pullbackEnding = rsiValid && ArraySize(bufferRSI) > 3 &&
                              bufferRSI[1] < bufferRSI[2] &&  // FIX: shift +1
                              bufferRSI[2] < bufferRSI[3];

        if(goodPullback && rsiPullback) {
            double strength = MathMin(diMinus / MathMax(diPlus, 0.01) / 3.0, 1.0);
            sellScore = pullbackEnding ?
                        MathMin(strength * 1.3, 1.0) :
                        strength;
            if(debugEhPermitido && sellScore > 0.5) {
                static datetime lastPBLog = 0;
                datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
                if(cc != lastPBLog) {
                    lastPBLog = cc;
                    Print("PULLBACK_SELL_ENTRY | bbPos=", DoubleToString(bbPos*100,0), "%",
                          " | RSI=", DoubleToString(bufferRSI[1],1),  // FIX: [1]
                          " | DI-=", DoubleToString(diMinus,1),
                          " | Score=", DoubleToString(sellScore,2));
                }
            }
        }
    }

    bool bullishTrend = (diPlus > diMinus * 1.4);
    if(bullishTrend) {
        double bbPos = (bid - bufferBBLower[1]) / bbRange;  // FIX: [1]

        bool goodPullback = (bbPos >= 0.35 && bbPos <= 0.70);
        bool rsiPullback  = rsiValid && ArraySize(bufferRSI) > 2 &&
                            bufferRSI[1] >= 40.0 && bufferRSI[1] <= 60.0;  // FIX: [1]

        bool pullbackEnding = rsiValid && ArraySize(bufferRSI) > 3 &&
                              bufferRSI[1] > bufferRSI[2] &&  // FIX: shift +1
                              bufferRSI[2] > bufferRSI[3];

        if(goodPullback && rsiPullback) {
            double strength = MathMin(diPlus / MathMax(diMinus, 0.01) / 3.0, 1.0);
            buyScore = pullbackEnding ?
                       MathMin(strength * 1.3, 1.0) : strength;
        }
    }
}

bool IsSellExhausted() {
    if(!bbValid || !rsiValid || !atrValid) return false;
    if(ArraySize(bufferBBLower)  == 0) return false;
    if(ArraySize(bufferBBUpper)  == 0) return false;
    if(ArraySize(bufferBBMiddle) == 0) return false;
    if(ArraySize(bufferRSI)      == 0) return false;
    if(ArraySize(bufferATR)      == 0 || bufferATR[0] <= 0) return false;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double atr   = bufferATR[0];
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double rsi   = bufferRSI[0];

    // ── Condição 1: Preço abaixo da BB Lower ──────────────────────
    bool belowBBLower = (bid < bufferBBLower[0]);
    bool nearBBLower  = (bid < bufferBBLower[0] + atr * 0.5);

    if(!nearBBLower) return false; // longe da BB lower → não se aplica

    // ── Condição 2: RSI em zona de perigo para venda ───────────────
    // Threshold mais amplo do que o original (era 30, agora 42)
    bool rsiDangerous = (rsi < 42.0);

    // RSI caindo de zone oversold anterior = bounce confirmando
    bool rsiBouncing = false;
    if(ArraySize(bufferRSI) > 3) {
        double rsiMin3 = MathMin(bufferRSI[1], MathMin(bufferRSI[2], bufferRSI[3]));
        rsiBouncing = (rsi > rsiMin3 && rsiMin3 < 40.0);
    }

    // ── Condição 3: Velas consecutivas abaixo da BB Lower ─────────
    // 2+ velas abaixo = movimento estendido, bounce provável
    int consecutiveBelowBB = 0;
    for(int k = 1; k <= 4; k++) {
        if(ArraySize(bufferBBLower) > k &&
           iClose(_Symbol, PERIOD_CURRENT, k) < bufferBBLower[k])
            consecutiveBelowBB++;
        else
            break;
    }
    bool extendedBelowBB = (consecutiveBelowBB >= 2);

    // ── Condição 4: Amplitude do movimento (exaustão) ─────────────
    // Calcular queda dos últimos 20 candles
    double hh20 = iHigh(_Symbol, PERIOD_CURRENT, 0);
    double ll20 = iLow(_Symbol,  PERIOD_CURRENT, 0);
    for(int k = 1; k < 20; k++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, k);
        double l = iLow(_Symbol,  PERIOD_CURRENT, k);
        if(h > hh20) hh20 = h;
        if(l < ll20) ll20 = l;
    }
    double amplitudeFactor = (atr > 0) ? (hh20 - ll20) / atr : 0;
    // Movimento > 3 ATR em 20 candles = exaustão moderada
    // Movimento > 5 ATR = exaustão severa
    bool moderateExhaustion = (amplitudeFactor >= 3.0);
    bool severeExhaustion   = (amplitudeFactor >= 5.0);

    // ── Condição 5: MACD momentum se esgotando ────────────────────
    bool macdEsgotando = false;
    if(macdValid && ArraySize(bufferMACDHist) > 2) {
        // Histograma bearish mas menos negativo = momentum perdendo força
        bool histNarrowing = (bufferMACDHist[0] < 0 &&
                              MathAbs(bufferMACDHist[0]) < MathAbs(bufferMACDHist[1]));
        macdEsgotando = histNarrowing;
    }

    // ── Decisão: SELL Exausted? ────────────────────────────────────
    // Nível 1: Bloqueio ABSOLUTO — preço abaixo BB Lower + RSI < 42 + 2+ velas
    if(belowBBLower && rsiDangerous && extendedBelowBB) {
        if(debugEhPermitido)
            Print("SELL_EXHAUSTED L1: Abaixo BB Lower + RSI=",
                  DoubleToString(rsi, 1), " + ",
                  consecutiveBelowBB, " velas consecutivas");
        return true;
    }

    // Nível 2: Bloqueio ABSOLUTO — preço abaixo BB Lower + RSI < 42 + exaustão severa
    if(belowBBLower && rsiDangerous && severeExhaustion) {
        if(debugEhPermitido)
            Print("SELL_EXHAUSTED L2: Abaixo BB Lower + RSI=",
                  DoubleToString(rsi, 1), " + amplitude=",
                  DoubleToString(amplitudeFactor, 1), "xATR");
        return true;
    }

    // Nível 3: Bloqueio FORTE — perto da BB Lower + RSI < 38 + exaustão moderada
    if(nearBBLower && rsi < 38.0 && moderateExhaustion) {
        if(debugEhPermitido)
            Print("SELL_EXHAUSTED L3: Próximo BB Lower + RSI=",
                  DoubleToString(rsi, 1), " + amplitude=",
                  DoubleToString(amplitudeFactor, 1), "xATR");
        return true;
    }

    // Nível 4: Bloqueio MODERADO — perto da BB Lower + RSI bouncing
    if(nearBBLower && rsiBouncing) {
        if(debugEhPermitido)
            Print("SELL_EXHAUSTED L4: RSI bouncing de oversold perto de BB Lower");
        return true;
    }

    // Nível 5: MACD se esgotando + RSI < 42 + perto de BB Lower
    if(nearBBLower && rsiDangerous && macdEsgotando) {
        if(debugEhPermitido)
            Print("SELL_EXHAUSTED L5: MACD esgotando + RSI=",
                  DoubleToString(rsi, 1), " perto de BB Lower");
        return true;
    }

    return false;
}

//+------------------------------------------------------------------+
//| GERAR SINAL PONDERADO - IMPLEMENTAÇÃO COMPLETA                   |
//+------------------------------------------------------------------+
SignalData GenerateWeightedSignal(bool isManageCall = false) {
   SignalData signal;
   signal.signal         = SIGNAL_NONE;
   signal.confidence     = 0.0;
   signal.confidenceBase = 0.0;   // [R03]
   signal.confluence     = 0;
   signal.reason       = "";
   signal.mlPrediction = 0.5;
   signal.riskReward   = 0.0;
   signal.regime       = currentRegime;
   signal.pattern      = CheckCandlePatterns();
   signal.suggestedSL  = 0.0;
   signal.suggestedTP  = 0.0;

   static datetime   lastManageCandleTime = 0;
   static SignalData cachedManageSignal;

   if(isManageCall) {
      datetime currentCandleTime = iTime(_Symbol, PERIOD_CURRENT, 0);
      if(currentCandleTime == lastManageCandleTime) return cachedManageSignal;
      lastManageCandleTime = currentCandleTime;
   }

   // ========== 1. VALIDAÇÕES RÍGIDAS ==========
   if(!VerifyCriticalIndicators()) {
      signal.reason = "INDICADORES_CRITICOS_FALHARAM";
      if(isManageCall) cachedManageSignal = signal; return signal;
   }
   if(!CheckDataQuality()) {
      signal.reason = "DADOS_INSUFICIENTES";
      if(isManageCall) cachedManageSignal = signal; return signal;
   }

    if(InpUseMarketRegimeFilter) {
      if(currentRegime == REGIME_VOLATILE) {
         // FIX: não bloquear regime volátil quando há breakout momentum ativo
         // ou quando ADX forte confirma tendência (explosões legítimas em ouro/BTC)
         bool bmActive = (InpUseBreakoutMomentum && g_bm.active);
         bool adxStrongVolatile = adxValid && ArraySize(bufferADX) > 0 &&
                                  bufferADX[0] >= (double)InpADXMinStrength * 1.5;
         if(!bmActive && !adxStrongVolatile) {
            signal.reason = "REGIME_VOLATILE_BLOQUEADO";
            if(isManageCall) cachedManageSignal = signal; return signal;
         }
         signal.reason += "REGIME_VOLATILE_PERMITIDO_";
         signal.reason += bmActive ? "BM_ATIVO;" : "ADX_FORTE;";
      }
      if(currentRegime == REGIME_UNKNOWN) {
         // FIX T5: ADX forte desbloqueou mesmo em UNKNOWN
         bool adxOverride =
            adxValid                                             &&
            ArraySize(bufferADX)      > 0                       &&
            ArraySize(bufferADXPlus)  > 0                       &&
            ArraySize(bufferADXMinus) > 0                       &&
            bufferADX[0]    >= (double)InpADXMinStrength * 1.3  && // antes 1.5
            MathAbs(bufferADXPlus[0] - bufferADXMinus[0]) >= 10.0; // antes 12.0
         if(!adxOverride) {
            signal.reason = "REGIME_UNKNOWN_BLOQUEADO";
            if(isManageCall) cachedManageSignal = signal; return signal;
         }
         signal.reason += StringFormat(
            "REGIME_UNKNOWN_ADX_OVERRIDE(ADX:%.1f|DI+:%.1f|DI-:%.1f);",
            bufferADX[0], bufferADXPlus[0], bufferADXMinus[0]);
      }
   }

   if(InpUseVolatilityFilter) {
      double volatilityPercentile = CalculateVolatilityPercentile();
      double volatilityThreshold  = 0.95;
      if(assetConfig.category == CAT_METALS || assetConfig.category == CAT_CRYPTO)
         volatilityThreshold = 0.99;
      else if(assetConfig.category == CAT_ENERGY)
         volatilityThreshold = 0.97;
      bool trendRegime = (currentRegime == REGIME_TRENDING_UP ||
                          currentRegime == REGIME_TRENDING_DOWN);
      bool adxStrong   = (adxValid && ArraySize(bufferADX) > 0 &&
                          bufferADX[0] >= (double)InpADXMinStrength * 1.6);
      if(trendRegime && adxStrong) volatilityThreshold = 1.01;
      // FIX: não bloquear volatilidade excessiva quando há breakout momentum ativo
      // ou quando ADX forte confirma tendência (explosões legítimas em ouro/BTC)
      bool bmActive = (InpUseBreakoutMomentum && g_bm.active);
      if(volatilityPercentile > volatilityThreshold && !bmActive && !adxStrong) {
         signal.reason = "VOLATILIDADE_EXCESSIVA_" +
                         DoubleToString(volatilityPercentile*100, 1) + "%";
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
      if(volatilityPercentile > volatilityThreshold && (bmActive || adxStrong)) {
         signal.reason += "VOLATILIDADE_EXCESSIVA_PERMITIDA_";
         signal.reason += bmActive ? "BM_ATIVO;" : "ADX_FORTE;";
      }
      // FIX 5: Volatilidade alta exige ADX mínimo reforçado (dias de tariff/macro news)
      // Quando ATR está no top 10% histórico mas sem ADX forte = spike sem tendência real
      if(volatilityPercentile > 0.90 && adxValid && ArraySize(bufferADX)>0 &&
         bufferADX[0] < (double)InpADXMinStrength * 1.3 && !bmActive) {
         signal.reason = StringFormat(
            "VOLATILIDADE_ALTA_ADX_INSUFICIENTE(Vol:%.0f%%|ADX:%.1f<%.1f);",
            volatilityPercentile*100, bufferADX[0], (double)InpADXMinStrength*1.3);
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
   }

   // ========== BREAKOUT MOMENTUM: bypass do filtro de spread e threshold ==========
   // Se um breakout explosivo está ativo (g_bm.active), permitimos spread mais alto
   // e rebaixamos o threshold mínimo para 45 (em vez do InpMinConfluence normal).
   // Isso garante que spikes como o de $1.300 visto no gráfico sejam capturados.
   bool bmBypassActive = (InpUseBreakoutMomentum && g_bm.active);

   // [R14] A verificação de limite do BM (multiplicador + extra de metais/cripto)
   // mudou para dentro de IsSpreadAcceptable/GetMaxSpreadPips e passou a ser
   // aplicada também no CheckSpread() do OnTick — que antes barrava a entrada
   // e retornava antes deste ponto ser alcançado.
   if(!IsSpreadAcceptable(bmBypassActive)) {
      signal.reason = bmBypassActive ? "SPREAD_ELEVADO_MESMO_BM" : "SPREAD_ELEVADO";
      if(isManageCall) cachedManageSignal = signal;
      return signal;
   }

   // ========== 2. INDICADORES TRADICIONAIS ==========
   IndicatorScore scores[];
   CalculateIndicatorScores(scores);
   if(ArraySize(scores) < 5) {
      signal.reason = "INDICADORES_INSUFICIENTES_" + IntegerToString(ArraySize(scores));
      if(isManageCall) cachedManageSignal = signal; return signal;
   }

   // FVG contextual + Pullback-to-FVG (conceito slides 5-8)
   if(InpUseFVG) {
      int idx = ArraySize(scores);
      ArrayResize(scores, idx + 1);
      scores[idx].name   = "FVG";
      scores[idx].weight = InpFVGWeight;
      bool h4Bull = g_sweepShift.sweepDetected && g_sweepShift.isBullishSweep;
      bool h4Bear = g_sweepShift.sweepDetected && !g_sweepShift.isBullishSweep;
      bool m5Bull = g_sweepShift.shiftConfirmed && g_sweepShift.isBullishSweep;
      bool m5Bear = g_sweepShift.shiftConfirmed && !g_sweepShift.isBullishSweep;
      double fvgBuy, fvgSell;
      GetFVGScoreContextual(fvgBuy, fvgSell, h4Bull, h4Bear, m5Bull, m5Bear);
      scores[idx].buyScore  = fvgBuy;
      scores[idx].sellScore = fvgSell;
      if((m5Bull && fvgBuy >= 1.0) || (m5Bear && fvgSell >= 1.0))
         scores[idx].weight = InpFVGWeight * 3.0;

      // Score FVG Pullback (Displacement → Pullback → FVG = setup premium)
      int idx2 = ArraySize(scores);
      ArrayResize(scores, idx2 + 1);
      scores[idx2].name      = "FVG_PULLBACK";
      scores[idx2].weight    = 20.0;  // Peso alto — é o setup dos 8 slides
      scores[idx2].buyScore  = 0.0;
      scores[idx2].sellScore = 0.0;
      {
         double fpBuy, fpSell;
         GetFVGPullbackScore(fpBuy, fpSell);
         scores[idx2].buyScore  = fpBuy;
         scores[idx2].sellScore = fpSell;
      }
   }

   // FIX T6: Adicionar Pullback Entry como score
   {
      int idx = ArraySize(scores);
      ArrayResize(scores, idx + 1);
      scores[idx].name   = "PULLBACK_ENTRY";
      scores[idx].weight = 15.0; // peso alto — entrada de alta qualidade
      double pbBuy, pbSell;
      GetPullbackEntryScore(pbBuy, pbSell);
      scores[idx].buyScore  = pbBuy;
      scores[idx].sellScore = pbSell;
   }

   // ========== 3. DADOS NECESSÁRIOS ==========
   double currentClose    = iClose(_Symbol, PERIOD_CURRENT, 0);
   double currentOpen     = iOpen(_Symbol,  PERIOD_CURRENT, 0);
   double currentRSI      = (rsiValid  && ArraySize(bufferRSI)      > 1) ? bufferRSI[0]      : 50.0;
   double currentMACD     = (macdValid && ArraySize(bufferMACD)     > 0) ? bufferMACD[0]     : 0.0;
   double currentMACDHist = (macdValid && ArraySize(bufferMACDHist) > 1) ? bufferMACDHist[0] : 0.0;
   long   currentVolume   = iVolume(_Symbol, PERIOD_CURRENT, 0);
   long   previousVolume  = iVolume(_Symbol, PERIOD_CURRENT, 1);

   // ========== 4. DETECÇÃO DE MOMENTUM FORTE ==========
   bool strongBullishMomentum = false;
   bool strongBearishMomentum = false;
   bool volumeExpanding = (previousVolume > 0 && currentVolume > previousVolume);

   if(ma9Valid && ma21Valid && ma50Valid &&
      ArraySize(bufferMA9) > 0 && ArraySize(bufferMA21) > 0 && ArraySize(bufferMA50) > 0) {
      if(bufferMA9[0] > bufferMA21[0] && bufferMA21[0] > bufferMA50[0]) {
         if(currentRSI > 55 && currentRSI < 70 &&
            ArraySize(bufferRSI) > 1 && currentRSI > bufferRSI[1]) {
            if(currentMACD > 0 &&
               ArraySize(bufferMACDHist) > 1 && currentMACDHist > bufferMACDHist[1]) {
               if(currentClose > currentOpen && currentClose > bufferMA9[0])
                  strongBullishMomentum = true;
            }
         }
      }
      if(bufferMA9[0] < bufferMA21[0] && bufferMA21[0] < bufferMA50[0]) {
         if(currentRSI < 45 && currentRSI > 28 &&  // FIX T1: era > 30, agora > 28
            ArraySize(bufferRSI) > 1 && currentRSI < bufferRSI[1]) {
            if(currentMACD < 0 &&
               ArraySize(bufferMACDHist) > 1 && currentMACDHist < bufferMACDHist[1]) {
               if(currentClose < currentOpen && currentClose < bufferMA9[0])
                  strongBearishMomentum = true;
            }
         }
      }
   }

   // ========== 5. MOMENTUM COMO INDICADOR ==========
   double momentumWeight = 10.0;
   if(assetConfig.category == CAT_METALS)       momentumWeight = 14.0; // FIX: aumentado para ouro
   else if(assetConfig.category == CAT_CRYPTO)  momentumWeight = 15.0;
   else if(assetConfig.category == CAT_INDICES) momentumWeight = 11.0;
   if(volumeExpanding) momentumWeight *= 1.2;

   IndicatorScore momentumScore;
   momentumScore.name      = "MOMENTUM";
   momentumScore.weight    = momentumWeight;
   momentumScore.buyScore  = 0.0;
   momentumScore.sellScore = 0.0;
   if(strongBullishMomentum) {
      momentumScore.buyScore = volumeExpanding ? 1.0 : 0.75;
      signal.reason += volumeExpanding ? "MOMENTUM_ALTA_VOL_CONFIRM;" : "MOMENTUM_ALTA;";
   } else if(strongBearishMomentum) {
      momentumScore.sellScore = volumeExpanding ? 1.0 : 0.75;
      signal.reason += volumeExpanding ? "MOMENTUM_BAIXA_VOL_CONFIRM;" : "MOMENTUM_BAIXA;";
   } else {
      signal.reason += "MOMENTUM_NEUTRO;";
   }
   { int mIdx = ArraySize(scores); ArrayResize(scores, mIdx+1); scores[mIdx] = momentumScore; }

   // ========== 6. PONDERAÇÃO DOS SCORES ==========
   double totalBuyScore  = 0.0;
   double totalSellScore = 0.0;
   double totalWeight    = 0.0;
   string reasons        = "";
   int buySignalsCount   = 0;
   int sellSignalsCount  = 0;
   int strongBuySignals  = 0;
   int strongSellSignals = 0;
   double leadingMultiplier = 1.0;
   double laggingMultiplier = 1.0;

   if(adxValid && ArraySize(bufferADX) > 1) {
      double adx0 = bufferADX[0], adx1 = bufferADX[1];
      if(adx1 < 20 && adx0 >= 20 && adx0 < 35) {
         leadingMultiplier = 1.5; laggingMultiplier = 0.6;
         reasons += "INICIO_TENDENCIA;";
      } else if(adx0 >= 35) {
         leadingMultiplier = 1.2; laggingMultiplier = 0.9;
      }
   }

   int activeIndicators = 0;
   for(int i = 0; i < ArraySize(scores); i++) {
      double weight = scores[i].weight;
      ENUM_INDICATOR_TYPE type = GetIndicatorType(scores[i].name);
      if(type == TYPE_LEADING)  weight *= leadingMultiplier;
      if(type == TYPE_LAGGING)  weight *= laggingMultiplier;
      weight = AdjustWeightByRegime(weight, scores[i].name);
      if(IsIndicatorRequiringConfirmation(scores[i].name))
         if(!CheckTimeConfirmation(scores[i].name))
            weight *= 0.5;

      double maxSignal = MathMax(scores[i].buyScore, scores[i].sellScore);
      if(maxSignal > 0.1) {
         totalBuyScore  += scores[i].buyScore  * weight;
         totalSellScore += scores[i].sellScore * weight;
         totalWeight    += weight;
         activeIndicators++;
         if(debugEhPermitido)
            Print("IND: ", scores[i].name,
                  " B=", DoubleToString(scores[i].buyScore,2),
                  " S=", DoubleToString(scores[i].sellScore,2),
                  " W=", DoubleToString(weight,2));
         if(scores[i].buyScore > InpStrongSignalThreshold) {
            buySignalsCount++;
            if(scores[i].buyScore > InpVeryStrongThreshold) strongBuySignals++;
            reasons += scores[i].name + "_BUY[" + DoubleToString(scores[i].buyScore,2) + "];";
         } else if(scores[i].sellScore > InpStrongSignalThreshold) {
            sellSignalsCount++;
            if(scores[i].sellScore > InpVeryStrongThreshold) strongSellSignals++;
            reasons += scores[i].name + "_SELL[" + DoubleToString(scores[i].sellScore,2) + "];";
         }
      } else {
         // FIX LOG: indicadores com score 0/0 também logados para diagnóstico
         // Essencial para identificar quais indicadores não estão funcionando
         if(debugEhPermitido)
            Print("IND_ZERO: ", scores[i].name,
                  " B=0.00 S=0.00 W=", DoubleToString(weight,2),
                  " (inativo ou sem sinal)");
      }
   }

   // ========== 7. PADRÕES DE CANDLE ==========
   double patternWeight = InpWeightCandlePattern;
   double patternBuy = 0.0, patternSell = 0.0;
   if(signal.pattern != PATTERN_NONE) {
      double pr = GetPatternReliability(signal.pattern);
      patternWeight *= pr;
      if(IsBullishPattern(signal.pattern)) {
         patternBuy = 1.0 * pr;
         reasons += "PATTERN_" + GetPatternName(signal.pattern) + "_BULL[" + DoubleToString(pr,2) + "];";
      } else if(IsBearishPattern(signal.pattern)) {
         patternSell = 1.0 * pr;
         reasons += "PATTERN_" + GetPatternName(signal.pattern) + "_BEAR[" + DoubleToString(pr,2) + "];";
      }
   }
   if(patternBuy > 0.1 || patternSell > 0.1) {
      totalBuyScore  += patternBuy  * patternWeight;
      totalSellScore += patternSell * patternWeight;
      totalWeight    += patternWeight;
      activeIndicators++;
   }

   if(totalWeight == 0.0) {
      signal.reason = "PESO_TOTAL_ZERO";
      if(isManageCall) cachedManageSignal = signal; return signal;
   }

   double buyPct  = totalBuyScore  / totalWeight * 100.0;
   double sellPct = totalSellScore / totalWeight * 100.0;

   // ========== 8. CONSISTÊNCIA ==========
   int totalStrongSignals = strongBuySignals + strongSellSignals;
   if(totalStrongSignals >= 3) {
      if(strongSellSignals > 0 && strongBuySignals >= 2*strongSellSignals && sellSignalsCount > buySignalsCount) {
         signal.reason = "DIVERGENCIA_FORTE_BUY_DOMINANTE";
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
      if(strongBuySignals > 0 && strongSellSignals >= 2*strongBuySignals && buySignalsCount > sellSignalsCount) {
         signal.reason = "DIVERGENCIA_FORTE_SELL_DOMINANTE";
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
   }

   if(activeIndicators == 0) activeIndicators = 1;
   double agreementRatio = (double)MathMax(buySignalsCount, sellSignalsCount) /
                           (double)activeIndicators;

   // FIX T5: Em tendência forte (ADX>35), reduzir threshold de concordância
   double minAgreement = InpAgreementRatio;
   if(adxValid && ArraySize(bufferADX)>0 && bufferADX[0] >= 35.0)
      minAgreement = InpAgreementRatio * 0.75; // 25% mais permissivo em tendência forte

   if(agreementRatio < minAgreement) {
      signal.reason = "BAIXA_CONCORDANCIA_" + DoubleToString(agreementRatio*100,1) +
                      "% (ativos: " + IntegerToString(activeIndicators) + ")";
      if(isManageCall) cachedManageSignal = signal; return signal;
   }

   // ========== 9. DIVERGÊNCIAS ==========
   bool bullishDivergence = CheckBullishDivergence();
   bool bearishDivergence = CheckBearishDivergence();
   if(bullishDivergence && !IsBullishDivergenceStillValid()) bullishDivergence = false;
   if(bearishDivergence && !IsBearishDivergenceStillValid()) bearishDivergence = false;

   if(bullishDivergence) { buyPct  *= 1.5; reasons += "BULLISH_DIVERGENCE;"; }
   if(bearishDivergence) { sellPct *= 1.5; reasons += "BEARISH_DIVERGENCE;"; }

   double momentumScoreValue = CalculateMomentumScore();
   if(momentumScoreValue > 0.7 && buyPct > sellPct)      buyPct  *= 1.15;
   else if(momentumScoreValue < 0.3 && sellPct > buyPct) sellPct *= 1.15;

   double volumeConfirmation = GetVolumeConfirmation();
   if(volumeConfirmation > 0.7) {
      if(buyPct > sellPct)      buyPct  *= 1.1;
      else if(sellPct > buyPct) sellPct *= 1.1;
      reasons += "VOLUME_CONFIRMADO;";
   }

   double regimeMultiplier = GetRegimeMultiplier(currentRegime);
   buyPct  = MathMin(buyPct  * regimeMultiplier, 100.0);
   sellPct = MathMin(sellPct * regimeMultiplier, 100.0);

   // ========== FIX #1: CACHE BBriding ==========
   int g_bbRidingCache = DetectBBRiding();
   bool bbRidingIsBull = (g_bbRidingCache ==  1 && buyPct  > sellPct);
   bool bbRidingIsBear = (g_bbRidingCache == -1 && sellPct > buyPct);

   // ========== DISPLACEMENT PENALTY: penaliza sinal CONTRA displacement ==========
   // Se há displacement (início de movimento), sinal contrário perde força
   {
      double dispSzLocal = 0.0;
      int dispDirLocal = DetectDisplacement(dispSzLocal);
      if(dispDirLocal != 0 && dispSzLocal >= 1.0) {
         double penaltyFactor = MathMin(dispSzLocal * 0.20, 0.75); // max 75% redução
         if(dispDirLocal ==  1 && sellPct > buyPct) {
            sellPct *= (1.0 - penaltyFactor);
            signal.reason += StringFormat("DISP_BULL_PENALIZA_SELL(%.0f%%);", penaltyFactor*100);
         }
         if(dispDirLocal == -1 && buyPct > sellPct) {
            buyPct  *= (1.0 - penaltyFactor);
            signal.reason += StringFormat("DISP_BEAR_PENALIZA_BUY(%.0f%%);", penaltyFactor*100);
         }
         // Boost moderado quando alinhado com displacement
         if(dispDirLocal ==  1 && buyPct  > sellPct) { buyPct  *= 1.15; buyPct  = MathMin(buyPct, 100.0); }
         if(dispDirLocal == -1 && sellPct > buyPct)  { sellPct *= 1.15; sellPct = MathMin(sellPct,100.0); }
      }
   }

   // ========== 10. FILTRO DE EXAUSTÃO — FIX T1 ==========
   // CRÍTICO: Verificar se é trend continuation ANTES de aplicar filtros de exaustão
   bool continuationBuy  = IsTrendContinuation(SIGNAL_BUY);
   bool continuationSell = IsTrendContinuation(SIGNAL_SELL);
   bool bmActive = (InpUseBreakoutMomentum && g_bm.active);
   
   // ========== 10.1 a 10.5 — MOVIDOS PARA A SEÇÃO 12B ==========
   // [R02] Os cinco filtros (Swing Engine, Volume Profile, Internet Agent,
   // Free Data Agent, Institutional Identification) estavam AQUI, mas neste
   // ponto da função signal.signal ainda é SIGNAL_NONE e signal.confidence
   // ainda é 0.0 — a direção só é decidida na seção 12. Nenhum dos cinco
   // blocos jamais executava, e mesmo que executasse a seção 12 sobrescrevia
   // confidence e reason logo em seguida.
   // Foram reimplementados na seção 12B, depois da decisão.

   if(bbValid && rsiValid && ArraySize(bufferBBUpper)>0 && ArraySize(bufferBBLower)>0) {
      double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      double atr    = (atrValid && ArraySize(bufferATR)>0) ? bufferATR[0] : point*10;
      double margin = MathMax(point*10, atr*0.5);

      if(currentRegime == REGIME_RANGING) {
         if(bid <= bufferBBLower[0]+margin && currentRSI < 35) {
            sellPct *= 0.3; signal.reason += "EXAUSTAO_VENDA_RANGING;";
         }
         if(bid >= bufferBBUpper[0]-margin && currentRSI > 65) {
            buyPct  *= 0.3; signal.reason += "EXAUSTAO_COMPRA_RANGING;";
         }
      } else {
         // ── SELL exhaustion (perto de BB Lower) ─────────────────────
         bool strictlyBelowBB = (bid < bufferBBLower[0]);

         // FIX T1: Só bloqueia SELL se NÃO for trend continuation e NÃO for BM ativo
         if(strictlyBelowBB && currentRSI < 42 && !bearishDivergence && !bmActive) {
            if(!continuationSell) {
               sellPct *= 0.0;
               signal.reason += "EXAUSTAO_VENDA_ABAIXO_BB_LOWER_RSI(" +
                                DoubleToString(currentRSI,1) + ");";
            } else {
               // É continuação: penalidade leve apenas
               sellPct *= 0.7;
               signal.reason += "EXAUSTAO_SELL_ATENUADA_CONTINUACAO(RSI:" +
                                DoubleToString(currentRSI,1) + ");";
            }
         } else if(bid <= bufferBBLower[0]+margin && currentRSI < 20 && !bearishDivergence && !continuationSell && !bmActive) {
            sellPct *= 0.0;
            signal.reason += "EXAUSTAO_VENDA_EXTREMA_BLOQUEIO(RSI:" + DoubleToString(currentRSI,1) + ");";
         } else if(bid <= bufferBBLower[0]+margin && currentRSI < 28 && !continuationSell && !bmActive) {
            sellPct *= 0.2;
            signal.reason += "EXAUSTAO_VENDA_EXTREMA(RSI:" + DoubleToString(currentRSI,1) + ");";
         }

         // ── BUY exhaustion (perto de BB Upper) ──────────────────────
         bool strictlyAboveBB = (bid > bufferBBUpper[0]);
         if(strictlyAboveBB && currentRSI > 58 && !bullishDivergence && !continuationBuy && !bmActive) {
            buyPct *= 0.0;
            signal.reason += "EXAUSTAO_COMPRA_ACIMA_BB_UPPER_RSI(" + DoubleToString(currentRSI,1) + ");";
         }
         else if(bid >= bufferBBUpper[0]-margin && currentRSI > 75 && !bullishDivergence && !continuationBuy && !bmActive) {
            buyPct *= 0.0;
            signal.reason += "EXAUSTAO_COMPRA_EXTREMA_BLOQUEIO(RSI:" + DoubleToString(currentRSI,1) + ");";
         } else if(bid >= bufferBBUpper[0]-margin && currentRSI > 68 && !continuationBuy && !bmActive) {
            buyPct *= 0.2;
            signal.reason += "EXAUSTAO_COMPRA_EXTREMA(RSI:" + DoubleToString(currentRSI,1) + ");";
         }
      }

      if(atr > 0) {
         double hh=iHigh(_Symbol,PERIOD_CURRENT,0), ll=iLow(_Symbol,PERIOD_CURRENT,0);
         for(int k=1;k<30;k++){
            double h=iHigh(_Symbol,PERIOD_CURRENT,k), l=iLow(_Symbol,PERIOD_CURRENT,k);
            if(h>hh) hh=h; if(l<ll) ll=l;
         }
         double amp = (hh-ll)/atr;
         double c0=iClose(_Symbol,PERIOD_CURRENT,0), c29=iClose(_Symbol,PERIOD_CURRENT,29);
         bool dropMov = (c29>c0), riseMov = (c29<c0);
         double bid_check = SymbolInfoDouble(_Symbol, SYMBOL_BID);

         if(amp > 5.0) {
            double fr = (amp>=12.0)?0.15:(amp>=8.0)?0.3:0.5;
            bool strongTrend = adxValid && ArraySize(bufferADX)>0 &&
                               bufferADX[0] >= (double)InpADXMinStrength &&
                               (currentRegime == REGIME_TRENDING_UP ||
                                currentRegime == REGIME_TRENDING_DOWN);
            bool veryStrongTrend = adxValid && ArraySize(bufferADX)>0 &&
                                   bufferADX[0] >= (double)InpADXMinStrength * 2.0 && strongTrend;

            if(dropMov) {
               bool isSellingDirection = (currentRegime == REGIME_TRENDING_DOWN);
               bool macdBearish = (macdValid && ArraySize(bufferMACD)>0 && ArraySize(bufferMACDSignal)>0 &&
                                   bufferMACD[0] < bufferMACDSignal[0]);
               double rsiThresholdForBlock = (bid_check < bufferBBLower[0]) ? 45.0 : 38.0;

               if(amp>=6.0 && (currentRSI<rsiThresholdForBlock || macdBearish) && !bearishDivergence) {
                  // FIX T1: Trend continuation ignora filtro de amplitude
                  if(continuationSell) {
                     signal.reason += "EXAUSTAO_IGNORADA_CONTINUACAO_SELL(amp:" +
                                      DoubleToString(amp,1) + "xATR);";
                  } else if(bbRidingIsBear) {
                     sellPct *= 0.8; signal.reason += "EXAUSTAO_IGNORADA_RIDING_BEAR;";
                  } else if(veryStrongTrend && isSellingDirection && bid_check >= bufferBBLower[0]) {
                     sellPct *= 0.6;
                     signal.reason += "EXAUSTAO_QUEDA_REDUZIDA_TREND_FORTE(" +
                                      DoubleToString(amp,1) + "xATR);";
                  } else if(strongTrend && isSellingDirection && bid_check >= bufferBBLower[0]) {
                     sellPct *= 0.35;
                     signal.reason += "EXAUSTAO_QUEDA_MODERADA_TREND(" + DoubleToString(amp,1) + "xATR);";
                  } else {
                     sellPct *= 0.0;
                     signal.reason += "EXAUSTAO_QUEDA_BLOQUEIO_" + DoubleToString(amp,1) + "xATR;";
                  }
               } else {
                  if(continuationSell) {
                     signal.reason += "EXAUSTAO_IGNORADA_CONTINUACAO_OK(amp:" + DoubleToString(amp,1) + "xATR);";
                  } else if(bbRidingIsBear) {
                     signal.reason += "EXAUSTAO_IGNORADA_RIDING_BEAR_OK;";
                  } else if(veryStrongTrend && isSellingDirection) {
                     signal.reason += "EXAUSTAO_QUEDA_IGNORADA_TREND_FORTE(" + DoubleToString(amp,1) + "xATR);";
                  } else if(strongTrend && isSellingDirection) {
                     sellPct *= MathMax(fr * 1.5, 0.5);
                     signal.reason += "EXAUSTAO_QUEDA_REDUZIDA_" + DoubleToString(amp,1) + "xATR;";
                  } else {
                     sellPct *= fr;
                     signal.reason += "EXAUSTAO_QUEDA_" + DoubleToString(amp,1) + "xATR;";
                  }
               }
            }

            if(riseMov) {
               bool isBuyingDirection = (currentRegime == REGIME_TRENDING_UP);
               bool macdBullish = (macdValid && ArraySize(bufferMACD)>0 && ArraySize(bufferMACDSignal)>0 &&
                                   bufferMACD[0] > bufferMACDSignal[0]);
               double rsiThresholdForBlockBuy = (bid_check > bufferBBUpper[0]) ? 55.0 : 62.0;

               if(amp>=6.0 && (currentRSI>rsiThresholdForBlockBuy || !macdBullish) && !bullishDivergence) {
                  if(continuationBuy) {
                     signal.reason += "EXAUSTAO_IGNORADA_CONTINUACAO_BUY(amp:" + DoubleToString(amp,1) + "xATR);";
                  } else if(bbRidingIsBull) {
                     buyPct *= 0.8; signal.reason += "EXAUSTAO_IGNORADA_RIDING_BULL;";
                  } else if(veryStrongTrend && isBuyingDirection && bid_check <= bufferBBUpper[0]) {
                     buyPct *= 0.6;
                     signal.reason += "EXAUSTAO_ALTA_REDUZIDA_TREND_FORTE(" + DoubleToString(amp,1) + "xATR);";
                  } else if(strongTrend && isBuyingDirection && bid_check <= bufferBBUpper[0]) {
                     buyPct *= 0.35;
                     signal.reason += "EXAUSTAO_ALTA_MODERADA_TREND(" + DoubleToString(amp,1) + "xATR);";
                  } else {
                     buyPct *= 0.0;
                     signal.reason += "EXAUSTAO_ALTA_BLOQUEIO_" + DoubleToString(amp,1) + "xATR;";
                  }
               } else {
                  if(continuationBuy) {
                     signal.reason += "EXAUSTAO_IGNORADA_CONTINUACAO_BUY_OK;";
                  } else if(bbRidingIsBull) {
                     signal.reason += "EXAUSTAO_IGNORADA_RIDING_BULL_OK;";
                  } else if(veryStrongTrend && isBuyingDirection) {
                     signal.reason += "EXAUSTAO_ALTA_IGNORADA_TREND_FORTE(" + DoubleToString(amp,1) + "xATR);";
                  } else if(strongTrend && isBuyingDirection) {
                     buyPct *= MathMax(fr * 1.5, 0.5);
                     signal.reason += "EXAUSTAO_ALTA_REDUZIDA_" + DoubleToString(amp,1) + "xATR;";
                  } else {
                     buyPct *= fr;
                     signal.reason += "EXAUSTAO_ALTA_" + DoubleToString(amp,1) + "xATR;";
                  }
               }
            }
         }

         {
            double c0c=iClose(_Symbol,PERIOD_CURRENT,0), c1c=iClose(_Symbol,PERIOD_CURRENT,1);
            double c2c=iClose(_Symbol,PERIOD_CURRENT,2), c3c=iClose(_Symbol,PERIOD_CURRENT,3);
            double av=(atrValid&&ArraySize(bufferATR)>0)?bufferATR[0]:SymbolInfoDouble(_Symbol,SYMBOL_POINT)*10;
            double mb3=MathAbs(c0c-c3c);
            if(av>0 && mb3>av*0.3) {
               if(c0c>c1c&&c1c>c2c&&c2c>c3c&&sellPct>buyPct&&!continuationSell){ sellPct*=0.4; signal.reason+="BOUNCE_ALTA_3V;"; }
               if(c0c<c1c&&c1c<c2c&&c2c<c3c&&buyPct>sellPct&&!continuationBuy){  buyPct*=0.4;  signal.reason+="BOUNCE_BAIXA_3V;"; }
            }
            double c10c=iClose(_Symbol,PERIOD_CURRENT,10), mb10=c0c-c10c;
            if(av>0 && mb10>av*1.5 && sellPct>buyPct&&!continuationSell){ sellPct*=0.2; signal.reason+="BOUNCE_ALTA_10V;"; }
            if(av>0 && mb10<-av*1.5 && buyPct>sellPct&&!continuationBuy){ buyPct*=0.2;  signal.reason+="BOUNCE_BAIXA_10V;"; }
         }
      }
   }

   // ========== 11. BLOQUEIO EXTREMOS RSI + BB — FIX T2 ==========
   if(bbValid && rsiValid &&
      ArraySize(bufferBBUpper)>0 && ArraySize(bufferBBLower)>0) {
      double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      double atr   = (atrValid&&ArraySize(bufferATR)>0)?bufferATR[0]:point*10;
      double marg  = MathMax(point*10, atr*0.5);
      bool   adxVS = adxValid&&ArraySize(bufferADX)>0&&
                     bufferADX[0]>=(double)InpADXMinStrength*2.0;

      double diRatioSell_val = 1.0;
      double diRatioBuy_val  = 1.0;
      if(adxValid && ArraySize(bufferADXPlus)>0 && ArraySize(bufferADXMinus)>0) {
          diRatioSell_val = bufferADXMinus[0] / MathMax(bufferADXPlus[0],  0.01);
          diRatioBuy_val  = bufferADXPlus[0]  / MathMax(bufferADXMinus[0], 0.01);
      }

      // FIX ADX-GATE: DI dominance override requer tendência mínima
      // ADX=21 com DI ratio 2.17x não deve ignorar RSI 30 em suporte duplo (caso 10 Apr 18:35)
      bool adxMinimumForDI = adxValid && ArraySize(bufferADX)>0 &&
                             bufferADX[0] >= (double)InpADXMinStrength * 0.80;
      // FIX 4: threshold 1.8x→2.2x para override de RSI+BB extremo
      // 1.8x era fácil de atingir (ex: -DI=19/+DI=10.5=1.8x) → bypasses inadequados
      bool diStrongSell = (diRatioSell_val >= 2.2) && adxMinimumForDI;
      bool diStrongBuy  = (diRatioBuy_val  >= 2.2) && adxMinimumForDI;

      bool strictlyBelowBBL = (bid < bufferBBLower[0]);
      bool nearBBLowerZone  = (bid <= bufferBBLower[0] + marg);

      // FIX T2: Bloquear SELL abaixo de BB Lower SOMENTE se não for continuação
      if(strictlyBelowBBL && currentRSI < 42 && !bearishDivergence && !continuationSell) {
         signal.signal = SIGNAL_NONE;
         signal.reason = "BLOQUEIO_SELL_ABAIXO_BB_LOWER_RSI(" +
                         DoubleToString(currentRSI,1) + ");";
         if(debugEhPermitido)
            Print("SEC11 BLOQUEIO: SELL abaixo BB Lower + RSI=",
                  DoubleToString(currentRSI,1), " (sem continuação confirmada)");
         if(isManageCall) cachedManageSignal = signal; return signal;
      }

      // ── HARD STOP: RSI extremo + abaixo BBL — incontornável mesmo com continuação ───
      // Caso 15 Apr 03:15: DI-=34.32 / +DI=10.54 ativou continuationSell, mas RSI=34
      // com price abaixo BBL = move JÁ ACONTECEU, bounce imediato. Late entry (Slide 2).
      // Threshold: RSI < 35 (extremo real) — diferente dos 42 gerais
      if(strictlyBelowBBL && currentRSI < 35 && !bearishDivergence) {
         signal.signal = SIGNAL_NONE;
         signal.reason = StringFormat(
            "HARD_STOP_SELL_BBL+RSI_EXTREMO(RSI:%.1f|contSell:%s);",
            currentRSI, continuationSell ? "S" : "N");
         if(debugEhPermitido)
            Print("HARD_STOP: SELL bloqueado | Price abaixo BBL + RSI=",
                  DoubleToString(currentRSI,1), " < 35 | Late entry — move JÁ feito");
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
      // Continuação com RSI 35-42 abaixo BBL: penalidade moderada (não bloqueio total)
      if(strictlyBelowBBL && currentRSI < 42 && !bearishDivergence && continuationSell) {
         sellPct *= 0.70; // penalidade moderada (era 0.85 — insuficiente)
         signal.reason += "CONTINUACAO_SELL_ABAIXO_BB_PENALIZADO(RSI:" +
                         DoubleToString(currentRSI,1) + ");";
      }

      // ── MA200 Confluence Veto ──────────────────────────────────────────
      // Quando preço está próximo de BB Lower E MA200 simultaneamente,
      // é suporte duplo institucional — SELL bloqueado independente do DI.
      // Caso do gráfico: price=4764.25, BBL=4763.707, MA200=4763.416 → ambos <1pt abaixo!
      if(nearBBLowerZone && ma200Valid && ArraySize(bufferMA200)>0) {
         double bid_ma = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double ma200  = bufferMA200[0];
         double atr_ma = (atrValid&&ArraySize(bufferATR)>0) ? bufferATR[0] : 1.0;
         bool nearMA200 = (MathAbs(bid_ma - ma200) <= atr_ma * 0.5);
         if(nearMA200 && currentRSI < 40 && !bearishDivergence && !continuationSell) {
            signal.signal = SIGNAL_NONE;
            signal.reason = "BLOQUEIO_SELL_BBL+MA200_CONFLUENCIA(RSI:" +
                            DoubleToString(currentRSI,1) +
                            "|DistMA200:" + DoubleToString(MathAbs(bid_ma-ma200)/atr_ma,2) + "xATR);";
            if(debugEhPermitido)
               Print("VETO MA200+BBL: SELL bloqueado | RSI=", DoubleToString(currentRSI,1),
                     " | dist_MA200=", DoubleToString(MathAbs(bid_ma-ma200)/atr_ma*100,1), "% ATR");
            if(isManageCall) cachedManageSignal = signal; return signal;
         }
      }

      // Bloco secundário: oversold — restaurado RSI<32 (era <25 no V4, <30 no original)
      // RSI=30.09 passava por RSI<25 — agora bloqueado corretamente
      if(nearBBLowerZone && currentRSI < 32 && !bearishDivergence && !continuationSell) {
         if(!(adxVS && currentRSI>=28) && !bbRidingIsBear) {
            signal.signal=SIGNAL_NONE;
            signal.reason="BLOQUEIO_VENDA_OVERSOLD_EXTREMO(RSI:"+DoubleToString(currentRSI,1)+");";
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
         sellPct *= 0.5;
         signal.reason += "OVERSOLD_PENALIDADE;";
      }

      // BUY overbought
      bool strictlyAboveBBU = (bid > bufferBBUpper[0]);
      bool nearBBUpperZone  = (bid >= bufferBBUpper[0] - marg);

      // ── HARD STOP BUY: RSI extremo — versão estendida ──────────────────────────
      // FIX: Trade 20/Apr 15:20 — RSI=74.85, price=4815 vs BBU=4819 (não cruzou)
      // Price dentro de 0.5×ATR da BBU com RSI>72 = BLOQUEIO mesmo sem cruzar
      bool nearBBUpperNow = (bid >= bufferBBUpper[0] - atr * 0.5);

      // Caso 1: Acima da BBU com RSI>65 → HARD STOP incondicional
      if(strictlyAboveBBU && currentRSI > 65 && !bullishDivergence) {
         signal.signal = SIGNAL_NONE;
         signal.reason = StringFormat(
            "HARD_STOP_BUY_BBU+RSI_EXTREMO(RSI:%.1f);", currentRSI);
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
      // Caso 2 (NOVO): Perto da BBU (0.5×ATR) com RSI>72 → HARD STOP mesmo sem cruzar
      // Isso captura: price=4815, BBU=4819, ATR=5.5 → diferença=4pts < 2.75pts? Não.
      // Threshold: 1.0×ATR de distância → captura price até 5.5pts abaixo da BBU
      if(nearBBUpperNow && currentRSI > 72 && !bullishDivergence) {
         signal.signal = SIGNAL_NONE;
         signal.reason = StringFormat(
            "HARD_STOP_BUY_NEAR_BBU+RSI_ALTO(RSI:%.1f|dist:%.1fpts);",
            currentRSI, (bufferBBUpper[0]-bid)/point);
         if(debugEhPermitido)
            Print("HARD_STOP: BUY bloqueado | Near BBU + RSI=",
                  DoubleToString(currentRSI,1), " > 72 | Overbought extremo");
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
      // Caso 3: Acima ou perto da BBU com RSI 58-65 + sem continuação
      if((strictlyAboveBBU || nearBBUpperNow) && currentRSI > 58 && currentRSI <= 65 &&
         !bullishDivergence && !continuationBuy) {
         signal.signal = SIGNAL_NONE;
         signal.reason = "BLOQUEIO_BUY_BBU+RSI(" + DoubleToString(currentRSI,1) + ");";
         if(isManageCall) cachedManageSignal = signal; return signal;
      }

      // ── MA200 Confluence Veto (BUY) — SIMÉTRICO ao bloco SELL ───────────
      // Bloqueia BUY na zona BBU + MA200 (resistência dupla),
      // independente se price está acima ou abaixo da MA200.
      // Caso 1: price < MA200 perto de BBU → MA200 resistência clássica
      // Caso 2: price > MA200 perto de BBU → MA200 recém-rompida pode agir como resist
      // Em AMBOS: overbought + double-resistance zone = não comprar
      if(nearBBUpperZone && ma200Valid && ArraySize(bufferMA200)>0) {
         double bid_ma2 = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double ma200_2 = bufferMA200[0];
         double atr_ma2 = (atrValid&&ArraySize(bufferATR)>0) ? bufferATR[0] : 1.0;
         bool nearMA200up = (MathAbs(bid_ma2 - ma200_2) <= atr_ma2 * 0.5);
         // Simétrico ao SELL: nearBBU + nearMA200 + overbought + sem continuação
         if(nearMA200up && currentRSI > 60 && !bullishDivergence && !continuationBuy) {
            signal.signal = SIGNAL_NONE;
            signal.reason = "BLOQUEIO_BUY_BBU+MA200_CONFLUENCIA(RSI:" +
                            DoubleToString(currentRSI,1) +
                            "|DistMA200:" + DoubleToString(MathAbs(bid_ma2-ma200_2)/atr_ma2,2) + "xATR);";
            if(debugEhPermitido)
               Print("VETO MA200+BBU: BUY bloqueado | RSI=", DoubleToString(currentRSI,1),
                     " | dist_MA200=", DoubleToString(MathAbs(bid_ma2-ma200_2)/atr_ma2*100,1), "% ATR",
                     " | bid=", DoubleToString(bid_ma2,_Digits),
                     " MA200=", DoubleToString(ma200_2,_Digits));
            if(isManageCall) cachedManageSignal = signal; return signal;
         }
      }

      if(nearBBUpperZone && currentRSI > 68 && !bullishDivergence && !bbRidingIsBull && !continuationBuy) {
         if(!(adxVS && currentRSI<=75)) {
            signal.signal=SIGNAL_NONE;
            signal.reason="BLOQUEIO_COMPRA_OVERBOUGHT_EXTREMO(RSI:"+DoubleToString(currentRSI,1)+");";
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
         buyPct *= 0.5;
         signal.reason += "OVERBOUGHT_PENALIDADE;";
      }
   }

   // ========== 12. GAP THRESHOLD ==========
   double gapThreshold = 8.0;
   bool sellDom = (buyPct>0  && sellPct/buyPct>=1.4) || (buyPct==0  && sellPct>0);
   bool buyDom  = (sellPct>0 && buyPct/sellPct>=1.4) || (sellPct==0 && buyPct>0);
   if(sellDom || buyDom) gapThreshold = 5.0;

   bool strongTrend = (currentRegime==REGIME_TRENDING_UP || currentRegime==REGIME_TRENDING_DOWN) &&
                       adxValid && ArraySize(bufferADX)>0 &&
                       bufferADX[0]>=(double)InpADXMinStrength;
   // FIX T5: Trend continuation reduz gap threshold ainda mais
   if(strongTrend && (sellDom||buyDom)) gapThreshold = 3.0;
   if((continuationBuy && buyDom) || (continuationSell && sellDom)) {
      gapThreshold = 2.5; // threshold mínimo para continuações confirmadas
      signal.reason += "GAP_REDUZIDO_CONTINUACAO;";
   }

   if(debugEhPermitido) {
      static datetime lastDecisaoLog = 0;
      datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
      if(cc != lastDecisaoLog) {
         lastDecisaoLog = cc;
         Print("DECISAO: BUY%=", DoubleToString(buyPct,1),
               " SELL%=", DoubleToString(sellPct,1),
               " Gap=", DoubleToString(MathAbs(buyPct-sellPct),1),
               " Thr=", DoubleToString(gapThreshold,1),
               " ContBuy=", continuationBuy  ? "S" : "N",
               " ContSell=", continuationSell ? "S" : "N",
               " ADX=", adxValid&&ArraySize(bufferADX)>0 ? DoubleToString(bufferADX[0],1) : "N/A");
      }
   }

   // [R16] Confluência recalculada. A fórmula anterior era
   //   MathMax(cr, (int)MathMin(pct*3.0, 95.0))
   // e com pct >= 20 já devolvia 60, o default de InpMinConfluence — ou seja,
   // o gate de confluência praticamente nunca barrava nada (e o
   // effectiveMinConfluence=45 do Breakout Momentum era ainda mais inócuo).
   // Agora a confluência é o que o nome diz: a fração dos indicadores ATIVOS
   // que votaram na direção vencedora, combinada com a margem da vitória.
   //   - votePct   : % de indicadores ativos a favor (0-100)
   //   - marginPct : dominância do vencedor sobre o perdedor (0-100)
   // Peso 70/30 favorecendo a concordância entre indicadores.
   int    winnerVotes = (buyPct > sellPct) ? buySignalsCount : sellSignalsCount;
   double winnerPct   = MathMax(buyPct, sellPct);
   double loserPct    = MathMin(buyPct, sellPct);
   double votePct     = (activeIndicators > 0)
                        ? (double)winnerVotes / (double)activeIndicators * 100.0 : 0.0;
   double marginPct   = (winnerPct > 0.0)
                        ? MathMin((winnerPct - loserPct) / winnerPct * 100.0, 100.0) : 0.0;
   int    confluenceScore = (int)MathRound(MathMax(0.0,
                              MathMin(votePct * 0.70 + marginPct * 0.30, 100.0)));

   if(buyPct > sellPct+gapThreshold) {
      signal.signal         = SIGNAL_BUY;
      signal.confidence     = buyPct/100.0;
      signal.confidenceBase = signal.confidence;   // [R03] referência para o qualityRatio
      signal.confluence     = confluenceScore;
      // [R15] '+=' em vez de '='. A atribuição direta apagava tudo que havia
      // sido acumulado antes (MOMENTUM_*, REGIME_VOLATILE_PERMITIDO,
      // EXAUSTAO_*, DISP_*_PENALIZA_*, OVERSOLD_PENALIDADE...) — justamente o
      // rastro dos filtros que mais mexem no score.
      signal.reason        += "DECISAO_COMPRA|BUY%:"+DoubleToString(buyPct,1)+
                              "|SELL%:"+DoubleToString(sellPct,1)+
                              "|Conf:"+IntegerToString(signal.confluence)+
                              (continuationBuy ? "|CONTINUACAO" : "")+";"+reasons;
   } else if(sellPct > buyPct+gapThreshold) {
      signal.signal         = SIGNAL_SELL;
      signal.confidence     = sellPct/100.0;
      signal.confidenceBase = signal.confidence;   // [R03]
      signal.confluence     = confluenceScore;
      signal.reason        += "DECISAO_VENDA|BUY%:"+DoubleToString(buyPct,1)+
                              "|SELL%:"+DoubleToString(sellPct,1)+
                              "|Conf:"+IntegerToString(signal.confluence)+
                              (continuationSell ? "|CONTINUACAO" : "")+";"+reasons;
   } else {
      signal.signal  = SIGNAL_NONE;
      signal.reason += "EMPATE_TECNICO|BUY%:"+DoubleToString(buyPct,1)+
                       "|SELL%:"+DoubleToString(sellPct,1)+";"+reasons;
      if(isManageCall) cachedManageSignal = signal; return signal;
   }

   // ========== 12B. FILTROS CONTEXTUAIS (ex-seções 10.1 a 10.5) ==========
   // [R02] Reimplementados AQUI, depois de a direção existir. Na v3.2.2
   // moravam antes da decisão e nunca executavam.
   // Consolidados num único bloco: todos comparam o preço atual contra uma
   // referência de timeframe superior e usam a mesma margem.
   //
   // Os multiplicadores foram calibrados junto com InpConfidenceDecayFloor
   // (0.55): a favor 1.15, contra 0.75. Assim UMA referência contrária degrada
   // mas não mata o sinal (0.75), DUAS ainda passam raspando (0.56) e TRÊS o
   // rejeitam (0.42) via gate da seção 18. Os 0.5/1.2 originais, somados ao
   // gate, fariam qualquer discordância isolada vetar a entrada.
   {
      double bidCtx   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double pointCtx = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      double atrCtx   = (atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0)
                        ? bufferATR[0] : pointCtx*10;
      double marginCtx = MathMax(pointCtx*10, atrCtx*0.5);
      bool   isBuy     = (signal.signal == SIGNAL_BUY);

      // --- 12B.1 Swing Engine (tendência H4) ---
      if(swingTrend == "UP" || swingTrend == "DOWN") {
         bool aFavor = (swingTrend == "UP" && isBuy) || (swingTrend == "DOWN" && !isBuy);
         if(aFavor) {
            signal.confidence *= 1.15;
            signal.reason     += "SWING_ENGINE_A_FAVOR_TREND_H4;";
         } else {
            signal.confidence *= 0.75;
            signal.reason     += "SWING_ENGINE_CONTRA_TREND_H4;";
         }
      }

      // --- 12B.2 a 12B.5: referências de preço (POC e agentes externos) ---
      // Mesmo tratamento para as quatro fontes; só muda o rótulo.
      double refPrices[4];
      string refPrefix[4];
      string refSuffix[4];
      bool   refValid[4];

      refPrices[0] = volumePOC;
      refPrefix[0] = "VOLUME_PROFILE_";
      refSuffix[0] = "_POC_H4;";
      refValid[0]  = (volumePOC > 0);

      refPrices[1] = (ArraySize(marketData) > 0) ? marketData[0].price : 0.0;
      refPrefix[1] = "INTERNET_AGENT_";
      refSuffix[1] = "_PRECO_H4;";
      refValid[1]  = (ArraySize(marketData) > 0 && marketData[0].price > 0);

      refPrices[2] = (ArraySize(freeMarketData) > 0) ? freeMarketData[0].price : 0.0;
      refPrefix[2] = "FREE_DATA_AGENT_";
      refSuffix[2] = "_PRECO_H4;";
      refValid[2]  = (ArraySize(freeMarketData) > 0 && freeMarketData[0].price > 0);

      refPrices[3] = (ArraySize(institutionalMarketData) > 0)
                     ? institutionalMarketData[0].price : 0.0;
      refPrefix[3] = "INSTITUTIONAL_IDENTIFICATION_";
      refSuffix[3] = "_PRECO_H4;";
      refValid[3]  = (ArraySize(institutionalMarketData) > 0 &&
                      institutionalMarketData[0].price > 0);

      for(int r = 0; r < 4; r++) {
         if(!refValid[r]) continue;
         bool above = (bidCtx > refPrices[r] + marginCtx);
         bool below = (bidCtx < refPrices[r] - marginCtx);
         if(!above && !below) continue;   // dentro da margem = neutro

         bool aFavor = (isBuy && above) || (!isBuy && below);
         if(aFavor) {
            signal.confidence *= 1.15;
            signal.reason     += refPrefix[r] + "A_FAVOR" + refSuffix[r];
         } else {
            signal.confidence *= 0.75;
            signal.reason     += refPrefix[r] + "CONTRA" + refSuffix[r];
         }
      }
   }

   // ========== FIREWALL DE EXAUSTÃO — versão atualizada ==========
   // Sem continuação: qualquer sinal de exaustão bloqueia
   if(signal.signal == SIGNAL_SELL && IsSellExhausted() && !continuationSell) {
      signal.signal = SIGNAL_NONE;
      signal.reason += "FIREWALL_SELL_EXHAUSTED;";
      if(isManageCall) cachedManageSignal = signal; return signal;
   }
   if(signal.signal == SIGNAL_BUY && IsBuyExhausted() && !continuationBuy) {
      signal.signal = SIGNAL_NONE;
      signal.reason += "FIREWALL_BUY_EXHAUSTED;";
      if(isManageCall) cachedManageSignal = signal; return signal;
   }
   // Com continuação: firewall ativa somente em RSI extremo absoluto (< 30 / > 70)
   // RSI nesses valores = move completamente exausto, nenhuma "continuação" é válida
   if(signal.signal == SIGNAL_SELL && continuationSell &&
      rsiValid && ArraySize(bufferRSI)>0 && bufferRSI[0] < 30) {
      if(bbValid && ArraySize(bufferBBLower)>0 &&
         SymbolInfoDouble(_Symbol,SYMBOL_BID) < bufferBBLower[0]) {
         signal.signal = SIGNAL_NONE;
         signal.reason += StringFormat("FIREWALL_SELL_RSI_ABSOLUTO(RSI:%.1f);", bufferRSI[0]);
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
   }
   if(signal.signal == SIGNAL_BUY && continuationBuy &&
      rsiValid && ArraySize(bufferRSI)>0 && bufferRSI[0] > 70) {
      if(bbValid && ArraySize(bufferBBUpper)>0 &&
         SymbolInfoDouble(_Symbol,SYMBOL_BID) > bufferBBUpper[0]) {
         signal.signal = SIGNAL_NONE;
         signal.reason += StringFormat("FIREWALL_BUY_RSI_ABSOLUTO(RSI:%.1f);", bufferRSI[0]);
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
   }

   // ========== [FIX-A] MACD HISTOGRAMA ==========
   if(macdValid && ArraySize(bufferMACDHist) > 1 && signal.signal != SIGNAL_NONE) {
      double hist0 = bufferMACDHist[0];
      double hist1 = bufferMACDHist[1];
      double macd0 = bufferMACD[0];
      double sig0  = bufferMACDSignal[0];

      bool histFalling = (hist0 < hist1);
      bool histRising  = (hist0 > hist1);
      bool macdCrossedAgainstBuy  = (signal.signal == SIGNAL_BUY  && macd0 < sig0);
      bool macdCrossedAgainstSell = (signal.signal == SIGNAL_SELL && macd0 > sig0);

      bool strongTrendLocal = adxValid && ArraySize(bufferADX)>0 && bufferADX[0] >= InpADXMinStrength;

      // FIX T1: Em trend continuation, o MACD pode estar temporariamente contra
      // (pullback normal) — não bloquear se é uma continuação confirmada
      if(strongTrendLocal && !continuationBuy && !continuationSell) {
         if(signal.signal == SIGNAL_BUY && (hist0 < 0 || histFalling)) {
            signal.signal = SIGNAL_NONE;
            signal.reason += "MACD_HIST_NEGATIVO_OU_CAINDO_EM_TREND_FORTE;";
            if(isManageCall) cachedManageSignal = signal; return signal;
         }
         if(signal.signal == SIGNAL_SELL && (hist0 > 0 || histRising)) {
            signal.signal = SIGNAL_NONE;
            signal.reason += "MACD_HIST_POSITIVO_OU_SUBINDO_EM_TREND_FORTE;";
            if(isManageCall) cachedManageSignal = signal; return signal;
         }
      } else if(strongTrendLocal && (continuationBuy || continuationSell)) {
         // Em continuação de tendência: permitir MACD em pullback mas não contra extremo
         signal.reason += "MACD_HIST_RELAXADO_CONTINUACAO;";
      }

      // FIX 2: MACD cross em território profundamente negativo (BUY) ou positivo (SELL)
      // Caso 15 Apr: MACD=-2.665, Signal=-3.658 → cross "bullish" mas ambos negativos
      // Isso é "bearish to less bearish" — não é reversão real, é momentum fraco
      if(signal.signal != SIGNAL_NONE && atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0) {
         double macdThreshold = bufferATR[0] * 0.15; // 15% do ATR em unidades MACD
         // BUY com MACD e Signal ambos profundamente negativos = "bearish to less bearish"
         bool macdBothNegDeep = (signal.signal == SIGNAL_BUY &&
                                  macd0 < 0 && sig0 < 0 &&
                                  MathAbs(macd0) > macdThreshold &&
                                  MathAbs(sig0)  > macdThreshold);
         // SELL com MACD e Signal ambos positivos = "bullish to less bullish" — ambíguo
         // FIX 3: Trade 17:10 — MACD=0.36, Signal=1.005 → ambos positivos, SELL duvidoso
         bool macdBothPosDeep = (signal.signal == SIGNAL_SELL &&
                                  macd0 > 0 && sig0 > 0 &&
                                  MathAbs(macd0) > macdThreshold * 0.5 && // threshold menor
                                  MathAbs(sig0)  > macdThreshold * 0.5);
         if((macdBothNegDeep || macdBothPosDeep) && !(continuationBuy || continuationSell)) {
            // Cross em território ambíguo: reduzir confiança
            signal.confidence *= 0.70; // era 0.75 — mais agressivo
            signal.reason += StringFormat("MACD_TERRITORIO_AMBIGUO(M:%.2f|S:%.2f);",
                                          macd0, sig0);
            if(debugEhPermitido)
               Print("MACD_CROSS_FRACO: cross em território profundo ",
                     signal.signal==SIGNAL_BUY?"negativo":"positivo",
                     " | MACD=", DoubleToString(macd0,3),
                     " Signal=", DoubleToString(sig0,3));
         }
      }

      if(macdCrossedAgainstBuy || macdCrossedAgainstSell) {
         int wrongSideCount = 0;
         for(int i = 0; i < 2 && i < ArraySize(bufferMACDHist); i++) {
            double h = bufferMACDHist[i];
            if((signal.signal == SIGNAL_BUY && h < 0) || (signal.signal == SIGNAL_SELL && h > 0))
               wrongSideCount++;
         }
         if(wrongSideCount >= 2 && !(continuationBuy || continuationSell)) {
            signal.signal = SIGNAL_NONE;
            signal.reason += "MACD_CRUZADO_CONTRA_COM_HISTORICO_NEGATIVO;";
            if(isManageCall) cachedManageSignal = signal; return signal;
         }
      }
   }

   // ========== BLOQUEIO RSI+MACD ==========
   if(signal.signal == SIGNAL_BUY && rsiValid && macdValid &&
      ArraySize(bufferRSI) > 0 && ArraySize(bufferMACD) > 0 && ArraySize(bufferMACDSignal) > 0) {
      double rsiNow = bufferRSI[0];

      // FIX 2: RSI > 70 = HARD STOP para BUY mesmo com continuação
      // Trade 2 (20/Apr 15:20): RSI=74.85 + continuationBuy=TRUE → entrou e perdeu
      // RSI>70 em qualquer contexto = mercado sobrecomprado perigoso para BUY
      if(rsiNow > 70.0) {
         signal.signal = SIGNAL_NONE;
         signal.reason += StringFormat("RSI_OVERBOUGHT_ABSOLUTO_BUY(RSI:%.1f);", rsiNow);
         if(debugEhPermitido)
            Print("HARD_STOP_RSI: BUY bloqueado | RSI=", DoubleToString(rsiNow,1), " > 70");
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
      // RSI 65-70 sem continuação: bloquear se MACD bearish
      if(rsiNow > 65 && !continuationBuy && bufferMACD[0] < bufferMACDSignal[0]) {
         signal.signal = SIGNAL_NONE;
         signal.reason += "RSI_OVERBOUGHT_MACD_BEARISH;";
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
   }
   if(signal.signal == SIGNAL_SELL && rsiValid && macdValid &&
      ArraySize(bufferRSI) > 0 && ArraySize(bufferMACD) > 0 && ArraySize(bufferMACDSignal) > 0) {
      double rsiNow = bufferRSI[0];

      // FIX 2 simétrico: RSI < 30 = HARD STOP para SELL mesmo com continuação
      if(rsiNow < 30.0) {
         signal.signal = SIGNAL_NONE;
         signal.reason += StringFormat("RSI_OVERSOLD_ABSOLUTO_SELL(RSI:%.1f);", rsiNow);
         if(debugEhPermitido)
            Print("HARD_STOP_RSI: SELL bloqueado | RSI=", DoubleToString(rsiNow,1), " < 30");
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
      if(!continuationSell && rsiNow < 35 && bufferMACD[0] > bufferMACDSignal[0]) {
         signal.signal = SIGNAL_NONE;
         signal.reason += "RSI_OVERSOLD_MACD_BULLISH;";
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
   }

   // ========== [FIX-B] ZONA BOLLINGER (sem trend continuation) ==========
   bool diMomentumBuy = false, diMomentumSell = false;
   if(adxValid && ArraySize(bufferADXPlus)>0 && ArraySize(bufferADXMinus)>0 &&
      macdValid && ArraySize(bufferMACDHist)>1) {
      double ratioBuy  = bufferADXPlus[0]  / MathMax(bufferADXMinus[0], 0.01);
      double ratioSell = bufferADXMinus[0] / MathMax(bufferADXPlus[0],  0.01);
      bool macdAccelUp   = (bufferMACDHist[0] > bufferMACDHist[1] && bufferMACDHist[0] > 0);
      bool macdAccelDown = (bufferMACDHist[0] < bufferMACDHist[1] && bufferMACDHist[0] < 0);
      bool rsiSafeForBuy  = (currentRSI <= 63.0);
      bool rsiSafeForSell = (currentRSI >= 37.0);
      bool nearBBTop = false, nearBBBottom = false;
      if(bbValid && ArraySize(bufferBBUpper)>0 && ArraySize(bufferBBLower)>0) {
         double bbRange = bufferBBUpper[0] - bufferBBLower[0];
         if(bbRange > 0) {
            double bbPos = (SymbolInfoDouble(_Symbol,SYMBOL_BID) - bufferBBLower[0]) / bbRange;
            nearBBTop    = (bbPos >= 0.65); nearBBBottom = (bbPos <= 0.35);
         }
      }
      // FIX ADX-GATE: momentum DI só override quando há tendência mínima
      bool adxGateDiMom = adxValid && ArraySize(bufferADX)>0 &&
                          bufferADX[0] >= (double)InpADXMinStrength * 0.75;
      diMomentumBuy  = adxGateDiMom && (ratioBuy  >= 1.3 && macdAccelUp   && !(nearBBTop    && !rsiSafeForBuy));
      diMomentumSell = adxGateDiMom && (ratioSell >= 1.3 && macdAccelDown  && !(nearBBBottom && !rsiSafeForSell));
      double bid_fb = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(bbValid && ArraySize(bufferBBLower)>0 && bid_fb < bufferBBLower[0]) diMomentumSell = false;
      if(bbValid && ArraySize(bufferBBUpper)>0 && bid_fb > bufferBBUpper[0]) diMomentumBuy  = false;
   }

   if(bbValid && ArraySize(bufferBBUpper)>0 && ArraySize(bufferBBLower)>0 && !strongTrend) {
      double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double bbR    = bufferBBUpper[0]-bufferBBLower[0];
      if(bbR > 0) {
         double bbPos  = (bid-bufferBBLower[0])/bbR;
         double sellCons = (activeIndicators>0)?(double)sellSignalsCount/(double)activeIndicators:0.0;
         double buyCons  = (activeIndicators>0)?(double)buySignalsCount /(double)activeIndicators:0.0;
         bool brkAbove = (bbPos>1.0), brkBelow = (bbPos<0.0);
         bool zonaTop  = (bbPos>=0.65&&bbPos<=1.0);
         bool zonaBot  = (bbPos<=0.35&&bbPos>=0.0);

         if(currentRegime != REGIME_RANGING) {
            if(signal.signal==SIGNAL_BUY && !continuationBuy) {
               if(zonaTop && !bullishDivergence && !diMomentumBuy && !bbRidingIsBull) {
                  signal.signal=SIGNAL_NONE; signal.reason+="BLOQUEIO_BUY_BB_ZONA_TOPO("+DoubleToString(bbPos*100,1)+"%);" ;
                  if(isManageCall) cachedManageSignal=signal; return signal;
               }
               if(brkAbove && !bullishDivergence && !diMomentumBuy && !bbRidingIsBull) {
                  if(currentRSI>68) {
                     signal.signal=SIGNAL_NONE; signal.reason+="EXAUSTAO_COMPRA_BB_BREAKOUT_RSI;";
                     if(isManageCall) cachedManageSignal=signal; return signal;
                  } else if(sellCons>=0.25) {
                     signal.signal=SIGNAL_NONE; signal.reason+="EXAUSTAO_BREAKOUT_TOPO;";
                     if(isManageCall) cachedManageSignal=signal; return signal;
                  }
               }
            }
            if(signal.signal==SIGNAL_SELL && !continuationSell) {
               if(zonaBot && !bearishDivergence && !diMomentumSell && !bbRidingIsBear) {
                  signal.signal=SIGNAL_NONE; signal.reason+="BLOQUEIO_SELL_BB_ZONA_FUNDO("+DoubleToString(bbPos*100,1)+"%);" ;
                  if(isManageCall) cachedManageSignal=signal; return signal;
               }
               if(brkBelow && !bearishDivergence && !diMomentumSell && !bbRidingIsBear) {
                  if(currentRSI<32) {
                     signal.signal=SIGNAL_NONE; signal.reason+="EXAUSTAO_VENDA_BB_BREAKOUT_RSI;";
                     if(isManageCall) cachedManageSignal=signal; return signal;
                  } else if(buyCons>=0.25) {
                     signal.signal=SIGNAL_NONE; signal.reason+="EXAUSTAO_BREAKOUT_FUNDO;";
                     if(isManageCall) cachedManageSignal=signal; return signal;
                  }
               }
            }
         } else {
            if(signal.signal==SIGNAL_SELL && bbPos<0.20 && currentRSI<30) {
               signal.signal=SIGNAL_NONE; signal.reason+="BLOQUEIO_SELL_BB_FUNDO_RANGING+RSI;";
               if(isManageCall) cachedManageSignal=signal; return signal;
            }
            if(signal.signal==SIGNAL_BUY && bbPos>0.80 && currentRSI>70) {
               signal.signal=SIGNAL_NONE; signal.reason+="BLOQUEIO_BUY_BB_TOPO_RANGING+RSI;";
               if(isManageCall) cachedManageSignal=signal; return signal;
            }
         }
      }
   }

   // ========== 13. VERIFICAÇÃO SR FORTE ==========
   if(InpUseSR && ArraySize(srLevels)>0) {
      double bid   = SymbolInfoDouble(_Symbol,SYMBOL_BID);
      double point = SymbolInfoDouble(_Symbol,SYMBOL_POINT);
      double dThr  = (InpSRMinDistance*g_pipFactor)*point*3;
      for(int i=0;i<ArraySize(srLevels);i++) {
         if(MathAbs(bid-srLevels[i].price)>dThr) continue;
         if(signal.signal==SIGNAL_SELL && !srLevels[i].isResistance && srLevels[i].strength>=9 && !continuationSell) {
            signal.signal=SIGNAL_NONE; signal.reason+="BLOQUEADO_POR_SUPORTE_FORTE;";
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
         if(signal.signal==SIGNAL_BUY && srLevels[i].isResistance && srLevels[i].strength>=9 && !continuationBuy) {
            signal.signal=SIGNAL_NONE; signal.reason+="BLOQUEADO_POR_RESISTENCIA_FORTE;";
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
      }
   }

   // ========== 14. CONFIRMAÇÃO MTF ==========
   if(g_mtfConfirmEnabled) {
      if(!CheckMTFConfirmation(signal.signal==SIGNAL_BUY, signal.signal==SIGNAL_SELL)) {
         // FIX T2: Em trend continuation forte, MTF tem menos peso
         if(continuationBuy || continuationSell) {
            signal.confidence *= 0.9;
            signal.reason += "MTF_REJEITADO_MAS_CONTINUACAO_PERMITIDO;";
         } else {
            signal.signal=SIGNAL_NONE; signal.reason+="MTF_REJEITADO;";
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
      } else {
         // MTF aprovado — verificar concordância com SuperTrend
         if(InpUseSuperTrend && g_stValid) {
            bool stMTFbull = (signal.signal==SIGNAL_BUY  &&  g_stBullish);
            bool stMTFbear = (signal.signal==SIGNAL_SELL && !g_stBullish);
            if(stMTFbull || stMTFbear) {
               signal.confidence = MathMin(signal.confidence * 1.10, 1.0);
               signal.reason += "ST_MTF_CONCORDAM_BOOST;";
               if(debugEhPermitido)
                  Print("ST+MTF PREMIUM: ambos ",g_stBullish?"BULLISH":"BEARISH",
                        " alinhados | conf +10%");
            } else {
               signal.confidence = MathMax(signal.confidence * 0.92, 0.0);
               signal.reason += "ST_MTF_DIVERGEM_PEN;";
            }
         }
      }
   }

   // ========== 15. CÁLCULO SL/TP ==========
   CalculateRiskParameters(signal);
   if(signal.riskReward < InpMinRiskReward) {
      // FIX T6: Em continuação, ajustar TP para próximo nível de liquidez
      if((continuationBuy || continuationSell) && g_sweepShift.h4TargetLevel > 0) {
         double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
         double tpH4   = MathAbs(g_sweepShift.h4TargetLevel - bid) / point;
         if(tpH4 > signal.suggestedSL * InpMinRiskReward) {
             signal.suggestedTP = tpH4;
             signal.riskReward  = tpH4 / signal.suggestedSL;
         }
      }
      if(signal.riskReward < InpMinRiskReward) {
         signal.signal=SIGNAL_NONE;
         signal.reason+="RISCO_RETORNO_INSUFICIENTE_"+DoubleToString(signal.riskReward,2);
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
   }

   // ========== 15B. GATE DE QUALIDADE EXPANDIDO ==========
   if(signal.signal!=SIGNAL_NONE && adxValid &&
      ArraySize(bufferADX)>0 && ArraySize(bufferADXPlus)>0 && ArraySize(bufferADXMinus)>0) {
      double gADX  = bufferADX[0];
      double gDIp  = bufferADXPlus[0],  gDIm = bufferADXMinus[0];
      double gDIT  = gDIp+gDIm;
      double gDBal = (gDIT>0)?MathAbs(gDIp-gDIm)/gDIT:0.0;

      double gRatioBuy  = (gDIm>0) ? gDIp/gDIm : 1.0;
      double gRatioSell = (gDIp>0) ? gDIm/gDIp : 1.0;
      double gRatioSig  = (signal.signal==SIGNAL_BUY) ? gRatioBuy : gRatioSell;

      bool gADXwk  = (gADX<(double)InpADXMinStrength*0.80);
      bool gDIeq   = (gDBal<0.15);
      bool gMACDbad= false;
      if(macdValid&&ArraySize(bufferMACD)>0&&ArraySize(bufferMACDSignal)>0)
         gMACDbad=(signal.signal==SIGNAL_BUY  && bufferMACD[0]<bufferMACDSignal[0])||
                  (signal.signal==SIGNAL_SELL && bufferMACD[0]>bufferMACDSignal[0]);

      bool gADXFort = (gADX >= (double)InpADXMinStrength * 1.2); // ADX >= 30 (para min=25) — FIX: era 1.4x (35), baixado para capturar ADX 30-35
      bool gDIequil = (gRatioSig < 1.20);  // DI dominante < 1.2x o oposto

      // FIX 3a: ADX forte + DI muito empatados (ratio<1.15x) = BLOQUEIO INCONDICIONAL
      // Caso 15 Apr 06:25: ADX=33.86 + DI=1.09x → Gate 15B não disparou porque
      // MACD estava 'acima' do signal (cross falso em território negativo).
      // Com DI ratio < 1.15x não há direção real — bloquear independente do MACD.
      bool gDIveryBalanced = (gRatioSig < 1.15); // ratio praticamente 1:1
      if(gADXFort && gDIveryBalanced && !(continuationBuy || continuationSell)) {
         signal.signal=SIGNAL_NONE;
         signal.reason+=StringFormat(
            "GATE_DI_SEM_DIRECAO(ADX:%.1f|DI_ratio:%.2fx<1.15);",
            gADX, gRatioSig);
         if(debugEhPermitido)
            Print("GATE_FIX3a: ADX=",DoubleToString(gADX,1)," DI ratio=",
                  DoubleToString(gRatioSig,2),"x — sem direção clara | Bloqueando");
         if(isManageCall) cachedManageSignal=signal; return signal;
      }

      // FIX 3b: ADX forte + DI empatados (1.15-1.20x) + MACD contra = bloqueio
      // Versão original mantida para DI ratio entre 1.15x e 1.20x
      if(gADXFort && gDIequil && !gDIveryBalanced && gMACDbad && !(continuationBuy || continuationSell)) {
         signal.signal=SIGNAL_NONE;
         signal.reason+=StringFormat(
            "GATE_ADX_FORTE_DI_EMPATADO(ADX:%.1f|DI_ratio:%.2fx|MACD:CONTRA);",
            gADX, gRatioSig);
         if(debugEhPermitido)
            Print("GATE_FIX3b: ADX=",DoubleToString(gADX,1)," DI=",
                  DoubleToString(gRatioSig,2),"x + MACD contra | Bloqueando");
         if(isManageCall) cachedManageSignal=signal; return signal;
      }

      // FIX 4: MACD persistentemente contra com ADX forte = bloqueio direto
      // ADX=41, MACD<Signal por 2+ candles → NÃO é pullback válido
      if(gADXFort && gMACDbad && !(continuationBuy || continuationSell)) {
         bool macdP2 = false;
         if(macdValid && ArraySize(bufferMACD)>1 && ArraySize(bufferMACDSignal)>1)
            macdP2 = (signal.signal==SIGNAL_BUY  && bufferMACD[1]<bufferMACDSignal[1]) ||
                     (signal.signal==SIGNAL_SELL && bufferMACD[1]>bufferMACDSignal[1]);
         if(macdP2) {
            signal.signal=SIGNAL_NONE;
            signal.reason+=StringFormat(
               "GATE_MACD_PERSIST_ADX_FORTE(ADX:%.1f|MACD_hist:%.1f);",
               gADX, (ArraySize(bufferMACDHist)>0)?bufferMACDHist[0]:0.0);
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
      }

      // FIX B: DI dominância fraca + MACD contra + ADX moderado → bloqueio
      // Cenário real: ADX=30.83, -DI=19, +DI=15, ratio=1.25x, MACD<Signal → SELL ruim
      bool gADXMod     = (gADX >= (double)InpADXMinStrength && gADX < (double)InpADXMinStrength * 1.4);
      bool gDIfraco    = (gRatioSig < 1.35);  // ratio < 1.35x = dominância fraca
      if(gADXMod && gDIfraco && gMACDbad && !(continuationBuy || continuationSell)) {
         // Verificar se há displacement alinhado (pode justificar entrada mesmo sem DI forte)
         double gDispSz = 0.0;
         int gDispDir = DetectDisplacement(gDispSz);
         bool dispAligned = (signal.signal==SIGNAL_BUY  && gDispDir== 1 && gDispSz>=1.5) ||
                            (signal.signal==SIGNAL_SELL && gDispDir==-1 && gDispSz>=1.5);
         if(!dispAligned) {
            signal.signal=SIGNAL_NONE;
            signal.reason+=StringFormat(
               "GATE_DI_FRACO_MACD_CONTRA(ADX:%.1f|DI_ratio:%.2fx);",
               gADX, gRatioSig);
            if(debugEhPermitido)
               Print("GATE_B: ADX=",DoubleToString(gADX,1)," mod | DI_ratio=",
                     DoubleToString(gRatioSig,2),"x fraco + MACD contra");
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
      }

      // FIX 4: ADX abaixo do mínimo = DI não confiável, bloquear qualquer entrada
      // Trade 1 (20/Apr 11:05): ADX=24.41 < 25 — o DI ratio 1.96x é ruído
      // Sem ADX mínimo, não há tendência real para basear entrada direcional
      bool gADXAbaixoMin = (gADX < (double)InpADXMinStrength * 0.98); // <24.5 para min=25 (captura ADX=24.41)
      if(gADXAbaixoMin && !(continuationBuy || continuationSell)) {
         // Verificar se há sinal forte de displacement ou squeeze que justifique
         double dSz = 0.0;
         int dDir = DetectDisplacement(dSz);
         bool strongDisp = (dSz >= 2.0 &&
                            ((signal.signal==SIGNAL_BUY && dDir==1) ||
                             (signal.signal==SIGNAL_SELL && dDir==-1)));
         if(!strongDisp) {
            signal.signal=SIGNAL_NONE;
            signal.reason+=StringFormat("GATE_ADX_ABAIXO_MINIMO(ADX:%.1f<%.1f);",
                                        gADX, (double)InpADXMinStrength*0.98);
            if(debugEhPermitido)
               Print("GATE_ADX_MIN: Bloqueado | ADX=", DoubleToString(gADX,1),
                     " abaixo do limiar — DI não confiável");
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
      }

      // Original: ADX fraco + DI empatado + MACD contra
      if(gADXwk && gDIeq && gMACDbad && !(continuationBuy || continuationSell)) {
         signal.signal=SIGNAL_NONE;
         signal.reason+=StringFormat("GATE_QUALIDADE_MINIMA(ADX:%.1f|DIbal:%.0f%%);",
                                     gADX, gDBal*100);
         if(isManageCall) cachedManageSignal=signal; return signal;
      }
   }

   // ========== 16. FILTRO TENDÊNCIA PRINCIPAL ==========
   if(InpUseMainTrendFilter) {
      ENUM_SIGNAL_TYPE mainTrend = GetMainTrendWithStrength();
      if(mainTrend!=SIGNAL_NONE && signal.signal!=mainTrend) {
         double lADX = (adxValid&&ArraySize(bufferADX)>0)?bufferADX[0]:0.0;
         double diP  = (adxValid&&ArraySize(bufferADXPlus)>0) ?bufferADXPlus[0] :0.0;
         double diM  = (adxValid&&ArraySize(bufferADXMinus)>0)?bufferADXMinus[0]:0.0;
         double diT  = diP+diM;
         double diBl = (diT>0)?MathAbs(diP-diM)/diT:0.0;
         bool diAlign= (signal.signal==SIGNAL_BUY  && diP>diM && diBl>=0.20)||
                       (signal.signal==SIGNAL_SELL && diM>diP && diBl>=0.20);
         bool ltUp   = (currentRegime==REGIME_TRENDING_UP);
         bool ltDown = (currentRegime==REGIME_TRENDING_DOWN);
         double bCons= (activeIndicators>0)?(double)buySignalsCount /(double)activeIndicators:0.0;
         double sCons= (activeIndicators>0)?(double)sellSignalsCount/(double)activeIndicators:0.0;
         double dHTF = 0.0;
         if(handleMainMA_Global!=INVALID_HANDLE) {
            double mBuf[1];
            if(CopyBuffer(handleMainMA_Global,0,1,1,mBuf)==1 && mBuf[0]>0) {
               double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
               dHTF=MathAbs(bid-mBuf[0])/mBuf[0]*100.0;
            }
         }
         bool vBuyPB = signal.signal==SIGNAL_BUY  && mainTrend==SIGNAL_SELL &&
                       ltUp   && diAlign && lADX>=(double)InpADXMinStrength*1.2 &&
                       bCons>=0.50 && currentRSI<62.0 && dHTF>=0.4;
         bool vSellPB= signal.signal==SIGNAL_SELL && mainTrend==SIGNAL_BUY  &&
                       ltDown && diAlign && lADX>=(double)InpADXMinStrength*1.2 &&
                       sCons>=0.50 && currentRSI>38.0 && dHTF>=0.4;

         if(vBuyPB||vSellPB) {
            signal.confidence*=0.80;
            signal.reason+="PULLBACK_HTF_PERMITIDO;";
         } else if(continuationBuy || continuationSell) {
            // Continuação: penalidade mas não bloqueio
            signal.confidence *= 0.85;
            signal.reason += "CONTINUACAO_CONTRA_HTF_PENALIZADA;";
         } else {
            if(g_mtfConfirmEnabled && g_mtfHandleValid) {
               // FIX 5: Mesmo com MTF confirmado, verificar displacement e MACD
               double dispSzF = 0.0;
               int dispDirF = DetectDisplacement(dispSzF);
               bool dispContra = (signal.signal==SIGNAL_BUY  && dispDirF==-1 && dispSzF>=1.5) ||
                                  (signal.signal==SIGNAL_SELL && dispDirF== 1 && dispSzF>=1.5);
               if(dispContra) {
                  signal.signal = SIGNAL_NONE;
                  signal.reason += StringFormat("PULLBACK_BLOQUEADO_DISP_CONTRA(%.1fxATR);", dispSzF);
                  if(isManageCall) cachedManageSignal=signal; return signal;
               }
               // FIX 5b: MACD persistente contra + ADX forte = não é pullback
               bool macdAgainstF = macdValid && ArraySize(bufferMACD)>1 &&
                                   ArraySize(bufferMACDSignal)>1 &&
                                   ((signal.signal==SIGNAL_BUY  && bufferMACD[0]<bufferMACDSignal[0] && bufferMACD[1]<bufferMACDSignal[1]) ||
                                    (signal.signal==SIGNAL_SELL && bufferMACD[0]>bufferMACDSignal[0] && bufferMACD[1]>bufferMACDSignal[1]));
               bool adxFortF = adxValid && ArraySize(bufferADX)>0 &&
                               bufferADX[0] >= (double)InpADXMinStrength*1.1; // FIX: era 1.3x, baixado para 1.1x
               if(macdAgainstF && adxFortF) {
                  signal.signal = SIGNAL_NONE;
                  signal.reason += "PULLBACK_BLOQUEADO_MACD_PERSISTENTE_ADX_FORTE;";
                  if(isManageCall) cachedManageSignal=signal; return signal;
               }
               signal.confidence *= 0.80;
               signal.reason += "PULLBACK_MTF_CONFIRMADO;";
            } else {
               signal.signal = SIGNAL_NONE;
               signal.reason += (currentRegime==REGIME_RANGING ||
                                 lADX<(double)InpADXMinStrength) ?
                                 "RANGING_LOCAL_SEM_TIMING;" :
                                 "CONTRARIO_TENDENCIA_PRINCIPAL;";
               if(isManageCall) cachedManageSignal=signal; return signal;
            }
         }
      } else if(mainTrend!=SIGNAL_NONE && signal.signal==mainTrend) {
         if(IsLocalRegimeUnfavorable(signal.signal) && !(continuationBuy || continuationSell)) {
            signal.signal=SIGNAL_NONE;
            signal.reason+="CONSOLIDACAO_REAL_SEM_DI;";
            if(isManageCall) cachedManageSignal=signal; return signal;
         }
      }
   }

   // ========== 16B. FILTRO CONSOLIDAÇÃO REAL ==========
   if(signal.signal != SIGNAL_NONE && !(continuationBuy || continuationSell)) {
      bool mtfJaConfirmou = g_mtfConfirmEnabled && g_mtfHandleValid;
      if(!mtfJaConfirmou && IsLocalRegimeUnfavorable(signal.signal)) {
         signal.signal  = SIGNAL_NONE;
         signal.reason += "CONSOLIDACAO_REAL_SEM_DI_HTF_AUSENTE;";
         if(isManageCall) cachedManageSignal = signal; return signal;
      }
   }

   // ========== 17A. GATES DE QUALIDADE DE ENTRADA ==========

   if(signal.signal != SIGNAL_NONE) {

      // ============================================================
      // PRÉ-CÁLCULO: MACD Zero-Line Cross
      // É o sinal mais forte do MACD: a linha cruza de negativo para
      // positivo (bullish) ou de positivo para negativo (bearish).
      // Diferente de crossover simples, o zero-cross significa que o
      // momentum TOTAL virou de direção — alta confiabilidade.
      //
      // Condições para zero-cross bullish de qualidade:
      //   1. MACD[2] <= 0 (estava negativo) E MACD[1] > 0 (cruzou zero)
      //   2. Histograma forte: > 5% do ATR (filtra zero-crosses fracos)
      //   3. bbPos < 35% (preço em zona de suporte, não em topo)
      //
      // Condições para zero-cross bearish de qualidade:
      //   1. MACD[2] >= 0 E MACD[1] < 0
      //   2. Histograma < -5% do ATR
      //   3. bbPos > 65%
      // ============================================================
      bool macdZeroCrossBull = false;
      bool macdZeroCrossBear = false;
      if(macdValid && ArraySize(bufferMACD) > 2 && ArraySize(bufferMACDHist) > 1) {
         double histZCMin = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                             bufferATR[1] * 0.05 : 0.5; // 5% do ATR = threshold de qualidade

         // Zero-cross na última barra fechada OU na penúltima (até 2 barras de atraso)
         bool zcBullBar1 = (bufferMACD[2] <= 0 && bufferMACD[1] > 0); // cruzou na [1]
         bool zcBullBar2 = ArraySize(bufferMACD)>3 &&
                           (bufferMACD[3] <= 0 && bufferMACD[2] > 0); // cruzou na [2]
         bool zcBearBar1 = (bufferMACD[2] >= 0 && bufferMACD[1] < 0);
         bool zcBearBar2 = ArraySize(bufferMACD)>3 &&
                           (bufferMACD[3] >= 0 && bufferMACD[2] < 0);

         double histNow   = (ArraySize(bufferMACDHist)>1) ? bufferMACDHist[1] : 0;
         double bbPosZC   = 0.5;
         if(bbValid && ArraySize(bufferBBUpper)>1 && ArraySize(bufferBBLower)>1) {
            double rng = bufferBBUpper[1]-bufferBBLower[1];
            double bidZC = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            bbPosZC = (rng>0) ? (bidZC - bufferBBLower[1])/rng : 0.5;
         }

         // Bullish zero-cross de qualidade
         if((zcBullBar1 || zcBullBar2) &&
             histNow   >  histZCMin &&    // histograma forte e positivo
             bbPosZC   <  0.45 &&        // preço abaixo do meio das BB (suporte)
             signal.signal == SIGNAL_BUY)
            macdZeroCrossBull = true;

         // Bearish zero-cross de qualidade
         if((zcBearBar1 || zcBearBar2) &&
             histNow   < -histZCMin &&
             bbPosZC   >  0.55 &&
             signal.signal == SIGNAL_SELL)
            macdZeroCrossBear = true;

         if(debugEhPermitido && (macdZeroCrossBull || macdZeroCrossBear)) {
            static datetime lastZCLog = 0;
            datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
            if(cc != lastZCLog) { lastZCLog = cc;
               Print(StringFormat("MACD_ZERO_CROSS_%s | MACD[1]=%.3f MACD[2]=%.3f | "
                                  "hist=%.3f (%.0f%% ATR) | bbPos=%.0f%%",
                                  macdZeroCrossBull?"BULL":"BEAR",
                                  bufferMACD[1], bufferMACD[2],
                                  histNow, MathAbs(histNow)/
                                  (atrValid&&ArraySize(bufferATR)>1?bufferATR[1]:1)*100,
                                  bbPosZC*100));
            }
         }
      }

      // ============================================================
      // GATE VWAP — FILTRO DE DIREÇÃO
      // Exceção 3: MACD zero-cross bullish + preço próximo da VWAP por baixo
      // Situação: preço caiu, está tentando recuperar com momentum real
      // O zero-cross indica que o momentum TOTAL virou — a VWAP será
      // cruzada em breve. Bloquear BUY aqui é perder o início da tendência.
      // ============================================================
      if(g_vwapValid && g_vwapValue > 0) {
         double bidVWAP  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double atrVWAP  = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                            bufferATR[1] : SymbolInfoDouble(_Symbol, SYMBOL_POINT)*50;
         double vwapDist = bidVWAP - g_vwapValue; // positivo = acima, negativo = abaixo
         bool   nearVWAP = (MathAbs(vwapDist) < atrVWAP * 0.3);

         // Verificar exceção de tendência muito forte
         double diPlusVW  = (adxValid && ArraySize(bufferADXPlus)>1)  ? bufferADXPlus[1]  : 0;
         double diMinusVW = (adxValid && ArraySize(bufferADXMinus)>1) ? bufferADXMinus[1] : 0;
         double adxVW     = (adxValid && ArraySize(bufferADX)>1)      ? bufferADX[1]      : 0;
         double diDiffVW  = MathAbs(diPlusVW - diMinusVW);
         bool   trendMuitoForte = (diDiffVW >= 15.0) && (adxVW >= 35.0);

         // Exceção 3 (nova): MACD zero-cross bullish/bearish de qualidade
         // Quando MACD cruza o zero com força, permite entrar mesmo contra o bias VWAP
         // pois o momentum total mudou e o preço tende a cruzar a VWAP em breve
         // Condição extra: preço deve estar a no máximo 2×ATR da VWAP
         bool zcVwapBullOk = macdZeroCrossBull &&
                              (MathAbs(vwapDist) < atrVWAP * 2.0);
         bool zcVwapBearOk = macdZeroCrossBear &&
                              (MathAbs(vwapDist) < atrVWAP * 2.0);

         if(!nearVWAP && !trendMuitoForte && !zcVwapBullOk && !zcVwapBearOk) {
            bool priceAboveVWAP = (vwapDist > 0);
            bool priceBelowVWAP = (vwapDist < 0);

            bool vwapBlockSell = (signal.signal == SIGNAL_SELL) && priceAboveVWAP;
            bool vwapBlockBuy  = (signal.signal == SIGNAL_BUY)  && priceBelowVWAP;

            if(vwapBlockSell || vwapBlockBuy) {
               if(debugEhPermitido)
                  Print(StringFormat("GATE_VWAP_DIRECAO: %s BLOQUEADO — preço %s da VWAP (%.5f) | "
                                     "dist=%.1f pts | bias=%s",
                                     EnumToString(signal.signal),
                                     priceAboveVWAP ? "ACIMA" : "ABAIXO",
                                     g_vwapValue,
                                     MathAbs(vwapDist) / SymbolInfoDouble(_Symbol, SYMBOL_POINT),
                                     priceAboveVWAP ? "BULLISH" : "BEARISH"));
               signal.signal  = SIGNAL_NONE;
               signal.reason += StringFormat("GATE_VWAP_DIR(%s|dist:%.1fpts);",
                                             priceAboveVWAP?"ACIMA":"ABAIXO",
                                             MathAbs(vwapDist)/SymbolInfoDouble(_Symbol,SYMBOL_POINT));
               if(isManageCall) cachedManageSignal = signal;
               return signal;
            }
         }

         // ============================================================
         // BOOST: MACD Cross perto da VWAP (pullback ao suporte/resistência)
         // É o setup de maior qualidade: preço recuou até a VWAP E o MACD
         // confirma a retomada da direção → entrada de alta probabilidade
         //
         // BUY: preço acima da VWAP, recuou até próximo dela, MACD cruzou bullish
         // SELL: preço abaixo da VWAP, subiu até próximo dela, MACD cruzou bearish
         // ============================================================
         bool pullbackToVWAP = (MathAbs(vwapDist) < atrVWAP * 0.8); // dentro de 0.8×ATR

         if(pullbackToVWAP && macdValid &&
            ArraySize(bufferMACD)>1 && ArraySize(bufferMACDSignal)>1 &&
            ArraySize(bufferMACDHist)>2) {

            double histMin = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                              bufferATR[1] * 0.02 : 0.3;

            // Crossover bullish próximo da VWAP (BUY premium)
            bool macdCrossBullNearVWAP = (signal.signal == SIGNAL_BUY) &&
                                          (bufferMACD[0] > bufferMACDSignal[0]) &&
                                          (bufferMACD[1] <= bufferMACDSignal[1]) &&
                                          (bidVWAP > g_vwapValue); // confirmação: acima da VWAP

            // Histograma ganhando força bullish próximo da VWAP
            bool macdHistBullNearVWAP  = (signal.signal == SIGNAL_BUY) &&
                                          (bufferMACDHist[1] >  histMin) &&
                                          (bufferMACDHist[1] >  bufferMACDHist[2]) &&
                                          (bidVWAP > g_vwapValue);

            // Crossover bearish próximo da VWAP (SELL premium)
            bool macdCrossBearNearVWAP = (signal.signal == SIGNAL_SELL) &&
                                          (bufferMACD[0] < bufferMACDSignal[0]) &&
                                          (bufferMACD[1] >= bufferMACDSignal[1]) &&
                                          (bidVWAP < g_vwapValue); // confirmação: abaixo da VWAP

            // Histograma ganhando força bearish próximo da VWAP
            bool macdHistBearNearVWAP  = (signal.signal == SIGNAL_SELL) &&
                                          (bufferMACDHist[1] < -histMin) &&
                                          (bufferMACDHist[1] <  bufferMACDHist[2]) &&
                                          (bidVWAP < g_vwapValue);

            bool setupPremium = macdCrossBullNearVWAP || macdHistBullNearVWAP ||
                                macdCrossBearNearVWAP || macdHistBearNearVWAP;

            if(setupPremium) {
               // Boost de confiança: setup VWAP + MACD = entrada de alta qualidade
               double boostAnterior = signal.confidence;
               signal.confidence = MathMin(signal.confidence * 1.20, 1.0);
               signal.reason += StringFormat("VWAP_MACD_PREMIUM(conf:%.2f->%.2f|dist:%.1fpts);",
                                             boostAnterior, signal.confidence,
                                             MathAbs(vwapDist)/SymbolInfoDouble(_Symbol,SYMBOL_POINT));
               if(debugEhPermitido)
                  Print(StringFormat("VWAP_MACD_PREMIUM: %s | Pullback à VWAP (%.5f) + MACD %s | "
                                     "dist=%.1f pts | conf: %.2f → %.2f",
                                     EnumToString(signal.signal),
                                     g_vwapValue,
                                     (macdCrossBullNearVWAP||macdCrossBearNearVWAP) ?
                                        "CROSSOVER" : "HIST_FORÇA",
                                     MathAbs(vwapDist)/SymbolInfoDouble(_Symbol,SYMBOL_POINT),
                                     boostAnterior, signal.confidence));
            }
         }
      }

      // ============================================================
      // Calcular diferencial DI (barra fechada) — usado nos gates seguintes
      // ============================================================
      double diPlusGate  = (adxValid && ArraySize(bufferADXPlus)>1)  ? bufferADXPlus[1]  : 0;
      double diMinusGate = (adxValid && ArraySize(bufferADXMinus)>1) ? bufferADXMinus[1] : 0;
      double adxGateVal  = (adxValid && ArraySize(bufferADX)>1)      ? bufferADX[1]      : 0;
      double diDiffGate  = MathAbs(diPlusGate - diMinusGate);

      // Definir se é entrada de TENDÊNCIA ou REVERSÃO
      bool isTrendingDown = (currentRegime == REGIME_TRENDING_DOWN);
      bool isTrendingUp   = (currentRegime == REGIME_TRENDING_UP);
      bool isTrending     = (isTrendingDown || isTrendingUp);

      // Tendência FORTE: DI diferencial >= 10 pts E ADX >= 28
      bool diStrongBearish = (diMinusGate > diPlusGate) && (diDiffGate >= 10.0) && (adxGateVal >= 28.0);
      bool diStrongBullish = (diPlusGate > diMinusGate) && (diDiffGate >= 10.0) && (adxGateVal >= 28.0);

      // Entrada de continuação: regime trending + DI forte na direção do sinal
      bool trendContinuationSell = isTrendingDown && diStrongBearish &&
                                   (signal.signal == SIGNAL_SELL);
      bool trendContinuationBuy  = isTrendingUp   && diStrongBullish &&
                                   (signal.signal == SIGNAL_BUY);
      bool isTrendContinuation   = (trendContinuationSell || trendContinuationBuy);

      // --- Gate MACD zona/recuperação para entradas de tendência ---
      // Histograma positivo em SELL de tendência = MACD recuperando (momentum bearish
      // desacelerando). Não bloqueia, mas penaliza confiança.
      if(isTrendContinuation && macdValid &&
         ArraySize(bufferMACD)>1 && ArraySize(bufferMACDHist)>2) {
         double hist1 = bufferMACDHist[1];
         double histMinTrend = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                                bufferATR[1] * 0.01 : 0.3;
         bool macdOppositeSell = (signal.signal == SIGNAL_SELL) && (bufferMACD[1] > 0);
         bool macdOppositeBuy  = (signal.signal == SIGNAL_BUY)  && (bufferMACD[1] < 0);
         if(macdOppositeSell || macdOppositeBuy) {
            if(debugEhPermitido)
               Print(StringFormat("GATE_MACD_TREND: %s BLOQUEADO — MACD zona oposta (%.3f)",
                                  EnumToString(signal.signal), bufferMACD[1]));
            signal.signal  = SIGNAL_NONE;
            signal.reason += "GATE_MACD_ZONA_OPOSTA;";
            if(isManageCall) cachedManageSignal = signal;
            return signal;
         }
         bool macdRecovering = (signal.signal == SIGNAL_SELL && hist1 > -histMinTrend) ||
                               (signal.signal == SIGNAL_BUY  && hist1 <  histMinTrend);
         if(macdRecovering) {
            signal.confidence *= 0.75;
            signal.reason += StringFormat("MACD_RECOVERING_PEN(hist:%.3f);", hist1);
         }
      }
      if(bbValid && rsiValid &&
         ArraySize(bufferBBUpper)>1 && ArraySize(bufferBBLower)>1 && ArraySize(bufferRSI)>1) {

         double bbRng   = bufferBBUpper[1] - bufferBBLower[1];
         double bidGate = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double bbPos   = (bbRng > 0) ? (bidGate - bufferBBLower[1]) / bbRng : 0.5;
         double rsiVal  = bufferRSI[1];

         // ============================================================
         // CAMADA 0 — HARD BLOCK ABSOLUTO (sem bypass possível)
         // FIX thresholds: 92% era muito largo — bbPos=86% passava
         // Novo: 85% para GOLD/índices (asset volátil, R/R piora muito perto da banda)
         // Pesquisa: em XAUUSD ATR médio de 5pts, bbPos>85% = menos de 2.5pts até a banda
         // ============================================================
         double hardBlockThreshold = (assetConfig.category==CAT_METALS ||
                                      assetConfig.category==CAT_INDICES) ? 0.85 : 0.88;
         bool hardBlockBuy  = (signal.signal == SIGNAL_BUY)  && (bbPos > hardBlockThreshold);
         bool hardBlockSell = (signal.signal == SIGNAL_SELL) && (bbPos < 1.0-hardBlockThreshold);
         if(hardBlockBuy || hardBlockSell) {
            if(debugEhPermitido)
               Print(StringFormat("HARD_BLOCK_BB_EXTREME: %s BLOQUEADO SEM BYPASS | "
                                  "bbPos=%.1f%% | sem espaço para R/R positivo",
                                  EnumToString(signal.signal), bbPos*100));
            signal.signal  = SIGNAL_NONE;
            signal.reason += StringFormat("HARD_BLOCK_BB(bbPos:%.0f%%);", bbPos*100);
            if(isManageCall) cachedManageSignal = signal;
            return signal;
         }

         // ============================================================
         // CAMADA 1 — RSI EXTREMO OPOSTO
         // Exceção: MACD zero-cross de qualidade com histograma forte
         // RSI=64.56 + MACD zero-cross negativo→positivo + hist=+1.653 (37% ATR)
         // + bbPos=16.2% (suporte) = setup de início de tendência, NÃO topo
         // Nestas condições, RSI até 68 é permitido
         // ============================================================
         double rsiHardBuyMax  = (assetConfig.category==CAT_METALS ||
                                  assetConfig.category==CAT_INDICES) ? 63.0 : 66.0;
         double rsiHardSellMin = (assetConfig.category==CAT_METALS ||
                                  assetConfig.category==CAT_INDICES) ? 37.0 : 34.0;
         // Afrouxar limite quando há zero-cross de qualidade
         if(macdZeroCrossBull) rsiHardBuyMax  = 68.0;
         if(macdZeroCrossBear) rsiHardSellMin = 32.0;

         bool rsiHardBlockBuy  = (signal.signal == SIGNAL_BUY)  && (rsiVal > rsiHardBuyMax);
         bool rsiHardBlockSell = (signal.signal == SIGNAL_SELL) && (rsiVal < rsiHardSellMin);
         if(rsiHardBlockBuy || rsiHardBlockSell) {
            if(debugEhPermitido)
               Print(StringFormat("HARD_BLOCK_RSI_EXTREME: %s BLOQUEADO | RSI=%.1f",
                                  EnumToString(signal.signal), rsiVal));
            signal.signal  = SIGNAL_NONE;
            signal.reason += StringFormat("HARD_BLOCK_RSI(%.1f);", rsiVal);
            if(isManageCall) cachedManageSignal = signal;
            return signal;
         }

         // ============================================================
         // CAMADA 2 — Gates por REGIME (com bypass MACD restrito)
         // Bypass MACD só é válido quando bbPos E RSI estão em zona razoável
         // ============================================================

         // Bypass MACD clássico: crossover confirmado acima do zero
         bool macdBypassBull = macdValid && ArraySize(bufferMACD)>1 &&
                               bufferMACD[1] > 0 &&
                               bufferMACD[0] > bufferMACDSignal[0] &&
                               bufferMACD[1] <= bufferMACDSignal[1] &&
                               rsiVal  <= 60.0 &&
                               bbPos   <= 0.78;

         bool macdBypassBear = macdValid && ArraySize(bufferMACD)>1 &&
                               bufferMACD[1] < 0 &&
                               bufferMACD[0] < bufferMACDSignal[0] &&
                               bufferMACD[1] >= bufferMACDSignal[1] &&
                               rsiVal  >= 40.0 &&
                               bbPos   >= 0.22;

         // Zero-cross é bypass mais forte — independe do RSI e bbPos
         // PROTEÇÃO: zero-cross não bypass quando bbPos em zona extrema
         // (evitar situações como trade 03:35 onde preço estava em 86%)
         if(macdZeroCrossBull && bbPos > 0.75) macdZeroCrossBull = false;
         if(macdZeroCrossBear && bbPos < 0.25) macdZeroCrossBear = false;
         if(macdZeroCrossBull) macdBypassBull = true;
         if(macdZeroCrossBear) macdBypassBear = true;

         if(!isTrendContinuation) {
            // MODO REVERSÃO
            double rsiSellMin   = (assetConfig.category==CAT_METALS ||
                                   assetConfig.category==CAT_INDICES) ? 60.0 : 58.0;
            double rsiBuyMax    = (assetConfig.category==CAT_METALS ||
                                   assetConfig.category==CAT_INDICES) ? 40.0 : 42.0;
            double bbPosSellMin = 0.55;
            double bbPosBuyMax  = 0.45;

            if(adxGateVal > 40.0) {
               rsiSellMin  -= 5.0;  rsiBuyMax   += 5.0;
               bbPosSellMin-= 0.08; bbPosBuyMax += 0.08;
            }

            bool sellRejeitado = (signal.signal == SIGNAL_SELL) &&
                                 !macdBypassBear &&
                                 (rsiVal < rsiSellMin || bbPos < bbPosSellMin);
            bool buyRejeitado  = (signal.signal == SIGNAL_BUY) &&
                                 !macdBypassBull &&
                                 (rsiVal > rsiBuyMax || bbPos > bbPosBuyMax);

            if(sellRejeitado || buyRejeitado) {
               if(debugEhPermitido)
                  Print(StringFormat("GATE_RSI_BB [REVERSAO]: %s rejeitado | "
                                     "RSI=%.1f (max=%.1f) | bbPos=%.0f%% (max=%.0f%%)",
                                     EnumToString(signal.signal), rsiVal,
                                     signal.signal==SIGNAL_BUY ? rsiBuyMax : rsiSellMin,
                                     bbPos*100,
                                     signal.signal==SIGNAL_BUY ? bbPosBuyMax*100 : bbPosSellMin*100));
               signal.signal  = SIGNAL_NONE;
               signal.reason += StringFormat("GATE_RSI_BB_REVERSAO(RSI:%.1f|bbPos:%.0f%%);",
                                             rsiVal, bbPos*100);
               if(isManageCall) cachedManageSignal = signal;
               return signal;
            }
         } else {
            // MODO TENDÊNCIA
            bool sellEmExtremoOposto = (signal.signal == SIGNAL_SELL) && (rsiVal > 72.0);
            bool buyEmExtremoOposto  = (signal.signal == SIGNAL_BUY)  && (rsiVal < 28.0);
            bool sellEmPullbackAlto  = (signal.signal == SIGNAL_SELL) && (bbPos > 0.85);
            bool buyEmPullbackBaixo  = (signal.signal == SIGNAL_BUY)  && (bbPos < 0.15);

            // FIX: BB extreme em tendência — de 90% para 80%
            // bbPos=86.2% passava com 90% — para GOLD 80% já é zona de risco real
            bool sellNaBBLower = (signal.signal == SIGNAL_SELL) && (bbPos < 0.20);
            bool buyNaBBUpper  = (signal.signal == SIGNAL_BUY)  && (bbPos > 0.80);
            if(sellNaBBLower || buyNaBBUpper) {
               double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);
               double o1 = iOpen (_Symbol, PERIOD_CURRENT, 1);
               bool velaConfirma = (sellNaBBLower && c1 < o1) || (buyNaBBUpper && c1 > o1);
               bool histConfirma = false;
               if(macdValid && ArraySize(bufferMACDHist)>1) {
                  double hMin = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                                 bufferATR[1] * 0.03 : 0.4; // FIX: 3% ATR (era 1%)
                  histConfirma = (sellNaBBLower && bufferMACDHist[1] < -hMin) ||
                                 (buyNaBBUpper  && bufferMACDHist[1] >  hMin);
               }
               if(!velaConfirma || !histConfirma) {
                  if(debugEhPermitido)
                     Print(StringFormat("GATE_BB_EXTREME [TENDENCIA]: %s rejeitado | "
                                        "bbPos=%.1f%% | vela=%s hist=%s",
                                        EnumToString(signal.signal), bbPos*100,
                                        velaConfirma?"OK":"FAIL", histConfirma?"OK":"FAIL"));
                  signal.signal  = SIGNAL_NONE;
                  signal.reason += StringFormat("GATE_BB_EXTREME(bbPos:%.0f%%);", bbPos*100);
                  if(isManageCall) cachedManageSignal = signal;
                  return signal;
               }
            }

            // FIX NOVO: gate MACD histograma mínimo para trend continuation
            // MACD hist=+0.109 com ATR=4.74 → ratio=2.3% < 3% mínimo → bloqueado
            // Impede entradas de tendência com momentum insuficiente
            double histMinTrend3 = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                                    bufferATR[1] * 0.03 : 0.5;
            bool macdHistFracoBuy  = (signal.signal == SIGNAL_BUY)  && macdValid &&
                                      ArraySize(bufferMACDHist)>1 &&
                                      bufferMACDHist[1] < histMinTrend3;
            bool macdHistFracoSell = (signal.signal == SIGNAL_SELL) && macdValid &&
                                      ArraySize(bufferMACDHist)>1 &&
                                      bufferMACDHist[1] > -histMinTrend3;
            if(macdHistFracoBuy || macdHistFracoSell) {
               if(debugEhPermitido)
                  Print(StringFormat("GATE_MACD_HIST_TREND: %s rejeitado | hist=%.3f min=%.3f",
                                     EnumToString(signal.signal),
                                     macdValid&&ArraySize(bufferMACDHist)>1?bufferMACDHist[1]:0,
                                     histMinTrend3));
               signal.signal  = SIGNAL_NONE;
               signal.reason += StringFormat("GATE_MACD_HIST_TREND(%.3f<%.3f);",
                                             macdValid&&ArraySize(bufferMACDHist)>1?
                                             MathAbs(bufferMACDHist[1]):0, histMinTrend3);
               if(isManageCall) cachedManageSignal = signal;
               return signal;
            }

            if(sellEmExtremoOposto || buyEmExtremoOposto ||
               sellEmPullbackAlto  || buyEmPullbackBaixo) {
               if(debugEhPermitido)
                  Print(StringFormat("GATE_RSI_BB [TENDENCIA]: %s rejeitado | "
                                     "RSI=%.1f | bbPos=%.0f%% | diDiff=%.1f",
                                     EnumToString(signal.signal), rsiVal, bbPos*100, diDiffGate));
               signal.signal  = SIGNAL_NONE;
               signal.reason += StringFormat("GATE_RSI_BB_TENDENCIA(RSI:%.1f|bbPos:%.0f%%);",
                                             rsiVal, bbPos*100);
               if(isManageCall) cachedManageSignal = signal;
               return signal;
            }
         }
      }

      // --- FILTRO ANTI-BOUNCE: também regime-aware ---
      {
         MqlRates rAB[]; ArraySetAsSeries(rAB, true);
         if(CopyRates(_Symbol, PERIOD_CURRENT, 1, 4, rAB) == 4) {
            int bullCount = 0, bearCount = 0;
            for(int i = 0; i < 3; i++) {
               if(rAB[i].close > rAB[i].open) bullCount++;
               else if(rAB[i].close < rAB[i].open) bearCount++;
            }
            bool antiBounce = (signal.signal == SIGNAL_SELL && bullCount >= 2) ||
                              (signal.signal == SIGNAL_BUY  && bearCount >= 2);

            if(antiBounce) {
               // TENDÊNCIA FORTE: pullbacks de 2-3 velas são normais — não bloquear
               // Apenas bloquear se NÃO é continuação de tendência confirmada
               bool excecaoTrend = isTrendContinuation;
               // ADX muito alto (> 45) também é exceção
               bool excecaoADX   = adxValid && ArraySize(bufferADX)>0 && bufferADX[0] > 45.0;

               if(!excecaoTrend && !excecaoADX) {
                  int cnt = (signal.signal==SIGNAL_SELL) ? bullCount : bearCount;
                  if(debugEhPermitido)
                     Print(StringFormat("GATE_ANTI_BOUNCE: %s rejeitado | %d/3 velas contrarias | regime=%s",
                                        EnumToString(signal.signal), cnt,
                                        EnumToString(currentRegime)));
                  signal.signal  = SIGNAL_NONE;
                  signal.reason += StringFormat("GATE_ANTI_BOUNCE(%d/3);", cnt);
                  if(isManageCall) cachedManageSignal = signal;
                  return signal;
               } else {
                  if(debugEhPermitido)
                     Print(StringFormat("GATE_ANTI_BOUNCE: %s PERMITIDO (tendencia forte) | "
                                        "diDiff=%.1f | regime=%s",
                                        EnumToString(signal.signal), diDiffGate,
                                        EnumToString(currentRegime)));
               }
            }
         }
      }
   }
   // ========== FIM GATES DE QUALIDADE ==========

   // ========== 17. FILTRO MONTE CARLO ==========
   if(InpUseMonteCarloWeight && signal.signal!=SIGNAL_NONE) {
      double atr=(atrValid&&ArraySize(bufferATR)>0)?bufferATR[0]:0;
      if(atr>0) {
         double entry  =(signal.signal==SIGNAL_BUY)?
                         SymbolInfoDouble(_Symbol,SYMBOL_ASK):
                         SymbolInfoDouble(_Symbol,SYMBOL_BID);
         double point  = SymbolInfoDouble(_Symbol,SYMBOL_POINT);
         double slPrice=(signal.signal==SIGNAL_BUY)?entry-signal.suggestedSL*point:
                                                     entry+signal.suggestedSL*point;
         double tpPrice=(signal.signal==SIGNAL_BUY)?entry+signal.suggestedTP*point:
                                                     entry-signal.suggestedTP*point;
         static double           cProb=0.5,cEntry=0.0,cSL=0.0,cTP=0.0;
         static datetime         cTime=0;
         static ENUM_SIGNAL_TYPE cSig=SIGNAL_NONE;
         bool inv=(MathAbs(entry-cEntry)>point*5)||(MathAbs(slPrice-cSL)>point*2)||
                  (MathAbs(tpPrice-cTP)>point*2)||(signal.signal!=cSig)||(TimeCurrent()-cTime>=5);
         double prob;
         if(inv) {
            prob=MonteCarloProbability(entry,slPrice,tpPrice,atr,InpMonteCarloSimulations);
            cProb=prob; cEntry=entry; cSL=slPrice; cTP=tpPrice;
            cTime=TimeCurrent(); cSig=signal.signal;
         } else prob=cProb;

         // FIX T1: Em trend continuation, aceitar probabilidade ligeiramente menor
         double minProb = InpMonteCarloMinProb;
         if(continuationBuy || continuationSell) minProb = InpMonteCarloMinProb * 0.9;

         if(prob < minProb) {
            signal.signal=SIGNAL_NONE;
            signal.reason+="MONTE_CARLO_REJEITADO(prob="+DoubleToString(prob,2)+");";
         } else {
            signal.reason+="MONTE_CARLO_APROVADO(prob="+DoubleToString(prob,2)+");";
         }
      }
   }

   // ========== 18. GATE DE QUALIDADE DA CONFIANÇA ==========
   // [R03] Até a v3.2.2 signal.confidence não controlava absolutamente nada:
   // era buyPct/100 (na prática 0.15-0.45) e o único ponto que o LIA era
   // CalculateRiskParameters, com "if(confidence > 0.8)" — um limiar que nunca
   // era alcançado. Consequência: todos os ajustes de confiança do EA
   // (boost VWAP+MACD 1.20, ST+MTF 1.10, penalidades 0.92/0.90/0.85/0.80/
   // 0.75/0.70/0.50) eram aritmética descartada.
   //
   // Agora a razão confidence/confidenceBase mede quanto os boosts e as
   // penalidades acumuladas moveram a qualidade do setup, numa escala
   // independente do valor absoluto de buyPct. Abaixo do piso, o sinal é
   // descartado: duas penalidades moderadas ainda passam (0.80*0.75=0.60),
   // três não (0.80*0.75*0.70=0.42).
   if(signal.signal != SIGNAL_NONE &&
      InpConfidenceDecayFloor > 0.0 && signal.confidenceBase > 0.0) {

      double qualityRatio = signal.confidence / signal.confidenceBase;

      if(qualityRatio < InpConfidenceDecayFloor) {
         signal.signal  = SIGNAL_NONE;
         signal.reason += StringFormat("CONFIANCA_DEGRADADA(%.2f<%.2f);",
                                       qualityRatio, InpConfidenceDecayFloor);
         if(debugEhPermitido)
            Print("GATE_CONFIANCA: sinal descartado | ratio=",
                  DoubleToString(qualityRatio,2),
                  " < piso=", DoubleToString(InpConfidenceDecayFloor,2));
      } else {
         signal.reason += StringFormat("QUALIDADE(%.2f);", qualityRatio);
      }
   }

   if(isManageCall) cachedManageSignal=signal;
   return signal;
}

//+------------------------------------------------------------------+
//| FUNÇÕES AUXILIARES PARA GERAÇÃO DE SINAIS                       |
//+------------------------------------------------------------------+
bool VerifyCriticalIndicators() {
// Indicadores críticos para tomada de decisão
    string criticalIndicators[] = {"RSI", "MACD", "ADX", "MA9", "MA21", "ATR"};

    for(int i = 0; i < ArraySize(criticalIndicators); i++) {
        if(!IsIndicatorValid(criticalIndicators[i])) {
            if(debugEhPermitido) Print("Indicador crítico falhou: ", criticalIndicators[i]);
            return false;
        }
    }
    return true;
}

// ============================================================
// NOVA FUNÇÃO AUXILIAR — IsBuyExhausted()
// Versão simétrica para BUY acima da BB Upper
// ============================================================
bool IsBuyExhausted() {
    if(!bbValid || !rsiValid || !atrValid) return false;
    if(ArraySize(bufferBBUpper)  == 0) return false;
    if(ArraySize(bufferBBLower)  == 0) return false;
    if(ArraySize(bufferBBMiddle) == 0) return false;
    if(ArraySize(bufferRSI)      == 0) return false;
    if(ArraySize(bufferATR)      == 0 || bufferATR[0] <= 0) return false;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double atr   = bufferATR[0];
    double rsi   = bufferRSI[0];

    bool aboveBBUpper = (bid > bufferBBUpper[0]);
    bool nearBBUpper  = (bid > bufferBBUpper[0] - atr * 0.5);

    if(!nearBBUpper) return false;

    bool rsiDangerous = (rsi > 58.0);

    bool rsiDropping = false;
    if(ArraySize(bufferRSI) > 3) {
        double rsiMax3 = MathMax(bufferRSI[1], MathMax(bufferRSI[2], bufferRSI[3]));
        rsiDropping = (rsi < rsiMax3 && rsiMax3 > 60.0);
    }

    int consecutiveAboveBB = 0;
    for(int k = 1; k <= 4; k++) {
        if(ArraySize(bufferBBUpper) > k &&
           iClose(_Symbol, PERIOD_CURRENT, k) > bufferBBUpper[k])
            consecutiveAboveBB++;
        else
            break;
    }
    bool extendedAboveBB = (consecutiveAboveBB >= 2);

    double hh20 = iHigh(_Symbol, PERIOD_CURRENT, 0);
    double ll20 = iLow(_Symbol,  PERIOD_CURRENT, 0);
    for(int k = 1; k < 20; k++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, k);
        double l = iLow(_Symbol,  PERIOD_CURRENT, k);
        if(h > hh20) hh20 = h;
        if(l < ll20) ll20 = l;
    }
    double amplitudeFactor = (atr > 0) ? (hh20 - ll20) / atr : 0;
    bool moderateExhaustion = (amplitudeFactor >= 3.0);
    bool severeExhaustion   = (amplitudeFactor >= 5.0);

    bool macdEsgotando = false;
    if(macdValid && ArraySize(bufferMACDHist) > 2) {
        bool histNarrowing = (bufferMACDHist[0] > 0 &&
                              MathAbs(bufferMACDHist[0]) < MathAbs(bufferMACDHist[1]));
        macdEsgotando = histNarrowing;
    }

    if(aboveBBUpper && rsiDangerous && extendedAboveBB)   return true;
    if(aboveBBUpper && rsiDangerous && severeExhaustion)   return true;
    if(nearBBUpper  && rsi > 62.0 && moderateExhaustion)   return true;
    if(nearBBUpper  && rsiDropping)                        return true;
    if(nearBBUpper  && rsiDangerous && macdEsgotando)      return true;

    return false;
}

//+------------------------------------------------------------------+
//| Verifica se uma divergência bearish ainda é válida              |
//| Uma divergência bearish se torna inválida quando:               |
//|  - O preço já caiu significativamente desde o topo               |
//|  - O preço está em bounce (rebote) dentro da queda              |
//|  - A queda já foi "descarregada" (oversold + BB inferior)        |
//+------------------------------------------------------------------+
bool IsBearishDivergenceStillValid() {
    if(!rsiValid || ArraySize(bufferRSI) == 0) return true; // assume válida por segurança
    if(!atrValid || ArraySize(bufferATR) == 0 || bufferATR[0] <= 0) return true;
    if(!bbValid  || ArraySize(bufferBBLower) == 0) return true;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double atr   = bufferATR[0];
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    // ── Condição A: Preço em zona de fundo da BB ─────────────────────
    // Se o preço já chegou na zona inferior das BB, a queda "chegou"
    // ao alvo e a divergência foi consumida
    double bbRange    = bufferBBUpper[0] - bufferBBLower[0];
    double bbPosition = (bbRange > 0) ?
                         (bid - bufferBBLower[0]) / bbRange : 0.5;
    bool priceAtBottom = (bbPosition <= 0.30); // 30% inferior da BB

    // ── Condição B: Bounce ativo (preço subindo nas últimas velas) ────
    // Se as últimas 3 velas mostram recuperação, o bounce está em curso
    double c0 = iClose(_Symbol, PERIOD_CURRENT, 0);
    double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);
    double c2 = iClose(_Symbol, PERIOD_CURRENT, 2);
    double c3 = iClose(_Symbol, PERIOD_CURRENT, 3);

    bool bounceActive = false;

    // Bounce de curto prazo: 2 velas consecutivas subindo
    if(c0 > c1 && c1 > c2) bounceActive = true;

    // Bounce significativo: movimento > 0.5×ATR nas últimas 3 velas
    double movBounce3 = c0 - c3;
    if(atr > 0 && movBounce3 > atr * 0.5) bounceActive = true;

    // ── Condição C: RSI saindo de oversold ───────────────────────────
    // Se o RSI está subindo a partir de zona oversold, a queda esgotou
    double rsi0 = bufferRSI[0];
    double rsi1 = (ArraySize(bufferRSI) > 1) ? bufferRSI[1] : rsi0;
    bool rsiBouncingFromOversold = (rsi1 < 40.0 && rsi0 > rsi1 && rsi0 < 55.0);

    // ── Condição D: Queda excessiva (amplitude > 5×ATR) ──────────────
    // Se o mercado já caiu muito, a divergência bearish é "velha"
    double hh30 = iHigh(_Symbol, PERIOD_CURRENT, 0);
    double ll30 = iLow(_Symbol,  PERIOD_CURRENT, 0);
    for(int k = 1; k < 30; k++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, k);
        double l = iLow(_Symbol,  PERIOD_CURRENT, k);
        if(h > hh30) hh30 = h;
        if(l < ll30) ll30 = l;
    }
    double ampFactor = (hh30 - ll30) / atr;
    bool excessiveDrop = (ampFactor >= 5.0);

    // Movimento de queda: close29 > close0
    double close29 = iClose(_Symbol, PERIOD_CURRENT, 29);
    bool wasDropMovement = (close29 > c0);

    // ── Decisão: divergência inválida se 2+ condições ─────────────────
    // A divergência bearish foi "consumida" pela queda e agora há bounce
    int invalidScore = (priceAtBottom              ? 1 : 0) +
                       (bounceActive               ? 1 : 0) +
                       (rsiBouncingFromOversold     ? 1 : 0) +
                       (excessiveDrop && wasDropMovement ? 1 : 0);

    bool isInvalid = (invalidScore >= 2);

    if(isInvalid && debugEhPermitido) {
        static datetime lastDivLog = 0;
        if(TimeCurrent() - lastDivLog > 60) {
            lastDivLog = TimeCurrent();
            Print("DIVERGENCIA_BEARISH: Invalidada (score=", invalidScore, "/4) | ",
                  "AtBottom=", priceAtBottom          ? "S" : "N",
                  " Bounce=",  bounceActive            ? "S" : "N",
                  " RSIbounce=",rsiBouncingFromOversold ? "S" : "N",
                  " ExcDrop=", (excessiveDrop && wasDropMovement) ? "S" : "N",
                  " | BB_pos=", DoubleToString(bbPosition*100,0), "%",
                  " | mov3v=",  DoubleToString(movBounce3/atr,1), "×ATR");
        }
    }

    return !isInvalid; // retorna TRUE se ainda válida
}

//+------------------------------------------------------------------+
//| Versão simétrica para divergência bullish                       |
//+------------------------------------------------------------------+
bool IsBullishDivergenceStillValid() {
    if(!rsiValid || ArraySize(bufferRSI) == 0) return true;
    if(!atrValid || ArraySize(bufferATR) == 0 || bufferATR[0] <= 0) return true;
    if(!bbValid  || ArraySize(bufferBBUpper) == 0) return true;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double atr   = bufferATR[0];

    double bbRange    = bufferBBUpper[0] - bufferBBLower[0];
    double bbPosition = (bbRange > 0) ?
                         (bid - bufferBBLower[0]) / bbRange : 0.5;
    bool priceAtTop = (bbPosition >= 0.70);

    double c0 = iClose(_Symbol, PERIOD_CURRENT, 0);
    double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);
    double c2 = iClose(_Symbol, PERIOD_CURRENT, 2);
    double c3 = iClose(_Symbol, PERIOD_CURRENT, 3);

    bool dropActive = false;
    if(c0 < c1 && c1 < c2) dropActive = true;
    double movDrop3 = c3 - c0;
    if(atr > 0 && movDrop3 > atr * 0.5) dropActive = true;

    double rsi0 = bufferRSI[0];
    double rsi1 = (ArraySize(bufferRSI) > 1) ? bufferRSI[1] : rsi0;
    bool rsiDropFromOverbought = (rsi1 > 60.0 && rsi0 < rsi1 && rsi0 > 45.0);

    double hh30 = iHigh(_Symbol, PERIOD_CURRENT, 0);
    double ll30 = iLow(_Symbol,  PERIOD_CURRENT, 0);
    for(int k = 1; k < 30; k++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, k);
        double l = iLow(_Symbol,  PERIOD_CURRENT, k);
        if(h > hh30) hh30 = h;
        if(l < ll30) ll30 = l;
    }
    double ampFactor  = (hh30 - ll30) / atr;
    double close29    = iClose(_Symbol, PERIOD_CURRENT, 29);
    bool wasRiseMovement = (close29 < c0);

    int invalidScore = (priceAtTop                             ? 1 : 0) +
                       (dropActive                             ? 1 : 0) +
                       (rsiDropFromOverbought                  ? 1 : 0) +
                       (ampFactor >= 5.0 && wasRiseMovement    ? 1 : 0);

    bool isInvalid = (invalidScore >= 2);

    if(isInvalid && debugEhPermitido) {
        static datetime lastDivLog2 = 0;
        if(TimeCurrent() - lastDivLog2 > 60) {
            lastDivLog2 = TimeCurrent();
            Print("DIVERGENCIA_BULLISH: Invalidada (score=", invalidScore, "/4) | ",
                  "AtTop=",  priceAtTop           ? "S" : "N",
                  " Drop=",  dropActive           ? "S" : "N",
                  " RSIdrop=",rsiDropFromOverbought? "S" : "N",
                  " ExcRise=",(ampFactor>=5.0 && wasRiseMovement)? "S":"N");
        }
    }

    return !isInvalid;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool CheckDataQuality() {
    MqlRates rates[];
    ArraySetAsSeries(rates, true);

    int barsNeeded = MathMax(InpMA200Period, 100);
    if(CopyRates(_Symbol, PERIOD_CURRENT, 0, barsNeeded, rates) < barsNeeded) {
        if(debugEhPermitido) Print("Dados históricos insuficientes");
        return false;
    }

    int gaps = 0;
    for(int i = 1; i < barsNeeded; i++) {
        // CORRIGIDO: proteção contra close == 0 antes da divisão
        if(rates[i-1].close > 0 &&
           MathAbs(rates[i].close - rates[i-1].close) / rates[i-1].close > 0.05)
            gaps++;
    }

    if(gaps > barsNeeded * 0.1) {
        if(debugEhPermitido) Print("Muitos gaps de preço: ", gaps);
        return false;
    }

    return true;
}

//+------------------------------------------------------------------+
//| Retorna o timeframe superior para cálculo de FVG                |
//+------------------------------------------------------------------+
ENUM_TIMEFRAMES GetHigherTFForFVG(ENUM_TIMEFRAMES currentTF) {
    switch(currentTF) {
    case PERIOD_M1:
        return PERIOD_M5;
    case PERIOD_M2:
        return PERIOD_M10;
    case PERIOD_M3:
        return PERIOD_M15;
    case PERIOD_M4:
        return PERIOD_M15;
    case PERIOD_M5:
        return PERIOD_M15;
    case PERIOD_M6:
        return PERIOD_M30;
    case PERIOD_M10:
        return PERIOD_H1;
    case PERIOD_M12:
        return PERIOD_H1;
    case PERIOD_M15:
        return PERIOD_H1;
    case PERIOD_M20:
        return PERIOD_H2;
    case PERIOD_M30:
        return PERIOD_H2;
    case PERIOD_H1:
        return PERIOD_H4;
    case PERIOD_H2:
        return PERIOD_H8;
    case PERIOD_H3:
        return PERIOD_H12;
    case PERIOD_H4:
        return PERIOD_D1;
    case PERIOD_H6:
        return PERIOD_D1;
    case PERIOD_H8:
        return PERIOD_D1;
    case PERIOD_H12:
        return PERIOD_W1;
    case PERIOD_D1:
        return PERIOD_W1;
    case PERIOD_W1:
        return PERIOD_MN1;
    default:
        return PERIOD_H1;
    }
}

//+------------------------------------------------------------------+
//| VERIFICAR SE O REGIME É FAVORÁVEL PARA TRADING                   |
//+------------------------------------------------------------------+
bool IsRegimeFavorableForTrading(ENUM_MARKET_REGIME regime) {
    switch(regime) {
    case REGIME_TRENDING_UP:
    case REGIME_TRENDING_DOWN:
        return true;
    case REGIME_RANGING:
    case REGIME_VOLATILE:
    case REGIME_UNKNOWN:
        return false;
    }
    return false;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
// [R25] Conversão de pips UNIFICADA em g_pipFactor (calculado no OnInit a
// partir de SYMBOL_DIGITS). Antes IsSpreadAcceptable() derivava pips de
// SYMBOL_DIGITS por conta própria enquanto CheckSpread() usava g_pipFactor;
// para dígitos fora de {2,3,4,5} as duas divergiam (÷10 contra ÷1) e o mesmo
// spread era aceito ou rejeitado dependendo de qual função fosse consultada.
double GetSpreadPips() {
    long spreadPoints = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
    if(spreadPoints <= 0) return 0.0;   // spread indisponível → não bloqueia
    return (double)spreadPoints / (double)MathMax(g_pipFactor, 1);
}

// [R14] Limite efetivo de spread. Com allowBreakoutMomentum=true aplica o
// multiplicador do BM (e o extra de 1.5x para metais/cripto). Na v3.2.2 essa
// regra vivia dentro de GenerateWeightedSignal e era inalcançável, porque o
// OnTick já havia retornado no CheckSpread() padrão.
double GetMaxSpreadPips(bool allowBreakoutMomentum) {
    double limit = assetConfig.spreadMax;
    if(allowBreakoutMomentum) {
        limit *= InpBMSpreadMultiplier;
        if(assetConfig.category == CAT_METALS || assetConfig.category == CAT_CRYPTO)
            limit *= 1.5;
    }
    return limit;
}

bool IsSpreadAcceptable(bool allowBreakoutMomentum) {
    long spreadPoints = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
    if(spreadPoints <= 0) {
        // Spread indisponível (símbolo sem cotação no momento): não é motivo
        // para bloquear, as demais validações seguem.
        static datetime lastZeroLog = 0;
        if(debugEhPermitido && TimeCurrent() - lastZeroLog > 300) {
            lastZeroLog = TimeCurrent();
            Print("AVISO: Spread inválido ou zero. Assumindo aceitável para continuar.");
        }
        return true;
    }

    double spreadPips = GetSpreadPips();
    double maxPips    = GetMaxSpreadPips(allowBreakoutMomentum);

    static uint lastLog = 0;
    if(GetTickCount() - lastLog > 5000) { // Log a cada 5 segundos
        lastLog = GetTickCount();
        if(debugEhPermitido) Print("SPREAD VERIFICADO: ", _Symbol,
                                   " | Pontos=", spreadPoints,
                                   " | pipFactor=", g_pipFactor,
                                   " | Pips=", DoubleToString(spreadPips, 1),
                                   " | Limite=", DoubleToString(maxPips, 1), " pips",
                                   allowBreakoutMomentum ? " [BM]" : "");
    }

    return spreadPips <= maxPips;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
double AdjustWeightByRegime(double baseWeight, string indicatorName) {
    double adjustedWeight = baseWeight;

    switch(currentRegime) {
        case REGIME_TRENDING_UP:
        case REGIME_TRENDING_DOWN:
            if(indicatorName == "ADX" || indicatorName == "MA" || indicatorName == "MULTI_TREND")
                adjustedWeight *= 1.3;
            if(indicatorName == "BB")
                adjustedWeight *= 0.5;
            // [CORRIGIDO] SMC forte em tendência (market structure + order blocks muito úteis)
            if(indicatorName == "SMART_MONEY")
                adjustedWeight *= 1.4;
            break;

        case REGIME_RANGING:
            if(indicatorName == "RSI" || indicatorName == "STOCH" ||
               indicatorName == "CCI" || indicatorName == "WILLIAMS")
                adjustedWeight *= 1.5;
            if(indicatorName == "ADX" || indicatorName == "MA")
                adjustedWeight *= 0.6;
            // [CORRIGIDO] Em ranging, SMC tem menos relevância estrutural
            // mas liquidity grabs são muito úteis nas bordas do range
            if(indicatorName == "SMART_MONEY")
                adjustedWeight *= 0.7;
            break;

        case REGIME_VOLATILE:
            adjustedWeight *= 0.7;
            // [CORRIGIDO] Em alta volatilidade, SMC (especialmente liquidity grabs)
            // podem ser mais frequentes mas menos confiáveis
            if(indicatorName == "SMART_MONEY")
                adjustedWeight *= 0.6;
            break;
    }

    return adjustedWeight;
}

bool DetectH4LiquiditySweep(bool &isBullish, double &sweepLevel, double &targetLevel) {
    isBullish   = false;
    sweepLevel  = 0.0;
    targetLevel = 0.0;

    MqlRates h4[];
    ArraySetAsSeries(h4, true);
    if(CopyRates(_Symbol, PERIOD_H4, 0, 5, h4) < 5) return false;

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atrH4 = 0.0;

    // FIX #6: Usar handle global em vez de criar/liberar a cada chamada
    
    if(handleATR_H4_Global == INVALID_HANDLE) {
        handleATR_H4_Global = iATR(_Symbol, PERIOD_H4, 14);
    }

    if(handleATR_H4_Global != INVALID_HANDLE) {
        double atrBuf[1];
        if(CopyBuffer(handleATR_H4_Global, 0, 1, 1, atrBuf) == 1)
            atrH4 = atrBuf[0];
    }
    if(atrH4 <= 0) atrH4 = point * 100;

    // SSL Sweep (bullish): h4[1] fez low abaixo de h4[2].low MAS fechou acima
    if(h4[1].low < h4[2].low && h4[1].close > h4[2].low) {
        double sweepSize = (h4[2].low - h4[1].low);
        if(sweepSize < atrH4 * 0.15) return false;

        isBullish  = true;
        sweepLevel = h4[2].low;

        for(int i = 2; i < 5; i++) {
            if(h4[i].high > h4[1].close) {
                targetLevel = h4[i].high;
                break;
            }
        }
        if(targetLevel == 0) targetLevel = h4[2].high;

        if(debugEhPermitido)
            Print("H4 SSL SWEEP detectado | Nível=",
                  DoubleToString(sweepLevel, _Digits),
                  " Sweep=", DoubleToString(sweepSize/point, 1), "pts",
                  " Target=", DoubleToString(targetLevel, _Digits));
        return true;
    }

    // BSL Sweep (bearish): h4[1] fez high acima de h4[2].high MAS fechou abaixo
    if(h4[1].high > h4[2].high && h4[1].close < h4[2].high) {
        double sweepSize = (h4[1].high - h4[2].high);
        if(sweepSize < atrH4 * 0.15) return false;

        isBullish  = false;
        sweepLevel = h4[2].high;

        for(int i = 2; i < 5; i++) {
            if(h4[i].low < h4[1].close) {
                targetLevel = h4[i].low;
                break;
            }
        }
        if(targetLevel == 0) targetLevel = h4[2].low;

        if(debugEhPermitido)
            Print("H4 BSL SWEEP detectado | Nível=",
                  DoubleToString(sweepLevel, _Digits),
                  " Sweep=", DoubleToString(sweepSize/point, 1), "pts",
                  " Target=", DoubleToString(targetLevel, _Digits));
        return true;
    }

    return false;
}

// ============================================================
// FIX #7 — DetectHarmonicPattern
// Corrige verificação de alternância de topos/fundos
// ============================================================
int DetectHarmonicPattern() {
    if(ArraySize(swingPoints) < 5) return 0;

    // [R07] Ordem cronológica corrigida. DetectSwingPoints preenche o array do
    // candle mais RECENTE para o mais antigo, logo swingPoints[0] é o swing
    // mais novo e swingPoints[total-1] o mais velho. O código anterior fazia
    // X = swingPoints[total-5] ... D = swingPoints[total-1], ou seja, lia o
    // padrão de trás para frente: o ponto D (o mais recente por definição)
    // era o swing MAIS ANTIGO de todos. Nenhum Gartley/Bat/Butterfly/Crab
    // legítimo podia ser reconhecido, e os que passavam eram falsos.
    // Correto: X é o mais antigo dos 5 (índice 4) e D o mais recente (índice 0).
    //
    // Também coletamos apenas swings ALTERNADOS (topo/fundo/topo/...), porque
    // DetectSwingPoints pode emitir dois topos seguidos e o teste de
    // alternância abaixo descartaria o padrão sem necessidade.
    SwingPoint alt[];
    ArrayResize(alt, 0);
    for(int i = 0; i < ArraySize(swingPoints) && ArraySize(alt) < 5; i++) {
        int n = ArraySize(alt);
        if(n == 0 || swingPoints[i].isHigh != alt[n-1].isHigh) {
            ArrayResize(alt, n + 1);
            alt[n] = swingPoints[i];
        }
    }
    if(ArraySize(alt) < 5) return 0;

    double X = alt[4].price;   // mais antigo
    double A = alt[3].price;
    double B = alt[2].price;
    double C = alt[1].price;
    double D = alt[0].price;   // mais recente

    bool isHighX = alt[4].isHigh;
    bool isHighA = alt[3].isHigh;
    bool isHighB = alt[2].isHigh;
    bool isHighC = alt[1].isHigh;
    bool isHighD = alt[0].isHigh;

    bool isBullish = (!isHighX && isHighA && !isHighB && isHighC && !isHighD);
    bool isBearish = ( isHighX && !isHighA && isHighB && !isHighC && isHighD);
    if(!isBullish && !isBearish) return 0;

    double XA = MathAbs(A - X);
    double AB = MathAbs(B - A);
    double BC = MathAbs(C - B);
    double CD = MathAbs(D - C);
    if(XA <= 0 || AB <= 0 || BC <= 0) return 0;

    double retraceAB = AB / XA;          // B retrace de XA
    double retraceBC = BC / AB;          // C retrace de AB
    double retraceCD = CD / BC;          // D extensão de BC
    // FIX HARMÔNICO CRÍTICO: fórmula do ponto D corrigida
    // D é retracement de XA medido A PARTIR DE A (não de X)
    // Correto: retraceXAD = MathAbs(A - D) / XA
    // O código anterior usava (D - X) / XA que resulta em ~0.214 para Gartley
    // quando deveria ser ~0.786 — Gartley NUNCA era detectado
    double retraceXAD = MathAbs(A - D) / XA;  // FIX: fórmula correta

    double tol = InpHarmonicTolerance;

    // ── GARTLEY (Harold McKinley Gartley, 1935) ────────────────────
    // AB = 61.8% de XA; D = 78.6% de XA from A
    // BC = 38.2%-88.6% de AB; CD = 127.2%-161.8% de BC
    bool gartley =
        MathAbs(retraceAB  - 0.618) <= tol &&
        (MathAbs(retraceBC - 0.382) <= tol || MathAbs(retraceBC - 0.886) <= tol) &&
        (MathAbs(retraceCD - 1.272) <= tol || MathAbs(retraceCD - 1.618) <= tol) &&
        MathAbs(retraceXAD - 0.786) <= tol;  // FIX: retraceXAD em vez de projecaoD

    // ── BAT (Scott Carney, 2001) ────────────────────────────────────
    // AB = 38.2%-50% de XA; D = 88.6% de XA from A
    // BC = 38.2%-88.6% de AB; CD = 161.8%-261.8% de BC
    bool bat =
        (MathAbs(retraceAB - 0.382) <= tol || MathAbs(retraceAB - 0.500) <= tol) &&
        (MathAbs(retraceBC - 0.382) <= tol || MathAbs(retraceBC - 0.886) <= tol) &&
        (MathAbs(retraceCD - 1.618) <= tol || MathAbs(retraceCD - 2.618) <= tol) &&
        MathAbs(retraceXAD - 0.886) <= tol;

    // ── BUTTERFLY (Bryce Gilmore) ───────────────────────────────────
    // AB = 78.6% de XA; D = 127.2% ou 161.8% de XA (extensão — D além de X)
    // BC = 38.2%-88.6% de AB; CD = 161.8%-224% de BC
    bool butterfly =
        MathAbs(retraceAB - 0.786) <= tol &&
        (MathAbs(retraceBC - 0.382) <= tol || MathAbs(retraceBC - 0.886) <= tol) &&
        (MathAbs(retraceCD - 1.618) <= tol || MathAbs(retraceCD - 2.240) <= tol) &&
        (MathAbs(retraceXAD - 1.272) <= tol || MathAbs(retraceXAD - 1.618) <= tol);

    // ── CRAB (Scott Carney, 2000) ───────────────────────────────────
    // AB = 38.2%-61.8% de XA; D = 161.8% de XA (extensão profunda)
    // BC = 38.2%-88.6% de AB; CD = 224%-361.8% de BC
    bool crab =
        (MathAbs(retraceAB - 0.382) <= tol || MathAbs(retraceAB - 0.618) <= tol) &&
        (MathAbs(retraceBC - 0.382) <= tol || MathAbs(retraceBC - 0.886) <= tol) &&
        (MathAbs(retraceCD - 2.240) <= tol || MathAbs(retraceCD - 3.618) <= tol) &&
        MathAbs(retraceXAD - 1.618) <= tol;

    // Determinar padrão detectado (prioridade: Gartley > Bat > Butterfly > Crab)
    bool detected = (gartley || bat || butterfly || crab);
    if(!detected) return 0;

    string patternName = gartley ? "GARTLEY" : bat ? "BAT" : butterfly ? "BUTTERFLY" : "CRAB";
    if(debugEhPermitido) {
        static datetime lastHarmLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastHarmLog) {
            lastHarmLog = cc;
            Print(StringFormat("HARMONIC %s %s | AB=%.3f BC=%.3f CD=%.3f XAD=%.3f | D=%.5f",
                               patternName, isBullish?"BULLISH":"BEARISH",
                               retraceAB, retraceBC, retraceCD, retraceXAD, D));
        }
    }

    if(isBullish) return  1;
    if(isBearish) return -1;
    return 0;
}

bool CheckM5ShiftAfterSweep(bool bullishSweep) {
    if(ArraySize(swingPoints) < 2) return false;
 
    double closedBar = iClose(_Symbol, PERIOD_CURRENT, 1);
 
    if(bullishSweep) {
        // Shift bullish: M5 fechou acima do último topo local M5
        for(int i = 0; i < ArraySize(swingPoints); i++) {
            if(swingPoints[i].isHigh && closedBar > swingPoints[i].price) {
                if(debugEhPermitido)
                    Print("M5 SHIFT BULLISH confirmado | Fechou acima de ",
                          DoubleToString(swingPoints[i].price, _Digits));
                return true;
            }
        }
    } else {
        // Shift bearish: M5 fechou abaixo do último fundo local M5
        for(int i = 0; i < ArraySize(swingPoints); i++) {
            if(!swingPoints[i].isHigh && closedBar < swingPoints[i].price) {
                if(debugEhPermitido)
                    Print("M5 SHIFT BEARISH confirmado | Fechou abaixo de ",
                          DoubleToString(swingPoints[i].price, _Digits));
                return true;
            }
        }
    }
    return false;
}

void GetFVGScoreContextual(double &fvgBuyScore, double &fvgSellScore,
                           bool h4SweepBullish, bool h4SweepBearish,
                           bool m5ShiftBullish, bool m5ShiftBearish) {
    fvgBuyScore  = 0.0;
    fvgSellScore = 0.0;

    if(!InpUseFVG || ArraySize(fvgZones) == 0) return;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    // FIX FVG-3: usar bufferATR[1] (barra fechada) em vez de [0] (barra viva)
    double atr   = (atrValid && ArraySize(bufferATR)>1) ? bufferATR[1] : point*10;

    for(int i = 0; i < ArraySize(fvgZones); i++) {
        // FIX FVG-3: incluir FVG_STATE_INVERTED (IFVGs) — antes eram completamente ignorados
        // IFVG = zona invertida que agora funciona como suporte/resistência oposto
        bool isActive = (fvgZones[i].state == FVG_STATE_NORMAL   ||
                         fvgZones[i].state == FVG_STATE_MITIGATED ||
                         fvgZones[i].state == FVG_STATE_INVERTED);
        if(!isActive) continue;

        bool inFVG   = (bid >= fvgZones[i].lower && bid <= fvgZones[i].upper);
        bool nearFVG = (MathAbs(bid - fvgZones[i].lower) <= atr * 0.5 ||
                        MathAbs(bid - fvgZones[i].upper) <= atr * 0.5);
        if(!inFVG && !nearFVG) continue;

        // Score base: IFVG tem score ligeiramente menor que FVG normal (menos confiável)
        double scoreMult = (fvgZones[i].state == FVG_STATE_INVERTED) ? 0.85 : 1.0;

        if(fvgZones[i].isBullish) {
            double score = (inFVG ? 0.6 : 0.4) * scoreMult;
            if(h4SweepBullish && m5ShiftBullish) {
                score = 1.0 * scoreMult;
                if(debugEhPermitido)
                    Print(fvgZones[i].state==FVG_STATE_INVERTED ? "IFVG" : "FVG",
                          " SETUP COMPLETO BULLISH | Score=", DoubleToString(score,2));
            } else if(m5ShiftBullish) score = MathMax(score, 0.75 * scoreMult);
            fvgBuyScore = MathMax(fvgBuyScore, score);
        } else {
            double score = (inFVG ? 0.6 : 0.4) * scoreMult;
            if(h4SweepBearish && m5ShiftBearish) {
                score = 1.0 * scoreMult;
                if(debugEhPermitido)
                    Print(fvgZones[i].state==FVG_STATE_INVERTED ? "IFVG" : "FVG",
                          " SETUP COMPLETO BEARISH | Score=", DoubleToString(score,2));
            } else if(m5ShiftBearish) score = MathMax(score, 0.75 * scoreMult);
            fvgSellScore = MathMax(fvgSellScore, score);
        }
    }
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool IsIndicatorRequiringConfirmation(string indicatorName) {
// Indicadores que requerem confirmação temporal
    string indicatorsRequiringConfirmation[] = {"MACD", "STOCH", "CCI", "WILLIAMS"};

    for(int i = 0; i < ArraySize(indicatorsRequiringConfirmation); i++) {
        if(indicatorName == indicatorsRequiringConfirmation[i])
            return true;
    }
    return false;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool CheckTimeConfirmation(string indicatorName) {
    int periodsToCheck = 2;

    if(indicatorName == "MACD") {
        if(!macdValid || ArraySize(bufferMACD) < periodsToCheck ||
                ArraySize(bufferMACDSignal) < periodsToCheck)
            return false;

        bool currentDirection = bufferMACD[0] > bufferMACDSignal[0];
        bool previousDirection = bufferMACD[1] > bufferMACDSignal[1];

        if(currentDirection != previousDirection) {
            // [R38] Antes isto reprovava de saída, cortando o peso pela metade.
            // Fazia sentido quando "MACD" era só o cruzamento da linha de sinal
            // (um indicador de confirmação). Agora o voto "MACD" agrega também
            // os recortes precoces — aceleração do histograma e cruzamento de
            // zero — que existem justamente para pegar a virada: exigir
            // persistência penalizaria o componente exatamente no momento em
            // que ele foi projetado para detectar.
            // A virada continua tendo que ser confirmada, mas pelo histograma
            // em BARRAS FECHADAS ([1] vs [2]) em vez de reprovada por definição.
            if(ArraySize(bufferMACDHist) < 3) return false;
            if(currentDirection) return (bufferMACDHist[1] > bufferMACDHist[2]);
            return (bufferMACDHist[1] < bufferMACDHist[2]);
        }

        if(ArraySize(bufferMACDHist) >= 2) {
            if(currentDirection && bufferMACDHist[0] < bufferMACDHist[1]) return false;
            if(!currentDirection && bufferMACDHist[0] > bufferMACDHist[1]) return false;
        }

        return true;
    }

// Implementação básica para outras indicações
    return true;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
double GetPatternReliability(ENUM_CANDLE_PATTERN pattern) {
    switch(pattern) {
    case PATTERN_ENGULFING_BULL:
    case PATTERN_ENGULFING_BEAR:
        return 0.85;
    case PATTERN_HAMMER:
    case PATTERN_SHOOTING_STAR:
        return 0.75;
    case PATTERN_MORNING_STAR:
    case PATTERN_EVENING_STAR:
        return 0.80;
    case PATTERN_DOJI:
        return 0.60;
    default:
        return 0.50;
    }
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool IsBullishPattern(ENUM_CANDLE_PATTERN pattern) {
    return (pattern == PATTERN_HAMMER ||
            pattern == PATTERN_ENGULFING_BULL ||
            pattern == PATTERN_MORNING_STAR);
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
bool IsBearishPattern(ENUM_CANDLE_PATTERN pattern) {
    return (pattern == PATTERN_SHOOTING_STAR ||
            pattern == PATTERN_ENGULFING_BEAR ||
            pattern == PATTERN_EVENING_STAR);
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
string GetPatternName(ENUM_CANDLE_PATTERN pattern) {
    switch(pattern) {
    case PATTERN_NONE:
        return "NONE";
    case PATTERN_DOJI:
        return "DOJI";
    case PATTERN_HAMMER:
        return "HAMMER";
    case PATTERN_SHOOTING_STAR:
        return "SHOOTING_STAR";
    case PATTERN_ENGULFING_BULL:
        return "ENGULFING_BULL";
    case PATTERN_ENGULFING_BEAR:
        return "ENGULFING_BEAR";
    case PATTERN_MORNING_STAR:
        return "MORNING_STAR";
    case PATTERN_EVENING_STAR:
        return "EVENING_STAR";
    default:
        return "UNKNOWN";
    }
}

//+------------------------------------------------------------------+
//| Detecta divergência de alta entre preço e RSI                   |
//+------------------------------------------------------------------+
bool CheckBullishDivergence() {
    if(!rsiValid || ArraySize(bufferRSI) < 50) return false;

    double priceLow1 = 0, priceLow2 = 0;
    double rsiLow1   = 0, rsiLow2   = 0;
    int    idx1 = -1,     idx2 = -1;

    // CORRIGIDO: limite 48 (não 50) — i+2 chegaria a 50, fora do array
    for(int i = 5; i < 48; i++) {
        double lo = iLow(_Symbol, PERIOD_CURRENT, i);
        if(lo < iLow(_Symbol, PERIOD_CURRENT, i - 1) &&
           lo < iLow(_Symbol, PERIOD_CURRENT, i + 1) &&
           lo < iLow(_Symbol, PERIOD_CURRENT, i - 2) &&
           lo < iLow(_Symbol, PERIOD_CURRENT, i + 2)) {
            if(idx1 == -1) {
                idx1      = i;
                priceLow1 = lo;
                rsiLow1   = bufferRSI[i];
            } else if(i > idx1 + 8) {
                idx2      = i;
                priceLow2 = lo;
                rsiLow2   = bufferRSI[i];
                break;
            }
        }
    }

    // [R05] Comparações corrigidas. O laço acima varre do candle mais recente
    // para o mais antigo, então idx1/priceLow1 é o fundo RECENTE e
    // idx2/priceLow2 o fundo ANTERIOR.
    // Divergência bullish regular = preço faz fundo MAIS BAIXO enquanto o RSI
    // faz fundo MAIS ALTO. O código anterior testava exatamente o inverso
    // (priceLow2 < priceLow1 && rsiLow2 > rsiLow1), que é divergência OCULTA —
    // sinal de continuação, não de reversão. Como esta flag multiplica o
    // buyPct por 1.5 e desarma vários bloqueios de exaustão, o efeito era
    // liberar entradas justamente na direção errada.
    if(idx1 > 0 && idx2 > 0       &&
       priceLow1 < priceLow2      &&   // fundo recente mais baixo
       rsiLow1   > rsiLow2        &&   // RSI recente mais alto
       rsiLow1   < 45             &&
       rsiLow2   < 45             &&
       ArraySize(bufferRSI) > 1   &&
       bufferRSI[0] > bufferRSI[1])
        return true;

    return false;
}

//+------------------------------------------------------------------+
//| Detecta divergência de baixa entre preço e RSI                  |
//+------------------------------------------------------------------+
bool CheckBearishDivergence() {
    if(!rsiValid || ArraySize(bufferRSI) < 50) return false;

    double priceHigh1 = 0, priceHigh2 = 0;
    double rsiHigh1   = 0, rsiHigh2   = 0;
    int    idx1 = -1,      idx2 = -1;

    // CORRIGIDO: limite 48 (não 50) — i+2 chegaria a 50, fora do array
    for(int i = 5; i < 48; i++) {
        double hi = iHigh(_Symbol, PERIOD_CURRENT, i);
        if(hi > iHigh(_Symbol, PERIOD_CURRENT, i - 1) &&
           hi > iHigh(_Symbol, PERIOD_CURRENT, i + 1) &&
           hi > iHigh(_Symbol, PERIOD_CURRENT, i - 2) &&
           hi > iHigh(_Symbol, PERIOD_CURRENT, i + 2)) {
            if(idx1 == -1) {
                idx1       = i;
                priceHigh1 = hi;
                rsiHigh1   = bufferRSI[i];
            } else if(i > idx1 + 8) {
                idx2       = i;
                priceHigh2 = hi;
                rsiHigh2   = bufferRSI[i];
                break;
            }
        }
    }

    // [R05] Simétrico ao bullish: idx1/priceHigh1 é o topo RECENTE.
    // Divergência bearish regular = preço faz topo MAIS ALTO enquanto o RSI
    // faz topo MAIS BAIXO.
    if(idx1 > 0 && idx2 > 0        &&
       priceHigh1 > priceHigh2      &&   // topo recente mais alto
       rsiHigh1   < rsiHigh2        &&   // RSI recente mais baixo
       rsiHigh1   > 55              &&
       rsiHigh2   > 55              &&
       ArraySize(bufferRSI) > 1     &&
       bufferRSI[0] < bufferRSI[1])
        return true;

    return false;
}

//+------------------------------------------------------------------+
//| Calcula um score de momentum normalizado entre 0 e 1            |
//+------------------------------------------------------------------+
double CalculateMomentumScore() {
    double momentum = 0.5;  // valor neutro
    int count = 0;

// 1. Inclinação das Médias Móveis (EMA9 e EMA21)
    if(ma9Valid && ma21Valid && ArraySize(bufferMA9) > 2 && ArraySize(bufferMA21) > 2) {
        double slope9  = (bufferMA9[0] - bufferMA9[2]) / 2.0;
        double slope21 = (bufferMA21[0] - bufferMA21[2]) / 2.0;
        double avgSlope = (slope9 + slope21) / 2.0;
        // Normaliza a inclinação (assume que uma variação de 0.1% é significativa)
        double normSlope = avgSlope / (iClose(_Symbol, PERIOD_CURRENT, 0) * 0.001);
        momentum += normSlope;
        count++;
    }

// 2. Histograma do MACD
    if(macdValid && ArraySize(bufferMACDHist) > 1) {
        double histMomentum = bufferMACDHist[0] - bufferMACDHist[1];
        // Normaliza (valores típicos entre -0.001 e 0.001 para forex)
        double normHist = histMomentum * 10000;
        momentum += normHist;
        count++;
    }

// 3. ROC do RSI
    if(rsiValid && ArraySize(bufferRSI) > 2) {
        double rsiROC = (bufferRSI[0] - bufferRSI[2]) / 2.0;
        momentum += rsiROC / 10.0;  // RSI varia de 0-100, então ROC/10 é razoável
        count++;
    }

// 4. Posição do preço em relação à MA200 (tendência de longo prazo)
    if(ma200Valid && ArraySize(bufferMA200) > 0) {
        double price = iClose(_Symbol, PERIOD_CURRENT, 0);
        double ma200 = bufferMA200[0];
        if(ma200 > 0) {
            double relPos = (price - ma200) / ma200;  // percentual
            momentum += relPos * 100;  // escala
            count++;
        }
    }

    if(count > 0)
        momentum /= (count + 1);  // +1 por causa do valor base 0.5
    else
        momentum = 0.5;

// Garante que o resultado esteja entre 0 e 1
    momentum = (momentum + 1.0) / 2.0;   // mapeia de [-1,1] para [0,1] aproximadamente
    return MathMax(0.0, MathMin(1.0, momentum));
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
double GetVolumeConfirmation() {
    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    int copied = CopyRates(_Symbol, PERIOD_CURRENT, 0, 20, rates);
    if(copied < 20) return 0.5;

    long currentVolume = rates[0].tick_volume;
    long sumVolume = 0;
    for(int i = 0; i < 20; i++)
        sumVolume += rates[i].tick_volume;
    double avgVolume = (double)sumVolume / 20.0;

    if(avgVolume == 0) return 0.5;

    double volRatio = (double)currentVolume / avgVolume;
    bool isBullish = rates[0].close > rates[0].open;
    bool isBearish = rates[0].close < rates[0].open;

// Volume extremamente alto (possível rompimento)
    if(volRatio > 2.5) {
        if(isBullish) return 0.95;
        if(isBearish) return 0.05;
        return 0.5;
    }
// Volume muito acima da média
    if(volRatio > 2.0) {
        if(isBullish) return 0.9;
        if(isBearish) return 0.1;
        return 0.5;
    }
// Volume acima da média
    if(volRatio > 1.5) {
        if(isBullish) return 0.8;
        if(isBearish) return 0.2;
        return 0.5;
    }
// Volume ligeiramente acima
    if(volRatio > 1.2) {
        if(isBullish) return 0.7;
        if(isBearish) return 0.3;
        return 0.5;
    }
// Volume normal (entre 0.8 e 1.2)
    if(volRatio > 0.8) {
        return 0.5;
    }
// Volume abaixo da média (fraco)
    return 0.4;   // confirmação fraca, independente da direção
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
double GetRegimeMultiplier(ENUM_MARKET_REGIME regime) {
    switch(regime) {
    case REGIME_TRENDING_UP:
    case REGIME_TRENDING_DOWN:
        return 1.2;
    case REGIME_RANGING:
        return 0.9;
    case REGIME_VOLATILE:
        return 0.7;
    default:
        return 1.0;
    }
}

//+------------------------------------------------------------------+
//| Confirmação Multi-Timeframe utilizando handle persistente        |
//+------------------------------------------------------------------+
bool CheckMTFConfirmation(bool buySignal, bool sellSignal) {
    if(!g_mtfConfirmEnabled)
        return true;
 
    // Recriar handles se inválidos ou expirados
    if(handleMA_MTF == INVALID_HANDLE || !g_mtfHandleValid) {
        if(TimeCurrent() - g_lastMTFAttempt >= MTF_RETRY_INTERVAL) {
            g_lastMTFAttempt = TimeCurrent();
            ENUM_TIMEFRAMES mtf = GetMTFPeriod();
 
            if(handleMA_MTF   != INVALID_HANDLE) IndicatorRelease(handleMA_MTF);
            if(handleRSI_MTF  != INVALID_HANDLE) IndicatorRelease(handleRSI_MTF);
            if(handleMACD_MTF != INVALID_HANDLE) IndicatorRelease(handleMACD_MTF);
            if(handleADX_MTF  != INVALID_HANDLE) IndicatorRelease(handleADX_MTF);
            handleMA_MTF = handleRSI_MTF = handleMACD_MTF = handleADX_MTF = INVALID_HANDLE;
 
            handleMA_MTF   = iMA(_Symbol, mtf, 60, 0, MODE_EMA, PRICE_CLOSE);
            handleRSI_MTF  = iRSI(_Symbol, mtf, InpRSIPeriod, PRICE_CLOSE);
            handleMACD_MTF = iMACD(_Symbol, mtf, InpMACDFast, InpMACDSlow, InpMACDSignal, PRICE_CLOSE);
            handleADX_MTF  = iADX(_Symbol, mtf, InpADXPeriod);
 
            if(handleMA_MTF   == INVALID_HANDLE ||
               handleRSI_MTF  == INVALID_HANDLE ||
               handleMACD_MTF == INVALID_HANDLE ||
               handleADX_MTF  == INVALID_HANDLE) {
                if(handleMA_MTF   != INVALID_HANDLE) { IndicatorRelease(handleMA_MTF);   handleMA_MTF   = INVALID_HANDLE; }
                if(handleRSI_MTF  != INVALID_HANDLE) { IndicatorRelease(handleRSI_MTF);  handleRSI_MTF  = INVALID_HANDLE; }
                if(handleMACD_MTF != INVALID_HANDLE) { IndicatorRelease(handleMACD_MTF); handleMACD_MTF = INVALID_HANDLE; }
                if(handleADX_MTF  != INVALID_HANDLE) { IndicatorRelease(handleADX_MTF);  handleADX_MTF  = INVALID_HANDLE; }
                g_mtfHandleValid = false;
                if(debugEhPermitido) Print("Falha ao recriar handles MTF: ", EnumToString(mtf));
            } else {
                g_mtfHandleValid = true;
                lastMTFPeriod    = mtf;
                if(debugEhPermitido) Print("Handles MTF recriados: ", EnumToString(mtf));
            }
        }
        if(!g_mtfHandleValid) return false;
    }
 
    // Verificar se o TF mudou
    ENUM_TIMEFRAMES currentMTF = GetMTFPeriod();
    if(currentMTF != lastMTFPeriod) {
        if(handleMA_MTF   != INVALID_HANDLE) IndicatorRelease(handleMA_MTF);
        if(handleRSI_MTF  != INVALID_HANDLE) IndicatorRelease(handleRSI_MTF);
        if(handleMACD_MTF != INVALID_HANDLE) IndicatorRelease(handleMACD_MTF);
        if(handleADX_MTF  != INVALID_HANDLE) IndicatorRelease(handleADX_MTF);
        handleMA_MTF = handleRSI_MTF = handleMACD_MTF = handleADX_MTF = INVALID_HANDLE;
 
        handleMA_MTF   = iMA(_Symbol, currentMTF, 60, 0, MODE_EMA, PRICE_CLOSE);
        handleRSI_MTF  = iRSI(_Symbol, currentMTF, InpRSIPeriod, PRICE_CLOSE);
        handleMACD_MTF = iMACD(_Symbol, currentMTF, InpMACDFast, InpMACDSlow, InpMACDSignal, PRICE_CLOSE);
        handleADX_MTF  = iADX(_Symbol, currentMTF, InpADXPeriod);
 
        if(handleMA_MTF   == INVALID_HANDLE ||
           handleRSI_MTF  == INVALID_HANDLE ||
           handleMACD_MTF == INVALID_HANDLE ||
           handleADX_MTF  == INVALID_HANDLE) {
            if(handleMA_MTF   != INVALID_HANDLE) { IndicatorRelease(handleMA_MTF);   handleMA_MTF   = INVALID_HANDLE; }
            if(handleRSI_MTF  != INVALID_HANDLE) { IndicatorRelease(handleRSI_MTF);  handleRSI_MTF  = INVALID_HANDLE; }
            if(handleMACD_MTF != INVALID_HANDLE) { IndicatorRelease(handleMACD_MTF); handleMACD_MTF = INVALID_HANDLE; }
            if(handleADX_MTF  != INVALID_HANDLE) { IndicatorRelease(handleADX_MTF);  handleADX_MTF  = INVALID_HANDLE; }
            if(debugEhPermitido) Print("Erro ao recriar handles MTF: ", EnumToString(currentMTF));
            g_mtfHandleValid = false;
            return false;
        }
        lastMTFPeriod    = currentMTF;
        g_mtfHandleValid = true;
    }
 
    // FIX MTF-2 CRÍTICO: usar arrays DINÂMICOS (não estáticos) para poder usar ArraySetAsSeries
    // Arrays estáticos como double ma[2] não são compatíveis com ArraySetAsSeries em MQL5
    double ma[], rsi[];
    double macd[], sig[];
    double adx[], diPlus[], diMinus[];

    ArraySetAsSeries(ma,      true);
    ArraySetAsSeries(rsi,     true);
    ArraySetAsSeries(macd,    true);
    ArraySetAsSeries(sig,     true);
    ArraySetAsSeries(adx,     true);
    ArraySetAsSeries(diPlus,  true);
    ArraySetAsSeries(diMinus, true);

    if(CopyBuffer(handleMA_MTF,   0, 0, 2, ma)      != 2) return false;
    if(CopyBuffer(handleRSI_MTF,  0, 0, 2, rsi)     != 2) return false;
    if(CopyBuffer(handleMACD_MTF, 0, 0, 3, macd)    != 3) return false;
    if(CopyBuffer(handleMACD_MTF, 1, 0, 3, sig)     != 3) return false;
    if(CopyBuffer(handleADX_MTF,  0, 0, 2, adx)     != 2) return false;
    if(CopyBuffer(handleADX_MTF,  1, 0, 2, diPlus)  != 2) return false;
    if(CopyBuffer(handleADX_MTF,  2, 0, 2, diMinus) != 2) return false;

    // FIX: usar barra FECHADA do TF superior (shift=1) para todas as comparações
    double maVal     = ma[1];
    double rsiVal    = rsi[1];
    double adxVal    = adx[1];
    double diPlusVal = diPlus[1];
    double diMinVal  = diMinus[1];

    // FIX MTF-3: MACD MTF usar barras fechadas [1] e [2]
    // macd[0]=barra viva H1, macd[1]=última fechada, macd[2]=penúltima fechada
    double macdCur  = macd[1];  // última barra fechada do TF superior
    double macdPrev = macd[2];  // penúltima barra fechada
    double sigCur   = sig[1];
    double sigPrev  = sig[2];

    // FIX: price = último close fechado do TF superior (não barra viva)
    double price = iClose(_Symbol, currentMTF, 1);

    // ── CAMADA 0: SuperTrend voto duplo ──────────────────────────────
    bool stAgreesBuy  = false;
    bool stAgreesSell = false;
    bool stContraBuy  = false;
    bool stContraSell = false;

    if(InpUseSuperTrend && g_stValid) {
        stAgreesBuy  = (buySignal  &&  g_stBullish);
        stAgreesSell = (sellSignal && !g_stBullish);
        stContraBuy  = (buySignal  && !g_stBullish);
        stContraSell = (sellSignal &&  g_stBullish);
    }

    // ── CAMADA 0B: VWAP MTF como hard filter ─────────────────────────
    // FIX VWAP-2/3: VWAP MTF só contribuía como score — nunca bloqueava
    // Price abaixo do VWAP HTF = bias bearish institucional → bloquear BUY
    // Price acima  do VWAP HTF = bias bullish institucional → bloquear SELL
    // Exceção: se o preço está dentro de 0.5×ATR do VWAP (zona neutra)
    if(InpUseVWAPMTF && g_vwapMTFValid && g_vwapMTFValue > 0) {
        double bid3    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double atr3    = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                          bufferATR[1] : SymbolInfoDouble(_Symbol, SYMBOL_POINT) * 10;
        double vwapDist = MathAbs(bid3 - g_vwapMTFValue);
        bool   nearVWAP = (vwapDist < atr3 * 0.5); // zona neutra — não bloquear

        if(!nearVWAP) {
            bool priceAboveMTF = (bid3 > g_vwapMTFValue);
            bool priceBelowMTF = (bid3 < g_vwapMTFValue);

            if(buySignal && priceBelowMTF) {
                if(debugEhPermitido) {
                    double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
                    Print("VWAP_MTF HARD BLOCK — BUY rejeitado: price abaixo do VWAP_HTF=",
                          DoubleToString(g_vwapMTFValue, _Digits),
                          " | dist=", DoubleToString(pt > 0 ? vwapDist/pt : 0, 1), "pts");
                }
                return false;
            }
            if(sellSignal && priceAboveMTF) {
                if(debugEhPermitido) {
                    double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
                    Print("VWAP_MTF HARD BLOCK — SELL rejeitado: price acima do VWAP_HTF=",
                          DoubleToString(g_vwapMTFValue, _Digits),
                          " | dist=", DoubleToString(pt > 0 ? vwapDist/pt : 0, 1), "pts");
                }
                return false;
            }
        }
    }

    // ── CAMADA 1: Bloqueio forte ─────────────────────────────────────
    // FIX MTF-4: Camada 1 exige diferencial DI mínimo de 5pts (não apenas DI+ > DI-)
    // Evita que diferencial de 2-3pts bloqueie/aprove erroneamente
    double diDiffMTF  = MathAbs(diPlusVal - diMinVal);
    bool   diClear    = (diDiffMTF >= 5.0); // diferencial significativo

    bool mtfStrongBull = (price > maVal)    &&
                         (diPlusVal > diMinVal) &&
                         diClear             &&
                         (adxVal >= 30);

    bool mtfStrongBear = (price < maVal)    &&
                         (diMinVal > diPlusVal) &&
                         diClear             &&
                         (adxVal >= 30);

    if(buySignal && mtfStrongBear) {
        bool stBlockAmplifica = stContraBuy;
        if(stBlockAmplifica || !stAgreesBuy) {
            if(debugEhPermitido)
                Print("MTF+ST CAMADA 1 — Bloqueio BUY: MTF forte baixista",
                      stBlockAmplifica ? " + ST bearish" : "",
                      " | ADX_HTF=", DoubleToString(adxVal,1),
                      " | DI_diff=", DoubleToString(diDiffMTF,1));
            return false;
        }
    }
    if(sellSignal && mtfStrongBull) {
        bool stBlockAmplifica = stContraSell;
        if(stBlockAmplifica || !stAgreesSell) {
            if(debugEhPermitido)
                Print("MTF+ST CAMADA 1 — Bloqueio SELL: MTF forte altista",
                      stBlockAmplifica ? " + ST bullish" : "",
                      " | ADX_HTF=", DoubleToString(adxVal,1),
                      " | DI_diff=", DoubleToString(diDiffMTF,1));
            return false;
        }
    }

    // ── CAMADA 2: Aprovação alinhada ─────────────────────────────────
    // FIX MTF-4: adicionar ADX mínimo de 20 para Camada 2 ter valor
    bool mtfAlignedBull = (price > maVal)     &&
                          (diPlusVal > diMinVal) &&
                          (adxVal >= 20);

    bool mtfAlignedBear = (price < maVal)     &&
                          (diMinVal > diPlusVal) &&
                          (adxVal >= 20);

    if(buySignal && mtfAlignedBull) {
        if(debugEhPermitido) {
            static datetime lastMTFBuyLog = 0;
            datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
            if(cc != lastMTFBuyLog) {
                lastMTFBuyLog = cc;
                Print("MTF", stAgreesBuy ? "+ST" : "",
                      " CAMADA 2 — Aprovado BUY | MA_HTF=", DoubleToString(maVal, _Digits),
                      " | ADX_HTF=", DoubleToString(adxVal,1),
                      stAgreesBuy ? " | ST=BULLISH [PREMIUM]" : " | ST=bearish");
            }
        }
        return true;
    }
    if(sellSignal && mtfAlignedBear) {
        if(debugEhPermitido) {
            static datetime lastMTFSellLog = 0;
            datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
            if(cc != lastMTFSellLog) {
                lastMTFSellLog = cc;
                Print("MTF", stAgreesSell ? "+ST" : "",
                      " CAMADA 2 — Aprovado SELL | MA_HTF=", DoubleToString(maVal, _Digits),
                      " | ADX_HTF=", DoubleToString(adxVal,1),
                      stAgreesSell ? " | ST=BEARISH [PREMIUM]" : " | ST=bullish");
            }
        }
        return true;
    }

    // ── Camada 3: RSI + MACD + ST como desempate ─────────────────────
    // FIX MTF-3: usar barras fechadas macdCur/macdPrev e sigCur/sigPrev
    bool rsiPermite = (buySignal  && rsiVal < 65) ||
                      (sellSignal && rsiVal > 35);

    bool macdCruzandoContra = false;
    if(buySignal  && macdCur < sigCur && macdPrev >= sigPrev) macdCruzandoContra = true;
    if(sellSignal && macdCur > sigCur && macdPrev <= sigPrev) macdCruzandoContra = true;

    bool macdPersistContra = false;
    if(buySignal  && macdCur < sigCur && macdPrev < sigPrev) macdPersistContra = true;
    if(sellSignal && macdCur > sigCur && macdPrev > sigPrev) macdPersistContra = true;

    bool adxForte    = (adxVal >= 30.0);
    bool macdPermite = !macdCruzandoContra && !(macdPersistContra && adxForte);
    bool adxFraco    = (adxVal < 20);

    bool camada3Base = (rsiPermite && macdPermite) || (adxFraco && !macdPersistContra);

    bool camada3Aprovado;
    bool stAtua = InpUseSuperTrend && g_stValid;

    if(stAtua) {
        bool stConcorda = (buySignal && stAgreesBuy) || (sellSignal && stAgreesSell);
        bool stContra   = (buySignal && stContraBuy) || (sellSignal && stContraSell);
        if(stConcorda)
            camada3Aprovado = rsiPermite;
        else if(stContra && !adxFraco)
            camada3Aprovado = false;
        else
            camada3Aprovado = camada3Base;
    } else {
        camada3Aprovado = camada3Base;
    }

    if(debugEhPermitido)
        Print("MTF CAMADA 3 | RSI_HTF=", DoubleToString(rsiVal,1),
              " RSIok=",    rsiPermite         ? "S" : "N",
              " MACDcont=", macdCruzandoContra ? "S" : "N",
              " MACDpers=", macdPersistContra  ? "S" : "N",
              " ADX_HTF=",  DoubleToString(adxVal,1),
              " DI_diff=",  DoubleToString(diDiffMTF,1),
              " => ",       camada3Aprovado    ? "APROVADO" : "REJEITADO");

    return camada3Aprovado;
}
//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
void CalculateRiskParameters(SignalData &signal) {
    if(signal.signal == SIGNAL_NONE) return;

    double atr   = (atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0) ?
                    bufferATR[0] : SymbolInfoDouble(_Symbol,SYMBOL_POINT)*10;
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    // ── SL base por ATR ──────────────────────────────────────────
    double slMult = InpATRMultiplierSL;
    double tpMult = InpATRMultiplierTP;

    if(currentRegime == REGIME_VOLATILE)  { slMult *= 1.5; tpMult *= 1.3; }
    if(currentRegime == REGIME_RANGING)   { slMult *= 0.8; tpMult *= 0.8; }

    double volPercentile = CalculateVolatilityPercentile();
    if(volPercentile < 0.2) { slMult *= 1.3; tpMult *= 1.3; }

    // [R03] Antes: "if(signal.confidence > 0.8) slMult *= 0.9;" — inalcançável,
    // porque confidence = buyPct/100 raramente passa de 0.45. Agora usamos a
    // RAZÃO de qualidade (confidence sobre a confiança no momento da decisão):
    // quando os confirmadores empurraram o setup para cima (>1.05), apertamos
    // o SL; quando o degradaram (<0.85), damos mais espaço.
    if(signal.confidenceBase > 0.0) {
        double qualityRatio = signal.confidence / signal.confidenceBase;
        if(qualityRatio > 1.05)      slMult *= 0.90;   // setup reforçado
        else if(qualityRatio < 0.85) slMult *= 1.15;   // setup enfraquecido
    }

    double slATR = MathMax(atr * slMult / point, (double)assetConfig.slMin);
    double slTP  = MathMax(atr * tpMult / point, (double)assetConfig.tpMin);

    // ── [NOVO] SL estrutural (e-Book Cap.5) ──────────────────────
    // Procurar o último fundo (para BUY) ou último topo (para SELL)
    double structuralSL = 0.0;
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

    if(ArraySize(swingPoints) > 0) {
        if(signal.signal == SIGNAL_BUY) {
            // Último fundo abaixo do preço atual
            for(int i = 0; i < ArraySize(swingPoints); i++) {
                if(!swingPoints[i].isHigh && swingPoints[i].price < bid) {
                    double slStruct = (bid - swingPoints[i].price) / point;
                    // Adicionar buffer de 0.5 ATR abaixo do fundo
                    slStruct += (atr * 0.5) / point;
                    structuralSL = slStruct;
                    break;
                }
            }
        } else if(signal.signal == SIGNAL_SELL) {
            // Último topo acima do preço atual
            for(int i = 0; i < ArraySize(swingPoints); i++) {
                if(swingPoints[i].isHigh && swingPoints[i].price > bid) {
                    double slStruct = (swingPoints[i].price - bid) / point;
                    slStruct += (atr * 0.5) / point;
                    structuralSL = slStruct;
                    break;
                }
            }
        }
    }

    // Usar o MAIOR entre ATR-based e estrutural
    // Razão: SL menor que a estrutura seria ativado por noise
    double finalSL = slATR;
    if(structuralSL > 0 && structuralSL > slATR) {
        finalSL = structuralSL;
        if(debugEhPermitido)
            Print("SL estrutural usado: ", DoubleToString(finalSL,1),
                  " pts (ATR seria: ", DoubleToString(slATR,1), " pts)");
    }

    // Mínimos de segurança
    if(assetConfig.category == CAT_METALS && finalSL < 200) finalSL = 200;
    finalSL = MathMax(finalSL, (double)assetConfig.slMin);

    signal.suggestedSL = finalSL;

    // ── TP baseado no RR mínimo ───────────────────────────────────
    if(InpUseDynamicTP)
        signal.suggestedTP = MathMax(slTP, finalSL * InpMinRiskReward);
    else
        signal.suggestedTP = MathMax((double)assetConfig.tpMin, finalSL * InpMinRiskReward);

    signal.riskReward = signal.suggestedTP / signal.suggestedSL;
    if(signal.riskReward < InpMinRiskReward) {
        signal.suggestedTP = signal.suggestedSL * InpMinRiskReward;
        signal.riskReward  = InpMinRiskReward;
    }
}
//+------------------------------------------------------------------+
//| NORMALIZAR LOTE                                                   |
//+------------------------------------------------------------------+
double NormalizeLot(double lot) {
    double minLotSymbol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double maxLotSymbol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

    double userMinLot = (InpMinLotSize > 0) ? InpMinLotSize : minLotSymbol;
    double userMaxLot = (InpMaxLotSize > 0 && InpMaxLotSize >= userMinLot) ? InpMaxLotSize : maxLotSymbol;

    double finalMinLot = MathMax(userMinLot, minLotSymbol);
    double finalMaxLot = MathMin(userMaxLot, maxLotSymbol);

    if(finalMaxLot < finalMinLot)
        finalMaxLot = finalMinLot * 10;

    if(stepLot > 0)
        lot = MathFloor(lot / stepLot) * stepLot;

    lot = MathMax(lot, finalMinLot);
    lot = MathMin(lot, finalMaxLot);

    return lot;
}

//+------------------------------------------------------------------+
//| VERIFICAR INTEGRIDADE DAS REDES NEURAIS                          |
//+------------------------------------------------------------------+
void VerifyNeuralNetworkIntegrity() {
    Print("=== Verificação de Integridade das Redes Neurais ===");
    /*Print("Rede 1 - Neurônios: ", neuralNet1.neurons);
    Print("Rede 2 - Neurônios: ", neuralNet2.neurons);
    Print("Rede 3 - Neurônios: ", neuralNet3.neurons);
    */
}

//+------------------------------------------------------------------+
//| VERIFICAR CONFIGURAÇÕES DO USUÁRIO                                |
//+------------------------------------------------------------------+
bool ValidateUserInputs() {
    if(InpMinLotSize <= 0 || InpMaxLotSize <= 0 || InpMaxLotSize < InpMinLotSize) {
        PrintDebug("ERRO: limites de lote inválidos");
        return false;
    }
    if(InpRiskPercent <= 0 || InpRiskPercent > 50) {
        PrintDebug("ERRO: InpRiskPercent deve estar entre 0 e 50");
        return false;
    }
    if(InpMagicNumber <= 0 || InpMaxDailyTrades < 1 ||
       InpMaxConcurrentPositions < 1 || InpDelayBetweenTrades < 0) {
        PrintDebug("ERRO: parâmetros de controle de operações inválidos");
        return false;
    }
    if(InpMinConfluence < 0 || InpMinConfluence > 100 ||
       InpStrongSignalThreshold < 0.0 || InpStrongSignalThreshold > 1.0 ||
       InpVeryStrongThreshold < 0.0 || InpVeryStrongThreshold > 1.0) {
        PrintDebug("ERRO: thresholds de confluência inválidos");
        return false;
    }
    if(InpATRPeriod < 1 || InpRSIPeriod < 1 || InpMACDFast < 1 ||
       InpMACDSlow <= InpMACDFast || InpMACDSignal < 1 || InpADXPeriod < 1 ||
       InpBBPeriod < 2 || InpMA9Period < 1 || InpMA21Period < 1 ||
       InpMA50Period < 1 || InpMA200Period < 1) {
        PrintDebug("ERRO: períodos de indicadores inválidos");
        return false;
    }
    if(InpATRMultiplierSL <= 0 || InpATRMultiplierTP <= 0 ||
       InpMinRiskReward <= 0 || InpMaxLossPerTradeUSD <= 0 ||
       InpMaxLossPercentPerTrade <= 0 || InpMinLotRiskMultiple < 1.0) {
        PrintDebug("ERRO: parâmetros de risco inválidos");
        return false;
    }
    if(InpUsePartialTP && (InpPartialTPPercent <= 0 || InpPartialTPPercent >= 100 ||
       InpPartialCloseRatio <= 0 || InpPartialCloseRatio >= 1)) {
        PrintDebug("ERRO: parâmetros de partial TP inválidos");
        return false;
    }
    if(InpUseBreakoutMomentum && (InpBMMinBodyPct <= 0 || InpBMMinBodyPct > 1 ||
       InpBMMinATRMult <= 0 || InpBMSpreadMultiplier < 1.0 || InpBMCooldownBars < 0)) {
        PrintDebug("ERRO: parâmetros de Breakout Momentum inválidos");
        return false;
    }
    if(InpDailyStopLossUSD <= 0 || InpDailyStopLossPercent <= 0 ||
       InpDailyTakeProfitUSD <= 0) {
        PrintDebug("ERRO: limites diários devem ser maiores que zero");
        return false;
    }
    if(InpStartHour < 0 || InpStartHour > 23 || InpEndHour < 0 || InpEndHour > 24) {
        PrintDebug("ERRO: janela de horário inválida");
        return false;
    }
    return true;
}

//+------------------------------------------------------------------+
//| VERIFICAR TODOS OS INDICADORES                                    |
//+------------------------------------------------------------------+
bool VerifyAllIndicators() {
    bool criticalInvalid =
        handleRSI == INVALID_HANDLE ||
        handleMACD == INVALID_HANDLE ||
        handleADX == INVALID_HANDLE ||
        handleStoch == INVALID_HANDLE ||
        handleCCI == INVALID_HANDLE ||
        handleBB == INVALID_HANDLE ||
        handleATR == INVALID_HANDLE ||
        handleWilliams == INVALID_HANDLE ||
        handleMA9 == INVALID_HANDLE ||
        handleMA21 == INVALID_HANDLE ||
        handleMA50 == INVALID_HANDLE ||
        handleMA200 == INVALID_HANDLE;

    // Handles adicionais só são obrigatórios quando o respectivo filtro está ativo.
    if(InpUseMainTrendFilter && handleMainMA_Global == INVALID_HANDLE)
        criticalInvalid = true;
    if(InpUseADXFilter && handleADX_Higher_Global == INVALID_HANDLE)
        criticalInvalid = true;
    if(g_mtfConfirmEnabled &&
       (handleMA_MTF == INVALID_HANDLE || handleRSI_MTF == INVALID_HANDLE ||
        handleMACD_MTF == INVALID_HANDLE || handleADX_MTF == INVALID_HANDLE))
        criticalInvalid = true;
    if(InpUseParabolicSAR && handleSAR == INVALID_HANDLE)
        criticalInvalid = true;

    if(criticalInvalid) {
        PrintDebug("ERRO CRÍTICO: handle de indicador ativo inválido!");
        return false;
    }
    return true;
}

//+------------------------------------------------------------------+
//| OBTER NOME DO INDICADOR                                           |
//+------------------------------------------------------------------+
string GetIndicatorName(int index) {
    switch(index) {
    case 0:
        return "RSI";
    case 1:
        return "MACD";
    case 2:
        return "ADX";
    case 3:
        return "Stochastic";
    case 4:
        return "CCI";
    case 5:
        return "Bollinger";
    case 6:
        return "ATR";
    case 7:
        return "Williams";
    case 8:
        return "MA9";
    case 9:
        return "MA21";
    case 10:
        return "MA50";
    case 11:
        return "MA200";
    default:
        return "Unknown";
    }
}

//+------------------------------------------------------------------+
//| VERIFICAR SE INDICADOR TEM DADOS PRONTOS                          |
//+------------------------------------------------------------------+
bool IsIndicatorDataReady(int indicatorIndex) {
    switch(indicatorIndex) {
    case 0:
        return (ArraySize(bufferRSI) > 0);
    case 1:
        return (ArraySize(bufferMACD) > 0);
    case 2:
        return (ArraySize(bufferADX) > 0);
    case 3:
        return (ArraySize(bufferStochK) > 0);
    case 4:
        return (ArraySize(bufferCCI) > 0);
    case 5:
        return (ArraySize(bufferBBUpper) > 0);
    case 6:
        return (ArraySize(bufferATR) > 0);
    case 7:
        return (ArraySize(bufferWilliams) > 0);
    case 8:
        return (ArraySize(bufferMA9) > 0);
    case 9:
        return (ArraySize(bufferMA21) > 0);
    case 10:
        return (ArraySize(bufferMA50) > 0);
    case 11:
        return (ArraySize(bufferMA200) > 0);
    default:
        return false;
    }
}
//+------------------------------------------------------------------+
//| CONFIGURAR MODO DE OPERAÇÃO                                      |
//+------------------------------------------------------------------+
void ConfigureOperationMode() {
    if(debugEhPermitido) Print("Configurando modo de operação: ", EnumToString(currentMode));

    switch(currentMode) {
    case MODE_SCALPING_M1:
        RSIPeriodAdjusted = 7;
        ATRPeriodAdjusted = 10;
        BBPeriodAdjusted = 15;
        BBDeviationAdjusted = 1.8;
        PrintDebug(">> Modo SCALPING M1 ativado: Indicadores rápidos");
        break;

    case MODE_DAYTRADE:
        RSIPeriodAdjusted = 14;
        ATRPeriodAdjusted = 14;
        BBPeriodAdjusted = 20;
        BBDeviationAdjusted = 2.0;
        PrintDebug(">> Modo DAYTRADE ativado: Configuração balanceada");
        break;

    case MODE_SWING:
        RSIPeriodAdjusted = 21;
        ATRPeriodAdjusted = 21;
        BBPeriodAdjusted = 25;
        BBDeviationAdjusted = 2.2;
        PrintDebug(">> Modo SWING ativado: Indicadores suavizados");
        break;

    case MODE_AUTOMATIC:
        PrintDebug(">> Modo AUTOMÁTICO ativado: Adaptação dinâmica");
        break;
    }
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit() {
    Print("=== ULTRA TRADING BOT INICIANDO ===");

    // Inicializar estado do Breakout Momentum
    ZeroMemory(g_bm);
    g_bm.cooldownBarsLeft = 0;
    g_bm.lastBreakoutBar  = 0;

    debugEhPermitido = contaPermiteDebug();
    InitReversalContext();

// Verificar conta
    long currentAccount = AccountInfoInteger(ACCOUNT_LOGIN);
    if(!MQLInfoInteger(MQL_TESTER) && !ContaAutorizada(currentAccount)) {
        Alert("Conta não autorizada!");
        return INIT_FAILED;
    }


// -----------------------------------------------------------------
// 1. VALIDAÇÃO DOS INPUTS DO USUÁRIO
// -----------------------------------------------------------------
    if(!ValidateUserInputs()) {
        Print("Falha na validação dos inputs do usuário.");
        return INIT_FAILED;
    }

// -----------------------------------------------------------------
// 2. VERIFICAÇÃO DE DADOS HISTÓRICOS SUFICIENTES
// -----------------------------------------------------------------
    ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
    int minBarsRequired = 500;
    if(tf == PERIOD_M1 || tf == PERIOD_M2 || tf == PERIOD_M3 || tf == PERIOD_M5) {
        minBarsRequired = 1000;
        Print("AVISO: Timeframe baixo (", tf, "). Verificando dados...");
    }
    if(Bars(_Symbol, tf) < minBarsRequired) {
        Print("ERRO CRÍTICO: Dados históricos insuficientes!");
        return INIT_FAILED;
    }

// -----------------------------------------------------------------
// 3. INICIALIZAÇÃO DO SYMBOL INFO
// -----------------------------------------------------------------
    if(!symbolInfo.Name(_Symbol)) {
        Print("Erro: Símbolo inválido - ", _Symbol);
        return INIT_FAILED;
    }
    PrintSymbolInfo();
    DetectAssetCategory();

// Calcular fator de conversão pips -> pontos
    int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
    if(digits == 5 || digits == 3)
        g_pipFactor = 10;
    else
        g_pipFactor = 1;
    Print("Fator de conversão pips->pontos: ", g_pipFactor, " (1 pip = ", g_pipFactor, " pontos)");

// Determina automaticamente o timeframe para FVG baseado no gráfico atual
    g_fvgTimeframe = GetHigherTFForFVG((ENUM_TIMEFRAMES)Period());
    if(debugEhPermitido) Print("Timeframe para detecção de FVG: ", EnumToString(g_fvgTimeframe));

// -----------------------------------------------------------------
// 4. MODO DE OPERAÇÃO + AJUSTE DE PARÂMETROS POR ATIVO
// -----------------------------------------------------------------
// [R10] Ordem corrigida. Antes: AdjustParametersForAsset() →
// InitializeIndicators() (criava os handles com os períodos do ativo) →
// ConfigureOperationMode() (reescrevia RSIPeriodAdjusted/ATRPeriodAdjusted/BB*
// SEM recriar handle nenhum). A partir daí as variáveis *Adjusted e os handles
// reais divergiam permanentemente. Agora o modo é aplicado primeiro, a
// calibração por ativo tem a última palavra, e só então os handles são criados.
    ATRPeriodAdjusted   = InpATRPeriod;
    RSIPeriodAdjusted   = InpRSIPeriod;
    BBPeriodAdjusted    = InpBBPeriod;
    BBDeviationAdjusted = InpBBDeviation;

    currentMode = InpOperationMode;
    ConfigureOperationMode();    // aplica o perfil scalping/daytrade/swing
    AdjustParametersForAsset();  // calibração por ativo prevalece sobre o modo

    // Linha de base efetiva para AdaptStrategyToRegime
    g_baseATRPeriod   = ATRPeriodAdjusted;
    g_baseRSIPeriod   = RSIPeriodAdjusted;
    g_baseBBPeriod    = BBPeriodAdjusted;
    g_baseBBDeviation = BBDeviationAdjusted;

// -----------------------------------------------------------------
// 5. INICIALIZAÇÃO DOS INDICADORES PRINCIPAIS
// -----------------------------------------------------------------
    if(!InitializeIndicators()) {
        Print("ERRO CRÍTICO: Falha na inicialização dos indicadores.");
        return INIT_FAILED;
    }
    
// Inicializar handles do filtro de tendência principal
    if(InpUseMainTrendFilter) {
        handleMainMA_Global = iMA(_Symbol, InpMainTrendTF,
                                  InpMainTrendMAPeriod, 0,
                                  InpMAMethod, PRICE_CLOSE);
        lastMainTF = InpMainTrendTF;
        if(handleMainMA_Global == INVALID_HANDLE) {
            Print("AVISO: Handle MA tendência principal não criado. ",
                  "Será recriado automaticamente.");
        } else {
            if(debugEhPermitido)
                Print("Handle MA tendência principal criado: ",
                      EnumToString(InpMainTrendTF), " período ",
                      InpMainTrendMAPeriod);
        }
    }

    if(InpUseADXFilter) {
        handleADX_Higher_Global = iADX(_Symbol, InpADXFilterTF, InpADXPeriod);
        lastADXFilterTF = InpADXFilterTF;
        if(handleADX_Higher_Global == INVALID_HANDLE) {
            Print("AVISO: Handle ADX filtro superior não criado. ",
                  "Será recriado automaticamente.");
        } else {
            if(debugEhPermitido)
                Print("Handle ADX filtro superior criado: ",
                      EnumToString(InpADXFilterTF));
        }
    }
// -----------------------------------------------------------------
// 6. CONFIGURAÇÃO DA TRADE CLASS
// -----------------------------------------------------------------
    trade.SetExpertMagicNumber(InpMagicNumber);
    trade.SetDeviationInPoints(GetSlippageForAsset());
    if(!trade.SetTypeFillingBySymbol(_Symbol)) {
        Print("ERRO CRÍTICO: não foi possível definir o filling mode do símbolo ", _Symbol);
        return INIT_FAILED;
    }
    trade.SetAsyncMode(false);

// -----------------------------------------------------------------
// 7. REDES NEURAIS E MACHINE LEARNING
// -----------------------------------------------------------------
    InitializeNeuralNetworks();
    VerifyNeuralNetworkIntegrity();
    if(InpUseML)
        LoadMLModel();
        
    // -----------------------------------------------------------------
// 8. ESTATÍSTICAS E CONTROLE DE DIA
// -----------------------------------------------------------------
    ArrayResize(g_processedDealTickets, 0);
    ArrayResize(g_completedPositionIds, 0);
    ResetDailyStats();
    stats.currentLot  = NormalizeLot(assetConfig.lotDefault);
    stats.peakBalance = accountInfo.Balance();
    stats.maxDrawdown = 0.0;

    // [R10] ConfigureOperationMode() foi movido para o passo 4 (antes da
    // criação dos handles). Chamá-lo aqui reescrevia os períodos depois de os
    // indicadores já terem sido instanciados.

    ArrayResize(stats.tradeHistory, 0);
    ArrayResize(mlHistory, 0);
    ArrayResize(tradeRiskData, 0);

// -----------------------------------------------------------------
// 9. WATCHDOG DE CONEXÃO
// -----------------------------------------------------------------
    lastTickTimeGlobal = TimeCurrent();
    if(InpEnableWatchdog) {
        watchdogTimerID = EventSetTimer(InpWatchdogCheckInterval);
        if(watchdogTimerID != -1) {
            if(debugEhPermitido) Print(StringFormat("Watchdog ativado | Verificação: %ds | Timeout: %ds | Recuperação: %s",
                                                        InpWatchdogCheckInterval, InpWatchdogTimeout,
                                                        InpWatchdogAttemptRecovery ? "Sim" : "Não"));
        }
    }

// -----------------------------------------------------------------
// 10. INICIALIZAÇÃO DO HANDLE PARA CONFIRMAÇÃO MTF (MULTI‑TIMEFRAME)
// -----------------------------------------------------------------
    g_mtfConfirmEnabled = InpRequireMTFConfirm;   // Mantém a intenção do usuário
    g_mtfHandleValid = false;                    // Assume inválido até prova contrária
    handleMA_MTF = INVALID_HANDLE;

    if(g_mtfConfirmEnabled) {
        ENUM_TIMEFRAMES mtf = GetMTFPeriod();
        handleMA_MTF = iMA(_Symbol, mtf, 60, 0, MODE_EMA, PRICE_CLOSE);   // ← período 60

        // --- NOVOS HANDLES (RSI, MACD, ADX) ---
        handleRSI_MTF  = iRSI(_Symbol, mtf, InpRSIPeriod, PRICE_CLOSE);
        handleMACD_MTF = iMACD(_Symbol, mtf, InpMACDFast, InpMACDSlow, InpMACDSignal, PRICE_CLOSE);
        handleADX_MTF  = iADX(_Symbol, mtf, InpADXPeriod);
        // ---------------------------------------

        if(handleMA_MTF == INVALID_HANDLE) {
            if(debugEhPermitido) Print("⚠️ ATENÇÃO: Não foi possível criar handle da MA para MTF no período ",
                                           EnumToString(mtf), ". O robô TENTARÁ RECRIAR automaticamente.");
            if(debugEhPermitido) Print("   → Nenhuma operação será executada até que o MTF esteja disponível.");
            g_mtfHandleValid = false;
        } else {
            lastMTFPeriod = mtf;
            g_mtfHandleValid = true;
            if(debugEhPermitido) Print("✅ Handle MTF criado com sucesso no período: ", EnumToString(mtf));
        }
    } else {
        handleMA_MTF = INVALID_HANDLE;
        PrintDebug("Confirmação multi-timeframe: DESATIVADA pelo usuário.");
    }

// -----------------------------------------------------------------
// ✅ CORREÇÃO: SEMENTE ALEATÓRIA PARA MONTE CARLO
// Sem MathSrand(), MathRand() produz sempre a mesma sequência,
// tornando o Monte Carlo determinístico e inútil como simulação.
// -----------------------------------------------------------------
    MathSrand((int)TimeCurrent() + (int)AccountInfoInteger(ACCOUNT_LOGIN));
    if(debugEhPermitido)
        Print("MathSrand inicializado: semente = ",
              (int)TimeCurrent() + (int)AccountInfoInteger(ACCOUNT_LOGIN));

// -----------------------------------------------------------------
// -----------------------------------------------------------------
// 11. INICIALIZAÇÃO DO SWING ENGINE
// -----------------------------------------------------------------
    if(!swingEngine.Init(_Symbol, PERIOD_H4, 100, 3)) {
        Print("ERRO: Falha ao inicializar Swing Engine");
        return INIT_FAILED;
    }
    
// -----------------------------------------------------------------
// 12. INICIALIZAÇÃO DO VOLUME PROFILE ENGINE
// -----------------------------------------------------------------
    if(!volumeProfileEngine.Init(_Symbol, PERIOD_H4, 100, 20)) {
        Print("ERRO: Falha ao inicializar Volume Profile Engine");
        return INIT_FAILED;
    }
    
// -----------------------------------------------------------------
// 13. INICIALIZAÇÃO DO INTERNET AGENT
// -----------------------------------------------------------------
    if(!internetAgent.Init(_Symbol, PERIOD_H4, 100)) {
        Print("ERRO: Falha ao inicializar Internet Agent");
        return INIT_FAILED;
    }
    
// -----------------------------------------------------------------
// 14. INICIALIZAÇÃO DO FREE DATA AGENT
// -----------------------------------------------------------------
    if(!freeDataAgent.Init(_Symbol, PERIOD_H4, 100)) {
        Print("ERRO: Falha ao inicializar Free Data Agent");
        return INIT_FAILED;
    }
    
// -----------------------------------------------------------------
// 15. INICIALIZAÇÃO DO INSTITUTIONAL IDENTIFICATION
// -----------------------------------------------------------------
    if(!institutionalIdentification.Init(_Symbol, PERIOD_H4, 100)) {
        Print("ERRO: Falha ao inicializar Institutional Identification");
        return INIT_FAILED;
    }
    
// -----------------------------------------------------------------
// 16. FLAGS DE INICIALIZAÇÃO
// -----------------------------------------------------------------
    isInitialized = true;
    indicatorsCriticalFailure = false;

// -----------------------------------------------------------------
// 17. RESUMO FINAL
// -----------------------------------------------------------------
    Print("=== ROBÔ INICIALIZADO COM SUCESSO ===");
    PrintDebug("Todos os 12 indicadores: OK");
    if(debugEhPermitido) {
        Print("ML Ensemble: ", InpUseEnsembleML ? "ATIVO" : "SIMPLES");
        Print("Modo: ", EnumToString(currentMode));
        Print("Stop Loss por Valor: ", InpUseValueBasedSL ? "ATIVO ($" + DoubleToString(InpMaxLossPerTradeUSD, 0) + ")" : "INATIVO");
        Print("Watchdog: ", InpEnableWatchdog ? "ATIVO" : "INATIVO");
        Print("Confirmação MTF: ", g_mtfConfirmEnabled ? "ATIVO" : "INATIVO");
        Print("Swing Engine: ATIVO");
        Print("Volume Profile Engine: ATIVO");
        Print("Internet Agent: ATIVO");
        Print("Free Data Agent: ATIVO");
        Print("Institutional Identification: ATIVO");
    }
// -----------------------------------------------------------------
// 18. DASHBOARD GRÁFICO
// -----------------------------------------------------------------
    CreateDashboard();

// --- Inicialização do Depth of Market ---
// [R21] InitializeDOM() existia mas nunca era chamada: o OnInit duplicava a
// mesma lógica inline. Duas cópias da mesma regra é como elas divergem com o
// tempo — agora há uma só, e a função morta virou a implementação de verdade.
    InitializeDOM();

    return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason) {
    if(watchdogTimerID != -1) {
        EventKillTimer();
        PrintDebug("Timer do Watchdog removido.");
        watchdogTimerID = -1;
    }

    // [CORRIGIDO] Bloco de liberação manual dos handles MTF REMOVIDO.
    // O código original liberava handleMA_MTF, handleRSI_MTF,
    // handleMACD_MTF e handleADX_MTF aqui E depois chamava
    // ReleaseIndicators() que os liberava novamente.
    // ReleaseIndicators() já faz tudo corretamente e define cada
    // handle como INVALID_HANDLE após o release — sem double free.

    // [R21] Mesma consolidação do OnInit: ReleaseDOM() já fazia exatamente isto
    // e nunca era chamada.
    ReleaseDOM();

    if(InpUseML) {
        SaveMLModel();
        if(debugEhPermitido)
            Print("Modelos ML salvos.",
                  " Net1: ", neuralNet1.samplesCollected, " amostras",
                  " Net2: ", neuralNet2.samplesCollected, " amostras",
                  " Net3: ", neuralNet3.samplesCollected, " amostras");
    }

    // Libera TODOS os handles de uma vez, de forma segura
    ReleaseIndicators();

    int objects_deleted = ObjectsDeleteAll(0, "_");
    if(debugEhPermitido) Print("Objetos gráficos removidos: ", objects_deleted);

    isInitialized              = false;
    indicatorsCriticalFailure  = false;
    isConnectionAlertSent      = false;
    connectionRecoveryAttempts = 0;

    Print("=== ULTRA TRADING BOT FINALIZADO ===");
}

//+------------------------------------------------------------------+
//| DETECTAR FVGS (VERSÃO COMPLETA COM ORDER BLOCKS)                |
//+------------------------------------------------------------------+
void DetectFVGs() {
    if(!InpUseFVG) return;

// --- 1. Verifica novo candle no timeframe superior ---
    static datetime lastCandleTime = 0;
    datetime currentCandleTime = iTime(_Symbol, g_fvgTimeframe, 0);
    if(currentCandleTime == lastCandleTime) return;  // Já processado neste candle
    lastCandleTime = currentCandleTime;

// --- 2. Obter dados de preço do timeframe superior ---
    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    int copied = CopyRates(_Symbol, g_fvgTimeframe, 0, InpFVGLookback, rates);
    if(copied < 3) return;  // Precisa de pelo menos 3 candles

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr = GetATRValue();  // ATR do período atual (pode ser adaptado)

// --- 3. Limpar FVGs expirados ---
    CleanupExpiredFVGs();

// --- 4. Varrer os candles para detectar FVGs ---
    // FIX BUG 1: Com ArraySetAsSeries(true), rates[0]=mais recente, rates[i-1]=mais novo que rates[i+1]
    // Candle central = rates[i], candle MAIS NOVO = rates[i-1], candle MAIS ANTIGO = rates[i+1]
    // BULLISH FVG: low do candle mais novo > high do candle mais antigo (gap ascendente)
    // BEARISH FVG: high do candle mais novo < low do candle mais antigo (gap descendente)
    for(int i = 2; i < copied - 1; i++) { // i é o índice do candle central
        double candleRange = (rates[i].high - rates[i].low);
        if(candleRange <= 0) continue; // candle inválido — pular

        // BULLISH FVG (FIX): rates[i-1] é o NOVO, rates[i+1] é o ANTIGO
        // Gap ascendente: mínima do candle novo > máxima do candle antigo
        if(rates[i-1].low > rates[i+1].high) {
            double gapSize    = (rates[i-1].low - rates[i+1].high) / point;
            double gapPercent = gapSize / (candleRange / point) * 100.0;

            bool passesFilters = true;
            if(gapSize < InpFVGMinPoints)                                                       passesFilters = false;
            if(InpUseATRFilters && atr > 0 && gapSize < atr / point * 0.5)                     passesFilters = false;
            if(InpIgnoreOverlaps && OverlapsExisting(rates[i+1].high, rates[i-1].low))         passesFilters = false;

            if(passesFilters) {
                AddFVGZone(
                    rates[i].time,          // formationTime (candle do meio)
                    rates[i+1].high,        // lower bound (topo do candle antigo)
                    rates[i-1].low,         // upper bound (fundo do candle novo)
                    true,                   // isBullish
                    gapSize,
                    gapPercent
                );

                if(InpUseOrderBlocks)
                    AddOrderBlockFromFVG(rates[i].time, rates[i].low, rates[i].high, true);

                if(InpPrintFVGs && debugEhPermitido)
                    Print(StringFormat("✅ Novo FVG BULLISH em %s | Gap: %.1f pts | Range: %.5f-%.5f",
                          TimeToString(rates[i].time), gapSize, rates[i+1].high, rates[i-1].low));
            }
        }

        // BEARISH FVG (FIX): gap descendente — máxima do candle novo < mínima do candle antigo
        if(rates[i-1].high < rates[i+1].low) {
            double gapSize    = (rates[i+1].low - rates[i-1].high) / point;
            double gapPercent = gapSize / (candleRange / point) * 100.0;

            bool passesFilters = true;
            if(gapSize < InpFVGMinPoints)                                                       passesFilters = false;
            if(InpUseATRFilters && atr > 0 && gapSize < atr / point * 0.5)                     passesFilters = false;
            if(InpIgnoreOverlaps && OverlapsExisting(rates[i-1].high, rates[i+1].low))         passesFilters = false;

            if(passesFilters) {
                AddFVGZone(
                    rates[i].time,
                    rates[i-1].high,        // lower bound (topo do candle novo)
                    rates[i+1].low,         // upper bound (fundo do candle antigo)
                    false,                  // isBearish
                    gapSize,
                    gapPercent
                );

                if(InpUseOrderBlocks)
                    AddOrderBlockFromFVG(rates[i].time, rates[i].low, rates[i].high, false);

                if(InpPrintFVGs && debugEhPermitido)
                    Print(StringFormat("✅ Novo FVG BEARISH em %s | Gap: %.1f pts | Range: %.5f-%.5f",
                          TimeToString(rates[i].time), gapSize, rates[i-1].high, rates[i+1].low));
            }
        }
    }

// --- 5. Atualizar estados dos FVGs existentes (mitigado, invertido) ---
    UpdateFVGStates();
}

//+------------------------------------------------------------------+
//| Verifica se um Order Block é válido segundo regras avançadas    |
//+------------------------------------------------------------------+
bool IsValidOrderBlock(datetime time, double low, double high, bool isBullish) {
    // ----- 1. Obter índice do candle no gráfico atual -----
    int index = iBarShift(_Symbol, PERIOD_CURRENT, time);
    if(index < 0) {
        if(debugEhPermitido) Print("IsValidOrderBlock: ERRO - índice não encontrado");
        return false;
    }

    int totalBars = Bars(_Symbol, PERIOD_CURRENT);
    int neededCandles = InpOBConsecutiveCandles; // número de velas a verificar à frente
    int avgVolumePeriod = 10; // pode ser um input futuramente

    // ----- 2. Verificar se há dados suficientes à frente -----
    if(index < neededCandles) {
        if(debugEhPermitido) Print("IsValidOrderBlock: candle muito recente (índice ", index, "), necessário pelo menos ", neededCandles, " velas à frente.");
        return false;
    }

    // ----- 3. Verificar dados para média de volume (candles anteriores) -----
    if(index + avgVolumePeriod >= totalBars) {
        if(debugEhPermitido) Print("IsValidOrderBlock: dados insuficientes para média de volume");
        return false;
    }

    // ----- 4. Obter dados do candle candidato -----
    double open   = iOpen(_Symbol, PERIOD_CURRENT, index);
    double close  = iClose(_Symbol, PERIOD_CURRENT, index);
    long volume   = iVolume(_Symbol, PERIOD_CURRENT, index);
    double candleHigh = iHigh(_Symbol, PERIOD_CURRENT, index);
    double candleLow  = iLow(_Symbol, PERIOD_CURRENT, index);

    // Os limites do Order Block podem ser o candle inteiro (já é o caso aqui)
    double obHigh = candleHigh;
    double obLow  = candleLow;

    // ----- 5. Calcular volume médio dos candles ANTERIORES -----
    long sumVol = 0;
    for(int i = index + 1; i <= index + avgVolumePeriod; i++) {
        sumVol += iVolume(_Symbol, PERIOD_CURRENT, i);
    }
    double avgVol = sumVol / (double)avgVolumePeriod;
    if(avgVol <= 0) {
        if(debugEhPermitido) Print("IsValidOrderBlock: volume médio zero");
        return false;
    }

    // ----- 6. VALIDAÇÃO DE VOLUME (AGORA MAIS FLEXÍVEL) -----
    double volumeMultiplier = InpOBVolumeMultiplier; // input existente
    // Para cripto, podemos reduzir o multiplicador se necessário, mas usaremos o input
    if(volume < volumeMultiplier * avgVol) {
        if(debugEhPermitido) Print(StringFormat("IsValidOrderBlock: volume insuficiente. Volume: %d, média: %.1f, necessário: %.2f",
                                               volume, avgVol, volumeMultiplier * avgVol));
        return false;
    }

    // ----- 7. VALIDAÇÃO DE MOVIMENTO CONSECUTIVO (AGORA OPCIONAL) -----
    // Podemos permitir que o usuário desabilite essa verificação via input (ex: InpRequireBreakout)
    // Por enquanto, vou mantê-la, mas reduzindo o número de velas exigidas ou usando um limiar de rompimento parcial.
    bool requireBreakout = true; // poderia ser um input: InpRequireOBBreakout
    if(requireBreakout) {
        bool moveOK = true;
        for(int c = 1; c <= neededCandles; c++) {
            int checkIdx = index - c;
            if(checkIdx < 0) {
                moveOK = false;
                break;
            }

            double cClose = iClose(_Symbol, PERIOD_CURRENT, checkIdx);
            double cHigh = iHigh(_Symbol, PERIOD_CURRENT, checkIdx);
            double cLow = iLow(_Symbol, PERIOD_CURRENT, checkIdx);

            if(isBullish) {
                // Para OB de alta: exigimos que a máxima da vela futura ultrapasse a máxima do OB
                // (não apenas o fechamento)
                if(cHigh <= obHigh) {
                    if(debugEhPermitido) Print(StringFormat("IsValidOrderBlock: vela %d à frente não rompeu máxima (high=%.2f <= obHigh=%.2f)",
                                                              c, cHigh, obHigh));
                    moveOK = false;
                    break;
                }
            } else {
                if(cLow >= obLow) {
                    if(debugEhPermitido) Print(StringFormat("IsValidOrderBlock: vela %d à frente não rompeu mínima (low=%.2f >= obLow=%.2f)",
                                                              c, cLow, obLow));
                    moveOK = false;
                    break;
                }
            }
        }
        if(!moveOK) return false;
    }

    // ----- 8. VALIDAÇÃO DE INVASÃO DO CORPO (AGORA MAIS TOLERANTE) -----
    // Podemos tornar a tolerância configurável: InpOBBodyTolerance (padrão 0.3)
    double bodyTolerance = 0.3; // poderia ser input
    double bodySize = MathAbs(close - open);
    double lowerBody = (open < close) ? open : close;
    double upperBody = (open > close) ? open : close;
    double allowedLower = lowerBody + bodySize * bodyTolerance;
    double allowedUpper = upperBody - bodySize * bodyTolerance;

    if(index - 1 >= 0) {
        if(isBullish) {
            double nextLow = iLow(_Symbol, PERIOD_CURRENT, index - 1);
            if(nextLow <= allowedLower) {
                if(debugEhPermitido) Print("IsValidOrderBlock: candle seguinte invadiu o corpo (low=", nextLow, " <= limite ", allowedLower, ")");
                return false;
            }
        } else {
            double nextHigh = iHigh(_Symbol, PERIOD_CURRENT, index - 1);
            if(nextHigh >= allowedUpper) {
                if(debugEhPermitido) Print("IsValidOrderBlock: candle seguinte invadiu o corpo (high=", nextHigh, " >= limite ", allowedUpper, ")");
                return false;
            }
        }
    }

    // Se passou por todas as validações, o OB é válido
    if(debugEhPermitido) Print("IsValidOrderBlock: OB válido em ", TimeToString(time));
    return true;
}

//+------------------------------------------------------------------+
//| Detecta topos e fundos locais (swing points)                    |
//+------------------------------------------------------------------+
void DetectSwingPoints(int lookback = 50) {
    ArrayFree(swingPoints);

    double atr = 1.0;
    if(atrValid && ArraySize(bufferATR) > 0 && bufferATR[0] > 0)
        atr = bufferATR[0];

    // Tamanho mínimo de um swing relevante: 0.3 ATR
    double minSwingMult = 0.3;  // padrão Forex
    if(assetConfig.category == CAT_METALS)  minSwingMult = 0.8;  // XAU: swings maiores
    if(assetConfig.category == CAT_INDICES) minSwingMult = 0.6;  // Índices: moderado
    if(assetConfig.category == CAT_CRYPTO)  minSwingMult = 0.5;  // Crypto: moderado
    double minSwingSize = atr * minSwingMult;

    for(int i = 3; i < lookback - 2; i++) {
        double hi    = iHigh(_Symbol, PERIOD_CURRENT, i);
        double lo    = iLow(_Symbol,  PERIOD_CURRENT, i);

        // [CORRIGIDO] Confirmação com 2 vizinhos de cada lado
        bool isTopo = hi > iHigh(_Symbol, PERIOD_CURRENT, i-1) &&
                      hi > iHigh(_Symbol, PERIOD_CURRENT, i-2) &&
                      hi > iHigh(_Symbol, PERIOD_CURRENT, i+1) &&
                      hi > iHigh(_Symbol, PERIOD_CURRENT, i+2);

        bool isFundo = lo < iLow(_Symbol, PERIOD_CURRENT, i-1) &&
                       lo < iLow(_Symbol, PERIOD_CURRENT, i-2) &&
                       lo < iLow(_Symbol, PERIOD_CURRENT, i+1) &&
                       lo < iLow(_Symbol, PERIOD_CURRENT, i+2);

        if(isTopo) {
            // [CORRIGIDO] Filtro de tamanho mínimo
            double bodySize = MathAbs(iClose(_Symbol,PERIOD_CURRENT,i) - iOpen(_Symbol,PERIOD_CURRENT,i));
            double wick     = hi - MathMax(iClose(_Symbol,PERIOD_CURRENT,i), iOpen(_Symbol,PERIOD_CURRENT,i));
            if(bodySize + wick >= minSwingSize) {
                int s = ArraySize(swingPoints); ArrayResize(swingPoints, s+1);
                swingPoints[s].time   = iTime(_Symbol, PERIOD_CURRENT, i);
                swingPoints[s].price  = hi;
                swingPoints[s].isHigh = true;
            }
        }

        if(isFundo) {
            double bodySize = MathAbs(iClose(_Symbol,PERIOD_CURRENT,i) - iOpen(_Symbol,PERIOD_CURRENT,i));
            double wick     = MathMin(iClose(_Symbol,PERIOD_CURRENT,i), iOpen(_Symbol,PERIOD_CURRENT,i)) - lo;
            if(bodySize + wick >= minSwingSize) {
                int s = ArraySize(swingPoints); ArrayResize(swingPoints, s+1);
                swingPoints[s].time   = iTime(_Symbol, PERIOD_CURRENT, i);
                swingPoints[s].price  = lo;
                swingPoints[s].isHigh = false;
            }
        }
    }
}

//+------------------------------------------------------------------+
//| Determina a estrutura de mercado com base nos últimos topos     |
//+------------------------------------------------------------------+
ENUM_MARKET_STRUCTURE GetMarketStructure() {
    if(ArraySize(swingPoints) < 4) return STRUCTURE_RANGING;

    // Separar topos e fundos mantendo ordem temporal (mais recente = índice 0)
    double highs[]; double highTimes[];
    double lows[];  double lowTimes[];
    ArrayResize(highs, 0); ArrayResize(highTimes, 0);
    ArrayResize(lows,  0); ArrayResize(lowTimes,  0);

    for(int i = 0; i < ArraySize(swingPoints); i++) {
        if(swingPoints[i].isHigh && ArraySize(highs) < 3) {
            int s = ArraySize(highs);
            ArrayResize(highs, s+1); ArrayResize(highTimes, s+1);
            highs[s]     = swingPoints[i].price;
            highTimes[s] = (double)swingPoints[i].time;
        }
        if(!swingPoints[i].isHigh && ArraySize(lows) < 3) {
            int s = ArraySize(lows);
            ArrayResize(lows, s+1); ArrayResize(lowTimes, s+1);
            lows[s]     = swingPoints[i].price;
            lowTimes[s] = (double)swingPoints[i].time;
        }
    }

    if(ArraySize(highs) < 2 || ArraySize(lows) < 2) return STRUCTURE_RANGING;

    // [FIX] Verificar sequência dos 2 topos e 2 fundos mais recentes
    // highs[0] = topo mais recente, highs[1] = topo anterior
    bool HH = (highs[0] > highs[1]);  // Higher High
    bool HL = (lows[0]  > lows[1]);   // Higher Low
    bool LH = (highs[0] < highs[1]);  // Lower High
    bool LL = (lows[0]  < lows[1]);   // Lower Low

    // Uptrend confirmado: topo mais recente > anterior E fundo mais recente > anterior
    if(HH && HL) return STRUCTURE_UPTREND;

    // Downtrend confirmado: topo mais recente < anterior E fundo mais recente < anterior
    if(LH && LL) return STRUCTURE_DOWNTREND;

    // [NOVO] Quebra de estrutura incipiente: um dos dois ainda não confirmou
    // HH mas fundo ainda testando = possível início de uptrend
    // LL mas topo ainda testando = possível início de downtrend
    // → RANGING (aguardar confirmação completa)
    return STRUCTURE_RANGING;
}
//+------------------------------------------------------------------+
//| Adiciona um order block a partir de um FVG                      |
//+------------------------------------------------------------------+
void AddOrderBlockFromFVG(datetime time, double low, double high, bool isBullish) {
    int idxCandle = iBarShift(_Symbol, PERIOD_CURRENT, time);
    if(idxCandle < 0) {
        if(debugEhPermitido) Print("AddOrderBlockFromFVG: não foi possível encontrar candle correspondente");
        return;
    }

    double obHigh = iHigh(_Symbol, PERIOD_CURRENT, idxCandle);
    double obLow  = iLow(_Symbol,  PERIOD_CURRENT, idxCandle);

    if(!IsValidOrderBlock(time, obLow, obHigh, isBullish)) {
        if(debugEhPermitido) Print("AddOrderBlockFromFVG: Order Block rejeitado");
        return;
    }

    int idx = ArraySize(orderBlocks);
    ArrayResize(orderBlocks, idx + 1);
    orderBlocks[idx].time      = time;
    orderBlocks[idx].high      = obHigh;
    orderBlocks[idx].low       = obLow;
    orderBlocks[idx].isBullish = isBullish;

    // CORRIGIDO: cast explícito (double) para evitar aviso de conversão long→double
    double volume  = (double)iVolume(_Symbol, PERIOD_CURRENT, idxCandle);
    double avgVol  = 0.0;
    int    avgPeriod = 10;
    for(int i = 1; i <= avgPeriod; i++) {
        if(idxCandle + i < Bars(_Symbol, PERIOD_CURRENT))
            avgVol += (double)iVolume(_Symbol, PERIOD_CURRENT, idxCandle + i);
    }
    avgVol /= avgPeriod;

    double volumeStrength = (avgVol > 0) ? MathMin(volume / avgVol, 3.0) : 1.0;
    orderBlocks[idx].strength  = (int)MathMin(5 + volumeStrength * 2, 10);

    if(debugEhPermitido)
        Print("AddOrderBlockFromFVG: OB adicionado, força ", orderBlocks[idx].strength);
}

//+------------------------------------------------------------------+
//| Adiciona um order block baseado no candle anterior a um BOS     |
//+------------------------------------------------------------------+
void AddOrderBlockFromBOS(int index) {
    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    if(CopyRates(_Symbol, PERIOD_CURRENT, index+1, 1, rates) == 1) {
        bool isBullish = (rates[0].close > rates[0].open); // direção do candle anterior
        AddOrderBlockFromFVG(rates[0].time, rates[0].low, rates[0].high, isBullish);
    }
}
//+------------------------------------------------------------------+
//| Remove order blocks com idade superior ao limite                |
//+------------------------------------------------------------------+
void CleanupOldOrderBlocks() {
    datetime currentCandleTime = iTime(_Symbol, PERIOD_CURRENT, 0);
    int writeIdx = 0;
    int total    = ArraySize(orderBlocks);

    for(int i = 0; i < total; i++) {
        int candlesPassed = Bars(_Symbol, PERIOD_CURRENT,
                                 orderBlocks[i].time, currentCandleTime);
        if(candlesPassed <= InpOrderBlockMaxAge) {
            if(writeIdx != i) orderBlocks[writeIdx] = orderBlocks[i];
            writeIdx++;
        }
    }
    ArrayResize(orderBlocks, writeIdx);
}

//+------------------------------------------------------------------+
//| ADICIONAR NOVA ZONA FVG                                         |
//+------------------------------------------------------------------+
void AddFVGZone(datetime time, double lower, double upper, bool isBullish,
                double gapSize, double gapPercent) {

    long newId = TimeCurrent() * 1000 + ArraySize(fvgZones);

    int idx = ArraySize(fvgZones);
    ArrayResize(fvgZones, idx + 1);

    fvgZones[idx].id             = newId;
    fvgZones[idx].formationTime  = time;
    fvgZones[idx].lastUpdate     = TimeCurrent();
    fvgZones[idx].mitigationTime = 0;        // CORRIGIDO: campo estava sem inicializar
    fvgZones[idx].lower          = lower;
    fvgZones[idx].upper          = upper;
    fvgZones[idx].isBullish      = isBullish;
    fvgZones[idx].state          = FVG_STATE_NORMAL;
    fvgZones[idx].mitigationPrice= 0;
    fvgZones[idx].barsActive     = 0;
    fvgZones[idx].name           = "FVG_" + (isBullish ? "BUY_" : "SELL_") +
                                   IntegerToString(newId);

    DrawFVGZone(fvgZones[idx]);

    if(InpPrintFVGs) {
        if(debugEhPermitido)
            Print(StringFormat("Novo FVG: %s | Gap: %.1f pts (%.1f%%) | Range: %.5f-%.5f",
                               isBullish ? "BULLISH" : "BEARISH",
                               gapSize, gapPercent, lower, upper));
    }
}

//+------------------------------------------------------------------+
//| ATUALIZAR ESTADOS DOS FVGs                                      |
//+------------------------------------------------------------------+
void UpdateFVGStates() {
    // FIX: usar barra FECHADA [1] — estados do FVG não devem mudar com barra em formação
    double close = iClose(_Symbol, PERIOD_CURRENT, 1);
    double high  = iHigh (_Symbol, PERIOD_CURRENT, 1);
    double low   = iLow  (_Symbol, PERIOD_CURRENT, 1);

    for(int i = 0; i < ArraySize(fvgZones); i++) {
        if(fvgZones[i].state == FVG_STATE_EXPIRED) continue;

        fvgZones[i].barsActive++;
        fvgZones[i].lastUpdate = TimeCurrent();

        // ========== 1. MITIGAÇÃO POR TOQUE ==========
        // Só aplica se ainda não estiver mitigado nem invertido
        if(fvgZones[i].state == FVG_STATE_NORMAL) {
            bool touched = false;
            double touchPrice = 0;

            if(fvgZones[i].isBullish) {
                // Bullish FVG: mitiga se o mínimo tocar ou ultrapassar o lower
                if(low <= fvgZones[i].lower) {
                    touched = true;
                    touchPrice = low;
                }
            } else {
                // Bearish FVG: mitiga se o máximo tocar ou ultrapassar o upper
                if(high >= fvgZones[i].upper) {
                    touched = true;
                    touchPrice = high;
                }
            }

            if(touched) {
                fvgZones[i].state = FVG_STATE_MITIGATED;
                fvgZones[i].mitigationPrice = touchPrice;
                fvgZones[i].mitigationTime = TimeCurrent();
                if(InpPrintFVGs && debugEhPermitido)
                    Print("FVG mitigado por toque: ", fvgZones[i].name,
                          " | Preço: ", DoubleToString(touchPrice, _Digits));
                UpdateFVGVisual(fvgZones[i]);
                continue; // não verifica inversão no mesmo candle (opcional)
            }
        }

        // ========== 2. INVERSÃO (FECHAMENTO) ==========
        // Só verifica se a zona já está mitigada ou ainda normal (para capturar inversão direta)
        if(fvgZones[i].state == FVG_STATE_MITIGATED || fvgZones[i].state == FVG_STATE_NORMAL) {
            bool invert = false;

            if(fvgZones[i].isBullish) {
                // Bullish → inverte se fechar ABAIXO do lower
                if(close < fvgZones[i].lower) {
                    invert = true;
                }
            } else {
                // Bearish → inverte se fechar ACIMA do upper
                if(close > fvgZones[i].upper) {
                    invert = true;
                }
            }

            if(invert) {
                fvgZones[i].state = FVG_STATE_INVERTED;
                fvgZones[i].isBullish = !fvgZones[i].isBullish; // inverte o papel
                if(InpPrintFVGs && debugEhPermitido)
                    Print("IFVG formado: ", fvgZones[i].name,
                          " | Novo papel: ", fvgZones[i].isBullish ? "BULLISH (suporte)" : "BEARISH (resistência)");
                UpdateFVGVisual(fvgZones[i]);
                continue;
            }
        }

        // ========== 3. ATUALIZA A COR DA ZONA ==========
        UpdateFVGVisual(fvgZones[i]);
    }
}
//+------------------------------------------------------------------+
//| LIMPAR FVGs EXPIRADOS [citation:8]                              |
//+------------------------------------------------------------------+
void CleanupExpiredFVGs() {
    datetime now = TimeCurrent();
    int writeIdx = 0;
    int total    = ArraySize(fvgZones);

    for(int i = 0; i < total; i++) {
        bool shouldRemove =
            (now - fvgZones[i].formationTime > InpFVGMaxAge * 60) ||
            (fvgZones[i].barsActive > InpFVGMaxBars)              ||
            (fvgZones[i].state == FVG_STATE_MITIGATED &&
             fvgZones[i].barsActive > InpFVGMaxMitigatedBars);

        if(shouldRemove) {
            ObjectDelete(0, fvgZones[i].name);
            ObjectDelete(0, fvgZones[i].name + "_LABEL");
        } else {
            if(writeIdx != i) fvgZones[writeIdx] = fvgZones[i];
            writeIdx++;
        }
    }
    ArrayResize(fvgZones, writeIdx);
}

//+------------------------------------------------------------------+
//| VERIFICAR SOBREPOSIÇÃO [citation:4]                             |
//+------------------------------------------------------------------+
bool OverlapsExisting(double newLower, double newUpper) {
    for(int i = 0; i < ArraySize(fvgZones); i++) {
        if(fvgZones[i].state == FVG_STATE_EXPIRED) continue;

        // Verifica se os intervalos se sobrepõem
        if(!(newUpper < fvgZones[i].lower || newLower > fvgZones[i].upper)) {
            return true;  // Há sobreposição
        }
    }
    return false;
}

//+------------------------------------------------------------------+
//| OBTER VALOR ATR PARA FILTRO ADAPTATIVO [citation:2]            |
//+------------------------------------------------------------------+
double GetATRValue() {
    if(handleATR_FVG == INVALID_HANDLE) {
        handleATR_FVG = iATR(_Symbol, PERIOD_CURRENT, 14);
    }

    double atr[1];
    if(CopyBuffer(handleATR_FVG, 0, 0, 1, atr) == 1) {
        return atr[0];
    }
    return 0;
}

//+------------------------------------------------------------------+
//| Inicializa a assinatura do Depth of Market                       |
//+------------------------------------------------------------------+
bool InitializeDOM() {
    if(!InpUseDOM) {
        g_useDOM = false;
        PrintDebug("DOM: Desativado pelo usuário.");
        return true; // não é erro — apenas não usa DOM
    }

    int bookDepth = (int)SymbolInfoInteger(_Symbol, SYMBOL_TICKS_BOOKDEPTH);
    if(bookDepth <= 0) {
        PrintDebug("DOM: SYMBOL_TICKS_BOOKDEPTH = 0. Símbolo não suporta book programático. DOM desativado.");
        g_useDOM = false;
        return true; // não é erro crítico
    }

    if(MarketBookAdd(_Symbol)) {
        if(debugEhPermitido) Print("✅ DOM: Book adicionado para ", _Symbol,
                                   " | Profundidade: ", bookDepth);
        g_useDOM = true;
        return true;
    }

    int err = GetLastError();
    if(debugEhPermitido) Print("❌ DOM: MarketBookAdd falhou. Erro: ", err, ". DOM desativado.");
    g_useDOM = false;
    return true; // não aborta OnInit — DOM é opcional
}

//+------------------------------------------------------------------+
//| Libera a assinatura do Depth of Market                           |
//+------------------------------------------------------------------+
void ReleaseDOM() {
    if(!g_useDOM) return;

    MarketBookRelease(_Symbol);
    g_useDOM = false;
    if(debugEhPermitido) Print("DOM: Assinatura cancelada para ", _Symbol);
}

//+------------------------------------------------------------------+
//| Processa o snapshot do Depth of Market e atualiza domState       |
//+------------------------------------------------------------------+
void ProcessDOM(const MqlBookInfo &bookArray[]) {
    if(!g_useDOM) return;

    int size = ArraySize(bookArray);
    if(size == 0) return;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    long totalBidVolume = 0, totalAskVolume = 0;
    long nearBidVolume  = 0, nearAskVolume  = 0;
    long maxBidVolume   = 0, maxAskVolume   = 0;
    double maxBidPrice  = 0, maxAskPrice    = 0;
    long aggressiveBidVolume = 0, aggressiveAskVolume = 0;

    for(int i = 0; i < size; i++) {
        double price = bookArray[i].price;
        long   volume= bookArray[i].volume;
        int    type  = bookArray[i].type;

        if(type == BOOK_TYPE_BUY || type == BOOK_TYPE_BUY_MARKET) {
            totalBidVolume += volume;
            if(price >= bid - InpDOMProximityPoints * point && price <= bid)
                nearBidVolume += volume;
            if(volume > maxBidVolume) { maxBidVolume = volume; maxBidPrice = price; }
            if(type == BOOK_TYPE_BUY_MARKET) aggressiveBidVolume += volume;
        } else if(type == BOOK_TYPE_SELL || type == BOOK_TYPE_SELL_MARKET) {
            totalAskVolume += volume;
            if(price <= ask + InpDOMProximityPoints * point && price >= ask)
                nearAskVolume += volume;
            if(volume > maxAskVolume) { maxAskVolume = volume; maxAskPrice = price; }
            if(type == BOOK_TYPE_SELL_MARKET) aggressiveAskVolume += volume;
        }
    }

    static long prevAggressiveBid = 0, prevAggressiveAsk = 0;
    static bool firstRun = true;

    long deltaAggressiveBid = 0, deltaAggressiveAsk = 0;

    if(!firstRun && TimeCurrent() - lastBookTime <= InpDOMDataTimeout) {
        deltaAggressiveBid = aggressiveBidVolume - prevAggressiveBid;
        deltaAggressiveAsk = aggressiveAskVolume - prevAggressiveAsk;
    }

    // CORRIGIDO: deltaNearBid e deltaNearAsk removidos —
    // eram calculados mas não existem campos correspondentes em DOMData
    prevAggressiveBid = aggressiveBidVolume;
    prevAggressiveAsk = aggressiveAskVolume;
    firstRun = false;

    double wallThreshold = MathMax(totalBidVolume, totalAskVolume) *
                           (InpDOMWallThresholdPercent / 100.0);

    domState.bidVolume          = totalBidVolume;
    domState.askVolume          = totalAskVolume;
    domState.nearBidVolume      = nearBidVolume;
    domState.nearAskVolume      = nearAskVolume;
    domState.wallBidPrice       = (maxBidVolume >= wallThreshold) ? maxBidPrice : 0;
    domState.wallBidVolume      = (maxBidVolume >= wallThreshold) ? maxBidVolume : 0;
    domState.wallAskPrice       = (maxAskVolume >= wallThreshold) ? maxAskPrice : 0;
    domState.wallAskVolume      = (maxAskVolume >= wallThreshold) ? maxAskVolume : 0;
    domState.deltaAggressiveBid = deltaAggressiveBid;
    domState.deltaAggressiveAsk = deltaAggressiveAsk;
    domState.lastUpdate         = TimeCurrent();
    domState.isValid            = true;

    ArrayCopy(lastBookArray, bookArray);
    lastBookTime = TimeCurrent();

    static int counter = 0;
    if(counter++ % 10 == 0) {
        if(debugEhPermitido)
            Print("DOM: BidVol=", totalBidVolume, " AskVol=", totalAskVolume,
                  " NearBid=", nearBidVolume, " NearAsk=", nearAskVolume,
                  " DeltaAggBid=", deltaAggressiveBid,
                  " DeltaAggAsk=", deltaAggressiveAsk);
    }
}

//+------------------------------------------------------------------+
//| Analisa Depth of Market com fallbacks hierárquicos e cache      |
//+------------------------------------------------------------------+
void AnalyzeDOM(double &buyScore, double &sellScore) {
    buyScore = 0.5;
    sellScore = 0.5;

// ----- OTIMIZAÇÃO: controle de frequência para fallbacks -----
    static datetime lastFallbackTry = 0;
    bool canRunFallback = (TimeCurrent() - lastFallbackTry >= 60); // no máximo a cada 60 segundos
// -------------------------------------------------------------

// ---------- NÍVEL 1: DOM em tempo real (sempre executado) ----------
    if(g_useDOM) {
        if(domState.isValid && (TimeCurrent() - domState.lastUpdate <= InpDOMDataTimeout)) {
            // --- Análise completa do DOM (código original) ---
            long totalNear = domState.nearBidVolume + domState.nearAskVolume;
            if(totalNear > 0) {
                double bidRatio = (double)domState.nearBidVolume / totalNear;
                double askRatio = (double)domState.nearAskVolume / totalNear;
                buyScore = 0.5 + (bidRatio - 0.5) * 0.8;
                sellScore = 0.5 + (askRatio - 0.5) * 0.8;
            }

            double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
            double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

            if(domState.wallBidPrice > 0 && MathAbs(domState.wallBidPrice - bid) <= InpDOMProximityPoints * point)
                buyScore = MathMax(buyScore, 0.9);
            if(domState.wallAskPrice > 0 && MathAbs(domState.wallAskPrice - ask) <= InpDOMProximityPoints * point)
                sellScore = MathMax(sellScore, 0.9);

            if(domState.deltaAggressiveBid > 1000)
                buyScore = MathMin(buyScore + 0.2, 1.0);
            if(domState.deltaAggressiveAsk > 1000)
                sellScore = MathMin(sellScore + 0.2, 1.0);

            if(domState.deltaAggressiveBid > 0 && domState.deltaAggressiveAsk < 0)
                buyScore = MathMin(buyScore + 0.1, 1.0);
            if(domState.deltaAggressiveAsk > 0 && domState.deltaAggressiveBid < 0)
                sellScore = MathMin(sellScore + 0.1, 1.0);

            buyScore = MathMax(0.0, MathMin(1.0, buyScore));
            sellScore = MathMax(0.0, MathMin(1.0, sellScore));
            return; // DOM usado, não precisa de fallback
        } else if(canRunFallback) {
            PrintDebug("DOM indisponível ou obsoleto. Ativando fallback de liquidez...");
            lastFallbackTry = TimeCurrent(); // atualiza o timer
        }
    }

// Se não podemos executar fallback agora (muito cedo), retorna com score neutro
    if(!canRunFallback) {
        return;
    }

// ---------- NÍVEL 2: Volume Profile ----------
    if(CalculateVolumeProfileFallback(buyScore, sellScore)) {
        PrintDebug("Fallback: Volume Profile utilizado.");
        return;
    }

// ---------- NÍVEL 3: Grandes volumes em velas ----------
    if(CheckHighVolumeCandlesFallback(buyScore, sellScore)) {
        PrintDebug("Fallback: Grandes volumes em velas utilizado.");
        return;
    }

// ---------- NÍVEL 4: Níveis de SR com alta força ----------
    if(CheckStrongSRLevelsFallback(buyScore, sellScore)) {
        PrintDebug("Fallback: Níveis de SR fortes utilizado.");
        return;
    }

// ---------- NÍVEL 5: Score neutro ----------
    PrintDebug("Nenhum fallback de liquidez disponível. Usando score neutro.");
}

//+------------------------------------------------------------------+
//| Fallback 1: Volume Profile simplificado                         |
//+------------------------------------------------------------------+
bool CalculateVolumeProfileFallback(double &buyScore, double &sellScore) {
// Usar no máximo 100 velas para não sobrecarregar
    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    int copied = CopyRates(_Symbol, PERIOD_CURRENT, 0, 100, rates);
    if(copied < 50) return false; // dados insuficientes

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double currentPrice = SymbolInfoDouble(_Symbol, SYMBOL_BID);

// Definir tamanho do bin (ex.: 20 pontos, ajustável conforme ativo)
    double binSize = 20 * point;
    if(binSize <= 0) return false;

// Encontrar amplitude de preços no período
    double minPrice = rates[0].low, maxPrice = rates[0].high;
    for(int i = 1; i < copied; i++) {
        if(rates[i].low < minPrice) minPrice = rates[i].low;
        if(rates[i].high > maxPrice) maxPrice = rates[i].high;
    }

    int bins = (int)((maxPrice - minPrice) / binSize) + 1;
    if(bins <= 0 || bins > 200) return false; // proteção contra alocação excessiva

    long volumeProfile[];
    ArrayResize(volumeProfile, bins);
    ArrayInitialize(volumeProfile, 0);

// Acumular volume aproximado em cada bin
    for(int i = 0; i < copied; i++) {
        // Preço médio da vela como aproximação do ponto de negociação
        double avgPrice = (rates[i].high + rates[i].low) / 2.0;
        int binIndex = (int)((avgPrice - minPrice) / binSize);
        if(binIndex >= 0 && binIndex < bins) {
            volumeProfile[binIndex] += rates[i].tick_volume;
        }
    }

// Encontrar o Point of Control (POC) – bin com maior volume
    int pocBin = 0;
    long maxVol = 0;
    for(int i = 0; i < bins; i++) {
        if(volumeProfile[i] > maxVol) {
            maxVol = volumeProfile[i];
            pocBin = i;
        }
    }

    double pocPrice = minPrice + (pocBin + 0.5) * binSize;
    double distance = MathAbs(currentPrice - pocPrice) / point;

// Se o preço atual estiver a menos de 50 pontos do POC (ajustável)
    if(distance < 50) {
        // Determinar se o POC age como suporte ou resistência
        // Simplificação: se preço > POC, é suporte; se preço < POC, é resistência
        if(currentPrice > pocPrice) {
            buyScore = 0.8;
            sellScore = 0.2;
        } else {
            buyScore = 0.2;
            sellScore = 0.8;
        }
        return true;
    }

    return false;
}

//+------------------------------------------------------------------+
//| Fallback 2: Grandes volumes em velas recentes                   |
//+------------------------------------------------------------------+
bool CheckHighVolumeCandlesFallback(double &buyScore, double &sellScore) {
    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    int copied = CopyRates(_Symbol, PERIOD_CURRENT, 0, 21, rates);
    if(copied < 21) return false;

// Calcular média móvel do volume (20 períodos, excluindo a atual)
    double avgVolume = 0;
    for(int i = 1; i <= 20; i++) {
        avgVolume += double(rates[i].tick_volume);
    }
    avgVolume /= 20.0;

    long currentVolume = rates[0].tick_volume;

// Se volume atual for pelo menos 2x a média
    if(currentVolume > 2.0 * avgVolume) {
        // Vela de alta
        if(rates[0].close > rates[0].open) {
            buyScore = 0.75;
            sellScore = 0.25;
            return true;
        }
        // Vela de baixa
        else if(rates[0].close < rates[0].open) {
            buyScore = 0.25;
            sellScore = 0.75;
            return true;
        }
        // Se for doji, ignora
    }
    return false;
}

//+------------------------------------------------------------------+
//| Fallback 3: Níveis de Suporte/Resistência com alta força        |
//+------------------------------------------------------------------+
bool CheckStrongSRLevelsFallback(double &buyScore, double &sellScore) {
    if(!InpUseSR || ArraySize(srLevels) == 0) return false;

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double currentPrice = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double proximity = 30 * point; // distância para considerar "próximo" (30 pontos)

    for(int i = 0; i < ArraySize(srLevels); i++) {
        // Só considera níveis com strength >= 8 (escala 0-10)
        if(srLevels[i].strength < 8) continue;

        double distance = MathAbs(currentPrice - srLevels[i].price);
        if(distance > proximity) continue;

        // Suporte forte (não é resistência)
        if(!srLevels[i].isResistance) {
            buyScore = 0.8;
            sellScore = 0.2;
            return true;
        }
        // Resistência forte
        else {
            buyScore = 0.2;
            sellScore = 0.8;
            return true;
        }
    }
    return false;
}

//+------------------------------------------------------------------+
//| Desenhar zona FVG no gráfico                                     |
//+------------------------------------------------------------------+
void DrawFVGZone(FVGZone &zone) {
    if(!InpUseFVG) return;

    string objName = zone.name;
    string labelName = zone.name + "_LABEL";

    color zoneColor = clrGray;
    if(zone.state == FVG_STATE_NORMAL)
        zoneColor = zone.isBullish ? InpColorFVG_Buy : InpColorFVG_Sell;
    else if(zone.state == FVG_STATE_MITIGATED)
        zoneColor = InpColorFVG_Mitigated;
    else if(zone.state == FVG_STATE_INVERTED)
        zoneColor = InpColorIFVG;
    else
        return;

    datetime expiry = zone.formationTime + InpFVGMaxAge * 60; // expira após InpFVGMaxAge minutos

    if(!ObjectCreate(0, objName, OBJ_RECTANGLE, 0, zone.formationTime, zone.lower, expiry, zone.upper)) {
        if(debugEhPermitido) Print("Falha ao criar objeto gráfico FVG: ", GetLastError());
        return;
    }

    ObjectSetInteger(0, objName, OBJPROP_COLOR, zoneColor);
    ObjectSetInteger(0, objName, OBJPROP_STYLE, STYLE_SOLID);
    ObjectSetInteger(0, objName, OBJPROP_WIDTH, 1);
    ObjectSetInteger(0, objName, OBJPROP_BACK, true);
    ObjectSetInteger(0, objName, OBJPROP_FILL, true);
    ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
    ObjectSetInteger(0, objName, OBJPROP_HIDDEN, true);
    ObjectSetInteger(0, objName, OBJPROP_BACK, true);

// Criar label (opcional)
    string labelText = StringFormat("%s | Gap: %.1f pts",
                                    zone.isBullish ? "BULLISH" : "BEARISH",
                                    (zone.upper - zone.lower) / SymbolInfoDouble(_Symbol, SYMBOL_POINT));
    if(zone.state == FVG_STATE_MITIGATED)
        labelText += " [MITIGATED]";
    else if(zone.state == FVG_STATE_INVERTED)
        labelText += " [INVERTED]";

    if(!ObjectCreate(0, labelName, OBJ_TEXT, 0, zone.formationTime, zone.upper)) {
        if(debugEhPermitido) Print("Falha ao criar label FVG: ", GetLastError());
        return;
    }
    ObjectSetString(0, labelName, OBJPROP_TEXT, labelText);
    ObjectSetInteger(0, labelName, OBJPROP_COLOR, zoneColor);
    ObjectSetInteger(0, labelName, OBJPROP_FONTSIZE, 8);
    ObjectSetInteger(0, labelName, OBJPROP_BACK, false);
    ObjectSetInteger(0, labelName, OBJPROP_SELECTABLE, false);
    ObjectSetInteger(0, labelName, OBJPROP_BACK, true);
    
}

//+------------------------------------------------------------------+
//| Atualizar visualização da zona FVG (estado, posição)            |
//+------------------------------------------------------------------+
void UpdateFVGVisual(FVGZone &zone) {
    if(!InpUseFVG) return;

    string objName = zone.name;
    string labelName = zone.name + "_LABEL";

// Verificar se objeto ainda existe
    if(ObjectFind(0, objName) < 0) return;

// Atualizar cor conforme estado
    color zoneColor = clrGray;
    if(zone.state == FVG_STATE_NORMAL)
        zoneColor = zone.isBullish ? InpColorFVG_Buy : InpColorFVG_Sell;
    else if(zone.state == FVG_STATE_MITIGATED)
        zoneColor = InpColorFVG_Mitigated;
    else if(zone.state == FVG_STATE_INVERTED)
        zoneColor = InpColorIFVG;
    else {
        // Se expirado, apagar objetos
        ObjectDelete(0, objName);
        ObjectDelete(0, labelName);
        return;
    }

    ObjectSetInteger(0, objName, OBJPROP_COLOR, zoneColor);

// Atualizar label se existir
    if(ObjectFind(0, labelName) >= 0) {
        string labelText = StringFormat("%s | Gap: %.1f pts",
                                        zone.isBullish ? "BULLISH" : "BEARISH",
                                        (zone.upper - zone.lower) / SymbolInfoDouble(_Symbol, SYMBOL_POINT));
        if(zone.state == FVG_STATE_MITIGATED)
            labelText += " [MITIGATED]";
        else if(zone.state == FVG_STATE_INVERTED)
            labelText += " [INVERTED]";

        ObjectSetString(0, labelName, OBJPROP_TEXT, labelText);
        ObjectSetInteger(0, labelName, OBJPROP_COLOR, zoneColor);
    }
}

//+------------------------------------------------------------------+
//| Verifica se pelo menos uma rede neural já está treinada         |
//+------------------------------------------------------------------+
bool IsMLTrained() {
    return (neuralNet1.samplesCollected >= InpMLMinSamples) ||
           (neuralNet2.samplesCollected >= InpMLMinSamples) ||
           (neuralNet3.samplesCollected >= InpMLMinSamples);
}

//+------------------------------------------------------------------+
//| Detecta Break of Structure e cria Order Blocks correspondentes  |
//| Deve ser chamada apenas em novo candle (índice 1 = candle fechado)|
//+------------------------------------------------------------------+
void DetectBOSOrderBlocks() {
    if(!InpUseOrderBlocks) return;
    if(ArraySize(swingPoints) < 2) return;

    // Dados do candle recém-fechado (índice 1)
    double closedHigh  = iHigh(_Symbol, PERIOD_CURRENT, 1);
    double closedLow   = iLow(_Symbol, PERIOD_CURRENT, 1);
    double closedClose = iClose(_Symbol, PERIOD_CURRENT, 1);
    double closedOpen  = iOpen(_Symbol, PERIOD_CURRENT, 1);

    double atr = 1.0;
    if(atrValid && ArraySize(bufferATR) > 0 && bufferATR[0] > 0)
        atr = bufferATR[0];

    // Rompimento mínimo: pelo menos 0.1 ATR além do swing point
    // para evitar falsos rompimentos por ruído de mercado
    double minBreakout = atr * 0.1;

    bool bullishBOS = false;
    bool bearishBOS = false;

    // Verificar BOS de alta: candle fechou ACIMA de um topo anterior
    for(int i = 0; i < ArraySize(swingPoints); i++) {
        if(!swingPoints[i].isHigh) continue;
        double swingHigh = swingPoints[i].price;

        // Condições para BOS bullish válido:
        // 1. O candle fechou acima do topo (não apenas tocou)
        // 2. O rompimento foi significativo (> minBreakout)
        // 3. O candle é bullish (confirma direção)
        if(closedClose > swingHigh + minBreakout &&
           closedClose > closedOpen) {
            bullishBOS = true;
            break;
        }
    }

    // Verificar BOS de baixa: candle fechou ABAIXO de um fundo anterior
    for(int i = 0; i < ArraySize(swingPoints); i++) {
        if(swingPoints[i].isHigh) continue;
        double swingLow = swingPoints[i].price;

        // Condições para BOS bearish válido:
        // 1. O candle fechou abaixo do fundo (não apenas tocou)
        // 2. O rompimento foi significativo (> minBreakout)
        // 3. O candle é bearish (confirma direção)
        if(closedClose < swingLow - minBreakout &&
           closedClose < closedOpen) {
            bearishBOS = true;
            break;
        }
    }

    // Criar Order Block apenas se houve BOS
    // O índice 1 é o candle que fez o BOS
    // AddOrderBlockFromBOS(1) pega o candle em 1+1=2 (candle ANTES do BOS)
    // que é a origem do movimento — o verdadeiro Order Block
    if(bullishBOS || bearishBOS) {
        AddOrderBlockFromBOS(1);

        if(debugEhPermitido)
            Print("BOS detectado: ", bullishBOS ? "BULLISH" : "BEARISH",
                  " | OB criado no candle anterior ao rompimento");
    }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick() {
    lastTickTimeGlobal = TimeCurrent();

    // ─────────────────────────────────────────────────────────────────────
    // [R11] ORDEM CORRIGIDA. As guardas de segurança e a atualização dos
    // buffers agora acontecem ANTES de qualquer detector.
    // Na v3.2.2 todo o bloco isNewCandle (FVG, swing points, CHoCH, Elliott,
    // Equal Levels, Breaker Blocks, SuperTrend, VWAP, Order Blocks) e o
    // UpdateBreakoutMomentumState() rodavam antes de UpdateIndicatorBuffers(),
    // lendo bufferATR/bufferADX/bufferMACD/bufferBB ainda com os valores do
    // candle ANTERIOR — exatamente nos detectores que mais dependem de ATR.
    // ─────────────────────────────────────────────────────────────────────
    if(!isInitialized || indicatorsCriticalFailure) {
        if(indicatorsCriticalFailure) {
            ObjectSetString(0, "_Status", OBJPROP_TEXT, "Status: FALHA CRÍTICA");
            ObjectSetInteger(0, "_Status", OBJPROP_COLOR, clrRed);
            ChartRedraw();
        }
        return;
    }

    if(!VerifyAllIndicators()) {
        indicatorsCriticalFailure = true;
        PrintDebug("ERRO: Indicadores inválidos detectados. PARANDO ROBÔ!");
        CloseAllPositions("Falha nos indicadores");
        return;
    }

    if(!UpdateIndicatorBuffers()) {
        indicatorsCriticalFailure = true;
        PrintDebug("ERRO CRÍTICO: Falha na atualização de buffers. ROBÔ PARADO.");
        CloseAllPositions("Falha crítica nos buffers");
        return;
    }

    if(handleMACDFast != INVALID_HANDLE)
        UpdateMACDFastBuffer();

    // O regime também precisa estar fresco antes dos detectores: o score de BB,
    // Premium/Discount, VI e vários gates dependem de currentRegime.
    if(InpUseMarketRegimeFilter) {
        // AdaptStrategyToRegime pode recriar os handles de ATR/RSI/BB. Quando
        // isso acontece os buffers recém-copiados ficam órfãos, então
        // recarregamos antes de seguir.
        if(AdaptStrategyToRegime()) {
            if(!UpdateIndicatorBuffers()) {
                PrintDebug("AVISO: buffers indisponíveis logo após troca de regime. "
                           "Aguardando o próximo tick.");
                return;
            }
        }
    }

    static datetime lastCandleTime = 0;
    datetime currentCandleTime = iTime(_Symbol, PERIOD_CURRENT, 0);
    bool isNewCandle = (currentCandleTime != lastCandleTime);

    if(isNewCandle) {
        lastCandleTime = currentCandleTime;
        // ── Detectar H4 Sweep e M5 Shift ─────────────────────────────
        static datetime lastH4SweepCheck = 0;
        datetime currentH4Candle = iTime(_Symbol, PERIOD_H4, 0);

        // Verificar sweep H4 apenas quando uma nova barra H4 fechar
        if(currentH4Candle != lastH4SweepCheck) {
            lastH4SweepCheck = currentH4Candle;

            bool sweepBull; double swLevel, tgtLevel;
            if(DetectH4LiquiditySweep(sweepBull, swLevel, tgtLevel)) {
                g_sweepShift.sweepDetected   = true;
                g_sweepShift.isBullishSweep  = sweepBull;
                g_sweepShift.sweepLevel      = swLevel;
                g_sweepShift.h4TargetLevel   = tgtLevel;
                g_sweepShift.sweepTime       = TimeCurrent();
                g_sweepShift.barsAfterSweep  = 0;
                g_sweepShift.shiftConfirmed  = false;
                g_sweepShift.fvgEntryReady   = false;
                g_sweepShift.maxBarsAfterSweep = 48; // 48 barras M5 = 4h
            }
        }

        // Atualizar contexto do sweep a cada nova barra M5
        if(g_sweepShift.sweepDetected && !g_sweepShift.shiftConfirmed) {
            g_sweepShift.barsAfterSweep++;

            // Expirou sem shift?
            if(g_sweepShift.barsAfterSweep > g_sweepShift.maxBarsAfterSweep) {
                g_sweepShift.sweepDetected = false;
                if(debugEhPermitido)
                    Print("H4 Sweep expirou sem shift M5 confirmado.");
            } else {
                // Verificar shift M5
                if(CheckM5ShiftAfterSweep(g_sweepShift.isBullishSweep)) {
                    g_sweepShift.shiftConfirmed  = true;
                    g_sweepShift.shiftTime       = TimeCurrent();
                    g_sweepShift.fvgEntryReady   = false; // resetar antes de verificar

                    // verificar se existe FVG compatível com a direção do shift
                    for(int fi = 0; fi < ArraySize(fvgZones); fi++) {
                        if(fvgZones[fi].state != FVG_STATE_NORMAL &&
                           fvgZones[fi].state != FVG_STATE_MITIGATED) continue;
                        if(fvgZones[fi].isBullish == g_sweepShift.isBullishSweep) {
                            g_sweepShift.fvgEntryReady = true;
                            if(debugEhPermitido)
                                Print("FVG ENTRY READY: Direção=",
                                      g_sweepShift.isBullishSweep ? "BULL" : "BEAR",
                                      " | FVG zona: ",
                                      DoubleToString(fvgZones[fi].lower, _Digits),
                                      " - ", DoubleToString(fvgZones[fi].upper, _Digits));
                            break;
                        }
                    }

                    if(debugEhPermitido)
                        Print("SETUP COMPLETO ATIVO: H4 Sweep + M5 Shift | ",
                              "Target H4=", DoubleToString(g_sweepShift.h4TargetLevel, _Digits),
                              " | FVG_Ready=", g_sweepShift.fvgEntryReady ? "SIM" : "NAO");
                }
            }

            // Resetar após TP atingido ou posição fechada
            if(g_sweepShift.shiftConfirmed && CountOpenPositions() == 0) {
                if(g_sweepShift.barsAfterSweep > g_sweepShift.maxBarsAfterSweep) {
                    g_sweepShift.sweepDetected  = false;
                    g_sweepShift.shiftConfirmed = false;
                }
            }
        }

        // Atualizar SuperTrend a cada nova vela
        if(InpUseSuperTrend)
            UpdateSuperTrend();

        // Calcular VWAP a cada nova vela
        if(InpUseVWAP)
            CalculateVWAP();

        // Calcular VWAP MTF (timeframe superior)
        if(InpUseVWAPMTF)
            CalculateVWAPMTF();

        // [R30] DetectSwingPoints agora é INCONDICIONAL e roda PRIMEIRO.
        // Antes só era chamado sob "InpUseMarketStructure || InpUseLiquidityGrab",
        // mas dependem dele: DetectCHoCH, DetectElliottWaves,
        // DetectHarmonicPattern, CheckM5ShiftAfterSweep, UpdateBOSContext,
        // DetectBOSOrderBlocks, GetMarketStructureScore e o SL estrutural de
        // CalculateRiskParameters. Com esses dois inputs desligados, todos
        // operavam sobre um array vazio, em silêncio.
        DetectSwingPoints(InpSRLookback);

        if(InpUseFVG)
            DetectFVGs();

        if(InpUseVI)
            DetectVolumeImbalances();

        // [R19] DetectBPRZones() removida: preenchia bprZones[] a cada candle e
        // GetBPRScore() jamais lia esse array — ele usa a sobreposição de dois
        // FVGs opostos, que é a definição correta de Balanced Price Range.

        // [R12] DetectBOSOrderBlocks depende de swingPoints. Antes rodava ACIMA
        // de DetectSwingPoints, ou seja, sempre com os swings do candle anterior.
        if(InpUseOrderBlocks) {
            DetectBOSOrderBlocks();
            CleanupOldOrderBlocks();
        }

        if(InpUseSR)
            CalculateSupportResistance();

        if(InpUseMarketStructure)
            UpdateBOSContext();

        // CHoCH — mais precoce que BOS
        DetectCHoCH();

        // Ondas de Elliott — análise a cada novo candle
        if(InpUseElliottWaves)
            DetectElliottWaves();

        // Equal Highs/Lows — alvos de liquidez institucional
        DetectEqualHighsLows();

        // Breaker Blocks — OBs invertidos
        if(InpUseOrderBlocks)
            DetectBreakerBlocks();
    }  // fim do bloco isNewCandle

    // BREAKOUT MOMENTUM — atualiza a cada tick (usa bar[0] viva).
    // Roda FORA do bloco isNewCandle para capturar spikes em tempo real, mas
    // agora DEPOIS de UpdateIndicatorBuffers() — ele compara o range da barra
    // viva contra bufferATR[1] e antes lia o ATR desatualizado.
    UpdateBreakoutMomentumState();

    CheckNewDay();
    UpdateDashboard();

    // Filtros abaixo autorizam ou bloqueiam apenas NOVAS entradas.
    // A gestão de posições permanece ativa em qualquer horário/regime.
    bool allowNewEntries = true;
    if(isDailyLimitReached) allowNewEntries = false;
    if(!IsWithinTradingHours()) allowNewEntries = false;
    if(!IsTradingDay()) allowNewEntries = false;

    // [R14] O bypass de spread do Breakout Momentum ficava inalcançável: este
    // CheckSpread() barrava a entrada e o OnTick retornava antes de
    // GenerateWeightedSignal(), onde o bypass estava implementado. Agora o
    // limite do BM é aplicado aqui, no ponto que realmente decide.
    if(!CheckSpread(InpUseBreakoutMomentum && g_bm.active)) allowNewEntries = false;

    if(InpUseNewsFilter) {
        CheckEconomicCalendar();
        if(isNewsTime) {
            static datetime lastNewsNotif = 0;
            if(TimeCurrent() - lastNewsNotif > 1800) { // notificar a cada 30 min
                lastNewsNotif = TimeCurrent();
                SendNotification(StringFormat("📰 FILTRO NOTÍCIA ATIVO: %s | Trades bloqueados", _Symbol));
            }
            if(InpCloseBeforeNews)
                CloseAllPositions("Notícia de alto impacto");
            allowNewEntries = false;
        }
    }

    // [R11] O bloco de detecção de regime que existia aqui foi promovido para
    // o topo do OnTick — os detectores do bloco isNewCandle dependem de
    // currentRegime e antes o liam com um tick de atraso.

    CleanClosedTradesData();
    ReconcileOpenRiskRecords();
    ManageOpenPositions();

    if(!allowNewEntries) return;

    int openPositions = CountOpenPositions();
    if(openPositions >= InpMaxConcurrentPositions) {
        UpdateDashboardMessage("Máximo de posições atingido: " +
                               IntegerToString(openPositions));
        return;
    }

    if(aguardandoExecucao) {
        // [R36] Se a posição pendente já materializou, libera imediatamente
        // em vez de esperar o timeout inteiro.
        if(CountOpenPositions() > 0) {
            aguardandoExecucao = false;
            aguardandoSince    = 0;
            ReconcileOpenRiskRecords();
        }
        // Timeout — se ficou preso por mais de EXEC_TIMEOUT_SEC, libera
        else if(TimeCurrent() - aguardandoSince >= EXEC_TIMEOUT_SEC) {
            aguardandoExecucao = false;
            aguardandoSince    = 0;
            if(debugEhPermitido)
                Print("EXEC_TIMEOUT: aguardandoExecucao liberado por timeout (",
                      EXEC_TIMEOUT_SEC, "s)");
        } else {
            UpdateDashboardMessage("Aguardando confirmação da ordem...");
            return;
        }
    }

    if(TimeCurrent() - stats.lastTradeTime < InpDelayBetweenTrades) {
        static datetime lastDelayLog = 0;
        if(TimeCurrent() - lastDelayLog >= 10) {
            lastDelayLog = TimeCurrent();
            if(debugEhPermitido)
                Print("BLOQUEIO DELAY: aguardando ",
                      InpDelayBetweenTrades - (int)(TimeCurrent() - stats.lastTradeTime), "s");
        }
        return;
    }

    if(stats.totalTrades >= InpMaxDailyTrades) {
        UpdateDashboardMessage("Limite diário de trades atingido");
        return;
    }

    SignalData signalData = GenerateWeightedSignal();

    // ── FIX #2: Bloquear posição na direção oposta ─────────────────
    // Colocado APÓS GenerateWeightedSignal() para signalData estar declarado
    // Evita abrir BUY se há SELL aberto e vice-versa
    if(openPositions > 0 && signalData.signal != SIGNAL_NONE) {
        for(int _chk = PositionsTotal() - 1; _chk >= 0; _chk--) {
            if(!positionInfo.SelectByIndex(_chk)) continue;
            if(positionInfo.Symbol() != _Symbol || positionInfo.Magic() != InpMagicNumber) continue;
            long existingType = positionInfo.PositionType();
            bool conflict =
                (signalData.signal == SIGNAL_BUY  && existingType == POSITION_TYPE_SELL) ||
                (signalData.signal == SIGNAL_SELL && existingType == POSITION_TYPE_BUY);
            if(conflict) {
                static datetime lastOppLog = 0;
                if(TimeCurrent() - lastOppLog > 30) {
                    lastOppLog = TimeCurrent();
                    if(debugEhPermitido)
                        Print("BLOQUEIO: sinal ", EnumToString(signalData.signal),
                              " bloqueado — posição oposta aberta (ticket=",
                              positionInfo.Ticket(), ")");
                }
                UpdateDashboardMessage("Bloqueado: posição oposta em aberto");
                return;
            }
        }
    }

    // ========== CONFIRMAÇÃO DE VELAS CONSECUTIVAS (FIX T4) ==========
    static datetime lastSignalCandleTime = 0;
    static ENUM_SIGNAL_TYPE lastSignalDirection = SIGNAL_NONE;

    int riding = DetectBBRiding();
    bool inRiding = (riding ==  1 && signalData.signal == SIGNAL_BUY) ||
                    (riding == -1 && signalData.signal == SIGNAL_SELL);

    // FIX T4 + DISPLACEMENT: 1-vela quando tendência forte OU deslocamento detectado
    bool strongTrendFast = false;
    if(adxValid && ArraySize(bufferADX)>0 &&
       ArraySize(bufferADXPlus)>0 && ArraySize(bufferADXMinus)>0) {
        double adxNow   = bufferADX[0];
        double diPlusN  = bufferADXPlus[0];
        double diMinusN = bufferADXMinus[0];
        double ratioN   = (signalData.signal == SIGNAL_BUY) ?
                          (diMinusN > 0 ? diPlusN/diMinusN : 99.0) :
                          (diPlusN  > 0 ? diMinusN/diPlusN : 99.0);
        double adxThresh = (assetConfig.category == CAT_METALS) ? 32.0 : 35.0;
        strongTrendFast = (adxNow >= adxThresh && ratioN >= 1.5);
    }

    // Verificar se há displacement em curso (início de movimento)
    double dispSz = 0.0;
    int dispDir = DetectDisplacement(dispSz);
    bool displacementAligned = (dispDir ==  1 && signalData.signal == SIGNAL_BUY) ||
                                (dispDir == -1 && signalData.signal == SIGNAL_SELL);
    // Verificar BB squeeze release
    double sqRatio = 0.0;
    bool squeezeReleased = DetectBBSqueeze(sqRatio) && sqRatio > 1.3; // BB expandindo > 30%

    // 1-vela quando: tendência forte OU displacement OU squeeze release com signal
    bool requireTwoCandles = !inRiding && !strongTrendFast &&
                             !displacementAligned && !squeezeReleased;

    // BREAKOUT MOMENTUM: threshold reduzido (45 vs InpMinConfluence normal)
    // Spike explosivo dispensa confluência alta pois o próprio momentum é o sinal
    int effectiveMinConfluence = InpMinConfluence;
    if(InpUseBreakoutMomentum && g_bm.active)
        effectiveMinConfluence = MathMin(InpMinConfluence, 45);

    if(signalData.signal != SIGNAL_NONE && signalData.confluence >= effectiveMinConfluence) {
        datetime currentCandle = iTime(_Symbol, PERIOD_CURRENT, 0); // FIX: restaurado após refactor BM

        // Num spike explosivo, aguardar 2 velas significa perder metade do movimento
        bool bmForce1Candle = (InpUseBreakoutMomentum && g_bm.active);
        if(bmForce1Candle && InpBMPrintLog)
            Print("BREAKOUT_MOMENTUM: forçando entrada 1-vela | score=",
                  DoubleToString(g_bm.score,2), " body=", DoubleToString(g_bm.bodyPct*100,0), "%");

        if(inRiding || !requireTwoCandles || bmForce1Candle) {
            lastSignalDirection  = SIGNAL_NONE;
            lastSignalCandleTime = 0;
            if(debugEhPermitido && !inRiding)
                Print("FAST_CONFIRM 1-vela | ADX=",
                      adxValid&&ArraySize(bufferADX)>0?DoubleToString(bufferADX[0],1):"N/A",
                      " | ", EnumToString(signalData.signal));
        }
        else if(lastSignalDirection == signalData.signal && currentCandle == lastSignalCandleTime) {
            return;
        }
        else if(lastSignalDirection == signalData.signal && currentCandle > lastSignalCandleTime) {
            lastSignalDirection  = SIGNAL_NONE;
            lastSignalCandleTime = 0;
        }
        else {
            lastSignalDirection  = signalData.signal;
            lastSignalCandleTime = currentCandle;
            if(debugEhPermitido)
                Print("Sinal ", EnumToString(signalData.signal),
                      " detectado. Aguardando 2ª vela (2v=", requireTwoCandles?"S":"N", ")");
            return;
        }
    } else {
        lastSignalDirection  = SIGNAL_NONE;
        lastSignalCandleTime = 0;
    }

    static int debugCounter = 0;
    if(signalData.signal == SIGNAL_NONE && debugCounter % 10 == 0) {
        if(debugEhPermitido)
            Print("DEBUG [", debugCounter, "] SINAL REJEITADO: ", signalData.reason,
                  " | Conf: ", signalData.confluence,
                  " | Regime: ", EnumToString(currentRegime));
    }
    debugCounter++;

    if(signalData.signal != SIGNAL_NONE && signalData.confluence >= effectiveMinConfluence) {
        if(InpUseML) {
            if(IsMLTrained()) {
                double predictions[];
                signalData.mlPrediction = GetEnsembleMLPrediction(predictions);

                double mlConfidence = InpUseEnsembleML ?
                                      MathAbs(signalData.mlPrediction - 0.5) * 2 :
                                      MathAbs(signalData.mlPrediction - 0.5);

                if(mlConfidence < InpMLConfidenceThreshold) {
                    if(debugEhPermitido)
                        Print("ML não confirma o sinal. Confiança: ",
                              DoubleToString(mlConfidence, 3));
                    return;
                }

                bool mlAlign =
                    (signalData.signal == SIGNAL_BUY  && signalData.mlPrediction > 0.5) ||
                    (signalData.signal == SIGNAL_SELL && signalData.mlPrediction < 0.5);

                if(!mlAlign) {
                    PrintDebug("ML Ensemble contradiz o sinal técnico");
                    return;
                }
            }
        }

        // Reversão
        ENUM_SIGNAL_TYPE reversalSig = GetReversalSignal();
        if(reversalSig != SIGNAL_NONE) {
            if(signalData.signal == reversalSig) {
                signalData.reason     += "REVERSAL_CONFIRMADO(score:4/4);";
                signalData.confidence  = MathMin(signalData.confidence * 1.1, 1.0);
                ExecuteTrade(signalData);
                ResetReversalAfterEntry();
                return;
            } else {
                if(debugEhPermitido)
                    Print("REVERSAL: Aguardando alinhamento técnico | ",
                          "RevDir=", EnumToString(reversalSig),
                          " TechDir=", EnumToString(signalData.signal));
                return;
            }
        }

        // [R27] Filtro RSI+BB duplicado REMOVIDO.
        // A seção 11 de GenerateWeightedSignal já faz esta checagem, com
        // limiares mais completos (hard stops em 65/70/72, vetos de MA200,
        // zonas BB e overrides por DI). A cópia que existia aqui usava outros
        // números (63/72 com override de DI 2.5x) e podia liberar uma entrada
        // que a seção 11 tinha acabado de reprovar — ou vice-versa. Manter
        // duas fontes de verdade para a mesma regra era a causa de decisões
        // aparentemente contraditórias no log.

        // Executa o trade
        ExecuteTrade(signalData);

        // BREAKOUT MOMENTUM: registrar entrada para ativar cooldown
        if(InpUseBreakoutMomentum && g_bm.active)
            RegisterBreakoutMomentumEntry();

    } else if(signalData.signal != SIGNAL_NONE) {
        static datetime lastConfLog = 0;
        if(TimeCurrent() - lastConfLog >= 5) {
            lastConfLog = TimeCurrent();
            if(debugEhPermitido)
                Print("BLOQUEIO CONFLUENCE: sinal=", EnumToString(signalData.signal),
                      " | confluence=", signalData.confluence,
                      " | minimo=", InpMinConfluence);
        }
    }
}

//+------------------------------------------------------------------+
//| Evento disparado sempre que o Depth of Market muda               |
//+------------------------------------------------------------------+
void OnBookEvent(const string &symbol) {
// Filtra apenas o símbolo que nos interessa
    if(symbol != _Symbol) return;

    MqlBookInfo bookArray[];
    if(MarketBookGet(symbol, bookArray)) {
        ProcessDOM(bookArray);
    }
}

//+------------------------------------------------------------------+
//| Expert timer function (Watchdog + Monitor de Notícias + Verificacao de Conta)           |
//+------------------------------------------------------------------+
void OnTimer() {
// --- WATCHDOG DE CONEXÃO (já existente) ---
    if(!InpEnableWatchdog) return;
    if(!isInitialized) return;

    datetime currentTime = TimeCurrent();

    if(currentTime - lastTickTimeGlobal > InpWatchdogTimeout) {
        if(!isConnectionAlertSent) {
            string alertMsg = StringFormat("🔴 ALERTA CONEXÃO: %s | Sem ticks há %d segundos | Verifique sua internet/VPS",
                                           _Symbol, (currentTime - lastTickTimeGlobal));

            SendNotification(alertMsg);
            Alert(alertMsg);
            Print(alertMsg);

            isConnectionAlertSent = true;
        }

        if(InpWatchdogAttemptRecovery && connectionRecoveryAttempts < MAX_RECOVERY_ATTEMPTS) {
            AttemptConnectionRecovery();   // Esta função agora agenda a recuperação, sem Sleep
        }
    } else {
        if(isConnectionAlertSent) {
            string recoveryMsg = StringFormat("✅ CONEXÃO RESTABELECIDA: %s | Recuperado após %d segundos",
                                              _Symbol, (currentTime - lastTickTimeGlobal));

            Print(recoveryMsg);
            SendNotification(recoveryMsg);

            isConnectionAlertSent = false;
            connectionRecoveryAttempts = 0;
        }
    }

// --- NOVO: EXECUÇÃO DA RECUPERAÇÃO AGENDADA (sem Sleep) ---
    if(recoveryWaiting && currentTime - recoveryStartTime >= 1) { // Aguarda 1 segundo
        recoveryWaiting = false;   // Reseta o flag

        // Fecha posições apenas se necessário (opcional, dependendo da estratégia)
        if(CountOpenPositions() > 0) {
            Print("Fechando ", CountOpenPositions(), " posições por segurança durante recuperação...");
            CloseAllPositions("Recuperação de conexão");
        }

        // Reinicializa os indicadores
        ReleaseIndicators();

        if(handleATR_FVG != INVALID_HANDLE) {
            IndicatorRelease(handleATR_FVG);
            handleATR_FVG = INVALID_HANDLE;
        }

        if(InitializeIndicators()) {
            indicatorsCriticalFailure = false;
            Print("✅ Indicadores recuperados com sucesso!");
            SendNotification("Indicadores do robô " + _Symbol + " recuperados.");

            if(UpdateIndicatorBuffers()) {
                Print("✅ Buffers dos indicadores atualizados.");
            }
        } else {
            Print("❌ Falha na recuperação dos indicadores.");
            // Mantém indicatorsCriticalFailure = true, o robô continuará parado
        }
    }

// --- MONITORAMENTO DE EVENTOS ECONÔMICOS (já existente) ---
    if(InpUseNewsFilter && g_eventMonitored && g_monitoredEventId != 0) {
        MonitorSpecificEvent(g_monitoredEventId);
    }

    if(MQLInfoInteger(MQL_TESTER))
        return;

    if(TimeCurrent() - ultimaVerificacao < 1 * 3600)
        return;

    ultimaVerificacao = TimeCurrent();
    long currentAccount = AccountInfoInteger(ACCOUNT_LOGIN);
    if(!ContaAutorizada(currentAccount)) {
        ExpertRemove();
    }
}

//+------------------------------------------------------------------+
//| Tentativa de Recuperação de Conexão                              |
//+------------------------------------------------------------------+
void AttemptConnectionRecovery() {
    connectionRecoveryAttempts++;
    Print("Tentativa de recuperação ", connectionRecoveryAttempts, "/", MAX_RECOVERY_ATTEMPTS);

    MqlTick last_tick;
    if(SymbolInfoTick(_Symbol, last_tick)) {
        Print("✅ Dados do símbolo atualizados. Bid: ", last_tick.bid, " | Ask: ", last_tick.ask);
    }

    if(indicatorsCriticalFailure) {
        Print("Reinicializando indicadores em 1 segundo...");
        recoveryStartTime = TimeCurrent();   // Marca o início da espera
        recoveryWaiting = true;               // Ativa o flag para o OnTimer
        // Não faz mais a reinicialização imediata – será feita no próximo timer
        return;
    }

// Se não houver falha crítica, apenas atualiza o dashboard (opcional)
    if(ObjectFind(0, "_Status") >= 0) {
        ObjectSetString(0, "_Status", OBJPROP_TEXT, "Status: RECUPERANDO...");
        ObjectSetInteger(0, "_Status", OBJPROP_COLOR, clrOrange);
        ChartRedraw();
    }
}

//+------------------------------------------------------------------+
//| INICIALIZAR REDES NEURAIS (ENSEMBLE)                              |
//+------------------------------------------------------------------+
void InitializeNeuralNetworks() {
    int inputs  = 30;
    int neurons = InpMLNeurons;

    double scaleInput  = MathSqrt(2.0 / (inputs + neurons));
    double scaleHidden = MathSqrt(2.0 / (neurons + neurons));
    double scaleOutput = MathSqrt(2.0 / (neurons + 1));

    // Macro-like helper via lambda não existe em MQL5 — repetir para cada rede

    // ===== REDE 1 =====
    neuralNet1.neurons = neurons;
    ArrayResize(neuralNet1.inputWeights,          inputs  * neurons);
    ArrayResize(neuralNet1.hiddenWeights,          neurons * neurons);
    ArrayResize(neuralNet1.outputWeights,          neurons);
    ArrayResize(neuralNet1.hiddenBias,             neurons);
    ArrayResize(neuralNet1.hiddenBias2,            neurons);
    ArrayResize(neuralNet1.velocityInputWeights,   inputs  * neurons);
    ArrayResize(neuralNet1.velocityHiddenWeights,  neurons * neurons);
    ArrayResize(neuralNet1.velocityOutputWeights,  neurons);
    ArrayResize(neuralNet1.velocityBias,           neurons);
    ArrayResize(neuralNet1.velocityBias1,          neurons); // FIX #4

    for(int i = 0; i < inputs; i++)
        for(int j = 0; j < neurons; j++) {
            int idx = i * neurons + j;
            neuralNet1.inputWeights[idx]         = (MathRand() / 32767.0 - 0.5) * scaleInput;
            neuralNet1.velocityInputWeights[idx] = 0.0;
        }
    for(int i = 0; i < neurons; i++) {
        for(int j = 0; j < neurons; j++) {
            int idx = i * neurons + j;
            neuralNet1.hiddenWeights[idx]         = (MathRand() / 32767.0 - 0.5) * scaleHidden;
            neuralNet1.velocityHiddenWeights[idx] = 0.0;
        }
        neuralNet1.outputWeights[i]         = (MathRand() / 32767.0 - 0.5) * scaleOutput;
        neuralNet1.velocityOutputWeights[i] = 0.0;
        neuralNet1.hiddenBias[i]            = 0.0;
        neuralNet1.hiddenBias2[i]           = 0.0;
        neuralNet1.velocityBias[i]          = 0.0;
        neuralNet1.velocityBias1[i]         = 0.0; // FIX #4
    }
    neuralNet1.learningRate = InpMLLearningRate;

    // ===== REDE 2 =====
    neuralNet2.neurons = neurons;
    ArrayResize(neuralNet2.inputWeights,          inputs  * neurons);
    ArrayResize(neuralNet2.hiddenWeights,          neurons * neurons);
    ArrayResize(neuralNet2.outputWeights,          neurons);
    ArrayResize(neuralNet2.hiddenBias,             neurons);
    ArrayResize(neuralNet2.hiddenBias2,            neurons);
    ArrayResize(neuralNet2.velocityInputWeights,   inputs  * neurons);
    ArrayResize(neuralNet2.velocityHiddenWeights,  neurons * neurons);
    ArrayResize(neuralNet2.velocityOutputWeights,  neurons);
    ArrayResize(neuralNet2.velocityBias,           neurons);
    ArrayResize(neuralNet2.velocityBias1,          neurons); // FIX #4

    for(int i = 0; i < inputs; i++)
        for(int j = 0; j < neurons; j++) {
            int idx = i * neurons + j;
            neuralNet2.inputWeights[idx]         = (MathRand() / 32767.0 - 0.5) * scaleInput;
            neuralNet2.velocityInputWeights[idx] = 0.0;
        }
    for(int i = 0; i < neurons; i++) {
        for(int j = 0; j < neurons; j++) {
            int idx = i * neurons + j;
            neuralNet2.hiddenWeights[idx]         = (MathRand() / 32767.0 - 0.5) * scaleHidden;
            neuralNet2.velocityHiddenWeights[idx] = 0.0;
        }
        neuralNet2.outputWeights[i]         = (MathRand() / 32767.0 - 0.5) * scaleOutput;
        neuralNet2.velocityOutputWeights[i] = 0.0;
        neuralNet2.hiddenBias[i]            = 0.0;
        neuralNet2.hiddenBias2[i]           = 0.0;
        neuralNet2.velocityBias[i]          = 0.0;
        neuralNet2.velocityBias1[i]         = 0.0; // FIX #4
    }
    neuralNet2.learningRate = InpMLLearningRate * 0.8;

    // ===== REDE 3 =====
    neuralNet3.neurons = neurons;
    ArrayResize(neuralNet3.inputWeights,          inputs  * neurons);
    ArrayResize(neuralNet3.hiddenWeights,          neurons * neurons);
    ArrayResize(neuralNet3.outputWeights,          neurons);
    ArrayResize(neuralNet3.hiddenBias,             neurons);
    ArrayResize(neuralNet3.hiddenBias2,            neurons);
    ArrayResize(neuralNet3.velocityInputWeights,   inputs  * neurons);
    ArrayResize(neuralNet3.velocityHiddenWeights,  neurons * neurons);
    ArrayResize(neuralNet3.velocityOutputWeights,  neurons);
    ArrayResize(neuralNet3.velocityBias,           neurons);
    ArrayResize(neuralNet3.velocityBias1,          neurons); // FIX #4

    for(int i = 0; i < inputs; i++)
        for(int j = 0; j < neurons; j++) {
            int idx = i * neurons + j;
            neuralNet3.inputWeights[idx]         = (MathRand() / 32767.0 - 0.5) * scaleInput;
            neuralNet3.velocityInputWeights[idx] = 0.0;
        }
    for(int i = 0; i < neurons; i++) {
        for(int j = 0; j < neurons; j++) {
            int idx = i * neurons + j;
            neuralNet3.hiddenWeights[idx]         = (MathRand() / 32767.0 - 0.5) * scaleHidden;
            neuralNet3.velocityHiddenWeights[idx] = 0.0;
        }
        neuralNet3.outputWeights[i]         = (MathRand() / 32767.0 - 0.5) * scaleOutput;
        neuralNet3.velocityOutputWeights[i] = 0.0;
        neuralNet3.hiddenBias[i]            = 0.0;
        neuralNet3.hiddenBias2[i]           = 0.0;
        neuralNet3.velocityBias[i]          = 0.0;
        neuralNet3.velocityBias1[i]         = 0.0; // FIX #4
    }
    neuralNet3.learningRate = InpMLLearningRate * 1.2;

    if(debugEhPermitido)
        Print("Redes neurais inicializadas | Inputs: ", inputs,
              " | Neurônios: ", neurons,
              " | LR: Net1=", DoubleToString(neuralNet1.learningRate, 4),
              " Net2=", DoubleToString(neuralNet2.learningRate, 4),
              " Net3=", DoubleToString(neuralNet3.learningRate, 4));
}

//+------------------------------------------------------------------+
//| FUNÇÕES DE ATIVAÇÃO                                               |
//+------------------------------------------------------------------+
double Activate(double x) {
    return x > 0 ? x : 0.01 * x;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
double ActivateDerivative(double x) {
    return x > 0 ? 1.0 : 0.01;
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
double Sigmoid(double x) {
    return 1.0 / (1.0 + MathExp(-MathMax(-500, MathMin(500, x))));
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
double SigmoidDerivative(double x) {
    double s = Sigmoid(x);
    return s * (1.0 - s);
}

//+------------------------------------------------------------------+
//| EXTRAIR FEATURES AVANÇADAS                                        |
//+------------------------------------------------------------------+
void ExtractFeatures(double &features[]) {
    ArrayResize(features, 30);   // ATUALIZADO: era 26
    ArrayInitialize(features, 0.0);

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    double atr = 0.001;
    if(atrValid && ArraySize(bufferATR) > 0 && bufferATR[0] > 0)
        atr = bufferATR[0];

    // --- Features 0-21: mantidas igual ao original ---

    // Feature 0: RSI [-1, 1]
    features[0] = rsiValid && ArraySize(bufferRSI) > 0 ?
                  MathMax(-1.0, MathMin(1.0, (bufferRSI[0] - 50.0) / 20.0)) : 0.0;

    // Feature 1: MACD [-1, 1]
    features[1] = macdValid && ArraySize(bufferMACD) > 0 ?
                  MathTanh(bufferMACD[0] * 100.0) : 0.0;

    // Feature 2: ADX [0, 1]
    features[2] = adxValid && ArraySize(bufferADX) > 0 ?
                  MathMin(bufferADX[0] / 60.0, 1.0) : 0.0;

    // Feature 3: Stoch K [0, 1]
    features[3] = stochValid && ArraySize(bufferStochK) > 0 ?
                  bufferStochK[0] / 100.0 : 0.5;

    // Feature 4: Stoch D [0, 1]
    features[4] = stochValid && ArraySize(bufferStochD) > 0 ?
                  bufferStochD[0] / 100.0 : 0.5;

    // Feature 5: CCI [-1, 1]
    features[5] = cciValid && ArraySize(bufferCCI) > 0 ?
                  MathMax(-1.0, MathMin(1.0, bufferCCI[0] / 200.0)) : 0.0;

    // Feature 6: Williams %R [0, 1]
    features[6] = williamsValid && ArraySize(bufferWilliams) > 0 ?
                  MathMax(0.0, MathMin(1.0, (bufferWilliams[0] + 100.0) / 100.0)) : 0.5;

    // Feature 7: Distância MA9 em ATR [-5, 5]
    features[7] = ma9Valid && ArraySize(bufferMA9) > 0 && atr > 0 ?
                  MathMax(-5.0, MathMin(5.0, (bid - bufferMA9[0]) / atr)) : 0.0;

    // Feature 8: Distância MA21 em ATR [-5, 5]
    features[8] = ma21Valid && ArraySize(bufferMA21) > 0 && atr > 0 ?
                  MathMax(-5.0, MathMin(5.0, (bid - bufferMA21[0]) / atr)) : 0.0;

    // Feature 9: Distância MA50 em ATR [-5, 5]
    features[9] = ma50Valid && ArraySize(bufferMA50) > 0 && atr > 0 ?
                  MathMax(-5.0, MathMin(5.0, (bid - bufferMA50[0]) / atr)) : 0.0;

    // Feature 10: Distância MA200 em ATR [-5, 5]
    features[10] = ma200Valid && ArraySize(bufferMA200) > 0 && atr > 0 ?
                   MathMax(-5.0, MathMin(5.0, (bid - bufferMA200[0]) / atr)) : 0.0;

    // Feature 11: Posição nas Bollinger Bands [0, 1]
    if(bbValid && ArraySize(bufferBBUpper) > 0 && ArraySize(bufferBBLower) > 0) {
        double bbRange = bufferBBUpper[0] - bufferBBLower[0];
        features[11] = bbRange != 0 ?
                       MathMax(0.0, MathMin(1.0, (bid - bufferBBLower[0]) / bbRange)) : 0.5;
    } else features[11] = 0.5;

    // Feature 12: Momentum RSI [-1, 1]
    features[12] = rsiValid && ArraySize(bufferRSI) > 1 ?
                   MathMax(-1.0, MathMin(1.0, (bufferRSI[0] - bufferRSI[1]) / 10.0)) : 0.0;

    // Feature 13: Momentum MACD [-1, 1]
    features[13] = macdValid && ArraySize(bufferMACD) > 1 ?
                   MathTanh((bufferMACD[0] - bufferMACD[1]) * 100.0) : 0.0;

    // Feature 14: Diferença DI+/DI- [-1, 1]
    if(adxValid && ArraySize(bufferADXPlus) > 0 && ArraySize(bufferADXMinus) > 0) {
        double diTotal = bufferADXPlus[0] + bufferADXMinus[0];
        features[14] = diTotal > 0 ?
                       (bufferADXPlus[0] - bufferADXMinus[0]) / diTotal : 0.0;
    } else features[14] = 0.0;

    // Feature 15: Volatilidade relativa [0, 1]
    features[15] = bid > 0 && atr > 0 ?
                   MathMax(0.0, MathMin(1.0, (atr / bid) * 100.0 / 5.0)) : 0.5;

    // Feature 16: MA9 > MA21 [0/1]
    features[16] = ma9Valid && ma21Valid &&
                   ArraySize(bufferMA9) > 0 && ArraySize(bufferMA21) > 0 ?
                   (bufferMA9[0] > bufferMA21[0] ? 1.0 : 0.0) : 0.5;

    // Feature 17: MA21 > MA50 [0/1]
    features[17] = ma21Valid && ma50Valid &&
                   ArraySize(bufferMA21) > 0 && ArraySize(bufferMA50) > 0 ?
                   (bufferMA21[0] > bufferMA50[0] ? 1.0 : 0.0) : 0.5;

    // Feature 18: MA50 > MA200 [0/1]
    features[18] = ma50Valid && ma200Valid &&
                   ArraySize(bufferMA50) > 0 && ArraySize(bufferMA200) > 0 ?
                   (bufferMA50[0] > bufferMA200[0] ? 1.0 : 0.0) : 0.5;

    // Feature 19: ADX > limiar [0/1]
    features[19] = adxValid && ArraySize(bufferADX) > 0 ?
                   (bufferADX[0] > InpADXMinStrength ? 1.0 : 0.0) : 0.5;

    // Feature 20: Histograma MACD crescendo [0/1]
    features[20] = macdValid && ArraySize(bufferMACDHist) > 1 ?
                   (bufferMACDHist[0] > bufferMACDHist[1] ? 1.0 : 0.0) : 0.5;

    // Feature 21: Volume relativo [0, 1]
    {
        long volume[];
        ArraySetAsSeries(volume, true);
        if(CopyTickVolume(_Symbol, PERIOD_CURRENT, 0, 20, volume) >= 20) {
            long sumVol = 0;
            for(int i = 0; i < 20; i++) sumVol += volume[i];
            long avgVol = sumVol / 20;
            features[21] = avgVol > 0 ?
                           MathMax(0.0, MathMin(1.0, (double)volume[0] / (double)avgVol / 3.0)) : 0.5;
        } else features[21] = 0.5;
    }

    // --- Features 22-25: Regime one-hot (NOVO — substitui encoding linear) ---
    // Cada feature é 1.0 apenas para o regime correspondente, 0.0 caso contrário.
    // Elimina a ambiguidade do encoding original (UNKNOWN=4→1.0 era igual ao max).

    features[22] = (currentRegime == REGIME_TRENDING_UP)   ? 1.0 : 0.0;
    features[23] = (currentRegime == REGIME_TRENDING_DOWN) ? 1.0 : 0.0;
    features[24] = (currentRegime == REGIME_RANGING)        ? 1.0 : 0.0;
    features[25] = (currentRegime == REGIME_VOLATILE)       ? 1.0 : 0.0;
    // REGIME_UNKNOWN → todas as 4 features = 0.0 (vetor nulo = sinal neutro)

    // Feature 26: MFI [0, 1] (era feature 24)
    features[26] = mfiValid && ArraySize(bufferMFI) > 0 ?
                   MathMax(0.0, MathMin(1.0, bufferMFI[0] / 100.0)) : 0.5;

    // Feature 27: Momentum do preço [-1, 1] (era feature 25)
    {
        double close0 = iClose(_Symbol, PERIOD_CURRENT, 0);
        double close5 = iClose(_Symbol, PERIOD_CURRENT, 5);
        features[27] = close5 > 0 ? MathTanh((close0 - close5) / close5 * 100.0) : 0.0;
    }

    // Feature 28: Ciclo horário — seno (era feature 23)
    {
        MqlDateTime dt;
        TimeToStruct(TimeCurrent(), dt);
        features[28] = MathSin(2.0 * M_PI * dt.hour / 24.0);
    }

    // Feature 29: Ciclo horário — cosseno (NOVO — complementa o seno)
    // Sem o cosseno, horas simétricas como 6h e 18h teriam o mesmo seno.
    // Com seno+cosseno, cada hora tem coordenadas únicas no círculo unitário.
    {
        MqlDateTime dt;
        TimeToStruct(TimeCurrent(), dt);
        features[29] = MathCos(2.0 * M_PI * dt.hour / 24.0);
    }

    // Verificação final de integridade
    for(int i = 0; i < 30; i++) {
        if(!MathIsValidNumber(features[i]) || MathAbs(features[i]) > 100.0) {
            if(debugEhPermitido)
                Print("AVISO: Feature ", i, " inválida (", features[i], "). Resetando para 0.");
            features[i] = 0.0;
        }
    }
}

//+------------------------------------------------------------------+
//| PREDIÇÃO ENSEMBLE ML                                              |
//+------------------------------------------------------------------+
double GetEnsembleMLPrediction(double &individualPredictions[]) {
    ArrayResize(individualPredictions, 3);

    double features[];
    ExtractFeatures(features);

// Predição de cada rede
    individualPredictions[0] = PredictSingleNetwork(neuralNet1, features);
    individualPredictions[1] = PredictSingleNetwork(neuralNet2, features);
    individualPredictions[2] = PredictSingleNetwork(neuralNet3, features);

// [R29] Média ponderada com PISO de acurácia. net.accuracy = net.winRate, e
// winRate decai por EMA (*0.99) a cada perda sem limite inferior: numa
// sequência ruim as três acurácias tendem a zero e totalWeight fica próximo de
// 0 — a proteção antiga "if(totalWeight == 0)" só capturava o zero exato, então
// a divisão acabava explodindo a predição. O piso mantém o ensemble estável.
    const double MIN_NET_WEIGHT = 0.05;
    double w1 = MathMax(neuralNet1.accuracy, MIN_NET_WEIGHT);
    double w2 = MathMax(neuralNet2.accuracy, MIN_NET_WEIGHT);
    double w3 = MathMax(neuralNet3.accuracy, MIN_NET_WEIGHT);

    double totalWeight = w1 + w2 + w3;
    if(totalWeight <= 0.0) return 0.5;   // impossível com o piso, mas explícito

    double ensemblePred = (individualPredictions[0] * w1 +
                           individualPredictions[1] * w2 +
                           individualPredictions[2] * w3) / totalWeight;

    return MathMax(0.0, MathMin(1.0, ensemblePred));
}

//+------------------------------------------------------------------+
//|                                                                  |
//+------------------------------------------------------------------+
double PredictSingleNetwork(NeuralNetwork &net, double &inputs[]) {
    if(!net.isTrained || net.samplesCollected < InpMLMinSamples)
        return 0.5;

    int neurons   = net.neurons;
    int inputSize = 30;   // ATUALIZADO: era 26
    if(neurons <= 0 || ArraySize(inputs) != inputSize)
        return 0.5;

    double hidden1[], hidden2[];
    ArrayResize(hidden1, neurons);
    ArrayResize(hidden2, neurons);

    // Camada oculta 1
    for(int j = 0; j < neurons; j++) {
        double sum = net.hiddenBias[j];
        for(int i = 0; i < inputSize; i++)
            sum += inputs[i] * net.inputWeights[net.InputWeightIndex(i, j)];
        hidden1[j] = Activate(sum);
    }

    // Camada oculta 2
    for(int j = 0; j < neurons; j++) {
        double sum = net.hiddenBias2[j];
        for(int i = 0; i < neurons; i++)
            sum += hidden1[i] * net.hiddenWeights[net.HiddenWeightIndex(i, j)];
        hidden2[j] = Activate(sum);
    }

    // Camada de saída
    double output = net.outputBias;
    for(int j = 0; j < neurons; j++)
        output += hidden2[j] * net.outputWeights[j];

    return Sigmoid(output);
}

//+------------------------------------------------------------------+
//| TREINAMENTO COM BACKPROPAGATION                                   |
//+------------------------------------------------------------------+
void TrainNeuralNetwork(NeuralNetwork &net, double &features[],
                        ENUM_SIGNAL_TYPE actualSignal, double result) {
    if(!InpMLOnlineTraining) return;

    double target = (actualSignal == SIGNAL_BUY) ? 1.0 : 0.0;
    if(result < 0) target = 1.0 - target;

    // Split 80/20: contadores individuais por rede (não mais estáticos compartilhados)
    if(MathRand() % 5 == 0) {
        // 20% — validação (sem backprop)
        double prediction    = PredictSingleNetwork(net, features);
        double validationErr = MathPow(target - prediction, 2);
        net.validationLoss   = net.validationLoss * 0.99 + validationErr * 0.01;
        net.validationBatch++;

        // Detectar degradação: loss de validação > 1.5x loss de treino
        if(net.validationLoss > net.trainingLoss * 1.5) {
            if(!net.modelDegraded) {
                net.modelDegraded = true;
                if(debugEhPermitido)
                    Print("AVISO: Modelo degradado! ",
                          "Loss val=", DoubleToString(net.validationLoss, 4),
                          " > Loss treino=", DoubleToString(net.trainingLoss, 4));
            }
        }
        // CORRIGIDO: reset quando o modelo se recupera
        else if(net.modelDegraded && net.validationLoss < net.trainingLoss * 1.2) {
            net.modelDegraded    = false;
            net.lastValidation   = TimeCurrent();
            if(debugEhPermitido)
                Print("Modelo recuperado. ",
                      "Loss val=", DoubleToString(net.validationLoss, 4),
                      " normalizado.");
        }

    } else {
        // 80% — treino
        Backpropagate(net, features, target);
        double trainingErr = MathPow(target - PredictSingleNetwork(net, features), 2);
        net.trainingLoss   = net.trainingLoss * 0.99 + trainingErr * 0.01;
        net.trainingBatch++;
    }

    // Atualizar métricas de performance
    if(result > 0) {
        net.winRate      = net.winRate * 0.99 + 0.01;
        net.profitFactor = net.profitFactor * 0.99 + result * 0.01;
    } else {
        net.winRate = net.winRate * 0.99;
    }
    // [R29] Piso/teto na winRate: sem eles a EMA converge assintoticamente
    // para 0 durante uma sequência de perdas e a rede some do ensemble.
    net.winRate  = MathMax(0.05, MathMin(net.winRate, 0.95));
    net.accuracy = net.winRate;

    if(net.samplesCollected >= InpMLMinSamples && !net.isTrained) {
        net.isTrained      = true;
        net.lastValidation = TimeCurrent();
        if(debugEhPermitido)
            Print("✅ Rede neural treinada! Amostras=", net.samplesCollected,
                  " | Loss treino=", DoubleToString(net.trainingLoss, 4),
                  " | Loss val=",    DoubleToString(net.validationLoss, 4));
    }

    if(net.modelDegraded && TimeCurrent() - net.lastValidation > 300) {
        net.lastValidation = TimeCurrent();
        UpdateDashboardMessage("⚠️ ML DEGRADADO — Retrainamento recomendado");
    }
}

//+------------------------------------------------------------------+
//| BACKPROPAGATION                                                   |
//+------------------------------------------------------------------+
void Backpropagate(NeuralNetwork &net, double &inputs[], double target) {
    int neurons   = net.neurons;
    int inputSize = 30;
    if(neurons <= 0 || ArraySize(inputs) != inputSize) return;

    double hidden1[], hidden2[], hidden1Pre[], hidden2Pre[];
    ArrayResize(hidden1,    neurons);
    ArrayResize(hidden2,    neurons);
    ArrayResize(hidden1Pre, neurons);
    ArrayResize(hidden2Pre, neurons);

    // ====== FORWARD PASS ======
    for(int j = 0; j < neurons; j++) {
        double sum = net.hiddenBias[j];
        for(int i = 0; i < inputSize; i++)
            sum += inputs[i] * net.inputWeights[net.InputWeightIndex(i, j)];
        hidden1Pre[j] = sum;
        hidden1[j]    = Activate(sum);
    }
    for(int j = 0; j < neurons; j++) {
        double sum = net.hiddenBias2[j];
        for(int i = 0; i < neurons; i++)
            sum += hidden1[i] * net.hiddenWeights[net.HiddenWeightIndex(i, j)];
        hidden2Pre[j] = sum;
        hidden2[j]    = Activate(sum);
    }
    double outputPre = net.outputBias;
    for(int j = 0; j < neurons; j++)
        outputPre += hidden2[j] * net.outputWeights[j];

    double output      = Sigmoid(outputPre);
    double outputError = (target - output) * SigmoidDerivative(outputPre);
    net.lastLoss       = MathPow(target - output, 2);

    // ====== BACKPROPAGATION ======
    double hidden2Error[];
    ArrayResize(hidden2Error, neurons);
    for(int j = 0; j < neurons; j++)
        hidden2Error[j] = outputError * net.outputWeights[j] * ActivateDerivative(hidden2Pre[j]);

    double hidden1Error[];
    ArrayResize(hidden1Error, neurons);
    ArrayInitialize(hidden1Error, 0.0);
    for(int j = 0; j < neurons; j++) {
        for(int k = 0; k < neurons; k++)
            hidden1Error[j] += hidden2Error[k] * net.hiddenWeights[net.HiddenWeightIndex(j, k)];
        hidden1Error[j] *= ActivateDerivative(hidden1Pre[j]);
    }

    double lr  = net.learningRate;
    double mom = net.momentum;

    // ====== Output weights ======
    for(int j = 0; j < neurons; j++) {
        double gradient = outputError * hidden2[j];
        double velocity = mom * net.velocityOutputWeights[j] + lr * gradient;
        net.velocityOutputWeights[j] = velocity;
        net.outputWeights[j]        += velocity;
    }
    net.outputBias += lr * outputError;

    // ====== Hidden weights (camada 2 → saída) ======
    for(int i = 0; i < neurons; i++) {
        for(int j = 0; j < neurons; j++) {
            int    idx      = net.HiddenWeightIndex(i, j);
            double gradient = hidden2Error[j] * hidden1[i];
            double velocity = mom * net.velocityHiddenWeights[idx] + lr * gradient;
            net.velocityHiddenWeights[idx] = velocity;
            net.hiddenWeights[idx]        += velocity;
        }
    }

    // ====== Input weights (entrada → camada 1) ======
    for(int i = 0; i < inputSize; i++) {
        for(int j = 0; j < neurons; j++) {
            int    idx      = net.InputWeightIndex(i, j);
            double gradient = hidden1Error[j] * inputs[i];
            double velocity = mom * net.velocityInputWeights[idx] + lr * gradient;
            net.velocityInputWeights[idx] = velocity;
            net.inputWeights[idx]        += velocity;
        }
    }

    // ====== FIX #4: Biases com momentum CONSISTENTE em AMBAS as camadas ======
    for(int j = 0; j < neurons; j++) {
        // hiddenBias2 (camada 2) — usa velocityBias[]
        double velB2 = mom * net.velocityBias[j] + lr * hidden2Error[j];
        net.velocityBias[j]  = velB2;
        net.hiddenBias2[j]  += velB2;

        // hiddenBias (camada 1) — FIX: agora usa velocityBias1[] com momentum
        double velB1 = mom * net.velocityBias1[j] + lr * hidden1Error[j];
        net.velocityBias1[j] = velB1;
        net.hiddenBias[j]   += velB1;
    }

    net.samplesCollected++;
}

//+------------------------------------------------------------------+
//| CALENDÁRIO ECONÔMICO NATIVO MQL5                                  |
//+------------------------------------------------------------------+
void CheckEconomicCalendar() {
    if(!InpUseNewsFilter) {
        isNewsTime = false;
        return;
    }

    if(TimeCurrent() - lastNewsCheck < 300) return;
    lastNewsCheck = TimeCurrent();

    EconomicEvent events[];
    GetRelevantEconomicEvents(events);

    // [FIX #10] Se API retornou zero eventos, tentar fallback horário
    if(ArraySize(events) == 0) {
        if(debugEhPermitido) Print("Calendário: sem eventos da API. Aplicando fallback horário.");
        CheckNewsFallback();  // ← CORREÇÃO: fallback agora é chamado
        return;
    }

    datetime now = TimeCurrent();
    isNewsTime = false;

    for(int i = 0; i < ArraySize(events); i++) {
        if(events[i].time > now) {
            int minutesToEvent = (int)((events[i].time - now) / 60);
            if(minutesToEvent <= InpNewsMinutesBefore) {
                isNewsTime = true;
                Print("Notícia em ", minutesToEvent, " min: ", events[i].name,
                      " (", events[i].currency, ") Importância: ", events[i].importance);
                if(!g_eventMonitored && minutesToEvent <= 5) {
                    g_monitoredEventId = events[i].id;
                    g_eventMonitored   = true;
                }
                return;
            }
        } else if(events[i].hasActual) {
            int minutesAfter = (int)((now - events[i].time) / 60);
            if(minutesAfter <= InpNewsMinutesAfter) {
                isNewsTime = true;
                Print("Notícia recente (", minutesAfter, " min atrás): ", events[i].name);
                return;
            }
        }
    }

    // Nenhum evento relevante encontrado — garantir reset limpo
    // (isNewsTime já foi inicializado como false na linha acima do loop)
    g_eventMonitored = false;
}

//+------------------------------------------------------------------+
//| OBTER EVENTOS ECONÔMICOS RELEVANTES                              |
//+------------------------------------------------------------------+
void GetRelevantEconomicEvents(EconomicEvent &events[]) {
    ArrayResize(events, 0);
    if(!InpUseNewsFilter) return;

    datetime from = TimeCurrent();
    datetime to   = from + 7 * 24 * 3600;

    string targetCountries = "";
    string baseCurr  = assetConfig.baseCurrency;
    string quoteCurr = assetConfig.quoteCurrency;

    if(InpFilterByCurrency) {
        if(baseCurr == "USD" || quoteCurr == "USD") targetCountries = "US";
        else if(baseCurr == "EUR" || quoteCurr == "EUR") targetCountries = "EU";
        else if(baseCurr == "GBP" || quoteCurr == "GBP") targetCountries = "GB";
        else if(baseCurr == "JPY" || quoteCurr == "JPY") targetCountries = "JP";
        else if(baseCurr == "AUD" || quoteCurr == "AUD") targetCountries = "AU";
        else if(baseCurr == "CAD" || quoteCurr == "CAD") targetCountries = "CA";
        else if(baseCurr == "CHF" || quoteCurr == "CHF") targetCountries = "CH";
        else if(baseCurr == "NZD" || quoteCurr == "NZD") targetCountries = "NZ";
    }

    if(StringLen(targetCountries) == 0) targetCountries = NULL;

    MqlCalendarValue values[];
    bool success = CalendarValueHistory(values, from, to, targetCountries, NULL);
    if(!success) return;

    int total = ArraySize(values);
    for(int i = 0; i < total; i++) {
        MqlCalendarEvent eventInfo;
        if(!CalendarEventById(values[i].event_id, eventInfo)) continue;
        if((int)eventInfo.importance < InpMinNewsImportance) continue;

        int idx = ArraySize(events);
        ArrayResize(events, idx + 1);

        events[idx].id         = values[i].id;
        events[idx].event_id   = values[i].event_id;
        events[idx].name       = eventInfo.name;
        events[idx].country    = targetCountries;

        if(targetCountries == "US") events[idx].currency = "USD";
        else if(targetCountries == "EU") events[idx].currency = "EUR";
        else if(targetCountries == "GB") events[idx].currency = "GBP";
        else if(targetCountries == "JP") events[idx].currency = "JPY";
        else if(targetCountries == "AU") events[idx].currency = "AUD";
        else if(targetCountries == "CA") events[idx].currency = "CAD";
        else if(targetCountries == "CH") events[idx].currency = "CHF";
        else if(targetCountries == "NZ") events[idx].currency = "NZD";
        else events[idx].currency = "UNK";

        events[idx].importance = (int)eventInfo.importance;
        events[idx].time       = values[i].time;

        // CORREÇÃO: LONG_MIN no lugar de INT64_MIN
        events[idx].actualValue = (values[i].actual_value == LONG_MIN) ? 0.0 : (double)values[i].actual_value;
        events[idx].forecast    = (values[i].forecast_value == LONG_MIN) ? 0.0 : (double)values[i].forecast_value;
        events[idx].previous    = (values[i].prev_value == LONG_MIN) ? 0.0 : (double)values[i].prev_value;
        events[idx].hasActual   = (values[i].actual_value != LONG_MIN);
    }

    SortEventsByTime(events);
}

//+------------------------------------------------------------------+
//| OBTER MOEDA DO COUNTRY_ID                                        |
//+------------------------------------------------------------------+
string GetCurrencyFromCountryId(ulong countryId) {
    int id = (int)countryId;

    switch(id) {
    case 840:
        return "USD";
    case 826:
        return "GBP";
    case 756:
        return "CHF";
    case 392:
        return "JPY";
    case 036:
        return "AUD";
    case 124:
        return "CAD";
    case 554:
        return "NZD";
    case 978:
        return "EUR";
    case 250:
        return "EUR";
    case 276:
        return "EUR";
    case 380:
        return "EUR";
    default:
        return "UNK";
    }
}

//+------------------------------------------------------------------+
//| ORDENAR EVENTOS POR TEMPO                                        |
//+------------------------------------------------------------------+
void SortEventsByTime(EconomicEvent &events[]) {
    int total = ArraySize(events);
    if(total <= 1) return;

    for(int i = 0; i < total - 1; i++) {
        for(int j = i + 1; j < total; j++) {
            if(i >= 0 && i < total && j >= 0 && j < total) {
                if(events[j].time < events[i].time) {
                    EconomicEvent temp = events[i];
                    events[i] = events[j];
                    events[j] = temp;
                }
            }
        }
    }
}

//+------------------------------------------------------------------+
//| MONITORAR EVENTO ESPECÍFICO - CHAMAR NO OnTimer                 |
//+------------------------------------------------------------------+
void MonitorSpecificEvent(ulong eventId) {
    MqlCalendarValue updated;
    if(!CalendarValueById(eventId, updated)) return;

    static bool wasActualMissing = true;
    bool nowHasActual = (updated.actual_value != LONG_MIN);   // CORREÇÃO

    if(wasActualMissing && nowHasActual) {
        double actual   = (updated.actual_value == LONG_MIN) ? 0.0 : (double)updated.actual_value;
        double forecast = (updated.forecast_value == LONG_MIN) ? 0.0 : (double)updated.forecast_value;
        double previous = (updated.prev_value == LONG_MIN) ? 0.0 : (double)updated.prev_value;

        Print("🔥 NOTÍCIA DIVULGADA! Real: ", actual, " | Prev: ", forecast, " | Ant: ", previous);

        // Sua lógica pós-notícia aqui...

        g_eventMonitored = false;
        g_monitoredEventId = 0;
    }
    wasActualMissing = !nowHasActual;
}

//+------------------------------------------------------------------+
//| FALLBACK PARA VERIFICAÇÃO DE NOTÍCIAS                            |
//+------------------------------------------------------------------+
void CheckNewsFallback() {
    MqlDateTime dt;
    // FIX #10: Usar hora do SERVIDOR do broker (não UTC necessariamente)
    // Ajuste os horários abaixo para o timezone do seu broker (ex: UTC+2 = adicionar 2h nos críticos)
    TimeToStruct(TimeCurrent(), dt);

    int serverHour   = dt.hour;
    int serverMinute = dt.min;
    double currentTime = serverHour + serverMinute / 60.0;

    // Horários críticos em hora do SERVIDOR (ajuste conforme timezone do broker)
    // Exemplos UTC+2: 8:00=CPI EUR, 8:30=BOE, 10:00=ECB, 13:30=NFP/CPI USD, 15:00=FOMC
    double criticalTimes[] = {8.0, 8.5, 10.0, 13.5, 15.0, 15.5, 17.0, 19.0};

    for(int i = 0; i < ArraySize(criticalTimes); i++) {
        if(MathAbs(currentTime - criticalTimes[i]) <= 0.5) {
            isNewsTime = true;
            if(debugEhPermitido)
                Print("Fallback news: horário crítico (", DoubleToString(criticalTimes[i],1), "h servidor)");
            return;
        }
    }

    // NFP: primeira sexta-feira do mês
    if(dt.day_of_week == 5 && dt.day <= 7) {
        if(serverHour >= 12 && serverHour <= 15) {
            isNewsTime = true;
            if(debugEhPermitido) Print("Fallback news: NFP (sexta-feira)");
            return;
        }
    }

    // FOMC: quartas-feiras 19h-20h servidor (aproximado)
    if(dt.day_of_week == 3) {
        if(serverHour >= 19 && serverHour <= 20) {
            isNewsTime = true;
            if(debugEhPermitido) Print("Fallback news: possível FOMC (quarta 19-20h)");
            return;
        }
    }
}



//+------------------------------------------------------------------+
//| DETECTAR REGIME DE MERCADO                                        |
//+------------------------------------------------------------------+
ENUM_MARKET_REGIME DetectMarketRegime() {

   if(!adxValid || !atrValid || !ma50Valid || !ma200Valid)
      return REGIME_UNKNOWN;
   if(ArraySize(bufferADX)     < 2 || ArraySize(bufferATR)      < 2 ||
      ArraySize(bufferADXPlus) < 2 || ArraySize(bufferADXMinus) < 2 ||
      ArraySize(bufferMA50)    < 2 || ArraySize(bufferMA200)    < 2)
      return REGIME_UNKNOWN;

   // FIX CRÍTICO: usar barra FECHADA [1] para todas as referências
   // O DetectMarketRegime anterior usava [0] (barra viva) em TODOS os buffers
   // Durante uma bounce de 5min (como o trade 12:20), [0] pode mostrar +DI > -DI
   // momentaneamente enquanto [1] (barra fechada confirmada) mostra -DI dominante
   double bid    = iClose(_Symbol, PERIOD_CURRENT, 1); // FIX: close fechado em vez de bid vivo
   if(bid<=0 || bufferATR[1]<=0) return REGIME_UNKNOWN;

   double adx     = bufferADX[1];      // FIX: [1]
   double ma50    = bufferMA50[1];     // FIX: [1]
   double ma200   = bufferMA200[1];    // FIX: [1]
   double diPlus  = bufferADXPlus[1];  // FIX: [1]
   double diMinus = bufferADXMinus[1]; // FIX: [1]

   // Volatilidade relativa — usar ATR fechado
   int    atrLB  = MathMin(ArraySize(bufferATR)-1, 30);
   double atrSum = 0.0;
   for(int k=1;k<=atrLB;k++) atrSum+=bufferATR[k];
   double avgATR   = (atrLB>0)?atrSum/atrLB:bufferATR[1];
   double atrRatio = (avgATR>0)?bufferATR[1]/avgATR:1.0; // FIX: [1]
   bool highVol    = (atrRatio>1.5);
   bool extremeVol = (atrRatio>2.5);

   // DI dominância — usar barras fechadas [1] e [2]
   bool trendStrong = (adx>=(double)InpADXMinStrength);
   bool maBullish   = (ma50>ma200);
   bool maBearish   = (ma50<ma200);
   double diTotal   = diPlus+diMinus;
   double diBalance = (diTotal>0)?MathAbs(diPlus-diMinus)/diTotal:0.0;
   // FIX: comparação direcional também com [2] (penúltima fechada)
   bool diClearDown = (diMinus>diPlus) && (diBalance>=0.20) &&
                      ArraySize(bufferADXMinus)>2 &&
                      (bufferADXMinus[1]>bufferADXPlus[1]);
   bool diClearUp   = (diPlus>diMinus)  && (diBalance>=0.20) &&
                      ArraySize(bufferADXPlus)>2 &&
                      (bufferADXPlus[1]>bufferADXMinus[1]);
   bool diBalanced  = (diBalance<0.15);

   // MACD momentum — usar barras fechadas [1]
   bool macdBullish=false, macdBearish=false;
   double macdGapNorm=0.0;
   if(macdValid && ArraySize(bufferMACD)>1 && ArraySize(bufferMACDSignal)>1 &&
      bufferATR[1]>0) {
      double macdGap = MathAbs(bufferMACD[1]-bufferMACDSignal[1]); // FIX: [1]
      macdGapNorm    = macdGap/bufferATR[1];                        // FIX: [1]
      macdBullish = (bufferMACD[1]>bufferMACDSignal[1] && macdGapNorm>0.05);
      macdBearish = (bufferMACD[1]<bufferMACDSignal[1] && macdGapNorm>0.05);
   }

   // ── Log diagnóstico ───────────────────────────────────────────────
   static datetime lastRL=0;
   if(debugEhPermitido) {
      datetime cc=iTime(_Symbol,PERIOD_CURRENT,0);
      if(cc!=lastRL) {
         lastRL=cc;
         Print(StringFormat(
            "REGIME_DIAG|ADX=%.1f DI+=%.1f DI-=%.1f bal=%.0f%% "
            "atrR=%.2f MACDgap=%.2f×ATR MA50=%.2f MA200=%.2f bid=%.2f",
            adx,diPlus,diMinus,diBalance*100,
            atrRatio,macdGapNorm,ma50,ma200,bid));
      }
   }

   // ── [1] Volatilidade extrema sem tendência → VOLATILE ─────────────
   if(extremeVol && !trendStrong && diBalanced)
      return REGIME_VOLATILE;

   // ── [2] Tendência confirmada (ADX forte + MAs) ────────────────────
   if(trendStrong) {
      if(maBullish && bid>ma50)  return REGIME_TRENDING_UP;
      if(maBearish && bid<ma50)  return REGIME_TRENDING_DOWN;
      if(diClearDown)            return REGIME_TRENDING_DOWN;
      if(diClearUp)              return REGIME_TRENDING_UP;
      if(bid<ma200)              return REGIME_TRENDING_DOWN;
      if(bid>ma200)              return REGIME_TRENDING_UP;
      return REGIME_RANGING;
   }

   // ── [3] Tendência NASCENTE: ADX fraco mas momentum presente ──────
   // [CORRIGIDO] Threshold dinâmico e MACD como critério independente
   bool adxRising = (ArraySize(bufferADX)>1 && bufferADX[0]>bufferADX[1]);

   // Dominância relativa: DI dominante >= 1.5× o oposto
   bool diRelStrongDown = (diMinus>diPlus*1.5) && diClearDown;
   bool diRelStrongUp   = (diPlus>diMinus*1.5)  && diClearUp;

   // Threshold dinâmico: menor quando MACD confirma
   // BTCUSD 13:35: MACD=3.555, Signal=-6.409, gap=9.964/28.61=0.348×ATR
   // macdBullish=TRUE → threshold=22 → diPlus=24.88>=22 → nascendoUp=TRUE ✓
   double thrUp   = macdBullish ? 22.0 : 26.0;
   double thrDown = macdBearish ? 22.0 : 26.0;

   bool nascendoUp   = !trendStrong && adxRising &&
                       (diRelStrongUp || (diClearUp && diPlus>=thrUp));
   bool nascendoDown = !trendStrong && adxRising &&
                       (diRelStrongDown || (diClearDown && diMinus>=thrDown));

   // [UNIVERSAL] Ratio DI como override — mesmo sem ADX subindo
   // Se ratio >= 1.50x E DI claro → é tendência, não ranging
   if(!nascendoUp   && (diMinus > 0 && diPlus/diMinus >= 1.50))
    nascendoUp   = true;
   if(!nascendoDown && (diPlus  > 0 && diMinus/diPlus >= 1.50))
    nascendoDown = true;
                     
   // MACD cross muito forte como override de regime
   // (independente de ADX subindo)
   if(!nascendoUp && !nascendoDown && macdGapNorm>0.30) {
      if(macdBullish && diClearUp) {
         nascendoUp=true;
         if(debugEhPermitido)
            Print("REGIME: TRENDING_UP_NASCENTE por MACD forte (",
                  DoubleToString(macdGapNorm,2),"×ATR) + DI alinhado");
      }
      if(macdBearish && diClearDown) {
         nascendoDown=true;
         if(debugEhPermitido)
            Print("REGIME: TRENDING_DOWN_NASCENTE por MACD forte (",
                  DoubleToString(macdGapNorm,2),"×ATR) + DI alinhado");
      }
   }

   if(nascendoUp) {
      if(debugEhPermitido) {
         static datetime lastNU=0;
         datetime cc=iTime(_Symbol,PERIOD_CURRENT,0);
         if(cc!=lastNU) { lastNU=cc;
            Print("REGIME: TRENDING_UP_NASCENTE | ADX=",DoubleToString(adx,1),
                  " +DI=",DoubleToString(diPlus,1)," -DI=",DoubleToString(diMinus,1),
                  " bal=",DoubleToString(diBalance*100,0),"%",
                  " MACDgap=",DoubleToString(macdGapNorm,2),"×ATR"); }
      }
      return REGIME_TRENDING_UP;
   }
   if(nascendoDown) {
      if(debugEhPermitido) {
         static datetime lastND=0;
         datetime cc=iTime(_Symbol,PERIOD_CURRENT,0);
         if(cc!=lastND) { lastND=cc;
            Print("REGIME: TRENDING_DOWN_NASCENTE | ADX=",DoubleToString(adx,1),
                  " -DI=",DoubleToString(diMinus,1)," +DI=",DoubleToString(diPlus,1),
                  " bal=",DoubleToString(diBalance*100,0),"%",
                  " MACDgap=",DoubleToString(macdGapNorm,2),"×ATR"); }
      }
      return REGIME_TRENDING_DOWN;
   }

   // ── [4] Sem tendência ─────────────────────────────────────────────
   if(!trendStrong) {
      if(extremeVol)             return REGIME_VOLATILE;
      if(highVol && !diBalanced) return REGIME_UNKNOWN;
      return REGIME_RANGING;
   }

   return REGIME_UNKNOWN;
}

// ════════════════════════════════════════════════════════════════════════
// PARTE 2 — IsLocalRegimeUnfavorable REFORMULADA
// A função anterior bloqueava com ADX < 25. Agora diferencia
// consolidação real de tendência nascente.
// ════════════════════════════════════════════════════════════════════════

bool IsLocalRegimeUnfavorable(ENUM_SIGNAL_TYPE signalDirection) {

    double localADX = (adxValid && ArraySize(bufferADX) > 0) ?
                       bufferADX[0] : 0.0;
    double diPlus   = (adxValid && ArraySize(bufferADXPlus)  > 0) ?
                       bufferADXPlus[0]  : 0.0;
    double diMinus  = (adxValid && ArraySize(bufferADXMinus) > 0) ?
                       bufferADXMinus[0] : 0.0;
    double diTotal  = diPlus + diMinus;
    double diBalance= (diTotal > 0) ?
                       MathAbs(diPlus - diMinus) / diTotal : 0.0;

    // ── Ratio DI: quanto o DI dominante supera o oposto ──────────
    // Universal: ratio=1.0 = empate; ratio=2.0 = dominância clara
    double diRatioBuy  = (diMinus > 0) ? diPlus  / diMinus : 1.0;
    double diRatioBuy_val  = diRatioBuy;
    double diRatioSell = (diPlus  > 0) ? diMinus / diPlus  : 1.0;
    double diRatioSell_val = diRatioSell;

    // ── Condição A: balance tradicional ───────────────────────────
    bool diAlignedBalance =
        (signalDirection == SIGNAL_BUY  && diPlus  > diMinus && diBalance >= 0.20) ||
        (signalDirection == SIGNAL_SELL && diMinus > diPlus  && diBalance >= 0.20);

    // ── Condição B: ratio DI (NOVA — universal) ───────────────────
    // Threshold 1.4x: -DI ou +DI deve ser pelo menos 40% maior que o oposto
    // Exemplos que passam:  -DI=20/+DI=14 (1.43x), +DI=30/-DI=21 (1.43x)
    // Exemplos que BLOQUEIAM: -DI=18/+DI=16 (1.13x) → empate real
    bool diRatioAligned =
        (signalDirection == SIGNAL_BUY  && diRatioBuy_val  >= 1.40) ||
        (signalDirection == SIGNAL_SELL && diRatioSell_val >= 1.40);

    if(diAlignedBalance || diRatioAligned) {
        if(debugEhPermitido) {
            static datetime lastAlLog = 0;
            if(TimeCurrent() - lastAlLog > 60) {
                lastAlLog = TimeCurrent();
                double ratio = (signalDirection == SIGNAL_BUY) ?
                                diRatioBuy_val : diRatioSell_val;
                Print("LOCAL_REGIME: DI permite (bal=",
                      DoubleToString(diBalance*100,0), "% ratio=",
                      DoubleToString(ratio,2), "x) | DI+=",
                      DoubleToString(diPlus,1), " DI-=",
                      DoubleToString(diMinus,1));
            }
        }
        return false;
    }

    // ── Scoring de consolidação (lógica original preservada) ──────
    bool localADXWeak = (localADX < (double)InpADXMinStrength * 0.8);
    bool diBalanced   = (diBalance < 0.15);
    bool localRanging = (currentRegime == REGIME_RANGING);

    bool tightRange = false;
    if(atrValid && ArraySize(bufferATR) > 0 && bufferATR[0] > 0) {
        double hh = iHigh(_Symbol, PERIOD_CURRENT, 0);
        double ll = iLow(_Symbol,  PERIOD_CURRENT, 0);
        for(int k = 1; k < 10; k++) {
            double h = iHigh(_Symbol, PERIOD_CURRENT, k);
            double l = iLow(_Symbol,  PERIOD_CURRENT, k);
            if(h > hh) hh = h;
            if(l < ll) ll = l;
        }
        tightRange = ((hh - ll) < bufferATR[0] * 1.2);
    }

    bool macdAligned =
        (signalDirection == SIGNAL_BUY  &&
         macdValid && ArraySize(bufferMACD) > 0 && bufferMACD[0] > 0) ||
        (signalDirection == SIGNAL_SELL &&
         macdValid && ArraySize(bufferMACD) > 0 && bufferMACD[0] < 0);

    bool macdCrossAgainst = false;
    if(macdValid && ArraySize(bufferMACD)>0 && ArraySize(bufferMACDSignal)>0) {
        macdCrossAgainst =
            (signalDirection == SIGNAL_BUY  && bufferMACD[0] < bufferMACDSignal[0]) ||
            (signalDirection == SIGNAL_SELL && bufferMACD[0] > bufferMACDSignal[0]);
    }

    int score = (diBalanced       ? 3 : 0) +
                (localADXWeak     ? 1 : 0) +
                (localRanging     ? 1 : 0) +
                (tightRange       ? 1 : 0) +
                (!macdAligned     ? 1 : 0) +
                (macdCrossAgainst ? 1 : 0);

    bool unfavorable = (score >= 3);

    if(unfavorable && debugEhPermitido) {
        static datetime lastUfLog = 0;
        if(TimeCurrent() - lastUfLog > 60) {
            lastUfLog = TimeCurrent();
            double ratio = (signalDirection == SIGNAL_BUY) ?
                            diRatioBuy_val : diRatioSell_val;
            Print("LOCAL_REGIME_UNFAVORABLE (score=", score, ") | ",
                  "DI_bal=",  diBalanced       ? "S" : "N",
                  " ADXwk=",  localADXWeak     ? "S" : "N",
                  " Rng=",    localRanging     ? "S" : "N",
                  " Tight=",  tightRange       ? "S" : "N",
                  " MACDno=", !macdAligned     ? "S" : "N",
                  " MACDx=",  macdCrossAgainst ? "S" : "N",
                  " | ADX=",  DoubleToString(localADX,1),
                  " ratio=",  DoubleToString(ratio,2), "x",
                  " bal=",    DoubleToString(diBalance*100,0), "%");
        }
    }

    return unfavorable;
}

//+------------------------------------------------------------------+
//| ADAPTAR ESTRATÉGIA AO REGIME                                     |
//+------------------------------------------------------------------+
// [R11] Retorna true quando algum handle foi recriado, para que o chamador
// possa recarregar os buffers (os antigos ficam órfãos após IndicatorRelease).
bool AdaptStrategyToRegime() {
    static ENUM_MARKET_REGIME lastAdaptedRegime = (ENUM_MARKET_REGIME)-1;
    bool handlesRecreated = false;

    // [R10] Os ajustes de regime agora partem da LINHA DE BASE efetiva
    // (modo de operação + calibração por ativo), não de InpATRPeriod/
    // InpRSIPeriod/InpBBPeriod crus. Antes, na primeira troca de regime o
    // ATR(50) calibrado para metais virava MathMax(10, InpATRPeriod-4) = 10,
    // e o ATR(100) da cripto idem — a calibração por ativo era descartada.
    // Os tetos também passam a ser proporcionais à base, para não achatar
    // ativos que legitimamente precisam de janelas longas.
    int    newATRPeriod    = g_baseATRPeriod;
    int    newRSIPeriod    = g_baseRSIPeriod;
    int    newBBPeriod     = g_baseBBPeriod;
    double newBBDeviation  = g_baseBBDeviation;

    switch(currentRegime) {
        case REGIME_TRENDING_UP:
        case REGIME_TRENDING_DOWN:
            // Tendência: reagir um pouco mais rápido (-25% da janela)
            if(InpUseDynamicSL)
                newATRPeriod = MathMax(10, (int)MathRound(g_baseATRPeriod * 0.75));
            break;

        case REGIME_RANGING:
            // Range: RSI mais suave (+50% da janela)
            newRSIPeriod = (int)MathRound(g_baseRSIPeriod * 1.50);
            break;

        case REGIME_VOLATILE:
            // Volatilidade: janela de ATR mais longa e bandas mais largas
            newATRPeriod   = (int)MathRound(g_baseATRPeriod * 1.50);
            newBBDeviation = g_baseBBDeviation + 0.5;
            break;

        case REGIME_UNKNOWN:
            if(InpUseDynamicSL)
                newATRPeriod = (int)MathRound(g_baseATRPeriod * 1.20);
            break;

        default:
            break;
    }

    // Limites de sanidade
    newATRPeriod = MathMax(5, MathMin(newATRPeriod, 200));
    newRSIPeriod = MathMax(5, MathMin(newRSIPeriod, 100));
    newBBPeriod  = MathMax(5, MathMin(newBBPeriod,  100));

    // Recriar handles apenas se os parâmetros mudaram
    bool needReinit = (currentRegime != lastAdaptedRegime);

    if(needReinit) {
        lastAdaptedRegime = currentRegime;

        // --- ATR ---
        if(newATRPeriod != ATRPeriodAdjusted) {
            ATRPeriodAdjusted = newATRPeriod;
            if(handleATR != INVALID_HANDLE) {
                IndicatorRelease(handleATR);
                handleATR = INVALID_HANDLE;
            }
            handleATR = iATR(_Symbol, PERIOD_CURRENT, ATRPeriodAdjusted);
            atrValid  = (handleATR != INVALID_HANDLE);
            if(atrValid) ArraySetAsSeries(bufferATR, true);
            handlesRecreated = true;
            if(debugEhPermitido)
                Print("ATR recriado: período=", ATRPeriodAdjusted,
                      " regime=", EnumToString(currentRegime));
        }

        // --- RSI ---
        if(newRSIPeriod != RSIPeriodAdjusted) {
            RSIPeriodAdjusted = newRSIPeriod;
            if(handleRSI != INVALID_HANDLE) {
                IndicatorRelease(handleRSI);
                handleRSI = INVALID_HANDLE;
            }
            handleRSI = iRSI(_Symbol, PERIOD_CURRENT, RSIPeriodAdjusted, PRICE_CLOSE);
            rsiValid  = (handleRSI != INVALID_HANDLE);
            if(rsiValid) ArraySetAsSeries(bufferRSI, true);
            handlesRecreated = true;
            if(debugEhPermitido)
                Print("RSI recriado: período=", RSIPeriodAdjusted);
        }

        // --- Bollinger Bands ---
        if(newBBPeriod != BBPeriodAdjusted || MathAbs(newBBDeviation - BBDeviationAdjusted) > 0.01) {
            BBPeriodAdjusted    = newBBPeriod;
            BBDeviationAdjusted = newBBDeviation;
            if(handleBB != INVALID_HANDLE) {
                IndicatorRelease(handleBB);
                handleBB = INVALID_HANDLE;
            }
            handleBB = iBands(_Symbol, PERIOD_CURRENT, BBPeriodAdjusted, 0,
                              BBDeviationAdjusted, PRICE_CLOSE);
            bbValid  = (handleBB != INVALID_HANDLE);
            if(bbValid) {
                ArraySetAsSeries(bufferBBUpper,  true);
                ArraySetAsSeries(bufferBBMiddle, true);
                ArraySetAsSeries(bufferBBLower,  true);
            }
            handlesRecreated = true;
            if(debugEhPermitido)
                Print("BB recriado: período=", BBPeriodAdjusted,
                      " desvio=", DoubleToString(BBDeviationAdjusted, 1));
        }

        if(debugEhPermitido)
            Print("REGIME → ", EnumToString(currentRegime),
                  " | ATR_period=", ATRPeriodAdjusted,
                  " | RSI_period=", RSIPeriodAdjusted,
                  " | BB_dev=",     DoubleToString(BBDeviationAdjusted, 1));
    }

    return handlesRecreated;
}
//+------------------------------------------------------------------+
//| DETECTAR PADRÕES DE CANDLESTICK                                   |
//+------------------------------------------------------------------+
ENUM_CANDLE_PATTERN CheckCandlePatterns() {
    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    if(CopyRates(_Symbol, PERIOD_CURRENT, 0, 4, rates) < 4) return PATTERN_NONE;

    // rates[1] = última barra FECHADA (a que estamos classificando)
    double bodySize   = MathAbs(rates[1].close - rates[1].open);
    double upperWick  = rates[1].high - MathMax(rates[1].close, rates[1].open);
    double lowerWick  = MathMin(rates[1].close, rates[1].open) - rates[1].low;
    double totalRange = rates[1].high - rates[1].low;
    if(totalRange <= 0) return PATTERN_NONE;

    // [R26] Ordem de avaliação corrigida. O teste de Doji
    // (bodySize <= totalRange*0.1) vinha PRIMEIRO e retornava de imediato,
    // engolindo todo Hammer e Shooting Star de corpo pequeno — que são
    // exatamente os mais significativos. O Doji agora é o último recurso.

    // ── Padrões de 3 velas (mais informativos: avaliados primeiro) ────────
    // rates[3] = mais antiga, rates[2] = do meio, rates[1] = mais recente
    double body3 = MathAbs(rates[3].close - rates[3].open);
    double body2 = MathAbs(rates[2].close - rates[2].open);
    double range2 = rates[2].high - rates[2].low;
    bool   smallMiddle = (range2 > 0 && body2 <= range2 * 0.4);

    // [R26] Morning Star e Evening Star nunca eram retornados pela função,
    // embora GetPatternReliability(), IsBullishPattern(), IsBearishPattern()
    // e GetPatternName() já os tratassem — os três primeiros davam a eles
    // confiabilidade 0.80. Agora são efetivamente detectados.
    //
    // Morning Star (reversão de alta): vela longa de baixa → vela pequena
    // (indecisão) → vela longa de alta que fecha acima do meio da primeira.
    if(rates[3].close < rates[3].open && body3 > 0 &&
       smallMiddle &&
       rates[1].close > rates[1].open &&
       rates[1].close > (rates[3].open + rates[3].close) / 2.0 &&
       bodySize > body3 * 0.5)
        return PATTERN_MORNING_STAR;

    // Evening Star (reversão de baixa): simétrico.
    if(rates[3].close > rates[3].open && body3 > 0 &&
       smallMiddle &&
       rates[1].close < rates[1].open &&
       rates[1].close < (rates[3].open + rates[3].close) / 2.0 &&
       bodySize > body3 * 0.5)
        return PATTERN_EVENING_STAR;

    // ── Engolfos (2 velas) ────────────────────────────────────────────────
    if(rates[1].close > rates[1].open && rates[2].close < rates[2].open &&
       rates[1].close > rates[2].open && rates[1].open < rates[2].close)
        return PATTERN_ENGULFING_BULL;

    if(rates[1].close < rates[1].open && rates[2].close > rates[2].open &&
       rates[1].close < rates[2].open && rates[1].open > rates[2].close)
        return PATTERN_ENGULFING_BEAR;

    // ── Padrões de 1 vela com sombra dominante ───────────────────────────
    // Exigimos também que a sombra seja relevante frente ao range total, para
    // não classificar ruído de corpo minúsculo como martelo.
    if(lowerWick >= bodySize * 2 && upperWick <= bodySize * 0.5 &&
       lowerWick >= totalRange * 0.5)
        return PATTERN_HAMMER;

    if(upperWick >= bodySize * 2 && lowerWick <= bodySize * 0.5 &&
       upperWick >= totalRange * 0.5)
        return PATTERN_SHOOTING_STAR;

    // ── Doji por último ───────────────────────────────────────────────────
    if(bodySize <= totalRange * 0.1)
        return PATTERN_DOJI;

    return PATTERN_NONE;
}

//+------------------------------------------------------------------+
//| CALCULAR TAMANHO DE POSIÇÃO (VOLATILIDADE)                       |
//+------------------------------------------------------------------+
// FIX 2: CalculatePositionSizeVolatility agora aceita o SL real (em pontos)
// Se slRealPoints=0, usa ATR-based como fallback
// Garante que o lote corresponde ao RISCO REAL da operação
double CalculatePositionSizeVolatility(double slRealPoints) {
    if(!atrValid || ArraySize(bufferATR) == 0)
        return NormalizeLot(assetConfig.lotDefault);

    double atr       = bufferATR[0];
    double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
    double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

    if(atr <= 0 || tickSize <= 0 || point <= 0)
        return NormalizeLot(assetConfig.lotDefault);

    // Usar SL real se fornecido, senão ATR-based
    double slPoints = (slRealPoints > 0) ? slRealPoints : (atr * InpATRMultiplierSL / point);
    if(slPoints <= 0) return NormalizeLot(assetConfig.lotDefault);

    double riskAmount  = accountInfo.Balance() * (InpRiskPercent / 100.0);
    double pointValue  = (point / tickSize) * tickValue;
    double slValue     = slPoints * pointValue;

    if(slValue <= 0) return NormalizeLot(assetConfig.lotDefault);

    double lot = riskAmount / slValue;
    return NormalizeLot(lot);
}

//+------------------------------------------------------------------+
//| APLICAR TRAILING STOP                                            |
//+------------------------------------------------------------------+
void ApplyTrailingStop(ulong ticket, long posType, double openPrice,
                       double currentPrice, double currentSL) {
    if(!InpUseTrailingStop) return;
    if(!atrValid || ArraySize(bufferATR) == 0 || bufferATR[0] <= 0) return;

    double point   = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr     = bufferATR[0];
    double currentTP = 0.0;
    if(!PositionSelectByTicket(ticket)) return;
    currentTP = PositionGetDouble(POSITION_TP);

    // ── Lucro atual em pontos ──────────────────────────────────────
    double profitPoints = (posType == POSITION_TYPE_BUY)
        ? (currentPrice - openPrice) / point
        : (openPrice - currentPrice) / point;

    // ── Threshold de ativação por % do TP ───────────────────────────
    // PROBLEMA ORIGINAL: ativava com apenas 0.5×ATR (~35pts Gold)
    // e movia SL imediatamente, "apertando" a operação sem necessidade.
    // SOLUÇÃO: ativar apenas após lucro mínimo (% do TP original)
    double activationPts;
    if(InpBreakevenMinPct > 0) {
        // Calcular TP original da posição
        double tpPrice = PositionGetDouble(POSITION_TP);
        double tpDist  = (tpPrice > 0) ?
                          MathAbs(tpPrice - openPrice) / point : 0.0;
        // Ativar trailing apenas após atingir InpBreakevenMinPct% do caminho ao TP
        double minByTP = (tpDist > 0) ? tpDist * (InpBreakevenMinPct / 100.0) : 0.0;
        // Fallback: se não há TP definido, usar 1.0×ATR
        double minByATR = atr / point * 1.0;
        activationPts = MathMax(minByTP, minByATR);
        // Também respeitar o input manual do usuário
        activationPts = MathMax(activationPts, (double)(InpTrailingStart * g_pipFactor));
    } else {
        // Modo original: baseado em ATR apenas
        activationPts = MathMax(
            (double)(InpTrailingStart * g_pipFactor),
            atr / point * 0.5);
    }
    if(profitPoints < activationPts) return;

    // ── Step do trailing ─────────────────────────────────────────
    // Usar multiplicador configurável (padrão 1.5×ATR)
    // Quanto maior o multiplicador, mais "folgado" o trailing
    double stepPts = MathMax(
        (double)(InpTrailingStep * g_pipFactor),
        atr / point * InpTrailingStepMult);

    // ── Verificar proteção após partial TP ───────────────────────
    bool partialDone = false;
    for(int k = 0; k < ArraySize(g_partialTPdone); k++) {
        if(g_partialTPdone[k] == ticket) { partialDone = true; break; }
    }

    if(posType == POSITION_TYPE_BUY) {
        // SL proposto: currentPrice - 1×ATR (segue o preço)
        double newSL = NormalizeDouble(currentPrice - stepPts * point, _Digits);

        // Regras de qualidade:
        // 1. Novo SL deve ser MELHOR (mais alto) que o atual
        // 2. Após partial: não recuar abaixo do openPrice (breakeven)
        // 3. Nunca colocar SL acima do preço atual (absurdo)
        double floorSL = partialDone ? openPrice : 0.0;
        bool   isImprovement = (newSL > currentSL + point); // pelo menos 1pt melhor
        bool   respectsFloor = (newSL >= floorSL);
        bool   belowPrice    = (newSL < currentPrice - point);

        if(isImprovement && respectsFloor && belowPrice) {
            if(trade.PositionModify(ticket, newSL, currentTP))
                Print("⬆ Trailing BUY: SL ", DoubleToString(currentSL,_Digits),
                      " → ", DoubleToString(newSL,_Digits),
                      " | Lucro=", DoubleToString(profitPoints,1), "pts");
        }

    } else if(posType == POSITION_TYPE_SELL) {
        // FIX BUG CRÍTICO: Para SELL em lucro, preço CAIU.
        // SL deve estar ACIMA do preço atual (e ir descendo junto).
        // A condição original "newSL < openPrice" bloqueava isso!
        // Correto: newSL = currentPrice + stepPts (acima do preço atual)
        double newSL = NormalizeDouble(currentPrice + stepPts * point, _Digits);

        // Regras de qualidade:
        // 1. Novo SL deve ser MELHOR (mais baixo) que o atual
        //    (currentSL == 0 = sem SL ainda)
        // 2. Após partial: não subir acima do openPrice (breakeven)
        // 3. Sempre ACIMA do preço atual
        double ceilSL = partialDone ? openPrice : DBL_MAX;
        bool   isImprovement = (currentSL == 0 || newSL < currentSL - point);
        bool   respectsCeil  = (newSL <= ceilSL);
        bool   abovePrice    = (newSL > currentPrice + point);

        if(isImprovement && respectsCeil && abovePrice) {
            if(trade.PositionModify(ticket, newSL, currentTP))
                Print("⬇ Trailing SELL: SL ", DoubleToString(currentSL,_Digits),
                      " → ", DoubleToString(newSL,_Digits),
                      " | Lucro=", DoubleToString(profitPoints,1), "pts");
        }
    }
}

//+------------------------------------------------------------------+
//| Aplicar Trailing Stop usando Parabolic SAR                      |
//+------------------------------------------------------------------+
void ApplyTrailingStopSAR(ulong ticket, long posType, double currentPrice) {
    if(!InpUseParabolicSAR || !sarValid || ArraySize(bufferSAR) < 1) return;

    double sar = bufferSAR[0];
    double currentSL = PositionGetDouble(POSITION_SL);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    // Recupera TP atual
    double currentTP = 0.0;
    if(PositionSelectByTicket(ticket))
        currentTP = PositionGetDouble(POSITION_TP);

    // FIX 4: Verificar proteção de breakeven após partial TP
    double openPriceSAR = PositionGetDouble(POSITION_PRICE_OPEN);
    bool partialDoneSAR = false;
    for(int k = 0; k < ArraySize(g_partialTPdone); k++) {
        if(g_partialTPdone[k] == ticket) { partialDoneSAR = true; break; }
    }

    if(posType == POSITION_TYPE_BUY) {
        // Após partial: SAR não pode ficar abaixo do openPrice (breakeven)
        double minSAR = partialDoneSAR ? openPriceSAR : 0.0;
        if(sar < currentPrice && sar > currentSL && sar >= minSAR) {
            if(trade.PositionModify(ticket, sar, currentTP))
                if(debugEhPermitido)
                    Print("Trailing Stop SAR BUY: ", DoubleToString(sar, _Digits));
        }
    } else if(posType == POSITION_TYPE_SELL) {
        // Após partial: SAR não pode ficar acima do openPrice (breakeven)
        double maxSAR = partialDoneSAR ? openPriceSAR : DBL_MAX;
        if(sar > currentPrice && (currentSL == 0 || sar < currentSL) && sar <= maxSAR) {
            if(trade.PositionModify(ticket, sar, currentTP))
                if(debugEhPermitido)
                    Print("Trailing Stop SAR SELL: ", DoubleToString(sar, _Digits));
        }
    }
}

//+------------------------------------------------------------------+
//| APLICAR CHANDELIER EXIT                                          |
//+------------------------------------------------------------------+
void ApplyChandelierExit(ulong ticket, long posType) {
    if(!InpUseChandelierExit) return;
    if(!atrValid || ArraySize(bufferATR) == 0) return;

    if(!PositionSelectByTicket(ticket)) return;

    double openPrice  = PositionGetDouble(POSITION_PRICE_OPEN);
    double currentSL  = PositionGetDouble(POSITION_SL);
    double currentTP  = PositionGetDouble(POSITION_TP);
    double point      = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr        = bufferATR[0];
    datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);

    double currentPrice = (posType == POSITION_TYPE_BUY)
        ? SymbolInfoDouble(_Symbol, SYMBOL_BID)
        : SymbolInfoDouble(_Symbol, SYMBOL_ASK);

    double profitPoints = (posType == POSITION_TYPE_BUY)
        ? (currentPrice - openPrice) / point
        : (openPrice - currentPrice) / point;

    // Chandelier ativa quando lucro >= 30% do caminho ao TP
    // Evita colocar SL chandelier cedo demais (quando Partial TP ainda não aconteceu)
    double tpPriceChan = PositionGetDouble(POSITION_TP);
    double tpDistChan  = (tpPriceChan > 0) ? MathAbs(tpPriceChan - openPrice) / point : 0.0;
    double activationThreshold;
    if(tpDistChan > 0) {
        // Ativar com 30% do TP percorrido (garante espaço para a operação respirar)
        activationThreshold = MathMax(tpDistChan * 0.30, atr / point * 1.0);
    } else {
        activationThreshold = atr / point * 1.0; // fallback: 1×ATR
    }
    if(profitPoints < activationThreshold) return;

    // FIX: lookback desde a abertura da posição (não fixo em 50)
    // Evita que high/low de antes da entrada distorça o cálculo
    int barsSinceOpen = MathMax(1,
        (int)((TimeCurrent() - openTime) / PeriodSeconds(PERIOD_CURRENT)));
    int lookback = MathMin(MathMax(barsSinceOpen + 2, 5), 30); // 5-30 candles

    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    if(CopyRates(_Symbol, PERIOD_CURRENT, 1, lookback, rates) < 3) return;

    // FIX: multiplicador adaptativo — mais espaço quando volatilidade alta
    // 2.5×ATR como base (era 4.0 — muito largo, nunca melhorava o SL)
    double atrLong   = atr;  // ATR atual
    double multiplier = 2.5; // FIX: era 4.0

    // FIX 5: Verificar proteção de breakeven após partial TP
    bool partialDoneChan = false;
    for(int k = 0; k < ArraySize(g_partialTPdone); k++) {
        if(g_partialTPdone[k] == ticket) { partialDoneChan = true; break; }
    }
    // Breakeven mínimo: openPrice (após partial, nunca recuar abaixo disso)
    double chanMinSLBuy  = partialDoneChan ? openPrice : 0.0;
    double chanMaxSLSell = partialDoneChan ? openPrice : DBL_MAX;

    if(posType == POSITION_TYPE_BUY) {
        double highestHigh = rates[0].high;
        for(int i = 1; i < lookback; i++) {
            if(rates[i].high > highestHigh)
                highestHigh = rates[i].high;
        }
        double newSL = highestHigh - (atr * multiplier);
        // FIX 5: newSL deve ser melhor que atual E >= breakeven (se partial feito)
        if(newSL > currentSL && newSL >= chanMinSLBuy) {
            if(trade.PositionModify(ticket, newSL, currentTP)) {
                if(debugEhPermitido)
                    Print("Chandelier Exit BUY: ", DoubleToString(newSL, _Digits));
            }
        }
    }
    else if(posType == POSITION_TYPE_SELL) {
        double lowestLow = rates[0].low;
        for(int i = 1; i < lookback; i++) {
            if(rates[i].low < lowestLow)
                lowestLow = rates[i].low;
        }
        double newSL = lowestLow + (atr * multiplier);
        // FIX 5: newSL deve melhorar o SL E <= breakeven (se partial feito)
        if((currentSL == 0 || newSL < currentSL) && newSL <= chanMaxSLSell) {
            if(trade.PositionModify(ticket, newSL, currentTP)) {
                if(debugEhPermitido)
                    Print("Chandelier Exit SELL: ", DoubleToString(newSL, _Digits));
            }
        }
    }
}
//+------------------------------------------------------------------+
//| VERIFICAR STOP LOSS POR VALOR POR TRADE                         |
//+------------------------------------------------------------------+
void CheckValueBasedStopLoss() {
    if(ArraySize(tradeRiskData) == 0) return;
    if(!InpUseValueBasedSL) return;

    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        if(positionInfo.SelectByIndex(i)) {
            if(positionInfo.Symbol() != _Symbol || positionInfo.Magic() != InpMagicNumber)
                continue;

            ulong  ticket        = positionInfo.Ticket();
            double currentProfit = positionInfo.Profit() + positionInfo.Swap();
            double volume        = positionInfo.Volume();

            // FIX 4: Usar maxLossUSD do registro (consistente com o momento da abertura)
            // Em vez de recalcular (poderia divergir se balance mudou)
            double maxLossThisTrade = InpMaxLossPerTradeUSD;
            int riskIdx = FindTradeRiskDataIndex(ticket);
            if(riskIdx >= 0 && tradeRiskData[riskIdx].maxLossUSD > 0) {
                // Usar o valor registrado na abertura (mais preciso)
                maxLossThisTrade = tradeRiskData[riskIdx].maxLossUSD;
            } else if(InpUseDynamicValueSL) {
                // Fallback: recalcular se não há registro
                double baseLot       = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
                double lotMultiplier = (baseLot > 0) ? volume / baseLot : 1.0;
                maxLossThisTrade     = InpMaxLossPerTradeUSD * lotMultiplier;
                double percentLoss   = accountInfo.Balance() * (InpMaxLossPercentPerTrade / 100.0);
                maxLossThisTrade     = MathMin(maxLossThisTrade, percentLoss);
            }

            if(currentProfit <= -maxLossThisTrade) {
                Print("ALERTA: Stop Loss por valor atingido! Ticket: ", ticket,
                      " | Perda: $", DoubleToString(currentProfit, 2),
                      " | Limite: $", DoubleToString(maxLossThisTrade, 2));

                if(trade.PositionClose(ticket)) {
                    Print("Posição ", ticket, " fechada por Stop Loss por valor");

                    int idx = FindTradeRiskDataIndex(ticket);
                    if(idx >= 0) {
                        tradeRiskData[idx].valueSLActivated = true;
                    }

                    SendNotification(StringFormat("🔴 SL VALOR: %s | Perda: $%.2f",
                                                  _Symbol, currentProfit));
                }
            }

            if(currentProfit < -maxLossThisTrade * 0.7) {
                UpdateDashboardMessage("ALERTA: Risco por trade: " +
                                       DoubleToString(-currentProfit/maxLossThisTrade*100, 1) + "%");
            }
        }
    }
}

//+------------------------------------------------------------------+
//| ENCONTRAR ÍNDICE DO TRADE NO ARRAY DE RISCO                      |
//+------------------------------------------------------------------+
int FindTradeRiskDataIndex(ulong ticket) {
    if(ArraySize(tradeRiskData) == 0) return -1;
    for(int i = 0; i < ArraySize(tradeRiskData); i++) {
        if(tradeRiskData[i].ticket == ticket)
            return i;
    }
    return -1;
}

//+------------------------------------------------------------------+
//| REGISTRAR NOVO TRADE PARA CONTROLE DE RISCO                      |
//+------------------------------------------------------------------+
void RegisterTradeForRiskManagement(ulong ticket, double entryPrice, double slPrice, double tpPrice, double volume) {
    if(!InpUseValueBasedSL) return;

    int size = ArraySize(tradeRiskData);
    ArrayResize(tradeRiskData, size + 1);

    tradeRiskData[size].ticket = ticket;
    tradeRiskData[size].entryPrice = entryPrice;
    tradeRiskData[size].stopLossPrice = slPrice;
    tradeRiskData[size].originalTP = tpPrice;       // NOVO
    tradeRiskData[size].openTime = TimeCurrent();
    tradeRiskData[size].valueSLActivated = false;

    double maxLossThisTrade = InpMaxLossPerTradeUSD;

    if(InpUseDynamicValueSL && volume > 0) {
        // FIX 5: usar lote mínimo real do broker (não 0.01 fixo)
        double baseLot       = MathMax(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), 0.01);
        double lotMultiplier = volume / baseLot;
        maxLossThisTrade     = InpMaxLossPerTradeUSD * lotMultiplier;
        double percentLoss   = accountInfo.Balance() * (InpMaxLossPercentPerTrade / 100.0);
        maxLossThisTrade     = MathMin(maxLossThisTrade, percentLoss);
    }

    tradeRiskData[size].maxLossUSD = maxLossThisTrade;

    Print("Trade registrado para gestão de risco: Ticket ", ticket,
          " | Max Loss: $", DoubleToString(maxLossThisTrade, 2),
          " | Volume: ", DoubleToString(volume, 2));
}

//+------------------------------------------------------------------+
//| LIMPAR DADOS DE TRADES FECHADOS                                  |
//+------------------------------------------------------------------+
void CleanClosedTradesData() {
    int total = ArraySize(tradeRiskData);
    if(total == 0) return;

    // CORRIGIDO: Remover elementos de trás para frente evita problemas de índice
    for(int i = total - 1; i >= 0; i--) {
        if(!PositionSelectByTicket(tradeRiskData[i].ticket)) {
            // Remover elemento deslocando os subsequentes
            for(int j = i; j < ArraySize(tradeRiskData) - 1; j++) {
                tradeRiskData[j] = tradeRiskData[j + 1];
            }
            ArrayResize(tradeRiskData, ArraySize(tradeRiskData) - 1);
        }
    }
}

//+------------------------------------------------------------------+
//| CALCULAR TAMANHO DE POSIÇÃO (KELLY CRITERION)                    |
//+------------------------------------------------------------------+
double CalculatePositionSizeKelly(double winRate, double avgWin, double avgLoss) {
    if(!InpUseKellyCriterion || avgLoss == 0)
        return NormalizeLot(stats.currentLot);

    double p = winRate;
    double q = 1.0 - winRate;
    double b = avgWin / avgLoss;

    double kellyFraction = (p * b - q) / b;
    kellyFraction *= InpKellyFraction;
    kellyFraction = MathMax(0, MathMin(1, kellyFraction));

    double balance = accountInfo.Balance();
    double riskAmount = balance * InpRiskPercent / 100.0 * kellyFraction;

    double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
    double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    double atr = (atrValid && ArraySize(bufferATR) > 0) ? bufferATR[0] : 0.001;
    double slPips = atr * InpATRMultiplierSL / point;
    double slValue = slPips * point / tickSize * tickValue;

    double lot = slValue > 0 ? riskAmount / slValue : NormalizeLot(assetConfig.lotDefault);

    lot = NormalizeLot(lot);

    return lot;
}

//+------------------------------------------------------------------+
//| CALCULAR PERCENTIL DE VOLATILIDADE                               |
//+------------------------------------------------------------------+
double CalculateVolatilityPercentile() {
    if(!atrValid) return 0.5;

    double atrValues[];
    ArraySetAsSeries(atrValues, true);

    // [R32] Offset 0, igual ao buffer global de ATR. Antes esta função lia com
    // offset 0 enquanto UpdateIndicatorBuffers usava offset 1: as duas fontes
    // de ATR do EA estavam deslocadas em uma barra uma da outra.
    if(CopyBuffer(handleATR, 0, 0, InpVolatilityLookback + 1, atrValues) < InpVolatilityLookback + 1)
        return 0.5;

    // Referência = última barra FECHADA. Usar a barra viva [0] fazia o
    // percentil oscilar a cada tick, já que o ATR da barra em formação ainda
    // está mudando — e é dele que dependem os gates de volatilidade.
    double currentATR = atrValues[1];
    if(currentATR <= 0) return 0.5;

    int countLower = 0;
    for(int i = 2; i <= InpVolatilityLookback; i++) {
        if(atrValues[i] < currentATR)
            countLower++;
    }

    // CORRIGIDO: Proteção contra divisão por zero
    int divisor = InpVolatilityLookback - 1;
    if(divisor <= 0) return 0.5;
    return (double)countLower / divisor;
}

//+------------------------------------------------------------------+
//| CALCULAR SCORES DOS INDICADORES (versão com um único SMC)       |
//+------------------------------------------------------------------+
void CalculateIndicatorScores(IndicatorScore &scores[]) {
    ArrayResize(scores, 40); // aumentado para acomodar novos indicadores
    int    count = 0;
    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);

    // ----- 1. Médias Móveis -----
    scores[count].name      = "MA";
    scores[count].weight    = InpWeightMA;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(ma9Valid && ma21Valid && ma50Valid &&
       ArraySize(bufferMA9)>1 && ArraySize(bufferMA21)>1 && ArraySize(bufferMA50)>1) {
        // FIX MA: usar [1] (barra fechada) para alignment — [0] é barra viva
        double maScore = 0.0;
        if(bufferMA9[1] > bufferMA21[1] && bufferMA21[1] > bufferMA50[1])       maScore =  0.7;
        else if(bufferMA9[1] < bufferMA21[1] && bufferMA21[1] < bufferMA50[1])  maScore = -0.7;
        // Crossover recente: compara [0] (mais novo fechado) com [1] (anterior fechado)
        if(bufferMA9[1] <= bufferMA21[1] && bufferMA9[0] > bufferMA21[0])
            maScore = MathMax(maScore,  0.6);
        if(bufferMA9[1] >= bufferMA21[1] && bufferMA9[0] < bufferMA21[0])
            maScore = MathMin(maScore, -0.6);
        // FIX: usar close[1] (fechada) em vez de bid ao vivo vs MA50
        double close1 = iClose(_Symbol, PERIOD_CURRENT, 1);
        if(close1 > bufferMA50[1]) maScore = MathMin(maScore + 0.2,  1.0);
        else                       maScore = MathMax(maScore - 0.2, -1.0);
        if(maScore > 0) { scores[count].buyScore  = MathMin(maScore, 1.0);  scores[count].sellScore = 0.0; }
        if(maScore < 0) { scores[count].sellScore = MathMin(-maScore, 1.0); scores[count].buyScore  = 0.0; }
    }
    count++;

    // ----- 2. RSI -----
    // FIX: usar bufferRSI[1] (barra FECHADA) — [0] é a barra viva, muda a cada tick
    // RSI da barra viva gera scores instáveis que variam durante o candle
    scores[count].name      = "RSI";
    scores[count].weight    = InpWeightRSI;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(rsiValid && ArraySize(bufferRSI) > 1) {
        double rsi = bufferRSI[1]; // FIX: barra fechada
        if(rsi < InpRSIOversold)
            scores[count].buyScore  = MathMin(1.0 - (rsi / InpRSIOversold), 1.0);
        else if(rsi > InpRSIOverbought)
            scores[count].sellScore = MathMin((rsi - InpRSIOverbought) / (100.0 - InpRSIOverbought), 1.0);
        else if(rsi >= 55) scores[count].buyScore  = MathMin((rsi - 50.0) / 50.0 * 0.6, 1.0);
        else if(rsi <= 45) scores[count].sellScore = MathMin((50.0 - rsi) / 50.0 * 0.6, 1.0);
        else {
            // FIX v3.2: Zona neutra (45-55) — sinal fraco baseado em momentum direcional do RSI
            // Evita RSI sempre zero em mercados laterais/neutros — contribui com sinal de direção leve
            double rsiPrev2 = (ArraySize(bufferRSI) > 3) ? bufferRSI[2] : rsi;
            double rsiMom   = rsi - rsiPrev2; // momentum de 2 barras fechadas
            if(rsiMom >  1.5) scores[count].buyScore  = MathMin(rsiMom / 12.0, 0.30);
            else if(rsiMom < -1.5) scores[count].sellScore = MathMin(-rsiMom / 12.0, 0.30);
        }
    }
    count++;

    // ----- 3. MACD (composto) -----
    // [R38] Antes existiam SEIS componentes lendo o MACD — "MACD"(8),
    // "MACD_FAST"(6), "MACD_ACCEL"(12), "MACD_DIVERGENCE"(14), "MACD_ZC"(16)
    // e "MACD_VWAP_PB"(18) — somando 74 de 487 pontos de peso, 15,2% do voto
    // total. Cinco liam a mesma diferença de duas EMAs e três liam o mesmo
    // bufferMACDHist, então disparavam juntos por construção: era uma opinião
    // contada várias vezes, não confluência.
    // Agora os quatro recortes de ESTADO do MACD ficam dentro de
    // GetMACDCompositeScore e produzem UM voto, com peso 2x o InpWeightMACD.
    // MACD_DIVERGENCE (item 29B) segue separado: mede desacordo entre preço e
    // indicador, não o estado do indicador.
    scores[count].name      = "MACD";
    scores[count].weight    = InpWeightMACD * 2.0;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double mcBuy, mcSell;
        GetMACDCompositeScore(mcBuy, mcSell);
        scores[count].buyScore  = mcBuy;
        scores[count].sellScore = mcSell;
    }
    count++;

    // ----- 4. ADX -----
    // FALHA IDENTIFICADA: diferencial DI de 2.53 (18.31 vs 15.78) gerava score ~0.726
    // Diferencial minimo necessario: < 5pts = ruido; 5-10pts = fraco; > 10pts = real
    scores[count].name      = "ADX";
    scores[count].weight    = InpWeightADX;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(adxValid && ArraySize(bufferADX)>1 && ArraySize(bufferADXPlus)>1 && ArraySize(bufferADXMinus)>1) {
        double adxVal   = bufferADX[1];
        double diPlus   = bufferADXPlus[1];
        double diMinus  = bufferADXMinus[1];
        double diDiff   = MathAbs(diPlus - diMinus); // diferencial absoluto

        // FIX FALHA 2: escalar score pelo DIFERENCIAL entre DI+ e DI-
        // Diferencial < 4 pts  → sem score (ruido estatistico, como o trade 18.31 vs 15.78)
        // Diferencial 4-8 pts  → score fraco (0.3)
        // Diferencial 8-12 pts → score moderado (0.6)
        // Diferencial > 12 pts → score forte (proporcional ao ADX)
        double diStrength;
        if(diDiff < 4.0)       diStrength = 0.0;   // NOVO: bloqueia diferencial insignificante
        else if(diDiff < 8.0)  diStrength = 0.30;  // NOVO: diferencial fraco
        else if(diDiff < 12.0) diStrength = 0.60;  // NOVO: diferencial moderado
        else                   diStrength = MathMin(adxVal / 50.0, 1.0); // forte: usa ADX pleno

        // Reducao adicional por ADX baixo (tendencia fraca)
        if(adxVal < 35) diStrength *= 0.85;
        if(adxVal < 30) diStrength *= 0.70;

        if(adxVal >= InpADXMinStrength && diStrength > 0) {
            if(diPlus > diMinus) scores[count].buyScore  = diStrength;
            else                 scores[count].sellScore = diStrength;
        }
    }
    count++;

    // ----- 5. Estocástico -----
    // FIX STOCH: K e D para verificação de NÍVEL usam [1] (barra fechada)
    // A detecção de crossover [0] vs [1] é mantida — por design compara atual com anterior
    // Fidelity/Investopedia: sinal de BUY = K cruza acima de D na zona oversold
    scores[count].name      = "STOCH";
    scores[count].weight    = InpWeightStoch;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(stochValid && ArraySize(bufferStochK)>2 && ArraySize(bufferStochD)>2) {
        // Crossover confirmado com nível: K[1] passou por oversold/overbought (barra fechada)
        if(bufferStochK[1] < InpStochOversold &&
           bufferStochK[0] > bufferStochD[0] && bufferStochK[1] <= bufferStochD[1])
            scores[count].buyScore  = 1.0;
        else if(bufferStochK[1] > InpStochOverbought &&
                bufferStochK[0] < bufferStochD[0] && bufferStochK[1] >= bufferStochD[1])
            scores[count].sellScore = 1.0;
        // Score parcial: na zona mas sem crossover confirmado — usar barra fechada [1]
        else if(bufferStochK[1] < InpStochOversold + 5 && bufferStochK[1] > bufferStochD[1])
            scores[count].buyScore  = 0.5;
        else if(bufferStochK[1] > InpStochOverbought - 5 && bufferStochK[1] < bufferStochD[1])
            scores[count].sellScore = 0.5;
        // FIX v3.2: Zona neutra — sinal direcional fraco por K vs D (evita STOCH sempre zero)
        // K acima de D = pressão compradora; K abaixo = pressão vendedora
        // Normalizado pelo afastamento relativo dentro da zona 20-80
        else {
            double kd = bufferStochK[1] - bufferStochD[1];
            if(kd >  3.0) scores[count].buyScore  = MathMin(kd / 30.0, 0.40);
            else if(kd < -3.0) scores[count].sellScore = MathMin(-kd / 30.0, 0.40);
        }
    }
    count++;

    // ----- 6. CCI -----
    // FIX CCI: usar barra fechada [1] para o valor; [2] para direção (ambas fechadas)
    // TradingView/Fidelity: BUY = CCI abaixo de -100 E virando para cima
    // Virando para cima = cci[1] > cci[2] (última fechada maior que a penúltima)
    scores[count].name      = "CCI";
    scores[count].weight    = InpWeightCCI;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(cciValid && ArraySize(bufferCCI) > 2) {
        double cci  = bufferCCI[1]; // última barra fechada
        double cci2 = bufferCCI[2]; // penúltima barra fechada (para direção)
        if(cci < InpCCIOversold && cci > cci2)          // oversold E subindo
            scores[count].buyScore  = MathMin(MathAbs(cci - InpCCIOversold) / 100.0, 1.0);
        else if(cci > InpCCIOverbought && cci < cci2)   // overbought E caindo
            scores[count].sellScore = MathMin(MathAbs(cci - InpCCIOverbought) / 100.0, 1.0);
        // FIX v3.2: zona neutra — sinal direcional fraco por posição e direção do CCI
        else {
            // Score proporcional à posição do CCI na zona neutra + direção
            double cciNorm = cci / 100.0; // normaliza: -1 a +1
            double dir = cci - cci2;       // direção: positivo = subindo
            if(cciNorm > 0.2 && dir > 0)       scores[count].buyScore  = MathMin(cciNorm * 0.4, 0.40);
            else if(cciNorm < -0.2 && dir < 0) scores[count].sellScore = MathMin(-cciNorm * 0.4, 0.40);
        }
    }
    count++;

    // ----- 7. Bollinger Bands — REGIME AWARE -----
    scores[count].name      = "BB";
    scores[count].weight    = InpWeightBB;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(bbValid && ArraySize(bufferBBUpper)>1 && ArraySize(bufferBBLower)>1 && ArraySize(bufferBBMiddle)>1) {
        double bbRange = bufferBBUpper[1] - bufferBBLower[1]; // FIX: barra fechada
        bool strictlyBelowBB = (bid < bufferBBLower[1]);
        bool strictlyAboveBB = (bid > bufferBBUpper[1]);

        if(currentRegime == REGIME_RANGING) {
            // Ranging: toca banda = reversão esperada
            if(bid <= bufferBBLower[1])      scores[count].buyScore  = 1.0;
            else if(bid >= bufferBBUpper[1]) scores[count].sellScore = 1.0;
            else if(bbRange > 0) {
                double pos = (bid - bufferBBLower[1]) / bbRange;
                if(pos < 0.25)      scores[count].buyScore  = 0.7;
                else if(pos > 0.75) scores[count].sellScore = 0.7;
            }
        } else {
            // Trending: extremos ainda indicam exaustão pontual
            if(strictlyBelowBB) {
                scores[count].buyScore  = 0.6; // bounce em suporte dinamico
                scores[count].sellScore = 0.0;
            } else if(strictlyAboveBB) {
                scores[count].sellScore = 0.6; // exaustao em resistencia dinamica
                scores[count].buyScore  = 0.0;
            } else if(bbRange > 0) {
                double pos = (bid - bufferBBLower[1]) / bbRange;
                // FIX LOGICA: score segue a DIRECAO DA TENDENCIA, nao a posicao absoluta
                // TRENDING_UP:   preco acima do meio = BUY (continuacao)
                // TRENDING_DOWN: preco abaixo do meio = SELL (continuacao)
                // Pullback contra a tendencia = score neutro (evita entrar no meio do pullback)
                if(currentRegime == REGIME_TRENDING_UP) {
                    if(pos > 0.50) {
                        double d = (pos - 0.50) / 0.50;
                        scores[count].buyScore  = MathMin(d * 0.7, 0.8);
                        scores[count].sellScore = 0.0;
                    }
                    // Abaixo do meio em uptrend = pullback — sem score
                } else if(currentRegime == REGIME_TRENDING_DOWN) {
                    if(pos < 0.50) {
                        double d = (0.50 - pos) / 0.50;
                        scores[count].sellScore = MathMin(d * 0.7, 0.8);
                        scores[count].buyScore  = 0.0;
                    }
                    // Acima do meio em downtrend = pullback — sem score
                }
                // REGIME_VOLATILE: sem score por posicao relativa
            }
        }
    }
    count++;

    // ----- 8. Williams %R -----
    // FIX: usar bufferWilliams[1] (barra fechada) — [0] é a barra viva
    scores[count].name      = "WILLIAMS";
    scores[count].weight    = InpWeightWilliams;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(williamsValid && ArraySize(bufferWilliams) > 1) {
        double wr = bufferWilliams[1]; // FIX: barra fechada
        if(wr < InpWilliamsOversold)
            scores[count].buyScore  = MathMin(MathAbs(wr - InpWilliamsOversold) / MathAbs((double)InpWilliamsOversold), 1.0);
        else if(wr > InpWilliamsOverbought)
            scores[count].sellScore = MathMin(MathAbs(wr - InpWilliamsOverbought) / MathAbs((double)InpWilliamsOverbought), 1.0);
        // FIX v3.2: zona neutra — sinal fraco baseado na posição do Williams %R
        // Williams %R varia de -100 (oversold) a 0 (overbought)
        // Zona neutra: -80 a -20; normalizar para score direcional leve
        else {
            // Mapear -100..0 para 0..1: (wr + 100) / 100
            double wrNorm = (wr + 100.0) / 100.0; // 0=oversold, 1=overbought
            if(wrNorm > 0.65) scores[count].sellScore = MathMin((wrNorm - 0.5) * 0.5, 0.35);
            else if(wrNorm < 0.35) scores[count].buyScore  = MathMin((0.5 - wrNorm) * 0.5, 0.35);
        }
    }
    count++;

    // ----- 9. Volume -----
    scores[count].name      = "VOLUME";
    scores[count].weight    = InpWeightVolume;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        MqlRates rates[]; ArraySetAsSeries(rates, true);
        // FIX BUG 5: usar rates[1] (barra FECHADA) como barra atual de análise
        // rates[0] é a barra viva/incompleta — seu volume ainda está crescendo
        if(CopyRates(_Symbol, PERIOD_CURRENT, 0, 21, rates) >= 21) {
            long curVol = rates[1].tick_volume;  // FIX: barra fechada anterior
            long sumVol = 0;
            for(int i = 1; i <= 20; i++) sumVol += rates[i].tick_volume; // 20 barras fechadas
            double avgVol = (double)sumVol / 20.0;
            if(avgVol > 0) {
                double volRatio    = (double)curVol / avgVol;
                bool isBullishBar  = rates[1].close > rates[1].open;  // FIX: barra fechada
                bool isBearishBar  = rates[1].close < rates[1].open;
                if(volRatio > 2.0) {
                    if(isBullishBar) { scores[count].buyScore=1.0;  scores[count].sellScore=0.0; }
                    if(isBearishBar) { scores[count].buyScore=0.0;  scores[count].sellScore=1.0; }
                } else if(volRatio > 1.5) {
                    if(isBullishBar) { scores[count].buyScore=0.8;  scores[count].sellScore=0.0; }
                    if(isBearishBar) { scores[count].buyScore=0.0;  scores[count].sellScore=0.8; }
                } else if(volRatio > 1.2) {
                    if(isBullishBar) { scores[count].buyScore=0.5;  scores[count].sellScore=0.0; }
                    if(isBearishBar) { scores[count].buyScore=0.0;  scores[count].sellScore=0.5; }
                }
            }
        }
    }
    count++;

    // ----- 10. Suporte/Resistência -----
    scores[count].name      = "SR";
    scores[count].weight    = InpWeightSR;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(InpUseSR && ArraySize(srLevels) > 0) {
        double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
        // FIX v3.2: distância SR adaptativa por categoria de ativo
        // Para BTCUSD (~$93k, point=$0.01), InpSRMinDistance*10 era insuficiente
        // distBase em points: forex=InpSRMin*10, cripto/metais=ATR*0.3 (muito maior)
        double distBase;
        double atrSR = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0)
                        ? bufferATR[1] / point  // converter para pontos
                        : InpSRMinDistance * 10.0;
        if(assetConfig.category == CAT_CRYPTO || assetConfig.category == CAT_METALS)
            distBase = atrSR * 0.40; // 40% do ATR em pontos
        else if(assetConfig.category == CAT_INDICES)
            distBase = atrSR * 0.30;
        else
            distBase = (double)InpSRMinDistance * 10.0; // forex: comportamento original

        for(int i = 0; i < MathMin(ArraySize(srLevels), 5); i++) {
            double distance = MathAbs(bid - srLevels[i].price) / point;
            double strength = MathMin(srLevels[i].strength / 10.0, 1.0);
            if(distance < distBase) {
                if(!srLevels[i].isResistance && bid > srLevels[i].price)
                    scores[count].buyScore  = MathMax(scores[count].buyScore,  strength);
                else if(srLevels[i].isResistance && bid < srLevels[i].price)
                    scores[count].sellScore = MathMax(scores[count].sellScore, strength);
            }
        }
        scores[count].buyScore  = MathMin(scores[count].buyScore,  1.0);
        scores[count].sellScore = MathMin(scores[count].sellScore, 1.0);
    }
    count++;

    // ----- 11. ROC -----
    scores[count].name      = "ROC";
    scores[count].weight    = InpWeightROC;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        // FIX v3.2: limiar ROC adaptativo por categoria de ativo
        // Para BTCUSD a ~93k, 0.5% = $465 em 5 barras — muito restritivo para M5
        // Usar 0.10% para cripto/metais e 0.50% para forex
        double rocThreshold = 0.10; // padrão adaptativo
        if(assetConfig.category == CAT_FOREX_MAJOR || assetConfig.category == CAT_FOREX_MINOR)
            rocThreshold = 0.25;
        else if(assetConfig.category == CAT_INDICES)
            rocThreshold = 0.15;
        // FIX #4: usar bar[1] (fechada) em vez de bar[0] (aberta/live)
        double close1 = iClose(_Symbol, PERIOD_CURRENT, 1);
        double close6 = iClose(_Symbol, PERIOD_CURRENT, 6);
        if(close6 > 0) {
            double roc = (close1 - close6) / close6 * 100.0;
            if(roc >  rocThreshold) { scores[count].buyScore  = MathMin( roc / (rocThreshold * 4.0), 1.0); scores[count].sellScore = 0.0; }
            if(roc < -rocThreshold) { scores[count].sellScore = MathMin(-roc / (rocThreshold * 4.0), 1.0); scores[count].buyScore  = 0.0; }
        }
    }
    count++;

    // ----- 12. DOM -----
    scores[count].name      = "DOM";
    scores[count].weight    = InpWeightDOM;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(g_useDOM) {
        double domBuy, domSell;
        AnalyzeDOM(domBuy, domSell);
        if(domBuy  > 0.6) { scores[count].buyScore  = (domBuy  - 0.5) * 2.0; scores[count].sellScore = 0.0; }
        if(domSell > 0.6) { scores[count].sellScore = (domSell - 0.5) * 2.0; scores[count].buyScore  = 0.0; }
    } else {
        // FIX v3.2: Fallback DOM → Volume Imbalance (VI zones) quando DOM não disponível
        // BTCUSD# e maioria das criptos não têm dados de Level2 na maioria das corretoras
        // VI zones capturam comportamento institucional via volume — proxy válido para DOM
        double bid_dom = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double atr_dom = (atrValid && ArraySize(bufferATR)>1) ? bufferATR[1] : 0.001;
        double bestBuy = 0.0, bestSell = 0.0;
        for(int vi_i = 0; vi_i < ArraySize(viZones); vi_i++) {
            if(!viZones[vi_i].active) continue;
            bool inZone = (bid_dom >= viZones[vi_i].low && bid_dom <= viZones[vi_i].high);
            bool nearZone = (MathAbs(bid_dom - viZones[vi_i].low)  < atr_dom * 0.5 ||
                             MathAbs(bid_dom - viZones[vi_i].high) < atr_dom * 0.5);
            if(!inZone && !nearZone) continue;
            double sc = inZone ? 0.60 : 0.40;
            if(viZones[vi_i].isBullish) bestBuy  = MathMax(bestBuy,  sc);
            else                        bestSell = MathMax(bestSell, sc);
        }
        if(bestBuy  > 0.1) { scores[count].buyScore  = bestBuy;  scores[count].sellScore = 0.0; }
        if(bestSell > 0.1) { scores[count].sellScore = bestSell; scores[count].buyScore  = 0.0; }
    }
    count++;

    // ----- 13. Smart Money (Market Structure + OB + Liquidity) -----
    scores[count].name      = "SMART_MONEY";
    scores[count].weight    = InpWeightSmartMoney;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double mktBuy, mktSell, obBuy, obSell, liqBuy, liqSell;
        GetMarketStructureScore(mktBuy, mktSell);
        GetOrderBlockScore(obBuy, obSell);
        GetLiquidityGrabScore(liqBuy, liqSell);
        double smWeight = InpWeightSmartMoney;
        if(mktBuy >= 0.85 || mktSell >= 0.85) smWeight *= 1.5;
        scores[count].weight = smWeight;
        double buySum=0, sellSum=0, wSum=0;
        if(InpUseMarketStructure) { buySum+=mktBuy*InpWeightMktStruct; sellSum+=mktSell*InpWeightMktStruct; wSum+=InpWeightMktStruct; }
        if(InpUseOrderBlocks)     { buySum+=obBuy*InpWeightOrderBlock;  sellSum+=obSell*InpWeightOrderBlock;  wSum+=InpWeightOrderBlock; }
        if(InpUseLiquidityGrab)   { buySum+=liqBuy*InpWeightLiqGrab;    sellSum+=liqSell*InpWeightLiqGrab;    wSum+=InpWeightLiqGrab; }
        if(wSum > 0) {
            double b = buySum/wSum, s = sellSum/wSum;
            if(b > 0.1 || s > 0.1) { scores[count].buyScore = b; scores[count].sellScore = s; }
        }
    }
    count++;

    // ----- 14. Harmônico -----
    // Gartley/Bat = maior confiabilidade (PRZ próximo de X)
    // Butterfly/Crab = padrões de extensão (PRZ além de X, mais raros)
    scores[count].name      = "HARMONIC";
    scores[count].weight    = InpWeightHarmonic;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(InpUseHarmonic) {
        int pattern = DetectHarmonicPattern();
        // RetornosPossíveis: +1=bullish, -1=bearish (qualquer padrão)
        // O log interno do DetectHarmonicPattern já imprime qual padrão foi detectado
        if(pattern ==  1) { scores[count].buyScore  = 1.0; scores[count].sellScore = 0.0; }
        if(pattern == -1) { scores[count].buyScore  = 0.0; scores[count].sellScore = 1.0; }
    }
    count++;

    // ----- 15. Sazonalidade -----
    // FIX SEASONAL: usar TimeGMT() — hora/dia do broker != UTC
    scores[count].name      = "SEASONAL";
    scores[count].weight    = InpWeightSeasonal;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(InpUseSeasonal) {
        MqlDateTime dt; TimeToStruct(TimeGMT(), dt); // FIX: TimeGMT()
        double prob = GetSeasonalProb(dt.hour, dt.day_of_week, dt.mon);
        // FIX v3.2: limiar reduzido de 0.60/0.40 para 0.55/0.45
        // Log mostra prob=0.49 sempre zero com limiar antigo (muito conservador para M5)
        if(prob > 0.55)      { scores[count].buyScore  = MathMin((prob - 0.5) * 4.0, 1.0); scores[count].sellScore = 0.0; }
        else if(prob < 0.45) { scores[count].sellScore = MathMin((0.5 - prob) * 4.0, 1.0); scores[count].buyScore  = 0.0; }
    }
    count++;

    // ----- 16. Tendência Multi-Fator -----
    scores[count].name      = "MULTI_TREND";
    scores[count].weight    = InpWeightMultiTrend;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    if(InpUseMultiTrend) {
        double mtBuy, mtSell;
        GetMultiTrendScore(mtBuy, mtSell);
        // FIX Bug 4: threshold 0.55 filtrava sinais válidos fracos
        // Reduzido para 0.40 — score de 0.40+ já indica viés relevante
        // Score entre 0.40-0.55 contribui moderadamente ao total ponderado
        if(mtBuy > 0.40 && mtBuy > mtSell)  { scores[count].buyScore  = mtBuy;  scores[count].sellScore = 0.0; }
        if(mtSell > 0.40 && mtSell > mtBuy) { scores[count].sellScore = mtSell; scores[count].buyScore  = 0.0; }
    }
    count++;

     
    // ----- 17. ICT Killzone (NOVO) -----
    // Research: sinais em killzones têm 40-60% maior probabilidade
    scores[count].name      = "KILLZONE";
    scores[count].weight    = 12.0; // peso significativo — timing é crítico
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double kzBuy, kzSell;
        GetKillzoneScore(kzBuy, kzSell);
        scores[count].buyScore  = kzBuy;
        scores[count].sellScore = kzSell;
    }
    count++;

    // ----- 18. Premium/Discount + OTE (NOVO) -----
    // Research: entrar em discount para BUY, premium para SELL
    // Fibonacci 62-79% = zona OTE ótima
    scores[count].name      = "PREMIUM_DISCOUNT";
    scores[count].weight    = 10.0;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double pdBuy, pdSell;
        GetPremiumDiscountScore(pdBuy, pdSell);
        scores[count].buyScore  = pdBuy;
        scores[count].sellScore = pdSell;
    }
    count++;

    // ----- 19. CHoCH (Change of Character) (NOVO) -----
    // Research: CHoCH é mais precoce que BOS — sinal antecipado de reversão
    scores[count].name      = "CHOCH";
    scores[count].weight    = 8.0;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double cBuy, cSell;
        GetCHoCHScore(cBuy, cSell);
        scores[count].buyScore  = cBuy;
        scores[count].sellScore = cSell;
    }
    count++;

    // ----- 20. Equal Highs/Lows (NOVO) -----
    // Research: instituições "caçam" esses níveis — alta probabilidade de reversão próximo deles
    scores[count].name      = "EQUAL_LEVELS";
    scores[count].weight    = 8.0;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double eBuy, eSell;
        GetEqualLevelsScore(eBuy, eSell);
        scores[count].buyScore  = eBuy;
        scores[count].sellScore = eSell;
    }
    count++;

    // ----- 21. Breaker Blocks (NOVO) -----
    // Research: antiga zona SMC invertida — confiabilidade >75% com HTF
    scores[count].name      = "BREAKER_BLOCK";
    scores[count].weight    = 10.0;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double bbkBuy, bbkSell;
        GetBreakerBlockScore(bbkBuy, bbkSell);
        scores[count].buyScore  = bbkBuy;
        scores[count].sellScore = bbkSell;
    }
    count++;

    // ----- 22. (vago) -----
    // [R38] O MACD Fast 3-10-16 deixou de ser um voto próprio: virou o recorte
    // 2 de GetMACDCompositeScore, junto com os demais recortes do MACD.

    // ----- 23. Session Bias Intraday (NOVO) -----
    // Research: viés ADR do dia anterior define direção de alta probabilidade
    scores[count].name      = "SESSION_BIAS";
    scores[count].weight    = 5.0;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double sbBuy, sbSell;
        GetSessionBiasScore(sbBuy, sbSell);
        scores[count].buyScore  = sbBuy;
        scores[count].sellScore = sbSell;
    }
    count++;

    // NOTA FIX v3.2: PULLBACK_ENTRY removido daqui — duplicado com GenerateWeightedSignal (linha ~2643)
    // A inclusão dupla gerava contagem inflada e log repetido. Score mantido apenas em GWS.

    // ----- 25. Volume Imbalance (VI) -----
    // [R01] Agora respeita InpUseVI (input que faltava) e usa InpWeightVI
    // em vez de um peso 8.0 codificado.
    if(InpUseVI) {
        scores[count].name      = "VI";
        scores[count].weight    = InpWeightVI;
        scores[count].buyScore  = 0.0;
        scores[count].sellScore = 0.0;
        {
            double viBuy, viSell;
            GetVIScore(viBuy, viSell);
            scores[count].buyScore  = viBuy;
            scores[count].sellScore = viSell;
        }
        count++;
    }

    // ----- 26. Balanced Price Range (BPR) -----
    if(InpUseBPR) {
        scores[count].name      = "BPR";
        scores[count].weight    = InpWeightBPR;
        scores[count].buyScore  = 0.0;
        scores[count].sellScore = 0.0;
        {
            double bBuy, bSell;
            GetBPRScore(bBuy, bSell);
            scores[count].buyScore  = bBuy;
            scores[count].sellScore = bSell;
        }
        count++;
    }

    // ----- 27. BB Squeeze + Release (inicio de movimento) -----
    // Detecta compressão das BB seguida de expansão brusca = início de trend
    scores[count].name      = "BB_SQUEEZE_RELEASE";
    scores[count].weight    = 18.0;   // Peso alto — é o sinal mais precoce de inicio de movimento
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double sqBuy, sqSell;
        GetBBSqueezeReleaseScore(sqBuy, sqSell);
        scores[count].buyScore  = sqBuy;
        scores[count].sellScore = sqSell;
    }
    count++;

    // ----- 28. Displacement Detector (velas consecutivas + ATR expandindo) -----
    // 3+ velas na mesma direção com ATR crescendo = inicio de deslocamento institucional
    scores[count].name      = "DISPLACEMENT";
    scores[count].weight    = 20.0;   // Peso máximo — displacement é sinal forte de início
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double dBuy, dSell;
        GetDisplacementScore(dBuy, dSell);
        scores[count].buyScore  = dBuy;
        scores[count].sellScore = dSell;
    }
    count++;

    // ----- 29. (vago) -----
    // [R38] A aceleração do histograma MACD deixou de ser um voto próprio:
    // virou o recorte 3 de GetMACDCompositeScore.

    // ----- 29B. MACD Histogram Divergence -----
    // Detecta divergência entre preço e histograma MACD:
    //   BEARISH: preço faz topo mais alto, histograma faz topo mais baixo → SELL
    //   BULLISH: preço faz fundo mais baixo, histograma faz fundo mais alto → BUY
    // Fonte Investopedia: "divergência bearish ocorre quando o preço faz nova máxima
    // mas o MACD faz uma máxima mais baixa — indica momentum comprador diminuindo"
    // Este score NÃO é bloqueado pelo gate trend/reversal — divergência funciona em ambos
    scores[count].name      = "MACD_DIVERGENCE";
    scores[count].weight    = 14.0;
    scores[count].buyScore  = 0.0;
    scores[count].sellScore = 0.0;
    {
        double mdBuy, mdSell;
        GetMACDDivergenceScore(mdBuy, mdSell);
        scores[count].buyScore  = mdBuy;
        scores[count].sellScore = mdSell;
    }
    count++;
    if(InpUseSuperTrend && InpSTinScores) {
        scores[count].name      = "SUPERTREND";
        scores[count].weight    = InpSTweight;
        scores[count].buyScore  = 0.0;
        scores[count].sellScore = 0.0;
        {
            double stBuy, stSell;
            GetSuperTrendScore(stBuy, stSell);
            scores[count].buyScore  = stBuy;
            scores[count].sellScore = stSell;
        }
        count++;
    }

    // ----- 31. Ondas de Elliott -----
    if(InpUseElliottWaves) {
        scores[count].name      = "ELLIOTT_WAVES";
        scores[count].weight    = InpWeightElliott;
        scores[count].buyScore  = 0.0;
        scores[count].sellScore = 0.0;
        {
            double ewBuy, ewSell;
            GetElliottWaveScore(ewBuy, ewSell);
            scores[count].buyScore  = ewBuy;
            scores[count].sellScore = ewSell;
        }
        count++;
    }

    // ----- 32. VWAP (TF atual) -----
    if(InpUseVWAP) {
        scores[count].name      = "VWAP";
        scores[count].weight    = InpWeightVWAP;
        scores[count].buyScore  = 0.0;
        scores[count].sellScore = 0.0;
        {
            double vwBuy, vwSell;
            GetVWAPScore(vwBuy, vwSell);
            scores[count].buyScore  = vwBuy;
            scores[count].sellScore = vwSell;
        }
        count++;
    }

    // ----- 33. VWAP MTF (timeframe superior) -----
    if(InpUseVWAPMTF) {
        scores[count].name      = "VWAP_MTF";
        scores[count].weight    = InpWeightVWAPMTF;
        scores[count].buyScore  = 0.0;
        scores[count].sellScore = 0.0;
        {
            double vmBuy, vmSell;
            GetVWAPMTFScore(vmBuy, vmSell);
            scores[count].buyScore  = vmBuy;
            scores[count].sellScore = vmSell;
        }
        count++;
    }

    // ----- 35. (vago) -----
    // [R38] O cruzamento da linha zero deixou de ser um voto próprio: virou o
    // recorte 4 de GetMACDCompositeScore. Ele lia o mesmo bufferMACDHist que
    // "MACD" e "MACD_ACCEL" — três votos disparando no mesmo movimento.

    // ----- 34. MACD_VWAP_PULLBACK — setup de alta probabilidade -----
    // Lógica: preço recuou até a VWAP (suporte/resistência intraday)
    // E o MACD confirma retomada da direção → entrada premium
    // Este score COMPLEMENTA o VWAP direction filter do gate 17A
    if(InpUseVWAP && g_vwapValid && g_vwapValue > 0 && macdValid) {
        scores[count].name      = "MACD_VWAP_PB";
        // [R38] Era InpWeightVWAP * 1.5 (18 pontos). O multiplicador inflava as
        // DUAS famílias ao mesmo tempo: este é um sinal de VWAP com o MACD
        // apenas confirmando, então o peso da VWAP sozinha é o correto.
        scores[count].weight    = InpWeightVWAP;
        scores[count].buyScore  = 0.0;
        scores[count].sellScore = 0.0;

        double bidPB  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double atrPB  = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                         bufferATR[1] : SymbolInfoDouble(_Symbol, SYMBOL_POINT)*50;
        double distPB = MathAbs(bidPB - g_vwapValue);
        // FIX v3.2: nearVWAP ampliado de 0.8×ATR → 1.5×ATR
        // Para BTC com ATR=$1500, antes exigia <$1200 da VWAP — muito restritivo
        bool nearVWAPpb = (distPB < atrPB * 1.5);

        if(nearVWAPpb && ArraySize(bufferMACD)>1 && ArraySize(bufferMACDHist)>2) {
            double histMinPB = atrPB * 0.015;
            bool aboveVWAP   = (bidPB > g_vwapValue);
            bool belowVWAP   = (bidPB < g_vwapValue);

            // FIX Bug 3: usar barras fechadas para crossover — [0] é barra viva
            bool crossBullPB  = aboveVWAP &&
                                (bufferMACD[1] > bufferMACDSignal[1]) &&
                                (bufferMACD[2] <= bufferMACDSignal[2]);
            bool histBullPB   = aboveVWAP &&
                                (bufferMACDHist[1] >  histMinPB) &&
                                (bufferMACDHist[1] >  bufferMACDHist[2]);

            bool crossBearPB  = belowVWAP &&
                                (bufferMACD[1] < bufferMACDSignal[1]) &&
                                (bufferMACD[2] >= bufferMACDSignal[2]);
            bool histBearPB   = belowVWAP &&
                                (bufferMACDHist[1] < -histMinPB) &&
                                (bufferMACDHist[1] <  bufferMACDHist[2]);

            // Score escalonado pela proximidade da VWAP:
            // Quanto mais perto, mais alto o score (máximo quando distância < 0.3×ATR)
            double proxMult = 1.0 - MathMin(distPB / (atrPB * 0.8), 1.0); // 0..1
            double baseScore = 0.5 + proxMult * 0.5; // 0.50..1.00

            if(crossBullPB)       scores[count].buyScore  = MathMin(baseScore * 1.10, 1.0);
            else if(histBullPB)   scores[count].buyScore  = MathMin(baseScore * 0.85, 1.0);
            if(crossBearPB)       scores[count].sellScore = MathMin(baseScore * 1.10, 1.0);
            else if(histBearPB)   scores[count].sellScore = MathMin(baseScore * 0.85, 1.0);

            if(debugEhPermitido && (scores[count].buyScore > 0.5 || scores[count].sellScore > 0.5)) {
                static datetime lastMVLog = 0;
                datetime ccMV = iTime(_Symbol, PERIOD_CURRENT, 0);
                if(ccMV != lastMVLog) {
                    lastMVLog = ccMV;
                    Print(StringFormat("MACD_VWAP_PB: %s | dist=%.1f pts (%.1f%% do ATR) | "
                                       "cross=%s hist=%s | score buy=%.2f sell=%.2f",
                                       aboveVWAP ? "ACIMA da VWAP" : "ABAIXO da VWAP",
                                       distPB / SymbolInfoDouble(_Symbol, SYMBOL_POINT),
                                       distPB / atrPB * 100,
                                       (crossBullPB||crossBearPB) ? "SIM" : "NAO",
                                       (histBullPB ||histBearPB)  ? "SIM" : "NAO",
                                       scores[count].buyScore, scores[count].sellScore));
                }
            }
        }
        count++;
    }

    // ----- 35. BREAKOUT MOMENTUM (bar[0] viva) — detector de spikes explosivos -----
    // Score especial: usa barra viva para capturar movimentos tipo o spike de $1.300
    // do gráfico de 26/04. O estado g_bm já foi atualizado por UpdateBreakoutMomentumState()
    // que roda a cada tick, antes de chegar aqui.
    if(InpUseBreakoutMomentum) {
        scores[count].name      = "BREAKOUT_MOMENTUM";
        // Peso amplificado durante o breakout para forçar ultrapassagem do threshold
        scores[count].weight    = g_bm.active ? (25.0 * InpBMWeightMultiplier) : 25.0;
        scores[count].buyScore  = 0.0;
        scores[count].sellScore = 0.0;
        GetBreakoutMomentumScore(scores[count].buyScore, scores[count].sellScore);
        count++;
    }

    ArrayResize(scores, count);
}

//+------------------------------------------------------------------+
//| Calcula probabilidade de alta para a hora atual                 |
//+------------------------------------------------------------------+
double GetSeasonalProb(int hour, int dayOfWeek, int month) {
    // [R20] Cache. Esta função é chamada de CalculateIndicatorScores, ou seja,
    // a cada geração de sinal — e faz um CopyRates de
    // (InpSeasonalLookbackDays * 24h / periodo) barras: em M5 com 30 dias são
    // 8.640 barras, mais um laço completo sobre elas, por chamada.
    // O resultado só pode mudar quando muda a hora (ou o dia/mês), então
    // memorizamos por chave hora/dia/mês.
    static int      cachedHour  = -1;
    static int      cachedDow   = -1;
    static int      cachedMonth = -1;
    static double   cachedProb  = 0.5;
    static datetime cachedAt    = 0;

    if(hour == cachedHour && dayOfWeek == cachedDow && month == cachedMonth &&
       cachedAt > 0 && TimeCurrent() - cachedAt < 3600)
        return cachedProb;

    int periodSecs = PeriodSeconds(PERIOD_CURRENT);
    if(periodSecs <= 0) periodSecs = 3600;

    int barsNeeded = (InpSeasonalLookbackDays * 24 * 3600) / periodSecs;
    barsNeeded = MathMax(barsNeeded, 200);

    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    int copied = CopyRates(_Symbol, PERIOD_CURRENT, 0, barsNeeded, rates);
    if(copied < 50) return 0.5;   // sem dados: não memoriza (tenta de novo depois)

    int countHour = 0, upHour = 0;
    int countDay  = 0, upDay  = 0;
    int countMon  = 0, upMon  = 0;

    for(int i = 0; i < copied; i++) {
        MqlDateTime dt;
        TimeToStruct(rates[i].time, dt);
        bool isUp = (rates[i].close > rates[i].open);

        if(dt.hour == hour)          { countHour++; if(isUp) upHour++; }
        if(dt.day_of_week == dayOfWeek) { countDay++;  if(isUp) upDay++;  }
        if(dt.mon == month)          { countMon++;  if(isUp) upMon++;  }
    }

    // FIX #9: Exigir mínimo de 20 amostras por dimensão para confiabilidade
    // Com TF H4 e 30 dias de lookback = ~180 barras → countHour pode ser < 10
    int minSamples = 20;
    bool hourReliable = (countHour >= minSamples);
    bool dayReliable  = (countDay  >= minSamples);
    bool monReliable  = (countMon  >= minSamples);

    // Se NENHUMA dimensão tem dados confiáveis, retornar neutro
    if(!hourReliable && !dayReliable && !monReliable) {
        if(debugEhPermitido)
            Print("Sazonalidade: amostras insuficientes para ",
                  EnumToString((ENUM_TIMEFRAMES)Period()),
                  " (H:", countHour, " D:", countDay, " M:", countMon,
                  ") — retornando neutro 0.5");
        // [R20] memoriza também o resultado neutro: sem isso o recálculo
        // pesado seria refeito a cada sinal justamente no caso mais comum.
        cachedHour = hour; cachedDow = dayOfWeek; cachedMonth = month;
        cachedProb = 0.5;  cachedAt  = TimeCurrent();
        return 0.5;
    }

    double probHour = hourReliable ? (double)upHour / (double)countHour : 0.5;
    double probDay  = dayReliable  ? (double)upDay  / (double)countDay  : 0.5;
    double probMon  = monReliable  ? (double)upMon  / (double)countMon  : 0.5;

    // Pesos adaptivos: mais peso para dimensões com dados confiáveis
    double wHour = hourReliable ? 0.55 : 0.0;
    double wDay  = dayReliable  ? 0.30 : 0.0;
    double wMon  = monReliable  ? 0.15 : 0.0;
    double wTotal = wHour + wDay + wMon;

    if(wTotal <= 0) return 0.5;

    double weighted = (probHour * wHour + probDay * wDay + probMon * wMon) / wTotal;

    // [R20] grava o cache
    cachedHour = hour; cachedDow = dayOfWeek; cachedMonth = month;
    cachedProb = weighted; cachedAt = TimeCurrent();

    if(debugEhPermitido)
        Print(StringFormat("Sazonalidade | H%02d: %.2f (%d) | Dia%d: %.2f (%d) | Mês%d: %.2f (%d) | Final: %.2f",
              hour, probHour, countHour,
              dayOfWeek, probDay, countDay,
              month, probMon, countMon,
              weighted));

    return weighted;
}

double CalculateMarketDrift(bool isBuySignal) {
    double drift = 0.0;
    double totalWeight = 0.0;

    // ----------------------------------------------------------------
    // COMPONENTE 1: Regime de mercado (peso 35%)
    // Base do drift — define o contexto geral
    // ----------------------------------------------------------------
    double regimeDrift = 0.0;
    double regimeWeight = 0.35;

    switch(currentRegime) {
        case REGIME_TRENDING_UP:
            regimeDrift = isBuySignal ? 0.7 : -0.7;
            break;
        case REGIME_TRENDING_DOWN:
            regimeDrift = isBuySignal ? -0.7 : 0.7;
            break;
        case REGIME_RANGING:
            regimeDrift = 0.0; // sem drift em ranging
            break;
        case REGIME_VOLATILE:
            regimeDrift = 0.0; // drift incerto em volatilidade extrema
            regimeWeight = 0.15; // reduz peso em volatile
            break;
        default:
            regimeDrift = 0.0;
            regimeWeight = 0.0; // desconhecido = sem contribuição
            break;
    }

    drift       += regimeDrift * regimeWeight;
    totalWeight += regimeWeight;

    // ----------------------------------------------------------------
    // COMPONENTE 2: Força da tendência via ADX (peso 25%)
    // Quanto mais forte o ADX, maior o drift na direção correta
    // ----------------------------------------------------------------
    double adxDrift  = 0.0;
    double adxWeight = 0.25;

    if(adxValid && ArraySize(bufferADX) > 1 &&
       ArraySize(bufferADXPlus) > 1 && ArraySize(bufferADXMinus) > 1) {

        // FIX: usar barra fechada [1]
        double adx     = bufferADX[1];
        double diPlus  = bufferADXPlus[1];
        double diMinus = bufferADXMinus[1];

        // Normalizar ADX: 20=mínimo relevante, 50=muito forte
        double adxNorm = MathMax(0.0, MathMin((adx - 20.0) / 30.0, 1.0));

        // Direção do DI
        bool diAligned = (isBuySignal  && diPlus  > diMinus) ||
                         (!isBuySignal && diMinus > diPlus);

        // Magnitude da dominância do DI
        double diTotal    = diPlus + diMinus;
        double diStrength = diTotal > 0 ?
                            MathAbs(diPlus - diMinus) / diTotal : 0.0;

        // ✅ CORREÇÃO: DI temporariamente oposto durante pullback
        // num regime forte não deve penalizar tanto quanto uma
        // tendência contrária real.
        //
        // Exemplo real (log 15:25):
        // SELL em TRENDING_DOWN, regime confirma, MAs confirmam,
        // mas DI+ > DI- temporariamente → penalidade máxima de -0.80
        // derrubava o drift total para -0.470 → prob = 0.04 → rejeitava
        //
        // Com penaltyMultiplier = 0.3:
        // penalidade reduz de -0.80 para -0.24
        // drift total sobe para positivo → prob ≈ 0.40 → aprova ✅
        double penaltyMultiplier = 1.0;
        if(!diAligned) {
            bool regimeConfirms =
                ( isBuySignal && currentRegime == REGIME_TRENDING_UP)   ||
                (!isBuySignal && currentRegime == REGIME_TRENDING_DOWN);
            if(regimeConfirms)
                penaltyMultiplier = 0.3; // pullback em tendência confirmada
        }

        adxDrift = diAligned ?
                    adxNorm * diStrength :
                   -adxNorm * diStrength * penaltyMultiplier;

    } else {
        adxWeight = 0.0; // ADX indisponível = sem contribuição
    }

    drift       += adxDrift * adxWeight;
    totalWeight += adxWeight;

    // ----------------------------------------------------------------
    // COMPONENTE 3: Alinhamento das médias móveis (peso 25%)
    // Conta quantas MAs estão alinhadas com o sinal
    // ----------------------------------------------------------------
    double maDrift  = 0.0;
    double maWeight = 0.25;

    if(ma9Valid && ma21Valid && ma50Valid && ma200Valid &&
       ArraySize(bufferMA9)   > 0 && ArraySize(bufferMA21)  > 0 &&
       ArraySize(bufferMA50)  > 0 && ArraySize(bufferMA200) > 0) {

        double price  = iClose(_Symbol, PERIOD_CURRENT, 0);
        int    maAligned = 0;
        int    maTotal   = 4;

        // FIX: usar close fechado [1] em vez de price (bid vivo)
        double priceMD = iClose(_Symbol, PERIOD_CURRENT, 1);
        if(isBuySignal) {
            if(priceMD > bufferMA9[1])   maAligned++;
            if(priceMD > bufferMA21[1])  maAligned++;
            if(priceMD > bufferMA50[1])  maAligned++;
            if(priceMD > bufferMA200[1]) maAligned++;
        } else {
            if(priceMD < bufferMA9[1])   maAligned++;
            if(priceMD < bufferMA21[1])  maAligned++;
            if(priceMD < bufferMA50[1])  maAligned++;
            if(priceMD < bufferMA200[1]) maAligned++;
        }

        // FIX: cascata usando barras fechadas [1]
        bool cascadeUp   = bufferMA9[1] > bufferMA21[1] &&
                           bufferMA21[1] > bufferMA50[1] &&
                           bufferMA50[1] > bufferMA200[1];
        bool cascadeDown = bufferMA9[1] < bufferMA21[1] &&
                           bufferMA21[1] < bufferMA50[1] &&
                           bufferMA50[1] < bufferMA200[1];

        // Score base: proporção de MAs alinhadas
        double maScore = (double)maAligned / (double)maTotal;

        // Bônus por alinhamento em cascata perfeito
        if( isBuySignal && cascadeUp)   maScore = MathMin(maScore + 0.25, 1.0);
        if(!isBuySignal && cascadeDown) maScore = MathMin(maScore + 0.25, 1.0);

        // Mapear de [0,1] para [-1,1]: 0.5 = neutro, 1.0 = totalmente alinhado
        maDrift = (maScore - 0.5) * 2.0;

    } else {
        maWeight = 0.0; // MAs indisponíveis = sem contribuição
    }

    drift       += maDrift * maWeight;
    totalWeight += maWeight;

    // ----------------------------------------------------------------
    // COMPONENTE 4: MACD como confirmador de momentum (peso 15%)
    // Verifica se o momentum está acelerando na direção do sinal
    // ----------------------------------------------------------------
    double macdDrift  = 0.0;
    double macdWeight = 0.15;

    if(macdValid && ArraySize(bufferMACD)      > 1 &&
                    ArraySize(bufferMACDSignal) > 1 &&
                    ArraySize(bufferMACDHist)   > 2) {

        // FIX: usar barras fechadas [1] e [2]
        bool macdAligned = ( isBuySignal && bufferMACD[1] > bufferMACDSignal[1]) ||
                           (!isBuySignal && bufferMACD[1] < bufferMACDSignal[1]);

        bool histAccel   = ( isBuySignal && bufferMACDHist[1] > bufferMACDHist[2]) ||
                           (!isBuySignal && bufferMACDHist[1] < bufferMACDHist[2]);

        if(macdAligned && histAccel) macdDrift =  0.8; // momentum confirmado
        else if(macdAligned)         macdDrift =  0.4; // alinhado mas desacelerando
        else if(histAccel)           macdDrift =  0.0; // cruzando — neutro
        else                         macdDrift = -0.5; // contra o sinal

    } else {
        macdWeight = 0.0; // MACD indisponível = sem contribuição
    }

    drift       += macdDrift * macdWeight;
    totalWeight += macdWeight;

    // ----------------------------------------------------------------
    // NORMALIZAÇÃO FINAL
    // Se o peso total for zero (todos indicadores indisponíveis),
    // retorna drift zero (sem viés)
    // ----------------------------------------------------------------
    if(totalWeight <= 0.0) return 0.0;

    // Normalizar pelo peso total real
    double normalizedDrift = drift / totalWeight;

    // Garantir que esteja no intervalo [-1.0, +1.0]
    return MathMax(-1.0, MathMin(1.0, normalizedDrift));
}

//+------------------------------------------------------------------+
//| Simula trajetórias e retorna probabilidade de atingir TP antes do SL
//+------------------------------------------------------------------+
double MonteCarloProbability(double entry, double sl, double tp,
                              double atr, int simulations = 1000) {
    // VALIDAÇÕES
    if(sl == 0 || tp == 0 || atr == 0 || entry == 0) return 0.5;
    if(simulations <= 0) return 0.5;

    double distSL = MathAbs(entry - sl);
    double distTP = MathAbs(entry - tp);

    if(distSL <= 0 || distTP <= 0) return 0.5;

    bool isBuySignal = (sl < entry);

    // ======= CÁLCULO DO DRIFT DO MERCADO =======
    double rawDrift = CalculateMarketDrift(isBuySignal);
    // rawDrift está em [-1.0, +1.0]
    // +1.0 = mercado muito favorável ao trade
    // -1.0 = mercado muito contra o trade
    // 0.0 = neutro

    double driftScale = 0.15;  // 15% do stepSize
    double stepSizeAtr = atr * 0.15;
    double stepSizeGran = distSL / 10.0;
    double stepSize = MathMin(stepSizeAtr, stepSizeGran);

    if(stepSize <= 0) stepSize = atr * 0.05;

    // ======= APLICAR DRIFT CORRETO PARA BUY/SELL =======
    double driftPerStep = rawDrift * driftScale * stepSize;
    
    // 🔴 CRÍTICO: Inverter drift para SELL
    // Para BUY: drift positivo = preço sobe = favorável ✓
    // Para SELL: drift positivo = preço sobe = DESFAVORÁVEL ❌
    if(!isBuySignal) {
        driftPerStep = -driftPerStep;  // ✅ CORREÇÃO
    }

    // [resto do código já está correto]
    
    double stepsParaTP = distTP / stepSize;
    int maxSteps = (int)MathMin(
        MathMax(stepsParaTP * stepsParaTP * 5.0, 500.0),
        5000.0);

    int wins = 0;
    int resolved = 0;

    for(int i = 0; i < simulations; i++) {
        double price = entry;
        bool hitSL = false;
        bool hitTP = false;
        int steps = 0;

        while(!hitSL && !hitTP && steps < maxSteps) {
            // Box-Muller para Z normal
            double u1 = (MathRand() + 1.0) / 32768.0;
            double u2 = (MathRand() + 1.0) / 32768.0;
            double z = MathSqrt(-2.0 * MathLog(u1)) *
                       MathCos(2.0 * M_PI * u2);

            price += driftPerStep + (z * stepSize);

            // Verificar barreiras
            if(isBuySignal) {
                if(price <= sl) hitSL = true;
                if(price >= tp) hitTP = true;
            } else {
                if(price >= sl) hitSL = true;
                if(price <= tp) hitTP = true;
            }
            steps++;
        }

        if(hitTP || hitSL) {
            resolved++;
            if(hitTP) wins++;
        }
    }

    // Proteção contra resultado espúrio
    if(resolved < simulations / 10) {
        if(debugEhPermitido)
            Print("MonteCarlo: Poucas resoluções (", resolved, "/", simulations, "). Retornando 0.5");
        return 0.5;
    }

    double prob = (double)wins / (double)resolved;

    if(debugEhPermitido)
        Print("MonteCarlo: prob=", DoubleToString(prob, 3),
              " | drift=", DoubleToString(rawDrift, 3),
              " | isBuy=", isBuySignal ? "SIM" : "NÃO",
              " | wins=", wins, "/", resolved,
              " | RR=", DoubleToString(distTP/distSL, 2));

    return prob;
}

//+------------------------------------------------------------------+
//| Calcula score de tendência combinando múltiplos fatores         |
//+------------------------------------------------------------------+
void GetMultiTrendScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;
    double totalWeight = 0.0;

    // 1. Posição em relação à MA200 (peso 3)
    if(ma200Valid && ArraySize(bufferMA200) > 0) {
        double price = iClose(_Symbol, PERIOD_CURRENT, 0);
        if(price > bufferMA200[0]) buyScore  += 3.0;
        else                       sellScore += 3.0;
        totalWeight += 3.0;
    }

    // 2. Inclinação da MA50 (peso 2)
    if(ma50Valid && ArraySize(bufferMA50) > 1) {
        if(bufferMA50[0] > bufferMA50[1]) buyScore  += 2.0;
        else                              sellScore += 2.0;
        totalWeight += 2.0;
    }

    // 3. ADX + DI (peso 4)
    if(adxValid &&
       ArraySize(bufferADX)      > 0 &&
       ArraySize(bufferADXPlus)  > 0 &&
       ArraySize(bufferADXMinus) > 0 &&
       bufferADX[0] > 25) {
        if(bufferADXPlus[0] > bufferADXMinus[0]) buyScore  += 4.0;
        else                                      sellScore += 4.0;
        totalWeight += 4.0;
    }

    // 4. MACD (peso 3)
    if(macdValid && ArraySize(bufferMACD) > 0 && ArraySize(bufferMACDSignal) > 0) {
        if(bufferMACD[0] > bufferMACDSignal[0]) buyScore  += 3.0;
        else                                    sellScore += 3.0;
        totalWeight += 3.0;
    }

    // 5. Posição das MAs curtas (peso 2)
    if(ma9Valid && ma21Valid && ArraySize(bufferMA9) > 0 && ArraySize(bufferMA21) > 0) {
        if(bufferMA9[0] > bufferMA21[0]) buyScore  += 2.0;
        else                             sellScore += 2.0;
        totalWeight += 2.0;
    }

    if(totalWeight > 0.0) {
        buyScore  /= totalWeight;
        sellScore /= totalWeight;
    } else {
        buyScore  = 0.0;
        sellScore = 0.0;
    }
}

//+------------------------------------------------------------------+
//| Funções auxiliares para os componentes SMC                      |
//+------------------------------------------------------------------+
void GetMarketStructureScore(double &buy, double &sell) {
    buy  = 0.0;
    sell = 0.0;
    if(!InpUseMarketStructure) return;
    if(ArraySize(swingPoints) < 4) return;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr   = (atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0) ?
                    bufferATR[0] : point * 10;

    // 1. Obter estrutura de mercado
    ENUM_MARKET_STRUCTURE structure = GetMarketStructure();

    // Score base pela estrutura
    double structureScore = 0.0;
    if(structure == STRUCTURE_UPTREND)   structureScore =  0.6;
    if(structure == STRUCTURE_DOWNTREND) structureScore = -0.6;

    // 2. Verificar BOS recente (quebra do último swing relevante)
    bool recentBullBOS = false, recentBearBOS = false;
    double bosLevel    = 0.0;
    double structuralSL = 0.0;

    // Encontrar último topo e fundo significativos
    double lastHigh = 0, lastLow = 0;
    int    lastHighIdx = -1, lastLowIdx = -1;

    for(int i = 0; i < ArraySize(swingPoints) && (lastHighIdx<0||lastLowIdx<0); i++) {
        if(swingPoints[i].isHigh && lastHighIdx < 0) {
            lastHigh    = swingPoints[i].price;
            lastHighIdx = i;
        }
        if(!swingPoints[i].isHigh && lastLowIdx < 0) {
            lastLow    = swingPoints[i].price;
            lastLowIdx = i;
        }
    }

    // BOS bullish: candle fechou acima do último topo
    double closedBar = iClose(_Symbol, PERIOD_CURRENT, 1);
    if(lastHigh > 0 && closedBar > lastHigh) {
        recentBullBOS = true;
        bosLevel      = lastHigh;           // nível que foi rompido
        structuralSL  = lastLow;            // SL = último fundo estrutural
    }
    // BOS bearish: candle fechou abaixo do último fundo
    if(lastLow > 0 && closedBar < lastLow) {
        recentBearBOS = true;
        bosLevel      = lastLow;
        structuralSL  = lastHigh;           // SL = último topo estrutural
    }

    // 3. Verificar se está em PULLBACK após BOS
    // Pullback = preço retornou ao nível rompido (zona de ±1 ATR)
    double pullbackZoneHigh = bosLevel + atr * 0.5;
    double pullbackZoneLow  = bosLevel - atr * 0.5;
    bool   inPullback       = (bid >= pullbackZoneLow && bid <= pullbackZoneHigh);

    // 4. Verificar confirmação do pullback (preço rejeitou o nível)
    // Candle anterior fechou ALÉM do nível rompido após toque
    double prevClose = iClose(_Symbol, PERIOD_CURRENT, 1);
    double prevLow   = iLow(_Symbol,   PERIOD_CURRENT, 1);
    double prevHigh  = iHigh(_Symbol,  PERIOD_CURRENT, 1);

    bool bullishRejection = recentBullBOS &&
                            prevLow  <= pullbackZoneHigh &&  // tocou a zona
                            prevClose > bosLevel;             // fechou acima = rejeição

    bool bearishRejection = recentBearBOS &&
                            prevHigh >= pullbackZoneLow  &&  // tocou a zona
                            prevClose < bosLevel;             // fechou abaixo = rejeição

    // 5. Calcular score final
    // Estrutura alinhada: score base
    if(structure == STRUCTURE_UPTREND)   buy  = MathMax(buy,  0.5);
    if(structure == STRUCTURE_DOWNTREND) sell = MathMax(sell, 0.5);

    // BOS recente sem pullback ainda: score moderado (esperar)
    if(recentBullBOS && !inPullback && bid > bosLevel) {
        buy  = MathMax(buy,  0.6);
        sell = 0.0;
    }
    if(recentBearBOS && !inPullback && bid < bosLevel) {
        sell = MathMax(sell, 0.6);
        buy  = 0.0;
    }

    // BOS + PULLBACK + REJEIÇÃO = sinal de alta qualidade (Estratégia 1 do e-Book)
    if(bullishRejection) {
        buy  = MathMax(buy,  0.90);  // score alto: setup completo
        sell = 0.0;
        if(debugEhPermitido) {
            static datetime lastBOSLog = 0;
            datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
            if(cc != lastBOSLog) {
                lastBOSLog = cc;
                Print("BOS+PULLBACK+REJEIÇÃO BULLISH | Nível=",
                      DoubleToString(bosLevel,_Digits),
                      " SL_estrutural=", DoubleToString(structuralSL,_Digits));
            }
        }
    }
    if(bearishRejection) {
        sell = MathMax(sell, 0.90);
        buy  = 0.0;
        if(debugEhPermitido) {
            static datetime lastBOSLog2 = 0;
            datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
            if(cc != lastBOSLog2) {
                lastBOSLog2 = cc;
                Print("BOS+PULLBACK+REJEIÇÃO BEARISH | Nível=",
                      DoubleToString(bosLevel,_Digits),
                      " SL_estrutural=", DoubleToString(structuralSL,_Digits));
            }
        }
    }

    // Normalizar
    buy  = MathMin(buy,  1.0);
    sell = MathMin(sell, 1.0);
    if(MathAbs(buy - sell) < 0.15) { buy *= 0.5; sell *= 0.5; }
}

void GetOrderBlockScore(double &buy, double &sell) {
    buy  = 0.0;
    sell = 0.0;
    if(!InpUseOrderBlocks || ArraySize(orderBlocks) == 0) return;

    double bid       = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr       = (atrValid && ArraySize(bufferATR) > 0) ? bufferATR[0] : point * 10;
    double proximity = MathMax(InpOrderBlockProximity * point, atr * 0.5);

    datetime now = TimeCurrent();

    double bestBuy  = 0.0;
    double bestSell = 0.0;

    for(int i = 0; i < ArraySize(orderBlocks); i++) {
        double obHigh = orderBlocks[i].high;
        double obLow  = orderBlocks[i].low;

        // Verifica se o preço está próximo ou dentro do bloco
        bool   priceNearBlock = (bid >= obLow - proximity && bid <= obHigh + proximity);
        if(!priceNearBlock) continue;

        // --- Componente 1: Força do bloco (0.0 a 1.0) ---
        // [CORRIGIDO] Normalizado de 0 a 10 em vez de 5-10 sempre
        double strengthScore = (double)orderBlocks[i].strength / 10.0;

        // --- Componente 2: Proximidade (quanto mais próximo, maior o score) ---
        double distToBlock;
        if(bid >= obLow && bid <= obHigh) {
            distToBlock = 0.0; // dentro do bloco = distância zero
        } else {
            distToBlock = MathMin(MathAbs(bid - obLow), MathAbs(bid - obHigh));
        }
        double proximityScore = MathMax(1.0 - (distToBlock / proximity), 0.0);

        // --- Componente 3: Idade do bloco (blocos recentes valem mais) ---
        int barsAge = Bars(_Symbol, PERIOD_CURRENT, orderBlocks[i].time, now);
        double ageScore;
        if(barsAge <= 5)        ageScore = 1.0;
        else if(barsAge <= 15)  ageScore = 0.8;
        else if(barsAge <= 30)  ageScore = 0.6;
        else if(barsAge <= InpOrderBlockMaxAge * 0.5) ageScore = 0.4;
        else                    ageScore = 0.2;

        // --- Score final ponderado ---
        double obScore = strengthScore  * 0.4 +
                         proximityScore * 0.35 +
                         ageScore       * 0.25;

        obScore = MathMin(obScore, 1.0);

        if(orderBlocks[i].isBullish) {
            if(obScore > bestBuy)  bestBuy  = obScore;
        } else {
            if(obScore > bestSell) bestSell = obScore;
        }
    }

    buy  = bestBuy;
    sell = bestSell;
}

void GetLiquidityGrabScore(double &buy, double &sell) {
    buy  = 0.0;
    sell = 0.0;
    if(!InpUseLiquidityGrab || ArraySize(swingPoints) == 0) return;

    // FIX #5: usar barra fechada (index 1) em vez da barra live (index 0)
    // Evita sinais gerados em barras ainda abertas
    double currentHigh  = iHigh(_Symbol, PERIOD_CURRENT, 1);
    double currentLow   = iLow(_Symbol, PERIOD_CURRENT, 1);
    double currentClose = iClose(_Symbol, PERIOD_CURRENT, 1);
    double currentOpen  = iOpen(_Symbol, PERIOD_CURRENT, 1);
    double point        = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    double atr = 1.0;
    if(atrValid && ArraySize(bufferATR) > 0 && bufferATR[0] > 0)
        atr = bufferATR[0];

    // Volume atual vs média
    double volRatio = 1.0;
    {
        MqlRates rates[]; ArraySetAsSeries(rates, true);
        if(CopyRates(_Symbol, PERIOD_CURRENT, 0, 20, rates) >= 20) {
            long sumVol = 0;
            for(int i = 1; i < 20; i++) sumVol += rates[i].tick_volume;
            double avgVol = (double)sumVol / 19.0;
            if(avgVol > 0) volRatio = (double)rates[0].tick_volume / avgVol;
        }
    }

    // --- Testar grab bullish (varre stops abaixo e reverte para cima) ---
    double bestBullScore = 0.0;
    for(int i = 0; i < ArraySize(swingPoints); i++) {
        if(swingPoints[i].isHigh) continue; // busca fundos
        double support = swingPoints[i].price;

        // Condição básica: wick tocou abaixo do suporte e fechou acima
        if(currentLow < support && currentClose > support && currentClose > currentOpen) {

            // Score componente 1: tamanho da wick abaixo do suporte (em ATR)
            double wickSize    = (support - currentLow) / atr;
            double wickScore   = MathMin(wickSize / 0.5, 1.0); // 0.5 ATR = score máximo

            // Score componente 2: força da reversão (close bem acima do suporte)
            double reversalSize  = (currentClose - support) / atr;
            double reversalScore = MathMin(reversalSize / 0.3, 1.0);

            // Score componente 3: volume confirmando (volume acima da média)
            double volumeScore = MathMin((volRatio - 1.0) / 1.5, 1.0);
            volumeScore = MathMax(volumeScore, 0.2); // mínimo 0.2 mesmo sem volume alto

            // Score final ponderado
            double grabScore = wickScore * 0.4 + reversalScore * 0.35 + volumeScore * 0.25;
            if(grabScore > bestBullScore) bestBullScore = grabScore;
        }
    }

    // --- Testar grab bearish (varre stops acima e reverte para baixo) ---
    double bestBearScore = 0.0;
    for(int i = 0; i < ArraySize(swingPoints); i++) {
        if(!swingPoints[i].isHigh) continue; // busca topos
        double resistance = swingPoints[i].price;

        // Condição básica: wick tocou acima da resistência e fechou abaixo
        if(currentHigh > resistance && currentClose < resistance && currentClose < currentOpen) {

            double wickSize    = (currentHigh - resistance) / atr;
            double wickScore   = MathMin(wickSize / 0.5, 1.0);

            double reversalSize  = (resistance - currentClose) / atr;
            double reversalScore = MathMin(reversalSize / 0.3, 1.0);

            double volumeScore = MathMin((volRatio - 1.0) / 1.5, 1.0);
            volumeScore = MathMax(volumeScore, 0.2);

            double grabScore = wickScore * 0.4 + reversalScore * 0.35 + volumeScore * 0.25;
            if(grabScore > bestBearScore) bestBearScore = grabScore;
        }
    }

    buy  = MathMin(bestBullScore, 1.0);
    sell = MathMin(bestBearScore, 1.0);
}

//+------------------------------------------------------------------+
//| Inicializa o contexto de reversão (chamar em OnInit)            |
//+------------------------------------------------------------------+
void InitReversalContext() {
    g_reversal.state             = REVERSAL_NONE;
    g_reversal.originalDirection = SIGNAL_NONE;
    g_reversal.reversalDirection = SIGNAL_NONE;
    g_reversal.peakPrice         = 0.0;
    g_reversal.atrAtPeak         = 0.0;
    g_reversal.detectedTime      = 0;
    g_reversal.confirmedTime     = 0;
    g_reversal.candlesWaited     = 0;
    g_reversal.maxCandlesWait    = 6; // máximo 6 candles M5 = 30 minutos
    g_reversal.macdConfirmed     = false;
    g_reversal.candlesConfirmed  = false;
    g_reversal.rsiConfirmed      = false;
    g_reversal.diConfirmed       = false;
    g_reversal.confirmationScore = 0;
}

bool DetectReversalPeak(long posType) {
    // Só detecta se não há reversão em andamento
    if(g_reversal.state != REVERSAL_NONE) return false;

    if(!atrValid || ArraySize(bufferATR) == 0 || bufferATR[0] <= 0) return false;
    if(!bbValid  || ArraySize(bufferBBUpper) == 0) return false;
    if(!rsiValid || ArraySize(bufferRSI) == 0) return false;

    double atr   = bufferATR[0];
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double margin = MathMax(point * 10, atr * 0.3);

    // ── Calcular amplitude do movimento ──────────────────────────────
    double hh30 = iHigh(_Symbol, PERIOD_CURRENT, 0);
    double ll30 = iLow(_Symbol,  PERIOD_CURRENT, 0);
    for(int k = 1; k < 30; k++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, k);
        double l = iLow(_Symbol,  PERIOD_CURRENT, k);
        if(h > hh30) hh30 = h;
        if(l < ll30) ll30 = l;
    }
    double amplitude       = hh30 - ll30;
    double amplitudeFactor = (atr > 0) ? amplitude / atr : 0;

    // Só ativa para movimentos parabólicos (>= 5×ATR)
    if(amplitudeFactor < 5.0) return false;

    bool isPeakTop    = false;
    bool isPeakBottom = false;

    // ── Critérios de extremo para BUY (detectar topo) ─────────────────
    if(posType == POSITION_TYPE_BUY) {
        // 1. Preço tocou ou ultrapassou BB superior
        bool atBBTop = (bid >= bufferBBUpper[0] - margin);

        // 2. RSI em zona de overbought
        bool rsiOverbought = (bufferRSI[0] > 65.0);

        // 3. MACD cruzou bearish (MACD abaixo do Signal)
        bool macdBearish = macdValid &&
                           ArraySize(bufferMACD) > 0 &&
                           ArraySize(bufferMACDSignal) > 0 &&
                           bufferMACD[0] < bufferMACDSignal[0];

        // 4. Primeira vela bearish após alta (candle de reversão)
        double c0 = iClose(_Symbol, PERIOD_CURRENT, 0);
        double o0 = iOpen(_Symbol,  PERIOD_CURRENT, 0);
        bool firstBearCandle = (c0 < o0); // vela atual é bearish

        // 5. Queda brusca da máxima recente (>= 0.8×ATR do topo)
        double recentHigh = hh30;
        bool sharpDropFromPeak = ((recentHigh - bid) >= atr * 0.8);

        // Contagem de critérios (2 obrigatórios: movimento parabólico + 1 mais)
        int peakScore = (atBBTop         ? 1 : 0) +
                        (rsiOverbought   ? 1 : 0) +
                        (macdBearish     ? 1 : 0) +
                        (firstBearCandle ? 1 : 0) +
                        (sharpDropFromPeak ? 1 : 0);

        // Extremo detectado com 3+ critérios
        isPeakTop = (peakScore >= 3);

        if(isPeakTop && debugEhPermitido) {
            Print("REVERSAL: Topo detectado | AmpFactor=",
                  DoubleToString(amplitudeFactor,1), "×ATR",
                  " | Score=", peakScore,
                  " | BB=",    atBBTop         ? "S" : "N",
                  " | RSI=",   rsiOverbought   ? "S" : "N",
                  " | MACD=",  macdBearish     ? "S" : "N",
                  " | Candle=",firstBearCandle ? "S" : "N",
                  " | Sharp=", sharpDropFromPeak ? "S" : "N");
        }
    }

    // ── Critérios de extremo para SELL (detectar fundo) ──────────────
    if(posType == POSITION_TYPE_SELL) {
        bool atBBBottom = (bid <= bufferBBLower[0] + margin);
        bool rsiOversold = (bufferRSI[0] < 35.0);
        bool macdBullish = macdValid &&
                           ArraySize(bufferMACD) > 0 &&
                           ArraySize(bufferMACDSignal) > 0 &&
                           bufferMACD[0] > bufferMACDSignal[0];
        double c0 = iClose(_Symbol, PERIOD_CURRENT, 0);
        double o0 = iOpen(_Symbol,  PERIOD_CURRENT, 0);
        bool firstBullCandle = (c0 > o0);
        double recentLow = ll30;
        bool sharpRiseFromBottom = ((bid - recentLow) >= atr * 0.8);

        int peakScore = (atBBBottom          ? 1 : 0) +
                        (rsiOversold         ? 1 : 0) +
                        (macdBullish         ? 1 : 0) +
                        (firstBullCandle     ? 1 : 0) +
                        (sharpRiseFromBottom ? 1 : 0);

        isPeakBottom = (peakScore >= 3);

        if(isPeakBottom && debugEhPermitido) {
            Print("REVERSAL: Fundo detectado | AmpFactor=",
                  DoubleToString(amplitudeFactor,1), "×ATR",
                  " | Score=", peakScore);
        }
    }

    if(!isPeakTop && !isPeakBottom) return false;

    // ── Configurar contexto de reversão ───────────────────────────────
    g_reversal.state             = REVERSAL_PEAK;
    g_reversal.originalDirection = (posType == POSITION_TYPE_BUY) ?
                                    SIGNAL_BUY : SIGNAL_SELL;
    g_reversal.reversalDirection = (posType == POSITION_TYPE_BUY) ?
                                    SIGNAL_SELL : SIGNAL_BUY;
    g_reversal.peakPrice         = bid;
    g_reversal.atrAtPeak         = atr;
    g_reversal.detectedTime      = TimeCurrent();
    g_reversal.candlesWaited     = 0;
    g_reversal.macdConfirmed     = false;
    g_reversal.candlesConfirmed  = false;
    g_reversal.rsiConfirmed      = false;
    g_reversal.diConfirmed       = false;
    g_reversal.confirmationScore = 0;

    // Máximo de candles para aguardar: proporcional ao ATR
    // Movimento maior = mais tempo para confirmar (max 8 candles = 40min em M5)
    g_reversal.maxCandlesWait = (int)MathMin(MathMax(amplitudeFactor, 4), 8);

    return true; // Sinaliza para fechar a posição atual
}

//+------------------------------------------------------------------+
//| Atualiza os critérios de confirmação da reversão                |
//| Chamada a cada novo candle enquanto state == REVERSAL_WAITING   |
//+------------------------------------------------------------------+
void UpdateReversalConfirmation() {
    if(g_reversal.state != REVERSAL_WAITING &&
       g_reversal.state != REVERSAL_PEAK) return;

    g_reversal.state         = REVERSAL_WAITING;
    g_reversal.candlesWaited++;

    // Expirou sem confirmar
    if(g_reversal.candlesWaited > g_reversal.maxCandlesWait) {
        if(debugEhPermitido)
            Print("REVERSAL: Expirou após ", g_reversal.candlesWaited,
                  " candles sem confirmação completa.");
        g_reversal.state = REVERSAL_EXPIRED;
        return;
    }

    bool isBearishReversal = (g_reversal.reversalDirection == SIGNAL_SELL);

    // ── Critério 1: MACD ──────────────────────────────────────────────
    // MACD deve ter cruzado E estar se afastando do Signal
    if(!g_reversal.macdConfirmed && macdValid &&
       ArraySize(bufferMACD) > 1 && ArraySize(bufferMACDSignal) > 1) {
        if(isBearishReversal) {
            bool macdCrossedDown = (bufferMACD[0] < bufferMACDSignal[0]);
            bool macdDivergingDown = (bufferMACD[0] < bufferMACD[1]);
            g_reversal.macdConfirmed = (macdCrossedDown && macdDivergingDown);
        } else {
            bool macdCrossedUp = (bufferMACD[0] > bufferMACDSignal[0]);
            bool macdDivergingUp = (bufferMACD[0] > bufferMACD[1]);
            g_reversal.macdConfirmed = (macdCrossedUp && macdDivergingUp);
        }
    }

    // ── Critério 2: Velas consecutivas ───────────────────────────────
    // Pelo menos 2 velas na direção da reversão (velas 1 e 2 já fechadas)
    if(!g_reversal.candlesConfirmed && g_reversal.candlesWaited >= 2) {
        double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);
        double o1 = iOpen(_Symbol,  PERIOD_CURRENT, 1);
        double c2 = iClose(_Symbol, PERIOD_CURRENT, 2);
        double o2 = iOpen(_Symbol,  PERIOD_CURRENT, 2);

        if(isBearishReversal) {
            bool candle1Bear = (c1 < o1); // vela 1 bearish
            bool candle2Bear = (c2 < o2); // vela 2 bearish
            g_reversal.candlesConfirmed = (candle1Bear && candle2Bear);
        } else {
            bool candle1Bull = (c1 > o1);
            bool candle2Bull = (c2 > o2);
            g_reversal.candlesConfirmed = (candle1Bull && candle2Bull);
        }
    }

    // ── Critério 3: RSI ───────────────────────────────────────────────
    // RSI deve estar saindo da zona extrema na direção correta
    if(!g_reversal.rsiConfirmed && rsiValid && ArraySize(bufferRSI) > 1) {
        double rsi0 = bufferRSI[0];
        double rsi1 = bufferRSI[1];
        if(isBearishReversal) {
            // RSI veio de overbought e está caindo
            bool rsiFromOverbought = (rsi1 > 60.0);
            bool rsiFalling        = (rsi0 < rsi1);
            bool rsiBelow60        = (rsi0 < 60.0);
            g_reversal.rsiConfirmed = (rsiFromOverbought && rsiFalling && rsiBelow60);
        } else {
            bool rsiFromOversold = (rsi1 < 40.0);
            bool rsiRising       = (rsi0 > rsi1);
            bool rsiAbove40      = (rsi0 > 40.0);
            g_reversal.rsiConfirmed = (rsiFromOversold && rsiRising && rsiAbove40);
        }
    }

    // ── Critério 4: ADX DI ───────────────────────────────────────────
    // DI da direção da reversão deve estar crescendo ou já dominante
    if(!g_reversal.diConfirmed && adxValid &&
       ArraySize(bufferADXPlus)  > 1 &&
       ArraySize(bufferADXMinus) > 1) {
        if(isBearishReversal) {
            // -DI crescendo ou já maior que +DI
            bool diMinusGrowing  = (bufferADXMinus[0] > bufferADXMinus[1]);
            bool diMinusDominant = (bufferADXMinus[0] > bufferADXPlus[0]);
            g_reversal.diConfirmed = (diMinusGrowing || diMinusDominant);
        } else {
            bool diPlusGrowing   = (bufferADXPlus[0] > bufferADXPlus[1]);
            bool diPlusDominant  = (bufferADXPlus[0] > bufferADXMinus[0]);
            g_reversal.diConfirmed = (diPlusGrowing || diPlusDominant);
        }
    }

    // ── Score e decisão ───────────────────────────────────────────────
    g_reversal.confirmationScore = (g_reversal.macdConfirmed    ? 1 : 0) +
                                   (g_reversal.candlesConfirmed  ? 1 : 0) +
                                   (g_reversal.rsiConfirmed      ? 1 : 0) +
                                   (g_reversal.diConfirmed        ? 1 : 0);

    if(debugEhPermitido) {
        static datetime lastConfLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastConfLog) {
            lastConfLog = cc;
            Print("REVERSAL AGUARDANDO | Candle=", g_reversal.candlesWaited,
                  "/", g_reversal.maxCandlesWait,
                  " | Score=", g_reversal.confirmationScore, "/4",
                  " | MACD=",   g_reversal.macdConfirmed   ? "✓" : "✗",
                  " | Candles=",g_reversal.candlesConfirmed ? "✓" : "✗",
                  " | RSI=",    g_reversal.rsiConfirmed     ? "✓" : "✗",
                  " | DI=",     g_reversal.diConfirmed       ? "✓" : "✗");
        }
    }

    // Confirmação: todos os 4 critérios (conservador = exige tudo)
    if(g_reversal.confirmationScore >= 4) {
        g_reversal.state         = REVERSAL_CONFIRMED;
        g_reversal.confirmedTime = TimeCurrent();
        Print("✅ REVERSAL CONFIRMADO! Direção=",
              EnumToString(g_reversal.reversalDirection),
              " | Aguardou ", g_reversal.candlesWaited, " candles",
              " | PeakPrice=", DoubleToString(g_reversal.peakPrice, _Digits));
    }
}

//+------------------------------------------------------------------+
//| Verifica se a reversão está confirmada e libera entrada         |
//| Retorna SIGNAL_BUY, SIGNAL_SELL ou SIGNAL_NONE                  |
//+------------------------------------------------------------------+
ENUM_SIGNAL_TYPE GetReversalSignal() {
    if(g_reversal.state == REVERSAL_CONFIRMED) {
        // Verificar se o sinal ainda faz sentido
        // (preço não se afastou demais do pico)
        double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double maxDistance = g_reversal.atrAtPeak * 3.0;

        if(MathAbs(bid - g_reversal.peakPrice) > maxDistance) {
            if(debugEhPermitido)
                Print("REVERSAL: Sinal expirou — preço se afastou demais do pico.");
            g_reversal.state = REVERSAL_EXPIRED;
            return SIGNAL_NONE;
        }

        return g_reversal.reversalDirection;
    }

    // Resetar se expirou
    if(g_reversal.state == REVERSAL_EXPIRED) {
        if(debugEhPermitido)
            Print("REVERSAL: Estado resetado (expirado).");
        InitReversalContext();
    }

    return SIGNAL_NONE;
}

//+------------------------------------------------------------------+
//| Reseta o contexto após usar o sinal de reversão                 |
//+------------------------------------------------------------------+
void ResetReversalAfterEntry() {
    if(g_reversal.state == REVERSAL_CONFIRMED) {
        if(debugEhPermitido)
            Print("REVERSAL: Resetado após entrada na direção oposta.");
        InitReversalContext();
    }
}

//+------------------------------------------------------------------+
//| INICIALIZAR INDICADORES                                          |
//+------------------------------------------------------------------+
bool InitializeIndicators() {
    PrintDebug("=== INICIALIZANDO INDICADORES (MODO RIGOROSO) ===");

    handleRSI = iRSI(_Symbol, PERIOD_CURRENT, RSIPeriodAdjusted, PRICE_CLOSE);
    rsiValid = (handleRSI != INVALID_HANDLE);
    if(!rsiValid) {
        PrintDebug("ERRO CRÍTICO: Indicador RSI falhou!");
        return false;
    }

    handleMACD = iMACD(_Symbol, PERIOD_CURRENT, InpMACDFast, InpMACDSlow, InpMACDSignal, PRICE_CLOSE);
    macdValid = (handleMACD != INVALID_HANDLE);
    if(!macdValid) {
        PrintDebug("ERRO CRÍTICO: Indicador MACD falhou!");
        return false;
    }

    handleADX = iADX(_Symbol, PERIOD_CURRENT, InpADXPeriod);
    adxValid = (handleADX != INVALID_HANDLE);
    if(!adxValid) {
        PrintDebug("ERRO CRÍTICO: Indicador ADX falhou!");
        return false;
    }

    handleStoch = iStochastic(_Symbol, PERIOD_CURRENT, InpStochK, InpStochD, InpStochSlowing, MODE_SMA, STO_LOWHIGH);
    stochValid = (handleStoch != INVALID_HANDLE);
    if(!stochValid) {
        PrintDebug("ERRO CRÍTICO: Indicador Estocástico falhou!");
        return false;
    }

    handleCCI = iCCI(_Symbol, PERIOD_CURRENT, InpCCIPeriod, PRICE_TYPICAL);
    cciValid = (handleCCI != INVALID_HANDLE);
    if(!cciValid) {
        PrintDebug("ERRO CRÍTICO: Indicador CCI falhou!");
        return false;
    }

    handleBB = iBands(_Symbol, PERIOD_CURRENT, BBPeriodAdjusted, 0, BBDeviationAdjusted, PRICE_CLOSE);
    bbValid = (handleBB != INVALID_HANDLE);
    if(!bbValid) {
        PrintDebug("ERRO CRÍTICO: Indicador Bollinger Bands falhou!");
        return false;
    }

    handleATR = iATR(_Symbol, PERIOD_CURRENT, ATRPeriodAdjusted);
    atrValid = (handleATR != INVALID_HANDLE);
    if(!atrValid) {
        PrintDebug("ERRO CRÍTICO: Indicador ATR falhou!");
        return false;
    }

    handleWilliams = iWPR(_Symbol, PERIOD_CURRENT, InpWilliamsPeriod);
    williamsValid = (handleWilliams != INVALID_HANDLE);
    if(!williamsValid) {
        PrintDebug("ERRO CRÍTICO: Indicador Williams %R falhou!");
        return false;
    }

    handleMA9 = iMA(_Symbol, PERIOD_CURRENT, InpMA9Period, 0, InpMAMethod, PRICE_CLOSE);
    ma9Valid = (handleMA9 != INVALID_HANDLE);
    if(!ma9Valid) {
        PrintDebug("ERRO CRÍTICO: Indicador MA9 falhou!");
        return false;
    }

    handleMA21 = iMA(_Symbol, PERIOD_CURRENT, InpMA21Period, 0, InpMAMethod, PRICE_CLOSE);
    ma21Valid = (handleMA21 != INVALID_HANDLE);
    if(!ma21Valid) {
        PrintDebug("ERRO CRÍTICO: Indicador MA21 falhou!");
        return false;
    }

    handleMA50 = iMA(_Symbol, PERIOD_CURRENT, InpMA50Period, 0, InpMAMethod, PRICE_CLOSE);
    ma50Valid = (handleMA50 != INVALID_HANDLE);
    if(!ma50Valid) {
        PrintDebug("ERRO CRÍTICO: Indicador MA50 falhou!");
        return false;
    }

    handleMA200 = iMA(_Symbol, PERIOD_CURRENT, InpMA200Period, 0, InpMAMethod, PRICE_CLOSE);
    ma200Valid = (handleMA200 != INVALID_HANDLE);
    if(!ma200Valid) {
        PrintDebug("ERRO CRÍTICO: Indicador MA200 falhou!");
        return false;
    }

    // FIX BUG 6: VOLUME_REAL não disponível em todos os brokers (especialmente XAUUSD/XM)
    // Usar VOLUME_TICK como fallback universal
    handleMFI = iMFI(_Symbol, PERIOD_CURRENT, 14, VOLUME_TICK);
    mfiValid = (handleMFI != INVALID_HANDLE);
    if(!mfiValid) {
        PrintDebug("AVISO: Indicador MFI falhou, mas não é crítico.");
    }
    
    // MACD Fast 3-10-16 (Linda Raschke) — NOVO
    if(!InitializeMACDFast()) {
        Print("AVISO: MACD Fast não inicializado. Usando apenas MACD padrão.");
    }

    // Inicializar contexto CHoCH
    g_choch.detected  = false;
    g_choch.confirmed = false;
    g_choch.barsAge   = 0;

    // Inicializar VWAP
    g_vwapValue   = 0.0;
    g_vwapValid   = false;
    g_vwapLastDay = 0;

    // Inicializar Elliott Wave context
    g_elliott.currentWave = EW_NONE;
    g_elliott.isValid     = false;
    g_elliott.isBullish   = true;
    g_elliott.fibQuality  = 0.0;
    g_elliott.buyScore    = 0.0;
    g_elliott.sellScore   = 0.0;
    g_elliott.lastUpdate  = 0;
    
//--- Parabolic SAR
    handleSAR = iSAR(_Symbol, PERIOD_CURRENT, 0.02, 0.2);
    sarValid = (handleSAR != INVALID_HANDLE);
    if(!sarValid) PrintDebug("AVISO: Indicador SAR falhou, mas não é crítico.");

//--- On Balance Volume
    handleOBV = iOBV(_Symbol, PERIOD_CURRENT, VOLUME_TICK);
    obvValid = (handleOBV != INVALID_HANDLE);
    if(!obvValid) PrintDebug("AVISO: Indicador OBV falhou, mas não é crítico.");

    int barsNeeded = MathMax(InpMA200Period, 100);
    if(Bars(_Symbol, PERIOD_CURRENT) < barsNeeded) {
        Print("ERRO CRÍTICO: Dados históricos insuficientes para indicadores!");
        return false;
    }
    
    // Handle ATR H4 para DetectH4LiquiditySweep (FIX #6)
    handleATR_H4_Global = iATR(_Symbol, PERIOD_H4, 14);
    if(handleATR_H4_Global == INVALID_HANDLE) {
        Print("AVISO: Handle ATR H4 não criado. Será criado na primeira detecção de sweep.");
    } else {
        if(debugEhPermitido)
            Print("Handle ATR H4 global criado com sucesso.");
    }
    
    ArraySetAsSeries(bufferRSI, true);
    ArraySetAsSeries(bufferMACD, true);
    ArraySetAsSeries(bufferMACDSignal, true);
    ArraySetAsSeries(bufferMACDHist, true);
    ArraySetAsSeries(bufferADX, true);
    ArraySetAsSeries(bufferADXPlus, true);
    ArraySetAsSeries(bufferADXMinus, true);
    ArraySetAsSeries(bufferStochK, true);
    ArraySetAsSeries(bufferStochD, true);
    ArraySetAsSeries(bufferCCI, true);
    ArraySetAsSeries(bufferBBUpper, true);
    ArraySetAsSeries(bufferBBMiddle, true);
    ArraySetAsSeries(bufferBBLower, true);
    ArraySetAsSeries(bufferATR, true);
    ArraySetAsSeries(bufferWilliams, true);
    ArraySetAsSeries(bufferMA9, true);
    ArraySetAsSeries(bufferMA21, true);
    ArraySetAsSeries(bufferMA50, true);
    ArraySetAsSeries(bufferMA200, true);
    ArraySetAsSeries(bufferMFI, true);

    // [R09] Antes: "if(!debugEhPermitido) return false;" — uma flag de LOG
    // alterava o comportamento de segurança. Nas contas listadas em
    // contaPermiteDebug() o EA inicializava com buffers vazios e passava a
    // operar às cegas. Falha crítica agora aborta a inicialização sempre.
    if(!UpdateIndicatorBuffers()) {
        Print("ERRO CRÍTICO: Não foi possível copiar dados dos indicadores!");
        return false;
    }

    Print("SUCESSO: Todos os indicadores principais inicializados corretamente!");
    Print("MFI: ", mfiValid ? "OK (Volume avançado)" : "Desativado");
    return true;
}
//+------------------------------------------------------------------+
//| ATUALIZAR BUFFERS DE INDICADORES                                 |
//+------------------------------------------------------------------+
bool UpdateIndicatorBuffers() {
    int bufferSize = 60;
    int copied;
    bool allBuffersOK = true;

    // RSI
    copied = CopyBuffer(handleRSI, 0, 0, bufferSize, bufferRSI);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer RSI. Código: ", GetLastError());
        allBuffersOK = false;
    }

    // MACD - copiar linha e sinal, depois recalcular histograma
copied = CopyBuffer(handleMACD, 0, 0, bufferSize, bufferMACD);
if(copied <= 0) {
    if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer MACD. Código: ", GetLastError());
    allBuffersOK = false;
} else {
    CopyBuffer(handleMACD, 1, 0, bufferSize, bufferMACDSignal);
    
    // ========== CORREÇÃO: redimensionar o array do histograma ==========
    // FIX BUG 2: usar o menor tamanho real copiado (não bufferSize fixo)
    // Se copied < bufferSize, acessar bufferMACD[i] para i>=copied causa leitura inválida
    int histCount = MathMin(ArraySize(bufferMACD), ArraySize(bufferMACDSignal));
    ArrayResize(bufferMACDHist, histCount);
    ArraySetAsSeries(bufferMACDHist, true);
    for(int i = 0; i < histCount; i++) {
        bufferMACDHist[i] = bufferMACD[i] - bufferMACDSignal[i];
    }
}

    // ADX
    copied = CopyBuffer(handleADX, 0, 0, bufferSize, bufferADX);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer ADX. Código: ", GetLastError());
        allBuffersOK = false;
    } else {
        // FIX BUG 4: verificar retorno de CopyBuffer para DI+ e DI-
        if(CopyBuffer(handleADX, 1, 0, bufferSize, bufferADXPlus)  <= 0) {
            if(debugEhPermitido) Print("ERRO: Falha ao copiar buffer DI+. Código: ", GetLastError());
            allBuffersOK = false;
        }
        if(CopyBuffer(handleADX, 2, 0, bufferSize, bufferADXMinus) <= 0) {
            if(debugEhPermitido) Print("ERRO: Falha ao copiar buffer DI-. Código: ", GetLastError());
            allBuffersOK = false;
        }
    }

    // Estocástico
    copied = CopyBuffer(handleStoch, 0, 0, bufferSize, bufferStochK);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer Estocástico K. Código: ", GetLastError());
        allBuffersOK = false;
    } else {
        // FIX BUG 4: verificar retorno para StochD
        if(CopyBuffer(handleStoch, 1, 0, bufferSize, bufferStochD) <= 0) {
            if(debugEhPermitido) Print("ERRO: Falha ao copiar buffer Stoch D. Código: ", GetLastError());
            allBuffersOK = false;
        }
    }

    // CCI
    copied = CopyBuffer(handleCCI, 0, 0, bufferSize, bufferCCI);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer CCI. Código: ", GetLastError());
        allBuffersOK = false;
    }

    // Bollinger Bands
    copied = CopyBuffer(handleBB, 0, 0, bufferSize, bufferBBMiddle);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer Bollinger Bands. Código: ", GetLastError());
        allBuffersOK = false;
    } else {
        // FIX BUG 4: verificar retorno para Upper e Lower
        if(CopyBuffer(handleBB, 1, 0, bufferSize, bufferBBUpper) <= 0) {
            if(debugEhPermitido) Print("ERRO: Falha ao copiar buffer BB Upper. Código: ", GetLastError());
            allBuffersOK = false;
        }
        if(CopyBuffer(handleBB, 2, 0, bufferSize, bufferBBLower) <= 0) {
            if(debugEhPermitido) Print("ERRO: Falha ao copiar buffer BB Lower. Código: ", GetLastError());
            allBuffersOK = false;
        }
    }

    // [R04] ATR alinhado com TODOS os demais buffers (offset 0).
    // Antes usava offset 1, o que fazia bufferATR[0] ser o ATR da barra
    // fechada [1]. Com isso, os ~62 pontos do código que usam bufferATR[1]
    // "para pegar a barra fechada" estavam na verdade lendo DUAS barras
    // atrás, e os que usam [0] liam a barra fechada achando ser a viva.
    // Convenção agora idêntica à de RSI/MACD/ADX/BB/MA:
    //   bufferATR[0] = barra viva   |   bufferATR[1] = última fechada
    copied = CopyBuffer(handleATR, 0, 0, bufferSize, bufferATR);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer ATR. Código: ", GetLastError());
        allBuffersOK = false;
    }

    // Williams %R
    copied = CopyBuffer(handleWilliams, 0, 0, bufferSize, bufferWilliams);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer Williams %R. Código: ", GetLastError());
        allBuffersOK = false;
    }

    // Médias móveis
    copied = CopyBuffer(handleMA9, 0, 0, bufferSize, bufferMA9);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer MA9. Código: ", GetLastError());
        allBuffersOK = false;
    }

    copied = CopyBuffer(handleMA21, 0, 0, bufferSize, bufferMA21);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer MA21. Código: ", GetLastError());
        allBuffersOK = false;
    }

    copied = CopyBuffer(handleMA50, 0, 0, bufferSize, bufferMA50);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer MA50. Código: ", GetLastError());
        allBuffersOK = false;
    }

    copied = CopyBuffer(handleMA200, 0, 0, bufferSize, bufferMA200);
    if(copied <= 0) {
        if(debugEhPermitido) Print("ERRO CRÍTICO: Falha ao copiar buffer MA200. Código: ", GetLastError());
        allBuffersOK = false;
    }

    // MFI (não crítico)
    if(mfiValid) {
        copied = CopyBuffer(handleMFI, 0, 0, bufferSize, bufferMFI);
        if(copied <= 0) {
            PrintDebug("AVISO: Falha ao copiar buffer MFI. Desativando análise MFI.");
            mfiValid = false;
        }
    }

    // SAR (não crítico)
    if(sarValid) {
        copied = CopyBuffer(handleSAR, 0, 0, bufferSize, bufferSAR);
        if(copied <= 0) {
            PrintDebug("AVISO: Falha ao copiar buffer SAR. Desativando.");
            sarValid = false;
        }
    }

    // OBV (não crítico)
    if(obvValid) {
        copied = CopyBuffer(handleOBV, 0, 0, bufferSize, bufferOBV);
        if(copied <= 0) {
            PrintDebug("AVISO: Falha ao copiar buffer OBV. Desativando.");
            obvValid = false;
        }
    }

    if(!allBuffersOK)
        Print("ERRO: Um ou mais buffers falharam.");

    return allBuffersOK;
}

//+------------------------------------------------------------------+
//| LIBERAR INDICADORES                                              |
//+------------------------------------------------------------------+
void ReleaseIndicators() {
    // Handles dos indicadores principais
    if(handleRSI      != INVALID_HANDLE) { IndicatorRelease(handleRSI);      handleRSI      = INVALID_HANDLE; }
    if(handleMACD     != INVALID_HANDLE) { IndicatorRelease(handleMACD);     handleMACD     = INVALID_HANDLE; }
    if(handleADX      != INVALID_HANDLE) { IndicatorRelease(handleADX);      handleADX      = INVALID_HANDLE; }
    if(handleStoch    != INVALID_HANDLE) { IndicatorRelease(handleStoch);    handleStoch    = INVALID_HANDLE; }
    if(handleCCI      != INVALID_HANDLE) { IndicatorRelease(handleCCI);      handleCCI      = INVALID_HANDLE; }
    if(handleBB       != INVALID_HANDLE) { IndicatorRelease(handleBB);       handleBB       = INVALID_HANDLE; }
    if(handleATR      != INVALID_HANDLE) { IndicatorRelease(handleATR);      handleATR      = INVALID_HANDLE; }
    if(handleWilliams != INVALID_HANDLE) { IndicatorRelease(handleWilliams); handleWilliams = INVALID_HANDLE; }
    if(handleMA9      != INVALID_HANDLE) { IndicatorRelease(handleMA9);      handleMA9      = INVALID_HANDLE; }
    if(handleMA21     != INVALID_HANDLE) { IndicatorRelease(handleMA21);     handleMA21     = INVALID_HANDLE; }
    if(handleMA50     != INVALID_HANDLE) { IndicatorRelease(handleMA50);     handleMA50     = INVALID_HANDLE; }
    if(handleMA200    != INVALID_HANDLE) { IndicatorRelease(handleMA200);    handleMA200    = INVALID_HANDLE; }
    if(handleMFI      != INVALID_HANDLE) { IndicatorRelease(handleMFI);      handleMFI      = INVALID_HANDLE; }
    if(handleSAR      != INVALID_HANDLE) { IndicatorRelease(handleSAR);      handleSAR      = INVALID_HANDLE; }
    if(handleOBV      != INVALID_HANDLE) { IndicatorRelease(handleOBV);      handleOBV      = INVALID_HANDLE; }

    // Handles MTF do CheckMTFConfirmation
    if(handleMA_MTF   != INVALID_HANDLE) { IndicatorRelease(handleMA_MTF);   handleMA_MTF   = INVALID_HANDLE; }
    if(handleRSI_MTF  != INVALID_HANDLE) { IndicatorRelease(handleRSI_MTF);  handleRSI_MTF  = INVALID_HANDLE; }
    if(handleMACD_MTF != INVALID_HANDLE) { IndicatorRelease(handleMACD_MTF); handleMACD_MTF = INVALID_HANDLE; }
    if(handleADX_MTF  != INVALID_HANDLE) { IndicatorRelease(handleADX_MTF);  handleADX_MTF  = INVALID_HANDLE; }

    // [CORRIGIDO] Handles do filtro de tendência principal
    // Antes eram estáticos locais e NUNCA eram liberados — leak de recursos
    if(handleMainMA_Global     != INVALID_HANDLE) {
        IndicatorRelease(handleMainMA_Global);
        handleMainMA_Global = INVALID_HANDLE;
        if(debugEhPermitido) Print("Handle MA tendência principal liberado.");
    }
    if(handleADX_Higher_Global != INVALID_HANDLE) {
        IndicatorRelease(handleADX_Higher_Global);
        handleADX_Higher_Global = INVALID_HANDLE;
        if(debugEhPermitido) Print("Handle ADX filtro superior liberado.");
    }

    // [CORRIGIDO] Handle ATR usado nos FVGs
    if(handleATR_FVG != INVALID_HANDLE) {
        IndicatorRelease(handleATR_FVG);
        handleATR_FVG = INVALID_HANDLE;
        if(debugEhPermitido) Print("Handle ATR FVG liberado.");
    }
    
    if(handleATR_H4_Global != INVALID_HANDLE) {
        IndicatorRelease(handleATR_H4_Global);
        handleATR_H4_Global = INVALID_HANDLE;
        if(debugEhPermitido) Print("Handle ATR H4 global liberado.");
    }
    
    // MACD Fast 3-10-16 — NOVO
    if(handleMACDFast != INVALID_HANDLE) {
        IndicatorRelease(handleMACDFast);
        handleMACDFast = INVALID_HANDLE;
        if(debugEhPermitido) Print("Handle MACD Fast liberado.");
    }
    
    if(debugEhPermitido) Print("Todos os handles de indicadores liberados.");
}

//+------------------------------------------------------------------+
//| AJUSTAR PARÂMETROS PARA O ATIVO                                  |
//+------------------------------------------------------------------+
void AdjustParametersForAsset() {
    Print("Ajustando parâmetros para ativo: ", _Symbol);

    switch(assetConfig.category) {
    case CAT_METALS:
        ATRPeriodAdjusted = 50;
        RSIPeriodAdjusted = 20;
        BBPeriodAdjusted = 25;
        BBDeviationAdjusted = 2.5;
        Print("Configurado para METAL (Ouro/Prata)");
        break;

    case CAT_CRYPTO:
        ATRPeriodAdjusted = 100;
        RSIPeriodAdjusted = 25;
        BBPeriodAdjusted = 30;
        BBDeviationAdjusted = 3.0;
        Print("Configurado para CRIPTOMOEDA");
        break;

    case CAT_FOREX_MAJOR:
        ATRPeriodAdjusted = 14;
        RSIPeriodAdjusted = 14;
        BBPeriodAdjusted = 20;
        BBDeviationAdjusted = 2.0;
        Print("Configurado para FOREX MAJOR");
        break;

    case CAT_INDICES:
        ATRPeriodAdjusted = 20;
        RSIPeriodAdjusted = 16;
        BBPeriodAdjusted = 22;
        BBDeviationAdjusted = 2.2;
        Print("Configurado para ÍNDICES");
        break;

    default:
        Print("Usando configurações padrão");
        break;
    }
}

//+------------------------------------------------------------------+
//| IMPRIMIR INFORMAÇÕES DO SÍMBOLO                                  |
//+------------------------------------------------------------------+
void PrintSymbolInfo() {
    Print("=== INFO SÍMBOLO ", _Symbol, " ===");
    Print("Volume mínimo: ", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
    Print("Volume máximo: ", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX));
    Print("Volume step: ", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));
    Print("Spread: ", SymbolInfoInteger(_Symbol, SYMBOL_SPREAD));
    Print("Pontos: ", SymbolInfoDouble(_Symbol, SYMBOL_POINT));
    Print("Dígitos: ", SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
    Print("Tick Value: ", SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE));
    Print("Tick Size: ", SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE));
    Print("==================================");
}

//+------------------------------------------------------------------+
//| DETECTAR CATEGORIA DO ATIVO                                      |
//+------------------------------------------------------------------+
void DetectAssetCategory() {
    string symbol = _Symbol;

    if(StringLen(symbol) >= 6) {
        assetConfig.baseCurrency = StringSubstr(symbol, 0, 3);
        assetConfig.quoteCurrency = StringSubstr(symbol, 3, 3);
    }

// Metais
    string metals[] = {"XAUUSD", "GOLD", "XAU", "XAGUSD", "SILVER", "XAG"};
    for(int i = 0; i < ArraySize(metals); i++) {
        if(StringFind(symbol, metals[i]) >= 0) {
            ConfigureMetal();
            return;
        }
    }

// Forex Majors
    string forexMajors[] = {"EURUSD", "GBPUSD", "USDJPY", "USDCHF", "AUDUSD", "USDCAD", "NZDUSD"};
    for(int i = 0; i < ArraySize(forexMajors); i++) {
        if(StringFind(symbol, forexMajors[i]) >= 0) {
            ConfigureForexMajor();
            return;
        }
    }

// Índices
    string indices[] = {"US500", "US30", "US100", "GER40", "UK100", "JP225", "HK50"};
    for(int i = 0; i < ArraySize(indices); i++) {
        if(StringFind(symbol, indices[i]) >= 0) {
            ConfigureIndex();
            return;
        }
    }

// Crypto
    string crypto[] = {"BTCUSD", "ETHUSD", "LTCUSD", "XRPUSD"};
    for(int i = 0; i < ArraySize(crypto); i++) {
        if(StringFind(symbol, crypto[i]) >= 0) {
            ConfigureCrypto();
            return;
        }
    }

// Energias
    string energy[] = {"OIL", "BRENT", "WTI", "NGAS"};
    for(int i = 0; i < ArraySize(energy); i++) {
        if(StringFind(symbol, energy[i]) >= 0) {
            ConfigureEnergy();
            return;
        }
    }

    ConfigureForexMinor();
}

//+------------------------------------------------------------------+
//| CONFIGURAR FOREX MAJOR                                           |
//+------------------------------------------------------------------+
void ConfigureForexMajor() {
    assetConfig.symbol = _Symbol;
    assetConfig.category = CAT_FOREX_MAJOR;
    assetConfig.spreadMax = InpSpreadMax > 0 ? InpSpreadMax : 5.0;
    assetConfig.slMin = 10;
    assetConfig.tpMin = 25;
    assetConfig.lotDefault = 0.01;
    assetConfig.trade24Hours = true;
    assetConfig.tradeWeekend = false;
    // FIX #3: Moedas para filtro de notícias
    assetConfig.baseCurrency  = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
    assetConfig.quoteCurrency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
    Print("Ativo configurado como FOREX MAJOR");
}

//+------------------------------------------------------------------+
//| CONFIGURAR FOREX MINOR                                           |
//+------------------------------------------------------------------+
void ConfigureForexMinor() {
    assetConfig.symbol = _Symbol;
    assetConfig.category = CAT_FOREX_MINOR;
    assetConfig.spreadMax = InpSpreadMax > 0 ? InpSpreadMax : 5.0;
    assetConfig.slMin = 15;
    assetConfig.tpMin = 40;
    assetConfig.lotDefault = 0.01;
    assetConfig.trade24Hours = true;
    assetConfig.tradeWeekend = false;
    // FIX #3: Moedas para filtro de notícias
    assetConfig.baseCurrency  = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
    assetConfig.quoteCurrency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
    Print("Ativo configurado como FOREX MINOR");
}

//+------------------------------------------------------------------+
//| CONFIGURAR METAL                                                 |
//+------------------------------------------------------------------+
void ConfigureMetal() {
    assetConfig.symbol = _Symbol;
    assetConfig.category = CAT_METALS;
    assetConfig.spreadMax = InpSpreadMax > 0 ? InpSpreadMax : 50.0;

    // FIX #3: Definir moedas para filtro de notícias
    assetConfig.baseCurrency  = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
    assetConfig.quoteCurrency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
    if(StringLen(assetConfig.quoteCurrency) == 0) assetConfig.quoteCurrency = "USD";
    if(StringLen(assetConfig.baseCurrency)  == 0) assetConfig.baseCurrency  = "XAU";

    // Cálculo dinâmico baseado no ATR
    double atr = 0;
    int atrHandle = iATR(_Symbol, PERIOD_CURRENT, 14);
    if(atrHandle != INVALID_HANDLE) {
        double atrBuffer[1];
        if(CopyBuffer(atrHandle, 0, 1, 1, atrBuffer) == 1) {
            atr = atrBuffer[0];
        }
        IndicatorRelease(atrHandle);
    }

    if(atr <= 0) {
        long spreadPoints = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
        atr = spreadPoints * 3.0; // Fallback
    }

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    // STOP: 2.5 x ATR (antes 1.5) – mais espaço
    assetConfig.slMin = (int)((atr * 2.5) / point);
    // TP: 4.5 x ATR (antes 3.0) – manter RR ~1.8
    assetConfig.tpMin = (int)((atr * 4.5) / point);

    // Garantir mínimo de segurança contra spread
    long spreadPoints = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
    int spreadMin = (int)(spreadPoints * 4);  // 4x o spread
    if(assetConfig.slMin < spreadMin) assetConfig.slMin = spreadMin;
    if(assetConfig.tpMin < spreadMin * 2) assetConfig.tpMin = spreadMin * 2;

    assetConfig.lotDefault = NormalizeLot(0.1);
    assetConfig.trade24Hours = true;
    assetConfig.tradeWeekend = false;

    Print("Ativo configurado como METAL | SL mínimo: ", assetConfig.slMin,
          " pontos (", DoubleToString(assetConfig.slMin * point, _Digits),
          ") | TP mínimo: ", assetConfig.tpMin, " pontos");
}

//+------------------------------------------------------------------+
//| CONFIGURAR ÍNDICE                                                |
//+------------------------------------------------------------------+
void ConfigureIndex() {
    assetConfig.symbol = _Symbol;
    assetConfig.category = CAT_INDICES;
    assetConfig.spreadMax = InpSpreadMax > 0 ? InpSpreadMax : 600.0;
    assetConfig.slMin = 200;
    assetConfig.tpMin = 500;
    assetConfig.lotDefault = 0.01;
    assetConfig.trade24Hours = false;
    assetConfig.tradeWeekend = false;
    assetConfig.baseCurrency  = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
    assetConfig.quoteCurrency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
    Print("Ativo configurado como ÍNDICE");
}

//+------------------------------------------------------------------+
//| CONFIGURAR CRIPTOMOEDA                                           |
//+------------------------------------------------------------------+
void ConfigureCrypto() {
    assetConfig.symbol = _Symbol;
    assetConfig.category = CAT_CRYPTO;
    assetConfig.spreadMax = InpSpreadMax > 0 ? InpSpreadMax : 2500.0;
    assetConfig.slMin = 3000;
    assetConfig.tpMin = 5000;

    double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    assetConfig.lotDefault = MathMax(minLot, 0.01);

    assetConfig.trade24Hours = true;
    assetConfig.tradeWeekend = true;
    assetConfig.baseCurrency  = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
    assetConfig.quoteCurrency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
    Print("Ativo configurado como CRIPTOMOEDA");
}

//+------------------------------------------------------------------+
//| CONFIGURAR ENERGIA                                               |
//+------------------------------------------------------------------+
void ConfigureEnergy() {
    assetConfig.symbol = _Symbol;
    assetConfig.category = CAT_ENERGY;
    assetConfig.spreadMax = InpSpreadMax > 0 ? InpSpreadMax : 5.0;
    assetConfig.slMin = 30;
    assetConfig.tpMin = 60;
    assetConfig.lotDefault = 0.01;
    assetConfig.trade24Hours = false;
    assetConfig.tradeWeekend = false;
    assetConfig.baseCurrency  = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
    assetConfig.quoteCurrency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
    if(StringLen(assetConfig.quoteCurrency) == 0) assetConfig.quoteCurrency = "USD";
    Print("Ativo configurado como ENERGIA");
}

//+------------------------------------------------------------------+
//| VERIFICAR SE ESTÁ DENTRO DO HORÁRIO DE TRADING                   |
//+------------------------------------------------------------------+
bool IsWithinTradingHours() {
    if(assetConfig.category == CAT_METALS) {
        bool goldActive = IsGoldActiveSession();
        if(!goldActive) {
            // FIX: dead zone 22:00-23:30 UTC = BLOQUEAR entradas
            // Fontes: TMGM, EBC, TradeFactor — pior janela do dia para XAUUSD
            // Spreads alargados, liquidez mínima, moves direcionais incomuns
            static datetime lastDeadLog = 0;
            if(TimeGMT() - lastDeadLog > 1800) {
                lastDeadLog = TimeGMT();
                Print("GOLD DEAD ZONE (22:00-23:30 UTC) — entradas BLOQUEADAS. "
                      "Spread alto, liquidez mínima.");
            }
            return false;  // FIX: bloquear entradas (antes retornava true)
        }
        return true;
    }

    if(InpTrade24Hours) {
        SessionKillzone kz = GetCurrentKillzone();
        if(!kz.isActive && debugEhPermitido) {
            static datetime lastDeadLog2 = 0;
            if(TimeCurrent() - lastDeadLog2 > 1800) {
                lastDeadLog2 = TimeCurrent();
                Print("DEAD_ZONE ativa — sinais com qualidade reduzida (mult=",
                      DoubleToString(kz.qualityMult, 1), ")");
            }
        }
        return true;
    }

    MqlDateTime dt;
    TimeToStruct(TimeCurrent(), dt);

    if(InpStartHour == 0 && InpEndHour == 24) return true;

    if(InpStartHour > InpEndHour) {
        if(dt.hour >= InpStartHour || dt.hour < InpEndHour) return true;
    } else {
        if(dt.hour >= InpStartHour && dt.hour < InpEndHour) return true;
    }

    return false;
}

//+------------------------------------------------------------------+
//| VERIFICAR SE É DIA DE TRADING                                    |
//+------------------------------------------------------------------+
bool IsTradingDay() {
    MqlDateTime dt;
    TimeToStruct(TimeCurrent(), dt);

    if(assetConfig.tradeWeekend)
        return true;

    switch(dt.day_of_week) {
    case 1:
        return InpTradeMonday;
    case 2:
        return InpTradeTuesday;
    case 3:
        return InpTradeWednesday;
    case 4:
        return InpTradeThursday;
    case 5:
        return InpTradeFriday;
    default:
        return false;
    }
}

//+------------------------------------------------------------------+
//| VERIFICAR SPREAD                                                 |
//+------------------------------------------------------------------+
// [R14][R25] CheckSpread agora compartilha a conversão e o limite com
// IsSpreadAcceptable e aceita o bypass do Breakout Momentum.
bool CheckSpread(bool allowBreakoutMomentum) {
    double spreadPips = GetSpreadPips();
    if(spreadPips <= 0.0) return true;   // spread indisponível → não bloqueia

    double maxPips = GetMaxSpreadPips(allowBreakoutMomentum);

    if(spreadPips > maxPips) {
        // Log com rate-limit para não poluir o terminal
        static datetime lastSpreadLog = 0;
        if(TimeCurrent() - lastSpreadLog > 60) {
            lastSpreadLog = TimeCurrent();
            Print("Spread alto bloqueando trades: ", DoubleToString(spreadPips, 1),
                  " pips | Máximo: ", DoubleToString(maxPips, 1), " pips",
                  allowBreakoutMomentum ? " (limite BM)" : "");
        }
        return false;
    }

    // Spread acima do normal porém dentro da tolerância do breakout explosivo
    if(allowBreakoutMomentum && spreadPips > assetConfig.spreadMax && InpBMPrintLog) {
        static datetime lastBMSpreadLog = 0;
        if(TimeCurrent() - lastBMSpreadLog > 30) {
            lastBMSpreadLog = TimeCurrent();
            Print("BREAKOUT_MOMENTUM: spread elevado mas dentro do limite BM (",
                  DoubleToString(spreadPips, 1), "/", DoubleToString(maxPips, 1),
                  " pips) — entrada liberada");
        }
    }
    return true;
}

//+------------------------------------------------------------------+
//| EXECUTAR TRADE                                                   |
//+------------------------------------------------------------------+
void ExecuteTrade(SignalData &signal) {
    if(aguardandoExecucao) {
        if(TimeCurrent() - aguardandoSince < EXEC_TIMEOUT_SEC) {
            Print("Aguardando confirmação da ordem anterior. Novo trade ignorado.");
            return;
        }
        aguardandoExecucao = false; // timeout — força liberação
    }
    aguardandoExecucao = true;
    aguardandoSince    = TimeCurrent();

    if(!symbolInfo.RefreshRates()) {
        Print("Erro ao atualizar rates. Trade abortado.");
        aguardandoExecucao = false;
        return;
    }

    double price  = (signal.signal == SIGNAL_BUY) ? symbolInfo.Ask() : symbolInfo.Bid();
    double point  = symbolInfo.Point();
    int    digits = (int)symbolInfo.Digits();

    // FIX 3: Calcular lote com SL REAL (não ATR fixo) para risco correto
    // signal.suggestedSL já contém o SL final (estrutural ou ATR — o maior)
    double lot = 0.0;
    if(InpUseDynamicLot && !InpUseKellyCriterion) {
        lot = CalculatePositionSizeVolatility(signal.suggestedSL); // passa SL real
    } else if(InpUseKellyCriterion && stats.totalTrades > 20) {
        double avgWin = 0, avgLoss = 0;
        int wins = 0, losses = 0;
        for(int i = 0; i < ArraySize(stats.tradeHistory); i++) {
            if(stats.tradeHistory[i] > 0) { avgWin  += stats.tradeHistory[i];          wins++;   }
            else                          { avgLoss  += MathAbs(stats.tradeHistory[i]); losses++; }
        }
        if(wins   > 0) avgWin  /= wins;
        if(losses > 0) avgLoss /= losses;
        double wr = stats.totalTrades > 0 ?
                    (double)stats.winTrades / stats.totalTrades : 0.5;
        lot = CalculatePositionSizeKelly(wr, avgWin, avgLoss);
    } else {
        lot = CalculateLotSize(signal.suggestedSL);
    }

    // FIX 3b: Removida dupla normalização (CalculatePositionSizeVolatility já normaliza)
    // Aplicar apenas clamp nos limites do usuário
    double requestedLot = lot;
    lot = MathMax(InpMinLotSize, MathMin(InpMaxLotSize, NormalizeLot(lot)));

    if(lot > requestedLot * 1.5 && requestedLot > 0) {
        Print(StringFormat(
            "⚠️ AVISO: Lote amplificado pelo mínimo do broker! "
            "Calculado: %.4f → Ajustado: %.2f (%.1fx maior). "
            "Verifique se o risco é aceitável.",
            requestedLot, lot, lot / requestedLot));
    }

    if(lot <= 0) {
        Print("Erro: Lote inválido: ", lot);
        aguardandoExecucao = false;
        return;
    }

    // O risco monetário é validado depois dos ajustes finais de SL por S/R.
    double sl, tp;
    if(signal.signal == SIGNAL_BUY) {
        sl = NormalizeDouble(price - signal.suggestedSL * point, digits);
        tp = NormalizeDouble(price + signal.suggestedTP * point, digits);
    } else {
        sl = NormalizeDouble(price + signal.suggestedSL * point, digits);
        tp = NormalizeDouble(price - signal.suggestedTP * point, digits);
    }

    // ========== SPACE FOR MOMENTUM CHECK (Slide 2: Late Entry erro) =========
    // Verificar se há distância suficiente até próximo S/R antes de entrar
    // Se próximo S/R está muito perto → não há espaço para o trade se desenvolver
    if(InpUseSR && ArraySize(srLevels) > 0) {
        double bidChk   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double pointChk = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
        double atrChk   = (atrValid && ArraySize(bufferATR)>0) ?
                           bufferATR[0] / pointChk : 60.0;
        double minSpaceNeeded = signal.suggestedSL * 1.5; // precisa de 1.5x SL para TP

        for(int i = 0; i < ArraySize(srLevels); i++) {
            if(srLevels[i].strength < 7) continue;
            double dist = MathAbs(bidChk - srLevels[i].price) / pointChk;
            if(dist >= minSpaceNeeded) continue; // S/R longe = OK

            // S/R forte muito perto na direção do TP
            bool srBlocksBuy  = (signal.signal==SIGNAL_BUY  &&
                                  srLevels[i].isResistance &&
                                  srLevels[i].price > bidChk &&
                                  dist < minSpaceNeeded);
            bool srBlocksSell = (signal.signal==SIGNAL_SELL &&
                                  !srLevels[i].isResistance &&
                                  srLevels[i].price < bidChk &&
                                  dist < minSpaceNeeded);
            if(srBlocksBuy || srBlocksSell) {
                Print(StringFormat(
                    "⛔ SPACE_FOR_MOMENTUM: S/R forte a %.1f pts (mín %.1f pts) | "
                    "Sem espaço para momentum | Entrada ignorada.",
                    dist, minSpaceNeeded));
                UpdateDashboardMessage(StringFormat(
                    "Bloqueado: sem espaço (S/R a %.0f pts, mín %.0f)",
                    dist, minSpaceNeeded));
                aguardandoExecucao = false;
                return;
            }
        }
    }

    // ========== AJUSTE DO STOP POR NÍVEIS DE SR FORTES ==========
    if(InpUseSR && ArraySize(srLevels) > 0) {
        double pointSR = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
        for(int i = 0; i < ArraySize(srLevels); i++) {
            if(srLevels[i].strength < 8) continue;  // força ≥ 8
            double dist = MathAbs(sl - srLevels[i].price) / pointSR;
            if(dist < 20) {  // dentro de 20 pontos
                if(signal.signal == SIGNAL_BUY && sl < srLevels[i].price) {
                    sl = srLevels[i].price - 20 * pointSR;
                    Print("Stop ajustado para evitar nível de suporte forte: ", sl);
                }
                if(signal.signal == SIGNAL_SELL && sl > srLevels[i].price) {
                    sl = srLevels[i].price + 20 * pointSR;
                    Print("Stop ajustado para evitar nível de resistência forte: ", sl);
                }
            }
        }
        // Normaliza novamente após ajuste
        sl = NormalizeDouble(sl, digits);
        tp = NormalizeDouble(tp, digits);
    }

    // Alinhar SL/TP ao tamanho de tick e respeitar stops/freeze level do símbolo.
    double tickSizeFinal = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    if(tickSizeFinal > 0.0) {
        if(signal.signal == SIGNAL_BUY) {
            sl = MathFloor(sl / tickSizeFinal) * tickSizeFinal;
            tp = MathCeil(tp / tickSizeFinal) * tickSizeFinal;
        } else {
            sl = MathCeil(sl / tickSizeFinal) * tickSizeFinal;
            tp = MathFloor(tp / tickSizeFinal) * tickSizeFinal;
        }
        sl = NormalizeDouble(sl, digits);
        tp = NormalizeDouble(tp, digits);
    }

    MqlTick validationTick;
    if(!SymbolInfoTick(_Symbol, validationTick)) {
        Print("ERRO: não foi possível obter tick para validar SL/TP");
        aguardandoExecucao = false;
        return;
    }
    long stopsLevelPts = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
    long freezeLevelPts = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
    double minStopDistance = MathMax((double)stopsLevelPts, (double)freezeLevelPts) * point;
    bool stopsValid = (signal.signal == SIGNAL_BUY) ?
        (sl < validationTick.bid - minStopDistance && tp > validationTick.ask + minStopDistance) :
        (sl > validationTick.ask + minStopDistance && tp < validationTick.bid - minStopDistance);
    if(!stopsValid) {
        Print(StringFormat("TRADE BLOQUEADO: SL/TP inválidos ou próximos do preço | SL=%.*f TP=%.*f mínimo=%.1f pts",
                           digits, sl, digits, tp, minStopDistance / point));
        aguardandoExecucao = false;
        return;
    }

    if(atrValid && ArraySize(bufferATR) > 0 && bufferATR[0] > 0) {
      double currentHigh  = iHigh(_Symbol,  PERIOD_CURRENT, 0);
      double currentLow   = iLow(_Symbol,   PERIOD_CURRENT, 0);
      double currentOpen  = iOpen(_Symbol,  PERIOD_CURRENT, 0);
      double currentClose = iClose(_Symbol, PERIOD_CURRENT, 0);
      double candleRange  = currentHigh - currentLow;
      double atr          = bufferATR[0];
 
      if(candleRange > atr * 2.0) {
         double bodyMid  = (currentOpen + currentClose) / 2.0;
         double bodyPos  = (candleRange > 0) ? (bodyMid - currentLow) / candleRange : 0.5;
         bool   spikeUp  = (signal.signal == SIGNAL_BUY  && bodyPos < 0.40);
         bool   spikeDown= (signal.signal == SIGNAL_SELL && bodyPos > 0.60);

         if(spikeUp || spikeDown) {
            Print("ENTRADA BLOQUEADA: Spike em formação | Range=",
                  DoubleToString(candleRange/atr,1), "xATR | BodyPos=",
                  DoubleToString(bodyPos*100,0), "%");
            aguardandoExecucao = false;
            return;
         }
      }

      // FIX 4: Spike guard na vela anterior — não entrar BUY logo após spike bearish
      // Caso: vela anterior cai 1.5×ATR com corpo>60% → momentum bearish forte
      // Entrar BUY nessa hora é "pegar faca caindo" (Slide 1: never without confirmation)
      {
         double prevH  = iHigh(_Symbol, PERIOD_CURRENT, 1);
         double prevL  = iLow(_Symbol,  PERIOD_CURRENT, 1);
         double prevC  = iClose(_Symbol, PERIOD_CURRENT, 1);
         double prevO  = iOpen(_Symbol,  PERIOD_CURRENT, 1);
         double prevR  = prevH - prevL;
         if(prevR > atr * 1.5) {
            bool prevBear = (prevC < prevO && prevR > 0 && (prevO-prevC)/prevR > 0.60);
            bool prevBull = (prevC > prevO && prevR > 0 && (prevC-prevO)/prevR > 0.60);
            // BUY após spike bear: só aceitar se RSI já virou para cima (+3 pts)
            if(signal.signal == SIGNAL_BUY && prevBear) {
               bool rsiUp = rsiValid && ArraySize(bufferRSI)>1 &&
                            bufferRSI[0] > bufferRSI[1] + 3.0;
               if(!rsiUp) {
                  Print("BLOQUEADO: BUY após spike bearish forte | PrevRange=",
                        DoubleToString(prevR/atr,1),"xATR");
                  aguardandoExecucao = false;
                  return;
               }
            }
            // SELL após spike bull: só aceitar se RSI já virou para baixo (-3 pts)
            if(signal.signal == SIGNAL_SELL && prevBull) {
               bool rsiDown = rsiValid && ArraySize(bufferRSI)>1 &&
                              bufferRSI[0] < bufferRSI[1] - 3.0;
               if(!rsiDown) {
                  Print("BLOQUEADO: SELL após spike bullish forte | PrevRange=",
                        DoubleToString(prevR/atr,1),"xATR");
                  aguardandoExecucao = false;
                  return;
               }
            }
         }
      }
   }

    // Recalcular a distância real depois de todos os ajustes do SL.
    // O risco nunca deve ser validado com um SL diferente do enviado ao broker.
    double finalSLPoints = MathAbs(price - sl) / point;
    if(finalSLPoints <= 0.0 || !MathIsValidNumber(finalSLPoints)) {
        Print("ERRO: distância final de SL inválida");
        aguardandoExecucao = false;
        return;
    }

    // Preservar o RR mínimo depois de qualquer ajuste do SL.
    double minTPPointsFinal = finalSLPoints * InpMinRiskReward;
    if(signal.signal == SIGNAL_BUY) {
        double minTPPrice = price + minTPPointsFinal * point;
        if(tp < minTPPrice) tp = minTPPrice;
    } else {
        double minTPPrice = price - minTPPointsFinal * point;
        if(tp > minTPPrice) tp = minTPPrice;
    }
    if(tickSizeFinal > 0.0) {
        if(signal.signal == SIGNAL_BUY) tp = MathCeil(tp / tickSizeFinal) * tickSizeFinal;
        else                           tp = MathFloor(tp / tickSizeFinal) * tickSizeFinal;
        tp = NormalizeDouble(tp, digits);
    }

    if(MathAbs(finalSLPoints - signal.suggestedSL) > 0.5) {
        signal.suggestedSL = finalSLPoints;
        if(InpUseDynamicLot && !InpUseKellyCriterion) {
            lot = CalculatePositionSizeVolatility(finalSLPoints);
        } else if(InpUseKellyCriterion && stats.totalTrades > 20) {
            double avgWin = 0.0, avgLoss = 0.0;
            int wins = 0, losses = 0;
            for(int i = 0; i < ArraySize(stats.tradeHistory); i++) {
                if(stats.tradeHistory[i] > 0) { avgWin += stats.tradeHistory[i]; wins++; }
                else if(stats.tradeHistory[i] < 0) { avgLoss += MathAbs(stats.tradeHistory[i]); losses++; }
            }
            if(wins > 0) avgWin /= wins;
            if(losses > 0) avgLoss /= losses;
            double wr = stats.totalTrades > 0 ? (double)stats.winTrades / stats.totalTrades : 0.5;
            lot = CalculatePositionSizeKelly(wr, avgWin, avgLoss);
        } else {
            lot = CalculateLotSize(finalSLPoints);
        }
        lot = MathMax(InpMinLotSize, MathMin(InpMaxLotSize, NormalizeLot(lot)));
    }

    if(InpUseValueBasedSL) {
        ENUM_ORDER_TYPE orderType = (signal.signal == SIGNAL_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
        double realRiskUSD = CalculateTradeRiskUSD(orderType, price, sl, lot);
    double maxRiskUSD = InpMaxLossPerTradeUSD;
    if(InpUseDynamicValueSL)
        maxRiskUSD = MathMin(maxRiskUSD,
                             accountInfo.Balance() * (InpMaxLossPercentPerTrade / 100.0));
    double minLotBroker = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

    if(realRiskUSD < 0.0 || !MathIsValidNumber(realRiskUSD)) {
        Print("ERRO: não foi possível calcular o risco monetário com OrderCalcProfit");
        aguardandoExecucao = false;
        return;
    }
    if(realRiskUSD > maxRiskUSD) {
        bool isBrokerMinimum = (minLotBroker > 0.0 && MathAbs(lot - minLotBroker) <=
                                MathMax(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP) * 0.5, 0.0000001));
        if(!isBrokerMinimum || realRiskUSD > maxRiskUSD * InpMinLotRiskMultiple) {
            Print(StringFormat("TRADE BLOQUEADO: risco real $%.2f > limite $%.2f | lote %.4f | SL %.1f pts",
                               realRiskUSD, maxRiskUSD, lot, finalSLPoints));
            UpdateDashboardMessage(StringFormat("Bloqueado: risco $%.2f > limite $%.2f", realRiskUSD, maxRiskUSD));
            aguardandoExecucao = false;
            return;
        }
        Print(StringFormat("AVISO: lote mínimo do broker excede o limite | risco $%.2f | limite $%.2f",
                           realRiskUSD, maxRiskUSD));
    }

    }

    double margin;
    if(!OrderCalcMargin(signal.signal == SIGNAL_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                        _Symbol, lot, price, margin)) {
        Print("Erro ao calcular margem");
        aguardandoExecucao = false;
        return;
    }
    if(margin > accountInfo.FreeMargin() * 0.9) {
        Print("Margem insuficiente");
        aguardandoExecucao = false;
        return;
    }

    // [R33] O comentário de ordem no MT5 é limitado a 31 caracteres; acima
    // disso o broker trunca (ou rejeita). O formato antigo
    // "|MODE_SCALPING_M1|Conf:95|ML:0.50" tem 32. Usamos um código curto de
    // modo e cortamos por segurança.
    string modeTag = "AUT";
    if(currentMode == MODE_SCALPING_M1) modeTag = "SCA";
    else if(currentMode == MODE_DAYTRADE) modeTag = "DAY";
    else if(currentMode == MODE_SWING)    modeTag = "SWG";

    string comment = StringFormat("UB|%s|C%d|M%.2f",
                                  modeTag,
                                  signal.confluence,
                                  signal.mlPrediction);
    if(StringLen(comment) > 31) comment = StringSubstr(comment, 0, 31);

    bool result = (signal.signal == SIGNAL_BUY) ?
                  trade.Buy(lot,  _Symbol, price, sl, tp, comment) :
                  trade.Sell(lot, _Symbol, price, sl, tp, comment);
    uint retcode = trade.ResultRetcode();
    bool executionAccepted = result &&
        (retcode == TRADE_RETCODE_DONE ||
         retcode == TRADE_RETCODE_DONE_PARTIAL ||
         retcode == TRADE_RETCODE_PLACED);

    if(executionAccepted) {
        ulong dealTicket = trade.ResultDeal();
        double filledPrice = trade.ResultPrice();
        if(filledPrice <= 0.0) filledPrice = price;
        ulong ticket = FindPositionTicketFromDeal(dealTicket);
        if(ticket == 0)
            ticket = FindOpenedPositionTicket(signal.signal, price);
        if(ticket == 0) {
            Print("AVISO: ordem aceita, mas ticket da posição ainda não localizado. ",
                  "Risco por valor será reconciliado no próximo ciclo.");
        }
        string tradeMsg = StringFormat("%s %s | Lote:%.2f | Preço:%.5f | SL:%.5f | TP:%.5f | Score:%d",
                                       signal.signal == SIGNAL_BUY ? "🟢 BUY" : "🔴 SELL",
                                       _Symbol, lot, price, sl, tp, signal.confluence);
        Print("Trade executado: ", signal.signal == SIGNAL_BUY ? "BUY" : "SELL",
              " | Lote: ",  lot,
              " | Preço: ", price,
              " | SL: ",    sl,
              " | TP: ",    tp,
              " | Score: ", signal.confluence,
              " | Ticket: ", ticket);
        SendNotification(tradeMsg); // FIX #8: notificação push no celular

        stats.lastTradeTime = TimeCurrent();
        if(ticket > 0)
            RegisterTradeForRiskManagement(ticket, filledPrice, sl, tp, lot);

        if(InpUseML) {
            // FIX 1D: Trim mlHistory para evitar crescimento ilimitado
            // Remove registros fechados mais antigos se ultrapassar MAX_ML_HISTORY
            if(ArraySize(mlHistory) >= MAX_ML_HISTORY) {
                // Encontrar primeiro registro fechado (closeTime != 0) para remover
                int removeIdx = -1;
                for(int k = 0; k < ArraySize(mlHistory); k++) {
                    if(mlHistory[k].closeTime != 0) { removeIdx = k; break; }
                }
                if(removeIdx >= 0) {
                    int sz = ArraySize(mlHistory);
                    for(int k = removeIdx; k < sz - 1; k++)
                        mlHistory[k] = mlHistory[k + 1];
                    ArrayResize(mlHistory, sz - 1);
                }
            }
            int size = ArraySize(mlHistory);
            ArrayResize(mlHistory, size + 1);
            mlHistory[size].signal    = signal.signal;
            mlHistory[size].openTime  = TimeCurrent();
            mlHistory[size].closeTime = 0;
            mlHistory[size].profit    = 0;
            mlHistory[size].result    = 0;
            mlHistory[size].isWin     = false;
            ExtractFeatures(mlHistory[size].features);
        }

        UpdateDashboardMessage("Trade aberto: " + IntegerToString(ticket));

        // [R36] A flag agora tem função real. Com SetAsyncMode(false) o
        // trade.Buy/Sell é síncrono, então na v3.2.2 aguardandoExecucao era
        // sempre limpo no fim desta função e o bloco de timeout do OnTick
        // jamais executava — machinery morta.
        // Existe porém um caso legítimo de pendência: TRADE_RETCODE_PLACED
        // (ordem aceita, posição ainda não materializada). Só nesse caso
        // mantemos a flag, e o timeout do OnTick a libera.
        if(retcode == TRADE_RETCODE_PLACED && ticket == 0) {
            aguardandoExecucao = true;
            aguardandoSince    = TimeCurrent();
            if(debugEhPermitido)
                Print("Ordem aceita (PLACED) sem posição confirmada. ",
                      "Aguardando materialização por até ", EXEC_TIMEOUT_SEC, "s.");
            return;
        }
    } else {
        Print("Erro ao executar trade: ", retcode, " | ",
              trade.ResultRetcodeDescription(),
              " | bool=", result ? "true" : "false");
    }

    aguardandoExecucao = false;
    aguardandoSince    = 0;
}

//+------------------------------------------------------------------+
//| CALCULAR TAMANHO DO LOTE                                         |
//+------------------------------------------------------------------+
// slPoints: Stop Loss em PONTOS (não pips) — nome corrigido para clareza
double CalculateLotSize(double slPoints) {
    double lot = InpUseDynamicLot ? stats.currentLot : assetConfig.lotDefault;

    double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
    double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    if(tickSize <= 0 || point <= 0) return NormalizeLot(lot);

    double riskAmount = accountInfo.Balance() * (InpRiskPercent / 100.0);

    // Valor monetário do SL: slPoints × pointValue
    // pointValue = (point / tickSize) × tickValue
    double pointValue = (point / tickSize) * tickValue;
    double slValue    = slPoints * pointValue;

    if(slValue > 0) {
        double lotByRisk = riskAmount / slValue;
        lot = MathMin(lot, lotByRisk);
    }

    lot = NormalizeLot(lot);
    if(lot <= 0) {
        Print("ERRO: Lote calculado inválido. Usando mínimo.");
        lot = MathMax(InpMinLotSize, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
    }
    return lot;
}

//+------------------------------------------------------------------+
//| GERENCIAR POSIÇÕES ABERTAS                                       |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| VWAP — Volume Weighted Average Price                            |
//| Calculado desde o início da sessão diária (meia-noite UTC)      |
//| Inclui bandas de desvio padrão (±1σ, ±2σ)                      |
//+------------------------------------------------------------------+
void CalculateVWAP() {
    if(!InpUseVWAP) { g_vwapValid = false; return; }

    // FIX: usar TimeGMT() para sessionStart — TimeCurrent() é horário do broker (UTC+2/+3)
    // O VWAP deve resetar à meia-noite UTC, não à meia-noite do servidor
    MqlDateTime dt;
    TimeToStruct(TimeGMT(), dt);
    dt.hour = 0; dt.min = 0; dt.sec = 0;
    datetime sessionStart = StructToTime(dt);

    // Calcular quantas barras desde o início da sessão
    int barsSinceOpen = (int)((TimeGMT() - sessionStart) /
                               PeriodSeconds(PERIOD_CURRENT));
    barsSinceOpen = MathMax(1, MathMin(barsSinceOpen, 288)); // máx 288 barras M5 = 24h

    // Copiar barras da sessão atual (incluindo a atual)
    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    int copied = CopyRates(_Symbol, PERIOD_CURRENT, 0, barsSinceOpen + 1, rates);
    if(copied < 2) {
        g_vwapValid = false;
        return;
    }

    // ── Calcular VWAP = Sum(TypicalPrice × Volume) / Sum(Volume) ──
    double sumPV = 0.0;   // Sum(Price × Volume)
    double sumV  = 0.0;   // Sum(Volume)
    double sumPV2= 0.0;   // Sum(Price² × Volume) para desvio padrão

    for(int i = 0; i < copied; i++) {
        double tp  = (rates[i].high + rates[i].low + rates[i].close) / 3.0; // Typical Price
        double vol = (double)rates[i].tick_volume;
        if(vol <= 0) vol = 1.0; // evitar divisão por zero em ativos sem volume real

        sumPV  += tp * vol;
        sumV   += vol;
        sumPV2 += tp * tp * vol;
    }

    if(sumV <= 0) {
        g_vwapValid = false;
        return;
    }

    // VWAP atual
    g_vwapValue = sumPV / sumV;

    // ── Desvio padrão do VWAP ──────────────────────────────────────
    // σ = sqrt(Sum(P²×V)/Sum(V) - VWAP²)
    double variance = (sumPV2 / sumV) - (g_vwapValue * g_vwapValue);
    double stdDev   = (variance > 0) ? MathSqrt(variance) : 0.0;

    // Bandas
    g_vwapStdDev1Up = g_vwapValue + InpVWAPBandMult1 * stdDev;
    g_vwapStdDev1Dn = g_vwapValue - InpVWAPBandMult1 * stdDev;
    g_vwapStdDev2Up = g_vwapValue + InpVWAPBandMult2 * stdDev;
    g_vwapStdDev2Dn = g_vwapValue - InpVWAPBandMult2 * stdDev;

    g_vwapValid   = true;
    g_vwapLastDay = sessionStart;

    if(InpVWAPPrintLog && debugEhPermitido) {
        static datetime lastVWAPlog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastVWAPlog) {
            lastVWAPlog = cc;
            double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            string pos = (bid > g_vwapValue) ? "ACIMA" : "ABAIXO";
            Print("VWAP=", DoubleToString(g_vwapValue, _Digits),
                  " | Price ", pos, " do VWAP",
                  " | +1σ=", DoubleToString(g_vwapStdDev1Up, _Digits),
                  " | -1σ=", DoubleToString(g_vwapStdDev1Dn, _Digits),
                  " | Barras=", barsSinceOpen);
        }
    }
}

//+------------------------------------------------------------------+
//| Score VWAP para o sistema de pontuação                          |
//|                                                                  |
//| Lógica de entrada:                                               |
//|  • Price abaixo VWAP → bearish institucional → SELL             |
//|  • Price acima VWAP → bullish institucional → BUY               |
//|  • Price tocando VWAP de baixo→cima → BUY (confirmação)         |
//|  • Price tocando VWAP de cima→baixo → SELL (confirmação)        |
//|  • Price além da 2ª banda → possível exaustão (score reduzido)  |
//+------------------------------------------------------------------+
void GetVWAPScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!InpUseVWAP || !g_vwapValid || g_vwapValue <= 0) return;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr   = (atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0) ?
                    bufferATR[0] : point * 10;

    // Distância normalizada do preço ao VWAP (em múltiplos de ATR)
    double distFromVWAP = (bid - g_vwapValue) / atr;

    // [R17] Zona neutra. Antes esta função nunca devolvia 0/0: o piso era
    // MathMax(proximity*0.80, 0.55) de um lado e 0.40/0.40 em cima do VWAP.
    // Com peso 12, o VWAP entrava em totalWeight e em activeIndicators em todo
    // ciclo, inclusive com o preço colado na própria linha — onde ele por
    // definição não tem viés. Dentro de 0.15xATR o VWAP não vota.
    if(MathAbs(distFromVWAP) < 0.15) return;

    // FIX VWAP-4: crossover deve ser confirmado por barras FECHADAS
    // bid (vivo) pode cruzar o VWAP mid-candle e voltar → falso sinal de 0.90
    // Usar close[1] vs close[2]: ambas barras fechadas e confirmadas
    double close1    = iClose(_Symbol, PERIOD_CURRENT, 1); // última fechada
    double close2    = iClose(_Symbol, PERIOD_CURRENT, 2); // penúltima fechada
    bool crossedUp   = (close2 < g_vwapValue && close1 >= g_vwapValue);
    bool crossedDown = (close2 > g_vwapValue && close1 <= g_vwapValue);

    // ── Calcular score base por posição ────────────────────────────
    if(bid > g_vwapValue) {
        // Preço acima do VWAP = bullish

        if(crossedUp) {
            // Cruzamento bullish fresco = sinal forte de entrada
            buyScore = 0.90;
        } else if(InpVWAPUseBands && bid > g_vwapStdDev2Up) {
            // Além da 2ª banda superior = sobrecomprado, exaustão provável
            // Score reduzido para BUY, leve viés de SELL
            buyScore  = 0.20;
            sellScore = 0.50;
        } else if(InpVWAPUseBands && bid > g_vwapStdDev1Up) {
            // Entre 1σ e 2σ = momentum forte mas cuidado com extensão
            buyScore  = 0.60;
            sellScore = 0.0;
        } else {
            // Entre VWAP e 1σ = zona bullish normal
            // Score proporcional à distância (mais perto do VWAP = mais confiável)
            double proximity = 1.0 - MathMin(distFromVWAP / 2.0, 0.7);
            buyScore  = MathMax(proximity * 0.80, 0.55);
            sellScore = 0.0;
        }

    } else if(bid < g_vwapValue) {
        // Preço abaixo do VWAP = bearish

        if(crossedDown) {
            // Cruzamento bearish fresco = sinal forte
            sellScore = 0.90;
        } else if(InpVWAPUseBands && bid < g_vwapStdDev2Dn) {
            // Além da 2ª banda inferior = sobrevendido
            sellScore = 0.20;
            buyScore  = 0.50;
        } else if(InpVWAPUseBands && bid < g_vwapStdDev1Dn) {
            // Entre -1σ e -2σ = momentum bearish forte
            sellScore = 0.60;
            buyScore  = 0.0;
        } else {
            // Entre VWAP e -1σ = zona bearish normal
            double proximity = 1.0 - MathMin(MathAbs(distFromVWAP) / 2.0, 0.7);
            sellScore = MathMax(proximity * 0.80, 0.55);
            buyScore  = 0.0;
        }

    } else {
        // [R17] Exatamente em cima do VWAP = equilíbrio. Antes devolvia
        // 0.40/0.40, que só somava peso dos dois lados e diluía a diferença
        // entre buyPct e sellPct. Agora não vota.
        buyScore  = 0.0;
        sellScore = 0.0;
    }

    // ── Boost por alinhamento com MACD ──────────────────────────────
    // FIX VWAP-5: usar barra fechada [1] — [0] é barra viva
    if(macdValid && ArraySize(bufferMACD)>1 && ArraySize(bufferMACDSignal)>1) {
        bool macdBull = (bufferMACD[1] > bufferMACDSignal[1]);
        bool macdBear = (bufferMACD[1] < bufferMACDSignal[1]);
        if(buyScore  > sellScore && macdBull) buyScore  = MathMin(buyScore  * 1.10, 1.0);
        if(sellScore > buyScore  && macdBear) sellScore = MathMin(sellScore * 1.10, 1.0);
    }

    // ── Boost por alinhamento com ADX/DI ───────────────────────────
    // FIX VWAP-5: usar barra fechada [1]
    if(adxValid && ArraySize(bufferADXPlus)>1 && ArraySize(bufferADXMinus)>1 &&
       ArraySize(bufferADX)>1 && bufferADX[1] >= (double)InpADXMinStrength) {
        bool diPlusDom  = (bufferADXPlus[1]  > bufferADXMinus[1]);
        bool diMinusDom = (bufferADXMinus[1] > bufferADXPlus[1]);
        if(buyScore  > sellScore && diPlusDom)  buyScore  = MathMin(buyScore  * 1.05, 1.0);
        if(sellScore > buyScore  && diMinusDom) sellScore = MathMin(sellScore * 1.05, 1.0);
    }

    // Log quando score é relevante
    if(InpVWAPPrintLog && debugEhPermitido && (buyScore > 0.6 || sellScore > 0.6)) {
        static datetime lastVWAPScoreLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastVWAPScoreLog) {
            lastVWAPScoreLog = cc;
            Print("VWAP_SCORE | BUY=", DoubleToString(buyScore,2),
                  " SELL=", DoubleToString(sellScore,2),
                  " | Bid=", DoubleToString(bid,_Digits),
                  " VWAP=", DoubleToString(g_vwapValue,_Digits),
                  " | CrossUp=", crossedUp?"S":"N",
                  " CrossDn=", crossedDown?"S":"N");
        }
    }
}


//+------------------------------------------------------------------+
//| VWAP MTF — Calcula VWAP no Timeframe Superior                  |
//| Usado como confluência de tendência HTF                         |
//+------------------------------------------------------------------+
void CalculateVWAPMTF() {
    if(!InpUseVWAPMTF) { g_vwapMTFValid = false; return; }

    ENUM_TIMEFRAMES htf = GetMTFPeriod();

    // FIX VWAP-1: usar TimeGMT() — TimeCurrent() é horário do broker (UTC+2/+3)
    MqlDateTime dt;
    TimeToStruct(TimeGMT(), dt);
    dt.hour = 0; dt.min = 0; dt.sec = 0;
    datetime sessionStart = StructToTime(dt);

    int periodSecs  = PeriodSeconds(htf);
    int barsNeeded  = MathMax(2, (int)((TimeGMT() - sessionStart) / periodSecs) + 1);
    barsNeeded      = MathMin(barsNeeded, 100);

    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    int copied = CopyRates(_Symbol, htf, 0, barsNeeded, rates);
    if(copied < 2) { g_vwapMTFValid = false; return; }

    double sumPV = 0.0;
    double sumV  = 0.0;

    for(int i = 0; i < copied; i++) {
        // Filtrar barras fora da sessão atual
        if(rates[i].time < sessionStart) break;
        double tp  = (rates[i].high + rates[i].low + rates[i].close) / 3.0;
        double vol = (double)rates[i].tick_volume;
        if(vol <= 0) vol = 1.0;
        sumPV += tp * vol;
        sumV  += vol;
    }

    if(sumV <= 0) { g_vwapMTFValid = false; return; }

    g_vwapMTFValue      = sumPV / sumV;
    g_vwapMTFValid      = true;
    double bid          = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    g_vwapPriceAboveMTF = (bid > g_vwapMTFValue);

    if(InpVWAPPrintLog && debugEhPermitido) {
        static datetime lastMTFLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastMTFLog) {
            lastMTFLog = cc;
            Print("VWAP_MTF [", EnumToString(htf), "]=",
                  DoubleToString(g_vwapMTFValue, _Digits),
                  " | Price ", g_vwapPriceAboveMTF ? "ACIMA" : "ABAIXO",
                  " | Barras=", copied);
        }
    }
}

//+------------------------------------------------------------------+
//| Score VWAP MTF — Confluência do TF Superior                     |
//| Lógica simples e robusta:                                        |
//|  • Price acima VWAP MTF = bias bullish HTF → BUY score          |
//|  • Price abaixo VWAP MTF = bias bearish HTF → SELL score        |
//|  • Cruzamento recente = score extra (tendência mudando)         |
//+------------------------------------------------------------------+
void GetVWAPMTFScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!InpUseVWAPMTF || !g_vwapMTFValid || g_vwapMTFValue <= 0) return;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double atr   = (atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0) ?
                    bufferATR[0] : SymbolInfoDouble(_Symbol, SYMBOL_POINT) * 10;

    // Distância ao VWAP MTF (em múltiplos de ATR)
    double dist = MathAbs(bid - g_vwapMTFValue) / atr;

    // [R17] Zona neutra: colado no VWAP do timeframe superior não há viés
    // institucional definido. Antes o piso era 0.45 e o indicador (peso 8)
    // votava em todos os ciclos.
    if(dist < 0.15) return;

    // Score base por posição
    if(bid > g_vwapMTFValue) {
        // Price acima do VWAP HTF = bullish bias
        // Score maior quando mais perto do VWAP (zona de pullback para VWAP = melhor entry)
        if(dist <= 0.5)      buyScore = 0.85; // perto do VWAP = pullback = ótima entrada
        else if(dist <= 1.5) buyScore = 0.75; // acima com espaço
        else if(dist <= 3.0) buyScore = 0.60; // bem acima — ainda bullish
        else                 buyScore = 0.45; // muito longe — cuidado com extensão
    } else {
        // Price abaixo do VWAP HTF = bearish bias
        if(dist <= 0.5)      sellScore = 0.85;
        else if(dist <= 1.5) sellScore = 0.75;
        else if(dist <= 3.0) sellScore = 0.60;
        else                 sellScore = 0.45;
    }

    // Boost: alinhamento com VWAP do TF atual
    if(g_vwapValid && g_vwapValue > 0) {
        bool bothAbove = (bid > g_vwapValue && bid > g_vwapMTFValue);
        bool bothBelow = (bid < g_vwapValue && bid < g_vwapMTFValue);
        if(bothAbove && buyScore  > sellScore) buyScore  = MathMin(buyScore  * 1.10, 1.0);
        if(bothBelow && sellScore > buyScore)  sellScore = MathMin(sellScore * 1.10, 1.0);
    }

    // FIX VWAP-6: usar barra fechada [1] para ADX no MTF score
    if(adxValid && ArraySize(bufferADXPlus)>1 && ArraySize(bufferADXMinus)>1 &&
       ArraySize(bufferADX)>1 && bufferADX[1] >= (double)InpADXMinStrength) {
        bool diUp   = (bufferADXPlus[1]  > bufferADXMinus[1]);
        bool diDown = (bufferADXMinus[1] > bufferADXPlus[1]);
        if(buyScore  > sellScore && diUp)   buyScore  = MathMin(buyScore  * 1.05, 1.0);
        if(sellScore > buyScore  && diDown) sellScore = MathMin(sellScore * 1.05, 1.0);
    }

    if(InpVWAPPrintLog && debugEhPermitido && (buyScore > 0.65 || sellScore > 0.65)) {
        static datetime lastMTFScoreLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastMTFScoreLog) {
            lastMTFScoreLog = cc;
            Print("VWAP_MTF_SCORE | BUY=", DoubleToString(buyScore,2),
                  " SELL=", DoubleToString(sellScore,2),
                  " | VWAP_MTF=", DoubleToString(g_vwapMTFValue,_Digits),
                  " | Dist=", DoubleToString(dist,2), "xATR");
        }
    }
}

//+------------------------------------------------------------------+
//| SUPERTREND — Implementação nativa MQL5                          |
//| Fórmula clássica: (High+Low)/2 ± multiplier × ATR(period)       |
//| Retorna: true=bullish (price acima da linha), false=bearish      |
//+------------------------------------------------------------------+
bool CalculateSuperTrend(int period, double multiplier, ENUM_TIMEFRAMES tf,
                          double &stValue, bool &stBullish) {
    stValue   = 0.0;
    stBullish = true;

    int barsNeeded = period + 10;
    if(Bars(_Symbol, tf) < barsNeeded) return false;

    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    if(CopyRates(_Symbol, tf, 0, barsNeeded + 1, rates) < barsNeeded) return false;

    // Calcular ATR manualmente para garantir consistência
    double atrValues[];
    ArrayResize(atrValues, barsNeeded);

    // TR (True Range) para cada vela
    for(int i = 0; i < barsNeeded; i++) {
        double tr;
        if(i == barsNeeded - 1) {
            tr = rates[i].high - rates[i].low;
        } else {
            tr = MathMax(rates[i].high - rates[i].low,
                 MathMax(MathAbs(rates[i].high - rates[i+1].close),
                         MathAbs(rates[i].low  - rates[i+1].close)));
        }
        atrValues[i] = tr;
    }

    // Suavizar com RMA (Running Moving Average = Wilder's)
    // Inicializar com média simples dos primeiros `period` candles
    double rma = 0.0;
    for(int i = barsNeeded - 1; i >= barsNeeded - period; i--)
        rma += atrValues[i];
    rma /= period;

    // Avançar RMA até o candle mais recente
    for(int i = barsNeeded - period - 1; i >= 0; i--)
        rma = (rma * (period - 1) + atrValues[i]) / period;

    // Calcular Bands para as últimas 2 velas (precisamos do previous para lógica de flip)
    // idx 0 = mais recente, idx 1 = anterior
    double rma1 = (rma * (period - 1) + atrValues[1]) / period;

    double hl2_0 = (rates[0].high + rates[0].low) / 2.0;
    double hl2_1 = (rates[1].high + rates[1].low) / 2.0;

    double basicUpper0 = hl2_0 + multiplier * rma;
    double basicLower0 = hl2_0 - multiplier * rma;
    double basicUpper1 = hl2_1 + multiplier * rma1;
    double basicLower1 = hl2_1 - multiplier * rma1;

    // Recalcular para ter histórico suficiente (simplificado: usar lookup de 3 candles)
    // Para precisão máxima, calcular banda inicial com período + 1
    double finalUpper1, finalLower1;
    // Regra de ajuste das bandas finais (evitar que expandam desnecessariamente)
    finalUpper1 = basicUpper1; // simplificação inicial
    finalLower1 = basicLower1;

    double finalUpper0 = (basicUpper0 < finalUpper1 || rates[1].close > finalUpper1) ?
                          basicUpper0 : finalUpper1;
    double finalLower0 = (basicLower0 > finalLower1 || rates[1].close < finalLower1) ?
                          basicLower0 : finalLower1;

    // Determinar direção do SuperTrend
    // Lógica correta:
    //   BULLISH = preço está ACIMA da linha lower (linha que fica abaixo do preço)
    //   BEARISH = preço está ABAIXO da linha upper (linha que fica acima do preço)
    //   Flip para bullish: close fecha ACIMA do upperBand anterior
    //   Flip para bearish: close fecha ABAIXO do lowerBand anterior
    double closePrev = rates[1].close;
    double closeNow  = rates[0].close;

    // FIX BUG CRÍTICO: prevBullish deve ser estimado comparando close com a LOWER band
    // A lower band é a linha visível quando o mercado está em uptrend (abaixo do preço)
    // close > lowerBand → bullish; close < lowerBand → bearish
    // O código anterior usava finalUpper1 (quase sempre > price → sempre bearish) — ERRADO
    bool prevBullish = (closePrev > finalLower1);

    // Direção atual usando a regra de persistência + flip
    bool nowBullish;
    if(prevBullish) {
        // Era bullish: mantém enquanto close >= lowerBand; vira bearish se romper para baixo
        nowBullish = (closeNow >= finalLower0);
    } else {
        // Era bearish: mantém enquanto close <= upperBand; vira bullish se romper para cima
        nowBullish = (closeNow > finalUpper0);
    }

    stBullish = nowBullish;
    stValue   = nowBullish ? finalLower0 : finalUpper0;

    return true;
}

//+------------------------------------------------------------------+
//| Atualiza os globals do SuperTrend a cada nova vela              |
//+------------------------------------------------------------------+
void UpdateSuperTrend() {
    if(!InpUseSuperTrend) { g_stValid = false; return; }

    datetime currentCandle = iTime(_Symbol, InpSTtimeframe, 0);
    if(currentCandle == g_stLastCandle && g_stValid) return; // já calculado neste candle
    g_stLastCandle = currentCandle;

    g_stValid = CalculateSuperTrend(
        InpSTperiod, InpSTmultiplier, InpSTtimeframe,
        g_stValue, g_stBullish);

    if(debugEhPermitido && g_stValid) {
        static datetime lastSTlog = 0;
        if(currentCandle != lastSTlog) {
            lastSTlog = currentCandle;
            Print("SUPERTREND: ", g_stBullish ? "BULLISH ▲" : "BEARISH ▼",
                  " | Linha=", DoubleToString(g_stValue, _Digits),
                  " | Price=", DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_BID),_Digits));
        }
    }
}

//+------------------------------------------------------------------+
//| Score do SuperTrend para o sistema de ponderação                |
//+------------------------------------------------------------------+
void GetSuperTrendScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!InpUseSuperTrend || !g_stValid) return;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    // FIX: usar bufferATR[1] (barra fechada)
    double atr   = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                   bufferATR[1] : SymbolInfoDouble(_Symbol,SYMBOL_POINT)*10;

    double distToST = MathAbs(bid - g_stValue) / atr;
    double baseScore;
    if(distToST <= 1.0)      baseScore = 1.0;
    else if(distToST <= 2.0) baseScore = 0.85;
    else if(distToST <= 3.5) baseScore = 0.70;
    else                     baseScore = 0.55;

    // FIX: penalidade quando ST contradiz MA + ADX fortemente
    // Se ST diz BUY mas MA e DI dizem SELL com força → ST provavelmente atrasado
    // Reduzir score para evitar poluição quando há contradição clara
    if(g_stBullish && ma50Valid && adxValid &&
       ArraySize(bufferMA50)>1 && ArraySize(bufferMA200)>1 &&
       ArraySize(bufferADXMinus)>1 && ArraySize(bufferADXPlus)>1) {
        bool maBearish  = (bufferMA50[1] < bufferMA200[1]);
        double diDiffST = bufferADXMinus[1] - bufferADXPlus[1];
        bool diBearish  = (diDiffST > 8.0);
        if(maBearish && diBearish) baseScore *= 0.30; // ST atrasado — penalizar
    }
    if(!g_stBullish && ma50Valid && adxValid &&
       ArraySize(bufferMA50)>1 && ArraySize(bufferMA200)>1 &&
       ArraySize(bufferADXPlus)>1 && ArraySize(bufferADXMinus)>1) {
        bool maBullish  = (bufferMA50[1] > bufferMA200[1]);
        double diDiffST = bufferADXPlus[1] - bufferADXMinus[1];
        bool diBullish  = (diDiffST > 8.0);
        if(maBullish && diBullish) baseScore *= 0.30;
    }

    if(g_stBullish) { buyScore  = baseScore; sellScore = 0.0; }
    else            { sellScore = baseScore; buyScore  = 0.0; }
}


//+------------------------------------------------------------------+
//| PARTIAL TP — Booking parcial 50-60% (conceito slide 7)          |
//| Fecha metade da posição quando atinge % do TP original          |
//+------------------------------------------------------------------+
void CheckPartialTP() {
    if(!InpUsePartialTP) return;

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        if(!positionInfo.SelectByIndex(i)) continue;
        if(positionInfo.Symbol() != _Symbol ||
           positionInfo.Magic()  != InpMagicNumber) continue;

        ulong  ticket    = positionInfo.Ticket();
        long   posType   = positionInfo.PositionType();
        double tp        = positionInfo.TakeProfit();
        double sl        = positionInfo.StopLoss();
        double openPrice = positionInfo.PriceOpen();
        double volume    = positionInfo.Volume();
        // [R23] O preço de referência depende do lado: uma posição de COMPRA
        // fecha no BID, uma de VENDA fecha no ASK. O código usava bid para os
        // dois, o que antecipava o parcial das vendas em exatamente 1 spread.
        double bid       = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double ask       = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        double closePx   = (posType == POSITION_TYPE_BUY) ? bid : ask;

        // Verificar se partial já foi feito para este ticket
        bool alreadyDone = false;
        for(int k = 0; k < ArraySize(g_partialTPdone); k++) {
            if(g_partialTPdone[k] == ticket) { alreadyDone = true; break; }
        }
        if(alreadyDone) continue;

        // Calcular distância total SL→TP
        double totalDist = 0.0;
        if(tp == 0 || sl == 0) continue;
        totalDist = MathAbs(tp - openPrice) / point;
        if(totalDist <= 0) continue;

        // Ponto do partial TP (% do TP original)
        double partialLevel = 0.0;
        if(posType == POSITION_TYPE_BUY)
            partialLevel = openPrice + totalDist * (InpPartialTPPercent / 100.0) * point;
        else
            partialLevel = openPrice - totalDist * (InpPartialTPPercent / 100.0) * point;

        // Verificar se preço atingiu o nível de partial
        bool hitPartial = false;
        if(posType == POSITION_TYPE_BUY  && closePx >= partialLevel) hitPartial = true;
        if(posType == POSITION_TYPE_SELL && closePx <= partialLevel) hitPartial = true;

        if(!hitPartial) continue;

        // FIX 2: Verificar se a posição realmente está em lucro positivo (em USD)
        // Evita mover SL para BE quando spread/swap ainda resulta em prejuízo
        double currentProfit = positionInfo.Profit() + positionInfo.Swap();
        if(currentProfit <= 0) {
            if(debugEhPermitido)
                Print("PARTIAL TP: Nível atingido mas profit=",
                      DoubleToString(currentProfit,2), " USD. Aguardando lucro real.");
            continue;
        }

        // Volume mínimo para fechar parcial
        double minLot    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
        double closeVol  = NormalizeLot(volume * InpPartialCloseRatio);
        if(closeVol < minLot) continue;

        // Fechar parte da posição
        if(trade.PositionClosePartial(ticket, closeVol)) {
            // Registrar que o partial foi feito
            int sz = ArraySize(g_partialTPdone);
            ArrayResize(g_partialTPdone, sz + 1);
            g_partialTPdone[sz] = ticket;

            Print("PARTIAL TP: Ticket=", ticket,
                  " | Volume fechado=", DoubleToString(closeVol, 2),
                  " | Nível=", DoubleToString(partialLevel, _Digits),
                  " | % do TP=", InpPartialTPPercent);

            // FIX C3: Atualizar TradeRiskData com novo volume para evitar
            // cálculo de risco incorreto no CheckValueBasedStopLoss
            int riskIdx = FindTradeRiskDataIndex(ticket);
            if(riskIdx >= 0) {
                double remainingVol = volume - closeVol;
                if(remainingVol > 0) {
                    // Recalcular maxLossUSD proporcional ao volume restante
                    double ratio = remainingVol / volume;
                    tradeRiskData[riskIdx].maxLossUSD *= ratio;
                }
            }

            // FIX 3: Mover SL para breakeven com buffer baseado no spread real
            // Buffer mínimo: max(spread×1.5, ATR×3%) para cobrir custo real da entrada
            if(InpMoveSLToBreakeven && positionInfo.SelectByTicket(ticket)) {
                double currentTP2    = positionInfo.TakeProfit();
                double spread        = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) *
                                       SymbolInfoDouble(_Symbol, SYMBOL_POINT);
                double atrBuf        = (atrValid && ArraySize(bufferATR)>0) ?
                                        bufferATR[0] * 0.15 : 0; // 15% ATR (era 5% — muito pequeno)
                double beBuffer      = MathMax(spread * 2.0, atrBuf); // spread 2x (era 1.5x)
                // BUY:  beSL fica ACIMA do openPrice (lucro garantido mesmo com spread)
                // SELL: beSL fica ABAIXO do openPrice (lucro garantido mesmo com spread)
                double beSL = (posType == POSITION_TYPE_BUY)
                    ? openPrice + beBuffer
                    : openPrice - beBuffer;
                beSL = NormalizeDouble(beSL, _Digits);

                bool moveOK = false;
                // Só mover se o novo SL for MELHOR que o atual (mais perto do lucro)
                if(posType == POSITION_TYPE_BUY && beSL > sl)
                    moveOK = trade.PositionModify(ticket, beSL, currentTP2);
                if(posType == POSITION_TYPE_SELL && (sl == 0 || beSL < sl))
                    moveOK = trade.PositionModify(ticket, beSL, currentTP2);
                if(moveOK) {
                    // [R24] Antes: beBuffer/_Digits — dividia por um CONTADOR
                    // de casas decimais em vez de pelo tamanho do ponto,
                    // imprimindo um número sem significado.
                    double ptLog = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
                    Print("✅ BREAKEVEN SL: ", DoubleToString(beSL, _Digits),
                          " | Buffer=",
                          DoubleToString(ptLog > 0 ? beBuffer / ptLog : 0.0, 1), " pts",
                          " | Ticket=", ticket);
                }
            }
        }
    }

    // Limpar tickets de posições fechadas
    for(int i = ArraySize(g_partialTPdone) - 1; i >= 0; i--) {
        if(!PositionSelectByTicket(g_partialTPdone[i])) {
            int sz = ArraySize(g_partialTPdone);
            for(int k = i; k < sz - 1; k++)
                g_partialTPdone[k] = g_partialTPdone[k+1];
            ArrayResize(g_partialTPdone, sz - 1);
        }
    }
}

//+------------------------------------------------------------------+
//| Detecta Wick Rejection em zona de FVG (slide 5: 3ª confirmação) |
//| Vela com sombra longa adentrando o FVG mas fechando fora         |
//+------------------------------------------------------------------+
bool DetectWickRejectionAtFVG(bool isBullishFVG) {
    if(ArraySize(fvgZones) == 0) return false;

    double atr   = (atrValid && ArraySize(bufferATR)>0) ? bufferATR[0] : 1.0;
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    // Verificar vela anterior (fechada)
    double o1 = iOpen(_Symbol,  PERIOD_CURRENT, 1);
    double h1 = iHigh(_Symbol,  PERIOD_CURRENT, 1);
    double l1 = iLow(_Symbol,   PERIOD_CURRENT, 1);
    double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);

    for(int i = 0; i < ArraySize(fvgZones); i++) {
        if(fvgZones[i].isBullish != isBullishFVG) continue;
        if(fvgZones[i].state == FVG_STATE_EXPIRED) continue;

        double fvgMid = (fvgZones[i].upper + fvgZones[i].lower) / 2.0;

        if(isBullishFVG) {
            // Wick bearish penetrou o FVG mas vela fechou acima do lower
            bool wickIn  = (l1 <= fvgZones[i].upper && l1 >= fvgZones[i].lower - atr*0.3);
            bool closedAbove = (c1 > fvgZones[i].lower);
            bool isBullCandle = (c1 > o1);
            double lowerWick = MathMin(o1, c1) - l1;
            bool longWick    = (lowerWick >= atr * 0.4);
            if(wickIn && closedAbove && isBullCandle && longWick) return true;
        } else {
            // Wick bullish penetrou o FVG mas vela fechou abaixo do upper
            bool wickIn      = (h1 >= fvgZones[i].lower && h1 <= fvgZones[i].upper + atr*0.3);
            bool closedBelow = (c1 < fvgZones[i].upper);
            bool isBearCandle = (c1 < o1);
            double upperWick  = h1 - MathMax(o1, c1);
            bool longWick     = (upperWick >= atr * 0.4);
            if(wickIn && closedBelow && isBearCandle && longWick) return true;
        }
    }
    return false;
}

//+------------------------------------------------------------------+
//| Calcula nível Fibonacci 50-61.8% do último displacement         |
//| Retorna o nível de entrada ideal (CE + Fib zone)                |
//+------------------------------------------------------------------+
double GetDisplacementFibLevel(bool isBullish, double &fibHigh, double &fibLow) {
    fibHigh = 0.0; fibLow = 0.0;

    // Usar displacement mais recente dos últimos 20 candles
    int lookback = MathMin(20, Bars(_Symbol, PERIOD_CURRENT) - 1);
    double dispHigh = iHigh(_Symbol, PERIOD_CURRENT, 1);
    double dispLow  = iLow(_Symbol,  PERIOD_CURRENT, 1);

    for(int i = 1; i <= lookback; i++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, i);
        double l = iLow(_Symbol,  PERIOD_CURRENT, i);
        if(h > dispHigh) dispHigh = h;
        if(l < dispLow)  dispLow  = l;
    }

    double range = dispHigh - dispLow;
    if(range <= 0) return 0.0;

    // Para SELL: pullback de 50-61.8% da queda (mede de baixo para cima)
    // Para BUY: pullback de 50-61.8% da subida (mede de cima para baixo)
    if(!isBullish) {  // SELL: displacement bearish
        fibHigh = dispLow + range * 0.618;  // 61.8% de retracement da queda
        fibLow  = dispLow + range * 0.500;  // 50% de retracement
    } else {          // BUY: displacement bullish
        fibHigh = dispHigh - range * 0.500;
        fibLow  = dispHigh - range * 0.618;
    }

    return (fibHigh + fibLow) / 2.0;  // retorna o meio da zona
}

//+------------------------------------------------------------------+
//| FVG Pullback Score (conceito central dos 8 slides)              |
//| Pontua quando: Displacement → Pullback → FVG zone → Wick reject|
//+------------------------------------------------------------------+
void GetFVGPullbackScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!InpUseFVG || ArraySize(fvgZones) == 0) return;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    // FIX FVG-4: usar bufferATR[1] (barra fechada)
    double atr   = (atrValid && ArraySize(bufferATR)>1) ? bufferATR[1] : point*10;

    // ── 1. Verificar se houve displacement recente ──────────────────
    double dispSz = 0.0;
    int dispDir   = DetectDisplacement(dispSz);

    // ── 2. Iterar FVGs — incluindo IFVGs ───────────────────────────
    for(int i = 0; i < ArraySize(fvgZones); i++) {
        if(fvgZones[i].state == FVG_STATE_EXPIRED) continue;
        // FIX FVG-4: incluir FVG_STATE_INVERTED (IFVGs)
        bool isUsable = (fvgZones[i].state == FVG_STATE_NORMAL   ||
                         fvgZones[i].state == FVG_STATE_MITIGATED ||
                         fvgZones[i].state == FVG_STATE_INVERTED);
        if(!isUsable) continue;

        // IFVG tem score base ligeiramente menor
        double ifvgMult = (fvgZones[i].state == FVG_STATE_INVERTED) ? 0.85 : 1.0;

        bool inFVG   = (bid >= fvgZones[i].lower && bid <= fvgZones[i].upper);
        double distToFVG = MathMin(MathAbs(bid - fvgZones[i].lower),
                                   MathAbs(bid - fvgZones[i].upper));
        bool nearFVG = (distToFVG <= atr * 0.4);

        if(!inFVG && !nearFVG) continue;

        // CE Level (50% do FVG) — 1ª confirmação (slide 6)
        double ceLevel = (fvgZones[i].upper + fvgZones[i].lower) / 2.0;
        bool atCE = (MathAbs(bid - ceLevel) <= atr * 0.3);

        // ── SELL setup ──────────────────────────────────────────────
        if(!fvgZones[i].isBullish) {
            double baseScore = (inFVG ? 0.65 : 0.45) * ifvgMult;
            if(atCE) baseScore += 0.15 * ifvgMult;
            if(dispDir == -1 && dispSz >= 1.0) baseScore += 0.15;
            if(DetectWickRejectionAtFVG(false)) baseScore += 0.20;
            sellScore = MathMax(sellScore, MathMin(baseScore, 1.0));

            if(debugEhPermitido && baseScore >= 0.80) {
                static datetime lastFVGPBlog = 0;
                datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
                if(cc != lastFVGPBlog) {
                    lastFVGPBlog = cc;
                    Print("FVG_PULLBACK SELL | Score=", DoubleToString(baseScore,2),
                          " | CE=", atCE?"S":"N",
                          " | Disp=", dispDir==-1?"S":"N",
                          " | WickRej=", DetectWickRejectionAtFVG(false)?"S":"N",
                          " | FVG:[", DoubleToString(fvgZones[i].lower,_Digits),
                          "-", DoubleToString(fvgZones[i].upper,_Digits), "]");
                }
            }
        }
        // ── BUY setup ───────────────────────────────────────────────
        else {
            double baseScore = (inFVG ? 0.65 : 0.45) * ifvgMult;
            if(atCE) baseScore += 0.15 * ifvgMult;
            if(dispDir == 1 && dispSz >= 1.0) baseScore += 0.15;
            if(DetectWickRejectionAtFVG(true)) baseScore += 0.20;
            buyScore = MathMax(buyScore, MathMin(baseScore, 1.0));

            if(debugEhPermitido && baseScore >= 0.80) {
                static datetime lastFVGPBlog2 = 0;
                datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
                if(cc != lastFVGPBlog2) {
                    lastFVGPBlog2 = cc;
                    Print("FVG_PULLBACK BUY | Score=", DoubleToString(baseScore,2));
                }
            }
        }
    }
}


//+------------------------------------------------------------------+
//| ONDAS DE ELLIOTT — Implementação Completa                        |
//+------------------------------------------------------------------+

// Helper: verifica se um ratio Fibonacci está dentro da tolerância
bool ValidateElliottFibRatio(double ratio, double target, double tolerance) {
    if(target <= 0 || ratio <= 0) return false;
    return (MathAbs(ratio - target) / target) <= tolerance;
}

// Retorna nome legível da onda atual
string ElliottWaveName(ENUM_ELLIOTT_WAVE wave) {
    switch(wave) {
        case EW_NONE:       return "NONE";
        case EW_WAVE_1:     return "WAVE_1";
        case EW_WAVE_2:     return "WAVE_2(Entry)";
        case EW_WAVE_3:     return "WAVE_3";
        case EW_WAVE_4:     return "WAVE_4(Entry)";
        case EW_WAVE_5:     return "WAVE_5";
        case EW_WAVE_5_END: return "WAVE_5_END(Reversal)";
        case EW_WAVE_A:     return "WAVE_A";
        case EW_WAVE_B:     return "WAVE_B";
        case EW_WAVE_C:     return "WAVE_C(Entry)";
        case EW_WAVE_C_END: return "WAVE_C_END";
        default:            return "UNKNOWN";
    }
}

// Calcula qualidade geral dos ratios Fibonacci (0=ruim, 1=perfeito)
double ElliottFibQuality(double w1Len, double w2Retrace, double w3Len, double w4Retrace) {
    double tol = InpElliottFibTol;
    int validCount = 0;
    int totalChecks = 0;

    // Onda 2 deve retrair 38.2%, 50%, 61.8%, 76.4% ou 85.4% da Onda 1
    // FIX: adicionados 76.4% e 85.4% — ratios muito comuns em XAUUSD conforme literatura
    // Fontes: ElliottWave-Forecast, ElliottWaveDynamics, LuxAlgo
    if(w1Len > 0 && w2Retrace > 0) {
        double r2 = w2Retrace / w1Len;
        totalChecks++;
        if(ValidateElliottFibRatio(r2, 0.382, tol) ||
           ValidateElliottFibRatio(r2, 0.500, tol) ||
           ValidateElliottFibRatio(r2, 0.618, tol) ||
           ValidateElliottFibRatio(r2, 0.764, tol) ||  // FIX: adicionado
           ValidateElliottFibRatio(r2, 0.854, tol))    // FIX: adicionado
            validCount++;
    }

    // Onda 3 deve ser 161.8%, 200% ou 261.8% da Onda 1
    // Guideline: mínimo real é 100% (Wave3 nunca menor que Wave1 por definição)
    if(w1Len > 0 && w3Len > 0) {
        double r3 = w3Len / w1Len;
        totalChecks++;
        if(ValidateElliottFibRatio(r3, 1.618, tol) ||
           ValidateElliottFibRatio(r3, 2.000, tol) ||
           ValidateElliottFibRatio(r3, 2.618, tol))
            validCount++;  // Fibonacci perfeito
        else if(r3 >= 1.0) // Mínimo aceitável: Wave3 >= Wave1 (100%)
            validCount++;  // Válido mas não ideal
        // r3 < 1.0 = Wave3 menor que Wave1 = regra 2 violada (não conta)
    }

    // Onda 4 deve retrair 23.6% ou 38.2% da Onda 3 (máximo ~50%)
    if(w3Len > 0 && w4Retrace > 0) {
        double r4 = w4Retrace / w3Len;
        totalChecks++;
        if(ValidateElliottFibRatio(r4, 0.236, tol) ||
           ValidateElliottFibRatio(r4, 0.382, tol))
            validCount++;  // Fibonacci ideal
        else if(r4 > 0 && r4 <= 0.50) // Máximo 50% (além = improvável)
            validCount++;  // Aceitável
    }

    if(totalChecks == 0) return 0.0;
    return (double)validCount / (double)totalChecks;
}

//+------------------------------------------------------------------+
//| Detecta e classifica Ondas de Elliott usando swingPoints[]      |
//+------------------------------------------------------------------+
void DetectElliottWaves() {
    if(!InpUseElliottWaves) return;
    if(ArraySize(swingPoints) < 4) {
        g_elliott.currentWave = EW_NONE;
        g_elliott.isValid     = false;
        return;
    }

    // Reset
    g_elliott.isValid     = false;
    g_elliott.buyScore    = 0.0;
    g_elliott.sellScore   = 0.0;
    g_elliott.barsInWave  = 0;

    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr   = (atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0) ?
                    bufferATR[0] : point * 10;
    double tol   = InpElliottFibTol;

    // Coletar swings alternados (máx 9 = suficiente para 5-wave + ABC)
    SwingPoint sp[];
    ArrayResize(sp, 0);
    for(int i = 0; i < ArraySize(swingPoints) && ArraySize(sp) < 9; i++) {
        if(ArraySize(sp) == 0 || swingPoints[i].isHigh != sp[ArraySize(sp)-1].isHigh) {
            int sz = ArraySize(sp);
            ArrayResize(sp, sz + 1);
            sp[sz] = swingPoints[i];
        }
    }

    int nSP = ArraySize(sp);
    if(nSP < 4) return;

    // Filtro de tamanho mínimo: ignorar swings menores que 0.3×ATR
    double minSwingSize = atr * 0.3;

    // ══════════════════════════════════════════════════════════════
    // TENTATIVA 1: Padrão de impulso BULLISH (5 ondas de alta)
    // Sequência: fundo(0) → topo(1) → fundo(2) → topo(3) → fundo(4) → topo(5)
    // sp[0]=mais recente → sp[n]=mais antigo
    // ══════════════════════════════════════════════════════════════
    bool tried5WaveBull = false;
    bool tried5WaveBear = false;

    // Identificar o ponto de partida mais promissor para um impulso bullish
    // Precisamos de sequência: L H L H L H (6 pontos = 5 ondas)
    for(int start = 0; start <= nSP - 6 && !tried5WaveBull; start++) {
        // sp[start+5]=onda0 (mais antigo), sp[start]=onda5 (mais recente)
        // Para impulso bullish: deve começar em low
        if(sp[start+5].isHigh) continue; // onda 0 deve ser low

        // Verificar alternância: L H L H L H
        bool altOK = !sp[start+5].isHigh &&  // 0 = low
                      sp[start+4].isHigh  &&  // 1 = high
                     !sp[start+3].isHigh  &&  // 2 = low
                      sp[start+2].isHigh  &&  // 3 = high
                     !sp[start+1].isHigh  &&  // 4 = low
                      sp[start+0].isHigh;      // 5 = high
        if(!altOK) continue;

        double p0 = sp[start+5].price;  // Início onda 1
        double p1 = sp[start+4].price;  // Fim onda 1 / Início onda 2
        double p2 = sp[start+3].price;  // Fim onda 2 / Início onda 3
        double p3 = sp[start+2].price;  // Fim onda 3 / Início onda 4
        double p4 = sp[start+1].price;  // Fim onda 4 / Início onda 5
        double p5 = sp[start+0].price;  // Fim onda 5

        // Tamanhos mínimos
        if(MathAbs(p1-p0) < minSwingSize) continue;
        if(MathAbs(p2-p1) < minSwingSize) continue;
        if(MathAbs(p3-p2) < minSwingSize) continue;

        // ── REGRAS ABSOLUTAS ───────────────────────────────────────
        // Regra 1: Onda 2 NUNCA retrai mais de 100% da Onda 1
        bool rule1 = (p2 > p0);
        // Regra 2: Onda 3 NUNCA pode ser a MAIS CURTA das ondas ímpares (1, 3, 5)
        // Corrigido: !(len3 < len1 && len3 < len5)
        // Era: len3 >= MathMin(len1,len5) — ERRADO (permitia Wave3 menor que Wave1)
        double len1 = p1 - p0;
        double len3 = p3 - p2;
        double len5 = p5 - p4;
        bool rule2 = !(len3 < len1 && len3 < len5); // Wave3 NÃO pode ser menor que AMBAS
        // Regra 3: Onda 4 NUNCA sobrepõe território de preço da Onda 1
        bool rule3 = (p4 > p1);

        if(!rule1 || !rule2 || !rule3) continue;

        // ── FIBONACCI QUALITY ──────────────────────────────────────
        double w2Retrace = p1 - p2;  // quanto a onda 2 retornou da onda 1
        double w4Retrace = p3 - p4;  // quanto a onda 4 retornou da onda 3

        double fibQ = ElliottFibQuality(len1, w2Retrace, len3, w4Retrace);
        if(fibQ < 0.33) continue; // pelo menos 1 de 3 ratios OK

        tried5WaveBull = true;
        g_elliott.isBullish  = true;
        g_elliott.wave1Start = p0;
        g_elliott.wave1End   = p1;
        g_elliott.wave2End   = p2;
        g_elliott.wave3End   = p3;
        g_elliott.wave4End   = p4;
        g_elliott.fibQuality = fibQ;
        g_elliott.isValid    = true;
        g_elliott.lastUpdate = TimeCurrent();

        // FIX: Projeção alvo Onda 5 usando fórmulas padrão Elliott/Fibonacci
        // Fonte: ElliottWavePlus, ElliottWave-Forecast
        // Wave5 = Wave1 (mais comum quando Wave3 é estendida)
        // Wave5 = 61.8% de Wave1 (quando Wave1 e Wave3 são longas)
        // Wave5 = 161.8% de Wave1 (quando nem Wave1 nem Wave3 são estendidas)
        double w5_equal  = p4 + len1;          // Wave5 = Wave1 (igualdade)
        double w5_618    = p4 + len1 * 0.618;  // Wave5 = 61.8% de Wave1
        double w5_1618   = p4 + len1 * 1.618;  // Wave5 = 161.8% de Wave1 (extensão)
        // Escolher alvo mais provável baseado no tamanho relativo de Wave3
        // Se Wave3 > 1.618×Wave1 (estendida) → Wave5 tende a ser menor (igualdade ou 61.8%)
        // Se Wave3 ≈ Wave1 → Wave5 tende a extensão (161.8%)
        if(len3 >= len1 * 2.0)
            g_elliott.wave5Target = w5_618;   // Wave3 muito longa → Wave5 curta
        else if(len3 >= len1 * 1.618)
            g_elliott.wave5Target = w5_equal; // Wave3 estendida → Wave5 = Wave1
        else
            g_elliott.wave5Target = w5_1618;  // Wave3 normal → Wave5 extensão

        // ── DETERMINAR POSIÇÃO ATUAL (BULLISH) ────────────────────────
        // Lógica: determinar em qual onda o preço está AGORA
        // p4 = fim da Wave4 / início da Wave5
        // p5 = fim da Wave5 (topo detectado)
        double w5Range = MathAbs(p5 - p4);

        if(bid < p4 - atr * 0.3) {
            // Preço bem abaixo do fim da onda 4 = contagem inválida
            g_elliott.currentWave = EW_NONE;

        } else if(bid >= p4 - atr * 0.3 && bid <= p4 + atr * 0.5) {
            // FIX: Preço PERTO do fim da Wave4 = MELHOR ENTRY para Wave5
            // (era classificado erroneamente, aqui é onde deve entrar BUY)
            g_elliott.currentWave = EW_WAVE_4;

        } else if(bid > p4 + atr * 0.5 && bid < p5 - atr * 0.3) {
            // Preço entre p4 e p5 = Wave5 em andamento
            g_elliott.currentWave = EW_WAVE_5;

        } else if(bid >= p5 - atr * 0.3 && bid <= p5 + atr * 0.5) {
            // Preço perto do fim da Wave5 = possível reversão iminente
            g_elliott.currentWave = EW_WAVE_5_END;

        } else if(bid > p5 + atr * 0.5) {
            // Preço superou p5 significativamente = Wave5 completada, correção ABC esperada
            g_elliott.currentWave = EW_WAVE_5_END;

        } else {
            g_elliott.currentWave = EW_WAVE_5;
        }

        if(InpElliottPrintLog && debugEhPermitido) {
            static datetime lastEWLog = 0;
            datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
            if(cc != lastEWLog) {
                lastEWLog = cc;
                Print("ELLIOTT BULL | Wave=", ElliottWaveName(g_elliott.currentWave),
                      " | W1:", DoubleToString(len1,1),"pts",
                      " | W3:", DoubleToString(len3,1),"pts",
                      " | FibQ:", DoubleToString(fibQ,2),
                      " | W5Target:", DoubleToString(g_elliott.wave5Target,_Digits));
            }
        }
        break;
    }

    // ══════════════════════════════════════════════════════════════
    // TENTATIVA 2: Padrão de impulso BEARISH (5 ondas de baixa)
    // Sequência: topo(0) → fundo(1) → topo(2) → fundo(3) → topo(4) → fundo(5)
    // ══════════════════════════════════════════════════════════════
    if(!tried5WaveBull) {
        for(int start = 0; start <= nSP - 6 && !tried5WaveBear; start++) {
            if(!sp[start+5].isHigh) continue; // onda 0 deve ser high

            bool altOK =  sp[start+5].isHigh  &&  // 0 = high
                          !sp[start+4].isHigh  &&  // 1 = low
                           sp[start+3].isHigh  &&  // 2 = high
                          !sp[start+2].isHigh  &&  // 3 = low
                           sp[start+1].isHigh  &&  // 4 = high
                          !sp[start+0].isHigh;      // 5 = low
            if(!altOK) continue;

            double p0 = sp[start+5].price;
            double p1 = sp[start+4].price;
            double p2 = sp[start+3].price;
            double p3 = sp[start+2].price;
            double p4 = sp[start+1].price;
            double p5 = sp[start+0].price;

            if(MathAbs(p1-p0) < minSwingSize) continue;
            if(MathAbs(p2-p1) < minSwingSize) continue;
            if(MathAbs(p3-p2) < minSwingSize) continue;

            // Regras absolutas para impulso bearish
            bool rule1 = (p2 < p0); // Onda 2 não retrai > 100% da Onda 1
            double len1 = p0 - p1;
            double len3 = p2 - p3;
            double len5 = p4 - p5;
            bool rule2 = !(len3 < len1 && len3 < len5); // Wave3 não é a menor
            bool rule3 = (p4 < p1); // Onda 4 não sobrepõe Onda 1

            if(!rule1 || !rule2 || !rule3) continue;

            double w2Retrace = p2 - p1;
            double w4Retrace = p4 - p3;
            double fibQ = ElliottFibQuality(len1, w2Retrace, len3, w4Retrace);
            if(fibQ < 0.33) continue;

            tried5WaveBear = true;
            g_elliott.isBullish  = false;
            g_elliott.wave1Start = p0;
            g_elliott.wave1End   = p1;
            g_elliott.wave2End   = p2;
            g_elliott.wave3End   = p3;
            g_elliott.wave4End   = p4;
            g_elliott.fibQuality = fibQ;
            g_elliott.isValid    = true;
            g_elliott.lastUpdate = TimeCurrent();

            // FIX: Projeção alvo Onda 5 BEARISH com fórmulas padrão Elliott/Fibonacci
            double w5_equal = p4 - len1;          // Wave5 = Wave1 (igualdade)
            double w5_618   = p4 - len1 * 0.618;  // Wave5 = 61.8% de Wave1
            double w5_1618  = p4 - len1 * 1.618;  // Wave5 = 161.8% de Wave1 (extensão)
            if(len3 >= len1 * 2.0)
                g_elliott.wave5Target = w5_618;
            else if(len3 >= len1 * 1.618)
                g_elliott.wave5Target = w5_equal;
            else
                g_elliott.wave5Target = w5_1618;

            // FIX: Posição bearish corrigida (mesma lógica que bullish, invertida)
            // p4 = fim da Wave4 (topo) / p5 = fim da Wave5 (fundo)
            if(bid > p4 + atr * 0.3) {
                // Preço bem acima do fim da onda 4 = contagem inválida
                g_elliott.currentWave = EW_NONE;

            } else if(bid <= p4 + atr * 0.3 && bid >= p4 - atr * 0.5) {
                // Perto do fim da Wave4 = MELHOR ENTRY para Wave5 bearish
                g_elliott.currentWave = EW_WAVE_4;

            } else if(bid < p4 - atr * 0.5 && bid > p5 + atr * 0.3) {
                // Entre p4 e p5 = Wave5 em andamento (bearish)
                g_elliott.currentWave = EW_WAVE_5;

            } else if(bid <= p5 + atr * 0.3 && bid >= p5 - atr * 0.5) {
                // Perto do fim da Wave5 = reversão iminente (fundo)
                g_elliott.currentWave = EW_WAVE_5_END;

            } else if(bid < p5 - atr * 0.5) {
                // Muito abaixo de p5 = Wave5 completada
                g_elliott.currentWave = EW_WAVE_5_END;

            } else {
                g_elliott.currentWave = EW_WAVE_5;
            }

            if(InpElliottPrintLog && debugEhPermitido) {
                static datetime lastEWLog2 = 0;
                datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
                if(cc != lastEWLog2) {
                    lastEWLog2 = cc;
                    Print("ELLIOTT BEAR | Wave=", ElliottWaveName(g_elliott.currentWave),
                          " | W1:", DoubleToString(len1,1),"pts",
                          " | W3:", DoubleToString(len3,1),"pts",
                          " | FibQ:", DoubleToString(fibQ,2));
                }
            }
            break;
        }
    }

    // ══════════════════════════════════════════════════════════════
    // TENTATIVA 3: Detecção de WAVE 2 END (entrada de maior qualidade)
    // Detecta: Wave1 completada + pullback (Wave2) em níveis Fibonacci
    // Esta é a melhor entrada de Elliott — antes de Wave3 (mais forte)
    // ══════════════════════════════════════════════════════════════
    if(!g_elliott.isValid && nSP >= 2) {
        // Precisa de pelo menos 1 topo e 1 fundo alternados (Wave1 + pullback)
        // Para BULLISH Wave2: sp[1]=Low(inicio W1), sp[0]=High(fim W1)
        // Bid agora está em pullback = possível fim da Wave2
        if(sp[0].isHigh && !sp[1].isHigh) {
            double w1Start = sp[1].price; // fundo = início Wave1
            double w1End   = sp[0].price; // topo = fim Wave1
            double w1Len_v = w1End - w1Start;

            if(w1Len_v > minSwingSize) {
                // Bid fez pullback desde o topo (Wave2 em curso)
                double retrace = (w1End - bid) / w1Len_v;

                // Wave2 válida: retrace 38.2%-78.6% (além = invalida W1)
                if(retrace >= 0.236 && retrace <= 0.786) {
                    // Fibonacci quality da Wave2
                    double fq2 = ValidateElliottFibRatio(retrace,0.382,tol) ? 0.90 :
                                 ValidateElliottFibRatio(retrace,0.500,tol) ? 0.85 :
                                 ValidateElliottFibRatio(retrace,0.618,tol) ? 0.95 : 0.60;

                    g_elliott.isValid    = true;
                    g_elliott.isBullish  = true;
                    g_elliott.wave1Start = w1Start;
                    g_elliott.wave1End   = w1End;
                    g_elliott.wave2End   = bid; // estimativa (onda em formação)
                    g_elliott.fibQuality = fq2;
                    g_elliott.currentWave = EW_WAVE_2; // ENTRADA PREMIUM
                    // Projeção Wave3 (161.8% de Wave1 a partir de Wave2)
                    g_elliott.wave3End   = bid + w1Len_v * 1.618;
                    g_elliott.lastUpdate = TimeCurrent();

                    if(InpElliottPrintLog && debugEhPermitido)
                        Print("ELLIOTT WAVE2_ENTRY BULL | Retrace=",
                              DoubleToString(retrace*100,1), "% | FibQ=",
                              DoubleToString(fq2,2),
                              " | W1=", DoubleToString(w1Len_v,1), "pts",
                              " | W3_target=", DoubleToString(g_elliott.wave3End,_Digits));
                }
            }
        }

        // Para BEARISH Wave2: sp[1]=High(inicio W1), sp[0]=Low(fim W1)
        if(!g_elliott.isValid && !sp[0].isHigh && sp[1].isHigh) {
            double w1Start = sp[1].price; // topo = início Wave1 bearish
            double w1End   = sp[0].price; // fundo = fim Wave1 bearish
            double w1Len_v = w1Start - w1End;

            if(w1Len_v > minSwingSize) {
                double retrace = (bid - w1End) / w1Len_v;

                if(retrace >= 0.236 && retrace <= 0.786) {
                    double fq2 = ValidateElliottFibRatio(retrace,0.382,tol) ? 0.90 :
                                 ValidateElliottFibRatio(retrace,0.500,tol) ? 0.85 :
                                 ValidateElliottFibRatio(retrace,0.618,tol) ? 0.95 : 0.60;

                    g_elliott.isValid    = true;
                    g_elliott.isBullish  = false;
                    g_elliott.wave1Start = w1Start;
                    g_elliott.wave1End   = w1End;
                    g_elliott.wave2End   = bid;
                    g_elliott.fibQuality = fq2;
                    g_elliott.currentWave = EW_WAVE_2; // ENTRADA PREMIUM SELL
                    g_elliott.wave3End   = bid - w1Len_v * 1.618;
                    g_elliott.lastUpdate = TimeCurrent();

                    if(InpElliottPrintLog && debugEhPermitido)
                        Print("ELLIOTT WAVE2_ENTRY BEAR | Retrace=",
                              DoubleToString(retrace*100,1), "% | FibQ=",
                              DoubleToString(fq2,2));
                }
            }
        }
    }

    // ══════════════════════════════════════════════════════════════
    // TENTATIVA 4: Padrão CORRETIVO ABC (após impulso concluído)
    // Detecta correção 3-ondas usando os últimos 3 swings
    // ══════════════════════════════════════════════════════════════
    if(!g_elliott.isValid && nSP >= 3) {
        // ABC Bearish (correção após impulso de alta)
        // A = fundo, B = topo, C = fundo (ainda mais baixo)
        if(!sp[0].isHigh && sp[1].isHigh && !sp[2].isHigh) {
            double pA_start = sp[2].price; // alto antes do A
            double pA_end   = sp[1].price; // preços alto dos tops precedentes — usar sp[2] como inicio
            // Simplificação: usar apenas os 3 últimos swings diretos
            // sp[2]=low(A-end), sp[1]=high(B-end), sp[0]=low(C-end ou atual)
            double aLen = MathAbs(sp[2].price - sp[1].price);
            double bLen = MathAbs(sp[1].price - sp[0].price);
            if(aLen > minSwingSize && bLen > minSwingSize) {
                double bRetrace = bLen / aLen;
                // FIX 4: B retrace mínimo 38.2% (era 30% — muito permissivo)
                // Máximo: B não pode exceder 100% de A (seria nova tendência, não correção)
                if(bRetrace >= 0.382 && bRetrace <= 1.00) {
                    g_elliott.isValid    = true;
                    g_elliott.isBullish  = false; // correção bearish = impulso anterior foi de alta
                    g_elliott.waveAEnd   = sp[2].price;
                    g_elliott.waveBEnd   = sp[1].price;
                    // Alvo C: 100% de A (mais comum) ou 161.8% de A
                    g_elliott.waveCTarget = sp[1].price - aLen * 1.0;
                    // FibQuality: ideal 38.2-61.8%, aceitável até 78.6%
                    g_elliott.fibQuality  = (ValidateElliottFibRatio(bRetrace,0.382,tol) ||
                                             ValidateElliottFibRatio(bRetrace,0.500,tol) ||
                                             ValidateElliottFibRatio(bRetrace,0.618,tol)) ? 0.85 :
                                            (bRetrace <= 0.786) ? 0.60 : 0.40;

                    // Posição atual
                    double distFromB = MathAbs(bid - sp[1].price);
                    if(distFromB <= atr * 0.5 && bid < sp[1].price) {
                        // Preço perto do fim de B → entrada SELL (início de C)
                        g_elliott.currentWave = EW_WAVE_B;
                    } else if(bid <= sp[0].price + atr * 0.3) {
                        // Preço perto do fim de C → possível reversão
                        g_elliott.currentWave = EW_WAVE_C_END;
                    } else {
                        g_elliott.currentWave = EW_WAVE_C;
                    }

                    if(InpElliottPrintLog && debugEhPermitido)
                        Print("ELLIOTT ABC BEAR | B_retrace=", DoubleToString(bRetrace,2),
                              " | Wave=", ElliottWaveName(g_elliott.currentWave),
                              " | C_target=", DoubleToString(g_elliott.waveCTarget,_Digits));
                }
            }
        }

        // ABC Bullish (correção após impulso de baixa) — simétrico
        if(!g_elliott.isValid && sp[0].isHigh && !sp[1].isHigh && sp[2].isHigh) {
            double aLen = MathAbs(sp[2].price - sp[1].price);
            double bLen = MathAbs(sp[1].price - sp[0].price);
            if(aLen > minSwingSize && bLen > minSwingSize) {
                double bRetrace = bLen / aLen;
                // FIX 4b: B retrace mínimo 38.2% (era 30%)
                if(bRetrace >= 0.382 && bRetrace <= 1.00) {
                    g_elliott.isValid    = true;
                    g_elliott.isBullish  = true;
                    g_elliott.waveAEnd   = sp[2].price;
                    g_elliott.waveBEnd   = sp[1].price;
                    g_elliott.waveCTarget = sp[1].price + aLen * 1.0;
                    g_elliott.fibQuality  = (ValidateElliottFibRatio(bRetrace,0.382,tol) ||
                                             ValidateElliottFibRatio(bRetrace,0.500,tol) ||
                                             ValidateElliottFibRatio(bRetrace,0.618,tol)) ? 0.85 :
                                            (bRetrace <= 0.786) ? 0.60 : 0.40;

                    double distFromB = MathAbs(bid - sp[1].price);
                    if(distFromB <= atr * 0.5 && bid > sp[1].price) {
                        g_elliott.currentWave = EW_WAVE_B;
                    } else if(bid >= sp[0].price - atr * 0.3) {
                        g_elliott.currentWave = EW_WAVE_C_END;
                    } else {
                        g_elliott.currentWave = EW_WAVE_C;
                    }

                    if(InpElliottPrintLog && debugEhPermitido)
                        Print("ELLIOTT ABC BULL | B_retrace=", DoubleToString(bRetrace,2),
                              " | Wave=", ElliottWaveName(g_elliott.currentWave));
                }
            }
        }
    }
}

//+------------------------------------------------------------------+
//| Score Elliott Wave para o sistema de pontuação                  |
//| Lógica de entrada por onda:                                      |
//|   Wave 2 end → BUY (impulso bullish) ou SELL (impulso bearish)  |
//|   Wave 4 end → BUY/SELL (entrada conservadora)                  |
//|   Wave 5 end → Sinal de REVERSÃO                                |
//|   Wave B end → Entrada na direção da Onda C                     |
//+------------------------------------------------------------------+
void GetElliottWaveScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!InpUseElliottWaves || !g_elliott.isValid) return;
    if(g_elliott.currentWave == EW_NONE) return;

    // Qualidade base: score × fibQuality (melhor se Fibonacci OK)
    double fq = MathMax(g_elliott.fibQuality, 0.4); // mínimo 0.4 mesmo sem Fib perfeito

    switch(g_elliott.currentWave) {

        // ── WAVE 2 END: MELHOR ENTRADA de Elliott (Wave3 é a mais forte) ──
        // Wave2 entry: comprar/vender no fundo/topo do pullback = máxima qualidade
        // Fibonacci ideal: 61.8% = "Golden Ratio" de Elliott → score máximo
        case EW_WAVE_2:
            if(g_elliott.isBullish)  buyScore  = MathMin(0.95 * fq, 1.0);
            else                     sellScore = MathMin(0.95 * fq, 1.0);
            break;

        // ── WAVE 3: onda em andamento — sinal de momentum ──────────────
        case EW_WAVE_3:
            // Score moderado — onda já em curso, mas momentum forte
            if(g_elliott.isBullish)  buyScore  = 0.70 * fq;
            else                     sellScore = 0.70 * fq;
            break;

        // ── WAVE 4 END: segunda melhor entrada (início da Onda 5) ──────
        case EW_WAVE_4:
            if(g_elliott.isBullish)  buyScore  = 0.80 * fq;
            else                     sellScore = 0.80 * fq;
            break;

        // ── WAVE 5: onda final — score menor (cuidado com exaustão) ───
        case EW_WAVE_5:
            // Score reduzido — onda final, momentum pode enfraquecer
            if(g_elliott.isBullish)  buyScore  = 0.50 * fq;
            else                     sellScore = 0.50 * fq;
            break;

        // ── WAVE 5 END: sinal de REVERSÃO iminente ─────────────────────
        case EW_WAVE_5_END:
            // Após 5 ondas, esperamos correção ABC
            // Sinalizar CONTRA a direção do impulso
            if(g_elliott.isBullish) {
                // Fim de impulso de alta → SELL (início da correção)
                sellScore = 0.75 * fq;
                buyScore  = 0.0;
            } else {
                // Fim de impulso de baixa → BUY (início da correção)
                buyScore  = 0.75 * fq;
                sellScore = 0.0;
            }
            break;

        // ── WAVE B END: entrada na Onda C (segue a correção) ───────────
        case EW_WAVE_B:
            // Fim de B → início de C
            // C vai na mesma direção de A (contra o impulso maior)
            if(g_elliott.isBullish) {
                // ABC bullish: B é baixa → fim de B = entrada BUY (para C alta)
                buyScore  = 0.80 * fq;
            } else {
                // ABC bearish: B é alta → fim de B = entrada SELL (para C baixa)
                sellScore = 0.80 * fq;
            }
            break;

        // ── WAVE C: correção em andamento ─────────────────────────────
        case EW_WAVE_C:
            if(g_elliott.isBullish)  buyScore  = 0.60 * fq;
            else                     sellScore = 0.60 * fq;
            break;

        // ── WAVE C END: fim da correção → retorno ao impulso ───────────
        case EW_WAVE_C_END:
            // Após ABC, esperamos retorno ao impulso principal
            if(!g_elliott.isBullish) {
                // ABC bearish terminou → próxima é impulso de alta
                buyScore  = 0.85 * fq;
            } else {
                // ABC bullish terminou → próxima é impulso de baixa
                sellScore = 0.85 * fq;
            }
            break;

        default:
            break;
    }

    // Log quando score é relevante
    if(InpElliottPrintLog && debugEhPermitido &&
       (buyScore > 0.5 || sellScore > 0.5)) {
        static datetime lastEWScoreLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastEWScoreLog) {
            lastEWScoreLog = cc;
            Print("ELLIOTT_SCORE | Wave=", ElliottWaveName(g_elliott.currentWave),
                  " | Dir=", g_elliott.isBullish?"BULL":"BEAR",
                  " | BUY=", DoubleToString(buyScore,2),
                  " | SELL=", DoubleToString(sellScore,2),
                  " | FibQ=", DoubleToString(g_elliott.fibQuality,2));
        }
    }
}

//+------------------------------------------------------------------+
//| Detecta BB Squeeze e mede taxa de expansão                      |
//| Retorna true se BB está em estado de squeeze (ou saindo dele)   |
//| squeezeRatio: 1.0=neutro, >1.2=expansão, <0.8=compressão       |
//+------------------------------------------------------------------+
bool DetectBBSqueeze(double &squeezeRatio) {
    squeezeRatio = 1.0;
    if(!bbValid || ArraySize(bufferBBUpper) < 10 || ArraySize(bufferBBLower) < 10) return false;

    // FIX v3.2: usar barra fechada [1] em vez de barra live [0]
    // Barra [0] ainda está formando e causava falsos sinais de squeeze/release
    double widthNow = bufferBBUpper[1] - bufferBBLower[1];
    if(widthNow <= 0) return false;

    // Largura média dos últimos 20 candles fechados
    double widthSum = 0.0;
    int lookback = MathMin(20, ArraySize(bufferBBUpper) - 1); // -1 para não incluir barra [0]
    for(int i = 1; i <= lookback; i++)
        widthSum += bufferBBUpper[i] - bufferBBLower[i];
    double widthAvg = widthSum / lookback;
    if(widthAvg <= 0) return false;

    squeezeRatio = widthNow / widthAvg;

    // Detectar se houve squeeze recente (últimas 8 velas fechadas < 0.80) seguido de expansão atual
    bool hadSqueeze = false;
    for(int i = 1; i <= MathMin(8, lookback); i++) {
        double prevWidth = bufferBBUpper[i] - bufferBBLower[i];
        if(widthAvg > 0 && prevWidth / widthAvg < 0.80) {
            hadSqueeze = true;
            break;
        }
    }

    // FIX v3.2: incluir early-release (0.90-1.20) quando houve squeeze prévia
    // Antes só retornava true em >1.20 (release pleno) — perdia a fase inicial de expansão
    bool releasing     = (squeezeRatio > 1.20);
    bool earlyRelease  = (hadSqueeze && squeezeRatio >= 0.90 && squeezeRatio <= 1.20);
    bool inSqueeze     = (widthNow / widthAvg < 0.78);
    return releasing || earlyRelease || inSqueeze;
}

//+------------------------------------------------------------------+
//| Detecta Displacement (início de movimento institucional)        |
//| Retorna: +1=bullish displacement, -1=bearish, 0=nenhum          |
//| dispSize: em múltiplos de ATR (ex: 2.5 = 2.5× ATR)             |
//+------------------------------------------------------------------+
int DetectDisplacement(double &dispSize) {
    dispSize = 0.0;
    if(!atrValid || ArraySize(bufferATR) < 3) return 0;

    // FIX: usar barra fechada [1] para ATR de referência
    double atr   = bufferATR[1];
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    if(atr <= 0) return 0;

    // ── Condição 1: 3+ candles consecutivos (fontes ICT: mín 3 em M5) ──
    // Fonte: innercircletrader.net, smartmoneyict.com, arongroups.co
    // "At least 3 consecutive bullish/bearish candlesticks with large bodies and small wicks"
    int    bullCount = 0, bearCount = 0;
    double totalMove = 0.0;
    bool   hasLargeBodies = false;
    int    lookback = MathMin(6, Bars(_Symbol, PERIOD_CURRENT) - 1);

    for(int i = 1; i <= lookback; i++) {
        double o = iOpen (_Symbol, PERIOD_CURRENT, i);
        double c = iClose(_Symbol, PERIOD_CURRENT, i);
        double h = iHigh (_Symbol, PERIOD_CURRENT, i);
        double l = iLow  (_Symbol, PERIOD_CURRENT, i);
        double range = h - l;
        double body  = MathAbs(c - o);

        if(range <= 0) break;

        // FIX: verificar que o corpo é pelo menos 60% do range total
        // Fonte: fxnx.com "body makes up at least 80% of total candle range"
        // Usamos 60% para ser mais inclusivo em M5
        double bodyRatio = body / range;
        bool isBigBody   = (bodyRatio >= 0.60) && (range >= atr * 0.50);

        if(c > o && isBigBody) {
            bullCount++;
            totalMove += (c - o);
            if(body >= atr * 0.7) hasLargeBodies = true;
            if(bearCount > 0) break; // sequência interrompida
        } else if(c < o && isBigBody) {
            bearCount++;
            totalMove += (o - c);
            if(body >= atr * 0.7) hasLargeBodies = true;
            if(bullCount > 0) break;
        } else {
            break; // vela com corpo pequeno/wick grande = não é displacement
        }
    }

    // FIX: mínimo 3 candles consecutivos (não 2)
    if(bullCount < 3 && bearCount < 3) return 0;
    if(!hasLargeBodies) return 0; // sem velas de grande corpo = não é ICT displacement

    // ── Condição 2: ATR expandindo (velocidade crescente) ────────────
    // FIX: usar barras fechadas [1] e [2]
    bool atrExpanding = (ArraySize(bufferATR) > 2 && bufferATR[1] > bufferATR[2] * 1.05);

    // ── Condição 3: Deslocamento total ≥ 1.0× ATR ───────────────────
    double displacementATR = totalMove / atr;
    if(displacementATR < 1.0) return 0;

    // ── Condição 4: FVG deixado pelo displacement (confirmação crítica) ──
    // Fonte: fxnx.com "You cannot have high-probability displacement without an FVG"
    // Verificar se há pelo menos 1 FVG NORMAL nos últimos 10 candles
    bool hasFVG = false;
    if(InpUseFVG && ArraySize(fvgZones) > 0) {
        datetime cutoff = iTime(_Symbol, PERIOD_CURRENT, 10);
        for(int k = 0; k < ArraySize(fvgZones); k++) {
            if(fvgZones[k].state != FVG_STATE_EXPIRED &&
               fvgZones[k].formationTime >= cutoff) {
                // FVG na mesma direção do displacement
                if((bullCount >= 3 && fvgZones[k].isBullish) ||
                   (bearCount >= 3 && !fvgZones[k].isBullish)) {
                    hasFVG = true;
                    break;
                }
            }
        }
        // FVG é confirmação crítica mas não bloqueio absoluto
        // (pode não estar ativado ou dado insuficiente)
    } else {
        hasFVG = true; // se FVG não está habilitado, não penalizar
    }

    // ── Condição 5: Volume acima da média ─────────────────────────────
    double volRatio = 1.0;
    {
        MqlRates rates[]; ArraySetAsSeries(rates, true);
        if(CopyRates(_Symbol, PERIOD_CURRENT, 0, 15, rates) >= 15) {
            long sumVol = 0;
            for(int i = 2; i < 15; i++) sumVol += rates[i].tick_volume;
            double avgVol = (double)sumVol / 13.0;
            if(avgVol > 0) volRatio = (double)(rates[1].tick_volume) / avgVol;
        }
    }
    bool volumeConfirms = (volRatio >= 1.3);

    // Score ponderado
    double fvgMult = hasFVG ? 1.25 : 1.0; // boost se FVG confirmado
    dispSize = displacementATR *
               (atrExpanding  ? 1.30 : 1.0) *
               (volumeConfirms? 1.20 : 1.0) *
               fvgMult;

    if(bullCount >= 3) return  1;
    if(bearCount >= 3) return -1;
    return 0;
}

//+------------------------------------------------------------------+
//| Score de Displacement para CalculateIndicatorScores             |
//+------------------------------------------------------------------+
void GetDisplacementScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    double dispSz = 0.0;
    int dispDir = DetectDisplacement(dispSz);
    if(dispDir == 0) return;

    // Score proporcional ao tamanho do deslocamento (max 1.0 com 3× ATR)
    double score = MathMin(dispSz / 3.0, 1.0);
    score = MathMax(score, 0.6);  // mínimo 0.6 quando detectado

    if(dispDir ==  1) buyScore  = score;
    if(dispDir == -1) sellScore = score;

    if(debugEhPermitido) {
        static datetime lastDispLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastDispLog) {
            lastDispLog = cc;
            Print("DISPLACEMENT: dir=", dispDir==1?"BULL":"BEAR",
                  " size=", DoubleToString(dispSz,2), "xATR",
                  " score=", DoubleToString(score,2));
        }
    }
}

//+------------------------------------------------------------------+
//| Score de BB Squeeze + Release para CalculateIndicatorScores     |
//+------------------------------------------------------------------+
// ============================================================
// BREAKOUT MOMENTUM DETECTOR — v3.2
// ============================================================
// Usa bar[0] (vela VIVA) para capturar spikes explosivos como
// o movimento de $1.300 em 2-3 candles M5 detectado no gráfico.
// Exige: corpo grande + volume elevado + ATR confirmando.
// ============================================================
void UpdateBreakoutMomentumState() {
    // Resetar estado ativo a cada tick
    g_bm.active = false;
    g_bm.score  = 0.0;

    if(!InpUseBreakoutMomentum) return;

    // Cooldown: após uma entrada breakout, aguardar N barras
    if(g_bm.cooldownBarsLeft > 0) {
        datetime curBar = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(curBar != g_bm.lastBreakoutBar) {
            g_bm.cooldownBarsLeft--;
            g_bm.lastBreakoutBar = curBar;
        }
        return;
    }

    // Dados da barra viva [0]
    double open0  = iOpen (_Symbol, PERIOD_CURRENT, 0);
    double high0  = iHigh (_Symbol, PERIOD_CURRENT, 0);
    double low0   = iLow  (_Symbol, PERIOD_CURRENT, 0);
    double close0 = iClose(_Symbol, PERIOD_CURRENT, 0);

    double range0 = high0 - low0;
    if(range0 <= 0) return;

    double body0    = MathAbs(close0 - open0);
    double bodyPct0 = body0 / range0;

    // Filtro 1: corpo mínimo (candle direcional, não doji)
    if(bodyPct0 < InpBMMinBodyPct) return;

    // Filtro 2: tamanho vs ATR — usando ATR da barra fechada [1] como referência
    if(!atrValid || ArraySize(bufferATR) < 2 || bufferATR[1] <= 0) return;
    double atrRef   = bufferATR[1];
    double atrMult0 = range0 / atrRef;
    if(atrMult0 < InpBMMinATRMult) return;

    // Filtro 3: volume acima da média (opcional)
    double volMult0 = 1.0;
    if(InpBMRequireVolume) {
        MqlRates rates[]; ArraySetAsSeries(rates, true);
        if(CopyRates(_Symbol, PERIOD_CURRENT, 0, 15, rates) >= 10) {
            long sumVol = 0;
            for(int i = 1; i < 10; i++) sumVol += rates[i].tick_volume; // barras fechadas
            double avgVol = (double)sumVol / 9.0;
            if(avgVol > 0) volMult0 = (double)rates[0].tick_volume / avgVol;
            if(volMult0 < InpBMVolumeMinMult) return;
        }
    }

    // Filtro 4: não entrar contra um breakout já antigo (barra viva deve ser a primeira forte)
    // Verificar se a barra fechada anterior já era um candle explosivo (spike em andamento)
    if(atrValid && ArraySize(bufferATR) > 1) {
        double prevBody  = MathAbs(iClose(_Symbol, PERIOD_CURRENT, 1) - iOpen(_Symbol, PERIOD_CURRENT, 1));
        double prevRange = iHigh(_Symbol, PERIOD_CURRENT, 1) - iLow(_Symbol, PERIOD_CURRENT, 1);
        // Se a barra anterior também foi explosiva, já perdemos o início — não entrar
        if(prevRange > 0 && prevBody / prevRange >= InpBMMinBodyPct &&
           prevRange / atrRef >= InpBMMinATRMult * 1.2) {
            // Movimento já estava em andamento — verificar se ainda há momentum suficiente
            // Aceitar apenas se este candle ainda supera o anterior em tamanho (aceleração)
            if(range0 < prevRange * 0.85) return; // momentum desacelerando, não entrar
        }
    }

    // Filtro 5: confirmar que não há spread excessivo para ESTE tipo de entrada
    // BM aceita spread mais alto mas com limite próprio
    long   spreadPts = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
    double spreadPips = (double)spreadPts / g_pipFactor;
    if(spreadPips > assetConfig.spreadMax * InpBMSpreadMultiplier) return;

    // Todos os filtros passaram — breakout confirmado
    g_bm.active    = true;
    g_bm.isBullish = (close0 > open0);
    g_bm.bodyPct   = bodyPct0;
    g_bm.atrMult   = atrMult0;
    g_bm.volMult   = volMult0;

    // Score: composto de body%, ATR mult e volume mult
    double scoreBody = MathMin((bodyPct0 - InpBMMinBodyPct) / (1.0 - InpBMMinBodyPct), 1.0);
    double scoreATR  = MathMin((atrMult0 - InpBMMinATRMult) / (3.0 - InpBMMinATRMult), 1.0);
    double scoreVol  = InpBMRequireVolume ?
                       MathMin((volMult0 - InpBMVolumeMinMult) / (4.0 - InpBMVolumeMinMult), 1.0) :
                       0.5;

    // Ponderação: ATR (50%) + corpo (30%) + volume (20%)
    g_bm.score = MathMin(scoreATR * 0.50 + scoreBody * 0.30 + scoreVol * 0.20, 1.0);
    g_bm.score = MathMax(g_bm.score, 0.70); // mínimo 0.70 quando breakout confirmado

    if(InpBMPrintLog) {
        static datetime lastBMLog = 0;
        datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
        if(cc != lastBMLog) {
            lastBMLog = cc;
            Print(StringFormat(
                "BREAKOUT_MOMENTUM %s | body=%.0f%% atr=%.2fx vol=%.2fx score=%.2f spread=%.1f/%.1fpips",
                g_bm.isBullish ? "BULL" : "BEAR",
                bodyPct0 * 100, atrMult0, volMult0, g_bm.score,
                spreadPips, assetConfig.spreadMax * InpBMSpreadMultiplier));
        }
    }
}

// Registra que uma entrada BM foi executada (ativa cooldown)
void RegisterBreakoutMomentumEntry() {
    g_bm.cooldownBarsLeft = InpBMCooldownBars;
    g_bm.lastBreakoutBar  = iTime(_Symbol, PERIOD_CURRENT, 0);
    g_bm.active           = false;
}

// Score para uso em CalculateIndicatorScores (ou diretamente em GWS)
void GetBreakoutMomentumScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;
    if(!g_bm.active || g_bm.score <= 0) return;
    if(g_bm.isBullish) buyScore  = g_bm.score;
    else               sellScore = g_bm.score;
}

// ============================================================

void GetBBSqueezeReleaseScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    double sqRatio = 0.0;
    bool isSqueeze = DetectBBSqueeze(sqRatio);

    // FIX v3.2: lógica de retorno corrigida
    // Antes: retornava SEMPRE que !isSqueeze && sqRatio>=0.78 — incluindo a fase de early-release
    // Agora: só retorna se não há squeeze E não é expansão relevante
    if(!isSqueeze) return;

    // FIX v3.2: usar bufferATR[1] (barra fechada) — antes usava [0] (live)
    double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double atr   = (atrValid && ArraySize(bufferATR)>1) ? bufferATR[1] : 1.0;

    // Squeeze ativo (compressão pura < 0.78) — sinal fraco direcional baseado em MACD
    if(sqRatio < 0.78) {
        // Não há release ainda — sinal muito fraco (preparação, não entrada)
        bool macdBull = macdValid && ArraySize(bufferMACDHist)>1 && bufferMACDHist[1] > 0;
        bool macdBear = macdValid && ArraySize(bufferMACDHist)>1 && bufferMACDHist[1] < 0;
        if(macdBull) buyScore  = 0.20; // direcional antecipado fraco
        if(macdBear) sellScore = 0.20;
        return;
    }

    // Early-release (0.90-1.20 após squeeze) — score reduzido pois ainda não confirma
    // Release confirmado (>1.20) — score completo
    if(sqRatio >= 0.90 && bbValid &&
       ArraySize(bufferBBUpper)>1 && ArraySize(bufferBBLower)>1 &&
       ArraySize(bufferBBMiddle)>1) {

        double mid  = bufferBBMiddle[1]; // FIX: barra fechada [1]
        double atr2 = atr;

        // Score base: maior no release pleno, menor no early-release
        double baseScore;
        if(sqRatio > 1.20)      baseScore = MathMin((sqRatio - 1.0) * 2.0, 1.0);
        else if(sqRatio >= 0.90) baseScore = 0.35 + (sqRatio - 0.90) * (0.40 / 0.30); // 0.35→0.52

        // RSI confirma a direção — FIX: barra fechada [1]
        double rsiNow    = (rsiValid && ArraySize(bufferRSI)>1) ? bufferRSI[1] : 50.0;
        bool rsiBullish  = (rsiNow > 50.0 && rsiNow < 75.0);
        bool rsiBearish  = (rsiNow < 50.0 && rsiNow > 25.0);

        // MACD confirma direção — FIX: barras fechadas [1] e [2]
        bool macdBullish = macdValid && ArraySize(bufferMACDHist)>2 &&
                           bufferMACDHist[1] > bufferMACDHist[2];
        bool macdBearish = macdValid && ArraySize(bufferMACDHist)>2 &&
                           bufferMACDHist[1] < bufferMACDHist[2];

        if(bid > mid) {
            double conf = baseScore;
            if(rsiBullish)  conf *= 1.15;
            if(macdBullish) conf *= 1.10;
            buyScore = MathMin(conf, 1.0);
            if(debugEhPermitido) {
                static datetime lastSqLog = 0;
                datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
                if(cc != lastSqLog) { lastSqLog = cc;
                    string phase = (sqRatio > 1.20) ? "RELEASE" : "EARLY-RELEASE";
                    Print("BB_SQUEEZE ", phase, " BULL | ratio=", DoubleToString(sqRatio,2),
                          " score=", DoubleToString(buyScore,2)); }
            }
        } else {
            double conf = baseScore;
            if(rsiBearish)  conf *= 1.15;
            if(macdBearish) conf *= 1.10;
            sellScore = MathMin(conf, 1.0);
            if(debugEhPermitido) {
                static datetime lastSqLog2 = 0;
                datetime cc = iTime(_Symbol, PERIOD_CURRENT, 0);
                if(cc != lastSqLog2) { lastSqLog2 = cc;
                    string phase2 = (sqRatio > 1.20) ? "RELEASE" : "EARLY-RELEASE";
                    Print("BB_SQUEEZE ", phase2, " BEAR | ratio=", DoubleToString(sqRatio,2),
                          " score=", DoubleToString(sellScore,2)); }
            }
        }
    }
}

//+------------------------------------------------------------------+
//| Score de aceleração do histograma MACD                         |
//| Detecta quando o momentum está VIRANDO antes do zero-cross     |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| MACD Divergence — Confluencia Multi-Indicador                    |
//| Exige confirmacao de pelo menos 2 dos 7 sistemas do robo para    |
//| distinguir reversao real de pullback em tendencia                |
//+------------------------------------------------------------------+
void GetMACDDivergenceScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!macdValid || ArraySize(bufferMACDHist) < 8) return;

    int    lb  = MathMin(7, ArraySize(bufferMACDHist) - 1);
    double atr = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ? bufferATR[1] : 3.0;
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

    // Passo 1: detectar divergencia MACD
    double priceHigh1=-DBL_MAX, priceHigh2=-DBL_MAX, histHigh1=-DBL_MAX, histHigh2=-DBL_MAX;
    double priceLow1=DBL_MAX,   priceLow2=DBL_MAX,   histLow1=DBL_MAX,   histLow2=DBL_MAX;
    int barHigh1=-1, barHigh2=-1, barLow1=-1, barLow2=-1;

    for(int i=1; i<=lb; i++) {
        double ph=iHigh(_Symbol,PERIOD_CURRENT,i), pl=iLow(_Symbol,PERIOD_CURRENT,i);
        double hh=bufferMACDHist[i];
        if(ph>priceHigh1){priceHigh2=priceHigh1;histHigh2=histHigh1;barHigh2=barHigh1;priceHigh1=ph;histHigh1=hh;barHigh1=i;}
        else if(ph>priceHigh2){priceHigh2=ph;histHigh2=hh;barHigh2=i;}
        if(pl<priceLow1){priceLow2=priceLow1;histLow2=histLow1;barLow2=barLow1;priceLow1=pl;histLow1=hh;barLow1=i;}
        else if(pl<priceLow2){priceLow2=pl;histLow2=hh;barLow2=i;}
    }

    // FIX v3.2: minPD reduzido de atr*0.4 para atr*0.2 (M5 timeframe)
    // Em M5, diferença de 0.4×ATR entre topos/fundos é rara — perdia quase todas as divergências
    // 0.2×ATR é o limiar adequado para M5 conforme literatura de divergências MACD
    // [R06] Comparação direta em unidades de PREÇO. O código anterior fazia
    // (priceHigh1-priceHigh2)*pt > minPD: multiplicava uma diferença de preço
    // pelo point (0.01 no ouro, 0.00001 no forex), encolhendo o valor de 100x
    // a 100.000x contra um limiar já expresso em preço (atr*0.2). A condição
    // era matematicamente inalcançável — o indicador de peso 14.0 devolvia
    // 0/0 em todos os ciclos.
    double minPD = atr*0.2, minHD = atr*0.008;
    bool bearDiv = (barHigh1>0&&barHigh2>0&&barHigh1<barHigh2) &&
                   ((priceHigh1-priceHigh2)>minPD) && (histHigh2-histHigh1>minHD);
    bool bullDiv = (barLow1>0&&barLow2>0&&barLow1<barLow2) &&
                   ((priceLow2-priceLow1)>minPD) && (histLow1-histLow2>minHD);

    if(!bearDiv && !bullDiv) return;

    // Passo 2: sistema de confluencia
    int confBear=0, confBull=0;
    double wBear=0.0, wBull=0.0;

    // Conf 1: RSI divergencia (peso 0.30 - maior peso)
    if(rsiValid && ArraySize(bufferRSI)>=8) {
        double rH1=-DBL_MAX,rH2=-DBL_MAX,rL1=DBL_MAX,rL2=DBL_MAX;
        int rbH1=-1,rbH2=-1,rbL1=-1,rbL2=-1;
        for(int i=1;i<=lb;i++) {
            double rv=bufferRSI[i];
            double ph=iHigh(_Symbol,PERIOD_CURRENT,i), pl=iLow(_Symbol,PERIOD_CURRENT,i);
            if(ph>iHigh(_Symbol,PERIOD_CURRENT,rbH1<0?i+1:rbH1)||rbH1<0){rH2=rH1;rbH2=rbH1;rH1=rv;rbH1=i;}
            else if(rbH2<0||rv>rH2){rH2=rv;rbH2=i;}
            if(pl<iLow(_Symbol,PERIOD_CURRENT,rbL1<0?i+1:rbL1)||rbL1<0){rL2=rL1;rbL2=rbL1;rL1=rv;rbL1=i;}
            else if(rbL2<0||rv<rL2){rL2=rv;rbL2=i;}
        }
        if(bearDiv&&rbH1>0&&rbH2>0&&rbH1<rbH2&&(rH2-rH1)>1.5){confBear++;wBear+=0.30;}
        if(bullDiv&&rbL1>0&&rbL2>0&&rbL1<rbL2&&(rL1-rL2)>1.5){confBull++;wBull+=0.30;}
    }

    // Conf 2: BB posicao (peso 0.15)
    if(bbValid&&ArraySize(bufferBBUpper)>1&&ArraySize(bufferBBLower)>1) {
        double br=bufferBBUpper[1]-bufferBBLower[1];
        double bp=(br>0)?(bid-bufferBBLower[1])/br:0.5;
        if(bearDiv&&bp>0.65){confBear++;wBear+=0.15+(bp-0.65)*0.5;}
        if(bullDiv&&bp<0.35){confBull++;wBull+=0.15+(0.35-bp)*0.5;}
    }

    // Conf 3: SuperTrend (peso 0.20)
    if(InpUseSuperTrend&&g_stValid) {
        if(bearDiv&&!g_stBullish){confBear++;wBear+=0.20;}
        if(bullDiv&& g_stBullish){confBull++;wBull+=0.20;}
        if(bearDiv&& g_stBullish) wBear=MathMax(wBear-0.15,0);
        if(bullDiv&&!g_stBullish) wBull=MathMax(wBull-0.15,0);
    }

    // Conf 4: CHoCH / BOS (peso 0.20-0.25)
    if(g_choch.detected&&g_choch.barsAge<=10) {
        double cw=g_choch.confirmed?0.25:0.15;
        if(bearDiv&&!g_choch.isBullish){confBear++;wBear+=cw;}
        if(bullDiv&& g_choch.isBullish){confBull++;wBull+=cw;}
    }
    if(g_bos.active) {
        if(bearDiv&&!g_bos.isBullish){confBear++;wBear+=0.20;}
        if(bullDiv&& g_bos.isBullish){confBull++;wBull+=0.20;}
    }

    // Conf 5: Elliott Wave (peso 0.25)
    if(InpUseElliottWaves&&g_elliott.isValid) {
        bool ewEB=(g_elliott.currentWave==EW_WAVE_5_END&& g_elliott.isBullish)||
                  (g_elliott.currentWave==EW_WAVE_B    &&!g_elliott.isBullish);
        bool ewEBu=(g_elliott.currentWave==EW_WAVE_5_END&&!g_elliott.isBullish)||
                   (g_elliott.currentWave==EW_WAVE_B   && g_elliott.isBullish);
        if(bearDiv&&ewEB){confBear++;wBear+=0.25;}
        if(bullDiv&&ewEBu){confBull++;wBull+=0.25;}
        // onda 3 ou 5 em andamento = div provavelmente pullback
        bool w35bull=(g_elliott.currentWave==EW_WAVE_3||g_elliott.currentWave==EW_WAVE_5)&&g_elliott.isBullish;
        bool w35bear=(g_elliott.currentWave==EW_WAVE_3||g_elliott.currentWave==EW_WAVE_5)&&!g_elliott.isBullish;
        if(bearDiv&&w35bull) wBear=MathMax(wBear-0.20,0);
        if(bullDiv&&w35bear) wBull=MathMax(wBull-0.20,0);
    }

    // Conf 6: VWAP / MTF (peso 0.15)
    if(g_vwapValid&&g_vwapValue>0) {
        double vd=bid-g_vwapValue, nz=atr*0.5;
        if(bearDiv&&vd>nz){confBear++;wBear+=0.15;}
        if(bullDiv&&vd<-nz){confBull++;wBull+=0.15;}
        if(bearDiv&&vd<-nz) wBear=MathMax(wBear-0.15,0);
        if(bullDiv&&vd>nz)  wBull=MathMax(wBull-0.15,0);
    }
    if(g_vwapMTFValid&&g_vwapMTFValue>0) {
        if(bearDiv&&bid<g_vwapMTFValue){confBear++;wBear+=0.15;}
        if(bullDiv&&bid>g_vwapMTFValue){confBull++;wBull+=0.15;}
    }

    // Conf 7: Regime (peso 0.10)
    if(currentRegime==REGIME_RANGING){
        if(bearDiv){confBear++;wBear+=0.10;}
        if(bullDiv){confBull++;wBull+=0.10;}
    } else if(currentRegime==REGIME_TRENDING_UP&&bearDiv)
        wBear=MathMax(wBear-0.20,0);
    else if(currentRegime==REGIME_TRENDING_DOWN&&bullDiv)
        wBull=MathMax(wBull-0.20,0);

    // Passo 3: score final — minimo 2 confirmadores
    // 0 conf=0.0 | 1 conf=0.25 | 2 conf=0.50+ | 3+=0.65+
    if(bearDiv) {
        if(confBear==0)      sellScore=0.0;
        else if(confBear==1) sellScore=MathMin(0.25+wBear*0.3, 0.45);
        else if(confBear==2) sellScore=MathMin(0.50+wBear*0.4, 0.75);
        else                 sellScore=MathMin(0.65+wBear*0.4, 0.95);
        if(debugEhPermitido&&sellScore>0.40){
            static datetime lBD=0; datetime cc=iTime(_Symbol,PERIOD_CURRENT,0);
            if(cc!=lBD){lBD=cc;
                Print(StringFormat("MACD_DIV BEARISH | conf=%d w=%.2f score=%.2f | "
                    "RSI=%s ST=%s CHoCH=%s BOS=%s EW=%s VWAP=%s Regime=%s",
                    confBear,wBear,sellScore,
                    (rsiValid&&confBear>=1)?"OK":"--",
                    (InpUseSuperTrend&&g_stValid&&!g_stBullish)?"OK":"--",
                    (g_choch.detected&&!g_choch.isBullish)?"OK":"--",
                    (g_bos.active&&!g_bos.isBullish)?"OK":"--",
                    (g_elliott.isValid&&g_elliott.currentWave==EW_WAVE_5_END)?"OK":"--",
                    (g_vwapValid&&bid>g_vwapValue)?"OK":"--",
                    EnumToString(currentRegime)));
            }
        }
    }
    if(bullDiv) {
        if(confBull==0)      buyScore=0.0;
        else if(confBull==1) buyScore=MathMin(0.25+wBull*0.3, 0.45);
        else if(confBull==2) buyScore=MathMin(0.50+wBull*0.4, 0.75);
        else                 buyScore=MathMin(0.65+wBull*0.4, 0.95);
        if(debugEhPermitido&&buyScore>0.40){
            static datetime lBuD=0; datetime cc=iTime(_Symbol,PERIOD_CURRENT,0);
            if(cc!=lBuD){lBuD=cc;
                Print(StringFormat("MACD_DIV BULLISH | conf=%d w=%.2f score=%.2f",
                    confBull,wBull,buyScore));
            }
        }
    }
}

//+------------------------------------------------------------------+
//| DetectVolumeImbalances — detecta gaps de volume (VI zones)       |
//| Volume Imbalance: candle com volume muito maior que média cria    |
//| zona de interesse institucional (suporte/resistência por volume)  |
//+------------------------------------------------------------------+
void DetectVolumeImbalances() {
    if(!InpUseVI) return;

    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    int copied = CopyRates(_Symbol, PERIOD_CURRENT, 1, 50, rates);
    if(copied < 5) return;

    // Calcular volume médio das últimas 20 barras fechadas
    long sumVol = 0;
    int avgCount = MathMin(20, copied);
    for(int i = 0; i < avgCount; i++) sumVol += rates[i].tick_volume;
    double avgVol = (avgCount > 0) ? (double)sumVol / avgCount : 1;

    double pt  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1]>0) ?
                  bufferATR[1] : pt * 50;

    // Varrer barras fechadas para identificar candles de alto volume
    for(int i = 1; i < MathMin(copied, 40); i++) {
        if(rates[i].tick_volume < avgVol * 2.0) continue; // só volume significativo (2× média)

        double candleBody = MathAbs(rates[i].close - rates[i].open);
        if(candleBody < pt * 5) continue; // candle doji = sem direcionalidade

        bool isBullishVI = (rates[i].close > rates[i].open);
        double viLow  = MathMin(rates[i].open, rates[i].close);
        double viHigh = MathMax(rates[i].open, rates[i].close);

        // Verificar se já existe uma VI zone nessa área
        bool exists = false;
        for(int j = 0; j < ArraySize(viZones); j++) {
            if(MathAbs(viZones[j].high - viHigh) < atr * 0.3 &&
               MathAbs(viZones[j].low  - viLow)  < atr * 0.3) {
                exists = true;
                break;
            }
        }
        if(exists) continue;

        // Adicionar nova VI zone
        int sz = ArraySize(viZones);
        ArrayResize(viZones, sz + 1);
        viZones[sz].high      = viHigh;
        viZones[sz].low       = viLow;
        viZones[sz].isBullish = isBullishVI;
        viZones[sz].time      = rates[i].time;
        viZones[sz].active    = true;
    }

    // [R18] Poda REAL das zonas antigas. Antes o código apenas marcava
    // active=false e nunca removia nada do array: viZones[] crescia a cada
    // candle, indefinidamente, e tanto GetVIScore quanto o fallback de DOM
    // percorriam a lista inteira a cada tick. Em sessão longa isso é vazamento
    // de memória e custo de CPU crescente.
    datetime cutoff = iTime(_Symbol, PERIOD_CURRENT, 200);
    int write = 0;
    for(int i = 0; i < ArraySize(viZones); i++) {
        if(viZones[i].time < cutoff) continue;      // expirada: descartada
        if(write != i) viZones[write] = viZones[i];
        write++;
    }
    ArrayResize(viZones, write);

    // Teto duro de memória: mantém apenas as InpVIMaxZones mais recentes.
    int excess = ArraySize(viZones) - InpVIMaxZones;
    if(excess > 0) {
        for(int i = 0; i < ArraySize(viZones) - excess; i++)
            viZones[i] = viZones[i + excess];
        ArrayResize(viZones, ArraySize(viZones) - excess);
    }
}

//+------------------------------------------------------------------+
//| GetMACDAccelerationScore                                         |
//| Detecta quando o histograma MACD está acelerando em uma direção  |
//| usando barras fechadas para evitar sinais de barra viva          |
//+------------------------------------------------------------------+
void GetMACDAccelerationScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!macdValid || ArraySize(bufferMACDHist) < 5) return;

    // FIX: usar barras fechadas — shift em 1
    // h0=[1]=última fechada, h1=[2], h2=[3], h3=[4]
    double h0 = bufferMACDHist[1];
    double h1 = bufferMACDHist[2];
    double h2 = bufferMACDHist[3];
    double h3 = bufferMACDHist[4];

    // Aceleração bullish
    bool recentCrossBull = (h1 <= 0 && h0 > 0);
    bool accelBull       = (h0 > h1 && h1 > h2 && h2 > h3);
    bool momVirandoBull  = (h0 > 0 && h0 > h1 && h0 > h2);

    // Aceleração bearish
    bool recentCrossBear = (h1 >= 0 && h0 < 0);
    bool accelBear       = (h0 < h1 && h1 < h2 && h2 < h3);
    bool momVirandoBear  = (h0 < 0 && h0 < h1 && h0 < h2);

    // RSI confirm — usar barra fechada [1]
    double rsi = (rsiValid && ArraySize(bufferRSI)>1) ? bufferRSI[1] : 50.0;
    bool rsiOkBull = (rsi >= 40.0 && rsi <= 70.0);
    bool rsiOkBear = (rsi >= 30.0 && rsi <= 60.0);

    if(recentCrossBull && rsiOkBull) { buyScore  = 0.90; return; }
    if(accelBull && h0 > 0 && rsiOkBull) { buyScore  = 0.75; return; }
    if(momVirandoBull && rsiOkBull)  { buyScore  = 0.60; return; }

    if(recentCrossBear && rsiOkBear) { sellScore = 0.90; return; }
    if(accelBear && h0 < 0 && rsiOkBear) { sellScore = 0.75; return; }
    if(momVirandoBear && rsiOkBear)  { sellScore = 0.60; return; }
}

//+------------------------------------------------------------------+
//| [R38] GetMACDStandardScore                                       |
//| Recorte clássico do MACD 12-26-9: cruzamento da linha de sinal   |
//| escalado pela posição em relação ao zero, com fallbacks de       |
//| histograma acelerando e de tendência já estabelecida.            |
//| Era o corpo do componente "MACD" (item 3) de                     |
//| CalculateIndicatorScores; virou função para que a composta       |
//| possa combiná-lo com os demais recortes num voto só.             |
//+------------------------------------------------------------------+
void GetMACDStandardScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!macdValid || ArraySize(bufferMACD) <= 1 || ArraySize(bufferMACDSignal) <= 1)
        return;

    double histMin = (atrValid && ArraySize(bufferATR) > 1 && bufferATR[1] > 0)
                     ? bufferATR[1] * 0.02
                     : 0.5;

    // --- Crossover ---
    // FALHA CRITICA IDENTIFICADA: crossover buy com MACD=-0.989, Signal=-1.492
    // gerava score 1.0. "Menos bearish" NAO é bullish — o score é escalado
    // pela posicao do MACD em relacao ao zero.
    bool crossBull = (bufferMACD[0] > bufferMACDSignal[0] && bufferMACD[1] <= bufferMACDSignal[1]);
    bool crossBear = (bufferMACD[0] < bufferMACDSignal[0] && bufferMACD[1] >= bufferMACDSignal[1]);

    if(crossBull) {
        // Crossover acima do zero    → score 1.0 (forte, momentum confirmado)
        // Crossover proximo do zero  → score 0.65 (moderado, recuperacao)
        // Crossover em zona negativa → score 0.30 (fraco, "menos bearish" apenas)
        double macdLevel = bufferMACD[1]; // nivel na barra do crossover
        if(macdLevel > histMin)          buyScore = 1.00;  // acima zero
        else if(macdLevel > -histMin)    buyScore = 0.65;  // perto zero
        else                             buyScore = 0.30;  // zona negativa
        return;
    }
    if(crossBear) {
        double macdLevel = bufferMACD[1];
        if(macdLevel < -histMin)         sellScore = 1.00; // abaixo zero
        else if(macdLevel < histMin)     sellScore = 0.65; // perto zero
        else                             sellScore = 0.30; // zona positiva
        return;
    }

    // --- Score parcial: histograma acelerando SEM crossover ---
    // Exige que o MACD ja esteja do lado certo do zero
    if(ArraySize(bufferMACDHist) <= 2) return;

    bool histBullish = bufferMACDHist[1] >  histMin &&
                       bufferMACDHist[1] > bufferMACDHist[2] &&
                       bufferMACD[1] > 0;
    bool histBearish = bufferMACDHist[1] < -histMin &&
                       bufferMACDHist[1] < bufferMACDHist[2] &&
                       bufferMACD[1] < 0;
    if(histBullish) buyScore  = 0.5;
    if(histBearish) sellScore = 0.5;

    // --- Score de tendência estabelecida ---
    // Quando MACD está há múltiplas barras do mesmo lado do zero sem novo
    // crossover — tendência em curso, pontuar moderadamente. Resolve o bug
    // onde o MACD ficava 0/0 em tendências já estabelecidas.
    if(buyScore == 0 && sellScore == 0 && ArraySize(bufferMACD) > 3) {
        bool persistBear = bufferMACD[1] < 0 && bufferMACD[2] < 0 &&
                           bufferMACD[1] < bufferMACDSignal[1]; // ainda abaixo do signal
        bool persistBull = bufferMACD[1] > 0 && bufferMACD[2] > 0 &&
                           bufferMACD[1] > bufferMACDSignal[1];
        // Score proporcional à força: quanto mais afastado do zero, mais forte
        double macdStrength = (atrValid && ArraySize(bufferATR) > 1 && bufferATR[1] > 0) ?
                              MathMin(MathAbs(bufferMACD[1]) / (bufferATR[1] * 0.05), 1.0) : 0.35;
        // Score reduzido: tendência confirmada mas sem nova aceleração
        if(persistBear) sellScore = MathMax(0.30, MathMin(macdStrength * 0.5, 0.55));
        if(persistBull) buyScore  = MathMax(0.30, MathMin(macdStrength * 0.5, 0.55));
    }
}

//+------------------------------------------------------------------+
//| [R38] GetMACDZeroCrossScore                                      |
//| Recorte do cruzamento da linha zero, com janela de 4 barras e    |
//| score decrescente pela idade do cruzamento. Era o componente     |
//| "MACD_ZC" (item 35) de CalculateIndicatorScores.                 |
//+------------------------------------------------------------------+
void GetMACDZeroCrossScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!macdValid || ArraySize(bufferMACD) <= 5 || ArraySize(bufferMACDHist) <= 2)
        return;

    double histZC    = bufferMACDHist[1];
    double atrZC     = (atrValid && ArraySize(bufferATR) > 1 && bufferATR[1] > 0) ?
                        bufferATR[1] : 1.0;
    double histMinZC = atrZC * 0.03;

    // Janela de 4 barras com score decrescente por idade: um cruzamento de
    // zero recente vale mais que um de quatro barras atrás.
    bool zcBull1 = (bufferMACD[2] <= 0 && bufferMACD[1] > 0); // 1 barra atrás
    bool zcBull2 = (ArraySize(bufferMACD) > 3) && (bufferMACD[3] <= 0 && bufferMACD[2] > 0);
    bool zcBull3 = (ArraySize(bufferMACD) > 4) && (bufferMACD[4] <= 0 && bufferMACD[3] > 0);
    bool zcBull4 = (ArraySize(bufferMACD) > 5) && (bufferMACD[5] <= 0 && bufferMACD[4] > 0);

    bool zcBear1 = (bufferMACD[2] >= 0 && bufferMACD[1] < 0);
    bool zcBear2 = (ArraySize(bufferMACD) > 3) && (bufferMACD[3] >= 0 && bufferMACD[2] < 0);
    bool zcBear3 = (ArraySize(bufferMACD) > 4) && (bufferMACD[4] >= 0 && bufferMACD[3] < 0);
    bool zcBear4 = (ArraySize(bufferMACD) > 5) && (bufferMACD[5] >= 0 && bufferMACD[4] < 0);

    double ageMultBull = 1.0;
    bool   anyZCBull   = false;
    if(zcBull1)                     { ageMultBull = 1.00; anyZCBull = true; }
    else if(zcBull2)                { ageMultBull = 0.85; anyZCBull = true; }
    else if(zcBull3)                { ageMultBull = 0.70; anyZCBull = true; }
    else if(zcBull4 && histZC > 0)  { ageMultBull = 0.55; anyZCBull = true; } // só se hist ainda positivo

    double ageMultBear = 1.0;
    bool   anyZCBear   = false;
    if(zcBear1)                     { ageMultBear = 1.00; anyZCBear = true; }
    else if(zcBear2)                { ageMultBear = 0.85; anyZCBear = true; }
    else if(zcBear3)                { ageMultBear = 0.70; anyZCBear = true; }
    else if(zcBear4 && histZC < 0)  { ageMultBear = 0.55; anyZCBear = true; }

    if(anyZCBull && histZC > histMinZC) {
        double ratio = MathMin(MathAbs(histZC) / (atrZC * 0.20), 1.0);
        buyScore = (0.65 + ratio * 0.30) * ageMultBull;
    }
    if(anyZCBear && histZC < -histMinZC) {
        double ratio = MathMin(MathAbs(histZC) / (atrZC * 0.20), 1.0);
        sellScore = (0.65 + ratio * 0.30) * ageMultBear;
    }
}

//+------------------------------------------------------------------+
//| [R38] GetMACDCompositeScore                                      |
//|                                                                  |
//| POR QUE ESTA FUNÇÃO EXISTE                                       |
//| A v3.2.3 tinha SEIS componentes de voto lendo o MACD: "MACD"(8), |
//| "MACD_FAST"(6), "MACD_ACCEL"(12), "MACD_DIVERGENCE"(14),         |
//| "MACD_ZC"(16) e "MACD_VWAP_PB"(18) — 74 de 487 pontos de peso    |
//| total, 15,2% do voto. Cinco deles leem a mesma diferença de duas |
//| EMAs; três leem literalmente o mesmo bufferMACDHist em recortes  |
//| diferentes do mesmo movimento.                                   |
//|                                                                  |
//| Isso NÃO é confluência, é a mesma opinião contada várias vezes:  |
//| quando o MACD vira, os três disparam juntos por construção. O    |
//| efeito colateral era inflar o bloco de tendência do score        |
//| ponderado, o que ajudou a empurrar o gapThreshold da decisão até |
//| 2,5 para o robô conseguir operar.                                |
//|                                                                  |
//| Esta função mantém os quatro recortes de ESTADO do MACD          |
//| (clássico, fast 3-10-16, aceleração do histograma e cruzamento   |
//| de zero) mas devolve UM voto. MACD_DIVERGENCE segue separado de  |
//| propósito: ele mede desacordo entre preço e indicador, não o     |
//| estado do indicador — é informação genuinamente diferente.       |
//|                                                                  |
//| COMBINAÇÃO: o lado recebe o maior score entre os recortes, com   |
//| um bônus pequeno de concordância (0.85x com um recorte ativo até |
//| 1.00x com os quatro). Assim a capacidade de detecção é           |
//| preservada — qualquer recorte sozinho ainda gera voto — sem que  |
//| a concordância entre leituras redundantes multiplique o peso.    |
//+------------------------------------------------------------------+
void GetMACDCompositeScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    // Escalares, não um array: o MQL5 não aceita elemento de array como
    // argumento de parâmetro por referência (`double &`).
    double bStd = 0.0, sStd = 0.0;   // recorte 1 — MACD clássico 12-26-9
    double bFst = 0.0, sFst = 0.0;   // recorte 2 — MACD Fast 3-10-16
    double bAcc = 0.0, sAcc = 0.0;   // recorte 3 — aceleração do histograma
    double bZC  = 0.0, sZC  = 0.0;   // recorte 4 — cruzamento da linha zero

    // Recorte 1 — cruzamento da linha de sinal, escalado pela posição vs zero.
    GetMACDStandardScore(bStd, sStd);

    // Recorte 2 — mesma construção, períodos mais curtos (Linda Raschke).
    // Precisa do buffer próprio atualizado.
    if(handleMACDFast != INVALID_HANDLE) {
        UpdateMACDFastBuffer();
        GetMACDFastScore(bFst, sFst);
    }

    // Recorte 3 — entrada mais precoce que o cruzamento.
    GetMACDAccelerationScore(bAcc, sAcc);

    // Recorte 4 — cruzamento da linha zero, com decaimento por idade.
    GetMACDZeroCrossScore(bZC, sZC);

    double b[4]; b[0] = bStd; b[1] = bFst; b[2] = bAcc; b[3] = bZC;
    double s[4]; s[0] = sStd; s[1] = sFst; s[2] = sAcc; s[3] = sZC;

    double bestBuy = 0.0, bestSell = 0.0;
    int    agreeBuy = 0,  agreeSell = 0;
    for(int i = 0; i < 4; i++) {
        if(b[i] > 0.0) { agreeBuy++;  if(b[i] > bestBuy)  bestBuy  = b[i]; }
        if(s[i] > 0.0) { agreeSell++; if(s[i] > bestSell) bestSell = s[i]; }
    }

    // Bônus de concordância limitado: 1 recorte = 0.85x, 4 recortes = 1.00x.
    // O teto de 1.0 é o mesmo dos demais componentes do score ponderado.
    if(agreeBuy  > 0) buyScore  = MathMin(bestBuy  * (0.85 + 0.05 * (double)(agreeBuy  - 1)), 1.0);
    if(agreeSell > 0) sellScore = MathMin(bestSell * (0.85 + 0.05 * (double)(agreeSell - 1)), 1.0);

    if(debugEhPermitido && (buyScore > 0 || sellScore > 0))
        Print(StringFormat("MACD_COMP | std=%.2f/%.2f fast=%.2f/%.2f accel=%.2f/%.2f zc=%.2f/%.2f"
                           " -> B=%.2f(%d) S=%.2f(%d)",
                           bStd, sStd, bFst, sFst, bAcc, sAcc, bZC, sZC,
                           buyScore, agreeBuy, sellScore, agreeSell));
}

void GetVIScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;
    if(!InpUseVI) return;

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    // [R37] ATR mantido em unidades de PREÇO. Antes era dividido por point
    // (convertido para pontos) e logo abaixo comparado contra
    // MathAbs(bid - viZones[i].high), que está em preço — a razão saía
    // 100x a 100.000x menor que o real e "nearTop/nearBot" nunca era
    // verdadeiro fora de uma coincidência exata.
    double pointVI = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double atr = (atrValid && ArraySize(bufferATR) > 1 && bufferATR[1] > 0) ?
                 bufferATR[1] : pointVI * 60.0;
    if(atr <= 0) return;

    // FIX VI: filtro de alinhamento com tendência
    // Zonas VI bullish em downtrend forte são frequentemente violadas, não respeitadas
    // Zonas VI bearish em uptrend forte são frequentemente ignoradas
    // Usar regime + DI para determinar qual direção de VI pontuar
    bool blockVIBuy  = (currentRegime == REGIME_TRENDING_DOWN);
    bool blockVISell = (currentRegime == REGIME_TRENDING_UP);

    // Reforçar bloqueio quando DI confirma
    if(adxValid && ArraySize(bufferADXPlus)>1 && ArraySize(bufferADXMinus)>1) {
        double diDiffVI = bufferADXMinus[1] - bufferADXPlus[1];
        if(diDiffVI > 8.0)  blockVIBuy  = true; // DI- dominante = não comprar em VI
        if(diDiffVI < -8.0) blockVISell = true; // DI+ dominante = não vender em VI
    }

    // Multiplicador: em ranging, VI tem força total; em tendência, força reduzida
    double buyMult  = blockVIBuy  ? 0.0 : (currentRegime==REGIME_RANGING ? 1.0 : 0.6);
    double sellMult = blockVISell ? 0.0 : (currentRegime==REGIME_RANGING ? 1.0 : 0.6);

    for(int i = 0; i < ArraySize(viZones); i++) {
        if(!viZones[i].active) continue;

        bool nearTop = (MathAbs(bid - viZones[i].high) / atr <= 0.3);
        bool nearBot = (MathAbs(bid - viZones[i].low)  / atr <= 0.3);
        bool inside  = (bid >= viZones[i].low && bid <= viZones[i].high);

        if(viZones[i].isBullish) {
            if((inside || nearBot) && buyMult > 0)
                buyScore  = MathMax(buyScore,  0.8 * buyMult);
            else if(nearTop && buyMult > 0)
                buyScore  = MathMax(buyScore,  0.5 * buyMult);
        } else {
            if((inside || nearTop) && sellMult > 0)
                sellScore = MathMax(sellScore, 0.8 * sellMult);
            else if(nearBot && sellMult > 0)
                sellScore = MathMax(sellScore, 0.5 * sellMult);
        }
    }
}

//+------------------------------------------------------------------+
//| [R19] DetectBPRZones() REMOVIDA                                  |
//| Preenchia bprZones[] a cada candle (janela deslizante de 3-8      |
//| velas em consolidação), mas GetBPRScore() nunca lia esse array —  |
//| ele trabalha sobre a sobreposição de dois FVGs opostos, que é a   |
//| definição canônica de Balanced Price Range. O detector era        |
//| trabalho puro desperdiçado a cada nova vela.                      |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| ICT: Score baseado em BPR                                       |
//+------------------------------------------------------------------+
void GetBPRScore(double &buyScore, double &sellScore) {
    buyScore  = 0.0;
    sellScore = 0.0;

    if(!InpUseBPR) return;
    if(ArraySize(fvgZones) < 2) return;

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double pt  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    // [R37] ATR em unidades de PREÇO (antes vinha em pontos e era comparado
    // contra diferenças de preço, tornando "nearZone" praticamente inatingível).
    double atr = (atrValid && ArraySize(bufferATR)>1 && bufferATR[1] > 0) ?
                 bufferATR[1] : pt * 60.0;
    if(atr <= 0) return;

    for(int i = 0; i < ArraySize(fvgZones); i++) {
        // FIX: usar state (não active) — FVG_STATE_NORMAL e FVG_STATE_TESTED são ativos
        if(fvgZones[i].state == FVG_STATE_MITIGATED) continue;

        for(int j = i+1; j < ArraySize(fvgZones); j++) {
            if(fvgZones[j].state == FVG_STATE_MITIGATED) continue;
            if(fvgZones[i].isBullish == fvgZones[j].isBullish) continue;

            double overlapHigh = MathMin(fvgZones[i].upper, fvgZones[j].upper);
            double overlapLow  = MathMax(fvgZones[i].lower, fvgZones[j].lower);
            if(overlapHigh <= overlapLow) continue;

            bool inside   = (bid >= overlapLow && bid <= overlapHigh);
            bool nearZone = (MathAbs(bid - overlapLow)  / atr <= 0.5 ||
                             MathAbs(bid - overlapHigh) / atr <= 0.5);

            if(inside || nearZone) {
                // FIX: usar formationTime (não time)
                bool bullishFVGNewer = fvgZones[i].isBullish ?
                    (fvgZones[i].formationTime > fvgZones[j].formationTime) :
                    (fvgZones[j].formationTime > fvgZones[i].formationTime);

                if(bullishFVGNewer)
                    sellScore = MathMax(sellScore, inside ? 0.85 : 0.65);
                else
                    buyScore  = MathMax(buyScore,  inside ? 0.85 : 0.65);
            }
        }
    }
}

//+------------------------------------------------------------------+
//| ICT: Retorna CE Level (50% do FVG) para um FVG dado             |
//+------------------------------------------------------------------+
double GetCELevel(int fvgIndex) {
    if(fvgIndex < 0 || fvgIndex >= ArraySize(fvgZones)) return 0.0;
    return (fvgZones[fvgIndex].upper + fvgZones[fvgIndex].lower) / 2.0;
}

//+------------------------------------------------------------------+
//| MONITOR DE REVERSÃO POR INDICADORES                              |
//| Fecha posição em lucro se indicadores confirmam reversão        |
//+------------------------------------------------------------------+
void CheckIndicatorReversal() {
    if(!adxValid || ArraySize(bufferADX) < 3 ||
       ArraySize(bufferADXPlus) < 3 || ArraySize(bufferADXMinus) < 3) return;

    double adxNow  = bufferADX[0];
    double adxPrev = bufferADX[1];
    double diP0    = bufferADXPlus[0];
    double diM0    = bufferADXMinus[0];
    double diP1    = bufferADXPlus[1];
    double diM1    = bufferADXMinus[1];
    double pt      = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

    // RSI
    double rsi = 50.0;
    bool   rsiOk = false;
    if(rsiValid && ArraySize(bufferRSI) > 0) {
        rsi   = bufferRSI[0];
        rsiOk = true;
    }

    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        if(!positionInfo.SelectByIndex(i)) continue;
        if(positionInfo.Symbol() != _Symbol ||
           positionInfo.Magic()  != InpMagicNumber) continue;

        double profit      = positionInfo.Profit() + positionInfo.Swap();
        double openPrice   = positionInfo.PriceOpen();
        double currentPx   = positionInfo.PriceCurrent();
        long   posType     = positionInfo.PositionType();
        ulong  ticket      = positionInfo.Ticket();

        // Exigir lucro mínimo para fechar por reversão de indicador
        double profitPts = (posType == POSITION_TYPE_BUY) ?
                           (currentPx - openPrice) / pt :
                           (openPrice - currentPx) / pt;

        double atr = (atrValid && ArraySize(bufferATR) > 0 && bufferATR[0] > 0) ?
                     bufferATR[0] / pt : 60.0;

        // Mínimo = 30pts ou 0.5×ATR
        double minPts = MathMax(30.0, atr * 0.5);
        if(profitPts < minPts) continue;

        // ── Sinais de reversão ──────────────────────────────────────
        int reversalScore = 0;
        string reasons = "";

        if(posType == POSITION_TYPE_BUY) {
            // DI cross: DI- cruza acima do DI+ (bearish)
            bool diCross = (diM1 < diP1 && diM0 > diP0);
            if(diCross) { reversalScore += 2; reasons += "DI_CROSS_BEAR;"; }

            // ADX caindo com DI- dominante
            bool adxFall  = (adxNow < adxPrev - 2.0) && (diM0 > diP0);
            if(adxFall)  { reversalScore += 1; reasons += "ADX_FALL_BEAR;"; }

            // RSI virou bearish (cruzou abaixo de 50 vindo de cima)
            if(rsiOk) {
                double rsiPrev1 = (ArraySize(bufferRSI) > 1) ? bufferRSI[1] : rsi;
                bool rsiFlip = (rsiPrev1 >= 50.0 && rsi < 48.0);
                if(rsiFlip) { reversalScore += 1; reasons += "RSI_FLIP_BEAR;"; }
            }

            // DI ratio: DI- agora > 1.5× DI+
            bool diRatioBear = (diP0 > 0 && diM0 / diP0 >= 1.5);
            if(diRatioBear) { reversalScore += 1; reasons += "DI_RATIO_BEAR;"; }

        } else { // SELL
            // DI cross: DI+ cruza acima do DI- (bullish)
            bool diCross = (diP1 < diM1 && diP0 > diM0);
            if(diCross) { reversalScore += 2; reasons += "DI_CROSS_BULL;"; }

            // ADX caindo com DI+ dominante
            bool adxFall = (adxNow < adxPrev - 2.0) && (diP0 > diM0);
            if(adxFall)  { reversalScore += 1; reasons += "ADX_FALL_BULL;"; }

            // RSI virou bullish (cruzou acima de 50 vindo de baixo)
            if(rsiOk) {
                double rsiPrev1 = (ArraySize(bufferRSI) > 1) ? bufferRSI[1] : rsi;
                bool rsiFlip = (rsiPrev1 <= 50.0 && rsi > 52.0);
                if(rsiFlip) { reversalScore += 1; reasons += "RSI_FLIP_BULL;"; }
            }

            // DI ratio: DI+ agora > 1.5× DI-
            bool diRatioBull = (diM0 > 0 && diP0 / diM0 >= 1.5);
            if(diRatioBull) { reversalScore += 1; reasons += "DI_RATIO_BULL;"; }
        }

        // Threshold: ≥ 3 sinais = fecha
        if(reversalScore >= 3) {
            if(trade.PositionClose(ticket)) {
                Print("INDICATOR_REVERSAL: Pos fechada em lucro | Ticket=", ticket,
                      " | Score=", reversalScore, "/5",
                      " | Pts=",   DoubleToString(profitPts, 1),
                      " | Lucro=", DoubleToString(profit, 2),
                      " | ", reasons);
            }
        } else if(reversalScore >= 2 && debugEhPermitido) {
            static datetime lastWarnTime = 0;
            if(TimeCurrent() - lastWarnTime > 300) {
                lastWarnTime = TimeCurrent();
                Print("INDICATOR_REVERSAL (aviso, score=", reversalScore,
                      "): ", reasons, " | Ticket=", ticket);
            }
        }
    }
}


//+------------------------------------------------------------------+
void ManageOpenPositions() {
    static datetime lastSignalCandle = 0;
    datetime currentCandle = iTime(_Symbol, PERIOD_CURRENT, 0);
    bool isNewCandle = (currentCandle != lastSignalCandle);

    SignalData oppositeSignal;
    oppositeSignal.signal         = SIGNAL_NONE;
    oppositeSignal.confidence     = 0.0;
    oppositeSignal.confidenceBase = 0.0;
    oppositeSignal.confluence     = 0;

    if(isNewCandle) {
        lastSignalCandle = currentCandle;
        oppositeSignal = GenerateWeightedSignal(true);

        if(g_reversal.state == REVERSAL_WAITING ||
           g_reversal.state == REVERSAL_PEAK) {
            UpdateReversalConfirmation();
        }
    }

    bool localTrendStrong =
        adxValid && ArraySize(bufferADX) > 0 &&
        bufferADX[0] >= (double)InpADXMinStrength * 1.4;

    // Partial TP: executar UMA VEZ por vela, antes do loop de trailing/gestão
    // (fora do loop para não chamar N vezes para N posições)
    if(InpUsePartialTP && isNewCandle)
        CheckPartialTP();

    // [R13] CheckIndicatorReversal() era chamada DENTRO do loop abaixo. Como ela
    // própria percorre PositionsTotal() e FECHA posições, o custo virava O(N²) e,
    // pior, o fechamento invalidava o SelectByIndex(i) do loop externo: posições
    // podiam ser puladas ou reprocessadas no mesmo tick. Agora roda uma única vez,
    // antes do loop — mesmo tratamento já dado a CheckValueBasedStopLoss().
    CheckIndicatorReversal();

    // [R22] Coleta os tickets ANTES de iterar. O loop original misturava
    // positionInfo.SelectByIndex(i) com PositionSelectByTicket(), que troca a
    // posição corrente do contexto global e afetava os PositionGetInteger()
    // seguintes; além disso, fechar uma posição no meio da iteração deslocava os
    // índices. Trabalhar sobre um snapshot de tickets elimina os dois problemas.
    ulong  manageTickets[];
    ArrayResize(manageTickets, 0);
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        ulong t = PositionGetTicket(i);
        if(t == 0) continue;
        if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
        if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
        int n = ArraySize(manageTickets);
        ArrayResize(manageTickets, n + 1);
        manageTickets[n] = t;
    }

    for(int i = 0; i < ArraySize(manageTickets); i++) {
        ulong ticket = manageTickets[i];
        // A posição pode ter sido fechada por CheckIndicatorReversal, pelo
        // trailing ou pelo próprio broker desde a coleta do snapshot.
        if(!PositionSelectByTicket(ticket)) continue;

        double profit       = PositionGetDouble(POSITION_PROFIT) +
                              PositionGetDouble(POSITION_SWAP);
        double openPrice    = PositionGetDouble(POSITION_PRICE_OPEN);
        double currentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
        long   posType      = PositionGetInteger(POSITION_TYPE);
        double sl           = PositionGetDouble(POSITION_SL);
        datetime openTime   = (datetime)PositionGetInteger(POSITION_TIME);

        // Trailing stop (respeita BE definido pelo partial TP)
        if(InpUseTrailingStop)
            ApplyTrailingStop(ticket, posType, openPrice, currentPrice, sl);
        if(InpUseParabolicSAR)
            ApplyTrailingStopSAR(ticket, posType, currentPrice);
        if(InpUseChandelierExit)
            ApplyChandelierExit(ticket, posType);

        // Os handlers acima podem ter modificado ou fechado a posição.
        if(!PositionSelectByTicket(ticket)) continue;

        double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
        double profitPoints = (posType == POSITION_TYPE_BUY) ?
                               (currentPrice - openPrice) / point :
                               (openPrice - currentPrice) / point;

        int secondsSinceOpen = (int)(TimeCurrent() - openTime);
        int minSecondsToHold = 600;

        // Detecção de reversão parabólica
        if(isNewCandle && g_reversal.state == REVERSAL_NONE && profitPoints > 0) {
            if(DetectReversalPeak(posType)) {
                if(trade.PositionClose(ticket)) {
                    Print("REVERSAL: Posição fechada no extremo | Ticket=", ticket,
                          " | Lucro=", DoubleToString(profit, 2),
                          " | Pts=",   DoubleToString(profitPoints, 1));
                }
                continue;
            }
        }

        double atr = (atrValid && ArraySize(bufferATR)>0 && bufferATR[0]>0) ?
                      bufferATR[0] / point : 60.0;

        double minProfitPoints;
        if(localTrendStrong) {
            minProfitPoints = MathMax(40.0, MathMin(atr * 2.0, 150.0));
        } else {
            minProfitPoints = 30.0;
        }

        if(profitPoints >= minProfitPoints       &&
           secondsSinceOpen >= minSecondsToHold  &&
           oppositeSignal.signal != SIGNAL_NONE  &&
           oppositeSignal.confluence >= InpMinConfluence) {

            bool closeByBuy  = (posType == POSITION_TYPE_BUY  &&
                                oppositeSignal.signal == SIGNAL_SELL);
            bool closeBySell = (posType == POSITION_TYPE_SELL &&
                                oppositeSignal.signal == SIGNAL_BUY);

            // FIX #9: Não fechar se a reversão confirmada contradiz o fechamento
            bool reversalContradict = false;
            if(g_reversal.state == REVERSAL_CONFIRMED) {
                reversalContradict =
                    (closeByBuy  && g_reversal.reversalDirection == SIGNAL_BUY)  ||
                    (closeBySell && g_reversal.reversalDirection == SIGNAL_SELL);
            }

            if((closeByBuy || closeBySell) && !reversalContradict) {
                if(trade.PositionClose(ticket)) {
                    Print("Fechado por sinal oposto | Ticket=", ticket,
                          " | Lucro=", DoubleToString(profit, 2),
                          " | Pts=",   DoubleToString(profitPoints, 1));
                }
            } else if(reversalContradict && debugEhPermitido) {
                static datetime lastRevLog = 0;
                if(TimeCurrent() - lastRevLog > 30) {
                    lastRevLog = TimeCurrent();
                    Print("REVERSAL protege posição: não fechar | ReversalDir=",
                          EnumToString(g_reversal.reversalDirection));
                }
            }
        } else if(oppositeSignal.signal != SIGNAL_NONE &&
                  (profitPoints < minProfitPoints || secondsSinceOpen < minSecondsToHold)) {
            if(debugEhPermitido) {
                static datetime lastHoldLog = 0;
                if(TimeCurrent() - lastHoldLog > 30) {
                    lastHoldLog = TimeCurrent();
                    Print("Mantendo posição | Pts=", DoubleToString(profitPoints,1),
                          " (min:", DoubleToString(minProfitPoints,0), ")",
                          " | Tempo=", IntegerToString(secondsSinceOpen/60), "min");
                }
            }
        }
    }

    // Varre todas as posições uma única vez, evitando O(N²) e reentrância.
    CheckValueBasedStopLoss();
}

//+------------------------------------------------------------------+
//| CALCULAR SUPORTE E RESISTÊNCIA                                   |
//+------------------------------------------------------------------+
void CalculateSupportResistance() {
    ArrayFree(srLevels);

    MqlRates rates[];
    ArraySetAsSeries(rates, true);

    ENUM_TIMEFRAMES srTF = GetMTFPeriod();

    int copied = CopyRates(_Symbol, srTF, 0, InpSRLookback, rates);
    if(copied <= 0) {
        copied = CopyRates(_Symbol, PERIOD_H1, 0, InpSRLookback, rates);
        if(copied <= 0) return;
        srTF = PERIOD_H1;
    }

    if(debugEhPermitido)
        Print("SR calculado no TF: ", EnumToString(srTF),
              " | Barras: ", copied);

    for(int i = 2; i < copied - 2; i++) {
        if(rates[i].high > rates[i-1].high && rates[i].high > rates[i-2].high &&
           rates[i].high > rates[i+1].high && rates[i].high > rates[i+2].high) {
            AddSRLevel(rates[i].high, true, i);
        }
        if(rates[i].low < rates[i-1].low && rates[i].low < rates[i-2].low &&
           rates[i].low < rates[i+1].low && rates[i].low < rates[i+2].low) {
            AddSRLevel(rates[i].low, false, i);
        }
    }

    SortSRLevels();
    CalculatePivotPoints();
    CalculateFibonacciLevels();
    SortSRLevels();

    // FIX #10: Aumentado de 15 para 30 para preservar pivot points e fibonacci
    if(ArraySize(srLevels) > 30)
        ArrayResize(srLevels, 30);
}

void UpdateBOSContext() {
    if(!InpUseMarketStructure || ArraySize(swingPoints) < 2) return;
    if(!atrValid || ArraySize(bufferATR) == 0 || bufferATR[0] <= 0) return;

    double atr   = bufferATR[0];
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double minBreakout = atr * 0.1;

    double closedBar = iClose(_Symbol, PERIOD_CURRENT, 1);

    if(!g_bos.active) {
        // FIX 2: respeitar cooldown após expirar
        if(g_bosExpiredAt > 0) {
            int barsSinceExpiry = Bars(_Symbol, PERIOD_CURRENT,
                                      g_bosExpiredAt, TimeCurrent());
            if(barsSinceExpiry < BOS_COOLDOWN_BARS) return; // cooldown ativo
            g_bosExpiredAt = 0; // reset após cooldown
        }

        // Verificar novo BOS bullish
        for(int i = 0; i < ArraySize(swingPoints); i++) {
            if(!swingPoints[i].isHigh) continue;
            if(closedBar > swingPoints[i].price + minBreakout &&
               iClose(_Symbol, PERIOD_CURRENT, 1) > iOpen(_Symbol, PERIOD_CURRENT, 1)) {
                g_bos.active      = true;
                g_bos.isBullish   = true;
                g_bos.breakLevel  = swingPoints[i].price;
                g_bos.bosTime     = iTime(_Symbol, PERIOD_CURRENT, 1);
                g_bos.state       = 0;
                g_bos.barsWaiting = 0;
                // SL estrutural = último fundo abaixo do preço
                for(int j = 0; j < ArraySize(swingPoints); j++) {
                    if(!swingPoints[j].isHigh && swingPoints[j].price < g_bos.breakLevel) {
                        g_bos.structuralSL = swingPoints[j].price;
                        break;
                    }
                }
                if(debugEhPermitido)
                    Print("BOS BULLISH detectado | Nível=",
                          DoubleToString(g_bos.breakLevel, _Digits),
                          " SL estrutural=", DoubleToString(g_bos.structuralSL, _Digits));
                break;
            }
        }

        // Verificar novo BOS bearish
        if(!g_bos.active) {
            for(int i = 0; i < ArraySize(swingPoints); i++) {
                if(swingPoints[i].isHigh) continue;
                if(closedBar < swingPoints[i].price - minBreakout &&
                   iClose(_Symbol, PERIOD_CURRENT, 1) < iOpen(_Symbol, PERIOD_CURRENT, 1)) {
                    g_bos.active      = true;
                    g_bos.isBullish   = false;
                    g_bos.breakLevel  = swingPoints[i].price;
                    g_bos.bosTime     = iTime(_Symbol, PERIOD_CURRENT, 1);
                    g_bos.state       = 0;
                    g_bos.barsWaiting = 0;
                    for(int j = 0; j < ArraySize(swingPoints); j++) {
                        if(swingPoints[j].isHigh && swingPoints[j].price > g_bos.breakLevel) {
                            g_bos.structuralSL = swingPoints[j].price;
                            break;
                        }
                    }
                    if(debugEhPermitido)
                        Print("BOS BEARISH detectado | Nível=",
                              DoubleToString(g_bos.breakLevel, _Digits));
                    break;
                }
            }
        }
    } else {
        // Atualizar estado do BOS ativo
        g_bos.barsWaiting++;
        double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double zone = atr * 0.5;

        if(g_bos.state == 0) {
            // Aguardando pullback ao nível rompido
            if(MathAbs(bid - g_bos.breakLevel) <= zone)
                g_bos.state = 1;
        }

        if(g_bos.state == 1) {
            // Em pullback — aguardar rejeição confirmada
            bool rejectedBull = g_bos.isBullish  &&
                                iClose(_Symbol, PERIOD_CURRENT, 1) > g_bos.breakLevel &&
                                iLow(_Symbol,  PERIOD_CURRENT, 1) <= g_bos.breakLevel + zone;
            bool rejectedBear = !g_bos.isBullish &&
                                iClose(_Symbol, PERIOD_CURRENT, 1) < g_bos.breakLevel &&
                                iHigh(_Symbol, PERIOD_CURRENT, 1) >= g_bos.breakLevel - zone;

            if(rejectedBull || rejectedBear) {
                g_bos.state = 2; // CONFIRMADO: pullback + rejeição
                if(debugEhPermitido)
                    Print("BOS + PULLBACK CONFIRMADO | Dir=",
                          g_bos.isBullish ? "BULL" : "BEAR",
                          " | Nível=", DoubleToString(g_bos.breakLevel, _Digits));
            }
        }

        // Expirar após 20 barras + gravar cooldown
        if(g_bos.barsWaiting > 20) {
            if(debugEhPermitido)
                Print("BOS expirado após ", g_bos.barsWaiting, " barras sem confirmar");
            g_bos.active   = false;
            g_bos.state    = 0;
            g_bosExpiredAt = TimeCurrent(); // FIX 2: inicia cooldown
        }
    }
}

// ════════════════════════════════════════════════════════════════════
// MELHORIA: Pivot Points (InpUsePivotPoints existia sem implementação)
// Adicionar após CalculateSupportResistance
// ════════════════════════════════════════════════════════════════════

void CalculatePivotPoints() {
    if(!InpUsePivotPoints) return;

    MqlRates daily[];
    ArraySetAsSeries(daily, true);
    // Usar o dia anterior completo
    if(CopyRates(_Symbol, PERIOD_D1, 1, 1, daily) < 1) return;

    double H = daily[0].high;
    double L = daily[0].low;
    double C = daily[0].close;

    double pp = (H + L + C) / 3.0;
    double r1 = 2.0 * pp - L;
    double r2 = pp + (H - L);
    double r3 = H + 2.0 * (pp - L);
    double s1 = 2.0 * pp - H;
    double s2 = pp - (H - L);
    double s3 = L - 2.0 * (H - pp);

    // Adicionar como SR levels com força alta (pivot = nível muito respeitado)
    double levels[]   = { pp, r1, r2, r3, s1, s2, s3 };
    bool   isSRType[] = { false, true, true, true, false, false, false };
    // pp é neutro — usa como suporte se preço > pp, resistência se preço < pp
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    isSRType[0] = (bid < pp);  // pp como resistência se preço abaixo

    for(int i = 0; i < 7; i++) {
        if(levels[i] <= 0) continue;
        // Adicionar com strength 8 (pivot points são níveis fortes)
        int size = ArraySize(srLevels);
        ArrayResize(srLevels, size + 1);
        srLevels[size].price        = levels[i];
        srLevels[size].isResistance = isSRType[i];
        srLevels[size].touches      = 1;
        srLevels[size].strength     = 8;
        srLevels[size].lastTouch    = TimeCurrent();
    }

    if(debugEhPermitido)
        Print("Pivot Points | PP=", DoubleToString(pp, _Digits),
              " R1=", DoubleToString(r1, _Digits),
              " S1=", DoubleToString(s1, _Digits));
}

// ════════════════════════════════════════════════════════════════════
// MELHORIA: Fibonacci Retracement (InpUseFibonacci existia sem código)
// Adicionar após CalculatePivotPoints
// ════════════════════════════════════════════════════════════════════

void CalculateFibonacciLevels() {
    if(!InpUseFibonacci) return;

    // Encontrar swing high e low no lookback configurado
    int lookback = InpSRLookback;
    double swingHigh = iHigh(_Symbol, PERIOD_CURRENT, 0);
    double swingLow  = iLow(_Symbol,  PERIOD_CURRENT, 0);
    int    highIdx   = 0;
    int    lowIdx    = 0;

    for(int i = 1; i < lookback; i++) {
        double h = iHigh(_Symbol, PERIOD_CURRENT, i);
        double l = iLow(_Symbol,  PERIOD_CURRENT, i);
        if(h > swingHigh) { swingHigh = h; highIdx = i; }
        if(l < swingLow)  { swingLow  = l; lowIdx  = i; }
    }

    double range = swingHigh - swingLow;
    if(range <= 0) return;

    // Determinar direção do movimento (retração bullish ou bearish)
    bool trendUp = (highIdx > lowIdx);  // low veio antes do high → uptrend

    // Níveis de Fibonacci: 23.6%, 38.2%, 50%, 61.8%, 78.6%
    double fibRatios[]    = { 0.236, 0.382, 0.500, 0.618, 0.786 };
    int    fibStrengths[] = { 5,     7,     6,     8,     7     };
    // 61.8% (Golden ratio) tem força 8 — o nível mais respeitado

    for(int i = 0; i < 5; i++) {
        double fibLevel;
        bool   isResistance;

        if(trendUp) {
            // Retração de alta: níveis são suportes potenciais
            fibLevel    = swingHigh - range * fibRatios[i];
            isResistance = false;  // suporte durante pullback
        } else {
            // Retração de baixa: níveis são resistências potenciais
            fibLevel    = swingLow + range * fibRatios[i];
            isResistance = true;  // resistência durante pullback
        }

        // Adicionar como SR level
        int size = ArraySize(srLevels);
        ArrayResize(srLevels, size + 1);
        srLevels[size].price        = fibLevel;
        srLevels[size].isResistance = isResistance;
        srLevels[size].touches      = 1;
        srLevels[size].strength     = fibStrengths[i];
        srLevels[size].lastTouch    = TimeCurrent();
    }

    if(debugEhPermitido)
        Print("Fibonacci | High=", DoubleToString(swingHigh, _Digits),
              " Low=", DoubleToString(swingLow, _Digits),
              " Direção=", trendUp ? "UP" : "DOWN");
}

//+------------------------------------------------------------------+
//| ADICIONAR NÍVEL DE SUPORTE/RESISTÊNCIA                           |
//+------------------------------------------------------------------+
void AddSRLevel(double price, bool isResistance, int index) {
    double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double tolerance = (InpSRMinDistance * g_pipFactor) * point * 5;

    for(int i = 0; i < ArraySize(srLevels); i++) {
        if(MathAbs(srLevels[i].price - price) < tolerance) {
            srLevels[i].touches++;
            // [R31] Resultado limitado a 10. Sem o clamp, base * touches passava
            // facilmente de 10 e todos os testes do EA que qualificam um nível
            // como "forte" (strength >= 7, >= 8, >= 9) passavam a aceitar
            // qualquer nível com muitos toques, além de estourar a escala 0-10
            // usada por GetOrderBlockScore e pelos fallbacks de liquidez.
            double baseStrength = MathMax((100.0 - (double)index) / 10.0, 1.0);
            srLevels[i].strength  = (int)MathMin(baseStrength * srLevels[i].touches, 10.0);
            srLevels[i].lastTouch = TimeCurrent();
            return;
        }
    }

    int size = ArraySize(srLevels);
    ArrayResize(srLevels, size + 1);

    srLevels[size].price        = price;
    srLevels[size].isResistance = isResistance;
    srLevels[size].touches      = 1;
    // [R31] Também limitado a 10 para manter a escala consistente.
    srLevels[size].strength     = (int)MathMin(
                                      MathMax((100.0 - (double)index) / 10.0, 1.0), 10.0);
    srLevels[size].lastTouch    = TimeCurrent();
}


//+------------------------------------------------------------------+
//| ORDENAR NÍVEIS DE SUPORTE/RESISTÊNCIA                            |
//+------------------------------------------------------------------+
void SortSRLevels() {
    int size = ArraySize(srLevels);

    for(int i = 0; i < size - 1; i++) {
        for(int j = i + 1; j < size; j++) {
            if(srLevels[j].strength > srLevels[i].strength) {
                SRLevel temp = srLevels[i];
                srLevels[i] = srLevels[j];
                srLevels[j] = temp;
            }
        }
    }
}

void SaveSingleNetwork(NeuralNetwork &net, string filename) {
    int handle = FileOpen(filename, FILE_WRITE | FILE_BIN);
    if(handle == INVALID_HANDLE) {
        if(debugEhPermitido) Print("Falha ao salvar modelo: ", filename);
        return;
    }

    // FIX #2: Cabeçalho de versão — versão 2 = 30 features
    int version      = 2;
    int featureCount = 30;
    FileWriteInteger(handle, version);
    FileWriteInteger(handle, featureCount);

    FileWriteInteger(handle, net.neurons);
    FileWriteInteger(handle, net.samplesCollected);
    FileWriteDouble(handle,  net.accuracy);
    FileWriteDouble(handle,  net.winRate);
    FileWriteDouble(handle,  net.profitFactor);
    FileWriteDouble(handle,  net.outputBias);
    FileWriteInteger(handle, net.isTrained ? 1 : 0);
    FileWriteArray(handle, net.inputWeights);
    FileWriteArray(handle, net.hiddenWeights);
    FileWriteArray(handle, net.outputWeights);
    FileWriteArray(handle, net.hiddenBias);
    FileWriteArray(handle, net.hiddenBias2);
    FileClose(handle);

    if(debugEhPermitido)
        Print("Modelo salvo: ", filename,
              " | v", version,
              " | features=", featureCount,
              " | Amostras: ", net.samplesCollected,
              " | WinRate: ", DoubleToString(net.winRate * 100, 1), "%");
}

// Função auxiliar para carregar uma rede individual
bool LoadSingleNetwork(NeuralNetwork &net, string filename) {
    int handle = FileOpen(filename, FILE_READ | FILE_BIN);
    if(handle == INVALID_HANDLE) return false;

    // FIX #2: Ler e validar cabeçalho
    int version      = FileReadInteger(handle);
    int featureCount = FileReadInteger(handle);

    if(version < 2 || featureCount != 30) {
        FileClose(handle);
        Print("AVISO: Modelo obsoleto descartado (v=", version,
              " features=", featureCount, ") | Arquivo: ", filename,
              " | Reiniciando do zero.");
        return false;
    }

    net.neurons          = FileReadInteger(handle);
    net.samplesCollected = FileReadInteger(handle);
    net.accuracy         = FileReadDouble(handle);
    net.winRate          = FileReadDouble(handle);
    net.profitFactor     = FileReadDouble(handle);
    net.outputBias       = FileReadDouble(handle);
    net.isTrained        = (FileReadInteger(handle) == 1);

    int inputs = featureCount; // 30

    ArrayResize(net.inputWeights,          inputs * net.neurons);
    ArrayResize(net.hiddenWeights,         net.neurons * net.neurons);
    ArrayResize(net.outputWeights,         net.neurons);
    ArrayResize(net.hiddenBias,            net.neurons);
    ArrayResize(net.hiddenBias2,           net.neurons);
    ArrayResize(net.velocityInputWeights,  inputs * net.neurons);
    ArrayResize(net.velocityHiddenWeights, net.neurons * net.neurons);
    ArrayResize(net.velocityOutputWeights, net.neurons);
    ArrayResize(net.velocityBias,          net.neurons);
    ArrayResize(net.velocityBias1,         net.neurons); // FIX #4

    ArrayInitialize(net.velocityInputWeights,  0.0);
    ArrayInitialize(net.velocityHiddenWeights, 0.0);
    ArrayInitialize(net.velocityOutputWeights, 0.0);
    ArrayInitialize(net.velocityBias,          0.0);
    ArrayInitialize(net.velocityBias1,         0.0); // FIX #4

    FileReadArray(handle, net.inputWeights);
    FileReadArray(handle, net.hiddenWeights);
    FileReadArray(handle, net.outputWeights);
    FileReadArray(handle, net.hiddenBias);
    FileReadArray(handle, net.hiddenBias2);

    FileClose(handle);

    if(debugEhPermitido)
        Print("Modelo carregado: ", filename,
              " | v", version,
              " | features=", featureCount,
              " | Amostras: ", net.samplesCollected,
              " | Treinado: ", net.isTrained ? "Sim" : "Não",
              " | Neurônios: ", net.neurons);
    return true;
}

void SaveMLModel() {
    string safeSym = SafeSymbolName(_Symbol);
    SaveSingleNetwork(neuralNet1, "_ML_MODEL_" + safeSym + "_NET1.bin");
    SaveSingleNetwork(neuralNet2, "_ML_MODEL_" + safeSym + "_NET2.bin");
    SaveSingleNetwork(neuralNet3, "_ML_MODEL_" + safeSym + "_NET3.bin");
    Print("Ensemble ML salvo. Amostras: Net1=", neuralNet1.samplesCollected,
          " Net2=", neuralNet2.samplesCollected,
          " Net3=", neuralNet3.samplesCollected);
}

void LoadMLModel() {
    string safeSym = SafeSymbolName(_Symbol);
    bool loaded1 = LoadSingleNetwork(neuralNet1, "_ML_MODEL_" + safeSym + "_NET1.bin");
    bool loaded2 = LoadSingleNetwork(neuralNet2, "_ML_MODEL_" + safeSym + "_NET2.bin");
    bool loaded3 = LoadSingleNetwork(neuralNet3, "_ML_MODEL_" + safeSym + "_NET3.bin");
 
    if(!loaded1 && !loaded2 && !loaded3) {
        Print("Nenhum modelo ML encontrado. Iniciando treinamento do zero.");
    } else {
        Print("Ensemble ML carregado: Net1=", loaded1 ? "OK" : "NOVO",
              " Net2=", loaded2 ? "OK" : "NOVO",
              " Net3=", loaded3 ? "OK" : "NOVO");
    }
}

//+------------------------------------------------------------------+
//| VERIFICAR NOVO DIA                                               |
//+------------------------------------------------------------------+
void CheckNewDay() {
    MqlDateTime dt;
    TimeToStruct(TimeCurrent(), dt);

    datetime today = StringToTime(StringFormat("%04d.%02d.%02d", dt.year, dt.mon, dt.day));

    if(today != currentDay) {
        currentDay = today;
        ResetDailyStats();
        isDailyLimitReached = false;
        Print("Novo dia: ", TimeToString(today, TIME_DATE));
    }

    CheckDailyLimits();
}

//+------------------------------------------------------------------+
//| REINICIAR ESTATÍSTICAS DIÁRIAS                                   |
//+------------------------------------------------------------------+
void ResetDailyStats() {
    stats.totalTrades       = 0;
    stats.winTrades         = 0;
    stats.lossTrades        = 0;
    stats.dailyProfit       = 0.0;
    stats.consecutiveLosses = 0;
    stats.consecutiveWins   = 0;

    // Ao reconstruir o dia, reinicie os marcadores e repovoe-os a partir
    // do histórico selecionado. Isso evita reprocessar os mesmos deals.
    ArrayResize(g_processedDealTickets, 0);
    ArrayResize(g_completedPositionIds, 0);

    if(currentDay == 0) return;
    if(!HistorySelect(currentDay, TimeCurrent())) return;

    int total = HistoryDealsTotal();
    for(int i = 0; i < total; i++) {
        ulong ticket = HistoryDealGetTicket(i);
        if(ticket == 0) continue;
        if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;
        if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) continue;

        ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
        if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) continue;
        MarkDealProcessed(ticket);
        stats.dailyProfit += GetNetDealResult(ticket);

        ulong positionIdentifier = (ulong)HistoryDealGetInteger(ticket, DEAL_POSITION_ID);
        if(positionIdentifier == 0) {
            ApplyCompletedTradeStats(GetNetDealResult(ticket));
            continue;
        }
        if(IsPositionIdentifierOpen(positionIdentifier) ||
           IsPositionCycleProcessed(positionIdentifier)) continue;

        MarkPositionCycleProcessed(positionIdentifier);
        ApplyCompletedTradeStats(SumClosedPositionResult(positionIdentifier));
    }

}

//+------------------------------------------------------------------+
//| VERIFICAR LIMITES DIÁRIOS                                        |
//+------------------------------------------------------------------+
void CheckDailyLimits() {
    // [R28] stats.peakBalance era gravado uma única vez no OnInit e
    // stats.maxDrawdown nunca era escrito — os dois campos existiam na struct
    // mas ficavam congelados para sempre. Agora são mantidos de fato, com base
    // na EQUITY (que inclui as posições abertas), que é a medida correta de
    // drawdown.
    double equityNow = accountInfo.Equity();
    if(equityNow > stats.peakBalance) stats.peakBalance = equityNow;
    if(stats.peakBalance > 0.0) {
        double ddPct = (stats.peakBalance - equityNow) / stats.peakBalance * 100.0;
        if(ddPct > stats.maxDrawdown) {
            stats.maxDrawdown = ddPct;
            if(debugEhPermitido && ddPct > 1.0)
                Print("Novo drawdown máximo: ", DoubleToString(ddPct, 2), "%",
                      " | Pico=", DoubleToString(stats.peakBalance, 2),
                      " | Equity=", DoubleToString(equityNow, 2));
        }
    }

    if(isDailyLimitReached) return;

    if(stats.dailyProfit <= -InpDailyStopLossUSD) {
        isDailyLimitReached = true;
        string msg = StringFormat("🔴 STOP LOSS DIÁRIO: %s | Perda: $%.2f", _Symbol, -stats.dailyProfit);
        Print(msg);
        SendNotification(msg); // FIX #7: notificação push
        CloseAllPositions("Stop Loss Diário");
        return;
    }

    double balancePercent = (stats.dailyProfit / accountInfo.Balance()) * 100;
    if(balancePercent <= -InpDailyStopLossPercent) {
        isDailyLimitReached = true;
        string msg = StringFormat("🔴 STOP LOSS DIÁRIO %%: %s | %.2f%%", _Symbol, balancePercent);
        Print(msg);
        SendNotification(msg); // FIX #7: notificação push
        CloseAllPositions("Stop Loss Diário %");
        return;
    }

    if(stats.dailyProfit >= InpDailyTakeProfitUSD) {
        isDailyLimitReached = true;
        string msg = StringFormat("✅ TAKE PROFIT DIÁRIO: %s | Lucro: $%.2f", _Symbol, stats.dailyProfit);
        Print(msg);
        SendNotification(msg); // FIX #7: notificação push
    }
}
//+------------------------------------------------------------------+
//| FECHAR TODAS AS POSIÇÕES                                         |
//+------------------------------------------------------------------+
void CloseAllPositions(string reason) {
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        if(positionInfo.SelectByIndex(i)) {
            if(positionInfo.Symbol() == _Symbol && positionInfo.Magic() == InpMagicNumber) {
                trade.PositionClose(positionInfo.Ticket());
                Print("Posição fechada: ", reason);
            }
        }
    }
}

//+------------------------------------------------------------------+
//| OBTER SLIPPAGE PARA O ATIVO                                      |
//+------------------------------------------------------------------+
int GetSlippageForAsset() {
    switch(assetConfig.category) {
    case CAT_FOREX_MAJOR:
        return 10;
    case CAT_FOREX_MINOR:
        return 15;
    case CAT_METALS:
        return 50;
    case CAT_INDICES:
        return 30;
    case CAT_CRYPTO:
        return 100;
    case CAT_ENERGY:
        return 30;
    default:
        return 20;
    }
}

//+------------------------------------------------------------------+
//| OBTER TIMEFRAME MULTI-TEMPORAL                                   |
//+------------------------------------------------------------------+
ENUM_TIMEFRAMES GetMTFPeriod() {
    // FIX MTF-1 CRÍTICO: o parâmetro InpMainTrendTF configurado pelo usuário
    // estava sendo IGNORADO — GetMTFPeriod() calculava automaticamente o TF seguinte,
    // fazendo M5 usar M15 em vez do H1 configurado.
    // Agora: usar InpMainTrendTF como autoridade principal.
    // GetMTFPeriod() só faz fallback automático se InpMainTrendTF não tiver dados suficientes.

    ENUM_TIMEFRAMES requestedTF = InpMainTrendTF;
    ENUM_TIMEFRAMES currentTF   = (ENUM_TIMEFRAMES)Period();

    // Validar que o TF solicitado é REALMENTE superior ao atual
    if(requestedTF <= currentTF) {
        // Configuração inválida: TF "superior" <= TF atual — calcular automaticamente
        Print("AVISO MTF: InpMainTrendTF (", EnumToString(requestedTF),
              ") <= TF atual (", EnumToString(currentTF), "). Usando mapeamento automático.");
        // Mapeamento automático (fallback)
        switch(currentTF) {
        case PERIOD_M1: case PERIOD_M2: case PERIOD_M3: case PERIOD_M4:
            requestedTF = PERIOD_M15; break;
        case PERIOD_M5: case PERIOD_M6: case PERIOD_M10: case PERIOD_M12:
            requestedTF = PERIOD_H1;  break; // FIX: M5 → H1 (antes era M15)
        case PERIOD_M15: case PERIOD_M20: case PERIOD_M30:
            requestedTF = PERIOD_H4;  break;
        case PERIOD_H1: case PERIOD_H2: case PERIOD_H3:
            requestedTF = PERIOD_H4;  break;
        case PERIOD_H4: case PERIOD_H6: case PERIOD_H8: case PERIOD_H12:
            requestedTF = PERIOD_D1;  break;
        case PERIOD_D1:
            requestedTF = PERIOD_W1;  break;
        default:
            requestedTF = PERIOD_H1;  break;
        }
    }

    // Validar disponibilidade de dados — subir nível se necessário
    ENUM_TIMEFRAMES higherTF = requestedTF;
    ENUM_TIMEFRAMES levels[] = {PERIOD_M15, PERIOD_H1, PERIOD_H4, PERIOD_D1, PERIOD_W1, PERIOD_MN1};
    while(higherTF != PERIOD_MN1) {
        if(SeriesInfoInteger(_Symbol, higherTF, SERIES_BARS_COUNT) > 100)
            break;
        Print("Aviso: Timeframe ", EnumToString(higherTF), " sem dados suficientes. Subindo nível.");
        bool found = false;
        for(int i = 0; i < ArraySize(levels)-1; i++) {
            if(levels[i] == higherTF) { higherTF = levels[i+1]; found = true; break; }
        }
        if(!found) { higherTF = PERIOD_MN1; break; }
    }
    return higherTF;
}
//+------------------------------------------------------------------+
//| CRIAR DASHBOARD                                                  |
//+------------------------------------------------------------------+
void CreateDashboard() {
    int x = 10;
    int y = 30;
    color textColor = clrWhite;
    color bgColor = C'30,30,40';

    ObjectCreate(0, "_BG", OBJ_RECTANGLE_LABEL, 0, 0, 0);
    ObjectSetInteger(0, "_BG", OBJPROP_XDISTANCE, 5);
    ObjectSetInteger(0, "_BG", OBJPROP_YDISTANCE, 20);
    ObjectSetInteger(0, "_BG", OBJPROP_XSIZE, 280);
    ObjectSetInteger(0, "_BG", OBJPROP_YSIZE, 540);
    ObjectSetInteger(0, "_BG", OBJPROP_BGCOLOR, bgColor);
    ObjectSetInteger(0, "_BG", OBJPROP_BORDER_TYPE, BORDER_FLAT);
    ObjectSetInteger(0, "_BG", OBJPROP_COLOR, clrGray);
    ObjectSetInteger(0, "_BG", OBJPROP_CORNER, CORNER_LEFT_UPPER);

    CreateLabel("_Title", "ULTRA TRADING BOT", x, y, clrLime);
    y += 25;

    CreateLabel("_Symbol", "Ativo: " + _Symbol, x, y, textColor);
    y += 20;

    CreateLabel("_Category", "Categoria: " + EnumToString(assetConfig.category), x, y, textColor);
    y += 25;

    CreateLabel("_Status", "Status: OPERANDO", x, y, clrLime);
    y += 20;

    CreateLabel("_Message", "Mensagem: Pronto", x, y, clrYellow);
    y += 25;

    CreateLabel("_Mode", "Modo: " + EnumToString(currentMode), x, y, textColor);
    y += 20;

    CreateLabel("_Regime", "Regime: " + EnumToString(currentRegime), x, y, textColor);
    y += 20;

    CreateLabel("_Trades", "Trades Hoje: 0", x, y, textColor);
    y += 20;

    CreateLabel("_WinRate", "Win Rate: 0.0%", x, y, textColor);
    y += 20;

    CreateLabel("_Profit", "Lucro: $0.00", x, y, clrLime);
    y += 25;

    CreateLabel("_Spread", "Spread: 0.0 pips", x, y, textColor);
    y += 20;

    CreateLabel("_ATR", "ATR: 0.0000", x, y, textColor);
    y += 20;

    CreateLabel("_Trend", "Tendência: --", x, y, textColor);
    y += 25;

    CreateLabel("_Positions", "Posições: 0", x, y, textColor);
    y += 20;

    CreateLabel("_Indicators", "Indicadores: 12/12 OK", x, y, clrLime);
    y += 20;

    CreateLabel("_ML", "ML Ensemble: Iniciando...", x, y, clrYellow);
    y += 20;

    CreateLabel("_News", "Notícias: OK", x, y, clrLime);
    y += 20;

    CreateLabel("_Lot", "Lote: " + DoubleToString(stats.currentLot, 2), x, y, textColor);
    y += 20;

    CreateLabel("_Balance", "Balance: $0.00", x, y, clrWhite);
    y += 20;

    CreateLabel("_Equity", "Equity: $0.00", x, y, clrWhite);
    y += 20;

    CreateLabel("_FreeMargin", "Margem Livre: $0.00", x, y, clrWhite);
    y += 20;

    CreateLabel("_MarginLevel", "Nível Margem: 0%", x, y, clrWhite);
    y += 25;

    CreateLabel("_RiskPerTrade", "Risco/Trade: $0.00", x, y, clrWhite);
    y += 20;

    CreateLabel("_CurrentRisk", "Risco Atual: $0.00", x, y, clrWhite);
    y += 20;

    CreateLabel("_ValueSL", "Stop Loss Valor: OFF", x, y, clrWhite);
}

//+------------------------------------------------------------------+
//| CRIAR LABEL                                                      |
//+------------------------------------------------------------------+
void CreateLabel(string name, string text, int x, int y, color clr) {
    ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
    ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
    ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
    ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
    ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
    ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
    ObjectSetString(0, name, OBJPROP_TEXT, text);
    ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
}

//+------------------------------------------------------------------+
//| ATUALIZAR DASHBOARD                                              |
//+------------------------------------------------------------------+
void UpdateDashboard() {
    // Cache da predição ML: atualiza a cada 5 segundos (não a cada tick)
    static double   cachedPred    = 0.5;
    static datetime lastPredTime  = 0;

    if(indicatorsCriticalFailure) {
        ObjectSetString(0,  "_Status", OBJPROP_TEXT,  "Status: FALHA CRÍTICA");
        ObjectSetInteger(0, "_Status", OBJPROP_COLOR, clrRed);
    } else if(isDailyLimitReached) {
        ObjectSetString(0,  "_Status", OBJPROP_TEXT,  "Status: LIMITE DIÁRIO");
        ObjectSetInteger(0, "_Status", OBJPROP_COLOR, clrRed);
    } else if(isNewsTime) {
        ObjectSetString(0,  "_Status", OBJPROP_TEXT,  "Status: NOTÍCIA");
        ObjectSetInteger(0, "_Status", OBJPROP_COLOR, clrYellow);
    } else if(!IsWithinTradingHours()) {
        ObjectSetString(0,  "_Status", OBJPROP_TEXT,  "Status: FORA HORÁRIO");
        ObjectSetInteger(0, "_Status", OBJPROP_COLOR, clrGray);
    } else {
        ObjectSetString(0,  "_Status", OBJPROP_TEXT,  "Status: OPERANDO");
        ObjectSetInteger(0, "_Status", OBJPROP_COLOR, clrLime);
    }

    ObjectSetString(0, "_Regime",    OBJPROP_TEXT, "Regime: " + EnumToString(currentRegime));

    int openPositions = CountOpenPositions();
    ObjectSetString(0, "_Positions", OBJPROP_TEXT, "Posições: " + IntegerToString(openPositions));
    ObjectSetString(0, "_Trades",    OBJPROP_TEXT, "Trades Hoje: " + IntegerToString(stats.totalTrades));

    double winRate = stats.totalTrades > 0 ?
                     (double)stats.winTrades / stats.totalTrades * 100.0 : 0.0;
    ObjectSetString(0, "_WinRate", OBJPROP_TEXT,
                    "Win Rate: " + DoubleToString(winRate, 1) + "%");

    string profitStr = StringFormat("Lucro: $%.2f", stats.dailyProfit);
    ObjectSetString(0, "_Profit", OBJPROP_TEXT, profitStr);
    ObjectSetInteger(0, "_Profit", OBJPROP_COLOR,
                    stats.dailyProfit >= 0 ? clrLime : clrRed);

    int    digits    = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
    double pipValue  = (digits == 5 || digits == 3) ? 10.0 : 1.0;
    double spreadPips = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) / pipValue;
    ObjectSetString(0, "_Spread", OBJPROP_TEXT,
                    "Spread: " + DoubleToString(spreadPips, 1) + " pips");

    if(atrValid && ArraySize(bufferATR) > 0 && bufferATR[0] > 0)
        ObjectSetString(0, "_ATR", OBJPROP_TEXT,
                        "ATR: " + DoubleToString(bufferATR[0], _Digits));

    string trend      = "Lateral";
    color  trendColor = clrYellow;
    if(ma9Valid && ma21Valid && ma50Valid &&
       ArraySize(bufferMA9) > 0 && ArraySize(bufferMA21) > 0 && ArraySize(bufferMA50) > 0) {
        if(bufferMA9[0] > bufferMA21[0] && bufferMA21[0] > bufferMA50[0])
            { trend = "ALTA";  trendColor = clrLime; }
        else if(bufferMA9[0] < bufferMA21[0] && bufferMA21[0] < bufferMA50[0])
            { trend = "BAIXA"; trendColor = clrRed; }
    }
    ObjectSetString(0,  "_Trend", OBJPROP_TEXT,  "Tendência: " + trend);

    // SuperTrend no dashboard
    if(InpUseSuperTrend && g_stValid) {
        string stText  = g_stBullish ? "ST: ▲ BULLISH" : "ST: ▼ BEARISH";
        color  stColor = g_stBullish ? clrLime : clrRed;
        if(ObjectFind(0, "_SuperTrend") < 0)
            CreateLabel("_SuperTrend", stText, 10, 630, stColor);
        else {
            ObjectSetString(0,  "_SuperTrend", OBJPROP_TEXT,  stText);
            ObjectSetInteger(0, "_SuperTrend", OBJPROP_COLOR, stColor);
        }
    }
    ObjectSetInteger(0, "_Trend", OBJPROP_COLOR, trendColor);

    ObjectSetString(0,  "_Indicators", OBJPROP_TEXT,  "Indicadores: 12/12 OK");
    ObjectSetInteger(0, "_Indicators", OBJPROP_COLOR, clrLime);

    // CORRIGIDO: Atualizar predição ML com cache de 5 segundos
    if(TimeCurrent() - lastPredTime >= 5) {
        if(InpUseEnsembleML && neuralNet1.isTrained) {
            double predictions[];
            cachedPred   = GetEnsembleMLPrediction(predictions);
            lastPredTime = TimeCurrent();
        } else if(neuralNet1.isTrained) {
            double features[];
            ExtractFeatures(features);
            cachedPred   = PredictSingleNetwork(neuralNet1, features);
            lastPredTime = TimeCurrent();
        }
    }

    if(neuralNet1.isTrained) {
        string mlText  = cachedPred > 0.6 ? "ML: COMPRA" :
                         cachedPred < 0.4 ? "ML: VENDA"  : "ML: NEUTRO";
        color  mlColor = cachedPred > 0.6 ? clrLime :
                         cachedPred < 0.4 ? clrRed   : clrYellow;
        ObjectSetString(0,  "_ML", OBJPROP_TEXT,  mlText);
        ObjectSetInteger(0, "_ML", OBJPROP_COLOR, mlColor);
    } else {
        string mlProgress = StringFormat("ML: Treinando... (%d/%d amostras)",
                            MathMax(neuralNet1.samplesCollected,
                                    MathMax(neuralNet2.samplesCollected,
                                            neuralNet3.samplesCollected)),
                            InpMLMinSamples);
        ObjectSetString(0,  "_ML", OBJPROP_TEXT,  mlProgress);
        ObjectSetInteger(0, "_ML", OBJPROP_COLOR, clrYellow);
    }

    string newsText  = isNewsTime ? "Notícias: ATIVO" : "Notícias: OK";
    color  newsColor = isNewsTime ? clrRed : clrLime;
    ObjectSetString(0,  "_News", OBJPROP_TEXT,  newsText);
    ObjectSetInteger(0, "_News", OBJPROP_COLOR, newsColor);

    ObjectSetString(0, "_Lot",     OBJPROP_TEXT, "Lote: " + DoubleToString(stats.currentLot, 2));

    double balance     = accountInfo.Balance();
    double equity      = accountInfo.Equity();
    double freeMargin  = accountInfo.FreeMargin();
    double marginLevel = accountInfo.MarginLevel();

    ObjectSetString(0, "_Balance",     OBJPROP_TEXT, "Balance: $"      + DoubleToString(balance, 2));
    ObjectSetString(0, "_Equity",      OBJPROP_TEXT, "Equity: $"       + DoubleToString(equity, 2));
    ObjectSetString(0, "_FreeMargin",  OBJPROP_TEXT, "Margem Livre: $" + DoubleToString(freeMargin, 2));
    ObjectSetString(0, "_MarginLevel", OBJPROP_TEXT,
                    "Nível Margem: " + (marginLevel != 0 ?
                    DoubleToString(marginLevel, 1) + "%" : "N/A"));

    double maxRiskPerTrade = InpMaxLossPerTradeUSD;
    if(InpUseDynamicValueSL) {
        double percentRisk = accountInfo.Balance() * (InpMaxLossPercentPerTrade / 100.0);
        maxRiskPerTrade    = MathMin(maxRiskPerTrade, percentRisk);
    }
    ObjectSetString(0, "_RiskPerTrade", OBJPROP_TEXT,
                    "Risco/Trade: $" + DoubleToString(maxRiskPerTrade, 2));

    double currentTotalRisk = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        if(positionInfo.SelectByIndex(i)) {
            if(positionInfo.Symbol() == _Symbol && positionInfo.Magic() == InpMagicNumber) {
                double p = positionInfo.Profit() + positionInfo.Swap();
                if(p < 0) currentTotalRisk += MathAbs(p);
            }
        }
    }
    ObjectSetString(0,  "_CurrentRisk", OBJPROP_TEXT,
                    "Risco Atual: $" + DoubleToString(currentTotalRisk, 2));
    ObjectSetInteger(0, "_CurrentRisk", OBJPROP_COLOR,
                    currentTotalRisk > maxRiskPerTrade * 0.9 ? clrRed  :
                    currentTotalRisk > maxRiskPerTrade * 0.7 ? clrOrange : clrLime);

    ObjectSetString(0,  "_ValueSL", OBJPROP_TEXT,
                    InpUseValueBasedSL ?
                    "Stop Loss Valor: ON ($" + DoubleToString(InpMaxLossPerTradeUSD, 0) + ")" :
                    "Stop Loss Valor: OFF");
    ObjectSetInteger(0, "_ValueSL", OBJPROP_COLOR,
                    InpUseValueBasedSL ? clrLime : clrGray);

    ObjectSetInteger(0, "_FreeMargin", OBJPROP_COLOR,
                    freeMargin < balance * 0.1 ? clrRed : clrLime);
    ObjectSetInteger(0, "_Equity", OBJPROP_COLOR,
                    equity < balance ? clrRed : equity > balance ? clrLime : clrWhite);

    ChartRedraw();
}

//+------------------------------------------------------------------+
//| ATUALIZAR MENSAGEM DO DASHBOARD                                  |
//+------------------------------------------------------------------+
void UpdateDashboardMessage(string message) {
    ObjectSetString(0, "_Message", OBJPROP_TEXT, "Mensagem: " + message);
    ObjectSetInteger(0, "_Message", OBJPROP_COLOR, clrYellow);
    ChartRedraw();
}

//+------------------------------------------------------------------+
//| CONTAR POSIÇÕES ABERTAS                                          |
//+------------------------------------------------------------------+
int CountOpenPositions() {
    int count = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        if(positionInfo.SelectByIndex(i)) {
            if(positionInfo.Symbol() == _Symbol && positionInfo.Magic() == InpMagicNumber)
                count++;
        }
    }
    return count;
}

//+------------------------------------------------------------------+
//| VERIFICAR SE TEM POSIÇÃO ABERTA                                  |
//+------------------------------------------------------------------+
bool HasOpenPosition() {
    return CountOpenPositions() > 0;
}

//+------------------------------------------------------------------+
//| EVENTO ONTRADE                                                   |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| OnTradeTransaction — mais confiável que OnTrade()               |
//| Chamada individualmente para cada evento de trade               |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest    &request,
                        const MqlTradeResult     &result) {
    // Filtrar apenas deal_add (novo deal adicionado ao histórico)
    if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
    if(trans.deal == 0) return;

    // Selecionar o deal no histórico
    if(!HistoryDealSelect(trans.deal)) return;

    // Filtrar: deve ser nosso magic + símbolo + ENTRY_OUT (fechamento)
    if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC)  != InpMagicNumber) return;
    if(HistoryDealGetString(trans.deal,  DEAL_SYMBOL) != _Symbol) return;
    if(HistoryDealGetInteger(trans.deal, DEAL_ENTRY)  != DEAL_ENTRY_OUT &&
       HistoryDealGetInteger(trans.deal, DEAL_ENTRY)  != DEAL_ENTRY_OUT_BY) return;

    ProcessClosedDeal(trans.deal);
    UpdateDashboard();
}

//+------------------------------------------------------------------+
//| OnTrade mantido como fallback para brokers antigos              |
//+------------------------------------------------------------------+
void OnTrade() {
    // Fallback idempotente: a rotina central ignora tickets já processados.
    if(currentDay == 0) return;
    if(!HistorySelect(currentDay, TimeCurrent())) return;

    int currentDeals = HistoryDealsTotal();
    for(int i = 0; i < currentDeals; i++) {
        ulong ticket = HistoryDealGetTicket(i);
        if(ticket == 0) continue;
        if(HistoryDealGetInteger(ticket, DEAL_MAGIC)  != InpMagicNumber) continue;
        if(HistoryDealGetString(ticket,  DEAL_SYMBOL) != _Symbol) continue;
        if(HistoryDealGetInteger(ticket, DEAL_ENTRY)  != DEAL_ENTRY_OUT &&
           HistoryDealGetInteger(ticket, DEAL_ENTRY)  != DEAL_ENTRY_OUT_BY) continue;
        ProcessClosedDeal(ticket);
    }
    UpdateDashboard();
}

//+------------------------------------------------------------------+
//| HELPERS DE RISCO, POSIÇÃO E IDEMPOTÊNCIA                         |
//+------------------------------------------------------------------+
double CalculateTradeRiskUSD(ENUM_ORDER_TYPE orderType, double entryPrice,
                             double stopPrice, double volume) {
    if(entryPrice <= 0.0 || stopPrice <= 0.0 || volume <= 0.0) return -1.0;
    double profitAtStop = 0.0;
    if(!OrderCalcProfit(orderType, _Symbol, volume, entryPrice, stopPrice, profitAtStop))
        return -1.0;
    return MathAbs(profitAtStop);
}

ulong FindPositionTicketFromDeal(ulong dealTicket) {
    if(dealTicket == 0 || !HistoryDealSelect(dealTicket)) return 0;
    ulong positionIdentifier = (ulong)HistoryDealGetInteger(dealTicket, DEAL_POSITION_ID);
    if(positionIdentifier == 0) return 0;

    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        ulong ticket = PositionGetTicket(i);
        if(ticket == 0) continue;
        if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
        if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
        if((ulong)PositionGetInteger(POSITION_IDENTIFIER) == positionIdentifier ||
           ticket == positionIdentifier)
            return ticket;
    }
    return 0;
}

ulong FindOpenedPositionTicket(ENUM_SIGNAL_TYPE direction, double entryPrice) {
    long wantedType = (direction == SIGNAL_BUY) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
    ulong bestTicket = 0;
    long bestTime = 0;
    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    double tolerance = MathMax(point * 20.0, SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE) * 5.0);

    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        ulong ticket = PositionGetTicket(i);
        if(ticket == 0) continue;
        if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
        if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
        if((long)PositionGetInteger(POSITION_TYPE) != wantedType) continue;

        long openTime = (long)PositionGetInteger(POSITION_TIME);
        double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
        bool priceMatches = (entryPrice <= 0.0 || MathAbs(openPrice - entryPrice) <= tolerance);
        if(priceMatches && openTime >= bestTime) {
            bestTime = openTime;
            bestTicket = ticket;
        }
    }
    return bestTicket;
}

void ReconcileOpenRiskRecords() {
    if(!InpUseValueBasedSL) return;
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        ulong ticket = PositionGetTicket(i);
        if(ticket == 0) continue;
        if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
        if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
        if(FindTradeRiskDataIndex(ticket) >= 0) continue;

        RegisterTradeForRiskManagement(ticket,
            PositionGetDouble(POSITION_PRICE_OPEN),
            PositionGetDouble(POSITION_SL),
            PositionGetDouble(POSITION_TP),
            PositionGetDouble(POSITION_VOLUME));
        Print("Reconciliação: posição registrada para gestão de risco, ticket ", ticket);
    }
}

bool IsDealAlreadyProcessed(ulong dealTicket) {
    if(dealTicket == 0) return true;
    for(int i = 0; i < ArraySize(g_processedDealTickets); i++)
        if(g_processedDealTickets[i] == dealTicket) return true;
    return false;
}

void MarkDealProcessed(ulong dealTicket) {
    if(dealTicket == 0 || IsDealAlreadyProcessed(dealTicket)) return;
    int size = ArraySize(g_processedDealTickets);
    if(size >= MAX_PROCESSED_DEALS) {
        for(int i = 1; i < size; i++)
            g_processedDealTickets[i - 1] = g_processedDealTickets[i];
        size--;
        ArrayResize(g_processedDealTickets, size);
    }
    ArrayResize(g_processedDealTickets, size + 1);
    g_processedDealTickets[size] = dealTicket;
}

bool IsPositionCycleProcessed(ulong positionIdentifier) {
    if(positionIdentifier == 0) return false;
    for(int i = 0; i < ArraySize(g_completedPositionIds); i++)
        if(g_completedPositionIds[i] == positionIdentifier) return true;
    return false;
}

void MarkPositionCycleProcessed(ulong positionIdentifier) {
    if(positionIdentifier == 0 || IsPositionCycleProcessed(positionIdentifier)) return;
    int size = ArraySize(g_completedPositionIds);
    if(size >= MAX_COMPLETED_POSITIONS) {
        for(int i = 1; i < size; i++)
            g_completedPositionIds[i - 1] = g_completedPositionIds[i];
        size--;
        ArrayResize(g_completedPositionIds, size);
    }
    ArrayResize(g_completedPositionIds, size + 1);
    g_completedPositionIds[size] = positionIdentifier;
}

bool IsPositionIdentifierOpen(ulong positionIdentifier) {
    if(positionIdentifier == 0) return false;
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        ulong ticket = PositionGetTicket(i);
        if(ticket == 0) continue;
        if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
        if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
        if((ulong)PositionGetInteger(POSITION_IDENTIFIER) == positionIdentifier)
            return true;
    }
    return false;
}

double GetNetDealResult(ulong dealTicket) {
    if(dealTicket == 0) return 0.0;
    // Não chamar HistoryDealSelect aqui: o helper é usado dentro de
    // HistorySelect/HistorySelectByPosition e não deve destruir a lista ativa.
    return HistoryDealGetDouble(dealTicket, DEAL_PROFIT) +
           HistoryDealGetDouble(dealTicket, DEAL_SWAP) +
           HistoryDealGetDouble(dealTicket, DEAL_COMMISSION) +
           HistoryDealGetDouble(dealTicket, DEAL_FEE);
}

double SumClosedPositionResult(ulong positionIdentifier) {
    if(positionIdentifier == 0 || !HistorySelectByPosition(positionIdentifier)) return 0.0;
    double total = 0.0;
    int deals = HistoryDealsTotal();
    for(int i = 0; i < deals; i++) {
        ulong dealTicket = HistoryDealGetTicket(i);
        if(dealTicket == 0) continue;
        if((ulong)HistoryDealGetInteger(dealTicket, DEAL_POSITION_ID) != positionIdentifier) continue;
        if(HistoryDealGetInteger(dealTicket, DEAL_MAGIC) != InpMagicNumber) continue;
        if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != _Symbol) continue;
        ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
        if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) continue;
        total += GetNetDealResult(dealTicket);
    }
    return total;
}

void ApplyCompletedTradeStats(double netProfit) {
    if(ArraySize(stats.tradeHistory) >= MAX_TRADE_HISTORY) {
        int sz = ArraySize(stats.tradeHistory);
        for(int k = 0; k < sz - 1; k++) stats.tradeHistory[k] = stats.tradeHistory[k + 1];
        ArrayResize(stats.tradeHistory, sz - 1);
    }
    int thSize = ArraySize(stats.tradeHistory);
    ArrayResize(stats.tradeHistory, thSize + 1);
    stats.tradeHistory[thSize] = netProfit;

    if(netProfit > 0.0) {
        stats.winTrades++;
        stats.consecutiveWins++;
        stats.consecutiveLosses = 0;
        if(InpUseDynamicLot && InpUseAntiMartingale)
            stats.currentLot += InpLotIncrementProfit;
    } else if(netProfit < 0.0) {
        stats.lossTrades++;
        stats.consecutiveLosses++;
        stats.consecutiveWins = 0;
        if(InpUseDynamicLot && InpUseAntiMartingale) {
            if(stats.consecutiveLosses >= InpConsecutiveLossesReset)
                stats.currentLot = assetConfig.lotDefault;
            else
                stats.currentLot -= InpLotDecrementLoss;
        }
    }

    stats.totalTrades++;
    stats.currentLot = MathMax(InpMinLotSize, MathMin(InpMaxLotSize, stats.currentLot));
    stats.lastTradeTime = TimeCurrent();

    if(InpUseML && netProfit != 0.0) {
        for(int j = ArraySize(mlHistory) - 1; j >= 0; j--) {
            if(mlHistory[j].closeTime == 0) {
                mlHistory[j].closeTime = TimeCurrent();
                mlHistory[j].profit = netProfit;
                mlHistory[j].result = netProfit;
                mlHistory[j].isWin = (netProfit > 0.0);
                if(ArraySize(mlHistory[j].features) > 0) {
                    TrainNeuralNetwork(neuralNet1, mlHistory[j].features, mlHistory[j].signal, netProfit);
                    TrainNeuralNetwork(neuralNet2, mlHistory[j].features, mlHistory[j].signal, netProfit);
                    TrainNeuralNetwork(neuralNet3, mlHistory[j].features, mlHistory[j].signal, netProfit);
                }
                break;
            }
        }
    }
}

//+------------------------------------------------------------------+
//| ProcessClosedDeal — lógica unificada para deal fechado          |
//| Chamada por OnTradeTransaction (primário) e OnTrade (fallback)  |
//+------------------------------------------------------------------+
void ProcessClosedDeal(ulong dealTicket) {
    if(dealTicket == 0 || !HistoryDealSelect(dealTicket)) return;
    if(HistoryDealGetInteger(dealTicket, DEAL_MAGIC) != InpMagicNumber) return;
    if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != _Symbol) return;
    ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
    if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) return;
    if(IsDealAlreadyProcessed(dealTicket)) return;
    MarkDealProcessed(dealTicket);

    // O P&L diário é acumulado por deal; o trade/win-rate é contabilizado
    // uma única vez quando o ciclo da posição chega a volume zero.
    double dealProfit = GetNetDealResult(dealTicket);
    stats.dailyProfit += dealProfit;
    stats.totalProfit += dealProfit;

    ulong positionIdentifier = (ulong)HistoryDealGetInteger(dealTicket, DEAL_POSITION_ID);
    if(positionIdentifier > 0) {
        if(IsPositionIdentifierOpen(positionIdentifier)) return; // partial close
        if(IsPositionCycleProcessed(positionIdentifier)) return;
        MarkPositionCycleProcessed(positionIdentifier);

        double cycleProfit = SumClosedPositionResult(positionIdentifier);
        ApplyCompletedTradeStats(cycleProfit);
        Print("Posição encerrada: ", cycleProfit >= 0.0 ? "+" : "",
              DoubleToString(cycleProfit, 2),
              " | Total dia: $", DoubleToString(stats.dailyProfit, 2),
              " | WinRate: ", stats.totalTrades > 0 ?
              DoubleToString((double)stats.winTrades / stats.totalTrades * 100.0, 1) : "0.0", "%");

        string closeMsg = StringFormat("%s FECHADO: %s | %s$%.2f | Dia:$%.2f | WR:%.0f%%",
                                       cycleProfit >= 0.0 ? "✅" : "❌",
                                       _Symbol,
                                       cycleProfit >= 0.0 ? "+" : "",
                                       cycleProfit,
                                       stats.dailyProfit,
                                       stats.totalTrades > 0 ?
                                       (double)stats.winTrades / stats.totalTrades * 100.0 : 0.0);
        SendNotification(closeMsg);
        return;
    }

    // Fallback para brokers que não fornecem DEAL_POSITION_ID.
    ApplyCompletedTradeStats(dealProfit);
    Print("Deal fechado: ", dealProfit >= 0.0 ? "+" : "",
          DoubleToString(dealProfit, 2),
          " | Total dia: $", DoubleToString(stats.dailyProfit, 2));
}

//+------------------------------------------------------------------+
//| VERIFICAR SE INDICADOR É VÁLIDO                                 |
//+------------------------------------------------------------------+
bool IsIndicatorValid(string indicatorName) {
    if(indicatorName == "RSI") return rsiValid;
    if(indicatorName == "MACD") return macdValid;
    if(indicatorName == "ADX") return adxValid;
    if(indicatorName == "MA9") return ma9Valid;
    if(indicatorName == "MA21") return ma21Valid;
    if(indicatorName == "ATR") return atrValid;
    if(indicatorName == "MA") return ma9Valid && ma21Valid;
    return false;
}
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
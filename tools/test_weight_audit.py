#!/usr/bin/env python3
"""
Autoteste de tools/weight_audit.py.

Mesmo raciocínio do autoteste do checador: uma auditoria que para de somar
direito é pior que nenhuma, porque o número errado passa a ser citado como
se fosse medido. Estes casos fixam o comportamento.

Uso:
    python3 tools/test_weight_audit.py
"""

import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weight_audit  # noqa: E402


def auditar(fonte):
    """Roda a auditoria sobre um trecho e devolve (componentes, ignorados)."""
    with tempfile.TemporaryDirectory() as tmp:
        caminho = os.path.join(tmp, "caso.mq5")
        with open(caminho, "w", encoding="utf-8") as fh:
            fh.write(fonte)
        return weight_audit.auditar(caminho)


def pesos(componentes):
    return {nome: peso for nome, peso, ok, _n in componentes if ok}


CASOS = []


def caso(nome):
    def deco(fn):
        CASOS.append((nome, fn))
        return fn
    return deco


@caso("resolve peso literal e peso vindo de input")
def _():
    comps, _ig = auditar(
        'input double InpWeightMACD = 8.0;\n'
        'void f() {\n'
        '  scores[count].name   = "MACD";\n'
        '  scores[count].weight = InpWeightMACD * 2.0;\n'
        '  scores[count].name   = "ADX";\n'
        '  scores[count].weight = 5.0;\n'
        '}\n')
    assert pesos(comps) == {"MACD": 16.0, "ADX": 5.0}, pesos(comps)


@caso("ternário devolve o pior caso")
def _():
    comps, _ig = auditar(
        'input double InpBMWeightMultiplier = 2.0;\n'
        'void f() {\n'
        '  scores[count].name   = "BREAKOUT_MOMENTUM";\n'
        '  scores[count].weight = g_bm.active ? (25.0 * InpBMWeightMultiplier) : 25.0;\n'
        '}\n')
    assert pesos(comps) == {"BREAKOUT_MOMENTUM": 50.0}, pesos(comps)
    assert comps[0][3] == "condicional", comps[0]


@caso("peso de variável local usa o valor de inicialização")
def _():
    comps, _ig = auditar(
        'void f() {\n'
        '  double momentumWeight = 10.0;\n'
        '  if(x) momentumWeight = 14.0;\n'
        '  momentumScore.name   = "MOMENTUM";\n'
        '  momentumScore.weight = momentumWeight;\n'
        '}\n')
    assert pesos(comps) == {"MOMENTUM": 10.0}, pesos(comps)


@caso("struct com 'name' mas sem 'weight' não é componente do score")
def _():
    comps, ignorados = auditar(
        'void f() {\n'
        '  result.name = "ASIAN";\n'
        '  result.name = "DEAD_ZONE";\n'
        '}\n')
    assert comps == [], comps
    assert ignorados == 2, ignorados


@caso("peso reatribuído no mesmo bloco é marcado como condicional")
def _():
    comps, _ig = auditar(
        'input double InpFVGWeight = 5.0;\n'
        'void f() {\n'
        '  scores[idx].name   = "FVG";\n'
        '  scores[idx].weight = InpFVGWeight;\n'
        '  if(premium) scores[idx].weight = InpFVGWeight * 3.0;\n'
        '}\n')
    assert pesos(comps) == {"FVG": 5.0}, pesos(comps)
    assert comps[0][3] == "condicional", comps[0]


@caso("nome dentro de comentário não vira componente")
def _():
    comps, _ig = auditar(
        'void f() {\n'
        '  // scores[count].name = "FANTASMA";\n'
        '  /* scores[count].weight = 99.0; */\n'
        '  scores[count].name   = "ADX";\n'
        '  scores[count].weight = 5.0;\n'
        '}\n')
    assert pesos(comps) == {"ADX": 5.0}, pesos(comps)


@caso("famílias agrupam componentes que leem a mesma informação")
def _():
    assert weight_audit.familia_de("MACD") == "MACD"
    assert weight_audit.familia_de("MACD_ZC") == "MACD"
    assert weight_audit.familia_de("MACD_VWAP_PB") == "MACD", \
        "MACD_VWAP_PB precisa cair em MACD, não em VWAP — a ordem das " \
        "famílias importa"
    assert weight_audit.familia_de("VWAP_MTF") == "VWAP"
    assert weight_audit.familia_de("RSI") == "Osciladores"
    assert weight_audit.familia_de("COISA_NOVA") == "(sem família)", \
        "um componente novo precisa aparecer como sem família, não sumir"


@caso("expressão não resolvível é reportada, não engolida")
def _():
    comps, _ig = auditar(
        'void f() {\n'
        '  scores[count].name   = "MISTERIO";\n'
        '  scores[count].weight = CalculaPeso(sym) + outra;\n'
        '}\n')
    assert len(comps) == 1 and not comps[0][2], comps
    assert "nao resolvido" in comps[0][3], comps[0]


def main():
    falhas = 0
    for nome, fn in CASOS:
        try:
            fn()
            print("  ok   %s" % nome)
        except AssertionError as exc:
            falhas += 1
            print("  FALHA %s\n        %s" % (nome, exc))
        except Exception as exc:                       # noqa: BLE001
            falhas += 1
            print("  ERRO  %s\n        %s: %s" % (nome, type(exc).__name__, exc))

    print()
    if falhas:
        print("%d de %d caso(s) falharam." % (falhas, len(CASOS)))
        return 1
    print("Todos os %d casos passaram." % len(CASOS))
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""
Auditoria de pesos do score ponderado do ULTRA-BOT.

POR QUE ISTO EXISTE
-------------------
O sinal do robô é uma média ponderada de dezenas de componentes. O peso
nominal de cada indicador está num `input`, mas o peso REAL de uma família
é a soma dos componentes que leem a mesma coisa — e essa soma não aparece
em lugar nenhum do código.

Foi assim que a família MACD chegou a 74 de ~482 pontos (15,4% do voto) com
um peso nominal de 8: seis componentes distintos lendo a mesma diferença de
duas EMAs. Ninguém decidiu dar 15% do voto ao MACD; isso aconteceu por
acúmulo, um componente de cada vez, sem que nada somasse.

Este script soma. Ele lê o fonte, resolve os pesos e imprime a distribuição
por família, para que esse tipo de inchaço fique visível no CI em vez de
precisar de outra revisão linha a linha daqui a seis meses.

LIMITAÇÕES (leia antes de confiar no número)
--------------------------------------------
- É análise estática de texto: pesos que dependem de estado em tempo de
  execução (multiplicadores por regime, leading/lagging, confirmação
  temporal) NÃO estão refletidos aqui.
- Componentes com atribuição condicional de peso aparecem com o peso
  nominal e uma marca de "condicional".
- Componentes dentro de `if(InpUseXxx)` contam como ativos: o relatório
  mostra o pior caso, que é o que interessa para detectar inchaço.
- Pesos vindos de variável local (`double momentumWeight = 10.0;`) usam o
  valor de inicialização. Se o mesmo nome for inicializado em mais de um
  lugar, vale o primeiro.
- Em um ternário, vale o maior dos dois ramos — de novo, o pior caso.

Uso:
    python3 tools/weight_audit.py [arquivo.mq5]
    python3 tools/weight_audit.py --max-familia-pct 20
"""

import argparse
import glob
import os
import re
import sys

# --------------------------------------------------------------------------
# Famílias: componentes que leem essencialmente a mesma informação.
# A ordem importa — o primeiro padrão que casar define a família.
# --------------------------------------------------------------------------
FAMILIAS = [
    ("MACD",            (r"^MACD",)),
    ("VWAP",            (r"^VWAP",)),
    ("Osciladores",     (r"^RSI$", r"^STOCH$", r"^CCI$", r"^WILLIAMS$")),
    ("Tendência",       (r"^MA$", r"^ADX$", r"^MULTI_TREND$", r"^SUPERTREND$")),
    ("Breakout/Vol",    (r"^BB", r"^ROC$", r"^BREAKOUT", r"^DISPLACEMENT$",
                         r"^MOMENTUM$", r"^PULLBACK_ENTRY$")),
    ("ICT/SMC",         (r"^FVG", r"^ORDER_BLOCK", r"^BREAKER", r"^LIQUIDITY",
                         r"^CHOCH$", r"^BOS$", r"^PREMIUM_DISCOUNT$",
                         r"^EQUAL_LEVELS$", r"^KILLZONE$", r"^VI$", r"^BPR$",
                         r"^SMART_MONEY$")),
    ("Padrões",         (r"^CANDLE$", r"^PATTERN$", r"^HARMONIC$",
                         r"^ELLIOTT_WAVES$")),
    ("Fluxo/Volume",    (r"^VOLUME$", r"^DOM$", r"^SR$")),
    ("Contexto",        (r"^SESSION_BIAS$", r"^SEASONAL$")),
]


def familia_de(nome):
    for rotulo, padroes in FAMILIAS:
        for p in padroes:
            if re.search(p, nome):
                return rotulo
    return "(sem família)"


# --------------------------------------------------------------------------
# Leitura do fonte
# --------------------------------------------------------------------------
def sem_comentarios(texto):
    """Remove comentários preservando a contagem de linhas."""
    fora = []
    i, n = 0, len(texto)
    while i < n:
        c = texto[i]
        if c == '"':                       # string literal: preservar inteira
            j = i + 1
            while j < n and texto[j] != '"':
                j += 2 if texto[j] == "\\" else 1
            fora.append(texto[i:j + 1])
            i = j + 1
        elif texto.startswith("//", i):
            j = texto.find("\n", i)
            if j == -1:
                break
            fora.append("")
            i = j
        elif texto.startswith("/*", i):
            j = texto.find("*/", i + 2)
            j = n if j == -1 else j + 2
            fora.append("\n" * texto.count("\n", i, j))
            i = j
        else:
            fora.append(c)
            i += 1
    return "".join(fora)


RE_INPUT = re.compile(
    r"^\s*(?:input|sinput|extern)\s+\w+\s+(\w+)\s*=\s*([-+]?[0-9]*\.?[0-9]+)\s*;",
    re.MULTILINE)

RE_NOME = re.compile(r"([\w\[\]]+)\.name\s*=\s*\"([A-Z_0-9]+)\"\s*;")
RE_PESO = re.compile(r"([\w\[\]]+)\.weight\s*=\s*([^;]+);")
RE_EXPR_OK = re.compile(r"^[\d\s.+\-*/()]+$")

# Variáveis locais inicializadas com literal — cobre casos como
# `double momentumWeight = 10.0;`, cujo valor depois é ajustado por
# categoria de ativo. Vale o valor base; o ajuste vira "condicional".
RE_LOCAL = re.compile(r"^\s*(?:double|int)\s+(\w+)\s*=\s*"
                      r"([-+]?[0-9]*\.?[0-9]+)\s*;", re.MULTILINE)


def _avaliar(e):
    if not RE_EXPR_OK.match(e):
        return None
    try:
        return float(eval(e, {"__builtins__": {}}, {}))  # noqa: S307
    except Exception:                                    # noqa: BLE001
        return None


def resolver(expr, constantes):
    """Resolve uma expressão de peso. Devolve (valor, ok, condicional)."""
    e = expr.strip()
    for nome in sorted(constantes, key=len, reverse=True):
        e = re.sub(r"\b%s\b" % re.escape(nome), repr(constantes[nome]), e)

    valor = _avaliar(e)
    if valor is not None:
        return (valor, True, False)

    # Ternário `cond ? A : B`: nenhum dos dois ramos é estático, então
    # reportamos o PIOR caso — é o que interessa para detectar inchaço.
    if "?" in e and ":" in e:
        cond, resto = e.split("?", 1)
        ramoA, ramoB = resto.rsplit(":", 1)
        del cond
        ramos = [v for v in (_avaliar(ramoA.strip()), _avaliar(ramoB.strip()))
                 if v is not None]
        if ramos:
            return (max(ramos), True, True)

    return (None, False, False)


def auditar(caminho):
    with open(caminho, encoding="utf-8", errors="replace") as fh:
        bruto = fh.read()
    codigo = sem_comentarios(bruto)

    constantes = {m.group(1): float(m.group(2)) for m in RE_INPUT.finditer(codigo)}
    # Locais só entram se não colidirem com um input de mesmo nome.
    for m in RE_LOCAL.finditer(codigo):
        constantes.setdefault(m.group(1), float(m.group(2)))

    # Pareia cada atribuição de nome com a atribuição de peso mais próxima
    # feita no MESMO objeto (scores[count], scores[idx], momentumScore...).
    nomes = [(m.start(), m.group(1), m.group(2)) for m in RE_NOME.finditer(codigo)]
    pesos = [(m.start(), m.group(1), m.group(2)) for m in RE_PESO.finditer(codigo)]

    componentes = []
    ignorados = 0
    for k, (pos, obj, nome) in enumerate(nomes):
        limite = nomes[k + 1][0] if k + 1 < len(nomes) else len(codigo)
        candidatos = [(p, e) for (p, o, e) in pesos if o == obj and pos < p < limite]
        if not candidatos:
            # Sem `.weight` no bloco não é um componente do score — são
            # structs com campo `name` usados para outra coisa (sessões,
            # por exemplo). Contados, não listados.
            ignorados += 1
            continue
        valor, ok, condicional = resolver(candidatos[0][1], constantes)
        nota = "condicional" if (condicional or len(candidatos) > 1) else ""
        if not ok:
            nota = ("nao resolvido: " + candidatos[0][1].strip())[:52]
        componentes.append((nome, valor, ok, nota))
    return componentes, ignorados


# --------------------------------------------------------------------------
def relatar(caminho, componentes, ignorados, max_familia_pct):
    resolvidos = [c for c in componentes if c[2]]
    total = sum(c[1] for c in resolvidos)

    print("Auditoria de pesos: %s" % caminho)
    print("%d componentes de score, %d com peso resolvido, peso total %.1f"
          % (len(componentes), len(resolvidos), total))
    if ignorados:
        print("(%d struct(s) com campo 'name' mas sem 'weight' ignorada(s) — "
              "não são componentes do score)" % ignorados)

    por_familia = {}
    for nome, peso, ok, _nota in componentes:
        if ok:
            por_familia.setdefault(familia_de(nome), []).append((nome, peso))

    print("\n--- POR FAMÍLIA ---")
    print("%-16s %8s %7s  %s" % ("FAMÍLIA", "PESO", "%", "COMPONENTES"))
    excedidas = []
    for rotulo, itens in sorted(por_familia.items(),
                                key=lambda kv: -sum(p for _n, p in kv[1])):
        soma = sum(p for _n, p in itens)
        pct = (soma / total * 100.0) if total else 0.0
        nomes = ", ".join("%s(%.0f)" % (n, p)
                          for n, p in sorted(itens, key=lambda x: -x[1]))
        print("%-16s %8.1f %6.1f%%  %s" % (rotulo, soma, pct, nomes))
        if max_familia_pct is not None and pct > max_familia_pct:
            excedidas.append((rotulo, pct))

    naoresolvidos = [c for c in componentes if not c[2]]
    if naoresolvidos:
        print("\n--- PESO NÃO RESOLVIDO (%d) ---" % len(naoresolvidos))
        for nome, _p, _ok, nota in naoresolvidos:
            print("  %-22s %s" % (nome, nota))

    condicionais = [c for c in componentes if c[2] and c[3] == "condicional"]
    if condicionais:
        print("\nPeso condicional (pode ser sobrescrito em tempo de execução): "
              + ", ".join(c[0] for c in condicionais))

    if excedidas:
        print()
        for rotulo, pct in excedidas:
            print("ERRO: família '%s' concentra %.1f%% do peso (teto %.1f%%). "
                  "Componentes que leem a mesma informação não são confluência."
                  % (rotulo, pct, max_familia_pct))
        return 1

    print("\nLembrete: pesos em tempo de execução ainda são ajustados por "
          "regime, leading/lagging e confirmação temporal — este relatório é "
          "o peso NOMINAL, não o efetivo.")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("arquivos", nargs="*", help="fontes .mq5 (padrão: todos)")
    ap.add_argument("--max-familia-pct", type=float, default=None,
                    help="falha se alguma família passar deste %% do peso total")
    args = ap.parse_args()

    alvos = args.arquivos or sorted(
        glob.glob("**/*.mq5", recursive=True))
    if not alvos:
        print("Nenhum .mq5 encontrado.", file=sys.stderr)
        return 1

    codigo = 0
    for caminho in alvos:
        if not os.path.isfile(caminho):
            print("Arquivo inexistente: %s" % caminho, file=sys.stderr)
            return 1
        componentes, ignorados = auditar(caminho)
        codigo |= relatar(caminho, componentes, ignorados, args.max_familia_pct)
    return codigo


if __name__ == "__main__":
    sys.exit(main())

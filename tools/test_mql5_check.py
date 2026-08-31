#!/usr/bin/env python3
"""
Autoteste de tools/mql5_check.py.

Um checador que para de detectar coisas é pior que nenhum checador: ele passa
a dar uma sensação de segurança falsa. Estes casos fixam o comportamento —
tanto o que DEVE ser reportado quanto o que NÃO deve virar falso positivo.

Uso:
    python3 tools/test_mql5_check.py
"""

import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mql5_check  # noqa: E402


def run(source: str):
    """Roda o checador sobre um trecho e devolve (erros, avisos)."""
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "caso.mq5")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(source)
        rep = mql5_check.Report()
        mql5_check.check_file(path, rep)
        return rep.errors, rep.warnings


def joined(items):
    return " | ".join(m for _, _, m in items)


CASES = []


def case(name):
    def deco(fn):
        CASES.append((name, fn))
        return fn
    return deco


# --------------------------------------------------------------------------
# Casos que DEVEM gerar erro
# --------------------------------------------------------------------------
@case("input usado sem declaração (o bloqueador da v3.2.2)")
def _():
    errs, _w = run(
        'input bool InpUseFoo = true;\n'
        'void f() { if(InpUseFoo && InpUseBar) Print("x"); }\n')
    assert any("InpUseBar" in m for _, _, m in errs), joined(errs)
    assert not any("InpUseFoo" in m for _, _, m in errs), joined(errs)


@case("chave sem fechamento")
def _():
    errs, _w = run('void h() {\n  if(true) { Print("a");\n}\n')
    assert any("chaves" in m for _, _, m in errs), joined(errs)


@case("parêntese fechado a mais")
def _():
    errs, _w = run('void h() { Print("a")); }\n')
    assert any("parênteses" in m for _, _, m in errs), joined(errs)


@case("argumento padrão declarado duas vezes")
def _():
    errs, _w = run('bool g(bool flag = false);\n'
                   'bool g(bool flag = false) { return flag; }\n')
    assert any("valor padrão" in m for _, _, m in errs), joined(errs)


@case("número de parâmetros divergente entre protótipo e definição")
def _():
    errs, _w = run('double v();\n'
                   'double v(double sl) { return sl; }\n')
    assert any("parâmetro(s)" in m for _, _, m in errs), joined(errs)


@case("protótipo sem definição, mas chamado — erro de link")
def _():
    errs, _w = run('void ausente(int a);\n'
                   'void usa() { ausente(1); }\n')
    assert any("erro de link" in m for _, _, m in errs), joined(errs)


# --------------------------------------------------------------------------
# Casos que devem gerar AVISO, nunca erro
# --------------------------------------------------------------------------
@case("protótipo morto vira aviso, não erro")
def _():
    errs, warns = run('void nuncaUsada(int a);\n'
                      'void outra() { Print("x"); }\n')
    assert not errs, joined(errs)
    assert any("protótipo morto" in m for _, _, m in warns), joined(warns)


@case("divergência só no nome do parâmetro vira aviso")
def _():
    errs, warns = run('double lot(double slPips);\n'
                      'double lot(double slPoints) { return slPoints; }\n')
    assert not errs, joined(errs)
    assert any("muda de nome" in m for _, _, m in warns), joined(warns)


# --------------------------------------------------------------------------
# Casos que NÃO podem gerar nada (falsos positivos)
# --------------------------------------------------------------------------
@case("Inp em comentário ou string não conta como uso")
def _():
    errs, _w = run(
        'input int InpReal = 1;\n'
        '// InpFalso nao existe mas esta em comentario\n'
        'void k() { Print("InpTambemFalso {{{ ("); Print(InpReal); }\n')
    assert not errs, joined(errs)


@case("identificador que só começa com 'Inp' minúsculo não é input")
def _():
    errs, _w = run('int InputWeightIndex(int i) { return i; }\n'
                   'void z() { Print(InputWeightIndex(1)); }\n')
    assert not errs, joined(errs)


@case("cast estilo C não é chamada de função desconhecida")
def _():
    errs, warns = run('void z() { double d = double(3); Print(d); }\n')
    assert not errs, joined(errs)
    assert not any("'double'" in m for _, _, m in warns), joined(warns)


@case("funções internas do MQL5 não viram aviso")
def _():
    _e, warns = run('void z() { Print(Period(), TimeCurrent(), '
                    'SymbolInfoDouble(_Symbol, SYMBOL_BID)); }\n')
    assert not any("não resolvida" in m for _, _, m in warns), joined(warns)


@case("chamada de método em objeto é ignorada")
def _():
    _e, warns = run('void z() { motor.Init(1); trade.Buy(0.1); }\n')
    assert not any("não resolvida" in m for _, _, m in warns), joined(warns)


@case("valor padrão só no protótipo é aceito")
def _():
    errs, _w = run('bool g(bool flag = false);\n'
                   'bool g(bool flag) { return flag; }\n'
                   'void z() { g(); }\n')
    assert not errs, joined(errs)


def main():
    falhas = 0
    for name, fn in CASES:
        try:
            fn()
            print(f"  ok   {name}")
        except AssertionError as exc:
            falhas += 1
            print(f"  FALHA {name}\n        {exc}")
        except Exception as exc:  # noqa: BLE001
            falhas += 1
            print(f"  ERRO  {name}\n        {type(exc).__name__}: {exc}")

    print()
    if falhas:
        print(f"{falhas} de {len(CASES)} caso(s) falharam.")
        return 1
    print(f"Todos os {len(CASES)} casos passaram.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""
Checagem estática de código-fonte MQL5.

Não substitui o MetaEditor: é um pré-filtro que pega, sem precisar do
compilador da MetaQuotes, a classe de erro que passou despercebida na v3.2.2 —
um `input` usado mas nunca declarado, que impedia a compilação do EA inteiro.

Uso:
    python3 tools/mql5_check.py [arquivos...]

Sem argumentos, verifica todos os .mq5 e .mqh do diretório atual (recursivo).
Sai com código 1 se houver algum ERRO. Avisos não derrubam a checagem.

Verificações
------------
ERRO
  * delimitadores desbalanceados ({}, (), [])
  * identificador `InpXxx` usado sem declaração `input`/`sinput`/`extern`
  * argumento padrão declarado duas vezes (protótipo E definição) — o MQL5
    rejeita isso
  * função com protótipo, sem definição no arquivo, mas chamada — erro de link
  * divergência no NÚMERO de parâmetros entre protótipo e definição

AVISO
  * protótipo declarado, nunca definido e nunca chamado (protótipo morto)
  * divergência apenas no NOME dos parâmetros
  * chamada a identificador não resolvido (pode ser função interna do MQL5
    ausente da lista abaixo — verifique antes de tratar como problema)
  * `#include "arquivo.mqh"` local que não existe no repositório
"""

import os
import re
import sys

# --------------------------------------------------------------------------
# Funções internas do MQL5 usadas por este projeto. A lista não precisa ser
# exaustiva: nomes ausentes viram AVISO, nunca ERRO.
# --------------------------------------------------------------------------
MQL5_BUILTINS = set("""
Alert ArrayCopy ArrayFree ArrayInitialize ArrayMaximum ArrayMinimum ArrayPrint
ArrayRange ArrayResize ArraySetAsSeries ArraySize ArraySort
AccountInfoDouble AccountInfoInteger AccountInfoString
Bars BarsCalculated
CalendarEventById CalendarValueById CalendarValueHistory
CharArrayToString ChartID ChartRedraw ChartSetInteger
CopyBuffer CopyClose CopyHigh CopyLow CopyOpen CopyRates CopyRealVolume
CopySpread CopyTickVolume CopyTime
DoubleToString EnumToString EventKillTimer EventSetMillisecondTimer EventSetTimer
ExpertRemove
FileClose FileIsExist FileOpen FileReadArray FileReadDouble FileReadInteger
FileReadString FileWriteArray FileWriteDouble FileWriteInteger FileWriteString
GetLastError GetTickCount GetTickCount64
HistoryDealGetDouble HistoryDealGetInteger HistoryDealGetString HistoryDealGetTicket
HistoryDealSelect HistoryDealsTotal HistoryOrderGetInteger HistoryOrdersTotal
HistorySelect HistorySelectByPosition
IndicatorRelease IntegerToString
iADX iATR iAO iBands iBearsPower iBullsPower iCCI iClose iCustom iDEMA iDeMarker
iEnvelopes iForce iFractals iGator iHigh iIchimoku iLow iMA iMACD iMFI iMomentum
iOBV iOpen iOsMA iRSI iRVI iSAR iStdDev iStochastic iTEMA iTime iVolume iWPR
iBarShift iBars iHighest iLowest
MarketBookAdd MarketBookGet MarketBookRelease
MathAbs MathArccos MathArcsin MathArctan MathCeil MathCos MathExp MathFloor
MathIsValidNumber MathLog MathLog10 MathMax MathMin MathMod MathPow MathRand
MathRound MathSin MathSqrt MathSrand MathTan MathTanh
MessageBox MQLInfoInteger MQLInfoString
NormalizeDouble
ObjectCreate ObjectDelete ObjectFind ObjectGetDouble ObjectGetInteger
ObjectGetString ObjectSetDouble ObjectSetInteger ObjectSetString ObjectsDeleteAll
OrderCalcMargin OrderCalcProfit
Period PeriodSeconds PlaySound Point Digits Symbol
Open High Low Close Time Volume Bid Ask
PositionGetDouble PositionGetInteger PositionGetString PositionGetSymbol
PositionGetTicket PositionSelect PositionSelectByTicket PositionsTotal
Print PrintFormat
ResetLastError
SendNotification SendMail SeriesInfoInteger Sleep
StringAdd StringCompare StringConcatenate StringFind StringFormat StringGetCharacter
StringInit StringLen StringReplace StringSetCharacter StringSplit StringSubstr
StringToCharArray StringToDouble StringToInteger StringToLower StringToTime
StringToUpper StringTrimLeft StringTrimRight
StructToTime SymbolInfoDouble SymbolInfoInteger SymbolInfoString SymbolInfoTick
SymbolSelect SymbolsTotal
TerminalInfoInteger TerminalInfoString
TimeCurrent TimeGMT TimeLocal TimeToString TimeToStruct TimeTradeServer
UninitializeReason
WebRequest
ZeroMemory
""".split())

# Handlers do MQL5: são definidos pelo programa, não chamados por ele.
EVENT_HANDLERS = {
    "OnInit", "OnDeinit", "OnTick", "OnTimer", "OnTrade", "OnTradeTransaction",
    "OnBookEvent", "OnChartEvent", "OnCalculate", "OnStart", "OnTester",
}

CONTROL_KEYWORDS = {
    "if", "for", "while", "switch", "return", "sizeof", "else", "do", "case",
    "new", "delete", "catch", "typename",
}

# Casts no estilo C — `double(x)`, `int(x)` — casam com o regex de chamadas mas
# não são funções.
CAST_TYPES = {
    "bool", "char", "uchar", "short", "ushort", "int", "uint", "long", "ulong",
    "float", "double", "string", "datetime", "color", "void",
}

TYPE_TOKENS = (
    r"(?:const\s+)?(?:void|bool|char|uchar|short|ushort|int|uint|long|ulong|"
    r"float|double|string|datetime|color|ENUM_\w+|MqlRates|MqlTick|MqlDateTime|"
    r"MqlBookInfo|MqlCalendar\w*|[A-Z]\w*)"
)


# --------------------------------------------------------------------------
# Utilidades
# --------------------------------------------------------------------------
def strip_comments_and_strings(src: str) -> str:
    """Remove comentários e literais, preservando a contagem de linhas.

    Trocamos o conteúdo por espaços em vez de apagá-lo para que os números de
    linha reportados continuem batendo com o arquivo original.
    """
    out = []
    i, n, state = 0, len(src), None
    while i < n:
        c = src[i]
        if state is None:
            if c == "/" and i + 1 < n and src[i + 1] == "/":
                while i < n and src[i] != "\n":
                    out.append(" ")
                    i += 1
                continue
            if c == "/" and i + 1 < n and src[i + 1] == "*":
                j = src.find("*/", i + 2)
                j = n if j < 0 else j + 2
                out.append("".join("\n" if ch == "\n" else " " for ch in src[i:j]))
                i = j
                continue
            if c in ('"', "'"):
                state = c
                out.append(" ")
                i += 1
                continue
            out.append(c)
            i += 1
        else:
            if c == "\\":
                out.append("  ")
                i += 2
                continue
            if c == state:
                state = None
            out.append("\n" if c == "\n" else " ")
            i += 1
    return "".join(out)


def line_of(text: str, pos: int) -> int:
    return text.count("\n", 0, pos) + 1


def split_params(param_str: str):
    """Divide a lista de parâmetros no nível superior de parênteses/colchetes."""
    parts, depth, cur = [], 0, ""
    for ch in param_str:
        if ch in "(<[":
            depth += 1
        elif ch in ")>]":
            depth -= 1
        if ch == "," and depth == 0:
            parts.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip():
        parts.append(cur.strip())
    return parts


def param_type(p: str) -> str:
    """Tipo do parâmetro, sem o nome e sem o valor padrão."""
    p = re.sub(r"=.*$", "", p).strip()
    p = re.sub(r"\[\s*\]", "[]", p)
    p = re.sub(r"\bconst\b", "", p)
    tokens = p.replace("&", " & ").replace("*", " * ").split()
    if len(tokens) >= 2 and re.fullmatch(r"\w+(\[\])?", tokens[-1]):
        # último token é o nome do parâmetro (possivelmente com [])
        array = tokens[-1].endswith("[]")
        tokens = tokens[:-1]
        if array:
            tokens.append("[]")
    return " ".join(tokens)


def param_name(p: str) -> str:
    p = re.sub(r"=.*$", "", p).strip()
    m = re.search(r"(\w+)\s*(\[\s*\])?\s*$", p)
    return m.group(1) if m else ""


class Report:
    def __init__(self):
        self.errors = []
        self.warnings = []

    def error(self, path, line, msg):
        self.errors.append((path, line, msg))

    def warn(self, path, line, msg):
        self.warnings.append((path, line, msg))


# --------------------------------------------------------------------------
# Verificações
# --------------------------------------------------------------------------
def check_delimiters(path, code, rep):
    for op, cl, name in (("{", "}", "chaves"), ("(", ")", "parênteses"),
                         ("[", "]", "colchetes")):
        depth, first_extra = 0, None
        for idx, ch in enumerate(code):
            if ch == op:
                depth += 1
            elif ch == cl:
                depth -= 1
                if depth < 0 and first_extra is None:
                    first_extra = idx
        if first_extra is not None:
            rep.error(path, line_of(code, first_extra),
                      f"'{cl}' sem '{op}' correspondente ({name})")
        elif depth != 0:
            rep.error(path, 0,
                      f"{name} desbalanceados(as): {depth} '{op}' sem fechamento")


def check_inputs(path, code, rep):
    """O defeito R01: `InpXxx` usado sem declaração.

    Inputs deste projeto seguem `Inp` + inicial maiúscula, o que evita casar
    com identificadores como `InputWeightIndex`.
    """
    declared = set(re.findall(
        r"^\s*(?:input|sinput|extern)\s+[^;]*?\b(Inp[A-Z]\w*)\s*(?:=|;)",
        code, re.M))
    seen = {}
    for m in re.finditer(r"\bInp[A-Z]\w*", code):
        seen.setdefault(m.group(0), line_of(code, m.start()))
    for name, line in sorted(seen.items(), key=lambda kv: kv[1]):
        if name not in declared:
            rep.error(path, line,
                      f"input '{name}' usado mas nunca declarado "
                      f"(input/sinput/extern)")


def collect_signatures(code):
    """Devolve (protótipos, definições, spans dos cabeçalhos)."""
    protos, defs, spans = {}, {}, []
    pattern = re.compile(
        r"^[ \t]*(?:static\s+)?" + TYPE_TOKENS + r"[ \t\*&]+(\w+)[ \t]*\(([^;{()]*)\)[ \t]*([;{])",
        re.M)
    for m in pattern.finditer(code):
        name, params, terminator = m.group(1), m.group(2), m.group(3)
        entry = (line_of(code, m.start()), params)
        (protos if terminator == ";" else defs).setdefault(name, []).append(entry)
        spans.append((m.start(), m.end()))
    return protos, defs, spans


def collect_calls(code, signature_spans):
    """Chamadas 'cruas' — exclui `obj.Metodo()` e os próprios cabeçalhos.

    Sem excluir os cabeçalhos, o texto `void f(` de um protótipo casaria como
    se fosse uma chamada a `f`, e um protótipo morto seria reportado como erro
    de link em vez de aviso.
    """
    calls = {}
    for m in re.finditer(r"(?<![\.\w>])([A-Za-z_]\w*)\s*\(", code):
        if any(a <= m.start() < b for a, b in signature_spans):
            continue
        calls.setdefault(m.group(1), line_of(code, m.start()))
    return calls


def check_signatures(path, code, rep, protos, defs, calls):
    for name, plist in protos.items():
        proto_line, proto_params = plist[0]

        if name not in defs:
            if name in calls:
                rep.error(path, calls[name],
                          f"'{name}' tem protótipo (linha {proto_line}) mas "
                          f"nenhuma definição neste arquivo — erro de link")
            else:
                rep.warn(path, proto_line,
                         f"protótipo morto: '{name}' nunca é definido nem chamado")
            continue

        def_line, def_params = defs[name][0]
        pp, dp = split_params(proto_params), split_params(def_params)

        if len(pp) != len(dp):
            rep.error(path, def_line,
                      f"'{name}': protótipo tem {len(pp)} parâmetro(s) "
                      f"(linha {proto_line}) e a definição tem {len(dp)}")
            continue

        for i, (a, b) in enumerate(zip(pp, dp), start=1):
            if "=" in a and "=" in b:
                rep.error(path, def_line,
                          f"'{name}': parâmetro {i} tem valor padrão no "
                          f"protótipo (linha {proto_line}) E na definição — "
                          f"o MQL5 aceita apenas um dos dois")
            ta, tb = param_type(a), param_type(b)
            if ta != tb:
                rep.warn(path, def_line,
                         f"'{name}': tipo do parâmetro {i} difere — "
                         f"protótipo '{ta}' x definição '{tb}'")
            elif param_name(a) != param_name(b):
                rep.warn(path, def_line,
                         f"'{name}': parâmetro {i} muda de nome — "
                         f"'{param_name(a)}' x '{param_name(b)}'")


def check_unresolved_calls(path, code, rep, protos, defs, calls, class_members):
    known = set(protos) | set(defs) | MQL5_BUILTINS | EVENT_HANDLERS \
        | CONTROL_KEYWORDS | CAST_TYPES | class_members
    for name, line in sorted(calls.items(), key=lambda kv: kv[1]):
        if name in known:
            continue
        rep.warn(path, line,
                 f"chamada a '{name}' não resolvida neste arquivo "
                 f"(função interna do MQL5 fora da lista, ou vinda de um .mqh)")


def check_includes(path, src, rep):
    base = os.path.dirname(os.path.abspath(path))
    for m in re.finditer(r'^\s*#include\s+"([^"]+)"', src, re.M):
        inc = m.group(1)
        if not os.path.exists(os.path.join(base, inc)):
            rep.warn(path, line_of(src, m.start()),
                     f"#include \"{inc}\" não está no repositório — "
                     f"precisa existir na pasta do EA ao compilar")


def collect_struct_members(code):
    """Nomes de membros de struct/class, para não confundir listas de
    inicialização de construtor com chamadas de função."""
    members = set()
    for m in re.finditer(r"\b(?:struct|class)\s+\w+\s*(?::[^{]*)?\{", code):
        depth, i = 0, m.end() - 1
        while i < len(code):
            if code[i] == "{":
                depth += 1
            elif code[i] == "}":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        body = code[m.end():i]
        members.update(re.findall(r"\b(\w+)\s*(?:\[\s*\d*\s*\])?\s*;", body))
        members.update(re.findall(r"\b(\w+)\s*\(", body))
    return members


# --------------------------------------------------------------------------
def check_file(path, rep):
    with open(path, encoding="utf-8", errors="replace") as fh:
        src = fh.read()
    code = strip_comments_and_strings(src)

    check_delimiters(path, code, rep)
    check_inputs(path, code, rep)
    check_includes(path, src, rep)

    protos, defs, spans = collect_signatures(code)
    calls = collect_calls(code, spans)
    members = collect_struct_members(code)

    check_signatures(path, code, rep, protos, defs, calls)
    check_unresolved_calls(path, code, rep, protos, defs, calls, members)

    return len(protos), len(defs), len(calls)


def discover():
    found = []
    for root, dirs, files in os.walk("."):
        dirs[:] = [d for d in dirs if d not in (".git", "node_modules")]
        for f in sorted(files):
            if f.endswith((".mq5", ".mqh")):
                found.append(os.path.join(root, f))
    return found


def main(argv):
    targets = argv[1:] or discover()
    if not targets:
        print("Nenhum arquivo .mq5/.mqh encontrado.")
        return 0

    rep = Report()
    for path in targets:
        if not os.path.exists(path):
            rep.error(path, 0, "arquivo não encontrado")
            continue
        np_, nd, nc = check_file(path, rep)
        print(f"Verificado {path}: {np_} protótipos, {nd} definições, "
              f"{nc} chamadas distintas")

    if rep.warnings:
        print(f"\n--- AVISOS ({len(rep.warnings)}) ---")
        for path, line, msg in rep.warnings:
            loc = f"{path}:{line}" if line else path
            print(f"  {loc}: {msg}")

    if rep.errors:
        print(f"\n--- ERROS ({len(rep.errors)}) ---")
        for path, line, msg in rep.errors:
            loc = f"{path}:{line}" if line else path
            print(f"  {loc}: {msg}")
        print(f"\nFALHOU: {len(rep.errors)} erro(s).")
        return 1

    print(f"\nOK: nenhum erro. {len(rep.warnings)} aviso(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

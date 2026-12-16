#!/usr/bin/env python3
"""tests/werkzeuge/kernkarte/kernkarte.py – Kernkarte: je Kernfunktion Datei, Aufrufer in R, Python und Julia,
erreichte Exporte, Katalogfälle, Zufallsfamilien und Aufrufe von sl_r_*.

    python3 tests/werkzeuge/kernkarte/kernkarte.py <repo> --out <ordner> [--jobs N]

Schreibt <ordner>/kernkarte.tsv (eine Zeile je Kernfunktion, research_vec je Operation, Art-Verteiler je Art) und
<ordner>/kernkarte.md (Zählungen, Angaben zur Übersetzung, offene Bindungen).

Abhängigkeit: Kern und Bindungen kommen aus der Übersetzung mit clang (>= 15; geprüft mit 18.1.3): clang++ über die
Variable SIMLEV_CLANGXX, sonst clang++-18 oder clang++ im PATH; dazu die Kopfdateien von R (SIMLEV_R_INCLUDE, sonst
`R CMD config --cppflags`) und Python (SIMLEV_PY_INCLUDE, sonst sysconfig des laufenden Python). Fehlt eines davon oder
schlägt eine Übersetzung fehl, bricht das Werkzeug mit KernkarteFehler ab (Kommandozeile: Meldung, Ende 2) und schreibt
keine Karte; eine Karte allein aus dem Quelltext gibt es nicht. Die Sprachschichten (Karte.G) brauchen clang nicht;
übersetzt wird erst beim ersten Zugriff auf Kern oder Bindungen. Jede Übersetzungseinheit läuft in einem eigenen
Prozess (kernkarte_ir.py: clang -S -emit-llvm -O0 -Xclang -disable-llvm-passes -g, IR aus der Pipe zeilenweise
verdichtet, nichts auf der Platte), höchstens --jobs bzw. SIMLEV_KERNKARTE_JOBS gleichzeitig (Standard min(2, Kerne)).
Sonst nur Standardbibliothek; baut keine Pakete und startet nichts außer clang (und R für die Kopfdateien).

Vorgehen:
  Kern        core/*.h, core/*.cpp ohne cabi_*. Knoten (Datei, Name ohne Vorlagenargumente): Definitionen aus der
              Übersetzung (auch Konstruktoren ``Klasse``, Destruktoren ``~Klasse`` und Operatoren ``operator+=``, auch
              vom Compiler erzeugte) und aus dem Quelltext (Definitionen, die in der Übersetzung fehlen, bleiben als
              Knoten ohne Kanten und stehen in kernkarte.md). Überladungen und gleichnamige Elemente einer Datei sind
              ein Knoten (Zeile: erste Definition laut Übersetzung, geschriebene vor erzeugten; ohne Übersetzung die
              erste im Text). Kanten aus der LLVM-IR aller Einheiten (Kern, Bindungen): direkte Aufrufe –
              Elementaufrufe über den Typ des Objekts, freie Aufrufe auf die in der Einheit sichtbare Definition,
              Makros nach ihrer Expansion, implizite Aufrufe von Konstruktoren, Destruktoren und Operatoren –,
              Funktionsadressen im Rumpf (Argument, Zuweisung, Zeigerfeld), Bezüge auf globale Tabellen mit
              Funktionsadressen (auch aus anderen Dateien) und Durchreichung über Funktionen außerhalb des Repositorys
              (z. B. std::vector<slc_sum> → slc_sum). Lambdas und lokale Klassen gehören zur umschließenden Funktion;
              ruft eine Vorlage das Lambda einer anderen Funktion zurück, ist das keine Kante. Lokale Namen,
              Feldzugriffe und Kommentare erzeugen keine Kanten. Kopien unter r/src, python/src/core, julia/deps/core
              zählen als core/<name>, wenn bytegleich.
              Der Verteiler research_vec (in der Kerndatei, die ihn definiert) wird je `case` der obersten
              switch-Ebene zerlegt (Zeile research_vec#<op>; mehrere Marken vor einem Abschnitt teilen ihn); jede
              Operation erreicht die Funktionen, deren Aufruf im Abschnitt steht (Ort des Aufrufs in der IR: Zeile,
              Spalte; Zweige rv_op_<n> in den Kopfkernen).
              Art-Verteiler: Wähler (int) par[0] in einer Variablen (const int art = (int) par[0]; auch andere Namen)
              mit switch über den Wähler, oder mit Vergleichen if (art == K) … / art != K, oder ein Wählerparameter
              mit switch, an den ein Aufruf im Kern (int) par[0] übergibt. Je Art ein Knoten <name>#<art> (gemeinsamer
              Code außerhalb des switch und Abschnitt der Art; mehrere Marken teilen einen Abschnitt; bei Vergleichen
              der Rumpf ohne die Blöcke der übrigen Arten); reicht der Abschnitt einer Operation par unverändert (über
              Hüllen rv_op_<n>, zuletzt auch als (int) par[0] an einen Wählerparameter) an einen Art-Verteiler, gibt es
              je Art einen Knoten research_vec#<op>/<art>. Hüllen und Verteiler laufen dort mit (sie erscheinen als
              erreicht), ihre Kanten zu den übrigen Arten nicht.
  Bindungen   Einstiege aus der Übersetzung: R die Tabelle R_CallMethodDef in r/src/init.cpp (Name -> Funktion,
              auch die Hülle auslass_t<…, &C_x>::call mit na_auslass), Python die Tabellen PyMethodDef in
              python/src/_ext*.cpp, Julia die ccall-Symbole der Sprachschicht, aufgelöst auf extern sichtbare
              Definitionen gleichen Symbols (core/cabi_*.cpp, auch Kerndateien). Von dort über alle Funktionen
              außerhalb des Kerns (auch Kopfdateien wie core/cabi_iho.h, r/src/simlev_capi.h, python/src/_ext_common.h
              und init.cpp) bis zur ersten Kernfunktion. Symbole ohne Definition sind offen (kernkarte.md), nie ein
              Kern-Name gleichen Namens.
  Sprachen    R: Zuweisungen auf oberster Ebene in r/R/*.R, Aufrufe name( sowie Bezüge auf .namen und C_-Symbole;
              Python: ast je Modul (Klassen erreichen alle ihre Methoden), Importnamen werden aufgelöst;
              Julia: Definitionen auf oberster Ebene in julia/src/**/*.jl, ccall((:sym, …)), @eval-Schleifen mit
              Symbolpaaren. research_vec: eine Funktion bindet nur die Operationen, die sie wörtlich nennt
              (erstes Argument als ganze Zahl); Weiterreicher (op als Variable) binden research_vec ohne Operation.
              Art: erstes Element von par (c(3, …), [3.0, …], Float64[3, …], auch über eine einmal zugewiesene
              lokale Variable); wörtlich → research_vec#<op>/<art>. Ist die Art ein Parameter der Funktion (Art-Hülle,
              z. B. .dep_rv(art, …)), binden die Aufrufer die Art, die sie übergeben; die Hülle selbst bindet die
              Operation mit allen Arten nur, wenn sie der Ausgangspunkt ist (interne Funktion). Aufrufstellen ohne
              bestimmbare Art binden die Operation mit allen Arten.
  Exporte     R: export() und S3method() in r/NAMESPACE; Python: __all__ in simlev/__init__.py; Julia: export in
              julia/src (ohne r/). Erreicht = transitiv über Aufrufe der Sprachschicht, Bindungen und Kernaufrufe.
  Intern      nicht exportierte Funktionen, die die Kernfunktion erreichen: R ``r_intern`` (Name), Python ``py_intern``
              und Julia ``jl_intern`` (Name ohne Modul, z. B. ``eigen_sym`` für ``simlev._pz_gla.eigen_sym``,
              ``_rolling_returns`` für ``_dsh_dashboard._rolling_returns``); so lassen sich Fälle, die interne Funktionen
              direkt rufen, den Kernfunktionen zuordnen.
  Katalog     tests/*/faelle/*.jsonl.gz: Code der Felder r, py, jl (auch Tabellenzeilen) → gerufene Funktionen.
  Zufall      tests/werkzeuge/gleichlauf/*_fuzz.R: im Text genannte R-Funktionen des Pakets (ohne eigene Hilfen).
"""
import argparse
import ast
import bisect
import collections
import concurrent.futures
import glob
import gzip
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import sysconfig
import time

# ----------------------------------------------------------------------------------------------------------------------
# C/C++

C_KW = {"if", "for", "while", "switch", "return", "sizeof", "catch", "do", "else", "case", "new", "delete", "throw",
        "static_cast", "reinterpret_cast", "const_cast", "dynamic_cast", "decltype", "alignof", "alignas", "noexcept",
        "defined", "__attribute__", "__declspec", "operator", "typeid", "static_assert", "template", "using",
        "typedef", "default", "goto", "asm", "__asm__", "explicit"}
_C_TOK = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'', re.S)


def _blank(s):
    return re.sub(r"[^\n]", " ", s)


def c_strip(text):
    """Kommentare und Zeichenketten leeren (Zeilen bleiben), Präprozessorzeilen leeren; extern "C" bleibt erkennbar."""
    text = text.replace('extern "C"', 'extern_C__ ')

    def rep(m):
        s = m.group(0)
        if s[0] in "\"'":
            return s[0] + _blank(s[1:-1]) + s[-1] if len(s) >= 2 else s
        return _blank(s)
    t = _C_TOK.sub(rep, text)
    out, cont = [], False
    for ln in t.split("\n"):
        if cont or ln.lstrip().startswith("#"):
            cont = ln.rstrip().endswith("\\")
            out.append("")
        else:
            out.append(ln)
    return "\n".join(out)


class Lines:
    def __init__(self, text):
        self.starts = [0] + [m.end() for m in re.finditer(r"\n", text)]

    def line(self, pos):
        return bisect.bisect_right(self.starts, pos)


_TAIL_OK = re.compile(r"^(\s|const\b|noexcept\b|override\b|final\b|mutable\b|throw\s*\(\s*\)|->\s*[\w:<>,\s\*&]+)*"
                      r"(:.*)?$", re.S)


def _func_name(header):
    """Name einer Funktionsdefinition aus dem Kopf vor `{`, sonst None."""
    depth, i, n = 0, 0, len(header)
    # erstes Bezeichner( auf Klammertiefe 0
    for m in re.finditer(r"[()]|\b([A-Za-z_]\w*)\s*(?=\()", header):
        tok = m.group(0)
        if tok == "(":
            depth += 1
            continue
        if tok == ")":
            depth -= 1
            continue
        if depth != 0:
            continue
        name = m.group(1)
        if name in C_KW or name.startswith("__"):
            continue
        pre = header[:m.start()]
        if "=" in re.sub(r"==|<=|>=|!=|operator\s*\S+", "", pre):
            return None
        # passende schließende Klammer
        j, d = m.end(), 0
        while j < n:
            if header[j] == "(":
                d += 1
            elif header[j] == ")":
                d -= 1
                if d == 0:
                    break
            j += 1
        if j >= n:
            return None
        if _TAIL_OK.match(header[j + 1:]):
            return name
        return None
    return None


def c_functions(text):
    """Definitionen: Liste von (name, zeile, rumpf_start, rumpf_ende) im geleerten Text."""
    t = text
    L = Lines(t)
    defs, stack, last = [], [], 0
    for m in re.finditer(r"[{};]", t):
        ch, p = m.group(0), m.start()
        if stack and stack[-1][0] in "FN":
            if ch == "{":
                stack.append(("N", p, None))
            elif ch == "}":
                kind, start, name = stack.pop()
                if kind == "F":
                    defs.append((name, L.line(start_name_pos[start]), start + 1, p))
                    last = p + 1
            continue
        if ch == ";":
            last = p + 1
        elif ch == "}":
            if stack:
                stack.pop()
            last = p + 1
        else:
            header = t[last:p]
            hs = " ".join(header.split())
            if re.search(r"\bnamespace(\s+[\w:]+)?\s*$", hs) or re.search(r"extern_C__\s*$", hs):
                stack.append(("T", p, None))
            elif re.search(r"\b(struct|class)\s+\w+[^;()]*$", hs) and "(" not in hs:
                stack.append(("T", p, None))
            else:
                name = _func_name(header)
                if name:
                    mm = list(re.finditer(r"\b%s\s*\(" % re.escape(name), header))
                    start_name_pos[p] = last + (mm[0].start() if mm else 0)
                    stack.append(("F", p, name))
                else:
                    stack.append(("N", p, None))
            last = p + 1
    return defs


start_name_pos = {}

_CALL = re.compile(r"\b([A-Za-z_]\w*)\s*\(")


def c_calls(body):
    return {m.group(1) for m in _CALL.finditer(body) if m.group(1) not in C_KW}


def vorlagen_aufrufe(t, b0, body):
    """Namen f in v.f( bzw. v->f(, wo v ein Parameter vom Typ eines Vorlagenparameters ist (template <class C>)."""
    p = start_name_pos.get(b0 - 1)
    if p is None:
        return set()
    k0 = max(t.rfind(";", 0, p), t.rfind("}", 0, p), t.rfind("{", 0, p)) + 1
    typen = set()
    for m in re.finditer(r"\btemplate\s*<([^>]*)>", t[k0:p]):
        typen |= set(re.findall(r"\b(?:class|typename)\s+([A-Za-z_]\w*)", m.group(1)))
    out = set()
    for ty in typen:
        for v in re.findall(r"\b%s\s*(?:const\s*)?[&*]+\s*([A-Za-z_]\w*)" % re.escape(ty), t[p:b0]):
            out |= set(re.findall(r"(?<![\w.])%s\s*(?:\.|->)\s*([A-Za-z_]\w*)\s*\(" % re.escape(v), body))
    return out - C_KW


_NICHT_TYP = C_KW | {"else", "case", "do", "goto", "new", "delete", "throw", "break", "continue", "public", "private",
                     "protected", "co_return", "co_yield", "co_await"}
_DEKL = re.compile(r"(?:(?:const|static|constexpr|volatile|unsigned|signed|long|short|struct|typename)\s+)*"
                   r"([A-Za-z_]\w*(?:\s*::\s*[A-Za-z_]\w*)*)\s*(?:<(?:[^<>;{}()]|<[^<>;{}()]*>)*>)?"
                   r"(?:\s*\bconst\b)?(?:\s*[*&]+\s*|\s+)(?:const\s+)?([A-Za-z_]\w*)\s*(?=([=;({\[,]|:(?!:)))")
_SKALAR = {"int", "double", "float", "char", "bool", "long", "short", "unsigned", "signed", "auto", "size_t", "int64_t",
           "int32_t", "uint64_t", "uint32_t", "uint8_t", "ptrdiff_t", "ldouble", "slc_sum"}
_ANFANG = re.compile(r"[;{}]|\bfor\s*\(|(?<![:?]):(?!:)")


def c_params(text):
    """Namen der Parameter einer Parameterliste (Inhalt der Klammern), Reihenfolge wie im Text."""
    out = []
    for piece, _ in split_top(text):
        piece = re.sub(r"=.*$", "", piece, flags=re.S).strip()
        if not piece or piece in ("void", "..."):
            continue
        m = re.search(r"\(\s*[*&]+\s*([A-Za-z_]\w*)\s*\)\s*\(", piece)        # Funktionszeiger (*f)(…)
        if m:
            out.append(m.group(1))
            continue
        piece = re.sub(r"\[[^\]]*\]\s*$", "", piece).strip()
        m = re.search(r"([A-Za-z_]\w*)\s*$", piece)
        if m and len(re.findall(r"[A-Za-z_]\w*", piece)) > 1:
            out.append(m.group(1))
    return out


def kopf_params(kopf, name):
    """Parameter aus dem Kopf einer Definition (Text vor `{`)."""
    m = list(re.finditer(r"\b%s\s*\(" % re.escape(name), kopf))
    if not m:
        return []
    return c_params(paren_body(kopf, m[0].end() - 1))


def lokale_namen(body, params=()):
    """Parameter und im Rumpf deklarierte Namen: Variablen (auch std::vector<int> v(n)), Lambdas (auto f = […](…){…}),
    Parameter der Lambdas und Schleifenvariablen (for (T v : …)); Deklarationen am Anfang einer Anweisung (nach ; { } :,
    im Kopf von for). Sie sind keine Funktionen."""
    out = set(params)
    starts = [0] + [m.end() for m in _ANFANG.finditer(body)]
    for s in starts:
        m = _DEKL.match(body, s)
        if not m:
            mm = re.match(r"\s+", body[s:])
            if mm:
                m = _DEKL.match(body, s + mm.end())
        if not m or m.group(1).split("::")[0].strip() in _NICHT_TYP or m.group(2) in C_KW:
            continue
        typ = body[m.start(1):m.start(2)]
        if m.group(3) == "(" and not ("<" in typ or "::" in typ or m.group(1) in _SKALAR):
            continue                # T name(…) nur mit Vorlage, Namensraum oder Grundtyp (sonst Makro + Aufruf)
        out.add(m.group(2))
    for m in re.finditer(r"\]\s*\(", body):                           # Parameter der Lambdas
        out |= set(c_params(paren_body(body, m.end() - 1)))
    return out


def c_calls_ohne_lokale(body, lokal):
    """Aufrufe im Rumpf ohne lokale Namen und ohne Namen, die nur als std::f( gerufen werden (Standardbibliothek, keine
    Kernfunktion gleichen Namens); Elementaufrufe (.f(, ->f(, X::f() bleiben auch bei gleichem lokalem Namen."""
    calls = c_calls(body)
    mitglied, std, sonst = set(), set(), set()
    for m in _CALL.finditer(body):
        vor = body[max(0, m.start() - 40):m.start()].rstrip()
        if re.search(r"\bstd\s*::$", vor):
            std.add(m.group(1))
        else:
            sonst.add(m.group(1))
            if vor.endswith((".", "->", "::")):
                mitglied.add(m.group(1))
    return calls - (lokal - mitglied) - (std - sonst)


_ART_VAR = re.compile(r"\b([A-Za-z_]\w*)\s*=\s*\(\s*int\s*\)\s*par\s*\[\s*0\s*\]")
_PAR0 = re.compile(r"\(\s*int\s*\)\s*par\s*\[\s*0\s*\]")


def _klammer_ende(text, j):
    """Position hinter der Klammer, die zur öffnenden Klammer text[j] ( `(` oder `{` ) gehört (sonst len(text))."""
    auf = text[j]
    zu = ")" if auf == "(" else "}"
    d = 0
    for i in range(j, len(text)):
        if text[i] == auf:
            d += 1
        elif text[i] == zu:
            d -= 1
            if d == 0:
                return i + 1
    return len(text)


def _ohne(bereiche, weg):
    """Bereiche [(anfang, ende)] ohne die Bereiche in weg."""
    out = list(bereiche)
    for ws, we in weg:
        neu = []
        for s, e in out:
            if we <= s or ws >= e:
                neu.append((s, e))
                continue
            if s < ws:
                neu.append((s, ws))
            if we < e:
                neu.append((we, e))
        out = neu
    return out


def art_switch(body, waehler=None):
    """Art-Verteiler: Wähler = (int) par[0] in einer Variablen (`const int art = (int) par[0];`, auch andere Namen) oder
    der Parameter waehler; `switch (<wähler>) { case …}` → (anfang, ende) des switch im Rumpf (ende hinter der
    schließenden Klammer), sonst None."""
    if waehler is None:
        m = _ART_VAR.search(body)
        if not m:
            return None
        waehler = m.group(1)
    m = re.search(r"\bswitch\s*\(\s*%s\s*\)\s*\{" % re.escape(waehler), body)
    if not m:
        return None
    return m.start(), _klammer_ende(body, m.end() - 1)


def art_bereiche(body, waehler=None):
    """Abschnitte je Art eines Art-Verteilers im Rumpf: {art: (stelle der Marke, [(anfang, ende), …])} oder None.

    switch über den Wähler (art_switch): je Marke der Code außerhalb des switch und der Abschnitt der Marke (mehrere
    Marken vor einem Abschnitt teilen ihn; default bleibt ohne eigenen Knoten). Ohne switch, nur mit Wählervariable aus
    (int) par[0] und Vergleichen `if (<v> == K) …` bzw. `<v> != K`: je K der Rumpf ohne die Anweisungen
    `if (<v> == J) …` der übrigen J; endet der eigene Block mit return, nur der Code davor und der Block."""
    sw = art_switch(body, waehler)
    if sw:
        rel = switch_bereiche(body[sw[0]:sw[1]])
        marken = {int(m.group(1)): m.start() for m in re.finditer(r"\bcase\s+(\d+)\s*:", body[sw[0]:sw[1]])}
        return {a: (sw[0] + marken.get(a, 0), [(0, sw[0]), (sw[1], len(body)), (sw[0] + s, sw[0] + e)])
                for a, (s, e) in rel.items()}
    if waehler is not None:
        return None
    m = _ART_VAR.search(body)
    if not m:
        return None
    v = re.escape(m.group(1))
    gleich = list(re.finditer(r"\bif\s*\(\s*%s\s*==\s*(\d+)\s*\)" % v, body))
    ungleich = list(re.finditer(r"\b%s\s*!=\s*(\d+)\b" % v, body))
    if not gleich and not ungleich:
        return None
    bloecke = []                                  # (K, anfang, ende, endet mit return)
    for g in gleich:
        j = g.end()
        while j < len(body) and body[j].isspace():
            j += 1
        if j < len(body) and body[j] == "{":
            e = _klammer_ende(body, j)
            innen = body[j + 1:e - 1]
        else:
            e = body.find(";", j) + 1 or len(body)
            innen = body[j:e]
        bloecke.append((int(g.group(1)), g.start(), e, bool(re.search(r"\breturn\b[^;{}]*;\s*$", innen))))
    out = {}
    for K in sorted({int(x.group(1)) for x in gleich} | {int(x.group(1)) for x in ungleich}):
        eigen = [b for b in bloecke if b[0] == K]
        ende = eigen[0][2] if eigen and eigen[0][3] else len(body)
        weg = [(s, e) for J, s, e, _ in bloecke if J != K]
        marke = eigen[0][1] if eigen else min(x.start() for x in ungleich if int(x.group(1)) == K)
        out[K] = (marke, _ohne([(0, ende)], weg))
    return out


def aufruf_args(text, name):
    """Argumentlisten aller Aufrufe name(…) im Text: [[arg, …], …] (Elementaufrufe ausgenommen)."""
    out = []
    for m in re.finditer(r"(?<![\w.])(?<!->)(?<!::)%s\s*\(" % re.escape(name), text):
        out.append([a.strip() for a, _ in split_top(paren_body(text, m.end() - 1))])
    return out


def _switch_marken(body):
    """Marken der obersten switch-Ebene: ([(op oder None, anfang, ende)], ende des switch)."""
    depth, labels, sw_end = 0, [], None
    sw_open = None
    for m in re.finditer(r"[{}]|\bcase\s+(\d+)\s*:|\bdefault\s*:", body):
        tok = m.group(0)
        if tok == "{":
            depth += 1
            if sw_open is None:
                sw_open = depth
        elif tok == "}":
            if depth == sw_open:
                sw_end = m.start()
                break
            depth -= 1
        elif depth == sw_open:
            labels.append((int(m.group(1)) if m.group(1) else None, m.start(), m.end()))
    if sw_end is None:
        sw_end = len(body)
    return labels, sw_end


def switch_cases(body):
    """research_vec: Abschnitte je `case` auf der obersten switch-Ebene → {op: abschnitt}."""
    labels, sw_end = _switch_marken(body)
    seg = {}
    nxt = ""
    for i in range(len(labels) - 1, -1, -1):
        op, s, e = labels[i]
        end = labels[i + 1][1] if i + 1 < len(labels) else sw_end
        txt = body[e:end]
        if not txt.strip():
            txt = nxt
        nxt = txt
        if op is not None:
            seg[op] = txt
    return seg


def switch_bereiche(body):
    """Wie switch_cases, aber je `case` der Bereich (anfang, ende) des Abschnitts im Text → {op: (anfang, ende)}."""
    labels, sw_end = _switch_marken(body)
    seg = {}
    nxt = None
    for i in range(len(labels) - 1, -1, -1):
        op, s, e = labels[i]
        end = labels[i + 1][1] if i + 1 < len(labels) else sw_end
        rng = (e, end)
        if not body[e:end].strip():
            rng = nxt or (e, e)
        nxt = rng
        if op is not None:
            seg[op] = rng
    return seg


# ----------------------------------------------------------------------------------------------------------------------
# Kern und Bindungen: Text (Zeilen, Parameter, Rümpfe, Abschnitte der Verteiler) und Compiler (Kanten)

def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


class CGraph:
    """Funktionen einer Gruppe von C/C++-Dateien aus dem Quelltext: Schlüssel (datei, name). Liefert Zeilen, Parameter,
    Rümpfe und die Abschnitte der Verteiler (research_vec je Operation, Art-Verteiler je Art) als Bereiche im Text; die
    Kanten kommen aus der Übersetzung (IRGraph). calls/ids/tcalls sind die Namen im Text (nur zur Auskunft)."""

    def __init__(self, files, root, verteiler=None):
        self.defs = {}           # (datei, name) -> dict(zeile, calls, ids, tcalls, params, rumpf)
        self.by_name = collections.defaultdict(list)
        self.rv_ops = {}         # op -> Namen im Abschnitt (research_vec)
        self.rv_key = None
        self.rv_text = {}        # op -> Text des Abschnitts (research_vec)
        self.rv_bereiche = {}    # op -> [(anfang, ende)] im geleerten Text der Datei des Verteilers
        self.arten = {}          # (datei, name) eines Art-Verteilers -> {art: dict(zeile, text, bereiche, …)}
        self.waehler = {}        # (datei, name) eines Verteilers mit Wählerparameter -> Index des Parameters
        self.incl = {}           # datei -> eingebundene Dateien derselben Gruppe (#include "…")
        self.text = {}           # datei -> geleerter Text
        self.roh = {}            # datei -> Quelltext
        self.text_defs = set()   # Schlüssel mit Definition im Text
        kandidaten = []          # (k, Index des Parameters, Rumpf-Anfang, Rumpf, Text) für Wählerparameter
        for f in files:
            rel = os.path.relpath(f, root)
            raw = read(f)
            self.roh[rel] = raw
            self.incl[rel] = {os.path.join(os.path.dirname(rel), x)
                              for x in re.findall(r'^[ \t]*#[ \t]*include[ \t]*"([^"]+)"', raw, re.M)}
            t = c_strip(raw)
            self.text[rel] = t
            start_name_pos.clear()
            for name, zeile, b0, b1 in c_functions(t):
                body = t[b0:b1]
                k = (rel, name)
                params = kopf_params(t[start_name_pos.get(b0 - 1, b0):b0], name)
                lokal = lokale_namen(body, params)
                ids = set(re.findall(r"\b[A-Za-z_]\w*\b", body)) - lokal
                calls = c_calls_ohne_lokale(body, lokal)
                tcalls = vorlagen_aufrufe(t, b0, body)
                if k in self.defs:          # Überladung: Namen zusammenführen, erste Zeile bleibt
                    self.defs[k]["calls"] |= calls
                    self.defs[k]["ids"] |= ids
                    self.defs[k]["tcalls"] |= tcalls
                    continue
                self.defs[k] = {"zeile": zeile, "calls": calls, "ids": ids, "tcalls": tcalls, "params": params,
                                "rumpf": body}
                self.text_defs.add(k)
                self.by_name[name].append(k)
                if verteiler and name == verteiler and self.rv_key is None:
                    self.rv_key = k
                    ber = switch_bereiche(body)
                    for op, seg in switch_cases(body).items():
                        self.rv_ops[op] = c_calls_ohne_lokale(seg, lokal)
                        self.rv_text[op] = seg
                        s, e = ber[op]
                        self.rv_bereiche[op] = [(b0 + s, b0 + e)]
                if "par" in params:
                    ab = art_bereiche(body)
                    if ab:
                        self._arten_setzen(k, t, b0, body, lokal, ab)
                for i, p in enumerate(params):
                    if p != "par" and re.search(r"\bswitch\s*\(\s*%s\s*\)\s*\{" % re.escape(p), body):
                        kandidaten.append((k, i, b0, body, t, lokal))
        # Verteiler mit Wählerparameter: nur wenn ein Aufruf im Kern (int) par[0] an diese Stelle setzt
        for k, i, b0, body, t, lokal in kandidaten:
            if k in self.arten:
                continue
            gerufen = False
            for d in self.defs.values():
                if k[1] in d["rumpf"] and any(len(a) > i and _PAR0.fullmatch(a[i])
                                               for a in aufruf_args(d["rumpf"], k[1])):
                    gerufen = True
                    break
            if gerufen:
                ab = art_bereiche(body, self.defs[k]["params"][i])
                if ab:
                    self.waehler[k] = i
                    self._arten_setzen(k, t, b0, body, lokal, ab)

    def _arten_setzen(self, k, t, b0, body, lokal, ab):
        arten = {}
        for a, (marke, bereiche) in ab.items():
            txt = " ".join(body[s:e] for s, e in bereiche)
            arten[a] = {"zeile": t.count("\n", 0, b0 + marke) + 1,
                        "calls": c_calls_ohne_lokale(txt, lokal),
                        "ids": set(re.findall(r"\b[A-Za-z_]\w*\b", txt)) - lokal,
                        "tcalls": vorlagen_aufrufe(t, b0, txt), "text": txt,
                        "bereiche": [(b0 + s, b0 + e) for s, e in bereiche]}
        self.arten[k] = arten

    def resolve(self, name, from_file):
        ks = self.by_name.get(name)
        if not ks:
            return []
        same = [k for k in ks if k[0] == from_file]
        return same or ks

    def sicht(self, datei):
        """Die Datei und die Dateien der Gruppe, die sie transitiv einbindet."""
        seen, st = {datei}, [datei]
        while st:
            for y in self.incl.get(st.pop(), ()):
                if y in self.incl and y not in seen:
                    seen.add(y)
                    st.append(y)
        return seen


def rv_node(rv_key, op):
    """Knoten einer Operation des Verteilers: (Datei des Verteilers, research_vec#<op>)."""
    return (rv_key[0], "research_vec#%d" % op)


def art_node(k, art):
    """Knoten einer Art eines Art-Verteilers k: (Datei, <name>#<art>) = gemeinsamer Code und Abschnitt der Art."""
    return (k[0], "%s#%d" % (k[1], art))


def op_art_node(rv_key, op, art):
    """Knoten einer Operation des Verteilers mit wörtlicher Art: (Datei des Verteilers, research_vec#<op>/<art>)."""
    return (rv_key[0], "research_vec#%d/%d" % (op, art))


# ----------------------------------------------------------------------------------------------------------------------
# Übersetzung mit clang: Definitionen und Kanten je Übersetzungseinheit (kernkarte_ir.py), zusammengeführt

class KernkarteFehler(RuntimeError):
    """Die Kernkarte lässt sich nicht aufbauen (clang, Kopfdateien oder eine Übersetzung fehlen). Es gibt keine
    Ersatzkarte aus dem Quelltext."""


# Schalter wie r/src/Makevars, python/setup.py und julia/deps/build.jl (Linux): gnu++17, SIMLEV_FP_CONTRACT_BY_FLAG,
# SLC_THREADS, -pthread, kein Zusammenziehen zu fma, kein fast-math. Ohne -DNDEBUG-Abhängigkeit im Kern.
BAU_SCHALTER = ["-std=gnu++17", "-DSIMLEV_FP_CONTRACT_BY_FLAG=1", "-DSLC_THREADS", "-pthread", "-ffp-contract=off",
                "-fno-fast-math"]
CLANG_MIN = 15
_HIER = os.path.dirname(os.path.abspath(__file__))
KOPIEN = ("r/src/", "python/src/core/", "julia/deps/core/")


def clang_finden():
    """(Pfad, Versionszeile) von clang++: Variable SIMLEV_CLANGXX, sonst clang++-18 oder clang++ im PATH."""
    if os.environ.get("SIMLEV_CLANGXX"):
        kand = [os.environ["SIMLEV_CLANGXX"]]
    else:
        kand = ["clang++-18", "clang++"]
    for k in kand:
        pfad = shutil.which(k)
        if not pfad:
            continue
        try:
            v = subprocess.run([pfad, "--version"], capture_output=True, text=True, timeout=120).stdout
        except (OSError, subprocess.SubprocessError):
            continue
        m = re.search(r"clang version (\d+)\.", v)
        if not m:
            continue
        if int(m.group(1)) < CLANG_MIN:
            raise KernkarteFehler("kernkarte: %s ist clang %s; nötig ist clang >= %d" % (pfad, m.group(1), CLANG_MIN))
        return pfad, v.splitlines()[0].strip()
    raise KernkarteFehler("kernkarte: clang++ nicht gefunden (gesucht: %s; Variable SIMLEV_CLANGXX). Die Kernkarte "
                          "braucht den Compiler; ohne ihn entsteht keine Karte." % ", ".join(kand))


def r_kopf():
    """Ordner mit Rinternals.h: Variable SIMLEV_R_INCLUDE, sonst `R CMD config --cppflags`, sonst R.home('include')."""
    kand = []
    if os.environ.get("SIMLEV_R_INCLUDE"):
        kand.append(os.environ["SIMLEV_R_INCLUDE"])
    else:
        for cmd in (["R", "CMD", "config", "--cppflags"], ["Rscript", "-e", "cat(R.home('include'))"]):
            if not shutil.which(cmd[0]):
                continue
            try:
                out = subprocess.run(cmd, capture_output=True, text=True, timeout=300).stdout
            except (OSError, subprocess.SubprocessError):
                continue
            kand += re.findall(r"-I(\S+)", out) or out.split()
    for d in kand:
        if os.path.exists(os.path.join(d, "Rinternals.h")):
            return d
    raise KernkarteFehler("kernkarte: Kopfdateien von R (Rinternals.h) nicht gefunden (Variable SIMLEV_R_INCLUDE)")


def py_kopf():
    """Ordner mit Python.h: Variable SIMLEV_PY_INCLUDE, sonst sysconfig des laufenden Python."""
    d = os.environ.get("SIMLEV_PY_INCLUDE") or sysconfig.get_paths().get("include") or ""
    if os.path.exists(os.path.join(d, "Python.h")):
        return d
    raise KernkarteFehler("kernkarte: Python.h nicht gefunden (%s; Variable SIMLEV_PY_INCLUDE)" % d)


def einheiten(root, rinc, pyinc):
    """Übersetzungseinheiten: (gruppe, arbeitsordner, quelle, Schalter -I …). Kern core/*.cpp ohne cabi_*, Julia
    core/cabi_*.cpp, R r/src/*.cpp ohne Kopien aus core/ (b_*.cpp, init.cpp), Python python/src/*.cpp."""
    core = os.path.join(root, "core")
    corebase = set(os.listdir(core))
    out = []
    for f in sorted(glob.glob(os.path.join(core, "*.cpp"))):
        b = os.path.basename(f)
        out.append(("Julia" if b.startswith("cabi_") else "Kern", core, b, ["-I" + core]))
    rsrc = os.path.join(root, "r", "src")
    for f in sorted(glob.glob(os.path.join(rsrc, "*.cpp"))):
        b = os.path.basename(f)
        if b not in corebase:
            out.append(("R", rsrc, b, ["-I" + rsrc, "-I" + rinc]))
    psrc = os.path.join(root, "python", "src")
    for f in sorted(glob.glob(os.path.join(psrc, "*.cpp"))):
        out.append(("Python", psrc, os.path.basename(f), ["-I" + psrc, "-I" + pyinc]))
    return out


def ir_lauf(root, jobs=None):
    """Übersetzt alle Einheiten (je ein Prozess kernkarte_ir.py mit clang, höchstens jobs gleichzeitig; Standard
    SIMLEV_KERNKARTE_JOBS oder min(2, Kerne)) → (Liste der verdichteten Einheiten, Angaben)."""
    clang, version = clang_finden()
    rinc, pyinc = r_kopf(), py_kopf()
    E = einheiten(root, rinc, pyinc)
    if not jobs:
        jobs = int(os.environ.get("SIMLEV_KERNKARTE_JOBS") or 0) or min(2, os.cpu_count() or 1)
    worker = os.path.join(_HIER, "kernkarte_ir.py")

    def eins(e):
        gruppe, cwd, src, inc = e
        cmd = [sys.executable, "-I", "-B", worker, clang, root, cwd, src] + inc + BAU_SCHALTER
        p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        if p.returncode != 0:
            raise KernkarteFehler("kernkarte: Übersetzung von %s fehlgeschlagen:\n%s" % (
                os.path.relpath(os.path.join(cwd, src), root), p.stderr[-3000:]))
        d = json.loads(p.stdout)
        d["gruppe"] = gruppe
        return d
    ex = concurrent.futures.ThreadPoolExecutor(max_workers=jobs)
    try:
        tus = list(ex.map(eins, E))
    except BaseException:
        ex.shutdown(wait=True, cancel_futures=True)     # wartende Einheiten nicht mehr starten
        raise
    ex.shutdown(wait=True)
    return tus, {"clang": clang, "version": version, "einheiten": len(E), "jobs": jobs,
                 "schalter": " ".join(BAU_SCHALTER), "r_include": rinc, "py_include": pyinc}


def einfacher_name(n):
    """Name ohne Vorlagenargumente am Ende (auch operator()<…>; nicht bei operator<, operator<<, operator<=>)."""
    if not n or not n.endswith(">") or "<" not in n:
        return n
    d = 0
    for i in range(len(n) - 1, -1, -1):
        if n[i] == ">":
            d += 1
        elif n[i] == "<":
            d -= 1
            if d == 0:
                pre = n[:i].rstrip()
                if pre and not pre.endswith("operator"):
                    return pre
                return n
    return n


def kern_datei(datei):
    """Datei des Kerns: core/* ohne cabi_* (Bindungsschicht Julia)."""
    return datei.startswith("core/") and not os.path.basename(datei).startswith("cabi_")


class IRGraph:
    """Definitionen und Kanten aus der Übersetzung aller Einheiten.

    Rohknoten (datei, zeile, mangled): Definitionen in Dateien des Repositorys (Kopien unter r/src, python/src/core und
    julia/deps/core auf core/<name> abgebildet, wenn bytegleich). Lambdas und Elemente lokaler Klassen gehören zur
    umschließenden Funktion. Kanten: direkte Aufrufe, Funktionsadressen im Rumpf (Argument, Zuweisung, Zeigerfeld),
    Bezüge auf globale Tabellen mit Funktionsadressen (auch aus anderen Einheiten), Durchreichung über Funktionen
    außerhalb des Repositorys (std). Gerufene Symbole: Definition in derselben Einheit, sonst die extern sichtbare
    Definition gleichen Symbols. Ein Aufruf eines Lambdas einer anderen Funktion (Rückruf aus einer Vorlage) ist keine
    Kante: der Code gehört zu der Funktion, die das Lambda definiert und weitergibt. Projektion: (datei, Name ohne
    Vorlagenargumente)."""

    def __init__(self, root, tus, angaben=None):
        self.root = root
        self.angaben = dict(angaben or {})
        self.kopien_abw = set()
        corebase = set(os.listdir(os.path.join(root, "core")))
        memo, sha = {}, {}

        def h(p):
            if p not in sha:
                with open(p, "rb") as fh:
                    sha[p] = hashlib.sha256(fh.read()).hexdigest()
            return sha[p]

        def rel(p):
            if p in memo:
                return memo[p]
            r = os.path.relpath(p, root)
            if r.startswith(".."):
                r = None
            else:
                for c in KOPIEN:
                    b = r[len(c):]
                    if r.startswith(c) and "/" not in b and b in corebase:
                        if h(os.path.join(root, r)) == h(os.path.join(root, "core", b)):
                            r = "core/" + b
                        else:
                            self.kopien_abw.add(r)
                        break
            memo[p] = r
            return r
        self.info = {}                                     # Rohknoten -> (datei, zeile, name, künstlich)
        glob_def = collections.defaultdict(set)            # extern sichtbares Symbol -> Rohknoten
        glob_tab = {}                                      # extern sichtbare globale Variable -> Einheit
        tu_node = []
        for i, d in enumerate(tus):
            files, defs, tn = d["dateien"], d["defs"], {}
            for m, (n, fi, z, enc, intern, kuenstlich) in defs.items():
                x, seen = m, set()
                while defs.get(x) and defs[x][3] and defs[x][3] in defs and x not in seen:
                    seen.add(x)
                    x = defs[x][3]
                top = defs[x]
                rf = rel(files[top[1]]) if top[1] >= 0 else None
                if rf is None:
                    continue
                node = (rf, top[2], x)
                tn[m] = (node, x != m)
                if x == m:
                    self.info.setdefault(node, (rf, top[2], einfacher_name(top[0]) or m, top[5]))
                    if not intern:
                        glob_def[m].add(node)
            tu_node.append(tn)
            for g, (fr, gr, intern) in d["globale"].items():
                if not intern:
                    glob_tab.setdefault(g, i)
        self.glob_def = glob_def

        def ziele(i, m):
            if m in tu_node[i]:
                return [tu_node[i][m]]
            return [(nd, False) for nd in glob_def.get(m, ())]

        def tabelle(i, g, seen):
            """(Einheit, Funktion) im Initialisierer der globalen Variable g (und der globalen, auf die sie zeigt)."""
            if (i, g) in seen:
                return []
            seen.add((i, g))
            gl = tus[i]["globale"]
            if g not in gl:
                j = glob_tab.get(g)
                return tabelle(j, g, seen) if j is not None and j != i else []
            out = [(i, f) for f in gl[g][0]]
            for h_ in gl[g][1]:
                out += tabelle(i, h_, seen)
            return out
        self.roh = collections.defaultdict(lambda: collections.defaultdict(set))   # Rohknoten -> Rohknoten -> Arten
        self.orte = collections.defaultdict(list)          # Rohknoten -> [(Ziel, Art, Datei, Zeile, Spalte)]
        self.indirekt = collections.Counter()              # Rohknoten -> Aufrufe über Zeigerwerte
        self.rueckruf = 0
        for i, d in enumerate(tus):
            tn, files = tu_node[i], d["dateien"]
            for rufer, ziel, art, fi, z, sp in d["aufrufe"]:
                if rufer not in tn:
                    continue
                cn = tn[rufer][0]
                locf = rel(files[fi]) if fi >= 0 else None
                if art == "global":
                    zl = [t for j, f in tabelle(i, ziel, set()) for t in ziele(j, f)]
                    art = "tabelle"
                else:
                    zl = ziele(i, ziel)
                for t, gefaltet in zl:
                    if t == cn:
                        continue
                    if gefaltet:
                        self.rueckruf += 1
                        continue
                    self.roh[cn][t].add(art)
                    self.orte[cn].append((t, art, locf, z, sp))
            for rufer, z in d["indirekt"]:
                if rufer in tn:
                    self.indirekt[tn[rufer][0]] += 1
        # Registrierungstabellen der Bindungen: R (R_CallMethodDef in init.cpp), Python (PyMethodDef)
        self.eintraege = {"R": collections.OrderedDict(), "Python": collections.OrderedDict()}
        self.c_name = {"R": {}, "Python": {}}
        for i, d in enumerate(tus):
            for g, (typ, paare) in sorted(d["eintraege"].items()):
                L = {"R_CallMethodDef": "R", "PyMethodDef": "Python"}.get(typ)
                if L is None or d["gruppe"] != L:
                    continue
                for name, f in paare:
                    nodes = {t for t, _ in ziele(i, f)}
                    self.eintraege[L].setdefault(name, set()).update(nodes)
                    m = re.search(r"XadL_Z(\d+)", f)
                    cn = f[m.end():m.end() + int(m.group(1))] if m else (self.info[next(iter(nodes))][2]
                                                                          if nodes else f)
                    self.c_name[L].setdefault(name, cn)
        self.n_einheiten = len(tus)

    def proj(self, node):
        i = self.info.get(node)
        return (i[0], i[2]) if i else (node[0], node[2])

    def kern_von(self, starts):
        """Kernknoten (projiziert), die von den Rohknoten starts über Funktionen der Bindungsschicht (Dateien außerhalb
        des Kerns) direkt erreicht werden."""
        seen, st, core = set(starts), list(starts), set()
        while st:
            x = st.pop()
            if kern_datei(x[0]):
                core.add(self.proj(x))
                continue
            for y in self.roh.get(x, ()):
                if y not in seen:
                    seen.add(y)
                    st.append(y)
        return core


class Kern:
    """Kern (core/* ohne cabi_*): Knoten (datei, name) aus der Übersetzung und aus dem Quelltext, Kanten aus der
    Übersetzung; Sonderknoten der Verteiler je Abschnitt über die Orte der Aufrufe (Zeile, Spalte)."""

    def __init__(self, root, ir=None):
        self.root = root
        if ir is None:
            tus, angaben = ir_lauf(root)
            ir = IRGraph(root, tus, angaben)
        self.ir = ir
        files = sorted(glob.glob(os.path.join(root, "core", "*.h")) + glob.glob(os.path.join(root, "core", "*.cpp")))
        files = [f for f in files if not os.path.basename(f).startswith("cabi_")]
        self.g = CGraph(files, root, verteiler="research_vec")
        # Kanten und Orte im Kern (projiziert)
        kanten = collections.defaultdict(set)
        self.orte = collections.defaultdict(list)      # Knoten -> [(Ziel, Datei des Orts, Zeile, Spalte)]
        ir_zeile = {}                                  # erste Zeile, vom Programmierer geschriebene Definitionen zuerst
        for node, (rf, z, name, kuenstlich) in ir.info.items():
            if kern_datei(rf):
                k = (rf, name)
                ir_zeile[k] = min((kuenstlich, z), ir_zeile.get(k, (kuenstlich, z)))
        ir_zeile = {k: v[1] for k, v in ir_zeile.items()}
        for c, ts in ir.roh.items():
            pc = ir.proj(c)
            if not kern_datei(pc[0]):
                continue
            for t in ts:
                pt = ir.proj(t)
                if pt != pc and kern_datei(pt[0]):
                    kanten[pc].add(pt)
            for t, art, f, z, sp in ir.orte.get(c, ()):
                pt = ir.proj(t)
                if pt != pc and kern_datei(pt[0]):
                    self.orte[pc].append((pt, f, z, sp))
        self.ir_knoten = set(ir_zeile)
        roh_je = collections.defaultdict(list)          # Knoten, die Rohknoten mit verschiedenen Zielen zusammenlegen
        for node, (rf, z, name, _) in ir.info.items():
            if kern_datei(rf):
                roh_je[(rf, name)].append(node)
        self.zusammengelegt = sorted(k for k, v in roh_je.items()
                                     if len({frozenset(ir.proj(t) for t in ir.roh.get(r, ())) for r in v}) > 1)
        self.nur_text = sorted(self.g.text_defs - self.ir_knoten)   # nicht übersetzt (z. B. #ifdef außerhalb des Baus)
        self.nur_ir = sorted(self.ir_knoten - self.g.text_defs)     # Konstruktoren, Destruktoren, Operatoren …
        self.zeile_abw = sorted(k for k in self.g.text_defs & self.ir_knoten
                                if self.g.defs[k]["zeile"] != ir_zeile[k])
        for k in self.zeile_abw:                     # Zeile der Übersetzung (Text: inaktiver #if-Zweig, ~X als X)
            self.g.defs[k]["zeile"] = ir_zeile[k]
        for k in self.nur_ir:
            self.g.defs[k] = {"zeile": ir_zeile[k], "calls": set(), "ids": set(), "tcalls": set(), "params": [],
                              "rumpf": ""}
            self.g.by_name[k[1]].append(k)
        for k, d in self.g.defs.items():
            d["calls"] = {t[1] for t in kanten.get(k, ())}
        for k in self.g.defs:
            if "," in k[1] or "\t" in k[1]:
                raise KernkarteFehler("kernkarte: Name mit Komma oder Tabulator: %s %s" % k)
        self._pos_memo = {}
        self.ort_unklar = 0
        self.edges = collections.defaultdict(set)
        for k in self.g.defs:
            self.edges[k] = set(kanten.get(k, ()))
        if self.g.rv_key:
            self.edges[self.g.rv_key] = set()     # research_vec ohne Operation: keine Kanten (Weiterreicher)
            for op in self.g.rv_ops:
                n = rv_node(self.g.rv_key, op)
                self.edges[n] = self._ziele_in(self.g.rv_key, self.g.rv_bereiche[op]) - {self.g.rv_key}
        # Art-Verteiler: Knoten je Art mit den Kanten von gemeinsamem Code und Abschnitt; der Verteiler selbst läuft mit
        # (begleit), ohne die Kanten der übrigen Arten.
        self.begleit = collections.defaultdict(set)   # Knoten -> Funktionen, die mitlaufen (ohne ihre Kanten)
        self.art_zeile = {}
        for k, arten in self.g.arten.items():
            for a, d in arten.items():
                n = art_node(k, a)
                self.edges[n] = self._ziele_in(k, d["bereiche"])
                self.begleit[n].add(k)
                self.art_zeile[n] = d["zeile"]
        for k, arten in self.g.arten.items():         # Art-Verteiler, der einen anderen mit fester Art ruft
            for a, d in arten.items():
                n = art_node(k, a)
                for t in [t for t in self.edges[n] if t in self.g.arten]:
                    self.edges[n].discard(t)
                    self.edges[n] |= self._art_ziele(d["text"], t, a)
        # Operationen, deren Abschnitt par unverändert (über Hüllen rv_op_<n>) an einen Art-Verteiler reicht (oder
        # (int) par[0] an seinen Wählerparameter): Knoten je (Operation, Art) mit den Kanten der Art; die Hüllen laufen
        # mit.
        self.art_ops = {}                             # op -> (Hüllen, Art-Verteiler)
        if self.g.rv_key:
            for op in self.g.rv_ops:
                n = rv_node(self.g.rv_key, op)
                kette = self._par_kette(n, self.g.rv_text.get(op, ""))
                if not kette:
                    continue
                self.art_ops[op] = (kette[:-1], kette[-1])
                F = kette[-1]
                for a in self.g.arten[F]:
                    na = op_art_node(self.g.rv_key, op, a)
                    e, prev = set(), n
                    for x in kette:
                        e |= self.edges.get(prev, set()) - {x}
                        prev = x
                    e.add(art_node(F, a))
                    self.edges[na] = e
                    self.begleit[na] |= set(kette[:-1])
        self.nodes = set(self.g.defs) | {rv_node(self.g.rv_key, op) for op in self.g.rv_ops}
        self.nodes |= {art_node(k, a) for k, arten in self.g.arten.items() for a in arten}
        self.nodes |= {op_art_node(self.g.rv_key, op, a) for op, (_, F) in self.art_ops.items() for a in self.g.arten[F]}
        self._memo = {}

    def _pos(self, datei, zeile, spalte):
        """Stelle im geleerten Text der Datei zu (Zeile, Spalte in Bytes, ab 1) eines Aufrufs. c_strip lässt die
        Zeilen stehen (Präprozessorzeilen leer) und die Spalten einer Codezeile gleich, bis auf extern "C" →
        extern_C__ (+1)."""
        if datei not in self._pos_memo:
            st = self.g.text[datei]
            self._pos_memo[datei] = (self.g.roh[datei].split("\n"),
                                     [0] + [m.end() for m in re.finditer(r"\n", st)])
        zeilen, starts = self._pos_memo[datei]
        if not 0 < zeile <= min(len(zeilen), len(starts)):
            return None
        roh = zeilen[zeile - 1]
        c = len(roh.encode("utf-8")[:max(spalte - 1, 0)].decode("utf-8", "ignore"))
        c += sum(1 for m in re.finditer(r'extern "C"', roh) if m.start() < c)
        return starts[zeile - 1] + c

    def _ziele_in(self, k, bereiche):
        """Ziele der Aufrufe von k, deren Ort in einem der Bereiche (geleerter Text der Datei von k) liegt; Aufrufe
        ohne Ort in dieser Datei gehören zu allen Bereichen."""
        out = set()
        for pt, f, z, sp in self.orte.get(k, ()):
            if pt == k:
                continue
            if f != k[0] or not z or f not in self.g.roh:
                out.add(pt)
                self.ort_unklar += 1
                continue
            p = self._pos(f, z, sp)
            if p is None or any(s <= p < e for s, e in bereiche):
                out.add(pt)
        return out

    def _art_arg(self, t):
        """(Index, Prüfung) des Arguments, das beim Aufruf von t die Art trägt: Wählerparameter eines Verteilers, der
        mit (int) par[0] gerufen wird, sonst der Parameter par (unverändert weitergereicht); ohne beides
        (None, None)."""
        if t in self.g.waehler:
            return self.g.waehler[t], lambda a: bool(_PAR0.fullmatch(a))
        ps = self.g.defs.get(t, {}).get("params") or []
        if "par" in ps:
            return ps.index("par"), lambda a: a == "par"
        return None, None

    def _par_index(self, t):
        return self._art_arg(t)[0]

    def _art_ziele(self, text, t, art):
        """Ziele der Aufrufe des Art-Verteilers t im Text: eigenes par (bzw. (int) par[0] am Wählerparameter) →
        dieselbe Art; wörtliche Zahl am Wählerparameter oder Feld mit wörtlicher Zahl vorn (const double p[1] = {9.0})
        → diese Art; sonst t mit allen Arten."""
        i, passt = self._art_arg(t)
        out = set()
        for args in aufruf_args(text, t[1]):
            a = args[i] if i is not None and i < len(args) else ""
            z = None
            if passt and passt(a):
                z = art
            elif t in self.g.waehler and re.fullmatch(r"\d+", a):
                z = int(a)
            elif re.fullmatch(r"[A-Za-z_]\w*", a):
                m = re.search(r"\b%s\s*\[[^\]]*\]\s*=\s*\{\s*(\d+)(?:\.0*)?\s*[,}]" % re.escape(a), text)
                z = int(m.group(1)) if m else None
            out.add(art_node(t, z) if z is not None and z in self.g.arten[t] else t)
        return out or {t}

    def _par_kette(self, n, text, tiefe=4):
        """Kette n → Hüllen → Art-Verteiler, in der jeder Aufruf par unverändert weiterreicht (am Ende auch (int) par[0]
        an den Wählerparameter); [Hülle, …, Verteiler] oder None (auch wenn es mehr als einen Weg gibt)."""
        wege = []
        for t in self.edges.get(n, ()):
            i, passt = self._art_arg(t)
            if i is None or not any(len(a) > i and passt(a[i]) for a in aufruf_args(text, t[1])):
                continue
            if t in self.g.arten:
                wege.append([t])
            elif tiefe > 1:
                rest = self._par_kette(t, self.g.defs[t]["rumpf"], tiefe - 1)
                if rest:
                    wege.append([t] + rest)
        return wege[0] if len(wege) == 1 else None

    def zeile(self, k):
        if k in self.g.defs:
            return self.g.defs[k]["zeile"]
        if k in self.art_zeile:
            return self.art_zeile[k]
        return self.g.defs[self.g.rv_key]["zeile"] if self.g.rv_key else 0

    def closure(self, k):
        r = self._memo.get(k)
        if r is not None:
            return r
        seen, st, mit = {k}, [k], set()
        while st:
            x = st.pop()
            mit |= self.begleit.get(x, set())
            for y in self.edges.get(x, ()):
                if y not in seen:
                    seen.add(y)
                    st.append(y)
        self._memo[k] = frozenset(seen | mit)
        return self._memo[k]

    def entry(self, calls, from_file=None):
        """Kernfunktionen, die eine Menge von Namen trifft (Namenssuche im Text, nur zur Auskunft)."""
        out = set()
        for c in calls:
            out.update(self.g.resolve(c, from_file))
        return out


class Bindung:
    """Bindungsschicht einer Sprache: Einstieg (Name der Routine, Methode oder des Symbols) -> Kernfunktionen, die über
    Funktionen der Bindungsschicht (alle Dateien außerhalb des Kerns, auch Kopfdateien und init.cpp) direkt erreicht
    werden, nach den Kanten der Übersetzung."""

    def __init__(self, ir, eintraege):
        self.ir = ir
        self.eintraege = eintraege               # Name -> Rohknoten
        self._memo = {}

    def core_of(self, entry_name):
        if entry_name not in self._memo:
            self._memo[entry_name] = self.ir.kern_von(self.eintraege.get(entry_name, ()))
        return self._memo[entry_name]


def r_routines(root):
    """{name in R (C_<name>): C-Funktion} aus dem Text von r/src/init.cpp (Sprachschicht; die Bindungen kommen aus der
    übersetzten Tabelle)."""
    t = read(os.path.join(root, "r", "src", "init.cpp"))
    rx = r'\{\s*"([\w.]+)"\s*,\s*(?:\(DL_FUNC\)\s*&?\s*(\w+)|AUS\(\s*(\w+)\s*\))\s*,'
    return {m.group(1): m.group(2) or m.group(3) for m in re.finditer(rx, t)}


def py_methods(root):
    """{Methode: C-Funktion} aus dem Text der Methodentabellen in python/src/_ext*.cpp (Sprachschicht)."""
    out = {}
    for f in sorted(glob.glob(os.path.join(root, "python", "src", "_ext*.cpp"))):
        for m in re.finditer(r'\{\s*"(\w+)"\s*,\s*(?:\(PyCFunction\)\s*)?(?:\(void\s*\(\*\)\s*\(void\)\)\s*)?(\w+)\s*,\s*METH_',
                             read(f)):
            out[m.group(1)] = m.group(2)
    return out

# ----------------------------------------------------------------------------------------------------------------------
# Sprachschichten

class LangGraph:
    """Funktionen einer Sprachschicht. Schlüssel: R der Name; Python 'modul.name'; Julia 'Modul.name'."""

    def __init__(self, lang):
        self.lang = lang
        self.nodes = {}                       # key -> {"name", "datei", "zeile"}
        self.byname = collections.defaultdict(set)
        self.refs = collections.defaultdict(set)      # key -> keys
        self.binds = collections.defaultdict(set)     # key -> Bindungsnamen (Routine/Methode/Symbol)
        self.ops = collections.defaultdict(set)       # key -> research_vec-Operationen (wörtlich)
        self.rv_generic = set()                       # keys mit research_vec ohne wörtliche Operation
        self.opart = collections.defaultdict(set)     # key -> (Operation, Art) mit wörtlicher Art (erstes Element von par)
        self.ops_eigen = collections.defaultdict(set) # key -> Operationen, deren Art ein Parameter von key ist (Art-Hülle)
        self.art_notiz = []                           # Abweichungen alte/neue Erkennung der Operationen (Kontrolle)
        self.exports = []
        self.export_keys = {}
        self.raw = {}                                 # key -> Quelltext der Definition
        self.sig = {}                                 # key -> [(art, name, standardwert oder None)]
        self.doc = {}                                 # key -> Zeile der Hilfe (Docstring) oder None
        self.docdatei = {}                            # key -> Datei dieser Zeile (Methoden in mehreren Dateien)
        self._memo = {}

    def add(self, key, name, datei, zeile):
        if key not in self.nodes:
            self.nodes[key] = {"name": name, "datei": datei, "zeile": zeile}
        self.byname[name].add(key)

    def closure(self, key):
        r = self._memo.get(key)
        if r is not None:
            return r
        seen, st = {key}, [key]
        while st:
            x = st.pop()
            for y in self.refs.get(x, ()):
                if y in self.nodes and y not in seen:
                    seen.add(y)
                    st.append(y)
        self._memo[key] = frozenset(seen)
        return self._memo[key]


_R_TOK = re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|#[^\n]*', re.S)


def r_strip(text):
    def rep(m):
        s = m.group(0)
        if s[0] == "#":
            return _blank(s)
        return s[0] + _blank(s[1:-1]) + s[-1]
    return _R_TOK.sub(rep, text)


_R_DEF = re.compile(r"^(`[^`]+`|[.A-Za-z][.\w]*)\s*(?:<-|=)", re.M)
_R_START = re.compile(r"^[.A-Za-z`]", re.M)
_R_CALL = re.compile(r"(?<![\w.$@])([.A-Za-z][.\w]*)\s*\(")
_R_DOT = re.compile(r"(?<![\w.$@])(\.[A-Za-z_][.\w]*)\b(?!\s*=[^=])")
_R_STRFN = re.compile(r"(?:do\.call|match\.fun|get|getFunction)\(\s*[\"']([.\w]+)[\"']")


def r_items(path):
    """Oberste Ebene: (name, zeile, roher_text, geleerter_text)."""
    raw = read(path)
    t = r_strip(raw)
    starts = [m.start() for m in _R_START.finditer(t)]
    items = []
    L = Lines(t)
    for i, s in enumerate(starts):
        e = starts[i + 1] if i + 1 < len(starts) else len(t)
        m = _R_DEF.match(t, s)
        if not m:
            continue
        name = m.group(1).strip("`")
        items.append((name, L.line(s), raw[s:e], t[s:e]))
    return items


def first_arg(text, pos):
    """Text des ersten Arguments ab der öffnenden Klammer an pos (bis zum ersten Komma auf Tiefe 1)."""
    d, j = 0, pos
    while j < len(text):
        ch = text[j]
        if ch in "([{":
            d += 1
        elif ch in ")]}":
            d -= 1
            if d == 0:
                return text[pos + 1:j]
        elif ch in ",;" and d == 1:
            return text[pos + 1:j]
        j += 1
    return text[pos + 1:]


def formals(st, start):
    """Namen der Parameter ab der öffnenden Klammer an start."""
    d, j, cur, out = 0, start, [], []
    while j < len(st):
        ch = st[j]
        if ch in "([{":
            d += 1
            if d == 1:
                j += 1
                continue
        elif ch in ")]}":
            d -= 1
            if d == 0:
                out.append("".join(cur))
                break
        if d == 1 and ch in ",;":
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
        j += 1
    names = set()
    for piece in out:
        m = re.match(r"\s*([.A-Za-z_][.\w!]*)", piece)
        if m:
            names.add(m.group(1))
    return names


def rv_scan(G, items, relays, lit, callpat):
    """research_vec über Weiterreicher: items = [(key, name, text, parameter)], relays = Namen der Weiterreicher,
    lit = Muster einer ganzen Zahl. Wörtliche Zahlen im ersten Argument → Operationen; ein Parameter der Funktion als
    erstes Argument, auch in einer Umwandlung in eine ganze Zahl (as.integer(op), Cint(op), Int32(op), Int(op)) → die
    Funktion reicht weiter; sonst research_vec ohne Operation."""
    changed = True
    while changed:
        changed = False
        pat = re.compile(callpat % "|".join(re.escape(x) for x in sorted(relays, key=len, reverse=True)))
        for key, name, st, params in items:
            for m in pat.finditer(st):
                if m.group(1) == name and name in relays:
                    continue
                a = first_arg(st, m.end() - 1)
                nums = [int(x) for x in re.findall(lit, a)]
                if nums:
                    G.ops[key].update(nums)
                elif _rv_param(a) in params:
                    if name not in relays:
                        relays.add(name)
                        G.rv_generic.add(key)
                        changed = True
                else:
                    G.rv_generic.add(key)
    return relays


_RV_PARAM = re.compile(r"\s*(?:(?:as\.integer|Cint|Int32|Int64|Int)\(\s*([.A-Za-z_][.\w!]*)\s*\)|([.A-Za-z_][.\w!]*))\s*")


def _rv_param(a):
    """Name im ersten Argument einer research_vec-Hülle (bloß oder in einer Umwandlung in eine ganze Zahl), sonst None."""
    m = _RV_PARAM.fullmatch(a)
    return (m.group(1) or m.group(2)) if m else None


# research_vec mit Art: das erste Element von par wählt bei Art-Verteilern den Abschnitt. Eine Aufrufstelle bindet
# (Operation, Art), wenn beide wörtlich sind; ist die Art ein Parameter der Funktion, ist sie eine Art-Hülle (bindet die
# Operation nur für sich selbst; ihre Aufrufer binden die Art, die sie übergeben). Beschreibung eines Ausdrucks:
# ('lit', n) ganze Zahl; ('name', p) Parameter p als Ganzes; ('first', p) erstes Element von Parameter p;
# ('vec', d) Vektor mit erstem Element d; None unbekannt.

def _erstes(d):
    if d is None:
        return None
    if d[0] == "vec":
        return d[1]
    if d[0] == "name":
        return ("first", d[1])
    return d


def _ganz(e, i):
    """Schließt die Klammer an Position i genau am Ende von e?"""
    d, q = 0, None
    for j in range(i, len(e)):
        ch = e[j]
        if q:
            if ch == q:
                q = None
            continue
        if ch in "\"'":
            q = ch
        elif ch in "([{":
            d += 1
        elif ch in ")]}":
            d -= 1
            if d == 0:
                return j == len(e) - 1
    return False


_KONV = {"R": {"as.double", "as.numeric", "as.integer", "as.vector", "unlist"},
         "Julia": {"Float64", "Float32", "Int", "Int32", "Int64", "Cint", "Vector", "Array", "collect"}}


def _desc_text(e, lang, params, lokal, tiefe=0):
    """Beschreibung eines R- oder Julia-Ausdrucks (Text ohne Kommentare und Zeichenketten)."""
    e = e.strip()
    if tiefe > 8 or not e:
        return None
    if e[0] == "(" and _ganz(e, 0):
        return _desc_text(e[1:-1], lang, params, lokal, tiefe + 1)
    m = re.fullmatch(r"(\d+)(?:L|\.0*)?", e)
    if m:
        return ("lit", int(m.group(1)))
    if re.fullmatch(r"[.A-Za-z_][.\w!]*", e):
        if e in params:
            return ("name", e)
        if lokal.get(e):
            return _desc_text(lokal[e], lang, params, {k: v for k, v in lokal.items() if k != e}, tiefe + 1)
        return None
    m = re.match(r"([.A-Za-z][.\w]*)\s*\(" if lang == "R" else
                 r"((?:[A-Za-z_]\w*\.)*[A-Za-z_][\w!]*)\s*(\{[^{}]*\})?\s*(\.)?\(", e)
    if m and _ganz(e, m.end() - 1):
        fn = m.group(1).split(".")[-1] if lang == "Julia" else m.group(1)
        args = [a for a, _ in split_top(split_top(e[m.end():-1], ";")[0][0] if lang == "Julia" else e[m.end():-1])]
        args = [a for a in args if a.strip() and not re.match(r"\s*[.\w]+\s*=(?!=)", a)]
        if not args:
            return None
        if lang == "R" and fn == "c":
            return ("vec", _erstes(_desc_text(args[0], lang, params, lokal, tiefe + 1)))
        if lang == "Julia" and fn == "vcat":
            return ("vec", _erstes(_desc_text(args[0], lang, params, lokal, tiefe + 1)))
        if fn in _KONV.get(lang, ()):
            a = args[-1] if fn == "collect" else args[0]
            return _desc_text(a, lang, params, lokal, tiefe + 1)
        return None
    if lang == "Julia":
        m = re.match(r"(?:[A-Za-z_][\w.]*(?:\{[^{}]*\})?)?\[", e)
        if m and _ganz(e, m.end() - 1):
            inner = e[m.end():-1]
            teile = [a for a, _ in split_top(inner, ",;") if a.strip()]
            if not teile:
                return ("vec", None)
            if len(teile) == 1 and re.search(r"\bfor\b", teile[0]):
                return None
            return ("vec", _erstes(_desc_text(teile[0], lang, params, lokal, tiefe + 1)))
    return None


def _wert(src, args, params, beschreibe):
    """Wert einer Quelle (op oder Art) an einer Aufrufstelle: ('lit', n), ('first', i) (Parameter i des Rufers) oder
    None."""
    if src is None:
        return None
    if src[0] == "lit":
        return src
    if src[1] >= len(args):
        return None
    d = _erstes(beschreibe(args[src[1]]))
    if d is None:
        return None
    if d[0] == "lit":
        return d
    if d[0] == "first" and d[1] in params:
        return ("first", params.index(d[1]))
    return None


def art_auswertung(stellen, basis, alias=None):
    """Operation und Art je Aufrufstelle bis zum Fixpunkt. stellen: [(key, name, [(ziel, args, params, beschreibe)])],
    name = Name, unter dem andere key rufen (R, Julia: Name; Python: Schlüssel); basis: {ziel: {(op_quelle,
    art_quelle)}} der research_vec-Einstiege. Ergebnis: {key: [(ziel, op, art)]} mit op/art = ('lit', n), ('first', i)
    oder None."""
    specs = {k: set(v) for k, v in basis.items()}
    changed = True
    while changed:
        changed = False
        for a, z in (alias or {}).items():          # Alias name <- andere_funktion: gleiche Quellen
            if specs.get(z, set()) - specs.get(a, set()):
                specs.setdefault(a, set()).update(specs[z])
                changed = True
        for key, name, liste in stellen:
            for ziel, args, params, beschreibe in liste:
                if ziel == name:
                    continue
                for op_q, art_q in list(specs.get(ziel, ())):
                    op = _wert(op_q, args, params, beschreibe)
                    art = _wert(art_q, args, params, beschreibe)
                    if (op and op[0] == "first") or (op and op[0] == "lit" and art and art[0] == "first"):
                        sp = (op, art)
                        if sp not in specs.setdefault(name, set()):
                            specs[name].add(sp)
                            changed = True
    out = collections.defaultdict(list)
    for key, name, liste in stellen:
        for ziel, args, params, beschreibe in liste:
            if ziel == name:
                continue
            for op_q, art_q in sorted(specs.get(ziel, ()), key=repr):
                out[key].append((ziel, _wert(op_q, args, params, beschreibe), _wert(art_q, args, params, beschreibe)))
    return out, specs


def art_uebernehmen(G, ergebnis, alias_keys=()):
    """Ergebnis der Art-Auswertung in G eintragen: wörtliche (op, art) → G.opart, Art aus Parameter → G.ops_eigen; die
    Operation bleibt in G.ops (alle Arten), wenn eine Aufrufstelle sie ohne bestimmbare Art nennt oder die bisherige
    Erkennung sie fand, die neue aber nicht. Funktionen, die eine Art-Hülle ohne Aufruf nennen (als Wert), binden deren
    Operationen ganz."""
    gesehen = collections.defaultdict(set)
    offen = collections.defaultdict(set)
    gerufen = collections.defaultdict(set)
    for key, liste in ergebnis.items():
        for ziel, op, art in liste:
            gerufen[key].add(ziel)
            if not op or op[0] != "lit":
                continue
            o = op[1]
            gesehen[key].add(o)
            if art and art[0] == "lit":
                G.opart[key].add((o, art[1]))
            elif art and art[0] == "first":
                G.ops_eigen[key].add(o)
            else:
                offen[key].add(o)
    for key in set(G.ops) | set(gesehen):
        alt = set(G.ops.get(key, ()))
        neu = offen[key] | (alt - gesehen[key])
        for o in sorted(alt - gesehen[key]):
            G.art_notiz.append("nur bisherige Erkennung: %s op %d" % (key, o))
        for o in sorted(gesehen[key] - alt):
            G.art_notiz.append("nur neue Erkennung: %s op %d" % (key, o))
        G.ops[key] = neu
    changed = True
    while changed:                                  # Alias einer Art-Hülle ist selbst eine
        changed = False
        for key in alias_keys:
            for r in G.refs.get(key, ()):
                if G.ops_eigen.get(r) and not G.ops_eigen[r] <= G.ops_eigen[key]:
                    G.ops_eigen[key] |= G.ops_eigen[r]
                    changed = True
    huellen = {k for k, v in G.ops_eigen.items() if v}
    for key in list(G.refs):
        if key in alias_keys:
            continue
        for r in G.refs[key] & huellen:
            if r not in gerufen[key] and G.nodes.get(r, {}).get("name") not in gerufen[key] and r != key:
                G.ops[key] |= G.ops_eigen[r]
                G.art_notiz.append("Art-Hülle ohne Aufruf genannt: %s -> %s" % (key, r))


def _lokal_text(st, lang):
    """Lokale Zuweisungen name <- ausdruck (R) bzw. name = ausdruck (Julia), nur einmal zugewiesene Namen."""
    zahl, rhs = collections.Counter(), {}
    op = r"(?:<-|=(?!=))" if lang == "R" else r"=(?!=)"
    for m in re.finditer(r"(?:^|;)[ \t]*([.A-Za-z_][.\w!]*)\s*%s\s*" % op, st, re.M):
        if m.start() == 0:
            continue
        j, d = m.end(), 0
        while j < len(st) and not (st[j] in "\n;" and d == 0):
            if st[j] in "([{":
                d += 1
            elif st[j] in ")]}":
                d -= 1
                if d < 0:
                    break
            j += 1
        zahl[m.group(1)] += 1
        rhs[m.group(1)] = st[m.end():j]
    return {k: v for k, v in rhs.items() if zahl[k] == 1}


def art_stellen_text(items, lang, callrx):
    """Aufrufstellen in R/Julia: [(key, name, [(ziel, args, params, beschreibe)])] für alle Aufrufe ziel(…); in R wird
    .Call(C_research_vec, …) zur Stelle C_research_vec mit den übrigen Argumenten."""
    stellen = []
    for key, name, st, params in items:
        lokal = _lokal_text(st, lang)
        beschr = (lambda e, p=params, lk=lokal: _desc_text(e, lang, p, lk))
        liste = []
        for m in callrx.finditer(st):
            ziel = m.group(m.lastindex)
            if ziel == name and m.start() == 0:
                continue
            inner = paren_body(st, m.end() - 1)
            if lang == "Julia":
                inner = split_top(inner, ";")[0][0]          # Schlüsselwortargumente nach ;
            args = [a for a, _ in split_top(inner)]
            if ziel == ".Call":
                if not args or args[0].strip() != "C_research_vec":
                    continue
                ziel, args = "C_research_vec", args[1:]
            pos = [a for a in args if not re.match(r"\s*[.\w]+\s*=(?!=)", a)]
            liste.append((ziel, pos, params, beschr))
        stellen.append((key, name, liste))
    return stellen


def formals_list(st, start):
    """Namen der Parameter ab der öffnenden Klammer an start, in Reihenfolge (Julia: ohne Schlüsselwortparameter)."""
    out = []
    body = split_top(paren_body(st, start), ";")[0][0]
    for piece, _ in split_top(body):
        m = re.match(r"\s*([.A-Za-z_][.\w!]*)", piece)
        if m:
            out.append(m.group(1))
    return out


def split_top(text, seps=","):
    """Teile auf oberster Klammerebene (Zeichenketten beachten): Liste von (teil, trenner davor)."""
    out, cur, d, q, prev = [], [], 0, None, ""
    i = 0
    while i < len(text):
        ch = text[i]
        if q:
            cur.append(ch)
            if ch == "\\" and i + 1 < len(text):
                cur.append(text[i + 1])
                i += 2
                continue
            if ch == q:
                q = None
        elif ch in "\"'`":
            q = ch
            cur.append(ch)
        elif ch in "([{":
            d += 1
            cur.append(ch)
        elif ch in ")]}":
            d -= 1
            cur.append(ch)
        elif ch in seps and d == 0:
            out.append(("".join(cur), prev))
            cur, prev = [], ch
        else:
            cur.append(ch)
        i += 1
    out.append(("".join(cur), prev))
    return out


def paren_body(text, start):
    """Inhalt der Klammer, die an start öffnet (Zeichenketten beachten)."""
    d, q, i = 0, None, start
    while i < len(text):
        ch = text[i]
        if q:
            if ch == "\\":
                i += 2
                continue
            if ch == q:
                q = None
        elif ch in "\"'`":
            q = ch
        elif ch in "([{":
            d += 1
        elif ch in ")]}":
            d -= 1
            if d == 0:
                return text[start + 1:i]
        i += 1
    return text[start + 1:]


def _norm_ws(x):
    return " ".join(x.split())


def r_signature(raw, st):
    m = re.search(r"function\s*\(", st)
    if not m:
        return None
    body = paren_body(raw, m.end() - 1)
    out = []
    for piece, _ in split_top(body):
        piece = piece.strip()
        if not piece:
            continue
        if piece == "...":
            out.append(("dots", "...", None))
            continue
        nm, eq, dv = piece.partition("=")
        out.append(("arg", nm.strip().strip("`"), _norm_ws(dv) if eq else None))
    return out


def jl_signature(raw, start):
    """Julia: Parameter ab der öffnenden Klammer; vor ';' positional, danach Schlüsselwort."""
    body = paren_body(raw, start)
    out, kw = [], False
    for piece, sep in split_top(body, ",;"):
        if sep == ";":
            kw = True
        piece = piece.strip()
        if not piece:
            continue
        nm, eq, dv = piece.partition("=")
        nm = nm.strip()
        dots = nm.endswith("...")
        nm = re.sub(r"::.*$", "", nm).replace("...", "").strip()
        out.append(("dots" if dots else ("keyword" if kw else "positional"), nm or "_", _norm_ws(dv) if eq else None))
    return out


def build_r(root):
    G = LangGraph("R")
    items = []
    for f in sorted(glob.glob(os.path.join(root, "r", "R", "*.R"))):
        rel = os.path.relpath(f, root)
        for name, zeile, raw, st in r_items(f):
            G.add(name, name, rel, zeile)
            if name not in G.raw:
                G.raw[name] = raw
                G.sig[name] = r_signature(raw, st)
            items.append((name, raw, st))
    known = set(G.nodes)
    ralias = {}
    for name, raw, st in items:
        body = st[st.find("<-") + 2:] if "<-" in st[:200] else st
        for m in re.finditer(r"\bC_([A-Za-z_]\w*)", body):
            G.binds[name].add(m.group(1))
        refs = {m.group(1) for m in _R_CALL.finditer(body)} | {m.group(1) for m in _R_DOT.finditer(body)}
        refs |= {m.group(1) for m in _R_STRFN.finditer(raw)}
        ma = re.match(r"\s*([.A-Za-z][.\w]*)\s*$", body)       # Alias name <- andere_funktion
        if ma:
            refs.add(ma.group(1))
            if ma.group(1) in known and ma.group(1) != name:
                ralias[name] = ma.group(1)
        G.refs[name] |= {r for r in refs if r in known and r != name}
    # research_vec: .Call(C_research_vec, <op>) und Weiterreicher (.research_vec)
    ritems = []
    for name, raw, st in items:
        mf = re.search(r"function\s*\(", st)
        ritems.append((name, name, st, formals(st, mf.end() - 1) if mf else set()))
    relays = set()
    lit = r"(?<![\w.])(\d+)L?(?![\w.])"
    for key, name, st, params in ritems:
        for m in re.finditer(r"\.Call\(\s*C_research_vec\s*,", st):
            a = first_arg("(" + st[m.end():], 0)
            nums = [int(x) for x in re.findall(lit, a)]
            inner = re.fullmatch(r"\s*as\.integer\(\s*(\w+)\s*\)\s*", a)
            if nums:
                G.ops[key].update(nums)
            elif a.strip() in params or (inner and inner.group(1) in params):
                relays.add(name)
                G.rv_generic.add(key)
            else:
                G.rv_generic.add(key)
        G.binds[key].discard("research_vec")
    rv_scan(G, ritems, relays, lit, r"(?<![\w.])(%s)\s*\(")
    # research_vec mit Art: .Call(C_research_vec, op, x, par, nout) wie r/src (op, x, par, nout)
    aitems = []
    for name, raw, st in items:
        mf = re.search(r"function\s*\(", st)
        aitems.append((name, name, st, formals_list(st, mf.end() - 1) if mf else []))
    stellen = art_stellen_text(aitems, "R", re.compile(r"(?<![\w.$@])([.A-Za-z][.\w]*)\s*\("))
    art_uebernehmen(G, art_auswertung(stellen, {"C_research_vec": {(("first", 0), ("first", 2))}}, ralias)[0],
                    set(ralias))
    # Exporte
    ns = read(os.path.join(root, "r", "NAMESPACE"))
    ex = []
    for m in re.finditer(r"^export\(([^)]*)\)", ns, re.M):
        ex += [x.strip().strip('"`') for x in m.group(1).split(",") if x.strip()]
    for m in re.finditer(r"^S3method\(([^,]+),([^,)]+)", ns, re.M):
        ex.append("%s.%s" % (m.group(1).strip().strip('"'), m.group(2).strip().strip('"')))
    G.exports = sorted(set(ex))
    G.export_keys = {e: ({e} if e in G.nodes else set()) for e in G.exports}
    return G


# Python ---------------------------------------------------------------------------------------------------------------

def _py_mod(rel):
    """python/simlev/_r/fmt.py -> simlev._r.fmt"""
    p = rel[len("python/"):-3].replace("/", ".")
    return p[:-len(".__init__")] if p.endswith(".__init__") else p


def _py_abs(mod, is_pkg, module, level):
    """absoluter Modulname eines relativen Imports."""
    if not level:
        return module or ""
    base = mod.split(".") if is_pkg else mod.split(".")[:-1]
    if level > 1:
        base = base[:len(base) - (level - 1)]
    return ".".join(base + ([module] if module else []))


_PY_KONV = {"float", "int", "array", "asarray", "ascontiguousarray", "asfortranarray", "float64", "int64", "int32"}
_PY_METH = {"ravel", "astype", "flatten", "copy", "reshape", "to_numpy", "tolist"}


def _desc_ast(n, params, lokal, tiefe=0):
    """Beschreibung eines Python-Ausdrucks (siehe _erstes)."""
    if n is None or tiefe > 8:
        return None
    if isinstance(n, ast.Constant) and type(n.value) in (int, float):
        return ("lit", int(n.value)) if float(n.value).is_integer() and n.value >= 0 else None
    if isinstance(n, ast.Name):
        if n.id in params:
            return ("name", n.id)
        if n.id in lokal:
            return _desc_ast(lokal[n.id], params, {k: v for k, v in lokal.items() if k != n.id}, tiefe + 1)
        return None
    if isinstance(n, (ast.List, ast.Tuple)):
        if not n.elts:
            return ("vec", None)
        if isinstance(n.elts[0], ast.Starred):
            return None
        return ("vec", _erstes(_desc_ast(n.elts[0], params, lokal, tiefe + 1)))
    if isinstance(n, ast.BinOp) and isinstance(n.op, ast.Add):
        d = _desc_ast(n.left, params, lokal, tiefe + 1)
        return d if d and d[0] == "vec" else None
    if isinstance(n, ast.Call):
        f = n.func
        nm = f.attr if isinstance(f, ast.Attribute) else (f.id if isinstance(f, ast.Name) else None)
        if nm in _PY_KONV and n.args:
            return _desc_ast(n.args[0], params, lokal, tiefe + 1)
        if nm in ("concatenate", "hstack") and n.args and isinstance(n.args[0], (ast.List, ast.Tuple)) \
                and n.args[0].elts:
            return ("vec", _erstes(_desc_ast(n.args[0].elts[0], params, lokal, tiefe + 1)))
        if isinstance(f, ast.Attribute) and nm in _PY_METH:
            return _desc_ast(f.value, params, lokal, tiefe + 1)
    return None


def build_py(root, ext_methods):
    G = LangGraph("Python")
    pkg = os.path.join(root, "python", "simlev")
    files = sorted(glob.glob(os.path.join(pkg, "*.py")) + glob.glob(os.path.join(pkg, "_r", "*.py")))
    mods = {}
    for f in files:
        rel = os.path.relpath(f, root)
        try:
            tree = ast.parse(read(f), filename=rel)
        except SyntaxError as e:
            print("Python nicht lesbar: %s (%s)" % (rel, e), file=sys.stderr)
            continue
        mods[_py_mod(rel)] = (rel, tree, rel.endswith("__init__.py"))
    defs = collections.defaultdict(dict)       # modul -> name -> key

    def py_sig(fn, drop_self=False):
        a = fn.args
        out = []
        pos = a.posonlyargs + a.args
        dfl = [None] * (len(pos) - len(a.defaults)) + list(a.defaults)
        for x, d in zip(pos, dfl):
            out.append(("positional", x.arg, ast.unparse(d) if d is not None else None))
        if a.vararg:
            out.append(("dots", "*" + a.vararg.arg, None))
        for x, d in zip(a.kwonlyargs, a.kw_defaults):
            out.append(("keyword", x.arg, ast.unparse(d) if d is not None else None))
        if a.kwarg:
            out.append(("dots", "**" + a.kwarg.arg, None))
        if drop_self and out and out[0][1] in ("self", "cls"):
            out = out[1:]
        return out
    srcs = {}
    for mod, (rel, tree, ispkg) in mods.items():
        srcs[mod] = read(os.path.join(root, rel)).split("\n")
        for node in tree.body:
            names = []
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                names = [node.name]
                key = "%s.%s" % (mod[len("simlev."):] if mod.startswith("simlev.") else mod, node.name)
                if key not in G.raw:
                    G.raw[key] = "\n".join(srcs[mod][node.lineno - 1:node.end_lineno])
                    if isinstance(node, ast.ClassDef):
                        ini = [b for b in node.body if isinstance(b, ast.FunctionDef) and b.name == "__init__"]
                        if ini:
                            G.sig[key] = py_sig(ini[0], True)
                        else:
                            G.sig[key] = [("keyword", b.target.id, ast.unparse(b.value) if b.value else None)
                                          for b in node.body if isinstance(b, ast.AnnAssign)
                                          and isinstance(b.target, ast.Name)]
                    else:
                        G.sig[key] = py_sig(node)
                    G.doc[key] = node.lineno if ast.get_docstring(node) is not None else None
            elif isinstance(node, (ast.Assign, ast.AnnAssign)):
                tg = node.targets if isinstance(node, ast.Assign) else [node.target]
                names = [t.id for t in tg if isinstance(t, ast.Name)]
            for nm in names:
                key = "%s.%s" % (mod[len("simlev."):] if mod.startswith("simlev.") else mod, nm)
                G.add(key, nm, rel, node.lineno)
                defs[mod][nm] = key
    # Importe je Modul: name -> (modul, name) oder ('MOD', modul); Sternimporte
    imp, star = {}, {}
    for mod, (rel, tree, ispkg) in mods.items():
        m_imp, m_star = {}, []
        for node in ast.walk(tree):
            if isinstance(node, ast.ImportFrom):
                src = _py_abs(mod, ispkg, node.module, node.level)
                for a in node.names:
                    if a.name == "*":
                        m_star.append(src)
                        continue
                    nm = a.asname or a.name
                    sub = src + "." + a.name if src else a.name
                    if sub in mods or a.name == "_ext":
                        m_imp[nm] = ("MOD", sub)
                    else:
                        m_imp[nm] = (src, a.name)
            elif isinstance(node, ast.Import):
                for a in node.names:
                    if a.asname:
                        m_imp[a.asname] = ("MOD", a.name)
                    else:
                        m_imp[a.name.split(".")[0]] = ("MOD", a.name.split(".")[0])
        imp[mod], star[mod] = m_imp, m_star

    def resolve(mod, nm, depth=0):
        """Schlüssel eines Namens im Modul (Definition, Import, Sternimport); None wenn unbekannt."""
        if depth > 8 or mod not in mods:
            return None
        if nm in imp[mod]:
            src, a = imp[mod][nm]
            if src == "MOD":
                return None
            return resolve(src, a, depth + 1)
        if nm in defs[mod]:
            return defs[mod][nm]
        for s in star[mod]:
            k = resolve(s, nm, depth + 1)
            if k:
                return k
        return None

    def modof(mod, nm):
        x = imp[mod].get(nm)
        return x[1] if x and x[0] == "MOD" else None

    pycalls = []
    for mod, (rel, tree, ispkg) in mods.items():
        for node in tree.body:
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                owner, sub = defs[mod][node.name], node
            elif isinstance(node, (ast.Assign, ast.AnnAssign)) and node.value is not None:
                tg = node.targets if isinstance(node, ast.Assign) else [node.target]
                nms = [t.id for t in tg if isinstance(t, ast.Name)]
                if not nms:
                    continue
                owner, sub = defs[mod][nms[0]], node.value
            else:
                continue
            for x in ast.walk(sub):
                if isinstance(x, ast.Name) and isinstance(x.ctx, ast.Load):
                    k = resolve(mod, x.id)
                    if k and k != owner:
                        G.refs[owner].add(k)
                elif isinstance(x, ast.Attribute):
                    chain, v = [x.attr], x.value
                    while isinstance(v, ast.Attribute):
                        chain.append(v.attr)
                        v = v.value
                    if isinstance(v, ast.Name):
                        m0 = modof(mod, v.id)
                        if m0 is None and v.id == "simlev":
                            m0 = "simlev"
                        if m0:
                            path = [m0] + chain[::-1][:-1]
                            m1 = ".".join(path)
                            if m1.endswith("_ext") or m1 == "simlev._ext":
                                if x.attr in ext_methods:
                                    G.binds[owner].add(x.attr)
                            elif m1 in mods:
                                k = resolve(m1, x.attr)
                                if k and k != owner:
                                    G.refs[owner].add(k)
                if isinstance(x, ast.Call):
                    pycalls.append((owner, mod, x, sub))
    # research_vec: wörtliche Operationen, Weiterreicher (Parameter als erstes Argument)
    def params(sub):
        if isinstance(sub, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)):
            a = sub.args
            return {y.arg for y in a.posonlyargs + a.args + a.kwonlyargs}
        return set()
    rv_key = defs.get("simlev._gnu_signals_core", {}).get("research_vec")
    relays = {rv_key} if rv_key else set()
    changed = True
    while changed:
        changed = False
        for owner, mod, x, sub in pycalls:
            fn = x.func
            tgt = None
            if isinstance(fn, ast.Name):
                tgt = resolve(mod, fn.id)
            elif isinstance(fn, ast.Attribute):
                if fn.attr == "research_vec" and isinstance(fn.value, ast.Name) and \
                        (modof(mod, fn.value.id) or "").endswith("_ext"):
                    tgt = "EXT"
                elif isinstance(fn.value, ast.Name) and modof(mod, fn.value.id) in mods:
                    tgt = resolve(modof(mod, fn.value.id), fn.attr)
            if tgt is None or (tgt != "EXT" and tgt not in relays) or owner == tgt:
                continue
            a0 = x.args[0] if x.args else None
            nums = [c.value for c in ast.walk(a0) if isinstance(c, ast.Constant) and type(c.value) is int] if a0 else []
            if nums:
                G.ops[owner].update(nums)
            elif isinstance(a0, ast.Name) and a0.id in params(sub):
                if owner not in relays:
                    relays.add(owner)
                    G.rv_generic.add(owner)
                    changed = True
            else:
                G.rv_generic.add(owner)
    # research_vec mit Art: _ext.research_vec(op, x, par, out)
    def plist(sub):
        if isinstance(sub, (ast.FunctionDef, ast.AsyncFunctionDef)):
            return [y.arg for y in sub.args.posonlyargs + sub.args.args]
        return []
    lokal_cache = {}

    def lokal_von(sub):
        if id(sub) not in lokal_cache:
            zahl, rhs = collections.Counter(), {}
            for n in ast.walk(sub):
                tg = n.targets if isinstance(n, ast.Assign) else ([n.target] if isinstance(n, (ast.AugAssign,
                                                                                               ast.AnnAssign)) else [])
                for t in tg:
                    if isinstance(t, ast.Name):
                        zahl[t.id] += 1 if isinstance(n, ast.Assign) and len(tg) == 1 else 2
                        rhs[t.id] = getattr(n, "value", None)
            lokal_cache[id(sub)] = {k: v for k, v in rhs.items() if zahl[k] == 1 and v is not None}
        return lokal_cache[id(sub)]
    astellen = collections.defaultdict(list)
    for owner, mod, x, sub in pycalls:
        fn = x.func
        tgt = None
        if isinstance(fn, ast.Name):
            tgt = resolve(mod, fn.id)
        elif isinstance(fn, ast.Attribute):
            if fn.attr == "research_vec" and isinstance(fn.value, ast.Name) and \
                    (modof(mod, fn.value.id) or "").endswith("_ext"):
                tgt = "EXT"
            elif isinstance(fn.value, ast.Name) and modof(mod, fn.value.id) in mods:
                tgt = resolve(modof(mod, fn.value.id), fn.attr)
        if tgt is None or tgt == owner:
            continue
        args = []
        for a in x.args:
            if isinstance(a, ast.Starred):
                break
            args.append(a)
        namen = [n for _, n, _ in (G.sig.get(tgt) or [])] if tgt != "EXT" else []
        kw = {k.arg: k.value for k in x.keywords if k.arg}
        for i in range(len(args), len(namen)):
            args.append(kw.get(namen[i]))
        ps, lk = plist(sub), lokal_von(sub)
        astellen[owner].append((tgt, args, ps, lambda n, ps=ps, lk=lk: _desc_ast(n, ps, lk)))
    palias = {}
    for mod, (rel, tree, ispkg) in mods.items():          # name = andere_funktion bzw. modul.andere_funktion
        for node in tree.body:
            if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name):
                v, z = node.value, None
                if isinstance(v, ast.Name):
                    z = resolve(mod, v.id)
                elif isinstance(v, ast.Attribute) and isinstance(v.value, ast.Name) and modof(mod, v.value.id) in mods:
                    z = resolve(modof(mod, v.value.id), v.attr)
                k = defs[mod].get(node.targets[0].id)
                if z and k and z != k:
                    palias[k] = z
    art_uebernehmen(G, art_auswertung([(k, k, v) for k, v in astellen.items()],
                                      {"EXT": {(("first", 0), ("first", 2))}}, palias)[0], set(palias))
    for n in list(G.binds):
        G.binds[n].discard("research_vec")
    if rv_key:
        G.rv_generic.add(rv_key)
    # Exporte: __all__ in simlev/__init__.py (Namen aus Definition, Import oder _LAZY)
    rel, tree, _ = mods["simlev"]
    ex, lazy = [], {}
    for node in tree.body:
        tg = None
        if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "__all__" for t in node.targets):
            tg = node.value
        elif isinstance(node, ast.AugAssign) and isinstance(node.target, ast.Name) and node.target.id == "__all__":
            tg = node.value
        if isinstance(tg, (ast.List, ast.Tuple)):
            ex += [e.value for e in tg.elts if isinstance(e, ast.Constant)]
        if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "_LAZY" for t in node.targets) \
                and isinstance(node.value, ast.Dict):
            for k, v in zip(node.value.keys, node.value.values):
                if isinstance(k, ast.Constant) and isinstance(v, (ast.Tuple, ast.List)):
                    for e in v.elts:
                        if isinstance(e, ast.Constant):
                            lazy[e.value] = "simlev." + k.value
    G.exports = sorted(set(ex))
    for e in G.exports:
        k = resolve("simlev", e) or (resolve(lazy[e], e) if e in lazy else None)
        G.export_keys[e] = {k} if k else set(G.byname.get(e, ()))
    G.resolve = resolve
    return G


# Julia ----------------------------------------------------------------------------------------------------------------

_JL_TOK = re.compile(r'#=.*?=#|"""(?:\\.|[^\\])*?"""|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])\'|#[^\n]*', re.S)


def jl_strip(text):
    def rep(m):
        s = m.group(0)
        if s.startswith("#"):
            return _blank(s)
        q = 3 if s.startswith('"""') else 1
        return s[:q] + _blank(s[q:-q]) + s[-q:]
    return _JL_TOK.sub(rep, text)


_JL_START = re.compile(r"^(?!end\b)[A-Za-z_@(]", re.M)
_JL_FN = re.compile(r"^(?:[\w.]*@[\w.]+\s+)*function\s+(?:[A-Za-z_][\w]*\.)*([A-Za-z_][\w!]*)\s*[({]")
_JL_ONE = re.compile(r"^(?:[\w.]*@[\w.]+\s+)*(?:[A-Za-z_][\w]*\.)*([A-Za-z_][\w!]*)\s*(?:\{[^}]*\})?\s*\(")
_JL_CONST = re.compile(r"^(?:const\s+)?([A-Za-z_][\w!]*)\s*=[^=]")
_JL_STRUCT = re.compile(r"^(?:mutable\s+)?struct\s+([A-Za-z_]\w*)")
_JL_REF = re.compile(r"(?<![\w!])((?:[A-Za-z_]\w*\.)*)([A-Za-z_][\w!]*)\s*(\.?\()?")


def _jl_onedef(st):
    """name(...) = … auf oberster Ebene (Definition, nicht Aufruf)."""
    m = _JL_ONE.match(st)
    if not m:
        return None
    j, d = st.find("(", m.end() - 1), 0
    while j < len(st):
        if st[j] in "([{":
            d += 1
        elif st[j] in ")]}":
            d -= 1
            if d == 0:
                break
        j += 1
    rest = st[j + 1:j + 400]
    if re.match(r"\s*(::\s*[\w{}.,\s]+?)?\s*(where\s+[^=\n]+)?\s*=(?!=)", rest):
        return m.group(1)
    return None


def jl_modules(root):
    """Datei (relativ) -> Modulname: eigenes `module X` oder das Modul der einbindenden Datei."""
    src = os.path.join(root, "julia", "src")
    own, inc = {}, collections.defaultdict(list)
    files = sorted(glob.glob(os.path.join(src, "*.jl")) + glob.glob(os.path.join(src, "r", "*.jl")))
    for f in files:
        rel = os.path.relpath(f, root)
        t = jl_strip(read(f))
        m = re.search(r"^\s*(?:bare)?module\s+(\w+)", t, re.M)
        if m:
            own[rel] = m.group(1)
        raw = read(f)
        for mi in re.finditer(r'^[ \t]*include\(\s*"([^"]+)"\s*\)', raw, re.M):
            tgt = os.path.normpath(os.path.join(os.path.dirname(rel), mi.group(1)))
            inc[rel].append(tgt)
    res = {}

    def visit(rel, mod):
        if rel in res:
            return
        res[rel] = own.get(rel, mod)
        for t in inc.get(rel, ()):
            visit(t, res[rel])
    visit(os.path.join("julia", "src", "SimLev.jl"), "SimLev")
    for f in files:
        rel = os.path.relpath(f, root)
        res.setdefault(rel, own.get(rel, "SimLev"))
    return res


def build_jl(root):
    G = LangGraph("Julia")
    modof = jl_modules(root)
    files = list(modof)        # Ladefolge (Einbindebaum ab SimLev.jl), dann nicht eingebundene Dateien nach Namen
    items, exports, exmod = [], [], {}
    alias = collections.defaultdict(dict)       # Modul -> Kurzname -> Modulname (const B = SimLev.Bootstrap)
    defs = collections.defaultdict(dict)        # Modul -> name -> key
    modnames = set(modof.values())
    for rel in files:
        f = os.path.join(root, rel)
        raw = read(f)
        t = jl_strip(raw)
        L = Lines(t)
        M = modof[rel]
        top = M == "SimLev"
        if os.path.basename(f) == "exports.jl":
            mm = re.search(r"_MODULE_EXPORTS\s*=\s*\((.*?)\n\)", t, re.S)
            if mm:
                for mod_, grp in re.findall(r"\(\s*:(\w+)\s*,\s*\(([^()]*)\)", mm.group(1)):
                    for x in re.findall(r":(\w+!?)", grp):
                        exports.append(x)
                        exmod[x] = mod_
        for ma in re.finditer(r"^const\s+(\w+)\s*=\s*(?:\.\.)?(?:\w+\.)*(\w+)\s*$", t, re.M):
            if ma.group(2) in modnames:
                alias[M][ma.group(1)] = ma.group(2)
        starts = [m.start() for m in _JL_START.finditer(t)]
        for i, s in enumerate(starts):
            e = starts[i + 1] if i + 1 < len(starts) else len(t)
            st = t[s:e]
            if st.startswith("export ") and "/r/" not in rel and top:
                exports += [x.strip() for x in st[len("export "):].replace("\n", " ").split(",") if x.strip()]
                continue
            if st.startswith("for ") and "@eval" in st:
                # for (jl, c) in ((:a, :sl_a), …) @eval function $jl / $(Symbol("_", jl))
                pref = "_" if re.search(r'Symbol\(\s*"_"\s*,', raw[s:e]) else ""
                for a, b in re.findall(r"\(\s*:(\w+)\s*,\s*:(\w+)\s*\)", st):
                    nm = pref + a
                    key = "%s.%s" % (M, nm)
                    G.add(key, nm, rel, L.line(s))
                    defs[M][nm] = key
                    items.append((key, nm, M, st, True, b))
                continue
            name = None
            m = _JL_FN.match(st)
            if m:
                name = m.group(1)
            else:
                name = _jl_onedef(st)
                if name is None:
                    mc = _JL_CONST.match(st) or _JL_STRUCT.match(st)
                    if mc:
                        name = mc.group(1)
            if not name or name in ("module", "using", "import", "include", "begin", "if", "let", "for", "while"):
                continue
            key = "%s.%s" % (M, name)
            G.add(key, name, rel, L.line(s))
            defs[M][name] = key
            items.append((key, name, M, st, False, None))
            mo = re.search(r"\b%s\s*(?:\{[^}]*\})?\s*\(" % re.escape(name), st)
            if mo and not _JL_CONST.match(st) and not _JL_STRUCT.match(st):
                sg = jl_signature(raw, s + mo.end() - 1)
                old = G.sig.get(key)
                if old is None or len(sg) > len(old):
                    G.sig[key] = sg
                    G.raw[key] = raw[s:e]
                pre = raw[:s].rstrip()
                if G.doc.get(key) is None:
                    G.doc[key] = L.line(s) if pre.endswith('"""') else None
                    if G.doc[key] is not None:
                        G.docdatei[key] = rel

    def resolve(M, quals, nm):
        """Schlüssel für [quals.]nm im Modul M; ohne Qualifizierer: eigenes Modul, sonst alle gleichnamigen."""
        if quals:
            q = quals.rstrip(".").split(".")[-1]
            q = alias[M].get(q, q)
            if q in defs and nm in defs[q]:
                return {defs[q][nm]}
            return set(G.byname.get(nm, ()))
        if nm in defs[M]:
            return {defs[M][nm]}
        if nm in defs["SimLev"]:
            return {defs["SimLev"][nm]}
        return set(G.byname.get(nm, ()))

    for key, name, M, st, ev, sym in items:
        if ev:
            G.binds[key].add(sym)
        for m in re.finditer(r"ccall\(\(\s*:(\w+)", st):
            G.binds[key].add(m.group(1))
        for m in _JL_REF.finditer(st):
            quals, nm, call = m.group(1), m.group(2), m.group(3)
            if not (call or quals or nm.startswith("_")):
                continue
            if nm not in G.byname:
                continue
            for k in resolve(M, quals, nm):
                if k != key:
                    G.refs[key].add(k)
    jitems = []
    for key, name, M, st, ev, sym in items:
        mf = re.search(r"\(", st)
        jitems.append((key, name, st, formals(st, mf.start()) if mf else set()))
    relays = set()
    for key in [k for k, b in G.binds.items() if "simlev_c_research_vec" in b]:
        G.binds[key].discard("simlev_c_research_vec")
        G.rv_generic.add(key)
        relays.add(G.nodes[key]["name"])
    rv_scan(G, jitems, relays, r"(?<![\w.])(\d+)(?![\w.])", r"(?<![\w!])(%s)\s*\(")
    # research_vec mit Art: simlev_c_research_vec(op, x, nx, par, np, out, nout, cx) wie core/cabi_iba.cpp
    aitems = []
    for key, name, M, st, ev, sym in items:
        mf = re.search(r"\(", st)
        aitems.append((key, name, st, formals_list(st, mf.start()) if mf and not ev else []))
    stellen = art_stellen_text(aitems, "Julia", re.compile(r"(?<![\w!])(?:[A-Za-z_]\w*\.)*([A-Za-z_][\w!]*)\s*\("))
    jalias, jalias_keys = {}, set()
    for key, name, M, st, ev, sym in items:                 # const name = Modul.andere_funktion
        ma = re.match(r"const\s+[A-Za-z_][\w!]*\s*=\s*(?:[A-Za-z_]\w*\.)*([A-Za-z_][\w!]*)\s*$", st.strip())
        if ma and ma.group(1) in G.byname:
            jalias_keys.add(key)
            if ma.group(1) != name:
                jalias[name] = ma.group(1)
    art_uebernehmen(G, art_auswertung(stellen, {"simlev_c_research_vec": {(("first", 0), ("first", 3))}},
                                      jalias)[0], jalias_keys)
    G.exports = sorted(set(x for x in exports if re.fullmatch(r"[A-Za-z_@][\w!]*", x)))
    for e in G.exports:
        G.export_keys[e] = resolve(exmod[e], "", e) if e in exmod else resolve("SimLev", "", e)
    return G


# ----------------------------------------------------------------------------------------------------------------------
# Karte

LANGS = ("R", "Python", "Julia")


_C_TEILE = frozenset({"kern", "ir", "rb", "pb", "jb", "bind_core", "direct", "bind_names", "eigen", "unbound",
                      "rv_generic_key", "r_rout_ir", "py_meth_ir", "offen", "_reach", "t", "t_ir"})


class Karte:
    """Sprachschichten (G, sofort, aus dem Quelltext) und Kern mit Bindungen (beim ersten Zugriff auf kern, bind_core,
    direct, reach_core …: Übersetzung mit clang). ir: fertiger IRGraph (sonst wird übersetzt); jobs: gleichzeitige
    Übersetzungen."""

    def __init__(self, root, ir=None, jobs=None):
        t0 = time.time()
        root = os.path.abspath(root)
        self.root = root
        self._ir_vorgabe = ir
        self._jobs = jobs
        self.r_rout = r_routines(root)
        self.py_meth = py_methods(root)
        self.G = {"R": build_r(root), "Python": build_py(root, set(self.py_meth)), "Julia": build_jl(root)}
        self.t_sprache = time.time() - t0

    def __getattr__(self, name):
        if name in _C_TEILE and not self.__dict__.get("_c_fertig") and not self.__dict__.get("_c_im_aufbau"):
            self._c_aufbauen()
            return self.__dict__[name]
        raise AttributeError(name)

    def _c_aufbauen(self):
        self._c_im_aufbau = True
        t0 = time.time()
        root = self.root
        if self._ir_vorgabe is not None:
            ir = self._ir_vorgabe
        else:
            tus, angaben = ir_lauf(root, self._jobs)
            ir = IRGraph(root, tus, angaben)
            del tus
        self.ir = ir
        self.t_ir = time.time() - t0
        self.kern = Kern(root, ir)
        # Bindungen: Einstiege aus den übersetzten Tabellen (R, Python) und den ccall-Symbolen der Julia-Schicht
        self.r_rout_ir = dict(ir.c_name["R"])
        self.py_meth_ir = dict(ir.c_name["Python"])
        self.rb = Bindung(ir, ir.eintraege["R"])
        self.pb = Bindung(ir, ir.eintraege["Python"])
        jsyms = set().union(*self.G["Julia"].binds.values()) if self.G["Julia"].binds else set()
        jein = {s: set(ir.glob_def.get(s, ())) for s in jsyms if ir.glob_def.get(s)}
        self.jb = Bindung(ir, jein)
        self.offen = {"R": sorted(n for n, v in ir.eintraege["R"].items() if not v),
                      "Python": sorted(n for n, v in ir.eintraege["Python"].items() if not v),
                      "Julia": sorted(jsyms - set(jein))}
        self.unbound = {L: [] for L in LANGS}
        self.bind_core = {L: {} for L in LANGS}     # Bindungsname -> Kernfunktionen
        for nm in ir.eintraege["R"]:
            self.bind_core["R"][nm] = self.rb.core_of(nm)
        for nm in ir.eintraege["Python"]:
            self.bind_core["Python"][nm] = self.pb.core_of(nm)
        for s in jsyms:
            self.bind_core["Julia"][s] = self.jb.core_of(s)
        self.rv_generic_key = self.kern.g.rv_key
        # je Sprachfunktion: direkt erreichte Kernfunktionen
        self.direct = {L: collections.defaultdict(set) for L in LANGS}
        self.bind_names = {L: collections.defaultdict(set) for L in LANGS}   # Kernfunktion -> Bindungsnamen
        self.eigen = {L: collections.defaultdict(set) for L in LANGS}        # nur für die Funktion selbst (Art-Hülle)
        for L in LANGS:
            G = self.G[L]
            for fn, bs in G.binds.items():
                for b in bs:
                    core = self.bind_core[L].get(b)
                    if core is None:
                        continue
                    for k in core:
                        self.direct[L][fn].add(k)
                        self.bind_names[L][k].add(b)
            for fn, ops in G.ops.items():
                for op in ops:
                    if op in self.kern.g.rv_ops:
                        self.direct[L][fn].add(rv_node(self.kern.g.rv_key, op))
                        self.bind_names[L][rv_node(self.kern.g.rv_key, op)].add("research_vec(%d)" % op)
            for fn, paare in G.opart.items():         # wörtliche Art: bei Art-Verteilern nur der Abschnitt der Art
                for op, art in paare:
                    n = self.op_art(op, art)
                    if n is not None:
                        self.direct[L][fn].add(n)
                        self.bind_names[L][n].add("research_vec(%s)" % n[1][len("research_vec#"):])
            for fn, ops in G.ops_eigen.items():       # Art-Hülle: alle Arten, nur für die Hülle selbst
                for op in ops:
                    if op in self.kern.g.rv_ops:
                        n = rv_node(self.kern.g.rv_key, op)
                        self.direct[L][fn].add(n)
                        self.eigen[L][fn].add(n)
                        self.bind_names[L][n].add("research_vec(%d)" % op)
            if self.rv_generic_key:
                for fn in G.rv_generic:
                    self.direct[L][fn].add(self.rv_generic_key)
                    self.bind_names[L][self.rv_generic_key].add("research_vec")
            # Bindungen ohne Sprachaufrufer
            used = set().union(*G.binds.values()) if G.binds else set()
            if L == "R":
                self.unbound[L] = sorted(set(self.r_rout) - used - {"research_vec"})
            elif L == "Python":
                self.unbound[L] = sorted(set(self.py_meth) - used - {"research_vec"})
        self._reach = {L: {} for L in LANGS}
        self.t = self.t_sprache + (time.time() - t0)
        self._c_fertig = True
        self._c_im_aufbau = False

    def op_art(self, op, art):
        """Kernknoten für research_vec(op) mit wörtlicher Art: Art-Verteiler → research_vec#op/art (Art ohne Zweig:
        research_vec#op), sonst research_vec#op; None ohne Operation."""
        kern = self.kern
        if op not in kern.g.rv_ops:
            return None
        if op in kern.art_ops and art in kern.g.arten[kern.art_ops[op][1]]:
            return op_art_node(kern.g.rv_key, op, art)
        return rv_node(kern.g.rv_key, op)

    def reach_core(self, L, fn):
        """Kernfunktionen, die die Sprachfunktion fn transitiv erreicht (Bindungen einer Art-Hülle nur, wenn fn sie
        selbst ist; ihre Aufrufer binden die übergebene Art)."""
        r = self._reach[L].get(fn)
        if r is not None:
            return r
        out = set()
        for g in self.G[L].closure(fn):
            ks = self.direct[L].get(g, set())
            if g != fn and g in self.eigen[L]:
                ks = ks - self.eigen[L][g]
            for k in ks:
                out |= self.kern.closure(k)
        r = frozenset(out)
        self._reach[L][fn] = r
        return r

    def katalog(self):
        """(gruppe/bereich/id) -> {Sprache: gerufene Funktionen}."""
        out = {}
        for f in sorted(glob.glob(os.path.join(self.root, "tests", "*", "faelle", "*.jsonl.gz"))):
            gruppe = f.split(os.sep)[-3]
            bereich = os.path.basename(f)[:-len(".jsonl.gz")]
            with gzip.open(f, "rt", encoding="utf-8") as fh:
                fh.readline()
                for ln in fh:
                    if not ln.strip():
                        continue
                    c = json.loads(ln)
                    key = "%s/%s/%s" % (gruppe, bereich, c.get("id", "?"))
                    rows = c.get("tabelle") or [c]
                    d = out.setdefault(key, {L: set() for L in LANGS})
                    for z in rows:
                        d["R"] |= self._names("R", z.get("r") or "")
                        d["Python"] |= self._names("Python", z.get("py") or "")
                        d["Julia"] |= self._names("Julia", z.get("jl") or "")
                    if "args" in c and "data" in c:
                        d["R"].add("simulation")
        return out

    def _names(self, L, code):
        G = self.G[L]
        if L == "R":
            ns = set(re.findall(r"(?<![\w.$@])([.A-Za-z][.\w]*)\s*\(", code))
        elif L == "Python":
            ns = set(re.findall(r"(?<![\w])([A-Za-z_]\w*)\s*\(", code))
        else:
            ns = set(re.findall(r"(?<![\w!])([A-Za-z_][\w!]*)\s*\.?\(", code))
        out = set()
        for n in ns:
            out |= G.byname.get(n, set())
        return out

    def zufall(self):
        out = {}
        tools = os.path.join(self.root, "tests", "gleichlauf", "erzeugen", "ref_tools.R")
        eigen = set()
        if os.path.exists(tools):
            eigen |= {n for n, *_ in r_items(tools)}
        for f in sorted(glob.glob(os.path.join(self.root, "tests", "werkzeuge", "gleichlauf", "*_fuzz.R"))):
            fam = os.path.basename(f)[:-len("_fuzz.R")]
            raw = read(f)
            own = {n for n, *_ in r_items(f)} | eigen
            ns = set(re.findall(r"(?<![\w.$@])([.A-Za-z][.\w]*)\s*\(", raw))
            out[fam] = {n for n in ns if n in self.G["R"].nodes and n not in own}
        return out


def sl_r(kern, k):
    return sorted({x[1] for x in kern.closure(k) if x[1].startswith("sl_r_") and x != k})


def tabelle(K):
    kern = K.kern
    # Sprachfunktionen je Kernfunktion (direkt) und erreichte Exporte
    direct_inv = {L: collections.defaultdict(set) for L in LANGS}
    for L in LANGS:
        for fn, ks in K.direct[L].items():
            for k in ks:
                direct_inv[L][k].add(fn)
    exp_inv = {L: collections.defaultdict(set) for L in LANGS}
    exp_reach = {L: {} for L in LANGS}
    for L in LANGS:
        G = K.G[L]
        for e in G.exports:
            r = set()
            for key in G.export_keys.get(e, ()):
                r |= K.reach_core(L, key)
            exp_reach[L][e] = frozenset(r)
            for k in r:
                exp_inv[L][k].add(e)
    # interne R-Nutzer: nicht exportierte R-Funktionen, die die Kernfunktion erreichen
    rG = K.G["R"]
    rexp = set(rG.exports)
    rint_inv = collections.defaultdict(set)
    for fn in rG.nodes:
        if fn in rexp:
            continue
        for k in K.reach_core("R", fn):
            rint_inv[k].add(fn)
    # interne Nutzer in Python und Julia: nicht exportierte Funktionen (Name ohne Modul), die die Kernfunktion erreichen
    lint_inv = {L: collections.defaultdict(set) for L in ("Python", "Julia")}
    for L, inv in lint_inv.items():
        G = K.G[L]
        ekeys = set()
        for e in G.exports:
            ekeys |= set(G.export_keys.get(e, ()))
        for fn in G.nodes:
            name = fn.rsplit(".", 1)[-1]
            if fn in ekeys or name in G.exports:
                continue
            for k in K.reach_core(L, fn):
                inv[k].add(name)
    kat = K.katalog()
    kat_inv = collections.defaultdict(set)
    for key, d in kat.items():
        r = set()
        for L in LANGS:
            for fn in d[L]:
                r |= K.reach_core(L, fn)
        for k in r:
            kat_inv[k].add(key)
    zuf = K.zufall()
    zuf_inv = collections.defaultdict(set)
    for fam, ns in zuf.items():
        for fn in ns:
            for k in K.reach_core("R", fn):
                zuf_inv[k].add(fam)
    # Kernaufrufer
    kcall = collections.defaultdict(set)
    for a, bs in kern.edges.items():
        for b in bs:
            kcall[b].add(a[1])
    entries = set()
    for L in LANGS:
        for ks in K.direct[L].values():
            entries |= ks
    reached = set()
    for k in entries:
        reached |= kern.closure(k)
    rows = []

    def sortkey(k):
        name = re.sub(r"#(\d+)(?:/(\d+))?$", lambda m: "#%05d" % int(m.group(1)) + (
            "/%05d" % int(m.group(2)) if m.group(2) else ""), k[1])
        return (k[0], name)
    for k in sorted(kern.nodes, key=sortkey):
        art = "Einstieg" if k in entries else ("intern" if k in reached else "unerreicht")
        if k[1].startswith("research_vec#"):
            art = "op" if k in entries else "op_unerreicht"
        elif k in kern.art_zeile:
            art = "art" if k in reached else "art_unerreicht"
        j = lambda s: ",".join(sorted(s))
        row = {
            "funktion": k[1], "datei": k[0], "zeile": kern.zeile(k), "art": art,
            "r_bindung": j(K.bind_names["R"].get(k, ())),
            "r_aufrufer": j(direct_inv["R"].get(k, ())),
            "r_intern": j(rint_inv.get(k, ())),
            "r_exporte": j(exp_inv["R"].get(k, ())), "n_r": len(exp_inv["R"].get(k, ())),
            "py_bindung": j(K.bind_names["Python"].get(k, ())),
            "py_aufrufer": j(direct_inv["Python"].get(k, ())),
            "py_exporte": j(exp_inv["Python"].get(k, ())), "n_py": len(exp_inv["Python"].get(k, ())),
            "py_intern": j(lint_inv["Python"].get(k, ())),
            "jl_bindung": j(K.bind_names["Julia"].get(k, ())),
            "jl_aufrufer": j(direct_inv["Julia"].get(k, ())),
            "jl_exporte": j(exp_inv["Julia"].get(k, ())), "n_jl": len(exp_inv["Julia"].get(k, ())),
            "jl_intern": j(lint_inv["Julia"].get(k, ())),
            "kern_aufrufer": j(kcall.get(k, ())),
            "katalog": j(kat_inv.get(k, ())), "n_katalog": len(kat_inv.get(k, ())),
            "zufall": j(zuf_inv.get(k, ())),
            "sl_r": ",".join(sl_r(kern, k)),
        }
        rows.append(row)
    return rows, exp_reach, kat, zuf


COLS = ["funktion", "datei", "zeile", "art", "r_bindung", "r_aufrufer", "r_intern", "r_exporte", "n_r", "py_bindung",
        "py_aufrufer", "py_exporte", "n_py", "py_intern", "jl_bindung", "jl_aufrufer", "jl_exporte", "n_jl",
        "jl_intern", "kern_aufrufer", "katalog", "n_katalog", "zufall", "sl_r"]


def schreibe(K, out):
    rows, exp_reach, kat, zuf = tabelle(K)
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "kernkarte.tsv"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\t".join(COLS) + "\n")
        for r in rows:
            f.write("\t".join(str(r[c]) for c in COLS) + "\n")
    arten = collections.Counter(r["art"] for r in rows)
    md = ["# Kernkarte (erzeugt von tests/werkzeuge/kernkarte/kernkarte.py)", "",
          "Spalten von kernkarte.tsv: " + ", ".join(COLS) + ".", "",
          "| Sprache | Exporte | davon mit Kernfunktion | Funktionen der Sprachschicht | Bindungen genutzt |",
          "|---|---|---|---|---|"]
    for L in LANGS:
        G = K.G[L]
        nb = len(K.r_rout) if L == "R" else (len(K.py_meth) if L == "Python" else len(K.bind_core["Julia"]))
        md.append("| %s | %d | %d | %d | %d von %d |" % (
            L, len(G.exports), sum(1 for e in G.exports if exp_reach[L].get(e)), len(G.nodes),
            nb - len(K.unbound[L]), nb))
    md += ["", "Kernfunktionen: %d (%s); research_vec-Operationen: %d." % (
        len(rows), ", ".join("%s %d" % kv for kv in sorted(arten.items())), len(K.kern.g.rv_ops)),
        "Katalogfälle: %d, Zufallsfamilien: %d. Laufzeit Aufbau %.1f s." % (len(kat), len(zuf), K.t), ""]
    for L in LANGS:
        G = K.G[L]
        ohne = [e for e in G.exports if not exp_reach[L].get(e)]
        fehlt = [e for e in G.exports if not G.export_keys.get(e)]
        md.append("- %s: Exporte ohne erreichte Kernfunktion %d%s" % (
            L, len(ohne), (" (davon ohne Definition im Quelltext gefunden: %s)" % ", ".join(fehlt)) if fehlt else ""))
        if K.unbound[L]:
            md.append("- %s: Bindungen ohne Aufrufer in der Sprachschicht: %s" % (L, ", ".join(K.unbound[L])))
    kern, ir = K.kern, K.ir
    a = ir.angaben
    md += ["", "Kern und Bindungen nach der Übersetzung mit clang (%s; %d Einheiten, Schalter %s; LLVM-IR -O0 ohne "
           "Pässe, je Einheit sofort verdichtet; Übersetzung und Verdichtung %.1f s mit %s gleichzeitigen "
           "Prozessen)." % (
               a.get("version", "?"), ir.n_einheiten, a.get("schalter", "?"), K.t_ir, a.get("jobs", "?")),
           "Kanten: direkte Aufrufe (auch Elementaufrufe, Konstruktoren, Destruktoren, Operatoren und Aufrufe aus "
           "Makros), Funktionsadressen (Argument, Zuweisung, Zeigerfeld), globale Tabellen mit Funktionsadressen (auch "
           "aus anderen Dateien), Durchreichung über Funktionen der Standardbibliothek. Knoten (Datei, Name ohne "
           "Vorlagenargumente; Überladungen und gleichnamige Elemente einer Datei sind ein Knoten); Lambdas und lokale "
           "Klassen gehören zur umschließenden Funktion; der Aufruf eines Lambdas einer anderen Funktion aus einer "
           "Vorlage ist keine Kante (%d). Aufrufe über Zeigerwerte ohne statisches Ziel: %d (Kante zur Funktion, deren "
           "Adresse genommen wird, beim Nehmenden)." % (ir.rueckruf, sum(ir.indirekt.values())),
           "Verteiler: Abschnitte je Operation bzw. Art aus dem Quelltext, Kanten je Abschnitt über den Ort des "
           "Aufrufs (Zeile, Spalte; bei Makros die Stelle der Expansion); Aufrufe ohne Ort in der Datei des Verteilers "
           "gehören zu allen Abschnitten: %d." % kern.ort_unklar,
           "Knoten nur aus der Übersetzung (Konstruktoren, Destruktoren, Operatoren u. a.): %d. Zeile: erste "
           "Definition laut Übersetzung (vom Programmierer geschriebene vor vom Compiler erzeugten); anders als die "
           "erste Definition im Quelltext bei %d%s." % (
               len(kern.nur_ir), len(kern.zeile_abw),
               (": " + ", ".join("%s:%s" % k for k in kern.zeile_abw)) if kern.zeile_abw else "")]
    if kern.nur_text:
        md.append("- Knoten nur im Quelltext (in dieser Übersetzung nicht vorhanden, ohne Kanten): %s" % ", ".join(
            "%s:%s" % k for k in kern.nur_text))
    for L in LANGS:
        if K.offen[L]:
            md.append("- %s: Bindungen ohne Definition im übersetzten Repository (offen): %s" % (
                L, ", ".join(K.offen[L])))
    txt_ir = [("R", sorted(set(K.r_rout) - set(K.r_rout_ir)), sorted(set(K.r_rout_ir) - set(K.r_rout))),
              ("Python", sorted(set(K.py_meth) - set(K.py_meth_ir)), sorted(set(K.py_meth_ir) - set(K.py_meth)))]
    for L, nur_t, nur_i in txt_ir:
        if nur_t:
            md.append("- %s: Einträge der Tabelle nur im Text (nicht übersetzt): %s" % (L, ", ".join(nur_t)))
        if nur_i:
            md.append("- %s: Einträge der Tabelle nur in der Übersetzung: %s" % (L, ", ".join(nur_i)))
    if ir.kopien_abw:
        md.append("- Kopien von Kerndateien, die nicht bytegleich sind (als eigene Dateien behandelt): %s" % ", ".join(
            sorted(ir.kopien_abw)))
    md += ["", "Körnung (Datei, Name): %d Knoten legen Definitionen mit verschiedenen Zielen zusammen "
           "(Vorlageninstanzen, Überladungen, gleichnamige Elemente), ihre Kanten sind die Vereinigung: %s." % (
               len(kern.zusammengelegt), ", ".join("%s:%s" % k for k in kern.zusammengelegt) or "-")]
    md += ["", "Grenzen: Kern und Bindungen in der Linux-Konfiguration der Pakete (andere Zweige von #if, etwa ohne "
           "SLC_THREADS oder mit SLC_ZAEHLBAU, sind nicht übersetzt); Aufrufe über Zeigerwerte erreichen ihr Ziel nur "
           "über die Stelle, die die Adresse nimmt. Sprachschicht statisch: Aufrufe über Zeichenketten (außer "
           "do.call/match.fun/get mit festem Namen), S3-/Methoden-Dispatch ohne direkten Namen (Julia show/print-"
           "Methoden sind keine Exporte) und berechnete research_vec-Operationen sind nicht erfasst; R nach Namen, "
           "Python je Modul über Importe, Julia je Modul (ohne Qualifizierer und ohne eigene Definition alle "
           "gleichnamigen).",
           "Art-Verteiler: %d mit zusammen %d Arten; Operationen mit Knoten je Art: %d." % (
               len(K.kern.g.arten), sum(len(a) for a in K.kern.g.arten.values()), len(K.kern.art_ops))]
    with open(os.path.join(out, "kernkarte.md"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(md) + "\n")
    return rows


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("repo")
    ap.add_argument("--out", required=True)
    ap.add_argument("--jobs", type=int, default=0, help="gleichzeitige Übersetzungen (Standard: "
                    "SIMLEV_KERNKARTE_JOBS oder min(2, Kerne))")
    a = ap.parse_args(argv)
    t0 = time.time()
    K = Karte(os.path.abspath(a.repo), jobs=a.jobs or None)
    try:
        rows = schreibe(K, a.out)
    except KernkarteFehler as e:
        print(str(e), file=sys.stderr)
        return 2
    print("kernkarte: %d Kernfunktionen, Exporte R %d, Python %d, Julia %d; %.1f s" % (
        len(rows), len(K.G["R"].exports), len(K.G["Python"].exports), len(K.G["Julia"].exports), time.time() - t0))
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""tests/werkzeuge/kernkarte/kernkarte.py – Kernkarte: je Kernfunktion Datei, Aufrufer in R, Python und Julia,
erreichte Exporte, Katalogfälle, Zufallsfamilien und Aufrufe von sl_r_*.

    python3 tests/werkzeuge/kernkarte/kernkarte.py <repo> --out <ordner>

Schreibt <ordner>/kernkarte.tsv (eine Zeile je Kernfunktion, research_vec je Operation) und <ordner>/kernkarte.md
(Zählungen). Nur Standardbibliothek; liest den Quelltext, baut und startet nichts.

Vorgehen (statisch, Untergrenze für das, was eine Änderung berührt, wo Aufrufe nicht wörtlich im Text stehen):
  Kern        core/*.h, core/*.cpp ohne simlev_cabi.cpp: Funktionsdefinitionen und Aufrufe im Rumpf (Namen mit
              Klammer). Gleichnamige Funktionen: Aufruf in derselben Datei zuerst, sonst alle Definitionen.
              research_vec wird je `case` der obersten switch-Ebene zerlegt (Zeile research_vec#<op>).
  Bindungen   R: .Call-Routinen aus r/src/init.cpp (``(DL_FUNC) &C_x`` oder Hülle ``AUS(C_x)``), Rümpfe in den R-eigenen Dateien von r/src (ohne Kopien aus core/);
              Python: Methodentabellen in python/src/_ext*.cpp; Julia: ccall-Symbole, simlev_c_* über core/simlev_cabi.cpp.
              Hilfsfunktionen der Bindungsschicht werden transitiv verfolgt.
  Sprachen    R: Zuweisungen auf oberster Ebene in r/R/*.R, Aufrufe name( sowie Bezüge auf .namen und C_-Symbole;
              Python: ast je Modul (Klassen erreichen alle ihre Methoden), Importnamen werden aufgelöst;
              Julia: Definitionen auf oberster Ebene in julia/src/**/*.jl, ccall((:sym, …)), @eval-Schleifen mit
              Symbolpaaren. research_vec: eine Funktion bindet nur die Operationen, die sie wörtlich nennt
              (erstes Argument als ganze Zahl); Weiterreicher (op als Variable) binden research_vec ohne Operation.
  Exporte     R: export() und S3method() in r/NAMESPACE; Python: __all__ in simlev/__init__.py; Julia: export in
              julia/src (ohne r/). Erreicht = transitiv über Aufrufe der Sprachschicht, Bindungen und Kernaufrufe.
  Intern      nicht exportierte Funktionen, die die Kernfunktion erreichen: R ``r_intern`` (Name), Python ``py_intern``
              und Julia ``jl_intern`` (Name ohne Modul, z. B. ``eigen_sym`` für ``simlev._lib.eigen_sym``,
              ``_rolling_returns`` für ``dashboard._rolling_returns``); so lassen sich Fälle, die interne Funktionen
              direkt rufen, den Kernfunktionen zuordnen.
  Katalog     tests/*/faelle/*.jsonl.gz: Code der Felder r, py, jl (auch Tabellenzeilen) → gerufene Funktionen.
  Zufall      tests/werkzeuge/gleichlauf/*_fuzz.R: im Text genannte R-Funktionen des Pakets (ohne eigene Hilfen).
"""
import argparse
import ast
import bisect
import collections
import glob
import gzip
import json
import os
import re
import sys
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


def switch_cases(body):
    """research_vec: Abschnitte je `case` auf der obersten switch-Ebene → {op: abschnitt}."""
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


# ----------------------------------------------------------------------------------------------------------------------
# Kern und Bindungen

def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


class CGraph:
    """Funktionen einer Gruppe von C/C++-Dateien: Schlüssel (datei, name)."""

    def __init__(self, files, root):
        self.defs = {}           # (datei, name) -> dict(zeile, calls)
        self.by_name = collections.defaultdict(list)
        self.rv_ops = {}         # op -> calls (research_vec)
        self.rv_key = None
        for f in files:
            rel = os.path.relpath(f, root)
            t = c_strip(read(f))
            start_name_pos.clear()
            for name, zeile, b0, b1 in c_functions(t):
                body = t[b0:b1]
                k = (rel, name)
                ids = set(re.findall(r"\b[A-Za-z_]\w*\b", body))
                if k in self.defs:          # Überladung: Aufrufe zusammenführen, erste Zeile bleibt
                    self.defs[k]["calls"] |= c_calls(body)
                    self.defs[k]["ids"] |= ids
                    continue
                self.defs[k] = {"zeile": zeile, "calls": c_calls(body), "ids": ids}
                self.by_name[name].append(k)
                if name == "research_vec" and rel.endswith("research_core_impl.h"):
                    self.rv_key = k
                    for op, seg in switch_cases(body).items():
                        self.rv_ops[op] = c_calls(seg)

    def resolve(self, name, from_file):
        ks = self.by_name.get(name)
        if not ks:
            return []
        same = [k for k in ks if k[0] == from_file]
        return same or ks


def rv_node(op):
    return ("core/research_core_impl.h", "research_vec#%d" % op)


class Kern:
    def __init__(self, root):
        self.root = root
        files = sorted(glob.glob(os.path.join(root, "core", "*.h")) + glob.glob(os.path.join(root, "core", "*.cpp")))
        files = [f for f in files if os.path.basename(f) != "simlev_cabi.cpp"]
        self.g = CGraph(files, root)
        # Kanten im Kern
        self.edges = collections.defaultdict(set)
        for k, d in self.g.defs.items():
            for c in d["calls"]:
                for t in self.g.resolve(c, k[0]):
                    if t != k:
                        self.edges[k].add(t)
            for c in d["ids"] - d["calls"]:          # Funktionszeiger: nur Funktionen derselben Datei
                if (k[0], c) in self.g.defs and (k[0], c) != k:
                    self.edges[k].add((k[0], c))
        if self.g.rv_key:
            del_ = self.edges.get(self.g.rv_key, set())
            self.edges[self.g.rv_key] = set()     # research_vec ohne Operation: keine Kanten (Weiterreicher)
            for op, calls in self.g.rv_ops.items():
                n = rv_node(op)
                self.edges[n] = set()
                for c in calls:
                    for t in self.g.resolve(c, "core/research_core_impl.h"):
                        if t != self.g.rv_key:
                            self.edges[n].add(t)
        self.nodes = set(self.g.defs) | {rv_node(op) for op in self.g.rv_ops}
        self._memo = {}

    def zeile(self, k):
        if k in self.g.defs:
            return self.g.defs[k]["zeile"]
        return self.g.defs[self.g.rv_key]["zeile"] if self.g.rv_key else 0

    def closure(self, k):
        r = self._memo.get(k)
        if r is not None:
            return r
        seen, st = {k}, [k]
        while st:
            x = st.pop()
            for y in self.edges.get(x, ()):
                if y not in seen:
                    seen.add(y)
                    st.append(y)
        self._memo[k] = frozenset(seen)
        return self._memo[k]

    def entry(self, calls, from_file=None):
        """Kernfunktionen, die eine Menge von Namen aus der Bindungsschicht trifft."""
        out = set()
        for c in calls:
            out.update(self.g.resolve(c, from_file))
        return out


class Bindung:
    """Bindungsschicht (R, Python oder Julia-cabi): Einstieg -> direkt erreichte Kernfunktionen."""

    def __init__(self, files, root, kern):
        self.g = CGraph(files, root)
        self.kern = kern
        self._memo = {}

    def core_of(self, entry_name):
        if entry_name in self._memo:
            return self._memo[entry_name]
        ks = self.g.by_name.get(entry_name, [])
        seen, st, core = set(ks), list(ks), set()
        while st:
            k = st.pop()
            for c in self.g.defs[k]["calls"]:
                loc = self.g.resolve(c, k[0])
                if loc:
                    for t in loc:
                        if t not in seen:
                            seen.add(t)
                            st.append(t)
                else:
                    core.update(self.kern.g.resolve(c, None))
        self._memo[entry_name] = core
        return core


def r_routines(root):
    """{name in R (C_<name>): C-Funktion} aus r/src/init.cpp."""
    t = read(os.path.join(root, "r", "src", "init.cpp"))
    rx = r'\{\s*"([\w.]+)"\s*,\s*(?:\(DL_FUNC\)\s*&?\s*(\w+)|AUS\(\s*(\w+)\s*\))\s*,'
    return {m.group(1): m.group(2) or m.group(3) for m in re.finditer(rx, t)}


def py_methods(root):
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
        self.exports = []
        self.export_keys = {}
        self.raw = {}                                 # key -> Quelltext der Definition
        self.sig = {}                                 # key -> [(art, name, standardwert oder None)]
        self.doc = {}                                 # key -> Zeile der Hilfe (Docstring) oder None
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
    erstes Argument → die Funktion reicht weiter; sonst research_vec ohne Operation."""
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
                elif re.fullmatch(r"\s*([.A-Za-z_][.\w!]*)\s*", a) and a.strip() in params:
                    if name not in relays:
                        relays.add(name)
                        G.rv_generic.add(key)
                        changed = True
                else:
                    G.rv_generic.add(key)
    return relays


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
    for name, raw, st in items:
        body = st[st.find("<-") + 2:] if "<-" in st[:200] else st
        for m in re.finditer(r"\bC_([A-Za-z_]\w*)", body):
            G.binds[name].add(m.group(1))
        refs = {m.group(1) for m in _R_CALL.finditer(body)} | {m.group(1) for m in _R_DOT.finditer(body)}
        refs |= {m.group(1) for m in _R_STRFN.finditer(raw)}
        ma = re.match(r"\s*([.A-Za-z][.\w]*)\s*$", body)       # Alias name <- andere_funktion
        if ma:
            refs.add(ma.group(1))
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
    rv_key = defs.get("simlev._signals_core", {}).get("research_vec")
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
    files = sorted(modof)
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
    G.exports = sorted(set(x for x in exports if re.fullmatch(r"[A-Za-z_@][\w!]*", x)))
    for e in G.exports:
        G.export_keys[e] = resolve(exmod[e], "", e) if e in exmod else resolve("SimLev", "", e)
    return G


# ----------------------------------------------------------------------------------------------------------------------
# Karte

LANGS = ("R", "Python", "Julia")


class Karte:
    def __init__(self, root):
        t0 = time.time()
        self.root = root
        self.kern = Kern(root)
        # Bindungen
        rsrc = os.path.join(root, "r", "src")
        corebase = {os.path.basename(f) for f in glob.glob(os.path.join(root, "core", "*"))}
        rfiles = [f for f in sorted(glob.glob(os.path.join(rsrc, "*.cpp")) + glob.glob(os.path.join(rsrc, "*.h")))
                  if os.path.basename(f) not in corebase and os.path.basename(f) != "init.cpp"]
        self.rb = Bindung(rfiles, root, self.kern)
        pfiles = sorted(glob.glob(os.path.join(root, "python", "src", "_ext*.cpp")) +
                        glob.glob(os.path.join(root, "python", "src", "_ext*.h")))
        self.pb = Bindung(pfiles, root, self.kern)
        self.jb = Bindung([os.path.join(root, "core", "simlev_cabi.cpp")], root, self.kern)
        self.r_rout = r_routines(root)
        self.py_meth = py_methods(root)
        self.G = {"R": build_r(root), "Python": build_py(root, set(self.py_meth)), "Julia": build_jl(root)}
        self.unbound = {L: [] for L in LANGS}
        self.bind_core = {L: {} for L in LANGS}     # Bindungsname -> Kernfunktionen
        for nm, cfn in self.r_rout.items():
            core = self.rb.core_of(cfn)
            self.bind_core["R"][nm] = core
        for nm, cfn in self.py_meth.items():
            self.bind_core["Python"][nm] = self.pb.core_of(cfn)
        jsyms = set().union(*self.G["Julia"].binds.values()) if self.G["Julia"].binds else set()
        for s in jsyms:
            if s in self.jb.g.by_name:
                self.bind_core["Julia"][s] = self.jb.core_of(s)
            else:
                self.bind_core["Julia"][s] = set(self.kern.g.resolve(s, None))
        self.rv_generic_key = self.kern.g.rv_key
        # je Sprachfunktion: direkt erreichte Kernfunktionen
        self.direct = {L: collections.defaultdict(set) for L in LANGS}
        self.bind_names = {L: collections.defaultdict(set) for L in LANGS}   # Kernfunktion -> Bindungsnamen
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
                        self.direct[L][fn].add(rv_node(op))
                        self.bind_names[L][rv_node(op)].add("research_vec(%d)" % op)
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
        self.t = time.time() - t0

    def reach_core(self, L, fn):
        """Kernfunktionen, die die Sprachfunktion fn transitiv erreicht."""
        r = self._reach[L].get(fn)
        if r is not None:
            return r
        out = set()
        for g in self.G[L].closure(fn):
            for k in self.direct[L].get(g, ()):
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
        name = k[1]
        m = re.match(r"research_vec#(\d+)$", name)
        return (k[0], "research_vec#%05d" % int(m.group(1)) if m else name)
    for k in sorted(kern.nodes, key=sortkey):
        art = "Einstieg" if k in entries else ("intern" if k in reached else "unerreicht")
        if k[1].startswith("research_vec#"):
            art = "op" if k in entries else "op_unerreicht"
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
    md += ["", "Grenzen: statische Suche; Aufrufe über Zeichenketten (außer do.call/match.fun/get mit festem Namen), "
           "S3-/Methoden-Dispatch ohne direkten Namen (Julia show/print-Methoden sind keine Exporte) und berechnete "
           "research_vec-Operationen sind nicht erfasst. Sprachschicht: R nach Namen, Python je Modul über Importe, "
           "Julia je Modul (ohne Qualifizierer und ohne eigene Definition alle gleichnamigen); Kern: gleichnamige "
           "Funktionen derselben Datei zuerst, Funktionszeiger nur innerhalb einer Datei."]
    with open(os.path.join(out, "kernkarte.md"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(md) + "\n")
    return rows


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("repo")
    ap.add_argument("--out", required=True)
    a = ap.parse_args(argv)
    t0 = time.time()
    K = Karte(os.path.abspath(a.repo))
    rows = schreibe(K, a.out)
    print("kernkarte: %d Kernfunktionen, Exporte R %d, Python %d, Julia %d; %.1f s" % (
        len(rows), len(K.G["R"].exports), len(K.G["Python"].exports), len(K.G["Julia"].exports), time.time() - t0))
    return 0


if __name__ == "__main__":
    sys.exit(main())

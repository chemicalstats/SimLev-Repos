#!/usr/bin/env python3
"""Prüfung der Funktionshilfe aus dem Funktionsregister: jede Funktion hat Hilfe in jeder ihrer Sprachen, die
Argumente der Hilfe sind die der Signatur, die Signaturzeile der Hilfe gleicht dem Code, und jedes Beispiel läuft.

    tests/werkzeuge/doku/hilfe.py [--repo R] [--check] [--write] [--beispiele r,python,julia] [--arbeit ORDNER]
                                  [--nur MUSTER ...] [--liste DATEI]

Quelle der Prüfung ist das Funktionsregister ``register/funktionen.tsv`` (eine Zeile je Export mit Sprachen und
Hilfestellen, erzeugt mit ``tests/werkzeuge/register/register.py``); die Signaturen liest das Werkzeug wie das Register
über ``tests/werkzeuge/kernkarte/kernkarte.py`` aus dem Quelltext.

Je Export und Sprache:
  hilfe       R: eine Rd-Seite mit ``\\alias{name}`` (S3-Methoden ``print.Klasse`` usw. ebenso); Python und Julia: ein
              Docstring an der Definition.
  argumente   Die Namen der Argumentliste der Hilfe sind die der Signatur: R ``\\arguments{\\item{a, b}{…}}`` (auch
              ``...``), Python der Abschnitt ``Args:``, Julia der Abschnitt ``# Argumente`` (Einträge ``- `a`, `b`:``).
              Jedes Argument der Signatur steht in der Hilfe; jedes Argument der Hilfe gehört zu einer Funktion
              derselben Seite (R: der Seite mit allen ihren Aliasen; Python und Julia: der Funktion; mit ``...``
              bzw. ``*args``/``**kwargs`` dürfen weitere Namen die aufgefangenen Argumente beschreiben). Julia-
              Hilfsnamen ``<name>_pos`` (Positionsform eines Schlüsselworts) zählen nicht. Ohne Argumente
              (Signatur leer) entfällt der Abschnitt.
  signatur    Julia: die eingerückte erste Zeile des Docstrings ``    name(a, b; c = 1)`` nennt die Argumente der
              Signatur in derselben Reihenfolge und Art (positionell vor ``;``, Schlüsselwort danach). R: der
              Abgleich von ``\\usage`` mit dem Code ist Teil der Beispielprüfung (``tools::codoc``,
              ``tools::checkDocFiles`` und ``tools::undoc`` am installierten Paket).
  beispiel    R: der Abschnitt ``\\examples`` jeder Seite; Python: jeder Block nach ``Beispiel::``; Julia: jeder
              Block ```` ```julia ```` im Docstring. Jedes Beispiel läuft in einer eigenen Umgebung (R ``local``,
              Python eigener Namensraum, Julia eigenes Modul) ohne Fehler; Grafiken gehen in kein Fenster.

``--write`` erzeugt die Julia-Signaturzeilen aus dem Code (nur die erste eingerückte Zeile eines Docstrings, dessen
Argumente sonst stimmen) und schreibt nichts anderes. ``--check`` (Standard) meldet jede Abweichung, Ende 1, wenn es
eine gibt. ``--beispiele`` wählt die Sprachen, deren Beispiele laufen (Standard keine: nur die statische Prüfung);
``--arbeit`` ist der Arbeitsordner der Beispielläufe (Standard ein Werkzeug-Temp-Ordner). ``--nur`` beschränkt auf
Exporte (``*`` als Platzhalter). ``--liste`` schreibt alle Befunde als TSV (export, sprache, art, text).

Ausnahmen (keine Funktion, daher ohne Hilfeprüfung): ``NA`` (Fehlwert-Konstante in Python und Julia). Voraussetzung
für Beispiele: gebaute Pakete wie für ``tests/run.py`` (R aus ``R_LIBS``, Python an Ort und Stelle, Julia nach
``Pkg.build``; Julia unter ``flock`` aufrufen). Nur Standardbibliothek.
"""
import argparse
import ast
import csv
import fnmatch
import glob
import json
import os
import re
import subprocess
import sys
import tempfile
import textwrap

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT_STD = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(HERE, "..", "kernkarte"))
sys.path.insert(0, os.path.join(HERE, "..", "register"))
import kernkarte as KK  # noqa: E402

LANGS = ("R", "Python", "Julia")
OHNE_HILFE = {"NA"}
csv.field_size_limit(1 << 30)


# ── Rd ────────────────────────────────────────────────────────────────────

def rd_block(text, tag):
    """Inhalt von \\tag{...} (erste Fundstelle, Klammern gezählt, \\{ \\} übersprungen) oder None."""
    m = re.search(r"\\" + tag + r"\{", text)
    if not m:
        return None
    i, tiefe, start = m.end(), 1, m.end()
    while i < len(text):
        c = text[i]
        if c == "\\" and i + 1 < len(text) and text[i + 1] in "{}%\\":
            i += 2
            continue
        if c == "%" and (i == 0 or text[i - 1] != "\\"):
            j = text.find("\n", i)
            i = len(text) if j < 0 else j
            continue
        if c == "{":
            tiefe += 1
        elif c == "}":
            tiefe -= 1
            if tiefe == 0:
                return text[start:i]
        i += 1
    return None


def rd_items(block):
    """Namen der obersten \\item{...}{...} eines \\arguments-Blocks."""
    out, i, tiefe = [], 0, 0
    while i < len(block):
        if block.startswith("\\item{", i) and tiefe == 0:
            j = block.index("}", i + 6)
            out.extend(n.strip().replace("\\_", "_").replace("\\dots", "...").replace("\\ldots", "...")
                       for n in block[i + 6:j].split(","))
            i = j + 1
            # Beschreibung überspringen
            if i < len(block) and block[i] == "{":
                t, k = 1, i + 1
                while k < len(block) and t:
                    if block[k] == "\\" and k + 1 < len(block) and block[k + 1] in "{}%\\":
                        k += 2
                        continue
                    t += {"{": 1, "}": -1}.get(block[k], 0)
                    k += 1
                i = k
            continue
        c = block[i]
        if c == "\\" and i + 1 < len(block) and block[i + 1] in "{}%\\":
            i += 2
            continue
        tiefe += {"{": 1, "}": -1}.get(c, 0)
        i += 1
    return [n for n in out if n]


def rd_seiten(root):
    seiten = {}
    for f in sorted(glob.glob(os.path.join(root, "r", "man", "*.Rd"))):
        t = open(f, encoding="utf-8").read()
        aliase = [a.replace("\\%", "%") for a in re.findall(r"\\alias\{([^}]*)\}", t)]
        arg = rd_block(t, "arguments")
        seiten[os.path.relpath(f, root)] = {"aliase": aliase, "args": rd_items(arg) if arg is not None else None,
                                           "text": t}
    return seiten


# ── Python ────────────────────────────────────────────────────────────────

_PY_DOC = {}


def py_docstring(root, datei, zeile):
    p = os.path.join(root, datei)
    if p not in _PY_DOC:
        tree = ast.parse(open(p, encoding="utf-8").read())
        d = {}
        for n in ast.walk(tree):
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                ds = ast.get_docstring(n, clean=True)
                d[n.lineno] = ds
                for dec in n.decorator_list:
                    d.setdefault(dec.lineno, ds)
        _PY_DOC[p] = d
    return _PY_DOC[p].get(zeile)


_PY_KOPF = re.compile(r"^(?:Args|Argumente|Parameters):\s*$")
_PY_ABSCHNITT = re.compile(r"^\S.*:{1,2}\s*$")
_PY_ARG = re.compile(r"^    (\*{0,2}[A-Za-z_][\w]*(?:\s*,\s*\*{0,2}[A-Za-z_][\w]*)*)\s*(?:\([^)]*\))?\s*:(?:\s|$)")


def py_args(doc):
    """Namen im Abschnitt Args: eines bereinigten Docstrings (None ohne Abschnitt)."""
    if doc is None:
        return None
    zeilen, out, drin = doc.split("\n"), [], False
    for z in zeilen:
        if _PY_KOPF.match(z):
            drin = True
            continue
        if drin:
            if z and not z.startswith(" "):
                break
            m = _PY_ARG.match(z)
            if m:
                out.extend(n.strip().lstrip("*") for n in m.group(1).split(","))
    return out if drin else None


def py_beispiele(doc):
    """Code-Blöcke nach einer Zeile ``Beispiel::`` (oder ``Beispiele::``), eingerückt."""
    if doc is None:
        return []
    zeilen, out, i = doc.split("\n"), [], 0
    while i < len(zeilen):
        if re.match(r"^\s*Beispiele?::\s*$", zeilen[i]):
            basis = len(zeilen[i]) - len(zeilen[i].lstrip())
            i += 1
            block = []
            while i < len(zeilen):
                z = zeilen[i]
                if z.strip() and len(z) - len(z.lstrip()) <= basis:
                    break
                block.append(z)
                i += 1
            code = textwrap.dedent("\n".join(block)).strip("\n")
            if code.strip():
                out.append(code)
            continue
        i += 1
    return out


# ── Julia ─────────────────────────────────────────────────────────────────

def jl_docstring(root, datei, zeile):
    """Docstring direkt vor der Definition in Zeile zeile (dreifach gequotet, wie kernkarte ihn erkennt)."""
    z = open(os.path.join(root, datei), encoding="utf-8").read().split("\n")
    i = zeile - 2
    while i >= 0 and not z[i].strip():
        i -= 1
    if i < 0 or not z[i].rstrip().endswith('"""'):
        return None
    ende = z[i].rstrip()[:-3]
    if ende.lstrip().startswith('"""'):           # einzeilig
        return ende.lstrip()[3:]
    out = [ende]
    for k in range(i - 1, -1, -1):
        t = z[k]
        if '"""' in t:
            out.append(t[t.index('"""') + 3:])
            return "\n".join(reversed(out))
        out.append(t)
    return None


_JL_DEFS = {}


def jl_docs_alle(root, name):
    """Alle Docstrings vor Definitionen von name in julia/src (Spalte 0: function name(…), name(…) =, [mutable]
    struct name, abstract type name, const name =), als [(datei, zeile, text)]. Docstrings sind dreifach oder
    einfach gequotet (auch über mehrere Zeilen)."""
    if not _JL_DEFS:
        # Dateien in Ladefolge (core/dateien.tsv, Spalte platz), damit die Reihenfolge der Definitionen nicht von
        # Dateinamen abhängt; Dateien ohne Platz danach nach Namen
        platz = {}
        p = os.path.join(root, "core", "dateien.tsv")
        if os.path.exists(p):
            for r in csv.DictReader(open(p, encoding="utf-8"), delimiter="\t"):
                if r.get("platz", "").isdigit(): platz[os.path.join(root, r["datei"])] = int(r["platz"])
        alle = glob.glob(os.path.join(root, "julia", "src", "**", "*.jl"), recursive=True)
        for f in sorted(alle, key=lambda f: (0, platz[f], "") if f in platz else (1, 0, f)):
            _JL_DEFS[f] = open(f, encoding="utf-8").read().split("\n")
    rx = re.compile(r"^(?:function\s+(?:\w+\.)?%s\b|%s(?:\{[^}]*\})?\(.*\)\s*(?:::[^=]+)?=|(?:mutable\s+)?struct\s+%s\b|"
                    r"abstract\s+type\s+%s\b|const\s+%s\s*=|Base\.@kwdef\s+(?:mutable\s+)?struct\s+%s\b)"
                    % ((re.escape(name),) * 6))
    out = []
    for f, z in _JL_DEFS.items():
        for i, l in enumerate(z):
            if rx.match(l):
                d = _jl_doc_vor(z, i)
                if d:
                    out.append((os.path.relpath(f, root), i + 1, d))
    return out


def _jl_doc_vor(z, i):
    k = i - 1
    while k >= 0 and not z[k].strip():
        k -= 1
    if k < 0:
        return None
    t = z[k].rstrip()
    if t.endswith('"""'):
        ende = t[:-3]
        if ende.lstrip().startswith('"""'):
            return ende.lstrip()[3:]
        out = [ende]
        for j in range(k - 1, -1, -1):
            if '"""' in z[j]:
                out.append(z[j][z[j].index('"""') + 3:])
                return "\n".join(reversed(out))
            out.append(z[j])
        return None
    if t.endswith('"') and not t.endswith('\\"'):
        out = [t]
        j = k
        while not z[j].lstrip().startswith('"') and j > 0:
            j -= 1
            out.append(z[j])
        return "\n".join(reversed(out)).strip().strip('"')
    return None


_JL_ARG = re.compile(r"^- ((?:`[^`]+`\s*(?:,|und|/)?\s*)+)")


def jl_args(doc):
    if doc is None:
        return None
    zeilen, out, drin = doc.split("\n"), [], False
    for z in zeilen:
        if re.match(r"^# (?:Argumente|Arguments)\s*$", z):
            drin = True
            continue
        if drin:
            if z.startswith("# "):
                break
            m = _JL_ARG.match(z)
            if m:
                for n in re.findall(r"`([^`]+)`", m.group(1)):
                    n = n.strip()
                    n = re.sub(r"\s*=.*$", "", n).rstrip(".").lstrip(":")
                    if re.fullmatch(r"[A-Za-z_][\w!]*(?:\.\.\.)?", n):
                        out.append(n)
    return out if drin else None


def jl_signaturzeilen(doc, name):
    """Eingerückte Signaturzeilen am Anfang des Docstrings, die mit name( beginnen."""
    out = []
    for z in doc.split("\n"):
        if not z.strip():
            if out:
                break
            continue
        if z.startswith("    ") and z.strip().startswith(name + "("):
            out.append(z.strip())
            continue
        if out and z.startswith("    ") and not z.strip().startswith(name):
            out[-1] += " " + z.strip()
            continue
        break
    return out


def jl_sig_namen(zeile, name):
    """(positionelle Namen, Schlüsselwortnamen) einer Signaturzeile name(a, b; c = 1)."""
    s = zeile.strip()
    if not s.startswith(name + "("):
        return None
    st = len(name)
    body = KK.paren_body(s, st) if hasattr(KK, "paren_body") else None
    if body is None:
        return None
    inhalt = body[0] if isinstance(body, tuple) else body
    if ";" in inhalt:
        pos_t, kw_t = inhalt.split(";", 1)
    else:
        pos_t, kw_t = inhalt, ""

    def namen(t):
        out = []
        for p, _ in KK.split_top(t):
            p = p.strip()
            if not p:
                continue
            p = re.split(r"\s*=\s*", p, maxsplit=1)[0].strip()
            p = p.split("::")[0].strip()
            p = p.strip("[]")
            out.append(p)
        return out
    return namen(pos_t), namen(kw_t)


def jl_sig_passt(p, sn, sg):
    """Signaturzeile p = (positionelle, Schlüsselwörter) passt zur Signatur: dieselben Namen; positionell nur, was im
    Code positionell steht oder eine Positionsform <name>_pos hat; jedes Positionsargument des Codes positionell."""
    if not p:
        return False
    alias = {nm[:-4] for art, nm, dv in sg if nm.endswith("_pos")}
    kw = set(sn[3])
    cpos = []
    for x in sn[2]:                       # Positionsform x_ eines Schlüsselworts x (signal_sma(x, n_; n = n_))
        if x.endswith("_") and x[:-1] in kw:
            alias.add(x[:-1])
        else:
            cpos.append(x)
    ckw = [x for x in sn[3] if not (x.endswith("_") and x[:-1] in kw)]   # Synonym x_ eines Schlüsselworts x
    sn = (sn[0], sn[1], cpos, ckw)
    dkw = [x for x in p[1] if not x.endswith("...") and not (x.endswith("_") and x[:-1] in kw)]
    dpos = []
    for x in p[0]:
        if x.endswith("..."):
            continue
        b = x[:-4] if x.endswith("_pos") else x[:-1] if x.endswith("_") and x[:-1] in alias else x
        if b in alias and b in dkw:       # Positionsform und Schlüsselwort beide genannt
            continue
        dpos.append(b)
    code = list(sn[2]) + list(sn[3])
    if sorted(dpos + dkw) != sorted(code):
        return False
    return all(x in sn[2] or x in alias for x in dpos) and all(x in dpos for x in sn[2])


def klasse(root, L, datei, ln):
    """Definition in Zeile ln ist eine Klasse (Python class, Julia struct): Argumente nicht geprüft."""
    z = open(os.path.join(root, datei), encoding="utf-8").read().split("\n")
    t = z[ln - 1].lstrip() if 0 < ln <= len(z) else ""
    return t.startswith("class ") if L == "Python" else bool(re.match(r"(mutable\s+)?struct\b", t))


def jl_beispiele(doc):
    if doc is None:
        return []
    return [m.group(1).strip("\n") for m in re.finditer(r"```julia\n(.*?)```", doc, re.S)]


# ── Inventar ──────────────────────────────────────────────────────────────

def inventar(root):
    K = KK.Karte(root)
    reg = list(csv.DictReader(open(os.path.join(root, "register", "funktionen.tsv"), encoding="utf-8"),
                              delimiter="\t"))
    return K, reg


def sig_namen(L, sig):
    """(Namen ohne dots, dots vorhanden, positionelle, Schlüsselwörter, dots-Namen) einer Signatur aus kernkarte.
    Julia-Hilfsnamen <name>_pos fehlen; Namen mit angehängtem _ (Python/Julia, z. B. yield_, end_) bleiben."""
    if sig is None:
        return None
    alle, pos, kw, dn, dots = [], [], [], [], False
    for art, nm, dv in sig:
        if art == "dots":
            dots = True
            dn.append(nm.lstrip("*").rstrip("."))
            continue
        if L == "Julia" and nm.endswith("_pos"):
            continue
        alle.append(nm)
        (kw if art == "keyword" else pos).append(nm)
    return alle, dots, pos, kw, dn


def _gleich(a, b):
    """Argumentnamen gleich, auch mit oder ohne angehängtes _ (yield_ = yield)."""
    return a == b or a.rstrip("_") == b.rstrip("_")


def pruefe_statisch(root, K, reg, nur):
    befunde = []
    rd = rd_seiten(root)
    alias_seite = {}
    for f, s in rd.items():
        for a in s["aliase"]:
            alias_seite.setdefault(a, f)
    # R: Argumente je Rd-Seite gegen die Vereinigung der Signaturen ihrer Aliase
    GR = K.G["R"]
    seiten_sig = {}
    for f, s in rd.items():
        u = set()
        for a in s["aliase"]:
            for k in GR.export_keys.get(a, ()):
                sn = sig_namen("R", GR.sig.get(k))
                if sn:
                    u |= set(sn[0]) | ({"..."} if sn[1] else set())
        seiten_sig[f] = u
    for r in reg:
        nm = r["name"]
        if nur and not any(fnmatch.fnmatchcase(nm, m) for m in nur):
            continue
        if nm in OHNE_HILFE:
            continue
        spr = r["sprachen"].split(",") if r["sprachen"] else []
        for L in spr:
            G = K.G[L]
            ks = sorted(G.export_keys.get(nm, ()))
            sg = None
            for k in ks:
                if G.sig.get(k) is not None:
                    sg = G.sig[k]
                    break
            sn = sig_namen(L, sg)
            if L == "R":
                f = alias_seite.get(nm)
                if not f:
                    befunde.append((nm, L, "hilfe", "keine Rd-Seite mit \\alias{%s}" % nm))
                    continue
                if sn is None:
                    continue
                doc_args = rd[f]["args"]
                soll = list(sn[0]) + (["..."] if sn[1] else [])
                if not soll:
                    continue
                if doc_args is None:
                    befunde.append((nm, L, "argumente", "%s: kein Abschnitt \\arguments (Signatur: %s)"
                                    % (f, ", ".join(soll))))
                    continue
                fehlt = [a for a in soll if a not in doc_args]
                if fehlt:
                    befunde.append((nm, L, "argumente", "%s: fehlt %s" % (f, ", ".join(fehlt))))
                continue
            # Python, Julia
            docs = []
            for k in ks:
                ln = G.doc.get(k)
                if ln:
                    datei = G.docdatei.get(k, G.nodes[k]["datei"])
                    d = py_docstring(root, datei, ln) if L == "Python" else jl_docstring(root, datei, ln)
                    if d:
                        docs.append((datei, ln, d))
            if not docs and L == "Julia":
                docs = jl_docs_alle(root, nm)
                docs.sort(key=lambda d: jl_args(d[2]) is None)       # zuerst ein Docstring mit # Argumente
            if not docs:
                befunde.append((nm, L, "hilfe", "kein Docstring an %s" % ", ".join(
                    "%s:%d" % (G.nodes[k]["datei"], G.nodes[k]["zeile"]) for k in ks)))
                continue
            datei, ln, d = docs[0]
            if sn is None or klasse(root, L, datei, ln):
                continue
            doc_args = py_args(d) if L == "Python" else jl_args(d)
            soll = sn[0]
            if not soll:
                continue
            if doc_args is None:
                befunde.append((nm, L, "argumente", "%s:%d: kein Abschnitt %s (Signatur: %s)" % (
                    datei, ln, "Args:" if L == "Python" else "# Argumente", ", ".join(soll))))
                continue
            fehlt = [a for a in soll if not any(_gleich(a, x) for x in doc_args)]
            # mit ... (dots) beschreibt die Hilfe die aufgefangenen Namen frei (z. B. kwargs, NAME = asset_config())
            zuviel = [] if sn[1] else [a for a in doc_args if not any(_gleich(a, x) for x in soll)
                                       and not a.endswith("_pos")]
            if fehlt:
                befunde.append((nm, L, "argumente", "%s:%d: fehlt %s" % (datei, ln, ", ".join(fehlt))))
            if zuviel:
                befunde.append((nm, L, "argumente", "%s:%d: nicht in der Signatur %s" % (datei, ln,
                                                                                         ", ".join(zuviel))))
            # allgemeine Signatur nur aus ... (z. B. asset_config(args...; kw...)): die Signaturzeile der Hilfe nennt
            # die eigentlichen Argumente (so liest sie auch tests/schnittstelle/api_jl.jl), kein Vergleich
            if L == "Julia" and not (sn[1] and not sn[0]) and not nm[:1].isupper():   # Typen/Konstruktoren nicht
                sz = jl_signaturzeilen(d, nm)
                if sz:
                    ok = False
                    for z in sz:
                        ok = ok or jl_sig_passt(jl_sig_namen(z, nm), sn, sg)
                    if not ok:
                        befunde.append((nm, L, "signatur", "%s:%d: %s statt %s(%s%s%s)" % (
                            datei, ln, sz[0], nm, ", ".join(sn[2]), "; " if sn[3] else "", ", ".join(sn[3]))))
    # R: Seiten mit Argumenten, die zu keiner Funktion der Seite gehören
    for f, s in rd.items():
        if s["args"] is None:
            continue
        if nur and not any(fnmatch.fnmatchcase(a, m) for a in s["aliase"] for m in nur):
            continue
        u = seiten_sig[f]
        if not u:
            continue
        zuviel = [a for a in s["args"] if a not in u]
        if zuviel:
            befunde.append((s["aliase"][0] if s["aliase"] else f, "R", "argumente",
                            "%s: nicht in der Signatur %s" % (f, ", ".join(zuviel))))
    return befunde


# ── Beispiele ─────────────────────────────────────────────────────────────

R_LAUF = r'''
suppressPackageStartupMessages(library(SimLev))
args <- commandArgs(TRUE)
seiten <- jsonlite::fromJSON(args[1])
out <- args[2]
pdf(NULL)
res <- list()
for (i in seq_along(seiten$datei)) {
  f <- seiten$datei[i]
  code <- seiten$code[i]
  msg <- tryCatch({
    e <- new.env(parent = globalenv())
    utils::capture.output(suppressMessages(suppressWarnings(eval(parse(text = code, keep.source = FALSE), e))))
    ""
  }, error = function(err) conditionMessage(err))
  res[[f]] <- msg
}
pr <- tryCatch({
  a <- utils::capture.output(print(tools::codoc(package = "SimLev")))
  b <- utils::capture.output(print(tools::checkDocFiles(package = "SimLev")))
  c <- utils::capture.output(print(tools::undoc(package = "SimLev")))
  c(a, b, c)
}, error = function(err) paste("codoc:", conditionMessage(err)))
writeLines(jsonlite::toJSON(list(beispiele = res, codoc = pr), auto_unbox = TRUE), out)
'''

PY_LAUF = r'''
import json, sys, io, contextlib, warnings, os
import matplotlib
matplotlib.use("Agg")
fall = json.load(open(sys.argv[1], encoding="utf-8"))
res = {}
for k, code in fall:
    try:
        ns = {"__name__": "__beispiel__"}
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()), \
                warnings.catch_warnings():
            warnings.simplefilter("ignore")
            exec(compile(code, k, "exec"), ns)
        res[k] = ""
    except BaseException as e:
        res[k] = "%s: %s" % (type(e).__name__, str(e)[:400])
    try:
        import matplotlib.pyplot as plt
        plt.close("all")
    except Exception:
        pass
json.dump(res, open(sys.argv[2], "w", encoding="utf-8"))
'''

JL_LAUF = r'''
using SimLev
ordner = ARGS[1]
keys = readlines(joinpath(ordner, "schluessel.txt"))
open(ARGS[2], "w") do io
    for (i, k) in enumerate(keys)
        code = read(joinpath(ordner, "b_$(i).jl"), String)
        m = Module(Symbol("Beispiel", i))
        msg = try
            redirect_stdout(devnull) do
                redirect_stderr(devnull) do
                    Base.include_string(m, "using SimLev\n" * code, k)
                end
            end
            ""
        catch e
            s = sprint(showerror, e)
            first(s, min(length(s), 400))
        end
        println(io, k, "\t", replace(msg, "\n" => " ", "\t" => " "))
    end
end
'''


def sammle_beispiele(root, K, reg, nur):
    """{sprache: [(schlüssel, code)]}; schlüssel = Datei:Zeile#n bzw. Rd-Datei."""
    out = {"R": [], "Python": [], "Julia": []}
    rd = rd_seiten(root)
    namen = [r["name"] for r in reg if not nur or any(fnmatch.fnmatchcase(r["name"], m) for m in nur)]
    gew = set(namen)
    for f, s in rd.items():
        if nur and not (set(s["aliase"]) & gew):
            continue
        ex = rd_block(s["text"], "examples")
        if ex is None or not ex.strip():
            continue
        ex = re.sub(r"\\dontrun\{", "if (FALSE) {", ex)
        ex = re.sub(r"\\(donttest|dontshow)\{", "{", ex)
        ex = ex.replace("\\%", "%").replace("\\\\", "\\")
        out["R"].append((f, ex))
    seen = set()
    for L in ("Python", "Julia"):
        G = K.G[L]
        for nm in namen:
            for k in sorted(G.export_keys.get(nm, ())):
                ln = G.doc.get(k)
                if not ln:
                    continue
                datei = G.docdatei.get(k, G.nodes[k]["datei"])
                if (datei, ln) in seen:
                    continue
                seen.add((datei, ln))
                d = py_docstring(root, datei, ln) if L == "Python" else jl_docstring(root, datei, ln)
                bl = py_beispiele(d) if L == "Python" else jl_beispiele(d)
                for i, c in enumerate(bl):
                    out[L].append(("%s:%d#%d (%s)" % (datei, ln, i + 1, nm), c))
    return out


def laufe_beispiele(root, sprachen, arbeit, fall):
    befunde = []
    os.makedirs(arbeit, exist_ok=True)
    env = dict(os.environ, LC_ALL="C.UTF-8", PYTHONDONTWRITEBYTECODE="1")
    for L in sprachen:
        if not fall[L]:
            continue
        ein = os.path.join(arbeit, "beispiele_%s.json" % L)
        aus = os.path.join(arbeit, "ergebnis_%s.json" % L)
        if os.path.exists(aus):
            os.remove(aus)
        if L == "R":
            json.dump({"datei": [k for k, _ in fall[L]], "code": [c for _, c in fall[L]]},
                      open(ein, "w", encoding="utf-8"))
            skript = os.path.join(arbeit, "lauf.R")
            open(skript, "w", encoding="utf-8").write(R_LAUF)
            cmd = ["Rscript", skript, ein, aus]
        elif L == "Python":
            json.dump(fall[L], open(ein, "w", encoding="utf-8"))
            skript = os.path.join(arbeit, "lauf.py")
            open(skript, "w", encoding="utf-8").write(PY_LAUF)
            env["PYTHONPATH"] = os.path.join(root, "python")
            cmd = [sys.executable, "-B", "-s", skript, ein, aus]
        else:
            ein = os.path.join(arbeit, "julia_beispiele")
            os.makedirs(ein, exist_ok=True)
            with open(os.path.join(ein, "schluessel.txt"), "w", encoding="utf-8") as fh:
                for i, (k, c) in enumerate(fall[L], 1):
                    fh.write(k.replace("\n", " ") + "\n")
                    open(os.path.join(ein, "b_%d.jl" % i), "w", encoding="utf-8").write(c)
            skript = os.path.join(arbeit, "lauf.jl")
            open(skript, "w", encoding="utf-8").write(JL_LAUF)
            cmd = ["julia", "--startup-file=no", "--project=" + os.path.join(root, "julia"), skript, ein, aus]
        p = subprocess.run(cmd, cwd=arbeit, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        if p.returncode != 0 or not os.path.exists(aus):
            befunde.append(("(lauf)", L, "beispiel", "Lauf scheiterte (%d): %s" % (p.returncode, p.stderr[-1500:])))
            continue
        if L == "Julia":
            res = {}
            for z in open(aus, encoding="utf-8").read().split("\n"):
                if z:
                    k, _, v = z.partition("\t")
                    res[k] = v
        else:
            res = json.load(open(aus, encoding="utf-8"))
        if L == "R":
            for k, v in res["beispiele"].items():
                if v:
                    befunde.append((k, L, "beispiel", v.replace("\n", " ")[:400]))
            cod = res.get("codoc") or []
            cod = [z for z in (cod if isinstance(cod, list) else [cod]) if z.strip()]
            if cod:
                befunde.append(("(codoc)", L, "signatur", " | ".join(cod)[:4000]))
            res = {}
        for k, v in res.items():
            if v:
                befunde.append((k, L, "beispiel", v.replace("\n", " ")[:400]))
        print("  %s: %d Beispiele gelaufen" % (L, len(fall[L])))
    return befunde


# ── Erzeugen (Julia-Signaturzeilen) ──────────────────────────────────────

def schreibe_signaturen(root, K, reg, nur):
    G = K.G["Julia"]
    n = 0
    for r in reg:
        nm = r["name"]
        if "Julia" not in r["sprachen"] or (nur and not any(fnmatch.fnmatchcase(nm, m) for m in nur)):
            continue
        for k in sorted(G.export_keys.get(nm, ())):
            ln, sg = G.doc.get(k), G.sig.get(k)
            datei = G.docdatei.get(k, G.nodes[k]["datei"])
            if not ln and sg is not None:
                alle = [x for x in jl_docs_alle(root, nm) if x[0] == datei]
                if alle:
                    ln = alle[0][1]
            if not ln or sg is None:
                continue
            d = jl_docstring(root, datei, ln)
            sz = jl_signaturzeilen(d or "", nm)
            if len(sz) != 1:
                continue
            sn = sig_namen("Julia", sg)
            if (sn[1] and not sn[0]) or nm[:1].isupper():
                continue
            p = jl_sig_namen(sz[0], nm)
            if jl_sig_passt(p, sn, sg):
                continue
            # vorhandene Einträge (mit dem dokumentierten Standard) behalten, fehlende mit dem Standard des Codes
            # anhängen, nicht vorhandene streichen
            inhalt = KK.paren_body(sz[0], len(nm))
            dp, dk = (inhalt.split(";", 1) + [""])[:2] if ";" in inhalt else (inhalt, "")
            tok = lambda t: [x.strip() for x, _ in KK.split_top(t) if x.strip()]
            tname = lambda x: re.split(r"\s*=\s*", x, maxsplit=1)[0].split("::")[0].strip()
            alias = {a[:-4] for _, a, _ in sg if a.endswith("_pos")}
            kwset = set(sn[3])
            cpos = [x for x in sn[2] if not (x.endswith("_") and x[:-1] in kwset)]
            alias |= {x[:-1] for x in sn[2] if x.endswith("_") and x[:-1] in kwset}
            ckw = [x for x in sn[3] if not (x.endswith("_") and x[:-1] in kwset)]
            std = {a: d for _, a, d in sg}
            fmt = lambda a: a if std.get(a) is None else "%s = %s" % (a, std[a])
            pos = [x for x in tok(dp) if tname(x) in cpos or tname(x) in alias or tname(x).endswith("...")]
            pos += [fmt(a) for a in cpos if a not in {tname(x) for x in pos}]
            have = {tname(x) for x in pos}
            kw = [x for x in tok(dk) if tname(x) in ckw or tname(x).endswith("...")]
            kw += [fmt(a) for a in ckw if a not in {tname(x) for x in kw} | (have & alias)]
            kw = [x for x in kw if not x.endswith("...")] + [x for x in kw if x.endswith("...")]
            stuecke = [x + "," for x in pos] + [x + "," for x in kw]
            if pos and kw:
                stuecke[len(pos) - 1] = pos[-1] + ";"
            if stuecke:
                stuecke[-1] = stuecke[-1][:-1]
            stuecke[0:1] = [nm + "(" + (stuecke[0] if stuecke else "")] if stuecke else [nm + "("]
            if not pos and kw:
                stuecke[0] = nm + "(; " + stuecke[0][len(nm) + 1:]
            stuecke[-1] += ")"
            p_ = os.path.join(root, datei)
            z = open(p_, encoding="utf-8").read().split("\n")
            # Docstring vor der Definition (Zeile ln): erste Zeile "    nm(" und ihre Fortsetzungszeilen ersetzen
            e = max(i for i in range(ln - 1) if z[i].rstrip().endswith('"""'))
            a = max(i for i in range(e) if z[i].lstrip().startswith('"""'))
            i0 = next((i for i in range(a, e) if z[i].startswith("    " + nm + "(")), None)
            if i0 is None:
                continue
            i1 = i0 + 1
            while i1 < e and z[i1].startswith("     ") and z[i1].strip():
                i1 += 1
            w, zeile = [], ""
            for st in stuecke:
                if zeile and len(zeile) + 1 + len(st) > 112:
                    w.append(zeile)
                    zeile = " " * (len(nm) + 1) + st
                else:
                    zeile = st if not zeile else zeile + " " + st
            w.append(zeile)
            z[i0:i1] = ["    " + x for x in w]
            open(p_, "w", encoding="utf-8").write("\n".join(z))
            n += 1
    return n


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--repo", default=ROOT_STD)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--write", action="store_true")
    ap.add_argument("--beispiele", default="")
    ap.add_argument("--arbeit")
    ap.add_argument("--nur", nargs="*")
    ap.add_argument("--liste")
    a = ap.parse_args(argv)
    root = os.path.abspath(a.repo)
    K, reg = inventar(root)
    if a.write:
        n = schreibe_signaturen(root, K, reg, a.nur)
        print("hilfe.py: %d Julia-Signaturzeilen neu geschrieben" % n)
        if n:
            K, reg = inventar(root)
    befunde = pruefe_statisch(root, K, reg, a.nur)
    spr = [s.strip() for s in a.beispiele.split(",") if s.strip()]
    lang = {"r": "R", "python": "Python", "julia": "Julia"}
    spr = [lang[s.lower()] for s in spr]
    if spr:
        fall = sammle_beispiele(root, K, reg, a.nur)
        arbeit = a.arbeit or tempfile.mkdtemp(prefix="hilfe_")
        befunde += laufe_beispiele(root, spr, arbeit, fall)
    from collections import Counter
    c = Counter((b[1], b[2]) for b in befunde)
    for b in befunde:
        print("%s\t%s\t%s\t%s" % b)
    print("hilfe.py: %d Befunde %s" % (len(befunde), dict(sorted(c.items()))))
    if a.liste:
        with open(a.liste, "w", encoding="utf-8") as fh:
            fh.write("export\tsprache\tart\ttext\n")
            for b in befunde:
                fh.write("\t".join(x.replace("\t", " ") for x in b) + "\n")
    return 1 if befunde else 0


if __name__ == "__main__":
    sys.exit(main())

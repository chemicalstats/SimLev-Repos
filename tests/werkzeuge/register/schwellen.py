#!/usr/bin/env python3
"""tests/werkzeuge/register/schwellen.py – Zahlschwellen steuernder Vergleiche im Kern finden (Kernvertrag Regel 7).

    python3 tests/werkzeuge/register/schwellen.py [<repo>] [--tsv DATEI] [--check]
    python3 tests/werkzeuge/register/schwellen.py [<repo>] --konstanten [--tsv DATEI]

Durchsucht alle Kerndateien (``core/*.h``, ``core/*.cpp``) nach Zahlliteralen in steuernden Stellen:

  bedingung  im Bedingungsteil von ``if``, ``while``, ``for`` (zweiter Teil) und vor dem ``?`` eines Bedingungsausdrucks,
             wenn der Bedingungsteil einen Vergleich enthält (``<``, ``<=``, ``>``, ``>=``, ``==``, ``!=``)
  helfer     als Argument der Vergleichs- und Schrankenhelfer (``r_lt``, ``r_le``, ``r_gt``, ``r_ge``, ``r_eq``,
             ``r_ne``, ``std::max``, ``std::min``, ``fmax``, ``fmin``, ``simlev_r_max2``, ``simlev_r_min2``)
  parameter  als Aufrufargument einer Kernfunktion an einer Parameterstelle, deren Name ein Verfahrensparameter ist
             (Toleranz, Iterationsgrenze, Schrittweite: ``tol``, ``eps``, ``maxit``, ``iter``, ``maxfev``, ``step``,
             ``ridge``), und als Zuweisung an ein solches Feld (``c.maxit = 500``)

Ausgenommen sind 0 und ±1 (mathematische Grenze, gleich in welcher Schreibweise), ganze Zahlen von 2 bis 9 ohne
Dezimalpunkt (Größe, Index, Code), Präprozessorzeilen (dort stehen die Namen) sowie die Einträge in
``tests/werkzeuge/register/schwellen_ausnahmen.tsv`` (Schlüssel datei + funktion + wert; funktion ``*`` = ganze
Datei; Spalte ``begruendung`` Pflicht). Gemeldet wird jedes übrige Literal mit Datei, Zeile, Funktion, Art und Zeile.

``--check``: Ende 0, wenn kein Literal übrig ist (Ausgabe „… 0 Literale“), sonst 1. Ausnahmen, die im Code nicht mehr
vorkommen, werden ebenfalls gemeldet.
``--konstanten``: listet stattdessen die benannten Konstanten (``#define NAME zahl``, ``constexpr … NAME = zahl``) der
Kerndateien mit Zahl der Fundstellen in derselben Datei (Grundlage für ``register/grenzen.tsv``).
Nur Standardbibliothek; liest den Quelltext über tests/werkzeuge/kernkarte/kernkarte.py.
"""
import argparse
import csv
import glob
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "kernkarte"))
import kernkarte as KK  # noqa: E402

AUSNAHMEN = os.path.join(HERE, "schwellen_ausnahmen.tsv")
NUM = re.compile(r"(?<![\w.])(-\s*)?(0[xX][0-9a-fA-F]*\.?[0-9a-fA-F]*[pP][+-]?\d+|0[xX][0-9a-fA-F]+"
                 r"|(?:\d+\.\d*|\.\d+|\d+)(?:[eE][+-]?\d+)?)([fFlLuU]*)(?![\w.])")
CMP = re.compile(r"<=|>=|==|!=|(?<![<>-])<(?![<=])|(?<![<>-])>(?![>=])")
HELFER = ("r_lt", "r_le", "r_gt", "r_ge", "r_eq", "r_ne", "std::max", "std::min", "fmax", "fmin", "simlev_r_max2",
          "simlev_r_min2")
PARAM = re.compile(r"(?i)(tol|eps|maxit|max_it|maxiter|itmax|niter|maxfev|step|ridge)")
DEF_RX = re.compile(r"^\s*#\s*define\s+([A-Z_][A-Z0-9_]*)\s+\(?\s*(-?\s*[0-9][0-9a-fA-FxXpP.eE+\-]*[fFlLuU]*)\s*\)?\s*$")
CONSTEXPR_RX = re.compile(r"\b(?:static\s+)?constexpr\s+[\w:]+(?:\s+[\w:]+)?\s+([A-Za-z_]\w*)\s*=\s*"
                          r"\(?\s*(-?\s*[0-9][0-9a-fA-FxXpP.eE+\-]*[fFlLuU]*)\s*\)?\s*;")


def kerndateien(root):
    return sorted(glob.glob(os.path.join(root, "core", "*.h")) + glob.glob(os.path.join(root, "core", "*.cpp")))


def wert(lit):
    """Literal -> float (None bei Fehler)."""
    s = re.sub(r"[fFlLuU]+$", "", lit.replace(" ", ""))
    try:
        if s.lstrip("-").lower().startswith("0x"):
            neg = s.startswith("-")
            t = s.lstrip("-")
            v = float.fromhex(t) if ("p" in t.lower()) else float(int(t, 16))
            return -v if neg else v
        return float(s)
    except ValueError:
        return None


def frei(lit):
    """Allgemein ausgenommen: 0, ±1, ganze Zahlen 2..9 ohne Dezimalpunkt."""
    v = wert(lit)
    if v is None:
        return True
    if v in (0.0, 1.0, -1.0):
        return True
    s = re.sub(r"[uUlL]+$", "", lit.replace(" ", "").lstrip("-"))
    if re.fullmatch(r"\d+", s) and 2 <= abs(v) <= 9:
        return True
    return False


def klammer_zu(t, i):
    """Index der zu t[i] == '(' passenden ')' (oder len(t))."""
    d = 0
    for j in range(i, len(t)):
        c = t[j]
        if c == "(":
            d += 1
        elif c == ")":
            d -= 1
            if d == 0:
                return j
    return len(t)


def bereiche(t):
    """Steuernde Bereiche im geleerten Text: Liste (a, b, art)."""
    out = []
    for m in re.finditer(r"\b(if|while|for)\s*\(", t):
        a = m.end() - 1
        b = klammer_zu(t, a)
        if m.group(1) == "for":
            # zweiter Teil
            d, teile, s0 = 0, [], a + 1
            for j in range(a + 1, b):
                c = t[j]
                if c in "([{":
                    d += 1
                elif c in ")]}":
                    d -= 1
                elif c == ";" and d == 0:
                    teile.append((s0, j))
                    s0 = j + 1
            teile.append((s0, b))
            if len(teile) >= 2:
                x, y = teile[1]
                if CMP.search(t[x:y]):
                    out.append((x, y, "bedingung"))
            continue
        if CMP.search(t[a + 1:b]):
            out.append((a + 1, b, "bedingung"))
    # Bedingung vor '?': rückwärts bis = ( , ; { } return auf gleicher Tiefe
    for m in re.finditer(r"\?", t):
        q = m.start()
        d, j = 0, q - 1
        while j >= 0:
            c = t[j]
            if c in ")]":
                d += 1
            elif c in "([":
                if d == 0:
                    break
                d -= 1
            elif d == 0 and (c in ";{}," or (c == "=" and t[j - 1:j + 1] not in ("==", "<=", ">=", "!=")
                                                 and t[j:j + 2] != "==")):
                break
            j -= 1
        if CMP.search(t[j + 1:q]):
            out.append((j + 1, q, "bedingung"))
    for h in HELFER:
        for m in re.finditer(r"(?<![\w:])%s\s*\(" % re.escape(h), t):
            a = m.end() - 1
            out.append((a + 1, klammer_zu(t, a), "helfer"))
    return out


def parameter_namen(texte):
    """Funktionsname -> Liste der Parameternamen (aus Definitionen und Deklarationen im Kern)."""
    P = {}
    rx = re.compile(r"\b([A-Za-z_]\w*)\s*\(([^()]*)\)\s*(?:const\s*)?[{;]")
    for t in texte:
        for m in rx.finditer(t):
            name = m.group(1)
            if name in KK.C_KW:
                continue
            ps = []
            for p in m.group(2).split(","):
                p = re.sub(r"\[.*?\]|=.*$", "", p).strip()
                mm = re.search(r"([A-Za-z_]\w*)\s*$", p)
                ps.append(mm.group(1) if mm and len(p.split()) >= 2 else "")
            if any(ps) and name not in P:
                P[name] = ps
    return P


def argumente(t, a, b):
    """Top-Level-Argumente in t[a:b] als Liste (start, ende)."""
    d, s0, out = 0, a, []
    for j in range(a, b):
        c = t[j]
        if c in "([{":
            d += 1
        elif c in ")]}":
            d -= 1
        elif c == "," and d == 0:
            out.append((s0, j))
            s0 = j + 1
    out.append((s0, b))
    return out


def parameter_bereiche(t, P):
    out = []
    for m in re.finditer(r"(?<![\w.>:])([A-Za-z_]\w*)\s*\(", t):
        name = m.group(1)
        ps = P.get(name)
        if not ps:
            continue
        a = m.end() - 1
        b = klammer_zu(t, a)
        for k, (x, y) in enumerate(argumente(t, a + 1, b)):
            if k < len(ps) and ps[k] and PARAM.search(ps[k]) and NUM.fullmatch(t[x:y].strip()):
                out.append((x, y, "parameter"))
    for m in re.finditer(r"[.>]\s*([A-Za-z_]\w*)\s*=(?!=)\s*", t):
        if PARAM.search(m.group(1)):
            e = t.find(";", m.end())
            if e > 0 and NUM.fullmatch(t[m.end():e].strip()):
                out.append((m.end(), e, "parameter"))
    return out


def lies_ausnahmen(path):
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh, delimiter="\t", quoting=csv.QUOTE_NONE))


def normwert(lit):
    v = wert(lit)
    return repr(v) if v is not None else lit


def suche(root):
    dateien = kerndateien(root)
    roh = {f: KK.read(f) for f in dateien}
    st = {f: KK.c_strip(roh[f]) for f in dateien}
    P = parameter_namen(st.values())
    funde = []
    for f in dateien:
        t = st[f]
        rel = os.path.relpath(f, root)
        KK.start_name_pos.clear()
        defs = KK.c_functions(t)
        L = KK.Lines(t)
        rl = roh[f].split("\n")
        br = bereiche(t) + parameter_bereiche(t, P)
        gesehen = set()
        for a, b, art in sorted(br):
            for m in NUM.finditer(t, a, b):
                lit = m.group(0)
                # binäres Minus: Vorzeichen nicht zum Literal
                if m.group(1):
                    k = m.start() - 1
                    while k >= 0 and t[k] in " \t\n":
                        k -= 1
                    if k >= 0 and (t[k].isalnum() or t[k] in "_)]."):
                        lit = m.group(2) + m.group(3)
                        pos = m.start(2)
                    else:
                        lit = lit.replace(" ", "")
                        pos = m.start()
                else:
                    pos = m.start()
                if pos in gesehen or frei(lit):
                    continue
                # Feldindex / Array-Größe: x[3] nicht melden
                if t[pos - 1:pos] == "[" and t[pos + len(lit):pos + len(lit) + 1] == "]":
                    continue
                gesehen.add(pos)
                z = L.line(pos)
                fn = ""
                for name, zl, b0, b1 in defs:
                    if b0 <= pos <= b1:
                        fn = name
                        break
                funde.append({"datei": rel, "zeile": z, "funktion": fn, "wert": lit, "art": art,
                              "spalte": pos - L.starts[z - 1], "ausdruck": " ".join(rl[z - 1].split())})
    return funde


def konstanten(root):
    out = []
    for f in kerndateien(root):
        rel = os.path.relpath(f, root)
        roh = KK.read(f)
        st = KK.c_strip(roh)
        rl = roh.split("\n")
        for i, ln in enumerate(rl, 1):
            m = DEF_RX.match(re.sub(r"//.*$|/\*.*?\*/", "", ln)) or CONSTEXPR_RX.search(st.split("\n")[i - 1])
            if not m:
                continue
            name = m.group(1)
            n = len(re.findall(r"(?<![\w.])%s(?!\w)" % re.escape(name), st)) - (0 if ln.lstrip().startswith("#") else 1)
            out.append({"datei": rel, "zeile": i, "name": name, "wert": m.group(2).replace(" ", ""), "fundstellen": n,
                        "ausdruck": " ".join(ln.split())})
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("repo", nargs="?", default=os.path.abspath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--konstanten", action="store_true")
    ap.add_argument("--tsv")
    ap.add_argument("--ausnahmen", default=AUSNAHMEN)
    a = ap.parse_args(argv)
    root = os.path.abspath(a.repo)
    if a.konstanten:
        rows = konstanten(root)
        cols = ["datei", "zeile", "name", "wert", "fundstellen", "ausdruck"]
        fh = open(a.tsv, "w", encoding="utf-8", newline="\n") if a.tsv else sys.stdout
        fh.write("\t".join(cols) + "\n")
        for r in rows:
            fh.write("\t".join(str(r[c]) for c in cols) + "\n")
        if a.tsv:
            fh.close()
        return 0
    funde = suche(root)
    aus = lies_ausnahmen(a.ausnahmen)
    fehler = []
    for r in aus:
        if not r.get("begruendung", "").strip():
            fehler.append("Ausnahme ohne Begründung: %s %s %s" % (r["datei"], r["funktion"], r["wert"]))
    key = {(r["datei"], r["funktion"], normwert(r["wert"])) for r in aus}
    benutzt, rest = set(), []
    for f in funde:
        k1 = (f["datei"], f["funktion"], normwert(f["wert"]))
        k2 = (f["datei"], "*", normwert(f["wert"]))
        if k1 in key or k2 in key:
            benutzt.add(k1 if k1 in key else k2)
            continue
        rest.append(f)
    for k in sorted(key - benutzt):
        fehler.append("Ausnahme ohne Fundstelle: %s %s %s" % k)
    cols = ["datei", "zeile", "funktion", "wert", "art", "ausdruck"]
    if a.tsv:
        with open(a.tsv, "w", encoding="utf-8", newline="\n") as fh:
            fh.write("\t".join(cols) + "\n")
            for f in rest:
                fh.write("\t".join(str(f[c]).replace("\t", " ") for c in cols) + "\n")
    else:   # auch mit --check: jede übrige Fundstelle mit Datei, Zeile und Funktion
        for f in rest:
            print("%s:%d\t%s\t%s\t%s\t%s" % (f["datei"], f["zeile"], f["funktion"], f["wert"], f["art"], f["ausdruck"]))
    for x in fehler:
        print("  " + x)
    print("schwellen: %d Dateien, %d Fundstellen, %d ausgenommen, %d Literale" %
          (len(kerndateien(root)), len(funde), len(funde) - len(rest), len(rest)))
    if a.check:
        return 1 if (rest or fehler) else 0
    return 0


if __name__ == "__main__":
    sys.exit(main())

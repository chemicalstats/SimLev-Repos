#!/usr/bin/env python3
"""core/gen_indikatoren.py – Spezifikation der Indikatorbibliothek aus einer Quelle (seit 1.6.6).

Liest ``core/indikatoren.tsv`` (Funktionen, Methoden, Argumente, Standards je Methode, Bereiche, Ausgaben,
Grenzfallregeln, Quellen; Format im Kopf der Tabelle) und schreibt

    core/indicator_ids.h               Kennzahlen (Familie, Methode), Parameterplätze, n_par, n_out, Standards, Bereiche
                                       und Geltung je Methode für den Kern (core/slk_ind_core.h)
    r/R/indicators_spec.R              .IND_SPEC (Prüfung der Argumente in .ind_call, feste Reihenfolge)
    python/simlev/_indicators_spec.py  IND_SPEC (dasselbe für Python)
    julia/src/indicators_spec.jl       IND_SPEC (dasselbe für Julia)

und die Standardtabellen der Hilfe (nur Funktionen mit umgesetzten Methoden) zwischen den Marken
``indikatoren.tsv: Beginn <funktion>`` und ``indikatoren.tsv: Ende <funktion>`` (Rd-Kommentar ``% ``, in Python als
reST-Kommentar ``.. ``, in Julia als HTML-Kommentar ``<!-- … -->``) in ``r/man/<funktion>.Rd``, im Docstring der
Funktion in ``python/simlev/_ind_indicators.py`` und ``julia/src/ind_indicators.jl`` (auch in den Hüllen der Teile nach
dem Muster ``[<ber>_]indicators[_<teil>]``, etwa ``python/simlev/_ind_indicators_persistence.py``,
``julia/src/ind_indicators_persistence.jl``, ``r/R/ind_indicators_persistence.R``; je Funktion die Datei mit ihren Marken
bzw. ihrer Definition).

Seit 1.7.0 schreibt er außerdem die Argumentlisten der Python- und Julia-Hilfe (Abschnitt ``Args:`` bzw.
``# Argumente``) zwischen den Marken ``indikatoren.tsv: Beginn Argumente <funktion>`` und ``… Ende Argumente
<funktion>`` aus dem Abschnitt ``\\arguments`` der Rd-Seite (eine Quelle; Rd-Auszeichnung in die Schreibweise der
Sprache übertragen: ``\\code{}``, ``\\link{}``, ``\\eqn{}``, ``NULL``/``TRUE``/``FALSE``, ``c(...)``).

Außerdem prüft er die Signaturen der umgesetzten Funktionen in den Hüllen ``r/R/[<ber>_]indicators[_<teil>].R``,
``python/simlev/_[<ber>_]indicators[_<teil>].py`` und ``julia/src/[<ber>_]indicators[_<teil>].jl`` (ohne die erzeugten
Spezifikationen ``indicators_spec``) gegen die Tabelle (Argumente und Reihenfolge: ``x``, erstes Argument, Auswahlargument,
übrige umgesetzte Argumente, ``trading``, ``data``, ``columns``, ``trading_days``; Standards ``NULL``/``None``/``nothing``,
beim Auswahlargument die umgesetzten Methoden, Review A17); eine Abweichung ist ein Fehler.

Aufruf::

    python3 core/gen_indikatoren.py            # schreibt alle Dateien
    python3 core/gen_indikatoren.py --check    # Ende 1, wenn eine Datei abweicht (core/sync.py --check)

Nur Standardbibliothek.
"""
from __future__ import annotations

import argparse
import glob
import math
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SRC = os.path.join(ROOT, "core", "indikatoren.tsv")
OUT_H = os.path.join(ROOT, "core", "indicator_ids.h")
OUT_R = os.path.join(ROOT, "r", "R", "indicators_spec.R")
OUT_PY = os.path.join(ROOT, "python", "simlev", "_indicators_spec.py")
OUT_JL = os.path.join(ROOT, "julia", "src", "indicators_spec.jl")
HELP_R = os.path.join(ROOT, "r", "man", "%s.Rd")
HELP_PY = os.path.join(ROOT, "python", "simlev", "_ind_indicators.py")
HELP_JL = os.path.join(ROOT, "julia", "src", "ind_indicators.jl")


def huellen(sprache):
    """Hüllen einer Sprache: [<ber>_]indicators[_<teil>].<ext> (ohne die Spezifikation), die Datei ohne Teil zuerst."""
    ordner, ext = {"r": (("r", "R"), "R"), "py": (("python", "simlev"), "py"), "jl": (("julia", "src"), "jl")}[sprache]
    d = os.path.join(ROOT, *ordner)
    muster = re.compile(r"^_?(?:[a-z]{3}_)?indicators(_\w+)?\." + ext + "$")
    g = [x for x in sorted(os.listdir(d)) if muster.match(x) and not x.endswith("indicators_spec." + ext)]
    return [os.path.join(d, x) for x in sorted(g, key=lambda x: (muster.match(x).group(1) is not None, x))]
KOPF = "erzeugt von core/gen_indikatoren.py aus core/indikatoren.tsv – nicht von Hand ändern"
SPALTEN = ["art", "funktion", "name", "nr", "stand", "typ", "bereich", "methoden", "standard", "herkunft",
           "ausgaben", "grenzfall", "quelle"]
HERKUNFT = re.compile(r"Erfinder|TTR|TA-Lib|Lehrbuch|Skizze|eigene Festlegung")
TYPEN = ("ganz", "zahl", "wahr", "auswahl", "reihe")
TYP_CODE = {"ganz": 1, "zahl": 2, "wahr": 3, "auswahl": 4, "reihe": 5}
MARKE_A, MARKE_E = "indikatoren.tsv: Beginn", "indikatoren.tsv: Ende"


class Fehler(SystemExit):
    pass


def fehler(nr, text):
    raise Fehler("gen_indikatoren: Zeile %d: %s" % (nr, text))


def bereich_lesen(nr, s):
    """"[1,Inf)" -> (lo, hi, lo_offen, hi_offen)"""
    m = re.fullmatch(r"([\[(])\s*([^,]+?)\s*,\s*([^,]+?)\s*([\])])", s)
    if not m:
        fehler(nr, "Bereich '%s' nicht lesbar" % s)
    zahl = lambda t: {"Inf": math.inf, "-Inf": -math.inf}.get(t, None)   # noqa: E731
    lo, hi = zahl(m.group(2)), zahl(m.group(3))
    lo = float(m.group(2)) if lo is None else lo
    hi = float(m.group(3)) if hi is None else hi
    return lo, hi, m.group(1) == "(", m.group(4) == ")"


def lies():
    """Funktionen in der Reihenfolge der Datei; je Funktion Methoden und Argumente (Platz = erste Zeile)."""
    funs = {}
    with open(SRC, encoding="utf-8") as fh:
        zeilen = fh.read().split("\n")
    kopf = False
    for nr, z in enumerate(zeilen, 1):
        if not z or z.startswith("#"):
            continue
        t = z.split("\t")
        if not kopf:
            if t != SPALTEN:
                fehler(nr, "Kopfzeile %s erwartet" % "/".join(SPALTEN))
            kopf = True
            continue
        if len(t) != len(SPALTEN):
            fehler(nr, "%d Spalten erwartet (%d)" % (len(SPALTEN), len(t)))
        r = dict(zip(SPALTEN, t))
        art, fn = r["art"], r["funktion"]
        ohne = r["standard"] in ("", "-", "NULL")
        if art in ("funktion", "argument") and (r["herkunft"] == "-") != ohne:
            fehler(nr, "Herkunft %s passt nicht zum Standard '%s'" % (r["herkunft"], r["standard"]))
        if r["herkunft"] != "-" and not HERKUNFT.fullmatch(r["herkunft"]):
            fehler(nr, "Herkunft %s unbekannt" % r["herkunft"])
        if art == "funktion":
            if fn in funs:
                fehler(nr, "Funktion %s doppelt" % fn)
            funs[fn] = dict(name=fn, fam=int(r["nr"]), auswahl=None if r["name"] == "-" else r["name"],
                            auswahl_std=r["standard"] if r["standard"] not in ("", "-") else None, paket=r["stand"],
                            eingabe=r["typ"], ausgaben=r["ausgaben"], grenzfall=r["grenzfall"], quelle=r["quelle"],
                            methoden=[], args=[])
            if len({f["fam"] for f in funs.values()}) != len(funs):
                fehler(nr, "Funktionsnummer doppelt")
            continue
        if fn not in funs:
            fehler(nr, "Funktion %s vor ihrer Zeile art = funktion" % fn)
        f = funs[fn]
        if art == "methode":
            mid = int(r["nr"])
            if any(m["name"] == r["name"] or m["id"] == mid for m in f["methoden"]):
                fehler(nr, "Methode %s/%s oder Kennzahl doppelt" % (fn, r["name"]))
            if mid < 1:
                fehler(nr, "Kennzahl der Methode muss >= 1 sein")
            f["methoden"].append(dict(name=r["name"], id=mid, umgesetzt=r["stand"] == "umgesetzt", paket=r["stand"],
                                      laufend="laufend" in r["typ"].split(","), ausgaben=r["ausgaben"].split(","),
                                      grenzfall=r["grenzfall"], quelle=r["quelle"]))
        elif art == "argument":
            if r["typ"] not in TYPEN:
                fehler(nr, "Typ %s unbekannt" % r["typ"])
            a = next((a for a in f["args"] if a["name"] == r["name"]), None)
            werte = r["bereich"].split("|") if r["typ"] == "auswahl" else None
            if a is None:
                a = dict(name=r["name"], typ=r["typ"], werte=werte, je={}, umgesetzt=r["stand"] == "-")
                f["args"].append(a)
            elif a["typ"] != r["typ"] or a["werte"] != werte or a["umgesetzt"] != (r["stand"] == "-"):
                fehler(nr, "Argument %s/%s: Typ oder Werte weichen von der ersten Zeile ab" % (fn, r["name"]))
            ms = [m["name"] for m in f["methoden"]] if r["methoden"] == "*" else r["methoden"].split(",")
            rng = bereich_lesen(nr, r["bereich"]) if r["typ"] in ("ganz", "zahl") else None
            std = None if r["standard"] == "" else r["standard"]
            if std is not None and std != "NULL":
                if r["typ"] == "auswahl" and std not in werte:
                    fehler(nr, "Standard %s nicht unter den Werten" % std)
                if r["typ"] in ("ganz", "zahl"):
                    v = float(std)
                    lo, hi, lo_o, hi_o = rng
                    if not ((v > lo if lo_o else v >= lo) and (v < hi if hi_o else v <= hi)) or \
                            (r["typ"] == "ganz" and v != math.floor(v)):
                        fehler(nr, "Standard %s außerhalb des Bereichs" % std)
            for mn in ms:
                if mn not in [m["name"] for m in f["methoden"]]:
                    fehler(nr, "Methode %s unbekannt (Methodenzeilen vor den Argumenten)" % mn)
                if mn in a["je"]:
                    fehler(nr, "Argument %s für Methode %s doppelt" % (r["name"], mn))
                a["je"][mn] = dict(rng=rng, std=std, herkunft=r["herkunft"], quelle=r["quelle"],
                                  grenzfall=r["grenzfall"])
        else:
            fehler(nr, "art %s unbekannt" % art)
    for f in funs.values():
        if not f["methoden"]:
            raise Fehler("gen_indikatoren: %s ohne Methode" % f["name"])
        if f["auswahl_std"] is not None and f["auswahl_std"] not in [m["name"] for m in f["methoden"]]:
            raise Fehler("gen_indikatoren: %s: Standard %s ist keine Methode" % (f["name"], f["auswahl_std"]))
    return list(funs.values())


def umgesetzt(f):
    return [m for m in f["methoden"] if m["umgesetzt"]]


# ---------------------------------------------------------------------------------------------------------------
# Kopfdatei für den Kern
# ---------------------------------------------------------------------------------------------------------------

def c_name(s):
    return re.sub(r"[^A-Za-z0-9]", "_", s).upper()


def c_double(v):
    if v is None:
        return "IND_NAN"
    if v == math.inf:
        return "IND_INF"
    if v == -math.inf:
        return "-IND_INF"
    return repr(float(v))


def std_code(a, s):
    """Standard als Zahl im Parameterfeld (NaN = keiner): Zahl, Wahrheitswert 0/1, Auswahl 1-basiert."""
    if s is None or s == "NULL":
        return None
    if a["typ"] == "auswahl":
        return float(a["werte"].index(s) + 1)
    if a["typ"] == "wahr":
        return 1.0 if s.upper() == "TRUE" else 0.0
    return float(s)


def kopfdatei(funs):
    L = ["/* core/indicator_ids.h -- %s.", " *",
         " * Kennzahlen der Indikatorbibliothek (Familie = Funktionsnummer, Methode = Kennzahl in der Funktion),",
         " * Parameterplätze (IND_<FUNKTION>_P_<ARGUMENT>, 0-basiert), n_par und n_out je Methode, Standards, Bereiche",
         " * und Geltung je Argument und Methode. Gelesen nur von core/slk_ind_core.h (Prüfung des Aufrufs und",
         " * Standards für nicht gesetzte Plätze, Schritt 1). Werte im Parameterfeld: Zahl; Wahrheitswert",
         " * 0/1; Auswahl 1-basiert in der Reihenfolge der Tabelle; NaN = nicht gesetzt. */",
         "#ifndef SIMLEV_INDICATOR_IDS_H", "#define SIMLEV_INDICATOR_IDS_H", "", "#include <math.h>", "",
         "#define IND_NAN (NAN)", "#define IND_INF (INFINITY)", "",
         "/* Typen der Argumente */",
         "#define IND_T_GANZ 1", "#define IND_T_ZAHL 2", "#define IND_T_WAHR 3", "#define IND_T_AUSWAHL 4",
         "#define IND_T_REIHE 5", "",
         "/* Eintrag je (Methode, Argument): gilt (0/1), Pflicht (0/1), Standard (NaN = keiner), Bereich, Zahl der",
         " * Auswahlwerte */",
         "typedef struct { int gilt, pflicht, typ; double std, lo, hi; int lo_offen, hi_offen, n_werte; } ind_arg;",
         "/* Eintrag je Methode */",
         "/* Eintrag je Methode; k = Zahl der Eingabespalten (0 = beliebig viele), ppy_platz = Platz des Arguments ppy",
         " * (-1: ohne) */",
         "typedef struct { int fam, method, umgesetzt, laufend, n_par, n_out, k, ppy_platz; const char* funktion;",
         "                 const char* name; const ind_arg* args; } ind_meth;", ""]
    L[0] = L[0] % KOPF
    tab = []
    for f in funs:
        F = c_name(f["name"][len("indicator_"):] if f["name"].startswith("indicator_") else f["name"])
        L.append("/* ---- %s (Familie %d) ---- */" % (f["name"], f["fam"]))
        L.append("#define IND_FAM_%s %d" % (F, f["fam"]))
        for m in f["methoden"]:
            L.append("#define IND_%s_%s %d" % (F, c_name(m["name"]), m["id"]))
        for i, a in enumerate(f["args"]):
            L.append("#define IND_%s_P_%s %d" % (F, c_name(a["name"]), i))
        L.append("#define IND_%s_NPAR %d" % (F, len(f["args"])))
        k = 2 if f["eingabe"] == "xy" else (0 if f["eingabe"] == "multi" else 1)
        for m in f["methoden"]:
            nm = "ind_args_%s_%s" % (F.lower(), m["name"])
            zeilen = []
            for a in f["args"]:
                e = a["je"].get(m["name"]) if a["umgesetzt"] else None   # noch nicht umgesetzt: gilt für keine
                if e is None:
                    zeilen.append("{0, 0, %d, IND_NAN, IND_NAN, IND_NAN, 0, 0, %d}" % (TYP_CODE[a["typ"]],
                                                                                       len(a["werte"] or [])))
                    continue
                lo, hi, lo_o, hi_o = e["rng"] if e["rng"] else (None, None, False, False)
                zeilen.append("{1, %d, %d, %s, %s, %s, %d, %d, %d}" % (
                    1 if e["std"] is None else 0, TYP_CODE[a["typ"]], c_double(std_code(a, e["std"])), c_double(lo),
                    c_double(hi), lo_o, hi_o, len(a["werte"] or [])))
            if zeilen:
                L.append("static const ind_arg %s[%d] = {" % (nm, len(zeilen)))
                L.extend("    " + z + "," for z in zeilen)
                L.append("};")
            pp = next((i for i, a in enumerate(f["args"]) if a["name"] == "ppy" and m["name"] in a["je"]), -1)
            tab.append("    {%d, %d, %d, %d, %d, %d, %d, %d, \"%s\", \"%s\", %s}," % (
                f["fam"], m["id"], int(m["umgesetzt"]), int(m["laufend"]), len(f["args"]), len(m["ausgaben"]), k, pp,
                f["name"], m["name"], nm if zeilen else "0"))
        L.append("")
    L.append("/* Alle Methoden (Suche nach fam und method) */")
    L.append("static const ind_meth ind_methods[] = {")
    L.extend(tab)
    L.append("};")
    L.append("#define IND_N_METHODS ((int) (sizeof ind_methods / sizeof ind_methods[0]))")
    L.append("")
    L.append("#endif")
    return "\n".join(L) + "\n"


# ---------------------------------------------------------------------------------------------------------------
# Spezifikation für die Sprachen
# ---------------------------------------------------------------------------------------------------------------

def zahl_txt(v, inf):
    if v is None:
        return None
    if v == math.inf:
        return inf
    if v == -math.inf:
        return "-" + inf
    return repr(float(v)) if v != math.floor(v) else repr(float(v)).replace(".0", "")


def spec_daten(f):
    """Je Funktion: Methoden (Name, Kennzahl, umgesetzt, laufend, Ausgaben); je Argument Platz, Typ, Werte und je
    Methode (Reihenfolge der Methoden) gilt, Pflicht, Standard (Text oder None), lo, hi, lo_offen, hi_offen."""
    ms = f["methoden"]
    args = []
    for i, a in enumerate(f["args"]):
        je = [a["je"].get(m["name"]) for m in ms]
        if not a["umgesetzt"]:
            je = [None] * len(ms)
        args.append(dict(name=a["name"], platz=i + 1, typ=a["typ"], werte=a["werte"],
                         gilt=[e is not None for e in je], pflicht=[e is not None and e["std"] is None for e in je],
                         std=[None if e is None or e["std"] in (None, "NULL") else e["std"] for e in je],
                         lo=[None if e is None or e["rng"] is None else e["rng"][0] for e in je],
                         hi=[None if e is None or e["rng"] is None else e["rng"][1] for e in je],
                         lo_offen=[bool(e and e["rng"] and e["rng"][2]) for e in je],
                         hi_offen=[bool(e and e["rng"] and e["rng"][3]) for e in je]))
    return args


def r_str(s):
    out = []
    for c in s:
        if c in "\\\"":
            out.append("\\" + c)
        elif ord(c) < 128:
            out.append(c)
        else:
            out.append("\\u%04x" % ord(c))
    return '"' + "".join(out) + '"'


def r_vec(xs, f):
    return "c(" + ", ".join(f(x) for x in xs) + ")"


def r_spec(funs):
    def num(v):
        t = zahl_txt(v, "Inf")
        return "NA_real_" if t is None else t
    def txt(v):
        return "NA_character_" if v is None else r_str(v)
    L = ["# r/R/indicators_spec.R -- %s." % KOPF,
         "# Spezifikation der Indikatorfunktionen fuer .ind_call (r/R/ind_indicators.R): je Funktion Familie, Auswahlargument,",
         "# Methoden (Kennzahl, umgesetzt, laufend, Ausgaben) und je Argument Platz im Parameterfeld, Typ, Werte und je Methode",
         "# gilt/Pflicht/Standard/Bereich.", ".IND_SPEC <- list("]
    fl = []
    for f in funs:
        ms = f["methoden"]
        ar = []
        for a in spec_daten(f):
            ar.append("      %s = list(platz = %dL, typ = %s, werte = %s,\n        gilt = %s, pflicht = %s,\n"
                      "        std = %s,\n        lo = %s, hi = %s,\n        lo_offen = %s, hi_offen = %s)" % (
                          a["name"], a["platz"], r_str(a["typ"]), "NULL" if a["werte"] is None else r_vec(a["werte"], r_str),
                          r_vec(a["gilt"], lambda b: "TRUE" if b else "FALSE"),
                          r_vec(a["pflicht"], lambda b: "TRUE" if b else "FALSE"), r_vec(a["std"], txt),
                          r_vec(a["lo"], num), r_vec(a["hi"], num),
                          r_vec(a["lo_offen"], lambda b: "TRUE" if b else "FALSE"),
                          r_vec(a["hi_offen"], lambda b: "TRUE" if b else "FALSE")))
        fl.append("  %s = list(fam = %dL, auswahl = %s, auswahl_std = %s, eingabe = %s,\n"
                  "    methoden = %s,\n    ids = %s,\n    umgesetzt = %s,\n    laufend = %s,\n    ausgaben = list(%s),\n"
                  "    args = list(%s))" % (
                      f["name"], f["fam"], txt(f["auswahl"]), txt(f["auswahl_std"]), r_str(f["eingabe"]),
                      r_vec([m["name"] for m in ms], r_str), r_vec([m["id"] for m in ms], lambda i: "%dL" % i),
                      r_vec([m["umgesetzt"] for m in ms], lambda b: "TRUE" if b else "FALSE"),
                      r_vec([m["laufend"] for m in ms], lambda b: "TRUE" if b else "FALSE"),
                      ", ".join(r_vec(m["ausgaben"], r_str) for m in ms),
                      ("\n" + ",\n".join(ar) + "\n    ") if ar else ""))
    L.append(",\n".join(fl))
    L.append(")")
    return "\n".join(L) + "\n"


def py_str(s):
    out = []
    for c in s:
        if c in "\\\"":
            out.append("\\" + c)
        elif ord(c) < 128:
            out.append(c)
        else:
            out.append("\\u%04x" % ord(c))
    return '"' + "".join(out) + '"'


def py_spec(funs):
    def num(v):
        t = zahl_txt(v, "math.inf")
        return "None" if t is None else t
    def txt(v):
        return "None" if v is None else py_str(v)
    def lst(xs, f):
        return "[" + ", ".join(f(x) for x in xs) + "]"
    L = ['"""Spezifikation der Indikatorfunktionen (%s).' % KOPF, "",
         "Je Funktion Familie, Auswahlargument, Methoden (Kennzahl, umgesetzt, laufend, Ausgaben) und je Argument Platz im",
         "Parameterfeld, Typ, Werte und je Methode gilt/Pflicht/Standard/Bereich; genutzt von ``_ind_indicators._ind_call``.",
         '"""', "import math", "", "IND_SPEC = {"]
    for f in funs:
        ms = f["methoden"]
        L.append("    %s: {" % py_str(f["name"]))
        L.append("        \"fam\": %d, \"auswahl\": %s, \"auswahl_std\": %s, \"eingabe\": %s," % (
            f["fam"], txt(f["auswahl"]), txt(f["auswahl_std"]), py_str(f["eingabe"])))
        L.append("        \"methoden\": %s," % lst([m["name"] for m in ms], py_str))
        L.append("        \"ids\": %s," % lst([m["id"] for m in ms], str))
        L.append("        \"umgesetzt\": %s," % lst([m["umgesetzt"] for m in ms], str))
        L.append("        \"laufend\": %s," % lst([m["laufend"] for m in ms], str))
        L.append("        \"ausgaben\": %s," % lst(ms, lambda m: lst(m["ausgaben"], py_str)))
        L.append("        \"args\": {")
        for a in spec_daten(f):
            L.append("            %s: {\"platz\": %d, \"typ\": %s, \"werte\": %s," % (
                py_str(a["name"]), a["platz"], py_str(a["typ"]), "None" if a["werte"] is None else lst(a["werte"], py_str)))
            L.append("                \"gilt\": %s, \"pflicht\": %s," % (lst(a["gilt"], str), lst(a["pflicht"], str)))
            L.append("                \"std\": %s," % lst(a["std"], txt))
            L.append("                \"lo\": %s, \"hi\": %s," % (lst(a["lo"], num), lst(a["hi"], num)))
            L.append("                \"lo_offen\": %s, \"hi_offen\": %s}," % (lst(a["lo_offen"], str),
                                                                             lst(a["hi_offen"], str)))
        L.append("        },")
        L.append("    },")
    L.append("}")
    return "\n".join(L) + "\n"


def jl_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("$", "\\$") + '"'


def jl_spec(funs):
    def num(v):
        t = zahl_txt(v, "Inf")
        return "nothing" if t is None else (t + ".0" if re.fullmatch(r"-?\d+", t) else t)
    def txt(v):
        return "nothing" if v is None else jl_str(v)
    def lst(xs, f, typ="Any"):
        return typ + "[" + ", ".join(f(x) for x in xs) + "]"
    b = lambda x: "true" if x else "false"   # noqa: E731
    L = ["# julia/src/indicators_spec.jl -- %s." % KOPF,
         "# Spezifikation der Indikatorfunktionen für _ind_call (julia/src/ind_indicators.jl): je Funktion Familie, Auswahlargument,",
         "# Methoden (Kennzahl, umgesetzt, laufend, Ausgaben) und je Argument Platz im Parameterfeld, Typ, Werte und je Methode",
         "# gilt/Pflicht/Standard/Bereich.",
         "const IND_SPEC = Dict{String,Any}("]
    fl = []
    for f in funs:
        ms = f["methoden"]
        ar = []
        for a in spec_daten(f):
            ar.append("            %s => (platz = %d, typ = %s, werte = %s,\n"
                      "                gilt = %s, pflicht = %s,\n                std = %s,\n"
                      "                lo = %s, hi = %s,\n                lo_offen = %s, hi_offen = %s)" % (
                          jl_str(a["name"]), a["platz"], jl_str(a["typ"]),
                          "nothing" if a["werte"] is None else lst(a["werte"], jl_str, "String"),
                          lst(a["gilt"], b, "Bool"), lst(a["pflicht"], b, "Bool"),
                          lst(a["std"], txt, "Union{Nothing,String}"),
                          lst(a["lo"], num, "Union{Nothing,Float64}"), lst(a["hi"], num, "Union{Nothing,Float64}"),
                          lst(a["lo_offen"], b, "Bool"), lst(a["hi_offen"], b, "Bool")))
        fl.append("    %s => (fam = %d, auswahl = %s, auswahl_std = %s, eingabe = %s,\n"
                  "        methoden = %s,\n        ids = %s,\n        umgesetzt = %s,\n        laufend = %s,\n"
                  "        ausgaben = %s,\n        argnamen = %s,\n        args = Dict{String,Any}(%s))" % (
                      jl_str(f["name"]), f["fam"], txt(f["auswahl"]), txt(f["auswahl_std"]), jl_str(f["eingabe"]),
                      lst([m["name"] for m in ms], jl_str, "String"), lst([m["id"] for m in ms], str, "Int"),
                      lst([m["umgesetzt"] for m in ms], b, "Bool"), lst([m["laufend"] for m in ms], b, "Bool"),
                      lst(ms, lambda m: lst(m["ausgaben"], jl_str, "String"), "Vector{String}"),
                      lst([a["name"] for a in f["args"]], jl_str, "String"),
                      ("\n" + ",\n".join(ar)) if ar else ""))
    L.append(",\n".join(fl))
    L.append(")")
    return "\n".join(L) + "\n"


# ---------------------------------------------------------------------------------------------------------------
# Standardtabellen der Hilfe
# ---------------------------------------------------------------------------------------------------------------

def help_zellen(f, sprache):
    """Kopf und Zeilen der Standardtabelle (nur umgesetzte Methoden und Argumente, die für eine davon gelten)."""
    null = {"r": "NULL", "py": "None", "jl": "nothing"}[sprache]
    ms = umgesetzt(f)
    args = [a for a in f["args"] if a["umgesetzt"] and any(m["name"] in a["je"] for m in ms)]
    kopf = [f["auswahl"] or "Methode"] + [a["name"] for a in args] + ["Quelle"]
    rows = []
    for m in ms:
        z = ['"%s"' % m["name"]]
        for a in args:
            e = a["je"].get(m["name"])
            if e is None:
                z.append("–")
            elif e["std"] is None:
                z.append("Pflicht")
            elif e["std"] == "NULL":
                z.append(null)
            elif a["typ"] == "auswahl":
                z.append('"%s"' % e["std"])
            elif a["typ"] == "wahr":
                z.append({"r": e["std"].upper(), "py": e["std"].capitalize(), "jl": e["std"].lower()}[sprache])
            else:
                z.append(e["std"])
            if e is not None and e["herkunft"] != "-" and e["std"] not in (None, "NULL"):
                z[-1] += " (%s)" % e["herkunft"]
        z.append(m["quelle"])
        rows.append(z)
    bereiche = []
    for a in args:
        teile = {}
        for m in ms:
            e = a["je"].get(m["name"])
            if e is None:
                continue
            if a["typ"] in ("ganz", "zahl"):
                lo, hi, lo_o, hi_o = e["rng"]
                t = []
                if lo != -math.inf:
                    t.append(("> " if lo_o else "≥ ") + zahl_txt(lo, "Inf"))
                if hi != math.inf:
                    t.append(("< " if hi_o else "≤ ") + zahl_txt(hi, "Inf"))
                d = ("ganze Zahl" if a["typ"] == "ganz" else "Zahl") + (" " + " und ".join(t) if t else "")
            elif a["typ"] == "auswahl":
                d = "einer von " + ", ".join('"%s"' % w for w in a["werte"])
            elif a["typ"] == "wahr":
                d = {"r": "TRUE oder FALSE", "py": "True oder False", "jl": "true oder false"}[sprache]
            else:
                d = "Zahlenreihe"
            teile.setdefault(d, []).append(m["name"])
        if len(teile) == 1:
            bereiche.append("%s: %s" % (a["name"], next(iter(teile))))
        else:
            bereiche.append("%s: %s" % (a["name"], "; ".join("%s (%s)" % (d, ", ".join(ms_)) for d, ms_ in teile.items())))
    return kopf, rows, bereiche


def help_r(f):
    kopf, rows, ber = help_zellen(f, "r")
    esc = lambda s: s.replace("\\", "\\\\").replace("%", "\\%").replace("{", "\\{").replace("}", "\\}")   # noqa: E731
    L = ["\\tabular{%s}{" % ("l" * len(kopf)),
         "  " + " \\tab ".join("\\strong{%s}" % esc(k) for k in kopf) + " \\cr"]
    for z in rows:
        L.append("  " + " \\tab ".join(esc(c) for c in z) + " \\cr")
    L.append("}")
    if ber:   # seit 1.6.6: ohne Argumente (indicator_trend_mode) keine Zeile Bereiche
        L.append("Bereiche: " + "; ".join(esc(b) for b in ber) + ".")
    return L


def help_txt(f, sprache):
    kopf, rows, ber = help_zellen(f, sprache)
    if sprache == "jl":
        L = ["| " + " | ".join(kopf) + " |", "|" + "|".join("---" for _ in kopf) + "|"]
        L += ["| " + " | ".join(z) + " |" for z in rows]
        if ber:
            L.append("")
            L.append("Bereiche: " + "; ".join(ber) + ".")
        return L
    w = [max(len(k), *(len(z[i]) for z in rows)) for i, k in enumerate(kopf)]
    L = ["  ".join(k.ljust(w[i]) for i, k in enumerate(kopf)).rstrip(),
         "  ".join("-" * w[i] for i in range(len(kopf)))]
    L += ["  ".join(c.ljust(w[i]) for i, c in enumerate(z)).rstrip() for z in rows]
    if ber:
        L.append("")
        L.append("Bereiche: " + "; ".join(ber) + ".")
    return L


def ersetze_marken(text, name, neu, praefix, pfad):
    """Ersetzt den Block zwischen der Marke "<praefix>indikatoren.tsv: Beginn <name>" und "... Ende <name>"."""
    a = "%s%s %s" % (praefix, MARKE_A, name)
    e = "%s%s %s" % (praefix, MARKE_E, name)
    i, j = text.find(a), text.find(e)
    if i < 0 or j < i:
        raise Fehler("gen_indikatoren: %s: Marken '%s' … '%s' fehlen" % (os.path.relpath(pfad, ROOT), a, e))
    i = text.index("\n", i) + 1
    k = text.rfind("\n", 0, j) + 1
    einzug = text[k:j]
    return text[:i] + "".join(einzug + z + "\n" if z else "\n" for z in neu) + text[k:]


# ---------------------------------------------------------------------------------------------------------------
# Argumentlisten der Python- und Julia-Hilfe aus der Rd-Seite (seit 1.7.0)

_EQN = [("\\ge", "≥"), ("\\le", "≤"), ("\\lambda", "λ"), ("\\sigma", "σ"), ("\\varepsilon", "ε"),
        ("\\eta", "η"), ("\\gamma", "γ"), ("\\delta", "δ"), ("\\dots", "…"), ("\\log", "log"),
        ("\\bar x", "x̄"), ("\\,", " ")]


def _klammer(text, i):
    """Index der zu text[i] == "{" gehörenden schließenden Klammer (\\{ und \\} zählen nicht)."""
    d, k = 0, i
    while k < len(text):
        c = text[k]
        if c == "\\" and k + 1 < len(text) and text[k + 1] in "{}%\\":
            k += 2
            continue
        if c == "{":
            d += 1
        elif c == "}":
            d -= 1
            if d == 0:
                return k
        k += 1
    raise Fehler("gen_indikatoren: Klammer ohne Ende in Rd-Text")


def rd_argumente(pfad):
    """[(namen, text)] der Einträge \\item{namen}{text} im Abschnitt \\arguments der Rd-Seite."""
    t = open(pfad, encoding="utf-8").read()
    i = t.find("\\arguments{")
    if i < 0:
        return []
    j = _klammer(t, i + len("\\arguments"))
    blk, out, k = t[i + len("\\arguments{"):j], [], 0
    while True:
        k = blk.find("\\item{", k)
        if k < 0:
            return out
        e = _klammer(blk, k + 5)
        namen = [n.strip() for n in blk[k + 6:e].split(",")]
        e2 = _klammer(blk, e + 1)
        out.append((namen, " ".join(blk[e + 2:e2].split())))
        k = e2 + 1


def _code(c, sprache):
    """Inhalt von \\code{} in der Schreibweise der Sprache (NULL, TRUE/FALSE, c(...))."""
    w = {"py": ("None", "True", "False"), "jl": ("nothing", "true", "false")}[sprache]
    c = re.sub(r"\bNULL\b", w[0], c)
    c = re.sub(r"\bTRUE\b", w[1], c)
    c = re.sub(r"\bFALSE\b", w[2], c)
    c = re.sub(r"\bc\(([^()]*)\)", lambda m: "[" + m.group(1) + "]", c)
    c = re.sub(r"\b(\w+)\$(\w+)", r'\1["\2"]', c)          # d$spx -> d["spx"]
    return c


def rd_zu_text(s, sprache):
    q = "``" if sprache == "py" else "`"
    out, k = [], 0
    while k < len(s):
        m = re.match(r"\\(code|eqn|link|dQuote|emph|strong)(\[[^\]]*\])?\{", s[k:])
        if m:
            a = k + m.end() - 1
            e = _klammer(s, a)
            inner = s[a + 1:e]
            tag = m.group(1)
            if tag == "code":
                lk = re.fullmatch(r"\\link(?:\[[^\]]*\])?\{([^{}]*)\}", inner)
                inner = lk.group(1) if lk else rd_zu_text(inner, sprache).replace(q, "")
                out.append(q + _code(inner, sprache) + q)
            elif tag == "eqn":
                for x, y in _EQN:
                    inner = inner.replace(x.replace("\\\\", "\\"), y)
                out.append(inner.replace("{", "").replace("}", ""))
            elif tag == "dQuote":
                out.append("„" + rd_zu_text(inner, sprache) + "“")
            else:
                out.append(rd_zu_text(inner, sprache))
            k = e + 1
            continue
        if s.startswith("\\%", k):
            out.append("%")
            k += 2
            continue
        out.append(s[k])
        k += 1
    return "".join(out)


def _umbruch(text, breite, erst, folge):
    import textwrap
    z = textwrap.wrap(text, breite, break_long_words=False, break_on_hyphens=False)
    return [erst + z[0]] + [folge + x for x in z[1:]] if z else [erst.rstrip()]


def help_args(f, sprache):
    """Zeilen des Abschnitts Args: (Python) bzw. # Argumente (Julia) aus der Rd-Seite der Funktion."""
    items = rd_argumente(HELP_R % f["name"])

    if sprache == "py":
        L = ["Args:"]
        for namen, t in items:
            L += _umbruch("%s: %s" % (", ".join(namen), rd_zu_text(t, "py")), 108, "    ", "        ")
        return L
    L = ["# Argumente"]
    for namen, t in items:
        # $ leitet in Julia-Docstrings eine Einsetzung ein
        L += _umbruch("%s: %s" % (", ".join("`%s`" % n for n in namen), rd_zu_text(t, "jl").replace("$", "\\$")), 114,
                      "- ", "  ")
    return L


def marken_einfuegen(text, name, praefix, vor):
    """Fügt leere Marken "Argumente <name>" vor der Zeile ein, die mit vor beginnt (nur einmal je Funktion)."""
    a = "%s%s Argumente %s" % (praefix, MARKE_A, name)
    if a in text:
        return text
    d = text.find("%s%s %s" % (praefix, MARKE_A, name))
    if d < 0:
        return text
    st = text.rfind("\n" + vor, 0, d)
    vorher = text.rfind("%s%s Ende" % (praefix, MARKE_E.split(" Ende")[0]), 0, d)
    # ohne Absatz "Standards" (oder nur vor einer früheren Funktion): direkt vor der Marke der Tabelle
    k = st + 1 if st >= 0 and st > vorher and st > text.rfind('"""', 0, d) else text.rfind("\n", 0, d) + 1
    zl = text[text.rfind("\n", 0, d) + 1:d]
    einzug = zl[:len(zl) - len(zl.lstrip())]
    e = "%s%s Argumente %s" % (praefix, MARKE_E, name)
    ende = " -->" if praefix.startswith("<!--") else ""
    return text[:k] + einzug + a + ende + "\n" + einzug + e + ende + "\n\n" + text[k:]


# Beispiele der Python- und Julia-Hilfe aus dem Abschnitt \\examples der Rd-Seite (seit 1.7.0): einfache Zuweisungen
# (Zahlenvektoren, Zufallspfade, data.frame mit Datum) und Aufrufe der Indikatoren werden übertragen; Zeilen, die
# sich nicht übertragen lassen (z. B. identical()), entfallen. Zufallszahlen kommen aus dem Generator der Sprache,
# die Werte sind daher nicht gleich, das Beispiel läuft aber in jeder Sprache.

def _r_zeilen(ex):
    """Anweisungen eines R-Beispiels (Fortsetzungszeilen bei offenen Klammern zusammengefügt)."""
    out, cur, d = [], "", 0
    for z in ex.split("\n"):
        if not z.strip() or z.lstrip().startswith("#"):
            continue
        cur = (cur + " " + z.strip()) if cur else z.strip()
        d = cur.count("(") - cur.count(")")
        if d <= 0:
            out.extend(t.strip() for t in cur.split("; ") if t.strip())
            cur = ""
    return out


def _r_ausdruck(e, sprache):
    """Vektorausdruck aus R (rnorm, cumprod, cumsum, exp, sin, seq_len, c(), as.Date + 0:n) übertragen; None, wenn
    etwas Unbekanntes vorkommt."""
    py = sprache == "py"
    erlaubt = r"^[\w\s.,+\-*/()\"':]*$"
    if not re.match(erlaubt, e) or re.search(r"\b(?!rnorm|cumprod|cumsum|exp|sin|seq_len|c|as|Date)[A-Za-z_]\w*\(", e):
        return None
    m = re.fullmatch(r'as\.Date\("(\d{4})-(\d{2})-(\d{2})"\)\s*\+\s*0:(\d+)', e.strip())
    if m:
        n = int(m.group(4)) + 1
        return ('pd.date_range("%s-%s-%s", periods=%d)' % (m.group(1), m.group(2), m.group(3), n) if py else
                "Date(%d, %d, %d) .+ Day.(0:%d)" % (int(m.group(1)), int(m.group(2)), int(m.group(3)), n - 1))
    def rn(mm):
        n, mu, sd = (t.strip() for t in mm.group(1).split(","))
        return "rng.normal(%s, %s, %s)" % (mu, sd, n) if py else "(%s .+ %s .* randn(rng, %s))" % (mu, sd, n)
    e = re.sub(r"rnorm\(([^()]*)\)", rn, e)
    e = re.sub(r"seq_len\((\d+)\)", (lambda mm: "np.arange(1, %d)" % (int(mm.group(1)) + 1)) if py else r"(1:\1)", e)
    e = re.sub(r"\bc\(([^()]*)\)", (lambda mm: "np.array([%s])" % re.sub(r"\bNA\b", "np.nan", mm.group(1))) if py else
               (lambda mm: "Float64[%s]" % re.sub(r"\bNA\b", "NaN", mm.group(1))), e)
    for f in ("cumprod", "cumsum", "exp", "sin"):
        e = re.sub(r"\b%s\(" % f, ("np.%s(" % f) if py else ("%s(" % f if f.startswith("cum") else "%s.(" % f), e)
    if not py:
        for o in ("*", "+", "/", "-"):
            e = e.replace(" %s " % o, " .%s " % o)
    return e


def _r_wert(v, sprache):
    v = v.strip()
    w = {"py": {"TRUE": "True", "FALSE": "False", "NULL": "None"}, "jl": {"TRUE": "true", "FALSE": "false",
                                                                         "NULL": "nothing"}}[sprache]
    if v in w:
        return w[v]
    m = re.fullmatch(r"c\((.*)\)", v)
    if m:
        return "[" + m.group(1) + "]"
    if re.fullmatch(r'-?[\d.]+(e-?\d+)?|"[^"]*"|[A-Za-z_]\w*', v):
        return v
    return None


def _r_aufruf(z, sprache, namen=None):
    """indicator_*(...) bzw. tail(indicator_*(...)[, k]) / table(indicator_*(...), ...) als Ausgabe."""
    m = re.fullmatch(r"(?:tail|table)\((indicator_\w+\(.*\))(?:,\s*[^()]*)?\)", z) or re.fullmatch(r"(indicator_\w+\(.*\))", z)
    if not m:
        return None
    c = m.group(1)
    fn = c[:c.index("(")]
    inner = c[len(fn) + 1:-1]
    pos, kw = [], []
    for t, _ in split_args(inner):
        t = t.strip()
        if "=" in t and not t.startswith('"'):
            k, v = (x.strip() for x in t.split("=", 1))
            vv = _r_wert(v, sprache)
            if vv is None:
                return None
            kw.append((k, vv))
        else:
            vv = _r_wert(t, sprache)
            if vv is None:
                return None
            pos.append(vv)
    if namen and len(pos) > 1:                      # weitere Positionsargumente als Schlüsselwörter (Python, Julia)
        kw = [(namen[i], v) for i, v in enumerate(pos) if i >= 1] + kw
        pos = pos[:1]
    if sprache == "py":
        return "print(simlev.%s(%s))" % (fn, ", ".join(pos + ["%s=%s" % kv for kv in kw]))
    return "println(%s(%s%s))" % (fn, ", ".join(pos), ("; " + ", ".join("%s = %s" % kv for kv in kw)) if kw else "")


def split_args(t):
    out, d, cur, q = [], 0, "", None
    for ch in t:
        if q:
            cur += ch
            if ch == q:
                q = None
            continue
        if ch in "\"'":
            q = ch
        elif ch in "([":
            d += 1
        elif ch in ")]":
            d -= 1
        if ch == "," and d == 0:
            out.append((cur, None))
            cur = ""
            continue
        cur += ch
    if cur.strip():
        out.append((cur, None))
    return out


def help_beispiel(f, sprache):
    t = open(HELP_R % f["name"], encoding="utf-8").read()
    i = t.find("\\examples{")
    if i < 0:
        return None
    ex = t[i + len("\\examples{"):_klammer(t, i + len("\\examples"))]
    zeilen, rng, aufruf = [], False, False
    for z in _r_zeilen(ex):
        if z == "set.seed(1)":
            rng = True
            continue
        m = re.fullmatch(r"([A-Za-z_]\w*)\s*<-\s*data\.frame\((.*)\)", z)
        if m:
            teile = []
            for a, _ in split_args(m.group(2)):
                k, v = (x.strip() for x in a.split("=", 1))
                vv = _r_ausdruck(v, sprache)
                if vv is None:
                    return None
                teile.append(('"%s": %s' if sprache == "py" else '"%s" => %s') % (k, vv))
            zeilen.append(("%s = pd.DataFrame({%s})" if sprache == "py" else "%s = RFrame(%s)") % (m.group(1), ", ".join(teile)))
            continue
        m = re.fullmatch(r"([A-Za-z_]\w*)\s*<-\s*(.*)", z)
        if m:
            vv = _r_ausdruck(m.group(2), sprache)
            if vv is None:
                return None
            zeilen.append("%s = %s" % (m.group(1), vv))
            continue
        c = _r_aufruf(z, sprache, erwartet(f))
        if c is not None:
            zeilen.append(c)
            aufruf = True
    if not aufruf:
        return None
    if sprache == "py":
        kopf = ["import numpy as np, pandas as pd, simlev"] + (["rng = np.random.default_rng(1)"] if rng else [])
        return ["Beispiel::", ""] + ["    " + z for z in kopf + zeilen]
    kopf = ["using SimLev, Random, Dates"] + (["rng = MersenneTwister(1)"] if rng else [])
    return ["# Beispiel", "```julia"] + kopf + zeilen + ["```"]


def beispiel_marken(text, name, praefix):
    """Leere Marken "Beispiel <name>" hinter der Tabellenmarke der Funktion einfügen (einmal)."""
    a = "%s%s Beispiel %s" % (praefix, MARKE_A, name)
    if a in text:
        return text
    e0 = "%s%s %s" % (praefix, MARKE_E, name)
    d = text.find(e0)
    if d < 0:
        return text
    k = text.index("\n", d) + 1
    zl = text[text.rfind("\n", 0, d) + 1:d]
    einzug = zl[:len(zl) - len(zl.lstrip())]
    ende = " -->" if praefix.startswith("<!--") else ""
    e = "%s%s Beispiel %s" % (praefix, MARKE_E, name)
    return text[:k] + "\n" + einzug + a + ende + "\n" + einzug + e + ende + "\n" + text[k:]


# ---------------------------------------------------------------------------------------------------------------

def dateien(funs):
    out = {OUT_H: kopfdatei(funs), OUT_R: r_spec(funs), OUT_PY: py_spec(funs), OUT_JL: jl_spec(funs)}
    hilfe = [f for f in funs if umgesetzt(f)]
    for f in hilfe:
        p = HELP_R % f["name"]
        alt = out.get(p) or (open(p, encoding="utf-8").read() if os.path.isfile(p) else None)
        if alt is None:
            raise Fehler("gen_indikatoren: %s fehlt" % os.path.relpath(p, ROOT))
        out[p] = ersetze_marken(alt, f["name"], help_r(f), "% ", p)
    for sprache, praefix in (("py", ".. "), ("jl", "<!-- ")):
        if not hilfe:
            continue
        pfade = huellen(sprache)
        if not os.path.isfile(pfade[0]):
            raise Fehler("gen_indikatoren: %s fehlt" % os.path.relpath(pfade[0], ROOT))
        texte = {pf: open(pf, encoding="utf-8").read() for pf in pfade if os.path.isfile(pf)}
        for f in hilfe:
            marke = "%s%s %s" % (praefix, MARKE_A, f["name"])
            pfad = next((pf for pf in pfade if pf in texte and marke in texte[pf]), pfade[0])
            texte[pfad] = ersetze_marken(texte[pfad], f["name"], help_txt(f, sprache), praefix, pfad)
            # seit 1.7.0: Argumentliste aus der Rd-Seite, Marken vor dem Absatz der Standardtabelle
            vor = "    Standards" if sprache == "py" else "Standards"
            texte[pfad] = marken_einfuegen(texte[pfad], f["name"], praefix, vor)
            texte[pfad] = ersetze_marken(texte[pfad], "Argumente " + f["name"], help_args(f, sprache), praefix, pfad)
            bsp = help_beispiel(f, sprache)
            if bsp is not None:
                texte[pfad] = beispiel_marken(texte[pfad], f["name"], praefix)
                texte[pfad] = ersetze_marken(texte[pfad], "Beispiel " + f["name"], bsp, praefix, pfad)
        out.update(texte)
    return out


# ---------------------------------------------------------------------------------------------------------------
# Signaturen der Sprachen gegen die Tabelle (A17; Prüfplan 10)
# ---------------------------------------------------------------------------------------------------------------

ALLGEMEIN = ["trading", "data", "columns", "trading_days"]


def erwartet(f):
    """Argumente der Funktion in der Reihenfolge der Signatur: x, erstes Argument der Tabelle, Auswahlargument, übrige
    Argumente (nur umgesetzte, die für eine umgesetzte Methode gelten), dann trading, data, columns, trading_days."""
    ms = umgesetzt(f)
    args = [a["name"] for a in f["args"] if a["umgesetzt"] and any(m["name"] in a["je"] for m in ms)]
    kopf = args[:1] + ([f["auswahl"]] if f["auswahl"] else []) + args[1:]
    return ["x"] + kopf + ALLGEMEIN


def std_erwartet(f, name, sprache):
    werte = '", "'.join(m["name"] for m in umgesetzt(f))
    if name == f["auswahl"] and f["auswahl_std"] is not None:
        return {"r": 'c("%s")', "py": '("%s")', "jl": '("%s")'}[sprache] % werte
    if name == "trading_days":
        return {"r": 'c("auto", "filled", "all")', "py": '("auto", "filled", "all")', "jl": '("auto", "filled", "all")'}[sprache]
    return {"r": "NULL", "py": "None", "jl": "nothing"}[sprache]


def signatur(text, sprache, fn):
    """Argumente und Standards der Definition von fn im Quelltext (einfacher Leser, Klammern ausgeglichen)."""
    muster = {"r": r"\n%s <- function\(" % fn, "py": r"\ndef %s\(" % fn, "jl": r"\nfunction %s\(" % fn}[sprache]
    m = re.search(muster, text)
    if not m:
        return None
    i, tiefe, k = m.end(), 1, m.end()
    while tiefe:
        c = text[k]
        tiefe += c in "([{"
        tiefe -= c in ")]}"
        k += 1
    teile, cur, tiefe = [], "", 0
    for c in text[i:k - 1].replace("\n", " ").replace(";", ","):
        if c == "," and tiefe == 0:
            teile.append(cur)
            cur = ""
            continue
        tiefe += c in "([{"
        tiefe -= c in ")]}"
        cur += c
    teile.append(cur)
    out = []
    for t in (t.strip() for t in teile):
        if not t or t in ("*",) or t.startswith("**"):
            continue
        n, _, d = t.partition("=")
        out.append((n.strip(), re.sub(r"\s+", " ", d.strip())))
    return out


def pruefe_signaturen(funs):
    bad = []
    for sprache in ("r", "py", "jl"):
        pfad = huellen(sprache)[0]
        text = "".join("\n" + open(pf, encoding="utf-8").read() for pf in huellen(sprache) if os.path.isfile(pf))
        for f in funs:
            if not umgesetzt(f):
                continue
            sig = signatur(text, sprache, f["name"])
            if sig is None:
                bad.append("%s: %s fehlt" % (os.path.relpath(pfad, ROOT), f["name"]))
                continue
            namen = [n.rstrip("_") if sprache == "py" and n == "lambda_" else n for n, _ in sig]
            if namen != erwartet(f):
                bad.append("%s: %s hat (%s), Tabelle verlangt (%s)" % (os.path.relpath(pfad, ROOT), f["name"],
                                                                      ", ".join(namen), ", ".join(erwartet(f))))
                continue
            for (n, d), e in zip(sig, erwartet(f)):
                want = std_erwartet(f, e, sprache) if e != "x" else {"r": "NULL", "py": "None", "jl": "nothing"}[sprache]
                if d != want:
                    bad.append("%s: %s: Standard von %s ist %s, Tabelle verlangt %s" % (
                        os.path.relpath(pfad, ROOT), f["name"], n, d or "(keiner)", want))
    return bad


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args(argv)
    funs = lies()
    bad = 0
    for z in pruefe_signaturen(funs):
        print("gen_indikatoren: Signatur: " + z)
        bad += 1
    for p, txt in dateien(funs).items():
        alt = open(p, encoding="utf-8").read() if os.path.isfile(p) else None
        if alt == txt:
            continue
        if a.check:
            print("gen_indikatoren: %s ist nicht aktuell" % os.path.relpath(p, ROOT))
            bad += 1
        else:
            with open(p, "w", encoding="utf-8", newline="\n") as fh:
                fh.write(txt)
            print("gen_indikatoren: %s geschrieben" % os.path.relpath(p, ROOT))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())

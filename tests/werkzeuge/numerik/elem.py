#!/usr/bin/env python3
"""tests/werkzeuge/numerik/elem.py – Elementarfunktionen im Kern nur über eine Stelle (Kernvertrag 3.3).

    python3 tests/werkzeuge/numerik/elem.py [--repo R] [--check] [--liste]

Die Elementarfunktionen des Kerns stehen an einer Stelle, ``core/slc_gel_elem.h`` (mit ``core/slc_gel_elem.cpp``):
``sl_exp``, ``sl_log``, ``sl_log1p``, ``sl_expm1``, ``sl_pow``, ``sl_sin``, ``sl_cos``, ``sl_tan``, ``sl_atan``,
``sl_asin``, ``sl_tanh``, ``sl_log10``, ``sl_log2``, ``sl_hypot`` für die Rechnungen des Kerns und ``sl_libm_*``
(System-libm mit Absicht) nur für die Nachbauten von R-Grundfunktionen, deren Ergebnis R selbst mit der libm rechnet
(Ausgabe und Lesen von Zahlen, R-Ausdrücke in Python). ``lgamma`` hat eine eigene Umsetzung (``slc_lgamma_pos``,
``core/slc_gsp_special.cpp``).

Durchsucht (auf dem Quelltext ohne Kommentare und Zeichenketten) ``core/*.h``, ``core/*.cpp`` und die Hüllen ohne
Kernkopie (``r/src/*.cpp``/``*.h``, ``python/src/_ext*``, ``julia/deps/*.cpp``) nach

  aufruf   direkter Aufruf einer libm-Funktion (``exp(``, ``std::exp(``, ``::exp(`` …, auch die Formen mit ``f``
           und ``l``) außerhalb von ``core/slc_gel_elem.h``/``core/slc_gel_elem.cpp``,
  verweis  derselbe Name ohne Aufruf (Funktionszeiger; nur die Grundnamen, ``sinf`` kann eine Variable sein),
  libm     Aufruf von ``sl_libm_*`` außerhalb der Dateien in LIBM_ERLAUBT.

Nicht gemeldet: ``sqrt``, ``floor``, ``ceil``, ``fabs``, ``fmod`` (exakt bestimmt) und alle übrigen Funktionen der
math.h ohne Rundungsfehler (``ldexp``, ``frexp``, ``copysign``, ``trunc``, ``round`` …), Elementfunktionen
(``a.exp(``, ``p->log(``) und Namen in anderen Namensräumen (``X::log(``).

``--check``: Ende 0, wenn es keine Fundstelle gibt („0 direkte Aufrufe“), sonst 1 mit Liste. ``--liste``: alle
Fundstellen und die Zahl der Aufrufe je Datei und Funktion der einen Stelle. Ohne Schalter: Zählung je Datei.
Nur Standardbibliothek; liest den Quelltext über tests/werkzeuge/numerik/numerik.py, baut und startet nichts.
"""
import argparse
import collections
import glob
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numerik as N  # noqa: E402

STELLE = ("core/slc_gel_elem.h", "core/slc_gel_elem.cpp")
# Dateien, die die System-libm mit Absicht rufen dürfen: Nachbauten von R-Grundfunktionen nur für Python und Julia
# (R rechnet dort selbst mit der libm)
LIBM_ERLAUBT = ("core/slc_gnu_rbase.cpp", "core/slc_gel_rbase.cpp", "core/slc_gka_rbase.cpp", "core/slc_gla_rbase.cpp",
                "core/slc_gop_rbase.cpp", "core/slc_gfm_rbase_fmt.cpp", "core/slc_gnu_rbase_num.cpp")
EIGENE = ("exp log log1p expm1 pow sin cos tan atan asin tanh log10 log2 hypot").split()
LIBM_BASIS = ("exp exp2 exp10 expm1 log log2 log10 log1p logb pow sin cos tan asin acos atan atan2 sinh cosh tanh "
              "asinh acosh atanh hypot cbrt erf erfc tgamma lgamma").split()
LIBM = sorted(set(LIBM_BASIS + [f + "f" for f in LIBM_BASIS] + [f + "l" for f in LIBM_BASIS]))
NAME_RX = re.compile(r"(?<![\w.])((?:std)?::)?\b(%s)\b" % "|".join(LIBM))
SL_RX = re.compile(r"(?<![\w.])\b(sl_(?:libm_)?(?:%s)l?)\s*\(" % "|".join(EIGENE))


def dateien(root):
    out = []
    for pat in ("core/*.h", "core/*.cpp"):
        out += sorted(os.path.relpath(p, root) for p in glob.glob(os.path.join(root, pat)))
    kern = {os.path.basename(p) for p in out}
    for pat in ("r/src/*.cpp", "r/src/*.h", "python/src/_ext*.cpp", "python/src/_ext*.h", "julia/deps/*.cpp"):
        out += sorted(os.path.relpath(p, root) for p in glob.glob(os.path.join(root, pat))
                      if os.path.basename(p) not in kern)
    return out


def suche(root):
    """-> (fundstellen [(datei, zeile, funktion, art, name)], zaehlung {(datei, sl_name): n})"""
    funde, zahl = [], collections.Counter()
    for rel in dateien(root):
        d = N.Datei(root, rel)
        st = d.st
        for m in NAME_RX.finditer(st):
            pre, name = m.group(1) or "", m.group(2)
            a = m.start()
            if pre == "" and a >= 2 and st[a - 2:a] in ("->", "::"):
                continue
            if pre == "::" and a >= 1 and (st[a - 1].isalnum() or st[a - 1] == "_"):
                continue
            rest = st[m.end():]
            call = re.match(r"\s*\(", rest) is not None
            if not call and name not in LIBM_BASIS:
                continue   # Formen mit f und l nur als Aufruf (Variablen wie sinf)
            # Deklaration oder Definition einer gleichnamigen Funktion bzw. Variablen (Typ davor) ist kein Aufruf
            davor = st[max(0, a - 40):a]
            if re.search(r"\b(?:double|float|int|auto|void|static|inline|const)\s*[\*&]?\s*$", davor):
                continue
            if rel in STELLE:
                continue
            funk = d.besitzer(m.start())[0]
            funde.append((rel, d.zeile(m.start()), funk, "aufruf" if call else "verweis", pre + name))
        for m in SL_RX.finditer(st):
            name = m.group(1)
            if rel in STELLE:
                continue
            zahl[(rel, name)] += 1
            if name.startswith("sl_libm_") and rel not in LIBM_ERLAUBT:
                funde.append((rel, d.zeile(m.start()), d.besitzer(m.start())[0], "libm", name))
    return funde, zahl


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--repo", default=os.path.normpath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--liste", action="store_true")
    a = ap.parse_args(argv)
    funde, zahl = suche(a.repo)
    n_sl = sum(v for (f, k), v in zahl.items() if not k.startswith("sl_libm_"))
    n_libm = sum(v for (f, k), v in zahl.items() if k.startswith("sl_libm_"))
    if a.liste:
        for r in funde:
            print("%s:%d\t%s\t%s\t%s" % r)
        for (f, k), v in sorted(zahl.items()):
            print("%s\t%s\t%d" % (f, k, v))
    elif not a.check:
        je = collections.Counter(f for (f, k), v in zahl.items() for _ in range(v))
        for f, v in sorted(je.items()):
            print("%-40s %4d" % (f, v))
    je_fn = collections.Counter()
    for (f, k), v in zahl.items():
        je_fn[k] += v
    print("elem: %d Dateien mit Aufrufen der einen Stelle, %d Aufrufe sl_* (%s), %d sl_libm_*; %d direkte Aufrufe "
          "oder Verweise außerhalb der Stelle" % (len({f for f, k in zahl}), n_sl,
                                                  ", ".join("%s %d" % kv for kv in je_fn.most_common()
                                                            if not kv[0].startswith("sl_libm_")), n_libm, len(funde)))
    if a.check and funde:
        for r in funde:
            print("  %s:%d\t%s\t%s\t%s" % r)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

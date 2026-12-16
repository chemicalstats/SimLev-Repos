#!/usr/bin/env python3
"""tests/werkzeuge/numerik/fehlwert.py – Fehlwert-Hilfen und Bitmuster-Prüfungen im Kern finden (Kernvertrag Regel 6).

    python3 tests/werkzeuge/numerik/fehlwert.py [--repo R] [--check] [--liste]

Regel 6: Im Kern ist ein Gleitkommawert eine Zahl oder fehlend (``x != x``); der Kern unterscheidet nicht zwischen NA
und NaN, sagt im Inneren kein Bitmuster zu und rechnet nach IEEE. Genau ein Bitmuster setzt der Auslass
(``sl_na_auslass``, ``core/slc_gkx_ctx.cpp``; Muster ``SL_NA_BITS`` in ``core/slc_gkx_ctx.h``).

Durchsucht alle Kerndateien (``core/*.h``, ``core/*.cpp``) auf dem Quelltext ohne Kommentare und Zeichenketten
(Präprozessorzeilen eingeschlossen) nach:

  hilfe     Namen der entfallenen Hilfen der Regeln „linker NaN-Operand“ und „NA vor NaN“ und der NA-Prädikate:
            slc_lnan, slc_quiet, simlev_nan2_, simlev_quiet_, simlev_bits_, simlev_add, simlev_sub, simlev_mul,
            simlev_div, sl_num_nan2_, simlev_r_nan2_, simlev_r_min2, simlev_r_max2, simlev_is_na, slr_is_na,
            slr_bits_d, rv_is_na, is_nan_strict, nan_regel, na_math2, nan_pick_
  nutzlast  Zahlen, die die NA-Nutzlast prüfen oder bilden: ``1954``, Sechzehnerzahlen mit dem unteren Wort ``7A2``
            (z. B. ``0x7FF00000000007A2``) und das Ruhe-Bit ``0x0008000000000000``

Erlaubt ist allein die Definition des Auslass-Musters (``#define SL_NA_BITS`` in ``core/slc_gkx_ctx.h``).
``--check``: Ende 0, wenn nichts gefunden wird („… 0 Hilfen übrig“), sonst 1 mit Liste. ``--liste``: alle Fundstellen
mit Datei, Zeile, Funktion und Art. Ohne Schalter: Zählung je Datei. Nur Standardbibliothek; liest den Quelltext über
tests/werkzeuge/numerik/numerik.py, baut und startet nichts.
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

HILFEN = ("slc_lnan", "slc_quiet", "simlev_nan2_", "simlev_quiet_", "simlev_bits_", "simlev_add", "simlev_sub",
          "simlev_mul", "simlev_div", "sl_num_nan2_", "simlev_r_nan2_", "simlev_r_min2", "simlev_r_max2",
          "simlev_is_na", "slr_is_na", "slr_bits_d", "rv_is_na", "is_nan_strict", "nan_regel", "na_math2",
          "nan_pick_")
HILFE_RX = re.compile(r"\b(%s)\b" % "|".join(HILFEN))
NUTZLAST_RX = re.compile(r"\b(1954[uUlL]*|0[xX][0-9A-Fa-f]*7[aA]2[uUlL]*|0[xX]0*8000000000000[uUlL]*)\b")
ERLAUBT = {("core/slc_gkx_ctx.h", "SL_NA_BITS")}
DEF_RX = re.compile(r"#\s*define\s+(\w+)")


def fundstellen(root):
    out = []
    for p in sorted(glob.glob(os.path.join(root, "core", "*.h")) + glob.glob(os.path.join(root, "core", "*.cpp"))):
        rel = os.path.relpath(p, root).replace(os.sep, "/")
        d = N.Datei(root, rel)
        st = d.st2
        for art, rx in (("hilfe", HILFE_RX), ("nutzlast", NUTZLAST_RX)):
            for m in rx.finditer(st):
                z = d.zeile(m.start())
                zeile = st[st.rfind("\n", 0, m.start()) + 1:st.find("\n", m.start())]
                dm = DEF_RX.match(zeile.strip())
                if dm and (rel, dm.group(1)) in ERLAUBT:
                    continue
                f = d.besitzer(m.start())[0] or (("#define " + dm.group(1)) if dm else "")
                out.append((rel, z, f, art, m.group(1)))
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--repo", default=os.path.abspath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--liste", action="store_true")
    a = ap.parse_args(argv)
    f = fundstellen(a.repo)
    if a.liste or (a.check and f):
        for rel, z, fn, art, txt in f:
            print("%s:%d | %s | %s | %s" % (rel, z, fn, art, txt))
    if not a.check and not a.liste:
        je = collections.Counter(rel for rel, *_ in f)
        for rel, n in sorted(je.items()):
            print("%-40s %d" % (rel, n))
    arten = collections.Counter(x[3] for x in f)
    print("fehlwert: %d Hilfen übrig (hilfe %d, nutzlast %d)" % (len(f), arten["hilfe"], arten["nutzlast"]))
    return 1 if (a.check and f) else 0


if __name__ == "__main__":
    sys.exit(main())

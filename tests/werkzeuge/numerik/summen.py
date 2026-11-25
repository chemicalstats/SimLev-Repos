#!/usr/bin/env python3
"""tests/werkzeuge/numerik/summen.py – Summen im Kern außerhalb der Summenregel finden (Kernvertrag Regeln 3 bis 5).

    python3 tests/werkzeuge/numerik/summen.py [--repo R] [--check] [--liste]

Durchsucht alle Kerndateien (``core/*.h``, ``core/*.cpp``) nach Stellen, an denen eine Summe, ein Mittel, eine Varianz,
eine Kovarianz oder eine Kumulation an der Summenregel vorbei läuft. Die Summenregel ist ``slc_acc``
(``slc_acc_init``/``slc_acc_add``/``slc_acc_val``), die Mittelregel ``slc_mean_ix`` und der C++-Wert ``slc_sum``
(alle in ``core/slc_la_internal.h``). Gesucht werden (auf dem Quelltext ohne Kommentare und Zeichenketten):

  long_double  ``long double`` bzw. ``ldouble`` (je Funktion eine Fundstelle, ausdruck ``long double``)
  kopie        eigene Neumaier-Schritte (``fabs(s) >= fabs(v)`` mit Korrektur ``(s - t) + v``) außerhalb von
               ``slc_acc_add`` (je Zeile)
  schleife     Aufsummieren in einer Schleife (``for``, ``while``, ``do``): ``a += …``, ``a -= …``, ``a = a + …``,
               ``a = a - …`` (je Anweisung, ausdruck = Anweisung ohne Leerraumunterschiede)

Nicht gemeldet (keine Summe im Sinn der Regel oder schon nach der Regel):
  - Ziel als ganze Zahl, Wahrheitswert oder Zeiger deklariert (``int``, ``int64_t``, ``size_t``, ``bool``, ``T *p`` …)
    oder als ``slc_sum``; Ziel mit der Variablen der innersten Schleife (elementweise) und Zuwachs ohne Namen (Konstante);
  - Rekursionen: der Zuwachs enthält das Ziel selbst (``e = e + a * (x - e)``; Glättung, Filter, Iterationsschritt).

Jede übrige Fundstelle muss in einer der beiden Listen stehen (Schlüssel datei + funktion + ausdruck + nr):
  ``register/ausnahmen.tsv``                 geführte Ausnahmen (Regel 4): art ``gradient``, ``hesse`` (einfache
                                             Schleife), ``long_double`` (Lesen und Formatieren von Zahlen wie R)
  ``tests/werkzeuge/numerik/summen_ausnahmen.tsv``  keine Summe im Sinn von Regel 3: art ``iteration`` (Schritt
                                             eines Verfahrens), ``bestand`` (fortgeschriebener Bestand, Zustand),
                                             ``ganzzahlig`` (Summe ganzer Zahlen, genau), ``zerlegung`` (Elimination
                                             bzw. Rückwärtseinsetzen einer Zerlegung), ``test`` (Testfunktion)
Spalte ``begruendung`` ist Pflicht. ``nr`` zählt gleiche Ausdrücke in derselben Funktion (1 = erster).

``--check``: Ende 0, wenn jede Fundstelle in einer Liste steht und jede Listenzeile im Code vorkommt („… 0 offen“),
sonst 1 mit Liste. ``--liste``: alle Fundstellen mit Zeile und Einordnung (auch der nicht gemeldeten Rekursionen).
Ohne Schalter: Zählung je Datei und Einordnung. Nur Standardbibliothek; liest den Quelltext über
tests/werkzeuge/numerik/numerik.py und tests/werkzeuge/kernkarte/kernkarte.py, baut und startet nichts.
"""
import argparse
import collections
import csv
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numerik as N  # noqa: E402

KOLS = ["datei", "funktion", "ausdruck", "nr", "art", "begruendung"]
REG_ARTEN = {"gradient", "hesse", "long_double"}
EIGENE_ARTEN = {"iteration", "bestand", "ganzzahlig", "zerlegung", "test"}
GANZ_TYP = r"(?:int|int8_t|int16_t|int32_t|int64_t|uint8_t|uint16_t|uint32_t|uint64_t|size_t|ptrdiff_t|long|" \
           r"unsigned|short|char|bool|R_xlen_t|std::size_t|std::ptrdiff_t|std::int64_t|signed\s+char)"
KONFORM_TYP = r"slc_sum"


KEIN_TYP = {"return", "else", "case", "goto", "delete", "new", "throw", "sizeof", "typedef", "using", "struct",
            "if", "while", "for", "switch", "do"}
TYP_RX = re.compile(r"\s*(?:for\s*\(\s*)?((?:(?:const|static|constexpr|register|volatile)\s+)*)"
                    r"((?:std::|simlev::)?[A-Za-z_]\w*(?:\s*<[^<>;]*>)?)(?:\s*([\*&])\s*|\s+|(?<=>))"
                    r"([A-Za-z_]\w*)\s*([=;,\[({)]|$)")


def _teile(t):
    """Teile einer Deklaration an Kommas der obersten Ebene."""
    out, depth, cur = [], 0, []
    for c in t:
        if c in "([{<":
            depth += 1
        elif c in ")]}>":
            depth -= 1
        if c == "," and depth == 0:
            out.append("".join(cur))
            cur = []
        else:
            cur.append(c)
    out.append("".join(cur))
    return out


def deklarationen(txt):
    """Deklarationen in txt: [(pos, name, art, zeiger)] mit art ganz, konform, fliess (double/float/auto) oder
    anders; pos = Beginn der Anweisung."""
    out = []
    start = 0
    for m in re.finditer(r"[;{}]", txt + ";"):
        st = txt[start:m.start()]
        pos = start
        start = m.end()
        mm = TYP_RX.match(st)
        if not mm or mm.group(2) in KEIN_TYP or mm.group(4) in KEIN_TYP:
            continue
        typ = re.sub(r"\s+", "", mm.group(2))
        if re.fullmatch(GANZ_TYP, typ):
            art = "ganz"
        elif re.search(r"\bslc_sum\b", typ):
            art = "konform"
        elif typ in ("double", "float", "auto"):
            art = "fliess"
        else:
            art = "anders"
        rest = st[mm.start(3) if mm.group(3) else mm.start(4):]
        for t in _teile(rest):
            dm = re.match(r"\s*([\*&]?)\s*(?:const\s+)?([A-Za-z_]\w*)", t)
            if dm and dm.group(2) not in KEIN_TYP:
                out.append((pos, dm.group(2), art, dm.group(1) == "*"))
    return out


def typ_von(dekl, name, pos):
    """Art und Zeiger der letzten Deklaration von name vor pos (oder None)."""
    best = None
    for p, n, art, z in dekl:
        if n == name and p <= pos:
            best = (art, z)
    return best


def schleifen_alle(st, b0, b1):
    """for-, while- und do-Schleifen im Bereich: [(variablen, rumpf_start, rumpf_ende)]."""
    out = list(N.schleifen(st, b0, b1))
    for m in re.finditer(r"(?<![\w.])while\s*\(", st[b0:b1]):
        s = b0 + m.end() - 1
        depth, j = 0, s
        for j in range(s, b1):
            if st[j] == "(":
                depth += 1
            elif st[j] == ")":
                depth -= 1
                if depth == 0:
                    break
        k = j + 1
        while k < b1 and st[k].isspace():
            k += 1
        if k < b1 and st[k] == ";":            # Ende einer do-Schleife
            continue
        out.append((set(), j + 1, N._anweisung_ende(st, j + 1)))
    for m in re.finditer(r"(?<![\w.])do\s*\{", st[b0:b1]):
        s = b0 + m.end() - 1
        out.append((set(), s, N._anweisung_ende(st, s)))
    return out


def fundstellen(d):
    """[(funktion, pos, art, ausdruck, einordnung)] einer Kerndatei; einordnung '' = zu prüfen, sonst Grund."""
    out = []
    for name, z, b0, b1 in d.defs:
        body = d.st[b0:b1]
        if re.search(r"\blong\s+double\b|\bldouble\b", body):
            if name == "research_vec" and d.rv:
                bes = sorted({d.besitzer(b0 + m.start())[0]
                              for m in re.finditer(r"\blong\s+double\b|\bldouble\b", body)})
            else:
                bes = [name]
            for b in bes:
                out.append((b, b0, "long_double", "long double", ""))
    for b, pos, a in N.neumaier_kopien(d):
        out.append((b, pos, "kopie", a, ""))
    oben = "\n".join(ln if not ln.startswith((" ", "\t")) else "" for ln in d.st.split("\n"))
    dekl_datei = deklarationen(oben)
    for name, z, b0, b1 in d.defs:
        kopf = d.kopf.get(b0, "")
        txt = kopf + d.st[b0:b1]
        off = b0 - len(kopf)
        dekl = deklarationen(txt)
        loops = schleifen_alle(d.st, b0, b1)
        for m in N.AKK_RX.finditer(d.st, b0, b1):
            ziel = m.group(1) or m.group(4)
            rhs = m.group(3) or m.group(7)
            p = m.start()
            innen = [lp for lp in loops if lp[1] <= p < lp[2]]
            if not innen:
                continue
            lv = min(innen, key=lambda lp: lp[2] - lp[1])[0]      # innerste Schleife
            basis = re.match(r"[A-Za-z_]\w*", ziel).group(0)
            t = typ_von(dekl, basis, p - off) or typ_von(dekl_datei, basis, len(oben))
            if t is not None:
                art, zeig = t
                if art in ("konform", "ganz"):
                    continue
                if zeig and "[" not in ziel:
                    continue
            namen_ziel = set(re.findall(r"[A-Za-z_]\w*", ziel))
            if namen_ziel & lv:                                  # elementweise in der innersten Schleife
                aussen = [lp[0] for lp in innen if lp[0] and lp[0] is not lv]
                if not any(v and not (v & namen_ziel) for v in aussen):
                    continue                                     # sonst Vektorsumme über eine äußere Schleife
            if not re.search(r"[A-Za-z_]", rhs) or rhs.count(")") > rhs.count("("):   # Konstante, Schleifenkopf
                continue
            ausdruck = N.ws(d.st[m.start():m.end()])
            name_b = d.besitzer(p)[0] or name
            zrx = r"(?<![\w.])%s(?![\w(])" % re.escape(N.ws(ziel)).replace(r"\ ", r"\s*")
            einordnung = "rekursion" if re.search(zrx, rhs) else ""
            out.append((name_b, p, "schleife", ausdruck, einordnung))
    return out


def lies_liste(path):
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8", newline="") as fh:
        return [r for r in csv.DictReader((ln for ln in fh if not ln.startswith("#")), delimiter="\t",
                                          quoting=csv.QUOTE_NONE)]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--repo", default=os.path.abspath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--liste", action="store_true")
    a = ap.parse_args(argv)
    root = os.path.abspath(a.repo)
    reg = lies_liste(os.path.join(root, "register", "ausnahmen.tsv"))
    eig = lies_liste(os.path.join(root, "tests", "werkzeuge", "numerik", "summen_ausnahmen.tsv"))
    probleme = []
    liste = {}
    for quelle, rows, arten in (("register/ausnahmen.tsv", reg, REG_ARTEN),
                                ("summen_ausnahmen.tsv", eig, EIGENE_ARTEN)):
        for r in rows:
            k = (r["datei"], r["funktion"], N.ws(r["ausdruck"]), r["nr"])
            if r.get("art") not in arten:
                probleme.append("%s: unbekannte art %r: %s | %s | %s #%s" % ((quelle, r.get("art")) + k))
            if not (r.get("begruendung") or "").strip():
                probleme.append("%s: ohne begruendung: %s | %s | %s #%s" % ((quelle,) + k))
            if k in liste:
                probleme.append("doppelt: %s | %s | %s #%s" % k)
            liste[k] = (quelle, r.get("art", ""))
    kern = sorted(f for f in os.listdir(os.path.join(root, "core")) if f.endswith((".h", ".cpp")))
    funde = []
    for f in kern:
        rel = "core/" + f
        d = N.Datei(root, rel)
        zaehl = collections.Counter()
        for b, pos, art, aus, ein in fundstellen(d):
            zaehl[(b, aus)] += 1
            k = (rel, b, aus, str(zaehl[(b, aus)]))
            if not ein:
                ein = ("%s:%s" % liste[k]) if k in liste else "offen"
            funde.append((k, d.zeile(pos), art, ein))
    gesehen = {k for k, z, art, ein in funde}
    offen = [(k, z, art) for k, z, art, ein in funde if ein == "offen"]
    weg = [k for k in liste if k not in gesehen]
    if a.liste:
        for k, z, art, ein in funde:
            print("%s:%d\t%s\t%s\t#%s\t%s\t%s" % (k[0], z, k[1], k[2], k[3], art, ein))
    if a.check or not a.liste:
        for k, z, art in offen:
            print("offen: %s:%d | %s | %s | %s #%s" % (k[0], z, art, k[1], k[2], k[3]))
        for k in weg:
            print("nicht mehr im Code (%s): %s | %s | %s #%s" % ((liste[k][0],) + k))
        for p in probleme:
            print(p)
        zahl = collections.Counter(ein.split(":")[-1] if ein != "offen" else "offen" for k, z, art, ein in funde)
        print("summen: %d Fundstellen (%s), %d offen, %d Listenzeilen ohne Fundstelle, %d Listenfehler"
              % (len(funde), ", ".join("%s %d" % kv for kv in sorted(zahl.items())), len(offen), len(weg),
                 len(probleme)))
    if a.check:
        return 1 if (offen or weg or probleme) else 0
    return 0


if __name__ == "__main__":
    sys.exit(main())

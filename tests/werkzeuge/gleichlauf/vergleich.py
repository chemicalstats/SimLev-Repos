#!/usr/bin/env python3
"""Python gegen R: alle Fälle von Bereichsdateien nachrechnen (Gleichlauf; bis 1.4.0 compare_reference.py
und compare_golden.py).

Aufruf: python3 tests/werkzeuge/gleichlauf/vergleich.py [--erwartet TSV] [--protokoll P] <datei.jsonl.gz | ordner> ...
        [-k muster] [-v]

Ohne Pfad der Katalog ``tests/<gruppe>/faelle``. Ordner: alle ``*.jsonl.gz`` darin. Vergleich wie die Tests
(``tests/lib/faelle.py``): Modulfälle mit ``tests/lib/reftree.py`` (mit der Toleranzstufe aus ``tests/lib/toleranz.tsv``,
seit 1.6.4), Engine-Fälle mit ``run_engine``.
Ausgabe je Modul ``<modul> <ok>/<n> bitgleich`` und ``Gesamt: <ok>/<n>``; Ende 1 bei einer Abweichung. Die Fälle
werden einzeln gelesen und geprüft (seit 1.6.3; bis 1.6.2 alle einer Datei zugleich).

``--protokoll P`` (seit 1.6.3) gilt für den folgenden Pfad: dessen Ausgabe (FAIL-Zeilen, Modulzeilen,
``Gesamt: <ok>/<n>``) geht nach P, genau wie bei einem eigenen Aufruf nur mit diesem Pfad; auf die Konsole kommt dann
je Datei ``Datei <pfad>: <ok>/<n> (<s> s)`` bzw. ``Datei <pfad>: FEHLER (…)`` (ein Prozess für mehrere Dateien,
``tests/werkzeuge/gleichlauf/run.py``). Ende 1, wenn eine dieser Dateien abweicht oder keinen Fall hat, oder wenn die
Dateien ohne Protokoll zusammen abweichen.

``--erwartet TSV`` (seit 1.7.0; ``tests/werkzeuge/gleichlauf/erwartet.tsv``, Format dort): erwartete Abweichungen gegen R
je Familie mit Begründung. Ein abweichender Fall, den eine Zeile für Python trifft, wird mit den Regeln der Zeilen noch
einmal verglichen; ist er dann gleich, zählt er als erwartet (Zeile ``ERWARTET <fall>: <regel>`` mit der ersten
Abweichung im Protokoll, Modulzeile ``<ok>/<n> bitgleich, <e> erwartet``) und weicht nicht ab. Ohne die Option wie bisher.
"""
import gzip
import json
import os
import re
import sys
import time
from json.decoder import scanstring

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "lib"))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
import conftest  # noqa: E402,F401  (Pfad zum gebauten Paket wie in den Tests)
import faelle  # noqa: E402
import reftree  # noqa: E402

ERWARTET = []          # (Fall-Muster, Pfad-Muster, Toleranz, Regel, ganzer Fall) aus --erwartet, Zeilen für Python
KLASSEN = ("stellen", "fehlwert", "diskret")


def lies_erwartet(path, sprache):
    """erwartet.tsv lesen: Zeilen für ``sprache`` als (Fall-Muster, Pfad-Muster, Toleranz, Regel, ganzer Fall)."""
    out, kopf = [], True
    with open(path, encoding="utf-8") as fh:
        for nr, ln in enumerate(fh, 1):
            ln = ln.rstrip("\n")
            if not ln.strip() or ln.startswith("#"):
                continue
            f = ln.split("\t")
            if kopf:
                if f != ["fall", "pfad", "sprachen", "klasse", "max_rel", "regel", "begruendung"]:
                    raise ValueError("%s: Kopfzeile fall, pfad, sprachen, klasse, max_rel, regel, begruendung erwartet" % path)
                kopf = False
                continue
            if len(f) != 7 or f[3] not in KLASSEN or not f[5] or not f[6]:
                raise ValueError("%s, Zeile %d: sieben Spalten, Klasse aus %s, Regel und Begründung erwartet" % (path, nr, KLASSEN))
            spr = f[2].split(",")
            if not spr or any(x not in ("py", "jl") for x in spr):
                raise ValueError("%s, Zeile %d: sprachen py, jl oder py,jl" % (path, nr))
            if f[3] == "stellen":
                tol = float(f[4]) if f[4] else 1e-12
                if not (0.0 < tol < 1e-6):
                    raise ValueError("%s, Zeile %d: max_rel %r außerhalb (0, 1e-6)" % (path, nr, f[4]))
            elif f[4]:
                raise ValueError("%s, Zeile %d: max_rel nur für die Klasse stellen" % (path, nr))
            else:
                tol = reftree.FEHLWERT if f[3] == "fehlwert" else float("inf")
            if sprache in spr:
                out.append((reftree._muster(f[0]), reftree._muster(f[1]), tol, f[5], f[1] == "*" and f[3] == "diskret"))
    return out


def erwartet(c, store, key):
    """Regel(n) der Zeilen, unter denen der abweichende Fall gleich ist, sonst None."""
    zeilen = [z for z in ERWARTET if z[0].match(key)]
    if not zeilen:
        return None
    ganz = [z for z in zeilen if z[4]]   # Klasse diskret mit Pfad *: der ganze Fall (auch Fehler gegen Ergebnis)
    if ganz:
        return ", ".join(sorted({z[3] for z in ganz}))
    reftree.ZUSATZ[:] = [(z[0], z[1], z[2]) for z in zeilen]
    try:
        errs = faelle.pruefe(c, store)
    except Exception:  # noqa: BLE001
        errs = ["Werkzeugfehler"]
    finally:
        reftree.ZUSATZ[:] = []
    return None if errs else ", ".join(sorted({z[3] for z in zeilen}))


_LEER = re.compile(r"[ \t\n\r]*")


class Speicher:
    """Eingabespeicher, der seine Werte erst bei Bedarf liest: die Kopfzeile bleibt als Text, je Schlüssel von
    ``inputs`` der Bereich des Werts; ``store[k]`` liest den Wert mit json.loads (derselbe Baum wie aus der ganzen
    Zeile; bei doppelten Schlüsseln gilt wie bei json.loads der letzte). So liegt nie der ganze Speicher als Baum vor."""

    def __init__(self, text):
        self.text, self.wert = text, None
        dec = json.JSONDecoder()
        i = _LEER.match(text, 0).end()
        if text[i:i + 1] != "{":
            raise ValueError("Kopfzeile ist kein JSON-Objekt")
        i += 1
        while True:
            i = _LEER.match(text, i).end()
            if text[i] == "}":
                break
            k, i = scanstring(text, i + 1)
            i = _LEER.match(text, _LEER.match(text, i).end() + 1).end()      # nach ':'
            if k == "inputs" and text[i] == "{":
                wert, i = {}, i + 1
                while True:
                    i = _LEER.match(text, i).end()
                    if text[i] == "}":
                        i += 1
                        break
                    kk, i = scanstring(text, i + 1)
                    i = _LEER.match(text, _LEER.match(text, i).end() + 1).end()
                    _, e = dec.raw_decode(text, i)
                    wert[kk] = (i, e)
                    i = _LEER.match(text, e).end()
                    if text[i] == ",":
                        i += 1
                self.wert = wert
            else:
                if k == "inputs":
                    raise ValueError("inputs ist kein JSON-Objekt")
                _, i = dec.raw_decode(text, i)
            i = _LEER.match(text, i).end()
            if text[i] == ",":
                i += 1
        if self.wert is None:
            raise KeyError("inputs")

    def __contains__(self, k):
        return k in self.wert

    def __getitem__(self, k):
        a, e = self.wert[k]
        return json.loads(self.text[a:e])


def bereich_strom_speicher(path):
    """Wie faelle.bereich_strom, aber zuerst der Eingabespeicher als Speicher, dann die Fälle einzeln."""
    with gzip.open(path, "rt", encoding="utf-8") as fh:
        yield Speicher(fh.readline())
        for ln in fh:
            if ln.strip():
                yield json.loads(ln)


def pruefe_datei(out, f, k, verbose):
    """Fälle der Datei f prüfen, Ausgabe nach out; (ok, n)."""
    strom = bereich_strom_speicher(f)
    store = next(strom)
    stat = {}
    zeit = {}
    zf = os.environ.get("SIMLEV_ZEITEN")   # seit 1.6.5: Laufzeit je Fall, Zeilen „py<TAB>Kennung<TAB>Sekunden“
    zh = open(zf, "a", encoding="utf-8") if zf else None
    for c in strom:
        key = faelle.kennung(c)
        if k and k not in key:
            continue
        m = key.split("/")[0]
        t0 = time.perf_counter()
        try:
            errs = faelle.pruefe(c, store, verbose=verbose)
        except Exception as e:  # noqa: BLE001
            errs = ["Werkzeugfehler: %r" % e]
        dt = time.perf_counter() - t0
        zeit.setdefault(m, []).append(dt)
        if zh:
            zh.write("py\t%s\t%.6f\n" % (key, dt))
        ok, n, ne = stat.get(m, (0, 0, 0))
        regel = erwartet(c, store, key) if errs and ERWARTET else None
        stat[m] = (ok + (not errs), n + 1, ne + (regel is not None))
        if regel is not None:
            print("ERWARTET %s: %s" % (key, regel), file=out)
            print("    " + errs[0].replace("\n", "\n    ")[:600], file=out)
        elif errs:
            print("FAIL %s" % key, file=out)
            for e in (errs if verbose else errs[:4]):
                print("    " + e.replace("\n", "\n    ")[: (20000 if verbose else 600)], file=out)
    if zh:
        zh.close()
    for m, (ok, n, ne) in stat.items():
        print("%-16s %d/%d bitgleich%s" % (m, ok, n, ", %d erwartet" % ne if ne else ""), file=out)
    for m, ts in zeit.items():   # seit 1.6.5: Laufzeit je Modul
        ts = sorted(ts)
        print("zeit %-16s n=%d median=%.3f ms summe=%.3f s" % (m, len(ts), 1000 * ts[len(ts) // 2], sum(ts)), file=out)
    return sum(s[0] + s[2] for s in stat.values()), sum(s[1] for s in stat.values())


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    paths, k, verbose, prot = [], None, False, None
    it = iter(argv)
    for a in it:
        if a in ("-h", "--help"):
            print(__doc__)
            return 0
        if a in ("-k", "--protokoll", "--erwartet"):
            v = next(it, None)
            if v is None:
                print("vergleich.py: %s ohne Wert" % a, file=sys.stderr)
                return 2
            if a == "-k":
                k = v
            elif a == "--erwartet":
                ERWARTET[:] = lies_erwartet(v, "py")
            else:
                prot = v
        elif a == "-v":
            verbose = True
        else:
            paths.append((a, prot))
            prot = None
    paths = paths or [(faelle.faelle_dir(g), None) for g in faelle.GRUPPEN]
    tot = tot_ok = o_ok = o_n = 0
    ohne, eigen_ok = False, True
    for p, pr in paths:
        if pr is None:          # Ausgabe auf die Konsole
            ohne = True
            for f in (faelle.bereiche(p) if os.path.isdir(p) else [p]):
                ok, n = pruefe_datei(sys.stdout, f, k, verbose)
                o_ok += ok
                o_n += n
            continue
        if os.path.isdir(p):
            print("vergleich.py: --protokoll gilt für eine Datei, nicht für den Ordner %s" % p, file=sys.stderr)
            return 2
        t0 = time.time()
        try:
            with open(pr, "w", encoding="utf-8") as h:
                ok, n = pruefe_datei(h, p, k, verbose)
                print("Gesamt: %d/%d" % (ok, n), file=h)
        except Exception as e:  # noqa: BLE001 - Datei unlesbar: diese Datei scheitert, die übrigen laufen weiter
            with open(pr, "a", encoding="utf-8") as h:
                print("Werkzeugfehler: %r" % (e,), file=h)
            print("Datei %s: FEHLER (%s)" % (p, ("%r" % (e,))[:300]), flush=True)
            eigen_ok = False
            continue
        print("Datei %s: %d/%d (%d s)" % (p, ok, n, int(round(time.time() - t0))), flush=True)
        eigen_ok = eigen_ok and ok == n and n > 0
        tot_ok += ok
        tot += n
    tot_ok += o_ok
    tot += o_n
    print("Gesamt: %d/%d" % (tot_ok, tot))
    return 0 if eigen_ok and (not ohne or (o_ok == o_n and o_n > 0)) else 1


if __name__ == "__main__":
    sys.exit(main())

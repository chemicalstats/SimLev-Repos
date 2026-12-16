#!/usr/bin/env python3
"""tests/werkzeuge/numerik/bindung.py – Kontrolle der Spalte exporte von register/numerik.tsv über die Bindungen.

    python3 tests/werkzeuge/numerik/bindung.py [--repo R] [--tsv DATEI] --kanten ORDNER

Regel: Jeder Export (R oder Python), der eine Bindung ruft, deren C/C++-Rumpf die Funktion einer Zeile erreicht, steht
in exporte dieser Zeile. Die Kontrolle prüft die abgelegte Tabelle und meldet Verstöße (Ende 1); sie verlangt nur, dass
diese Exporte enthalten sind (weitere Exporte in exporte sind kein Verstoß).

Quellen, unabhängig von den Kernkanten der Kernkarte:
  Kern      Aufrufe im C/C++-Code aus <ORDNER>/kanten_kern.tsv und Rümpfe aus <ORDNER>/einheiten.tsv (beide von
            tests/werkzeuge/ordnung/register.py erzeugen, clang-AST); Gerufener über qualifizierten Namen und Signatur
            aufgelöst wie in tests/werkzeuge/ordnung/karte_pruefen.py (ohne Deklaration über den Namen; bei mehreren
            Kandidaten dieselbe Datei zuerst). Erreicht = transitiv über diese Kanten; der Verteiler research_vec
            wird dabei nie betreten.
  Bindung   R: Rumpf der .Call-Routine (r/src, ohne Kopien des Kerns), Python: Rumpf der Funktion der Methodentabelle
            (python/src); Zuordnung Bindungsname -> C-Funktion aus der Kernkarte (r_rout, py_meth).
  research_vec  Operationen, die eine Sprachfunktion wörtlich nennt (wie die Kontrollregel research_vec in
            numerik.py): Einstieg sind die Funktionen, die der case-Abschnitt der Operation ruft (Kerntext,
            numerik.zweige), von dort transitiv wie oben (alle Arten). Mit wörtlicher Art an einem Art-Verteiler:
            Einstieg sind die Funktionen, die die Kernkarte für diese Art erreicht, von dort transitiv, ohne einen
            Art-Verteiler zu betreten (Aufrufe im Abschnitt der Art, die die Kernkarte nicht kennt, fehlen hier).
  Sprache   Exporte, ihre Aufrufe in der Sprachschicht, die gerufenen Bindungen und Operationen aus der Kernkarte
            (tests/werkzeuge/kernkarte/kernkarte.py).
Zeilenfunktion: Rümpfe in der Datei der Zeile, deren letzter Namensteil gleich der Spalte funktion ist (Methoden ohne
Klasse, gleichnamige zusammen); Zeilen research_vec#<op> zählen hier nicht. Nur Standardbibliothek.
"""
import argparse
import collections
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
VERTEILER = "research_vec"


def lese_tsv(p):
    with open(p, encoding="utf-8") as fh:
        t = fh.read().split("\n")
    k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def kurz(n):
    return re.split(r"::|\.", n)[-1]


def norm_sig(s):
    return " ".join(s.replace(" *", "*").replace("* ", "*").split())


def c_graph(ordner):
    """Rümpfe C/C++ und Kanten (Datei, Name) -> {(Datei, Name)} aus einheiten.tsv und kanten_kern.tsv."""
    E = [z for z in lese_tsv(os.path.join(ordner, "einheiten.tsv"))
         if z["art"] == "rumpf" and not z["datei"].endswith((".py", ".R", ".jl"))]
    nach_kurz, nach_voll = collections.defaultdict(list), collections.defaultdict(list)
    for z in E:
        nach_kurz[kurz(z["name"])].append(z)
        nach_voll[z["name"]].append(z)
    kanten = collections.defaultdict(set)
    for k in lese_tsv(os.path.join(ordner, "kanten_kern.tsv")):
        rn = k["ruft_name"]
        if rn.startswith("?"):
            kk = nach_kurz[kurz(rn[1:])]
            kand = [z for z in kk if norm_sig(z["signatur"]) == norm_sig(k["ruft_signatur"])] or kk
        else:
            voll = nach_voll.get(rn, [])
            kand = [z for z in voll if norm_sig(z["signatur"]) == norm_sig(k["ruft_signatur"])] or voll
        if len(kand) > 1:
            kand = [z for z in kand if z["datei"] == k["datei"]] or kand
        for z in kand:
            kanten[(k["datei"], k["name"])].add((z["datei"], z["name"]))
    return E, kanten


def kontrolle(K, rows, ordner, Z, op_art_node):
    """Liste der Verstöße (Text je Zeile) und Zählungen. Z: research_vec-Zweige {op: Funktionen des case-Abschnitts}
    (numerik.zweige); op_art_node: Knotenname research_vec#op/art der Kernkarte."""
    E, kanten = c_graph(ordner)
    memo = {}

    def erreicht(start):
        if start not in memo:
            seen, st = {start}, [start]
            while st:
                x = st.pop()
                for y in kanten.get(x, ()):
                    if y not in seen and kurz(y[1]) != VERTEILER:
                        seen.add(y)
                        st.append(y)
            memo[start] = seen
        return memo[start]
    # Bindungsname -> Rümpfe der C-Funktion in der Bindungsschicht der Sprache
    kern = {os.path.basename(z["datei"]) for z in E if z["datei"].startswith("core/")}
    schicht = {"R": lambda d: d.startswith("r/src/") and os.path.basename(d) not in kern,
               "Python": lambda d: d.startswith("python/src/") and not d.startswith("python/src/core/")}
    c_name = {"R": K.r_rout, "Python": K.py_meth}
    rumpf = collections.defaultdict(list)
    for z in E:
        rumpf[kurz(z["name"])].append((z["datei"], z["name"]))
    bindung = {}
    for L in ("R", "Python"):
        for b, cfn in c_name[L].items():
            bindung[(L, b)] = [u for u in rumpf.get(cfn, ()) if schicht[L](u[0])]
    # Zeilenfunktion -> Exporte, die eine Bindung rufen, die sie erreicht
    soll = collections.defaultdict(set)
    weg = collections.defaultdict(set)     # (Zeilenrumpf, Export) -> Bindungen (für die Meldung)
    for L in ("R", "Python"):
        G = K.G[L]
        for e in G.exports:
            bs = set()
            for key in G.export_keys.get(e, ()):
                for g in G.closure(key):
                    bs |= set(G.binds.get(g, ()))
            for b in sorted(bs):
                if kurz(b) == VERTEILER:
                    continue
                for u in bindung.get((L, b), ()):
                    for x in erreicht(u):
                        soll[x].add(e)
                        weg[(x, e)].add("%s:%s" % (L, b))
    nach_datei = collections.defaultdict(list)
    for z in E:
        nach_datei[(z["datei"], kurz(z["name"]))].append((z["datei"], z["name"]))
    # research_vec: Operationen, die eine Sprachfunktion wörtlich nennt (mit Art, wo wörtlich), wie die Kontrollregel
    # research_vec in numerik.py; Einstieg je Operation die Funktionen, die der case-Abschnitt ruft (Kerntext), bei einem
    # Art-Verteiler die Funktionen, die die Kernkarte für die Art erreicht; von dort transitiv über die C/C++-Kanten,
    # ohne Verteiler und Art-Verteiler zu betreten
    kern_k = K.kern
    art_verteiler = {v[1] for v in getattr(kern_k, "art_ops", {}).values()}
    sperre = {u for d, n in art_verteiler for u in nach_datei.get((d, kurz(n)), ())}
    ememo = {}

    def erreicht_art(start):
        """wie erreicht, zusätzlich ohne Art-Verteiler zu betreten (Einstieg mit wörtlicher Art)"""
        if start not in ememo:
            seen, st = {start}, [start]
            while st:
                x = st.pop()
                for y in kanten.get(x, ()):
                    if y not in seen and kurz(y[1]) != VERTEILER and y not in sperre:
                        seen.add(y)
                        st.append(y)
            ememo[start] = seen
        return ememo[start]

    def op_erreicht(op, art):
        """Rümpfe, die die Operation (mit Art) erreicht: wörtliche Art an einem Art-Verteiler -> Einstieg über die
        Kernkarte für diese Art, ohne Art-Verteiler; sonst die Funktionen des case-Abschnitts, alle Arten"""
        n = None
        if art is not None and op in getattr(kern_k, "art_ops", {}):
            n = op_art_node(kern_k.g.rv_key, op, art)
        out = set()
        if n is not None and n in kern_k.nodes:
            for d, nm in {x for x in kern_k.closure(n) if "#" not in x[1] and x not in art_verteiler}:
                for u in nach_datei.get((d, kurz(nm)), ()):
                    out |= erreicht_art(u)
        else:
            for d, nm in Z.get(op, ()):
                for u in nach_datei.get((d, kurz(nm)), ()):
                    out |= erreicht(u)
        return out
    for L in ("R", "Python"):
        G = K.G[L]
        for e in G.exports:
            paare = set()
            for key in G.export_keys.get(e, ()):
                for g in G.closure(key):
                    paare |= {(op, None) for op in G.ops.get(g, ())}
                    paare |= set(getattr(G, "opart", {}).get(g, ()))
                    if g == key:
                        paare |= {(op, None) for op in getattr(G, "ops_eigen", {}).get(g, ())}
            for op, art in sorted(paare, key=repr):
                for x in op_erreicht(op, art):
                    soll[x].add(e)
                    weg[(x, e)].add("%s:research_vec(%s%s)" % (L, op, "" if art is None else "/%s" % art))
    probleme, ohne_rumpf, geprueft = [], [], 0
    for r in rows:
        if r["funktion"].startswith(VERTEILER + "#"):
            continue
        us = nach_datei.get((r["datei"], r["funktion"]), [])
        if not us:
            ohne_rumpf.append(r["id"])
            continue
        geprueft += 1
        ist = {x for x in r["exporte"].split(",") if x}
        fehlt = set().union(*(soll.get(u, set()) for u in us)) - ist
        if fehlt:
            bel = sorted({b for u in us for e in fehlt for b in weg.get((u, e), ())})
            probleme.append("%s: exporte ohne %d Exporte, die eine Bindung von %s:%s rufen: %s (Bindungen: %s)"
                            % (r["id"], len(fehlt), r["datei"], r["funktion"], ",".join(sorted(fehlt)), ",".join(bel)))
    return probleme, {"geprueft": geprueft, "ohne_rumpf": ohne_rumpf, "bindungen": sum(1 for v in bindung.values() if v),
                      "bindungen_ohne_rumpf": sorted("%s:%s" % k for k, v in bindung.items() if not v)}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--repo", default=os.path.abspath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--tsv", default="")
    ap.add_argument("--kanten", required=True, help="Ordner mit einheiten.tsv und kanten_kern.tsv (register.py erzeugen)")
    a = ap.parse_args(argv)
    root = os.path.abspath(a.repo)
    sys.path.insert(0, HERE)
    import numerik as N
    rows = lese_tsv(a.tsv or os.path.join(root, "register", "numerik.tsv"))
    K = N.KK.Karte(root)
    probleme, z = kontrolle(K, rows, a.kanten, N.zweige(K), N.KK.op_art_node)
    for p in probleme:
        print(p)
    if z["ohne_rumpf"]:
        print("Zeilen ohne Rumpf in einheiten.tsv (nicht geprüft): " + ",".join(z["ohne_rumpf"]))
    if z["bindungen_ohne_rumpf"]:
        print("Bindungen ohne Rumpf in einheiten.tsv: " + ",".join(z["bindungen_ohne_rumpf"]))
    print("bindung: %d Zeilen geprüft, %d Bindungen mit Rumpf, %d Verstöße" % (z["geprueft"], z["bindungen"], len(probleme)))
    return 1 if probleme else 0


if __name__ == "__main__":
    sys.exit(main())

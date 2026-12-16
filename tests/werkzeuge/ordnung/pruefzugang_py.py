#!/usr/bin/env python3
"""Prüfzugang abtrennen (Schrittart pruefzugang), Python: die genannten Funktionen und Konstanten wandern aus ihren Modulen in
python/simlev/_pz_<ber>.py (Bereich der Einheit), in der Folge der Quellmodule und ihrer Zeilen; alle Verweise werden
nachgeführt. Mit --ablage statt dessen Auslagerung (Schrittart auslagern): entfernter Text mit Zeilenangaben nach <ordner>/<datei>.teile.

    pruefzugang_py.py --repo <repo> --register <ordner> --liste <tsv: datei, name> [--schritt <text>] [--ablage <ordner>]
                      [--probe]

Nur Einheiten auf Modulebene von python/simlev/*.py (keine Methoden, nicht python/simlev/_r/). Zu einer Einheit gehören
die Zeilen nach dem Ende der vorigen Anweisung auf Modulebene bis zu ihrem Ende (Kommentare, Dekoratoren, Leerzeilen);
Abbruch bei Code in diesem Vorlauf. Das neue Modul erhält einen Docstring, je genutztem Namen des Quellmoduls einen
Import (Importe des Quellmoduls werden für diesen Namen übernommen, eigene Namen über `from .<quelle> import`, Namen
anderer Prüfzugangsmodule über `from ._pz_<ber> import`), `__all__` mit allen eigenen Namen (Grundlage für `namensraum` in tests/lib) und
`quiet_fp(globals(), […])` mit den Namen, die das Quellmodul hüllte. Im Quellmodul entfallen die Namen aus
`__all__` und der quiet_fp-Liste sowie Importe, die danach im Modul und von außen ungenutzt sind. Abbruch, wenn ein
genutzter Name im Quellmodul per `global` neu gebunden wird oder ein Prüfzugangsmodul sich selbst im Kreis importierte.
Verweise in allen .py-Dateien und Textdateien (Fallcode der Generatoren, Werkzeuge, Doku) über huelle_zerlegen_py
(nachfuehren, text_nachfuehren). Bau-Tabelle core/dateien.tsv (rolle pruefzugang), register/fest.tsv,
register/umbenennung.tsv; danach core/sync.py --write. Nur Standardbibliothek.
"""
import argparse, ast, collections, importlib.util, os, re, subprocess, sys

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("hz", os.path.join(os.path.dirname(os.path.abspath(__file__)), "huelle_zerlegen_py.py"))
HZ = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(HZ)
fehler = HZ.fehler


def oben_knoten(tree):
    """Anweisungen auf Modulebene mit (anfang, ende, gebundene Namen)."""
    return [(HZ.anfang(n), n.end_lineno, n, HZ.ziel_namen(n) if not isinstance(n, (ast.Import, ast.ImportFrom)) else HZ.import_namen(n))
            for n in tree.body]


def namen_geladen(knoten):
    return {n.id for k in knoten for n in ast.walk(k) if isinstance(n, ast.Name)}


def import_text(n, name):
    """Import nur für `name` aus der Anweisung n (Modulebene, gleiches Paket)."""
    for a in n.names:
        if (a.asname or a.name).split(".")[0] != name: continue
        if isinstance(n, ast.Import): return "import %s%s" % (a.name, " as " + a.asname if a.asname else "")
        return "from %s%s import %s%s" % ("." * n.level, n.module or "", a.name, " as " + a.asname if a.asname else "")
    fehler("Import nicht gefunden:", name)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--register", required=True); ap.add_argument("--liste", required=True)
    ap.add_argument("--schritt", default=""); ap.add_argument("--ablage"); ap.add_argument("--probe", action="store_true")
    a = ap.parse_args(); r = a.repo
    _, L = HZ.lese_tsv(a.liste); _, E = HZ.lese_tsv(os.path.join(a.register, "einheiten.tsv"))
    ber = {(e["datei"], e["name"]): e["bereich"] for e in E}
    je = collections.defaultdict(list)
    for x in L:
        d, n = x["datei"], x["name"]
        if not re.match(r"python/simlev/[^/]+\.py$", d) or "." in n: fehler("nur Modulebene in python/simlev/*.py:", d, n)
        if (d, n) not in ber: fehler("nicht im Register:", d, n)
        je[d].append(n)
    ziel_von = {}                                       # (quelle, name) -> pz-Datei
    for d, ns in je.items():
        for n in ns: ziel_von[(d, n)] = "python/simlev/_pz_%s.py" % ber[(d, n)].lower()
    pz_name = collections.defaultdict(dict)              # pz-Datei -> name -> quelle
    for (d, n), p in ziel_von.items():
        if n in pz_name[p]: fehler("Name doppelt in", p, n)
        pz_name[p][n] = d
    inhalt = {}; teile = collections.defaultdict(list); importe = collections.defaultdict(list)
    alle_pz = collections.defaultdict(list); quiet_pz = collections.defaultdict(list); quiet_imp = {}; ablage = {}
    for d in sorted(je):
        src = open(os.path.join(r, d), encoding="utf-8").read(); z = src.split("\n"); tree = ast.parse(src)
        ok = oben_knoten(tree)
        gebunden = {}                                   # name -> knoten
        for a0, e0, n, ns in ok:
            for x in ns: gebunden.setdefault(x, n)
        globale = {g for n in ast.walk(tree) if isinstance(n, ast.Global) for g in n.names}
        mod = HZ.modname(d)
        alle_d = next((n for _, _, n, ns in ok if ns == ["__all__"]), None)
        alle_liste = [e.value for e in alle_d.value.elts] if alle_d is not None else []
        quiet = [n for _, _, n, _ in ok if HZ.ist_quiet(n)]
        quiet_liste = HZ.quiet_liste(quiet[0].value, alle_liste) if quiet else []
        weg = set(); prev = 0
        idx = {id(n): i for i, (_, _, n, _) in enumerate(ok)}
        for i, (a0, e0, n, ns) in enumerate(ok):
            treffer = [x for x in ns if x in je[d]]
            if not treffer: prev = e0; continue
            if len(ns) != 1 or not isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Assign, ast.AnnAssign)):
                fehler("Anweisung bindet mehr als die Einheit oder ist keine Funktion/Konstante:", d, a0, ns)
            x = ns[0]
            for k in range(prev + 1, a0):
                t = z[k - 1].strip()
                if t and not t.startswith("#"): fehler("Code im Vorlauf von", x, "in", d, k)
            p = ziel_von[(d, x)]
            seg = z[prev:e0]
            teile[p].append((d, prev + 1, e0, seg)); weg |= set(range(prev + 1, e0 + 1))
            if x in alle_liste: alle_pz[p].append(x)
            if x in quiet_liste: quiet_pz[p].append(x)
            for y in sorted(namen_geladen([n]) - {x}):
                if y not in gebunden: continue
                if y in globale: fehler("genutzter Name wird per global neu gebunden:", d, y)
                if y in je[d] and ziel_von[(d, y)] == p: continue
                if y in je[d]: importe[p].append("from .%s import %s" % (HZ.modname(ziel_von[(d, y)]), y)); continue
                g = gebunden[y]
                if isinstance(g, (ast.Import, ast.ImportFrom)): importe[p].append(import_text(g, y))
                else: importe[p].append("from .%s import %s" % (mod, y))
            prev = e0
        if quiet: quiet_imp[d] = import_text(gebunden["quiet_fp"], "quiet_fp") if isinstance(gebunden.get("quiet_fp"), (ast.Import, ast.ImportFrom)) else "from .%s import quiet_fp" % mod
        rest = [l for i, l in enumerate(z, 1) if i not in weg]
        neu = "\n".join(rest)
        # __all__ und quiet_fp-Liste im Quellmodul
        bewegt = set(je[d])
        def ohne(text, knoten_finder):
            t2 = ast.parse(text); zz = text.split("\n")
            for n in t2.body:
                k = knoten_finder(n)
                if k is None: continue
                leer = []
                for el in sorted([e for e in k.elts if isinstance(e, ast.Constant) and e.value in bewegt], key=lambda e: (e.lineno, e.col_offset), reverse=True):
                    zl = zz[el.lineno - 1]; s0 = HZ.b2c(zl, el.col_offset); s1 = HZ.b2c(zl, el.end_col_offset)
                    nach = zl[s1:]; m = re.match(r"\s*,\s?", nach)
                    if m: zz[el.lineno - 1] = zl[:s0] + nach[m.end():]
                    else:
                        vor = zl[:s0]; m2 = re.search(r",\s*$", vor)
                        zz[el.lineno - 1] = (vor[:m2.start()] if m2 else vor) + nach
                    if not zz[el.lineno - 1].strip(): leer.append(el.lineno - 1)
                for i in sorted(set(leer), reverse=True): del zz[i]
                return "\n".join(zz)
            return text
        neu = ohne(neu, lambda n: n.value if isinstance(n, ast.Assign) and HZ.ziel_namen(n) == ["__all__"] and isinstance(n.value, (ast.List, ast.Tuple)) else None)
        def qliste(n):
            if not HZ.ist_quiet(n): return None
            e = n.value.args[1]
            while isinstance(e, ast.BinOp) and isinstance(e.op, ast.Add) and not isinstance(e.right, (ast.List, ast.Tuple)): e = e.left
            if isinstance(e, ast.BinOp): e = e.right                # list(__all__) + [...]: die Liste rechts
            return e if isinstance(e, (ast.List, ast.Tuple)) else None
        neu = ohne(neu, qliste)
        neu = re.sub(r"\n{4,}", "\n\n\n", neu)
        # nun ungenutzte Importe im Quellmodul entfernen
        t3 = ast.parse(neu); zz = neu.split("\n")
        genutzt = namen_geladen([n for n in t3.body if not isinstance(n, (ast.Import, ast.ImportFrom))])
        strings = {e.value for n in ast.walk(t3) if isinstance(n, ast.Constant) and isinstance(n.value, str) for e in [n]}
        extern = set()
        for f in subprocess.run(["git", "-C", r, "ls-files"], capture_output=True, text=True).stdout.split():
            if f == d or HZ.TEXT_AUS.search(f): continue
            try: t = open(os.path.join(r, f), encoding="utf-8").read()
            except Exception: continue
            if mod in t: extern |= set(re.findall(r"\w+", t))
        loeschen = []
        for n in t3.body:
            if not isinstance(n, (ast.Import, ast.ImportFrom)): continue
            namen = HZ.import_namen(n)
            unnoetig = [x for x in namen if x not in genutzt and x not in strings and x not in extern and x in namen_geladen([k for (_, _, k, ns) in ok if set(ns) & bewegt])]
            if not unnoetig: continue
            bleiben = [al for al in n.names if (al.asname or al.name).split(".")[0] not in unnoetig]
            if not bleiben: neu_t = []
            elif isinstance(n, ast.Import): neu_t = ["import " + ", ".join(al.name + (" as " + al.asname if al.asname else "") for al in bleiben)]
            else: neu_t = HZ.from_zeilen("." * n.level, n.module or "", [al.name + (" as " + al.asname if al.asname else "") for al in bleiben])
            ein = re.match(r"\s*", zz[n.lineno - 1]).group(0)
            loeschen.append((n.lineno, n.end_lineno, [ein + t for t in neu_t]))
        for a0, e0, t in sorted(loeschen, reverse=True): zz[a0 - 1:e0] = t
        inhalt[d] = "\n".join(zz)
        print("%s: %d Einheiten, %d Importe entfernt" % (d, len(je[d]), len(loeschen)))
    # neue Module
    for p in sorted(teile):
        b = HZ.modname(p)[len("_pz_"):].upper()
        quellen = []
        for (d, _, _, _) in teile[p]:
            if d not in quellen: quellen.append(d)
        if a.ablage:
            for d in quellen:
                q = os.path.join(a.ablage, d + ".teile"); os.makedirs(os.path.dirname(q), exist_ok=True)
                with open(q, "a", encoding="utf-8") as fh:
                    for (dd, v, e, seg) in teile[p]:
                        if dd == d: fh.write("## %s Zeilen %d-%d (Stand vor dem Schritt)\n%s\n\n" % (d, v, e, "\n".join(seg)))
            continue
        imp = []
        for t in importe[p]:
            if t not in imp and not re.match(r"from \.%s import " % re.escape(HZ.modname(p)), t): imp.append(t)
        if quiet_pz[p]:
            qi = quiet_imp[next(d for d in quellen if d in quiet_imp)]
            if qi not in imp: imp.append(qi)
        fremd = sorted([t for t in imp if not t.startswith("from .")]); eigen = sorted([t for t in imp if t.startswith("from .")])
        kopf = ['"""Prüfzugang %s: Funktionen, die nur die Tests rufen (aus %s)."""' % (b, ", ".join(HZ.modname(d) for d in quellen)), ""]
        kopf += fremd + ([""] if fremd and eigen else []) + eigen
        eigene = [x for (d, v, e, seg) in teile[p] for x in pz_name[p] if pz_name[p][x] == d and any(re.match(r"(def |async def )?%s\b" % re.escape(x), l) for l in seg)]
        eigene = list(dict.fromkeys(eigene))
        kopf += [""] + HZ.umbrechen("__all__ = [", ['"%s"' % x for x in eigene], "]")   # eigene Namen (namensraum der Tests)
        koerper = []
        for i, (d, v, e, seg) in enumerate(teile[p]):
            s = list(seg)
            while s and not s[0].strip(): s.pop(0)
            koerper += ["", ""] + s
        text = kopf + koerper
        if quiet_pz[p]: text += ["", ""] + HZ.umbrechen("quiet_fp(globals(), [", ['"%s"' % x for x in quiet_pz[p]], "])")
        while text and not text[-1].strip(): text.pop()
        inhalt[p] = "\n".join(text) + "\n"
        # Kreisimporte zwischen Prüfzugangsmodulen
        for t in imp:
            m = re.match(r"from \.(_pz_\w+) import", t)
            if m and any(re.match(r"from \.%s import" % HZ.modname(p), u) for u in importe.get("python/simlev/%s.py" % m.group(1), [])):
                fehler("Kreisimport", p, m.group(1))
    if a.probe:
        for p, t in sorted(inhalt.items()): print(p, t.count("\n"), "Zeilen")
        return
    if not a.ablage:
        melde = []
        alle = subprocess.run(["git", "-C", r, "ls-files"], capture_output=True, text=True, check=True).stdout.split("\n")
        alle = sorted(set(x for x in alle if x) | set(inhalt))
        for d in sorted(je):
            print("  Verweise", d, flush=True)
            mod = HZ.modname(d)
            nv = lambda x, d=d, mod=mod: ("simlev." + HZ.modname(ziel_von[(d, x)])) if (d, x) in ziel_von else "simlev." + mod
            HZ.NAME_VON.clear(); HZ.BLOSS_ERLAUBT = "simlev." + mod
            HZ.nachfuehren(r, "simlev." + mod, nv, None, melde, inhalt, ["simlev." + mod] + sorted({"simlev." + HZ.modname(ziel_von[(d, x)]) for x in je[d]}))
            ta = ["simlev." + mod] + sorted({"simlev." + HZ.modname(ziel_von[(d, x)]) for x in je[d] if x in alle_pz[ziel_von[(d, x)]]})
            for f in alle:
                if HZ.TEXT_AUS.search(f) or f == d: continue
                if f in inhalt: src = inhalt[f]
                else:
                    try: src = open(os.path.join(r, f), encoding="utf-8").read()
                    except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError): continue
                if mod not in src: continue
                if all(nv(w) == "simlev." + mod for w in set(re.findall(r"[A-Za-z_]\w*", src))): continue
                neu = HZ.text_nachfuehren(f, src, "simlev." + mod, nv, None, ta, melde, nur_strings=f.endswith(".py"), haupt="simlev." + mod)
                if neu != src: inhalt[f] = neu
        for f, t in sorted(inhalt.items()):             # Paketmodule dürfen das Prüfzugangsmodul nicht importieren (Durchreichen)
            if t and re.match(r"python/simlev/(?!_pz_)\w+\.py$", f) and re.search(r"from \._pz_\w+ import", t):
                melde.append(f + ": importiert ein Prüfzugangsmodul (Durchreichen eines verschobenen Namens; von Hand lösen)")
        for x in melde: print("  MELDUNG", x)
        # namensraum('<mod>', …) im Fallcode: das Prüfzugangsmodul hinter jedes Ursprungsmodul, dessen verschobene Namen die
        # Datei nennt (gleiche Objekte, also ohne Namenskonflikt)
        pz_von = collections.defaultdict(set)
        for (d, x), p in ziel_von.items(): pz_von[HZ.modname(d)].add((x, HZ.modname(p)))
        for f in alle:
            if HZ.TEXT_AUS.search(f): continue
            if f in inhalt: src = inhalt[f]
            else:
                try: src = open(os.path.join(r, f), encoding="utf-8").read()
                except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError): continue
            if "namensraum(" not in src: continue
            woerter = set(re.findall(r"[A-Za-z_]\w*", src))
            def ns_neu(m):
                q = m.group(0); namen = re.findall(r"(['\"])(\w+)\1", q)
                da = {n for _, n in namen}
                for qu, n in namen:
                    zu = sorted({pm for x, pm in pz_von.get(n, ()) if x in woerter} - da)
                    if zu:
                        q = q.replace(qu + n + qu, qu + n + qu + "".join(", " + qu + z + qu for z in zu), 1); da |= set(zu)
                return q
            neu = re.sub(r"namensraum\((?:\s*['\"]\w+['\"]\s*,?)+\)", ns_neu, src)
            if neu != src: inhalt[f] = neu
        for p in teile:                                 # Selbstbezug im Prüfzugangsmodul (Attribut des eigenen Moduls) auflösen
            m_ = HZ.modname(p); t = inhalt[p]
            t = re.sub(r"(?<![\w.])%s\.(\w+)" % re.escape(m_), r"\1", t)
            zz = []
            for l in t.split("\n"):
                mm = re.match(r"(\s*from \. import )(.*)$", l)
                if mm and re.search(r"\b%s\b" % re.escape(m_), mm.group(2)):
                    rest_ = [x for x in re.split(r",\s*", mm.group(2)) if x.split(" as ")[0].strip() != m_]
                    if not rest_: continue
                    l = mm.group(1) + ", ".join(rest_)
                zz.append(l)
            inhalt[p] = "\n".join(zz)
    for k, v in inhalt.items():
        open(os.path.join(r, k), "w", encoding="utf-8").write(v)
    subprocess.run(["git", "-C", r, "add", *inhalt.keys()], check=True)
    if not a.ablage:
        tp = os.path.join(r, "core", "dateien.tsv"); kt, T = HZ.lese_tsv(tp)
        for p in sorted(teile):
            if any(t["datei"] == p for t in T): fehler("schon in der Bau-Tabelle:", p)
            T.append({"datei": p, "bereich": HZ.modname(p)[len("_pz_"):].upper(), "schicht": "H", "bauart": "huelle", "rolle": "pruefzugang"})
        T.sort(key=lambda t: t["datei"]); HZ.schreibe_tsv(tp, kt, T)
    fp = os.path.join(r, "register", "fest.tsv")
    kf, F = HZ.lese_tsv(fp)
    if a.ablage: F = [f for f in F if (f["datei"], f["name"]) not in ziel_von]
    else:
        for f in F:
            if (f["datei"], f["name"]) in ziel_von: f["datei"] = ziel_von[(f["datei"], f["name"])]
    F.sort(key=lambda f: tuple(f[x] for x in kf)); HZ.schreibe_tsv(fp, kf, F)
    if not a.ablage:
        up = os.path.join(r, "register", "umbenennung.tsv"); ku, R = HZ.lese_tsv(up)
        for p in sorted(teile):
            for d in sorted({t[0] for t in teile[p]}): R.append({"alt": d, "neu": p, "schritt": a.schritt})
        HZ.schreibe_tsv(up, ku, R)
    subprocess.run([sys.executable, "-I", "-B", os.path.join(r, "core", "sync.py"), "--write"], cwd=r, check=True, stdout=subprocess.DEVNULL)
    print(len(inhalt), "Dateien geschrieben")


if __name__ == "__main__":
    main()

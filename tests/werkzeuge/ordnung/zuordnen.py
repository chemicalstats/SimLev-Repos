#!/usr/bin/env python3
"""Zuordnung der Einheiten zu Bereichen nach Rangfolge der Belege (N Nutzer, A Natur, B Bereichslauf, C Rufer, D Karte,
E keiner) und den Regeln für Exporte, Hüllenhilfen, Bindungen, Konstanten und Dateireste.

    zuordnen.py --register <ordner> --bereichslauf <ordner> [--karte <funktionen_bereiche.tsv>]

Eingaben im Registerordner: einheiten.tsv (register.py), kanten.tsv (karte_pruefen.py), natur.tsv (art datei|funktion|name,
muster, bereich, grund; name = qualifizierter Name), exporte.tsv (name, bereich, ...), nutzer.tsv (optional: art, muster, bereich, entscheidung).
Bereichslauf: je Bereich ein Unterordner mit funktionen.tsv (laufzaehler.py auswerten über die Zähler nur reiner Fälle).
Schreibt die Spalten bereich, rang, beleg und bedarf_1 (erster Durchgang KON, IDX, IND, SIM, AUS und alles von dort Gerufene)
in einheiten.tsv (andere Handspalten bleiben) und ueberstimmt.tsv
(Laufbeleg B, der einem höheren Rang widerspricht). Ergebnis „offen“ mit Grund in beleg; kein Auffangbereich.
"""
import argparse, collections, fnmatch, os, re, sys

sys.dont_write_bytecode = True
GRUND = ["IHO", "GKX", "GEL", "GPA", "GNU", "GFE", "GSP", "GLA", "GOP", "GKA", "GRE", "GZU", "GFM", "GMO", "GRX"]
STUFE = {**{b: 0 for b in GRUND}, "IHO": -1, "GKX": -1, "GMO": 0.5, "GRX": 0.5, "KON": 1, "IDX": 1, "IND": 1, "SIM": 2, "AUS": 3}
INFRA = {"IPR", "IAU", "ILS", "IGE", "IBA", "IRN", "PRN"}
VERTEILER = {"simlev::research_vec"}
JLX = {}



def jl_exportmodule(repo):
    """Julia: Exportname -> Modul aus julia/src/exports.jl (Tabelle _MODULE_EXPORTS und `const f = M.f`)."""
    p = os.path.join(repo, "julia", "src", "exports.jl")
    if not os.path.exists(p): return {}
    s = open(p, encoding="utf-8").read(); m = {}
    for mod, namen in re.findall(r"\(:(\w+),\s*\(([^()]*)\)\)", s):
        for f in re.findall(r":(\w+)", namen): m[f] = mod
    for f, mod in re.findall(r"^\s*const\s+(\w+)\s*=\s*(\w+)\.\1\s*$", s, re.M): m[f] = mod
    return m

def lese(p):
    if not os.path.exists(p): return []
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def kurz(n, datei=""): return n if datei.endswith(".R") else re.split(r"::|\.", n)[-1]


def export_bereich(z, exporte):
    """Bereich einer Hüllen-Einheit, die ein Export ist: R voller Name; Julia Modul.Name; Python Modulfunktion oder
    Methode einer exportierten Klasse."""
    if z["schicht"] not in ("H", "B") or z["datei"].startswith(("core/", "r/src/", "python/src/")): return None
    n, d = z["name"], z["datei"]
    if d.endswith(".R"): return exporte.get(n)
    teile = n.split(".")
    if d.endswith(".jl"):
        if len(teile) > 2: return None
        if teile[-1] in JLX and (len(teile) == 1 or teile[0] != JLX[teile[-1]]): return None   # nur die exportierte Methode
        return exporte.get(teile[-1])
    if len(teile) == 1: return exporte.get(n)
    return exporte.get(teile[0]) if len(teile) == 2 else None


def stufe(b): return STUFE.get(b, 4 if b not in INFRA else 5)


FOLGE = ["IHO", "GKX", "GEL", "GPA", "GNU", "GFE", "GSP", "GLA", "GOP", "GKA", "GRE", "GZU", "GFM", "IPR", "IAU", "ILS",
         "KON", "IDX", "IND", "SIM", "AUS", "GMO", "GRX", "IRN", "BOO", "ABH", "REG", "POR", "TAK", "ENT", "PLA", "SZE",
         "UEB", "STU", "WRA", "DSH", "IGE", "IBA", "PRN"]
ANWENDUNG = {"STU", "WRA", "DSH"}
ERZEUGT_KERN = {"core/slc_constants.h", "core/indicator_ids.h"}   # erzeugte Kerndateien: offene Einheiten zur Mehrheit der Datei


STUFE_ALLE = set(FOLGE)


def folge_nr(b): return FOLGE.index(b) if b in FOLGE else len(FOLGE)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--register", required=True); ap.add_argument("--bereichslauf", required=True); ap.add_argument("--karte")
    a = ap.parse_args(); R = a.register
    E = lese(os.path.join(R, "einheiten.tsv")); kopf = open(os.path.join(R, "einheiten.tsv"), encoding="utf-8").readline().rstrip("\n").split("\t")
    global JLX; JLX = jl_exportmodule(os.path.dirname(os.path.abspath(R)))
    natur = lese(os.path.join(R, "natur.tsv")); nutzer = lese(os.path.join(R, "nutzer.tsv"))
    exporte = {z["name"]: z["bereich"] for z in lese(os.path.join(R, "exporte.tsv"))}
    key = lambda z: (z["datei"], z["name"], z["signatur"], z["nr"])   # Überladungen getrennt
    repo = os.path.dirname(os.path.abspath(R)); texte = {}
    def text(d):
        if d not in texte: texte[d] = open(os.path.join(repo, d), encoding="utf-8", errors="replace").read().split("\n")
        return texte[d]
    rumpf = [z for z in E if z["art"] == "rumpf"]
    by_key = {key(z): z for z in rumpf}
    nach_dn = collections.defaultdict(list)
    for z in rumpf: nach_dn[(z["datei"], z["name"])].append(key(z))
    # Unterverteiler: Rümpfe mit „const int art = (int) par[0]“ und „switch (art)“ (wie research_vec)
    verteiler = set(VERTEILER)
    for z in rumpf:
        if z["datei"].startswith("core/"):
            tx = "\n".join(open(os.path.join(os.path.dirname(os.path.abspath(R)), z["datei"]), encoding="utf-8", errors="replace").read().split("\n")[int(z["anfang"]) - 1:int(z["ende"])])
            if re.search(r"const\s+int\s+art\s*=\s*\(int\)\s*par\[0\]", tx) and re.search(r"switch\s*\(\s*art\s*\)", tx): verteiler.add(z["name"])

    KONFLIKT = {"bereich": "", "grund": "Natur-Konflikt", "entscheidung": ""}
    def regel(tab, z):
        # Vorrang nach Spezifität: name vor funktion vor datei; verschiedene Bereiche auf derselben Stufe = Konflikt
        treffer = {"name": [], "funktion": [], "datei": []}
        for r in tab:
            if r["art"] == "datei" and fnmatch.fnmatch(z["datei"], r["muster"]): treffer["datei"].append(r)
            if r["art"] == "funktion" and fnmatch.fnmatch(z["datei"], r.get("datei_muster") or "*") and re.search(r["muster"], kurz(z["name"], z["datei"])): treffer["funktion"].append(r)
            if r["art"] == "name" and fnmatch.fnmatch(z["datei"], r.get("datei_muster") or "*") and re.search(r["muster"], z["name"]): treffer["name"].append(r)
        genau = [r for r in treffer["datei"] if not re.search(r"[*?\[]", r["muster"])]
        if genau: treffer["datei"] = genau
        for s in ("name", "funktion", "datei"):
            if treffer[s]:
                return treffer[s][0] if len({r["bereich"] for r in treffer[s]}) == 1 else KONFLIKT
        m = re.match(r"^core/sl[ck]_([a-z]{3})_", z["datei"])   # Kerndatei nach dem Zerlegeschritt: Bereich im Namen
        if m and m.group(1).upper() in STUFE_ALLE and m.group(1).upper() not in INFRA and tab is natur:
            return {"bereich": m.group(1).upper(), "grund": "Name nach Bereich (Zerlegeschritt)"}
        m = re.match(r"^(?:r/src/b_|python/src/_ext_|core/cabi_|core/ablage_)([a-z]{3})\.(?:cpp|h)$", z["datei"]) or \
            re.match(r"^julia/src/b_([a-z]{3})\.jl$", z["datei"])                                              # Bindung, Ablage
        if m and m.group(1).upper() in STUFE_ALLE and tab is natur:
            return {"bereich": m.group(1).upper(), "grund": "Name nach Bereich (Bindung bzw. Ablage je Bereich)"}
        return None
    # Bereichslauf: Einheit -> Bereiche, deren reine Fälle sie ausführen (Kern und Bindung)
    lauf = collections.defaultdict(set)
    je = collections.defaultdict(list)
    for z in rumpf: je[z["datei"]].append(z)
    for b in sorted(os.listdir(a.bereichslauf)):
        p = os.path.join(a.bereichslauf, b, "funktionen.tsv")
        if not os.path.exists(p): continue
        for f in lese(p):
            if max(int(f["R"]), int(f["Python"]), int(f["Julia"])) <= 0: continue
            s = int(f["anfang"])
            for z in je.get(f["datei"], []):
                if int(z["anfang"]) <= s <= int(z["ende"]): lauf[key(z)].add(b)
    karte = {}
    if a.karte:
        for z in lese(a.karte):
            karte[(z.get("datei", ""), z.get("funktion", z.get("name", "")))] = z.get("bereich", "")
    # Julia: register_print!/register_summary!/register_plot!("K", …) – genannte Funktionen derselben Datei sind Methoden art.K
    jl_methode = {}
    jl_namen = collections.defaultdict(set)
    for z in rumpf:
        if z["datei"].endswith(".jl"): jl_namen[z["datei"]].add(z["name"])
    for d in sorted(jl_namen):
        for zl in text(d):
            m = re.match(r"\s*(?:\w+\.)?register_(print|summary|plot)!\(\s*\"(\w+)\"\s*,(.*)\)\s*(?:#.*)?$", zl)
            if not m: continue
            art, kl, rest = m.groups(); wo = f"{art}.{kl}"
            b = exporte.get(wo) or exporte.get(kl) or ""
            for nm in re.findall(r"[A-Za-z_][A-Za-z0-9_!]*", re.sub(r'"[^"]*"', "", rest)):
                for voll in jl_namen[d]:
                    if voll.split(".")[-1] == nm and nm not in ("print", "_plot_method"):
                        alt = jl_methode.get((d, voll))
                        jl_methode[(d, voll)] = (b if not alt or alt[0] == b else "", wo if not alt else alt[1] + "," + wo)
    # Python: Cls.plot = _plot_method(f, "Cls") / Cls.print = f auf Modulebene
    py_namen = collections.defaultdict(set)
    for z in rumpf:
        if z["datei"].endswith(".py"): py_namen[z["datei"]].add(z["name"])
    for d in sorted(py_namen):
        for zl in text(d):
            m = re.match(r"(\w+)\.(plot|print|summary|format|__str__|__repr__)\s*=\s*(.*)$", zl)
            if not m: continue
            kl, art, rest = m.groups(); art = {"__str__": "print", "__repr__": "print"}.get(art, art); wo = f"{art}.{kl}"
            b = exporte.get(wo) or exporte.get(kl) or ""
            for nm in re.findall(r"[A-Za-z_]\w*", re.sub(r'"[^"]*"', "", rest)):
                if nm in py_namen[d] and nm != "_plot_method" and (d, nm) not in jl_methode: jl_methode[(d, nm)] = (b, wo)
    # Namensschema art_K (print_SimLevFrontier …) in Python und Julia: Methode art.K
    for z in rumpf:
        if z["schicht"] != "H" or not z["datei"].endswith((".py", ".jl")): continue
        m = re.match(r"(print|plot|summary|format)_(SimLev\w+)$", z["name"].split(".")[-1])
        if m and (z["datei"], z["name"]) not in jl_methode:
            wo = f"{m.group(1)}.{m.group(2)}"; b = exporte.get(wo) or exporte.get(m.group(2)) or ""
            if b: jl_methode[(z["datei"], z["name"])] = (b, wo)
    # R-Nachbau-Ordner (julia/src/r/, python/simlev/_r/): das Ordnermuster gilt nicht, wenn eine andere Sprache dieselbe Funktion
    # außerhalb ihres R-Nachbau-Ordners führt; dann entscheiden Rufer und Gegenstücke (Entscheidung des Nutzers)
    sprache_von = lambda d: {".py": "py", ".jl": "jl", ".R": "R"}.get(os.path.splitext(d)[1])
    def kurzname(z):
        n = z["name"] if z["datei"].endswith(".R") else z["name"].split(".")[-1]
        return "_" + n[1:] if z["datei"].endswith(".R") and n.startswith(".") else n
    im_r = lambda d: d.startswith(("julia/src/r/", "python/simlev/_r/"))
    ort = collections.defaultdict(lambda: collections.defaultdict(lambda: {"in": [], "aus": []}))
    for z in rumpf:
        if z["schicht"] != "H" or not sprache_von(z["datei"]) or "Base." in z["name"] or (z["datei"].endswith(".py") and "." in z["name"]): continue
        ort[kurzname(z)][sprache_von(z["datei"])]["in" if im_r(z["datei"]) else "aus"].append(key(z))
    ordner_aus = {}; r_gruppen = []
    for n in sorted(ort):
        v = ort[n]
        for s in sorted(v):
            if not v[s]["in"] or v[s]["aus"]: continue
            gg = [k for s2 in sorted(v) if s2 != s and v[s2]["aus"] and not v[s2]["in"] for k in v[s2]["aus"]]
            if gg:
                for k in v[s]["in"]: ordner_aus[k] = True
                r_gruppen.append(sorted(v[s]["in"]) + sorted(gg))
    erg = {}; ueber = []
    for z in rumpf:
        k = key(z); r = regel(nutzer, z)
        if r: erg[k] = (r["bereich"], "N", f"Entscheidung {r['entscheidung']}"); continue
        if z["name"] in verteiler:
            erg[k] = ("", "V", "Verteiler: wird in Marken-Funktionen aufgelöst, Bereich je Zweig"); continue
        if z["schicht"] == "K":   # Zweig des Verteilers, der nur an einen Unterverteiler weiterreicht
            tx = "\n".join(text(z["datei"])[int(z["anfang"]) - 1:int(z["ende"])])
            m = re.fullmatch(r"[^{]*\{\s*return\s+(\w+)\s*\([^;]*\);\s*\}\s*", tx, re.S)
            if m and any(v.split("::")[-1] == m.group(1) for v in verteiler):
                erg[k] = ("", "V", "Weiterleiter des Verteilers an " + m.group(1)); continue
        b = export_bereich(z, exporte)
        if b:
            erg[k] = (b, "N", "Exporttabelle (Vorschlag, Abnahme durch den Nutzer)"); continue
        if (z["datei"], z["name"]) in jl_methode:              # Julia: Methode print/summary/plot einer Klasse (Gegenstück R print.K)
            b, wo = jl_methode[(z["datei"], z["name"])]
            if b: erg[k] = (b, "C", "Methode " + wo); continue
        r = regel(natur, z)
        if r and r is not KONFLIKT and k in ordner_aus and r["art"] == "datei" and re.search(r"[*?\[]", r["muster"]): r = None
        if r is KONFLIKT:
            erg[k] = ("", "E", "offen: Natur-Konflikt"); continue
        if r:
            erg[k] = (r["bereich"], "A", "Natur: " + r["grund"])
            if lauf.get(k) and len(lauf[k]) == 1 and r["bereich"] not in lauf[k]:
                ueber.append((z["datei"], z["name"], "A " + r["bereich"], "B " + ",".join(sorted(lauf[k]))))
            continue
        if z["schicht"] == "K" and len(lauf.get(k, ())) == 1:
            erg[k] = (next(iter(lauf[k])), "B", "Bereichslauf Python (reine Fälle)"); continue
        if z["schicht"] == "K" and len(lauf.get(k, ())) > 1:
            m = min(stufe(x) for x in lauf[k]); innen = [x for x in lauf[k] if stufe(x) == m]
            if len(innen) == 1:
                erg[k] = (innen[0], "B", "Bereichslauf Python, Stufenwahl aus " + ",".join(sorted(lauf[k]))); continue
    # Kanten: nur eindeutig aufgelöste (kandidaten = 1) sind Belege
    rufer = collections.defaultdict(set); ziel = collections.defaultdict(set); ziel_kern = collections.defaultdict(set)
    for kz in lese(os.path.join(R, "kanten.tsv")):
        vs, ns = nach_dn.get((kz["von_datei"], kz["von_name"]), []), nach_dn.get((kz["nach_datei"], kz["nach_name"]), [])
        if re.match(r"julia/src/precompile\w*\.jl$", kz["von_datei"]): continue   # Präkompilierung ist kein fachlicher Rufer
        julia = kz["von_datei"].endswith(".jl") and kz["nach_datei"].endswith(".jl")
        if (len(vs) != 1 or len(ns) != 1) and not (julia and vs and ns): continue   # C++/Python-Überladungen ohne Signatur: kein Beleg
        for v in vs:                                    # Julia: Methoden einer generischen Funktion bilden eine Menge
            for n in ns:
                if v != n and kz["von_name"] not in verteiler:
                    if kz["art"] in ("c", "call", "ext", "ccall"): ziel_kern[v].add(n)
                    if kz["kandidaten"] != "1": continue
                    rufer[n].add(v); ziel[v].add(n)
    # Überladungen: C-Kanten mit Signatur aus kanten_kern.tsv (clang) auf die genaue Einheit auflösen (ohne Signatur kein Beleg)
    ns = lambda s: " ".join(s.replace(" *", "*").replace("* ", "*").split())
    nach_sig = collections.defaultdict(list)
    for z in rumpf:
        if not z["datei"].endswith((".py", ".R", ".jl")): nach_sig[(z["name"], ns(z["signatur"]))].append(key(z))
    nach_name = collections.defaultdict(list)
    for z in rumpf: nach_name[z["name"]].append(z)
    for kz in lese(os.path.join(R, "kanten_kern.tsv")):
        vs = [x for x in nach_dn.get((kz["datei"], kz["name"]), []) if ns(by_key[x]["signatur"]) == ns(kz["signatur"])]
        n_alle = nach_name.get(kz["ruft_name"], [])
        if len(vs) != 1 or len({(x["datei"], x["name"]) for x in n_alle}) != 1: continue
        if len(nach_dn[(vs[0][0], vs[0][1])]) == 1 and len(n_alle) == 1: continue      # ohne Überladung schon über kanten.tsv
        nz = nach_sig.get((kz["ruft_name"], ns(kz["ruft_signatur"])), [])
        if len(nz) != 1 or nz[0] == vs[0] or kz["name"] in verteiler: continue
        rufer[nz[0]].add(vs[0]); ziel[vs[0]].add(nz[0]); ziel_kern[vs[0]].add(nz[0])
    # Rang B gegen bereits feste Kernrufer (N, A, B): Ruferbereich außerhalb der Laufmenge -> offen
    for z in rumpf:
        k = key(z)
        if k not in erg or erg[k][1] != "B" or z["schicht"] != "K": continue
        m = {erg[v][0] for v in rufer[k] if by_key[v]["schicht"] == "K" and v in erg and erg[v][1] in "NAB" and erg[v][0]} - set(GRUND)
        if m - lauf[k]:
            erg[k] = ("", "E", f"offen: Rufer {','.join(sorted(m))} gegen Lauf {','.join(sorted(lauf[k]))}")
    # Sondermitglieder (Zuweisung, Konstruktor, Destruktor) erben den Bereich ihrer Struktur
    def sonder(z):
        """Strukturname, wenn z ein Sondermitglied ist (auch implizite Mitglieder anonymer typedef-Strukturen), sonst None."""
        n = z["name"]; teile = n.split("::")
        if len(teile) >= 2 and (teile[-1].startswith("operator=") or teile[-1] == teile[-2] or teile[-1] == "~" + teile[-2]):
            return "::".join(teile[:-1])
        if z["datei"].startswith("core/") and z["anfang"] == z["ende"]:
            tx = text(z["datei"]); i = int(z["anfang"]) - 1
            if re.match(r"\s*typedef\s+struct\b", tx[i]):
                tiefe = 0; rest = ""
                for zl in tx[i:i + 400]:                    # bis zur schließenden Klammer der Struktur: } T;
                    for j, ch in enumerate(zl):
                        if ch == "{": tiefe += 1
                        elif ch == "}":
                            tiefe -= 1
                            if tiefe == 0: rest = zl[j:]; break
                    if rest: break
                m = re.match(r"\}\s*(\w+)\s*;", rest)
                if m and teile[-1] in ("operator=", m.group(1), "~" + m.group(1)): return m.group(1)
        return None
    # Mengen erreichender Bereiche: Rufer mit Bereich geben ihn weiter, Rufer ohne Bereich ihre Menge
    S = collections.defaultdict(set)
    def berechne_S():                                  # jedes Mal neu, damit spätere Zuweisungen alte Mengen ersetzen
        S.clear()
        for _ in range(200):
            neu = 0
            for z in rumpf:
                k = key(z)
                if k in erg and erg[k][0] and not erg[k][2].startswith("Gegenstücke"): continue
                m = set()
                for v in rufer[k]:
                    m |= {erg[v][0]} if v in erg and erg[v][0] else S[v]
                if m - S[k]: S[k] |= m; neu += 1
            if not neu: break
    berechne_S()
    def aus_menge(z, m, grund):
        if len(m) == 1: return (next(iter(m)), "C", grund + ": " + next(iter(m)))
        if m and z["schicht"] == "K":
            lo = min(stufe(x) for x in m); innen = [x for x in m if stufe(x) == lo]
            if len(innen) == 1: return (innen[0], "C", grund + ": " + ",".join(sorted(m)) + ", Stufenwahl")
        return None
    # Gegenstücke derselben Rechnung haben in allen Sprachen denselben Bereich (Grundsatz): Gruppe = gleicher Name
    # (R ".f" = Python/Julia "_f") und gleiche Modulwurzel (r/R/x.R, python/simlev/[_]x.py, julia/src/x.jl); Bereich aus den erreichenden Bereichen
    # über die Vereinigung der erreichenden Bereiche; feste Zuordnungen (N, A, B, V, Aufrufhülle, Methode) bleiben und zählen mit
    nicht_gg = {(r["datei"], r["name"]) for r in lese(os.path.join(R, "gegenstuecke_nicht.tsv"))}
    GG = []                                            # Gruppen der Gegenstücke (für die Regel nach Rufern der Hüllen)
    def gegenstuecke():
        def ohne_ber(w):                               # seit den Bündeln <ber>_<teil>: Wurzel ohne Bereich (Gegenstücke
            m = re.match(r"([a-z]{3})_(.+)$", w)       # liegen nicht immer im selben Bereich)
            return m.group(2) if m and m.group(1).upper() in STUFE_ALLE else w
        def wurzel(d):
            if d.startswith("r/R/") and d.endswith(".R"): return ohne_ber(d[4:-2])
            if re.match(r"python/simlev/_(?:[a-z]{3}_)?lib(_\w+)?\.py$", d): return "s" + ohne_ber(os.path.basename(d)[1:-3])   # _kon_lib_models.py ~ gmo_slib_models.jl
            if d.startswith("python/simlev/") and d.endswith(".py") and d.count("/") == 2: return ohne_ber(os.path.basename(d)[:-3].lstrip("_"))
            if d.startswith("julia/src/") and d.endswith(".jl") and d.count("/") == 2: return ohne_ber(os.path.basename(d)[:-3])
            return None
        gruppen = collections.defaultdict(list)
        for z in rumpf:
            if not wurzel(z["datei"]) or (z["datei"], z["name"]) in nicht_gg: continue
            if not (z["schicht"] == "H" or (z["schicht"] == "B" and re.match(r"julia/src/(?:[a-z]{3}_)?slib\w*\.jl$", z["datei"]))): continue
            if z["datei"].endswith(".py") and "." in z["name"]: continue        # Python-Methoden: Gegenstück nur über die Klasse
            n = z["name"] if z["datei"].endswith(".R") else z["name"].split(".")[-1]
            if z["datei"].endswith(".R") and n.startswith("."): n = "_" + n[1:]
            gruppen[(wurzel(z["datei"]), n)].append(key(z))
        beweglich = lambda k: k not in erg or erg[k][1] == "E" or (erg[k][1] == "C" and erg[k][2].startswith(("Rufer", "Gegenstücke")))
        GG.clear()
        for g in sorted(gruppen) + [("r", i) for i in range(len(r_gruppen))]:
            ks = gruppen[g] if g[0] != "r" else r_gruppen[g[1]]
            if len({k[0] for k in ks}) >= 2: GG.append(list(ks))
            if len({k[0] for k in ks}) < 2 or not any(beweglich(k) for k in ks): continue
            U = set()
            for k in ks: U |= {erg[k][0]} if k in erg and erg[k][0] and not erg[k][2].startswith("Gegenstücke") else (S[k] - {"IHO", "GKX"})
            if len(U) == 1:
                b = next(iter(U))
                for k in ks:
                    if beweglich(k) and (k not in erg or erg[k][0] != b): erg[k] = (b, "C", "Gegenstücke: " + b)
            elif len(U) > 1:
                for k in ks:
                    if beweglich(k) and k in erg and erg[k][0]: erg[k] = ("", "E", "offen: Gegenstücke " + ",".join(sorted(U)))
    for runde in range(5):
        for k in [k for k in erg if erg[k][2] == "Aufrufhülle"]:     # Aufrufhülle zurücknehmen, sobald ein Ziel Verteiler ist
            if any(n in erg and erg[n][1] == "V" for n in ziel[k] | ziel_kern[k]): del erg[k]
        berechne_S()
        # Kern: Menge der Rufer
        for z in rumpf:
            k = key(z)
            if k in erg or z["schicht"] != "K": continue
            st = sonder(z)
            if st:
                bs = {erg[key(w)][0] for w in rumpf if w["datei"] == z["datei"] and w["name"].startswith(st + "::")
                      and key(w) in erg and erg[key(w)][0] and not sonder(w)}
                if not bs:   # Struktur ohne eigene Methoden: Bereich der Definition (Datei bzw. Nutzer in der Datei)
                    alle = {erg[key(w)][0] for w in rumpf if w["datei"] == z["datei"] and key(w) in erg and erg[key(w)][0]}
                    if len(alle) == 1: bs = alle
                    else:
                        sn = st.split("::")[-1]
                        bs = {erg[key(w)][0] for w in rumpf if w["datei"] == z["datei"] and key(w) in erg and erg[key(w)][0]
                              and re.search(r"\b" + re.escape(sn) + r"\b", "\n".join(text(w["datei"])[int(w["anfang"]) - 1:int(w["ende"])]))}
                        if len(bs) > 1:
                            lo = min(stufe(x) for x in bs); innen = [x for x in bs if stufe(x) == lo]; bs = set(innen) if len(innen) == 1 else set()
                if len(bs) == 1: erg[k] = (next(iter(bs)), "C", "Sondermitglied der Struktur"); continue
            m = S[k] - {"IHO", "GKX"}                     # Wirtsrahmen und Kontext sind keine fachlichen Rufer
            if lauf.get(k):                                # Rufer und Lauf zusammen; Widerspruch -> offen
                fremd = {x for x in m if x not in lauf[k] and x not in GRUND}
                if fremd:
                    if runde == 4: erg[k] = ("", "E", f"offen: Rufer {','.join(sorted(m))} gegen Lauf {','.join(sorted(lauf[k]))}")
                    continue
                m = m | lauf[k]
            r = aus_menge(z, m, "Rufer und Lauf" if lauf.get(k) else "Rufer")
            if r: erg[k] = r
        # Bindungen: Bereich der gerufenen fachlichen Kernfunktion vor dem Lauf
        for z in rumpf:
            k = key(z)
            if z["schicht"] != "B" or (k in erg and erg[k][1] in "NA"): continue
            kn = [n for n in ziel_kern[k] | ziel[k] if by_key[n]["schicht"] == "K"]
            kz = {erg[n][0] for n in kn if n in erg and erg[n][0]}
            fach = kz - {"IHO", "GKX"}; ueber_b = not fach
            if not fach:                                   # gerufene Bindungen mit Bereich (Hilfsrümpfe, Julia ccall -> C-ABI; transitiv über die Runden)
                fach = {erg[n][0] for n in ziel[k] | ziel_kern[k] if by_key[n]["schicht"] == "B" and n in erg and erg[n][0]} - {"IHO", "GKX"}
            vziele = [n for n in ziel_kern[k] | ziel[k] if n[1] in verteiler or (n in erg and erg[n][1] == "V")]
            if vziele and not (kz - {"IHO", "GKX"}) and all(n[1] in verteiler or (n in erg and (erg[n][1] == "V" or erg[n][0] in ("IHO", "GKX")))
                                                          for n in kn + [n for n in ziel[k] if by_key[n]["schicht"] == "B"]):
                erg[k] = ("", "V", "Verteilerbindung: ruft nur den Verteiler " + vziele[0][1]); continue
            unbekannt = sorted(n for n in kn if n not in erg or not erg[n][0] or n[1] in verteiler)
            if unbekannt:
                if runde == 4 and k not in erg: erg[k] = ("", "E", "offen: Bindung mit Kernziel ohne Bereich " + unbekannt[0][1])
                continue
            if len(fach) == 1: b = next(iter(fach)); g = "gerufene Bindung" if ueber_b else "gerufene Kernfunktion"
            elif not fach and len(kz) == 1: b = next(iter(kz)); g = "nur Wirtsrahmen gerufen"
            else: b = None
            if b:
                if len(lauf.get(k, ())) == 1 and b not in lauf[k] and k not in erg:
                    ueber.append((z["datei"], z["name"], "Bindung " + b, "B " + ",".join(sorted(lauf[k]))))
                erg[k] = (b, "C", g)
            elif k not in erg and len(lauf.get(k, ())) == 1 and not fach:
                erg[k] = (next(iter(lauf[k])), "B", "Bereichslauf Python (reine Fälle), kein Kernziel")
            elif runde >= 3 and k not in erg and not fach and len(lauf.get(k, ())) != 1 and len(S[k] - {"IHO", "GKX"}) == 1:   # Hilfsrumpf ohne Kernziel: Rufer (erst nach festen Bindungen; Lauf mehrerer Bereiche entscheidet nicht)
                erg[k] = (next(iter(S[k] - {"IHO", "GKX"})), "C", "Rufer: " + next(iter(S[k] - {"IHO", "GKX"})))
        # Hüllen: reine Aufrufhülle einer Bindung oder Kernfunktion, sonst Menge der Rufer
        for z in rumpf:
            k = key(z)
            if k in erg or z["schicht"] != "H": continue
            zs = {n for n in ziel[k] | ziel_kern[k] if by_key[n]["schicht"] in ("B", "K")
                  or (n in erg and erg[n][2] == "Aufrufhülle")}   # reine Aufrufhüllen zählen wie Bindungen (Sprachen mit Zwischenschicht)
            zv = [n for n in ziel[k] | ziel_kern[k] if n in erg and erg[n][1] == "V"]
            if zv:
                rest = [n for n in zs if n not in zv and not (n in erg and erg[n][0] in ("IHO", "GKX"))]
                hz = [n for n in ziel[k] if by_key[n]["schicht"] == "H" and n not in zv and not (n in erg and erg[n][0] in set(GRUND) | INFRA)]
                tx = "\n".join(text(z["datei"])[int(z["anfang"]) - 1:int(z["ende"])])
                kn_ = {re.split(r"::|\.", n[1])[-1] if not n[0].endswith(".R") else n[1] for n in zv} | {"research_vec"}
                literal = any(re.search(r"(?<!\w)" + re.escape(x) + r"\s*\(\s*\(?\s*(?:int\s*\(|Int\(|as\.integer\()?\s*\d", tx) for x in kn_) \
                          or bool(re.search(r"(?:research_vec|rvec|rv)\s*\(\s*\d|C_research_vec\s*,\s*\d", tx))   # feste Auswahl (op als Zahl)
                if not rest and not hz and not literal:      # reiner Weiterleiter: Auswahl (op/art) kommt vom Aufrufer
                    erg[k] = ("", "V", "Verteilerhülle: reicht die Auswahl an den Verteiler weiter"); continue
                zs = set()                                     # Verteiler unter den Zielen: keine Aufrufhülle, die Rufer entscheiden
            if zs and all(n in erg and erg[n][0] for n in zs):   # Aufrufhülle: alle Ziele mit Bereich, genau ein Fachbereich
                bs = ({erg[n][0] for n in zs} | {erg[n][0] for n in ziel[k] if by_key[n]["schicht"] == "H" and n in erg and erg[n][1] == "N"}) \
                     - set(GRUND) - INFRA                         # genau ein Fachbereich, Grundlagen und Infrastruktur zählen nicht
                if len(bs) == 1: erg[k] = (next(iter(bs)), "C", "Aufrufhülle"); continue
            r = aus_menge(z, S[k], "Rufer")
            if r: erg[k] = r
        berechne_S(); gegenstuecke()
    for z in rumpf:   # Endstand: Rufer-Belege gegen die Bereiche der Rufer prüfen
        k = key(z)
        if k in erg and erg[k][1] == "C" and erg[k][2].startswith("Rufer") and z["schicht"] == "H":
            m = set()
            for v in rufer[k]: m |= {erg[v][0]} if v in erg and erg[v][0] else S[v]
            if len(m) > 1: del erg[k]; S[k] = m
    berechne_S()                                       # Belege „offen: Rufer M“ aus dem Endstand
    for z in rumpf:
        k = key(z)
        if k not in erg:
            h = karte.get(k[:2], "")
            erg[k] = ("", "E", "offen: " + (f"Karte {h}; " if h else "") + (f"Lauf {','.join(sorted(lauf[k]))}; " if lauf.get(k) else "")
                      + f"Rufer {','.join(sorted(S[k])) or '-'}")
    gegenstuecke()
    # Regel nach Rufern für offene Kern-Rümpfe: der Bereich mit den meisten rufenden Einheiten; bei Gleichstand die innere
    # Stufe (Folge FOLGE; Studien, Wrapper, Dashboard außen), bei Fachbereichen gleicher Stufe GNU; ohne rufende Einheit
    # der häufigste Bereich der Datei, in Dateien ohne Bereich die Bereiche, die sie erreichen.
    # Zweige des Verteilers (rv_op_*): Hüllen- und Bindungsstellen, die ihre Nummer nennen, zählen als Rufer.
    def waehle(c):
        best = max(c.values()); kand = [b for b in c if c[b] == best]
        if len(kand) == 1: return kand[0]
        st = lambda b: stufe(b) + (0.5 if b in ANWENDUNG else 0)   # Studien, Wrapper, Dashboard rufen die übrigen Bereiche
        m = min(st(b) for b in kand); innen = sorted((b for b in kand if st(b) == m), key=folge_nr)
        if len(innen) == 1: return innen[0]
        return "GNU" if all(b not in GRUND and b not in INFRA for b in innen) else innen[0]
    datei_mehr = collections.defaultdict(collections.Counter)
    for z in rumpf:
        if erg[key(z)][0]: datei_mehr[z["datei"]][erg[key(z)][0]] += 1
    nummern = {}
    for z in rumpf:
        if z["schicht"] == "K" and re.fullmatch(r"rv_op_\d+", kurz(z["name"])):
            vor = text(z["datei"])[int(z["anfang"]) - 2] if int(z["anfang"]) > 1 else ""
            m = re.match(r"// research_vec op ([\d, ]+)", vor)
            if m: nummern[key(z)] = {int(x) for x in m.group(1).replace(" ", "").split(",") if x}
    stellen = collections.defaultdict(collections.Counter)   # Nummer -> Bereiche der Hüllen und Bindungen, die sie nennen
    if nummern:
        rx = re.compile(r"(?<![A-Za-z0-9])(?:_?research_vec|_rv|rvec)\s*\(\s*(\d+)|C_research_vec\s*,\s*(\d+)")
        for z in rumpf:
            b = erg[key(z)][0]
            if z["schicht"] == "K" or not b: continue
            for m in rx.finditer("\n".join(text(z["datei"])[int(z["anfang"]) - 1:int(z["ende"])])):
                stellen[int(m.group(1) or m.group(2))][b] += 1
    for z in rumpf:
        k = key(z)
        if z["schicht"] != "K" or erg[k][1] != "E": continue
        c = collections.Counter(erg[v][0] for v in rufer[k] if v in erg and erg[v][0])
        for n in nummern.get(k, ()): c.update(stellen.get(n, {}))
        if c:
            b = waehle(c); erg[k] = (b, "R", "Regel nach Rufern: " + ", ".join(f"{x} {c[x]}" for x in sorted(c, key=folge_nr)))
        elif datei_mehr[z["datei"]]:
            b = waehle(datei_mehr[z["datei"]]); erg[k] = (b, "R", "Regel nach Rufern: ohne Rufer, häufigster Bereich der Datei")
        elif S.get(k):
            c = collections.Counter({x: 1 for x in S[k]})
            b = waehle(c); erg[k] = (b, "R", "Regel nach Rufern: Datei ohne Bereich, erreicht aus " + ",".join(sorted(S[k], key=folge_nr)))
    # Regel nach Rufern für offene Hüllen-Rümpfe (Zerlegung der Hüllendateien): wie im Kern der Bereich mit den meisten
    # rufenden Einheiten (Kanten mit Bereich, auch Bezugskanten), bei Gleichstand die innere Stufe; Gegenstücke einer Gruppe
    # zählen gemeinsam und erhalten einen Bereich. In Runden, damit neu zugeordnete Rufer weitergeben; danach ohne rufende
    # Einheit der häufigste Bereich der Datei, in Dateien ohne Bereich die Bereiche, die sie erreichen.
    gruppe_von = {}
    for g in GG:
        for k in g: gruppe_von[k] = g
    offen_h = [key(z) for z in rumpf if z["schicht"] == "H" and erg[key(z)][1] == "E"]
    for _ in range(50):
        neu = 0
        for k in offen_h:
            if erg[k][1] != "E": continue
            g = [x for x in gruppe_von.get(k, [k]) if x in erg and (erg[x][1] == "E" or x == k)]
            fest = {erg[x][0] for x in gruppe_von.get(k, []) if x in erg and erg[x][0] and erg[x][1] != "E"}
            if len(fest) == 1:                         # Gegenstücke mit festem Bereich: denselben (Grundsatz)
                b = next(iter(fest))
                for x in g: erg[x] = (b, "R", "Regel nach Rufern: Gegenstück " + b); neu += 1
                continue
            c = collections.Counter(erg[v][0] for x in g for v in rufer[x] if v in erg and erg[v][0] and erg[v][1] != "E")
            if not c: continue
            b = waehle(c); grund = "Regel nach Rufern: " + ", ".join(f"{x} {c[x]}" for x in sorted(c, key=folge_nr))
            for x in g: erg[x] = (b, "R", grund + (" (Gegenstücke gemeinsam)" if len(g) > 1 else "")); neu += 1
        if not neu: break
    datei_mehr_h = collections.defaultdict(collections.Counter)
    for z in rumpf:
        if z["schicht"] == "H" and erg[key(z)][0]: datei_mehr_h[z["datei"]][erg[key(z)][0]] += 1
    for k in offen_h:
        if erg[k][1] != "E": continue
        g = [x for x in gruppe_von.get(k, [k]) if x in erg and (erg[x][1] == "E" or x == k)]
        c = collections.Counter()
        for x in g: c.update(datei_mehr_h[x[0]])
        if c:
            b = waehle(c)
            for x in g: erg[x] = (b, "R", "Regel nach Rufern: ohne rufende Einheit, häufigster Bereich der Datei" + (" (Gegenstücke gemeinsam)" if len(g) > 1 else ""))
        elif S.get(k):
            b = waehle(collections.Counter({x: 1 for x in S[k]}))
            erg[k] = (b, "R", "Regel nach Rufern: Datei ohne Bereich, erreicht aus " + ",".join(sorted(S[k], key=folge_nr)))
    # Festgehaltene Zuordnungen (register/fest.tsv): Hüllen-Einheiten, deren Bereich ein Umbau nicht ändern darf (Stand
    # vor dem Zerlegen ihrer Dateien; die Regel nach Rufern und die Dateiregeln hängen vom Dateischnitt ab). Rümpfe hier,
    # Konstanten nach ihrer Regel unten; Pfade führt der Zerlegeschritt nach.
    fest = {}
    fp = os.path.join(R, "fest.tsv")
    if os.path.exists(fp):
        for f in lese(fp): fest[(f["datei"], f["name"], f["signatur"], f["nr"], f["art"])] = (f["bereich"], f["rang"], f["beleg"])
    for z in rumpf:
        f = fest.get((z["datei"], z["name"], z["signatur"], z["nr"], "rumpf"))
        if f: erg[key(z)] = f
    # Konstanten und Dateireste erben den Bereich der Datei
    datei_b = collections.defaultdict(set)
    for z in rumpf:
        b = erg[key(z)][0]
        if b: datei_b[z["datei"]].add(b)
    sprache = lambda d: {".py": "py", ".R": "r", ".jl": "jl"}.get(os.path.splitext(d)[1], "c")
    nutzer_von = collections.defaultdict(set)      # (sprache, bezeichner) -> Bereiche der Rümpfe, die ihn nennen
    for z in rumpf:
        b = erg[key(z)][0]
        if not b: continue
        tok = r"[A-Za-z_.][A-Za-z0-9_.]*" if z["datei"].endswith(".R") else r"[A-Za-z_][A-Za-z0-9_]*"   # R: Namen mit Punkt (.IND_SPEC)
        for w in set(re.findall(tok, "\n".join(text(z["datei"])[int(z["anfang"]) - 1:int(z["ende"])]))):
            nutzer_von[(sprache(z["datei"]), w)].add(b)
    for z in E:
        if z["art"] == "rumpf": continue
        kk = (z["datei"], z["name"] + "#" + z["nr"])
        bs = datei_b.get(z["datei"], set())
        r = regel(natur, z) if z["art"] == "konstante" or (z["art"] == "dateirest" and not bs) else None   # Dateirest einer Datei ohne Bereich: Natur der Datei
        if r: erg[kk] = (r["bereich"], "A", "Natur: " + r["grund"]); continue
        if len(bs) == 1: erg[kk] = (next(iter(bs)), "C", "Datei"); continue
        if z["art"] == "konstante":
            nb = nutzer_von.get((sprache(z["datei"]), kurz(z["name"].lstrip("#"), z["datei"]) if not z["datei"].endswith(".R") else z["name"]), set())
            if len(nb) == 1: erg[kk] = (next(iter(nb)), "C", "Nutzer der Konstante"); continue
            if nb:
                m = min(stufe(x) for x in nb); innen = [x for x in nb if stufe(x) == m]
                if len(innen) == 1: erg[kk] = (innen[0], "C", "Nutzer der Konstante, Stufenwahl aus " + ",".join(sorted(nb))); continue
            if (z["schicht"] == "K" and z["datei"] not in ERZEUGT_KERN and (nb or datei_mehr[z["datei"]])) or \
               (z["schicht"] == "H" and (nb or datei_mehr_h[z["datei"]])):
                c = collections.Counter({x: 1 for x in nb}) if nb else (datei_mehr[z["datei"]] if z["schicht"] == "K" else datei_mehr_h[z["datei"]])
                b = waehle(c); erg[kk] = (b, "R", "Regel nach Rufern: Konstante, " + (("Nutzer " + ",".join(sorted(nb))) if nb else "häufigster Bereich der Datei")); continue
            erg[kk] = ("", "E", "offen: Konstante, Nutzer " + (",".join(sorted(nb)) or "keine mit Bereich"))
        else:
            erg[kk] = ("", "Z", "zerlegen: Datei gemischt " + ",".join(sorted(bs)))
    for z in E:
        if z["art"] == "konstante":
            f = fest.get((z["datei"], z["name"], z["signatur"], z["nr"], "konstante"))
            if f: erg[(z["datei"], z["name"] + "#" + z["nr"])] = f
    # erzeugte Kerndateien werden nicht zerlegt: offene Einheiten zum häufigsten Bereich der Datei
    for d in sorted(ERZEUGT_KERN):
        c = collections.Counter(erg[k][0] for k in erg if k[0] == d and erg[k][0])
        for z in E:
            kk = key(z) if z["art"] == "rumpf" else (z["datei"], z["name"] + "#" + z["nr"])
            if z["datei"] == d and c and erg[kk][1] == "E":
                erg[kk] = (waehle(c), "R", "Regel nach Rufern: erzeugte Datei, häufigster Bereich der Datei")
    # Bedarf des ersten Durchgangs: Einheiten der Bereiche KON, IDX, IND, SIM, AUS und alles, was sie rufen
    erster = {"KON", "IDX", "IND", "SIM", "AUS"}
    bedarf = {key(z) for z in rumpf if erg[key(z)][0] in erster}; stapel = list(bedarf)
    while stapel:
        v = stapel.pop()
        for n in ziel_kern[v]:   # nur Kern- und Bindungskanten (Namenskanten der Hüllen sind zu grob)
            if n not in bedarf: bedarf.add(n); stapel.append(n)
    bed_dateien = {k[0] for k in bedarf}
    with open(os.path.join(R, "einheiten.tsv"), "w", encoding="utf-8") as fh:
        fh.write("\t".join(kopf) + "\n")
        for z in E:
            k = key(z) if z["art"] == "rumpf" else (z["datei"], z["name"] + "#" + z["nr"])
            z["bereich"], z["rang"], z["beleg"] = erg[k]
            z["bedarf_1"] = "1" if ((z["art"] == "rumpf" and key(z) in bedarf) or (z["art"] != "rumpf" and z["datei"] in bed_dateien
                                     and z["bereich"] in erster | set(GRUND))) else ""
            fh.write("\t".join(z.get(c, "") for c in kopf) + "\n")
    with open(os.path.join(R, "ueberstimmt.tsv"), "w", encoding="utf-8") as fh:
        fh.write("datei\tname\tgilt\tlaufbeleg\n")
        for u in ueber: fh.write("\t".join(u) + "\n")
    c = collections.Counter((z["schicht"], z["rang"]) for z in E)
    print(", ".join(f"{s}/{r} {n}" for (s, r), n in sorted(c.items())))
    print("überstimmt:", len(ueber))
    # Gegenprobe zwischen den Sprachen: gleichnamige Hüllenrümpfe (R ".f" = Python/Julia "_f") mit verschiedenem Bereich
    gg = collections.defaultdict(lambda: collections.defaultdict(set))
    for z in rumpf:
        if z["schicht"] != "H": continue
        d = z["datei"]; sp = {".py": "Python", ".R": "R", ".jl": "Julia"}.get(os.path.splitext(d)[1])
        if not sp: continue
        n = z["name"] if sp == "R" else z["name"].split(".")[-1]
        if sp == "R" and n.startswith("."): n = "_" + n[1:]
        gg[n][sp].add(erg[key(z)][0] or "offen")
    with open(os.path.join(R, "gegenstuecke.tsv"), "w", encoding="utf-8") as fh:
        fh.write("name\tR\tPython\tJulia\n"); nab = 0
        for n in sorted(gg):
            v = gg[n]
            if len(v) > 1 and len({frozenset(s) for s in v.values()}) > 1:
                nab += 1; fh.write("\t".join([n] + [",".join(sorted(v.get(s, ()))) for s in ("R", "Python", "Julia")]) + "\n")
    print("Gegenstücke mit verschiedenem Bereich:", nab, "von", sum(1 for v in gg.values() if len(v) > 1))
    return 0


if __name__ == "__main__":
    sys.exit(main())

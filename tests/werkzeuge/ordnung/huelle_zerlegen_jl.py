#!/usr/bin/env python3
"""Zerlegt Julia-Hüllendateien nach Bereich oder benennt sie um (Schrittarten huelle_zerlegen und ladefolge); Modulnamen bleiben.

    huelle_zerlegen_jl.py --repo <repo> --register <ordner> --plan <plan.tsv> --datei julia/src/<alt>.jl [...]
                          [--schritt <text>] [--probe]

Plan: TSV alt, bereich, neu, einheiten, rahmen (je Bereich der neue Pfad; „ja“ in rahmen: die Datei öffnet ein Modul und
bleibt als Modulrahmen). Teile: oberste Einträge der Datei (bei einer Moduldatei im module-Block) mit den vorangehenden
Kommentar- und Leerzeilen und freien Zeichenketten in den Teil ihres Bereichs (Einheiten nach register/einheiten.tsv;
Typen nach den Einträgen, die sie nennen; übrige Anweisungen nach den Namen der Datei, die sie nennen, sonst Hauptteil);
der Kopfkommentar der Datei in jedem Teil. Moduldatei mit mehreren Teilen: der Rahmen behält Kopf (module, using,
import, export) und Ende und bindet die Teile ein; eingebundene Dateien des Moduls vor den Teilen, wenn sie vor der
ersten Einheit standen, sonst danach. Datei ohne Modul: die Einbindestelle bindet die Teile ein. Reihenfolge der Teile:
was ein Teil beim Laden braucht (Typen in Signaturen und Feldern, rechte Seiten von const, Makros, Anweisungen), steht
in einem früheren Teil; sonst die bisherige Reihenfolge. Nachgeführt: include-Zeilen, Bau-Tabelle, register/fest.tsv,
register/umbenennung.tsv. Julia (Parser) aus SIMLEV_JULIA (sonst julia), unter der Sperre
SIMLEV_JULIA_SPERRE, wenn gesetzt. Nur Standardbibliothek.
"""
import argparse, collections, os, re, subprocess, sys

sys.dont_write_bytecode = True
HIER = os.path.dirname(os.path.abspath(__file__))
JULIA = os.environ.get("SIMLEV_JULIA", "julia")
SPERRE_JL = ["flock", os.environ["SIMLEV_JULIA_SPERRE"]] if os.environ.get("SIMLEV_JULIA_SPERRE") else []   # Julia-Sperre (wahlweise)
KOPF_ARTEN = ("using", "import", "export", "public")
# Namen, die eine eingebundene Datei ohne festen Pfad bindet (deps/deps.jl aus Pkg.build: const LIBSLC)
INCLUDE_DEFINIERT = {"include(_DEPS)": ["LIBSLC"]}


def fehler(*t): sys.exit("Abbruch: " + " ".join(str(x) for x in t))


def lese_tsv(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return k, [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def schreibe_tsv(p, k, zeilen):
    with open(p, "w", encoding="utf-8") as fh:
        fh.write("\t".join(k) + "\n")
        for z in zeilen: fh.write("\t".join(z.get(x, "") for x in k) + "\n")


def eintraege(repo, dateien, parser):
    """{datei: (modul oder None, [eintrag])} über den Julia-Parser."""
    r = subprocess.run([*SPERRE_JL, JULIA, "--startup-file=no", parser,
                        *[os.path.join(repo, d) for d in dateien]], capture_output=True, text=True,
                       env=dict(os.environ, LC_ALL="C.UTF-8", JULIA_PKG_OFFLINE="true"))
    if r.returncode: fehler("Julia-Parser:", r.stderr[-800:])
    out, cur = {}, None
    for z in r.stdout.split("\n"):
        f = z.split("\t")
        if f[0] == "DATEI":
            cur = os.path.relpath(f[1], repo); out[cur] = [None, []]
        elif f[0] == "MODUL":
            if out[cur][0] is None: out[cur][0] = dict(name=f[1], a=int(f[2]), e=int(f[3]), ra=int(f[4]), re=int(f[5]))
        elif f[0] == "EINTRAG":
            sp = lambda s: [x for x in s.split(",") if x]
            out[cur][1].append(dict(art=f[1], a=int(f[2]), e=int(f[3]), defin=sp(f[4]), lade=sp(f[5]), alle=sp(f[6])))
    return out


def gegenstueck_bereich(repo, name):
    """Bereich der gleichnamigen Python-Klasse (Datei _<ber>_*.py), sonst None."""
    d = os.path.join(repo, "python", "simlev")
    for f in sorted(os.listdir(d)):
        m = re.fullmatch(r"_([a-z]{3})_\w+\.py", f)
        if m and re.search(r"^class " + re.escape(name) + r"\b", open(os.path.join(d, f), encoding="utf-8").read(), re.M):
            return m.group(1).upper()
    return None


def zerlege(repo, E, d, ziel, info, rahmen):
    z = open(os.path.join(repo, d), encoding="utf-8").read().split("\n")
    if z and z[-1] == "": z = z[:-1]
    modul, items = info
    # Einheiten: Zeilen → Bereich
    U = [x for x in E if x["datei"] == d and x["art"] in ("rumpf", "konstante")]
    for it in items:
        bs = {x["bereich"] for x in U if it["a"] <= int(x["anfang"]) <= it["e"] and x["bereich"]}
        if len(bs) > 1: fehler(d, "Eintrag", it["a"], "mit Einheiten mehrerer Bereiche", bs)
        it["ber"] = bs.pop() if bs else None
        it["einheit"] = any(it["a"] <= int(x["anfang"]) <= it["e"] for x in U)
    for it in items:
        t = " ".join(l.strip() for l in z[it["a"] - 1:it["e"]])
        for k_, v_ in INCLUDE_DEFINIERT.items():
            if t.startswith(k_): it["defin"] = it["defin"] + v_
    # freie Zeichenketten gehören zum folgenden Eintrag
    for i, it in enumerate(items):
        if it["art"] == "string" and i + 1 < len(items): it["haengt"] = True
    definiert = {n: it for it in items for n in it["defin"]}
    zaehl = collections.Counter(it["ber"] for it in items if it["ber"])
    folge = []
    for it in items:
        if it["ber"] and it["ber"] not in folge: folge.append(it["ber"])
    if not folge: fehler(d, "ohne Einheit mit Bereich")
    haupt = max(folge, key=lambda b: (zaehl[b], -folge.index(b)))
    # Typen und übrige Anweisungen: nach den Einträgen mit Bereich, die sie nennen bzw. die sie nennen
    for it in items:
        if it["ber"] or it.get("haengt") or it["art"] in KOPF_ARTEN or it["art"] == "include": continue
        if it["art"] in ("struct", "abstract"):
            nm = set(it["defin"]); cnt = collections.Counter(x["ber"] for x in items if x["ber"] and nm & set(x["alle"]) and x is not it)
            if not cnt: it["ber"] = haupt; it["notiz"] = "ohne Nutzer → Hauptteil"; continue
            top = cnt.most_common(); beste = [x for x, c in top if c == top[0][1]]
            if len(beste) > 1:                         # Gleichstand: Bereich des Gegenstücks in Python, sonst erster Nutzer
                gg = gegenstueck_bereich(repo, sorted(nm)[0])
                if gg in beste: it["ber"] = gg; it["notiz"] = f"Typ {sorted(nm)}: Nutzer {dict(cnt)}, Gleichstand → Python-Gegenstück {gg}"; continue
                erst = next(x["ber"] for x in items if x["ber"] in beste and nm & set(x["alle"]) and x is not it)
                it["ber"] = erst; it["notiz"] = f"Typ {sorted(nm)}: Nutzer {dict(cnt)}, Gleichstand → erster Nutzer {erst}"; continue
            it["ber"] = top[0][0]; it["notiz"] = f"Typ {sorted(nm)}: Nutzer {dict(cnt)}"
        else:
            bs = {definiert[n]["ber"] for n in it["alle"] if n in definiert and definiert[n]["ber"]}
            it["ber"] = bs.pop() if len(bs) == 1 else haupt
            if len(bs) > 1 or not it["ber"]: it["notiz"] = "mehrere/keine Bereiche → Hauptteil"
    for i, it in enumerate(items):
        if it.get("haengt"):
            j = i + 1
            while j < len(items) and items[j].get("haengt"): j += 1
            it["ber"] = items[j]["ber"] if j < len(items) else haupt
    for b in folge:
        if b not in ziel: fehler(d, "kein Ziel für", b)
    # Kopf: Zeilen vor dem ersten Eintrag (ohne Modul) bzw. bis zum Ende der Kopf-Einträge im Modul
    kopf_items = [it for it in items if it["art"] in KOPF_ARTEN]
    erste = next(i for i, it in enumerate(items) if it["art"] not in KOPF_ARTEN and it["art"] != "include" or it["ber"])
    nested = [it for it in items if it["art"] == "include"]
    for it in nested: it["vorn"] = it["a"] < items[erste]["a"]
    if modul:
        kopf_ende = max([modul["ra"] - 1] + [it["e"] for it in kopf_items if it["a"] < items[erste]["a"]])
        spaete_kopf = [it for it in kopf_items if it["a"] > items[erste]["a"]]
        for it in spaete_kopf: it["ber"] = folge[0]          # using/export mitten im Modul: in den ersten Teil
    else:
        kopf_ende = 0
        for it in kopf_items: it["ber"] = None; it["erst"] = True
    # Vorspann: Kommentarblock am Dateianfang (vor module bzw. erstem Eintrag)
    v = 0
    while v < len(z) and (z[v].lstrip().startswith("#") or not z[v].strip()): v += 1
    anfang = (modul["a"] if modul else items[0]["a"]) - 1
    vorspann = z[:min(v, anfang)]
    while vorspann and not vorspann[-1].strip(): vorspann.pop()
    # Abschnitte: von der Zeile nach dem vorigen Eintrag bis zum Ende des Eintrags
    seg = []; prev = kopf_ende if modul else len(vorspann)
    for it in items:
        if it["e"] <= kopf_ende: continue
        if it["art"] == "include": seg.append((prev + 1, it["e"], "INC", it)); prev = it["e"]; continue
        if not modul and it.get("erst"): seg.append((prev + 1, it["e"], "ERST", it)); prev = it["e"]; continue
        seg.append((prev + 1, it["e"], it["ber"], it)); prev = it["e"]
    ende_body = modul["re"] if modul else len(z)
    rest_body = (prev + 1, ende_body)       # Zeilen bis zum Ende des Modulrumpfs (Kommentare)
    # Ladeabhängigkeiten der Teile
    defin_teil = {n: s[2] for s in seg if s[2] not in ("INC", "ERST") and s[3]["art"] == "function" for n in s[3]["defin"]}
    defin_teil.update({n: s[2] for s in seg if s[2] not in ("INC", "ERST") and s[3]["art"] != "function" for n in s[3]["defin"]})
    braucht = collections.defaultdict(set)
    typen = {n for it in items if it["art"] in ("struct", "abstract") for n in it["defin"]}
    for s in seg:
        if s[2] in ("INC", "ERST"): continue
        it = s[3]
        lade = it["alle"] if (not it["einheit"] and it["art"] not in ("struct", "abstract", "function", "const", "macro")) else it["lade"]
        if it["art"] == "function":                     # Methode eines Typs der Datei (äußerer Konstruktor): Typ zuerst
            lade = lade + [n for n in it["defin"] if n in typen]
        for n in lade:
            if n in defin_teil and defin_teil[n] != s[2]: braucht[s[2]].add(defin_teil[n])
    ordnung, offen = [], list(folge)
    while offen:
        frei = [b for b in offen if not (braucht[b] - set(ordnung))]
        if not frei: fehler(d, "Ladefolge zyklisch:", {b: sorted(braucht[b]) for b in offen})
        ordnung.append(frei[0]); offen.remove(frei[0])
    texte = collections.OrderedDict()
    for b in ordnung:
        out = list(vorspann)
        stuecke = [s for s in seg if s[2] == b or (s[2] == "ERST" and b == ordnung[0])]
        letzt = None
        for s in stuecke:
            tx = z[s[0] - 1:s[1]]
            if letzt is None or s[0] != letzt + 1:
                while tx and not tx[0].strip(): tx = tx[1:]
                while out and not out[-1].strip(): out.pop()
                if out: out.append("")
            out += tx; letzt = s[1]
        if b == ordnung[-1] and not modul:
            out += z[rest_body[0] - 1:rest_body[1]]
        if modul and b == ordnung[-1]:
            r_ = z[rest_body[0] - 1:rest_body[1]]
            if any(x.strip() for x in r_): out += r_
        while out and not out[-1].strip(): out.pop()
        texte[ziel[b]] = "\n".join(out) + "\n"
    # Rahmen bzw. Einbindestelle
    def inc(p, ein=""): return f'{ein}include("{os.path.basename(p)}")'
    inc_vorn = [z[it["a"] - 1] for it in nested if it["vorn"]]
    inc_hinten = [z[it["a"] - 1] for it in nested if not it["vorn"]]
    if modul:
        if len(ordnung) == 1 and not rahmen:
            # eine Moduldatei, ein Bereich: ganze Datei umbenennen
            return None, ordnung, {}, haupt, items
        ein = re.match(r"\s*", z[modul["ra"] - 1] if modul["ra"] - 1 < len(z) else "").group(0)
        r = z[:kopf_ende]
        while r and not r[-1].strip(): r.pop()
        r += [""] + [l for l in inc_vorn] + [inc(ziel[b], "") for b in ordnung] + [l for l in inc_hinten]
        r += z[modul["re"]:]                     # Modulende und was danach kommt
        texte[d] = "\n".join(r).rstrip("\n") + "\n"
        site = None
    else:
        if nested: fehler(d, "Datei ohne Modul mit include – nicht vorgesehen")
        site = [ziel[b] for b in ordnung]
    return texte, ordnung, site, haupt, items


def include_ersetzen(repo, dateien_alle, inhalt, alt, neu_liste):
    """include("<alt>") in allen Julia-Dateien durch die neuen Dateien (je Zeile ein include, Kommentar am ersten)."""
    b = os.path.basename(alt); n = 0
    for f in dateien_alle:
        if f in inhalt and inhalt[f] is None: continue
        src = inhalt[f] if f in inhalt else open(os.path.join(repo, f), encoding="utf-8").read()
        if f'include("{b}")' not in src: continue
        zs = src.split("\n"); neu = []
        for l in zs:
            m = re.match(r'(\s*)include\("' + re.escape(b) + r'"\)(.*)$', l)
            if not m: neu.append(l); continue
            ein, nach = m.group(1), m.group(2)
            for i, p in enumerate(neu_liste):
                neu.append(f'{ein}include("{os.path.basename(p)}")' + (nach if i == 0 else ""))
            n += 1
        inhalt[f] = "\n".join(neu)
    return n


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--register", required=True); ap.add_argument("--plan", required=True)
    ap.add_argument("--datei", nargs="+", required=True); ap.add_argument("--schritt", default=""); ap.add_argument("--probe", action="store_true")
    ap.add_argument("--parser", default=os.path.join(HIER, "jl_teile.jl"))
    a = ap.parse_args(); r = a.repo
    _, P = lese_tsv(a.plan); _, E = lese_tsv(os.path.join(a.register, "einheiten.tsv"))
    info = eintraege(r, a.datei, a.parser)
    inhalt, berichte, tabellen_jobs = {}, [], []
    behaelter = {d for d in a.datei if 'include("' in open(os.path.join(r, d), encoding="utf-8").read()}
    a.datei = sorted(a.datei, key=lambda d: (d not in behaelter, a.datei.index(d)))      # einbindende Dateien zuerst
    jl_alle = sorted(os.path.relpath(os.path.join(dp, f), r) for dp, _, fs in os.walk(os.path.join(r, "julia", "src")) for f in fs if f.endswith(".jl"))
    for d in a.datei:
        zeilen = [x for x in P if x["alt"] == d]
        if not zeilen: fehler("nicht im Plan:", d)
        ziel = {x["bereich"]: x["neu"] for x in zeilen}; rahmen = any(x["rahmen"] for x in zeilen)
        if len(set(ziel.values())) == 1 and not rahmen:
            p = next(iter(ziel.values()))
            if p == d: continue
            inhalt[p] = inhalt[d] if inhalt.get(d) is not None else open(os.path.join(r, d), encoding="utf-8").read(); inhalt[d] = None
            tabellen_jobs.append((d, [(next(iter(ziel)), p)], lambda f, p=p: p))
            berichte.append(f"{d} -> {p}"); continue
        texte, ordnung, site, haupt, items = zerlege(r, E, d, ziel, info[d], rahmen)
        if texte is None:                                         # Moduldatei mit einem Bereich
            p = ziel[ordnung[0]]; inhalt[p] = inhalt[d] if inhalt.get(d) is not None else open(os.path.join(r, d), encoding="utf-8").read(); inhalt[d] = None
            tabellen_jobs.append((d, [(ordnung[0], p)], lambda f, p=p: p)); berichte.append(f"{d} -> {p}"); continue
        for it in items:
            if it.get("notiz"): berichte.append(f"  {d}:{it['a']}: {it['notiz']}")
        for p, tx in texte.items(): inhalt[p] = tx
        if d not in texte: inhalt[d] = None
        teil_von = {}                                              # Einheit (Schlüssel) → Teil über ihre Zeile
        for x in E:
            if x["datei"] != d or x["art"] not in ("rumpf", "konstante"): continue
            it = next((it for it in items if it["a"] <= int(x["anfang"]) <= it["e"]), None)
            if it is None: fehler(d, "Einheit ohne Eintrag:", x["name"], x["anfang"])
            teil_von[(x["name"], x["signatur"], x["nr"])] = ziel[it["ber"] or haupt]
        tabellen_jobs.append((d, [(b, ziel[b]) for b in ordnung], lambda f, tv=teil_von: tv[(f["name"], f["signatur"], f["nr"])]))
        berichte.append(f"{d} -> " + ", ".join(os.path.basename(ziel[b]) for b in ordnung) + (" (Rahmen bleibt)" if d in texte else ""))
        if site: include_ersetzen(r, jl_alle + [k for k in inhalt if k.endswith(".jl")], inhalt, d, site)
    # Umbenennungen: Einbindestellen
    for d, teile, _ in tabellen_jobs:
        if inhalt.get(d) is None and len(teile) == 1:
            n = include_ersetzen(r, jl_alle + [k for k in inhalt if k.endswith(".jl") and inhalt[k] is not None], inhalt, d, [teile[0][1]])
            if n != 1: fehler(d, "Einbindestellen:", n)
    for x in berichte: print(x)
    if a.probe: return
    for d, teile, _ in tabellen_jobs:
        if inhalt.get(d) is None and os.path.exists(os.path.join(r, d)):
            subprocess.run(["git", "-C", r, "rm", "-q", "--cached", d], check=True); os.remove(os.path.join(r, d))
    for k, v in inhalt.items():
        if v is not None: open(os.path.join(r, k), "w", encoding="utf-8").write(v if v.endswith("\n") else v + "\n")
    subprocess.run(["git", "-C", r, "add", *[k for k, v in inhalt.items() if v is not None]], check=True)
    rahmen_von = {x["alt"] for x in P if x["rahmen"]}
    for d, teile, tv in tabellen_jobs: tabellen(r, d, teile, tv, a.schritt, rahmen_bleibt=d in rahmen_von)
    ladefolge(r)
    subprocess.run([sys.executable, "-I", "-B", os.path.join(r, "core", "sync.py"), "--write"], cwd=r, check=True, stdout=subprocess.DEVNULL)


def ladefolge(repo):
    """Bau-Tabelle: eingebunden_von und platz der Julia-Dateien nach der abgeflachten include-Folge ab SimLev.jl."""
    folge = []
    def lauf(datei):
        for m in re.finditer(r'^\s*include\("([^"]+)"\)', open(os.path.join(repo, datei), encoding="utf-8").read(), re.M):
            kind = os.path.normpath(os.path.join(os.path.dirname(datei), m.group(1))).replace(os.sep, "/")
            folge.append((kind, datei)); lauf(kind)
    lauf("julia/src/SimLev.jl")
    stelle = {k: (i + 1, e) for i, (k, e) in enumerate(folge)}
    tp = os.path.join(repo, "core", "dateien.tsv"); k, T = lese_tsv(tp)
    for t in T:
        if t["datei"].startswith("julia/src/") and t["datei"] in stelle:
            t["platz"], t["eingebunden_von"] = str(stelle[t["datei"]][0]), stelle[t["datei"]][1]
    schreibe_tsv(tp, k, T)


def tabellen(repo, d, teile, teil_von, schritt, rahmen_bleibt):
    ber_von = {p: b for b, p in teile}
    tp = os.path.join(repo, "core", "dateien.tsv"); k, T = lese_tsv(tp)
    alt = next((t for t in T if t["datei"] == d), None)
    if alt is not None:
        neu = []
        for t in T:
            if t is alt:
                if rahmen_bleibt: neu.append(dict(alt, bereich="IBA"))
                neu += [dict(alt, datei=p, bereich=b) for b, p in teile if not (rahmen_bleibt and p == d)]
            else: neu.append(t)
        neu.sort(key=lambda t: t["datei"]); schreibe_tsv(tp, k, neu)
    fp = os.path.join(repo, "register", "fest.tsv"); kf, F = lese_tsv(fp)
    for f in F:
        if f["datei"] != d: continue
        p = teil_von(f)
        f["datei"] = p
        if p in ber_von: f["bereich"] = ber_von[p]
    F.sort(key=lambda f: tuple(f[x] for x in kf)); schreibe_tsv(fp, kf, F)
    up = os.path.join(repo, "register", "umbenennung.tsv"); ku, R = lese_tsv(up)
    for b, p in teile: R.append({"alt": d, "neu": p, "schritt": schritt})
    schreibe_tsv(up, ku, R)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Prüfplan je Einheit und Sprache (CSV): Klasse, Zeuge, Kernfunktion, prüfende Tests, Fälle.

    pruefplan.py [--repo <repo>] [--lauf <lauf.tsv>] [--faelle <faelle.tsv>] (--karte <ordner> | --arbeit <ordner>)
                 [--aus <plan.csv>] [--check]

Eingaben (nur Standardbibliothek, deterministisch; Voreinstellungen relativ zu --repo, Standard: das Repository dieses
Skripts):
  register/einheiten.tsv     Einheiten (register.py erzeugen)
  register/exporte.tsv       Exporte je Sprache
  kanten.tsv, kanten_grob.tsv  genaue und grobe Aufrufkarte (karte_pruefen.py), beide nicht im Repository: aus
                             --karte <ordner>, sonst neu erzeugt in --arbeit <ordner> (register.py erzeugen mit einer
                             Kopie von register/einheiten.tsv, dann karte_pruefen.py; Abbruch, wenn das neu erzeugte
                             einheiten.tsv vom abgelegten abweicht). Eine fertige Karte in --arbeit wird wieder benutzt,
                             solange die Quelldateien gleich sind (Marke karte.fertig mit SHA-256 der Quellen).
  core/dateien.tsv           in welchen Sprachen eine Kerndatei übersetzt wird (ziel_r, ziel_py, ziel_jl)
  --lauf (register/lauf.tsv) Ausführungen je Rumpf und Sprache aus dem Gesamtlauf (zaehllauf.py; -1 = nicht übersetzt)
  --faelle (register/faelle.tsv, wenn vorhanden)  fall, sprache, datei, name, signatur, nr: Einheiten, die eine
                             Fall-Datei im eigenen Zähllauf ausführt (zaehllauf.py)
  Testcode je Sprache: die Dateien, die der Gesamtlauf ausführt (zaehllauf.py): R tests/{methodik,fehler,ausgabe,
                             schnittstelle}/*.R und die Generatoren tests/gleichlauf/erzeugen/*.R; Python *.py in
                             tests/{gleichlauf,fehler,ausgabe,schnittstelle,lib} und tests/conftest.py; Julia tests/run.jl
                             und *.jl in tests/{gleichlauf,fehler,ausgabe,schnittstelle,lib}; dazu der Code der
                             Referenzfälle tests/{gleichlauf,fehler,ausgabe}/faelle/*.jsonl.gz je Sprache (Felder py für
                             Python, jl für Julia, auch in Tabellen- und Teilzeilen; R erzeugt die Fälle mit den
                             Generatoren)

Zeilen: je Rumpf eine Zeile je Sprache, in der er übersetzt ist (lauf.tsv != -1; Hülle: die Sprache des Pfads), je
Konstante und Dateirest eine Zeile je Sprache des Pfads (Kerndateien: Sprachen laut dateien.tsv); Rümpfe ohne jede
Übersetzung eine Zeile mit sprache "-".
Klasse je Zeile:
  erreicht           im Gesamtlauf in dieser Sprache ausgeführt (lauf.tsv > 0)
  implizit           Konstante oder Dateirest (beim Laden bzw. Übersetzen ausgewertet; kein Zähler je Einheit)
  ungeprueft         nicht ausgeführt, aber von einem Export dieser Sprache oder von in dieser Sprache ausgeführtem Code
                     statisch erreichbar (grobe Karte, wie nie_aufgerufen.py, Startmenge je Sprache); ebenso ein nicht ausgeführter Rumpf, der nur über Dispatch
                     bzw. ein Protokoll gerufen wird (Julia-Methode einer Base-Funktion, Name „Base.…“; Python __x__ und
                     _repr_…_; kein Rufer nennt ihn beim Namen), wie nicht ausgeführte R-S3-Methoden: klasse_grund
                     „Dispatch/Protokoll, statisch erreichbar“ bzw. „Dispatch/Protokoll, ohne Nennung“
  pruefzugang        nicht ausgeführt, nicht erreichbar, Datei pz_<ber>.* / _pz_<ber>.py, Name pz_… / .pruef…, Spalte
                     rolle in einheiten.tsv „pruefzugang“ oder nur von einer solchen Einheit aus erreichbar; ungeprueft
                     auch, wenn Code außerhalb jedes Rumpfs (Laden, Vorkompilieren) die Einheit erreicht oder sie nur über
                     Dispatch/Protokoll gerufen wird (Julia Base.…, Python-Ein-/Ausgabeprotokoll, R-Haken)
  registriert        Bindung ohne Rufer in der Karte (nie gerufen, aber registriert)
  nie_aufgerufen     nicht ausgeführt, von keinem Export erreichbar
  nicht_uebersetzt   in keiner Sprache übersetzt
Zeuge: Export dieser Sprache mit kürzestem Weg zur Einheit (genaue Karte; sonst grobe Karte, Spalte weg_karte),
Gleichstand nach Name. kernfunktion: nächste Kern-Einheit (Schicht K) vorwärts ab der Einheit über die genaue Karte
(die Einheit selbst, wenn sie K ist). pruefende_tests: Testdateien der Sprache, deren Code (ohne Kommentare) den
Kurznamen der Einheit oder den Namen des Zeugen als Bezeichner nennt (statisch, höchstens 6, sonst „+n“); bei Einheiten
in core/, r/src/ und python/src/ nur über den Zeugen. faelle: Fall-Dateien aus --faelle, die die Einheit in dieser
Sprache ausgeführt haben; führt eine Fall-Datei eine Einheit aus, die der Gesamtlauf nicht ausführt, ist sie „erreicht“
mit klasse_grund „nur im Einzellauf der Fälle (Gesamtlauf: …)“.
plan_id: erste 16 Hexzeichen von SHA-256 über sprache|datei|name|signatur|nr.
--check: schreibt nichts und vergleicht den neu erzeugten Plan mit --aus (Standard register/pruefplan.csv); Ende 1 bei
Abweichung. Kindprozesse (nur für --arbeit) mit python3 -I -B; register.py braucht clang++, Rscript und Julia wie dort
beschrieben.
"""
import argparse, ast, collections, csv, glob, gzip, hashlib, io, json, os, re, subprocess, sys

sys.dont_write_bytecode = True
SPR = ("R", "Python", "Julia")
HIER = os.path.dirname(os.path.abspath(__file__))
_PROTOKOLL = {"_repr_pretty_", "_repr_html_", "_repr_latex_", "_repr_markdown_", "_repr_svg_", "_repr_png_",
              "_ipython_display_", "_constructor", "_constructor_sliced", "_constructor_expanddim"}
GRUPPEN = ("gleichlauf", "fehler", "ausgabe", "schnittstelle")
QUELLEN = ("core", "r/R", "r/src", "r/NAMESPACE", "r/DESCRIPTION", "python/simlev", "python/src", "julia/src")


def lese(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def spr_von(d):
    return "R" if d.startswith("r/") else "Python" if d.startswith("python/") else "Julia" if d.startswith("julia/") else ""


def ist_huelle(d):
    return not d.startswith(("core/", "r/src/", "python/src/"))


def kurz(n, d=""):
    return n if d.endswith(".R") else re.split(r"::|\.", n)[-1]


def ladezeit(repo, E):
    """Namen, die außerhalb jedes Rumpfs (Dateirest: beim Laden bzw. Vorkompilieren ausgeführt) gerufen werden: je Datei
    unter r/R, python/simlev, julia/src die Zeilen außerhalb der Rumpf-Spannen aus einheiten.tsv, ohne Kommentarzeilen;
    gesucht werden Bezeichner vor „(“, dazu Julia-Makros „@name“ in allen Zeilen (Expansion beim Laden). Auf der sicheren Seite (Treffer in Zeichenketten zählen),
    ausgenommen Python-Docstrings: Ausdrucksanweisungen, die nur aus einer Zeichenkette bestehen, werden nie ausgeführt."""
    spann = collections.defaultdict(list)
    for z in E:
        if z["art"] == "rumpf" and z.get("anfang", "").isdigit() and z.get("ende", "").isdigit():
            spann[z["datei"]].append((int(z["anfang"]), int(z["ende"])))
    namen = set()
    for d in sorted(spann):
        if not d.startswith(("r/R/", "python/simlev/", "julia/src/")):
            continue
        try:
            zeilen = open(os.path.join(repo, d), encoding="utf-8").read().split("\n")
        except OSError:
            continue
        drin = set()
        for a_, b_ in spann[d]:
            drin.update(range(a_, b_ + 1))
        doc = set()
        if d.endswith(".py"):
            try:
                for k_ in ast.walk(ast.parse("\n".join(zeilen))):
                    if isinstance(k_, ast.Expr) and isinstance(k_.value, ast.Constant) and isinstance(k_.value.value, str):
                        doc.update(range(k_.lineno, k_.end_lineno + 1))
            except SyntaxError:
                pass
        for i, l in enumerate(zeilen, 1):
            s_ = l.strip()
            if not s_ or s_.startswith("#") or i in doc:
                continue
            if d.endswith(".jl"):   # Julia-Makros werden beim Laden expandiert, auch in Rümpfen
                namen.update("@" + m for m in re.findall(r"@([A-Za-z_][A-Za-z0-9_]*)", s_))
            if i not in drin:
                namen.update(re.findall(r"([A-Za-z_.][A-Za-z0-9_.!]*)\s*\(", s_))
    return {n.split(".")[-1] if not n.startswith("@") else n for n in namen} | namen


_IO_PROTOKOLL = {"writable", "readable", "seekable", "isatty", "flush", "fileno", "write", "close"}
_R_HAKEN = {".onLoad", ".onAttach", ".onUnload", ".onDetach", ".Last.lib"}


def dispatch(d, n):
    """Rumpf, der nur über Dispatch bzw. ein Protokoll gerufen wird (kein Rufer nennt ihn beim Namen)."""
    if d.startswith("julia/") and (".Base." in "." + n or n.startswith("Base.")):
        return True
    if d.endswith(".py") and "." in n and n.rsplit(".", 1)[1] in _IO_PROTOKOLL:
        return True
    return d.endswith(".R") and n in _R_HAKEN


def protokoll(k):
    return (k.startswith("__") and k.endswith("__")) or k in _PROTOKOLL


ID = re.compile(r"[A-Za-z_.][A-Za-z0-9_.!]*")


def bezeichner(text, sprache):
    """Bezeichner im Code ohne Kommentare (R/Python: #, Julia: # und #= =#); Zeichenketten bleiben, weil Tests Code
    auch als Text ausführen (Referenzfälle)."""
    if sprache == "Julia":
        text = re.sub(r"#=.*?=#", " ", text, flags=re.S)
    out = set()
    for z in text.split("\n"):
        i = z.find("#")
        if i >= 0:
            z = z[:i]
        for m in ID.findall(z):
            out.add(m)
            for t in re.split(r"[.:]", m):
                if t:
                    out.add(t)
    return out


def fallcode(obj, feld, aus):
    """Alle Zeichenketten unter dem Schlüssel feld (py bzw. jl), auch in Tabellen- und Teilzeilen."""
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k == feld and isinstance(v, str):
                aus.append(v)
            else:
                fallcode(v, feld, aus)
    elif isinstance(obj, list):
        for v in obj:
            fallcode(v, feld, aus)


def testdateien(repo):
    """Testdateien je Sprache, die der Gesamtlauf ausführt (siehe Kopf)."""
    t = lambda *p: os.path.join(repo, "tests", *p)
    d = {"R": [], "Python": [], "Julia": []}
    for g in ("methodik", "fehler", "ausgabe", "schnittstelle"):
        d["R"] += glob.glob(t(g, "*.R"))
    d["R"] += glob.glob(t("gleichlauf", "erzeugen", "*.R"))
    d["Python"] += [t("conftest.py")]
    d["Julia"] += [t("run.jl")]
    for g in GRUPPEN + ("lib",):
        d["Python"] += glob.glob(t(g, "*.py"))
        d["Julia"] += glob.glob(t(g, "*.jl"))
    return {s: sorted(os.path.relpath(p, repo) for p in v if os.path.isfile(p)) for s, v in d.items()}


def testindex(repo):
    idx = {s: {} for s in SPR}
    for s, liste in testdateien(repo).items():
        for rel in liste:
            idx[s][rel] = bezeichner(open(os.path.join(repo, rel), encoding="utf-8", errors="replace").read(), s)
    for g in ("gleichlauf", "fehler", "ausgabe"):
        for p in sorted(glob.glob(os.path.join(repo, "tests", g, "faelle", "*.jsonl.gz"))):
            rel = os.path.relpath(p, repo)
            zeilen = [json.loads(z) for z in gzip.open(p, "rt", encoding="utf-8").read().split("\n") if z.strip()]
            for s, feld in (("Python", "py"), ("Julia", "jl")):
                code = []
                fallcode(zeilen, feld, code)
                if code:
                    idx[s][rel] = bezeichner("\n".join(code), s)
    return idx


def quellen_hash(repo):
    h = hashlib.sha256()
    for q in QUELLEN:
        p = os.path.join(repo, q)
        liste = [p] if os.path.isfile(p) else sorted(glob.glob(os.path.join(p, "**", "*"), recursive=True))
        for f in liste:
            if os.path.isfile(f) and "__pycache__" not in f:
                h.update(os.path.relpath(f, repo).encode("utf-8") + b"\0" + open(f, "rb").read() + b"\0")
    h.update(open(os.path.join(repo, "register", "einheiten.tsv"), "rb").read())
    return h.hexdigest()


def karte_erzeugen(repo, arbeit):
    """register.py erzeugen und karte_pruefen.py in arbeit; Wiederbenutzung über die Marke karte.fertig."""
    os.makedirs(arbeit, exist_ok=True)
    marke = os.path.join(arbeit, "karte.fertig"); qh = quellen_hash(repo)
    if os.path.exists(marke) and open(marke).read().strip() == qh and \
            all(os.path.exists(os.path.join(arbeit, f)) for f in ("kanten.tsv", "kanten_grob.tsv")):
        return arbeit
    if os.path.exists(marke):
        os.remove(marke)
    ein = os.path.join(repo, "register", "einheiten.tsv")
    with open(ein, "rb") as q, open(os.path.join(arbeit, "einheiten.tsv"), "wb") as z:
        z.write(q.read())
    py = [sys.executable, "-I", "-B"]
    env = dict(os.environ, LC_ALL="C.UTF-8", PYTHONDONTWRITEBYTECODE="1")
    for cmd in ([os.path.join(HIER, "register.py"), "erzeugen", "--repo", repo, "--aus", arbeit,
                 "--zwischen", os.path.join(arbeit, "zwischen")],
                [os.path.join(HIER, "karte_pruefen.py"), "--repo", repo, "--register", arbeit]):
        r = subprocess.run(py + cmd, env=env, capture_output=True, text=True)
        if r.returncode:
            sys.exit("pruefplan.py: %s Ende %d\n%s" % (os.path.basename(cmd[0]), r.returncode, (r.stdout + r.stderr)[-2000:]))
    if open(os.path.join(arbeit, "einheiten.tsv"), "rb").read() != open(ein, "rb").read():
        sys.exit("pruefplan.py: register/einheiten.tsv passt nicht zum Code (register.py erzeugen); Plan nicht erzeugt")
    with open(marke, "w") as fh:
        fh.write(qh + "\n")
    return arbeit


def plan(repo, lauf, faelle_p, karte):
    reg = os.path.join(repo, "register")
    E = lese(os.path.join(reg, "einheiten.tsv"))
    L = {(z["datei"], z["name"], z["signatur"], z["nr"]): z for z in lese(lauf)}
    exp = collections.defaultdict(set)
    for z in lese(os.path.join(reg, "exporte.tsv")):
        for s in z["sprachen"].split(","):
            exp[s.strip()].add(z["name"])
    ziel_spr = {}
    for z in lese(os.path.join(repo, "core", "dateien.tsv")):
        ziel_spr[z["datei"]] = [s for s, c in zip(SPR, ("ziel_r", "ziel_py", "ziel_jl")) if z.get(c) == "1"]
    genau = collections.defaultdict(set); grob = collections.defaultdict(set); rueck = collections.defaultdict(set)
    hat_rufer = set()
    for k in lese(os.path.join(karte, "kanten.tsv")):
        u, v = (k["von_datei"], k["von_name"]), (k["nach_datei"], k["nach_name"])
        genau[u].add(v); rueck[v].add(u)
    for k in lese(os.path.join(karte, "kanten_grob.tsv")):
        u, v = (k["von_datei"], k["von_name"]), (k["nach_datei"], k["nach_name"])
        grob[u].add(v); hat_rufer.add(v)
    schicht = {(z["datei"], z["name"]): z["schicht"] for z in E}
    # Startpunkte je Sprache wie nie_aufgerufen.py, aber nur Exporte der eigenen Sprache
    start = {s: [] for s in SPR}
    for z in E:
        d = z["datei"]; s = spr_von(d)
        if z["art"] != "rumpf" or not s or not ist_huelle(d) or z["schicht"] not in ("H", "B"):
            continue
        n = z["name"]
        if n in exp[s] or (not d.endswith(".R") and kurz(n) in exp[s]) or n.split(".")[0] in exp[s] or \
                (s == "Python" and protokoll(kurz(n))):
            start[s].append(((d, n), n if n in exp[s] else (kurz(n) if kurz(n) in exp[s] else n.split(".")[0])))
    # kürzester Weg je Sprache (Breitensuche, genaue Karte; zweite Suche über die grobe Karte)
    zeuge = {}
    for s in SPR:
        for karte_, art in ((genau, "genau"), (grob, "grob")):
            dist = {}; q = collections.deque()
            for knoten, name in sorted(start[s], key=lambda t: (t[1], t[0])):
                if knoten not in dist:
                    dist[knoten] = (0, name); q.append(knoten)
            while q:
                u = q.popleft(); du, nu = dist[u]
                for v in sorted(karte_[u]):
                    if v not in dist:
                        dist[v] = (du + 1, nu); q.append(v)
            for k, (d_, n_) in dist.items():
                zeuge.setdefault((s, k), (n_, d_, art))
    # von ausgeführtem Code erreicht (je Sprache, grobe Karte): Aufruf, Rückruf oder Zeiger aus einer Einheit mit Ausführungen
    vom_lauf = {}
    for s in SPR:
        q = collections.deque((z["datei"], z["name"]) for z in E if z["art"] == "rumpf"
                              and int((L.get((z["datei"], z["name"], z["signatur"], z["nr"])) or {}).get(s, "0")) > 0)
        seen = set(q)
        while q:
            u = q.popleft()
            for v in grob[u]:
                if v not in seen:
                    seen.add(v); q.append(v)
        vom_lauf[s] = seen
    pz_rolle = {(z["datei"], z["name"]) for z in E if z.get("rolle") == "pruefzugang"}
    lade = ladezeit(repo, E)
    lade_erreicht = set()
    q = collections.deque((z["datei"], z["name"]) for z in E if z["art"] == "rumpf" and z["datei"].startswith(("r/R/", "python/simlev/", "julia/src/"))
                          and (kurz(z["name"], z["datei"]) in lade or z["name"] in lade))
    lade_erreicht.update(q)
    while q:
        u = q.popleft()
        for v in grob[u]:
            if v not in lade_erreicht:
                lade_erreicht.add(v); q.append(v)
    ist_pz = lambda d_, n_: os.path.basename(d_).startswith(("pz_", "_pz_")) or kurz(n_, d_).startswith(("pz_", ".pruef")) or (d_, n_) in pz_rolle
    pz_kette = {(z["datei"], z["name"]) for z in E if ist_pz(z["datei"], z["name"])}
    q = collections.deque(pz_kette)
    while q:
        u = q.popleft()
        for v in grob[u]:
            if v not in pz_kette:
                pz_kette.add(v); q.append(v)
    # nächste Kern-Einheit vorwärts: Mehrquellen-Breitensuche rückwärts ab allen K-Einheiten
    kern = {}; q = collections.deque()
    for k in sorted(k for k, sch in schicht.items() if sch == "K"):
        kern[k] = k; q.append(k)
    while q:
        v = q.popleft()
        for u in sorted(rueck[v]):
            if u not in kern:
                kern[u] = kern[v]; q.append(u)
    tests = testindex(repo)
    faelle = collections.defaultdict(set)
    if faelle_p:
        for z in lese(faelle_p):
            faelle[(z["sprache"], z["datei"], z["name"], z["signatur"], z["nr"])].add(z["fall"])
    kopf = ["plan_id", "sprache", "datei", "name", "signatur", "nr", "art", "schicht", "klasse", "klasse_grund", "ausfuehrungen",
            "zeuge_export", "weg_laenge", "weg_karte", "kernfunktion", "pruefende_tests", "faelle"]
    zeilen = []; zahl = collections.Counter()
    for z in E:
        d, n, sig, nr, art = z["datei"], z["name"], z["signatur"], z["nr"], z["art"]
        key = (d, n, sig, nr)
        if art == "rumpf":
            lz = L.get(key)
            werte = {s: int(lz[s]) for s in SPR} if lz else {s: (0 if s == spr_von(d) else -1) for s in SPR}
            sprachen = [s for s in SPR if werte[s] != -1] or ["-"]
        else:
            werte = {}
            sprachen = [spr_von(d)] if spr_von(d) and ist_huelle(d) else (ziel_spr.get(d) or ([spr_von(d)] if spr_von(d) else ["-"]))
        for s in sprachen:
            dispatch_ = (s == "Julia" and (".Base." in "." + n or n.startswith("Base."))) or \
                (s == "Python" and protokoll(kurz(n))) or (s != "-" and dispatch(d, n))
            if art != "rumpf":
                kl, anz, gk = "implizit", "", art
            elif s == "-":
                kl, anz, gk = "nicht_uebersetzt", "-1", "in keiner Sprache übersetzt"
            elif werte[s] > 0:
                kl, anz, gk = "erreicht", str(werte[s]), "Gesamtlauf"
            else:
                anz = str(werte[s])
                if dispatch_:
                    kl, gk = "ungeprueft", "Dispatch/Protokoll, " + ("statisch erreichbar" if (s, (d, n)) in zeuge else "ohne Nennung")
                elif (s, (d, n)) in zeuge:
                    kl, gk = "ungeprueft", "Export erreicht statisch (%s)" % zeuge[(s, (d, n))][2]
                elif (d, n) in vom_lauf[s]:
                    kl, gk = "ungeprueft", "ausgeführter Code erreicht statisch (Aufruf, Rückruf, Zeiger)"
                elif (d, n) in lade_erreicht:
                    kl, gk = "ungeprueft", "beim Laden bzw. Vorkompilieren erreicht (Dateirest)"
                elif (d, n) in pz_kette:
                    kl, gk = "pruefzugang", "Prüfzugangsdatei, -name, Rolle oder nur von dort erreichbar"
                elif z["schicht"] == "B" and (d, n) not in hat_rufer:
                    kl, gk = "registriert", "Bindung ohne Rufer"
                else:
                    kl, gk = "nie_aufgerufen", "kein Export erreicht die Einheit"
            fl = faelle.get((s, d, n, sig, nr), ())
            if art == "rumpf" and kl != "erreicht" and fl:
                kl, gk = "erreicht", "nur im Einzellauf der Fälle (Gesamtlauf: %s)" % kl
            zg = zeuge.get((s, (d, n)))
            kf = kern.get((d, n))
            namen = {zg[0]} if zg else set()
            if ist_huelle(d):
                namen.add(kurz(n, d))
            tf = sorted(f for f, ids in tests.get(s, {}).items() if namen & ids)
            tf_txt = ";".join(tf[:6]) + (";+%d" % (len(tf) - 6) if len(tf) > 6 else "")
            pid = hashlib.sha256("|".join([s, d, n, sig, nr]).encode("utf-8")).hexdigest()[:16]
            zeilen.append([pid, s, d, n, sig, nr, art, z["schicht"], kl, gk, anz, zg[0] if zg else "", str(zg[1]) if zg else "",
                           zg[2] if zg else "", ("%s::%s" % kf) if kf else "", tf_txt, ";".join(sorted(fl))])
            zahl[(s, kl)] += 1
    zeilen.sort(key=lambda r: (r[1], r[2], r[3], r[4], r[5]))
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(kopf); w.writerows(zeilen)
    return buf.getvalue(), zahl


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", default=os.path.normpath(os.path.join(HIER, "..", "..", "..")))
    ap.add_argument("--lauf"); ap.add_argument("--faelle"); ap.add_argument("--aus")
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--karte"); g.add_argument("--arbeit")
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    repo = os.path.abspath(a.repo); reg = os.path.join(repo, "register")
    lauf = a.lauf or os.path.join(reg, "lauf.tsv")
    faelle = a.faelle or (os.path.join(reg, "faelle.tsv") if os.path.exists(os.path.join(reg, "faelle.tsv")) else None)
    aus = a.aus or os.path.join(reg, "pruefplan.csv")
    karte = os.path.abspath(a.karte) if a.karte else karte_erzeugen(repo, os.path.abspath(a.arbeit))
    text, zahl = plan(repo, lauf, faelle, karte)
    n = text.count("\n") - 1
    print("%d Zeilen; %s" % (n, ", ".join("%s/%s %d" % (s, k, v) for (s, k), v in sorted(zahl.items()))))
    if a.check:
        alt = open(aus, encoding="utf-8").read() if os.path.exists(aus) else ""
        if alt == text:
            print("pruefplan: %s stimmt mit dem neu erzeugten Plan überein" % os.path.relpath(aus, repo))
            return 0
        a_, b_ = alt.split("\n"), text.split("\n")
        weg, neu = set(a_) - set(b_), set(b_) - set(a_)
        print("pruefplan: %s weicht ab (%d Zeilen nur abgelegt, %d nur neu)" % (os.path.relpath(aus, repo), len(weg), len(neu)))
        return 1
    with open(aus, "w", encoding="utf-8", newline="") as fh:
        fh.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())

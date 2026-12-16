#!/usr/bin/env python3
"""Liste „nachweislich nie aufgerufen“ und „ungeprüft (Fall fehlt)“ aus Laufzählern und Aufrufkarte.

    nie_aufgerufen.py --register <ordner> --lauf <lauf_einheiten.tsv> --aus <nie_aufgerufen.tsv> [--repo <repo>]
                      [--sperren <tsv>]

Klassen je Rumpf mit 0 Ausführungen in R, Python und Julia (-1 = nicht übersetzt zählt nicht als 0):
  nie_aufgerufen   kein Export erreicht die Einheit über die Aufrufkarte, keine Registrierung, kein Prüfzugang
  registriert      Bindung, die registriert ist (Verweis aus r/src/init.cpp, python/src/_ext*.cpp oder ccall), aber nie gerufen
  ungeprueft       ein Export, ausgeführter Code (Aufruf, Rückruf, Zeiger) oder Code außerhalb jedes Rumpfs (beim Laden
                   bzw. Vorkompilieren ausgeführt) erreicht die Einheit statisch, oder sie wird nur über Dispatch bzw. ein
                   Protokoll gerufen (Julia Base.…, Python-Ein-/Ausgabeprotokoll, R-Haken .onLoad u. a.), aber kein Fall
                   führt sie aus (erst Fall schreiben, dann urteilen)
  pruefzugang      nicht erreicht, Prüfzugang oder nur von Prüfzugang aus erreichbar (Kette des Prüfzugangs)
  nicht_uebersetzt in keiner Sprache übersetzt (-1 überall)
Exporte: Hüllen-Einheiten, deren Name in exporte.tsv für die Sprache der Datei steht; in Python dazu die
Protokollmethoden (__x__, _repr_pretty_, _constructor u. a.). Prüfzugang: Einheit in einer Datei pz_<ber>.* bzw. _pz_<ber>.py,
Name beginnt mit pz_ oder .pruef, oder Spalte rolle in einheiten.tsv ist pruefzugang.

Pflicht-Wortsuche (Nennung in Tests, Fallkatalogen, Erzeugern, Fuzzern): jeder Kandidat (klasse nie_aufgerufen,
registriert, ungeprueft) wird mit seinem Kurznamen (R: ganzer Name; sonst letzter Teil nach . bzw. ::) als ganzes Wort
in allen Dateien unter <repo>/tests gesucht, auch in Zeichenketten und Teilzeichenketten (so auch Namen, die erst zur
Laufzeit zu einem Aufruf zusammengesetzt werden); .gz-Dateien entpackt (Fallkataloge *.jsonl.gz je Zeile und Feld).
Ganzes Wort: kein Namenszeichen davor oder danach (A-Z, a-z, 0-9, _; in R-Namen auch der Punkt; ein Punkt davor trennt
sonst einen Qualifizierer ab). Die genaue Auflösung erklärt einen Treffer nur, wenn er
  - in einem Kommentar steht (R, Python, Julia, C/C++; Kommentare sind nie ein Weg), oder
  - im Code (nicht in einer Zeichenkette) einer Hüllensprache steht, die die Einheit nicht direkt nennen kann (R, Python
    und Julia rufen einander nur über Zeichenketten; r/src nur aus R, python/src nur aus Python, core/ nur aus Julia
    über ccall und aus C/C++); Code der Fallkataloge: Felder r, py, jl.
  - in einer Text- oder Tabellendatei steht (Endungen ohne Sprache, z. B. .md, .tsv, .txt; Nennung ist kein Aufruf).
Jeder andere Treffer (Zeichenkette, Code einer Sprache, die die Einheit nennen kann, C/C++-Code, Felder der Kataloge
außer r/py/jl) sperrt den Kandidaten: Bericht auf der Standardausgabe und je Treffer eine Zeile in --sperren (Standard
<aus> mit _sperren.tsv statt .tsv; datei, name, signatur, klasse, treffer_datei, zeile, art). nie_aufgerufen.tsv bleibt
davon unberührt. --repo: Standard das Repository dieses Skripts.
"""
import argparse, ast, bisect, collections, gzip, io, json, os, re, sys, tokenize

sys.dont_write_bytecode = True


def lese(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


# Python ruft diese Methoden über Protokolle (Operatoren, Attributzugriff, pandas, IPython), nicht über einen Namen
_PROTOKOLL = {"_repr_pretty_", "_repr_html_", "_repr_latex_", "_repr_markdown_", "_repr_svg_", "_repr_png_",
              "_ipython_display_", "_constructor", "_constructor_sliced", "_constructor_expanddim"}


def _protokoll(k): return (k.startswith("__") and k.endswith("__")) or k in _PROTOKOLL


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


def kurz(n, datei=""): return n if datei.endswith(".R") else re.split(r"::|\.", n)[-1]


# ---------------------------------------------------------------- Pflicht-Wortsuche in tests/
KANDIDATEN = ("nie_aufgerufen", "registriert", "ungeprueft")
WORT = re.compile(r"@?[A-Za-z0-9_.]+!?")
HUELLEN_SPR = {"R": "R", "Python": "Python", "Julia": "Julia"}


def rufende_sprachen(d):
    """Sprachen, deren Code die Einheit direkt nennen kann: Hülle die eigene; r/src nur R (.Call), python/src nur Python
    (_ext), core/ Julia (ccall) und C/C++."""
    if d.startswith("r/src/"): return {"R"}
    if d.startswith("python/src/"): return {"Python"}
    if d.startswith("core/"): return {"Julia", "Kern"}
    return {"R"} if d.startswith("r/") else {"Python"} if d.startswith("python/") else {"Julia"} if d.startswith("julia/") else set(HUELLEN_SPR)


def bereiche_r(t):
    """(anfang, ende, art) für Kommentare und Zeichenketten in R-Code (auch r"(…)"); Backticks sind Namen."""
    out = []; i = 0; n = len(t)
    while i < n:
        c = t[i]
        if c == "#":
            j = t.find("\n", i); j = n if j < 0 else j; out.append((i, j, "kommentar")); i = j
        elif c in "rR" and i + 1 < n and t[i + 1] in "\"'" and (i == 0 or not (t[i - 1].isalnum() or t[i - 1] in "._")):
            m = re.match(r"[rR](['\"])(-*)([(\[{])", t[i:])
            if m:
                zu = {"(": ")", "[": "]", "{": "}"}[m.group(3)] + m.group(2) + m.group(1)
                j = t.find(zu, i + m.end()); j = n if j < 0 else j + len(zu); out.append((i, j, "zeichenkette")); i = j
            else:
                i += 1
        elif c in "\"'`":
            j = i + 1
            while j < n and t[j] != c: j += 2 if t[j] == "\\" else 1
            if c != "`": out.append((i, j + 1, "zeichenkette"))
            i = j + 1
        else:
            i += 1
    return out


def bereiche_jl(t):
    """Kommentare (# und verschachteltes #= =#) und Zeichenketten ("…", \"\"\"…\"\"\", `…`, 'c') in Julia-Code; Einschübe $(…) in
    Zeichenketten zählen zur Zeichenkette."""
    out = []; i = 0; n = len(t)
    while i < n:
        c = t[i]
        if t.startswith("#=", i):
            tiefe = 0; j = i
            while j < n:
                if t.startswith("#=", j): tiefe += 1; j += 2
                elif t.startswith("=#", j):
                    tiefe -= 1; j += 2
                    if not tiefe: break
                else: j += 1
            out.append((i, j, "kommentar")); i = j
        elif c == "#":
            j = t.find("\n", i); j = n if j < 0 else j; out.append((i, j, "kommentar")); i = j
        elif c in "\"`":
            q = c * 3 if t.startswith(c * 3, i) else c
            j = i + len(q)
            while j < n and not t.startswith(q, j): j += 2 if t[j] == "\\" else 1
            j = min(n, j + len(q)); out.append((i, j, "zeichenkette")); i = j
        elif c == "'":
            k = i - 1
            while k >= 0 and t[k] in " \t": k -= 1
            m = re.match(r"'(\\.[^']*|[^'\\])'", t[i:])
            if m and not (k >= 0 and (t[k].isalnum() or t[k] in "_)]}'!.")):
                out.append((i, i + m.end(), "zeichenkette")); i += m.end()
            else:
                i += 1
        else:
            i += 1
    return out


def bereiche_c(t):
    out = []; i = 0; n = len(t)
    while i < n:
        c = t[i]
        if t.startswith("//", i):
            j = t.find("\n", i); j = n if j < 0 else j; out.append((i, j, "kommentar")); i = j
        elif t.startswith("/*", i):
            j = t.find("*/", i + 2); j = n if j < 0 else j + 2; out.append((i, j, "kommentar")); i = j
        elif c in "\"'":
            j = i + 1
            while j < n and t[j] != c and t[j] != "\n": j += 2 if t[j] == "\\" else 1
            out.append((i, j + 1, "zeichenkette")); i = j + 1
        else:
            i += 1
    return out


def bereiche_py(t):
    """Kommentare und Zeichenketten über tokenize (Ausdrücke in f-Zeichenketten sind Code); None, wenn nicht lesbar."""
    starts = [0]
    for m in re.finditer("\n", t): starts.append(m.end())
    off = lambda rc: starts[rc[0] - 1] + rc[1] if rc[0] - 1 < len(starts) else len(t)
    out = []
    try:
        for tok in tokenize.generate_tokens(io.StringIO(t).readline):
            if tok.type == tokenize.COMMENT: out.append((off(tok.start), off(tok.end), "kommentar"))
            elif tok.type == tokenize.STRING or tokenize.tok_name.get(tok.type) in ("FSTRING_MIDDLE", "TSTRING_MIDDLE"):
                out.append((off(tok.start), off(tok.end), "zeichenkette"))
    except (tokenize.TokenError, SyntaxError, IndentationError):
        return None
    return out


CODE_SPR = {".R": ("R", bereiche_r), ".r": ("R", bereiche_r), ".py": ("Python", bereiche_py), ".jl": ("Julia", bereiche_jl),
            ".c": ("Kern", bereiche_c), ".cpp": ("Kern", bereiche_c), ".h": ("Kern", bereiche_c)}
FELD_SPR = {"r": (".R",), "py": (".py",), "jl": (".jl",)}


def zone(bereiche, pos):
    i = bisect.bisect_right(bereiche, (pos, float("inf"), "")) - 1
    return bereiche[i][2] if i >= 0 and bereiche[i][0] <= pos < bereiche[i][1] else "code"


def treffer_im_text(text, namen):
    """[(position, kurzname)] aller Nennungen als ganzes Wort; namen: Menge der Kurznamen (R-Namen mit Punkt)."""
    out = []
    for m in WORT.finditer(text):
        w = m.group(0); a = m.start()
        for v in {w, w.rstrip("."), w.rstrip("!").rstrip(".")}:
            if v in namen: out.append((a, v))
        i = 0
        for teil in w.split("."):
            if teil:
                for v in {teil, teil.rstrip("!"), teil.lstrip("@"), teil.rstrip("!").lstrip("@")}:
                    if v in namen: out.append((a + i + (len(teil) - len(teil.lstrip("@")) if v == teil.lstrip("@") else 0), v))
            i += len(teil) + 1
    return sorted(set(out))


def wortsuche(repo, kandidaten):
    """kandidaten: [(datei, name, signatur, klasse)] -> (Treffer [(kandidat, treffer_datei, zeile, art)], Zähler)."""
    je_name = collections.defaultdict(list)
    for k in sorted(set(kandidaten)):
        je_name[kurz(k[1], k[0])].append(k)
    namen = set(je_name)
    gesperrt = []; zahl = collections.Counter()

    def pruefe(text, rel, zeile0, endung, zeilen_start=None):
        tr = treffer_im_text(text, namen)
        if not tr: return
        spr, fn = CODE_SPR.get(endung, (None, None))
        ber = fn(text) if fn else None
        if fn and ber is None: spr = None
        ber = sorted(ber or [])
        starts = [0] + [m.end() for m in re.finditer("\n", text)]
        for pos, v in tr:
            w0 = text[pos - 1] if pos > 0 else ""; w1 = text[pos + len(v)] if pos + len(v) < len(text) else ""
            z = zeile0 + bisect.bisect_right(starts, pos) - 1
            art = zone(ber, pos) if spr else ("daten" if endung == "daten" else "unbekannt")
            for k in je_name[v]:
                ist_r = k[0].endswith(".R")
                if (w0 and (w0.isalnum() or w0 == "_" or (ist_r and w0 == "."))) or \
                        (w1 and (w1.isalnum() or w1 == "_" or (ist_r and w1 == ".") or (k[0].startswith("julia/") and w1 == "!"))):
                    continue
                if art == "kommentar":
                    zahl["erklärt: Kommentar"] += 1; continue
                if art == "unbekannt" and endung not in CODE_SPR:
                    zahl["erklärt: Text- oder Tabellendatei"] += 1; continue
                if art == "code" and spr in HUELLEN_SPR and spr not in rufende_sprachen(k[0]):
                    zahl["erklärt: Code einer anderen Sprache"] += 1; continue
                zahl["unerklärt"] += 1
                gesperrt.append((k, rel, z, art if art != "code" else "code " + (spr or "?")))

    for wurzel, ordner, dateien in os.walk(os.path.join(repo, "tests")):
        ordner[:] = sorted(d for d in ordner if d != "__pycache__")
        for f in sorted(dateien):
            p = os.path.join(wurzel, f); rel = os.path.relpath(p, repo)
            b = open(p, "rb").read()
            if b[:2] == b"\x1f\x8b":
                b = gzip.decompress(b); f = f[:-3] if f.endswith(".gz") else f
            text = b.decode("utf-8", errors="replace")
            zahl["Dateien"] += 1
            if f.endswith(".jsonl"):
                for i, l in enumerate(text.split("\n"), 1):
                    if not l.strip() or not WORT.search(l): continue
                    try: obj = json.loads(l)
                    except ValueError:
                        pruefe(l, rel, i, "daten"); continue
                    stapel = [(None, obj)]
                    while stapel:
                        k_, o = stapel.pop()
                        if isinstance(o, dict):
                            for kk, vv in o.items():
                                pruefe(kk, rel, i, "daten"); stapel.append((kk, vv))
                        elif isinstance(o, list): stapel.extend((k_, vv) for vv in o)
                        elif isinstance(o, str): pruefe(o, rel, i, FELD_SPR.get(k_, ("daten",))[0])
            else:
                e = os.path.splitext(f)[1]
                pruefe(text, rel, 1, e if e in CODE_SPR else "unbekannt")
    return gesperrt, zahl


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    for x in ("register", "lauf", "aus"): ap.add_argument("--" + x, required=True)
    ap.add_argument("--repo", default=os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")))
    ap.add_argument("--sperren")
    a = ap.parse_args()
    exp = collections.defaultdict(set)   # Exporte je Sprache (Wurzeln nur die Exporte des Pakets derselben Sprache)
    for z in lese(os.path.join(a.register, "exporte.tsv")):
        for s_ in z["sprachen"].split(","): exp[s_.strip()].add(z["name"])
    spr = lambda d: "R" if d.startswith("r/") else ("Python" if d.startswith("python/") else ("Julia" if d.startswith("julia/") else ""))
    L = {(z["datei"], z["name"], z["signatur"], z["nr"]): z for z in lese(a.lauf)}
    ziel = collections.defaultdict(set); hat_rufer = set()
    for k in lese(os.path.join(a.register, "kanten_grob.tsv")):   # grobe Kanten: Erreichbarkeit auf der sicheren Seite
        ziel[(k["von_datei"], k["von_name"])].add((k["nach_datei"], k["nach_name"])); hat_rufer.add((k["nach_datei"], k["nach_name"]))
    start = [(z["datei"], z["name"]) for z in L.values() if z["schicht"] in ("H", "B") and not z["datei"].startswith(("core/", "r/src/", "python/src/"))
             and (z["name"] in exp[spr(z["datei"])] or (not z["datei"].endswith(".R") and kurz(z["name"]) in exp[spr(z["datei"])])
                  or z["name"].split(".")[0] in exp[spr(z["datei"])]
                  or (spr(z["datei"]) == "Python" and _protokoll(kurz(z["name"]))))]
    ausgefuehrt = [(z["datei"], z["name"]) for z in L.values() if any(int(z[s]) > 0 for s in ("R", "Python", "Julia"))]
    erreicht = set(start) | set(ausgefuehrt); stapel = list(erreicht)
    E_ = lese(os.path.join(a.register, "einheiten.tsv"))
    pz_rolle = {(z["datei"], z["name"]) for z in E_ if z.get("rolle") == "pruefzugang"}
    lade = ladezeit(os.path.abspath(a.repo), E_)
    lade_start = [(z["datei"], z["name"]) for z in L.values() if (kurz(z["name"], z["datei"]) in lade or z["name"] in lade)
                  and z["datei"].startswith(("r/R/", "python/simlev/", "julia/src/"))]
    ist_pz = lambda dn: os.path.basename(dn[0]).startswith(("pz_", "_pz_")) or kurz(dn[1], dn[0]).startswith(("pz_", ".pruef")) \
        or dn in pz_rolle
    for v in lade_start:
        if v not in erreicht: erreicht.add(v); stapel.append(v)
    while stapel:
        v = stapel.pop()
        for n in ziel[v]:
            if n not in erreicht: erreicht.add(n); stapel.append(n)
    pz_kette = {(z["datei"], z["name"]) for z in L.values() if ist_pz((z["datei"], z["name"]))}
    stapel = list(pz_kette)
    while stapel:
        v = stapel.pop()
        for n in ziel[v]:
            if n not in pz_kette: pz_kette.add(n); stapel.append(n)
    while stapel:
        v = stapel.pop()
        for n in ziel[v]:
            if n not in erreicht: erreicht.add(n); stapel.append(n)
    out = ["datei\tname\tsignatur\tschicht\tklasse"]; c = collections.Counter()
    for k, z in sorted(L.items()):
        w = [int(z[s]) for s in ("R", "Python", "Julia")]
        if any(x > 0 for x in w): continue
        dn = (z["datei"], z["name"])
        if all(x < 0 for x in w): kl = "nicht_uebersetzt"
        elif dn in erreicht or dispatch(*dn): kl = "ungeprueft"
        elif dn in pz_kette: kl = "pruefzugang"
        elif z["schicht"] == "B" and dn not in hat_rufer: kl = "registriert"
        else: kl = "nie_aufgerufen"
        c[(z["schicht"], kl)] += 1; out.append("\t".join([z["datei"], z["name"], z["signatur"], z["schicht"], kl]))
    open(a.aus, "w", encoding="utf-8").write("\n".join(out) + "\n")
    print(", ".join(f"{s}/{k} {n}" for (s, k), n in sorted(c.items())))
    kand = [tuple(x.split("\t")[:2] + [x.split("\t")[2], x.split("\t")[4]]) for x in out[1:] if x.split("\t")[4] in KANDIDATEN]
    tr, zahl = wortsuche(os.path.abspath(a.repo), kand)
    sp = a.sperren or (a.aus[:-4] if a.aus.endswith(".tsv") else a.aus) + "_sperren.tsv"
    with open(sp, "w", encoding="utf-8") as fh:
        fh.write("datei\tname\tsignatur\tklasse\ttreffer_datei\tzeile\tart\n")
        for k, rel, z, art in sorted(tr, key=lambda t: (t[0], t[1], t[2], t[3])):
            fh.write("\t".join([k[0], k[1], k[2], k[3], rel, str(z), art]) + "\n")
    je = collections.defaultdict(list)
    for k, rel, z, art in tr: je[k].append((rel, z, art))
    kz = collections.Counter(k[3] for k in je)
    nur_text = sum(1 for k, t in je.items() if all(x[2] in ("unbekannt", "daten") for x in t))
    kand = sorted(set(kand))
    print("Nennungen in tests/ (%d Dateien): %d Kandidaten (%s), gesperrt %d (%s; davon %d nur über Text- und Datendateien "
          "bzw. Datenfelder); Treffer: %s" % (
        zahl["Dateien"], len(kand), ", ".join("%s %d" % (k, n) for k, n in sorted(collections.Counter(k[3] for k in kand).items())),
        len(je), ", ".join("%s %d" % (k, n) for k, n in sorted(kz.items())) or "-", nur_text,
        ", ".join("%s %d" % (k, zahl[k]) for k in ("unerklärt", "erklärt: Kommentar", "erklärt: Code einer anderen Sprache",
                                                    "erklärt: Text- oder Tabellendatei"))))
    for k in sorted(je):
        t = sorted(je[k])
        print("gesperrt: %s %s [%s] (%s): %d Treffer, z. B. %s" % (k[0], k[1], k[2], k[3], len(t),
                                                                "; ".join("%s:%d (%s)" % x for x in t[:3])))
    return 0


if __name__ == "__main__":
    sys.exit(main())

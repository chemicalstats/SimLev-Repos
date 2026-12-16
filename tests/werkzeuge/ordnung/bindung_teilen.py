"""Bindungsdateien je Bereich teilen und zusammenlegen (Wirtsteilung und Zusammenlegen der Bindungen).

Aufruf:
  python3 -I -B bindung_teilen.py --repo . --register register --wirt R|Python --quellen DATEI... [--setze NAME=BER ...]
         [--zusatz einheiten.tsv] [--protokoll DATEI]

Je Quelldatei: Einheiten und Bereiche aus <register>/einheiten.tsv (ergänzt um --zusatz für bereits erzeugte
Zieldateien), Aufrufe innerhalb der Datei aus <register>/kanten.tsv. Exportierte Einheiten (R: nicht static,
Name C_*; Python: Eintrag der Methodentabelle) gehen in die Zieldatei ihres Bereichs (R r/src/b_<ber>.cpp,
Python python/src/_ext_<ber>.cpp); Hilfen folgen ihren Nutzern (Kopie je nutzendem Bereich, ohne Nutzer in den
eigenen Bereich bzw. den häufigsten der Datei). Elementfunktionen und alles außerhalb der Einheiten (Einbindungen,
Namensräume, Typen, Makros) bleiben Rahmen und gehen mit jedem Teil. Eine Zieldatei ist die Folge der Teile ihrer
Quellen; Makros eines Teils werden an seinem Ende aufgehoben; gleichnamige Hilfen verschiedener Teile werden
umbenannt (Name_<Quelle>), gleiche Texte nur einmal übernommen. Python: die Einträge der Methodentabellen bilden
je Zieldatei eine Tabelle simlev_ext_<ber>_methods (C-Bindung) am Dateiende; _ext.cpp und _ext_common.h werden
nachgeführt. Bau-Tabelle core/dateien.tsv: Quellzeilen entfernt, Zielzeilen ergänzt. Schreibt die Einheiten der
Zieldateien nach <arbeit>/zusatz.tsv (für einen weiteren Lauf) und die Umbenennungen nach register/umbenennung.tsv.
"""
import argparse, collections, csv, os, re, sys

FOLGE = ("IHO GKX GEL GPA GNU GFE GSP GLA GOP GKA GRE GZU GFM IPR IAU ILS KON IDX IND SIM AUS GMO GRX IRN BOO ABH "
         "REG POR TAK ENT PLA SZE UEB STU WRA DSH IGE IBA PRN").split()


def lese(p):
    with open(p, encoding="utf-8") as fh:
        return list(csv.DictReader(fh, delimiter="\t", quoting=csv.QUOTE_NONE))


def ziel(wirt, ber):
    return ("r/src/b_%s.cpp" if wirt == "R" else "python/src/_ext_%s.cpp") % ber.lower()


def tabelle_von(z):
    """Python-Methodentabelle: (anfang, ende, name, [(eintragstext, funktion)])."""
    for i, l in enumerate(z):
        m = re.match(r"\s*PyMethodDef\s+(\w+)\[\]\s*=\s*\{", l)
        if not m: continue
        j = i
        while not z[j].rstrip().endswith("};"): j += 1
        text = "\n".join(z[i:j + 1]); a = text.index("{", text.index("=")) + 1
        ein, tiefe, s, inq, k = [], 0, None, False, a
        while k < len(text):
            c = text[k]
            if inq:
                if c == "\\": k += 2; continue
                if c == '"': inq = False
            elif c == '"': inq = True
            elif c == "{":
                if tiefe == 0: s = k
                tiefe += 1
            elif c == "}":
                if tiefe == 0: break
                tiefe -= 1
                if tiefe == 0:
                    e = text[s:k + 1]; teile = [t.strip() for t in re.split(r",(?=(?:[^\"]*\"[^\"]*\")*[^\"]*$)", e[1:-1])]
                    if teile[0] not in ("NULL", "nullptr"):
                        fn = re.findall(r"\w+", teile[1])[-1]
                        ein.append((e, fn))
            k += 1
        return i, j, m.group(1), ein
    return None


def kommentar_davor(z, a, kopf_ende):
    """Kommentarblock direkt über Zeile a (0-basiert), nicht in den Dateikopf hinein."""
    i = a
    while i - 1 > kopf_ende:
        s = z[i - 1].strip()
        if s.startswith(("//", "/*", "*")) or s.endswith("*/"): i -= 1
        else: break
    # nur ganze Blöcke: ein Block, der mit "*" oder "*/" beginnt, muss sein "/*" enthalten
    while i < a and z[i].strip().startswith("*") and not z[i].strip().startswith("*/") and "/*" not in z[i]:
        k = i
        while k > kopf_ende and "/*" not in z[k]: k -= 1
        if k <= kopf_ende: i += 1; continue
        i = k; break
    return i


def code_ersetzen(text, alt, neu):
    """alt -> neu als ganzes Wort, nur im Code (nicht in Zeichenketten, Zeichen und Kommentaren)."""
    out, i, n = [], 0, len(text)
    muster = re.compile(r"(?<!\.)(?<!->)\b%s\b" % re.escape(alt))      # nicht als Element (x.alt, p->alt)
    code = []
    def flush():
        if code: out.append(muster.sub(neu, "".join(code))); code.clear()
    while i < n:
        c = text[i]
        if text.startswith("//", i):
            j = text.find("\n", i); j = n if j < 0 else j
            flush(); out.append(text[i:j]); i = j; continue
        if text.startswith("/*", i):
            j = text.find("*/", i + 2); j = n if j < 0 else j + 2
            flush(); out.append(text[i:j]); i = j; continue
        if c in "\"'":
            j = i + 1
            while j < n and text[j] != c:
                j += 2 if text[j] == "\\" else 1
            flush(); out.append(text[i:j + 1]); i = j + 1; continue
        code.append(c); i += 1
    flush()
    return "".join(out)


def kopf_ende(z):
    """Letzte Zeile des Dateikopfs (Kommentar am Dateianfang, /* */ oder //-Block)."""
    if z and z[0].startswith("/*"):
        for i, l in enumerate(z):
            if "*/" in l: return i
    i = -1
    while i + 1 < len(z) and z[i + 1].startswith("//"): i += 1
    return i


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True); ap.add_argument("--register", required=True)
    ap.add_argument("--wirt", required=True, choices=("R", "Python"))
    ap.add_argument("--quellen", nargs="+", required=True)
    ap.add_argument("--setze", nargs="*", default=[])
    ap.add_argument("--zusatz"); ap.add_argument("--arbeit", required=True)
    ap.add_argument("--schritt", default="")
    a = ap.parse_args()
    os.chdir(a.repo)
    a.quellen = list(dict.fromkeys(a.quellen))
    setze = dict(s.split("=") for s in a.setze)
    E = collections.defaultdict(list)
    for e in lese(os.path.join(a.register, "einheiten.tsv")) + (lese(a.zusatz) if a.zusatz else []):
        if e["art"] != "dateirest": E[e["datei"]].append(e)
    K = collections.defaultdict(set)
    for k in lese(os.path.join(a.register, "kanten.tsv")):
        if k["von_datei"] == k["nach_datei"]: K[(k["von_datei"], k["von_name"])].add(k["nach_name"])
    teile = collections.defaultdict(list)       # ber -> [(quelle, zeilen, einträge, makros, einheiten)]
    befunde = []
    for q in a.quellen:
        z = open(q, encoding="utf-8").read().split("\n")
        if z[-1] == "": z = z[:-1]
        ke = kopf_ende(z)
        tab = tabelle_von(z) if a.wirt == "Python" else None
        exp_py = {fn for _, fn in tab[3]} if tab else set()
        U = []
        for e in E[q]:
            if "::" in e["name"] or e["art"] == "konstante": continue   # Elementfunktion, Konstante, Makro: Rahmen
            an, en = int(e["anfang"]) - 1, int(e["ende"]) - 1
            if an == en and "(" not in z[an] and e["art"] == "rumpf": continue   # implizite Elemente
            kopfz = z[an]
            if a.wirt == "R":
                exp = e["art"] == "rumpf" and e["name"].startswith("C_") and not kopfz.lstrip().startswith("static")
            else:
                exp = e["name"] in exp_py
            ber = setze.get(e["name"], e["bereich"])
            U.append(dict(name=e["name"], an=an, en=en, ber=ber, exp=exp, art=e["art"]))
        # Gruppen (Überladungen mit gleichem Namen zusammen)
        nach_name = collections.defaultdict(list)
        for u in U: nach_name[u["name"]].append(u)
        mehr = collections.Counter(u["ber"] for u in U if u["ber"] and u["exp"])
        haupt = sorted(mehr, key=lambda b: (-mehr[b], FOLGE.index(b)))[0] if mehr else None
        for u in U:
            if u["exp"] and not u["ber"]:
                befunde.append(f"{q}: exportierte Einheit {u['name']} ohne Bereich"); continue
        # Bedarf: Hülle je Bereich
        bedarf = collections.defaultdict(set)
        for u in U:
            if not u["exp"] or not u["ber"]: continue
            stapel = [u["name"]]
            while stapel:
                n = stapel.pop()
                if n in bedarf[u["ber"]]: continue
                bedarf[u["ber"]].add(n)
                for m in K.get((q, n), ()):
                    if m in nach_name and not any(v["exp"] for v in nach_name[m]): stapel.append(m)
                    elif m in nach_name and m != n:
                        for v in nach_name[m]:
                            if v["ber"] != u["ber"]:
                                befunde.append(f"{q}: {n} ({u['ber']}) ruft exportierte Einheit {m} ({v['ber']})")
        genutzt = set().union(*bedarf.values()) if bedarf else set()
        for u in U:
            if not u["exp"] and u["name"] not in genutzt:
                b = u["ber"] or haupt
                bedarf[b].add(u["name"])
                befunde.append(f"{q}: Hilfe {u['name']} ohne Nutzer, Bereich {b}")
        # Zeilenzugehörigkeit
        bes = [None] * len(z)
        for u in U:
            s = kommentar_davor(z, u["an"], ke)
            for i in range(s, u["en"] + 1): bes[i] = u["name"]
        if tab:
            for i in range(tab[0], tab[1] + 1): bes[i] = "#tabelle"
        for b, namen in sorted(bedarf.items()):
            zs = []
            for i, l in enumerate(z):
                if i <= ke: continue
                if bes[i] is None: zs.append(l)
                elif bes[i] == "#tabelle": continue
                elif bes[i] in namen: zs.append(l)
            # Leerzeilen zusammenziehen
            out = []
            for l in zs:
                if not l.strip() and (not out or not out[-1].strip()): continue
                out.append(l)
            while out and not out[-1].strip(): out.pop()
            ein = [(t, fn) for t, fn in (tab[3] if tab else []) if fn in namen]
            makros = [m for m in re.findall(r"^\s*#\s*define\s+(\w+)", "\n".join(out), re.M)
                      if m not in ("PY_SSIZE_T_CLEAN",) and not m.endswith("_H")]
            hilfen = {u["name"]: "\n".join(z[kommentar_davor(z, u["an"], ke):u["en"] + 1]) for u in U
                      if not u["exp"] and u["name"] in namen}
            teile[b].append(dict(quelle=q, zeilen=out, eintraege=ein, makros=makros, hilfen=hilfen,
                                 einheiten=[u for u in U if u["name"] in namen]))
    for b in befunde: print("Befund:", b)
    if any("ohne Bereich" in b and "exportierte" in b for b in befunde): sys.exit("abgebrochen: exportierte Einheit ohne Bereich")
    # Zieldateien zusammensetzen
    umben = []
    zusatz = []
    neue = []
    for ber in sorted(teile, key=FOLGE.index):
        pfad = ziel(a.wirt, ber)
        alt_teile = []
        if os.path.exists(pfad) and pfad not in a.quellen:
            sys.exit(f"{pfad} besteht schon und ist keine Quelle")
        gesehen = {}      # Hilfe -> Text
        inc_gesehen = set()
        stuecke = []
        alle_ein = []
        for t in teile[ber]:
            text = "\n".join(t["zeilen"])
            stamm = os.path.splitext(os.path.basename(t["quelle"]))[0].lstrip("_")
            for h, ht in sorted(t["hilfen"].items()):
                if h not in gesehen: gesehen[h] = ht; continue
                if gesehen[h] == ht:   # gleicher Text: hier entfernen
                    text = text.replace(ht + "\n", "", 1) if ht + "\n" in text else text.replace(ht, "", 1)
                    continue
                neu = f"{h}_{stamm}"
                text = code_ersetzen(text, h, neu)
                t["eintraege"] = [(code_ersetzen(e, h, neu), fn) for e, fn in t["eintraege"]]
                umben.append((t["quelle"], h, pfad, neu))
            if t["makros"]:
                text += "\n\n" + "\n".join("#undef " + m for m in t["makros"])
            zeilen = []
            for l in text.split("\n"):          # gleiche Einbindung schon weiter oben: entfällt (Wächter)
                if l.lstrip().startswith("#include"):
                    k = re.sub(r"\s*(/\*.*\*/|//.*)$", "", l.strip())
                    if k in inc_gesehen: continue
                    inc_gesehen.add(k)
                zeilen.append(l)
            text = re.sub(r"\n{3,}", "\n\n", "\n".join(zeilen))
            stuecke.append(text.strip("\n"))
            alle_ein += [e for e, _ in t["eintraege"]]
        quellen = sorted({t["quelle"] for t in teile[ber]})
        if a.wirt == "R":
            kopf = [f"/* {pfad} -- .Call-Hüllen des Bereichs {ber} (Registrierung in init.cpp). */"]
        else:
            kopf = [f"/* {pfad} -- Hüllen des Bereichs {ber} im Modul simlev._ext (Methodentabelle "
                    f"simlev_ext_{ber.lower()}_methods am Ende, zusammengeführt in _ext.cpp). */"]
        rumpf = "\n\n".join(kopf + stuecke)
        if a.wirt == "Python":
            rumpf += ("\n\nextern \"C\" {\n\nPyMethodDef simlev_ext_%s_methods[] = {\n" % ber.lower() +
                      "".join("    " + e.strip() + ",\n" for e in alle_ein) + "    {NULL, NULL, 0, NULL}\n};\n\n}  /* extern \"C\" */")
        open(pfad, "w", encoding="utf-8").write(rumpf + "\n")
        neue.append((pfad, ber))
        # Einheiten der Zieldatei (für einen weiteren Lauf): Lage über den Kopf der Einheit suchen
        zz = rumpf.split("\n")
        for t in teile[ber]:
            for u in t["einheiten"]:
                zusatz.append(dict(datei=pfad, name=u["name"], art=u["art"], bereich=u["ber"] or ber))
    for q in a.quellen:
        if q not in [p for p, _ in neue]: os.remove(q)
    # Bau-Tabelle
    tz = open("core/dateien.tsv", encoding="utf-8").read().split("\n"); kk = tz[0].split("\t")
    rows = [dict(zip(kk, l.split("\t"))) for l in tz[1:] if l]
    vorlage = next(r for r in rows if r["datei"] in a.quellen)
    plaetze = [r.get("platz", "") for r in rows if r["datei"] in a.quellen]
    rows = [r for r in rows if r["datei"] not in a.quellen and r["datei"] not in [p for p, _ in neue]]
    frei = sorted(int(x) for x in plaetze if x)
    hoch = max(int(r["platz"]) for r in rows if r["platz"]) if rows else 0
    for k, (p, b) in enumerate(neue):
        r = dict(vorlage); r["datei"] = p; r["bereich"] = b
        r["platz"] = str(frei[k] if k < len(frei) else hoch + 1 + k - len(frei))
        rows.append(r)
    if a.wirt == "Python":       # Übersetzungsfolge: _ext.cpp zuerst, dann Bereiche in der Folge
        py = sorted([r for r in rows if r["datei"].startswith("python/src/_ext") and r["datei"].endswith(".cpp")],
                    key=lambda r: (r["datei"] != "python/src/_ext.cpp",
                                   FOLGE.index(r["bereich"]) if r["bereich"] in FOLGE else 99, r["datei"]))
        for i, r in enumerate(py, 1): r["platz"] = str(i)
    rows.sort(key=lambda r: r["datei"])
    open("core/dateien.tsv", "w", encoding="utf-8").write("\t".join(kk) + "\n" + "".join("\t".join(r[c] for c in kk) + "\n" for r in rows))
    if a.wirt == "Python": tabellen_nachfuehren(a.quellen, neue)
    with open("register/umbenennung.tsv", "a", encoding="utf-8") as fh:
        for q in a.quellen:
            for p, b in neue:
                if any(t["quelle"] == q for t in teile[b]): fh.write(f"{q}\t{p}\t{a.schritt}\n")
        for q, h, p, neu in umben: fh.write(f"{q}::{h}\t{p}::{neu}\t{a.schritt} Hilfe umbenannt\n")
    os.makedirs(a.arbeit, exist_ok=True)
    with open(os.path.join(a.arbeit, "zusatz.tsv"), "w", encoding="utf-8") as fh:
        fh.write("datei\tname\tart\tanfang\tende\tbereich\n")
        for d in zusatz: fh.write(f"{d['datei']}\t{d['name']}\t{d['art']}\t0\t0\t{d['bereich']}\n")
    print({p: open(p, encoding="utf-8").read().count("\n") for p, _ in neue})
    print("umbenannt:", umben)


def tabellen_nachfuehren(quellen, neue):
    alt = {re.match(r"python/src/_ext_(\w+)\.cpp", q).group(1) for q in quellen}
    neu = sorted({b for _, b in neue}, key=FOLGE.index)
    # _ext_common.h: Deklarationen
    p = "python/src/_ext_common.h"; s = open(p, encoding="utf-8").read().split("\n")
    s = [l for l in s if not any(re.search(r"\bsimlev_ext_%s_methods\b" % x, l) for x in alt)
         and not any(re.search(r"\bsimlev_ext_%s_methods\b" % b.lower(), l) for b in neu)]
    i = max(k for k, l in enumerate(s) if re.search(r"simlev_ext_\w+_methods\[\]", l) or "Methodentabellen der Huellen" in l)
    s[i + 1:i + 1] = ['extern "C" PyMethodDef simlev_ext_%s_methods[];   /* _ext_%s.cpp */' % (b.lower(), b.lower()) for b in neu]
    # leere Kommentarzeilen ohne Deklaration darunter entfernen
    s = [l for k, l in enumerate(s) if not (re.match(r"/\* _ext_\w+\.cpp \(C\):", l) and not re.search(r"methods\[\]", s[k + 1]))]
    open(p, "w", encoding="utf-8").write("\n".join(s))
    # _ext.cpp: Tabellenliste
    p = "python/src/_ext.cpp"; s = open(p, encoding="utf-8").read().split("\n")
    a = next(k for k, l in enumerate(s) if "static PyMethodDef* const tables[]" in l)
    e = next(k for k in range(a, len(s)) if s[k].strip() == "};")
    eint = [l for l in s[a + 1:e] if not any(re.search(r"\bsimlev_ext_%s_methods\b" % x, l) for x in alt)]
    vorh = {re.search(r"simlev_ext_(\w+)_methods", l).group(1) for l in eint if "simlev_ext_" in l}
    for b in neu:
        if b.lower() not in vorh: eint.append("    simlev_ext_%s_methods,   /* _ext_%s.cpp */" % (b.lower(), b.lower()))
    def schl(l):
        m = re.search(r"simlev_ext_(\w+)_methods", l)
        x = m.group(1).upper() if m else ""
        return (0, FOLGE.index(x)) if x in FOLGE else (1, 0)
    eint.sort(key=schl)
    s[a + 1:e] = eint
    open(p, "w", encoding="utf-8").write("\n".join(s))


if __name__ == "__main__":
    main()

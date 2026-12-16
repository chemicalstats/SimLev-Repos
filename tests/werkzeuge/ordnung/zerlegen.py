#!/usr/bin/env python3
"""Zerlegeschritt einer Kerndatei nach Bereich (Schrittart cpp_zerlegen für .cpp, kopfkern_zerlegen bzw. kopfkern_umordnen für Kopfkerne): jede Einheit in den Teil
ihres Bereichs, in der Reihenfolge der Quelle; Kopfdateien mit den Deklarationen ebenso; Einbindungen und Bau-Tabelle
nachgeführt.

    zerlegen.py --repo <repo> --register <ordner> --datei core/<alt>.cpp --ziel BER=core/<neu>.cpp [...]
                [--kopf core/<alt>.h] [--schritt <Bezeichnung>] [--probe]

Einheiten und Bereiche aus <register>/einheiten.tsv (Rümpfe und Konstanten; Dateireste bilden den Rahmen). Zu einer
Einheit gehören die unmittelbar vorangehenden Kommentarzeilen und Zeilen, die weder Einheit noch Rahmen sind. Rahmen:
der Vorspann bis zur ersten Einheit (Einbindungen, Kopfkommentar) und die Blöcke `namespace … {`, `extern "C" {`
mit ihrem schließenden `}`; jeder Teil erhält den Vorspann und um seine Einheiten die Blöcke, in denen sie stehen.
Die Einbindung der alten Kopfdatei wird im eigenen Teil durch die eigene neue Kopfdatei ersetzt, an allen übrigen
Stellen (core, r/src, python/src, julia/deps/core) durch alle neuen Kopfdateien. Kopfdatei (--kopf): Deklarationen
der Funktionen eines Teils (mit ihrem Kommentar) in die neue Kopfdatei des Bereichs, übriger Text als Rahmen.
Bau-Tabelle: alte Zeilen ersetzt, neue Zeilen mit Schicht, Bauart, Zielspalten der alten und Platz in Folge.
register/umbenennung.tsv: je neuer Datei eine Zeile alt, neu, schritt. --probe schreibt nichts und zeigt die Teile.
Nur Standardbibliothek.
"""
import argparse, collections, os, re, subprocess, sys

sys.dont_write_bytecode = True
OEFFNER = re.compile(r'^\s*(?:namespace(?:\s+\w+)?\s*\{|extern\s+"C"\s*\{)\s*(?://.*|/\*.*\*/)?$')
SCHLIESSER = re.compile(r'^\s*\}\s*(?://.*|/\*.*\*/)?$')
KOMMENTAR = re.compile(r'^\s*(?://|/\*|\*)')


def lese_tsv(p):
    t = open(p, encoding="utf-8").read().split("\n"); k = t[0].split("\t")
    return k, [dict(zip(k, z.split("\t"))) for z in t[1:] if z]


def teile_cpp(zeilen, einheiten):
    """Zeilen in Vorspann und Abschnitte (bereich, rahmen, zeilen) zerlegen."""
    n = len(zeilen); besitz = [None] * n
    for e in einheiten:
        for i in range(int(e["anfang"]) - 1, int(e["ende"])): besitz[i] = e["bereich"]
    # struct/class-Blöcke (auch mit Methoden als Einheiten) bleiben ganz: Bereich der Mehrheit ihrer Einheiten
    i = 0
    while i < n:
        if re.match(r"^\s*(struct|class)\s+\w+[^;]*\{\s*$", zeilen[i]):
            tiefe, j = 0, i
            while j < n:
                tiefe += zeilen[j].count("{") - zeilen[j].count("}")
                if tiefe == 0 and j > i: break
                j += 1
            innen = collections.Counter(besitz[k] for k in range(i, j + 1) if besitz[k] is not None)
            if innen:
                b = innen.most_common(1)[0][0]
                if len(innen) > 1: KLASSEN.append((zeilen[i].strip(), dict(innen), b))
                for k in range(i, j + 1): besitz[k] = b
            i = j + 1; continue
        i += 1
    erste = min(i for i in range(n) if besitz[i] is not None)
    # Kommentare unmittelbar vor einer Einheit gehören zu ihr
    for i in range(n - 1, 0, -1):
        if besitz[i] is not None and besitz[i - 1] is None and i - 1 >= 0:
            j = i - 1
            while j >= 0 and besitz[j] is None and KOMMENTAR.match(zeilen[j]): besitz[j] = besitz[i]; j -= 1
    erste = min(i for i in range(n) if besitz[i] is not None)
    vorspann_ende = erste
    stapel, abschnitte, offen_bei = [], [], []
    i = 0
    while i < vorspann_ende:   # Öffner im Vorspann gehören zum Rahmen
        if OEFFNER.match(zeilen[i]): vorspann_ende = i; break
        i += 1
    vorspann = zeilen[:vorspann_ende]
    lose = []   # Zeilen ohne Besitz zwischen Einheiten: zur nächsten Einheit
    fortsetzung = False
    for i in range(vorspann_ende, n):
        z = zeilen[i]
        if besitz[i] is None and fortsetzung:
            abschnitte[-1][2].append(z); fortsetzung = z.rstrip().endswith("\\"); continue
        if besitz[i] is None and z.lstrip().startswith("#") and z.rstrip().endswith("\\"):
            fortsetzung = True
        if besitz[i] is None:
            if OEFFNER.match(z): stapel.append(z); continue
            if SCHLIESSER.match(z) and stapel and not lose_offen(lose): stapel.pop(); continue
            if z.lstrip().startswith("#") or re.match(r"^\s*typedef\b.*;\s*$", z):   # Präprozessor, einzeiliges typedef: Rahmen aller Teile
                abschnitte.append(["*", tuple(stapel), [z]]); continue
            lose.append(z); continue
        b = besitz[i]
        if abschnitte and abschnitte[-1][0] == b and abschnitte[-1][1] == tuple(stapel) and not lose and b != "*":
            abschnitte[-1][2].append(z)
        else:
            abschnitte.append([b, tuple(stapel), lose + [z]]); lose = []
    rest = lose   # Zeilen nach der letzten Einheit (außer schließenden Rahmen)
    return vorspann, abschnitte, rest


def lose_offen(lose):
    """True, wenn in den losen Zeilen ein eigener Block offen ist (dann gehört } dorthin)."""
    s = "\n".join(lose)
    return s.count("{") > s.count("}")


def schliesser_von(oeffner):
    return "}  // extern \"C\"" if "extern" in oeffner else "}  // namespace"


def baue(vorspann, abschnitte, rest, bereich, ersetze):
    out = [ersetze(z) for z in vorspann]
    ctx = ()
    for b, rahmen, zs in abschnitte:
        if b != bereich and b != "*": continue
        if rahmen != ctx:
            for o in reversed(ctx[len(gemein(ctx, rahmen)):]): out.append(schliesser_von(o))
            for o in rahmen[len(gemein(ctx, rahmen)):]: out.append(o)
            ctx = rahmen
        out.extend(zs)
    for o in reversed(ctx): out.append(schliesser_von(o))
    if rest and bereich == HAUPT[0]: out.extend(rest)
    while out and out[-1] == "": out.pop()
    return "\n".join(out) + "\n"


def gemein(a, b):
    k = 0
    while k < min(len(a), len(b)) and a[k] == b[k]: k += 1
    return a[:k]


HAUPT = [None]
FOLGE = ["IHO", "GKX", "GEL", "GPA", "GNU", "GFE", "GSP", "GLA", "GOP", "GKA", "GRE", "GZU", "GFM", "IPR", "IAU", "ILS",
         "KON", "IDX", "IND", "SIM", "AUS", "GMO", "GRX", "IRN", "BOO", "ABH", "REG", "POR", "TAK", "ENT", "PLA", "SZE",
         "UEB", "STU", "WRA", "DSH", "IGE", "IBA", "PRN"]
FOLGE_NR = lambda b: FOLGE.index(b) if b in FOLGE else len(FOLGE)
KLASSEN = []   # Klassen mit Einheiten verschiedener Bereiche (ganz zum Mehrheitsbereich)


def deklarationen(kopf_zeilen, namen):
    """Je Funktionsname die Zeilen ihrer Deklaration (mit vorangehendem Kommentar) in der Kopfdatei."""
    erg = {}
    for nm in namen:
        rx = re.compile(r"^[\w\s\*]*\b" + re.escape(nm) + r"\s*\(")
        for i, z in enumerate(kopf_zeilen):
            if rx.match(z) and not z.lstrip().startswith(("//", "/*", "*", "#")):
                j = i
                ohne_k = lambda s: re.sub(r"/\*.*?\*/|//.*$", "", s).rstrip()
                while not ohne_k(kopf_zeilen[j]).endswith(";"): j += 1
                a = i
                while a > 0 and KOMMENTAR.match(kopf_zeilen[a - 1]) and not kopf_zeilen[a - 1].lstrip().startswith("#"): a -= 1
                erg[nm] = (a, j); break
    return erg


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--repo", required=True); ap.add_argument("--register", required=True)
    ap.add_argument("--datei", required=True); ap.add_argument("--ziel", nargs="+", required=True)
    ap.add_argument("--kopf"); ap.add_argument("--schritt", default=""); ap.add_argument("--probe", action="store_true")
    ap.add_argument("--extern", nargs="*", default=[], help="static-Funktionen, die ein anderer Teil ruft: Bindungswechsel")
    ap.add_argument("--setze", nargs="*", default=[], help="NAME=BER: Bereich einer Einheit dieser Datei (wie register/natur.tsv)")
    ap.add_argument("--richtung", action="store_true", help="Einheiten, die ein Teil eines inneren Bereichs nennt, nach "
                    "innen ziehen (mehrere Fachbereiche: GNU), bis keine Nennung nach außen bleibt")
    ap.add_argument("--kopfklasse", nargs="*", default=[], help="NAME=BER: struct NAME (nur Inline-Methoden), die mehrere Teile "
                    "nutzen, in die Kopfdatei des Teils BER (in namespace {}, Bindung unverändert)")
    a = ap.parse_args(); repo = os.path.abspath(a.repo)
    ziele = dict(z.split("=", 1) for z in a.ziel)
    _, E = lese_tsv(os.path.join(a.register, "einheiten.tsv"))
    eh = [e for e in E if e["datei"] == a.datei and e["art"] != "dateirest"]
    for e in eh:
        if not e["bereich"]: e["bereich"] = "offen"   # Verteiler und offene Einheiten: Ziel "offen=..." (zuletzt eingebunden)
    setze = dict(s.split("=", 1) for s in a.setze)
    for e in eh:
        if e["name"] in setze: e["bereich"] = setze[e["name"]]
    fehlt = {e["bereich"] or "offen" for e in eh} - set(ziele)
    if fehlt: sys.exit(f"ohne Ziel: {', '.join(sorted(fehlt))}")
    zeilen = open(os.path.join(repo, a.datei), encoding="utf-8").read().split("\n")
    if zeilen and zeilen[-1] == "": zeilen = zeilen[:-1]
    if a.richtung:   # Fixpunkt: Nennung einer Einheit eines äußeren Bereichs -> Einheit nach innen
        kurzn = lambda e: re.split(r"::", e["name"].lstrip("#"))[-1]
        nach_name = collections.defaultdict(list)
        for e in eh: nach_name[kurzn(e)].append(e)
        woerter = {id(e): set(re.findall(r"[A-Za-z_]\w*", "\n".join(zeilen[int(e["anfang"]) - 1:int(e["ende"])]))) for e in eh}
        haupt_b = collections.Counter(e["bereich"] for e in eh).most_common(1)[0][0]
        pos = lambda b: (FOLGE_NR(b) if b != "offen" else 10 ** 6)
        bewegt = []
        while True:
            nenner = collections.defaultdict(set)
            for e in eh:
                for w in woerter[id(e)]:
                    for v in nach_name.get(w, []):
                        if v is not e: nenner[id(v)].add(e["bereich"])
            wechsel = []
            for v in eh:
                innen = {b for b in nenner[id(v)] if pos(b) < pos(v["bereich"])}
                if not innen: continue
                fach = {b for b in innen | {v["bereich"]} if b not in FOLGE[:16] and b != "offen"}
                ziel = min(innen, key=pos)
                if len({b for b in innen if b not in FOLGE[:16]}) > 1 or (len(fach) > 1 and ziel not in FOLGE[:16] and
                                                                          len({b for b in fach if pos(b) == pos(ziel)}) > 1):
                    ziel = "GNU" if pos("GNU") < pos(ziel) else ziel
                if ziel != v["bereich"]: wechsel.append((v, ziel, sorted(innen)))
            if not wechsel: break
            for v, ziel, innen in wechsel:
                bewegt.append((v["name"], v["bereich"], ziel, ",".join(innen))); v["bereich"] = ziel
        for n, b0, b1, inn in bewegt: print(f"Richtung: {n} {b0} -> {b1} (genannt von {inn})")
    vorspann, abschnitte, rest = teile_cpp(zeilen, eh)
    zaehl = collections.Counter(e["bereich"] for e in eh); HAUPT[0] = zaehl.most_common(1)[0][0]
    alt_kopf = os.path.basename(a.kopf) if a.kopf else None
    neu_kopf = {b: os.path.basename(p)[:-4] + ".h" for b, p in ziele.items()} if a.kopf else {}
    alt_cpp = os.path.basename(a.datei)
    def ersetze_fuer(b):
        def f(z):
            if alt_kopf and re.match(r'^\s*#\s*include\s+"' + re.escape(alt_kopf) + '"', z):
                return z.replace(alt_kopf, neu_kopf[b])
            z = re.sub(r"\b" + re.escape(alt_cpp) + r"\b", os.path.basename(ziele[b]), z)    # Kopfkommentar
            if alt_kopf: z = re.sub(r"\b" + re.escape(alt_kopf) + r"\b", neu_kopf[b], z)
            return z
        return f
    alle = collections.Counter(z for bb, _, zs in abschnitte if bb != "*" for z in zs)
    kopfklassen = collections.defaultdict(list)
    for kk in a.kopfklasse:
        nm, b = kk.split("=", 1)
        rx = re.compile(r"^\s*(?:struct\s+" + re.escape(nm) + r"\b[^;]*\{\s*$|(?:inline\s+|static\s+)?[\w:<>\*\s]+?\b" + re.escape(nm) + r"\s*\()")
        for ab in abschnitte:
            zs = ab[2]; k = next((i for i, z in enumerate(zs) if rx.match(z)), None)
            if k is None: continue
            a0 = k
            while a0 > 0 and KOMMENTAR.match(zs[a0 - 1]): a0 -= 1
            tiefe, e, offen = 0, k, False
            while True:
                tiefe += zs[e].count("{") - zs[e].count("}"); offen = offen or "{" in zs[e]
                if tiefe == 0 and offen: break
                e += 1
            block = list(zs[a0:e + 1])
            if not re.match(r"^\s*struct\b", zs[k]) and not re.match(r"^\s*inline\b", zs[k]):   # Funktion: inline in namespace {}
                block[k - a0] = re.sub(r"^(\s*)(?:static\s+)?", r"\1inline ", zs[k], count=1)
            kopfklassen[b].append(block); del zs[a0:e + 1]; break
        else: sys.exit(f"struct {nm} nicht gefunden")
    texte = {b: baue(vorspann, abschnitte, rest, b, ersetze_fuer(b)) for b in ziele}
    if a.datei.endswith(".h"):   # Kopfkern (kopfkern_zerlegen, kopfkern_umordnen): Hauptteil unter dem alten Namen, Teile vor seinen Einheiten eingebunden
        if ziele[HAUPT[0]] != a.datei: sys.exit(f"Kopfkern: der Hauptteil {HAUPT[0]} behält den Namen {a.datei}")
        guard = next((re.match(r"^#ifndef\s+(\w+)", z).group(1) for z in vorspann if re.match(r"^#ifndef\s+\w+", z)), None)
        innen = sorted((b for b in ziele if b != HAUPT[0]), key=lambda b: FOLGE_NR(b))
        aussen = [b for b in innen if FOLGE_NR(b) > FOLGE_NR(HAUPT[0])]   # nach dem Hauptteil eingebunden (vor dem #endif)
        innen_v = [b for b in innen if b not in aussen]
        for b in innen:
            g = os.path.basename(ziele[b]).replace(".", "_").upper()
            kopf_v = [z for z in vorspann if not z.lstrip().startswith("#") or
                      re.match(r'^\s*#\s*include\s*(<|"slc_)', z) or (guard and guard in z)]
            def aeusser(z):   # Einbindung einer Kopfdatei eines äußeren Bereichs (slc_<ber>_, slk_<ber>_) entfällt im inneren Teil
                m = re.match(r'^\s*#\s*include\s*"sl[ck]_([a-z]{3})_', z)
                return bool(m) and FOLGE_NR(m.group(1).upper()) > FOLGE_NR(b)
            kopf_v = [z for z in kopf_v if not aeusser(z)]
            kopf_v = [z.replace(guard, g) if guard else z for z in kopf_v]
            kopf_v = [re.sub(r"\b" + re.escape(os.path.basename(a.datei)) + r"\b", os.path.basename(ziele[b]), z) for z in kopf_v]
            teil = baue(kopf_v, [x for x in abschnitte if x[0] == b], [], b, lambda z: z)
            texte[b] = teil.rstrip("\n") + ("\n\n#endif" if guard else "") + "\n"
        einb = "".join(f'#include "{os.path.basename(ziele[b])}"\n' for b in innen_v)
        h = texte[HAUPT[0]]; k = max(h.rfind("\n#include", 0, len("\n".join(vorspann))), 0)
        k = h.index("\n", k + 1) + 1
        h = h[:k] + einb + h[k:]
        if aussen:
            e = h.rstrip("\n").rfind("#endif") if guard else len(h)
            h = h[:e] + "// Teile äußerer Bereiche (nach dem Hauptteil)\n" + "".join(f'#include "{os.path.basename(ziele[b])}"\n' for b in aussen) + "\n" + h[e:]
        texte[HAUPT[0]] = h
        # Hauptteil: Rahmenzeilen nur dort; Rest (#endif) nur dort (baue erledigt beides)
    # Bindungswechsel: static entfällt, Deklaration in die Kopfdatei des Teils (C++-Bindung, nach dem extern-"C"-Block);
    # Teile, die die Kopfdatei eines anderen Teils brauchen, binden alle neuen Kopfdateien ein
    wechsel = collections.defaultdict(list)
    for nm in a.extern:
        e = next(e for e in eh if re.split(r"::", e["name"])[-1] == nm and e["art"] == "rumpf")
        kopfz = zeilen[int(e["anfang"]) - 1]
        j = int(e["anfang"]) - 1; sig = []
        while True:
            sig.append(zeilen[j]);
            if ")" in zeilen[j]: break
            j += 1
        dekl = "\n".join(sig).replace("static ", "", 1).rstrip().rstrip("{").rstrip() + ";"
        texte[e["bereich"]] = texte[e["bereich"]].replace(kopfz, kopfz.replace("static ", "", 1), 1)
        wechsel[e["bereich"]].append(dekl)
    if alt_kopf:
        for b in ziele:
            eigen = f'#include "{neu_kopf[b]}"'
            andere = "\n".join(f'#include "{neu_kopf[x]}"' for x in sorted(ziele) if x != b)
            texte[b] = texte[b].replace(eigen, eigen + "\n" + andere, 1)
    # Gleichheit: Multimenge der Zeilen außerhalb des Rahmens
    neu = collections.Counter(z for b in ziele for bb, rr, zs in abschnitte if bb == b for z in zs) \
        + collections.Counter(re.sub(r"^(\s*)inline (?!.*\binline\b)", r"\1", z) if z not in alle else z for v in kopfklassen.values() for zs in v for z in zs)
    kopf_texte = {}
    if a.kopf:
        kz = open(os.path.join(repo, a.kopf), encoding="utf-8").read().split("\n")
        if kz and kz[-1] == "": kz = kz[:-1]
        nach_b = collections.defaultdict(list)
        for e in eh:
            if e["art"] == "rumpf": nach_b[e["bereich"]].append(re.split(r"::", e["name"])[-1])
        dekl = {b: deklarationen(kz, ns) for b, ns in nach_b.items()}
        belegt = {}
        for b, d in dekl.items():
            for nm, (s, t) in d.items():
                for i in range(s, t + 1): belegt[i] = b
        for e in E:   # Einheiten der Kopfdatei (Konstanten, Inline-Rümpfe) mit ihrem Kommentar
            if e["datei"] != a.kopf or e["art"] == "dateirest": continue
            s, t = int(e["anfang"]) - 1, int(e["ende"]) - 1
            while s > 0 and KOMMENTAR.match(kz[s - 1]) and (s - 1) not in belegt: s -= 1
            for i in range(s, t + 1): belegt[i] = e["bereich"] or HAUPT[0]
        # übrige Blöcke (Konstanten, Typen, Makros ohne Einheit): zum Hauptteil; Rahmen sind Kopfkommentar, Präprozessor,
        # extern "C" und leere Zeilen
        rahmen = lambda z: (not z.strip()) or z.lstrip().startswith("#") or z.strip() in ('extern "C" {', "}") \
            or bool(re.match(r"^\s*typedef\b.*;\s*$", z))   # einzeiliges typedef: in jeder neuen Kopfdatei (gleiche Typdefinition)
        i = 0
        while i < len(kz) and (KOMMENTAR.match(kz[i]) or not kz[i].strip()): i += 1   # Kopfkommentar
        for j in range(i, len(kz)):
            if j not in belegt and not rahmen(kz[j]): belegt[j] = HAUPT[0]
        fremd = {e["bereich"] for e in E if e["datei"] == a.kopf and e["art"] != "dateirest" and e["bereich"]} - set(ziele)
        if fremd: sys.exit(f"Kopfdatei mit Bereichen ohne Ziel: {', '.join(sorted(fremd))}")
        guard = re.compile(r"^#(ifndef|define)\s+(\w+)")
        for b in ziele:
            g = os.path.basename(ziele[b])[:-4].upper() + "_H"
            out = []
            for i, z in enumerate(kz):
                if i in belegt and belegt[i] != b: continue
                m = guard.match(z)
                if m and m.group(2) == os.path.basename(a.kopf)[:-2].upper() + "_H": z = f"#{m.group(1)} {g}"
                z = re.sub(r"\b" + re.escape(alt_kopf) + r"\b", neu_kopf[b], z)
                z = re.sub(r"\b" + re.escape(alt_cpp) + r"\b", os.path.basename(ziele[b]), z)
                out.append(z)
            txt = re.sub(r"\n{3,}", "\n\n", "\n".join(out)) + "\n"
            if kopfklassen.get(b):   # gemeinsame Hilfsstrukturen am Ende, in namespace {} (wie in der Quelle)
                sysinc = "".join(z + "\n" for z in vorspann if re.match(r"^\s*#\s*include\s*<", z) and z not in txt)
                blk = "\n#ifdef __cplusplus\n" + sysinc + "namespace {\n" + "\n".join("\n".join(zs) for zs in kopfklassen[b]) + "\n}  // namespace\n#endif\n"
                k = txt.rstrip("\n").rfind("#endif"); txt = txt[:k] + blk + "\n" + txt[k:]
            if wechsel.get(b):   # nach dem letzten "#ifdef __cplusplus / } / #endif"
                blk = "\n/* Bindungswechsel: im Teil definiert, von anderen Teilen gerufen (C++-Bindung) */\n" + "\n".join(wechsel[b]) + "\n"
                k = txt.rfind("#ifdef __cplusplus\n}\n#endif")
                k = txt.index("\n", txt.index("#endif", k)) + 1 if k >= 0 else txt.rfind("#endif")
                txt = txt[:k] + blk + txt[k:]
            kopf_texte[b] = txt
        ohne = [nm for b, ns in nach_b.items() for nm in ns if nm not in dekl[b]]
    if a.probe:
        for b in ziele: print(f"== {ziele[b]}: {sum(len(zs) for bb, _, zs in abschnitte if bb == b)} Zeilen Einheiten")
        print("Hauptteil (Rest der Datei):", HAUPT[0]); print("Rest:", rest)
        if a.kopf: print("Deklarationen nicht gefunden (static/intern):", " ".join(ohne))
        return 0
    leer = {b for b in ziele if not any(bb == b and any(z.strip() for z in zs) for bb, _, zs in abschnitte)}   # Teil nur mit Kopfdatei (Hilfen im Kopf)
    if leer and not a.kopf: sys.exit("Teil ohne Einheiten: " + ", ".join(sorted(leer)))
    for b, p in ziele.items():
        if b not in leer: open(os.path.join(repo, p), "w", encoding="utf-8").write(texte[b])
        if a.kopf: open(os.path.join(repo, p[:-4] + ".h"), "w", encoding="utf-8").write(kopf_texte[b])
    alt = [a.datei] + ([a.kopf] if a.kopf else [])
    for p in alt:
        if p.endswith(".h") and p == a.datei: continue   # Kopfkern: Hauptteil behält den Namen
        if os.path.basename(p) not in {os.path.basename(x) for x in ziele.values()}:
            os.remove(os.path.join(repo, p))
            for d in ("r/src", "python/src/core", "julia/deps/core"):   # Kopien (core/sync.py legt die neuen an)
                q = os.path.join(repo, d, os.path.basename(p))
                if os.path.isfile(q): os.remove(q)
    # Einbindungen anderswo
    verschiebe = {}   # Datei -> (Zeile der ersetzten Einbindung, zusätzliche Zeilen): Register nachführen
    if alt_kopf:
        alle_neu = sorted(set(neu_kopf.values()))
        for d in ("core", "r/src", "python/src", "python/src/core", "julia/deps/core"):
            for f in sorted(os.listdir(os.path.join(repo, d))):
                q = os.path.join(repo, d, f)
                if not os.path.isfile(q) or not f.endswith((".cpp", ".h", ".c")): continue
                if d != "core" and f in set(os.listdir(os.path.join(repo, "core"))) | {os.path.basename(x) for x in alt}: continue
                if d == "core" and (f in {os.path.basename(x) for x in ziele.values()} or f[:-2] + ".cpp" in {os.path.basename(x) for x in ziele.values()}): continue
                t = open(q, encoding="utf-8").read()
                rx = re.compile(r'^(\s*#\s*include\s+")(?:core/)?' + re.escape(alt_kopf) + r'"[^\n]*$', re.M)
                m = rx.search(t)
                if not m: continue
                praef = "core/" if '"core/' in m.group(0) else ""
                neu_z = "\n".join(f'{m.group(1)}{praef}{h}"' for h in alle_neu)
                zeile = t[:m.start()].count("\n") + 1
                t = rx.sub(lambda _: neu_z, t, count=1)
                open(q, "w", encoding="utf-8").write(t)
                verschiebe[os.path.relpath(q, repo)] = (zeile, len(alle_neu) - 1)
    # Bau-Tabelle
    tab_p = os.path.join(repo, "core", "dateien.tsv"); kopf_t, tab = lese_tsv(tab_p)
    ersatz = []
    for p in alt:
        z0 = next(z for z in tab if z["datei"] == p)
        for b in ziele:
            if p.endswith(".cpp") and b in leer: continue
            nz = dict(z0); nz["datei"] = ziele[b] if (p.endswith(".cpp") or p == a.datei) else ziele[b][:-4] + ".h"; nz["bereich"] = b
            if not p.endswith(".cpp") and b in leer: nz["bauart"] = "kopf"
            ersatz.append((p, nz))
    neu_tab = []
    for z in tab:
        if z["datei"] in alt:
            neu_tab.extend(nz for q, nz in ersatz if q == z["datei"])
        else: neu_tab.append(z)
    # Platz: Folge erhalten, neue Teile hinter dem alten Platz, dann durchzählen je Art (Makevars-Regeln)
    mv = [z for z in neu_tab if z["platz"] and (z["datei"].endswith(".cpp") and (z["datei"].startswith("r/src/") or z["ziel_r"] == "1"))]
    for i, z in enumerate(sorted(mv, key=lambda z: (int(z["platz"]), neu_tab.index(z)))): z["platz"] = str(i + 1)
    neu_tab.sort(key=lambda z: z["datei"])
    with open(tab_p, "w", encoding="utf-8") as fh:
        fh.write("\t".join(kopf_t) + "\n")
        for z in neu_tab: fh.write("\t".join(z[k] for k in kopf_t) + "\n")
    if verschiebe:   # Zeilen der Einheiten in Dateien mit geänderter Einbindung verschieben (bis zum Neuaufbau des Registers)
        ep = os.path.join(a.register, "einheiten.tsv"); kopf_e, ee = lese_tsv(ep)
        for e in ee:
            v = verschiebe.get(e["datei"])
            if v and e["anfang"] != "0" and int(e["anfang"]) > v[0]:
                e["anfang"] = str(int(e["anfang"]) + v[1]); e["ende"] = str(int(e["ende"]) + v[1])
        with open(ep, "w", encoding="utf-8") as fh:
            fh.write("\t".join(kopf_e) + "\n")
            for e in ee: fh.write("\t".join(e.get(k, "") for k in kopf_e) + "\n")
    um = os.path.join(repo, "register", "umbenennung.tsv")
    if not os.path.exists(um): open(um, "w", encoding="utf-8").write("alt\tneu\tschritt\n")
    with open(um, "a", encoding="utf-8") as fh:
        for p in alt:
            for b in ziele:
                if p.endswith(".cpp") and b in leer: continue
                fh.write(f"{p}\t{ziele[b] if (p.endswith('.cpp') or p == a.datei) else ziele[b][:-4] + '.h'}\t{a.schritt}\n")
    for k in KLASSEN: print("Klasse ganz zu", k[2], ":", k[0], k[1])
    print(f"{a.datei}: {len(ziele)} Teile; Einheitenzeilen gleich: {alle == neu}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

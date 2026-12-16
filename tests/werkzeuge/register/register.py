#!/usr/bin/env python3
"""tests/werkzeuge/register/register.py – Funktionsregister (register/funktionen.tsv), Grenzen und Schwellen
(register/grenzen.tsv) und Gleichstandsregeln (register/gleichstand.tsv), Kernvertrag Regeln 7 bis 10.

    python3 tests/werkzeuge/register/register.py [<repo>] [--check] [--register ORDNER] [--abweichungen DATEI]

Ohne --check: erzeugt funktionen.tsv neu (Handspalten quelle, massstab, status, seit 1.7.1 experimentell bleiben je
Name erhalten), führt in
grenzen.tsv die erzeugten Spalten nach und ergänzt Konstanten aus den Schwellenblöcken der Kerndateien, die noch keine
Zeile haben (neue Kennung X…, begruendung offen), und führt in gleichstand.tsv die Zeilennummern nach.

grenzen.tsv kennt zwei Arten von Zeilen:
  Konstante   name gesetzt: eine Zeile je benannter Konstante (``#define NAME …``, ``constexpr … NAME = …``,
              ``static const … NAME[…] = …``) in datei; der Name wird aus der Definitionszeile gelesen. Erzeugt:
              zeile und ausdruck (Definition), wert, funktion (Funktionen mit Fundstellen, durch Komma getrennt),
              fundstellen (Zahl der Verwendungen in der Datei, Makrorümpfe eingeschlossen).
  Fundstelle  name leer (Rundungen, bereich Rundung, und Grenzen ohne eigene Konstante): Schlüssel datei + funktion
              + ausdruck + wert, zeile wird nachgeführt.
Schwellenblock: die Zeilen nach dem Kommentar ``/* Benannte Schwellen und Verfahrensparameter
(register/grenzen.tsv) */`` bis zur nächsten Leerzeile; jede dort definierte Konstante braucht eine Zeile.
gleichstand.tsv: Schlüssel datei + funktion + ausdruck, zeile wird nachgeführt.

Mit --check: nichts schreiben, Unterschiede melden, Rückgabewert 1 bei fehlenden, veralteten oder geänderten Zeilen.
--abweichungen schreibt die Unterschiede der Signaturen zwischen den Sprachen (Markdown). Nur Standardbibliothek; liest
den Quelltext über tests/werkzeuge/kernkarte/kernkarte.py.
"""
import argparse
import collections
import csv
import glob
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "kernkarte"))
import kernkarte as KK  # noqa: E402

LANGS = ("R", "Python", "Julia")
KURZ = {"R": "r", "Python": "py", "Julia": "jl"}
F_GEN = ["name", "sprachen", "datei_r", "datei_py", "datei_jl", "args_r", "args_py", "args_jl", "meldungen",
         "hilfe_r", "hilfe_py", "hilfe_jl", "n_kern", "kern"]
F_HAND = ["quelle", "massstab", "status", "experimentell"]
G_COLS = ["id", "datei", "funktion", "zeile", "ausdruck", "wert", "bereich", "name", "benannt", "fundstellen", "quelle",
          "begruendung"]
G_GEN = ["funktion", "zeile", "ausdruck", "wert", "fundstellen"]
GS_COLS = ["id", "datei", "funktion", "zeile", "art", "auswahl", "regel", "toleranz", "quelle", "ausdruck"]
BLOCK_KOPF = "/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */"
DEF_DEFINE = re.compile(r"^\s*#\s*define\s+([A-Za-z_]\w*)\s+(.*?)\s*(?:/\*.*\*/|//.*)?$")
DEF_CONST = re.compile(r"^\s*(?:static\s+)?(?:constexpr|const)\s+(?:[\w:]+\s+)*?([A-Za-z_]\w*)\s*((?:\[[^\]]*\])*)\s*="
                       r"\s*([^;{]*[^;{\s]|\{)")
csv.field_size_limit(1 << 30)


# ----------------------------------------------------------------------------------------------------------------------
# Funktionen

def meldungs_schluessel(root):
    keys = set()
    with open(os.path.join(root, "core", "meldungen.tsv"), encoding="utf-8") as fh:
        for ln in fh:
            if ln.startswith("#") or not ln.strip():
                continue
            t = ln.rstrip("\n").split("\t")
            if len(t) >= 2 and t[0] == "eingabe":
                keys.add(t[1])
    return keys


_MELD = re.compile(r"\b(?:[\w.]*chk_\w+|[\w.]*_stop|[\w.]*_warn\w*|_chk\w*|[\w.]*_meld\w*|[\w.]*pruefen\w*|"
                   r"[\w.]*_fehler\w*)\s*\(\s*[\"']([\w.]+)[\"']")


def sig_text(L, sig):
    if sig is None:
        return ""
    out, kwseen = [], False
    for art, nm, dv in sig:
        if L == "Julia" and art == "keyword" and not kwseen:
            kwseen = True
            out.append(";")
        if L == "Python" and art == "keyword" and not kwseen and not any(a == "dots" and n.startswith("*") and
                                                                           not n.startswith("**") for a, n, _ in sig):
            kwseen = True
            out.append("*")
        if art == "dots":
            out.append(nm if L != "Julia" else nm + "...")
        else:
            out.append(nm if dv is None else "%s=%s" % (nm, dv))
    s = ", ".join(out)
    return s.replace("; ,", ";").replace(", ;,", ";").replace(", ;", ";")


_EQ = [(r"^(?:NULL|None|nothing)$", "NULL"), (r"^(?:TRUE|True|true)$", "TRUE"), (r"^(?:FALSE|False|false)$", "FALSE"),
       (r"^(?:Inf|math\.inf|np\.inf|float\(['\"]inf['\"]\)|_INF)$", "Inf"),
       (r"^-(?:Inf|math\.inf|np\.inf|float\(['\"]inf['\"]\)|_INF)$", "-Inf"),
       (r"^(?:NA|NA_real_|NA_REAL|_NA|missing|NaN|nan|math\.nan|np\.nan)$", "NA")]


def norm_default(v):
    if v is None:
        return None
    v = v.strip()
    if v in ("_MISSING", "_MISSING_ARG", "_NOARG"):
        return None
    for rx, rep in _EQ:
        if re.match(rx, v):
            return rep
    m = re.fullmatch(r"[\"'](.*)[\"']", v)
    if m:
        return '"%s"' % m.group(1)
    try:
        return repr(float(v.rstrip("L")))
    except ValueError:
        pass
    m = re.fullmatch(r"(c|list|tuple)?\s*[\(\[](.*)[\)\]]", v, re.S)
    if m and (m.group(1) or v[0] in "(["):
        return "[" + ",".join(str(norm_default(p)) for p, _ in KK.split_top(m.group(2)) if p.strip()) + "]"
    return v


def arg_names(L, sig):
    if not sig:
        return []
    out = []
    for art, nm, dv in sig:
        if art == "dots":
            continue
        if L == "Julia" and nm.endswith("_pos"):
            continue
        out.append(nm.rstrip("_") if L in ("Python", "Julia") and nm.endswith("_") and nm[:-1] else nm)
    return out


def r_hilfe(root):
    out = {}
    for f in sorted(glob.glob(os.path.join(root, "r", "man", "*.Rd"))):
        rel = os.path.relpath(f, root)
        for m in re.finditer(r"\\alias\{([^}]*)\}", KK.read(f)):
            out.setdefault(m.group(1).replace("\\%", "%"), rel)
    return out


def funktionen(K, root):
    keys = meldungs_schluessel(root)
    rh = r_hilfe(root)
    direct = {L: {} for L in LANGS}
    for L in LANGS:
        G = K.G[L]
        for k, raw in G.raw.items():
            direct[L][k] = {m.group(1) for m in _MELD.finditer(raw) if m.group(1) in keys}
    names = sorted(set().union(*[set(K.G[L].exports) for L in LANGS]))
    rows, abw = [], []
    for nm in names:
        r = {c: "" for c in F_GEN}
        r["name"] = nm
        spr, mel, kern, sigs = [], set(), set(), {}
        for L in LANGS:
            G = K.G[L]
            if nm not in G.exports:
                continue
            spr.append(L)
            ks = sorted(G.export_keys.get(nm, ()))
            r["datei_" + KURZ[L]] = ",".join("%s:%d" % (G.nodes[k]["datei"], G.nodes[k]["zeile"]) for k in ks)
            sg = None
            for k in ks:
                if G.sig.get(k) is not None:
                    sg = G.sig[k]
                    break
            sigs[L] = sg
            r["args_" + KURZ[L]] = sig_text(L, sg)
            for k in ks:
                for g in G.closure(k):
                    mel |= direct[L].get(g, set())
                kern |= {x[1] for x in K.reach_core(L, k)}
            if L == "R":
                r["hilfe_r"] = rh.get(nm, "")
            else:
                d = [(G.docdatei.get(k, G.nodes[k]["datei"]), G.doc.get(k)) for k in ks if G.doc.get(k)]
                r["hilfe_" + KURZ[L]] = ",".join("%s:%d" % x for x in d)
        r["sprachen"] = ",".join(spr)
        r["meldungen"] = ",".join(sorted(mel))
        r["n_kern"] = str(len(kern))
        r["kern"] = ",".join(sorted(kern))
        rows.append(r)
        # Signaturen vergleichen
        have = {L: s for L, s in sigs.items() if s is not None}
        if "Julia" in have:      # Julia: Schlüsselwort mit Standard <name>_pos übernimmt den Standard des Positionsarguments
            pos = {n2: d for art, n2, d in have["Julia"] if n2.endswith("_pos")}
            have["Julia"] = [(art, n2, pos.get(d, d) if d in pos else d) for art, n2, d in have["Julia"]]
        if len(have) >= 2:
            ref_names = {L: arg_names(L, s) for L, s in have.items()}
            alln = []
            for L in LANGS:
                for a in ref_names.get(L, []):
                    if a not in alln:
                        alln.append(a)
            for a in alln:
                fehlt = [L for L in have if a not in ref_names[L]]
                if fehlt:
                    abw.append((nm, a, "fehlt in " + ",".join(fehlt), ""))
                    continue
                dv = {}
                for L, s in have.items():
                    for art, n2, d in s:
                        n2c = n2.rstrip("_") if L != "R" and n2.endswith("_") and n2[:-1] else n2
                        if n2c == a and art != "dots":
                            dv[L] = d
                            break
                nd = {L: norm_default(d) for L, d in dv.items()}
                if len(set(nd.values())) > 1:
                    abw.append((nm, a, "Standardwert", "; ".join("%s %s" % (L, "(ohne)" if dv[L] is None else dv[L])
                                                                 for L in LANGS if L in dv)))
    return rows, abw


# ----------------------------------------------------------------------------------------------------------------------
# Grenzen

def core_lines(root, datei, cache):
    if datei in cache:
        return cache[datei]
    path = os.path.join(root, datei)
    if not os.path.exists(path):
        cache[datei] = None
        return None
    raw = KK.read(path)
    st = KK.c_strip(raw)
    KK.start_name_pos.clear()
    defs = KK.c_functions(st)
    rl, sl = raw.split("\n"), st.split("\n")
    L = KK.Lines(st)
    owner = [""] * (len(sl) + 2)
    for name, zeile, b0, b1 in defs:
        z1 = L.line(b1)
        for z in range(zeile, min(z1, len(sl)) + 1):
            owner[z] = name
    norm = []
    for i, s in enumerate(sl):
        if not s.strip() and rl[i].lstrip().startswith("#"):
            t = re.sub(r"//.*$|/\*.*?\*/", "", rl[i])
        else:
            t = s
        norm.append(" ".join(t.split()))
    cache[datei] = (rl, norm, owner)
    return cache[datei]


def definitionen(root, datei, cache):
    """Benannte Konstanten einer Kerndatei: name -> (zeile, wert, im_block); dazu Fundstellen und Funktionen."""
    key = ("def", datei)
    if key in cache:
        return cache[key]
    cl = core_lines(root, datei, cache)
    if cl is None:
        cache[key] = None
        return None
    rl, norm, owner = cl
    defs, block = {}, False
    for i, ln in enumerate(rl, 1):
        t = ln.strip()
        if t == BLOCK_KOPF:
            block = True
            continue
        if block and not t:
            block = False
        m = DEF_DEFINE.match(ln)
        if m and "(" not in m.group(1):
            wert = m.group(2)
        else:
            m = DEF_CONST.match(re.sub(r"//.*$|/\*.*?\*/", "", ln))
            wert = (m.group(3) if m.group(3) != "{" else "{…}") if m else None
        if not m:
            continue
        name = m.group(1)
        if name not in defs:
            defs[name] = (i, " ".join(wert.split()), block)
    use = {}
    for name, (z0, w, b) in defs.items():
        rx = re.compile(r"(?<![\w.])%s(?!\w)" % re.escape(name))
        n, fns = 0, set()
        for i, t in enumerate(norm, 1):
            if i == z0:
                continue
            if rl[i - 1].lstrip().startswith("#"):   # Präprozessor: nur Makrorümpfe zählen (#define … Rumpf)
                t = re.sub(r"//.*$|/\*.*?\*/", "", rl[i - 1])
                if not re.match(r"\s*#\s*define\b", t):
                    continue
            k = len(rx.findall(t))
            if k:
                n += k
                if owner[i]:
                    fns.add(owner[i])
        use[name] = (n, ",".join(sorted(fns)))
    cache[key] = (defs, use)
    return cache[key]


def grenzen_finden(root, rows, fehler):
    """Erzeugte Spalten je Zeile nachführen; neue Blockkonstanten ohne Zeile anhängen."""
    cache, out = {}, []
    bekannt = collections.defaultdict(set)
    for r in rows:
        r = dict(r)
        for c in G_COLS:
            r.setdefault(c, "")
        cl = core_lines(root, r["datei"], cache)
        if cl is None:
            fehler.append("grenzen.tsv: %s Datei fehlt (%s)" % (r["id"], r["datei"]))
            out.append(r)
            continue
        rl, norm, owner = cl
        if r["name"]:
            defs, use = definitionen(root, r["datei"], cache)
            bekannt[r["datei"]].add(r["name"])
            if r["name"] not in defs:
                fehler.append("grenzen.tsv: %s Konstante %s nicht in %s" % (r["id"], r["name"], r["datei"]))
                out.append(r)
                continue
            z, w, b = defs[r["name"]]
            n, fns = use[r["name"]]
            neu = {"zeile": str(z), "ausdruck": norm[z - 1] or " ".join(re.sub(r"//.*$|/\*.*?\*/", "", rl[z - 1]).split()),
                   "wert": w, "funktion": fns, "fundstellen": str(n)}
        else:
            cand = [i + 1 for i, t in enumerate(norm) if t == r["ausdruck"] and owner[i + 1] == r["funktion"]]
            if not cand:
                fehler.append("grenzen.tsv: %s nicht im Code gefunden (%s, %s: %s)" % (r["id"], r["datei"], r["funktion"],
                                                                                     r["ausdruck"][:60]))
                out.append(r)
                continue
            z0 = int(r["zeile"]) if r["zeile"].isdigit() else 0
            neu = {"zeile": str(min(cand, key=lambda z: abs(z - z0)))}
        diff = [c for c in neu if r.get(c, "") != neu[c]]
        if diff:
            fehler.append("grenzen.tsv: %s veraltet (%s)" % (r["id"], ", ".join(diff)))
            r.update(neu)
        out.append(r)
    # Blockkonstanten ohne Zeile
    nr = max([int(r["id"][1:]) for r in rows if r["id"][:1] == "X" and r["id"][1:].isdigit()] or [0])
    for datei in sorted({os.path.relpath(p, root) for p in glob.glob(os.path.join(root, "core", "*"))
                         if p.endswith((".h", ".cpp"))}):
        d = definitionen(root, datei, cache)
        if not d:
            continue
        defs, use = d
        for name, (z, w, b) in sorted(defs.items(), key=lambda x: x[1][0]):
            if not b or name in bekannt[datei]:
                continue
            nr += 1
            rl, norm, owner = core_lines(root, datei, cache)
            fehler.append("grenzen.tsv: Konstante ohne Zeile: %s %s" % (datei, name))
            out.append({"id": "X%03d" % nr, "datei": datei, "funktion": use[name][1], "zeile": str(z),
                        "ausdruck": norm[z - 1], "wert": w, "bereich": "Kern", "name": name, "benannt": "ja",
                        "fundstellen": str(use[name][0]), "quelle": "", "begruendung": "offen"})
    return out


def gleichstand_finden(root, rows, fehler):
    cache, out = {}, []
    for r in rows:
        r = dict(r)
        cl = core_lines(root, r["datei"], cache)
        if cl is None:
            fehler.append("gleichstand.tsv: %s Datei fehlt (%s)" % (r["id"], r["datei"]))
            out.append(r)
            continue
        rl, norm, owner = cl
        cand = [i + 1 for i, t in enumerate(norm) if t == r["ausdruck"] and owner[i + 1] == r["funktion"]]
        if not cand:
            fehler.append("gleichstand.tsv: %s nicht im Code gefunden (%s, %s: %s)" % (r["id"], r["datei"], r["funktion"],
                                                                                   r["ausdruck"][:60]))
        else:
            z0 = int(r["zeile"]) if r["zeile"].isdigit() else 0
            z = str(min(cand, key=lambda z: abs(z - z0)))
            if z != r["zeile"]:
                fehler.append("gleichstand.tsv: %s Zeile %s -> %s" % (r["id"], r["zeile"], z))
                r["zeile"] = z
        out.append(r)
    return out


# ----------------------------------------------------------------------------------------------------------------------

def lies_tsv(path):
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh, delimiter="\t", quoting=csv.QUOTE_NONE))


def schreib_tsv(path, cols, rows):
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\t".join(cols) + "\n")
        for r in rows:
            fh.write("\t".join(str(r.get(c, "")).replace("\t", " ").replace("\n", " ") for c in cols) + "\n")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("repo", nargs="?", default=os.path.abspath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--register", help="Ordner der Registerdateien (Standard <repo>/register)")
    ap.add_argument("--abweichungen", help="Signaturabweichungen als Markdown schreiben")
    a = ap.parse_args(argv)
    t0 = time.time()
    root = os.path.abspath(a.repo)
    reg = os.path.abspath(a.register or os.path.join(root, "register"))
    K = KK.Karte(root)
    rows, abw = funktionen(K, root)
    fehler = []
    # funktionen.tsv
    fpath = os.path.join(reg, "funktionen.tsv")
    alt = lies_tsv(fpath)
    altd = {r["name"]: r for r in (alt or [])}
    for r in rows:
        h = altd.get(r["name"])
        for c in F_HAND:
            r[c] = h.get(c, "") if h else ("offen" if c == "status" else "")
    if a.check:
        if alt is None:
            fehler.append("funktionen.tsv fehlt")
        else:
            neu = {r["name"] for r in rows}
            for nm in sorted(neu - set(altd)):
                fehler.append("funktionen.tsv: Export ohne Zeile: %s" % nm)
            for nm in sorted(set(altd) - neu):
                fehler.append("funktionen.tsv: Zeile ohne Export: %s" % nm)
            for r in rows:
                h = altd.get(r["name"])
                if h:
                    diff = [c for c in F_GEN if (h.get(c) or "") != r[c]]
                    if diff:
                        fehler.append("funktionen.tsv: %s veraltet (%s)" % (r["name"], ", ".join(diff)))
    # grenzen.tsv, gleichstand.tsv
    gpath = os.path.join(reg, "grenzen.tsv")
    galt = lies_tsv(gpath)
    if galt is None:
        fehler.append("grenzen.tsv fehlt")
        gneu = []
    else:
        gneu = grenzen_finden(root, galt, fehler)
        for i, n in collections.Counter(r["id"] for r in gneu).items():
            if n > 1:
                fehler.append("grenzen.tsv: Kennung %s %d-mal" % (i, n))
    spath = os.path.join(reg, "gleichstand.tsv")
    salt = lies_tsv(spath)
    if salt is None:
        fehler.append("gleichstand.tsv fehlt")
        sneu = []
    else:
        sneu = gleichstand_finden(root, salt, fehler)
        for i, n in collections.Counter(r["id"] for r in sneu).items():
            if n > 1:
                fehler.append("gleichstand.tsv: Kennung %s %d-mal" % (i, n))
    if not a.check:
        os.makedirs(reg, exist_ok=True)
        schreib_tsv(fpath, F_GEN + F_HAND, rows)
        if galt is not None:
            schreib_tsv(gpath, G_COLS, gneu)
        if salt is not None:
            schreib_tsv(spath, GS_COLS, sneu)
    if a.abweichungen:
        with open(a.abweichungen, "w", encoding="utf-8", newline="\n") as fh:
            fh.write("# Signaturen: Abweichungen zwischen den Sprachen (register.py)\n\n")
            fh.write("Standardwerte nach Angleichung von NULL/None/nothing, TRUE/True/true, Inf, NA, Zahlen und "
                     "Zeichenketten verglichen; Namen ohne nachgestellten Unterstrich, Julia-Hilfsparameter *_pos und "
                     "... ausgenommen.\n\n| Export | Argument | Art | Werte |\n|---|---|---|---|\n")
            for nm, arg, art, w in abw:
                fh.write("| %s | %s | %s | %s |\n" % (nm, arg, art, w.replace("|", "\\|")))
    n_spr = collections.Counter(len(r["sprachen"].split(",")) for r in rows)
    print("register: %d Exporte (in 3 Sprachen %d, in 2 %d, in 1 %d), Signaturabweichungen %d (Exporte %d), "
          "grenzen %d Zeilen, gleichstand %d Zeilen; %.1f s" % (len(rows), n_spr[3], n_spr[2], n_spr[1], len(abw),
                                                             len({x[0] for x in abw}), len(gneu), len(sneu),
                                                             time.time() - t0))
    for f in fehler[:200]:
        print("  " + f)
    if len(fehler) > 200:
        print("  … %d weitere" % (len(fehler) - 200))
    if a.check:
        print("register --check: %d Befunde" % len(fehler))
        return 1 if fehler else 0
    return 0


if __name__ == "__main__":
    sys.exit(main())

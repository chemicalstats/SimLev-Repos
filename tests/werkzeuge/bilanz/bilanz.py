#!/usr/bin/env python3
"""Änderungsbilanz (Schicht 0 des Prüfnetzes): jede Änderung von Ergebnissen gegen den zuletzt abgenommenen Stand,
geprüft gegen eine vorher geschriebene Erwartung (welche Funktionen, welche Felder, welche Größenordnung).

    tests/werkzeuge/bilanz/bilanz.py einfrieren NAME [--modus quick|voll] [--jobs N] [--zufall ORDNER] [--aus ABBILD]
    tests/werkzeuge/bilanz/bilanz.py liste
    tests/werkzeuge/bilanz/bilanz.py pruefen NAME [--erwartung TSV] [--out ORDNER] [--jobs N] [--abbild ABBILD]
                                     [--nur MUSTER ...]

  einfrieren  Abbild des aktuellen Stands (``abbild.py``: Python-Paket dieses Repos, Fallmenge dort beschrieben) nach
              ``<REF>/NAME/`` (gzip; REF = ``$SIMLEV_BILANZ_REF`` bzw. ``/home/claude/bilanz_ref``). Eine vorhandene
              Referenz wird nicht überschrieben. ``--aus ABBILD``: ein schon gerechnetes Abbild (z. B. ``OUT/abbild``
              eines Prüflaufs) übernehmen statt neu zu rechnen.
  liste       vorhandene Referenzen mit Modus, Quellen (Katalog + Zufallsfamilien), Fällen, Größe, Datum, Fassung,
              Repo und Zufallsreferenz.
  pruefen     neuer Lauf des aktuellen Stands (Modus und Zufallsreferenz wie die Referenz NAME; Zeitgrenze je Fall aus
              deren Dauer) und Vergleich je Fall und Blatt. ``--abbild ABBILD`` vergleicht ein vorhandenes Abbild ohne
              neuen Lauf. ``--nur``: nur diese Bereiche (``*`` als Platzhalter, z. B. ``fuzz/*``). ``--out``: Ablage
              von ``bericht.txt``, ``abweichungen.tsv``, ``verstoesse.tsv`` und dem neuen Abbild (``abbild/``); ohne
              ``--out`` nur Konsole (Abbild in einem Werkzeug-Temp-Ordner, danach gelöscht).

Klassen je Blatt (Referenz a, neu b), aufsteigend:
  gleich    bitgleich (Texte zeichengleich, Listen gleich).
  stellen   Zahlen mit |a−b| <= 1e-12·max(1,|a|,|b|) an jeder Stelle (auch nur −0/+0 oder andere NaN-Bits).
  sichtbar  Zahlen darüber.
  diskret   ganzzahlig (Typ int, Datum, oder beide Felder ganz aus ganzen Zahlen), logisch, Text (Druck, Ausgabe,
            Warnung, Meldung; Spalte art ``text_zahlen``, wenn sich nur Zahlen im Text unterscheiden), Zeichen
            (Auswahl, Namen), Fehlwertmuster (NA, NaN, ±Inf an anderen Stellen), Länge, Typ, fehlendes Blatt,
            Fehler <-> Ergebnis (ein Blatt ``result``), neuer oder entfallener Fall (Feld ``@fall``).
Texte der Blätter error, warnings, output, stderr, print und result@werkzeug werden nach der Regel von
``abbild.bereinigen`` verglichen (ohne Repo-Ort beider Abbilder laut meta.json, ohne Zeilennummern), damit ältere
Referenzen und Abbilder aus einem anderen Repo passen. Fehler in der Referenz und Ergebnis im neuen Stand (oder
umgekehrt) ergeben ein Blatt ``result`` der Klasse diskret; der Vergleich bricht dabei nicht ab.
  max_rel = größtes |a−b|/max(1,|a|,|b|) über die endlichen Stellen.

Erwartung (TSV, UTF-8; ``#``-Zeilen und Leerzeilen zählen nicht; Kopfzeile ``bereich funktion feld klasse max_rel``,
durch Tabulator getrennt; ``max_rel`` darf leer sein):
  bereich   Muster des Bereichs, z. B. ``fuzz/pf``, ``gleichlauf/*``, ``*`` (``*`` = beliebige Zeichen, sonst wörtlich)
  funktion  Muster der Funktion; trifft, wenn es auf eine der Funktionen des Blatts passt (Funktionen = aufgerufene
            SimLev-Funktionen des Falls bzw. Teils, ohne erkannte Funktion ``(<modul>)``), ``*`` trifft immer
  feld      Muster des Blattpfads, z. B. ``result$weights*``, ``print``, ``warnings``, ``error``, ``result``, ``@fall``
  klasse    höchste erlaubte Klasse: gleich, stellen, sichtbar oder diskret
  max_rel   höchste erlaubte relative Abweichung (nur für stellen/sichtbar), leer = ohne Grenze
Ein abweichendes Blatt liegt in der Erwartung, wenn eine Zeile auf Bereich, Funktion und Feld passt, seine Klasse
nicht über ``klasse`` liegt und (falls angegeben) max_rel nicht über ``max_rel``. Ergebnis ``OK``, wenn kein Blatt
außerhalb liegt, sonst ``VERSTOSS`` mit Liste. Ohne bzw. mit leerer Erwartung muss alles ``gleich`` sein. Zeilen, die
nichts trafen, nennt der Bericht (Hinweis, kein Verstoß).

Ende 0 bei OK, 1 bei VERSTOSS, 2 bei einem Fehler des Werkzeugs. ``--jobs N`` (Standard 2): Quellen gleichzeitig.
Python 3.10 oder neuer, nur Standardbibliothek (die Arbeiter von abbild.py brauchen numpy, pandas und simlev).
"""
from __future__ import annotations

import argparse
import base64
import gzip
import json
import math
import os
import re
import shutil
import struct
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import abbild as AB  # noqa: E402

REF_STANDARD = os.environ.get("SIMLEV_BILANZ_REF", "/home/claude/bilanz_ref")
KLASSEN = ("gleich", "stellen", "sichtbar", "diskret")
RANG = {k: i for i, k in enumerate(KLASSEN)}
TOL = 1e-12
ZAHL_RX = re.compile(r"[-+]?(?:\d+(?:[.,]\d+)*(?:[eE][-+]?\d+)?|Inf|NaN|NA)")


# ── Blätter vergleichen ───────────────────────────────────────────────────

def _f64(b64):
    raw = base64.b64decode(b64)
    n = len(raw) // 8
    return struct.unpack("<%dd" % n, raw), struct.unpack("<%dQ" % n, raw)


def _hexzahl(x, bits):
    if x != x:
        return "NA" if (bits & 0xFFFFFFFF) == 1954 else "NaN"
    return float.hex(x)


def _kurz(v, n=80):
    s = v if isinstance(v, str) else json.dumps(v, ensure_ascii=False)
    s = s.replace("\t", " ").replace("\n", "⏎")
    return s if len(s) <= n else s[: n - 1] + "…"


def vergleiche_num(a64, b64, typ):
    """-> (klasse, art, n_abw, n, max_rel, bsp_a, bsp_b)"""
    a, ab = _f64(a64)
    b, bb = _f64(b64)
    if len(a) != len(b):
        return "diskret", "laenge", abs(len(a) - len(b)), max(len(a), len(b)), None, "n=%d" % len(a), "n=%d" % len(b)
    n = len(a)
    fehlwert, unendlich, nanbits, abw = [], [], [], []
    ganz = True
    max_rel = 0.0
    for i in range(n):
        x, y = a[i], b[i]
        if x == x and not math.isinf(x) and x != math.floor(x):
            ganz = False
        if y == y and not math.isinf(y) and y != math.floor(y):
            ganz = False
        if ab[i] == bb[i]:
            continue
        xn, yn = x != x, y != y
        if xn or yn:
            if xn and yn and ((ab[i] & 0xFFFFFFFF) == 1954) == ((bb[i] & 0xFFFFFFFF) == 1954):
                nanbits.append(i)
            else:
                fehlwert.append(i)
            continue
        if math.isinf(x) or math.isinf(y):
            unendlich.append(i)
            continue
        r = abs(x - y) / max(1.0, abs(x), abs(y))
        abw.append(i)
        if r > max_rel:
            max_rel = r
    alle = sorted(fehlwert + unendlich + nanbits + abw)
    i0 = alle[0]
    bsp = (_hexzahl(a[i0], ab[i0]), _hexzahl(b[i0], bb[i0]))
    mr = max_rel if abw else None
    if fehlwert:
        return ("diskret", "fehlwert", len(alle), n, mr) + bsp
    if unendlich:
        return ("diskret", "unendlich", len(alle), n, mr) + bsp
    if typ in ("int", "date") and abw:
        return ("diskret", "datum" if typ == "date" else "ganzzahlig", len(alle), n, mr) + bsp
    if abw and ganz and max_rel > 0:
        return ("diskret", "ganzzahlig", len(alle), n, mr) + bsp
    if not abw or max_rel <= TOL:
        art = "stellen" if abw and max_rel > 0 else ("nan_bits" if nanbits and not abw else "null_vorzeichen")
        return ("stellen", art, len(alle), n, mr if mr is not None else 0.0) + bsp
    return ("sichtbar", "zahl", len(alle), n, mr) + bsp


def vergleiche_blatt(pfad, x, y):
    """Blatt der Referenz x und neu y ([Typ, Wert] oder None) -> None (gleich) oder Tupel wie vergleiche_num."""
    if x == y:
        return None
    if x is None or y is None:
        return ("diskret", "fehlt", 1, 1, None, "fehlt" if x is None else _kurz(x[0]),
                "fehlt" if y is None else _kurz(y[0]))
    tx, ty = x[0], y[0]
    if tx != ty:
        return ("diskret", "typ", 1, 1, None, tx, ty)
    if tx in ("num", "int", "date"):
        return vergleiche_num(x[1], y[1], tx)
    if tx == "lgl" or tx == "chr":
        va, vb = x[1], y[1]
        if len(va) != len(vb):
            return ("diskret", "laenge", abs(len(va) - len(vb)), max(len(va), len(vb)), None, "n=%d" % len(va),
                    "n=%d" % len(vb))
        bad = [i for i in range(len(va)) if va[i] != vb[i]]
        art = "logisch" if tx == "lgl" else ("text" if pfad in ("warnings",) else "zeichen")
        if tx == "chr" and any((va[i] is None) != (vb[i] is None) for i in bad):
            art = "fehlwert"
        return ("diskret", art, len(bad), len(va), None, _kurz(va[bad[0]]), _kurz(vb[bad[0]]))
    if tx == "txt":
        sa, sb = x[1], y[1]
        art = "text_zahlen" if ZAHL_RX.sub("#", sa) == ZAHL_RX.sub("#", sb) else "text"
        la, lb = sa.split("\n"), sb.split("\n")
        j = next((i for i in range(min(len(la), len(lb))) if la[i] != lb[i]), min(len(la), len(lb)))
        za = la[j] if j < len(la) else "(Ende)"
        zb = lb[j] if j < len(lb) else "(Ende)"
        nz = sum(1 for i in range(max(len(la), len(lb)))
                 if (la[i] if i < len(la) else None) != (lb[i] if i < len(lb) else None))
        return ("diskret", art, nz, max(len(la), len(lb)), None, _kurz(za), _kurz(zb))
    return ("diskret", "typ" if tx != "numbad" else "zahl_unlesbar", 1, 1, None, _kurz(x[1]), _kurz(y[1]))


def ist_ergebnis(p):
    return p == "result" or p.startswith("result$") or p.startswith("result[") or p.startswith("result@") or \
        p == "print"


TEXT_BLAETTER = ("error", "warnings", "output", "stderr", "print", "result@werkzeug")


def _text_regel(v, wurzeln):
    """Blatt [Typ, Wert] nach der Textregel von abbild.bereinigen (ohne Repo-Ort, ohne Zeilennummern)."""
    if v is None or wurzeln is None:
        return v
    if v[0] == "txt" and isinstance(v[1], str):
        return [v[0], AB.bereinigen(v[1], wurzeln)]
    if v[0] == "chr" and isinstance(v[1], list):
        return [v[0], [AB.bereinigen(x, wurzeln) if isinstance(x, str) else x for x in v[1]]]
    return v


def vergleiche_fall(ra, rb, wurzeln=None):
    """Sätze der Referenz ra und neu rb (dict) -> Liste (feld, tupel). ``wurzeln``: Repo-Orte beider Abbilder; Texte
    der Blätter error, warnings, output, stderr, print und result@werkzeug werden dann nach der Regel von
    ``abbild.bereinigen`` verglichen (ältere Referenzen, anderes Repo)."""
    ba, bb = ra["b"], rb["b"]
    if wurzeln:
        ba = {k: (_text_regel(v, wurzeln) if k in TEXT_BLAETTER else v) for k, v in ba.items()}
        bb = {k: (_text_regel(v, wurzeln) if k in TEXT_BLAETTER else v) for k, v in bb.items()}
    out = []
    ea, eb = "error" in ba, "error" in bb
    if ea != eb:
        out.append(("result", ("diskret", "fehler_ergebnis", 1, 1, None,
                               _kurz(ba["error"][1]) if ea else "Ergebnis", _kurz(bb["error"][1]) if eb else "Ergebnis")))
        ba = {k: v for k, v in ba.items() if not ist_ergebnis(k) and k != "error"}
        bb = {k: v for k, v in bb.items() if not ist_ergebnis(k) and k != "error"}
    for p in list(ba.keys()) + [k for k in bb if k not in ba]:
        d = vergleiche_blatt(p, ba.get(p), bb.get(p))
        if d is not None:
            out.append((p, d))
    return out


# ── Funktionen der Blätter ───────────────────────────────────────────────

def etikett(names, key):
    return ",".join(names) if names else "(%s)" % key.split("/")[0]


def teil_von(pfad, teile):
    m = re.match(r"result\$([^$\[@]+)", pfad)
    if not m:
        return ""
    t = m.group(1)
    if t in teile:
        return t
    if t.startswith("druck_") and t[6:] in teile:
        return t[6:]
    return ""


def funktionen_blatt(pfad, f, key):
    t = teil_von(pfad, f) if len(f) > 1 else ""
    names = f.get(t) or f.get("") or []
    return names, etikett(names, key)


# ── Abbild lesen ──────────────────────────────────────────────────────────

_D_RX = re.compile(rb',"d":"([0-9a-f]{40})"')


def kopf(ln):
    """Kennung, Nummer, Funktionen, Eingabe-Prüfsumme und Blatt-Prüfsumme eines Satzes ohne die Blätter zu lesen."""
    j = ln.index(b',"t":')
    k = json.loads(ln[:j] + b"}")
    m = _D_RX.search(ln, j)
    return k["k"], k["f"], k.get("h"), m.group(1).decode() if m else None


def lies_saetze(path):
    out = {}
    if not os.path.isfile(path):
        return out
    with gzip.open(path, "rb") as fh:
        for ln in fh:
            if ln.strip():
                j = ln.index(b',"i":')
                out[json.loads(ln[5:j])] = ln
    return out


# ── Erwartung ─────────────────────────────────────────────────────────────

def lies_erwartung(path):
    regeln = []
    if not path:
        return regeln
    kopfz = True
    with open(path, encoding="utf-8") as fh:
        for nr, ln in enumerate(fh, 1):
            ln = ln.rstrip("\n")
            if not ln.strip() or ln.lstrip().startswith("#"):
                continue
            f = ln.split("\t")
            if kopfz:
                if [x.strip() for x in f[:4]] != ["bereich", "funktion", "feld", "klasse"]:
                    raise ValueError("%s: Kopfzeile bereich, funktion, feld, klasse, max_rel erwartet" % path)
                kopfz = False
                continue
            if len(f) < 4 or len(f) > 5:
                raise ValueError("%s, Zeile %d: vier oder fünf Spalten erwartet" % (path, nr))
            kl = f[3].strip()
            if kl not in RANG:
                raise ValueError("%s, Zeile %d: Klasse %r unbekannt" % (path, nr, kl))
            mr = f[4].strip() if len(f) == 5 else ""
            regeln.append({"nr": nr, "bereich": AB.muster(f[0].strip()), "funktion": AB.muster(f[1].strip()),
                           "fk": f[1].strip(), "feld": AB.muster(f[2].strip()), "klasse": kl,
                           "max_rel": float(mr) if mr else None, "text": ln, "treffer": 0})
    return regeln


def in_erwartung(regeln, bereich, names, feld, klasse, max_rel):
    for r in regeln:
        if not r["bereich"].match(bereich) or not r["feld"].match(feld):
            continue
        if r["fk"] != "*" and not any(r["funktion"].match(n) for n in names):
            continue
        r["treffer"] += 1
        if RANG[klasse] > RANG[r["klasse"]]:
            continue
        if r["max_rel"] is not None and max_rel is not None and max_rel > r["max_rel"]:
            continue
        return True
    return False


# ── Vergleich zweier Abbilder ─────────────────────────────────────────────

def bilanz(refdir, neudir, bereiche, regeln):
    """-> (zeilen der Abweichungen, gruppen, je_bereich, verstösse)"""
    zeilen, gruppen, je_bereich, verst = [], {}, {}, []
    wurzeln = []
    for d in (refdir, neudir):
        try:
            w = lies_meta(d).get("repo")
        except (OSError, ValueError):
            w = None
        if w:
            wurzeln.append(w)

    def gruppe(bereich, lab):
        return gruppen.setdefault((bereich, lab), {"faelle": 0, "gleich": 0, "stellen": 0, "sichtbar": 0,
                                                   "diskret": 0, "blaetter": 0, "max_rel": None})

    for bereich in bereiche:
        sa = lies_saetze(os.path.join(refdir, AB.slug(bereich)))
        sb = lies_saetze(os.path.join(neudir, AB.slug(bereich)))
        jb = je_bereich.setdefault(bereich, {k: 0 for k in KLASSEN})
        jb.update(faelle=0, ref=len(sa), neu=len(sb))
        for key in list(sa.keys()) + [k for k in sb if k not in sa]:
            la, lb = sa.get(key), sb.get(key)
            jb["faelle"] += 1
            if la is None or lb is None:
                k, f, h, d = kopf(la or lb)
                names = f.get("") or []
                lab = etikett(names, key)
                d_ = ("diskret", "fall_neu" if la is None else "fall_weg", 1, 1, None,
                      "fehlt" if la is None else "Fall", "Fall" if la is None else "fehlt")
                diffs = [("@fall", d_, names, lab)]
                ein = "neu" if la is None else "entfallen"
            else:
                _, fa, ha, da = kopf(la)
                _, fb, hb, db = kopf(lb)
                ein = "gleich" if ha == hb else "geändert"
                f = fb if fb.get("") else fa     # Ersatzsatz (Zeitgrenze, Abbruch) ohne Funktionen
                if da == db and da is not None:
                    diffs = []
                else:
                    ra, rb = json.loads(la), json.loads(lb)
                    diffs = []
                    for feld, d_ in vergleiche_fall(ra, rb, wurzeln):
                        names, lab = funktionen_blatt(feld, f, key)
                        diffs.append((feld, d_, names, lab))
            # Gruppen des Falls: Gesamt und je Teil
            labs = {etikett(f.get("") or [], key)}
            for t, nm in f.items():
                if t:
                    labs.add(etikett(nm, key))
            stufe = {lab: "gleich" for lab in labs}
            for feld, d_, names, lab in diffs:
                kl, art, n_abw, n, mr = d_[:5]
                stufe[lab] = kl if RANG[kl] > RANG[stufe.get(lab, "gleich")] else stufe.get(lab, "gleich")
                g = gruppe(bereich, lab)
                g["blaetter"] += 1
                if mr is not None:
                    g["max_rel"] = mr if g["max_rel"] is None else max(g["max_rel"], mr)
                z = {"bereich": bereich, "fall": key, "funktion": lab, "feld": feld, "klasse": kl, "art": art,
                     "n_abw": n_abw, "n": n, "max_rel": mr, "ref": d_[5], "neu": d_[6], "eingabe": ein}
                zeilen.append(z)
                if not in_erwartung(regeln, bereich, names, feld, kl, mr):
                    verst.append(z)
            for lab, kl in stufe.items():
                g = gruppe(bereich, lab)
                g["faelle"] += 1
                g[kl] += 1
            fall_kl = max((RANG[k] for k in stufe.values()), default=0)
            jb[KLASSEN[fall_kl]] += 1
    return zeilen, gruppen, je_bereich, verst


def fmt_rel(x):
    return "" if x is None else "%.3g" % x


TSV_KOPF = ["bereich", "fall", "funktion", "feld", "klasse", "art", "n_abw", "n", "max_rel", "ref", "neu", "eingabe"]


def schreibe_tsv(path, zeilen):
    with open(path, "w", encoding="utf-8") as fh:
        fh.write("\t".join(TSV_KOPF) + "\n")
        for z in zeilen:
            fh.write("\t".join(fmt_rel(z[c]) if c == "max_rel" else str(z[c]).replace("\t", " ") for c in TSV_KOPF)
                     + "\n")


# ── Befehle ───────────────────────────────────────────────────────────────

def lies_meta(d):
    with open(os.path.join(d, "meta.json"), encoding="utf-8") as fh:
        return json.load(fh)


def groesse(d):
    return sum(os.path.getsize(os.path.join(d, f)) for f in os.listdir(d) if os.path.isfile(os.path.join(d, f)))


def cmd_einfrieren(a):
    ziel = os.path.join(a.ref, a.name)
    if not re.fullmatch(r"[A-Za-z0-9_.-]+", a.name):
        print("bilanz.py: Name %r: nur Buchstaben, Ziffern, _ . -" % a.name, file=sys.stderr)
        return 2
    if os.path.exists(ziel):
        print("bilanz.py: Referenz %s besteht schon (nicht überschrieben)" % ziel, file=sys.stderr)
        return 2
    os.makedirs(a.ref, exist_ok=True)
    tmp = ziel + ".entsteht"
    if os.path.exists(tmp):
        print("bilanz.py: %s besteht (abgebrochener Lauf?); bitte von Hand entfernen" % tmp, file=sys.stderr)
        return 2
    if a.aus:
        meta = lies_meta(a.aus)
        if meta.get("fehler"):
            print("bilanz.py: Abbild %s hat gescheiterte Quellen" % a.aus, file=sys.stderr)
            return 2
        os.makedirs(tmp)
        for q in meta["quellen"]:
            shutil.copy2(os.path.join(a.aus, q["abbild"]), os.path.join(tmp, q["abbild"]))
        shutil.copy2(os.path.join(a.aus, "meta.json"), os.path.join(tmp, "meta.json"))
    else:
        try:
            meta = AB.abbild(tmp, a.modus, a.jobs, a.zufall, None, None)
        except RuntimeError as e:
            print("bilanz.py: %s (Teilergebnis in %s)" % (e, tmp), file=sys.stderr)
            return 2
    al = os.path.join(tmp, "arbeiter.log")
    if os.path.exists(al) and os.path.getsize(al) == 0:
        os.remove(al)
    os.rename(tmp, ziel)
    print("Referenz %s: %s, %d Quellen, %d Fälle, %.1f MB, Lauf %.0f s" % (
        a.name, meta["modus"], len(meta["quellen"]), meta["faelle"], groesse(ziel) / 1e6, meta["dauer"]))
    return 0


def cmd_liste(a):
    if not os.path.isdir(a.ref):
        print("keine Referenzen in %s" % a.ref)
        return 0
    print("%-16s %-6s %-14s %8s %7s  %-19s %-8s %s" % ("name", "modus", "quellen(k+z)", "faelle", "MB", "erstellt",
                                                       "fassung", "repo; zufall"))
    for n in sorted(os.listdir(a.ref)):
        d = os.path.join(a.ref, n)
        if not os.path.isfile(os.path.join(d, "meta.json")):
            continue
        m = lies_meta(d)
        nz = sum(1 for q in m["quellen"] if q["bereich"].startswith("fuzz/"))
        print("%-16s %-6s %-14s %8d %7.1f  %-19s %-8s %s; %s" % (
            n, m["modus"], "%d (%d+%d)" % (len(m["quellen"]), len(m["quellen"]) - nz, nz), m["faelle"],
            groesse(d) / 1e6, m["erstellt"], m.get("simlev"), m["repo"], m.get("zufall")))
    return 0


def cmd_pruefen(a):
    refdir = os.path.join(a.ref, a.name)
    if not os.path.isfile(os.path.join(refdir, "meta.json")):
        print("bilanz.py: Referenz %s fehlt" % refdir, file=sys.stderr)
        return 2
    rmeta = lies_meta(refdir)
    try:
        regeln = lies_erwartung(a.erwartung)
    except (OSError, ValueError) as e:
        print("bilanz.py: Erwartung: %s" % e, file=sys.stderr)
        return 2
    out = os.path.abspath(a.out) if a.out else None
    tmp = None
    log = []

    def melde(s):
        print(s, flush=True)

    t0 = time.time()
    if a.abbild:
        neudir = os.path.abspath(a.abbild)
        nmeta = lies_meta(neudir)
    else:
        if out:
            neudir = os.path.join(out, "abbild")
            if os.path.exists(neudir):
                print("bilanz.py: %s besteht schon" % neudir, file=sys.stderr)
                return 2
        else:
            tmp = tempfile.mkdtemp(prefix="bilanz_")
            neudir = tmp
        try:
            nmeta = AB.abbild(neudir, rmeta["modus"], a.jobs, rmeta.get("zufall") or AB.ZUFALL_STANDARD, refdir, a.nur,
                              melde=melde)
        except RuntimeError as e:
            print("bilanz.py: %s" % e, file=sys.stderr)
            return 2
    # Bereiche: Referenz und neu (bei --nur nur die passenden)
    br = [q["bereich"] for q in rmeta["quellen"]]
    br += [q["bereich"] for q in nmeta["quellen"] if q["bereich"] not in br]
    if a.nur:
        rx = [AB.muster(m) for m in a.nur]
        br = [b for b in br if any(r.match(b) for r in rx)]
    zeilen, gruppen, je_bereich, verst = bilanz(refdir, neudir, br, regeln)
    dauer = time.time() - t0
    # Bericht
    tot = {k: sum(v[k] for v in je_bereich.values()) for k in KLASSEN + ("faelle",)}
    log.append("Änderungsbilanz gegen Referenz %s (%s, erstellt %s, Fassung %s, %s)" % (
        a.name, rmeta["modus"], rmeta["erstellt"], rmeta.get("simlev"), rmeta["repo"]))
    log.append("Neuer Stand: %s (Fassung %s), %d Quellen, %d Fälle, Lauf %.0f s, Bilanz gesamt %.0f s" % (
        nmeta["repo"], nmeta.get("simlev"), len(nmeta["quellen"]), nmeta["faelle"], nmeta.get("dauer", 0), dauer))
    zg = sum(q.get("zeitgrenze", 0) + q.get("speicher", 0) + q.get("abbruch", 0) for q in nmeta["quellen"])
    if zg:
        log.append("Zeitgrenze/Speichergrenze/Abbruch im neuen Lauf: %d Fälle" % zg)
    log.append("Erwartung: %s (%d Zeilen)" % (a.erwartung or "keine (alles muss gleich sein)", len(regeln)))
    log.append("Fälle: %d; gleich %d, stellen %d, sichtbar %d, diskret %d; abweichende Blätter %d" % (
        tot["faelle"], tot["gleich"], tot["stellen"], tot["sichtbar"], tot["diskret"], len(zeilen)))
    log.append("")
    log.append("Je Bereich (Fälle nach höchster Klasse):")
    log.append("%-30s %7s %7s %7s %8s %7s" % ("bereich", "faelle", "gleich", "stellen", "sichtbar", "diskret"))
    for b in br:
        v = je_bereich[b]
        log.append("%-30s %7d %7d %7d %8d %7d%s" % (b, v["faelle"], v["gleich"], v["stellen"], v["sichtbar"],
                                                   v["diskret"], "" if v["ref"] == v["neu"] else
                                                   "  (Referenz %d, neu %d Fälle)" % (v["ref"], v["neu"])))
    geaendert = [(k, g) for k, g in gruppen.items() if g["blaetter"]]
    log.append("")
    log.append("Je Bereich und Funktion mit Änderungen (Fälle nach Klasse, abweichende Blätter, größtes max_rel): %d" %
               len(geaendert))
    if geaendert:
        log.append("%-22s %-40s %6s %6s %6s %6s %6s %7s %9s" % ("bereich", "funktion", "faelle", "gleich", "stell",
                                                              "sicht", "diskr", "blaett", "max_rel"))
    for (b, lab), g in sorted(geaendert):
        log.append("%-22s %-40s %6d %6d %6d %6d %6d %7d %9s" % (b, lab[:40], g["faelle"], g["gleich"], g["stellen"],
                                                              g["sichtbar"], g["diskret"], g["blaetter"],
                                                              fmt_rel(g["max_rel"])))
    if regeln:
        leer = [r for r in regeln if r["treffer"] == 0]
        if leer:
            log.append("")
            log.append("Erwartungszeilen ohne Treffer (Hinweis): %d" % len(leer))
            log += ["  Zeile %d: %s" % (r["nr"], r["text"].replace("\t", " | ")) for r in leer]
    log.append("")
    if verst:
        fv = len({(z["bereich"], z["fall"]) for z in verst})
        log.append("Ergebnis: VERSTOSS – %d Blätter in %d Fällen außerhalb der Erwartung" % (len(verst), fv))
        for z in verst[:40]:
            log.append("  %s %s %s: %s/%s (%d von %d, max_rel %s) ref=%s neu=%s" % (
                z["bereich"], z["fall"], z["feld"], z["klasse"], z["art"], z["n_abw"], z["n"], fmt_rel(z["max_rel"]),
                z["ref"], z["neu"]))
        if len(verst) > 40:
            log.append("  … %d weitere (verstoesse.tsv)" % (len(verst) - 40))
    else:
        log.append("Ergebnis: OK")
    txt = "\n".join(log)
    print(txt)
    if out:
        os.makedirs(out, exist_ok=True)
        with open(os.path.join(out, "bericht.txt"), "w", encoding="utf-8") as fh:
            fh.write(txt + "\n")
        schreibe_tsv(os.path.join(out, "abweichungen.tsv"), zeilen)
        schreibe_tsv(os.path.join(out, "verstoesse.tsv"), verst)
    if tmp:
        shutil.rmtree(tmp, ignore_errors=True)
    return 1 if verst else 0


def main(argv=None):
    ap = argparse.ArgumentParser(prog="bilanz.py", description="Änderungsbilanz (Schicht 0)")
    ap.add_argument("--ref", default=REF_STANDARD, help="Ordner der Referenzen (Standard %(default)s)")
    sp = ap.add_subparsers(dest="cmd", required=True)
    e = sp.add_parser("einfrieren")
    e.add_argument("name")
    e.add_argument("--modus", choices=("quick", "voll"), default="quick")
    e.add_argument("--jobs", type=int, default=2)
    e.add_argument("--zufall", default=AB.ZUFALL_STANDARD)
    e.add_argument("--aus", default=None)
    sp.add_parser("liste")
    p = sp.add_parser("pruefen")
    p.add_argument("name")
    p.add_argument("--erwartung", default=None)
    p.add_argument("--out", default=None)
    p.add_argument("--jobs", type=int, default=2)
    p.add_argument("--abbild", default=None)
    p.add_argument("--nur", nargs="*", default=None)
    a = ap.parse_args(argv)
    return {"einfrieren": cmd_einfrieren, "liste": cmd_liste, "pruefen": cmd_pruefen}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())

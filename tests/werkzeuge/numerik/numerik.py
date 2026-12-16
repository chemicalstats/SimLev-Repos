#!/usr/bin/env python3
"""tests/werkzeuge/numerik/numerik.py – Liste der Numerikstellen (register/numerik.tsv) erzeugen und prüfen.

    python3 tests/werkzeuge/numerik/numerik.py [--repo R] [--review ORDNER] [--tsv DATEI] [--nachfuehren DATEI]
    python3 tests/werkzeuge/numerik/numerik.py [--repo R] [--tsv DATEI] --check
    python3 tests/werkzeuge/numerik/numerik.py [--repo R] [--tsv DATEI] --zeilen      # Stellen mit heutiger Zeile

Eine Zeile je Numerikstelle des Kerns, die Phase 2 umstellt (Tor: jede Abweichung über der Toleranz geht auf eine
gelistete Stelle zurück oder ist ein Befund; ``tests/werkzeuge/numerik/tor.py``). Spalten:

  id        V… Vergleich, S… Summe, P… Produkt, F… Fehlwert (beim Neuerzeugen je Schlüssel beibehalten)
  datei     Kerndatei (``core/…``)
  funktion  umgebende Funktion im Code (Methoden ohne Klasse)
  ausdruck  Vergleich: Ausdruck aus der Review, nach ``--nachfuehren`` aus dem Code (Leerraum vereinheitlicht);
            Summe/Produkt/Fehlwert: siehe Regeln
  nr        Vorkommen des Ausdrucks in der Funktion (1 = erstes; nur nötig, wo derselbe Ausdruck mehrfach steht)
  art       vergleich, summe, produkt, fehlwert
  schritt   2b (Summen-/Produktregel) oder 2c (Fehlwert-Regel)
  regel     Herkunft: Review-Tabelle oder Suchregel (siehe unten)
  exporte   erreichte Exporte R und Python zusammen (Kernkarte ``tests/werkzeuge/kernkarte/kernkarte.py``)
  r_intern  nicht exportierte R-Funktionen, die die Stelle erreichen (Kernkarte)
  py_intern nicht exportierte Python-Funktionen (Name ohne Modul), die die Stelle erreichen (Kernkarte), z. B.
            ``eigen_sym`` (``simlev._gzu_lib``) oder ``_rolling_returns`` (Dashboard)

Schlüssel: datei + funktion + ausdruck + nr. Zahlen im Ausdruck passen beim Wiederfinden auch auf einen Namen (eine
benannte Konstante ersetzt das Literal), Leerraum zählt nicht.

Herkunft der Zeilen:
  Vergleiche  die steuernden Vergleiche der Review am Code mit Eingang SUMME und Art EXAKT oder VERGLEICH_ZWEI (Tabellen
              05, 06, 08, 10; zusammen 191). Nur beim ersten Erzeugen gelesen (``--review``); danach bleiben die Zeilen
              aus der vorhandenen Tabelle und werden im Code wiedergefunden (verlegte Stellen: ``--nachfuehren``).
  Summen      (1) Funktionen in core/slc_<ber>_rbase*.cpp mit ``long double`` bzw. ``ldouble`` außer den Funktionen zum
              Lesen und Formatieren von Zahlen, fmod und ganzzahlige Potenz (Liste OHNE_SUMME); ausdruck ``ldouble``
              bzw. ``long double``; (2) direkte ``long double``-Stellen in den übrigen Kerndateien (je Funktion,
              ausdruck ``long double``); (3) Kopien der kompensierten Summe: Neumaier-Schritt
              ``fabs(s) >= fabs(v)`` mit Korrektur ``(s - t) + v`` außerhalb von slc_acc_add (je Zeile, ausdruck =
              Codezeile); (4) einfache Schleifen: Aufsummieren in einer for-Schleife (``a += …``, ``a -= …``,
              ``a = a + …``; Ziel ohne die Schleifenvariable, kein Ganzzahl- oder ``slc_sum``-Ziel, nicht nur eine Konstante) in
              core/slc_abh_dcc.cpp, core/slc_boo_boot.cpp, core/slc_gfe_boot.cpp und im Hamilton-Filter von
              core/slc_gmo_msgarch.cpp (filter_run,
              ms_loglik) (je Zeile, ausdruck = Anweisung), ohne die geführten Ausnahmen in register/ausnahmen.tsv.
  Produkte    sl_r_prod und sl_r_cumprod (core/slc_gnu_rbase.cpp; ausdruck ``ldouble``).
  Fehlwert    je Funktion (Schritt 2c auf Funktionsebene): Aufrufe von slc_lnan (linker Operand) und der Hilfen der
              Regel „NA vor NaN“ (simlev_nan2_, simlev_add/_sub/_mul/_div, sl_num_nan2_, simlev_r_nan2_,
              simlev_r_min2/_max2); ausdruck = die gerufenen Hilfen, durch Komma getrennt; die Hilfen selbst mit
              ausdruck ``Definition``. Dazu Funktionen, deren Kommentar direkt über der Definition „NA vor NaN“
              nennt (eigene min/max-Regeln; ausdruck ``NA vor NaN (Kommentar)``). Seit der Fehlwert-Regel
              (ein Zustand, Kernvertrag Regel 6) gibt es keine solche Stelle mehr; Prüfung: ``fehlwert.py --check``.

``--check``: Ende 0, wenn jede Zeile im Code steht, die Suchregeln dieselben Zeilen ergeben und exporte/r_intern
zur Kernkarte passen (auch py_intern); sonst Ende 1 mit Liste. Nur Standardbibliothek; liest den Quelltext, baut keine Pakete und startet nur
clang über die Kernkarte.
Mit ``--kanten ORDNER`` zusätzlich die Kontrollregel Bindung (``bindung.py``): jeder Export, der eine Bindung ruft,
deren C/C++-Rumpf die Funktion einer Zeile erreicht (Kanten aus dem clang-AST, ``kanten_kern.tsv``), steht in exporte.

Nachführen (``--nachfuehren DATEI``, nur beim Erzeugen): Vergleichszeilen, deren Stelle der Code verlegt oder
umgeschrieben hat (andere Datei oder Funktion, umbenannter Aufruf, anderer Typ), bekommen ihre neue Lage; die ID
bleibt. DATEI (TSV mit Kopf) hat die Spalten id, datei, funktion, ausdruck, nr; leere Felder lassen den Wert der
Tabelle stehen, weitere Spalten (z. B. grund) werden nicht gelesen. Jede genannte ID muss eine Vergleichszeile der
Tabelle sein, und die neue Stelle muss im Code stehen; sonst Ende 2 und die Tabelle bleibt unverändert.
"""
import argparse
import collections
import csv
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "kernkarte"))
import kernkarte as KK  # noqa: E402

COLS = ["id", "datei", "funktion", "ausdruck", "nr", "art", "schritt", "regel", "exporte", "r_intern", "py_intern"]
REVIEW_STANDARD = os.environ.get("SIMLEV_REVIEW_TABELLEN", os.path.expanduser("~/SimLev-Review-Tabellen"))
REVIEW_TAB = (("05_kernmodule_vergleiche.tsv", None), ("06_research_core_vergleiche.tsv", "slk_por_research.h"),
              ("08_modelle_vergleiche.tsv", None), ("10_engine_vergleiche.tsv", None))
# long double in slc_<ber>_rbase*.cpp ohne Summe: Zahl lesen (R_strtod), formatieren (scientific), fmod/%/%, Potenz
OHNE_SUMME = {"sl_r_strtod_num", "sl_r_fmod_ld", "sl_r_idiv_ld", "sl_r_scientific", "pow_int_"}
PRODUKT = {"sl_r_prod", "sl_r_cumprod"}
SCHLEIFEN = (("core/slc_abh_dcc.cpp", None), ("core/slc_boo_boot.cpp", None), ("core/slc_gfe_boot.cpp", None),
             ("core/slc_gmo_msgarch.cpp", {"filter_run", "ms_loglik"}))
NA_HILFEN = ("slc_lnan", "simlev_nan2_", "simlev_add", "simlev_sub", "simlev_mul", "simlev_div", "sl_num_nan2_",
             "simlev_r_nan2_", "simlev_r_min2", "simlev_r_max2")
GANZ = r"(?:int|int64_t|int32_t|size_t|ptrdiff_t|long|unsigned|R_xlen_t|bool)"
ID_RX = re.compile(r"[A-Za-z_]\w*")
NUM_RX = re.compile(r"(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?[fFlLuU]*")


def ws(s):
    return " ".join(s.split())


# ── Quelltext einer Kerndatei ─────────────────────────────────────────────

class Datei:
    def __init__(self, root, rel):
        self.rel = rel
        p = os.path.join(root, rel)
        self.raw = KK.read(p) if os.path.exists(p) else ""     # entfallene Datei: keine Stelle
        self.st2 = c_strip_makro(self.raw)          # Kommentare/Zeichenketten leer, Präprozessorzeilen bleiben
        self.st = ohne_praeprozessor(self.st2)      # dazu Präprozessorzeilen leer (gleiche Lage wie st2)
        KK.start_name_pos.clear()
        self.defs = KK.c_functions(self.st)          # (name, zeile, b0, b1), oberste Ebene
        self.kopf = {b0: self.st[KK.start_name_pos.get(b0 - 1, b0):b0] for name, z, b0, b1 in self.defs}
        self.L = KK.Lines(self.st)
        self.rl = self.raw.split("\n")

    def besitzer(self, pos):
        """-> (Funktionsname, (b0, b1)) oder ("", None)."""
        for name, z, b0, b1 in self.defs:
            if b0 <= pos <= b1:
                return name, (b0, b1)
        return "", None

    def zeile(self, pos):
        return self.L.line(pos)

    def bereiche(self, funktion):
        """Rumpfbereiche (b0, b1) einer Funktion (gleichnamige Funktionen in Textfolge zusammen)."""
        return [(b0, b1) for name, z, b0, b1 in self.defs if name == funktion]


def c_strip_makro(text):
    """Kommentare und Zeichenketten leeren wie kernkarte.c_strip, Präprozessorzeilen aber behalten."""
    text = text.replace('extern "C"', 'extern_C__ ')

    def rep(m):
        s = m.group(0)
        if s[0] in "\"'":
            return s[0] + KK._blank(s[1:-1]) + s[-1] if len(s) >= 2 else s
        return KK._blank(s)
    return KK._C_TOK.sub(rep, text)


def ohne_praeprozessor(t):
    out, cont = [], False
    for ln in t.split("\n"):
        if cont or ln.lstrip().startswith("#"):
            cont = ln.rstrip().endswith("\\")
            out.append(" " * len(ln))
        else:
            out.append(ln)
    return "\n".join(out)


def muster(ausdruck):
    """Regex eines Ausdrucks: Leerraum beliebig, Zahlen auch als Name."""
    s = ws(ausdruck)
    teile, i = [], 0
    while i < len(s):
        c = s[i]
        if c.isspace():
            i += 1
            continue
        m = ID_RX.match(s, i)
        if m:
            teile.append(re.escape(m.group(0)))
            i = m.end()
            continue
        m = NUM_RX.match(s, i)
        if m:
            teile.append(r"(?:%s|[A-Za-z_]\w*)" % re.escape(m.group(0)))
            i = m.end()
            continue
        teile.append(re.escape(c))
        i += 1
    rx = r"\s*".join(teile)
    if teile and re.match(r"[A-Za-z_]", s[0]):
        rx = r"(?<![\w.])" + rx
    if teile and re.match(r"\w", s[-1]):
        rx += r"(?![\w.])"
    return re.compile(rx)


def fundstellen(d, ausdruck, funktion=None):
    """Vorkommen eines Ausdrucks: [(pos, besitzer)] in Textfolge, optional nur in einer Funktion."""
    rx = muster(ausdruck)
    out = []
    if funktion is not None:
        for b0, b1 in d.bereiche(funktion):
            for m in rx.finditer(d.st2, b0, b1):
                out.append((m.start(), funktion))
        return sorted(out)
    for m in rx.finditer(d.st2):
        out.append((m.start(), d.besitzer(m.start())[0]))
    return out


# ── Review: Vergleiche ────────────────────────────────────────────────────

def review_name(f):
    """Funktionsname der Review ohne Parameterliste und Klasse."""
    f = re.sub(r"\s*\(.*\)\s*$", "", f).strip()
    if "::" in f:
        f = f.split("::")[-1]
    return f


def vergleiche_aus_review(root, review, dateien):
    rows, notizen = [], []
    for fn, standard in REVIEW_TAB:
        with open(os.path.join(review, fn), encoding="utf-8") as fh:
            for r in csv.DictReader(fh, delimiter="\t"):
                if r["eingang"] != "SUMME" or r["art"] not in ("EXAKT", "VERGLEICH_ZWEI"):
                    continue
                datei = r.get("datei") or standard
                datei = datei if datei.startswith("core/") else "core/" + datei
                rows.append({"tab": fn[:2], "datei": datei, "zeile": int(r["zeile"]), "funktion": r["funktion"],
                             "ausdruck": ws(r["ausdruck"])})
    out = []
    belegt = collections.defaultdict(set)      # (datei, pos) schon vergeben
    for r in rows:
        d = dateien(r["datei"])
        name = review_name(r["funktion"])
        alle = fundstellen(d, r["ausdruck"])
        passt = [(p, b) for p, b in alle if b == name]
        frei = [(p, b) for p, b in (passt or alle) if p not in belegt[r["datei"]]]
        if not frei:
            notizen.append("nicht gefunden: %s %s | %s | %s" % (r["tab"], r["datei"], r["funktion"], r["ausdruck"]))
            continue
        if not passt:
            notizen.append("andere Funktion: %s %s | %s -> %s | %s" % (r["tab"], r["datei"], r["funktion"],
                                                                       ",".join(sorted({b for _, b in frei})),
                                                                       r["ausdruck"]))
        p, b = min(frei, key=lambda x: (abs(d.zeile(x[0]) - r["zeile"]), x[0]))
        belegt[r["datei"]].add(p)
        nr = [q for q, _ in fundstellen(d, r["ausdruck"], b)].index(p) + 1
        out.append({"datei": r["datei"], "funktion": b, "ausdruck": r["ausdruck"], "nr": str(nr), "art": "vergleich",
                    "schritt": "2b", "regel": "review%s" % r["tab"]})
    return out, notizen


# ── Suchregeln: Summen, Produkte, Fehlwert ────────────────────────────────

def _anweisung_ende(st, i):
    """Ende der Anweisung ab i (Block oder bis ';' auf Tiefe 0)."""
    n, depth = len(st), 0
    while i < n and st[i].isspace():
        i += 1
    if i < n and st[i] == "{":
        j = i
        for j in range(i, n):
            if st[j] == "{":
                depth += 1
            elif st[j] == "}":
                depth -= 1
                if depth == 0:
                    return j + 1
        return n
    for j in range(i, n):
        c = st[j]
        if c in "({[":
            depth += 1
        elif c in ")}]":
            depth -= 1
        elif c == ";" and depth == 0:
            return j + 1
        elif c == "{" and depth == 0:
            return _anweisung_ende(st, j)
    return n


def schleifen(st, b0, b1):
    """for-Schleifen im Bereich: [(variablen, rumpf_start, rumpf_ende)]."""
    out = []
    for m in re.finditer(r"\bfor\s*\(", st[b0:b1]):
        s = b0 + m.end() - 1
        depth, j = 0, s
        for j in range(s, b1):
            if st[j] == "(":
                depth += 1
            elif st[j] == ")":
                depth -= 1
                if depth == 0:
                    break
        kopf = st[s + 1:j].split(";")
        var = set(re.findall(r"([A-Za-z_]\w*)\s*=(?!=)", kopf[0]))
        if len(kopf) >= 3:
            for m2 in re.finditer(r"(?:\+\+|--)\s*([A-Za-z_]\w*)|([A-Za-z_]\w*)\s*(?:\+\+|--|\+=|-=)", kopf[2]):
                var.add(m2.group(1) or m2.group(2))
        out.append((var, j + 1, _anweisung_ende(st, j + 1)))
    return out


AKK_RX = re.compile(r"(?<![\w.>])([A-Za-z_]\w*(?:\s*\[[^;\]]*\])?)\s*([+-])=(?!=)\s*([^;]+);"
                    r"|(?<![\w.>])([A-Za-z_]\w*(?:\s*\[[^;\]]*\])?)\s*=(?!=)\s*(\4)\s*([+-])\s*([^;]+);")


def ganzzahl_namen(st, b0, b1, kopf):
    txt = kopf + st[b0:b1]
    namen = set()
    for m in re.finditer(r"\b%s\b[\s\*&]*([^;(){}]*)" % GANZ, txt):
        for t in re.split(r",", m.group(1)):
            mm = re.match(r"\s*[\*&]?\s*([A-Za-z_]\w*)", t)
            if mm:
                namen.add(mm.group(1))
    return namen


def einfache_schleifen(d, funktionen):
    out = []
    for name, z, b0, b1 in d.defs:
        if funktionen is not None and name not in funktionen:
            continue
        ganz = ganzzahl_namen(d.st, b0, b1, d.kopf.get(b0, ""))
        ganz |= set(re.findall(r"\bslc_sum\s+([A-Za-z_]\w*)", d.st[b0:b1]))       # Summenregel (slc_sum)
        for m in re.finditer(r"\bslc_sum\s+([^;(){}]*)", d.st[b0:b1]):
            ganz |= {mm.group(1) for mm in re.finditer(r"(?:^|,)\s*([A-Za-z_]\w*)", m.group(1))}
        loops = schleifen(d.st, b0, b1)
        for m in AKK_RX.finditer(d.st, b0, b1):
            ziel = m.group(1) or m.group(4)
            rhs = m.group(3) or m.group(7)
            p = m.start()
            innen = [lp for lp in loops if lp[1] <= p < lp[2]]
            if not innen:
                continue
            lv = min(innen, key=lambda lp: lp[2] - lp[1])[0]
            basis = re.match(r"[A-Za-z_]\w*", ziel).group(0)
            if basis in ganz:
                continue
            if set(re.findall(r"[A-Za-z_]\w*", ziel)) & lv:
                continue
            if not re.search(r"[A-Za-z_]", rhs):
                continue
            out.append((name, p, ws(d.st[m.start():m.end()])))
    return out


NEU_RX = re.compile(r"fabs\s*\(\s*([^()]+?)\s*\)\s*>=\s*(?:std::)?fabs\s*\(\s*([^()]+?)\s*\)")


def neumaier_kopien(d):
    """Neumaier-Schritte (auch in Makros: Rohtext), außer slc_acc_add."""
    out = []
    for i, ln in enumerate(d.st2.split("\n")):
        m = NEU_RX.search(ln)
        if not m:
            continue
        a, v = m.group(1), m.group(2)
        rest = ln[m.end():]
        if not re.search(r"\(\s*%s\s*-\s*t_?\s*\)|simlev_sub\(\s*%s\s*,\s*t_?\s*\)" % (re.escape(a), re.escape(a)),
                         rest):
            continue
        pos = d.L.starts[i] + m.start()
        b = d.besitzer(pos)[0]
        if b == "slc_acc_add":
            continue
        out.append((b, pos, ws(ln).rstrip("\\ ").strip()))
    return out


def kommentar_davor(d, zeile, n=4):
    txt = []
    for z in range(zeile - 1, max(0, zeile - 1 - n), -1):
        t = d.rl[z - 1].strip()
        if not (t.startswith("//") or t.startswith("/*") or t.startswith("*") or t.endswith("*/")):
            break
        txt.append(t)
    return " ".join(txt)


def suchregeln(root, dateien):
    rows = []
    kern = sorted(f for f in os.listdir(os.path.join(root, "core")) if f.endswith((".h", ".cpp"))
                  and not f.startswith("cabi_"))
    for f in kern:
        rel = "core/" + f
        d = dateien(rel)
        # (1)/(2) long double
        for name, z, b0, b1 in d.defs:
            body = d.st[b0:b1]
            tok = "ldouble" if re.search(r"\bldouble\b", body) else (
                "long double" if re.search(r"\blong\s+double\b", body) else None)
            if tok is None:
                continue
            if re.match(r"slc_[a-z]+_rbase\w*\.cpp$", f):
                if name in OHNE_SUMME:
                    continue
                art = "produkt" if name in PRODUKT else "summe"
                regel = "rbase_long_double"
            else:
                art, regel = "summe", "long_double_direkt"
            rows.append({"datei": rel, "funktion": name, "ausdruck": tok, "nr": "1", "art": art, "schritt": "2b",
                         "regel": regel})
        # (3) Kopien der kompensierten Summe
        zaehl = collections.Counter()
        for b, pos, a in neumaier_kopien(d):
            zaehl[(b, a)] += 1
            rows.append({"datei": rel, "funktion": b, "ausdruck": a, "nr": str(zaehl[(b, a)]), "art": "summe",
                         "schritt": "2b", "regel": "neumaier_kopie"})
        # (5) Fehlwert je Funktion
        for name, z, b0, b1 in d.defs:
            body = d.st[b0:b1]
            if name in NA_HILFEN:
                rows.append({"datei": rel, "funktion": name, "ausdruck": "Definition", "nr": "1", "art": "fehlwert",
                             "schritt": "2c", "regel": "na_regel"})
                continue
            gerufen = [h for h in NA_HILFEN if re.search(r"\b%s\s*\(" % h, body)]
            if gerufen:
                rows.append({"datei": rel, "funktion": name, "ausdruck": ",".join(gerufen), "nr": "1",
                             "art": "fehlwert", "schritt": "2c", "regel": "na_hilfe"})
            elif "NA vor NaN" in kommentar_davor(d, z):
                rows.append({"datei": rel, "funktion": name, "ausdruck": "NA vor NaN (Kommentar)", "nr": "1",
                             "art": "fehlwert", "schritt": "2c", "regel": "na_kommentar"})
    # (4) einfache Schleifen (ohne die geführten Ausnahmen in register/ausnahmen.tsv)
    ausn = set()
    ap = os.path.join(root, "register", "ausnahmen.tsv")
    if os.path.exists(ap):
        with open(ap, encoding="utf-8", newline="") as fh:
            for r in csv.DictReader(fh, delimiter="\t", quoting=csv.QUOTE_NONE):
                ausn.add((r["datei"], r["funktion"], ws(r["ausdruck"])))
    for rel, fk in SCHLEIFEN:
        d = dateien(rel)
        zaehl = collections.Counter()
        for b, pos, a in einfache_schleifen(d, fk):
            if (rel, b, a) in ausn:
                continue
            zaehl[(b, a)] += 1
            rows.append({"datei": rel, "funktion": b, "ausdruck": a, "nr": str(zaehl[(b, a)]), "art": "summe",
                         "schritt": "2b", "regel": "einfache_schleife"})
    return rows


# ── Kernkarte ─────────────────────────────────────────────────────────────

def kernkarte(root, K=None):
    K = K or KK.Karte(root)
    rows = KK.tabelle(K)[0]
    return {(r["datei"], r["funktion"]): r for r in rows}


def bezug(karte, r):
    """(exporte, r_intern, py_intern, Zeile in der Kernkarte gefunden) einer Zeile."""
    kr = karte.get((r["datei"], r["funktion"]))
    if kr is None:
        return "", "", "", False
    ex = {x for c in ("r_exporte", "py_exporte") for x in kr[c].split(",") if x}
    ri = {x for x in kr["r_intern"].split(",") if x}
    pi = {x for x in kr["py_intern"].split(",") if x}
    return ",".join(sorted(ex)), ",".join(sorted(ri)), ",".join(sorted(pi)), True


# ── Tabelle ───────────────────────────────────────────────────────────────

def schluessel(r):
    return (r["datei"], r["funktion"], r["ausdruck"], r["nr"])


def lies(path):
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh, delimiter="\t", quoting=csv.QUOTE_NONE))


def schreib(path, rows):
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\t".join(COLS) + "\n")
        for r in rows:
            fh.write("\t".join(str(r.get(c, "")).replace("\t", " ") for c in COLS) + "\n")


PRAEFIX = {"vergleich": "V", "summe": "S", "produkt": "P", "fehlwert": "F"}


def ids_vergeben(rows, alt):
    altid = {schluessel(r): r["id"] for r in (alt or [])}
    hoch = collections.Counter()
    for i in altid.values():
        m = re.match(r"([A-Z])(\d+)$", i)
        if m:
            hoch[m.group(1)] = max(hoch[m.group(1)], int(m.group(2)))
    for r in rows:
        k = schluessel(r)
        if k in altid:
            r["id"] = altid[k]
        elif r.get("id"):                   # nachgeführte Vergleichszeile: ID der Tabelle
            pass
        else:
            p = PRAEFIX[r["art"]]
            hoch[p] += 1
            r["id"] = "%s%03d" % (p, hoch[p])


def ordnung(r):
    m = re.match(r"([A-Z])(\d+)$", r["id"])
    return ("VSPF".index(m.group(1)), int(m.group(2))) if m else (9, 0)


def nachfuehren(verg, path):
    """Vergleichszeilen nach DATEI (siehe Kopf) auf ihre neue Lage setzen; -> (Zeilen, Fehler)."""
    nach = lies(path)
    if nach is None:
        return [], ["%s fehlt" % path]
    fehler, je_id, geaendert = [], {r["id"]: r for r in verg}, []
    for n in nach:
        r = je_id.get(n.get("id", ""))
        if r is None:
            fehler.append("%s: keine Vergleichszeile der Tabelle" % n.get("id", ""))
            continue
        for c in ("datei", "funktion", "ausdruck", "nr"):
            v = (n.get(c) or "").strip()
            if v:
                r[c] = ws(v) if c == "ausdruck" else v
        geaendert.append(r)
    zahl = collections.Counter(schluessel(r) for r in verg)
    fehler += ["%s: Schlüssel doppelt (%s | %s | %s #%s)" % ((r["id"],) + schluessel(r))
               for r in geaendert if zahl[schluessel(r)] > 1]
    return geaendert, fehler


def aufbauen(root, alt, review, nach=""):
    cache = {}

    def dateien(rel):
        if rel not in cache:
            cache[rel] = Datei(root, rel)
        return cache[rel]
    notizen, fehler, geaendert = [], [], []
    if alt is not None and any(r["art"] == "vergleich" for r in alt):
        verg = [{c: r.get(c) or "" for c in COLS} for r in alt if r["art"] == "vergleich"]
        if nach:
            geaendert, fehler = nachfuehren(verg, nach)
            if not fehler:
                fehler = ["%s: neue Stelle nicht im Code (%s | %s | %s #%s)" % ((r["id"],) + schluessel(r))
                          for r in pruefe_im_code(geaendert, dateien)[0]]
    else:
        verg, notizen = vergleiche_aus_review(root, review, dateien)
        if nach:
            fehler = ["--nachfuehren braucht eine Tabelle mit Vergleichszeilen"]
    gen = suchregeln(root, dateien)
    rows = verg + gen
    notizen += ["nachgeführt: %s -> %s | %s | %s #%s" % ((r["id"],) + schluessel(r)) for r in geaendert]
    return rows, notizen, dateien, fehler


def pruefe_im_code(rows, dateien):
    """Fehlende Stellen und heutige Zeile je Zeile."""
    fehl, zeilen = [], {}
    for r in rows:
        d = dateien(r["datei"])
        if r["regel"].startswith("review"):
            fs = fundstellen(d, r["ausdruck"], r["funktion"])
            n = int(r["nr"])
            if len(fs) < n:
                fehl.append(r)
            else:
                zeilen[r["id"]] = d.zeile(fs[n - 1][0])
        else:
            bs = d.bereiche(r["funktion"])
            zeilen[r["id"]] = d.zeile(bs[0][0]) if bs else 0
    return fehl, zeilen


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--repo", default=os.path.abspath(os.path.join(HERE, "..", "..", "..")))
    ap.add_argument("--tsv", default="")
    ap.add_argument("--review", default=REVIEW_STANDARD)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--zeilen", action="store_true")
    ap.add_argument("--kanten", default="", help="mit --check: Ordner mit einheiten.tsv und kanten_kern.tsv "
                    "(tests/werkzeuge/ordnung/register.py erzeugen) für die Kontrollregel Bindung (bindung.py)")
    ap.add_argument("--nachfuehren", default="", help="nur beim Erzeugen: TSV id, datei, funktion, ausdruck, nr mit "
                    "der neuen Lage verlegter oder umgeschriebener Vergleichsstellen (ID bleibt)")
    a = ap.parse_args(argv)
    root = os.path.abspath(a.repo)
    tsv = a.tsv or os.path.join(root, "register", "numerik.tsv")
    alt = lies(tsv)
    if (a.check or a.zeilen) and alt is None:
        print("numerik: %s fehlt" % tsv, file=sys.stderr)
        return 2
    if a.nachfuehren and (a.check or a.zeilen):
        print("numerik: --nachfuehren nur beim Erzeugen", file=sys.stderr)
        return 2
    rows, notizen, dateien, fehler = aufbauen(root, alt, a.review, a.nachfuehren)
    if fehler:
        for f in fehler:
            print("numerik --nachfuehren: " + f, file=sys.stderr)
        return 2
    K = KK.Karte(root)
    karte = kernkarte(root, K)
    ohne_karte = []
    for r in rows:
        r["exporte"], r["r_intern"], r["py_intern"], ok = bezug(karte, r)
        if not ok:
            ohne_karte.append(r)
    ids_vergeben(rows, alt)
    rows.sort(key=ordnung)
    fehl, zeilen = pruefe_im_code(rows, dateien)
    if a.zeilen:
        for r in rows:
            print("%s\t%s:%s\t%s\t%s" % (r["id"], r["datei"], zeilen.get(r["id"], "?"), r["funktion"], r["ausdruck"]))
        return 0
    zahl = collections.Counter((r["art"], r["regel"]) for r in rows)
    if a.check:
        probleme = ["nicht im Code: %s %s | %s | %s #%s" % (r["id"], r["datei"], r["funktion"], r["ausdruck"], r["nr"])
                    for r in fehl]
        altk = {schluessel(r): r for r in alt}
        neuk = {schluessel(r): r for r in rows}
        for k, r in neuk.items():
            if k not in altk:
                probleme.append("neue Stelle (Tabelle neu erzeugen): %s | %s | %s #%s" % k)
            else:
                for c in ("art", "schritt", "regel", "exporte", "r_intern", "py_intern"):
                    if altk[k].get(c, "") != r[c]:
                        probleme.append("%s: Spalte %s veraltet" % (altk[k]["id"], c))
        for k, r in altk.items():
            if k not in neuk:
                probleme.append("Stelle entfallen: %s %s | %s | %s #%s" % ((r["id"],) + k))
        if a.kanten:
            sys.path.insert(0, HERE)
            import bindung
            probleme += ["Kontrollregel Bindung: " + p for p in bindung.kontrolle(K, alt, a.kanten)[0]]
        else:
            print("Kontrollregel Bindung: nicht geprüft (ohne --kanten)")
        for p in probleme:
            print(p)
        print("numerik --check: %d Zeilen, %d Probleme" % (len(alt), len(probleme)))
        return 1 if probleme else 0
    schreib(tsv, rows)
    for n in notizen:
        print(n)
    for r in ohne_karte:
        print("ohne Zeile in der Kernkarte: %s %s %s" % (r["id"], r["datei"], r["funktion"]))
    for r in fehl:
        print("nicht im Code: %s %s %s %s" % (r["id"], r["datei"], r["funktion"], r["ausdruck"]))
    print("numerik: %d Zeilen (%s) -> %s" % (len(rows), ", ".join("%s/%s %d" % (k[0], k[1], v)
                                                                 for k, v in sorted(zahl.items())), tsv))
    return 0


if __name__ == "__main__":
    sys.exit(main())

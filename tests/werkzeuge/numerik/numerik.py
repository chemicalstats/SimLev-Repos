#!/usr/bin/env python3
"""tests/werkzeuge/numerik/numerik.py – Liste der Numerikstellen (register/numerik.tsv) erzeugen und prüfen.

    python3 tests/werkzeuge/numerik/numerik.py [--repo R] [--review ORDNER] [--tsv DATEI]
    python3 tests/werkzeuge/numerik/numerik.py [--repo R] [--tsv DATEI] --check
    python3 tests/werkzeuge/numerik/numerik.py [--repo R] [--tsv DATEI] --zeilen      # Stellen mit heutiger Zeile

Eine Zeile je Numerikstelle des Kerns, die Phase 2 umstellt (Tor: jede Abweichung über der Toleranz geht auf eine
gelistete Stelle zurück oder ist ein Befund; ``tests/werkzeuge/numerik/tor.py``). Spalten:

  id        V… Vergleich, S… Summe, P… Produkt, F… Fehlwert (beim Neuerzeugen je Schlüssel beibehalten)
  datei     Kerndatei (``core/…``)
  funktion  umgebende Funktion im Code (Methoden ohne Klasse; in research_vec ``research_vec#<op>``, mehrere
            Operationen mit demselben Abschnitt durch Komma getrennt)
  ausdruck  Vergleich: Ausdruck aus der Review (Leerraum vereinheitlicht); Summe/Produkt/Fehlwert: siehe Regeln
  nr        Vorkommen des Ausdrucks in der Funktion (1 = erstes; nur nötig, wo derselbe Ausdruck mehrfach steht)
  art       vergleich, summe, produkt, fehlwert
  schritt   2b (Summen-/Produktregel) oder 2c (Fehlwert-Regel)
  regel     Herkunft: Review-Tabelle oder Suchregel (siehe unten)
  exporte   erreichte Exporte R und Python zusammen (Kernkarte ``tests/werkzeuge/kernkarte/kernkarte.py``,
            research_vec je Operation)
  r_intern  nicht exportierte R-Funktionen, die die Stelle erreichen (Kernkarte)
  py_intern nicht exportierte Python-Funktionen (Name ohne Modul), die die Stelle erreichen (Kernkarte), z. B.
            ``eigen_sym`` (``simlev._gzu_lib``) oder ``_rolling_returns`` (Dashboard)

Schlüssel: datei + funktion + ausdruck + nr. Zahlen im Ausdruck passen beim Wiederfinden auch auf einen Namen (eine
benannte Konstante ersetzt das Literal), Leerraum zählt nicht.

Herkunft der Zeilen:
  Vergleiche  die steuernden Vergleiche der Review am Code mit Eingang SUMME und Art EXAKT oder VERGLEICH_ZWEI (Tabellen
              05, 06, 08, 10; zusammen 191). Nur beim ersten Erzeugen gelesen (``--review``); danach bleiben die Zeilen
              aus der vorhandenen Tabelle und werden im Code wiedergefunden.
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
zur Kernkarte passen (auch py_intern); sonst Ende 1 mit Liste. Nur Standardbibliothek; liest den Quelltext, baut und startet nichts.
Mit ``--kanten ORDNER`` zusätzlich die Kontrollregel Bindung (``bindung.py``): jeder Export, der eine Bindung ruft,
deren C/C++-Rumpf die Funktion einer Zeile erreicht (Kanten aus dem clang-AST, ``kanten_kern.tsv``), steht in exporte.

Kontrollregel research_vec (in ``--check``, unabhängig davon, ob die Kernkarte den Verteiler zerlegt): Die Zweige
(Funktionen je ``case`` von research_vec) werden aus dem Kerntext bestimmt, die nennenden Funktionen aus der
Sprachschicht (R und Python: Funktionen, die eine Operation wörtlich übergeben, mit wörtlicher Art bzw. als Art-Hülle).
Erreicht ein Zweig, den eine von einem Export aus gerufene nennende Funktion bindet, die Funktion einer Zeile (auch die
Zweigfunktion selbst), so darf exporte nicht leer sein und muss jeden solchen Export enthalten.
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
        self.raw = KK.read(os.path.join(root, rel))
        self.st2 = c_strip_makro(self.raw)          # Kommentare/Zeichenketten leer, Präprozessorzeilen bleiben
        self.st = ohne_praeprozessor(self.st2)      # dazu Präprozessorzeilen leer (gleiche Lage wie st2)
        KK.start_name_pos.clear()
        self.defs = KK.c_functions(self.st)          # (name, zeile, b0, b1), oberste Ebene
        self.kopf = {b0: self.st[KK.start_name_pos.get(b0 - 1, b0):b0] for name, z, b0, b1 in self.defs}
        self.L = KK.Lines(self.st)
        self.rl = self.raw.split("\n")
        self.rv = None
        for name, z, b0, b1 in self.defs:
            if name == "research_vec" and rel.endswith("slk_iba_verteiler.h"):
                self.rv = (b0, rv_spannen(self.st[b0:b1], b0))

    def besitzer(self, pos):
        """-> (Funktionsname, (b0, b1)) oder ("", None); in research_vec ``research_vec#op[,op]``."""
        for name, z, b0, b1 in self.defs:
            if b0 <= pos <= b1:
                if self.rv and name == "research_vec" and b0 == self.rv[0]:
                    for ops, s, e in self.rv[1]:
                        if s <= pos < e:
                            return "research_vec#" + ",".join(str(o) for o in ops), (s, e)
                return name, (b0, b1)
        return "", None

    def zeile(self, pos):
        return self.L.line(pos)

    def bereiche(self, funktion):
        """Rumpfbereiche (b0, b1) einer Funktion (gleichnamige Funktionen in Textfolge zusammen)."""
        if funktion.startswith("research_vec#") and self.rv:
            return [(s, e) for ops, s, e in self.rv[1]
                    if "research_vec#" + ",".join(str(o) for o in ops) == funktion]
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


def rv_spannen(body, off):
    """Abschnitte je case der obersten switch-Ebene von research_vec: [(ops, start, ende)] (absolute Lage);
    durchfallende Marken teilen den folgenden Abschnitt (wie kernkarte.switch_cases)."""
    depth, labels, sw_open, sw_end = 0, [], None, None
    for m in re.finditer(r"[{}]|\bcase\s+(\d+)\s*:|\bdefault\s*:", body):
        tok = m.group(0)
        if tok == "{":
            depth += 1
            if sw_open is None:
                sw_open = depth
        elif tok == "}":
            if depth == sw_open:
                sw_end = m.start()
                break
            depth -= 1
        elif depth == sw_open:
            labels.append((int(m.group(1)) if m.group(1) else None, m.start(), m.end()))
    if sw_end is None:
        sw_end = len(body)
    out, offen = [], []
    for i, (op, s, e) in enumerate(labels):
        end = labels[i + 1][1] if i + 1 < len(labels) else sw_end
        if op is not None:
            offen.append(op)
        if body[e:end].strip():
            if offen:
                out.append((tuple(offen), off + e, off + end))
            offen = []
    return out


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
    """Funktionsname der Review → (name, op oder None)."""
    m = re.match(r"research_vec\s+op\s+(\d+)", f)
    if m:
        return "research_vec", int(m.group(1))
    f = re.sub(r"\s*\(.*\)\s*$", "", f).strip()
    if "::" in f:
        f = f.split("::")[-1]
    return f, None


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
        name, op = review_name(r["funktion"])
        alle = fundstellen(d, r["ausdruck"])
        if op is not None:
            passt = [(p, b) for p, b in alle if b.startswith("research_vec#") and str(op) in b[13:].split(",")]
        else:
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
            if name == "research_vec" and d.rv:
                bes = sorted({d.besitzer(b0 + m.start())[0] for m in
                              re.finditer(r"\blong\s+double\b|\bldouble\b", body)})
            else:
                bes = [name]
            for b in bes:
                rows.append({"datei": rel, "funktion": b, "ausdruck": tok, "nr": "1", "art": art, "schritt": "2b",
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
            if name == "research_vec" and d.rv and gerufen:
                je = collections.defaultdict(set)
                for h in gerufen:
                    for m in re.finditer(r"\b%s\s*\(" % h, body):
                        je[d.besitzer(b0 + m.start())[0]].add(h)
                for b, hs in sorted(je.items()):
                    rows.append({"datei": rel, "funktion": b, "ausdruck": ",".join(h for h in NA_HILFEN if h in hs),
                                 "nr": "1", "art": "fehlwert", "schritt": "2c", "regel": "na_hilfe"})
                continue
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


def zweige(K):
    """research_vec aus dem Kerntext: {op: Funktionen, die der Abschnitt der Operation ruft}."""
    g, out = K.kern.g, {}
    for key in g.by_name.get("research_vec", []):
        t = KK.c_strip(KK.read(os.path.join(K.root, key[0])))
        KK.start_name_pos.clear()
        for name, z, b0, b1 in KK.c_functions(t):
            if name != "research_vec":
                continue
            for op, seg in KK.switch_cases(t[b0:b1]).items():
                for c in sorted(KK.c_calls(seg)):
                    out.setdefault(op, set()).update(k for k in g.resolve(c, key[0]) if k[1] != "research_vec")
    return out


def kontrolle_zweige(K, rows):
    """Kontrollregel research_vec (siehe Kopf): Liste der Probleme."""
    kern, Z, memo = K.kern, zweige(K), {}

    def erreicht(op, art):
        if (op, art) not in memo:
            n = None
            if art is not None and op in getattr(kern, "art_ops", {}):
                n = KK.op_art_node(kern.g.rv_key, op, art)
            out = set()
            if n is not None and n in kern.nodes:
                out = set(kern.closure(n))
            else:
                for b in Z.get(op, ()):
                    out |= kern.closure(b)
            memo[(op, art)] = out
        return memo[(op, art)]

    def nennungen(G, fn, selbst):
        out = {(op, None) for op in G.ops.get(fn, ())}
        out |= set(getattr(G, "opart", {}).get(fn, ()))
        if selbst:
            out |= {(op, None) for op in getattr(G, "ops_eigen", {}).get(fn, ())}
        return out
    soll = collections.defaultdict(set)
    for L in ("R", "Python"):
        G = K.G[L]
        for e in G.exports:
            for key in G.export_keys.get(e, ()):
                for g in G.closure(key):
                    for op, art in nennungen(G, g, g == key):
                        for f in erreicht(op, art):
                            soll[f].add(e)
    probleme = []
    for r in rows:
        if r["funktion"].startswith("research_vec#"):
            keys = [(r["datei"], "research_vec#" + o) for o in r["funktion"][13:].split(",")]
        else:
            keys = [(r["datei"], r["funktion"])]
        ist = {x for x in r["exporte"].split(",") if x}
        fehlt = set().union(*(soll.get(k, set()) for k in keys)) - ist
        if not fehlt:
            continue
        if not ist:
            probleme.append("%s: exporte leer, obwohl %s:%s von einem genannten research_vec-Zweig erreicht wird "
                            "(Exporte: %s)" % (r["id"], r["datei"], r["funktion"], ",".join(sorted(fehlt))))
        else:
            probleme.append("%s: exporte ohne Exporte nennender Funktionen: %s" % (r["id"], ",".join(sorted(fehlt))))
    return probleme


def bezug(karte, r):
    ex, ri, pi = set(), set(), set()
    if r["funktion"].startswith("research_vec#"):
        keys = [(r["datei"], "research_vec#" + o) for o in r["funktion"][13:].split(",")]
    else:
        keys = [(r["datei"], r["funktion"])]
    gefunden = False
    for k in keys:
        kr = karte.get(k)
        if kr is None:
            continue
        gefunden = True
        for c in ("r_exporte", "py_exporte"):
            ex |= {x for x in kr[c].split(",") if x}
        ri |= {x for x in kr["r_intern"].split(",") if x}
        pi |= {x for x in kr["py_intern"].split(",") if x}
    return ",".join(sorted(ex)), ",".join(sorted(ri)), ",".join(sorted(pi)), gefunden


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
        else:
            p = PRAEFIX[r["art"]]
            hoch[p] += 1
            r["id"] = "%s%03d" % (p, hoch[p])


def ordnung(r):
    m = re.match(r"([A-Z])(\d+)$", r["id"])
    return ("VSPF".index(m.group(1)), int(m.group(2))) if m else (9, 0)


def aufbauen(root, alt, review):
    cache = {}

    def dateien(rel):
        if rel not in cache:
            cache[rel] = Datei(root, rel)
        return cache[rel]
    notizen = []
    if alt is not None and any(r["art"] == "vergleich" for r in alt):
        verg = [{c: r.get(c) or "" for c in COLS} for r in alt if r["art"] == "vergleich"]
    else:
        verg, notizen = vergleiche_aus_review(root, review, dateien)
    gen = suchregeln(root, dateien)
    rows = verg + gen
    return rows, notizen, dateien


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
    a = ap.parse_args(argv)
    root = os.path.abspath(a.repo)
    tsv = a.tsv or os.path.join(root, "register", "numerik.tsv")
    alt = lies(tsv)
    if (a.check or a.zeilen) and alt is None:
        print("numerik: %s fehlt" % tsv, file=sys.stderr)
        return 2
    rows, notizen, dateien = aufbauen(root, alt, a.review)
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
        probleme += ["Kontrollregel research_vec: " + p for p in kontrolle_zweige(K, alt)]
        if a.kanten:
            sys.path.insert(0, HERE)
            import bindung
            probleme += ["Kontrollregel Bindung: " + p for p in bindung.kontrolle(K, alt, a.kanten, zweige(K), KK.op_art_node)[0]]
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

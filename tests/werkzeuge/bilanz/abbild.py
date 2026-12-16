#!/usr/bin/env python3
"""Abbild der Ergebnisse (Änderungsbilanz, Schicht 0): rechnet eine feste Fallmenge mit dem Python-Paket des Repos, in
dem diese Datei liegt (``python/`` mit an Ort und Stelle gebauter C-Erweiterung), und legt je Fall die Ergebnisblätter ab.

Aufruf (meist über ``bilanz.py``):

    tests/werkzeuge/bilanz/abbild.py --out ORDNER [--modus quick|voll] [--jobs N] [--zufall ORDNER] [--ref ORDNER]
                                     [--nur MUSTER ...]

Fallmenge:
  * Katalog: alle Fälle der Dateien ``tests/{gleichlauf,fehler,ausgabe}/faelle/*.jsonl.gz`` (Szenario = ein Fall,
    Tabelle = ein Fall je Zeile); Bereich ``<gruppe>/<datei>``.
  * Zufallsfamilien: die Eingaben der abgelegten Referenz ``<zufall>/{quick,full}/<name>_fuzz.jsonl.gz`` (Standard
    ``$SIMLEV_GLEICHLAUF_REF/166``, ohne Variable ``~/gleichlauf_ref/166``; Modus quick bzw. voll = full); Bereich ``fuzz/<name>``. Familien, deren Fälle
    der Gleichlauf-Lauf frisch mit R erzeugt (date, rbase, tariff, ind, cop, vine, Engine-Zufallsfälle, Breite), fehlen:
    ohne R gibt es ihre Eingaben nicht.
  * ``--nur MUSTER``: nur Bereiche, auf die eines der Muster passt (``*`` = beliebige Zeichen).

Blätter je Fall (Pfad -> [Typ, Wert]):
  * Ergebnis: der Baum des R-Ergebnisses im Fall gibt die Pfade vor (wie ``tests/lib/reftree.compare``:
    ``result$feld[[2]]``); je Vektor ein Blatt mit dem Python-Wert (Typ ``num``/``int``/``date``: float64 bitgenau inkl.
    NA, NaN, -0, ±Inf, base64; ``lgl``, ``chr``: Liste), dazu ``@names``, ``@dim``, ``@nrow``, ``@rownames``,
    ``@colnames``, ``@len``. Fehlt der R-Baum (R brach ab) und Python liefert ein Ergebnis, wird das Objekt allgemein
    zerlegt (Mapping, Liste, Tabelle, Reihe, Feld, Attribute). Fehlt ein Teil in Python: Typ ``fehlt``.
  * ``print`` (wenn der Fall Druck prüft), ``output`` (Konsolenausgabe), ``stderr`` (Hinweise über sys.stderr;
    Laufzeitangaben „<Zahl> s“ als „# s“), ``warnings``, ``error`` (Typ und Text der Ausnahme). Texte ohne Repo-Pfad und ohne Zeilennummern.
  * Zeitgrenze je Fall: max(10 s, 4 × Dauer in der Referenz ``--ref``), ohne Referenz 300 s; Überschreiten und Abbruch
    des Prozesses werden als Blatt ``error`` abgelegt, der Lauf geht mit dem nächsten Fall weiter. Ein Prozess je
    Quelle (frischer Zustand, Fälle in Dateireihenfolge), höchstens ``--jobs`` gleichzeitig; über 1900 MB belegter
    Speicher bricht den Fall ab (Blatt ``error``).

Ablage in ``--out``: je Quelle ``<bereich mit __ statt />.jsonl.gz`` (je Zeile ein Fall: ``k`` Kennung, ``i`` Nummer,
``f`` Funktionen je Teil, ``h`` Prüfsumme der Eingaben, ``t`` Sekunden, ``d`` Prüfsumme der Blätter, ``b`` Blätter) und
``meta.json`` (Modus, Quellen mit SHA-256, Fallzahl, Dauer). Ende 0, wenn alle Quellen durchliefen (Fälle mit
Fehlern oder Zeitgrenze zählen als Ergebnis), sonst 2. Python 3.10 oder neuer; der steuernde Teil nur Standardbibliothek.
"""
from __future__ import annotations

import base64
import datetime
import glob
import gzip
import hashlib
import json
import os
import re
import select
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
GRUPPEN = ("gleichlauf", "fehler", "ausgabe")
ZUFALL_STANDARD = os.path.join(os.environ.get("SIMLEV_GLEICHLAUF_REF") or os.path.expanduser("~/gleichlauf_ref"), "166")
MODUS_DIR = {"quick": "quick", "voll": "full"}
# Familien des Gleichlauf-Laufs ohne abgelegte Eingaben (frisch mit R erzeugt), mit Grund
OHNE_R_NICHT = {
    "date": "Formate und Sollwerte erzeugt date_fuzz.R mit dem aktuellen R",
    "rbase": "Eingaben und Sollwerte erzeugt rbase_fuzz.R mit dem aktuellen R",
    "tariff": "nur R (Tarifkern gegen R-Nachbildung)",
    "ind": "Fälle erzeugt ind_fuzz.R mit dem aktuellen R",
    "cop": "Fälle erzeugt cop_fuzz.R mit dem aktuellen R",
    "vine": "Fälle erzeugt vine_fuzz.R mit dem aktuellen R",
    "engine_zufall": "Engine-Zufallsfälle erzeugen engine_faelle.R/engine_stress.R mit dem aktuellen R",
    "breite": "Breitenprüfung erzeugt tests/werkzeuge/breite/<bereich>.R mit dem aktuellen R",
}
ZEIT_MIN, ZEIT_FAKTOR, ZEIT_OHNE_REF = 10.0, 4.0, 300.0
SPEICHER_MB = 1900


# ── Quellen ───────────────────────────────────────────────────────────────

def muster(m):
    """Muster mit ``*`` (beliebige Zeichen, sonst wörtlich) -> regulärer Ausdruck für den ganzen Text."""
    return re.compile(".*".join(re.escape(t) for t in m.split("*")) + r"\Z", re.S)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for b in iter(lambda: fh.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def fuzz_namen():
    """Namen der Zufallsfamilien mit abgelegter Referenz (FUZZ_REF in tests/werkzeuge/gleichlauf/run.py)."""
    p = os.path.join(ROOT, "tests", "werkzeuge", "gleichlauf", "run.py")
    with open(p, encoding="utf-8") as fh:
        txt = fh.read()
    blk = txt[txt.index("FUZZ_REF = ["):]
    blk = blk[: blk.index("\n]")]
    return re.findall(r'^\s*\("(\w+)",\s*\d+,\s*\d+,\s*\d+,\s*"\w+"\)', blk, re.M)


def quellen(modus, zufall, nur=None):
    """Liste der Quellen (bereich, datei) und Liste ausgelassener Familien (name, grund)."""
    out, aus = [], []
    for g in GRUPPEN:
        for p in sorted(glob.glob(os.path.join(ROOT, "tests", g, "faelle", "*.jsonl.gz"))):
            out.append(("%s/%s" % (g, os.path.basename(p)[: -len(".jsonl.gz")]), p))
    d = os.path.join(zufall, MODUS_DIR[modus])
    for name in fuzz_namen():
        p = os.path.join(d, "%s_fuzz.jsonl.gz" % name)
        if os.path.isfile(p):
            out.append(("fuzz/%s" % name, p))
        else:
            aus.append((name, "Referenzdatei fehlt: %s" % p))
    aus += sorted(OHNE_R_NICHT.items())
    if nur:
        rx = [muster(m) for m in nur]
        out = [q for q in out if any(r.match(q[0]) for r in rx)]
    return out, aus


def slug(bereich):
    return bereich.replace("/", "__") + ".jsonl.gz"


# ── Arbeiter: Fälle rechnen ───────────────────────────────────────────────

_PFAD_RX = None
# Laufzeitangaben in Hinweisen (z. B. „… in 0.4 s“, „(12 s)“) schwanken mit der Last: im Blatt stderr als „# s“
DAUER_RX = re.compile(r"(?<![\w.])\d+(?:\.\d+)? s\b")


def _pfad_rx(wurzeln):
    return [
        (re.compile(r'File "[^"]*?([^/"]+)", line \d+'), r'File "\1"'),
    ] + [(re.compile(re.escape(w.rstrip("/")) + r"/(?:[^\s'\"():]*/)?"), "") for w in wurzeln] + [
        (re.compile(r"(?:/[^\s'\"():/]+)+/([^\s'\"():/]+\.(?:py|pyx|so|c|cc|cpp|h|jl|R))"), r"\1"),
        (re.compile(r"(\.(?:py|pyx|c|cc|cpp|h|jl|R)):\d+(?::\d+)?"), r"\1"),
        (re.compile(r"\bline \d+"), "line"),
    ]


_PFAD_WEITERE = {}


def bereinigen(s, wurzeln=()):
    """Text ohne Repo-Pfad und ohne Zeilennummern (Werkzeug- und Python-Fehler nennen Dateien). ``wurzeln``: weitere
    Repo-Orte, die wie der eigene entfernt werden (``bilanz.py`` vergleicht Texte zweier Abbilder nach dieser Regel
    mit den Repos beider Abbilder)."""
    global _PFAD_RX
    if wurzeln:
        k = tuple(sorted(set(wurzeln) | {ROOT}, key=len, reverse=True))
        rxs = _PFAD_WEITERE.get(k)
        if rxs is None:
            rxs = _PFAD_WEITERE[k] = _pfad_rx(k)
    else:
        if _PFAD_RX is None:
            _PFAD_RX = _pfad_rx((ROOT,))
        rxs = _PFAD_RX
    for rx, ers in rxs:
        s = rx.sub(ers, s)
    return s


class Rechner:
    """Rechnet Fälle im Arbeiterprozess (importiert numpy, pandas und simlev aus ROOT/python)."""

    def __init__(self):
        py = os.path.join(ROOT, "python")
        if not glob.glob(os.path.join(py, "simlev", "_ext*.so")):
            raise SystemExit("abbild.py: C-Erweiterung fehlt in %s (cd python && python3 setup.py build_ext --inplace)"
                             % py)
        sys.path.insert(0, py)
        sys.path.insert(0, os.path.join(ROOT, "tests", "lib"))
        import numpy as np
        import pandas as pd
        import simlev
        import reftree
        import faelle
        if not os.path.abspath(simlev.__file__).startswith(py + os.sep):
            raise SystemExit("abbild.py: simlev aus %s statt aus %s" % (simlev.__file__, py))
        self.np, self.pd, self.simlev, self.rt, self.fa = np, pd, simlev, reftree, faelle

    # Werte -> Blätter
    def _numblatt(self, typ, pv):
        np = self.np
        if isinstance(pv, np.ndarray) and pv.dtype == np.float64:
            a, bad = pv, []
        else:
            bad = [i for i, x in enumerate(pv) if x is self.rt._BAD]
            a = np.array([float("nan") if x is self.rt._BAD else x for x in pv], dtype=np.float64)
        b64 = base64.b64encode(np.ascontiguousarray(a, dtype="<f8").tobytes()).decode("ascii")
        if bad:
            return ["numbad", [b64, bad]]
        return [typ, b64]

    def _vec(self, ref, py, path, out):
        rt = self.rt
        t = ref["t"]
        if py is None:
            out[path] = ["none", "None"]
            return
        kind = "num" if t == "int" else t
        try:
            pv = rt._flat(py, kind)
        except Exception as e:  # noqa: BLE001
            out[path] = ["obj", bereinigen("%s: %s" % (type(e).__name__, e))[:300]]
            return
        if kind in ("num", "date"):
            out[path] = self._numblatt(t, pv)
        elif kind == "lgl":
            out[path] = ["lgl", list(pv)]
        else:
            out[path] = ["chr", list(pv)]
        if ref.get("names") is not None:
            pn = rt._names_of(py)
            out[path + "@names"] = ["none", "None"] if pn is None else ["chr", pn]

    def zerlege(self, ref, py, path, out):
        """Python-Objekt entlang des R-Baums zerlegen (Pfade wie reftree.compare)."""
        rt, np, pd = self.rt, self.np, self.pd
        t = ref["t"]
        if t == "skip":
            return
        if py is rt._MISSING:
            if t != "null":
                out[path] = ["fehlt", ""]
            return
        if t == "null":
            if py is None:
                return
            if isinstance(py, (list, tuple, dict, np.ndarray, pd.Series, pd.DataFrame)) and len(py) == 0:
                return
            self.allgemein(py, path, out)
            return
        if t in ("num", "int", "lgl", "chr", "date"):
            self._vec(ref, py, path, out)
            return
        if t == "df":
            names = rt._aslist(ref.get("names"))
            cols = rt._aslist(ref.get("cols")) if ref.get("cols") is not None else []
            if isinstance(py, pd.DataFrame):
                out[path + "@nrow"] = ["int", self._numblatt("int", np.array([float(len(py))]))[1]]
            for nm, c in zip(names, cols):
                self.zerlege(c, rt._get(py, nm), "%s$%s" % (path, nm), out)
            if ref.get("row_names") is not None and isinstance(py, pd.DataFrame) and \
                    not isinstance(py.index, pd.RangeIndex):
                out[path + "@rownames"] = ["chr", [str(x) for x in py.index]]
            return
        if t == "mat":
            if isinstance(py, (pd.DataFrame, np.ndarray)):
                out[path + "@dim"] = ["chr", [str(x) for x in py.shape]]
            typ = ref.get("type", "double")
            kind = {"double": "num", "integer": "int", "logical": "lgl"}.get(typ, "chr")
            self._vec({"t": kind, "v": ref.get("v")}, py, path, out)
            if ref.get("dimnames") is not None and isinstance(py, pd.DataFrame):
                out[path + "@colnames"] = ["chr", [str(x) for x in py.columns]]
                if not isinstance(py.index, pd.RangeIndex):
                    out[path + "@rownames"] = ["chr", [str(x) for x in py.index]]
            return
        if t == "list":
            vals = rt._aslist(ref.get("v")) if ref.get("v") is not None else []
            names = ref.get("names")
            if names is not None:
                for i, (nm, v) in enumerate(zip(rt._aslist(names), vals)):
                    if nm == "":
                        el = py[i] if isinstance(py, (list, tuple)) and i < len(py) else rt._MISSING
                        self.zerlege(v, el, "%s[[%d]]" % (path, i + 1), out)
                    else:
                        self.zerlege(v, rt._get(py, nm), "%s$%s" % (path, nm), out)
                return
            from collections.abc import Mapping
            if isinstance(py, Mapping):
                py = list(py.values())
            if isinstance(py, (pd.Series, np.ndarray)):
                py = list(py)
            if not isinstance(py, (list, tuple)):
                out[path] = ["obj", type(py).__name__]
                return
            out[path + "@len"] = ["int", self._numblatt("int", np.array([float(len(py))]))[1]]
            for i, v in enumerate(vals[: len(py)]):
                self.zerlege(v, py[i], "%s[[%d]]" % (path, i + 1), out)
            return
        out[path] = ["obj", "Knotentyp %s" % t]

    def allgemein(self, py, path, out, tiefe=0):
        """Objekt ohne R-Baum zerlegen (R brach ab, Python liefert ein Ergebnis)."""
        np, pd = self.np, self.pd
        from collections.abc import Mapping
        if len(out) > 5000:
            out[path] = ["obj", "gekürzt"]
            return
        if py is None:
            out[path] = ["none", "None"]
        elif isinstance(py, (bool, np.bool_)):
            out[path] = ["lgl", [bool(py)]]
        elif isinstance(py, (int, float, np.integer, np.floating)):
            out[path] = self._numblatt("num", np.array([float(py)]))
        elif isinstance(py, str):
            out[path] = ["chr", [py]]
        elif isinstance(py, pd.DataFrame):
            out[path + "@nrow"] = ["int", self._numblatt("int", np.array([float(len(py))]))[1]]
            out[path + "@names"] = ["chr", [str(c) for c in py.columns]]
            for c in py.columns:
                self.allgemein(py[c], "%s$%s" % (path, c), out, tiefe + 1)
        elif isinstance(py, pd.Series):
            self.allgemein(py.to_numpy(), path, out, tiefe + 1)
            if not isinstance(py.index, pd.RangeIndex):
                out[path + "@names"] = ["chr", [str(x) for x in py.index]]
        elif isinstance(py, np.ndarray):
            if py.ndim > 1:
                out[path + "@dim"] = ["chr", [str(x) for x in py.shape]]
            a = py.ravel(order="F")
            if a.dtype.kind in "biuf":
                out[path] = self._numblatt("num", a.astype(np.float64))
            elif a.dtype.kind == "M":
                out[path] = self._numblatt("date", self.rt._flat(a, "date"))
            else:
                out[path] = ["chr", [None if x is None else str(x) for x in a]]
        elif isinstance(py, Mapping):
            for k in list(py.keys()):
                self.allgemein(py[k], "%s$%s" % (path, k), out, tiefe + 1)
        elif isinstance(py, (list, tuple)):
            out[path + "@len"] = ["int", self._numblatt("int", np.array([float(len(py))]))[1]]
            for i, v in enumerate(py):
                self.allgemein(v, "%s[[%d]]" % (path, i + 1), out, tiefe + 1)
        elif tiefe < 6 and hasattr(py, "__dict__"):
            out[path + "@klasse"] = ["chr", [type(py).__name__]]
            for k, v in sorted(vars(py).items()):
                if not k.startswith("_") and not callable(v):
                    self.allgemein(v, "%s$%s" % (path, k), out, tiefe + 1)
        else:
            out[path] = ["obj", type(py).__name__]

    # Funktionen der Fälle
    def funktionen(self, code, ns):
        """Aufgerufene SimLev-Funktionen (nach dem Lauf über die Namen in ``ns`` aufgelöst), gesamt (Schlüssel "") und
        je Hilfsfunktion ``_<teil>`` der Szenarien."""
        import ast
        try:
            baum = ast.parse(code)
        except SyntaxError:
            return {"": []}

        def aufloesen(e):
            kette = []
            while isinstance(e, ast.Attribute):
                kette.append(e.attr)
                e = e.value
            if not isinstance(e, ast.Name) or e.id not in ns:
                return None
            obj = ns[e.id]
            for a in reversed(kette):
                try:
                    obj = getattr(obj, a)
                except Exception:  # noqa: BLE001
                    return None
            return obj

        def namen(knoten):
            s = set()
            for n in ast.walk(knoten):
                if isinstance(n, ast.Call):
                    obj = aufloesen(n.func)
                    if obj is None or not callable(obj):
                        continue
                    mod = getattr(obj, "__module__", None) or ""
                    if not isinstance(mod, str) or not mod.startswith("simlev"):
                        continue
                    nm = getattr(obj, "__name__", None)
                    if isinstance(nm, str):
                        s.add(nm)
            return sorted(s)

        out = {"": namen(baum)}
        for n in baum.body:
            if isinstance(n, ast.FunctionDef) and n.name.startswith("_"):
                out[n.name[1:]] = namen(n)
        return out

    def rechne(self, case):
        """Einen Fall (Eingaben aufgelöst) rechnen -> (Blätter, Funktionen)."""
        import contextlib
        import io
        import math
        import warnings
        np, pd, simlev, rt = self.np, self.pd, self.simlev, self.rt
        b = {}
        if case.get("nur") == "jl":
            b["nur_jl"] = ["txt", "nur Julia"]
            return b, {"": []}
        ns = {"simlev": simlev, "np": np, "pd": pd, "math": math}
        err = None
        buf, ebuf = io.StringIO(), io.StringIO()
        with warnings.catch_warnings(record=True) as wl:
            warnings.simplefilter("always")
            try:
                for k, v in (case.get("inputs") or {}).items():
                    ns[k] = rt.decode(v)
                with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(ebuf):
                    exec(case["py"], ns)  # noqa: S102 - Fälle stammen aus dem Repo bzw. der Gleichlauf-Referenz
            except Exception as exc:  # noqa: BLE001
                err = exc
            caught = rt._uniq([bereinigen(str(w.message)) for w in wl])
        fn = self.funktionen(case.get("py") or "", ns)
        b["output"] = ["txt", bereinigen(buf.getvalue())]
        b["stderr"] = ["txt", DAUER_RX.sub("# s", bereinigen(ebuf.getvalue()))]
        b["warnings"] = ["chr", caught]
        if err is not None:
            b["error"] = ["txt", bereinigen("%s: %s" % (type(err).__name__, err))]
            return b, fn
        if "result" not in ns:
            b["result"] = ["fehlt", "result nicht gesetzt"]
            return b, fn
        res = ns["result"]
        try:
            if case.get("result") is not None and not case.get("error"):
                self.zerlege(case["result"], res, "result", b)
            else:
                self.allgemein(res, "result", b)
        except Exception as exc:  # noqa: BLE001
            b["result@werkzeug"] = ["txt", bereinigen("%s: %s" % (type(exc).__name__, exc))]
        if case.get("print") is not None:
            pbuf = io.StringIO()
            with warnings.catch_warnings():
                warnings.simplefilter("ignore")
                try:
                    with contextlib.redirect_stdout(pbuf):
                        print(res)
                    b["print"] = ["txt", pbuf.getvalue()]
                except Exception as exc:  # noqa: BLE001
                    b["print"] = ["txt", bereinigen("Fehler: %s: %s" % (type(exc).__name__, exc))]
        return b, fn


def eingabe_hash(case):
    h = hashlib.sha1()
    h.update(json.dumps([case.get("py"), case.get("inputs"), case.get("nur")], sort_keys=True,
                        separators=(",", ":")).encode("utf-8"))
    return h.hexdigest()[:16]


def blatt_hash(b):
    return hashlib.sha1(json.dumps(b, sort_keys=True, separators=(",", ":")).encode("ascii")).hexdigest()


def einheiten(fa, path):
    """Fälle einer Quelle in Dateireihenfolge: (Nummer, Kennung, Fall mit aufgelösten Eingaben, Teile)."""
    strom = fa.bereich_strom(path)
    store = next(strom).get("inputs") or {}
    i = 0
    gesehen = {}
    for c in strom:
        if "tabelle" in c:
            fl = [(rc, "%s/%s" % (c.get("module"), rc["id"])) for rc in fa.zeilen(c, store)]
        else:
            fl = [(fa.aufloesen(c, store), fa.kennung(c))]
        for rc, key in fl:
            n = gesehen.get(key, 0)
            gesehen[key] = n + 1
            if n:
                key = "%s#%d" % (key, n + 1)
            teile = c.get("teile")
            teile = [teile] if isinstance(teile, str) else (teile or [])
            yield i, key, rc, teile
            i += 1


def arbeiter():
    """Arbeiterprozess: liest je Zeile einen Auftrag {"datei", "ab"} von stdin, meldet je Fall {"s": i, "k": key} vor
    und {"e": i, "r": Satz} nach dem Rechnen, am Ende {"fertig": n}. Protokoll auf einem eigenen Dateideskriptor; die
    Standardausgabe (auch aus C) geht ins Leere."""
    proto = os.fdopen(os.dup(1), "w", encoding="utf-8")
    nul = os.open(os.devnull, os.O_WRONLY)
    os.dup2(nul, 1)
    r = Rechner()

    def send(o):
        proto.write(json.dumps(o, separators=(",", ":")) + "\n")
        proto.flush()

    send({"bereit": 1})
    for ln in sys.stdin:
        if not ln.strip():
            continue
        a = json.loads(ln)
        n = 0
        for i, key, case, teile in einheiten(r.fa, a["datei"]):
            n += 1
            if i < a["ab"]:
                continue
            send({"s": i, "k": key})
            t0 = time.perf_counter()
            try:
                b, fn = r.rechne(case)
            except Exception as exc:  # noqa: BLE001
                b, fn = {"error": ["txt", bereinigen("Werkzeugfehler %s: %s" % (type(exc).__name__, exc))]}, {"": []}
            dt = time.perf_counter() - t0
            fn = {k: v for k, v in fn.items() if k == "" or k in teile}
            rec = {"k": key, "i": i, "f": fn, "h": eingabe_hash(case), "t": round(dt, 6), "d": blatt_hash(b), "b": b}
            proto.write('{"e":%d,"t":%r,"r":%s}\n' % (i, round(dt, 6), json.dumps(rec, separators=(",", ":"))))
            proto.flush()
        send({"fertig": n})


# ── Steuerung ─────────────────────────────────────────────────────────────

class Zeilenleser:
    """Zeilen aus einem Dateideskriptor mit Zeitgrenze (ohne Pufferung von Python, damit select gilt)."""

    def __init__(self, fd):
        self.fd, self.stueck, self.fertig, self.eof = fd, [], [], False

    def zeile(self, timeout):
        """Nächste Zeile (bytes) oder None nach ``timeout`` s; b"" bei Dateiende."""
        ende = time.monotonic() + timeout
        while not self.fertig:
            if self.eof:
                return b""
            rest = ende - time.monotonic()
            if rest <= 0:
                return None
            r, _, _ = select.select([self.fd], [], [], rest)
            if not r:
                return None
            d = os.read(self.fd, 1 << 20)
            if not d:
                self.eof = True     # unvollständige letzte Zeile zählt nicht
                continue
            while d:
                j = d.find(b"\n")
                if j < 0:
                    self.stueck.append(d)
                    break
                self.stueck.append(d[: j + 1])
                self.fertig.append(b"".join(self.stueck))
                self.stueck = []
                d = d[j + 1:]
        return self.fertig.pop(0)


def rss_mb(pid):
    try:
        with open("/proc/%d/status" % pid) as fh:
            for ln in fh:
                if ln.startswith("VmRSS:"):
                    return int(ln.split()[1]) / 1024.0
    except OSError:
        pass
    return 0.0


def starte_arbeiter(log):
    env = dict(os.environ, LC_ALL="C.UTF-8", PYTHONDONTWRITEBYTECODE="1")
    p = subprocess.Popen([sys.executable, "-I", "-B", os.path.abspath(__file__), "--arbeiter"], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=log, env=env, cwd=ROOT)
    return p, Zeilenleser(p.stdout.fileno())


def beende(p):
    try:
        p.kill()
    except OSError:
        pass
    try:
        p.wait(timeout=30)
    except subprocess.TimeoutExpired:
        pass


def rechne_quelle(bereich, datei, ziel, ref_t, log, melde):
    """Eine Quelle in einem Arbeiterprozess rechnen (bei Zeitgrenze, Speichergrenze oder Abbruch neuer Prozess ab dem
    nächsten Fall). Schreibt ``ziel``; liefert eine Zusammenfassung."""
    t_start = time.time()
    stat = {"faelle": 0, "zeitgrenze": 0, "speicher": 0, "abbruch": 0, "sekunden": 0.0}
    ab = 0
    tmp = ziel + ".tmp"
    with gzip.open(tmp, "wb", compresslevel=6) as out:
        def schreibe(rec):
            out.write(rec if isinstance(rec, bytes) else (json.dumps(rec, separators=(",", ":")) + "\n").encode())
            stat["faelle"] += 1

        def ersatz(i, key, text):
            b = {"error": ["txt", text]}
            schreibe({"k": key, "i": i, "f": {"": []}, "h": "", "t": None, "d": blatt_hash(b), "b": b})

        while True:
            p, rd = starte_arbeiter(log)
            fertig = False
            try:
                ln = rd.zeile(600)
                if not ln or json.loads(ln).get("bereit") != 1:
                    raise RuntimeError("Arbeiter startet nicht (Protokoll %s)" % log.name)
                p.stdin.write((json.dumps({"datei": datei, "ab": ab}) + "\n").encode())
                p.stdin.close()
                lauf = None   # (i, key, start, grenze)
                while True:
                    if lauf is None:
                        ln = rd.zeile(600)
                        if ln is None:
                            raise RuntimeError("Arbeiter ohne Meldung (%s)" % bereich)
                    else:
                        warte = max(0.0, min(1.0, lauf[2] + lauf[3] - time.monotonic()))
                        ln = rd.zeile(warte)
                        if ln is None:
                            if time.monotonic() > lauf[2] + lauf[3]:
                                stat["zeitgrenze"] += 1
                                ersatz(lauf[0], lauf[1], "Zeitgrenze überschritten")
                                ab = lauf[0] + 1
                                melde("Zeitgrenze %s %s (%.0f s)" % (bereich, lauf[1], lauf[3]))
                                break
                            if rss_mb(p.pid) > SPEICHER_MB:
                                stat["speicher"] += 1
                                ersatz(lauf[0], lauf[1], "Speichergrenze überschritten")
                                ab = lauf[0] + 1
                                melde("Speichergrenze %s %s" % (bereich, lauf[1]))
                                break
                            continue
                    if ln == b"":
                        if lauf is None:
                            raise RuntimeError("Arbeiter endet ohne Fall (%s)" % bereich)
                        rc = p.wait()
                        stat["abbruch"] += 1
                        ersatz(lauf[0], lauf[1], "Abbruch des Prozesses (Rückgabe %s)" % rc)
                        ab = lauf[0] + 1
                        melde("Abbruch %s %s (Rückgabe %s)" % (bereich, lauf[1], rc))
                        break
                    if ln.startswith(b'{"e":'):
                        j = ln.index(b',"r":')
                        kopf = json.loads(ln[:j] + b"}")
                        schreibe(ln[j + 5:-2] + b"\n")
                        stat["sekunden"] += kopf["t"] or 0.0
                        lauf = None
                        continue
                    m = json.loads(ln)
                    if "s" in m:
                        tr = ref_t.get(m["k"])
                        grenze = ZEIT_OHNE_REF if tr is None else max(ZEIT_MIN, ZEIT_FAKTOR * tr)
                        lauf = (m["s"], m["k"], time.monotonic(), grenze)
                    elif "fertig" in m:
                        fertig = True
                        break
            finally:
                beende(p)
            if fertig:
                break
    os.replace(tmp, ziel)
    stat["dauer"] = round(time.time() - t_start, 1)
    stat["sekunden"] = round(stat["sekunden"], 3)
    return stat


def lies_ref_zeiten(refdir, bereich):
    """Dauer je Fall aus einem früheren Abbild (für die Zeitgrenze)."""
    out = {}
    if not refdir:
        return out
    p = os.path.join(refdir, slug(bereich))
    if not os.path.isfile(p):
        return out
    with gzip.open(p, "rt", encoding="utf-8") as fh:
        for ln in fh:
            m = re.search(r'"t":(null|[0-9.eE+-]+)', ln)
            k = re.match(r'\{"k":("(?:[^"\\]|\\.)*")', ln)
            if m and k and m.group(1) != "null":
                out[json.loads(k.group(1))] = float(m.group(1))
    return out


def abbild(out, modus="quick", jobs=2, zufall=ZUFALL_STANDARD, ref=None, nur=None, quellen_liste=None,
           melde=print):
    """Abbild nach ``out`` (Ordner wird angelegt). ``quellen_liste``: [(bereich, datei)] statt der Standardmenge.
    Liefert meta (dict); Ende mit Fehler über Ausnahme."""
    os.makedirs(out, exist_ok=True)
    if quellen_liste is None:
        qs, aus = quellen(modus, zufall, nur)
    else:
        qs, aus = quellen_liste, []
    meta = {"format": 1, "modus": modus, "erstellt": datetime.datetime.now().isoformat(timespec="seconds"),
            "repo": ROOT, "zufall": zufall, "jobs": jobs, "ausgelassen": aus, "quellen": []}
    try:
        with open(os.path.join(ROOT, "python", "simlev", "__init__.py"), encoding="utf-8") as fh:
            m = re.search(r'^__version__ = "([^"]+)"', fh.read(), re.M)
            meta["simlev"] = m.group(1) if m else None
    except OSError:
        meta["simlev"] = None
    t0 = time.time()
    # längste Quellen zuerst (Dauer im Referenzabbild, sonst Dateigröße)
    plan = []
    for bereich, datei in qs:
        rt = lies_ref_zeiten(ref, bereich)
        gew = sum(rt.values()) if rt else os.path.getsize(datei) / 2e5
        plan.append((gew, bereich, datei, rt))
    plan.sort(key=lambda x: -x[0])
    ergebnisse, fehler = {}, []
    lock = threading.Lock()
    log = open(os.path.join(out, "arbeiter.log"), "ab")

    def nimm():
        with lock:
            return plan.pop(0) if plan else None

    def lauf():
        while True:
            it = nimm()
            if it is None:
                return
            _, bereich, datei, rt = it
            try:
                st = rechne_quelle(bereich, datei, os.path.join(out, slug(bereich)), rt, log, melde)
                st.update(bereich=bereich, datei=datei, sha256=sha256(datei), abbild=slug(bereich))
                with lock:
                    ergebnisse[bereich] = st
                melde("ok  %-34s %6d Fälle %7.1f s" % (bereich, st["faelle"], st["dauer"]))
            except Exception as e:  # noqa: BLE001
                with lock:
                    fehler.append((bereich, repr(e)))
                melde("FEHLER %s: %r" % (bereich, e))

    th = [threading.Thread(target=lauf) for _ in range(max(1, jobs))]
    for t in th:
        t.start()
    for t in th:
        t.join()
    log.close()
    meta["quellen"] = [ergebnisse[b] for b, _ in qs if b in ergebnisse]
    meta["fehler"] = fehler
    meta["dauer"] = round(time.time() - t0, 1)
    meta["faelle"] = sum(q["faelle"] for q in meta["quellen"])
    with open(os.path.join(out, "meta.json"), "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=1)
    if fehler:
        raise RuntimeError("Quellen gescheitert: %s" % ", ".join(b for b, _ in fehler))
    return meta


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if argv[:1] == ["--arbeiter"]:
        arbeiter()
        return 0
    import argparse
    ap = argparse.ArgumentParser(description="Abbild der Ergebnisse (Änderungsbilanz)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--modus", choices=("quick", "voll"), default="quick")
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--zufall", default=ZUFALL_STANDARD)
    ap.add_argument("--ref", default=None, help="früheres Abbild (Zeitgrenze je Fall)")
    ap.add_argument("--nur", nargs="*", default=None)
    a = ap.parse_args(argv)
    try:
        meta = abbild(os.path.abspath(a.out), a.modus, a.jobs, a.zufall, a.ref, a.nur)
    except RuntimeError as e:
        print("abbild.py: %s" % e, file=sys.stderr)
        return 2
    print("Abbild %s: %d Quellen, %d Fälle, %.0f s" % (a.out, len(meta["quellen"]), meta["faelle"], meta["dauer"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())

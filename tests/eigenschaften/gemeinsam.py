"""Gemeinsame Hilfen der Eigenschaftstests (tests/eigenschaften).

Eine Eigenschaft ist ein Gesetz, das ohne Sollwert gilt (Abschneiden, Skalierung, Grenzfall, Vertauschung, Bilanz,
Zielerreichung, Störung). Jede Gruppe ist ein Modul ``tests/eigenschaften/<gruppe>.py`` mit

    BUCHSTABE = "E"          # Kennbuchstabe, jede id beginnt mit "<BUCHSTABE>-"
    GRUPPE = "Engine"        # Name der Gruppe in der Ausgabe

und Eigenschaften, die mit dem Dekorator ``eigenschaft`` angemeldet werden:

    @eigenschaft("E-03", gesetz="...", quelle="Strategie 5.2 (Skalierung)", gilt="heute",
                 felder={"worth": toleranz(c=16)}, bausteine=["engine_core_impl.h:Engine"])
    def _(k):                       # k: Kontext
        for s in k.startwerte():
            ...
            k.vergleiche("worth", a, b, fall=f"Startwert {s}", kappa=n)

``run.py`` findet die Module selbst und wertet aus: OK, ERWARTET (bekannt verletzt, ``gilt = "erwartet"`` mit
Verweis), VERSTOSS (unerwartet verletzt oder Ausnahme), MANGEL (Voraussetzung fehlt, ``k.mangel()``), BEHOBEN
(erwartet verletzt, aber erfüllt: Verweis prüfen; kein Fehler).

Gruppen ändern diese Datei und ``run.py`` nicht; was fehlt, gehört in die Gruppe selbst.

Übersicht der Hilfen:
- Feldarten: ``gleich()``, ``toleranz(schranke | c=, bezug=)``, ``optimum(ziel, schranke | c=, bezug=)``.
- Kontext ``k``: ``startwerte(kurz, voll)``, ``rng(s)``, ``anzahl(kurz, voll)``, ``vergleiche(feld, a, b, kappa=)``,
  ``pruefe(bedingung, feld, text)``, ``verletzt(...)``, ``bricht_ab(feld, f, ..., enthaelt=)``, ``mangel(text)``,
  ``umgebung(name)`` (fehlt sie: MANGEL), ``notiz(text)``.
- Daten: ``kurse``, ``renditen``, ``signale``, ``handelstage``, ``kalendertage``, ``kopie``.
- Abschneiden, Skalieren, Vertauschen, Stören: ``abschneiden``, ``ab_index``, ``skaliere``, ``vertausche_spalten``,
  ``vertausche_dict``, ``stoere``, ``stoere_spalten`` (relativ 1e-13), ``streuung``.
- Kondition (Schranke = c · κ · eps): ``kappa_schranke``, ``kappa_kette``, ``kappa_summe``, ``kappa_schaetzer``
  (2 · max|x| / sd(Δx) im Schätzfenster, Risikoanlagen ohne sichere Anlage), ``kappa_stoerung``.
- Zufall: ``mc_schranke`` (z · sd / √n), ``gleichverteilt`` (Chi-Quadrat-p-Wert).
- Bilanz: ``summe`` (genau), ``bilanz(k, feld, links, rechts)``.
- Aufrufe: ``ruf(f, ...)`` (Ergebnis, Meldungen), ``still()``, ``drucktext(obj)``.
"""
from __future__ import annotations

import contextlib
import datetime as _dt
import hashlib
import io
import math
import os
import re
import warnings
from dataclasses import dataclass, field
from typing import Any, Callable

import numpy as np

EPS = float(np.finfo(float).eps)          # 2.220446e-16
STOERUNG = 1e-13                          # relative Störung des Störungstests (Strategie 5.3)
STABIL = 1e-12                            # Streuung, bis zu der eine Rechnung als stabil gilt (Strategie 5.3)
GILT = ("heute", "erwartet")
FELDARTEN = ("gleich", "toleranz", "optimum")


# ---------------------------------------------------------------------------------------------------------------------
# Feldarten
# ---------------------------------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Feldart:
    """Wie ein Feld verglichen wird.

    art = "gleich": bitgenau (NaN = NaN, -0 = +0, gleiche Form).
    art = "toleranz": |a - b| <= s * Bezug, mit s = ``schranke`` oder s = c * kappa * EPS (kappa beim Vergleich
        angeben); Bezug nach ``bezug``: "element" max(|a_i|, |b_i|), "feld" max über das ganze Feld, "eins"
        max(1, |a_i|, |b_i|) (Kernvertrag Regel 7).
    art = "optimum": verglichen wird der Zielfunktionswert ``ziel(x)`` statt des Arguments x; Gleichstand im
        Argument ist zulässig. Verletzt, wenn sich die Zielwerte um mehr als s * Bezug unterscheiden; Bezug nach
        ``bezug``: "eins" (Standard) max(1, |f_a|, |f_b|), "element" max(|f_a|, |f_b|) für Zielwerte, die klein
        gegen 1 sind (Varianz, Risiko). Sind beide Zielwerte NaN, gilt das Feld als gleich.
    """
    art: str
    schranke: float | None = None
    c: float | None = None
    bezug: str = "element"
    ziel: Callable[[Any], float] | None = None

    def text(self) -> str:
        if self.art == "gleich":
            return "gleich"
        if self.art == "toleranz":
            s = f"{self.schranke:g}" if self.schranke is not None else f"{self.c:g}·κ·eps"
            return f"toleranz({s}, {self.bezug})"
        s = f"{self.schranke:g}" if self.schranke is not None else f"{self.c:g}·κ·eps"
        return f"optimum({s})" if self.bezug == "eins" else f"optimum({s}, {self.bezug})"

    def grenze(self, kappa: float | None) -> float:
        if self.schranke is not None:
            return float(self.schranke)
        if self.c is None:
            raise ValueError("Feldart ohne Schranke und ohne c")
        if kappa is None:
            raise ValueError(f"{self.text()}: kappa fehlt beim Vergleich")
        return float(self.c) * float(kappa) * EPS


def gleich() -> Feldart:
    return Feldart("gleich")


def toleranz(schranke: float | None = None, *, c: float | None = None, bezug: str = "element") -> Feldart:
    if (schranke is None) == (c is None):
        raise ValueError("toleranz: genau eines von schranke und c angeben")
    if bezug not in ("element", "feld", "eins"):
        raise ValueError("toleranz: bezug muss element, feld oder eins sein")
    return Feldart("toleranz", schranke=schranke, c=c, bezug=bezug)


def optimum(ziel: Callable[[Any], float], schranke: float | None = None, *, c: float | None = None,
            bezug: str = "eins") -> Feldart:
    if (schranke is None) == (c is None):
        raise ValueError("optimum: genau eines von schranke und c angeben")
    if bezug not in ("eins", "element"):
        raise ValueError("optimum: bezug muss eins oder element sein")
    return Feldart("optimum", schranke=schranke, c=c, bezug=bezug, ziel=ziel)


# ---------------------------------------------------------------------------------------------------------------------
# Eigenschaft und Anmeldung
# ---------------------------------------------------------------------------------------------------------------------

_ID = re.compile(r"^[A-Z]-\d{2}[a-z]?$")


@dataclass
class Eigenschaft:
    id: str
    gruppe: str
    gesetz: str
    quelle: str
    gilt: str
    verweis: str
    felder: dict
    bausteine: list
    funktion: Callable
    nur_voll: bool = False
    modul: str = ""


_ANGEMELDET: list[Eigenschaft] = []


def eigenschaft(id: str, *, gesetz: str, quelle: str, gilt: str = "heute", verweis: str = "",
                felder: dict | None = None, bausteine: list | None = None, nur_voll: bool = False):
    """Dekorator: meldet eine Eigenschaft an (Datensatz wie in KATALOG.md)."""
    if not _ID.match(id):
        raise ValueError(f"{id}: Kennung muss <Buchstabe>-<Nr>[Zusatz] sein, z. B. E-04 oder P-04g")
    if gilt not in GILT:
        raise ValueError(f"{id}: gilt muss heute oder erwartet sein")
    if gilt == "erwartet" and not verweis.strip():
        raise ValueError(f"{id}: gilt = erwartet braucht einen Verweis (Bündel/Frage)")
    if not gesetz.strip() or not quelle.strip():
        raise ValueError(f"{id}: Gesetz und Quelle sind Pflicht")
    felder = dict(felder or {})
    for k, v in felder.items():
        if not isinstance(v, Feldart):
            raise ValueError(f"{id}: Feld {k}: Feldart mit gleich()/toleranz()/optimum() angeben")

    def deko(f):
        _ANGEMELDET.append(Eigenschaft(id=id, gruppe="", gesetz=gesetz.strip(), quelle=quelle.strip(), gilt=gilt,
                                       verweis=verweis.strip(), felder=felder, bausteine=list(bausteine or []),
                                       funktion=f, nur_voll=nur_voll, modul=f.__module__))
        return f
    return deko


def angemeldet() -> list[Eigenschaft]:
    return list(_ANGEMELDET)


# ---------------------------------------------------------------------------------------------------------------------
# Kontext eines Laufs
# ---------------------------------------------------------------------------------------------------------------------

class Mangel(Exception):
    """Voraussetzung fehlt (z. B. Spracheinstellung); Ergebnis MANGEL statt VERSTOSS."""


@dataclass
class Abweichung:
    feld: str
    fall: str
    text: str
    verhaeltnis: float = math.inf     # Abweichung / Schranke (inf bei "gleich" oder Bedingung)


@dataclass
class Kontext:
    e: Eigenschaft
    kurz: bool = True
    abweichungen: list = field(default_factory=list)
    notizen: list = field(default_factory=list)
    vergleiche_n: int = 0
    max_verhaeltnis: float = 0.0       # größtes Abweichung/Schranke über alle Toleranzvergleiche (auch erfüllte)

    # --- Umfang -------------------------------------------------------------------------------------------------
    def anzahl(self, kurz: int, voll: int) -> int:
        return kurz if self.kurz else voll

    def startwerte(self, kurz: int = 3, voll: int = 12) -> list[int]:
        """Feste Startwerte je Eigenschaft (aus der id abgeleitet, unabhängig von der Reihenfolge der Läufe)."""
        h = int(hashlib.sha256(self.e.id.encode()).hexdigest()[:8], 16)
        return [h + 7919 * i for i in range(self.anzahl(kurz, voll))]

    def rng(self, startwert: int) -> np.random.Generator:
        return np.random.default_rng(startwert)

    # --- Ergebnisse ----------------------------------------------------------------------------------------------
    def mangel(self, text: str):
        raise Mangel(text)

    def umgebung(self, name: str) -> str:
        """Wert einer Umgebungsvariable; fehlt sie, MANGEL."""
        v = os.environ.get(name, "")
        if not v:
            raise Mangel(f"Umgebungsvariable {name} fehlt")
        return v

    def notiz(self, text: str):
        self.notizen.append(text)

    def verletzt(self, feld: str, text: str, fall: str = ""):
        """Gesetz als Bedingung verletzt (Ungleichung, Struktur)."""
        self.abweichungen.append(Abweichung(feld, fall, text))

    def pruefe(self, bedingung: bool, feld: str, text: str, fall: str = "") -> bool:
        self.vergleiche_n += 1
        if not bool(bedingung):
            self.verletzt(feld, text, fall)
            return False
        return True

    def bricht_ab(self, feld: str, f: Callable, *args, enthaelt: str | None = None, fall: str = "", **kw) -> bool:
        """Gesetz „bricht ab“: f(*args, **kw) muss mit einer Ausnahme enden (Text enthält ``enthaelt``, falls gesetzt)."""
        self.vergleiche_n += 1
        try:
            with still():
                f(*args, **kw)
        except Exception as ex:  # noqa: BLE001
            if enthaelt is not None and enthaelt not in str(ex):
                self.verletzt(feld, f"Abbruch ohne „{enthaelt}“: {str(ex)[:120]}", fall)
                return False
            return True
        self.verletzt(feld, "kein Abbruch", fall)
        return False

    def vergleiche(self, feld: str, a: Any, b: Any, *, fall: str = "", kappa: float | None = None,
                   art: Feldart | None = None) -> bool:
        """Vergleicht a (Ausgangslage) und b (veränderte Lage) nach der Feldart des Felds (oder ``art``)."""
        fa = art if art is not None else self.e.felder.get(feld)
        if fa is None:
            raise ValueError(f"{self.e.id}: Feld {feld} hat keine Feldart (felder= in eigenschaft())")
        self.vergleiche_n += 1
        if fa.art == "optimum":
            fa_, fb_ = float(fa.ziel(a)), float(fa.ziel(b))
            s = fa.grenze(kappa)
            d = abs(fa_ - fb_)
            ref = max(abs(fa_), abs(fb_)) if fa.bezug == "element" else max(1.0, abs(fa_), abs(fb_))
            v = d / (s * ref) if s * ref > 0 else (0.0 if d == 0 else math.inf)
            self.max_verhaeltnis = max(self.max_verhaeltnis, v if math.isfinite(v) else 0.0)
            if not (d <= s * ref) and not (math.isnan(fa_) and math.isnan(fb_)):
                self.abweichungen.append(Abweichung(feld, fall, f"Zielwert {fa_!r} gegen {fb_!r} "
                                                                f"(Abstand {d:.3g}, Schranke {s * ref:.3g})", v))
                return False
            return True
        ta, tb = _flach(a, feld), _flach(b, feld)
        if set(ta) != set(tb):
            fehlt = sorted(set(ta) ^ set(tb))[:4]
            self.verletzt(feld, f"Struktur verschieden (Teile {fehlt})", fall)
            return False
        ok = True
        for teil in ta:
            x, y = ta[teil], tb[teil]
            name = feld + teil
            if isinstance(x, np.ndarray) or isinstance(y, np.ndarray):
                x, y = np.asarray(x), np.asarray(y)
                if x.shape != y.shape:
                    self.verletzt(name, f"Form {x.shape} gegen {y.shape}", fall)
                    ok = False
                    continue
                if x.dtype.kind not in "fiub" or y.dtype.kind not in "fiub":
                    if not np.array_equal(x.astype(object), y.astype(object)):
                        i = int(np.flatnonzero(x.astype(object) != y.astype(object))[0])
                        self.verletzt(name, f"Wert verschieden an Stelle {i}: {x.flat[i]!r} gegen {y.flat[i]!r}", fall)
                        ok = False
                    continue
                ok &= self._zahlen(name, x.astype(float), y.astype(float), fa, kappa, fall)
            elif isinstance(x, (float, int, np.floating, np.integer, bool, np.bool_)) and \
                    isinstance(y, (float, int, np.floating, np.integer, bool, np.bool_)):
                ok &= self._zahlen(name, np.array([float(x)]), np.array([float(y)]), fa, kappa, fall)
            else:
                if x != y and not (_ist_na(x) and _ist_na(y)):
                    self.verletzt(name, f"{x!r} gegen {y!r}", fall)
                    ok = False
        return bool(ok)

    def _zahlen(self, name, x, y, fa: Feldart, kappa, fall) -> bool:
        nx, ny = np.isnan(x), np.isnan(y)
        if not np.array_equal(nx, ny):
            i = int(np.flatnonzero(nx != ny)[0])
            self.verletzt(name, f"NA verschieden an Stelle {i}: {x.flat[i]!r} gegen {y.flat[i]!r}", fall)
            return False
        m = ~nx
        x, y = x[m], y[m]
        if fa.art == "gleich":
            ne = x != y
            if ne.any():
                i = int(np.flatnonzero(ne)[0])
                d = np.abs(x - y)
                rel = float(np.max(d / np.maximum(np.abs(x), np.abs(y)).clip(min=np.finfo(float).tiny)))
                self.verletzt(name, f"{int(ne.sum())} von {x.size} Werten nicht bitgleich, erste Stelle {i}: "
                                    f"{x[i]!r} gegen {y[i]!r} (größte rel. Abw. {rel:.3g})", fall)
                return False
            return True
        s = fa.grenze(kappa)
        inf_x, inf_y = np.isinf(x), np.isinf(y)
        if not np.array_equal(x[inf_x | inf_y], y[inf_x | inf_y]):
            self.verletzt(name, "unendliche Werte verschieden", fall)
            return False
        f = ~(inf_x | inf_y)
        x, y = x[f], y[f]
        if x.size == 0:
            return True
        d = np.abs(x - y)
        if fa.bezug == "element":
            ref = np.maximum(np.abs(x), np.abs(y))
        elif fa.bezug == "feld":
            ref = np.full_like(x, max(float(np.max(np.abs(x))), float(np.max(np.abs(y)))))
        else:
            ref = np.maximum(1.0, np.maximum(np.abs(x), np.abs(y)))
        lim = s * ref
        with np.errstate(divide="ignore", invalid="ignore"):
            v = np.where(lim > 0, d / lim, np.where(d == 0, 0.0, np.inf))
        vm = float(np.max(v))
        if math.isfinite(vm):
            self.max_verhaeltnis = max(self.max_verhaeltnis, vm)
        if vm > 1:
            i = int(np.argmax(v))
            self.abweichungen.append(Abweichung(
                name, fall, f"{int((v > 1).sum())} von {x.size} Werten über der Schranke, größte an Stelle {i}: "
                            f"{x[i]!r} gegen {y[i]!r} (Abw. {d[i]:.3g}, Schranke {lim[i]:.3g})", vm))
            return False
        return True


def _ist_na(v) -> bool:
    try:
        return v is None or (isinstance(v, float) and math.isnan(v)) or bool(v != v)
    except Exception:
        return False


def _flach(v: Any, pfad: str = "") -> dict:
    """Zerlegt verschachtelte Ergebnisse (dict, Liste, DataFrame, Series, Arrays) in Blätter {Teilpfad: Wert}."""
    import pandas as pd
    out: dict = {}

    def geh(x, p):
        if isinstance(x, pd.DataFrame):
            for c in x.columns:
                geh(x[c], f"{p}${c}")
            if x.shape[1] == 0:
                out[p + "$<leer>"] = np.zeros((x.shape[0], 0))
            return
        if isinstance(x, pd.Series):
            vals = x.to_numpy()
            if vals.dtype == object:
                try:
                    vals = vals.astype(float)
                except (TypeError, ValueError):
                    pass
            out[p] = vals
            return
        if isinstance(x, dict) or (hasattr(x, "keys") and hasattr(x, "__getitem__") and not isinstance(x, np.ndarray)):
            for k in x.keys():
                geh(x[k], f"{p}${k}")
            return
        if isinstance(x, np.ndarray):
            if x.dtype.kind == "M":
                x = x.astype("datetime64[D]").astype(np.int64)
            elif x.dtype == object and x.size and isinstance(x.flat[0], _dt.date):
                x = np.array([np.nan if v is None else v.toordinal() for v in x.flat], dtype=float).reshape(x.shape)
            out[p] = x
            return
        if isinstance(x, (list, tuple)):
            if x and all(isinstance(e, _dt.date) for e in x):
                out[p] = np.array([float(e.toordinal()) for e in x])
            elif all(isinstance(e, (int, float, bool, np.integer, np.floating, np.bool_)) or e is None for e in x):
                out[p] = np.array([np.nan if e is None else e for e in x], dtype=float)
            else:
                for i, e in enumerate(x):
                    geh(e, f"{p}[{i}]")
            return
        if isinstance(x, _dt.date):
            out[p] = float(x.toordinal())
            return
        out[p] = x

    geh(v, "")
    return out


# ---------------------------------------------------------------------------------------------------------------------
# Daten
# ---------------------------------------------------------------------------------------------------------------------

def handelstage(n: int, start: str = "2015-01-02") -> list:
    """n Tage Montag bis Freitag ab ``start`` (datetime.date)."""
    d = _dt.date.fromisoformat(start)
    out = []
    while len(out) < n:
        if d.weekday() < 5:
            out.append(d)
        d += _dt.timedelta(days=1)
    return out


def kalendertage(n: int, start: str = "2015-01-01") -> list:
    d = _dt.date.fromisoformat(start)
    return [d + _dt.timedelta(days=i) for i in range(n)]


def kurse(rng: np.random.Generator, n: int, anlagen=("A", "B"), *, start: str = "2015-01-02",
          kalender: str = "handelstage", drift: float = 2e-4, vol: float = 0.01, niveau: float = 100.0):
    """Zufällige Kursreihen (geometrische Irrfahrt) als DataFrame mit Spalte ``date`` (datetime.date).

    kalender = "handelstage" (Mo–Fr) oder "kalender" (alle Kalendertage). drift, vol, niveau: Zahl oder je Anlage.
    """
    import pandas as pd
    k = len(anlagen)
    dr = np.broadcast_to(np.asarray(drift, dtype=float), (k,))
    vo = np.broadcast_to(np.asarray(vol, dtype=float), (k,))
    nv = np.broadcast_to(np.asarray(niveau, dtype=float), (k,))
    tage = handelstage(n, start) if kalender == "handelstage" else kalendertage(n, start)
    z = rng.standard_normal((n, k))
    lr = dr + vo * z
    lr[0, :] = 0.0
    P = nv * np.exp(np.cumsum(lr, axis=0))
    df = pd.DataFrame({"date": tage})
    for j, a in enumerate(anlagen):
        df[a] = P[:, j]
    return df


def renditen(rng: np.random.Generator, n: int, k: int = 2, *, mittel=3e-4, vol=0.01, korrelation: float = 0.3):
    """Matrix n x k einfacher Renditen (normal, gleiche Korrelation zwischen allen Spalten)."""
    C = np.full((k, k), korrelation)
    np.fill_diagonal(C, 1.0)
    L = np.linalg.cholesky(C)
    z = rng.standard_normal((n, k)) @ L.T
    return np.asarray(mittel, dtype=float) + np.asarray(vol, dtype=float) * z


def signale(rng: np.random.Generator, n: int, p: float = 0.5, *, lauf: int = 20) -> np.ndarray:
    """Logische Zustandsreihe mit mittlerer Lauflänge ``lauf`` (Wechsel mit Wahrscheinlichkeit 1/lauf), Anteil ~p."""
    s = np.empty(n, dtype=bool)
    s[0] = rng.random() < p
    for i in range(1, n):
        s[i] = (not s[i - 1]) if rng.random() < 1.0 / lauf else s[i - 1]
    return s


def kopie(df):
    """Tiefe Kopie eines DataFrame samt ``attrs`` (z. B. ``filled``)."""
    import copy
    out = df.copy(deep=True)
    out.attrs = copy.deepcopy(df.attrs)
    return out


# ---------------------------------------------------------------------------------------------------------------------
# Abschneiden, Skalieren, Vertauschen, Stören
# ---------------------------------------------------------------------------------------------------------------------

def abschneiden(df, bis: int):
    """Erste ``bis`` Zeilen (Abschneidetest), ``attrs['filled']`` und andere zeilenweise Attribute mit gekürzt."""
    import pandas as pd
    out = df.iloc[:bis].copy(deep=True).reset_index(drop=True)
    out.attrs = {}
    for k, v in df.attrs.items():
        if isinstance(v, (pd.DataFrame, pd.Series)) and len(v) == len(df):
            out.attrs[k] = v.iloc[:bis].reset_index(drop=True).copy()
        elif isinstance(v, np.ndarray) and v.shape[:1] == (len(df),):
            out.attrs[k] = v[:bis].copy()
        else:
            out.attrs[k] = v
    return out


def ab_index(df, bis: int, rng: np.random.Generator, spalten, *, art: str = "aendern", faktor: float = 0.5):
    """Daten nach Zeile ``bis`` ändern (Abschneidetest, zweite Form): art = "aendern" multipliziert die Kurse ab
    ``bis`` mit zufälligen Faktoren um 1 (± ``faktor``), "entfernen" ist ``abschneiden``."""
    if art == "entfernen":
        return abschneiden(df, bis)
    out = kopie(df)
    n = len(df)
    for c in spalten:
        v = out[c].to_numpy(dtype=float).copy()
        f = np.exp(np.cumsum(rng.uniform(-faktor, faktor, n - bis) * 0.05))
        v[bis:] = v[bis:] * f
        out[c] = v
    return out


def skaliere(df, spalten, c):
    """Spalten mit c multiplizieren (c Zahl oder je Spalte)."""
    out = kopie(df)
    cc = np.broadcast_to(np.asarray(c, dtype=float), (len(spalten),))
    for j, s in enumerate(spalten):
        out[s] = out[s].to_numpy(dtype=float) * cc[j]
    return out


def vertausche_spalten(df, reihenfolge):
    """Spalten in neuer Reihenfolge (``attrs['filled']`` mit)."""
    import pandas as pd
    out = df[list(reihenfolge)].copy(deep=True)
    out.attrs = {}
    for k, v in df.attrs.items():
        if isinstance(v, pd.DataFrame):
            out.attrs[k] = v[[c for c in reihenfolge if c in v.columns]].copy()
        else:
            out.attrs[k] = v
    return out


def vertausche_dict(d: dict, reihenfolge) -> dict:
    return {k: d[k] for k in reihenfolge}


def stoere(x, rng: np.random.Generator, rel: float = STOERUNG):
    """Relative Störung x * (1 + rel * u), u gleichverteilt in [-1, 1] (Störungstest, Strategie 5.3)."""
    a = np.asarray(x, dtype=float)
    return a * (1.0 + rel * rng.uniform(-1.0, 1.0, a.shape))


def stoere_spalten(df, spalten, rng: np.random.Generator, rel: float = STOERUNG):
    out = kopie(df)
    for s in spalten:
        out[s] = stoere(out[s].to_numpy(dtype=float), rng, rel)
    return out


def streuung(a, b) -> float:
    """Größte relative Änderung zwischen zwei Ergebnissen (je Blatt, Bezug max(|a|, |b|)); NaN-Lage muss gleich sein."""
    ta, tb = _flach(a), _flach(b)
    m = 0.0
    for k in ta:
        if k not in tb:
            return math.inf
        try:
            x = np.asarray(ta[k], dtype=float)
            y = np.asarray(tb[k], dtype=float)
        except (TypeError, ValueError):
            continue
        if x.shape != y.shape or not np.array_equal(np.isnan(x), np.isnan(y)):
            return math.inf
        f = np.isfinite(x) & np.isfinite(y)
        if not f.any():
            continue
        d = np.abs(x[f] - y[f])
        r = np.maximum(np.abs(x[f]), np.abs(y[f]))
        with np.errstate(divide="ignore", invalid="ignore"):
            q = np.where(r > 0, d / r, 0.0)
        m = max(m, float(q.max()))
    return m


# ---------------------------------------------------------------------------------------------------------------------
# Kondition: Schranke = c · κ · eps statt fester Zahl
# ---------------------------------------------------------------------------------------------------------------------

def kappa_schranke(kappa: float, c: float = 16.0) -> float:
    return float(c) * float(kappa) * EPS


def kappa_kette(n: int) -> float:
    """Kondition einer Kette aus n Rundungen (Produkt- oder Summenkette): κ = n."""
    return float(max(1, n))


def kappa_summe(x) -> float:
    """Kondition der Summe: Σ|x| / |Σx| (inf bei Summe 0)."""
    a = np.asarray(x, dtype=float).ravel()
    a = a[np.isfinite(a)]
    s = abs(math.fsum(a))
    t = math.fsum(np.abs(a))
    return math.inf if s == 0 else max(1.0, t / s)


def kappa_schaetzer(x, fenster=None, *, sicher=(), spalten=None) -> float:
    """Kondition einer Schätzung aus Daten: κ = 2 · max|x| / sd(Δx) im Schätzfenster, je Risikoanlage, Größtwert.

    x: Matrix (Zeilen Zeit, Spalten Anlagen), DataFrame (Zahlenspalten) oder Vektor; Eingabe der Schätzung
    (Kurse oder Renditen, wie die Funktion sie liest). fenster: slice oder (von, bis) der Zeilen; None = alle.
    sicher: Spaltennamen oder -nummern der sicheren Anlage (nicht geschätzt, ausgelassen). Spalten ohne Schwankung
    (sd 0) zählen nicht.
    """
    import pandas as pd
    if isinstance(x, pd.DataFrame):
        cols = [c for c in (spalten or x.columns) if c != "date" and c not in sicher
                and np.issubdtype(x[c].dtype, np.number)]
        M = np.column_stack([x[c].to_numpy(dtype=float) for c in cols]) if cols else np.zeros((len(x), 0))
    else:
        M = np.asarray(x, dtype=float)
        if M.ndim == 1:
            M = M[:, None]
        keep = [j for j in range(M.shape[1]) if j not in sicher]
        M = M[:, keep]
    if fenster is not None:
        M = M[fenster if isinstance(fenster, slice) else slice(*fenster)]
    k = 1.0
    for j in range(M.shape[1]):
        v = M[:, j]
        v = v[np.isfinite(v)]
        if v.size < 3:
            continue
        sd = float(np.std(np.diff(v), ddof=1))
        if sd > 0:
            k = max(k, 2.0 * float(np.max(np.abs(v))) / sd)
    return k


def kappa_stoerung(kappa: float = 1.0, c: float = 16.0, rel: float = STOERUNG) -> float:
    """Schranke des Störungstests: erwartete Streuung c · κ · rel, mindestens die Stabilitätsgrenze 1e-12."""
    return max(STABIL, float(c) * float(kappa) * rel)


def mc_schranke(sd: float, n: int, z: float = 5.0) -> float:
    """Monte-Carlo-Schranke für ein Mittel aus n Ziehungen: z · sd / √n (statt fester Zahl)."""
    return float(z) * float(sd) / math.sqrt(max(1, n))


def gleichverteilt(zaehlung, erwartet=None) -> float:
    """p-Wert des Chi-Quadrat-Tests auf Gleichverteilung (bzw. auf ``erwartet``), Näherung nach Wilson-Hilferty.
    Gesetz „zieht gleichmäßig“: verletzt, wenn p sehr klein ist (z. B. < 1e-6)."""
    o = np.asarray(zaehlung, dtype=float)
    e = np.full_like(o, o.sum() / o.size) if erwartet is None else np.asarray(erwartet, dtype=float)
    x2 = float(np.sum((o - e) ** 2 / e))
    df = o.size - 1
    if df < 1:
        return 1.0
    zz = ((x2 / df) ** (1 / 3) - (1 - 2 / (9 * df))) / math.sqrt(2 / (9 * df))
    return 0.5 * math.erfc(zz / math.sqrt(2))


# ---------------------------------------------------------------------------------------------------------------------
# Bilanz
# ---------------------------------------------------------------------------------------------------------------------

def summe(xs) -> float:
    """Genaue Summe (math.fsum) für Bilanzen."""
    return math.fsum(float(v) for v in np.asarray(xs, dtype=float).ravel())


def bilanz(k: Kontext, feld: str, links, rechts, *, fall: str = "", kappa: float | None = None) -> bool:
    """Prüft Σ links = Σ rechts (genaue Summen) nach der Feldart von ``feld``; links/rechts: Listen von Zahlen."""
    a = summe([summe(v) for v in links])
    b = summe([summe(v) for v in rechts])
    return k.vergleiche(feld, a, b, fall=fall, kappa=kappa)


# ---------------------------------------------------------------------------------------------------------------------
# Aufrufe
# ---------------------------------------------------------------------------------------------------------------------

@contextlib.contextmanager
def still():
    """Hinweise und Warnungen eines Aufrufs abfangen (Python-Ebene); liefert eine Liste der Texte."""
    texte: list = []
    err, out = io.StringIO(), io.StringIO()
    with warnings.catch_warnings(record=True) as w:
        warnings.simplefilter("always")
        with contextlib.redirect_stderr(err), contextlib.redirect_stdout(out):
            yield texte
    texte.extend(str(x.message) for x in w)
    texte.extend(t for t in err.getvalue().splitlines() if t.strip())
    texte.extend(t for t in out.getvalue().splitlines() if t.strip())


def ruf(f, *args, **kw):
    """Ruft f still auf; gibt (Ergebnis, Meldungen) zurück."""
    with still() as m:
        r = f(*args, **kw)
    return r, m


def drucktext(obj, methode: str = "print", **kw) -> str:
    """Text, den print(obj) (oder obj.<methode>(**kw)) ausgibt."""
    out = io.StringIO()
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        with contextlib.redirect_stdout(out):
            if methode == "print":
                print(obj)
            else:
                r = getattr(obj, methode)(**kw)
                if isinstance(r, str):
                    out.write(r)
    return out.getvalue()

"""Entnahme-Simulationen (Ruhestand / Decumulation), Gegenstück zu ``r/R/withdrawal.R``.

Öffentliche Funktionen:

- :func:`withdrawal_rule` – Regel-Objekt (14 Regeln)
- :func:`withdrawal_cohorts` – historische rollierende Kohorten (Bengen/Trinity)
- :func:`withdrawal_paths` – Periodenrenditen aus Bootstrap-Pfaden, Ergebnislisten
  oder Bootstrap-Studien
- :func:`result_index` – zeitgewichteter Wertindex eines Simulationsergebnisses
- :func:`withdrawal_simulation` – schneller Kern über viele Pfade, optional mit
  vereinfachter deutscher Besteuerung
- :func:`withdrawal_perfect_rate` – PWR nach Suarez, Suarez & Walz (2015)
- :func:`withdrawal_max_rate` – maximale Anfangsrate für eine Ziel-Erfolgsquote
- :func:`withdrawal_horizon` – Laufzeit der Entnahmephase

PROZENT-KONVENTION: rate, ceiling, floor, cut, raise, exp_return usw. in
Prozent (rate = 4 bedeutet 4 % p. a.), wie im restlichen Paket.
"""
from __future__ import annotations

import contextlib
import io
import math
import time
import warnings
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _withdrawal_core as _wcore
from . import _ext
from ._signals_core import research_vec as _rvec
from ._r import fmt as _fmt
from . import _lib as _sl
from ._r.rlist import RList
from ._r.rnum import r_rowsums, r_median, r_sum
from .bootstrap import (_quiet, _get, _is_boot_result, _is_num, _is_study, _keep_count, _message, _names, _num1, _num_vec,
                        _r_round0, _sp, _stop, _strip1, _values, _warn, _weighted_mean,
                        _wquantile, summary, plot)
from ._util import _kal_anniv_ends, _kal_period_last, _kal_pfadtage, _match_arg, _pmatch
from ._pruefen import (chk_bool1, chk_col_nona, chk_cols, chk_date1, chk_df, chk_dots, chk_int1, chk_intvec, chk_is_factor,
                       chk_max, chk_msg, chk_name1, chk_nofactor, chk_nona, chk_num1, chk_scalar, chk_stop, chk_fmt)
from ._pruefen import SL_MAX_JAHRE, chk_jahre  # seit 1.6.4
from .data_prep import _to_date
from ._util import _fmt1

__all__ = [
    "withdrawal_rule", "WithdrawalRule", "withdrawal_cohorts", "WithdrawalPaths", "result_index",
    "withdrawal_paths", "withdrawal_perfect_rate", "withdrawal_simulation", "SimLevWithdrawal",
    "SummarySimLevWithdrawal", "withdrawal_max_rate", "withdrawal_horizon", "SimLevHorizon", "summary", "plot",
]

_NAN = float("nan")      # R's NaN
_NA = _fmt.NA_REAL       # R's NA_real_

_WD_RULES = {"constant": 1, "percent": 2, "vanguard": 3, "guyton_klinger": 4, "floor_ceiling": 5, "clyatt": 6,
             "ratchet": 7, "endowment": 8, "one_over_n": 9, "vpw": 10, "abw": 11, "cape": 12, "sensible": 13,
             "hebeler": 14}

_WD_LABELS = {"constant": "Konstante reale Entnahme (Bengen/Trinity)",
              "percent": "Fester Prozentsatz des Depots",
              "vanguard": "Vanguard Dynamic Spending (Ceiling/Floor)",
              "guyton_klinger": "Guyton-Klinger-Entscheidungsregeln",
              "floor_ceiling": "Floor-and-Ceiling (Bengen 2001)",
              "clyatt": "Clyatt 95-%-Regel",
              "ratchet": "Kitces-Ratchet",
              "endowment": "Endowment-/Yale-Regel (Tobin)",
              "one_over_n": "1/N (Restlaufzeit)",
              "vpw": "Variable Percentage Withdrawal (Bogleheads)",
              "abw": "Amortisationsbasierte Entnahme (ABW)",
              "cape": "CAPE-basierte Regel",
              "sensible": "Sensible Withdrawals",
              "hebeler": "Hebeler Autopilot II"}

_DEF_IT = ("level", "rate_pa")
_DEF_FREQ = ("year", "quarter", "month")


# --- Eingabeprüfung Entnahme und Planung (seit 1.6.4; Hilfen in _pruefen.py) ----------------------------

def _e3_choice(x, choices, fn, arg):
    """Auswahl wie R ``match.arg`` (``None`` oder der ganze Auswahlvektor = erste Wahl, eindeutige Präfixe werden
    ergänzt; Länge 1 wie Einzelwert); alles andere mit der Meldung ``auswahl`` (R ``.e3_choice``)."""
    choices = tuple(choices)
    if x is None:
        return choices[0]
    chk_nofactor(x, fn, arg)
    if isinstance(x, (list, tuple, np.ndarray)) and len(x) == len(choices) and \
            all(isinstance(v, str) for v in x) and tuple(str(v) for v in x) == choices:
        return choices[0]
    x = chk_scalar(x)
    if isinstance(x, str):
        i = _pmatch(str(x), choices)
        if i is not None:
            return choices[i]
    chk_stop("auswahl", fn, arg, ", ".join('"%s"' % c for c in choices))


def _e3_datecol(data, fn):
    """Datumsspalte keine Kategorie (R ``.e3_datecol``)."""
    if isinstance(data, pd.DataFrame) and "date" in data.columns and chk_is_factor(data["date"]):
        chk_stop("spalte_faktor", fn, "date")
    return data


def _e3_numcol(data, col, fn):
    """Zahlenspalte (keine Kategorie, kein Text, kein Datum); eine Spalte nur aus NA gilt als Zahlenspalte
    (R ``.e3_numcol``)."""
    from ._sim_base import _column, _isna
    k, a = _column(data[col])
    if k == "factor":
        chk_stop("spalte_faktor", fn, col)
    if not (k == "numeric" or all(_isna(v) for v in a)):
        chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return data


def _e3_names(x, fn, arg):
    """Vektor nicht leerer Namen (Spalten), mindestens einer; Ergebnis als Liste (R ``.e3_names``)."""
    chk_nofactor(x, fn, arg)
    v = [x] if isinstance(x, str) else list(x) if isinstance(x, (list, tuple, np.ndarray, pd.Series, pd.Index)) else None
    if not v or not all(isinstance(c, str) and c != "" for c in v):
        chk_stop("e3.namen", fn, arg)
    return [str(c) for c in v]


def _e3_numarray(x):
    """Zahlen wie R ``is.numeric`` (kein Text, keine Wahrheitswerte): DataFrame mit Zahlenspalten bzw. Feld aus
    Zahlen (``None``/NaN als NA erlaubt)."""
    from ._util import _is_num_scalar
    if isinstance(x, pd.DataFrame):
        return all(pd.api.types.is_numeric_dtype(t) and not pd.api.types.is_bool_dtype(t) for t in x.dtypes)
    if x is None:
        return False
    try:
        a = np.asarray(x)
    except (TypeError, ValueError):
        return False
    if a.dtype.kind in "iuf":
        return True
    if a.dtype.kind == "O":   # wie R c(...): NA neben Zahlen ist numerisch, nur NA (logisch) nicht
        v = a.ravel()
        return all(e is None or _is_num_scalar(e) for e in v) and any(_is_num_scalar(e) for e in v)
    return False


def _e3_dates_sorted(d, fn, land=None):
    """Spalte ``date`` (Tage seit 1970) aufsteigend und ohne NA (R ``.e3_dates_sorted``)."""
    d = np.asarray(d, dtype=np.float64)
    if np.isnan(d).any() or (d.size > 1 and (np.diff(d) < 0).any()):
        if land is None:
            chk_stop("e3.datum", fn)
        chk_stop("e3.datum_land", fn, land)
    return d


class _Dflt(float):
    """Voreinstellung eines Arguments (für R's ``missing()``)."""

    def __repr__(self):
        return repr(float(self))


class _DfltTrue:
    """Voreinstellung ``TRUE`` (für R's ``missing()``); ``withdrawal_simulation`` ersetzt sie vor jeder Prüfung durch
    ``True`` (ohne ``__bool__`` ist das Objekt ohnehin wahr)."""

    def __repr__(self):
        return "True"


_D_TRUE = _DfltTrue()


def _fmtv(x):
    """``format(x)`` eines Vektors -> Liste von Texten (gemeinsame Formatierung)."""
    r = _fmt.format(np.asarray(x, dtype=np.float64))
    if isinstance(r, str):
        return [r]
    return [str(s) for s in np.asarray(r, dtype=object).ravel()]


def _is_result(x) -> bool:
    from .result import SimLevResult
    return isinstance(x, SimLevResult) or "SimLevResult" in getattr(x, "r_class", ())


def _rget(x, name, default=None):
    """Element eines SimLevResult (Attribut, Schlüssel) oder ``default``."""
    v = None
    if isinstance(x, Mapping):
        v = x.get(name)
    else:
        v = getattr(x, name, None)
        if v is None:
            try:
                v = x[name]
            except (KeyError, TypeError, AttributeError, IndexError):
                v = None
    return default if v is None else v


def _dates_days(d):
    return np.asarray(d).astype("datetime64[D]").astype(np.int64)


def _vapply_mat(vecs, L):
    """``vapply(X, f, numeric(L))`` als Matrix L x len(X) (R: ``vmat`` in ``withdrawal_paths``); seit 1.6.4 auch bei
    L = 1 eine Zeile (bis 1.6.3 wie ``as.matrix`` eine Spalte, Pfade und Perioden vertauscht)."""
    if L == 1:
        return np.array([float(np.asarray(v).ravel()[0]) for v in vecs]).reshape(1, -1)
    if not vecs:
        return np.zeros((L, 0))
    return np.column_stack([np.asarray(v, dtype=np.float64).ravel() for v in vecs])


def _as_matrix(x):
    """``as.matrix`` für Vektor/Matrix/DataFrame."""
    if isinstance(x, pd.DataFrame):
        return x.to_numpy(dtype=np.float64)
    a = np.asarray(x, dtype=np.float64)
    if a.ndim == 0:
        return a.reshape(1, 1)
    if a.ndim == 1:
        return a.reshape(-1, 1)
    return a


# ═══════════════════════════════════════════════════════════════════════════
# Regeln
# ═══════════════════════════════════════════════════════════════════════════

class WithdrawalRule(RList):
    """Entnahmeregel (R-Klasse ``c("withdrawal_rule", "list")``)."""

    r_class = ("withdrawal_rule", "list")

    def format(self) -> str:
        return _strip1(_cat_rule(self))


def _cat_rule(x) -> str:
    out = ["Entnahmeregel\n-------------\n", "  Typ:       %s (%s)\n" % (x["type"], _WD_LABELS[x["type"]])]
    if x["type"] not in ("one_over_n", "vpw", "abw", "cape", "hebeler"):
        out.append(_sp("  Rate:      %.2f %%\n", x["rate"]))
    t = x["type"]
    ex = ""
    if t == "vanguard":
        ex = _sp("  Ceiling/Floor (real): +%.2f %% / -%.2f %%\n", x["ceiling"], x["floor"])
    elif t == "guyton_klinger":
        ex = _sp("  Guardrails: +%.0f %% / -%.0f %%, Kürzung %.0f %%, Erhöhung %.0f %%, CPR bis %d J. vor Ende\n",
                 x["ceiling"], x["floor"], x["cut"], x["raise"], _as_integer(x["cpr_years"]))
    elif t == "floor_ceiling":
        ex = _sp("  Korridor:  -%.0f %% / +%.0f %% um reale Erstentnahme\n", x["floor"], x["ceiling"])
    elif t == "endowment":
        ex = _sp("  Glättung:  %.0f %%\n", x["smoothing"])
    elif t == "hebeler":
        ex = _sp("  Glättung:  %.0f %%, erwartete Realrendite %.2f %%\n", x["smoothing"], x["exp_return"])
    elif t == "vpw":
        ex = _sp("  Alter %s bis %s, erwartete Realrendite %.2f %%\n", _wd_fmt_betrag(x["age"]),
                 _wd_fmt_betrag(x["max_age"]), x["exp_return"])
    elif t == "abw":
        ex = _sp("  Erwartete Realrendite %.2f %%, Zielvermögen %.0f\n", x["exp_return"], x["fv"])
    elif t == "cape":
        ex = _sp("  Rate = %.2f %% + %.2f / CAPE\n", x["cape_a"], x["cape_b"])
    elif t == "ratchet":
        ex = _sp("  +%.0f %% bei Depot > %.2f x Start, alle %d Jahre\n", x["raise"], x["ratchet_threshold"],
                 _as_integer(x["ratchet_gap"]))
    elif t == "sensible":
        ex = _sp("  Zusatz: %.0f %% des realen Vorjahresgewinns\n", x["extra"])
    elif t == "clyatt":
        ex = _sp("  Mindestens %.0f %% der Vorjahresentnahme\n", x["floor95"])
    out.append(ex)
    if x["min_real"] > 0 or math.isfinite(x["max_real"]):
        # seit 1.6.5: ohne Exponent und ohne Rundung auf ganze Zahlen
        out.append(_sp("  Grenzen:   %s bis %s (real)\n", _wd_fmt_betrag(x["min_real"]), _wd_fmt_betrag(x["max_real"])))
    return "".join(out)


def _wd_fmt_betrag(v) -> str:
    """Betrag oder Alter in der Anzeige (seit 1.6.5; R ``.wd_fmt_betrag``)."""
    v = float(v)
    if math.isfinite(v) and v == math.floor(v) and abs(v) < 1e15:
        return _sp("%.0f", v)
    return _sp("%.15g", v)


def _as_integer(x):
    """``as.integer(x)`` einer Zahl für den Druck wie R (seit 1.6.4): außerhalb des int-Bereichs NA (für
    ``%d`` als NA_real_, Druck "NA") mit der Warnung von R; bis dahin Abbruch „invalid format '%d'“."""
    v = _fmt._r_as_int1(x)
    return _fmt.NA_REAL if v is None else v


def withdrawal_rule(type=tuple(_WD_RULES), *, rate=4, ceiling=None, floor=None, cut=10, raise_=10, cpr_years=15,
                    inflation_cap=math.inf, skip_inflation=True, smoothing=None, exp_return=None, stock_share=60,
                    age=65, max_age=100, fv=0, cape_a=1.75, cape_b=0.5, ratchet_threshold=1.5, ratchet_gap=3,
                    extra=10, floor95=95, min_real=0, max_real=math.inf, max_rate=100, **kwargs):
    """Entnahmeregel definieren.

    Erzeugt eine validierte Entnahmeregel für ``withdrawal_simulation()`` und ``withdrawal_max_rate()``. Die
    Jahresentnahme wird zu Beginn jedes Planjahres festgelegt (Guyton & Klinger 2006; Suarez et al. 2015) und bei
    unterjährigen Perioden gleichmäßig ausgezahlt (Jahresbetrag / Perioden je Jahr). Alle Beträge sind
    Netto-Konsum; Steuern werden zusätzlich aus dem Depot verkauft. Alle Raten und Schranken werden in Prozent
    angegeben (``rate = 4`` bedeutet 4 % des Depots); welche Argumente eine Regel nutzt, zeigt die Tabelle unter
    Details. Jedes Argument muss eine einzelne Zahl ohne ``NA`` im zulässigen Bereich sein (Prozentsätze wie
    ``floor``, ``cut``, ``smoothing``, ``floor95``, ``extra``, ``max_rate`` 0 bis 100, ``ceiling``, ``raise``,
    ``inflation_cap`` >= 0, ``min_real <= max_real``, bei ``vpw`` ``age < max_age`` und ``max_rate > 0``); sonst
    bricht die Funktion mit einer Meldung ab. Schranken zwischen 0 und 0,2 lösen eine Warnung aus (vermutlich
    Anteil statt Prozent).

    Args:
        type: Regel (Zeichenkette, Standard ``"constant"``):

            - "constant": Bengen (1994) / Trinity-Studie: W_1 = rate · P_1, danach W_t-1(1+π) (real konstant).
            - "percent": Fester Prozentsatz des aktuellen Depots: rate · P.
            - "vanguard": Vanguard Dynamic Spending: rate · P, die Veränderung gegenüber W_t-1(1+π) (also real)
              begrenzt auf +``ceiling`` Prozent / -``floor`` Prozent (Standard 5 / 2,5).
            - "guyton_klinger": Guyton & Klinger (2006): Erstentnahme rate · P_1, Anfangsrate WR_0 = W_1 / P_1.
              Danach W_t-1 mit Inflationsausgleich (höchstens ``inflation_cap`` Prozent). Withdrawal-Rule
              (``skip_inflation``): kein Inflationsausgleich, wenn die nominale Depotrendite des Vorjahres negativ
              war und die inflationierte Entnahme eine Rate über WR_0 ergäbe. Capital-Preservation-Rule: Kürzung
              um ``cut`` Prozent, wenn die aktuelle Rate W / P über WR_0 (1 + ceiling/100) liegt und noch mehr als
              ``cpr_years`` Restjahre bleiben. Prosperity-Rule: sonst Erhöhung um ``raise`` Prozent, wenn die Rate
              unter WR_0 (1 - floor/100) liegt. Standard 20 / 20 / 10 / 10, 15 Jahre.
            - "floor_ceiling": Bengen (2001): rate · P, begrenzt auf das (1 - ``floor``/100)- bis (1 +
              ``ceiling``/100)-fache der realen Erstentnahme in heutigen Preisen (Standard 15 / 20).
            - "clyatt": Clyatt: max(rate · P, floor95/100 · W_t-1), nominal (ohne Inflationsausgleich).
            - "ratchet": Kitces: real konstant wie ``"constant"``; Erhöhung um ``raise`` Prozent (10), wenn das
              reale Depot das ``ratchet_threshold``-fache (1,5) des realen Startdepots übersteigt, höchstens alle
              ``ratchet_gap`` (3) Jahre (frühestens im Jahr 1 + ``ratchet_gap``).
            - "endowment": Yale/Tobin: λ W_t-1(1+π) + (1-λ) rate · P mit λ = ``smoothing``/100 (Standard 70).
            - "one_over_n": P / Restjahre; leert das Depot planmäßig bis zum Ende der Simulation.
            - "vpw": Bogleheads VPW: P · PMT(r, n) mit n = ``max_age`` - Alter im Planjahr (``age`` im ersten
              Jahr) und r = ``exp_return``/100, höchstens ``max_rate`` Prozent des Depots; bei n ≤ 1 das ganze
              Depot.
            - "abw": Amortisation: reale vorschüssige Annuität (P_real - fv / (1+r)^n) · PMT(r, n) über n =
              Restjahre mit r = ``exp_return``/100 und Zielvermögen ``fv``; nicht negativ.
            - "cape": (cape_a/100 + cape_b / CAPE) · P mit dem CAPE zu Beginn des Planjahres (CAPE <= 0: nur
              ``cape_a``). Standard ``cape_a`` = 1,75, ``cape_b`` = 0,5 (ERN); CAPE-Reihe nötig (Argument ``cape``
              in ``withdrawal_cohorts()`` bzw. ``withdrawal_paths()``).
            - "sensible": Erstes Jahr rate · P_1; danach diese Erstentnahme real (inflationiert) plus ``extra``
              Prozent (10) des realen Depotzuwachses seit der Vorjahresentnahme (nur Zuwächse).
            - "hebeler": Autopilot II: λ W_t-1(1+π) + (1-λ) PMT(r, n) · P mit λ = ``smoothing``/100 (Standard 75),
              r = ``exp_return``/100, n = Restjahre; im ersten Jahr nur die Annuität, im letzten Planjahr höchstens das
              Depot (seit 1.7.0).
        rate: Entnahmerate in Prozent (4 = 4 % des Depots; Standard 4; zulässig 0 bis 100): Anfangsrate
            (``constant``, ``guyton_klinger``, ``ratchet``, ``sensible``) bzw. laufende Rate auf das aktuelle
            Depot (``percent``, ``vanguard``, ``floor_ceiling``, ``clyatt``, ``endowment``). Von ``one_over_n``,
            ``vpw``, ``abw``, ``cape`` und ``hebeler`` nicht genutzt. Werte zwischen 0 und 0,2 lösen bei
            allen neun Regeln, die ``rate`` nutzen (``constant``, ``percent``, ``vanguard``, ``guyton_klinger``,
            ``floor_ceiling``, ``clyatt``, ``ratchet``, ``endowment`` und ``sensible``), eine Warnung aus
            (vermutlich Anteil statt Prozent).
        ceiling, floor: Obere bzw. untere Schranke in Prozent (>= 0), Bedeutung je Regel: ``vanguard`` = maximale
            reale Erhöhung / Senkung gegenüber dem Vorjahr (Standard 5 / 2,5); ``guyton_klinger`` = Abstand der
            Leitplanken von der Anfangsrate (20 / 20); ``floor_ceiling`` = Korridor um die reale Erstentnahme (20
            / 15). ``None`` = diese Regel-Standards; andere Regeln ignorieren die Werte (gespeichert als 0).
        cut, raise_: Kürzung bzw. Erhöhung der Entnahme in Prozent (>= 0, Standard 10 / 10): ``cut`` für
            ``guyton_klinger``, ``raise`` für ``guyton_klinger`` und ``ratchet``.
        cpr_years: Guyton-Klinger: Anzahl Jahre (Standard 15). Die Capital-Preservation-Rule greift nur, solange
            mehr als ``cpr_years`` Restjahre (einschließlich des aktuellen) bleiben. Seit 1.6.4 höchstens 100.
        inflation_cap: Guyton-Klinger: maximaler Inflationsausgleich je Jahr in Prozent (Standard ``Inf`` =
            unbegrenzt, wie in der Fassung von 2006).
        skip_inflation: Logisch, Guyton-Klinger: Withdrawal-Rule aktiv (Standard ``True``; siehe ``type``).
        smoothing: Glättungsgewicht der Vorjahresentnahme in Prozent (0 bis 100) für ``endowment`` und
            ``hebeler``. ``None`` = 75 bei ``hebeler``, sonst 70.
        exp_return: Erwartete reale Rendite in Prozent p. a. für ``vpw``, ``abw`` und ``hebeler``. ``None`` = 5 x
            ``stock_share``/100 + 1,9 x (1 - ``stock_share``/100), beim Standard ``stock_share = 60`` also 3,76.
        stock_share: Aktienquote in Prozent (60 = 60 %, Standard 60); nur für den Standardwert von ``exp_return``
            verwendet.
        age, max_age: Alter bei Rentenbeginn und Planungsalter in Jahren (Standard 65 / 100), nur ``vpw``.
        fv: ``abw``: reales Zielvermögen am Ende als Geldbetrag in Kaufkraft des Startzeitpunkts (Standard 0 =
            Depot aufbrauchen).
        cape_a, cape_b: CAPE-Regel: Konstante in Prozent (Standard 1.75 = 1,75 %) und Faktor auf 1 / CAPE als
            Anteil (Standard 0.5; bei CAPE 25 also 0.5 / 25 = 0.02 = 2 %).
        ratchet_threshold: ``ratchet``: Faktor auf das reale Startdepot (Standard 1.5 = 150 %), ab dem erhöht
            wird; eine Zahl > 0 (seit 1.7.0 ist 0 ein Fehler).
        ratchet_gap: ``ratchet``: Mindestabstand zwischen Erhöhungen in Jahren (Standard 3). Seit 1.6.4 höchstens 100.
        extra: ``sensible``: Anteil des realen Depotzuwachses in Prozent (Standard 10).
        floor95: ``clyatt``: Mindestanteil der Vorjahresentnahme in Prozent (Standard 95).
        min_real, max_real: Absolute Unter- bzw. Obergrenze der Jahresentnahme als Geldbetrag in Kaufkraft des
            Startzeitpunkts, für alle Regeln (Standard 0 und ``Inf`` = keine Grenze).
        max_rate: ``vpw``: Höchstsatz in Prozent des Depots (Standard 100).
        **kwargs: nur ``raise`` (``**{"raise": …}``) als Schreibweise für ``raise_`` (``raise`` ist in Python ein
            Schlüsselwort); andere Namen sind ein Fehler.

    Returns:
        Objekt der Klasse ``withdrawal_rule`` (Liste) mit ``type`` und allen Parametern in Prozent-Konvention,
        wobei ``ceiling``, ``floor``, ``smoothing`` und ``exp_return`` bereits mit den Standardwerten gefüllt sind
        (``stock_share`` wird nicht gespeichert). Ausgabe mit ``print()``.

    Details:
        Bezeichnungen: P = nominaler Depotwert zu Beginn des Planjahres vor der Entnahme, P_1 = Startdepot, W_t-1
        = nominale Entnahme des Vorjahres, π = Inflation des Vorjahres, Restjahre = verbleibende Planjahre der
        Simulation einschließlich des aktuellen Jahres, PMT(r, n) = vorschüssige Annuität je Geldeinheit Kapital
        (r / ((1 - (1+r)^-n)(1+r)), bei n ≤ 1 gleich 1). Nach jeder Regel werden ``min_real`` und ``max_real``
        angewendet.

        Genutzte Argumente je Regel (Standardwerte von ``ceiling``, ``floor`` und ``smoothing`` in Klammern;
        ``min_real`` und ``max_real`` gelten für alle Regeln):
        - Regel | genutzte Argumente
        - ``constant`` | ``rate``
        - ``percent`` | ``rate``
        - ``vanguard`` | ``rate``, ``ceiling`` (5), ``floor`` (2.5)
        - ``guyton_klinger`` | ``rate``, ``ceiling`` (20), ``floor`` (20), ``cut``, ``raise``, ``cpr_years``,
          ``inflation_cap``, ``skip_inflation``
        - ``floor_ceiling`` | ``rate``, ``ceiling`` (20), ``floor`` (15)
        - ``clyatt`` | ``rate``, ``floor95``
        - ``ratchet`` | ``rate``, ``raise``, ``ratchet_threshold``, ``ratchet_gap``
        - ``endowment`` | ``rate``, ``smoothing`` (70)
        - ``one_over_n`` | keine (nur Restjahre)
        - ``vpw`` | ``exp_return`` bzw. ``stock_share``, ``age``, ``max_age``, ``max_rate``
        - ``abw`` | ``exp_return`` bzw. ``stock_share``, ``fv`` (Restjahre)
        - ``cape`` | ``cape_a``, ``cape_b``; CAPE-Reihe in den Pfaden nötig
        - ``sensible`` | ``rate``, ``extra``
        - ``hebeler`` | ``exp_return`` bzw. ``stock_share``, ``smoothing`` (75) (Restjahre)

        Die Restjahre (``one_over_n``, ``abw``, ``hebeler`` und die Capital-Preservation-Rule von
        ``guyton_klinger``) sind kein Argument der Regel: Sie ergeben sich in ``withdrawal_simulation()`` aus der
        Zahl der Planjahre (Pfadlänge bzw. ``years``). Eine zufällige Laufzeit je Pfad (``horizon`` in
        ``withdrawal_simulation()``, Objekt aus ``withdrawal_horizon()``) ändert nur die Auswertung (Erfolg,
        Konsum und Endvermögen bis zum Horizont); die Regel rechnet weiter mit den Restjahren der vollen
        Pfadlänge.

    Quellen und Abweichungen:
        - ``constant``: Nach Bengen (1994) und der Trinity-Studie (Cooley, Hubbard & Walz 1998): Erstentnahme rate ·
          P_1, danach real konstant. Umsetzung wie unter ``type``; ein Abgleich mit der Quelle im Einzelnen ist nicht
          dokumentiert.
        - ``percent``: Fester Anteil des aktuellen Depots (ohne eigene Literaturquelle); Umsetzung wie unter
          ``type``.
        - ``vanguard``: Nach Vanguard Dynamic Spending (Daga u. a. 2021): Rate auf das aktuelle Depot, die reale
          Veränderung gegenüber der Vorjahresentnahme begrenzt. Umsetzung wie unter ``type``; ein Abgleich mit der Quelle
          im Einzelnen ist nicht dokumentiert.
        - ``guyton_klinger``: Nach Guyton & Klinger (2006): Withdrawal-, Capital-Preservation- und Prosperity-Rule wie
          unter ``type``. Umsetzung wie unter ``type``; ein Abgleich mit der Quelle im Einzelnen ist nicht dokumentiert.
        - ``floor_ceiling``: Nach Bengen (2001): Rate auf das aktuelle Depot zwischen Unter- und Obergrenze der realen
          Erstentnahme. Umsetzung wie unter ``type``; ein Abgleich mit der Quelle im Einzelnen ist nicht dokumentiert.
        - ``ratchet``: Nach Kitces (2015): real konstant, Erhöhung um ``raise`` Prozent, wenn das reale Depot
          ``ratchet_threshold`` mal das Startdepot übersteigt. Umsetzung wie unter ``type``; ein Abgleich mit der Quelle
          im Einzelnen ist nicht dokumentiert.
        - ``vpw``: Nach Bogleheads Wiki, Variable percentage withdrawal: Annuität des Depots über die Jahre bis
          ``max_age``. Umsetzung wie unter ``type``; ein Abgleich mit der Quelle im Einzelnen ist nicht dokumentiert.
        - ``clyatt``: Nach Clyatt (2005): jedes Jahr ``rate`` des aktuellen Depots, mindestens ``floor95`` Prozent
          der Vorjahresentnahme, nominal; Kürzungen in Folgejahren verketten sich (95 % von 95 %). Keine
          Abweichung.
        - ``endowment``: Angelehnt an die Yale-Regel (Swensen 2009, Kap. 3, mit Verweis auf Tobin 1974): Gewicht
          mal Vorjahresentnahme plus (1 - Gewicht) mal Zielrate mal Vermögen; Yale früher 70 %, heute 80 %.
          Abweichend: Yale wendet die Zielrate auf den Wert zum Ende des vorigen Geschäftsjahres an und schreibt
          die Summe beider Teile mit der Inflation fort; SimLev nimmt das Depot zu Beginn des Planjahres und
          inflationiert nur die Vorjahresentnahme.
        - ``one_over_n``: Nach Bogleheads Wiki, Withdrawal methods (1/N): Depot geteilt durch die Restjahre.
          Abweichend: das Wiki empfiehlt 1/N eher als Höchstbetrag; SimLev entnimmt genau 1/N.
        - ``abw``: Angelehnt an die jährlich neu berechnete virtuelle Annuität (ARVA) von Waring & Siegel (2015):
          Rate einer vorschüssigen Annuität mit dem aktuellen Depot über die Restjahre. Abweichend: feste
          erwartete Realrendite ``exp_return`` statt der aktuellen Marktzinsen; reales Zielvermögen ``fv`` als
          eigene Ergänzung.
        - ``cape``: Nach Jeske (2017): Rate = a + b / CAPE auf das aktuelle Depot; 1,75 % und 0,5 sind eine der
          dort gerechneten Varianten. Abweichend: dort monatlich mit den Werten vom Ende des Vormonats, in SimLev
          jährlich mit dem CAPE zu Beginn des Planjahres; CAPE <= 0 ergibt nur a (eigene Festlegung).
        - ``sensible``: Angelehnt an Ponzo (o. J.), Sensible Withdrawals: Grundentnahme plus ein Anteil (dort
          Beispiele 10 und 25 %) des Zuwachses, wenn das Depot nach der Grundentnahme stärker als die Inflation
          gewachsen ist. Abweichend bzw. dort offen: SimLev setzt die Grundentnahme als inflationierte
          Erstentnahme rate · P_1, misst den Zuwachs als reales Depot vor der Entnahme minus reales Depot nach der
          Vorjahresentnahme und begrenzt den Zusatz nicht.
        - ``hebeler``: Angelehnt an Hebelers Retirement Autopilot (Hebeler 2001); Gewichtung 75 % inflationierte
          Vorjahresentnahme plus 25 % Annuität nach Steiner (2015). Abweichend: Hebeler rechnet die Annuität über
          die Lebenserwartung (IRS-Tabellen) mit einem niedrigen Realzins, SimLev über die Restjahre der
          Simulation mit ``exp_return``.

    Literatur:
        Bengen (1994, 2001); Cooley, Hubbard & Walz (1998); Guyton & Klinger (2006), Journal of Financial Planning
        19(3); Vanguard (2021), Sustainable spending rates in turbulent markets; Bogleheads Wiki, Variable
        percentage withdrawal; Kitces (2015); Suarez, Suarez & Walz (2015), Financial Services Review 24; Clyatt,
        B. (2005), Work Less, Live More: The New Way to Retire Early, Nolo, Berkeley; Swensen, D. F. (2009),
        Pioneering Portfolio Management, Fully Revised and Updated, Free Press, Kap. 3; Tobin, J. (1974), What is
        permanent endowment income?, American Economic Review 64(2), 427-432; Bogleheads Wiki, Withdrawal methods,
        https://www.bogleheads.org/wiki/Withdrawal_methods; Waring, M. B. & Siegel, L. B. (2015), The only
        spending rule article you will ever need, Financial Analysts Journal 71(1), 91-107,
        doi:10.2469/faj.v71.n1.2; Jeske, K. (2017), The ultimate guide to safe withdrawal rates - Part 18:
        Flexibility and the mechanics of CAPE-based rules, earlyretirementnow.com, 30.08.2017; Ponzo, P. (o. J.),
        Sensible withdrawals, gummy-stuff,
        https://www.financialwisdomforum.org/gummy-stuff/sensible_withdrawals.htm; Hebeler, H. K. (2001), J.K.
        Lasser's Your Winning Retirement Plan, Wiley; Steiner, K. (2015), Bud Hebeler's Autopilot withdrawal rule,
        Blog How much can I afford to spend in retirement?, 22.01.2015.

    Hinweise (Python):
        ``raise`` ist in Python ein Schlüsselwort: Argument ``raise_`` (oder
        ``**{"raise": 5}``).

    Beispiel::

        import simlev
        print(simlev.withdrawal_rule(type="vanguard", rate=5, ceiling=5, floor=2.5))
    """
    if "raise" in kwargs:
        raise_ = kwargs.pop("raise")
    if kwargs:
        k = next(iter(kwargs))
        _stop("unused argument (%s = %s)" % (k, _deparse(kwargs[k])))
    type = _e3_choice(type, tuple(_WD_RULES), "withdrawal_rule", "type")  # noqa: A001
    # Länge 1 wie Einzelwert
    (rate, ceiling, floor, cut, raise_, cpr_years, inflation_cap, skip_inflation, smoothing, exp_return, stock_share,
     age, max_age, fv, cape_a, cape_b, ratchet_threshold, ratchet_gap, extra, floor95, min_real, max_real,
     max_rate) = (chk_scalar(v) for v in (
        rate, ceiling, floor, cut, raise_, cpr_years, inflation_cap, skip_inflation, smoothing, exp_return, stock_share,
        age, max_age, fv, cape_a, cape_b, ratchet_threshold, ratchet_gap, extra, floor95, min_real, max_real, max_rate))

    def chk(x, arg, lo=-math.inf, hi=math.inf, what="", inf_ok=False, null_ok=False, lo_open=False):
        if x is None and null_ok:
            return
        v = _num_vec(x)
        if v is None or v.size != 1 or math.isnan(v[0]) or (not inf_ok and not math.isfinite(v[0])) or \
                v[0] < lo or v[0] > hi or (lo_open and v[0] == lo):
            _stop(chk_msg("b1.m_chk", arg, what))

    v = _num_vec(rate)
    if v is None or v.size != 1 or not math.isfinite(v[0]) or v[0] < 0 or v[0] > 100:
        _stop(chk_msg("b1.m_chk_2"))
    # seit 1.6.5 für alle Regeln, die rate nutzen
    if 0 < rate < 0.2 and type in ("constant", "percent", "vanguard", "guyton_klinger", "floor_ceiling", "clyatt",
                                   "ratchet", "endowment", "sensible"):
        _warn(chk_msg("m.chk"))
    chk(ceiling, "ceiling", 0, what="NULL oder eine Zahl >= 0 in Prozent (z. B. 20)", null_ok=True)
    chk(floor, "floor", 0, 100, what="NULL oder eine Zahl von 0 bis 100 in Prozent (z. B. 20)", null_ok=True)
    chk(cut, "cut", 0, 100, what="eine Zahl von 0 bis 100 in Prozent (z. B. 10)")
    chk(raise_, "raise", 0, what="eine Zahl >= 0 in Prozent (z. B. 10)")
    chk(cpr_years, "cpr_years", 0, what="eine Zahl von Jahren >= 0 (z. B. 15)")
    chk_max(cpr_years, SL_MAX_JAHRE, "withdrawal_rule", "cpr_years")   # seit 1.6.4
    chk(inflation_cap, "inflation_cap", 0, what="eine Zahl >= 0 in Prozent oder Inf (unbegrenzt)", inf_ok=True)
    if not isinstance(skip_inflation, (bool, np.bool_)):
        _stop(chk_msg("b1.m_chk_3"))
    chk(smoothing, "smoothing", 0, 100, what="NULL oder eine Zahl von 0 bis 100 in Prozent (z. B. 70)", null_ok=True)
    chk(exp_return, "exp_return", -99.99, what="NULL oder eine Zahl in Prozent p. a. über -100 (z. B. 3.5)",
        null_ok=True)
    chk(stock_share, "stock_share", 0, 100, what="eine Zahl von 0 bis 100 in Prozent (z. B. 60)")
    chk(age, "age", 0, what="ein Alter in Jahren >= 0 (z. B. 65)")
    chk(max_age, "max_age", 0, what="ein Alter in Jahren >= 0 (z. B. 100)")
    if type == "vpw" and age >= max_age:
        chk_stop("ut2.vpw_alter", "withdrawal_rule('vpw')")
    chk(fv, "fv", 0, what="ein Geldbetrag >= 0 (reales Zielvermögen)")
    chk(cape_a, "cape_a", 0, 100, what="eine Zahl von 0 bis 100 in Prozent (z. B. 1.75)")
    chk(cape_b, "cape_b", 0, what="eine Zahl >= 0 (Faktor auf 1 / CAPE, z. B. 0.5)")
    chk(ratchet_threshold, "ratchet_threshold", 0, what="ein Faktor > 0 (z. B. 1.5 = 150 %)", lo_open=True)   # seit 1.6.7: 0 abgelehnt
    chk(ratchet_gap, "ratchet_gap", 0, what="eine Zahl von Jahren >= 0 (z. B. 3)")
    chk_max(ratchet_gap, SL_MAX_JAHRE, "withdrawal_rule", "ratchet_gap")   # seit 1.6.4
    chk(extra, "extra", 0, 100, what="eine Zahl von 0 bis 100 in Prozent (z. B. 10)")
    chk(floor95, "floor95", 0, 100, what="eine Zahl von 0 bis 100 in Prozent (z. B. 95)")
    chk(min_real, "min_real", 0, what="ein Geldbetrag >= 0")
    chk(max_real, "max_real", 0, what="ein Geldbetrag >= 0 oder Inf", inf_ok=True)
    if min_real > max_real:
        _stop(chk_msg("b1.m_chk_4"))
    chk(max_rate, "max_rate", 0, 100, what="eine Zahl von 0 bis 100 in Prozent (z. B. 100)")
    if type == "vpw" and max_rate == 0:
        _stop(chk_msg("b1.m_chk_5"))
    frac = [("ceiling", _NAN if ceiling is None else float(ceiling)), ("floor", _NAN if floor is None else float(floor)),
            ("cut", float(cut)), ("raise", float(raise_)), ("smoothing", _NAN if smoothing is None else float(smoothing)),
            ("inflation_cap", float(inflation_cap)), ("extra", float(extra)), ("floor95", float(floor95)),
            ("max_rate", float(max_rate)), ("cape_a", float(cape_a))]
    # seit 1.6.5: auch cape_a; smoothing und floor95 schon bei Werten > 0 und <= 1
    frac = [(k, v) for k, v in frac if not math.isnan(v) and 0 < v and
            (v <= 1 if k in ("smoothing", "floor95") else v < 0.2)]
    if frac:
        a = _fmtv([v for _, v in frac])
        b = _fmtv([100 * v for _, v in frac])
        _warn(chk_msg("m.chk_2", ", ".join("%s = %s" % (k, s) for (k, _), s in zip(frac, a)), ", ".join("%s = %s" % (k, s) for (k, _), s in zip(frac, b))))
    dflt = {"vanguard": (5, 2.5), "guyton_klinger": (20, 20), "floor_ceiling": (20, 15)}.get(type, (0, 0))
    ceiling = dflt[0] if ceiling is None else ceiling
    floor = dflt[1] if floor is None else floor
    smoothing = (75 if type == "hebeler" else 70) if smoothing is None else smoothing
    # seit 1.6.7 im Kern (research_vec op 57 Art 0)
    exp_return = float(_wd_rv(0, (), [float(stock_share)], 1)[0]) if exp_return is None else exp_return
    return WithdrawalRule([
        ("type", type), ("rate", rate), ("ceiling", ceiling), ("floor", floor), ("cut", cut), ("raise", raise_),
        ("cpr_years", cpr_years), ("inflation_cap", inflation_cap), ("skip_inflation", bool(skip_inflation)),
        ("smoothing", smoothing), ("exp_return", exp_return), ("age", age), ("max_age", max_age), ("fv", fv),
        ("cape_a", cape_a), ("cape_b", cape_b), ("ratchet_threshold", ratchet_threshold),
        ("ratchet_gap", ratchet_gap), ("extra", extra), ("floor95", floor95), ("min_real", min_real),
        ("max_real", max_real), ("max_rate", max_rate)])


def _deparse(v) -> str:
    from ._r.rformat import r_deparse
    return r_deparse(v)


def _is_rule(x) -> bool:
    return isinstance(x, WithdrawalRule) or "withdrawal_rule" in getattr(x, "r_class", ())


def _wd_rv(art, x, par, nout):
    """Rechnungen der Entnahme im Kern (seit 1.6.7; ``research_vec`` op 57, Arten in ``core/research_core_impl.h``)."""
    return _rvec(57, np.asarray(x, dtype=np.float64), np.concatenate(([float(art)], np.asarray(par, dtype=np.float64))),
                 nout)


def _wd_param_vector(rule):
    """Parametervektor für den Kern (Reihenfolge = enum ``P_*`` in ``core/withdrawal_core_impl.h``)."""
    r = rule
    f = float
    return np.array([f(r["rate"]) / 100, f(r["ceiling"]) / 100, f(r["floor"]) / 100, f(r["cut"]) / 100,
                     f(r["raise"]) / 100, f(r["cpr_years"]), f(r["inflation_cap"]) / 100, f(r["smoothing"]) / 100,
                     f(r["exp_return"]) / 100, f(r["cape_a"]) / 100, f(r["cape_b"]), f(r["ratchet_threshold"]),
                     f(r["ratchet_gap"]), f(r["extra"]) / 100, f(r["min_real"]), f(r["max_real"]), f(r["age"]),
                     f(r["max_age"]), f(r["fv"]), f(r["floor95"]) / 100,
                     1.0 if r["skip_inflation"] is True or r["skip_inflation"] is np.True_ else 0.0,
                     f(r["max_rate"]) / 100])


def _wd_ppy(frequency):
    """Perioden je Jahr (``.wd_ppy``)."""
    m = {"year": 1, "quarter": 4, "month": 12}
    if isinstance(frequency, str) and frequency in m:
        return m[frequency]
    _stop(chk_msg("b1.m_wd_ppy"))


def _period_ends(dates, frequency):
    """Letzte Zeile je Kalenderperiode (1-basiert), R: ``.period_ends`` (seit 1.6.7 im Kern ``sl_kal_period_last``)."""
    return _kal_period_last(_dates_days(dates).astype(np.float64),
                            frequency if frequency in ("year", "quarter") else "month")



# ═══════════════════════════════════════════════════════════════════════════
# withdrawal_paths-Objekte, Kohorten
# ═══════════════════════════════════════════════════════════════════════════

class WithdrawalPaths(RList):
    """Periodenmatrizen für die Entnahme (R-Klasse ``withdrawal_paths``)."""

    r_class = ("withdrawal_paths",)


def _chk_periods(years, periods, fn, null_years=False, default_years=30, ppy=12):
    """periods (seit 1.6.5; R ``.chk_periods``): None oder ganze Zahl >= 1, ausschließend zu years."""
    if periods is None:
        return None
    periods = chk_int1(periods, fn, "periods")
    chk_max(periods, SL_MAX_JAHRE * ppy, fn, "periods")
    if (years is not None) if null_years else (years is None or float(years) != float(default_years)):
        chk_stop("b1.years_periods", fn)
    return periods


def _is_wp(x) -> bool:
    return isinstance(x, WithdrawalPaths) or "withdrawal_paths" in getattr(x, "r_class", ())


def _df_col(data, name):
    if isinstance(data, pd.DataFrame):
        return data[name].to_numpy()
    return np.asarray(data[name])


@_quiet
def withdrawal_cohorts(data, *, price="value", inflation=None, years=30, frequency=_DEF_FREQ, step=("month", "year"),
                       wrap=False, cape=None, base_rate=None, inflation_type=_DEF_IT, periods=None):
    """Historische Entnahme-Kohorten bilden.

    Erzeugt rollierende Start-Kohorten (wie Bengen 1994 und die Trinity-Studie) aus einer historischen Kursreihe:
    Für jeden Startmonat bzw. jedes Startjahr entsteht ein Pfad über ``years`` Jahre. Eingabe ist ein DataFrame
    mit Spalte ``date`` und einer Kursspalte (Niveau, keine Renditen) oder ein gespeichertes Ergebnis von
    ``simulation()``. Die Reihe wird auf Monatsenden verdichtet (letzter Wert je Kalendermonat, fehlende Werte
    fortgeschrieben); die Monatsrenditen werden zur gewählten ``frequency`` aufmultipliziert. Die Daten müssen
    jeden Kalendermonat zwischen erstem und letztem Datum enthalten (Tages-, Wochen- oder Monatsdaten); sonst,
    etwa bei Jahresdaten, bricht die Funktion ab. Das Ergebnis geht direkt an ``withdrawal_simulation()``,
    ``withdrawal_max_rate()`` oder ``withdrawal_perfect_rate()``.

    Args:
        data: DataFrame mit Spalte ``date`` (Klasse Date oder umwandelbar) und der Kursspalte ``price`` (ggf. auch
            Spalten für ``inflation``, ``cape``, ``base_rate``), oder ein ``SimLevResult``: dann wird dessen
            zeitgewichteter Wertindex ``result_index()`` verwendet, ``price`` ignoriert, und nur ``None`` oder ein
            Prozentsatz für ``inflation`` ist erlaubt (keine ``cape``- oder ``base_rate``-Spalten).
        price: Name der Kursspalte des Portfolios (Total-Return-Niveau, nach Kosten), z. B. eine Backcast-Reihe.
            Standard ``"value"``.
        inflation: ``None`` (Standard; keine Inflation), Zahl = konstante Inflation in Prozent p. a. (2 = 2 % p.
            a., tagesgenau über 365.25 Tage je Jahr umgerechnet) oder Zeichenkette = Name einer Preisindex-Spalte
            (CPI-Niveau, z. B. HVPI) bzw. einer Ratenspalte (siehe ``inflation_type``).
        years: Länge jeder Kohorte in Jahren (Standard 30; intern 12 x ``years`` Monate). Seit 1.6.4 eine ganze Zahl von 1 bis 100, auch bei ``"quarter"`` und ``"month"``
            (vorher jede Zahl, die ganze Perioden ergab, z. B. 2.5).
        periods: Seit 1.6.5: Kohortenlänge in Perioden der gewählten ``frequency`` (ganze Zahl von 1 bis 100 x
            Perioden je Jahr) statt ``years``; erlaubt Längen, die keine ganzen Jahre sind (z. B. 30 Monate).
            ``years`` muss dann beim Standard 30 bleiben, sonst Fehler. ``None`` (Standard) = ``years`` gilt.
        frequency: Periodenlänge der Entnahme-Simulation: ``"year"`` (Standard), ``"quarter"`` oder ``"month"``.
        step: Abstand der Kohortenstarts: ``"month"`` (Standard; jede Kohorte beginnt einen Monat später) oder
            ``"year"`` (alle 12 Monate).
        wrap: Logisch (Standard ``False``). ``True``: Kohorten über das Datenende hinaus durch Fortsetzung am
            Datenanfang verlängern (wie FI Calc, Option "loop"), so dass jeder Startzeitpunkt gemäß ``step`` eine
            Kohorte ergibt; ``False``: nur Kohorten, die vollständig in den Daten liegen. Seit 1.7.0 ist eine
            Kohorte, die länger als die Daten ist, mit ``wrap=True`` ein Fehler.
        cape: Optional Name einer Spalte mit CAPE-Werten (für die Regel ``"cape"`` in ``withdrawal_rule()``);
            verwendet wird der Wert zu Beginn jeder Periode.
            Seit 1.6.4 ohne NA: CAPE für jeden Tag angeben (vorher fortgeschrieben bzw. als fehlend gerechnet).
        base_rate: Optional Name einer Spalte mit dem Basiszins in Prozent (2.5 = 2,5 %) für die Vorabpauschale
            (Wert zu Beginn jeder Periode); sonst gilt ``base_rate`` aus ``withdrawal_simulation()``.
            Seit 1.6.4 ohne NA: Basiszins für jeden Tag angeben, Jahre ohne Basiszins als 0.
        inflation_type: Behandlung einer Spalte in ``inflation``: ``"level"`` (Reihe ist ein Preisindex-Niveau;
            Inflation = Verhältnis der Monatsendwerte) oder ``"rate_pa"`` (Reihe ist eine Inflationsrate in
            Prozent pro Jahr, 2 = 2 % p. a., nicht je Datenperiode, kein Anteil; je Zeile über die Kalendertage
            seit der Vorzeile aufgezinst, Π (1 + r/100)^Tage/365.25). Stammt ``data`` aus ``bootstrap_data()`` und
            ist die Spalte in ``bootstrap_config()`` ausdrücklich als ``aux_type = "rate"`` gekennzeichnet
            (Attribut ``aux_type`` des DataFrames), ergibt sich ``"rate_pa"`` daraus; ``inflation_type`` kann dann
            entfallen und muss, wenn angegeben, dazu passen (sonst Fehler). Ohne Attribut gilt ``inflation_type``
            (Standard ``"level"``, bisheriges Verhalten). Das Attribut geht bei Umformungen wie ``transform()``,
            ``merge()``, ``cbind()`` oder Speichern als CSV verloren; dann ``inflation_type = "rate_pa"`` angeben.
            Bei Zahl oder ``None`` in ``inflation`` ohne Wirkung.

    Eingaben (seit 1.6.4): ``data`` nur als Tabelle; ``inflation`` als Zahl endlich und > -100; genannte Spalten
    (``price``, ``inflation``, ``cape``, ``base_rate``) müssen in ``data`` stehen und Zahlen enthalten (kein
    Text, keine Kategorie; eine Spalte nur aus NA gilt als Zahlenspalte); ``wrap`` nur TRUE oder FALSE.

    Returns:
        Objekt der Klasse ``withdrawal_paths`` (Liste) mit ``returns`` (Matrix Perioden x Kohorten der
        Brutto-Periodenrenditen), ``inflation`` (gleiche Form, Brutto-Inflation je Periode; ohne Inflation 1),
        ``cape`` und ``base_rate`` (Matrizen der Werte zu Periodenbeginn oder ``None``), ``frequency``,
        ``start_dates`` (Datum des Monatsendwerts, ab dem jede Kohorte läuft), ``historical = True``, ``wrap`` und
        ``source`` (Name der Kursspalte).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        d = pd.DataFrame({"date": pd.date_range("1990-01-01", "2019-12-01", freq="MS")})
        d["depot"] = 100 * np.cumprod(np.exp(rng.normal(0.005, 0.04, len(d))))
        coh = simlev.withdrawal_cohorts(d, price="depot", inflation=2, years=20, step="year")
        ws = simlev.withdrawal_simulation(coh, rule=simlev.withdrawal_rule(type="constant", rate=4))
        print(coh["returns"].shape)
    """
    fn = "withdrawal_cohorts"
    it_given = inflation_type is not _DEF_IT
    frequency = _e3_choice(frequency, _DEF_FREQ, fn, "frequency")
    step = _e3_choice(step, ("month", "year"), fn, "step")
    inflation_type = _e3_choice(inflation_type, _DEF_IT, fn, "inflation_type")
    wrap = chk_bool1(wrap, fn, "wrap")
    inflation = chk_scalar(inflation)                  # Länge 1 wie Einzelwert
    years = chk_scalar(years)
    if _is_result(data):
        if isinstance(inflation, str) or cape is not None or base_rate is not None:
            chk_stop("rs.ergebnis_zusatz", fn)
        data = result_index(data)
        price = "value"
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle, Namen, Inflation als Zahl > -100 oder Spaltenname,
    # genannte Spalten vorhanden und numerisch
    chk_df(data, fn, "data")
    for a, v in (("price", price), ("inflation", inflation), ("cape", cape), ("base_rate", base_rate)):
        chk_nofactor(v, fn, a)
    price = chk_name1(price, fn, "price")
    if isinstance(inflation, str) or (isinstance(inflation, (list, tuple, np.ndarray)) and len(inflation) and
                                      all(isinstance(v, str) for v in inflation)):
        chk_name1(inflation, fn, "inflation")
    elif inflation is not None and not isinstance(inflation, (bool, np.bool_)) and _num_vec(inflation) is not None:
        chk_num1(inflation, fn, "inflation", lo=-100, lo_open=True)
    elif inflation is not None:
        chk_stop("zahl_oder_spalte", fn, "inflation")
    cape = chk_name1(cape, fn, "cape", null_ok=True)
    base_rate = chk_name1(base_rate, fn, "base_rate", null_ok=True)
    names = [str(c) for c in data.columns] if isinstance(data, pd.DataFrame) else list(data.keys())
    if not all(c in names for c in ("date", price)):
        chk_stop("rs.date_kurs", fn)
    xcols = ([inflation] if isinstance(inflation, str) else []) + [c for c in (cape, base_rate) if c is not None]
    chk_cols(data, xcols, fn)
    _e3_datecol(data, fn)
    for k in [price] + xcols:
        _e3_numcol(data, k, fn)
    # seit 1.6.4 CAPE und Basiszins ohne NA
    if cape is not None:
        chk_col_nona(data, cape, fn, chk_msg("hinweis.cape"))
    if base_rate is not None:
        chk_col_nona(data, base_rate, fn, chk_msg("hinweis.basiszins"))
    at = data.attrs.get("aux_type") if isinstance(data, pd.DataFrame) else None
    attr_rate = False
    if isinstance(inflation, str) and at is not None:
        nm = _names(at) or []
        vals = _values(at)
        attr_rate = inflation in nm and vals[nm.index(inflation)] == "rate"
    if attr_rate and it_given and inflation_type != "rate_pa":
        _stop(chk_msg("m.withdrawal_cohorts", inflation))
    infl_rate = isinstance(inflation, str) and (attr_rate or inflation_type == "rate_pa")
    dd = _to_date(_df_col(data, "date"), "withdrawal_cohorts: data$date")
    if np.isnat(np.asarray(dd).astype("datetime64[D]")).any():
        chk_stop("spalte_na", fn, "date", "")                    # seit 1.6.4 (R bisher Rohfehler)
    o = np.argsort(_dates_days(dd), kind="stable")
    dates = dd[o]

    def col(name):
        src = pd.Series(_df_col(data, name))
        v = np.array(pd.to_numeric(src, errors="coerce"), dtype=np.float64)
        if src.dtype.kind != "f":              # as.numeric: Fehlendes/Unlesbares → NA (Float-Werte behalten ihr Bitmuster)
            keep = np.array([isinstance(z, (float, np.floating)) for z in src.tolist()], dtype=bool)
            v[np.isnan(v) & ~keep] = _NA
        return v[o]

    # seit 1.6.7 Lückenregel: Zeilen vor dem ersten Kurs (und dem ersten Wert einer Inflationsspalte) entfallen mit
    # Hinweis (bis 1.6.6 rückwärts gefüllt; R withdrawal_cohorts)
    ok0 = ~np.isnan(col(price))
    if isinstance(inflation, str):
        ok0 &= ~np.isnan(col(inflation))
    f0 = np.flatnonzero(ok0)
    if f0.size and f0[0] > 0:
        f0 = int(f0[0])
        from ._dates import fmt_date
        _message(chk_msg("kal.wd_vor", fn, f0, fmt_date(int(_dates_days(dates[f0:f0 + 1])[0]))))
        o = o[f0:]
        dates = dates[f0:]

    # seit 1.6.7 im Kern (sl_wd_monthly, core/slc_wd.cpp): Monatsenden (letzter Wert je Kalendermonat, fehlende Werte
    # fortgeschrieben), Prüfungen als Codes (Monatslücke, seit 1.6.5 Kurs- und Indexniveau endlich und > 0, Monatsfaktor
    # der Rate), Preisindex und Monatsquotienten; die Meldungen stehen hier
    n = len(dates)
    n1 = max(n, 1)
    im = 0 if inflation is None else 2 if infl_rate else 1 if isinstance(inflation, str) else 3
    ends = np.empty(n1, dtype=np.int64)
    mret, minf = np.empty(n1), np.empty(n1)
    mcape = np.empty(n1) if cape is not None else None
    mbrate = np.empty(n1) if base_rate is not None else None
    ne, code, bad, jd = _ext.slc_wd_monthly(
        _dates_days(dates).astype(np.float64), np.ascontiguousarray(col(price)), im,
        np.ascontiguousarray(col(inflation)) if isinstance(inflation, str) else None,
        float(inflation) if im == 3 else 0.0,
        np.ascontiguousarray(col(cape)) if cape is not None else None,
        np.ascontiguousarray(col(base_rate)) if base_rate is not None else None, ends, mret, minf, mcape, mbrate)
    ends = ends[:ne]
    mdates = dates[ends - 1]
    if code == 1:
        _stop(chk_msg("m.withdrawal_cohorts_2", str(mdates[bad - 1]), str(mdates[bad]), (" (Jahresdaten? Dann Jahresrenditen als Matrix Jahre x Kohorten an withdrawal_simulation() \u00fcbergeben)"
             if jd else "")))
    if code in (2, 3):
        chk_stop("b1.niveau", fn, price if code == 2 else inflation, str(mdates[bad - 1]))
    if code == 4:
        chk_stop("rs.rate_monat", fn, inflation)
    nm = max(ne - 1, 0)
    mret, minf = mret[:nm], minf[:nm]
    ppy = _wd_ppy(frequency)
    mpp = 12 // ppy
    # seit 1.6.4 ganze Jahre von 1 bis 100, auch bei frequency "quarter"/"month" (bis 1.6.3
    # jede Zahl > 0, die ganze Perioden ergab, z. B. 2.5 bei Monaten)
    years = chk_jahre(years, fn, "years")
    # seit 1.6.5: Kohortenlänge wahlweise in Perioden von frequency (periods; years dann nur 30)
    periods = _chk_periods(years, periods, fn, ppy=ppy)
    len_m = int(_r_round0(float(years) * 12)) if periods is None else int(periods) * mpp
    # seit 1.6.7: mit wrap keine Kohorte, die länger als die Daten ist (sie liefe mehrfach durch dieselben Renditen)
    if wrap and len_m > nm:
        chk_stop("b9.wrap_lang", fn, len_m, nm)
    # seit 1.6.7 im Kern (sl_wd_cohorts): Starts je Monat bzw. alle 12 Monate (ohne wrap nur vollständige), Monate je
    # Kohorte modulo nm, Produkt je Periode, CAPE und Basiszins zu Periodenbeginn
    mc = mcape[:ne] if mcape is not None else None
    mb = mbrate[:ne] if mbrate is not None else None
    starts = np.empty(max(nm, 1), dtype=np.int64)
    ns = _ext.slc_wd_cohorts(mret, minf, mc, mb, len_m, mpp, step == "year", bool(wrap), starts, None, None, None, None)
    # seit 1.6.4 ohne volle Monatsrendite die Meldung (bis dahin "wrong sign in 'by' argument")
    if not ns:
        chk_stop("rs.kohorte_kurz", fn)
    npr = len_m // mpp
    Rm, Im = np.empty((ns, npr)), np.empty((ns, npr))
    Cm = np.empty((ns, npr)) if mc is not None else None
    Bm = np.empty((ns, npr)) if mb is not None else None
    _ext.slc_wd_cohorts(mret, minf, mc, mb, len_m, mpp, step == "year", bool(wrap), starts, Rm, Im, Cm, Bm)
    starts = starts[:ns]
    return WithdrawalPaths([
        ("returns", np.ascontiguousarray(Rm.T)), ("inflation", np.ascontiguousarray(Im.T)),
        ("cape", np.ascontiguousarray(Cm.T) if Cm is not None else None),
        ("base_rate", np.ascontiguousarray(Bm.T) if Bm is not None else None), ("frequency", frequency), ("start_dates", mdates[starts - 1]),
        ("historical", True), ("wrap", bool(wrap)), ("source", price)])


@_quiet
def result_index(x, *, base=100):
    """Zeitgewichteter Wertindex eines Simulationsergebnisses.

    Bildet aus einem ``SimLevResult`` den um Ein- und Auszahlungen bereinigten Wertindex (Basis der TTWROR). Damit
    lässt sich jedes gespeicherte Ergebnis von ``simulation()`` als Renditequelle für ``withdrawal_simulation()``
    verwenden. Verwendet wird der von ``simulation()`` gespeicherte Index ``twr_index``: an Tagen ohne Zahlung I_t
    = I_t-1 W_t / W_t-1; an Tagen mit Zahlung wird der Vortagesbestand zum Schlusskurs vor der Zahlung bewertet
    (siehe ``simulation()``, Abschnitt Kennzahlen), sodass die Zahlung die Rendite nicht verzerrt. W_t ist der
    Depotwert. Für ältere Ergebnisse ohne ``twr_index`` gilt I_t = I_t-1 (W_t - F_t) / W_t-1 mit F_t = Summe der
    Ein- und Auszahlungen aller Assets am Tag t; nicht endliche Tagesfaktoren (z. B. bei Depotwert 0) werden dabei
    als 1 gesetzt.

    Args:
        x: Objekt der Klasse ``SimLevResult`` (Ergebnis von ``simulation()``).
        base: Startwert des Index (einzelne endliche Zahl > 0, Standard 100).

    Eingaben (seit 1.6.4): ``base`` ist eine einzelne endliche Zahl > 0.

    Returns:
        DataFrame mit einer Zeile je Simulationstag und den Spalten ``date`` (Date), ``value`` (Index, beginnt bei
        ``base``), ``worth`` (Depotwert) und ``flows`` (Summe der Ein-/Auszahlungen je Tag, Geldbetrag).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 400
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["ETF"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        res = simlev.simulation(d, simlev.create_strategy(ETF=simlev.asset_config(asset_class="etf")),
                                dca=simlev.dca_plan(value=100, span=1))
        print(simlev.result_index(res).head())
    """
    if not _is_result(x):
        chk_stop("klasse", "result_index", "x", "simulation()")
    base = chk_num1(base, "result_index", "base", lo=0, lo_open=True)   # Startwert des Index (seit 1.6.4 geprüft)
    w = np.asarray(_rget(x, "worth"), dtype=np.float64).ravel()
    n = len(w)
    rep = _rget(x, "report", {})
    # seit 1.6.5: ein Tag mit mehreren Assets ergibt die Summe der Zahlungen (bis 1.6.4 ein Wert je Asset, Rohfehler)
    fls = [np.asarray(_get(a, "flows"), dtype=np.float64).ravel() for a in (rep.values() if isinstance(rep, Mapping)
                                                                          else rep)]
    twr = _rget(x, "twr_index")
    tw = np.asarray(twr, dtype=np.float64).ravel() if twr is not None and len(np.asarray(twr).ravel()) == n else np.zeros(0)
    # seit 1.6.7 im Kern (research_vec op 37): Summe der Zahlungen je Tag (long double wie R), Index der Engine bzw. bei
    # älteren Ergebnissen ohne twr_index Zahlung zum Tagesende, base * Index
    F = np.concatenate(fls) if fls else np.zeros(0)
    o = _rvec(37, np.concatenate([w, F, tw]), [n, len(fls), len(tw), 0, float(base)], 2 * n)
    idx, fl = o[:n], o[n:]
    dates = np.asarray(_rget(x, "dates"))
    if dates.dtype.kind in "iuf":
        dates = (np.datetime64("1970-01-01", "D") + dates.astype(np.int64).astype("timedelta64[D]"))
    else:
        dates = dates.astype("datetime64[D]")
    return pd.DataFrame({"date": dates, "value": idx, "worth": w, "flows": fl})


@_quiet
def _anniv_ends(dates, frequency, who=None):
    """Periodenenden als Jahrestage ab Startdatum (1-basierte Zeilen), R: ``.anniv_ends`` (seit 1.6.7 im Kern
    ``sl_kal_anniv_ends``). Seit 1.6.7 mit ``who``: Abbruch, wenn Zeilen gröber als frequency sind (Ziele fallen auf
    dieselbe Zeile; bis 1.6.6 still zusammengelegt)."""
    e, nz = _kal_anniv_ends(_dates_days(dates).astype(np.float64), {"year": 12, "quarter": 3, "month": 1}[frequency],
                            zus=True)
    if who is not None and nz > 0:
        chk_stop("kal.pfad_grob", who, frequency, nz)
    return e


def _wd_per(day, ends, mode, v):
    """Periodenwerte eines Pfads an den Enden ``ends`` (1-basiert; Kern ``sl_wd_path_periods``, seit 1.6.7): mode 0
    Quotient, 1 Rate p. a. als Niveau über die Tage ``day``, 2 Wert zu Periodenbeginn -> (Werte, bad)."""
    out = np.empty(max(len(ends) - 1, 0))
    bad = _ext.slc_wd_path_periods(None if day is None else np.ascontiguousarray(day, dtype=np.float64),
                                   np.ascontiguousarray(ends, dtype=np.int64), int(mode),
                                   np.ascontiguousarray(v, dtype=np.float64), out)
    return out, bad


def _aux_kind(cfg, inflation, it_given, inflation_type):
    sets = list(_get(cfg, "aux_type_set", []) or [])
    if not isinstance(inflation, str) or inflation not in sets:
        return None
    at = _get(cfg, "aux_type")
    nm = _names(at) or []
    k = _values(at)[nm.index(inflation)]
    it = "level" if k == "level" else "rate_pa"
    if it_given and inflation_type != it:
        chk_stop("rs.infl_typ", "withdrawal_paths", inflation, k, it)
    return k


def _is_result_list(x) -> bool:
    if isinstance(x, Mapping) and not isinstance(x, RList):
        vals = list(x.values())
    elif isinstance(x, (list, tuple)):
        vals = list(x)
    else:
        return False
    return bool(vals) and all(_is_result(v) for v in vals)


@_quiet
def withdrawal_paths(x, *, column=None, strategy=None, inflation=None, inflation_type=_DEF_IT, frequency=_DEF_FREQ,
                     dates=None, start="2000-01-01", cape=None):
    """Pfade in Perioden-Renditen für Entnahmen umwandeln.

    Wandelt fertige Simulationen in die Periodenmatrizen von ``withdrawal_simulation()`` um, damit sich eine
    Entnahmephase auf bereits gerechnete Pfade setzen lässt. Perioden beginnen am Startdatum der Pfade und enden
    an den Jahrestagen (bzw. Quartals- oder Monatstagen) danach, je vom Startdatum gezählt und auf das Monatsende
    begrenzt (Start 31.01.: 29.02., 31.03., 30.04. ...); eine unvollständige letzte Periode entfällt.

    Args:
        x: ``SimLevBootstrapStudy``, Liste von ``SimLevResult`` oder ``bootstrap_result`` (siehe oben).
        column: Nur bei ``bootstrap_result`` (dort Pflicht): Name der Kursspalte im Pfad (Index oder
            Hebelprodukt).
        strategy: Nur bei ``SimLevBootstrapStudy``: Strategiename. ``None`` (Standard) = erste gespeicherte
            Strategie.
        inflation: ``None`` (Standard; keine Inflation, Faktor 1), Zahl = konstante Inflation in Prozent p. a. (2
            = 2 % p. a., über die Kalendertage der Perioden umgerechnet) oder Zeichenkette = Name einer
            Zusatzreihe: bei ``bootstrap_result`` eine Spalte der Pfade (aus ``aux`` in ``bootstrap_config()``;
            Behandlung nach ``aux_type`` bzw. ``inflation_type``), bei Studien eine mit ``keep_aux`` gespeicherte
            Reihe (deren gespeicherte Periodenfaktoren werden direkt als Brutto-Inflation verwendet; nicht
            endliche Faktoren oder Werte <= 0 sind ein Fehler). Eine Reihe mit ``aux_type = "rate"`` gilt dabei
            immer als Inflationsrate in Prozent pro Jahr (2 = 2 % p. a.; nicht je Datenperiode, kein Anteil), je
            Pfadzeile über die Kalendertage aufgezinst, Π (1 + r/100)^Tage/365.25. Bei Ergebnislisten nur ``None``
            oder eine Zahl.
        inflation_type: Behandlung einer Zusatzreihe in ``inflation``: ``"level"`` (Reihe ist ein
            Preisindex-Niveau; Inflation = Verhältnis des kumulierten Niveaus an den Periodenenden, d. h. die
            historischen Zeilenverhältnisse der gezogenen Zeilen) oder ``"rate_pa"`` (Reihe ist eine
            Inflationsrate in Prozent pro Jahr, 2 = 2 % p. a., nicht je Datenperiode, kein Anteil; je Pfadzeile
            über die Kalendertage aufgezinst, Π (1 + r/100)^Tage/365.25). Ist die Art der Reihe in
            ``bootstrap_config()`` mit ``aux_type`` ausdrücklich angegeben, ergibt sich die Behandlung daraus
            (``"level"`` bzw. ``"rate"`` -> ``"rate_pa"``); ``inflation_type`` kann dann entfallen und muss, wenn
            angegeben, dazu passen (sonst Fehler). Ohne Angabe in ``aux_type`` gilt das bisherige Verhalten: bei
            ``bootstrap_result`` entscheidet ``inflation_type`` (Standard ``"level"``; verwendet wird die
            Niveau-Variante im Pfad, Attribut ``aux_level`` aus ``bootstrap()``); bei Studien werden die mit
            ``keep_aux`` gespeicherten Faktoren (Niveau-Variante) unverändert verwendet, ein ausdrückliches
            ``inflation_type = "rate_pa"`` ist dort ein Fehler (die Rate lässt sich aus den gespeicherten Faktoren
            nicht gewinnen; ``aux_type = [<Name> = "rate"]`` angeben und die Studie neu rechnen).
        frequency: Periodenlänge: ``"year"`` (Standard), ``"quarter"`` oder ``"month"``. Bei Studien gilt
            stattdessen die gespeicherte Frequenz.
        dates, start: Nur bei ``bootstrap_result``: Kalender der Pfadzeilen. ``dates`` = Date-Vektor (oder in Date
            umwandelbar) mit genau einem Datum je Pfadzeile, streng aufsteigend; ``None`` (Standard) = seit 1.7.0
            eine Pfadzeile je Handelstag im Kalender der Daten ab ``start`` (Standard ``"2000-01-01"``; ohne Datum der
            Daten Montag bis Freitag; bis 1.6.6 Kalendertage), mit Hinweis; siehe ``bootstrap_data()``. Liegen die
            Zeilen weiter auseinander als ``frequency``, bricht die Funktion seit 1.7.0 ab (bis 1.6.6 still
            zusammengelegt).
        cape: Nur bei ``bootstrap_result``: optional Name einer Pfadspalte mit CAPE-Werten (Wert zu
            Periodenbeginn) für die Regel ``"cape"``.

    Eingaben (seit 1.6.4): ``start`` ist ein einzelnes Datum (Datum oder Text ``"JJJJ-MM-TT"``, keine Zahl);
    ``inflation`` als Zahl > -100; ``cape`` muss eine Spalte der Pfade sein; Namen sind einzelne, nicht leere
    Texte.

    Returns:
        Objekt der Klasse ``withdrawal_paths`` (Liste) mit ``returns`` (Matrix Perioden x Pfade der
        Brutto-Periodenrenditen), ``inflation`` (gleiche Form, Brutto-Inflation je Periode), ``cape`` (Matrix oder
        ``None``), ``base_rate = None``, ``frequency``, ``start_dates = None``, ``historical = False``,
        ``weights`` (Pfadgewichte oder ``None``) und ``source`` (Spaltenname, ``"study:"`` mit angehängtem
        Strategienamen oder ``"results"``).

    Details:
        Akzeptierte Eingaben ``x``:

        - ``SimLevBootstrapStudy``: Ergebnis von ``bootstrap_study()``, das mit ``keep_returns = "year"``,
          ``"quarter"`` oder ``"month"`` gerechnet wurde. Verwendet die gespeicherten zeitgewichteten
          Periodenrenditen der Strategie ``strategy`` und deren Frequenz (``frequency`` wird ignoriert); Pfade mit
          fehlenden Werten entfallen; die Pfadgewichte der Studie werden übernommen.
        - Liste von ``SimLevResult``: z. B. gespeicherte Läufe von ``simulation()`` auf Bootstrap-Pfaden; je
          Element ein Pfad über dessen zeitgewichteten Wertindex (``result_index()``). Alle Ergebnisse müssen
          gleich viele Tage haben; der Kalender des ersten Ergebnisses gilt.
        - ``bootstrap_result``: Ergebnis von ``bootstrap()``; ``column`` wählt die Kursspalte der Pfade, die
          Pfadgewichte werden übernommen.

        Ein einzelnes ``SimLevResult`` wird hier nicht angenommen (dafür ``withdrawal_cohorts()``). Bereits
        fertige ``withdrawal_paths`` (aus ``withdrawal_cohorts()`` oder ``bootstrap_pooled()``) und
        Renditematrizen werden direkt an ``withdrawal_simulation()`` übergeben; ``withdrawal_simulation()`` ruft
        diese Funktion für Studien und Ergebnislisten auch selbst auf.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(2)
        d = pd.DataFrame({"us": 1 + rng.normal(3e-4, 0.01, 1500), "infl": 2.0})
        cfg = simlev.bootstrap_config({"us": "us"}, aux={"infl": "infl"})
        b = simlev.bootstrap(d, cfg, method="stationary", n=20, params={"L": 50}, path_length=3653, seed=1, progress=False)
        wp = simlev.withdrawal_paths(b, column="us", inflation="infl", inflation_type="rate_pa")
        print(wp["returns"].shape)   # 10 Jahre x 20 Pfade
    """
    fn = "withdrawal_paths"
    it_given = inflation_type is not _DEF_IT
    frequency = _e3_choice(frequency, _DEF_FREQ, fn, "frequency")
    inflation_type = _e3_choice(inflation_type, _DEF_IT, fn, "inflation_type")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Namen, Startdatum (Datum oder "JJJJ-MM-TT"); Länge 1 wie
    # Einzelwert
    for a, v in (("column", column), ("strategy", strategy), ("cape", cape), ("inflation", inflation), ("start", start),
                 ("dates", dates)):
        chk_nofactor(v, fn, a)
    column = chk_name1(column, fn, "column", null_ok=True)
    strategy = chk_name1(strategy, fn, "strategy", null_ok=True)
    cape = chk_name1(cape, fn, "cape", null_ok=True)
    start = chk_date1(start, fn, "start")
    inflation = chk_scalar(inflation)
    if inflation is not None:
        ok_inf = (isinstance(inflation, str) and inflation != "") or (_num1(inflation))
        if isinstance(inflation, (list, tuple, np.ndarray, pd.Series)) or not ok_inf:
            chk_stop("ut2.inflation_pfade", "withdrawal_paths")
        if not isinstance(inflation, str):
            chk_num1(inflation, fn, "inflation", lo=-100, lo_open=True)

    def infl_from(n_per, n_paths, ends_dates):
        if inflation is None:
            return np.ones((n_per, n_paths))
        if isinstance(inflation, str):
            return None
        # seit 1.6.7 im Kern (sl_wd_infl_const): (1 + inflation / 100)^(Tage der Periode / 365.25)
        de = _dates_days(ends_dates).astype(np.float64)
        f = np.empty(max(len(de) - 1, 0))
        _ext.slc_wd_infl_const(de, float(inflation), f)
        return np.resize(f, n_per * n_paths).reshape((n_per, n_paths), order="F")

    def mk(R, I, C, w, src, freq):
        return WithdrawalPaths([
            ("returns", _as_matrix(R)), ("inflation", _as_matrix(I)), ("cape", _as_matrix(C) if C is not None else None),
            ("base_rate", None), ("frequency", freq), ("start_dates", None), ("historical", False), ("weights", w),
            ("source", src)])

    # 1) Gespeicherte Bootstrap-Studie
    if _is_study(x):
        if x.get("returns") is None:
            chk_stop("rs.studie_renditen", fn)
        rets = x["returns"]
        strategy = list(rets.keys())[0] if strategy is None else strategy
        if strategy not in rets:
            chk_stop("rs.strategie", fn, strategy, ", ".join(rets.keys()))
        freq = x["returns_frequency"]
        R = np.asarray(rets[strategy], dtype=np.float64)
        ok = np.isnan(R).sum(axis=0) == 0
        if isinstance(inflation, str):
            ar = x.get("aux_returns") or {}
            if ar.get(inflation) is None:
                chk_stop("rs.aux_gespeichert", fn, inflation)
            kind = _aux_kind(x["config"], inflation, it_given, inflation_type)
            if kind is None and it_given and inflation_type == "rate_pa":
                _stop(chk_msg("m.mk", inflation, inflation))
            I0 = np.asarray(ar[inflation], dtype=np.float64)
            r = I0[:, ok]
            bad = ~np.isfinite(r) | (r <= 0)
            if bad.any():
                _stop(chk_msg("m.aux_rate_faktoren" if kind == "rate" else "m.aux_niveau", inflation))
            I = I0
        else:
            I = infl_from(R.shape[0], R.shape[1], x["returns_dates"])
        w = x.get("path_weights")
        return mk(R[:, ok], I[:, ok], None, None if w is None else np.asarray(w, dtype=np.float64)[ok],
                  "study:" + strategy, freq)
    # 2) Liste von simulation()-Ergebnissen
    if not _is_boot_result(x) and _is_result_list(x):
        if isinstance(inflation, str):
            chk_stop("rs.liste_infl", fn)
        lst = list(x.values()) if isinstance(x, Mapping) else list(x)
        idx = [result_index(r) for r in lst]
        ends = _anniv_ends(idx[0]["date"].to_numpy(), frequency, fn)
        if len(ends) < 2:
            chk_stop("rs.ergebnisse_kurz", fn)
        vecs = []
        for d in idx:
            if len(d) != len(idx[0]):
                chk_stop("rs.ergebnisse_laenge", fn)
            vecs.append(_wd_per(None, ends, 0, d["value"].to_numpy())[0])
        R = _vapply_mat(vecs, len(ends) - 1)
        return mk(R, infl_from(R.shape[0], R.shape[1], idx[0]["date"].to_numpy()[ends - 1]), None, None, "results",
                  frequency)
    # 3) bootstrap()-Pfade
    if not _is_boot_result(x):
        chk_stop("ut2.pfade_x", "withdrawal_paths")
    if column is None:
        chk_stop("ut2.pfade_column", "withdrawal_paths")
    P1 = x["paths"][0]
    cn = [str(c) for c in P1.columns]
    if column not in cn:
        chk_stop("rs.spalte_pfad", fn, column, ", ".join(cn))
    if cape is not None and cape not in cn:
        chk_stop("e3.pfadspalte", fn, cape, "cape", ", ".join(cn))
    nr = P1.shape[0]
    if dates is None:
        # seit 1.6.7 Tage der Pfadzeilen aus dem Kern (sl_kal_pfadtage: eine Pfadzeile = ein Handelstag im Kalender der
        # Daten, sonst Montag bis Freitag; bis 1.6.6 Kalendertage ab start)
        from .bootstrap import _seq_dates
        day = _dates_days(_seq_dates(np.datetime64(start, "D"), nr, x.get("calendar"), fn)).astype(np.float64)
    else:
        dates = np.asarray(_to_date(dates, "dates")).astype("datetime64[D]")
        if len(dates) != nr:
            chk_stop("rs.dates_pfade", fn, len(dates), int(nr))
        if np.isnat(dates).any() or (np.diff(_dates_days(dates)) <= 0).any():
            chk_stop("ut2.dates_streng", "withdrawal_paths")
        day = _dates_days(dates).astype(np.float64)
    ends, nz = _kal_anniv_ends(day, {"year": 12, "quarter": 3, "month": 1}[frequency], zus=True)
    if nz > 0:
        chk_stop("kal.pfad_grob", fn, frequency, nz)
    if len(ends) < 2:
        chk_stop("rs.pfade_kurz", fn)

    def per(v, mode=0):
        # seit 1.6.7 im Kern (sl_wd_path_periods): Quotient an den Periodenenden (0), Rate p. a. als Niveau über die
        # Kalendertage (1), Wert zu Periodenbeginn (2); bad = ein Wert nicht endlich oder <= 0
        return _wd_per(day, ends, mode, v)

    n_per = len(ends) - 1
    R = _vapply_mat([per(P[column].to_numpy())[0] for P in x["paths"]], n_per)
    I = infl_from(R.shape[0], R.shape[1], (day[ends - 1]).astype(np.int64).astype("datetime64[D]"))
    if I is None:
        if inflation not in cn:
            chk_stop("rs.aux_pfad", fn, inflation, ", ".join(cn))
        kind = _aux_kind(_get(x, "config", {}), inflation, it_given, inflation_type)
        if kind is not None:
            inflation_type = "level" if kind == "level" else "rate_pa"
        vecs = []
        for P in x["paths"]:
            if inflation_type == "rate_pa":
                r, bad = per(P[inflation].to_numpy(dtype=np.float64), 1)
                if bad:
                    chk_stop("rs.rate_periode", fn, inflation)
                vecs.append(r)
                continue
            lv = P.attrs.get("aux_level") if isinstance(P, pd.DataFrame) else None
            if kind == "level":
                v = P[inflation].to_numpy(dtype=np.float64)
            elif lv is not None and inflation in [str(c) for c in lv.columns]:
                v = lv[inflation].to_numpy(dtype=np.float64)
            elif _get(x, "method") in ("wild", "reset"):
                v = P[inflation].to_numpy(dtype=np.float64)
            else:
                _stop(chk_msg("m.per", inflation, _get(x, "method")))
            r, bad = per(v)
            if bad:
                chk_stop("rs.niveau", fn, inflation)
            vecs.append(r)
        I = _vapply_mat(vecs, n_per)
    C = None
    if cape is not None:
        cv = [per(P[cape].to_numpy(dtype=np.float64), 2)[0] for P in x["paths"]]
        C = _vapply_mat(cv, n_per)   # seit 1.6.4 auch bei einer Periode Perioden x Pfade
    w = _get(x, "weights")
    return mk(R, I, C, w, column, frequency)


# ═══════════════════════════════════════════════════════════════════════════
# Perfect Withdrawal Rate
# ═══════════════════════════════════════════════════════════════════════════

def _nrow_ncol(a):
    """Zeilen und Spalten wie R ``NROW``/``NCOL`` (Vektor: eine Spalte)."""
    return (1, 1) if a.ndim == 0 else (a.shape[0], 1) if a.ndim == 1 else (a.shape[0], a.shape[1])


@_quiet
def _annual_real(wp):
    """Reale Jahresrenditen aus Perioden-Matrizen (R: ``.annual_real``)."""
    ppy = _wd_ppy(wp["frequency"])
    R = np.asarray(wp["returns"], dtype=np.float64)
    I = np.asarray(wp["inflation"], dtype=np.float64)
    # seit 1.6.7 im Kern (op 57 Art 14): Quotienten je Periode und Produkt je Jahr (wie wd_annual_prod). Renditen und
    # Inflation gleicher Form, Zeilen und Spalten wie R NROW/NCOL (bis 1.6.6 rechnete Python mit Ausdehnung der Achsen,
    # R mit Wiederverwendung). Randformen seit 1.6.7 in allen Sprachen gleich: ein Vektor ist ein Pfad (bis 1.6.6 mit
    # Perioden ein Fehler der Indizierung), Felder mit mehr als zwei Dimensionen mit der Meldung von
    # withdrawal_perfect_rate()
    nr, nc = _nrow_ncol(R)
    if (nr, nc) != _nrow_ncol(I):
        nri, nci = _nrow_ncol(I)
        chk_stop("rs.infl_passt", "withdrawal_perfect_rate", nri, nci, nr, nc)
    if R.ndim > 2 or I.ndim > 2:
        _stop(chk_msg("m.wpr_matrix"))
    ny = nr if ppy == 1 else nr // ppy
    out = _wd_rv(14, np.concatenate((R.ravel(order="F"), I.ravel(order="F"))), [nr, nc, ppy], ny * nc)
    out = out.reshape((ny, nc), order="F")
    # immer Jahre x Pfade (seit 1.6.4: bis 1.6.3 bei einem Jahr ein Vektor wie apply, den withdrawal_perfect_rate als
    # einen Pfad las); Jahre: Form der Eingabe
    return out.reshape(R.shape) if ppy == 1 and R.shape == I.shape else out


@_quiet
def withdrawal_perfect_rate(real_returns, *, legacy=0):
    """Perfect Withdrawal Rate (PWR) je Pfad in Prozent.

    Exakte konstante reale Entnahmerate, die ein Depot bei gegebener Renditefolge genau aufbraucht bzw. das
    Zielvermögen hinterlässt (Suarez, Suarez & Walz 2015; Entnahme jeweils zu Jahresbeginn): PWR = (R_n - K_E/K_S)
    · S_n, R_n = Π (1+r_i), S_n = 1 / Σ_i=1^n Π_j=i^n (1 + r_j)

    Args:
        real_returns: Numerische Matrix (Jahre x Pfade) realer Brutto-Jahresrenditen (z. B. 1.05 = +5 % real; ein
            Vektor gilt als ein Pfad) oder ein ``withdrawal_paths``-Objekt: dann werden ``returns / inflation`` je
            Periode zu Jahren aufmultipliziert (ein unvollständiges letztes Jahr entfällt).
        legacy: Reales Zielvermögen am Ende als Anteil des Startvermögens (K_E / K_S; 0 = aufbrauchen (Standard),
            0.5 = 50 % erhalten; >= 0). Renditen müssen Brutto-Renditen sein (1.05, nicht 0.05); eine Matrix mit
            Median unter 0.5, negativen oder nicht endlichen Werten ist ein Fehler.

    Returns:
        Numerischer Vektor der PWR je Pfad in Prozent des Startvermögens (4 = 4 % je Jahr).
        Randfälle: Die PWR ist negativ, wenn das Zielvermögen nur mit Einzahlungen erreichbar wäre (z. B. legacy 0,5
        und Totalverlust im 2. von 5 Jahren; Hinweis); bei legacy = 0 hat die Rendite des letzten Jahres keinen
        Einfluss (das Depot ist zu dessen Beginn aufgebraucht). Ist Produkt oder Summe der Renditen nicht als Zahl
        darstellbar (Überlauf), ist die PWR NA (Hinweis).

    Details:
        Die PWR hängt nur von der realen Renditefolge ab (keine Steuern, Verkaufskosten oder weiteren Einkommen).

    Beispiel::

        import numpy as np, simlev
        R = np.exp(np.random.default_rng(1).normal(0.03, 0.12, (30, 5)))   # 30 Jahre, 5 Pfade, real
        print(simlev.withdrawal_perfect_rate(R))
    """
    if _is_wp(real_returns):
        real_returns = _annual_real(real_returns)
    try:
        # wie R is.numeric: Text und Wahrheitswerte sind keine Renditen (seit 1.6.4; bisher von float() gelesen)
        R = _as_matrix(real_returns) if _e3_numarray(real_returns) else None
    except (TypeError, ValueError):
        R = None
    msg_a = chk_msg("m.wpr_matrix")
    if R is None or not R.size or R.ndim != 2:   # ndim > 2: z. B. Liste aus einer Matrix (R list(m) ebenso abgelehnt)
        _stop(msg_a)
    lv = _num_vec(legacy)
    lg_ok = lv is not None and lv.size == 1 and math.isfinite(lv[0]) and lv[0] >= 0
    # Prüfungen (nicht endlich, Median, negativ) und PWR je Spalte im Kern (core/withdrawal_core_impl.h, wd_pwr)
    out, st, _ = _wcore.wd_pwr(R, float(lv[0]) if lg_ok else 0.0)
    if st == 1:
        _stop(msg_a)
    if st == 2:
        med = r_median(R.ravel(order="F"))
        _stop(chk_msg("m.withdrawal_perfect_rate", _fmt1(med, digits=4)))
    if st == 3:
        _stop(chk_msg("b1.m_withdrawal_perfect_rate"))
    if not lg_ok:
        chk_stop("e.legacy_anteil")   # seit 1.6.5 aus der Tabelle
    # seit 1.6.5: Totalverlust im letzten Jahr mit legacy > 0: PWR NA mit Hinweis
    na_ = 0
    if float(lv[0]) > 0:
        na_ = int((R[R.shape[0] - 1, :] == 0).sum())
        if na_:
            _message(chk_msg("b1.pwr_legacy", "withdrawal_perfect_rate", na_))
    # seit 1.6.7: negative PWR (Ziel nur mit Einzahlungen erreichbar) und Überlauf (NA) mit Hinweis
    pv = np.asarray(out, dtype=float)
    neg_ = int((~np.isnan(pv) & (pv < 0)).sum())
    if neg_:
        _message(chk_msg("b9.pwr_negativ", "withdrawal_perfect_rate", neg_))
    ov_ = int(np.isnan(pv).sum()) - na_
    if ov_ > 0:
        _message(chk_msg("b9.pwr_ueberlauf", "withdrawal_perfect_rate", ov_))
    return out


# ═══════════════════════════════════════════════════════════════════════════
# Lots der Ansparphase
# ═══════════════════════════════════════════════════════════════════════════

def _lots_df(a):
    L = _get(a, "lots")
    return L


def _last_worth(report, nm):
    r = _get(report, nm)
    wv = np.asarray(_get(r, "worth", np.zeros(0)), dtype=np.float64).ravel()
    return wv[-1:] if len(wv) else wv


def _wd_lots_in(ol, report):
    """Lots je Asset für den Kern (R: ``.wd_lots_in``): Namen, Zahl der Lots, Stück, Preis, Vorabpauschale
    hintereinander, letzter Wert je Asset (NA ohne Wert)."""
    nms = list(ol.keys()) if isinstance(ol, Mapping) else []
    Ls = [_lots_df(ol[nm]) for nm in nms]
    nl = np.array([0 if L is None else len(L) for L in Ls], dtype=np.int32)

    def col(k):
        v = [np.asarray(L[k], dtype=np.float64).ravel() for L in Ls if L is not None and len(L)]
        return np.ascontiguousarray(np.concatenate(v)) if v else np.zeros(0)
    wv = np.array([(lambda w: float(w[0]) if len(w) == 1 else _fmt.NA_REAL)(_last_worth(report, nm)) for nm in nms],
                  dtype=np.float64)
    return nms, nl, col("units"), col("price"), col("vp"), wv


def _wd_held(ol, report, sv, tol=1e-12):
    """Am Ende der Ansparphase gehaltene Assets (R: ``.wd_held``; seit 1.6.7 im Kern, ``wd_lots`` nur die Auswahl)."""
    nms, nl, u, p, v, wv = _wd_lots_in(ol, report)
    held = _wcore.wd_lots(nl, u, p, v, wv, sv, tol, only_held=True)[0]
    return [nm for nm, h in zip(nms, held) if h]


@_quiet
def _wd_lots(ol, report, sv, tol=1e-12):
    """Offene Lots als FIFO-Bestand für den Kern (R: ``.wd_lots``; seit 1.6.7 im Kern ``wd_lots``: negativer
    Geldbestand vom ältesten Lot des wertgrößten Assets abgezogen, dann die nächsten Lots und Assets; Gruppen lückenlos)."""
    nms, nl, u, p, v, wv = _wd_lots_in(ol, report)
    _, n, basis, vp, group = _wcore.wd_lots(nl, u, p, v, wv, sv, tol)
    return {"n": n, "basis": basis, "vp": vp, "group": group.astype(np.int64)}


def _wd_fee_set(f) -> bool:
    """Ist eine Ordergebühr gesetzt (Zahl oder dict(fixed, percent, min, max))?"""
    if f is None:
        return False
    if isinstance(f, Mapping):
        vals = [f[k] for k in f.keys() if k in ("fixed", "percent", "min")]
        v = []
        for z in vals:
            v.extend(np.atleast_1d(np.asarray(z, dtype=object)).ravel().tolist())
    else:
        v = np.atleast_1d(np.asarray(f, dtype=object)).ravel().tolist()
    out = []
    for z in v:
        try:
            out.append(float(z))
        except (TypeError, ValueError):
            out.append(_NAN)
    return any(math.isfinite(z) and z != 0 for z in out)


# ═══════════════════════════════════════════════════════════════════════════
# withdrawal_simulation()
# ═══════════════════════════════════════════════════════════════════════════

class SimLevWithdrawal(RList):
    """Ergebnis von :func:`withdrawal_simulation` (R-Klasse ``SimLevWithdrawal``)."""

    r_class = ("SimLevWithdrawal",)

    def summary(self, probs=(0.05, 0.25, 0.5, 0.75, 0.95)):
        return _summary_wd(self, probs=probs)

    # ``plot`` (SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.

    def format(self, **kwargs) -> str:
        # R print.SimLevWithdrawal(x, ...): print(summary(x, ...)); ``probs`` geht an summary,
        # andere Schlüsselwörter fängt R's summary-Methode über ``...`` ab (ignoriert).
        return self.summary(**{k: v for k, v in kwargs.items() if k == "probs"}).format()

    def print(self, **kwargs):
        print(self.format(**kwargs))
        return self


class SummarySimLevWithdrawal(RList):
    """Zusammenfassung (R-Klasse ``summary.SimLevWithdrawal``)."""

    r_class = ("summary.SimLevWithdrawal",)

    def format(self) -> str:
        return _strip1(_cat_summary_wd(self))


_D30 = _Dflt(30.0)
_D0 = _Dflt(0.0)
_D100 = _Dflt(100.0)
_D0LC = _Dflt(0.0)


def _is_logical1(v) -> bool:
    return isinstance(v, (bool, np.bool_))


@_quiet
def _wd_tax_mode(tax):
    """Steuerangaben der Person prüfen (R: ``.wd_tax_mode``): ``None`` → ``"none"``,
    ``tax_profile()`` → ``"person"``. Ausgewertet werden ``rate``, ``church_tax``, ``sparer_pauschbetrag``,
    ``guenstigerpruefung`` und ``income_rate()`` bzw. ``income_tariff()`` (Tarifweg T1); ``private_sale_threshold``
    ≠ 1000, ``base_rate`` und ``harvest`` ergeben einen Fehler."""
    if tax is None:
        return "none"
    from ._sim_blocks import SimLevTaxProfile
    if not isinstance(tax, SimLevTaxProfile):
        _stop(chk_msg("b1.m_wd_tax_mode"))
    pst = tax["private_sale_threshold"]
    un = [("private_sale_threshold", not (_num1(pst) and float(pst) == 1000)),
          ("base_rate", tax["base_rate"] is not None), ("harvest", tax["harvest"] is not None)]
    bad = [k for k, v in un if v]
    if bad:
        _stop(chk_msg("b1.m_wd_tax_mode_2", ", ".join(bad)))
    return "person"


_WD_TARIFF_COLS = ("year", "taxable_income", "church_tax_paid_deductible", "church_tax_refunded",
                   "church_tax_net_deduction", "taxable_income_net", "deduction_effect", "gain_p23", "income_tax_p23",
                   "soli_p23", "church_tax_p23", "tax_p23", "capital_income", "abgeltung_burden", "church_tax_withheld_k",
                   "tariff_income_tax_k", "tariff_soli_k", "tariff_church_tax_k", "tariff_burden", "burden_without_gp",
                   "burden_with_gp", "guenstiger", "settlement", "refund", "church_tax_settlement_next_year")


def _wd_tariff_par(tt, church_k, use_gp):
    """Tarifparameter für den Kern (R: ``.wd_tariff_par``, ``core/tariff_core_impl.h``)."""
    z = tt.zones
    so = tt.soli
    out = [1.0 if use_gp is True else 0.0, church_k, float(_wd_rv(13, (), [church_k], 1)[0]), float(so["freigrenze"]),
           float(so["satz"]), float(so["milderung"]), float(len(z))]
    for c in ("ab", "bezug", "teiler", "a", "b", "c"):
        out += [float(v) for v in z[c]]
    from ._tax_tariff import _tariff_par_ext   # seit 1.6.6: Tarifwährung und Tabellenstufen (vier Werte mehr)
    out += _tariff_par_ext(tt)
    return np.array(out, dtype=np.float64)


def _wd_zve(x, ny, year1):
    """zvE je Planjahr für den Tarifweg der Entnahme (R: ``.wd_zve``): Zahl für alle Planjahre, Vektor ohne
    Namen der Länge ``ny``, nach Kalenderjahren benannt nur mit ``year1``; Länge ``ny + 1`` (Folgejahr ggf. NA)."""
    from ._sim_base import _check_taxable_income
    who = "withdrawal_simulation"
    form = ("eine Zahl (zvE in EUR für alle Planjahre), ein Vektor ohne Namen mit einem Wert je Planjahr (Länge %d)%s"
            % (ny, "" if year1 is None else
               " oder nach Kalenderjahren benannt (Vektor bzw. data.frame mit den Spalten year und taxable_income; "
               "Planjahr 1 = %d)" % year1))
    zv = _check_taxable_income(x, [], who="income_tariff", plan_ok=True)
    if zv["all"] is not None:
        return np.full(ny + 1, float(zv["all"]))
    if zv.get("plan") is not None:
        v = zv["plan"]
        if len(v) == ny:
            return np.array(list(v) + [_NA], dtype=np.float64)
        _stop(chk_msg("m.wd_zve", who, len(v), ny, form))
    if year1 is None:
        _stop(chk_msg("b1.m_wd_zve", who, form))
    zv = _check_taxable_income(x, list(range(year1, year1 + ny)), who=who)
    by = zv["by_year"]
    return np.array([float(by[str(y)]) if str(y) in by else _NA for y in range(year1, year1 + ny + 1)],
                    dtype=np.float64)


def _wd_tariff_years(M, ny):
    """Jahreszeilen des Tarifwegs als ``DataFrame`` (R: ``.wd_tariff_years``): ``path``, ``year`` (Planjahr) und
    die Spalten von ``tax_report["tariff_years"]`` aus ``simulation()``, nach Pfad und Jahr."""
    C = _wcore.wd_tariff_compact(M, ny)              # Spalten mit Jahr NA entfallen (Kern)
    d = {"path": C[:, 0].astype(np.int64)}
    for j, c in enumerate(_WD_TARIFF_COLS):
        col = C[:, j + 1]          # der DataFrame kopiert ohnehin (seit 1.6.1 ohne Kopie je Spalte)
        if c == "year":
            col = col.astype(np.int64)
        elif c == "guenstiger":
            col = col != 0
        d[c] = col
    return pd.DataFrame(d)


def withdrawal_simulation(x, rule=None, *, start_value=1e6, inflation=0, frequency=_DEF_FREQ, strategy=None,
                          years=None, timing=("start", "end"), income=None, tax=None, partial_exemption=_D30,
                          base_rate=3.20, vorabpauschale=_D_TRUE, sale_cost=_D0, cost_basis=_D100,
                          loss_carryforward=_D0LC, gamma=2, keep_paths=True, horizon=None, periods=None):
    """Entnahme-Simulation über viele Pfade.

    Simuliert eine Entnahmeregel auf historischen Kohorten (``withdrawal_cohorts()``), Bootstrap-Pfaden
    (``withdrawal_paths()``, ``bootstrap_pooled()``), gespeicherten Ergebnissen von ``simulation()`` bzw.
    ``bootstrap_study()`` oder einer beliebigen Renditematrix. Je Pfad entstehen Erfolg, Erschöpfungsjahr, reales
    Endvermögen, Konsumkennzahlen, Steuern und die Perfect Withdrawal Rate. Der Rechenkern ist in C++
    implementiert.

    Args:
        x: Renditequelle, eine der folgenden:

            - ``withdrawal_paths``: aus ``withdrawal_cohorts()``, ``withdrawal_paths()`` oder
              ``bootstrap_pooled()``; Inflation und Frequenz stammen aus dem Objekt (``inflation`` und
              ``frequency`` werden ignoriert).
            - Matrix: (Perioden x Pfade) von Brutto-Periodenrenditen nach Produktkosten (1.05 = +5 Prozent); keine
              negativen Werte, Median >= 0.5.
            - ``SimLevResult``: historische Kohorten über dessen Verlauf, Länge ``years`` (Standard 30 Jahre).
            - ``SimLevWrapperNav``: Anteilswert eines Fonds-Wrappers aus ``wrapper_nav()``: historische Kohorten
              über die Spalte ``nav`` wie ``withdrawal_cohorts(x, price = "nav")``, Länge ``years`` (Standard 30
              Jahre). Nur das ganze Objekt: Ein Ausschnitt (``x[i, ]``, ``head()``, ``subset()``) ist ein
              gewöhnlicher ``data.frame``; Tabellen mit Spalte ``date`` ergeben einen Fehler mit Hinweis auf
              ``withdrawal_cohorts(x, price = "nav")``.
            - Liste von ``SimLevResult`` oder ``SimLevBootstrapStudy``: (mit ``keep_returns``; Strategie über
              ``strategy``) je Element bzw. Studienpfad ein Pfad.
        rule: Objekt aus ``withdrawal_rule()`` (Standard: konstante reale Entnahme mit 4 %).
        start_value: Startvermögen als Geldbetrag > 0 (Standard 1e6) oder ein ``SimLevResult`` der Ansparphase:
            dann gilt dessen letzter Depotwert (Stück x Schlusskurs ohne Spread plus Cash) als Startvermögen (ein
            Endwert <= 0, etwa durch eine offene Steuerschuld ``tax_report["open_tax_debt"]``, ist ein Fehler)
            und, sofern ``cost_basis`` nicht angegeben ist, wird ``cost_basis`` daraus abgeleitet (siehe dort).
            Mit Steuern (``tax = tax_profile()``) wird gewarnt, wenn die am Ende gehaltenen Assets eine andere
            Teilfreistellung als ``partial_exemption`` haben (Regime ``"capital_gains"`` zählt als 0 %) oder das
            Regime ``"private_sale"`` (§ 23 EStG) haben, das die Entnahmephase nicht abbildet. Mit Steuern werden
            außerdem die Lots (FIFO, siehe Details) und nicht angegebene ``partial_exemption``,
            ``loss_carryforward`` und ``sale_cost`` aus dem Ergebnis übernommen (siehe dort); was übernommen
            wurde, meldet ein Hinweis (``message()``) und steht im Ergebnis unter ``adopted``. Ausdrückliche
            Angaben haben immer Vorrang.
        inflation: Inflation für Eingaben ohne eigene Inflationsreihe: Zahl = konstante Inflation in Prozent p. a.
            (Standard 0; 2 = 2 % p. a.) bei Matrix-, Ergebnis-, Ergebnislisten- und Studien-Eingabe; bei
            Matrix-Eingabe auch eine Matrix gleicher Dimension mit Brutto-Periodeninflation (z. B. 1.002 je
            Monat); bei Studien auch der Name einer mit ``keep_aux`` gespeicherten Zusatzreihe (Behandlung wie in
            ``withdrawal_paths()`` ohne ``inflation_type``: eine Reihe mit ``aux_type = "rate"`` in
            ``bootstrap_config()`` gilt als Inflationsrate in Prozent pro Jahr, 2 = 2 % p. a., nicht je
            Datenperiode, kein Anteil, über die Kalendertage aufgezinst; ohne Angabe in ``aux_type`` wie bisher
            die gespeicherte Niveau-Variante). ``None`` wie 0. Bei ``withdrawal_paths`` ohne Wirkung.
        frequency: Periodenlänge der Zeilen bei Matrix-Eingabe bzw. der erzeugten Perioden bei Ergebnis- und
            Ergebnislisten-Eingabe: ``"year"`` (Standard), ``"quarter"`` oder ``"month"``. Bei
            ``withdrawal_paths`` und Studien gilt die gespeicherte Frequenz.
        strategy: Bei ``SimLevBootstrapStudy``: Name der Strategie (``None`` = erste gespeicherte).
        years: Optional Anzahl Jahre (seit 1.6.4 eine ganze Zahl von 1 bis 100,
            auch bei unterjähriger frequency): Kürzung auf die
            ersten ``years`` Jahre (``years`` x Perioden je Jahr Zeilen). Bei einem ``SimLevResult`` zugleich die
            Kohortenlänge (``None`` = 30). ``None`` (Standard) = volle Pfadlänge.
        timing: Zeitpunkt der Entnahme innerhalb jeder Periode: ``"start"`` (Standard; vor der Rendite) oder
            ``"end"`` (nach der Rendite).
        income: Optional weitere Einkommen (z. B. gesetzliche Rente): Liste von Listen ``{"start": Jahr, "end":
            Jahr, "amount": Betrag}``; ein einzelnes ``{"start": ..., "end": ..., "amount": ...}`` wird
            automatisch verpackt. ``start``/``end`` sind Planjahre (Standard 1 bzw. letztes Jahr, ``start <=
            end``; Jahre nach dem Pfadende entfallen), ``amount`` ist ein realer Jahresbetrag in Kaufkraft des
            Startzeitpunkts. Einkommen mindern die Depotentnahme (Entnahme = max(0, Regelbetrag - Einkommen)) und
            zählen im Konsum (``spending``) mit.
            Seit 1.6.4 sind start und end ganze Planjahre (end auch Inf); vorher wurden gebrochene Werte gerundet.
            Seit 1.6.4 ist start ein ganzes Planjahr ≥ 1; wer kein Einkommen hat, lässt den Eintrag weg (vorher lief
            start = Inf als nie und start ≤ 0 als Planjahr 1).
        tax: Steuerdaten der Person: ``None`` (Standard; keine Steuern) oder ein Objekt aus ``tax_profile()``
            (vereinfachte deutsche Besteuerung, siehe Details). Ausgewertet werden ``rate`` (Abgeltungsteuer inkl.
            Solidaritätszuschlag in Prozent, Standard 26.375), ``church_tax`` (Kirchensteuer in Prozent; der Satz
            der Abgeltungsteuer folgt dann § 32d Abs. 1 EStG wie in ``simulation()``), ``guenstigerpruefung`` mit
            ``income = income_rate()`` (Günstigerprüfung wie in ``simulation()``: einmal je Lauf; ist der
            Grenzsteuersatz einschließlich Soli und Kirchensteuer niedriger als die Abgeltungsteuer, gilt er für
            alle Verkäufe und Vorabpauschalen aller Pfade und Planjahre; ohne ``income`` Warnung und
            Abgeltungsteuer; ``income_rate()`` ohne ``guenstigerpruefung = True`` wirkt nicht) und
            ``sparer_pauschbetrag`` (Sparer-Pauschbetrag je Planjahr als nominaler Geldbetrag, Standard 1000; 2000
            bei Zusammenveranlagung; 0 = ohne). Bei ``start_value`` = ``SimLevResult`` mit
            ``tax_report["next_year"]`` steht im ersten Planjahr nur dieser Betrag minus
            ``next_year["sparer_pauschbetrag_used"]`` zur Verfügung (siehe Details, Kalender; bei gleichem
            Pauschbetrag wie in der Ansparphase ``next_year["sparer_pauschbetrag_remaining"]``). Angaben, die die
            Entnahmephase nicht abbildet (``private_sale_threshold`` ungleich 1000, ``base_rate``, ``harvest``),
            ergeben einen Fehler; der Basiszins kommt aus ``base_rate`` dieser Funktion. Mit ``income =
            income_tariff(taxable_income, tariff)`` rechnet die Entnahmephase den Tarifweg wie ``simulation()``:
            unterjährig Abgeltungsteuer, nach jedem Planjahr je Pfad eine Veranlagung (siehe Details, Tarifweg).
            ``taxable_income`` ist das zu versteuernde Einkommen ohne die Erträge der Entnahme, nominal in EUR
            genau wie angegeben (ohne Fortschreibung mit der Inflation): eine Zahl gilt für alle Planjahre, ein
            Vektor ohne Namen braucht einen Wert je Planjahr; nach Kalenderjahren benannt (Vektor oder DataFrame
            wie in ``simulation()``) nur mit einem ``SimLevResult`` als ``start_value`` (Planjahr 1 =
            ``tax_report["next_year"]$year``), sonst Fehler. ``income`` dieser Funktion zählt nicht zum zvE; einen
            steuerpflichtigen Teil (etwa einer Rente) selbst in ``taxable_income`` einrechnen. Kirchensteuer und
            Günstigerprüfung werden nicht aus der Ansparphase (``start_value`` = ``SimLevResult``) übernommen,
            sondern hier ausdrücklich in ``tax_profile()`` angegeben. Die Bestandsmerkmale (``partial_exemption``,
            ``vorabpauschale``, ``cost_basis``, ``loss_carryforward``, ``sale_cost``) sind eigene Argumente. Wie
            in ``simulation()`` sind ``partial_exemption``, ``sale_cost``, ``cost_basis``, ``loss_carryforward``
            und ``gamma`` einzelne endliche Zahlen im zulässigen Bereich (sonst Fehler); Werte zwischen 0 und 1
            bei ``partial_exemption`` und ``cost_basis`` sowie zwischen 0 und 0,05 bei ``inflation`` (Zahl) und
            ``base_rate`` (Zahl) lösen eine Warnung aus (vermutlich Anteil statt Prozent).
        partial_exemption: Teilfreistellung in Prozent (Standard 30 für Aktienfonds; 15 für Mischfonds). Nicht
            angegeben und ``start_value`` ein ``SimLevResult`` mit ``open_lots``: die gemeinsame Teilfreistellung
            der am Ende gehaltenen Assets (Regime ``"capital_gains"`` = 0), sofern alle denselben Wert haben und
            keines das Regime ``"private_sale"`` hat und keine Fonds neben anderen Regimen gehalten werden; sonst
            30 mit Warnung. Als gehalten gelten Assets mit Endwert > 1e-12 x Depotwert (Stückreste ohne Wert
            zählen nicht).
        base_rate: Basiszins für die Vorabpauschale in Prozent (Standard 3.20 für 2026; negative Werte zählen als
            0): Skalar oder Matrix (Perioden x Pfade, gleiche Dimension wie die Renditen vor einer Kürzung mit
            ``years``), maßgeblich ist der Wert der ersten Periode jedes Planjahres. Enthält ``x`` eine
            Basiszins-Reihe (Argument ``base_rate`` in ``withdrawal_cohorts()``), wird diese verwendet.
            Seit 1.6.4 ohne NA (auch in einer Reihe aus withdrawal_cohorts()); Jahre ohne Basiszins als 0 angeben.
            Seit 1.7.0 wie simulation() und § 18 Abs. 4 InvStG der Wert vom Jahresanfang (bis 1.6.6 der letzten
            Periode).
        vorabpauschale: Logisch: Vorabpauschale berücksichtigen (Standard ``True``; nur mit ``tax =
            tax_profile()`` wirksam). Nicht angegeben und ``start_value`` ein ``SimLevResult`` mit ``open_lots``,
            in dem kein gehaltenes Asset das Regime ``"investment_fund"`` hat (nur ETN/Zertifikate,
            ``"capital_gains"``, bzw. ``"private_sale"``): ``False``, da ``simulation()`` dort keine
            Vorabpauschale erhebt. Bei Fonds neben anderen Regimen Warnung, keine Übernahme.
        sale_cost: Verkaufskosten in Prozent des Verkaufsbetrags (Standard 0; z. B. halber Spread). Nicht
            angegeben und ``start_value`` ein ``SimLevResult`` mit ``open_lots``: der halbe Spread (``spread``)
            der am Ende gehaltenen Assets, sofern alle denselben Spread haben (sonst 0 mit Warnung; ohne
            Spread-Angabe im Ergebnis 0). Ordergebühren bildet die Entnahmephase nicht ab; waren sie in der
            Ansparphase gesetzt, warnt die Funktion.
        cost_basis: Anschaffungskosten in Prozent des Startwerts (Standard 100 = frisch gekauft; kleiner bei
            Altbestand mit stillen Reserven), einschließlich bereits versteuerter Vorabpauschalen, die beim
            Verkauf nach § 19 InvStG angerechnet werden. Mit ``cost_basis`` rechnet die Entnahmephase mit
            Durchschnittskosten: jede Entnahme verbraucht den Anteil Entnahme / Depotwert der Basis. Ein
            ausdrücklich angegebener Wert gilt immer (auch bei einem ``SimLevResult``; dann ohne FIFO-Lots). Ist
            ``start_value`` ein ``SimLevResult`` und ``cost_basis`` nicht angegeben:

            - nur Cash am letzten Tag: (z. B. ``liquidate = True``): 100, alle Gewinne sind bereits versteuert.
            - mit offenen Lots: (Element ``open_lots``, nur Ergebnisse mit ``simulation(tax = tax_profile())``):
              mit ``tax = tax_profile()`` die Lots selbst (FIFO, siehe Details); ihre Summe entspricht 100 x
              (Anschaffungskosten ``units`` x ``price`` plus anzurechnende Vorabpauschalen ``vp`` aller Assets
              plus Cash) / Endwert. Ein Verkauf ergibt dieselbe Steuer wie in ``simulation()`` beim Verkauf
              derselben Stückzahl, wenn ``sale_cost`` dem halben Spread entspricht, keine Ordergebühr anfällt,
              alle Assets die Teilfreistellung ``partial_exemption`` haben und Topf und Sparer-Pauschbetrag gleich
              stehen.
            - sonst: (Ergebnis ohne Steuern oder älter): die Näherung 100 x (Startwert brutto + Summe der
              Einzahlungen) / Endwert, mit Warnung bei ``tax = tax_profile()``. Sie behandelt bereits realisierte
              (und versteuerte) Gewinne, Vorabpauschalen und Cash wie stille Reserven und überschätzt die spätere
              Steuer dann.
        loss_carryforward: Anfangsbestand des Verlusttopfs als nominaler Geldbetrag (Standard 0; Betrag nach
            Teilfreistellung wie in ``simulation()``). Nicht angegeben und ``start_value`` ein ``SimLevResult``
            mit ``open_lots``: der allgemeine Verlusttopf (Topf für Fonds und sonstige Kapitalerträge) zu Beginn
            des ersten Planjahres, ``tax_report["next_year"]$loss_carryforward_capital`` (ältere Ergebnisse ohne
            ``next_year``: ``tax_report["loss_carryforward_capital"]``); der Verlustvortrag für private
            Veräußerungsgeschäfte wird nicht übernommen.
        gamma: Relative Risikoaversion (CRRA, Zahl, Standard 2) für das Sicherheitsäquivalent der realen
            jährlichen Konsumreihe (``gamma = 1``: geometrisches Mittel).
        keep_paths: Vermögensmatrix ``wealth`` zurückgeben: ``True`` (Standard) = alle Pfade, ``False`` oder 0 =
            keine, ganze Zahl k >= 1 = die ersten k Pfade (Spalten; k größer als die Pfadzahl: alle). Gerechnet
            werden immer alle Pfade; ``plot()`` zeichnet den Vermögensfächer dann nur aus den behaltenen Pfaden
            (Titel mit „erste k von n Pfaden“). Bei historischen Kohorten sind das die frühesten Starts.
        horizon: Optional Laufzeit je Pfad: Objekt aus ``withdrawal_horizon()`` (zufällige Laufzeit in Jahren je
            Pfad) oder eine Zahl > 0 = feste Laufzeit in Jahren. ``None`` (Standard) = volle Pfadlänge. Dann gilt
            ein Pfad als erfolgreich, wenn das Vermögen bis zu seinem Horizont reicht; reales Endvermögen,
            Steuern, Konsumkennzahlen und PWR (diese nur bei Jahresperioden, sonst ``NA``) beziehen sich auf den
            jeweiligen Horizont; Endvermögen und Steuern enthalten dabei die Abrechnung der Vorabpauschale des
            Horizontjahres wie am Pfadende (ein Pfad mit H Jahren und Horizont H auf längeren Pfaden ergeben
            dasselbe) (``paths["horizon"]``, Erfolg über die volle Pfadlänge in ``paths["success_full"]``).
            Horizonte über der Pfadlänge werden mit Warnung gekürzt. Die Regel selbst rechnet weiter mit den
            Restjahren der vollen Pfadlänge. Nicht zu verwechseln mit ``horizon`` in ``planning_goal()``
            (Perioden).
            Seit 1.6.4 als Zahl eine ganze Zahl von Jahren von 1 bis 100.
        periods: Seit 1.6.5: Kürzung auf die ersten ``periods`` Zeilen (Perioden der Daten, ganze Zahl von 1 bis 1200)
            statt ``years``; erlaubt Längen, die keine ganzen Jahre sind (z. B. 10 Quartale; das letzte Planjahr ist
            dann unvollständig). Nur eines von ``years`` und ``periods`` angeben, sonst Fehler. Bei einem
            ``SimLevResult`` zugleich die Kohortenlänge in Perioden. ``None`` (Standard) = ``years`` gilt.

    Eingaben (seit 1.6.4): Renditen müssen endlich sein (NA wird vor dem Median gemeldet); eine Inflationsmatrix
    muss endliche Zahlen > 0 enthalten; ``base_rate`` als Matrix nur Zahlen.

    Returns:
        Objekt der Klasse ``SimLevWithdrawal`` (Liste):

        - ``paths``: DataFrame mit einer Zeile je Pfad: ``success`` (logisch: alle geplanten Entnahmen voll
          bezahlt bzw. planmäßig vollständig geleert, siehe Details), ``depletion_year`` (Planjahr der ersten
          Unterdeckung, sonst ``NA``), ``terminal_real`` (reales Endvermögen), ``terminal_nominal`` (nominales
          Endvermögen am Pfadende), ``first_withdrawal`` (realer Konsum im ersten Planjahr), ``mean_spending``,
          ``min_spending``, ``total_spending`` (Mittel, Minimum, Summe des realen Jahreskonsums),
          ``spending_drawdown`` (größter Rückgang des realen Konsums gegenüber dem bisherigen Höchststand, als
          Anteil 0 bis 1), ``ce_spending`` (Sicherheitsäquivalent nach ``gamma``); Mittel, Minimum, Rückgang und
          Sicherheitsäquivalent nur über volle Planjahre (ein unvollständiges letztes Planjahr zählt nur in
          ``total_spending``; ohne volles Jahr ``NA``), ``taxes`` (Summe der Steuern, real) und ``pwr`` (Perfect
          Withdrawal Rate in Prozent; wie die Zeile SWR der Ausgabe für jährliche Entnahme zu Jahresbeginn,
          unabhängig von ``timing`` und ``frequency``; die Ausgabe nennt das dann mit dem Zusatz "(jährlich,
          Jahresbeginn)"); bei Kohorten zusätzlich ``start`` (Startdatum), mit ``horizon`` zusätzlich
          ``horizon`` (Jahre) und ``success_full``.
        - ``spending``: Matrix Planjahre x Pfade: realer Konsum (Netto-Entnahme plus ``income``).
        - ``planned``: Matrix Planjahre x Pfade: von der Regel geplante Jahresentnahme (real, vor Abzug von
          ``income``).
        - ``wealth``: Matrix (Planjahre + 1) x Pfade: reales Vermögen zu Beginn jedes Planjahres, letzte Zeile am
          Ende; mit ``keep_paths = k`` nur die ersten k Spalten, ``None`` bei ``keep_paths = False``.
        - ``rule``, ``start_value``, ``frequency``, ``horizon``, ``tax_mode`` (``"person"`` mit ``tax``, sonst
          ``"none"``), ``gamma``, ``timing``: Eingaben.
        - ``years``, ``full_years``: Anzahl Planjahre (einschließlich eines unvollständigen letzten Jahres) bzw.
          voller Planjahre.
        - ``historical``: ``True`` bei historischen Kohorten.
        - ``adopted``: Nur bei ``start_value`` = ``SimLevResult`` und ``tax = tax_profile()``: benannte Liste der
          aus der Ansparphase übernommenen Werte (``lots`` = Anzahl FIFO-Lots einschließlich Cash-Position,
          ``cost_basis`` bei Durchschnittskosten, ``partial_exemption``, ``loss_carryforward``, ``sale_cost``,
          ``sparer_pauschbetrag_used_year1`` = im ersten Planjahr bereits verbrauchter Pauschbetrag,
          ``vorabpauschale`` = ``False`` ohne gehaltene Fonds); sonst ``None``.
        - ``weights``: Pfadgewichte (Standard 1 je Pfad).
        - ``source``: Herkunft der Renditen.
        - ``elapsed``: Rechenzeit in Sekunden (ab Start des Kerns).
        - ``tariff_years``: Nur mit dem Tarifweg (``income_tariff()``): DataFrame mit einer Zeile je Pfad und
          veranlagtem Planjahr, nach Pfad und Jahr: ``path``, ``year`` (Planjahr; Planjahre + 1 = Folgejahr am
          Pfadende) und dieselben Spalten wie ``tax_report["tariff_years"]`` in ``simulation()`` (zvE,
          Kirchensteuer-Sonderausgaben und ihre Wirkung, § 23-Spalten, in der Entnahme 0, ``capital_income`` = K,
          Abgeltungsteuer, Tarif auf K, Belastung ohne und mit Günstigerprüfung, ``guenstiger``, ``settlement`` >
          0 Nachzahlung bzw. < 0 Erstattung, ``refund``, ``church_tax_settlement_next_year``); Beträge nominal in
          EUR.

        Auswertung mit ``print()``, ``summary()`` und ``plot()`` (siehe SimLevWithdrawal-methods).

    Details:
        Ablauf je Planjahr: Zu Beginn legt die Regel den Jahresbetrag fest; er wird gleichmäßig auf die Perioden
        des Jahres verteilt und je nach ``timing`` zu Beginn oder Ende jeder Periode als Netto-Betrag entnommen
        (abzüglich ``income``). Ein Pfad scheitert, sobald eine geplante Entnahme nicht mehr voll bezahlt werden
        kann. Ausnahme Verzehrregeln (``one_over_n``, ``vpw``, ``abw``, ``hebeler``): Sie leeren das Depot
        planmäßig im letzten Planjahr bzw. in dem Jahr, für das sie das ganze Depot vorsehen (Jahresbetrag >=
        Depotwert zu Jahresbeginn, z. B. ``vpw`` bei Erreichen von ``max_age``). Wird das Depot in einem solchen
        Jahr vollständig verkauft und fällt die Entnahme dabei kleiner aus (Steuern und Kosten aus dem Erlös
        bezahlt, bei unterjährigen Perioden auch Kursverluste im Jahr), ist das kein Fehlschlag, sofern der
        Jahresbetrag das Depot zu Jahresbeginn nicht übersteigt (sonst, z. B. bei ``hebeler`` mit einer Untergrenze ``min_real``,
        bleibt es ein Fehlschlag). Bei allen anderen Regeln zählt jede nicht voll bezahlte Entnahme als
        Fehlschlag. Alle "realen" Größen sind durch die aufgelaufene Inflation geteilt, also in Kaufkraft des
        Startzeitpunkts.

        Seit 1.7.0: Die Regel ``hebeler`` entnimmt im letzten Planjahr höchstens das Depot zu Jahresbeginn (die
        Annuität verzehrt es dort ganz; die geglättete Vorjahresentnahme lag bis 1.6.6 oft darüber, und der Pfad galt
        als gescheitert). Das Sicherheitsäquivalent ``ce_spending`` rechnet Jahre ohne Konsum mit der Untergrenze 1e-9
        x ``start_value``; für gescheiterte Pfade hinge es nur an dieser Untergrenze und ist darum ``NA`` (mit
        Hinweis; bis 1.6.6 eine bedeutungslose Kleinstzahl). Mit Steuern ist ``terminal_real`` das Depot vor der
        Steuer auf stille Reserven. Mit ``timing = "end"`` wird der zu Periodenbeginn festgelegte Betrag am
        Periodenende gezahlt; real (in Startkaufkraft) ist er um die Inflation der Periode kleiner (Jahresperioden, 2
        % Inflation: 39 216 statt 40 000). ``sale_cost`` wirkt auch ohne Steuer. Ohne Inflation (``inflation = 0``,
        der Standard, oder eine Reihe mit lauter Faktoren 1) sind alle Beträge nominal: Ausgabe und Grafik nennen sie
        dann nominal ("nominal (inflation = 0)"), es erscheint ein Hinweis, und das Ergebnis trägt ``nominal = TRUE``.
        Rundungsreste eines verzehrten Depots (höchstens 1e-12 x ``start_value``) stehen als 0 im Endvermögen.

        Besteuerung (``tax = tax_profile()``): vereinfachtes Modell eines einzelnen thesaurierenden Fondsbestands
        nach heutiger Rechtslage (Modellphilosophie des Pakets): Verkaufsgewinne mit Teilfreistellung,
        Verlustverrechnung vor Sparer-Pauschbetrag, Abgeltungsteuer; Vorabpauschale zum Jahresende festgesetzt;
        sie gilt nach § 18 Abs. 3 InvStG am ersten Werktag des Folgejahres als zugeflossen und wird daher wie in
        ``simulation()`` mit Verlusttopf und Sparer-Pauschbetrag des Folgejahres versteuert, durch Anteilsverkauf
        beglichen und beim späteren Verkauf angerechnet. Die Vorabpauschale des letzten Planjahres wird am
        Pfadende abgerechnet wie in ``simulation()`` bei Datenende am 31.12.: die Steuer auf die VP wird vorab mit
        den Töpfen des Folgejahres (neuer Pauschbetrag, Verlusttopf am Jahresende) bestimmt und per Zwangsverkauf
        noch im ablaufenden Jahr bezahlt (Gewinn mit dessen Pauschbetrag und Verlusttopf); danach wird die
        VP-Steuer mit dem Verlusttopf nach diesem Verkauf endgültig berechnet und die Differenz ausgeglichen
        (Nachzahlung per Verkauf im Folgejahr, Erstattung als Geld ins Depot). Alle diese Steuern mindern das
        Endvermögen und zählen in ``taxes``; ebenso beim Endvermögen am Horizont (``horizon``). Während des Pfades
        wird die VP-Steuer dagegen zusammen mit der ersten Entnahme des Folgejahres verkauft (Töpfe des
        Folgejahres). Ohne Lots einer Ansparphase rechnet der Kern mit Durchschnittskosten (``cost_basis``); bei
        einer Einmalanlage ohne Zukäufe ist das identisch mit FIFO. Das Planjahr wird als Steuerjahr behandelt;
        der Sparer-Pauschbetrag steht in jedem Planjahr neu und nominal unverändert zur Verfügung.

        FIFO mit den Lots einer Ansparphase: Ist ``start_value`` ein ``SimLevResult`` mit ``open_lots`` (gerechnet
        mit ``tax = tax_profile()``), ``cost_basis`` nicht angegeben und ``tax = tax_profile()``, übernimmt die
        Entnahmephase die einzelnen Lots: je Asset in FIFO-Reihenfolge mit Anschaffungskosten (``units`` x
        ``price``) und anzurechnender Vorabpauschale (``vp``); der Wert eines Lots ist sein Stückanteil am Endwert
        des Assets. Ein Verkauf nimmt jedem Asset seinen Wertanteil am Depot (die Entnahmephase hat nur eine
        Renditereihe, die Anteile bleiben daher konstant) und innerhalb des Assets die ältesten Lots zuerst;
        Gewinn je Lot = Erlös x (1 - ``sale_cost`` / 100) minus Anschaffungskosten minus anteilige Vorabpauschale
        (§ 19 InvStG), die Gewinne aller verkauften Lots werden summiert und mit Teilfreistellung
        ``partial_exemption``, Verlusttopf, Sparer-Pauschbetrag und Steuersatz ``rate`` besteuert (wie
        ``simulation()`` je Verkauf, siehe dort ``open_lots``). Cash am Ende der Ansparphase ist eine eigene
        Position mit Basis = Betrag, die wie bisher mit der Depotrendite wächst und anteilig verkauft wird. Neue
        Vorabpauschalen sind je Anteil für alle Lots gleich: es gibt keine Zukäufe, jedes Lot wird ganzjährig
        gehalten, und alle Assets haben dieselbe Rendite (in ``simulation()`` hängt die VP je Stück nur vom
        Kursverlauf des Jahres und der Haltedauer ab). Einkommen mindern nur die Entnahme, Umschichtungen gibt es
        in der Entnahmephase nicht; die Lots werden also nur durch Verkäufe und Vorabpauschalen fortgeschrieben.

        Tarifweg (``tax = tax_profile(income = income_tariff())``): Verkäufe und Vorabpauschalen werden
        unterjährig mit der Abgeltungsteuer belastet. Nach jedem Planjahr folgt je Pfad eine Veranlagung wie der
        Jahresabschluss von ``simulation()`` mit einem festen Tarif aus ``tax_tariff()``: Kapitalerträge K = mit
        Abgeltungsteuer belastete Bemessungsgrundlage des Planjahres (nach Teilfreistellung, Verlusttopf und
        Sparer-Pauschbetrag; die Vorabpauschale zählt im Jahr ihres Zuflusses), Kirchensteuer als Sonderausgabe im
        Zahlungsjahr (Saldo des Bescheids des Vorjahres; im ersten Planjahr 0), mit ``guenstigerpruefung = True``
        der Vergleich mit dem Tarif auf zvE + K. Der Saldo (Nachzahlung bzw. Erstattung) wird mit der ersten
        Entnahme des Folgejahres gezahlt bzw. mindert sie (wie die Steuer auf die Vorabpauschale); eine Erstattung
        über diese Entnahme hinaus fließt als Geld ins Depot. Am Pfadende und am Horizont wird das letzte Planjahr
        sofort veranlagt und abgerechnet wie in ``simulation()`` am letzten Tag (der Zwangsverkauf für die
        Vorabpauschale zählt zu diesem Jahr); mit Günstigerprüfung wird die Vorabpauschale des letzten Planjahres
        (Zufluss im Folgejahr) zusätzlich für das Folgejahr veranlagt, sofern dafür ein zvE vorliegt (eine Zahl
        für alle Jahre bzw. ein benannter Wert für dieses Kalenderjahr). Nachzahlungen werden per Verkauf,
        Erstattungen als Geld ins Depot abgerechnet; alle Salden zählen in ``taxes``. Ohne Kirchensteuer und ohne
        Günstigerprüfung ist der Saldo stets 0. Die Jahreszeilen stehen im Ergebnis unter ``tariff_years``.

        Kalender: Die Entnahmephase kennt keine Kalenderjahre; ihr erstes Planjahr gilt als das Jahr nach dem
        letzten Datentag der Ansparphase (``tax_report["next_year"]$year``), jedes weitere Planjahr als ein neues
        Steuerjahr. Was ``simulation()`` diesem Jahr schon zugerechnet hat (endet die Ansparphase am 31.12.: die
        dort festgesetzte und im Folgejahr verrechnete Vorabpauschale), geht ein: im ersten Planjahr steht nur
        ``sparer_pauschbetrag`` minus ``next_year["sparer_pauschbetrag_used"]`` zur Verfügung, der Verlusttopf
        beginnt mit ``next_year["loss_carryforward_capital"]``.

        Grenzen gegenüber ``simulation()``: (1) Verluste: Die Entnahmephase saldiert Gewinne und Verluste der Lots
        eines Verkaufs sofort und trägt einen verbleibenden Verlust in den Topf vor; eine Erstattung bereits
        versteuerter Erträge desselben Jahres gibt es nicht. ``simulation()`` besteuert jeden Verkauf eines Assets
        einzeln und erstattet zum Jahresende Steuer auf im Jahr versteuerte Erträge, wenn später im Jahr Verluste
        entstehen (unterjährige Verlustverrechnung, mit Freigabe des Pauschbetrags). Gleich sind beide, solange in
        einem Planjahr alle Verkäufe Gewinne ergeben. (2) Steuersatz: die Entnahmephase rechnet mit einem festen
        Satz aus ``tax_profile()`` (``rate`` bzw. mit ``church_tax`` der Satz nach § 32d Abs. 1 EStG, mit
        ``guenstigerpruefung`` und ``income_rate()`` gegebenenfalls der persönliche Satz). Kirchensteuer und
        Günstigerprüfung der Ansparphase werden nicht übernommen; sie sind in ``tax`` ausdrücklich anzugeben. Mit
        dem Tarifweg (``income_tariff()``) gilt unterjährig die Abgeltungsteuer und je Planjahr eine Veranlagung
        (siehe Tarifweg); das zvE gilt für alle Pfade gleich, wird nicht mit der Inflation fortgeschrieben, und
        ``income`` zählt nicht dazu. (3) Ordergebühren beim Verkauf bildet die Entnahmephase nicht ab (Warnung,
        wenn sie in der Ansparphase gesetzt waren). (4) Verschiedene Teilfreistellungen, Regime
        ``"capital_gains"`` neben Fonds und ``"private_sale"`` (§ 23 EStG) werden nicht getrennt besteuert
        (Warnung); Teilfreistellung und Vorabpauschale gelten für den ganzen Bestand. (5) Positionen ohne Wert
        (Endwert <= 1e-12 x Depotwert, etwa nach Knockout) entfallen; ein Verlust aus ihrem Verkauf entsteht in
        der Entnahmephase nicht.

        Renditequellen: Die Entnahmephase ist bewusst von ``simulation()`` getrennt. Ein gespeichertes Ergebnis
        von ``simulation()`` (etwa per ``saveRDS()``) liefert über seinen zeitgewichteten Wertindex
        (``result_index()``) die Renditen; bei einem Einzelergebnis werden daraus historische Kohorten gebildet
        (wie ``withdrawal_cohorts()`` mit monatlichen Starts), eine Liste von Ergebnissen (z. B. je
        Bootstrap-Pfad) oder eine ``bootstrap_study()`` mit ``keep_returns`` liefert je Element einen Pfad (über
        ``withdrawal_paths()``). Ein ``bootstrap_result`` aus ``bootstrap()`` zuerst mit ``withdrawal_paths()``
        umwandeln. Wurde das Quellergebnis bereits mit Steuern (``tax = tax_profile()``) gerechnet, enthält der
        Index schon Vorabpauschalen; dann hier ``vorabpauschale = False`` setzen oder die Quelle ohne Steuern
        rechnen (bei Ergebnissen und Ergebnislisten erscheint dazu eine Warnung).

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        R = np.exp(rng.normal(0.05, 0.15, (30, 200)))   # 30 Jahre, 200 Pfade
        ws = simlev.withdrawal_simulation(R, rule=simlev.withdrawal_rule(type="guyton_klinger", rate=5),
                                          start_value=1e6, inflation=2)
        print(ws)
    """
    if rule is None:
        rule = withdrawal_rule(type="constant")
    ab_missing = isinstance(partial_exemption, _Dflt)
    vp_missing = vorabpauschale is _D_TRUE
    sc_missing = isinstance(sale_cost, _Dflt)
    cb_missing = isinstance(cost_basis, _Dflt)
    lc_missing = isinstance(loss_carryforward, _Dflt)
    if vp_missing:
        vorabpauschale = True
    partial_exemption = float(partial_exemption) if ab_missing else partial_exemption
    sale_cost = float(sale_cost) if sc_missing else sale_cost
    cost_basis = float(cost_basis) if cb_missing else cost_basis
    loss_carryforward = float(loss_carryforward) if lc_missing else loss_carryforward
    fn = "withdrawal_simulation"
    timing = _e3_choice(timing, ("start", "end"), fn, "timing")
    frequency = _e3_choice(frequency, _DEF_FREQ, fn, "frequency")
    freq_arg = frequency
    chk_nofactor(strategy, fn, "strategy")
    strategy = chk_name1(strategy, fn, "strategy", null_ok=True)

    def _s1(v):   # Länge 1 wie Einzelwert; Matrizen bleiben Matrizen
        if isinstance(v, pd.DataFrame) or (isinstance(v, np.ndarray) and v.ndim >= 2):
            return v
        return chk_scalar(v)

    (start_value, inflation, years, partial_exemption, sale_cost, cost_basis, loss_carryforward, gamma, vorabpauschale,
     keep_paths, horizon, base_rate) = (_s1(v) for v in (
        start_value, inflation, years, partial_exemption, sale_cost, cost_basis, loss_carryforward, gamma,
        vorabpauschale, keep_paths, horizon, base_rate))
    tax_mode = _wd_tax_mode(tax)
    # Satz wie in simulation() (_tax_rates: Kirchensteuer, Günstigerprüfung einmal je Lauf); die Angaben stehen
    # ausdrücklich in tax_profile(), aus der Ansparphase wird nichts übernommen
    # Tarifweg (income_tariff()): unterjährig Abgeltungsteuer, Veranlagung je Planjahr und Pfad im Kern
    from ._sim_blocks import SimLevIncomeRate, SimLevIncomeTariff
    tariff_on = tax is not None and isinstance(tax["income"], SimLevIncomeTariff)
    if tax is None:
        tax_rate = 26.375 / 100
    else:
        from ._sim_phases import _tax_rates
        ti = tax["income"]
        ir = isinstance(ti, SimLevIncomeRate)
        tax_rate = _tax_rates(tax["rate"], tax["church_tax"], tax["guenstigerpruefung"],
                              ti["marginal_rate"] if ir else None, ir and ti["soli_rate"] != 0,
                              ti["soli_rate"] if ir else 5.5, "withdrawal_simulation",
                              tariff_on=tariff_on)["effective_tax_rate"]
    sparer_pauschbetrag = 1000 if tax is None else tax["sparer_pauschbetrag"]
    if horizon is not None and not _is_horizon(horizon):
        if not _num1(horizon) or float(horizon) <= 0:
            _stop(chk_msg("b1.m_withdrawal_simulation"))
        chk_jahre(horizon, fn, "horizon")      # seit 1.6.4 ganze Jahre bis 100
        horizon = withdrawal_horizon(type="fixed", years=horizon)
    if not _is_rule(rule):
        chk_stop("klasse", "withdrawal_simulation", "rule", "withdrawal_rule()")
    if inflation is None:
        inflation = 0

    def chk(v, arg, what, lo=0.0, hi=math.inf):
        if not _num1(v) or float(v) < lo or float(v) > hi:
            _stop(chk_msg("b1.m_chk_6", arg, what))

    def frac(v, arg, hi=1.0, unit="%"):
        if _num1(v) and 0 < float(v) < hi:
            _warn(chk_msg("b1.m_frac", arg, _fmt1(v), _fmt1(v), unit, _fmt1(float(v) * 100)))

    chk(partial_exemption, "partial_exemption", "eine Zahl von 0 bis 100 in Prozent (z. B. 30)", 0, 100)
    frac(partial_exemption, "partial_exemption")
    chk(sale_cost, "sale_cost", "eine Zahl von 0 bis unter 100 in Prozent (z. B. 0.1)", 0, 99.999)
    chk(cost_basis, "cost_basis", "eine Zahl >= 0 in Prozent des Startwerts (z. B. 100)")
    frac(cost_basis, "cost_basis")
    chk(loss_carryforward, "loss_carryforward", "eine Zahl >= 0 (EUR)")
    chk(gamma, "gamma", "eine Zahl >= 0 (relative Risikoaversion, z. B. 2)")
    if not _is_logical1(vorabpauschale):
        _stop(chk_msg("b1.m_frac_2"))
    vorabpauschale = bool(vorabpauschale)               # numpy.bool_ wie True/False (unten mit "is True" verglichen)
    kp = _keep_count(keep_paths, math.inf, "withdrawal_simulation")   # Anzahl behaltener Pfade, begrenzt nach ncol(R)
    infl_is_mat = isinstance(inflation, (np.ndarray, pd.DataFrame)) and np.ndim(inflation) == 2
    if _is_num(inflation) or (isinstance(inflation, np.ndarray) and inflation.ndim < 2 and inflation.size == 1):
        chk(inflation, "inflation", "eine Zahl in Prozent p. a. über -100 (z. B. 2) oder eine Matrix", -99.999)
        frac(inflation, "inflation", hi=0.05, unit="% p. a.")
    br_is_mat = isinstance(base_rate, (np.ndarray, pd.DataFrame)) and np.ndim(base_rate) == 2
    if not br_is_mat:
        frac(base_rate, "base_rate", hi=0.05)
    # seit 1.6.4 ganze Jahre von 1 bis 100, auch bei frequency "quarter"/"month" (bis 1.6.3
    # jede Zahl > 0, die ganze Perioden ergab)
    years = chk_jahre(years, fn, "years", null_ok=True)
    # seit 1.6.5: Laufzeit wahlweise in Perioden (periods), ausschließend zu years
    periods = _chk_periods(years, periods, fn, null_years=True)
    if (not _e3_numarray(base_rate)) if br_is_mat else (not _num1(base_rate)):
        chk_stop("ut2.base_rate", "withdrawal_simulation")
    if isinstance(income, Mapping) and income.get("amount") is not None and \
            not isinstance(income.get("amount"), (Mapping, list)):
        income = [income]
    if income is not None:
        okinc = isinstance(income, (list, tuple)) and all(
            isinstance(e, Mapping) and _num1(e.get("amount")) for e in income)
        if not okinc:
            chk_stop("ut2.income", "withdrawal_simulation")
    lots = None
    adopted = {}
    spb_used1 = 0.0
    year1 = None
    if _is_result(start_value):
        sres = start_value
        _ny1 = _get(_rget(sres, "tax_report", {}), "next_year")
        _y1 = _get(_ny1, "year") if isinstance(_ny1, Mapping) else None
        if _num1(_y1) and math.isfinite(float(_y1)):
            year1 = int(_y1)  # Kalenderjahr des ersten Planjahres (Tarifweg)
        acc = result_index(sres)
        sv = float(acc["worth"].to_numpy()[-1])
        if not math.isfinite(sv) or sv <= 0:
            debt = _get(_rget(sres, "tax_report"), "open_tax_debt", 0)
            extra = ""
            if _num1(debt) and math.isfinite(float(debt)) and float(debt) > 0:
                extra = (" (offene, nicht gedeckte Steuerschuld der Ansparphase: %s EUR, tax_report$open_tax_debt)"
                         % _sp("%.2f", float(debt)))
            _stop(chk_msg("b1.m_frac_3", _sp("%.2f", sv), extra))
        ol = _rget(sres, "open_lots")
        if ol is None:
            ol = {}
        has_lots = len(ol) > 0 and all(
            isinstance(_get(a, "lots"), pd.DataFrame) and all(c in _get(a, "lots").columns for c in ("units", "price", "vp"))
            and _is_num(_get(a, "cash")) for a in ol.values())
        cb_given = not cb_missing
        report = _rget(sres, "report", {})
        if not cb_given:
            held = [_last_worth(report, nm) for nm in report.keys()]
            held_v = [float(h[0]) if len(h) == 1 else _NAN for h in held]
            if held_v and all(math.isfinite(h) for h in held_v) and all(h == 0 for h in held_v):
                cost_basis = 100.0
            elif has_lots:
                # seit 1.6.7 im Kern (op 57 Art 1): je Anlage sum(units * price) + sum(vp) + cash, Summe, 100 Basis / sv
                lv = list(ol.values())
                col = [np.concatenate([np.asarray(_get(a, "lots")[k], dtype=np.float64) for a in lv])
                       for k in ("units", "price", "vp")]
                cash = [float(_get(a, "cash")) for a in lv]
                cost_basis = float(_wd_rv(1, np.concatenate(col + [cash]),
                                          [len(lv), sv] + [len(_get(a, "lots")) for a in lv], 2)[1])
                if tax_mode == "person":
                    lots = _wd_lots(ol, report, sv)
            else:
                if tax_mode == "person":
                    _warn(chk_msg("b1.m_frac_4"))
                inv = _rget(sres, "invested")
                inv = np.asarray(inv, dtype=np.float64).ravel() if inv is not None else np.zeros(0)
                start_gross = float(inv[0]) if len(inv) else float(acc["worth"].to_numpy()[0])
                # seit 1.6.7 im Kern (op 57 Art 2)
                cost_basis = float(_wd_rv(2, acc["flows"].to_numpy()[1:], [start_gross, sv], 2)[1])
        if tax_mode == "person" and has_lots:
            hold_n = _wd_held(ol, report, sv)
            hold = [ol[nm] for nm in hold_n]
            reg = [str(_get(a, "regime", "investment_fund")) for a in hold]
            fund = [r == "investment_fund" for r in reg]
            mixed = any(fund) and not all(fund)
            if hold and not any(fund) and vp_missing:
                vorabpauschale = False
                adopted["vorabpauschale"] = False
            if mixed:
                _warn(chk_msg("m.frac_2", ", ".join(n for n, f in zip(hold_n, fund) if f), ", ".join(n for n, f in zip(hold_n, fund) if not f), "TRUE" if vorabpauschale is True else "FALSE", float(partial_exemption)))
            if any(r == "private_sale" for r in reg):
                _warn(chk_msg("m.frac_3", ", ".join(n for n, r in zip(hold_n, reg) if r == "private_sale"), float(partial_exemption)))
            fs = [r != "private_sale" for r in reg]
            tfs_all = [float(_get(a, "partial_exemption", 0)) if r == "investment_fund" else 0.0 for a, r in zip(hold, reg)]
            tfs = [t for t, f in zip(tfs_all, fs) if f]
            fs_names = [n for n, f in zip(hold_n, fs) if f]
            # gleiche Teilfreistellung aller gehaltenen Fonds (seit 1.6.7 im Kern, op 57 Art 3)
            if ab_missing and not mixed and tfs and all(fs) and _wd_rv(3, tfs, [1e-9], 2)[0] == 1:
                partial_exemption = tfs[0]
                adopted["partial_exemption"] = partial_exemption
            elif not mixed and tfs and any(abs(t - float(partial_exemption)) > 1e-9 for t in tfs):
                _warn(chk_msg("m.frac_4", float(partial_exemption), ", ".join(_sp("%s %g %%", n, t) for n, t in zip(fs_names, tfs))))
            tr = _rget(sres, "tax_report", {})
            ny_ = _get(tr, "next_year")

            def num1p(v):
                return _num1(v) and float(v) >= 0

            lc = _get(ny_, "loss_carryforward_capital") if isinstance(ny_, Mapping) and \
                num1p(_get(ny_, "loss_carryforward_capital")) else _get(tr, "loss_carryforward_capital")
            if lc_missing and num1p(lc):
                loss_carryforward = float(lc)
                adopted["loss_carryforward"] = float(lc)
            if isinstance(ny_, Mapping) and num1p(_get(ny_, "sparer_pauschbetrag_used")):
                spb_used1 = float(_get(ny_, "sparer_pauschbetrag_used"))
            spr = []
            for a in hold:
                s = _get(a, "spread")
                spr.append(float(s) if _is_num(s) else _NA)
            if sc_missing and spr and not any(math.isnan(s) for s in spr):
                eq = _wd_rv(3, spr, [1e-12], 2)   # seit 1.6.7 im Kern (op 57 Art 3): gleich, halber Spread
                if eq[0] == 1:
                    sale_cost = float(eq[1])
                    adopted["sale_cost"] = sale_cost
                else:
                    _warn(chk_msg("m.num1_3", ", ".join(_sp("%s %g %%", n, s) for n, s in zip(hold_n, spr))))
            fee_set = [_wd_fee_set(_get(a, "order_fee")) for a in hold]
            if any(fee_set):
                _warn(chk_msg("m.num1_4", ", ".join(n for n, f in zip(hold_n, fee_set) if f)))
        if _wd_rv(4, (), [0.0, spb_used1], 2)[1] == 1:
            adopted["sparer_pauschbetrag_used_year1"] = spb_used1
        if lots is not None:
            adopted["lots"] = len(lots["n"])
        elif not cb_given and tax_mode == "person":
            adopted["cost_basis"] = cost_basis
        if adopted:
            parts = []
            for k, v in adopted.items():
                if k == "lots":
                    parts.append("%d Lots (FIFO)" % v)
                elif isinstance(v, (bool, np.bool_)):
                    parts.append("%s = %s" % (k, "TRUE" if v else "FALSE"))
                else:
                    parts.append("%s = %s" % (k, _fmt1(float(_fmt.signif(float(v), 8)))))
            _message("Hinweis: aus der Ansparphase übernommen: " + ", ".join(parts) + ".")
        start_value = sv
    if not _num1(start_value) or float(start_value) <= 0:
        chk_stop("ut2.start_value", "withdrawal_simulation")
    start_value = float(start_value)
    src_taxed = False
    if _is_result(x):
        trx = _rget(x, "tax_report")
        tp = _get(trx, "total_taxes_paid")
        src_taxed = _num1(tp) and float(tp) > 0
        if not (_is_num(inflation)):
            chk_stop("rs.infl_prozent", "withdrawal_simulation", "SimLevResult")
        x = withdrawal_cohorts(x, inflation=inflation, years=30 if years is None or periods is not None else years,
                               frequency=_match_arg(freq_arg, _DEF_FREQ), periods=periods)
    elif "SimLevWrapperNav" in (getattr(x, "r_class", None) or ()):   # Anteilswert eines Fonds-Wrappers (wrapper_nav())
        if not (_is_num(inflation)):
            chk_stop("rs.infl_prozent", "withdrawal_simulation", "SimLevWrapperNav")
        x = withdrawal_cohorts(x, price="nav", inflation=inflation, years=30 if years is None or periods is not None else years,
                               frequency=_match_arg(freq_arg, _DEF_FREQ), periods=periods)
    elif isinstance(x, pd.DataFrame) and "date" in [str(c) for c in x.columns]:   # Kurstabelle
        _stop(chk_msg("m.num1_5"))
    elif _is_study(x) or _is_result_list(x):
        if not _is_study(x):
            lst = list(x.values()) if isinstance(x, Mapping) else list(x)
            src_taxed = any(_num1(_get(_rget(r, "tax_report"), "total_taxes_paid")) and
                            float(_get(_rget(r, "tax_report"), "total_taxes_paid")) > 0 for r in lst)
        x = withdrawal_paths(x, strategy=strategy, inflation=inflation, frequency=_match_arg(freq_arg, _DEF_FREQ))
    if src_taxed and tax_mode == "person" and vorabpauschale is True:
        _warn(chk_msg("b1.m_quelle_steuer"))
    if not _is_wp(x):
        try:
            # wie R is.numeric: Text und Wahrheitswerte sind keine Renditen (seit 1.6.4; bisher von float() gelesen)
            R = _as_matrix(x) if _e3_numarray(x) else None
        except (TypeError, ValueError):
            R = None
        if R is None or not R.size or R.ndim != 2:   # ndim > 2: z. B. Liste aus einer Matrix (R list(m) ebenso abgelehnt)
            chk_stop("ut2.wd_x", "withdrawal_simulation")
        if (R[~np.isnan(R)] < 0).any():
            chk_stop("ut2.wd_brutto", "withdrawal_simulation")
        if np.isnan(R).any():
            chk_stop("rs.na", "withdrawal_simulation")              # seit 1.6.4 vor dem Median (wie R)
        if r_median(R.ravel(order="F")) < 0.5:
            chk_stop("ut2.wd_brutto", "withdrawal_simulation")
        if infl_is_mat and tuple(np.shape(inflation)) != R.shape:
            chk_stop("rs.infl_dim", "withdrawal_simulation", R.shape[0], R.shape[1], np.shape(inflation)[0], np.shape(inflation)[1])
        if (not _e3_numarray(inflation)) if infl_is_mat else (not _num1(inflation)):
            chk_stop("ut2.wd_inflation", "withdrawal_simulation")
        if infl_is_mat:
            I = _as_matrix(inflation)
        else:
            # Inflation p. a. als Faktor je Periode (seit 1.6.7 im Kern, op 57 Art 5)
            I = np.full(R.shape, float(_wd_rv(5, (), [float(inflation), _wd_ppy(frequency)], 1)[0]))
        x = WithdrawalPaths([("returns", R), ("inflation", I), ("cape", None), ("base_rate", None),
                             ("frequency", frequency), ("historical", False), ("start_dates", None), ("weights", None),
                             ("source", "matrix")])
    ppy = _wd_ppy(x["frequency"])
    R = x["returns"]
    I = x["inflation"]
    if not isinstance(R, np.ndarray) or R.ndim != 2 or not R.shape[0] or not R.shape[1]:
        chk_stop("rs.keine_renditen", "withdrawal_simulation")
    R = np.asarray(R, dtype=np.float64)
    I = np.asarray(I, dtype=np.float64)
    if np.isnan(R).any() or np.isnan(I).any():
        chk_stop("rs.na", "withdrawal_simulation")
    if I.shape != R.shape:
        chk_stop("rs.infl_passt", "withdrawal_simulation", I.shape[0], I.shape[1], R.shape[0], R.shape[1])
    xcape = x.get("cape")
    xbase = x.get("base_rate")
    if br_is_mat:
        base_rate = _as_matrix(base_rate)
        if xbase is None and base_rate.shape != R.shape:
            chk_stop("rs.base_dim", "withdrawal_simulation", R.shape[0], R.shape[1], base_rate.shape[0], base_rate.shape[1])
    if years is not None or periods is not None:          # ganze Jahre (oben geprüft): ganze Zahl von Perioden
        lz = int(_r_round0(float(years) * ppy)) if periods is None else int(periods)
        # seit 1.6.7 Warnung, wenn die Laufzeit länger als die Pfade ist (bis 1.6.6 still gekürzt)
        if lz > R.shape[0]:
            _warn(chk_msg("b9.laufzeit_lang", "withdrawal_simulation", lz, R.shape[0]))
        kr = min(R.shape[0], lz)
        R = R[:kr, :]
        I = I[:kr, :]
        if xcape is not None:
            xcape = _as_matrix(xcape)[:kr, :]
        if xbase is not None:
            xbase = _as_matrix(xbase)[:kr, :]
        if br_is_mat:
            base_rate = base_rate[:kr, :]
    if R.shape[0] % ppy != 0:
        _warn(chk_msg("b1.m_num1"))
    ny = -(-R.shape[0] // ppy)
    nfy = R.shape[0] // ppy
    if rule["type"] == "cape" and xcape is None:
        chk_stop("rs.cape", "withdrawal_simulation")
    CAPE = _as_matrix(xcape) if xcape is not None else np.zeros((R.shape[0], 0))
    if xbase is not None:
        BASE = _as_matrix(xbase)
    elif br_is_mat:
        BASE = base_rate
    else:
        BASE = np.full(R.shape, float(base_rate))
    # Werte der Reihen (seit 1.6.4): Renditen endlich, Inflation als Brutto-Faktor endlich und > 0, CAPE und Basiszins
    # ohne NA (bis 1.6.3 rechnete der Kern NA als 0 bzw. "nur cape_a")
    chk_nona(CAPE, fn, "cape", chk_msg("hinweis.cape"))
    chk_nona(BASE, fn, "base_rate", chk_msg("hinweis.basiszins"))
    if not np.isfinite(R).all():
        chk_stop("e3.werte", fn, "x (Renditen)")
    if not (np.isfinite(I) & (I > 0)).all():
        chk_stop("e3.werte_bereich", fn, "inflation (Brutto-Faktoren je Periode)", chk_msg("bereich.gt", "0"))
    # seit 1.6.7: ohne Inflation (alle Faktoren 1, z. B. inflation = 0 als Standard) sind die Beträge nominal; Hinweis
    # und Beschriftung "nominal (inflation = 0)" statt "real, in Startkaufkraft"
    nominal = bool(np.all(I == 1))
    i_s, i_e, i_a = [], [], []
    for e in (income or []):
        s0 = e.get("start")
        s0 = 1 if s0 is None else s0
        e0 = e.get("end")
        e0 = math.inf if e0 is None else e0
        sv0 = _num_vec(s0)
        ev0 = _num_vec(e0)
        # seit 1.6.4 start ein ganzes Planjahr >= 1 (bis 1.6.3 lief start = Inf als "nie" und start <= 0
        # als Planjahr 1; kein Einkommen: Eintrag weglassen)
        if sv0 is None or sv0.size != 1 or not math.isfinite(sv0[0]) or sv0[0] != math.trunc(sv0[0]) or sv0[0] < 1:
            chk_stop("n2.einkommen_start", fn)
        # seit 1.6.4 ganze Planjahre (bis 1.6.3 start auf- und end abgerundet), end auch Inf
        # (start ist nach der ersten Prüfung ein ganzes Planjahr >= 1; seit 1.6.4 prüft die zweite nur end)
        if ev0 is None or ev0.size != 1 or math.isnan(ev0[0]) or ev0[0] < sv0[0] \
                or (math.isfinite(ev0[0]) and ev0[0] != math.trunc(ev0[0])):
            _stop(chk_msg("b1.m_num1_2"))
        i_s.append(float(sv0[0]))
        i_e.append(float(ev0[0]))
        i_a.append(float(e["amount"]))
    # Einkommen je Planjahr (seit 1.6.7 im Kern, op 57 Art 6): von start bis end, nach dem Pfadende wirkt es nicht
    inc = _wd_rv(6, np.concatenate((i_s, i_e, i_a)), [ny, len(i_s)], ny)
    rp = _wd_param_vector(rule)
    kp = min(kp, R.shape[1])
    # Tarifweg: zvE je Planjahr (nominal wie angegeben; income zählt nicht dazu) und Tarif wie in simulation()
    tariff_par = np.zeros(0)
    zve = np.zeros(0)
    if tariff_on:
        zve = _wd_zve(tax["income"]["taxable_income"], ny, year1)
        from ._tax_tariff import tax_tariff as _tax_tariff
        tt = tax["income"]["tariff"] if tax["income"]["tariff"] is not None else _tax_tariff()
        ct = tax["church_tax"]
        ck = float(_wd_rv(12, (), [_NAN if ct is None else float(ct)], 1)[0])   # Kirchensteuer als Anteil (Kern)
        tariff_par = _wd_tariff_par(tt, ck, tax["guenstigerpruefung"])
    t0 = time.time()
    core = _wcore.wd_simulate(
        R, I, CAPE, BASE, int(ppy), _WD_RULES[rule["type"]], rp, timing == "start", start_value, inc,
        tax_mode == "person", tax_rate, float(partial_exemption) / 100, float(sparer_pauschbetrag),
        vorabpauschale is True, float(sale_cost) / 100, float(cost_basis) / 100, float(loss_carryforward),
        kp > 0 or horizon is not None,
        lots["n"] if lots is not None else np.zeros(0), lots["basis"] if lots is not None else np.zeros(0),
        lots["vp"] if lots is not None else np.zeros(0),
        lots["group"] if lots is not None else np.zeros(0, dtype=np.int64),
        float(_wd_rv(4, (), [float(sparer_pauschbetrag), spb_used1], 2)[0]), horizon is not None,
        tariff_par, zve)
    # seit 1.6.5: withdrawal_max_rate braucht ab dem zweiten Suchschritt nur die Erfolge je Pfad und die Gewichte
    if _WD_FAST[0]:
        succ = core["failed"] == 0
        if horizon is not None:
            H = np.minimum(_draw_horizon(horizon, R.shape[1]), ny)
            m = len(H)
            succ = _wd_rv(7, np.concatenate((core["depletion_period"], H)), [ppy, m, 1], 4 * m)[m:2 * m] == 1
        w = x.get("weights")
        return {"paths": pd.DataFrame({"success": succ}),
                "weights": np.ones(R.shape[1]) if w is None else np.asarray(w, dtype=np.float64)}
    sp = core["spending"]
    w0 = sp[0, :].copy()
    gamma = float(gamma)
    ncol = sp.shape[1]
    # Konsumkennzahlen je Pfad im Kern (wd_metrics, core/withdrawal_core_impl.h): je Jahr nur über volle Planjahre
    # seit 1.6.4 mit horizon nicht für den vollen Zeitraum (die fünf Spalten werden unten mit den Kennzahlen bis
    # zum Horizont ersetzt; bis 1.6.3 hier gerechnet und verworfen); die volle PWR bleibt (Prüfung, Fehler wie bisher)
    if horizon is None:
        mt = _wcore.wd_metrics(sp, nfy, None, gamma, start_value)
    else:
        mt = {k: np.full(ncol, _NA) for k in ("mean_spending", "min_spending", "spending_drawdown", "ce_spending",
                                              "total_spending")}
    if ppy == 1 or R.shape[0] >= ppy:
        pwr = withdrawal_perfect_rate(_annual_real({"returns": R, "inflation": I, "frequency": x["frequency"]}))
    else:
        pwr = np.array([_NA])
    pwr = np.resize(np.asarray(pwr, dtype=np.float64), ncol)
    # Erschöpfungsjahr je Pfad (seit 1.6.7 im Kern, op 57 Art 7)
    dep = _wd_rv(7, core["depletion_period"], [ppy, len(core["depletion_period"]), 0], len(core["depletion_period"]))
    paths = pd.DataFrame({
        "success": core["failed"] == 0,
        "depletion_year": dep,
        "terminal_real": core["terminal_real"],
        "terminal_nominal": core["terminal_nominal"],
        "first_withdrawal": w0,
        "mean_spending": mt["mean_spending"],
        "min_spending": mt["min_spending"],
        "spending_drawdown": mt["spending_drawdown"],
        "ce_spending": mt["ce_spending"],
        "total_spending": mt["total_spending"],
        "taxes": core["taxes_real"],
        "pwr": pwr})
    if x.get("start_dates") is not None:
        paths["start"] = np.asarray(x["start_dates"]).astype("datetime64[D]")
    wealth = core["wealth"]
    if horizon is not None:
        H = _draw_horizon(horizon, R.shape[1])
        if H.max() > ny:
            _warn(chk_msg("m.num1_6", int(H.max()), ny, ny))
            H = np.minimum(H, ny)
        m = len(H)
        dh = _wd_rv(7, np.concatenate((core["depletion_period"], H)), [ppy, m, 1], 4 * m)   # op 57 Art 7
        paths["success_full"] = paths["success"].to_numpy()
        paths["horizon"] = H.astype(np.int64)
        paths["success"] = dh[m:2 * m] == 1
        paths["depletion_year"] = dh[3 * m:]
        cols = np.arange(len(H))
        paths["terminal_real"] = core["wealth_end"][H, cols]
        paths["taxes"] = core["taxes_end"][H, cols]
        mt = _wcore.wd_metrics(sp, nfy, H, gamma, start_value)
        paths["mean_spending"] = mt["mean_spending"]
        paths["min_spending"] = mt["min_spending"]
        paths["total_spending"] = mt["total_spending"]
        paths["spending_drawdown"] = mt["spending_drawdown"]
        paths["ce_spending"] = mt["ce_spending"]
        if ppy == 1:
            AR = _annual_real({"returns": R, "inflation": I, "frequency": x["frequency"]})
            pc, st, path = _wcore.wd_pwr(AR, 0.0, H)       # PWR je Pfad bis zum Horizont (Prüfung je Pfad)
            if st:                                          # erster ungültiger Pfad: Fehler wie bisher
                i = path - 1
                withdrawal_perfect_rate(AR[:int(H[i]), i:i + 1])
            paths["pwr"] = pc
        else:
            paths["pwr"] = _NA
        if kp == 0:
            wealth = None
    # seit 1.6.7: Sicherheitsäquivalent gescheiterter Pfade NA mit Hinweis (bis 1.6.6 ein Wert, der nur an der
    # Untergrenze 1e-9 x start_value für Jahre ohne Konsum hing)
    ok_ = paths["success"].to_numpy(dtype=bool)
    if not ok_.all():
        ce_ = paths["ce_spending"].to_numpy(dtype=np.float64).copy()
        ce_[~ok_] = _NA
        paths["ce_spending"] = ce_
        _message(chk_msg("wd.ce_na", fn))
    if nominal:
        _message(chk_msg("wd.nominal", fn))
    w = x.get("weights")
    w = np.ones(R.shape[1]) if w is None else np.asarray(w, dtype=np.float64)
    out = SimLevWithdrawal([
        ("paths", paths), ("spending", sp), ("planned", core["planned"]),
        ("wealth", None if kp == 0 else (wealth[:, :int(kp)].copy() if kp < wealth.shape[1] else wealth)), ("rule", rule), ("start_value", start_value),
        ("frequency", x["frequency"]), ("years", ny), ("full_years", nfy), ("horizon", horizon),
        ("historical", x.get("historical") is True), ("weights", w), ("tax_mode", tax_mode), ("gamma", gamma),
        ("timing", timing), ("source", x.get("source")), ("adopted", adopted if adopted else None),
        ("nominal", nominal), ("elapsed", time.time() - t0)])
    if tariff_on:
        out["tariff_years"] = _wd_tariff_years(core["tariff_years"], ny)
    return out


# Argumente von withdrawal_simulation(), die withdrawal_max_rate() weiterreicht (ohne x, rule, keep_paths; R: formals)
_WMR_ARGS = ("start_value", "inflation", "frequency", "strategy", "years", "timing", "income", "tax", "partial_exemption",
             "base_rate", "vorabpauschale", "sale_cost", "cost_basis", "loss_carryforward", "gamma", "horizon", "periods")
# withdrawal_max_rate: nur Erfolge je Pfad ab dem zweiten Suchschritt (seit 1.6.5; R .wd_reuse$fast)
_WD_FAST = [False]


@_quiet
def withdrawal_max_rate(x, rule=None, *, success=0.95, lower=0.5, upper=20, tol=0.005, **kwargs):
    """Maximale Anfangsrate für eine Ziel-Erfolgsquote (Bisektion).

    Bestimmt per Bisektion die höchste Entnahmerate (``rate`` der Regel), bei der der (mit den Pfadgewichten
    gewichtete) Anteil erfolgreicher Pfade mindestens ``success`` beträgt. Für die konstante Regel ohne Steuern
    und Einkommen entspricht das dem Quantil der Perfect Withdrawal Rate (historisch: Minimum über alle Kohorten =
    SWR). Jeder Suchschritt ruft ``withdrawal_simulation()`` mit ``keep_paths = False`` auf.

    Args:
        x: Renditequelle wie in ``withdrawal_simulation()``: ``withdrawal_paths`` (z. B. aus
            ``withdrawal_cohorts()``, ``withdrawal_paths()``, ``bootstrap_pooled()``), Renditematrix,
            ``SimLevResult``, Liste von ``SimLevResult`` oder ``SimLevBootstrapStudy``.
        rule: Objekt aus ``withdrawal_rule()``; dessen ``rate`` wird variiert (Standard:
            ``withdrawal_rule("constant")``). Nur für Regeln, die ``rate`` nutzen; bei ``one_over_n``, ``vpw``,
            ``abw``, ``cape`` und ``hebeler`` bricht die Funktion ab.
        success: Ziel-Erfolgsquote als Anteil (0.95 = 95 % der Pfade, Standard); 1 = historische SWR. Zulässig 0 <
            success <= 1 (95 statt 0.95 ist ein Fehler).
            Seit 1.7.0 gilt eine Erfolgsquote, die ``success`` bis auf die Rundung trifft (relativ 1e-12), als
            erreicht; gleiche Pfadgewichte wirken damit wie keine (bis 1.6.6 verfehlten sie eine Quote k / n knapp).
        lower, upper: Suchintervall für ``rate`` in Prozent (Standard 0.5 und 20).
        tol: Genauigkeit in Prozentpunkten (Standard 0.005; > 0). Es muss 0 <= lower < upper <= 100 gelten.
        **kwargs: weitere Argumente für ``withdrawal_simulation()`` (z. B. ``inflation``, ``tax``,
            ``horizon``). Ein ``horizon`` aus ``withdrawal_horizon()`` mit ``seed = None`` wird einmal zu einem
            Startwert aufgelöst (ein Zug aus dem Zufallszustand von SimLev, ``simlev_seed()``); alle Suchschritte
            vergleichen damit dieselben Laufzeiten.
            Seit 1.6.4 meldet ein unbekanntes Argument oder keep_paths (setzt die Funktion selbst) einen Fehler vor
            der Suche.

    Returns:
        Rate in Prozent (Zahl; 4 = 4 %) mit Attribut ``"success"`` (erreichte Erfolgsquote als Anteil). ``NA``,
        wenn schon ``lower`` die Zielquote verfehlt; ``upper``, wenn selbst ``upper`` sie erreicht.

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        R = np.exp(rng.normal(0.05, 0.15, (30, 200)))   # 30 Jahre, 200 Pfade
        print(simlev.withdrawal_max_rate(R, rule=simlev.withdrawal_rule(type="constant"), success=0.9, inflation=2))
    """
    # seit 1.6.4: weitere Argumente vor der Suche prüfen (bis 1.6.3 TypeError); keep_paths setzt
    # withdrawal_max_rate() selbst
    chk_dots(list(kwargs), _WMR_ARGS, "withdrawal_max_rate", taken=("keep_paths",))
    if rule is None:
        rule = withdrawal_rule(type="constant")
    if not _is_rule(rule):
        chk_stop("klasse", "withdrawal_max_rate", "rule", "withdrawal_rule()")
    if rule["type"] in ("one_over_n", "vpw", "abw", "cape", "hebeler"):
        _stop(chk_msg("b1.m_withdrawal_max_rate", rule["type"]))
    success, lower, upper, tol = (chk_scalar(v) for v in (success, lower, upper, tol))   # Länge 1
    if not _num1(success) or float(success) <= 0 or float(success) > 1:
        hint = ""
        if _num1(success) and 1 < float(success) <= 100:
            hint = "; Prozentangaben durch 100 teilen"
        chk_stop("e.success_anteil", hint)   # seit 1.6.5 aus der Tabelle
    if not _num1(lower) or not _num1(upper) or lower < 0 or upper > 100 or lower >= upper:
        _stop(chk_msg("b1.m_num1_3"))
    if not _num1(tol) or float(tol) <= 0:
        _stop(chk_msg("b1.m_num1_4"))
    # Ein Horizont mit seed=None wird einmal zu k aufgelöst; alle Suchschritte
    # ziehen damit dieselben Laufzeiten
    hz = kwargs.get("horizon")
    if isinstance(hz, SimLevHorizon) and hz.get("seed") is None and hz.get("type") != "fixed":
        hz = SimLevHorizon(hz.items())
        hz["seed"] = _sl.next_seed()
        kwargs = dict(kwargs, horizon=hz)
    state = {"first": True}

    def f(rate):
        rl = WithdrawalRule(rule.items())
        rl["rate"] = rate
        if state["first"]:
            s = withdrawal_simulation(x, rule=rl, keep_paths=False, **kwargs)
        else:
            with warnings.catch_warnings(), contextlib.redirect_stderr(io.StringIO()):
                warnings.simplefilter("ignore")
                if "x" not in state:   # Quelle einmal in Renditepfade umwandeln (seit 1.6.3; hängt nicht von der Rate ab)
                    state["x"] = _wd_source(x, kwargs)
                _WD_FAST[0] = True     # seit 1.6.5: nur Erfolge je Pfad
                try:
                    s = withdrawal_simulation(state["x"], rule=rl, keep_paths=False, **kwargs)
                finally:
                    _WD_FAST[0] = False
        state["first"] = False
        return _weighted_mean(s["paths"]["success"].to_numpy(dtype=np.float64), s["weights"])

    # seit 1.6.7: Erfolgsquote, die die Zielquote bis auf die Rundung (relativ 1e-12, Regel _near_eq) trifft, gilt als
    # erreicht (bis 1.6.6 verfehlten gleiche Gewichte eine Quote k / n knapp; Ergebnis anders als ohne Gewichte)
    from .sensitivity import _near_eq

    def reicht(v):
        return v >= success or bool(_near_eq(v, success))

    s_lo = f(lower)
    if not reicht(s_lo):
        return _Rate(_NA, s_lo)
    s_up = f(upper)
    if reicht(s_up):
        # seit 1.6.5: Hinweis, dass das Ergebnis die Suchgrenze ist
        nie = rule["type"] == "percent" or (rule["type"] == "endowment" and float(rule["min_real"]) == 0)
        _warn(chk_msg("b1.wmr_grenze", "withdrawal_max_rate", chk_fmt(upper),
                      chk_msg("b1.wmr_nie", rule["type"]) if nie else ""))
        return _Rate(upper, s_up)
    while True:
        b = _wd_rv(8, [lower, upper], [tol], 2)   # seit 1.6.7 im Kern (op 57 Art 8): weiter, Mitte
        if b[0] == 0:
            break
        mid = float(b[1])
        # seit 1.6.4: Ende, wenn die Mitte keine neue Zahl mehr ist (tol unter dem Abstand benachbarter
        # Zahlen, z. B. 1e-15); bis 1.6.3 lief die Suche dann endlos
        if mid <= lower or mid >= upper:
            break
        s_mid = f(mid)
        if reicht(s_mid):
            lower = mid
            s_lo = s_mid
        else:
            upper = mid
    return _Rate(lower, s_lo)


def _wd_source(x, kw):
    """Quelle von ``withdrawal_simulation()`` wie dort in Renditepfade umwandeln (``SimLevResult``,
    ``SimLevWrapperNav``, Studie, Ergebnisliste; sonst ``x``). Nur für ``withdrawal_max_rate`` nach dem ersten
    (lauten) Lauf: Meldungen und Prüfungen der Umwandlung kamen dort schon, weitere Läufe sind still."""
    inflation = kw.get("inflation", 0)
    inflation = 0 if inflation is None else inflation
    freq = kw.get("frequency", _DEF_FREQ)
    years = kw.get("years")
    periods = kw.get("periods")
    if _is_result(x):
        return withdrawal_cohorts(x, inflation=inflation, years=30 if years is None or periods is not None else years,
                                  frequency=_match_arg(freq, _DEF_FREQ), periods=periods)
    if "SimLevWrapperNav" in (getattr(x, "r_class", None) or ()):
        return withdrawal_cohorts(x, price="nav", inflation=inflation, years=30 if years is None or periods is not None else years,
                                  frequency=_match_arg(freq, _DEF_FREQ), periods=periods)
    if isinstance(x, pd.DataFrame) and "date" in [str(c) for c in x.columns]:
        return x
    if _is_study(x) or _is_result_list(x):
        return withdrawal_paths(x, strategy=kw.get("strategy"), inflation=inflation,
                                frequency=_match_arg(freq, _DEF_FREQ))
    return x


class _Rate(float):
    """Rate mit Attribut ``success`` (wie ``structure(rate, success = ...)``)."""

    def __new__(cls, value, success):
        obj = float.__new__(cls, value)
        obj.success = success
        return obj


# ═══════════════════════════════════════════════════════════════════════════
# Zusammenfassung, Ausgabe, Grafik
# ═══════════════════════════════════════════════════════════════════════════

@_quiet
def _summary_wd(obj, probs=(0.05, 0.25, 0.5, 0.75, 0.95)):
    from .bootstrap import _check_probs
    probs = np.atleast_1d(np.asarray(_check_probs(probs, "summary"), dtype=np.float64))   # seit 1.6.7 (R .check_probs)
    p = obj["paths"]
    w = np.asarray(obj["weights"], dtype=np.float64)

    def wq(v):
        return _wquantile(np.asarray(v, dtype=np.float64), w, probs)

    def wm(v):
        return _weighted_mean(np.asarray(v, dtype=np.float64), w, na_rm=True)

    yrs = obj["years"]
    H = p["horizon"].to_numpy() if "horizon" in p.columns else None
    nfy = obj.get("full_years")
    nfy = yrs if nfy is None else nfy
    spm = np.asarray(obj["spending"], dtype=np.float64)

    def pick(y):
        j = np.arange(spm.shape[1]) if H is None else np.flatnonzero(_wd_rv(9, H, [y], len(H)) == 1)   # op 57 Art 9
        if y > nfy or not len(j):
            return np.full(len(probs), _NA)
        return _wquantile(spm[y - 1, j], w[j], probs)

    succ = p["success"].to_numpy(dtype=bool)
    # seit 1.6.7: Laufzeiten je Pfad (kleinste, größte; op 57 Art 11) und Konsumzeilen Jahr 1, 10, 20, ... bis zum
    # letzten Jahr (bis 1.6.6 stets Jahr 1, 10, 20, 30)
    hr = None if H is None else _wd_rv(11, H, [], 5)[3:5]
    last = yrs if hr is None else hr[1]
    jz = _wd_rv(15, [], [last], 13)                        # op 57 Art 15: Zahl, Jahre 1, 10, 20, ..., letztes
    jahre = [int(v) for v in jz[1:][:int(jz[0])]]
    sby = pd.DataFrame(np.vstack([pick(y) for y in jahre]), index=["Jahr %d" % y for y in jahre])
    pwr = p["pwr"].to_numpy(dtype=np.float64)
    # seit 1.6.7: ohne PWR (horizon mit Quartals- oder Monatsperioden, weniger als ein volles Jahr) swr NA ohne Warnung
    if np.isnan(pwr).all():
        swr = _NA
    elif obj["historical"]:
        o = _wd_rv(10, pwr, (), 2)   # seit 1.6.7 im Kern (op 57 Art 10): min(na.rm = TRUE)
        if o[1] == 1:
            _warn("no non-missing arguments to min; returning Inf")
        swr = float(o[0])
    else:
        swr = float(_wquantile(pwr, w, 0.05)[0])
    return SummarySimLevWithdrawal([
        ("rule", obj["rule"]), ("n_paths", len(p)), ("years", yrs), ("historical", obj["historical"]),
        ("horizon_range", None if hr is None else np.asarray(hr, dtype=np.float64)),
        ("nominal", obj.get("nominal") is True),
        ("success_rate", wm(succ)),
        ("depletion", _wquantile(p["depletion_year"].to_numpy(dtype=np.float64)[~succ], w[~succ], probs)
         if (~succ).any() else None),
        ("terminal_real", wq(p["terminal_real"])),
        ("preserve_rate", wm(p["terminal_real"].to_numpy() >= obj["start_value"])),
        ("first_withdrawal", wq(p["first_withdrawal"])),
        ("mean_spending", wq(p["mean_spending"])), ("min_spending", wq(p["min_spending"])),
        ("spending_drawdown", wq(p["spending_drawdown"])), ("ce_spending", wq(p["ce_spending"])),
        ("spending_by_year", sby), ("taxes", wq(p["taxes"])), ("pwr", wq(pwr)), ("swr", swr),
        ("probs", probs), ("start_value", obj["start_value"]), ("tax_mode", obj["tax_mode"]), ("gamma", obj["gamma"]),
        # Median der Erschöpfungsjahre als 0,5-Quantil (seit 1.6.4; bis 1.6.3 das mittlere Element von probs)
        ("depletion_median", float(_wquantile(p["depletion_year"].to_numpy(dtype=np.float64)[~succ], w[~succ], [0.5])[0])
         if (~succ).any() else None),
        ("timing", obj.get("timing")), ("frequency", obj.get("frequency"))])   # seit 1.6.7 (Zusatz der SWR-Zeile)


def _cat_summary_wd(x) -> str:
    # Fehlwert als Gedankenstrich, rechtsbündig auf 10 Zeichen; nicht mit _sp("%10s"), das wie R bei %s
    # Bytes zählt (der Gedankenstrich hat in UTF-8 drei)
    def q(v, pct=False):
        out = []
        for z in np.asarray(v, dtype=np.float64).ravel():
            if math.isnan(z):
                out.append(" " * 9 + "–")
            elif pct:
                out.append(_sp("%9.2f%%", z))
            else:
                out.append(_sp("%10.0f", z))
        return "".join(out)

    def fw(s):
        return _fmt.format(s, width=28)

    from .bootstrap import _q_names
    probs = np.asarray(x["probs"], dtype=np.float64)
    hdr = "".join(_sp("%10s", q_) for q_ in _q_names(probs))   # seit 1.6.7 Namensregel von R (.q_names, ohne Rundung)
    L = "═" * 62
    out = ["\n%s\n" % L, "                 SimLev Entnahme-Simulation                    \n", "%s\n\n" % L]
    out.append("  Regel:            %s\n" % _WD_LABELS[x["rule"]["type"]])
    out.append(_sp("  Pfade:            %d %s über %d Jahre, Startvermögen %.0f\n", int(x["n_paths"]),
                   "historische Kohorten" if x["historical"] else "Pfade", int(x["years"]), float(x["start_value"])))
    # seit 1.6.7: mit horizon die Laufzeit je Pfad (Erfolgsquote, Endvermögen und SWR gelten bis dorthin)
    hr = x.get("horizon_range")
    if hr is not None:
        out.append(_sp("  Laufzeit:         je Pfad %d Jahre\n", int(hr[0])) if hr[0] == hr[1] else
                   _sp("  Laufzeit:         je Pfad %d bis %d Jahre\n", int(hr[0]), int(hr[1])))
    out.append("  Steuern:          %s\n\n" % ("deutsche Privatperson (vereinfacht)" if x["tax_mode"] == "person"
                                              else "keine"))
    out.append(_sp("  Erfolgsquote:     %.1f %% (Depot reicht für alle geplanten Entnahmen)\n",
                   100 * x["success_rate"]))
    out.append(_sp("  Kapitalerhalt:    %.1f %% (%s >= Start)\n", 100 * x["preserve_rate"],
                   "nominales Endvermögen" if x.get("nominal") is True else "reales Endvermögen"))
    if x.get("depletion") is not None:
        out.append(_sp("  Erschöpfung:      Median im Jahr %.0f (bei gescheiterten Pfaden)\n", float(x["depletion_median"])))
    # seit 1.6.7: ohne PWR "nicht verfügbar" statt "NA %"
    swr_l = "SWR historisch (min. PWR)" if x["historical"] else "SWR (5-%-Quantil PWR)"
    # seit 1.6.7: PWR und SWR gelten für jährliche Entnahme zu Jahresbeginn, auch bei timing = "end" oder
    # unterjährigen Perioden
    if (x.get("timing") or "start") != "start" or (x.get("frequency") or "year") != "year":
        swr_l += " (jährlich, Jahresbeginn)"
    if math.isnan(float(x["swr"])):
        out.append(_sp("  %s: nicht verfügbar (ohne volles Planjahr bzw. mit horizon nur bei Jahresperioden)\n", swr_l))
    else:
        out.append(_sp("  %s: %.2f %% der Startsumme\n", swr_l, float(x["swr"])))
    # seit 1.6.7: ohne Inflation "nominal (inflation = 0)"; die Zeile "Entnahme Jahr 1" (gleich "Konsum Jahr 1") entfällt
    out.append("\n  %s%s\n" % (fw("nominal (inflation = 0)" if x.get("nominal") is True else "real, in Startkaufkraft"), hdr))
    out.append("  %s%s\n" % (fw("Endvermögen"), q(x["terminal_real"])))
    sby = x["spending_by_year"]
    for r in sby.index:
        out.append("  %s%s\n" % (fw("Konsum " + str(r)), q(sby.loc[r].to_numpy())))
    out.append("  %s%s\n" % (fw("Konsum Durchschnitt"), q(x["mean_spending"])))
    out.append("  %s%s\n" % (fw("Konsum Minimum"), q(x["min_spending"])))
    out.append("  %s%s\n" % (fw(_sp("Sicherheitsäquiv. (g=%g)", float(x["gamma"]))), q(x["ce_spending"])))
    out.append("  %s%s\n" % (fw("Max. Konsumrückgang"), q(100 * np.asarray(x["spending_drawdown"]), True)))
    out.append("  %s%s\n" % (fw("PWR"), q(x["pwr"], True)))
    if x["tax_mode"] == "person":
        out.append("  %s%s\n" % (fw("Steuern gesamt"), q(x["taxes"])))
    out.append("\n%s\n" % L)
    return "".join(out)


def _plot_wd(x, probs=(0.05, 0.25, 0.5, 0.75, 0.95), width=900, height=380):
    """Fächer des realen Vermögens und des realen Jahreskonsums als SVG (R: ``plot.SimLevWithdrawal``).

    Liefert ``(svg, data)``: ``wealth`` (nur mit Vermögenspfaden) und ``spending``, je ``year`` und eine
    Spalte je Quantil (``q05``, ``q25``, ``q50``, …), unskaliert (gezeichnet in Tausend).
    """
    from ._r.rformat import r_sprintf
    from .svg import _jl_str
    probs = np.atleast_1d(np.asarray(probs, dtype=np.float64))
    if not probs.size:
        chk_stop("fa.probs_leer", "plot")      # seit 1.6.4 (bis 1.6.3 IndexError)
    w = np.asarray(x["weights"], dtype=np.float64)
    panels = []
    # keep_paths = k < Pfade: Vermögensfächer mit den Gewichten der behaltenen Spalten, Konsum mit allen;
    # Titel mit Zusatz, ebenso als Attribut ``title`` der Tabelle ``wealth`` in ``data``
    sp_m = np.asarray(x["spending"], dtype=np.float64)
    title = None
    # seit 1.6.7: ohne Inflation Titel und y-Achse "nominal"
    nom = x.get("nominal") is True
    vt = "Vermögen (nominal)" if nom else "Reales Vermögen"
    if x.get("wealth") is not None:
        wm = np.asarray(x["wealth"], dtype=np.float64)
        kk, nn = wm.shape[1], sp_m.shape[1]
        title = _sp("%s (erste %d von %d Pfaden)", vt, kk, nn) if kk < nn else None
        panels.append((wm, vt if title is None else title, 0, w[:kk]))
    panels.append((sp_m, "Konsum je Jahr (nominal)" if nom else "Realer Konsum je Jahr", 1, w))
    npn = len(panels)
    pw = width / npn
    from .bootstrap import _q_names
    qn = list(_q_names(probs))   # seit 1.6.7 Namensregel von R (.q_names; bis 1.6.6 "%g" mit führender Null)
    data = {}
    out = ["<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%s\" height=\"%s\" viewBox=\"0 0 %s %s\" "
           "font-family=\"sans-serif\" font-size=\"12\">\n" % (_jl_str(width), _jl_str(height), _jl_str(width), _jl_str(height)),
           "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>\n"]
    k = len(probs)
    for pi_, (M, main, x0, wp) in enumerate(panels):
        Qr = np.column_stack([np.asarray(_wquantile(M[i, :], wp, probs), dtype=np.float64) for i in range(M.shape[0])])
        Q = Qr / 1000
        xs = list(range(x0, x0 + M.shape[0]))
        data["wealth" if x0 == 0 else "spending"] = pd.DataFrame(
            {"year": np.array(xs, dtype=np.int64), **{qn[i]: Qr[i, :].copy() for i in range(len(qn))}})
        if x0 == 0 and title is not None:
            data["wealth"].attrs["title"] = title
        fin = Q.ravel(order="F")
        fin = fin[np.isfinite(fin)]
        ylo, yhi = (0.0, 1.0) if fin.size == 0 else (float(fin.min()), float(fin.max()))
        if yhi == ylo:
            yhi = ylo + 1
        xlo, xhi = xs[0], max(xs[-1], xs[0] + 1)
        ox = pi_ * pw
        ml, mr, mt, mb = 60, 15, 35, 45
        aw, ah = pw - ml - mr, height - mt - mb

        def sx(v, ox=ox, xlo=xlo, xhi=xhi, aw=aw):
            return ox + ml + (v - xlo) / (xhi - xlo) * aw

        def sy(v, ylo=ylo, yhi=yhi, ah=ah):
            return mt + ah - (v - ylo) / (yhi - ylo) * ah
        out.append("<text x=\"%s\" y=\"20\" text-anchor=\"middle\" font-weight=\"bold\">%s</text>\n" % (_jl_str(ox + pw / 2), main))
        out.append("<rect x=\"%s\" y=\"%s\" width=\"%s\" height=\"%s\" fill=\"none\" stroke=\"black\"/>\n"
                   % (_jl_str(ox + ml), _jl_str(mt), _jl_str(aw), _jl_str(ah)))
        out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"middle\">Jahr</text>\n" % (_jl_str(ox + ml + aw / 2), _jl_str(height - 10)))
        # seit 1.6.5: Achsenmarken mit Zahlen (r_pretty) und y-Beschriftung wie R (bis 1.6.4 ohne)
        from .svg import r_pretty
        for tv in r_pretty(float(xlo), float(xhi)):
            if xlo <= tv <= xhi:
                out.append("<line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\" stroke=\"black\"/><text x=\"%.2f\" y=\"%.2f\" "
                           "text-anchor=\"middle\">%s</text>\n" % (sx(tv), mt + ah, sx(tv), mt + ah + 5, sx(tv), mt + ah + 18,
                                                                 r_sprintf("%g", float(tv))))
        for tv in r_pretty(ylo, yhi):
            if ylo <= tv <= yhi:
                out.append("<line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\" stroke=\"black\"/><text x=\"%.2f\" y=\"%.2f\" "
                           "text-anchor=\"end\" dominant-baseline=\"middle\">%s</text>\n"
                           % (ox + ml - 5, sy(tv), ox + ml, sy(tv), ox + ml - 8, sy(tv), r_sprintf("%g", float(tv))))
        out.append("<text x=\"%.2f\" y=\"%.2f\" text-anchor=\"middle\" transform=\"rotate(-90 %.2f %.2f)\">Tsd. "
                   "(%s)</text>\n" % (ox + 14, mt + ah / 2, ox + 14, mt + ah / 2, "nominal" if nom else "Startkaufkraft"))
        for i in range(k // 2):
            up = ["%.2f,%.2f" % (sx(xs[j]), sy(Q[i, j])) for j in range(len(xs)) if math.isfinite(Q[i, j])]
            dn = ["%.2f,%.2f" % (sx(xs[j]), sy(Q[k - 1 - i, j])) for j in reversed(range(len(xs))) if math.isfinite(Q[k - 1 - i, j])]
            out.append("<polygon fill=\"#2C6E9B\" fill-opacity=\"0.18\" stroke=\"none\" points=\"%s\"/>\n" % " ".join(up + dn))
        mid = -(-k // 2) - 1
        pts = ["%.2f,%.2f" % (sx(xs[j]), sy(Q[mid, j])) for j in range(len(xs)) if math.isfinite(Q[mid, j])]
        out.append("<polyline fill=\"none\" stroke=\"#2C6E9B\" stroke-width=\"2\" points=\"%s\"/>\n" % " ".join(pts))
    out.append("</svg>\n")
    return "".join(out), data


# ═══════════════════════════════════════════════════════════════════════════
# Laufzeitmodell
# ═══════════════════════════════════════════════════════════════════════════

class SimLevHorizon(RList):
    """Laufzeit der Entnahmephase (R-Klasse ``SimLevHorizon``)."""

    r_class = ("SimLevHorizon",)

    def format(self) -> str:
        # seit 1.6.5: mit seed = None Zufallszustand nach der Anzeige zurücksetzen (angezeigte Zahlen wie
        # bisher; bis 1.6.4 verbrauchte schon das Anzeigen Zufallszahlen)
        if self.get("seed") is None and self.get("type") != "fixed":
            from . import _lib
            _lib._global_check()
            old = bytes(_lib._G)
            try:
                d = _draw_horizon(self, 20000)
            finally:
                _lib._G[:] = old
        else:
            d = _draw_horizon(self, 20000)
        k = _wd_rv(11, d, (), 5)   # seit 1.6.7 im Kern (op 57 Art 11): Mittel, Median, 0,9-Quantil, Bereich
        return _sp("Laufzeit der Entnahmephase (%s): Mittel %.1f Jahre, Median %g, 90 %%-Quantil %g, Bereich %g bis %g",
                   self["type"], float(k[0]), float(k[1]), float(k[2]), float(k[3]), float(k[4]))


def _is_horizon(x) -> bool:
    return isinstance(x, SimLevHorizon) or "SimLevHorizon" in getattr(x, "r_class", ())


def withdrawal_horizon(type=("fixed", "uniform", "discrete", "normal", "triangular", "sample"), *, years=None,
                       prob=None, min=None, max=None, mean=None, sd=None, mode=None, seed=1):  # noqa: A002
    """Laufzeit der Entnahmephase nach eigenen Annahmen.

    Beschreibt, wie lange die Entnahmephase dauern soll - fest oder als Verteilung nach eigenen Vorgaben. Jeder
    Pfad von ``withdrawal_simulation()`` erhält eine eigene Laufzeit, gezogen mit festem Startwert (gleiche
    Laufzeiten bei wiederholten Aufrufen; mit ``seed = None`` je Aufruf andere, außer innerhalb von
    ``withdrawal_max_rate()``).

    Args:
        type: Verteilung: ``"fixed"`` (Standard), ``"uniform"``, ``"discrete"``, ``"normal"``, ``"triangular"``
            oder ``"sample"`` (siehe oben). Fehlende Pflichtparameter führen zu einem Fehler.
        years: Laufzeit(en) in Jahren: feste Laufzeit (``fixed``), mögliche Laufzeiten (``discrete``) bzw.
            Stichprobe (``sample``). Bei ``discrete`` und ``sample`` ist auch ein einzelner Wert erlaubt (dann
            immer diese Laufzeit).
            Seit 1.6.4 ganze Zahlen von 1 bis 100 (vorher wurden gebrochene Laufzeiten abgeschnitten).
        prob: ``discrete``: Wahrscheinlichkeiten je Eintrag von ``years`` (gleiche Länge, >= 0, Summe > 0; werden
            normiert).
        min, max: Untere und obere Grenze in Jahren (``uniform``, ``normal``, ``triangular``); ``min <= max``.
            Seit 1.6.4 ganze Zahlen von 1 bis 100.
        mean, sd: ``normal``: Mittelwert und Standardabweichung in Jahren.
        mode: ``triangular``: häufigster Wert in Jahren.
        seed: Startwert für die Ziehung der Laufzeiten (Standard 1; ganze Zahl mit |seed| < 2^53); der
            Zufallszustand von SimLev bleibt dann unverändert. ``None`` = bei jeder Ziehung wird genau einmal ein
            Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), jede Ziehung ist
            anders; ``withdrawal_max_rate()`` löst ``None`` einmal auf und nutzt in allen Suchschritten dieselben
            Laufzeiten. ``numpy.random.seed()`` wirkt nicht.

    Returns:
        Objekt der Klasse ``SimLevHorizon`` (Liste mit ``type``, ``seed`` und den benötigten Parametern) zur
        Übergabe an das Argument ``horizon`` von ``withdrawal_simulation()`` bzw. ``withdrawal_max_rate()``.
        Ausgabe mit ``print()`` (siehe SimLevWithdrawal-methods).

    Details:
        - fixed: ``years``: feste Laufzeit.
        - uniform: ``min``, ``max``: ganzzahlig gleichverteilt.
        - discrete: ``years``, ``prob``: eigene Wahrscheinlichkeiten je Laufzeit, z. B. ``years = [25, 30, 35,
          40], prob = [.3, .4, .2, .1]``.
        - normal: ``mean``, ``sd``, ``min``, ``max``: gerundet und auf ``[min, max]`` begrenzt.
        - triangular: ``min``, ``mode``, ``max`` mit ``min <= mode <= max``.
        - sample: ``years``: eigene Stichprobe von Laufzeiten, aus der mit Zurücklegen gezogen wird.

        Gezogene Laufzeiten sind ganze Jahre (bei ``normal`` und ``triangular`` gerundet) und sind
        mindestens 1 Jahr. Laufzeiten über der Pfadlänge kürzt ``withdrawal_simulation()`` mit Warnung. Die
        Laufzeit-Parameter ``years``, ``min``, ``max``, ``mean`` und ``mode`` müssen > 0 sein (sonst Fehler); seit
        1.6.4 sind ``years``, ``min`` und ``max`` ganze Zahlen von 1 bis 100 (vorher abgeschnitten).

    Beispiel::

        import numpy as np, simlev
        h = simlev.withdrawal_horizon(type="discrete", years=[25, 30, 35, 40], prob=[0.3, 0.4, 0.2, 0.1])
        R = np.exp(np.random.default_rng(1).normal(0.05, 0.15, (40, 500)))
        print(simlev.withdrawal_simulation(R, rule=simlev.withdrawal_rule(type="constant", rate=4), inflation=2, horizon=h))
    """
    type = _e3_choice(type, ("fixed", "uniform", "discrete", "normal", "triangular", "sample"),  # noqa: A001
                      "withdrawal_horizon", "type")
    min, max, mean, sd, mode, seed = (chk_scalar(v) for v in (min, max, mean, sd, mode, seed))   # noqa: A001
    if type == "fixed":
        years = chk_scalar(years)                        # Länge 1 wie Einzelwert
    need = {"fixed": ["years"], "uniform": ["min", "max"], "discrete": ["years", "prob"],
            "normal": ["mean", "sd", "min", "max"], "triangular": ["min", "mode", "max"], "sample": ["years"]}[type]
    given = {"years": years, "prob": prob, "min": min, "max": max, "mean": mean, "sd": sd, "mode": mode}
    miss = [k for k in need if given[k] is None]
    if miss:
        _stop(chk_msg("m.withdrawal_horizon", type, ", ".join(miss)))
    # seit 1.6.5: Argumente, die der Typ nicht nutzt, mit Warnung und ohne Prüfung
    unused = [k for k, v in given.items() if v is not None and k not in need]
    if unused:
        _warn(chk_msg("b1.hz_unbenutzt", "withdrawal_horizon('%s')" % type, ", ".join(unused), type))
    for k in need:
        v = given[k]
        multi = k == "prob" or (k == "years" and type in ("discrete", "sample"))
        a = _num_vec(v)
        if a is None or not a.size or (~np.isfinite(a)).any() or (not multi and a.size != 1):
            chk_stop("e2.zahlen_endlich" if multi else "zahl", "withdrawal_horizon('%s')" % type, k)
    for k in [k for k in need if k in ("years", "min", "max", "mean", "mode")]:
        if (_num_vec(given[k]) <= 0).any():
            chk_stop("ut2.laufzeit_pos", "withdrawal_horizon('%s')" % type, k)
    # seit 1.6.4: Laufzeiten in ganzen Jahren (bis 1.6.3 still abgeschnitten) und höchstens 100 Jahre
    fnt = "withdrawal_horizon('%s')" % type
    for k in [k for k in need if k in ("years", "min", "max")]:
        if k == "years" and type in ("discrete", "sample"):
            chk_intvec(_num_vec(given[k]), fnt, k)
        else:
            chk_int1(given[k], fnt, k)
        chk_max(_num_vec(given[k]), SL_MAX_JAHRE, fnt, k)
    if type == "discrete":
        yv, pv = _num_vec(years), _num_vec(prob)
        if len(yv) != len(pv) or (pv < 0).any() or r_sum(pv) <= 0:
            _stop(chk_msg("b1.m_withdrawal_horizon"))
    if "min" in need and "max" in need and min > max:
        chk_stop("rs.min_max", fnt)
    if type == "normal" and (mean < min or mean > max):
        _warn(chk_msg("b1.hz_mean", fnt))   # seit 1.6.5
    if type == "triangular" and (mode < min or mode > max):
        chk_stop("ut2.mode", "withdrawal_horizon('triangular')")
    if type == "normal" and sd < 0:
        chk_stop("ut2.sd", "withdrawal_horizon('normal')")
    if seed is not None:
        _sl.check_seed(seed, "withdrawal_horizon")                            # ganze Zahl, |seed| < 2^53
    return SimLevHorizon([("type", type), ("seed", seed)] + [(k, given[k]) for k in need])


def _seq_from_to(a, b):
    """``seq(a, b)`` (Schritt 1; seit 1.6.7 C-Kern ``sl_r_seq_colon`` über ``stats.seq_colon``)."""
    from ._r.stats import seq_colon
    return seq_colon(a, b)


@_quiet
def _draw_horizon(h, n):
    """Laufzeiten ziehen (R: ``.draw_horizon``); ganzzahlig, mindestens 1."""
    n = int(n)
    # seit 1.6.7 im Kern (core/slc_wd.cpp, sl_wd_draw_horizon); Hauptstrom aus h["seed"], "fixed" zieht nicht
    t = h["type"]
    ty = ("fixed", "uniform", "discrete", "normal", "triangular", "sample").index(t)

    def g(k):
        v = h.get(k) if isinstance(h, Mapping) else None
        return 0.0 if v is None else float(np.ravel(v)[0])
    par = np.array([g("min"), g("max"), g("mean") if t == "normal" else g("mode"), g("sd")], dtype=np.float64)
    yv = h.get("years") if isinstance(h, Mapping) else None
    vals = np.ascontiguousarray(np.atleast_1d(np.asarray([] if yv is None else yv, dtype=np.float64)))
    prob = np.ascontiguousarray(np.atleast_1d(np.asarray(h["prob"], dtype=np.float64))) if t == "discrete" else None
    out = np.empty(n, dtype=np.int32)
    if t == "fixed":
        _ext.slc_wd_draw_horizon(None, ty, par, vals, None, out)
    else:
        rs = _sl.main_stream(h.get("seed") if isinstance(h, Mapping) else None, "withdrawal_horizon")
        _ext.slc_wd_draw_horizon(rs.state, ty, par, vals, prob, out)
    return out.astype(np.int64)


# plot.SimLevWithdrawal (SVG, ``SimLevPlot``) wie Julias ``_plot_method(_plot_wd, "SimLevWithdrawal")``
from .svg import _plot_method  # noqa: E402

SimLevWithdrawal.plot = _plot_method(_plot_wd, "SimLevWithdrawal")

# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._r.base import quiet_fp  # noqa: E402

quiet_fp(globals(), list(__all__) + ["_anniv_ends", "_annual_real", "_draw_horizon", "_period_ends", "_wd_fee_set", "_wd_held", "_wd_lots", "_wd_param_vector", "_wd_ppy"])

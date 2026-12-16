"""Abhängigkeiten, Tail-Risiko und Drittvariablen (Gegenstück zu ``r/R/reg_dependence.R``).

- :func:`regime_subset`        Zeilen eines Regimes für Stress-Bootstraps

Diese Datei enthält:
  _e4_isna()
  _E4_TRUE
  _E4_FALSE
  _e4_cond()
  _rmax()
  _cut_n()
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from ._ipr_pruefen import env_from_caller
from ._kon_data_prep import _to_date
from ._gnu_util import _stats

__all__ = ["regime_subset"]


# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# _ipr_pruefen.py, Bausteine e4.* der Tabelle eingabe). Gegenstücke in abh_dependence.R und reg_dependence.jl.
# ═════════════════════════════════════════════════════════════════════════════

from ._ipr_pruefen import (chk_bool1, chk_choice, chk_cols, chk_col_nofactor, chk_df, chk_fmt, chk_int1,  # noqa: E402
                       chk_is_factor, chk_max, chk_msg, chk_name1, chk_nofactor, chk_num1, chk_scalar, chk_stop,
                       SL_MAX_N)

def _e4_isna(v):
    from ._sim_base import _isna
    return _isna(v)


_E4_TRUE = ("T", "TRUE", "true", "True")
_E4_FALSE = ("F", "FALSE", "false", "False")


def _e4_cond(cond, fn):
    """Bedingung als Wahrheitswerte wie R ``as.logical`` (Text ``"TRUE"``/``"FALSE"`` usw., Zahlen ungleich 0 = wahr,
    anderer Text NA), NA = False (mildere Regel); Kategorie, Datum, Matrix
    und andere Objekte sind ein Fehler (R ``.e4_cond``). Ergebnis: bool-Feld."""
    if chk_is_factor(cond):
        chk_stop("e4.bedingung", fn)
    if isinstance(cond, (pd.Series, pd.Index)):
        if isinstance(cond.dtype, pd.CategoricalDtype) or pd.api.types.is_datetime64_any_dtype(cond.dtype):
            chk_stop("e4.bedingung", fn)
        if isinstance(cond.dtype, np.dtype) and cond.dtype.kind in "biuf":
            cond = cond.to_numpy()                             # seit 1.6.4 ohne object, Regel wie unten
        else:
            cond = cond.to_numpy(dtype=object)
    if isinstance(cond, (bool, np.bool_)) or _e4_numscalar(cond) or cond is None or cond is pd.NA:
        cond = [cond]
    if isinstance(cond, np.ndarray) and cond.ndim == 1 and cond.dtype.kind in "biuf":
        # seit 1.6.4 für Wahrheitswert- und Zahlenfelder ohne Umweg über object: dieselbe Regel wie unten
        # (NA/NaN = False, Zahl ungleich 0 = True)
        if cond.dtype.kind == "b":
            return cond.astype(bool, copy=True)
        if cond.dtype.kind == "f":
            return ~np.isnan(cond) & (cond != 0)
        return cond != 0
    try:
        ca = np.asarray(cond, dtype=object)
    except (TypeError, ValueError):
        chk_stop("e4.bedingung", fn)
    if ca.ndim != 1:
        chk_stop("e4.bedingung", fn)
    out = np.zeros(ca.size, dtype=bool)
    for i, v in enumerate(ca):
        if _e4_isna(v):
            continue
        if isinstance(v, (bool, np.bool_)):
            out[i] = bool(v)
        elif _e4_numscalar(v):
            out[i] = float(v) != 0.0
        elif isinstance(v, str):
            if v not in _E4_TRUE and v not in _E4_FALSE:
                chk_stop("e4.bedingung_text", fn)              # nicht lesbarer Text ist ein Fehler
            out[i] = v in _E4_TRUE
        else:
            chk_stop("e4.bedingung", fn)
    return out


def _rmax(*xs):
    """R ``max()``: NA/NaN pflanzt sich fort (NA vor NaN); sonst das erste größte Element (seit 1.7.0 im Kern,
    op 58 Art 13)."""
    return float(_dep_rv(13, _rvals(xs), [1], 1)[0])


def _cut_n(x, k):
    """``cut(x, k, labels = FALSE)`` mit einer Intervallanzahl ``k`` (Codes 1..k, 0 = NA; seit 1.7.0 C-Kern
    ``sl_r_cut_n`` über ``stats.cut``)."""
    code = np.atleast_1d(np.asarray(_stats().cut(np.asarray(x, dtype=np.float64), k, labels=False), dtype=np.float64))
    return np.where(np.isnan(code), 0, code).astype(np.int64)


@env_from_caller
def regime_subset(data, condition, *, min_run=1, env=None):
    """Zeilen eines Regimes für Stress-Bootstraps.

    Wählt die Zeilen aus, in denen ``condition`` gilt (z. B. hohe Inflation), und verwirft zu kurze Episoden. Mit
    Rendite-Eingabe (``bootstrap_config(input = "returns")``) lässt sich das Ergebnis direkt an ``bootstrap()``
    oder ``bootstrap_study()`` übergeben: Die Pfade bestehen dann nur aus Blöcken dieses Regimes (inklusive der
    mitgezogenen Zusatzreihen wie Zinsen). Die Episoden werden ohne Trennung aneinandergehängt; Bootstrap-Blöcke
    können daher über Episodengrenzen hinwegreichen. Seit 1.7.0 werten Funktionen mit Kurs-Eingabe das Attribut
    ``episodes`` aus: Renditen über eine Nahtstelle zwischen zwei Episoden (aus zwei weit auseinanderliegenden Kursen)
    entfallen, mit Hinweis (``bootstrap()`` und ``bootstrap_study()`` mit ``bootstrap_config(input = "prices")``,
    ``dependence_analysis()``, ``tail_regression()``, ``tail_covar()``, ``regime_hmm()``, die Szenario- und
    Optimierungsfunktionen auf Kursen, ``portfolio_returns()``, ``bootstrap_pooled()``). Das Attribut gilt nur,
    solange es zur Tabelle passt (Summe der Längen = Zeilen).

    Args:
        data: DataFrame, eine Zeile je Beobachtung (für ``bootstrap()`` typischerweise Tage mit Brutto-Renditen
            wie 1.002 und Zusatzreihen). Eine Spalte ``date`` ist optional.
        condition: Logischer Vektor der Länge ``nrow(data)`` (NA = False) oder Ausdruck als Zeichenkette, der in
            ``data`` ausgewertet wird, z. B. ``"inflation >= 4"``.
            Seit 1.6.4 in allen Sprachen wie R as.logical gelesen (NA = FALSE); nicht lesbarer Text, Faktor, Datum, Liste oder Matrix sind ein Fehler; auch das Ergebnis des Ausdrucks.
            Seit 1.6.4 gelten Texte in R, Python und Julia gleich im gemeinsamen Umfang der Regeltexte von
            ``tactical_rules()`` (bis 1.6.3 in R jeder R-Ausdruck); ``condition`` kann auch eine Funktion von ``data``
            sein (Ergebnis wie oben).
        min_run: Mindestlänge einer Episode in Zeilen (ganze Zahl, Standard 1); kürzere zusammenhängende
            Abschnitte werden verworfen.
            Hinweis: ``min_run`` zählt Zeilen der Daten, bei Kalendertagsdaten also Kalendertage.
        env: Mapping für freie Variablen und Funktionen in ``condition`` (Voreinstellung: Namensraum des
            Aufrufers).

    Returns:
        Teilmenge von ``data`` (Zeilen der behaltenen Episoden in ursprünglicher Reihenfolge) mit Attribut
        ``episodes``: DataFrame mit ``start``, ``end`` (Zeilennummern in ``data``), ``length`` (Zeilen) und, falls
        ``data`` eine Spalte ``date`` hat, ``start_date``, ``end_date``. Fehler, wenn keine Episode die Bedingung
        erfüllt.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        d = pd.DataFrame({"r": 1 + rng.normal(0, 0.01, 100), "infl": [1] * 40 + [5] * 30 + [1] * 30})
        s = simlev.regime_subset(d, "infl >= 4", min_run=10)
        print(len(s))
    """
    fn = "regime_subset"                                       # seit 1.6.4
    chk_df(data, fn, "data")
    # seit 1.6.5: Textvektor auch mit fehlenden Werten (alle übrigen Elemente Text) wie in R
    cl = (condition.tolist() if hasattr(condition, "tolist") else list(condition)) \
        if isinstance(condition, (list, tuple, np.ndarray, pd.Series)) else []
    if cl and any(isinstance(v, str) for v in cl) and all(isinstance(v, str) or _e4_isna(v) for v in cl):
        if len(condition) != 1:
            chk_stop("e4.bedingung", fn)
        condition = chk_scalar(condition)
    min_run = _e4_count(min_run, fn, "min_run")
    if isinstance(condition, str) and not condition.strip():
        chk_stop("e4.bedingung", fn)                           # leerer Ausdruck: in R Ergebnis NULL
    if isinstance(condition, str) or callable(condition):
        cond = _eval_condition(condition, data, env, fn=fn)
    else:
        cond = condition
    if hasattr(cond, "values") and not isinstance(cond, (pd.Series, pd.Index, np.ndarray, dict)):
        cond = getattr(cond, "values")                          # RVector des Auswerters
    c = _e4_cond(cond, fn)
    if c.size != len(data):
        chk_stop("c.m_regime_subset")
    # Läufe von TRUE mit mindestens min_run Zeilen im Kern (seit 1.7.0, op 58 Art 7; bis 1.6.6 rle hier)
    nc = c.size
    ro = _dep_rv(7, c.astype(np.float64), [min_run], 1 + 3 * nc)
    m = int(ro[0])
    if m == 0:
        chk_stop("c.m_regime_subset_2")
    starts = ro[1:1 + m].astype(np.int64)
    ends = ro[1 + nc:1 + nc + m].astype(np.int64)
    lens = ro[1 + 2 * nc:1 + 2 * nc + m].astype(np.int64)
    rows = np.concatenate([np.arange(s - 1, e) for s, e in zip(starts, ends)])
    out = data.iloc[rows].copy()
    ep = pd.DataFrame({"start": starts, "end": ends, "length": lens})
    if "date" in data.columns:
        d = _to_date(data["date"], "regime_subset: data$date")
        ep["start_date"] = d[ep["start"].to_numpy() - 1]
        ep["end_date"] = d[ep["end"].to_numpy() - 1]
    out.attrs["episodes"] = ep
    return out


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["regime_subset"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._abh_dependence import _e4_count, _dep_rv  # noqa: E402
from ._gnu_dependence import _eval_condition  # noqa: E402
from ._ind_dependence import _rvals  # noqa: E402
from ._kon_dependence import _e4_numscalar  # noqa: E402

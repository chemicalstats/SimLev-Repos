"""Bootstrap-Pfade für Indizes, Hebelprodukte und Signale (Gegenstück zu ``r/R/ent_bootstrap.R``).

Diese Datei enthält: _stop(), _sp(), _num_vec(), _num1(), _get(), _r_round0(), _weighted_mean(), _strip1(),
  _is_study(), _keep_count(), _wquantile(), _q_names(), _check_probs().
"""
from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.rlist import RList
from ._ipr_pruefen import chk_scalar, chk_stop
from ._dsh_signals_core import research_vec as _rv   # seit 1.7.0: Hilfsrechnungen im Kern (ops 31–34, 42)
from ._r.rformat import _is_num

from ._boo_util import _quiet


def _stop(text):
    raise ValueError(str(text))


def _sp(fmt, *args) -> str:
    """R-``sprintf`` (Skalar)."""
    return _fmt.sprintf(fmt, *args)


def _num_vec(x):
    """Numerischer Vektor (float-Array) oder ``None``, wenn nicht numerisch."""
    if x is None:
        return None
    if isinstance(x, (bool, np.bool_, str)):
        return None
    if _is_num(x):
        return np.array([float(x)])
    if isinstance(x, pd.Series):
        x = x.to_numpy()
    if isinstance(x, (list, tuple)):
        if any(isinstance(v, (str, bool, np.bool_)) for v in x):
            return None
        try:
            return np.asarray(x, dtype=np.float64).ravel()
        except (TypeError, ValueError):
            return None
    if isinstance(x, np.ndarray):
        if x.dtype.kind in "iuf":
            return x.astype(np.float64).ravel()
        return None
    return None


def _num1(v) -> bool:
    """``is.numeric(v) && length(v) == 1L && is.finite(v)``."""
    a = _num_vec(v)
    return a is not None and a.size == 1 and math.isfinite(a[0])


def _get(x, name, default=None):
    """``x$name`` für dict-artige Objekte, Attribut-Objekte und ``None``."""
    if x is None:
        return default
    if isinstance(x, Mapping):
        v = x.get(name, default)
        return default if v is None else v
    try:
        v = x[name]
        return default if v is None else v
    except (KeyError, TypeError, IndexError, AttributeError):
        pass
    v = getattr(x, name, default)
    return default if v is None else v


def _r_round0(x: float) -> float:
    return float(_fmt.r_round(float(x), 0))


def _weighted_mean(x, w, na_rm=False) -> float:
    """``stats::weighted.mean(x, w, na.rm)`` (Standardmethode)."""
    x = np.asarray(x, dtype=np.float64).ravel()
    w = np.asarray(w, dtype=np.float64).ravel()
    if len(w) != len(x):
        _stop("'x' and 'w' must have the same length")
    # seit 1.7.0 im Kern (research_vec op 34)
    return float(_rv(34, np.concatenate([x, w]), [len(x), 1.0 if na_rm else 0.0], 1)[0])


def _strip1(s: str) -> str:
    return s[:-1] if s.endswith("\n") else s


def _is_study(x) -> bool:
    return isinstance(x, SimLevBootstrapStudy) or (
        isinstance(x, RList) and "SimLevBootstrapStudy" in getattr(x, "r_class", ()))


def _keep_count(x, n, who):
    """Anzahl behaltener Pfade aus ``keep_paths`` (R: ``.keep_count``).

    ``True`` = alle Pfade, ``False`` oder 0 = keine, ganze Zahl k >= 1 = die ersten k Pfade (k > n: still alle).
    Logisch wird vor der Ganzzahl geprüft (``True`` ist in Python eine Ganzzahl). Fehler bei NA, Text, Vektor,
    negativen oder nicht ganzen Zahlen. Ergebnis: Anzahl in ``0..n`` (float; ``n`` darf ``inf`` sein).
    """
    x = chk_scalar(x)   # Länge 1 wie Einzelwert
    if isinstance(x, (bool, np.bool_)):
        return float(n) if x else 0.0
    ok = isinstance(x, (int, float, np.integer, np.floating)) and math.isfinite(float(x)) and float(x) >= 0 and \
        float(x) == _r_round0(float(x))
    if not ok:
        chk_stop("ut2.keep_paths", who)   # seit 1.6.4 aus der Tabelle
    return min(float(x), float(n))


@_quiet
def _wquantile(x, w, probs):
    """Gewichtete Quantile (gewichteter Typ 7, Akinshin 2023), R: ``.wquantile``; seit 1.7.0 im Kern (research_vec op 32,
    mit R's Regeln für Gewichte anderer Länge)."""
    x = np.atleast_1d(np.asarray(x, dtype=np.float64)).ravel()
    w = np.atleast_1d(np.asarray(w, dtype=np.float64)).ravel()
    probs = np.atleast_1d(np.asarray(probs, dtype=np.float64)).ravel()
    npr = probs.size
    r = _rv(32, np.concatenate([x, w, probs]), [x.size, w.size, npr], npr + 2)
    _wq_meldung(int(r[npr]), int(r[npr + 1]))
    return r[:npr].copy()


@_quiet
def _q_names(probs):
    """Spaltennamen der Quantile (seit 1.6.5; R ``.q_names``): ganze Prozente "q05", sonst mit so vielen
    Nachkommastellen wie nötig ("q02.5"); bis 1.6.4 gerundet ("q02", doppelte Namen)."""
    out = []
    for p0 in probs:
        p = 100 * float(p0)
        if abs(p - _r_round0(p)) < 1e-8:
            out.append("q%02d" % int(_r_round0(p)))
            continue
        d = 1
        while d < 8 and abs(p - round(p, d)) >= 1e-8:
            d += 1
        out.append("q%0*.*f" % (d + 3, d, p))
    return out


def _check_probs(probs, fn):
    """probs der Zusammenfassungen (seit 1.6.5; R ``.check_probs``): Zahlen von 0 bis 1 ohne NA, doppelte
    einmal."""
    vals = list(np.asarray(probs, dtype=object).ravel()) if isinstance(probs, (list, tuple, np.ndarray, pd.Series)) \
        else [probs]
    ok = len(vals) > 0
    for v in vals:
        if (isinstance(v, (bool, np.bool_)) or not isinstance(v, (int, float, np.integer, np.floating))
                or math.isnan(float(v)) or not 0 <= float(v) <= 1):
            ok = False
    if not ok:
        chk_stop("b1.probs", fn)
    out = []
    for v in vals:
        if float(v) not in out:
            out.append(float(v))
    return np.array(out, dtype=np.float64)


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["_wquantile"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._stu_bootstrap import SimLevBootstrapStudy, _wq_meldung  # noqa: E402

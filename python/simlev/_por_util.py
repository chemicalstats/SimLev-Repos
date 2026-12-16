"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Nur Standardbibliothek, numpy, pandas und :mod:`simlev._r` (keine Paketmodule: keine Importzyklen). Seit 1.6.1
eine Fassung von ``match.arg`` (``_match_arg``, Prüfungen und Meldungen wie R; bis 1.6.0 zwei Fassungen) und von
``which.max``/``which.min``.
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from typing import Any, Iterable

import numpy as np

from . import _ext as _cext
from ._r.rnum import r_colmeans


def _na(x: Any) -> bool:
    """NA einer Zahl in einem Ergebnis: ``None`` oder NaN (seit 1.6.4 eine Fassung für die damaligen Dateien result, optimize und dashboard;
    anders als ``_sim_base._isna`` ohne ``pd.NA``/``NaT``)."""
    return x is None or (isinstance(x, (float, np.floating)) and math.isnan(x))


def _kal_hold(n, rows, M):
    """Werte der Zeilen von M (mr x nc) an den Entscheidungszeilen ``rows`` bis zur nächsten halten (n x nc)."""
    M = np.asarray(M, dtype=np.float64)
    mr, nc = M.shape
    out = np.empty((nc, int(n)))
    _cext.slc_kal_hold(int(n), _f64(rows), mr, np.ascontiguousarray(M.T), out)
    return np.ascontiguousarray(out.T)


def _colmeans(X):
    """``colMeans`` über den Kern (long-double-Summe / n wie R); bei 0 Zeilen +NaN je Spalte (R und ``r_colmeans``:
    −NaN, Teil B M-U3; unverändert). Seit 1.6.3 eine Fassung für dependence, overfitting und tactical."""
    X = np.asarray(X, dtype=np.float64)
    if X.shape[0] == 0:
        return np.full(X.shape[1], math.nan)
    return r_colmeans(X)


def _pmatch(value: str, choices: tuple) -> int | None:
    """``pmatch(value, choices)`` für eine Zeichenkette: Index der genauen bzw. eindeutigen Teilübereinstimmung."""
    if value in choices:
        return choices.index(value)
    if not value:
        return None
    hits = [i for i, c in enumerate(choices) if c.startswith(value)]
    return hits[0] if len(hits) == 1 else None


def _match_arg(arg: Any, choices: Iterable[str], argname: str | None = None, fn: str | None = None) -> str:
    """R's ``match.arg(arg, choices)`` (R 4.3.3, ``base/R/match.R``): ``None`` oder der vollständige Auswahlvektor
    ergeben die erste Wahl, eindeutige Präfixe werden ergänzt; Prüfungen und Meldungen wortgleich zu R.
    Seit 1.6.1 die einzige Fassung (bis 1.6.0 daneben eine zweite aus ``data_prep`` ohne R's Meldungen bei einer
    Wahl, leerem oder nicht textförmigem Vektor). Seit 1.7.0 mit ``fn`` (Funktion) und ``argname``: jede Ablehnung
    mit der Paketmeldung ``auswahl`` (R ``.sl_arg``); ohne ``fn`` die Meldungen von R's ``match.arg``.
    """
    choices = tuple(choices)
    if fn is not None:
        try:
            return _match_arg(arg, choices)
        except ValueError:
            from ._ipr_pruefen import chk_stop
            chk_stop("auswahl", fn, argname, ", ".join('"%s"' % c for c in choices))
    if arg is None:
        return choices[0]
    if isinstance(arg, (list, tuple, np.ndarray)):
        vals = list(arg)
        if not all(isinstance(v, str) for v in vals):
            raise ValueError("'arg' must be NULL or a character vector")
        if tuple(vals) == choices:
            return choices[0]
        if len(vals) > 1:
            raise ValueError("'arg' must be of length 1")
        arg = vals[0] if vals else ""
    if not isinstance(arg, str):
        raise ValueError("'arg' must be NULL or a character vector")
    i = _pmatch(arg, choices)
    if i is None:
        chs = [c for c in dict.fromkeys(choices) if c]
        raise ValueError(("'arg' should be %s" if len(chs) == 1 else "'arg' should be one of %s")
                         % ", ".join("\u201c%s\u201d" % c for c in chs))
    return choices[i]


def _which_min(v, empty=None):
    """R's ``which.min`` (0-basiert) wie :func:`_which_max`."""
    k = int(_da_rv(8, v, [0], 1)[0])
    return empty if k == 0 else k - 1


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._aus_util import _da_rv  # noqa: E402
from ._kon_util import _f64

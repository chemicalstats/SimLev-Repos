"""Hüllen der C-Bibliothek slc (SimLev core) für lineare Algebra und Glättung, Teilmodul.

Diese Datei enthält:
  bw_silverman()  Bandbreite nach Silvermans Faustregel (wie bw.nrd0).
  kde()  density(x): Gauß-Kern, n Gitterpunkte von min(x) - cut bw bis max(x) + cut bw.
Hüllen im Modul simlev._ext: src/_ext_gmo.cpp (slc_kde, slc_kde_bw, gmo_kde_range); Rechnung in slc_gla_linalg.h,
  slc_gmo_kde.cpp und slk_gmo_research.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import numpy as np

from . import _ext

__all__ = ["bw_silverman", "kde"]


# ── Kerndichte ─────────────────────────────────────────────────────────────

def bw_silverman(x):
    """Bandbreite nach Silvermans Faustregel (wie bw.nrd0)."""
    return _ext.slc_kde_bw(_vec(x))


def kde(x, bw=None, n=512, from_=None, to=None, cut=3, weights=None):
    """density(x): Gauß-Kern, n Gitterpunkte von min(x) - cut bw bis max(x) + cut bw."""
    xv = _vec(x)
    if bw is None:
        bw = bw_silverman(xv)
    # Bereich min(x) - cut bw bis max(x) + cut bw, ohne Werte oder mit nicht endlichem Wert 0 bis 1 (dann meldet der
    # Kern den Fehler); seit 1.7.0 im Kern (gmo_kde_range)
    if from_ is None or to is None:
        ft = np.empty(2)
        _ext.gmo_kde_range(np.ascontiguousarray(np.asarray(xv, dtype=np.float64).ravel()), float(cut), float(bw), ft)
        if from_ is None:
            from_ = float(ft[0])
        if to is None:
            to = float(ft[1])
    n = int(n)
    if n < 2:
        raise ValueError("density: mindestens 2 Gitterpunkte")
    wv = None if weights is None else _vec(weights)
    if wv is not None and wv.size != xv.size:
        # seit 1.6.4 eine Meldung für alle drei Sprachen (bis dahin TypeError „interner Fehler“ aus C)
        from ._ipr_pruefen import chk_stop
        chk_stop("ut4.kde_weights", "density")
    gx, gy = np.empty(n), np.empty(n)
    _ext.slc_kde(xv, wv, float(bw), float(from_), float(to), gx, gy)
    return {"x": gx, "y": gy, "bw": float(bw), "n": xv.size}


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gla_lib_linalg import _vec  # noqa: E402

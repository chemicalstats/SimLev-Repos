"""Interne Hilfen, die mehrere Module teilen (seit 1.5.2; vorher je Modul eine Kopie oder Weiterleitung).

Diese Datei enthält:
  _warnungen_ausgeben()
  _kal_period_last()  Letzte Zeile je Periode (1-basiert, int64); ``"day"``: alle Zeilen.
  _is_strategy()  Ist ``s`` eine :class:`simlev.Strategy` (``create_strategy()``)?
  _fmt_vec()  ``sprintf(f, v)`` als object-Feld (auch für eine Zahl).
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_kal_period_last); Rechnung in slc_gka_kal.cpp (src/core/,
  Kopien von core/).
"""
from __future__ import annotations

from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from . import _ext as _cext
from ._r import fmt as _fmt


def _warnungen_ausgeben(ws):
    """Gesammelte Warnungen der Einheiten (seit 1.7.0; R ``.warnungen_ausgeben``): jeder Text einmal in der Reihenfolge
    des ersten Auftretens, bei mehr als einem Auftreten mit der Anzahl (:class:`simlev.SimLevWarning`); Ergebnis die
    Tabelle für das Attribut ``warnings`` (Spalten ``warning``, ``count``) oder ``None`` ohne Warnung."""
    from ._ipr_pruefen import chk_msg
    zahl = {}
    for w in ws:
        for t in w or ():
            zahl[t] = zahl.get(t, 0) + 1
    if not zahl:
        return None
    for t, k in zahl.items():
        _sw.warn(chk_msg("bs.mehrfach", t, k) if k > 1 else t, stacklevel=3)
    return pd.DataFrame({"warning": list(zahl.keys()), "count": np.array(list(zahl.values()), dtype=np.int64)})


def _kal_period_last(day, unit):
    """Letzte Zeile je Periode (1-basiert, int64); ``"day"``: alle Zeilen."""
    d = _f64(day)
    idx = np.empty(d.size, dtype=np.int64)
    m = _cext.slc_kal_period_last(d, _KAL_EINHEIT[unit], idx)
    return idx[:m]


def _is_strategy(s) -> bool:
    """Ist ``s`` eine :class:`simlev.Strategy` (``create_strategy()``)?"""
    from ._sim_config import Strategy
    return isinstance(s, Strategy)


def _fmt_vec(f, v):
    """``sprintf(f, v)`` als object-Feld (auch für eine Zahl)."""
    out = _fmt.sprintf(f, np.asarray(v, dtype=np.float64))
    if isinstance(out, str):
        out = np.array([out], dtype=object)
    return np.asarray(out, dtype=object)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_util import _KAL_EINHEIT  # noqa: E402
from ._gnu_util import _f64  # noqa: E402

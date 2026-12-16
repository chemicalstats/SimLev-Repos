"""Grundfunktionen der Engine, Teilmodul.

Diese Datei enthält:
  _to_frame()
"""
from __future__ import annotations

from typing import Any

import pandas as pd

from ._ipr_pruefen import chk_msg   # seit 1.6.6

from ._sim_base import _Frame


def _to_frame(data: Any) -> _Frame:
    if isinstance(data, _Frame):   # schon normalisiert (Fonds-Wrapper, innere Rechnung)
        return data.copy()
    if isinstance(data, pd.DataFrame):
        names = [str(c) for c in data.columns]
        if len(set(names)) != len(names):
            dup = [nm for i, nm in enumerate(names) if nm in names[:i]][0]
            _stop(chk_msg("a.m_sim_check_inputs_5", dup))
        cols, kinds = {}, {}
        for nm, (_, v) in zip(names, data.items()):   # items(): dieselben Spalten wie iloc[:, j], ohne Indexer
            k, a = _column(v)
            cols[nm], kinds[nm] = a, k
        return _Frame(names, cols, kinds, data.attrs.get("filled") if hasattr(data, "attrs") else None)
    names = [str(k) for k in data.keys()]
    cols, kinds = {}, {}
    for k, nm in zip(data.keys(), names):
        kk, a = _column(data[k])
        cols[nm], kinds[nm] = a, kk
    lens = {len(a) for a in cols.values()}
    if len(lens) > 1:
        _stop(chk_msg("a.m_to_frame"))
    return _Frame(names, cols, kinds, getattr(data, "attrs", {}).get("filled") if hasattr(data, "attrs") else None)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_sim_base import _column  # noqa: E402
from ._sim_base import _stop  # noqa: E402

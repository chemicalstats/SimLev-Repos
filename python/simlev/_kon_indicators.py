"""Indikatorbibliothek, Teilmodul.

Diese Datei enthält:
  series_trading_days()
Ohne eigene Bindung (kein .Call, keine Funktion aus simlev._ext).
"""
from __future__ import annotations


import numpy as np

from ._ipr_pruefen import chk_choice, chk_cols, chk_df, chk_name1
from ._kon_data_prep import _as_numeric
from ._gnu_data_prep import _days
from ._ind_data_prep import _e5_data_dates, _e5_numcols

__all__ = ["series_trading_days"]


def series_trading_days(data, column, *, trading_days=("auto", "filled", "all")):
    """Handelstage einer Kursspalte (R ``series_trading_days``): Wahrheitswerte je Zeile (``True`` = Handelstag),
    dieselbe Maske wie die Indikatoren für diese Spalte (Stufen und Hinweise wie bei :func:`indicator_ma`), zum

    Args:
        data: Tabelle (DataFrame) mit Datumsspalte ``date``.
        column: Name einer Kursspalte.
        trading_days: ``"auto"`` (Standard), ``"filled"`` oder ``"all"`` wie bei ``indicator_ma``.

    Weitergeben an Indikatoren auf Vektoren (``trading=``). Für abgeleitete Reihen dieselbe Maske übergeben.

    Beispiel::

        import pandas as pd, simlev
        d = pd.DataFrame({"date": pd.date_range("2024-01-05", periods=10),
                          "spx": [100.0, 100, 100, 101, 102, 103, 104, 105, 105, 105]})
        print(simlev.series_trading_days(d, "spx"))
    """
    fn = "series_trading_days"
    chk_df(data, fn, "data")
    column = chk_name1(column, fn, "column")
    chk_cols(data, ["date", column], fn)
    _e5_numcols(data, [column], fn)
    trading_days = chk_choice(_choice_std(trading_days, _TD), fn, "trading_days", _TD)
    nr = len(data)
    if not nr:
        return np.zeros(0, dtype=bool)
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    from ._gnu_data_prep import _sl_sort_rows, _sl_zurueck
    data, _o = _sl_sort_rows(data, fn)
    if _o is not None:
        return _sl_zurueck(series_trading_days(data, column, trading_days=trading_days), _o)
    day = _days(_e5_data_dates(data, fn, fn + ": data$date"))
    xv = _as_numeric(data[column])
    mask, _, _ = _spalte_maske(fn, column, xv, data, day, trading_days)
    return mask != 0


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_indicators import _TD, _choice_std  # noqa: E402
from ._ind_indicators import _spalte_maske  # noqa: E402

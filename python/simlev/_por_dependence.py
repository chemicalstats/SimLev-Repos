"""Abhängigkeiten, Tail-Risiko und Drittvariablen (Gegenstück zu ``r/R/por_dependence.R``).

Diese Datei enthält:
  _dep_trading()
  _dep_inputs()
  _dep_sort_naht()
"""
from __future__ import annotations


import numpy as np
import pandas as pd


def _dep_trading(data, assets, day):
    """Gemeinsame Handelstage mehrerer Kursspalten (R ``.dep_trading``; seit 1.6.6): Zeile zählt, wenn sie für jede
    Anlage ein Handelstag ist (Kern ``trading_mask``, Modus "auto") und jede Anlage einen Kurs hat (seit 1.7.0 beides
    im Kern, Mehrspaltenmaske mit Regel "wert"). ``_dep_sort_dates`` sortiert ``filled`` mit den Zeilen."""
    from . import _por_indicators as _ind_por, _ind_indicators as _ind_ind, _gnu_indicators as _ind_gnu
    dd = np.asarray(day, dtype=np.float64)
    return _ind_por._mask_gemeinsam(len(dd), [_num(data[a]) for a in assets], [_ind_ind._filled(data, a, dd) for a in assets],
                                dd, _ind_gnu._MASK["auto"], _ind_gnu._HANDEL["wert"])


def _dep_inputs(data, assets, conditions, frequency):
    """Eingaben der Periodenrenditen (R ``.dep_inputs``; seit 1.7.0 eine Stelle für ``_dep_returns`` und
    ``_por_optimize._opt_returns``): Tabelle nach Datum sortiert, Daten (datetime64 und Tage), bei ``"day"`` die gemeinsamen
    Handelstage, Kurse je Anlage geprüft (Meldung) als Matrix (n, Anlagen), Zustandsspalten oder ``None``, Nahtstellen
    der Episoden von ``regime_subset()`` oder ``None`` (seit 1.7.0: keine Rendite über eine Nahtstelle)."""
    data, grenze = _dep_sort_naht(data)
    d = _dates_arr(data["date"].to_numpy())
    nr = d.size
    dd = np.ascontiguousarray(_days(d), dtype=np.float64)
    hd = None
    if frequency == "day":
        # seit 1.6.6: nur gemeinsame Handelstage (bis 1.6.5 jede Zeile)
        hd = np.ascontiguousarray(_dep_trading(data, assets, dd), dtype=bool)
    X = np.empty((nr, len(assets)), order="F")
    for j, a in enumerate(assets):
        X[:, j] = _dep_check_prices(_num(data[a]), a, d)
    # seit 1.7.0 (Lückenregel): aufgefüllte Tage (Attribut filled) zählen nicht als eigener Kurs
    fm = data.attrs.get("filled")
    if isinstance(fm, pd.DataFrame) and len(fm) == nr:
        fc = [str(c) for c in fm.columns]
        for j, a in enumerate(assets):
            if str(a) in fc:
                X[np.asarray(fm.iloc[:, fc.index(str(a))].to_numpy() == True, dtype=bool), j] = np.nan  # noqa: E712
    Z = None
    if conditions:
        Z = np.empty((nr, len(conditions)), order="F")
        for j, cn in enumerate(conditions):
            Z[:, j] = _num(data[cn])
    return d, dd, hd, X, Z, grenze


def _dep_sort_naht(data, what="data"):
    """Nach Datum sortieren mit den Nahtstellen der Episoden (R ``.dep_sort_naht``; seit 1.7.0): (data, grenze)."""
    ab = _sl_abschnitt(data)
    if ab is not None:
        data = data.copy()
        data[".sl_episode"] = ab
    data = _dep_sort_dates(data, what)
    g = None
    if ab is not None:
        g = _sl_grenze(data[".sl_episode"].to_numpy())
        del data[".sl_episode"]
    return data, g


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._abh_dependence import _num  # noqa: E402
from ._gnu_dependence import _dates_arr, _days, _dep_check_prices, _sl_abschnitt, _sl_grenze  # noqa: E402
from ._sze_dependence import _dep_sort_dates  # noqa: E402

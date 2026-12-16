"""Entnahme-Simulationen (Ruhestand / Decumulation), Gegenstück zu ``r/R/aus_withdrawal.R``.

- :func:`result_index` – zeitgewichteter Wertindex eines Simulationsergebnisses

Diese Datei enthält:
  _NA
  _rget()  Element eines SimLevResult (Attribut, Schlüssel) oder ``default``.
  _is_result()
"""
from __future__ import annotations

from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _ext as _cext
from ._r import fmt as _fmt
from ._gnu_util import _quiet
from ._gnu_bootstrap import _get
from ._ipr_pruefen import chk_num1, chk_stop

__all__ = ["result_index"]


_NA = _fmt.NA_REAL       # R's NA_real_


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
    # seit 1.7.0 im Kern (aus_twr): Summe der Zahlungen je Tag (long double wie R), Index der Engine bzw. bei
    # älteren Ergebnissen ohne twr_index Zahlung zum Tagesende, base * Index
    F = np.concatenate(fls) if fls else np.zeros(0)
    o = np.empty(2 * n)
    _cext.aus_twr(np.ascontiguousarray(np.concatenate([w, F, tw]), dtype=np.float64), float(n), float(len(fls)),
                 float(len(tw)), 0.0, float(base), o)
    idx, fl = o[:n], o[n:]
    dates = np.asarray(_rget(x, "dates"))
    if dates.dtype.kind in "iuf":
        dates = (np.datetime64("1970-01-01", "D") + dates.astype(np.int64).astype("timedelta64[D]"))
    else:
        dates = dates.astype("datetime64[D]")
    return pd.DataFrame({"date": dates, "value": idx, "worth": w, "flows": fl})


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["result_index"])


def _is_result(x) -> bool:
    from ._sim_result import SimLevResult
    return isinstance(x, SimLevResult) or "SimLevResult" in getattr(x, "r_class", ())


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)

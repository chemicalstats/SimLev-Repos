"""Daten- und Portfolio-Aufbereitung (Gegenstück zu ``r/R/sim_data_prep.R``).

- :func:`strategy_from_weights`, :func:`portfolio_template`
                              Portfolios aus Gewichten bzw. Vorlagen

Diese Datei enthält:
  _days_to_civil()  Tage seit 1970-01-01 -> (Jahr, Monat, Tag) als int64-Arrays.
  _dup_names()
  _duplicated()
  _named()  Benannter Vektor -> (Namen, Werte als Liste); unbenannt -> (None, Werte).
  _sfw_wrappers()
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_r_civil); Rechnung in slc_gka_rbase.cpp (src/core/, Kopien von
  core/).
"""
from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _ext
from ._ipr_pruefen import quiet_fp
from ._r.rnum import r_sum

__all__ = ["strategy_from_weights"]


def _days_to_civil(z):
    """Tage seit 1970-01-01 -> (Jahr, Monat, Tag) als int64-Arrays."""
    zz = np.ascontiguousarray(np.asarray(z, dtype=np.int64).ravel())
    y = np.empty(zz.size, dtype=np.int64)
    m = np.empty(zz.size, dtype=np.int64)
    d = np.empty(zz.size, dtype=np.int64)
    _ext.slc_r_civil(zz, y, m, d)
    return y, m, d


def _dup_names(v):
    """Mehrfach vorkommende Werte (je einmal, in der Reihenfolge ihrer ersten Wiederholung; seit 1.6.1 für die drei
    Namensprüfungen)."""
    u = []
    for k, dflag in zip(v, _duplicated(v)):
        if dflag and k not in u:
            u.append(k)
    return u


def _duplicated(v, from_last=False) -> np.ndarray:
    """R ``duplicated(v, fromLast)``; NaN/NA als ein Schlüssel, 0 und -0 gleich. Gleitkommafelder seit 1.5.2 ohne
    Schleife (``np.unique``: erstes Vorkommen je Wert)."""
    if isinstance(v, np.ndarray) and v.ndim == 1 and v.dtype.kind == "f":
        w = v[::-1] if from_last else v
        out = np.ones(len(w), dtype=bool)
        out[np.unique(w, return_index=True, equal_nan=True)[1]] = False
        return out[::-1].copy() if from_last else out
    seen = set()
    out = np.zeros(len(v), dtype=bool)
    for i in (range(len(v) - 1, -1, -1) if from_last else range(len(v))):
        key = v[i]
        if isinstance(key, float) and math.isnan(key):
            key = "NA"
        if key in seen:
            out[i] = True
        else:
            seen.add(key)
    return out


# ═══════════════════════════════════════════════════════════════════════════
# Portfolios
# ═══════════════════════════════════════════════════════════════════════════

def _named(x):
    """Benannter Vektor -> (Namen, Werte als Liste); unbenannt -> (None, Werte)."""
    if isinstance(x, pd.Series):
        if isinstance(x.index, pd.RangeIndex):
            return None, list(x.to_numpy())
        return [None if _isna_scalar(i) else str(i) for i in x.index], list(x.to_numpy())
    if isinstance(x, Mapping):
        return [str(k) for k in x.keys()], list(x.values())
    if isinstance(x, (list, tuple, np.ndarray)):
        return None, list(np.asarray(x, dtype=object).ravel())
    return None, [x]


def strategy_from_weights(weights, **kwargs):
    """Strategie aus Gewichten.

    Baut aus einem benannten Gewichtsvektor eine statische Strategie für ``simulation()``, ohne jedes Asset
    einzeln mit ``asset_config()`` anlegen zu müssen. Die Namen müssen den Kursspalten des Datensatzes entsprechen
    (z. B. aus ``series_align()``). Jedes Asset erhält ``share = Gewicht``; alle weiteren Einstellungen kommen aus
    ``...`` oder den Standardwerten von ``asset_config()`` (ETF, Buy and Hold, ohne Spread).

    Args:
        weights: Benannter numerischer Vektor Spaltenname -> Gewicht als Anteil (0.6 = 60 %), z. B. ``{"world":
            0.6, "bonds": 0.4}``. Alle Gewichte müssen positiv sein (Assets mit Gewicht 0 weglassen), die Namen
            eindeutig, und die Summe muss 1 sein (wie in ``simulation()``; sonst Fehler schon hier).
        **kwargs: Weitere Argumente für ``asset_config()`` (z. B. ``asset_class``, ``spread`` in Prozent,
            ``partial_exemption`` in Prozent). Ein unbenannter einzelner Wert gilt für alle Assets; benannte
            Vektoren werden je Asset zugeordnet, auch mit einem einzigen Element wie ``partial_exemption =
            {"aktien": 30}`` (fehlende Assets behalten den Standardwert). Seit 1.6.5 sind Namen, die kein Asset
            sind, und doppelte Namen ein Fehler (bis 1.6.4 still übergangen; ein einzelner benannter Wert mit
            fremdem Namen galt für alle Assets).
            Seit 1.6.4 ist ein unbekanntes Argument oder share (setzt die Funktion aus weights) ein Fehler mit
            einheitlicher Meldung.

            ``wrapper`` (Fonds-Wrapper, ``wrapper_config``) ist eine Ausnahme, weil ein ``SimLevWrapperConfig``
            selbst eine benannte Liste ist: Ein einzelnes ``SimLevWrapperConfig`` gilt für alle Assets; eine
            benannte Liste solcher Objekte (Name = Asset, z. B. ``wrapper = {"world": w}``) gilt je Asset, Assets
            ohne Eintrag bleiben ohne Wrapper. Fehler: Namen, die kein Asset sind, Elemente, die kein
            ``SimLevWrapperConfig`` sind, eine Liste ohne Namen, und ``wrapper`` zusammen mit ``trading =
            "signal"`` für dasselbe Asset (die Meldung nennt das Asset).

    Returns:
        Objekt der Klasse ``strategy`` (wie ``create_strategy()``).

    Beispiel::

        import simlev
        st = simlev.strategy_from_weights({"aktien": 0.7, "gold": 0.3}, asset_class={"aktien": "etf", "gold": "etc"},
                                          partial_exemption={"aktien": 30, "gold": 0})
        print({k: a["asset_class"] for k, a in st.items()})
    """
    from ._sim_config import _AC_MSG_WRAPPER_SIGNAL, asset_config, create_strategy
    nms, vals = _named(weights)
    if nms is None or any(k is None or k == "" for k in nms):
        _chk().chk_stop("a.m_strategy_from_weights")
    u = _dup_names(nms)
    if u:
        raise ValueError(_chk().chk_msg("m.strategy_from_weights", ", ".join("'%s'" % k for k in u)))
    from ._ipr_pruefen import chk_numvec
    chk_numvec(vals, "strategy_from_weights", "weights")   # seit 1.6.4 (bis 1.6.3: Text als Zahl gelesen)
    w = np.array([_NAN if _isna_scalar(v) else float(v) for v in vals], dtype=np.float64)
    if np.isnan(w).any() or (w <= 0).any():
        _chk().chk_stop("a.m_strategy_from_weights_2")
    s = r_sum(w)
    # seit 1.6.5 mit 8 Stellen und R-Zahlform (bis 1.6.4 %.4f, unendlich als "inf")
    if abs(s - 1) > 1e-6:
        raise ValueError(_chk().chk_msg("m.strategy_from_weights_2", s))

    # seit 1.6.4: Argumente für asset_config() vor dem Aufruf prüfen (bis 1.6.3 TypeError); share
    # setzt die Funktion selbst
    from ._ipr_pruefen import chk_dots
    chk_dots(list(kwargs), ("asset_class", "trading", "spread", "partial_exemption", "deliverable", "start", "tax_regime",
                            "signal_buy", "signal_sell", "wrapper"), "strategy_from_weights", taken=("share",))
    # Fonds-Wrapper: ein SimLevWrapperConfig gilt für alle Assets, ein dict je Asset
    wmap = {}
    if "wrapper" in kwargs:
        kwargs = dict(kwargs)
        wmap = _sfw_wrappers(kwargs.pop("wrapper"), nms)

    # Benannt -> je Asset (auch bei einem Element); unbenannt ein Wert für alle. Seit 1.6.5
    # sind Namen, die kein Asset sind, und doppelte Namen ein Fehler (bis 1.6.4 still übergangen; ein
    # einzelner benannter Wert mit fremdem Namen galt für alle)
    def per_asset(v):
        return _named(v)[0] is not None

    for key, v in kwargs.items():
        vn = _named(v)[0]
        if vn is None:
            continue
        vn = ["NA" if k is None else k for k in vn]
        dup = _dup_names(vn)
        if dup:
            C = _chk()
            C.chk_stop("a.sfw_doppelt", "strategy_from_weights", key, ", ".join("'%s'" % k for k in dup))
        unk = []
        for k in vn:
            if k not in nms and k not in unk:
                unk.append(k)
        if unk:
            C = _chk()
            C.chk_stop("a.sfw_fremd", "strategy_from_weights", key, ", ".join("'%s'" % k for k in unk), ", ".join(nms))

    def scalar(v):
        if isinstance(v, Mapping) and len(v) == 1:
            v = list(v.values())[0]
            return v.item() if isinstance(v, np.generic) else v
        if isinstance(v, (list, tuple, np.ndarray, pd.Series)):
            a = list(np.asarray(v, dtype=object).ravel()) if not isinstance(v, pd.Series) else list(v.to_numpy())
            if len(a) == 1:
                a0 = a[0]
                if isinstance(a0, np.generic):
                    a0 = a0.item()
                return a0
            return v
        if isinstance(v, np.generic):
            return v.item()
        return v

    assets = {}
    for i, nm in enumerate(nms):
        a = {}
        for key, v in kwargs.items():
            if per_asset(v):
                vn, vv = _named(v)
                val = vv[vn.index(nm)] if nm in vn else None
                if isinstance(val, np.generic):
                    val = val.item()
            else:
                val = scalar(v)
            if val is None or (not isinstance(val, (list, tuple, np.ndarray, pd.Series, Mapping)) and _isna_scalar(val)):
                continue
            a[key] = val
        # seit 1.7.0: für alle Assets angegebene Signalspalten nur bei trading = "signal" weitergeben (bei "bnh" ohne
        # Wirkung; asset_config() warnt sonst)
        if a.get("trading", "bnh") == "bnh":
            for k in ("signal_buy", "signal_sell"):
                if k in a and not per_asset(kwargs[k]):
                    del a[k]
        wr = wmap.get(nm)
        if wr is None:
            assets[nm] = asset_config(share=float(w[i]), **a)
            continue
        try:
            assets[nm] = asset_config(share=float(w[i]), **a, wrapper=wr)
        except ValueError as e:
            if str(e) == _AC_MSG_WRAPPER_SIGNAL:
                raise ValueError(_chk().chk_msg("a.m_scalar", nm)) from None
            raise
    return create_strategy(assets=assets)


def _sfw_wrappers(wv, assets):
    """Argument ``wrapper`` von :func:`strategy_from_weights` je Asset (R: ``.sfw_wrappers``).

    ``None`` oder leer -> ohne Wrapper; ein ``SimLevWrapperConfig`` -> für alle Assets; ein ``dict`` (bzw.
    ``Series``) Asset -> ``SimLevWrapperConfig`` -> je Asset, Assets ohne Eintrag ohne Wrapper. Sonst Fehler
    (Reihenfolge: Art, Namen vorhanden, doppelte Namen, unbekannte Namen, Elemente). Ergebnis: ``dict``.
    """
    from ._sim_config import _is_wrapper
    if wv is None:
        return {}
    if _is_wrapper(wv):
        return {nm: wv for nm in assets}
    if isinstance(wv, pd.DataFrame) or not isinstance(wv, (Mapping, pd.Series, list, tuple)):
        _chk().chk_stop("a.m_sfw_wrappers_2")   # seit 1.6.4 ohne Klasse
    if len(wv) == 0:
        return {}
    nm, vals = _named(wv) if not isinstance(wv, (list, tuple)) else (None, list(wv))
    if nm is None or any(k is None or k == "" for k in nm):
        raise ValueError(_chk().chk_msg("m.sfw_wrappers", assets[0]))
    u = _dup_names(nm)
    if u:
        raise ValueError(_chk().chk_msg("m.sfw_wrappers_2", ", ".join("'%s'" % k for k in u)))
    unk = [k for k in nm if k not in assets]
    if unk:
        raise ValueError("wrapper: %s %s (Assets: %s)." % (", ".join("'%s'" % k for k in unk),
                                                           "ist kein Asset der Strategie" if len(unk) == 1
                                                           else "sind keine Assets der Strategie", ", ".join(assets)))
    for k, v in zip(nm, vals):
        if not _is_wrapper(v):
            _chk().chk_stop("a.m_sfw_wrappers", k)
    return dict(zip(nm, vals))


quiet_fp(globals(), ["strategy_from_weights"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_data_prep import _NAN  # noqa: E402
from ._kon_data_prep import _isna_scalar, _chk  # noqa: E402

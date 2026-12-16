"""Renditeannahmen, Länder-Bootstrap und Zielplanung (Gegenstück zu ``r/R/kon_planning.R``).

- :func:`series_shift_return`  verschiebt historische Renditen auf eine eigene
  Renditeannahme (Streuung, Abhängigkeiten und Verlaufsmuster bleiben erhalten)

Diese Datei enthält:
  _numvals()
  _all_num()
  _as_num()
Hüllen im Modul simlev._ext: src/_ext_gre.cpp (slc_ret_shift); Rechnung in slc_gre_ret.cpp, slc_gre_ret.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._ind_util import _is_num_scalar
from ._gnu_deep_analysis import _to_date_days
from . import _ext as _cx
from ._kon_util import _kal_ppy
from ._gnu_util import _num_col
from ._r.rnum import r_median
from ._ipr_pruefen import chk_df, chk_num1, chk_range_text, chk_stop, chk_msg

__all__ = ["series_shift_return"]


def _numvals(x):
    """Werte und Namen eines numerischen Arguments (Skalar, Liste, Array, Series, dict)."""
    if isinstance(x, pd.Series):
        nm = None if isinstance(x.index, pd.RangeIndex) else [str(i) for i in x.index]
        return x.to_numpy(dtype=object), nm
    if isinstance(x, Mapping):
        return np.array(list(x.values()), dtype=object), [str(k) for k in x.keys()]
    return np.atleast_1d(np.asarray(x, dtype=object)).ravel(), None


def _all_num(a):
    return all(_is_num_scalar(e) for e in a)


def _as_num(a):
    return np.array([float(e) for e in a], dtype=np.float64)


# ═══════════════════════════════════════════════════════════════════════════
# series_shift_return
# ═══════════════════════════════════════════════════════════════════════════

def series_shift_return(data, columns, target, *, type=("returns", "prices"), ppy=None):  # noqa: A002 - R-Name
    """Historische Renditen auf eine Renditeannahme verschieben.

    Historische Mittelwerte sind für die Zukunft oft zu optimistisch (z. B. US-Aktien des 20. Jahrhunderts). Diese
    Funktion verschiebt die logarithmierten Renditen jeder Spalte um eine Konstante, so dass die geometrische
    Rendite der Historie der Annahme entspricht. Streuung der Log-Renditen, Schiefe, Abhängigkeiten und zeitliche
    Muster bleiben unverändert; ein anschließender ``bootstrap()`` zieht dann Pfade, deren geometrische
    Rendite im Mittel der Annahme entspricht (die arithmetische Rendite liegt um einen von der Streuung
    abhängigen Betrag höher). Eingabe ist ein DataFrame mit Brutto-Renditen je Zeile oder mit Kursniveaus; zurück kommt
    derselbe DataFrame mit verschobenen Spalten.

    Args:
        data: DataFrame mit den Spalten aus ``columns``; die Spalte ``date`` (Klasse Date oder in Date
            umwandelbar) wird für den Standardwert von ``ppy`` und bei ``type = "prices"`` für die zeitliche
            Reihenfolge gebraucht (Zeilen müssen nicht sortiert sein, die Zeilenreihenfolge des Ergebnisses bleibt
            erhalten; ohne ``date`` gilt die Zeilenreihenfolge als Zeitfolge). Eine Matrix ist nicht zulässig.
        columns: Zeichenvektor mit den Namen der zu verschiebenden Spalten.
        target: Geometrische Zielrendite in Prozent p. a. (4 = 4 % p. a.): Skalar (gilt für alle ``columns``) oder
            benannter Vektor mit einem Eintrag je Spalte aus ``columns`` (z. B. ``{"us": 5, "eu": 5}``); fehlt
            eine Spalte, bricht die Funktion ab.
        type: Art der Spalten: ``"returns"`` (Standard; Brutto-Renditen je Zeile, z. B. 1.001 für +0,1 %, wie für
            ``bootstrap()``) oder ``"prices"`` (Kursniveaus; die Verschiebung wird dann als Trend über die Zeilen
            aufmultipliziert).
        ppy: Renditen (Zeilen) je Jahr. ``None`` (Standard): bei einem DataFrame mit ``date`` Anzahl der Zeilen
            minus 1 geteilt durch die Spanne von ``date`` in Jahren (Tage / 365.25; Zeilen mit fehlenden Werten
            zählen mit), sonst 252.

    Eingaben (seit 1.6.4): ``data`` nur als Tabelle; ``columns`` nicht leere Namen von Zahlenspalten; ``target``
    endlich und > -100; ``ppy`` eine Zahl > 0.

    Returns:
        ``data`` mit angepassten Spalten. Attribut ``shift``: benannter Vektor der angewendeten Verschiebung je
        Spalte in Prozent p. a. (geometrisch; negativ = Rendite abgesenkt). Fehlende Werte werden bei der
        Mittelwertbildung ignoriert.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        d = pd.DataFrame({"date": pd.date_range("2000-01-01", periods=3650), "us": np.exp(rng.normal(3e-4, 0.01, 3650))})
        d2 = simlev.series_shift_return(d, "us", 4)
        print(np.prod(d2["us"]) ** (365.25 / 3650) - 1)   # etwa 0.04 = 4 % p. a.
    """
    from . import _ipr_pruefen as W_ipr, _kon_withdrawal as W_kon
    fn = "series_shift_return"
    type = W_ipr._e3_choice(type, ("returns", "prices"), fn, "type")  # noqa: A001
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle, Spaltennamen, Zahlenspalten, target endlich > -100,
    # ppy > 0
    chk_df(data, fn, "data")
    columns = W_kon._e3_names(columns, fn, "columns")
    names = [str(c) for c in data.columns]
    miss = [c for c in dict.fromkeys(columns) if c not in names]
    if miss:
        chk_stop("spalten", fn, ", ".join("'%s'" % m for m in miss))
    for k in columns:
        W_kon._e3_numcol(data, k, fn)
    W_kon._e3_datecol(data, fn)
    tv, tn = _numvals(target)
    if not _all_num(tv) or np.isnan(_as_num(tv)).any():
        chk_stop("ut2.target_zahlen", "series_shift_return")
    tv = _as_num(tv)
    if not (np.isfinite(tv) & (tv > -100)).all():
        chk_stop("e3.werte_bereich", fn, "target", chk_range_text(lo=-100, lo_open=True))
    ppy = chk_num1(ppy, fn, "ppy", lo=0, lo_open=True, null_ok=True)
    if len(tv) == 1 and tn is None:
        tg = {c: float(tv[0]) for c in columns}
    elif tn is None or [c for c in columns if c not in tn]:
        lst = columns if tn is None else [c for c in columns if c not in tn]
        chk_stop("rs.target_spalten", fn, ", ".join(lst))
    else:
        tg = {}
        for k, v in zip(tn, tv):
            tg.setdefault(k, float(v))
    n = len(data)
    dd = _to_date_days(data["date"], "series_shift_return: data$date") if "date" in names else None
    # seit 1.7.0 order() im Kern (kon_order_stable; 1-basiert)
    if dd is not None:
        o = np.empty(int(n))
        _cx.kon_order_stable(np.ascontiguousarray(np.asarray(dd, dtype=np.float64).ravel()), o)
    else:
        o = np.arange(1, n + 1)
    if type == "prices" and dd is not None:
        vals = ["NA" if math.isnan(v) else v for v in dd.tolist()]
        if len(set(vals)) < len(vals):
            chk_stop("rs.preise_doppelt", fn)
    # seit 1.6.5: Werte > 0, bei Renditen Median >= 0.5, mindestens 2 Kurse bzw. eine Datumsspanne > 0
    for k in columns:
        v = _num_col(data[k])
        v = v[~np.isnan(v)]
        if (v <= 0).any():
            chk_stop("b1.ssr_werte", fn, k, chk_msg("b1.ssr_brutto" if type == "returns" else "b1.ssr_kurse"))
        if type == "returns" and len(v) and r_median(v) < 0.5:
            chk_stop("b1.ssr_median", fn, k, chk_msg("b1.ssr_brutto"))
        if type == "prices" and len(v) < 2:
            chk_stop("b1.ssr_kurz", fn)
    span = None
    if dd is not None:
        okd = dd[~np.isnan(dd)]
        span = float(np.max(okd)) - float(np.min(okd)) if len(okd) else _NAN
    if ppy is None and dd is not None and not span > 0:
        chk_stop("b1.ssr_kurz", fn)
    # seit 1.6.5: n - 1 Abstände auch bei Renditen (bis 1.6.4 n Renditen auf n - 1 Abstände)
    # seit 1.7.0: ppy im Kern (sl_kal_ppy, (n - 1) / Spanne der vorhandenen Daten in Jahren)
    if ppy is None:
        ppy = float(_kal_ppy(dd, None, 3)) if dd is not None else 252.0
    ppy = float(ppy)
    out = data.copy()
    shift = {}
    oo = np.ascontiguousarray(np.asarray(o, dtype=np.int64)) if type == "prices" else None
    for k in columns:
        # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_shift): mittlere Log-Rendite (Renditen: Mittel der
        # Logarithmen; Kurse seit 1.6.5 aus erstem und letztem vorhandenen Kurs in Zeitfolge über ihren Abstand),
        # Verschiebung je Zeile bzw. als Trend nach Zeitfolge, shift = 100 expm1(delta ppy)
        v = np.ascontiguousarray(_num_col(data[k]), dtype=np.float64)
        res = np.empty(n)
        shift[k] = _cx.slc_ret_shift(v, 0 if type == "returns" else 1, oo, float(tg[k]), ppy, res)
        out[k] = res
    out.attrs["shift"] = pd.Series([shift[k] for k in dict.fromkeys(columns)], index=list(dict.fromkeys(columns)),
                                   dtype=np.float64)
    return out


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["series_shift_return"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_planning import _NAN  # noqa: E402

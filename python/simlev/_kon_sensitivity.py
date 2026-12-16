"""Parameterstudien um ``simulation()`` (R: ``kon_sensitivity.R``).

- :func:`series_leverage`         Hebelreihe aus einem Index (MSCI-Formel)

Diese Datei enthält:
  _EPOCH
  _lev_scalar()
  _lev_check()  Hebelreihe: ``data`` mit date und Indexspalte, Zins, Kosten (R: ``.lev_check``).
  _to_date()
  _days()
  _lev_handel()
  _lev_reihe()
Hüllen im Modul simlev._ext: src/_ext_kon.cpp (slc_idx_leverage); Rechnung in slc_kon_idx.cpp, slc_kon_idx.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from ._aus_util import _ext
from ._kon_backcast import _fill_locf
from ._ipr_pruefen import (
    chk_cols, chk_col_nofactor, chk_col_type, chk_df, chk_msg, chk_name1, chk_num1, chk_scalar, chk_stop
)

__all__ = ["series_leverage"]


_EPOCH = np.datetime64("1970-01-01", "D")


def _lev_scalar(rate):
    """Zins als Einzelwert wie R ``c(rate)``: eine ``pandas.Series`` der Länge 1 mit Datum als Index (benannter Wert)
    bleibt benannt und gilt erst ab diesem Datum (davor NA, wie ein ``dict``); sonst ``chk_scalar``."""
    if isinstance(rate, pd.Series) and len(rate) == 1 and not isinstance(rate.index, pd.RangeIndex):
        return rate
    return chk_scalar(rate)


def _lev_check(fn, data, index, rate, expense, spread):
    """Hebelreihe: ``data`` mit date und Indexspalte, Zins, Kosten (R: ``.lev_check``)."""
    chk_df(data, fn, "data")
    index = chk_name1(index, fn, "index")
    chk_cols(data, ["date", index], fn)
    chk_col_nofactor(data, "date", fn)   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    chk_col_nofactor(data, index, fn)
    chk_col_type(data, index, fn, "numerisch")
    r1 = chk_scalar(rate)
    if isinstance(r1, (int, float, np.integer, np.floating)) and not isinstance(r1, (bool, np.bool_)):
        chk_num1(r1, fn, "rate")
    elif isinstance(r1, str) and r1 in [str(c) for c in data.columns]:
        chk_col_nofactor(data, r1, fn)
        chk_col_type(data, r1, fn, "numerisch")
    elif (isinstance(rate, pd.Categorical) or (isinstance(rate, pd.Series) and isinstance(rate.dtype, pd.CategoricalDtype))):
        chk_stop("faktor", fn, "rate")
    chk_num1(expense, fn, "expense")
    chk_num1(spread, fn, "spread")
    # seit 1.6.5: Datum ohne NA und aufsteigend, Index nach dem Auffüllen endlich und > 0, Zinsreihe ohne
    # Lücke (bis 1.6.4 still NaN, 0 bzw. negative Tagesabstände)
    if len(data):
        dt = np.asarray(_ext("_kon_data_prep", "_to_date")(data["date"], "data$date")).astype("datetime64[D]")
        if np.isnat(dt).any() or (dt.size > 1 and bool((dt[1:] < dt[:-1]).any())):
            chk_stop("e3.datum", fn)
        idx = _fill_locf(np.asarray(data[index], dtype=np.float64))
        with np.errstate(invalid="ignore"):
            bad = np.flatnonzero(~(np.isfinite(idx) & (idx > 0)))
        if bad.size:
            chk_stop("b2b.index_positiv", fn, index, int(bad[0]) + 1)
        # seit 1.7.0 ohne Rückwärtsfüllen: vor dem ersten Datum bzw. Wert des Zinses kein Wert (Reihe dort NA, Hinweis);
        # danach keine Lücke (bis 1.6.6 galt davor der erste Wert)
        from ._sim_dates import fmt_date
        rt = np.asarray(_ext("_idx_backcast", "_resolve_series")(_lev_scalar(rate), data, "rate", vorher=False), dtype=np.float64)
        rt = np.broadcast_to(rt, (len(data),))
        ok = np.flatnonzero(~np.isnan(rt))
        if not ok.size:
            chk_stop("a.mm_luecke", fn, "rate", fmt_date(int(_days(dt[0:1])[0])))
        miss = np.flatnonzero(np.isnan(rt[ok[0]:]))
        if miss.size:
            k = ok[0] + miss[0]
            chk_stop("a.mm_luecke", fn, "rate", fmt_date(int(_days(dt[k:k + 1])[0])))
        if ok[0] > 0:
            from ._kon_util import _message
            _message(chk_msg("kal.stufe_vor", fn, "rate", fmt_date(int(_days(dt[ok[0]:ok[0] + 1])[0])),
                             fmt_date(int(_days(dt[0:1])[0]))))
    return index


def _to_date(x, what):
    return np.asarray(_ext("_kon_data_prep", "_to_date")(x, what)).astype("datetime64[D]")   # immer datetime64[D]


def _days(d):
    return (np.asarray(d).astype("datetime64[D]") - _EPOCH).astype(np.int64)


# ─────────────────────────────────────────────────────────────────────────────
# Hebel
# ─────────────────────────────────────────────────────────────────────────────

def series_leverage(data, index, *, leverage=2, rate=0, expense=0, spread=0, start=100):
    """Gehebelte Reihe aus einem Index erzeugen (täglich zurückgesetzt, MSCI-Formel plus Kosten).

    Bildet eine täglich zurückgesetzte Hebelreihe (Niveau) nach der MSCI-Formel plus Fondskosten (wie die
    Ticker-Parameter L, E, SP und FR bei testfol.io): r = L x + (1 - L) i T/360 - TER· T/365 - s· m(L) T/360 mit
    Indexrendite x, Kalendertagen T seit der Vorzeile, m(L) = max(L-1, 0) + max(-L, 0) und i, TER, s als Anteil
    (Prozentangabe / 100); der Zins gilt für den Tag der Rendite. Das Ergebnis kann als Kursspalte in
    ``simulation()`` dienen; für die Anpassung an ein echtes Produkt siehe ``backcast_fit()``.

    Args:
        data: DataFrame mit Spalte ``date`` und der Indexspalte.
            Seit 1.6.4 mindestens eine Datenzeile (vorher ergab R bei 0 Zeilen still 100).
            Seit 1.6.5 muss ``date`` aufsteigend und ohne NA sein.
        index: Spaltenname des Index (Niveau, nicht Rendite; Lücken werden mit dem letzten Wert gefüllt).
            Seit 1.7.0 rechnet die Reihe nur an den Handelstagen des Index (Attribut filled der Spalte bzw. Regel auto
            der Indikatoren): an Tagen ohne Handel steht der Vorwert, Zins und Kosten laufen über die Kalendertage seit
            dem letzten Handelstag. ``sensitivity_leverage()`` übergibt diese Handelstage als filled an
            ``simulation()``; ein Knock-out ändert den Kalender nicht.
            Seit 1.6.4 geprüft: Zahlenspalte in data (kein Faktor). Seit 1.6.5 nach dem Auffüllen endlich und > 0
            (sonst Fehler mit Zeile).
        leverage: Hebel L als Zahl (Standard 2; negativ für Short).
        rate: Finanzierungszins in Prozent p. a. (Standard 0): Skalar, Spaltenname, Vektor der Länge
            ``nrow(data)``, ``data.frame(date, value)`` oder benannter Vektor mit Datumsnamen.
            Seit 1.6.5 ohne fehlende Werte (Lücke ist ein Fehler).
            Seit 1.7.0 gilt der Zins erst ab seinem ersten Datum bzw. Wert (kein Rückwärtsfüllen, Hinweis):
            davor ist die Reihe NA, der Startwert steht in der ersten Zeile mit Zins; bis 1.6.6 galt davor der
            erste Wert.
        expense: TER in Prozent p. a. (Standard 0).
        spread: Spread auf den finanzierten bzw. leerverkauften Anteil m(L) in Prozent p. a. (Standard 0).
        start: Startwert der Reihe in der ersten Zeile (Standard 100).
            Seit 1.6.4 eine Zahl > 0.

    Returns:
        Numerischer Vektor (Niveau, Länge ``nrow(data)``); fällt eine Tagesrendite auf -100 Prozent oder darunter,
        bleibt die Reihe ab dort bei 0.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1500
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["idx"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["zins"] = 2.0
        d["l2"] = simlev.series_leverage(d, "idx", leverage=2, rate="zins", expense=0.6, spread=0.3)
        print(d.tail(2))
    """
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    from ._gnu_data_prep import _sl_sort_rows, _sl_zurueck
    data, _o = _sl_sort_rows(data, "series_leverage")
    if _o is not None:
        return _sl_zurueck(series_leverage(data, index, leverage=leverage, rate=rate, expense=expense, spread=spread, start=start), _o)
    index = _lev_check("series_leverage", data, index, rate, expense, spread)   # seit 1.6.4
    if len(data) == 0:   # seit 1.6.4 (bis 1.6.3 Fehler je Sprache verschieden, R 100)
        chk_stop("zeilen_keine", "series_leverage", "data")
    leverage = chk_num1(leverage, "series_leverage", "leverage")
    start = chk_num1(start, "series_leverage", "start", lo=0, lo_open=True)
    rate, expense, spread = _lev_scalar(rate), chk_scalar(expense), chk_scalar(spread)
    return _lev_reihe(data, index, leverage, rate, expense, spread, start, _lev_handel("series_leverage", data, index))


def _lev_handel(fn, data, index):
    """Handelstage des Index (seit 1.7.0): Attribut filled der Spalte bzw. Regel auto der Indikatoren (Hinweise wie
    dort); R ``.lev_handel``."""
    from ._ind_indicators import _spalte_maske
    dts = np.ascontiguousarray(_days(_to_date(data["date"], "data$date")), dtype=np.float64)
    mask, _, _ = _spalte_maske(fn, index, np.asarray(data[index], dtype=np.float64), data, dts, "auto")
    return np.asarray(mask) != 0


def _lev_reihe(data, index, leverage, rate, expense, spread, start, hd):
    """Hebelreihe im Kern (sl_idx_leverage, core/slc_kon_idx.cpp): Lücken des Index per LOCF, Tagesrendite, Knock-out; seit
    1.7.0 nur an den Handelstagen hd des Index (dazwischen der Vorwert, Kosten über die Kalendertage seit dem letzten);
    R ``.lev_reihe``."""
    dts = np.ascontiguousarray(_days(_to_date(data["date"], "data$date")), dtype=np.float64)
    # seit 1.7.0 ohne Rückwärtsfüllen: Reihe erst ab der ersten Zeile mit Zins (davor NA, Startwert dort)
    rt = np.ascontiguousarray(np.broadcast_to(np.asarray(_ext("_idx_backcast", "_resolve_series")(rate, data, "rate", vorher=False),
                                                         dtype=np.float64), (len(dts),)))
    from . import _ext as _kern
    v = np.full(len(dts), np.nan)
    ok = np.flatnonzero(~np.isnan(rt))
    if not ok.size:
        return v
    z = slice(int(ok[0]), len(dts))
    w = np.empty(len(dts) - int(ok[0]))
    _kern.slc_idx_leverage(np.ascontiguousarray(np.asarray(data[index], dtype=np.float64)[z]), np.ascontiguousarray(dts[z]),
                           np.ascontiguousarray(rt[z]), np.ascontiguousarray(np.asarray(hd)[z], dtype=np.int32),
                           float(leverage), float(expense), float(spread), float(start), w)
    v[z] = w
    return v


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["series_leverage"])

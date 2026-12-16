"""Daten- und Portfolio-Aufbereitung (Gegenstück zu ``r/R/idx_data_prep.R``).

- :func:`index_total_return`  Kurs- zu Total-Return-Index

Diese Datei enthält:
  _names_as_dates_optional()  ``as.Date(names(x), optional = TRUE)`` -> float-Tage (nan bei Fehlschlag).
  _col()
  _nrow()
  _is_named_numeric()
  _named_parts()
Hüllen im Modul simlev._ext: src/_ext_idx.cpp (slc_idx_total_return); Rechnung in slc_idx_idx.cpp, slc_idx_idx.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations

from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _ext
from ._ipr_pruefen import quiet_fp
from ._gnu_util import _message as message
from ._gnu_util import _is_num as _is_number

__all__ = ["index_total_return"]


def _names_as_dates_optional(names):
    """``as.Date(names(x), optional = TRUE)`` -> float-Tage (nan bei Fehlschlag)."""
    r = _as_date_chr([None if _isna_scalar(v) else str(v) for v in names])
    if r is None:
        return np.full(len(names), _NAN)
    return r


# ── Spaltentypen (R-Semantik für pandas) ───────────────────────────────────

def _col(x, k) -> np.ndarray:
    v = x[k]
    if isinstance(v, pd.DataFrame):
        v = v.iloc[:, 0]
    return v


def _nrow(data) -> int:
    if isinstance(data, pd.DataFrame):
        return int(data.shape[0])
    if isinstance(data, Mapping):
        for v in data.values():
            return len(np.atleast_1d(v))
        return 0
    return len(data)


def _is_named_numeric(x) -> bool:
    """Benannter numerischer Vektor (``pandas.Series`` mit Namen oder ``dict`` aus Zahlen)."""
    if isinstance(x, pd.Series):
        return not isinstance(x.index, pd.RangeIndex) and _is_numeric_col(x)
    if isinstance(x, Mapping) and not isinstance(x, pd.DataFrame):
        vals = list(x.values())
        # seit 1.6.5: None und pd.NA zählen als NA (wie NA in R und missing in Julia); mindestens ein
        # Wert, Wahrheitswerte nicht
        return (bool(vals) and all(v is None or v is pd.NA or (_is_number(v) and not isinstance(v, (bool, np.bool_)))
                                   or isinstance(v, float) for v in vals))
    return False


def _named_parts(x):
    if isinstance(x, pd.Series):
        return [str(i) for i in x.index], _as_numeric(x)
    return [str(k) for k in x.keys()], np.array([_NAN if (v is None or v is pd.NA) else float(v) for v in x.values()],
                                                dtype=np.float64)


def index_total_return(price, *, dividends=None, yield_=None, withholding=0, dates=None, start=None, **kw):
    """Total-Return-Index aus Kursindex und Ausschüttungen.

    r_t = (P_t + D_t (1 - w)) / P_{t-1} - 1 + y_t/100 · (1 - w) · Δt/365.25 mit Ausschüttung je Anteil D_t am
    Ex-Tag, Quellensteuer w und alternativ laufend aufgezinster Dividendenrendite y_t (Prozent p. a.). Δ t ist der
    Abstand zur Vorzeile in Kalendertagen.

    Args:
        price: Kursreihe als numerischer Vektor (Niveaus); NA werden per LOCF gefüllt.
        dividends: Ausschüttung je Anteil in Währungseinheiten am Ex-Tag (numerischer Vektor gleicher Länge, 0
            oder NA an Tagen ohne Ausschüttung). Standard ``None`` = keine.
            Seit 1.6.4 ein Fehler bei anderer Länge.
        yield_: ``yield`` (in Python ``yield_``, da ``yield`` ein Schlüsselwort ist): Dividendenrendite in Prozent
            p. a. (2 = 2 %; Skalar oder Vektor gleicher Länge), anteilig je Zeile aufgezinst. Standard ``None`` =
            keine.
            Seit 1.6.4 endlich, Länge 1 oder wie price.
        withholding: Quellensteuer in Prozent (15 = 15 %), mindert ``dividends`` und ``yield``. Standard 0.
        dates: Datumsvektor gleicher Länge für Δ t, aufsteigend sortiert wie ``price`` (sonst Fehler); Standard
            ``None`` = seit 1.7.0 eine Zeile je Handelstag Montag bis Freitag, 7/5 Kalendertage je Zeile, mit Hinweis
            (bis 1.6.6 1 Tag; nur für ``yield`` von Bedeutung).
        start: Startwert des Index (Standard ``None`` = erster Kurs).
        **kw: nur ``yield`` (``**{"yield": …}``) als Schreibweise für ``yield_`` (``yield`` ist in Python ein
            Schlüsselwort); andere Namen sind ein Fehler.

    Returns:
        Numerischer Indexvektor gleicher Länge wie ``price``.

    Details:
        Wandelt einen Kursindex (Preisindex ohne Ausschüttungen) in einen Total-Return-Index um (Ausschüttungen
        nach Quellensteuer reinvestiert). Arbeitet auf Vektoren; das Ergebnis kann direkt als neue Kursspalte in
        den DataFrame für ``simulation()`` geschrieben werden. Werden ``dividends`` und ``yield`` zugleich
        angegeben, wirken beide.

    Beispiel::

        import simlev
        p = [100, 101, 99, 100, 102, 103]
        div = [0, 0, 0, 2, 0, 0]             # 2 je Anteil am Ex-Tag (Zeile 4)
        print(simlev.index_total_return(p, dividends=div, withholding=15))
    """
    from ._idx_backcast import _fill_na
    if "yield" in kw:
        yield_ = kw.pop("yield")
    if kw:
        raise TypeError("unused argument(s): %s" % ", ".join(kw))
    C = _chk()
    fn = "index_total_return"
    # seit 1.6.4: Zahlenvektoren (keine Kategorie), dividends gleich lang wie price, yield
    # ein Wert oder je Zeile und endlich, withholding 0 bis 100, start Zahl > 0
    C.chk_nofactor(price, fn, "price")
    price = _e5_numvec(price, fn, "price")
    if np.ndim(price) > 1 or isinstance(price, pd.DataFrame):
        C.chk_stop("zahlen", fn, "price")
    np_ = 1 if np.ndim(price) == 0 else len(price)
    if dividends is not None:
        C.chk_nofactor(dividends, fn, "dividends")
        dividends = _e5_numvec(dividends, fn, "dividends")
        if (1 if np.ndim(dividends) == 0 else len(dividends)) != np_:
            C.chk_stop("laenge", fn, "dividends", C.chk_fmt(np_))
    if yield_ is not None:
        C.chk_nofactor(yield_, fn, "yield")
        yield_ = _e5_numvec(yield_, fn, "yield")
        yv = np.asarray(_as_numeric(np.atleast_1d(yield_)), dtype=np.float64)
        if not np.isfinite(yv).all():
            C.chk_stop("e2.zahlen_endlich", fn, "yield")
        if yv.size != 1 and yv.size != np_:
            C.chk_stop("laenge", fn, "yield", C.chk_fmt(np_))
    withholding = C.chk_num1(withholding, fn, "withholding", lo=0, hi=100)
    start = C.chk_num1(start, fn, "start", lo=0, lo_open=True, null_ok=True)
    if dates is not None:
        C.chk_nofactor(dates, fn, "dates")
    p = _as_numeric(price)
    n = len(p)
    if np.isnan(p).any():
        p = _fill_na(p, "locf")
    # seit 1.6.5: Kurse endlich und > 0 (bis 1.6.4 still NaN, mit numpy-Rohwarnung)
    with np.errstate(invalid="ignore"):
        bad = np.flatnonzero(~np.isnan(p) & (np.isinf(p) | (p <= 0)))
    if bad.size:
        C.chk_stop("a.werte_positiv", fn, "price", int(bad[0]) + 1)
    dd = None
    if dates is not None:
        dd = _days(_to_date(dates, "index_total_return: dates"))
        if len(dd) != n:
            raise ValueError(_chk().chk_msg("m.index_total_return", len(dd), n))
        if np.isnan(dd).any() or (np.diff(dd) < 0).any():
            _chk().chk_stop("a.m_index_total_return")
    # seit 1.7.0 im Kern (sl_idx_total_return, core/slc_idx_idx.cpp): Dividenden ohne Angabe = 0, yield je Zeile,
    # Quellensteuer, Tagesabstand aus dates (sonst seit 1.7.0 eine Zeile = ein Handelstag Montag bis Freitag, 7/5 Tage,
    # mit Hinweis; bis 1.6.6 1 Tag); start None = erster Kurs
    if yield_ is not None and dates is None and n > 1:
        message(_chk().chk_msg("kal.itr_tage", "index_total_return"))
    f64 = lambda v: None if v is None else np.ascontiguousarray(v, dtype=np.float64)
    out = np.empty(n)
    _ext.slc_idx_total_return(f64(p), None if dividends is None else f64(np.atleast_1d(_as_numeric(dividends))),
                              None if yield_ is None else f64(_as_numeric(np.atleast_1d(yield_))), float(withholding),
                              f64(dd), None if start is None else float(start), out)
    return out


quiet_fp(globals(), ["index_total_return"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_data_prep import _NAN, _e5_numvec  # noqa: E402
from ._kon_data_prep import _as_date_chr, _as_numeric  # noqa: E402
from ._gnu_data_prep import _isna_scalar, _days, _to_date, _chk, _is_numeric_col  # noqa: E402

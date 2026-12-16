"""Daten- und Portfolio-Aufbereitung (Gegenstück zu ``r/R/gnu_data_prep.R``).

Diese Datei enthält:
  _NAN
  _e5_numvec()
  _sl_sort_rows()
  _sl_zeilen()
  _sl_zurueck()
  _EPOCH
  _isna_scalar()
  _civil_to_days()
  _days()
  _as_dates()
  _strptime_ymd()
  _as_character_vec()
  _obj_to_days()
  _is_datelike()
  _DATE_RX
  _to_date()
  _to_date_tage()
  _chk()
  _is_numeric_col()
  _sl_sort_date()  Wie ``_sl_sort_rows``, nur die Tabelle (R ``.sl_sort_date``).
Hüllen im Modul simlev._ext: src/_ext_gka.cpp (slc_r_days, slc_r_days1, slc_r_strptime_ymd); Rechnung in
  slc_gka_rbase.cpp, slc_gka_rbase_date.cpp (src/core/, Kopien von core/).
"""
from __future__ import annotations

import datetime as _dt
import math
import re

import numpy as np
import pandas as pd

from . import _ext
from ._r.fmt import NA_REAL
from ._gnu_util import _message as message
from ._gnu_util import _is_num as _is_number


_NAN = NA_REAL   # R-NA_real_ (alle fehlenden Werte in kon_data_prep.R sind NA)


def _e5_numvec(x, fn, arg):
    """Zahlenvektor wie ``chk_numvec``; ein Vektor nur aus NA (``None``, ``pd.NA``, NaN) gilt wie in R (``c(NA, NA)``)
    als Zahlenvektor mit NA (R ``.e5_numvec``). Ergebnis: ``x`` bzw. bei nur ``None``/``pd.NA``
    ein Feld aus NA_real_."""
    from ._ipr_pruefen import chk_numvec
    if isinstance(x, (list, tuple)) or (isinstance(x, np.ndarray) and x.dtype == object) or \
            (isinstance(x, pd.Series) and x.dtype == object):
        vals = list(np.asarray(x.to_numpy() if isinstance(x, pd.Series) else x, dtype=object).ravel())
        if vals and all(v is None or v is pd.NA or (isinstance(v, (float, np.floating)) and math.isnan(v)) for v in vals) \
                and not all(isinstance(v, (float, np.floating)) for v in vals):
            return np.full(len(vals), NA_REAL)
    chk_numvec(x, fn, arg)
    return x


def _sl_sort_rows(data, fn):
    """Tabelle nach Datum ordnen (R ``.sl_sort_rows``; seit 1.7.0 eine Regel für alle Funktionen mit Tabelle und
    Spalte ``date``, wie ``simulation()``): ist das Datum lesbar, ohne NA und nicht aufsteigend, werden die Zeilen stabil
    aufsteigend sortiert (Hinweis bs.sortiert; ``attrs["filled"]`` mit den Zeilen, ein ``RangeIndex`` neu); sonst
    bleibt ``data`` unverändert, und die Prüfungen danach melden wie bisher. Ergebnis (Tabelle, Ordnung oder None)."""
    if not isinstance(data, pd.DataFrame) or len(data) < 2 or "date" not in data.columns:
        return data, None
    col = data["date"]
    if not isinstance(col, pd.Series) or isinstance(col.dtype, pd.CategoricalDtype):
        return data, None
    try:
        d = _days(_to_date(col, "date"))
    except Exception:  # noqa: BLE001 - nicht lesbar: die Prüfung danach meldet
        return data, None
    if np.isnan(d).any() or not (d[1:] < d[:-1]).any():
        return data, None
    from ._ipr_pruefen import chk_msg
    message(chk_msg("bs.sortiert", fn))
    o = np.argsort(d, kind="stable")
    return _sl_zeilen(data, o), o


def _sl_zeilen(x, i):
    """Zeilen einer Tabelle in der Folge ``i`` (``attrs`` bleiben, ``filled`` mit den Zeilen, ``RangeIndex`` neu)."""
    f = x.attrs.get("filled")
    y = x.iloc[i]
    if isinstance(x.index, pd.RangeIndex):
        y = y.reset_index(drop=True)
    y.attrs.update(x.attrs)
    if isinstance(f, pd.DataFrame) and len(f) == len(i):
        y.attrs["filled"] = f.iloc[i].reset_index(drop=True)
    return y


def _sl_zurueck(x, o):
    """Ergebnis je Zeile zurück in die Zeilenfolge der Eingabe (R ``.sl_zurueck``; ``o`` aus ``_sl_sort_rows``, None =
    nicht sortiert): Feld, Series, Tabelle oder dict/RList solcher Teile (z. B. buy/sell) der Länge ``len(o)``."""
    if o is None:
        return x
    n = len(o)
    inv = np.empty(n, dtype=np.int64)
    inv[o] = np.arange(n)
    if isinstance(x, pd.DataFrame):
        return _sl_zeilen(x, inv) if len(x) == n else x
    if isinstance(x, pd.Series):
        if len(x) != n:
            return x
        y = x.iloc[inv]
        return y.reset_index(drop=True) if isinstance(x.index, pd.RangeIndex) else y
    if isinstance(x, np.ndarray):
        if x.ndim < 1 or x.shape[0] != n:
            return x
        y = x[inv]
        at = getattr(x, "attrs", None)
        if isinstance(at, dict):   # Attribute je Zeile (z. B. duration und convexity von index_bond) mit den Zeilen
            y.attrs = {k: (np.asarray(v)[inv] if isinstance(v, np.ndarray) and v.ndim == 1 and v.size == n else v)
                       for k, v in at.items()}
        return y
    if isinstance(x, dict):
        for k in list(x.keys()):
            if x[k] is not None:
                x[k] = _sl_zurueck(x[k], o)
        return x
    return x


_EPOCH = np.datetime64("1970-01-01", "D")


def _isna_scalar(x) -> bool:
    if x is None or x is pd.NA or x is pd.NaT:
        return True
    if isinstance(x, (float, np.floating)):
        return math.isnan(float(x))
    if isinstance(x, np.datetime64):
        return bool(np.isnat(x))
    return False


def _civil_to_days(y, m, d):
    """(Jahr, Monat, Tag) -> Tage seit 1970-01-01 (int; Felder vektorweise als int64-Array)."""
    if np.ndim(y) == 0 and np.ndim(m) == 0 and np.ndim(d) == 0:
        return _ext.slc_r_days1(int(y), int(m), int(d))
    yy, mm, dd = np.broadcast_arrays(np.asarray(y, dtype=np.int64), np.asarray(m, dtype=np.int64),
                                     np.asarray(d, dtype=np.int64))
    out = np.empty(yy.shape, dtype=np.int64)
    _ext.slc_r_days(np.ascontiguousarray(yy.ravel()), np.ascontiguousarray(mm.ravel()),
                    np.ascontiguousarray(dd.ravel()), out.reshape(-1))
    return out


def _days(x) -> np.ndarray:
    """datetime64-Array (oder Date-artiges) -> float64-Tage (NA = nan)."""
    a = np.asarray(x)
    if a.dtype.kind == "M":
        unit, cnt = np.datetime_data(a.dtype)
        per_day = {"D": 1, "h": 24, "m": 1440, "s": 86400, "ms": 86400000, "us": 86400000000,
                   "ns": 86400000000000, "W": None, "M": None, "Y": None}.get(unit)
        nat = np.isnat(a)
        if per_day is None:
            iv = a.astype("datetime64[D]").astype(np.int64)
        else:
            iv = np.floor_divide(a.astype(np.int64) * cnt, per_day)
        out = iv.astype(np.float64)
        out[nat] = _NAN
        return out.ravel()
    if a.dtype.kind in "iuf":
        return a.astype(np.float64).ravel()
    return _days(_to_date(x))


def _as_dates(days) -> np.ndarray:
    """float-Tage -> datetime64[D] (nan -> NaT; Bruchteile abgerundet)."""
    d = np.asarray(days, dtype=np.float64).ravel()
    out = np.empty(d.shape, dtype="datetime64[D]")
    ok = ~np.isnan(d)
    out[~ok] = np.datetime64("NaT", "D")
    out[ok] = _EPOCH + np.floor(d[ok]).astype(np.int64).astype("timedelta64[D]")
    return out


def _strptime_ymd(s, sep="-") -> float:
    """``as.Date(s, format = "%Y-%m-%d")`` (bzw. ``/``) für einen Text; NA = nan (Kern core/slc_gka_rbase_date.cpp)."""
    if s is None:
        return _NAN
    z = _ext.slc_r_strptime_ymd(s, sep)
    return _NAN if z is None else float(z)


def _as_character_vec(a) -> list:
    """``as.character(x)`` elementweise (NA -> None)."""
    from ._r import fmt as _fmt
    out = []
    for v in a:
        if _isna_scalar(v):
            out.append(None)
        elif isinstance(v, str):
            out.append(v)
        elif isinstance(v, (bool, np.bool_)):
            out.append("TRUE" if v else "FALSE")
        elif _is_number(v):
            out.append(str(_fmt.as_character(float(v) if isinstance(v, (float, np.floating)) else int(v))))
        else:
            out.append(str(v))
    return out


def _obj_to_days(v) -> float:
    if _isna_scalar(v):
        return _NAN
    if isinstance(v, pd.Timestamp):
        return float(_civil_to_days(v.year, v.month, v.day))
    if isinstance(v, _dt.datetime):
        return float(_civil_to_days(v.year, v.month, v.day))
    if isinstance(v, _dt.date):
        return float(_civil_to_days(v.year, v.month, v.day))
    if isinstance(v, np.datetime64):
        return float(_days(np.array([v]))[0])
    raise TypeError


def _is_datelike(v) -> bool:
    return isinstance(v, (_dt.date, np.datetime64, pd.Timestamp))


_DATE_RX = re.compile(r"^[0-9]{4}[-/][0-9]{1,2}[-/][0-9]{1,2}([ T][0-9]{1,2}:[0-9]{2}.*)?$", re.S)


def _to_date(x, what="date", strict=True) -> np.ndarray:
    """Datumsangaben in Date umwandeln (R: ``.to_date``).

    POSIX-Zeitstempel mit Zeitzone ergeben den Kalendertag in ihrer eigenen
    Zeitzone, Text nur die Formate "JJJJ-MM-TT" und "JJJJ/MM/TT"
    mit vierstelliger Jahreszahl am Anfang, danach seit 1.6.5 nur das Ende oder eine Uhrzeit; numerische Werte
    (außer nur NA, seit 1.6.5 NA) und (seit 1.6.4) Faktoren werden abgelehnt.
    Mit ``strict=True`` Fehler für nicht lesbare Werte, sonst NA. Leere
    Einträge ergeben NA. Seit 1.7.0 Fehler für Tage vor dem 01.01.0001 (auch mit ``strict=False``; Meldung wie bei
    Einzeldaten, ``_ipr_pruefen.chk_tage_ab1``).

    Args:
        x: datetime64-Array, ``pandas.Series``/``Index`` (auch mit Zeitzone),
            ``date``/``datetime``/``Timestamp``, Text (Skalar, Liste, Array),
            (keine ``pandas.Categorical``, seit 1.6.4).
        what: Bezeichnung für Fehlermeldungen.
        strict: Fehler (True) oder NA (False) für nicht lesbare Werte.

    Returns:
        ``numpy.ndarray`` mit dtype ``datetime64[D]`` (NaT = NA).
    """
    return _chk().chk_tage_ab1(_to_date_tage(x, what, strict), what)


def _to_date_tage(x, what, strict):
    """``_to_date`` ohne die Grenze 01.01.0001."""
    if x is None:
        return np.empty(0, dtype="datetime64[D]")
    # Zeitzonenbehaftete Zeitstempel: Kalendertag der eigenen Zeitzone
    if isinstance(x, (pd.Series, pd.Index)):
        dt = x.dtype
        if isinstance(dt, pd.DatetimeTZDtype):
            loc = x.dt.tz_localize(None) if isinstance(x, pd.Series) else x.tz_localize(None)
            return _as_dates(_days(np.asarray(loc, dtype="datetime64[ns]")))
        if isinstance(dt, pd.CategoricalDtype):   # seit 1.6.4 Fehler (bis 1.6.3 still als Text)
            _chk().chk_stop("e5.datum_faktor", what)
        else:
            x = x.to_numpy()
    elif isinstance(x, pd.Categorical):
        _chk().chk_stop("e5.datum_faktor", what)
    elif isinstance(x, pd.Timestamp):
        x = np.array([x], dtype=object)
    elif isinstance(x, (str, _dt.date, np.datetime64)) or _is_number(x) or isinstance(x, (bool, np.bool_)):
        x = np.array([x], dtype=object)
    elif isinstance(x, (list, tuple)):
        x = np.array(list(x), dtype=object)
    a = np.asarray(x)
    if a.ndim == 0:
        a = a.reshape(1)
    if a.dtype.kind == "M":
        return _as_dates(_days(a))
    if a.dtype.kind in "iuf":   # seit 1.6.4 ohne Eingabewert
        if a.dtype.kind == "f" and a.size and np.isnan(a).all():   # seit 1.6.5: nur NA ergibt NA wie R
            return np.full(a.size, np.datetime64("NaT", "D"), dtype="datetime64[D]")
        _chk().chk_stop("a.m_to_date", what)
    a = a.ravel()
    if a.dtype == object:
        vals = [v for v in a if not _isna_scalar(v)]
        if vals and all(_is_datelike(v) for v in vals):
            return _as_dates([_obj_to_days(v) for v in a])
        if vals and all(_is_number(v) for v in vals):
            _chk().chk_stop("a.m_to_date", what)
        if not vals and a.size and all(v is None or isinstance(v, (bool, np.bool_)) for v in a):
            pass   # logisches NA: as.character -> NA
    s = _as_character_vec(a)
    s = [None if v is None else v.strip(" \t\r\n") for v in s]
    s = [None if (v is not None and v == "") else v for v in s]
    d = np.array([_strptime_ymd(v, "-") for v in s], dtype=np.float64)
    for i, v in enumerate(s):
        if v is not None and math.isnan(d[i]):
            d[i] = _strptime_ymd(v, "/")
    # seit 1.6.5 nach dem Tag nur das Ende oder eine Uhrzeit
    rx4 = _DATE_RX
    bad = [i for i, v in enumerate(s) if v is not None and (math.isnan(d[i]) or not rx4.search(v))]
    if bad and strict:
        _chk().chk_stop("e.datum_format", what, len(bad), bad[0] + 1)   # seit 1.6.5 sprachneutral
    d[bad] = _NAN
    return _as_dates(d)


def _chk():
    from . import _ipr_pruefen
    return _ipr_pruefen


def _is_numeric_col(v) -> bool:
    """``is.numeric()`` für eine Spalte (int/float, nicht logisch/Faktor/Datum)."""
    dt = getattr(v, "dtype", None)
    if dt is None:
        v = np.asarray(v)
        dt = v.dtype
    if isinstance(dt, pd.CategoricalDtype):
        return False
    if pd.api.types.is_bool_dtype(dt):
        return False
    if dt == object:
        vals = [e for e in np.asarray(v, dtype=object) if not _isna_scalar(e)]
        return bool(vals) and all(_is_number(e) for e in vals)
    return bool(pd.api.types.is_numeric_dtype(dt)) and not pd.api.types.is_complex_dtype(dt)


def _sl_sort_date(data, fn):
    """Wie ``_sl_sort_rows``, nur die Tabelle (R ``.sl_sort_date``)."""
    return _sl_sort_rows(data, fn)[0]

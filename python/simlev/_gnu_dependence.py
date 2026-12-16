"""Abhängigkeiten, Tail-Risiko und Drittvariablen (Gegenstück zu ``r/R/gnu_dependence.R``).

Diese Datei enthält:
  _NAN
  _dates_arr()
  _days()
  _dep_check_prices()  Kursspalte prüfen: vorhandene Werte müssen positiv und endlich sein.
  _cop_crit_text()  Kriterium im Druck.
  _eval_condition()  Bedingung als Text über den Spalten von ``data`` auswerten.
  _sl_abschnitt()
  _sl_grenze()
  _date_str()
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._gnu_util import _message as message


_NAN = _fmt.NA_REAL      # R's NA_real_ (Standard hier; arithmetisches NaN: _RNAN)


# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# _ipr_pruefen.py, Bausteine e4.* der Tabelle eingabe). Gegenstücke in abh_dependence.R und gnu_dependence.jl.
# ═════════════════════════════════════════════════════════════════════════════

from ._ipr_pruefen import (chk_bool1, chk_choice, chk_cols, chk_col_nofactor, chk_df, chk_fmt, chk_int1,  # noqa: E402
                       chk_is_factor, chk_max, chk_msg, chk_name1, chk_nofactor, chk_num1, chk_scalar, chk_stop,
                       SL_MAX_N)


def _dates_arr(x):
    return np.asarray(x, dtype="datetime64[D]")


def _days(d):
    d = _dates_arr(d)
    out = (d - np.datetime64("1970-01-01", "D")).astype(np.int64).astype(np.float64)
    out[np.isnat(d)] = _NAN
    return out


def _dep_check_prices(v, a, d):
    """Kursspalte prüfen: vorhandene Werte müssen positiv und endlich sein."""
    v = np.asarray(v, dtype=np.float64)
    bad = np.nonzero(~np.isnan(v) & (~np.isfinite(v) | (v <= 0)))[0]
    if bad.size:
        more = " und %d weitere Werte" % (bad.size - 1) if bad.size > 1 else ""
        # seit 1.6.4 ohne den Wert, mit dem Datum als Ort in data
        chk_stop("c.m_dep_check_prices", a, _date_str(_dates_arr(d)[bad[0]]), more)
    return v


def _cop_crit_text(crit):
    """Kriterium im Druck."""
    return "AIC, Unabhängigkeit nach BIC" if crit == "bic_aic" else crit.upper()


def _eval_condition(expr, data, env=None, fn=None):
    """Bedingung als Text über den Spalten von ``data`` auswerten.

    Wie ``eval(parse(text = expr), data, env)`` in R mit dem gemeinsamen
    Auswerter :mod:`simlev._r.rexpr` (R-Syntax, Vorrang und NA-Logik wie in R);
    freie Variablen aus ``env``. Eine Python-Funktion ``f`` wird als ``f(data)``
    aufgerufen. Mit ``fn`` (seit 1.7.0) wird ein Fehler beim Zerlegen oder Auswerten des Texts zur Paketmeldung
    ``ausdruck_text`` mit Funktion, Ausdruck und Ursache (R ``.regel_fang``).
    """
    if callable(expr):
        return expr(data)
    from ._r import rexpr as _rexpr
    df = data if isinstance(data, pd.DataFrame) else pd.DataFrame(data)
    if fn is None:
        return _rexpr.eval_r(expr, df, env={} if env is None else env, kurz=True)
    try:
        return _rexpr.eval_r(expr, df, env={} if env is None else env, kurz=True)
    except Exception as e:  # noqa: BLE001 - jede Ursache mit Paketmeldung
        chk_stop("ausdruck_text", fn, expr, str(e))


def _sl_abschnitt(data):
    """Episode je Zeile aus dem Attribut ``episodes`` von ``regime_subset()`` (R ``.sl_abschnitt``; seit 1.7.0:
    Funktionen mit Kurs-Eingabe lassen Renditen über die Nahtstellen weg): Nummer der Episode je Zeile, wenn das
    Attribut zur Tabelle passt (mindestens zwei Episoden, Längen ganze Zahlen >= 1 mit Summe ``len(data)``), sonst
    ``None``."""
    if not isinstance(data, pd.DataFrame):
        return None
    ep = data.attrs.get("episodes")
    if not isinstance(ep, pd.DataFrame) or "length" not in [str(c) for c in ep.columns] or len(ep) < 2:
        return None
    lc = ep["length"]
    if isinstance(lc, pd.DataFrame):   # doppelter Spaltenname: erste Spalte (wie R)
        lc = lc.iloc[:, 0]
    if not (pd.api.types.is_numeric_dtype(lc.dtype) and not pd.api.types.is_bool_dtype(lc.dtype)):
        return None
    l = np.asarray(lc.to_numpy(), dtype=np.float64)
    if np.isnan(l).any() or (l < 1).any() or (l != np.trunc(l)).any() or float(l.sum()) != len(data):
        return None
    return np.repeat(np.arange(1, l.size + 1, dtype=np.int64), l.astype(np.int64))


def _sl_grenze(ab):
    """Nahtstellen der Episoden (True: hier beginnt eine andere Episode als in der Vorzeile) mit Hinweis (R
    ``.sl_grenze``); ``None`` ohne Episoden."""
    if ab is None or len(ab) < 2:
        return None
    ab = np.asarray(ab)
    g = np.concatenate([[False], ab[1:] != ab[:-1]])
    message(chk_msg("kal.episoden", int(np.unique(ab).size), int(g.sum())))
    return np.ascontiguousarray(g, dtype=bool)


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["_dep_check_prices"])


def _date_str(d):
    s = _fmt.format_date(np.asarray([d], dtype="datetime64[D]"))
    return str(np.asarray(s, dtype=object).ravel()[0])

"""Rückrechnung (Backcast) von Produkt-Kursreihen (Gegenstück zu ``r/R/idx_backcast.R``).

1. :func:`backcast_fit` passt die Modellparameter auf dem Überlappungszeitraum
   von Produkt und Basisindex an (Abweichungsminimierung),
2. :func:`backcast` rechnet das Produkt vor der Auflegung zurück und verkettet
   (Chain-Linking) mit der echten Kursreihe.

    r_t = beta * L * x_t + (1 - L) * rate_t * T_t / rate_basis - TER_t * T_t / ter_basis
        - spread * m(L) * T_t / rate_basis - drag * T_t / 365

PROZENT-KONVENTION: ter, rate, spread und drag in Prozent p. a.

Diese Datei enthält:
  _resolve_series()  Zeitreihe aus flexibler Nutzerangabe auflösen (R: ``.resolve_series``).
  _step_series()
  _fill_na()  Fehlende Werte füllen (R: ``.fill_na``; seit 1.7.0 im Kern ``sl_kal_spalte``).
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from ._ipr_pruefen import chk_msg, chk_stop   # seit 1.6.5
from ._kon_data_prep import _as_frame, _as_numeric, _names
from ._gnu_data_prep import _days, _to_date
from ._idx_data_prep import _col, _is_named_numeric, _named_parts, _names_as_dates_optional, _nrow
from ._ipr_pruefen import _match_arg
from ._idx_util import _kal_asof
from ._gnu_util import _kal_spalte
from ._r.linalg import RError


def _resolve_series(x, data, what, default=0, vorher=True):
    """Zeitreihe aus flexibler Nutzerangabe auflösen (R: ``.resolve_series``).

    Args:
        x: ``None``, Skalar, Vektor der Länge n, Spaltenname in ``data``,
            ``DataFrame(date, value)`` als Stufenfunktion oder benannter Vektor
            (``Series``/``dict``) mit Datumsnamen (Wert gilt ab diesem Datum).
        data: ``DataFrame`` mit Spalte ``date``.
        what: Bezeichnung für Fehlermeldungen.
        default: Wert für ``None``.
        vorher: seit 1.7.0 ``False`` (Lückenregel, nie rückwärts füllen): vor dem ersten Datum einer Tabelle bzw. dem
            ersten Wert einer Spalte NA (``True`` wie bis 1.6.6: der erste Wert).

    Returns:
        float-Array der Länge ``nrow(data)``.
    """
    n = _nrow(data)
    if x is None:
        return np.full(n, float(default))
    # seit 1.6.5: Stufentabelle bzw. benannter Vektor braucht die Spalte date in data (R .resolve_series)
    if (isinstance(x, pd.DataFrame) or _is_named_numeric(x)) and "date" not in _names(data):
        chk_stop("spalten", what, "'date'")
    xf = _as_frame(x)
    if isinstance(xf, pd.DataFrame):
        if xf.shape[1] < 2:
            chk_stop("c.m_resolve_series", what)
        nm = _names(xf)
        dcol = "date" if "date" in nm else nm[0]
        vcol = [k for k in nm if k != dcol][0]
        fd = _days(_to_date(_col(xf, dcol), "%s: Datum" % what))
        if np.isnan(fd).any():   # seit 1.6.4 abgelehnt wie in R und Julia
            chk_stop("ut3.datum_fehlt", what, int(np.flatnonzero(np.isnan(fd))[0]) + 1)
        return _step_series(fd, _as_numeric(_col(xf, vcol)), _days(_to_date(_col(data, "date"), what)), vorher)
    if isinstance(x, str) or (isinstance(x, (list, tuple, np.ndarray)) and len(x) == 1 and isinstance(list(np.ravel(x))[0], str)):
        x = x if isinstance(x, str) else str(list(np.ravel(x))[0])
        if x not in _names(data):
            chk_stop("a.m_cpi_level", what, x)
        v = _as_numeric(_col(data, x))
        if np.isnan(v).any():
            # seit 1.7.0 Rolle stufe (sl_kal_spalte), LOCF; mit vorher = False ohne Rückwärtsfüllen
            v = _kal_spalte(v, 1 if vorher else 2, rolle=1)
        return v
    if _is_named_numeric(x):
        names, vals = _named_parts(x)
        nd = _names_as_dates_optional(names)
        if len(vals) >= 1 and not np.isnan(nd).any():
            return _step_series(nd, vals, _days(_to_date(_col(data, "date"), what)), vorher)
        x = vals
    if _is_numeric_value(x):
        a = np.atleast_1d(np.asarray(x.to_numpy() if isinstance(x, pd.Series) else x, dtype=np.float64)).ravel()
        if a.size == 1:
            return np.full(n, float(a[0]))
        if a.size == n:
            return a.copy()
    raise ValueError(chk_msg("m.resolve_series", what, n))


def _step_series(from_, value, dates, vorher=True):
    """Stufenfunktion: Wert gilt ab Datum (vor dem ersten Datum: erster Wert, seit 1.7.0 mit ``vorher = False`` NA).
    R: ``.step_series``.

    ``from_`` und ``dates`` als float-Tage oder datetime64. Seit 1.7.0 as-of im Kern (``sl_kal_asof``).
    """
    f = _days(from_)
    v = np.asarray(value, dtype=np.float64)
    o = np.argsort(f, kind="stable")
    f = f[o]
    v = v[o]
    k = _kal_asof(f, _days(dates), bool(vorher))
    out = v[np.maximum(k, 1) - 1].astype(np.float64)
    out[k < 0] = _NAN
    if not vorher:
        out[k == 0] = _NAN
    return out


def _fill_na(v, method=("locf", "linear", "stine", "none"), keep_leading=False):
    """Fehlende Werte füllen (R: ``.fill_na``; seit 1.7.0 im Kern ``sl_kal_spalte``).

    Args:
        v: numerischer Vektor.
        method: ``"locf"`` (Standard), ``"linear"``, ``"stine"`` (Stineman-Interpolation der
            inneren Lücken, seit 1.0.0; Stützstellen sind die Positionen der vorhandenen Werte) oder ``"none"``.
        keep_leading: Führende NAs beibehalten (True) oder rückwärts füllen.

    Returns:
        float-Array (Kopie).
    """
    method = _match_arg(method, ("locf", "linear", "stine", "none"))
    v = np.array(_as_numeric(v), dtype=np.float64)
    if method == "none":
        return v
    try:
        return _kal_spalte(v, {"locf": 1, "linear": 3, "stine": 5}[method] + (1 if keep_leading else 0))
    except ValueError as e:
        raise RError(str(e)) from None   # Typ wie bis 1.6.6 (approx)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_backcast import _NAN  # noqa: E402
from ._kon_backcast import _is_numeric_value  # noqa: E402
